-- AssetStatsCute.lua
-- Run through a client executor after putting this file in your raw GitHub repo.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LocalPlayer = Players.LocalPlayer

local function findUiParent()
	if type(gethui) == "function" then
		local ok, result = pcall(gethui)
		if ok and result then return result end
	end
	local ok, result = pcall(function()
		return game:GetService("CoreGui")
	end)
	if ok and result then return result end
	return LocalPlayer:WaitForChild("PlayerGui")
end

local old = findUiParent():FindFirstChild("AssetStatsCute")
if old then old:Destroy() end

local theme = {
	background = Color3.fromRGB(24, 21, 29),
	panel = Color3.fromRGB(31, 27, 38),
	row = Color3.fromRGB(38, 33, 46),
	stroke = Color3.fromRGB(65, 55, 75),
	text = Color3.fromRGB(246, 239, 249),
	muted = Color3.fromRGB(177, 164, 188),
	pink = Color3.fromRGB(245, 160, 202),
	purple = Color3.fromRGB(184, 157, 241),
}

local function make(className, props, parent)
	local object = Instance.new(className)
	for key, value in pairs(props) do object[key] = value end
	object.Parent = parent
	return object
end

local function round(parent, radius)
	make("UICorner", { CornerRadius = UDim.new(0, radius or 12) }, parent)
end

local gui = make("ScreenGui", {
	Name = "AssetStatsCute",
	ResetOnSpawn = false,
	DisplayOrder = 999,
}, findUiParent())

local window = make("Frame", {
	Name = "Window",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(790, 520),
	BackgroundColor3 = theme.background,
	BorderSizePixel = 0,
}, gui)
round(window, 16)
make("UIStroke", { Color = theme.stroke, Thickness = 1 }, window)
make("UISizeConstraint", { MinSize = Vector2.new(500, 360), MaxSize = Vector2.new(900, 680) }, window)

local header = make("Frame", {
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(22, 16),
	Size = UDim2.new(1, -44, 0, 52),
}, window)
local title = make("TextLabel", {
	BackgroundTransparency = 1,
	Size = UDim2.new(1, -90, 0, 25),
	Font = Enum.Font.GothamBold,
	Text = "little asset nook  ♡",
	TextColor3 = theme.text,
	TextSize = 19,
	TextXAlignment = Enum.TextXAlignment.Left,
}, header)
make("TextLabel", {
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(1, 27),
	Size = UDim2.new(1, -90, 0, 19),
	Font = Enum.Font.Gotham,
	Text = "codes from the game's asset stats",
	TextColor3 = theme.muted,
	TextSize = 12,
	TextXAlignment = Enum.TextXAlignment.Left,
}, header)

local function button(parent, text, width, accent)
	local item = make("TextButton", {
		AutoButtonColor = false,
		Size = UDim2.fromOffset(width, 32),
		BackgroundColor3 = accent and theme.pink or theme.panel,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamSemibold,
		Text = text,
		TextColor3 = accent and theme.background or theme.text,
		TextSize = 11,
	}, parent)
	round(item, 9)
	if not accent then make("UIStroke", { Color = theme.stroke, Thickness = 1 }, item) end
	item.MouseEnter:Connect(function()
		TweenService:Create(item, TweenInfo.new(0.12), { BackgroundColor3 = accent and Color3.fromRGB(255, 190, 218) or theme.row }):Play()
	end)
	item.MouseLeave:Connect(function()
		TweenService:Create(item, TweenInfo.new(0.12), { BackgroundColor3 = accent and theme.pink or theme.panel }):Play()
	end)
	return item
end

