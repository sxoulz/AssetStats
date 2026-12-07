-- AssetStatsCute.lua
-- Executor overlay that uses the game's own community outfit lookup flow.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LocalPlayer = Players.LocalPlayer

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

local colors = {
	background = Color3.fromRGB(24, 21, 29),
	panel = Color3.fromRGB(32, 28, 38),
	row = Color3.fromRGB(40, 35, 47),
	line = Color3.fromRGB(69, 59, 79),
	text = Color3.fromRGB(247, 241, 249),
	muted = Color3.fromRGB(181, 169, 190),
	pink = Color3.fromRGB(244, 164, 203),
	purple = Color3.fromRGB(190, 166, 242),
}

local function create(className, properties, parentObject)
	local object = Instance.new(className)
	for key, value in pairs(properties) do object[key] = value end
	object.Parent = parentObject
	return object
end

local function corner(object, radius)
	create("UICorner", { CornerRadius = UDim.new(0, radius) }, object)
end

local gui = create("ScreenGui", {
	Name = "AssetStatsCute",
	ResetOnSpawn = false,
	DisplayOrder = 999,
}, parent)

local window = create("Frame", {
	Name = "Window",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(790, 540),
	BackgroundColor3 = colors.background,
	BorderSizePixel = 0,
}, gui)
corner(window, 16)
create("UIStroke", { Color = colors.line, Thickness = 1 }, window)
create("UISizeConstraint", { MinSize = Vector2.new(510, 390), MaxSize = Vector2.new(900, 700) }, window)

local header = create("Frame", {
	Name = "DragHeader",
	Active = true,
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(22, 14),
	Size = UDim2.new(1, -44, 0, 52),
}, window)
create("TextLabel", {
	BackgroundTransparency = 1,
	Size = UDim2.new(1, -100, 0, 26),
	Font = Enum.Font.GothamBold,
	Text = "little outfit nook  ♡",
	TextColor3 = colors.text,
	TextSize = 19,
	TextXAlignment = Enum.TextXAlignment.Left,
}, header)
create("TextLabel", {
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(1, 27),
	Size = UDim2.new(1, -100, 0, 18),
	Font = Enum.Font.Gotham,
	Text = "search a community outfit code and copy its item IDs",
	TextColor3 = colors.muted,
	TextSize = 11,
	TextXAlignment = Enum.TextXAlignment.Left,
}, header)

local function makeButton(parentObject, label, width, accent)
	local button = create("TextButton", {
		AutoButtonColor = false,
		Size = UDim2.fromOffset(width, 32),
		BackgroundColor3 = accent and colors.pink or colors.panel,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamSemibold,
		Text = label,
		TextColor3 = accent and colors.background or colors.text,
		TextSize = 11,
	}, parentObject)
	corner(button, 9)
	if not accent then create("UIStroke", { Color = colors.line, Thickness = 1 }, button) end
	button.MouseEnter:Connect(function()
		TweenService:Create(button, TweenInfo.new(0.12), {
			BackgroundColor3 = accent and Color3.fromRGB(255, 190, 218) or colors.row,
		}):Play()
	end)
	button.MouseLeave:Connect(function()
		TweenService:Create(button, TweenInfo.new(0.12), {
			BackgroundColor3 = accent and colors.pink or colors.panel,
		}):Play()
	end)
	return button
end

local closeButton = makeButton(header, "×", 34, false)
closeButton.AnchorPoint = Vector2.new(1, 0)
closeButton.Position = UDim2.new(1, 0, 0, 0)
local minimizeButton = makeButton(header, "—", 34, false)
minimizeButton.AnchorPoint = Vector2.new(1, 0)
minimizeButton.Position = UDim2.new(1, -42, 0, 0)

