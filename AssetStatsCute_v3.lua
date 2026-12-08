-- AssetStatsCute.lua (v13)
-- Draggable CAC lookup overlay that uses the game's own outfit lookup remote.
-- Drag the title bar to move, the corner grip to resize. Right Shift hides/shows the panel.
-- Click an item ID to copy it, right-click it to copy its catalog link.
--
-- Mac bridge: while the `cac` page runs on the Mac, codes typed there are looked up here and sent back.
-- It works through files in the executor workspace (cac_bridge/), because Roblox blocks HTTP to local addresses.
-- Relay (v11): if cac_bridge/relay.json exists ({"url": "wss://.../ws", "token": "..."}), the panel also keeps a
-- WebSocket to the CAC relay and answers its jobs. The token lives only in that file, never in this script.
-- Logs go to four places, so problems are easy to trace:
--   1. the executor console / F9 console, prefixed [CAC]
--   2. cac_bridge/log.txt in the executor workspace (BlueStacks: /sdcard/Delta/Workspace/cac_bridge/log.txt)
--   3. the Mac (~/tools/cac-lookup/logs/bridge.log, the page's Logs section, `cac logs`)
--   4. the "Copy logs" button in this panel
-- Auto-execute: safe to put in Delta's Autoexecute folder. It only starts in CAC, stops the 20-minute
-- idle kick, and tells the Mac when Roblox disconnects so the Mac can rejoin.
-- When auto-executed (the autoexec file sets getgenv().CAC_AUTOEXEC), it only starts while the
-- CAC Lookup app on the Mac is open, and closes itself when the app quits. Run by hand, it always starts.

local CAC_PLACE_ID = 7041939546

-- Auto-execute can run before the game has loaded, when PlaceId and LocalPlayer aren't set yet.
if not game:IsLoaded() then game.Loaded:Wait() end
if game.PlaceId ~= CAC_PLACE_ID then
	print("[CAC] Not in Catalog Avatar Creator (place " .. tostring(game.PlaceId) .. "), so the lookup panel didn't start")
	return
end

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
local HttpService = game:GetService("HttpService")
local GuiService = game:GetService("GuiService")
local VirtualUser = game:GetService("VirtualUser")
if not Players.LocalPlayer then Players:GetPropertyChangedSignal("LocalPlayer"):Wait() end
local LocalPlayer = Players.LocalPlayer

local SCRIPT_VERSION = "v13"
local BRIDGE_ENABLED = true
local BRIDGE_TICK_SECONDS = 0.5
local COOLDOWN_RETRIES = 3
local COOLDOWN_WAIT = 3
local LIGHT_MODE_FPS = 15 -- frame cap while the Mac app runs the panel and nobody watches the game
local OUTFIT_READ_TIMEOUT = 15 -- seconds to wait for CAC's own modules to read an outfit
local LOG_FOLDER = "cac_bridge"
local LOG_FILE = LOG_FOLDER .. "/log.txt"
local LOG_FILE_MAX_BYTES = 300000
local BRIDGE_JOB = LOG_FOLDER .. "/job.json"
local BRIDGE_RESULT = LOG_FOLDER .. "/result.json"
local BRIDGE_HEARTBEAT = LOG_FOLDER .. "/heartbeat.json"
local BRIDGE_MAC = LOG_FOLDER .. "/mac.txt"

local MAC_GONE_SECONDS = 15 -- auto-started panel closes when the Mac app stops for this long
local RELAY_CONFIG = LOG_FOLDER .. "/relay.json"
local RELAY_PING_SECONDS = 25
local RELAY_SILENT_SECONDS = 70 -- no pong for this long means the connection is dead
local RELAY_BACKOFF = { 1, 2, 5, 10, 30 }
local JOB_BUSY_WAIT = 20 -- a relay or Mac job waits this long for a lookup typed in the panel

-- Started by auto-execute? Then only run while the Mac app is open (it bumps mac.txt 4x a second).
local env = type(getgenv) == "function" and getgenv() or {}
local autoStarted = env.CAC_AUTOEXEC == true
env.CAC_AUTOEXEC = nil -- a later manual run counts as manual

local function readMacCounter()
	local ok, value = pcall(function()
		return isfile(BRIDGE_MAC) and readfile(BRIDGE_MAC) or nil
	end)
	return ok and value or nil
end

local function macAppIsOpen(waitSeconds)
	local first = readMacCounter()
	local deadline = os.clock() + waitSeconds
	while os.clock() < deadline do
		task.wait(0.5)
		local now = readMacCounter()
		if now and now ~= first then return true end
	end
	return false
end

if autoStarted and not macAppIsOpen(4) then
	print("[CAC] The CAC Lookup app on the Mac isn't open, so the lookup panel stays off")
	return
end

local DEFAULT_CODE = "F81208"
local DEFAULT_WIDTH, DEFAULT_HEIGHT = 720, 590
local MAX_WIDTH, MAX_HEIGHT = 950, 820
local MIN_WIDTH, MIN_HEIGHT = 360, 320
local MINIMIZED_HEIGHT = 60
local MAX_INFO_REQUESTS = 4 -- parallel product info requests; keeps big outfits under the rate limit
local SETUP_TIMEOUT = 10

local function getUiParent()
	if type(gethui) == "function" then
		local ok, ui = pcall(gethui)
		if ok and ui then return ui end
	end
	local ok, coreGui = pcall(function() return game:GetService("CoreGui") end)
	if ok and coreGui then return coreGui end
	return LocalPlayer:WaitForChild("PlayerGui")
end

-- Logging ---------------------------------------------------------------
local logBuffer = {} -- last lines, for "Copy logs"
local fileLogging = type(writefile) == "function" and type(appendfile) == "function"

if fileLogging then
	fileLogging = pcall(function()
		if type(isfolder) == "function" and type(makefolder) == "function" and not isfolder(LOG_FOLDER) then
			makefolder(LOG_FOLDER)
		end
		local exists = type(isfile) == "function" and isfile(LOG_FILE)
		local tooBig = exists and type(readfile) == "function" and #readfile(LOG_FILE) > LOG_FILE_MAX_BYTES
		if not exists or tooBig then writefile(LOG_FILE, "") end
	end)
end

local function timestamp()
	local ok, text = pcall(function() return DateTime.now():FormatLocalTime("HH:mm:ss", "en-us") end)
	return ok and text or tostring(os.time())
end

local function writeLog(level, message)
	message = tostring(message)
	local line = timestamp() .. " " .. level .. " " .. message
	table.insert(logBuffer, line)
	if #logBuffer > 400 then table.remove(logBuffer, 1) end
	if level == "INFO" then print("[CAC] " .. message) else warn("[CAC] " .. message) end
	if fileLogging and not pcall(appendfile, LOG_FILE, line .. "\n") then fileLogging = false end
end
local function logInfo(message) writeLog("INFO", message) end
local function logWarn(message) writeLog("WARN", message) end
local function logError(message) writeLog("ERROR", message) end

-- Wraps an event handler so an error is logged with its traceback.
local function guarded(name, fn)
	return function(...)
		local ok, err = xpcall(fn, debug.traceback, ...)
		if not ok then logError(name .. " crashed: " .. tostring(err)) end
	end
end

local function executorName()
	if type(identifyexecutor) == "function" then
		local ok, name, version = pcall(identifyexecutor)
		if ok and name then return tostring(name) .. (version and (" " .. tostring(version)) or "") end
	end
	return "unknown executor"
end

logInfo(string.format("AssetStatsCute %s started: %s, place %s (version %s), clipboard %s, log file %s",
	SCRIPT_VERSION, executorName(), tostring(game.PlaceId), tostring(game.PlaceVersion),
	(setclipboard or toclipboard or writeclipboard) and "yes" or "no",
	fileLogging and LOG_FILE or "off"))

local parent = getUiParent()
logInfo("Panel parent: " .. parent:GetFullName())
local oldGui = parent:FindFirstChild("AssetStatsCute")
if oldGui then
	logInfo("Replacing the panel from an earlier run")
	oldGui:Destroy()
end

local c = {
	bg = Color3.fromRGB(17, 15, 21),
	card = Color3.fromRGB(25, 22, 30),
	row = Color3.fromRGB(32, 29, 38),
	stroke = Color3.fromRGB(59, 52, 67),
	text = Color3.fromRGB(245, 240, 248),
	muted = Color3.fromRGB(166, 157, 177),
	purple = Color3.fromRGB(185, 125, 255),
	purpleHover = Color3.fromRGB(202, 158, 255),
	good = Color3.fromRGB(150, 225, 170),
	bad = Color3.fromRGB(255, 151, 166),
}

local connections = {}
local function track(connection)
	table.insert(connections, connection)
	return connection
end

local function make(className, props, parentObject)
	local object = Instance.new(className)
	for key, value in pairs(props) do object[key] = value end
	object.Parent = parentObject
	return object
end

local function round(object, radius)
	make("UICorner", { CornerRadius = UDim.new(0, radius) }, object)
end

local gui = make("ScreenGui", {
	Name = "AssetStatsCute",
	ResetOnSpawn = false,
	DisplayOrder = 999,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, parent)

local window = make("Frame", {
	Name = "Window",
	Size = UDim2.fromOffset(DEFAULT_WIDTH, DEFAULT_HEIGHT),
	BackgroundColor3 = c.bg,
	BorderSizePixel = 0,
	ClipsDescendants = true,
}, gui)
round(window, 16)
make("UIStroke", { Color = c.stroke, Thickness = 1 }, window)

local header = make("Frame", {
	Name = "DragHandle",
	Active = true,
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(26, 13),
	Size = UDim2.new(1, -52, 0, 34),
}, window)
make("TextLabel", {
	BackgroundTransparency = 1,
	Size = UDim2.new(1, -90, 1, 0),
	Font = Enum.Font.GothamBold,
	Text = "CAC Lookup",
	TextColor3 = c.text,
	TextSize = 17,
	TextXAlignment = Enum.TextXAlignment.Left,
}, header)
local bridgeLabel = make("TextLabel", {
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -84, 0, 0),
	Size = UDim2.new(0, 230, 1, 0),
	Font = Enum.Font.GothamMedium,
	Text = BRIDGE_ENABLED and "● Mac: looking" or "● Mac: off",
	TextColor3 = Color3.fromRGB(166, 157, 177),
	TextSize = 10,
	TextXAlignment = Enum.TextXAlignment.Right,
	TextTruncate = Enum.TextTruncate.AtEnd,
}, header)

local function button(parentObject, label, width, accent)
	local b = make("TextButton", {
		AutoButtonColor = false,
		Size = UDim2.fromOffset(width, 34),
		BackgroundColor3 = accent and c.purple or c.card,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamMedium,
		Text = label,
		TextColor3 = accent and Color3.fromRGB(28, 20, 38) or c.text,
		TextSize = 11,
	}, parentObject)
	round(b, 9)
	if not accent then make("UIStroke", { Color = c.stroke, Thickness = 1 }, b) end
	b.MouseEnter:Connect(function()
		TweenService:Create(b, TweenInfo.new(0.12), {
			BackgroundColor3 = accent and c.purpleHover or c.row,
		}):Play()
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(b, TweenInfo.new(0.12), {
			BackgroundColor3 = accent and c.purple or c.card,
		}):Play()
	end)
	return b
end

-- Briefly swaps a button's text (e.g. "Copied") and then restores it.
local function flash(b, text)
	local original = b:GetAttribute("Label") or b.Text
	b:SetAttribute("Label", original)
	b.Text = text
	task.delay(1, function()
		if b.Parent and b.Text == text then b.Text = original end
	end)
end

local closeButton = button(header, "×", 32, false)
closeButton.AnchorPoint = Vector2.new(1, 0)
closeButton.Position = UDim2.new(1, 0, 0, 0)
local minimizeButton = button(header, "—", 32, false)
minimizeButton.AnchorPoint = Vector2.new(1, 0)
minimizeButton.Position = UDim2.new(1, -40, 0, 0)

local codeBox = make("TextBox", {
	ClearTextOnFocus = false,
	PlaceholderText = "Enter outfit code",
	PlaceholderColor3 = c.muted,
	Text = DEFAULT_CODE,
	Position = UDim2.fromOffset(26, 58),
	Size = UDim2.new(1, -148, 0, 42),
	BackgroundColor3 = c.card,
	BorderSizePixel = 0,
	Font = Enum.Font.Code,
	TextColor3 = c.text,
	TextSize = 18,
	TextXAlignment = Enum.TextXAlignment.Left,
}, window)
round(codeBox, 10)
make("UIPadding", { PaddingLeft = UDim.new(0, 13), PaddingRight = UDim.new(0, 8) }, codeBox)
local codeStroke = make("UIStroke", { Color = c.stroke, Thickness = 1 }, codeBox)
codeBox.Focused:Connect(function() codeStroke.Color = c.purple end)
codeBox.FocusLost:Connect(function() codeStroke.Color = c.stroke end)
local searchButton = button(window, "Look up", 104, true)
searchButton.Position = UDim2.new(1, -130, 0, 58)

local status = make("TextLabel", {
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(27, 105),
	Size = UDim2.new(1, -54, 0, 25),
	Font = Enum.Font.Gotham,
	Text = "Connecting to the game's outfit lookup...",
	TextColor3 = c.muted,
	TextSize = 11,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd,
}, window)

local results = make("ScrollingFrame", {
	Name = "Results",
	Position = UDim2.fromOffset(26, 133),
	Size = UDim2.new(1, -52, 1, -155),
	BackgroundColor3 = c.card,
	BorderSizePixel = 0,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollBarThickness = 5,
	ScrollBarImageColor3 = c.purple,
}, window)
round(results, 13)
make("UIPadding", {
	PaddingTop = UDim.new(0, 15), PaddingBottom = UDim.new(0, 14),
	PaddingLeft = UDim.new(0, 15), PaddingRight = UDim.new(0, 15),
}, results)
make("UIListLayout", {
	Padding = UDim.new(0, 8),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, results)

local function textLabel(parentObject, props)
	props.BackgroundTransparency = props.BackgroundTransparency or 1
	props.Font = props.Font or Enum.Font.Gotham
	props.TextColor3 = props.TextColor3 or c.text
	return make("TextLabel", props, parentObject)
end

local heading = textLabel(results, {
	LayoutOrder = 1,
	Size = UDim2.new(1, 0, 0, 28),
	Font = Enum.Font.GothamBold,
	Text = "Waiting for an outfit",
	TextSize = 16,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd,
})
local metadata = textLabel(results, {
	LayoutOrder = 2,
	Size = UDim2.new(1, 0, 0, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
	Text = "Search a code to see its outfit items.",
	TextColor3 = c.muted,
	TextSize = 11,
	TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left,
})
local summary = textLabel(results, {
	LayoutOrder = 3,
	Size = UDim2.new(1, 0, 0, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
	Font = Enum.Font.GothamMedium,
	Text = "",
	TextColor3 = c.purple,
	TextSize = 11,
	TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left,
})

local actions = make("Frame", {
	LayoutOrder = 4,
	BackgroundTransparency = 1,
	Size = UDim2.new(1, 0, 0, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
}, results)
local actionsLayout = make("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	Padding = UDim.new(0, 7),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, actions)
pcall(function() actionsLayout.Wraps = true end) -- wrap buttons onto a second line on narrow screens
local copyAllButton = button(actions, "Copy all IDs", 103, false)
local copyLinesButton = button(actions, "Copy one per line", 120, false)
local copyStudioButton = button(actions, "Copy Studio script", 123, false)
local copyLinksButton = button(actions, "Copy links", 84, false)
local refreshButton = button(actions, "Refresh", 72, false)
local copyLogsButton = button(actions, "Copy logs", 80, false)

local rowsHolder = make("Frame", {
	Name = "ItemRows",
	LayoutOrder = 5,
	BackgroundTransparency = 1,
	Size = UDim2.new(1, 0, 0, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
}, results)
make("UIListLayout", {
	Padding = UDim.new(0, 5),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, rowsHolder)

local footer = make("Frame", {
	LayoutOrder = 6,
	BackgroundTransparency = 1,
	Size = UDim2.new(1, 0, 0, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
}, results)
local swatch = make("Frame", {
	Position = UDim2.fromOffset(0, 1),
	Size = UDim2.fromOffset(14, 14),
	BorderSizePixel = 0,
	Visible = false,
}, footer)
round(swatch, 4)
make("UIStroke", { Color = c.stroke, Thickness = 1 }, swatch)
local footerText = textLabel(footer, {
	Size = UDim2.new(1, 0, 0, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
	Text = "",
	TextColor3 = c.muted,
	TextSize = 10,
	TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Top,
})

-- State
local remote, serialization, catalog
local ready = false
local setupError
local clientId
local outfitIds = {}
local lastCode = DEFAULT_CODE
local searchGeneration = 0
local busy = false
local minimized = false
local usernameCache = {}
local prices

local function setStatus(message, tone)
	status.Text = message
	status.TextColor3 = tone == "error" and c.bad or tone == "good" and c.good or c.muted
end

local function clearRows()
	for _, child in ipairs(rowsHolder:GetChildren()) do
		if child:IsA("GuiObject") then child:Destroy() end
	end
end

local function copyText(value, message)
	local copier = setclipboard or toclipboard or writeclipboard
	if type(copier) ~= "function" then
		setStatus("This executor does not expose a clipboard function.", "error")
		return false
	end
	local ok = pcall(copier, value)
	setStatus(ok and message or "Clipboard copy failed in this executor.", ok and "good" or "error")
	return ok
end

local assetTypeNames = {}
for _, item in ipairs(Enum.AssetType:GetEnumItems()) do
	local name = item.Name:gsub("(%l)(%u)", "%1 %2"):gsub("T Shirt", "T-Shirt")
	assetTypeNames[item.Value] = name
end

local function formatNumber(n)
	local formatted = tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (formatted:gsub("^,", ""))
end

local function catalogLink(id)
	return "https://www.roblox.com/catalog/" .. tostring(id)
end

-- Product info: cached across lookups, deduplicated, and limited to a few requests at once.
local productInfoMethod = "GetProductInfo"
pcall(function()
	if MarketplaceService.GetProductInfoAsync then productInfoMethod = "GetProductInfoAsync" end
end)
local infoCache = {}
local infoWaiters = {}
local activeInfoRequests = 0

local function getProductInfo(id)
	if infoCache[id] then return infoCache[id] end
	local waiters = infoWaiters[id]
	if waiters then
		table.insert(waiters, coroutine.running())
		return coroutine.yield()
	end
	infoWaiters[id] = {}
	while activeInfoRequests >= MAX_INFO_REQUESTS do task.wait(0.05) end
	activeInfoRequests += 1
	local ok, info = pcall(function()
		return MarketplaceService[productInfoMethod](MarketplaceService, id, Enum.InfoType.Asset)
	end)
	activeInfoRequests -= 1
	if not ok then logWarn("Item info for " .. tostring(id) .. " failed: " .. tostring(info)) end
	local result = ok and type(info) == "table" and info or nil
	if result then infoCache[id] = result end -- failures are not cached, so Refresh retries them
	waiters = infoWaiters[id]
	infoWaiters[id] = nil
	for _, thread in ipairs(waiters) do task.spawn(thread, result) end
	return result
end

local function describePrice(info)
	if info.IsLimited or info.IsLimitedUnique then return "Limited", "limited", 0 end
	if info.IsPublicDomain then return "Free", "free", 0 end
	if not info.IsForSale then return "Offsale", "offsale", 0 end
	local price = tonumber(info.PriceInRobux) or 0
	if price <= 0 then return "Free", "free", 0 end
	return formatNumber(price) .. " R$", "paid", price
end

local function resetPrices(pending)
	prices = { total = 0, paid = 0, free = 0, offsale = 0, limited = 0, unknown = 0, pending = pending }
	summary.Text = ""
end

local function updateSummary()
	local parts = {}
	if prices.paid > 0 then
		table.insert(parts, string.format("Total %s R$ for %d paid item%s", formatNumber(prices.total), prices.paid,
			prices.paid == 1 and "" or "s"))
	end
	if prices.free > 0 then table.insert(parts, prices.free .. " free") end
	if prices.offsale > 0 then table.insert(parts, prices.offsale .. " offsale") end
	if prices.limited > 0 then table.insert(parts, prices.limited .. " limited") end
	if prices.unknown > 0 then table.insert(parts, prices.unknown .. " unknown") end
	if prices.pending > 0 then table.insert(parts, "checking " .. prices.pending .. " more...") end
	summary.Text = table.concat(parts, "  ·  ")
end

local function addPrice(kind, price)
	prices[kind] += 1
	prices.total += price or 0
	prices.pending -= 1
	updateSummary()
end

local function makeItemRow(index, id, knownName, generation)
	local row = make("Frame", {
		LayoutOrder = index,
		Size = UDim2.new(1, -2, 0, 52),
		BackgroundColor3 = c.row,
		BorderSizePixel = 0,
	}, rowsHolder)
	round(row, 9)
	local icon = make("ImageLabel", {
		BackgroundColor3 = c.bg,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(7, 5),
		Size = UDim2.fromOffset(42, 42),
		Image = "rbxthumb://type=Asset&id=" .. tostring(id) .. "&w=150&h=150",
		ScaleType = Enum.ScaleType.Fit,
	}, row)
	round(icon, 7)
	local nameLabel = textLabel(row, {
		Position = UDim2.fromOffset(58, 8),
		Size = UDim2.new(1, -208, 0, 18),
		Font = Enum.Font.GothamMedium,
		Text = knownName or "Loading item...",
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local detailLabel = textLabel(row, {
		Position = UDim2.fromOffset(58, 27),
		Size = UDim2.new(1, -208, 0, 16),
		Text = "Loading details...",
		TextColor3 = c.muted,
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local idButton = button(row, tostring(id), 135, false)
	idButton.AnchorPoint = Vector2.new(1, 0.5)
	idButton.Position = UDim2.new(1, -7, 0.5, 0)
	idButton.Font = Enum.Font.Code
	idButton.TextSize = 10
	idButton.MouseButton1Click:Connect(function()
		if copyText(tostring(id), "Copied " .. tostring(id)) then flash(idButton, "Copied!") end
	end)
	idButton.MouseButton2Click:Connect(function()
		if copyText(catalogLink(id), "Copied catalog link for " .. tostring(id)) then flash(idButton, "Link copied!") end
	end)

	task.spawn(function()
		local info = getProductInfo(id)
		if generation ~= searchGeneration or not row.Parent then return end
		if info then
			nameLabel.Text = tostring(info.Name or knownName or "Avatar item")
			local priceText, kind, price = describePrice(info)
			detailLabel.Text = (assetTypeNames[info.AssetTypeId] or "Avatar item") .. "  ·  " .. priceText
			if kind == "limited" then detailLabel.TextColor3 = c.purple end
			addPrice(kind, price)
		else
			nameLabel.Text = knownName or "Avatar item"
			detailLabel.Text = "Details unavailable (try Refresh)"
			addPrice("unknown", 0)
		end
	end)
end

local function formatScale(value, default)
	local n = tonumber(value)
	if not n then return tostring(value or default) end
	return (string.format("%.2f", n):gsub("%.?0+$", ""))
end

local function readAppearance(items)
	local rawColor = items.HeadColor or items.TorsoColor or items.HeadColor3
	local color
	if typeof(rawColor) == "Color3" then
		color = rawColor
	elseif type(rawColor) == "string" then
		local r, g, b = string.match(rawColor, "^%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)%s*$")
		if r then color = Color3.fromRGB(tonumber(r), tonumber(g), tonumber(b)) end
	end
	local colorText = "Body color unknown"
	if color then
		local r, g, b = math.round(color.R * 255), math.round(color.G * 255), math.round(color.B * 255)
		colorText = string.format("Body color %d,%d,%d (#%02X%02X%02X)", r, g, b, r, g, b)
	end
	local scale = string.format("Height %s  ·  Width %s  ·  Depth %s  ·  Head %s  ·  Body type %s  ·  Proportion %s",
		formatScale(items.HeightScale, "1"), formatScale(items.WidthScale, "1"),
		formatScale(items.DepthScale, "1"), formatScale(items.HeadScale, "1"),
		formatScale(items.BodyTypeScale, "0"), formatScale(items.ProportionScale, "0"))
	return color, colorText .. "\n" .. scale
end

local function showAppearance(items)
	local color, text = readAppearance(items)
	swatch.Visible = color ~= nil
	if color then swatch.BackgroundColor3 = color end
	footerText.Position = UDim2.fromOffset(color and 22 or 0, 0)
	footerText.Size = UDim2.new(1, color and -22 or 0, 0, 0)
	footerText.Text = text
	return color
end

-- Accepts hex codes like F81208, #F81208 or 0xF81208, and negative decimal codes.
local function parseCode(raw)
	local code = string.upper((string.gsub(raw, "%s", "")))
	code = string.gsub(code, "^#", "")
	code = string.gsub(code, "^0X", "")
	if code == "" then return nil end
	if string.match(code, "^%-%d+$") then return tonumber(code), code end
	if not string.match(code, "^%x+$") then return nil end
	return tonumber(code, 16), code
end

local function showEmpty(title, message)
	heading.Text = title
	metadata.Text = message
	summary.Text = ""
	footerText.Text = ""
	swatch.Visible = false
end

local function resolveCreatorName(creatorId)
	if usernameCache[creatorId] then return usernameCache[creatorId] end
	local nameOk, username = pcall(function() return Players:GetNameFromUserIdAsync(creatorId) end)
	if nameOk and username then
		usernameCache[creatorId] = "@" .. username
		return usernameCache[creatorId]
	end
	logWarn("Couldn't get the creator name for user " .. tostring(creatorId) .. ": " .. tostring(username))
	return nil
end

-- Looks up one code, shows it in the panel and returns a result table (also sent to the Mac bridge).
-- Reads an outfit's item ids and names with CAC's own modules. Runs in a helper thread (see runLookup),
-- so it must not touch the panel: warnings are returned, not logged.
local function readOutfitItems(items)
	local description = serialization:CreateHumanDescFromPropertyValues(items)
	if not description then error("CreateHumanDescFromPropertyValues returned nothing") end
	local warnings, ids, names, seen = {}, {}, {}, {}
	local idsOk, equipped = pcall(function() return catalog:GetEquippedAssetIds(description) end)
	if not idsOk then table.insert(warnings, "GetEquippedAssetIds failed: " .. tostring(equipped)) end
	if idsOk and type(equipped) == "table" then
		for _, id in ipairs(equipped) do
			local numberId = tonumber(id)
			if numberId and not seen[numberId] then
				seen[numberId] = true
				table.insert(ids, numberId)
			end
		end
	end
	local namesOk, namesError = pcall(function()
		local _, details = catalog:GetOutfitItemNames(description)
		for _, detail in ipairs(details or {}) do
			if detail.AssetId then names[tonumber(detail.AssetId)] = detail.Name end
		end
	end)
	if not namesOk then table.insert(warnings, "GetOutfitItemNames failed: " .. tostring(namesError)) end
	pcall(function() description:Destroy() end)
	return { ids = ids, names = names, warnings = warnings }
end

local function runLookup(rawCode, fromBridge)
	if not ready then
		local message = setupError or "Still connecting to the game's outfit lookup..."
		setStatus(message, setupError and "error" or nil)
		return { ok = false, state = "not_ready", error = message }
	end
	local codeValue, displayCode = parseCode(rawCode)
	if not codeValue then
		setStatus("That code is not valid. Try a code like F81208.", "error")
		logWarn("Invalid code typed: " .. string.format("%q", tostring(rawCode)))
		return { ok = false, state = "invalid", error = "That code is not valid. CAC codes look like F81208." }
	end
	local started = os.clock()
	logInfo("Lookup " .. displayCode .. " (" .. tostring(codeValue) .. ") from the " .. (fromBridge and "Mac" or "panel"))
	lastCode = displayCode
	codeBox.Text = displayCode
	searchGeneration += 1
	local generation = searchGeneration
	setStatus("Searching " .. displayCode .. " with the game's outfit lookup...")
	clearRows()
	outfitIds = {}
	resetPrices(0)
	showEmpty("Looking up " .. displayCode, "")

	local function fail(state, message, detail)
		setStatus(message, "error")
		showEmpty("No outfit loaded", "Search a code to see its outfit items.")
		logWarn("Lookup " .. displayCode .. " failed [" .. state .. "]: " .. message .. (detail and (" | " .. tostring(detail)) or ""))
		return { ok = false, state = state, error = message, code = displayCode }
	end

	local ok, outfit, responseStatus
	for attempt = 1, COOLDOWN_RETRIES + 1 do
		ok, outfit, responseStatus = pcall(function()
			if not clientId then
				clientId = remote:InvokeServer({ Action = "GetClientId" })
				logInfo("Got client id from the game: " .. tostring(clientId ~= nil))
			end
			return remote:InvokeServer({
				Action = "GetFromOutfitCode",
				OutfitCode = codeValue,
				ClientId = clientId,
			})
		end)
		if not (ok and outfit == "OnCooldown") or attempt > COOLDOWN_RETRIES then break end
		logInfo(string.format("Game cooldown on %s, retrying in %ds (%d/%d)", displayCode, COOLDOWN_WAIT, attempt, COOLDOWN_RETRIES))
		setStatus(string.format("The game is cooling down. Retrying in %ds (%d/%d)...", COOLDOWN_WAIT, attempt, COOLDOWN_RETRIES))
		task.wait(COOLDOWN_WAIT)
		if generation ~= searchGeneration then break end
	end
	if generation ~= searchGeneration then return { ok = false, state = "cancelled", error = "The panel was closed." } end

	if not ok then return fail("request_failed", "Lookup failed. Try again in a moment.", outfit) end
	if outfit == "OnCooldown" then
		return fail("cooldown", "The game is still cooling down. Wait a few seconds, then try again.")
	end
	if type(outfit) ~= "table" then
		local detail = "response " .. tostring(outfit) .. " (" .. typeof(outfit) .. "), status " .. tostring(responseStatus)
		if responseStatus == 200 then
			return fail("not_found", "No outfit found for " .. displayCode .. ".", detail)
		end
		return fail("search_failed", "Search failed. Try again later.", detail)
	end
	if outfit.Hidden then return fail("hidden", "This outfit was deleted by its creator.") end
	if outfit.Banned then return fail("banned", "This outfit is unavailable.") end
	if type(outfit.Items) ~= "table" then
		local keys = {}
		for key in pairs(outfit) do table.insert(keys, tostring(key)) end
		return fail("no_items", "The game returned outfit details without item data.", "keys: " .. table.concat(keys, ","))
	end

	-- CAC's own modules can hand this thread back without the executor's permissions: when the same
	-- code is looked up again within a second or two, the next panel write failed with "lacking
	-- capability Plugin" (v9). So they run in a helper thread that never touches the panel, and this
	-- thread only waits for its answer.
	local reading
	task.spawn(function()
		reading = { pcall(readOutfitItems, outfit.Items) }
	end)
	local readStarted = os.clock()
	while not reading and os.clock() - readStarted < OUTFIT_READ_TIMEOUT do task.wait() end
	if not reading then
		return fail("parse_failed", "The game took too long to read the outfit item list.", "timeout")
	end
	if not reading[1] then
		return fail("parse_failed", "Could not read the outfit item list.", reading[2])
	end
	local read = reading[2]
	for _, warning in ipairs(read.warnings) do logWarn(warning) end
	for _, numberId in ipairs(read.ids) do table.insert(outfitIds, numberId) end
	local knownNames = read.names
	if generation ~= searchGeneration then return { ok = false, state = "cancelled", error = "The panel was closed." } end
	table.sort(outfitIds)

	heading.Text = tostring(outfit.Name or "Community outfit")
	local rig = tostring(outfit.RigType or "R6")
	local date = tonumber(outfit.Created) and os.date("%m/%d/%Y", tonumber(outfit.Created)) or ""
	local function setMetadata(creatorText)
		metadata.Text = string.format("%s  ·  %s  ·  %d item%s  ·  by %s%s", displayCode, rig, #outfitIds,
			#outfitIds == 1 and "" or "s", creatorText, date ~= "" and ("  ·  " .. date) or "")
	end
	local creatorId = tonumber(outfit.Creator)
	setMetadata(creatorId and (usernameCache[creatorId] or ("user " .. creatorId)) or tostring(outfit.Creator or "Unknown creator"))
	if creatorId and not usernameCache[creatorId] and not fromBridge then
		task.spawn(function()
			local name = resolveCreatorName(creatorId)
			if name and generation == searchGeneration then setMetadata(name) end
		end)
	elseif creatorId and fromBridge then
		local name = resolveCreatorName(creatorId) -- the Mac page shows it, so wait for it here
		if name and generation == searchGeneration then setMetadata(name) end
	end

	local color = showAppearance(outfit.Items)
	resetPrices(#outfitIds)
	for index, id in ipairs(outfitIds) do
		makeItemRow(index, id, knownNames[id], generation)
	end
	local seconds = os.clock() - started
	logInfo(string.format("Loaded %s: %d items, rig %s, in %.1fs", displayCode, #outfitIds, rig, seconds))
	if #outfitIds == 0 then
		setStatus("Outfit found, but it has no catalog items (body colors and scales only).", "good")
	else
		setStatus("Loaded " .. #outfitIds .. " items. Click an ID to copy it, right-click for its catalog link.", "good")
	end

	-- Result for the Mac. IDs and times are strings so JSON never rounds or reformats them.
	local items = outfit.Items
	local assets, names = {}, {}
	for _, id in ipairs(outfitIds) do
		table.insert(assets, tostring(id))
		if knownNames[id] then names[tostring(id)] = tostring(knownNames[id]) end
	end
	local result = {
		ok = true,
		code = displayCode,
		name = heading.Text,
		rigType = rig,
		created = outfit.Created ~= nil and tostring(outfit.Created) or nil,
		assets = assets,
		knownNames = names,
		bodyScale = {
			height = tonumber(items.HeightScale) or 1, width = tonumber(items.WidthScale) or 1,
			depth = tonumber(items.DepthScale) or 1, head = tonumber(items.HeadScale) or 1,
			bodyType = tonumber(items.BodyTypeScale) or 0, proportion = tonumber(items.ProportionScale) or 0,
		},
		seconds = seconds,
	}
	if creatorId then
		local name = usernameCache[creatorId]
		result.creator = { id = tostring(creatorId), name = name and string.sub(name, 2) or nil }
	end
	if color then
		local r, g, b = math.round(color.R * 255), math.round(color.G * 255), math.round(color.B * 255)
		result.bodyColor = { rgb = string.format("%d,%d,%d", r, g, b), hex = string.format("#%02x%02x%02x", r, g, b) }
	end
	return result
end

-- One lookup at a time. Errors are logged with a traceback instead of disappearing.
local function lookup(rawCode, fromBridge)
	if busy then
		setStatus("A lookup is already running.", nil)
		return { ok = false, state = "busy", error = "The panel is busy with another lookup." }
	end
	busy = true
	searchButton.Text = "Looking..."
	local ok, result = xpcall(runLookup, debug.traceback, rawCode, fromBridge)
	busy = false
	searchButton.Text = "Look up"
	if not ok then
		logError("Lookup crashed: " .. tostring(result))
		setStatus("Something broke during the lookup. Click Copy logs and send them over.", "error")
		return { ok = false, state = "crashed", error = "The panel script crashed during the lookup (see the logs)." }
	end
	return result
end

local function copyIds(mode, sourceButton)
	if #outfitIds == 0 then
		setStatus("Look up an outfit first.", "error")
		return
	end
	local ids = {}
	for _, id in ipairs(outfitIds) do table.insert(ids, tostring(id)) end
	local ok
	if mode == "studio" then
		local lines = {}
		for _, id in ipairs(ids) do table.insert(lines, "\t" .. id .. ",") end
		ok = copyText("-- Outfit " .. lastCode .. "\nlocal assetIds = {\n" .. table.concat(lines, "\n") .. "\n}",
			"Copied Studio script")
	elseif mode == "lines" then
		ok = copyText(table.concat(ids, "\n"), "Copied one ID per line")
	elseif mode == "links" then
		local links = {}
		for _, id in ipairs(outfitIds) do table.insert(links, catalogLink(id)) end
		ok = copyText(table.concat(links, "\n"), "Copied " .. #links .. " catalog links")
	else
		ok = copyText(table.concat(ids, ", "), "Copied all " .. #ids .. " IDs")
	end
	if ok then flash(sourceButton, "Copied!") end
end

searchButton.MouseButton1Click:Connect(function() lookup(codeBox.Text) end)
codeBox.FocusLost:Connect(function(enterPressed)
	if enterPressed then lookup(codeBox.Text) end
end)
copyAllButton.MouseButton1Click:Connect(guarded("Copy all IDs", function() copyIds("all", copyAllButton) end))
copyLinesButton.MouseButton1Click:Connect(guarded("Copy one per line", function() copyIds("lines", copyLinesButton) end))
copyStudioButton.MouseButton1Click:Connect(guarded("Copy Studio script", function() copyIds("studio", copyStudioButton) end))
copyLinksButton.MouseButton1Click:Connect(guarded("Copy links", function() copyIds("links", copyLinksButton) end))
refreshButton.MouseButton1Click:Connect(function() lookup(lastCode) end)
copyLogsButton.MouseButton1Click:Connect(function()
	if copyText(table.concat(logBuffer, "\n"), "Copied " .. #logBuffer .. " log lines") then
		flash(copyLogsButton, "Copied!")
	end
end)
closeButton.MouseButton1Click:Connect(function() gui:Destroy() end)

-- Window sizing: the size you pick with the corner grip, shrunk to fit the screen (mobile included).
local preferredSize = Vector2.new(DEFAULT_WIDTH, DEFAULT_HEIGHT)
local fullSize = UDim2.fromOffset(DEFAULT_WIDTH, DEFAULT_HEIGHT)

local resizeGrip = button(window, "◢", 22, false)
resizeGrip.AnchorPoint = Vector2.new(1, 1)
resizeGrip.Position = UDim2.new(1, -6, 1, -6)
resizeGrip.Size = UDim2.fromOffset(22, 22)
resizeGrip.TextSize = 12
resizeGrip.ZIndex = 5

local function screenSize()
	local size = gui.AbsoluteSize
	if size.X > 0 and size.Y > 0 then return size end
	local camera = workspace.CurrentCamera
	return camera and camera.ViewportSize or Vector2.new(1280, 720)
end

local function clampPosition(x, y)
	local screen = screenSize()
	local width = fullSize.X.Offset
	x = math.clamp(x, 80 - width, math.max(80 - width, screen.X - 80))
	y = math.clamp(y, 0, math.max(0, screen.Y - 50))
	return UDim2.fromOffset(x, y)
end

local function fitWindow(recenter)
	local screen = screenSize()
	local width = math.clamp(math.min(preferredSize.X, screen.X - 40), MIN_WIDTH, MAX_WIDTH)
	local height = math.clamp(math.min(preferredSize.Y, screen.Y - 40), MIN_HEIGHT, MAX_HEIGHT)
	fullSize = UDim2.fromOffset(width, height)
	window.Size = minimized and UDim2.fromOffset(width, MINIMIZED_HEIGHT) or fullSize
	if recenter then
		window.Position = clampPosition((screen.X - width) / 2, (screen.Y - height) / 2)
	else
		window.Position = clampPosition(window.Position.X.Offset, window.Position.Y.Offset)
	end
end
fitWindow(true)
track(gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() fitWindow(false) end))

minimizeButton.MouseButton1Click:Connect(function()
	minimized = not minimized
	for _, child in ipairs(window:GetChildren()) do
		if child ~= header and child:IsA("GuiObject") then child.Visible = not minimized end
	end
	window.Size = minimized and UDim2.fromOffset(fullSize.X.Offset, MINIMIZED_HEIGHT) or fullSize
	minimizeButton.Text = minimized and "+" or "—"
end)

-- Drag by holding the title bar; Right Shift hides or shows the panel.
local dragging = false
local dragInput
local dragStart
local startPosition
header.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = true
		dragStart = input.Position
		startPosition = window.Position
		input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End then dragging = false end
		end)
	end
end)
header.InputChanged:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
		dragInput = input
	end
end)
track(UserInputService.InputChanged:Connect(function(input)
	if dragging and input == dragInput then
		local delta = input.Position - dragStart
		window.Position = clampPosition(startPosition.X.Offset + delta.X, startPosition.Y.Offset + delta.Y)
	end
end))

-- Resize by dragging the bottom-right grip. The window grows from its top-left corner.
local resizing = false
local resizeInput
local resizeStart
local resizeStartSize
resizeGrip.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		resizing = true
		resizeStart = input.Position
		resizeStartSize = window.AbsoluteSize
		input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End then resizing = false end
		end)
	end
end)
resizeGrip.InputChanged:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
		resizeInput = input
	end
end)
track(UserInputService.InputChanged:Connect(function(input)
	if not resizing or input ~= resizeInput or minimized then return end
	local delta = input.Position - resizeStart
	preferredSize = Vector2.new(
		math.clamp(resizeStartSize.X + delta.X, MIN_WIDTH, MAX_WIDTH),
		math.clamp(resizeStartSize.Y + delta.Y, MIN_HEIGHT, MAX_HEIGHT))
	fitWindow(false)
end))

track(UserInputService.InputBegan:Connect(function(input, processed)
	if not processed and input.KeyCode == Enum.KeyCode.RightShift then window.Visible = not window.Visible end
end))
-- Light mode: when the Mac app started this panel, nobody watches the game, so the 3D world isn't
-- drawn and the frame rate is capped. BlueStacks then uses far less CPU and GPU. The panel still shows.
local lightMode = false
local savedQuality
local function setLightMode(on)
	if lightMode == on then return end
	lightMode = on
	local ok, err = pcall(function() RunService:Set3dRenderingEnabled(not on) end)
	if not ok then logWarn("Couldn't switch 3D rendering: " .. tostring(err)) end
	local capped = type(setfpscap) == "function" and pcall(setfpscap, on and LIGHT_MODE_FPS or 60)
	-- Lowest graphics quality too (the user's own setting comes back when the panel closes).
	local qualityOk = pcall(function()
		local gameSettings = UserSettings():GetService("UserGameSettings")
		if on then
			savedQuality = gameSettings.SavedQualityLevel
			gameSettings.SavedQualityLevel = Enum.SavedQualitySetting.QualityLevel1
		elseif savedQuality then
			gameSettings.SavedQualityLevel = savedQuality
		end
	end)
	logInfo(on and string.format("Light mode on: no 3D, FPS cap %s, graphics 1 %s", capped and LIGHT_MODE_FPS or "not available",
		qualityOk and "set" or "not set") or "Light mode off")
end
if autoStarted then setLightMode(true) end

gui.Destroying:Connect(function()
	logInfo("Panel closed")
	setLightMode(false)
	searchGeneration += 1 -- stops pending row updates
	for _, connection in ipairs(connections) do connection:Disconnect() end
end)

-- Roblox kicks idle players after 20 minutes. When it reports us idle, send a tiny virtual click.
track(LocalPlayer.Idled:Connect(function(idleSeconds)
	local ok, err = pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
	if ok then
		logInfo(string.format("Kept the session alive (idle %d min)", math.floor((tonumber(idleSeconds) or 0) / 60)))
	else
		logWarn("Anti-idle click failed: " .. tostring(err))
	end
end))

-- If Roblox disconnects us anyway, stop taking jobs and tell the Mac (heartbeat "kicked") so it can rejoin.
local kicked = false
local function checkKicked()
	local ok, message = pcall(function() return GuiService:GetErrorMessage() end)
	if kicked or not ok or type(message) ~= "string" or message == "" then return end
	kicked = true
	ready = false
	logWarn("Disconnected by Roblox: " .. message)
	setStatus("Disconnected: " .. message, "error")
end
track(GuiService.ErrorMessageChanged:Connect(checkKicked))

-- Mac bridge ----------------------------------------------------------------
-- Roblox blocks HTTP to local addresses, so the Mac talks to this panel through files in the
-- executor workspace (it reads and writes them over BlueStacks' adb):
--   job.json (Mac -> here), result.json (here -> Mac), heartbeat.json (here -> Mac),
--   mac.txt (a counter the Mac bumps while it is watching), log.txt (this panel's log).
local macText, macTone, relayText, relayTone = "Mac: waiting", nil, nil, nil
local function renderBridge()
	bridgeLabel.Text = "● " .. macText .. (relayText and ("  ·  Relay: " .. relayText) or "")
	local tone = (macTone == "good" or relayTone == "good") and "good"
		or (macTone == "error" or relayTone == "error") and "error" or nil
	bridgeLabel.TextColor3 = tone == "good" and c.good or tone == "error" and c.bad or c.muted
end

local function setBridge(text, tone)
	macText, macTone = text, tone
	renderBridge()
end

local function setRelay(text, tone)
	relayText, relayTone = text, tone
	renderBridge()
end

local function readFile(path)
	local ok, exists = pcall(isfile, path)
	if not ok or not exists then return nil end
	local readOk, text = pcall(readfile, path)
	return readOk and text or nil
end

local jobRunning = false
local lastJobId

-- One lookup asked for by the Mac or the relay. Waits for a lookup typed in the panel to finish first.
local function runJob(code, who)
	local waitStarted = os.clock()
	while (busy or jobRunning) and os.clock() - waitStarted < JOB_BUSY_WAIT do task.wait(0.1) end
	if busy or jobRunning then
		return { ok = false, state = "busy", error = "The panel is busy with another lookup." }
	end
	jobRunning = true
	local ok, result = xpcall(lookup, debug.traceback, code, true)
	jobRunning = false
	if not ok then
		logError(who .. " job crashed: " .. tostring(result))
		result = { ok = false, state = "crashed", error = "The panel script crashed (see the logs)." }
	end
	return result
end

local function handleJob(job)
	local code = tostring(job.code or "")
	local jobId = tostring(job.id or "")
	logInfo("Mac asked for " .. code .. " (job " .. jobId .. ")")
	setBridge("Mac: looking up " .. code, "good")
	local result = runJob(code, "Mac")
	jobRunning = true -- until the result file is written
	result.jobId = jobId
	local encodeOk, encoded = pcall(function() return HttpService:JSONEncode(result) end)
	if not encodeOk then
		logError("Couldn't encode the result for job " .. jobId .. ": " .. tostring(encoded))
		encoded = HttpService:JSONEncode({ ok = false, state = "crashed", error = "Couldn't encode the result.", jobId = jobId })
	end
	local writeOk, writeError = pcall(writefile, BRIDGE_RESULT, encoded)
	if writeOk then
		logInfo("Wrote " .. code .. " for the Mac (" .. (result.ok and "ok" or tostring(result.state)) .. ")")
	else
		logError("Writing the result file failed: " .. tostring(writeError))
	end
	jobRunning = false
end

local function bridgeLoop()
	if not BRIDGE_ENABLED then return end
	if not (type(writefile) == "function" and type(readfile) == "function" and type(isfile) == "function") then
		logWarn("This executor can't read and write files, so the Mac bridge is off")
		setBridge("Mac: no file access", "error")
		return
	end
	local seq = 0
	local lastMacValue
	local lastMacChange = os.clock()
	local macConnected = false
	local heartbeatFailed = false
	setBridge("Mac: waiting", nil)
	while gui.Parent do
		seq += 1
		local hbOk, hbError = pcall(function()
			writefile(BRIDGE_HEARTBEAT, HttpService:JSONEncode({
				seq = seq,
				version = SCRIPT_VERSION,
				executor = executorName(),
				placeId = tostring(game.PlaceId),
				ready = ready and not kicked,
				busy = busy or jobRunning,
				kicked = kicked,
			}))
		end)
		if not hbOk and not heartbeatFailed then logError("Writing the heartbeat file failed: " .. tostring(hbError)) end
		heartbeatFailed = not hbOk

		-- The Mac bumps mac.txt every ~0.6s while it watches; a change means it is there.
		local macValue = readFile(BRIDGE_MAC)
		if macValue and macValue ~= lastMacValue then
			lastMacValue = macValue
			lastMacChange = os.clock()
		end
		local nowConnected = os.clock() - lastMacChange < 5
		if autoStarted and os.clock() - lastMacChange > MAC_GONE_SECONDS then
			logInfo("The Mac app was closed, so the panel is closing too")
			gui:Destroy()
			break
		end
		if nowConnected ~= macConnected then
			macConnected = nowConnected
			if macConnected then logInfo("The Mac is watching the bridge files") else logWarn("The Mac stopped watching the bridge files") end
		end
		if not jobRunning then setBridge(macConnected and "Mac: connected" or "Mac: waiting", macConnected and "good" or nil) end

		local jobText = readFile(BRIDGE_JOB)
		if jobText and not jobRunning and not busy then
			local decodeOk, job = pcall(function() return HttpService:JSONDecode(jobText) end)
			if decodeOk and type(job) == "table" and job.id ~= nil and tostring(job.id) ~= lastJobId then
				lastJobId = tostring(job.id)
				task.spawn(handleJob, job)
			elseif not decodeOk then
				logWarn("Couldn't read the job file: " .. string.sub(jobText, 1, 120))
			end
		end
		task.wait(BRIDGE_TICK_SECONDS)
	end
end

-- Relay ---------------------------------------------------------------------
-- A WebSocket to the CAC relay (public; Roblox blocks private addresses). The relay sends
-- {type="job", id, code}; we answer {type="result", id, result}. The WebSocket callbacks only
-- record what arrived: all panel updates and lookups happen on this loop's own thread.
local function readRelayConfig()
	local text = readFile(RELAY_CONFIG)
	if not text then return nil end
	local ok, config = pcall(function() return HttpService:JSONDecode(text) end)
	if ok and type(config) == "table" and type(config.url) == "string" and type(config.token) == "string" then
		return config
	end
	logWarn(RELAY_CONFIG .. " needs a url and a token, so the relay is off")
	return nil
end

local function relayLoop()
	local config = readRelayConfig()
	if not config then return end
	local socketApi = WebSocket or (syn and syn.websocket)
	local connect = socketApi and (socketApi.connect or socketApi.Connect)
	if not connect then
		logWarn("This executor has no WebSocket, so the relay is off")
		setRelay("no WebSocket", "error")
		return
	end
	local failures = 0
	while gui.Parent do
		setRelay("connecting", nil)
		local ok, ws = pcall(connect, config.url)
		local welcomed = false
		if ok and ws then
			local state = { open = true, welcomed = false, bye = nil, lastPong = os.clock(), jobs = {} }
			ws.OnMessage:Connect(function(raw)
				local decodeOk, msg = pcall(function() return HttpService:JSONDecode(raw) end)
				if not decodeOk or type(msg) ~= "table" then return end
				if msg.type == "pong" then
					state.lastPong = os.clock()
				elseif msg.type == "welcome" then
					state.welcomed = true
				elseif msg.type == "job" and msg.id ~= nil and msg.code ~= nil then
					table.insert(state.jobs, { id = tostring(msg.id), code = tostring(msg.code) })
				elseif msg.type == "bye" then
					state.bye = tostring(msg.error or "no reason")
					state.open = false
				end
			end)
			ws.OnClose:Connect(function() state.open = false end)
			local function send(message)
				local sendOk, sendError = pcall(function() ws:Send(HttpService:JSONEncode(message)) end)
				if not sendOk then logWarn("Relay send failed: " .. tostring(sendError)) end
				return sendOk
			end
			send({ type = "hello", role = "panel", token = config.token, executor = executorName(), version = SCRIPT_VERSION })
			local lastPing = os.clock()
			while state.open and gui.Parent do
				if state.welcomed and not welcomed then
					welcomed = true
					failures = 0
					logInfo("Connected to the relay")
					setRelay("connected", "good")
				end
				local job = table.remove(state.jobs, 1)
				if job then
					logInfo("Relay asked for " .. job.code)
					setRelay("looking up " .. job.code, "good")
					local result = runJob(job.code, "Relay")
					send({ type = "result", id = job.id, result = result })
					logInfo("Sent " .. job.code .. " to the relay (" .. (result.ok and "ok" or tostring(result.state)) .. ")")
					setRelay("connected", "good")
				end
				if os.clock() - lastPing > RELAY_PING_SECONDS then
					lastPing = os.clock()
					send({ type = "ping" })
				end
				if os.clock() - state.lastPong > RELAY_SILENT_SECONDS then
					logWarn("The relay stopped answering pings")
					break
				end
				task.wait(0.05)
			end
			pcall(function() ws:Close() end)
			if state.bye then logWarn("The relay sent us away: " .. state.bye) end
			if welcomed then logWarn("Lost the relay connection") end
		else
			logWarn("Couldn't connect to the relay: " .. tostring(ws))
		end
		if not gui.Parent then break end
		if not welcomed then failures += 1 end
		local delay = RELAY_BACKOFF[math.min(math.max(failures, 1), #RELAY_BACKOFF)]
		setRelay("retry in " .. delay .. "s", "error")
		task.wait(delay)
	end
end

-- Connect to the game's lookup without freezing the panel if this isn't the right game.
task.spawn(function()
	local events = ReplicatedStorage:WaitForChild("Events", SETUP_TIMEOUT)
	remote = events and events:WaitForChild("CommunityOutfitsRemote", SETUP_TIMEOUT)
	local function requireModule(name)
		local module = ReplicatedStorage:WaitForChild(name, SETUP_TIMEOUT)
		if not module then
			logWarn("ReplicatedStorage." .. name .. " not found")
			return nil
		end
		local ok, result = pcall(require, module)
		if not ok then logWarn("require(" .. name .. ") failed: " .. tostring(result)) end
		return ok and result or nil
	end
	if not remote then logWarn("ReplicatedStorage.Events.CommunityOutfitsRemote not found") end
	serialization = requireModule("OutfitSerializationFunctions")
	catalog = requireModule("CatalogModule")
	if not gui.Parent then return end
	if remote and serialization and catalog then
		ready = true
		logInfo("Found the game's outfit lookup")
		setStatus("Type a code and press Enter or click Look up.")
	else
		setupError = "This game's outfit lookup was not found. Run this in the CAC game."
		logError(setupError)
		setStatus(setupError, "error")
	end
end)

task.spawn(function()
	local ok, err = xpcall(bridgeLoop, debug.traceback)
	if not ok then
		logError("Mac bridge crashed: " .. tostring(err))
		setBridge("Mac: crashed", "error")
	end
end)

task.spawn(function()
	local ok, err = xpcall(relayLoop, debug.traceback)
	if not ok then
		logError("Relay loop crashed: " .. tostring(err))
		setRelay("crashed", "error")
	end
end)