local actions = make("Frame", {
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(22, 78),
	Size = UDim2.new(1, -44, 0, 36),
}, window)
local actionLayout = make("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	Padding = UDim.new(0, 8),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, actions)
local copyAll = button(actions, "Copy all IDs", 104, true)
local copyLines = button(actions, "One per line", 108, false)
local copyStudio = button(actions, "Studio table", 104, false)
local refresh = button(actions, "Refresh", 78, false)

local search = make("TextBox", {
	ClearTextOnFocus = false,
	PlaceholderText = "search codes...",
	PlaceholderColor3 = theme.muted,
	Text = "",
	Position = UDim2.new(1, -185, 0, 0),
	Size = UDim2.fromOffset(185, 32),
	BackgroundColor3 = theme.panel,
	BorderSizePixel = 0,
	Font = Enum.Font.Gotham,
	TextColor3 = theme.text,
	TextSize = 12,
	TextXAlignment = Enum.TextXAlignment.Left,
}, actions)
round(search, 9)
make("UIPadding", { PaddingLeft = UDim.new(0, 11), PaddingRight = UDim.new(0, 8) }, search)
make("UIStroke", { Color = theme.stroke, Thickness = 1 }, search)

local status = make("TextLabel", {
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(23, 120),
	Size = UDim2.new(1, -46, 0, 22),
	Font = Enum.Font.Gotham,
	Text = "Connecting to asset stats...",
	TextColor3 = theme.muted,
	TextSize = 11,
	TextXAlignment = Enum.TextXAlignment.Left,
}, window)

local list = make("ScrollingFrame", {
	Position = UDim2.fromOffset(22, 148),
	Size = UDim2.new(1, -44, 1, -170),
	BackgroundColor3 = theme.panel,
	BorderSizePixel = 0,
	ScrollBarThickness = 5,
	ScrollBarImageColor3 = theme.purple,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, window)
round(list, 12)
make("UIPadding", {
	PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8),
	PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8),
}, list)
make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, list)

local assets = {}
local rendered = {}
local query = ""
local toastUntil = 0

local function copyText(value, message)
	local copier = setclipboard or toclipboard or writeclipboard
	if type(copier) == "function" then
		local ok = pcall(copier, value)
		status.Text = ok and message or "Clipboard copy failed in this executor."
	else
		status.Text = "This executor has no clipboard function."
	end
	toastUntil = os.clock() + 2.5
end

local function category(id)
	if string.match(id, "^cat_song_") then return "SONG" end
	if string.match(id, "^cat_anim_") then return "ANIMATION" end
	return "ASSET"
end

local function counts(value)
	if type(value) ~= "table" then return { 0, 0, 0, 0 } end
	return {
		type(value[1]) == "number" and value[1] or 0,
		type(value[2]) == "number" and value[2] or 0,
		type(value[3]) == "number" and value[3] or 0,
		type(value[4]) == "number" and value[4] or 0,
	}
end

local function clearRows()
	for _, row in ipairs(rendered) do row:Destroy() end
	table.clear(rendered)
end

