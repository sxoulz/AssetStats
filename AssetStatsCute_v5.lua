-- AssetStatsCute.lua (v5)
-- Draggable CAC lookup overlay that uses the game's own outfit lookup remote.
-- Drag the title bar to move, the corner grip to resize. Right Shift hides/shows the panel.
-- Click an item ID to copy it, right-click it to copy its catalog link.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
local LocalPlayer = Players.LocalPlayer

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

local parent = getUiParent()
local oldGui = parent:FindFirstChild("AssetStatsCute")
if oldGui then oldGui:Destroy() end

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

local function lookup()
	if busy then return end
	if not ready then
		setStatus(setupError or "Still connecting to the game's outfit lookup...", setupError and "error" or nil)
		return
	end
	local codeValue, displayCode = parseCode(codeBox.Text)
	if not codeValue then
		setStatus("That code is not valid. Try a code like F81208.", "error")
		return
	end
	busy = true
	lastCode = displayCode
	codeBox.Text = displayCode
	searchGeneration += 1
	local generation = searchGeneration
	searchButton.Text = "Looking..."
	setStatus("Searching " .. displayCode .. " with the game's outfit lookup...")
	clearRows()
	outfitIds = {}
	resetPrices(0)
	showEmpty("Looking up " .. displayCode, "")

	local ok, outfit, responseStatus = pcall(function()
		clientId = clientId or remote:InvokeServer({ Action = "GetClientId" })
		return remote:InvokeServer({
			Action = "GetFromOutfitCode",
			OutfitCode = codeValue,
			ClientId = clientId,
		})
	end)
	busy = false
	searchButton.Text = "Look up"
	if generation ~= searchGeneration then return end

	local function fail(message)
		setStatus(message, "error")
		showEmpty("No outfit loaded", "Search a code to see its outfit items.")
	end
	if not ok then return fail("Lookup failed. Try again in a moment.") end
	if outfit == "OnCooldown" then return fail("The game is cooling down. Wait a few seconds, then try again.") end
	if type(outfit) ~= "table" then
		return fail(responseStatus == 200 and ("No outfit found for " .. displayCode .. ".") or "Search failed. Try again later.")
	end
	if outfit.Hidden then return fail("This outfit was deleted by its creator.") end
	if outfit.Banned then return fail("This outfit is unavailable.") end
	if type(outfit.Items) ~= "table" then return fail("The game returned outfit details without item data.") end

	local descOk, description = pcall(function()
		return serialization:CreateHumanDescFromPropertyValues(outfit.Items)
	end)
	if not descOk or not description then return fail("Could not read the outfit item list.") end

	local idsOk, ids = pcall(function() return catalog:GetEquippedAssetIds(description) end)
	local seen = {}
	if idsOk and type(ids) == "table" then
		for _, id in ipairs(ids) do
			local numberId = tonumber(id)
			if numberId and not seen[numberId] then
				seen[numberId] = true
				table.insert(outfitIds, numberId)
			end
		end
	end
	local knownNames = {}
	pcall(function()
		local _, details = catalog:GetOutfitItemNames(description)
		for _, detail in ipairs(details or {}) do
			if detail.AssetId then knownNames[tonumber(detail.AssetId)] = detail.Name end
		end
	end)
	description:Destroy()
	if generation ~= searchGeneration then return end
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
	if creatorId and not usernameCache[creatorId] then
		task.spawn(function()
			local nameOk, username = pcall(function() return Players:GetNameFromUserIdAsync(creatorId) end)
			if nameOk and username then
				usernameCache[creatorId] = "@" .. username
				if generation == searchGeneration then setMetadata(usernameCache[creatorId]) end
			end
		end)
	end

	showAppearance(outfit.Items)
	resetPrices(#outfitIds)
	for index, id in ipairs(outfitIds) do
		makeItemRow(index, id, knownNames[id], generation)
	end
	if #outfitIds == 0 then
		setStatus("Outfit found, but it has no catalog items (body colors and scales only).", "good")
	else
		setStatus("Loaded " .. #outfitIds .. " items. Click an ID to copy it, right-click for its catalog link.", "good")
	end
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

searchButton.MouseButton1Click:Connect(lookup)
codeBox.FocusLost:Connect(function(enterPressed)
	if enterPressed then lookup() end
end)
copyAllButton.MouseButton1Click:Connect(function() copyIds("all", copyAllButton) end)
copyLinesButton.MouseButton1Click:Connect(function() copyIds("lines", copyLinesButton) end)
copyStudioButton.MouseButton1Click:Connect(function() copyIds("studio", copyStudioButton) end)
copyLinksButton.MouseButton1Click:Connect(function() copyIds("links", copyLinksButton) end)
refreshButton.MouseButton1Click:Connect(function()
	codeBox.Text = lastCode
	lookup()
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
gui.Destroying:Connect(function()
	searchGeneration += 1 -- stops pending row updates
	for _, connection in ipairs(connections) do connection:Disconnect() end
end)

-- Connect to the game's lookup without freezing the panel if this isn't the right game.
task.spawn(function()
	local events = ReplicatedStorage:WaitForChild("Events", SETUP_TIMEOUT)
	remote = events and events:WaitForChild("CommunityOutfitsRemote", SETUP_TIMEOUT)
	local function requireModule(name)
		local module = ReplicatedStorage:WaitForChild(name, SETUP_TIMEOUT)
		if not module then return nil end
		local ok, result = pcall(require, module)
		return ok and result or nil
	end
	serialization = requireModule("OutfitSerializationFunctions")
	catalog = requireModule("CatalogModule")
	if not gui.Parent then return end
	if remote and serialization and catalog then
		ready = true
		setStatus("Type a code and press Enter or click Look up.")
	else
		setupError = "This game's outfit lookup was not found. Run this in the CAC game."
		setStatus(setupError, "error")
	end
end)