local codeBox = create("TextBox", {
	Name = "OutfitCode",
	ClearTextOnFocus = false,
	PlaceholderText = "outfit code, e.g. F81208",
	PlaceholderColor3 = colors.muted,
	Text = "F81208",
	Position = UDim2.fromOffset(22, 76),
	Size = UDim2.new(1, -132, 0, 36),
	BackgroundColor3 = colors.panel,
	BorderSizePixel = 0,
	Font = Enum.Font.Gotham,
	TextColor3 = colors.text,
	TextSize = 13,
	TextXAlignment = Enum.TextXAlignment.Left,
}, window)
corner(codeBox, 10)
create("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 8) }, codeBox)
create("UIStroke", { Color = colors.line, Thickness = 1 }, codeBox)
local searchButton = makeButton(window, "Search", 94, true)
searchButton.Position = UDim2.new(1, -116, 0, 76)

local actions = create("Frame", {
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(22, 122),
	Size = UDim2.new(1, -44, 0, 34),
}, window)
create("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	Padding = UDim.new(0, 8),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, actions)
local copyAllButton = makeButton(actions, "Copy all IDs", 104, false)
local copyLinesButton = makeButton(actions, "One per line", 108, false)
local copyStudioButton = makeButton(actions, "Studio table", 104, false)
local refreshButton = makeButton(actions, "Search again", 106, false)

local status = create("TextLabel", {
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(23, 164),
	Size = UDim2.new(1, -46, 0, 34),
	Font = Enum.Font.Gotham,
	Text = "Enter a code and press Search.",
	TextColor3 = colors.muted,
	TextSize = 11,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Center,
}, window)

local list = create("ScrollingFrame", {
	Name = "Items",
	Position = UDim2.fromOffset(22, 200),
	Size = UDim2.new(1, -44, 1, -222),
	BackgroundColor3 = colors.panel,
	BorderSizePixel = 0,
	ScrollBarThickness = 5,
	ScrollBarImageColor3 = colors.purple,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, window)
corner(list, 12)
create("UIPadding", {
	PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8),
	PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8),
}, list)
create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, list)

local itemIds = {}
local itemNames = {}
local renderedRows = {}
local lastCode = codeBox.Text
local clientId
local minimized = false

local function copyText(value, successMessage)
	local copier = setclipboard or toclipboard or writeclipboard
	if type(copier) == "function" then
		local ok = pcall(copier, value)
		status.Text = ok and successMessage or "Clipboard copy failed in this executor."
	else
		status.Text = "This executor does not expose a clipboard function."
	end
end

local function clearRows()
	for _, row in ipairs(renderedRows) do row:Destroy() end
	table.clear(renderedRows)
end

local function renderItems()
	clearRows()
	for index, id in ipairs(itemIds) do
		local name = itemNames[id] or "Avatar item"
		local row = create("Frame", {
			LayoutOrder = index,
			Size = UDim2.new(1, -4, 0, 54),
			BackgroundColor3 = colors.row,
			BorderSizePixel = 0,
		}, list)
		corner(row, 10)
		table.insert(renderedRows, row)
		local icon = create("ImageLabel", {
			BackgroundColor3 = colors.panel,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(7, 6),
			Size = UDim2.fromOffset(42, 42),
			Image = "rbxthumb://type=Asset&id=" .. id .. "&w=48&h=48",
			ScaleType = Enum.ScaleType.Fit,
		}, row)
		corner(icon, 8)
		create("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(59, 7),
			Size = UDim2.new(1, -145, 0, 20),
			Font = Enum.Font.GothamSemibold,
			Text = name,
			TextColor3 = colors.text,
			TextSize = 12,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, row)
		create("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(59, 29),
			Size = UDim2.new(1, -145, 0, 16),
			Font = Enum.Font.Code,
			Text = tostring(id),
			TextColor3 = colors.muted,
			TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, row)
		local copyButton = makeButton(row, "Copy ID", 70, false)
		copyButton.AnchorPoint = Vector2.new(1, 0.5)
		copyButton.Position = UDim2.new(1, -8, 0.5, 0)
		copyButton.MouseButton1Click:Connect(function()
			copyText(tostring(id), "Copied " .. tostring(id))
		end)
	end
end

local function parseCode(raw)
	local code = string.gsub(raw, "%s", "")
	if code == "" then return nil end
	if string.match(code, "^%-%d+$") then return tonumber(code) end
	return tonumber(code, 16)
end