local function render()
	clearRows()
	local ids = {}
	for id in pairs(assets) do
		if type(id) == "string" and string.find(string.lower(id), query, 1, true) then
			table.insert(ids, id)
		end
	end
	table.sort(ids, function(a, b)
		local ca, cb = counts(assets[a]), counts(assets[b])
		local sa, sb = ca[1] + ca[2] + ca[3] + ca[4], cb[1] + cb[2] + cb[3] + cb[4]
		return sa == sb and a < b or sa > sb
	end)
	for index, id in ipairs(ids) do
		local tally = counts(assets[id])
		local row = make("Frame", {
			LayoutOrder = index,
			Size = UDim2.new(1, -4, 0, 56),
			BackgroundColor3 = theme.row,
			BorderSizePixel = 0,
		}, list)
		round(row, 10)
		table.insert(rendered, row)
		make("TextLabel", {
			BackgroundColor3 = string.find(id, "^cat_song_") and Color3.fromRGB(94, 65, 103) or Color3.fromRGB(71, 66, 104),
			Position = UDim2.fromOffset(9, 10), Size = UDim2.fromOffset(82, 17),
			Font = Enum.Font.GothamBold, Text = category(id), TextColor3 = theme.text, TextSize = 9,
		}, row)
		local code = make("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(101, 6),
			Size = UDim2.new(1, -230, 0, 22),
			Font = Enum.Font.Code, Text = id, TextColor3 = theme.text, TextSize = 12,
			TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		}, row)
		local metrics = make("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(101, 30),
			Size = UDim2.new(1, -112, 0, 16),
			Font = Enum.Font.Gotham,
			Text = string.format("saves %d   equips %d   plays %d   tries %d", tally[1], tally[2], tally[3], tally[4]),
			TextColor3 = theme.muted, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left,
		}, row)
		local copy = button(row, "Copy", 58, false)
		copy.AnchorPoint = Vector2.new(1, 0.5)
		copy.Position = UDim2.new(1, -9, 0.5, 0)
		copy.MouseButton1Click:Connect(function() copyText(id, "Copied " .. id) end)
	end
	status.Text = string.format("%d codes  ·  sorted by activity", #ids)
end

local function adopt(payload)
	if type(payload) ~= "table" or type(payload.assets) ~= "table" then return end
	assets = payload.assets
	render()
	local at = tonumber(payload.at)
	if at then
		status.Text = string.format("%d codes  ·  updated %s", #assets, os.date("%b %d, %I:%M %p", at))
	end
end

search:GetPropertyChangedSignal("Text"):Connect(function()
	query = string.lower(search.Text)
	render()
end)

local packageIndex = ReplicatedStorage:WaitForChild("EmoteBuilder"):WaitForChild("Packages"):WaitForChild("_Index")
local networkPackage = packageIndex:WaitForChild("maximumadhd_network@1.2.2"):WaitForChild("network")
local remotes = require(networkPackage:WaitForChild("Remotes"))

local remoteConnection = remotes.Reliable.OnClientEvent:Connect(function(eventName, payload)
	if eventName == "CAC_AssetStatsUpdated" then adopt(payload) end
end)

local function fetchStats()
	refresh.Text = "Loading..."
	local ok, result = pcall(function()
		return remotes.RemoteFunction:InvokeServer("CAC_GetAssetStats")
	end)
	refresh.Text = "Refresh"
	if ok then
		adopt(result)
	else
		status.Text = "Couldn't fetch stats. Press Refresh to try again."
	end
end

copyAll.MouseButton1Click:Connect(function()
	local ids = {}
	for id in pairs(assets) do if type(id) == "string" then table.insert(ids, id) end end
	table.sort(ids)
	copyText(table.concat(ids, " "), "Copied " .. #ids .. " IDs")
end)
copyLines.MouseButton1Click:Connect(function()
	local ids = {}
	for id in pairs(assets) do if type(id) == "string" then table.insert(ids, id) end end
	table.sort(ids)
	copyText(table.concat(ids, "\n"), "Copied one ID per line")
end)
copyStudio.MouseButton1Click:Connect(function()
	local ids = {}
	for id in pairs(assets) do if type(id) == "string" then table.insert(ids, id) end end
	table.sort(ids)
	local quoted = {}
	for _, id in ipairs(ids) do table.insert(quoted, string.format("\t%q,", id)) end
	copyText("local assetCodes = {\n" .. table.concat(quoted, "\n") .. "\n}", "Copied Studio table")
end)
refresh.MouseButton1Click:Connect(fetchStats)

local minimized = false
local minButton = button(header, "—", 34, false)
minButton.AnchorPoint = Vector2.new(1, 0)
minButton.Position = UDim2.new(1, -42, 0, 2)
local closeButton = button(header, "×", 34, false)
closeButton.AnchorPoint = Vector2.new(1, 0)
closeButton.Position = UDim2.new(1, 0, 0, 2)
closeButton.MouseButton1Click:Connect(function() gui:Destroy() end)
minButton.MouseButton1Click:Connect(function()
	minimized = not minimized
	for _, child in ipairs(window:GetChildren()) do
		if child ~= header and child:IsA("GuiObject") then child.Visible = not minimized end
	end
	window.Size = minimized and UDim2.fromOffset(790, 82) or UDim2.fromOffset(790, 520)
	minButton.Text = minimized and "+" or "—"
end)

-- Drag the panel from its header.
local dragging, dragInput, dragStart, startPosition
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
	if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then dragInput = input end
end)
local dragConnection = UserInputService.InputChanged:Connect(function(input)
	if dragging and input == dragInput then
		local delta = input.Position - dragStart
		window.Position = UDim2.new(startPosition.X.Scale, startPosition.X.Offset + delta.X, startPosition.Y.Scale, startPosition.Y.Offset + delta.Y)
	end
end)
local hotkeyConnection = UserInputService.InputBegan:Connect(function(input, processed)
	if not processed and input.KeyCode == Enum.KeyCode.RightShift then window.Visible = not window.Visible end
end)

gui.Destroying:Connect(function()
	remoteConnection:Disconnect()
	dragConnection:Disconnect()
	hotkeyConnection:Disconnect()
end)

task.spawn(fetchStats)