local function lookupOutfit()
	local numericCode = parseCode(codeBox.Text)
	if not numericCode then
		status.Text = "That does not look like an outfit code. Check it and try again."
		return
	end
	lastCode = string.gsub(codeBox.Text, "%s", "")
	searchButton.Text = "Loading..."
	status.Text = "Getting outfit details..."
	clearRows()
	itemIds = {}
	itemNames = {}

	local remote = ReplicatedStorage:WaitForChild("Events"):WaitForChild("CommunityOutfitsRemote")
	local ok, outfitOrError, httpStatus = pcall(function()
		clientId = clientId or remote:InvokeServer({ Action = "GetClientId" })
		return remote:InvokeServer({
			Action = "GetFromOutfitCode",
			OutfitCode = numericCode,
			ClientId = clientId,
		})
	end)
	searchButton.Text = "Search"
	if not ok then
		status.Text = "Lookup failed. Press Search again in a moment."
		return
	end
	if outfitOrError == "OnCooldown" then
		status.Text = "Please wait a moment before searching again."
		return
	end
	if type(outfitOrError) ~= "table" then
		status.Text = httpStatus == 200 and "No outfit found for that code." or "Search failed. Try again later."
		return
	end
	if outfitOrError.Hidden then
		status.Text = "This outfit was deleted by its creator."
		return
	end
	if outfitOrError.Banned then
		status.Text = "This outfit is unavailable."
		return
	end

	local properties = outfitOrError.Items
	if type(properties) ~= "table" then
		status.Text = "The outfit response did not contain item data."
		return
	end
	local serialization = require(ReplicatedStorage:WaitForChild("OutfitSerializationFunctions"))
	local catalog = require(ReplicatedStorage:WaitForChild("CatalogModule"))
	local descriptionOk, description = pcall(function()
		return serialization:CreateHumanDescFromPropertyValues(properties)
	end)
	if not descriptionOk or not description then
		status.Text = "Could not read the outfit item list."
		return
	end
	local idsOk, ids = pcall(function()
		return catalog:GetEquippedAssetIds(description)
	end)
	if idsOk and type(ids) == "table" then
		for _, id in ipairs(ids) do
			local numberId = tonumber(id)
			if numberId then table.insert(itemIds, numberId) end
		end
	end
	pcall(function()
		local _, details = catalog:GetOutfitItemNames(description)
		for _, detail in ipairs(details or {}) do
			if detail.AssetId then itemNames[tonumber(detail.AssetId)] = detail.Name end
		end
	end)
	description:Destroy()
	table.sort(itemIds)
	renderItems()
	local title = tostring(outfitOrError.Name or "Community outfit")
	local rig = tostring(outfitOrError.RigType or "R6")
	status.Text = string.format("%s  ·  %s  ·  %d items  ·  %s", title, rig, #itemIds, lastCode)
end

local function copyIds(format)
	local ids = {}
	for _, id in ipairs(itemIds) do table.insert(ids, tostring(id)) end
	if #ids == 0 then
		status.Text = "Search an outfit first to get its item IDs."
		return
	end
	if format == "studio" then
		local entries = {}
		for _, id in ipairs(ids) do table.insert(entries, "\t" .. id .. ",") end
		copyText("local assetIds = {\n" .. table.concat(entries, "\n") .. "\n}", "Copied Studio ID table")
	elseif format == "lines" then
		copyText(table.concat(ids, "\n"), "Copied one ID per line")
	else
		copyText(table.concat(ids, ", "), "Copied " .. #ids .. " IDs")
	end
end

searchButton.MouseButton1Click:Connect(lookupOutfit)
codeBox.FocusLost:Connect(function(enterPressed)
	if enterPressed then lookupOutfit() end
end)
copyAllButton.MouseButton1Click:Connect(function() copyIds("all") end)
copyLinesButton.MouseButton1Click:Connect(function() copyIds("lines") end)
copyStudioButton.MouseButton1Click:Connect(function() copyIds("studio") end)
refreshButton.MouseButton1Click:Connect(function()
	codeBox.Text = lastCode
	lookupOutfit()
end)

closeButton.MouseButton1Click:Connect(function() gui:Destroy() end)
minimizeButton.MouseButton1Click:Connect(function()
	minimized = not minimized
	for _, child in ipairs(window:GetChildren()) do
		if child ~= header and child:IsA("GuiObject") then child.Visible = not minimized end
	end
	window.Size = minimized and UDim2.fromOffset(790, 68) or UDim2.fromOffset(790, 540)
	minimizeButton.Text = minimized and "+" or "—"
end)

-- Drag from the header with mouse or touch.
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
local dragConnection = UserInputService.InputChanged:Connect(function(input)
	if dragging and input == dragInput then
		local delta = input.Position - dragStart
		window.Position = UDim2.new(startPosition.X.Scale, startPosition.X.Offset + delta.X,
			startPosition.Y.Scale, startPosition.Y.Offset + delta.Y)
	end
end)
local hotkeyConnection = UserInputService.InputBegan:Connect(function(input, processed)
	if not processed and input.KeyCode == Enum.KeyCode.RightShift then
		window.Visible = not window.Visible
	end
end)
local function cleanup()
	dragConnection:Disconnect()
	hotkeyConnection:Disconnect()
end
gui.Destroying:Connect(cleanup)
