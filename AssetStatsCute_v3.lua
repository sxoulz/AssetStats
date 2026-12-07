-- AssetStatsCute.lua
-- Separate draggable CAC lookup overlay using the game's own outfit lookup workflow.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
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

local c = {
	bg = Color3.fromRGB(17, 15, 21),
	card = Color3.fromRGB(25, 22, 30),
	row = Color3.fromRGB(32, 29, 38),
	stroke = Color3.fromRGB(59, 52, 67),
	text = Color3.fromRGB(245, 240, 248),
	muted = Color3.fromRGB(166, 157, 177),
	purple = Color3.fromRGB(185, 125, 255),
}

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
}, parent)

local window = make("Frame", {
	Name = "Window",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(720, 590),
	BackgroundColor3 = c.bg,
	BorderSizePixel = 0,
}, gui)
round(window, 16)
make("UIStroke", { Color = c.stroke, Thickness = 1 }, window)
make("UISizeConstraint", { MinSize = Vector2.new(500, 420), MaxSize = Vector2.new(950, 820) }, window)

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
		Font = Enum.Font.GothamSemibold,
		Text = label,
		TextColor3 = accent and Color3.fromRGB(28, 20, 38) or c.text,
		TextSize = 11,
	}, parentObject)
	round(b, 9)
	if not accent then make("UIStroke", { Color = c.stroke, Thickness = 1 }, b) end
	b.MouseEnter:Connect(function()
		TweenService:Create(b, TweenInfo.new(0.12), {
			BackgroundColor3 = accent and Color3.fromRGB(202, 158, 255) or c.row,
		}):Play()
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(b, TweenInfo.new(0.12), {
			BackgroundColor3 = accent and c.purple or c.card,
		}):Play()
	end)
	return b
end

local closeButton = button(header, "×", 32, false)
closeButton.AnchorPoint = Vector2.new(1, 0)
closeButton.Position = UDim2.new(1, 0, 0, 0)
local minimizeButton = button(header, "—", 32, false)
minimizeButton.AnchorPoint = Vector2.new(1, 0)
minimizeButton.Position = UDim2.new(1, -40, 0, 0)
local resizeGrip = button(window, "◢", 24, false)
resizeGrip.AnchorPoint = Vector2.new(1, 1)
resizeGrip.Position = UDim2.new(1, -6, 1, -6)
resizeGrip.Size = UDim2.fromOffset(22, 22)
resizeGrip.TextSize = 12

local codeBox = make("TextBox", {
	ClearTextOnFocus = false,
	PlaceholderText = "Enter outfit code",
	PlaceholderColor3 = c.muted,
	Text = "F81208",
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
make("UIStroke", { Color = c.stroke, Thickness = 1 }, codeBox)
local searchButton = button(window, "Look up", 104, true)
searchButton.Position = UDim2.new(1, -130, 0, 58)

local status = make("TextLabel", {
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(27, 105),
	Size = UDim2.new(1, -54, 0, 25),
	Font = Enum.Font.Gotham,
	Text = "Type a code and click Look up.",
	TextColor3 = c.muted,
	TextSize = 11,
	TextXAlignment = Enum.TextXAlignment.Left,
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
local resultLayout = make("UIListLayout", {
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
})
local metadata = textLabel(results, {
	LayoutOrder = 2,
	Size = UDim2.new(1, 0, 0, 18),
	Text = "Search a code to see its outfit items.",
	TextColor3 = c.muted,
	TextSize = 11,
	TextXAlignment = Enum.TextXAlignment.Left,
})

local actions = make("Frame", {
	LayoutOrder = 3,
	BackgroundTransparency = 1,
	Size = UDim2.new(1, 0, 0, 36),
}, results)
make("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	Padding = UDim.new(0, 7),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, actions)
local copyAllButton = button(actions, "Copy all IDs", 103, false)
local copyLinesButton = button(actions, "Copy one per line", 120, false)
local copyStudioButton = button(actions, "Copy Studio script", 123, false)
local refreshButton = button(actions, "Refresh", 72, false)

local rowsHolder = make("Frame", {
	Name = "ItemRows",
	LayoutOrder = 4,
	BackgroundTransparency = 1,
	Size = UDim2.new(1, 0, 0, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
}, results)
make("UIListLayout", {
	Padding = UDim.new(0, 5),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, rowsHolder)
local footer = textLabel(results, {
	LayoutOrder = 5,
	Size = UDim2.new(1, 0, 0, 26),
	Text = "",
	TextColor3 = c.muted,
	TextSize = 10,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd,
})

local remote = ReplicatedStorage:WaitForChild("Events"):WaitForChild("CommunityOutfitsRemote")
local serialization = require(ReplicatedStorage:WaitForChild("OutfitSerializationFunctions"))
local catalog = require(ReplicatedStorage:WaitForChild("CatalogModule"))
local clientId
local outfitIds = {}
local lastCode = "F81208"
local searchGeneration = 0
local minimized = false
local expandedSize = Vector2.new(720, 590)

local function setStatus(message, isError)
	status.Text = message
	status.TextColor3 = isError and Color3.fromRGB(255, 151, 166) or c.muted
end

local function clearRows()
	for _, child in ipairs(rowsHolder:GetChildren()) do
		if child:IsA("GuiObject") and not child:IsA("UIListLayout") then child:Destroy() end
	end
end

local function copyText(value, message)
	local copier = setclipboard or toclipboard or writeclipboard
	if type(copier) == "function" then
		local ok = pcall(copier, value)
		setStatus(ok and message or "Clipboard copy failed in this executor.", not ok)
	else
		setStatus("This executor does not expose a clipboard function.", true)
	end
end

local function niceType(assetTypeId)
	local enumItem
	for _, candidate in ipairs(Enum.AssetType:GetEnumItems()) do
		if candidate.Value == assetTypeId then
			enumItem = candidate
			break
		end
	end
	local name = enumItem and enumItem.Name or "Asset"
	name = string.gsub(name, "(%l)(%u)", "%1 %2")
	name = string.gsub(name, "T Shirt", "T-Shirt")
	return name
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
	local typeLabel = textLabel(row, {
		Position = UDim2.fromOffset(58, 0),
		Size = UDim2.fromOffset(120, 52),
		Text = "Loading type",
		TextColor3 = c.muted,
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	local nameLabel = textLabel(row, {
		Position = UDim2.fromOffset(180, 0),
		Size = UDim2.new(1, -340, 1, 0),
		Text = knownName or "Loading item...",
		TextSize = 11,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local idButton = button(row, tostring(id), 135, false)
	idButton.AnchorPoint = Vector2.new(1, 0.5)
	idButton.Position = UDim2.new(1, -7, 0.5, 0)
	idButton.Font = Enum.Font.Code
	idButton.TextSize = 10
	idButton.MouseButton1Click:Connect(function()
		copyText(tostring(id), "Copied " .. tostring(id))
	end)

	-- Fetch display name and category only for the shown outfit items.
	task.spawn(function()
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfoAsync(id, Enum.InfoType.Asset)
		end)
		if generation ~= searchGeneration or not row.Parent then return end
		if ok and type(info) == "table" then
			nameLabel.Text = tostring(info.Name or knownName or "Avatar item")
			typeLabel.Text = niceType(info.AssetTypeId)
		else
			nameLabel.Text = knownName or "Avatar item"
			typeLabel.Text = "Avatar item"
		end
	end)
end

local function readAppearance(items)
	local colorText = "Body color"
	local rawColor = items.HeadColor or items.TorsoColor or items.HeadColor3
	if type(rawColor) == "string" then
		local r, g, b = string.match(rawColor, "^(%d+),(%d+),(%d+)$")
		if r and g and b then
			colorText = string.format("Body color %s,%s,%s (#%02x%02x%02x)", r, g, b, tonumber(r), tonumber(g), tonumber(b))
		end
	end
	local scale = string.format("Scale: height %s, width %s, depth %s, head %s, body type %s, proportion %s",
		tostring(items.HeightScale or "1"), tostring(items.WidthScale or "1"),
		tostring(items.DepthScale or "1"), tostring(items.HeadScale or "1"),
		tostring(items.BodyTypeScale or "0"), tostring(items.ProportionScale or "0"))
	return colorText .. "     " .. scale
end

local function parseCode(raw)
	local code = string.gsub(raw, "%s", "")
	if code == "" then return nil end
	if string.match(code, "^%-%d+$") then return tonumber(code) end
	return tonumber(code, 16)
end

local function lookup()
	local codeValue = parseCode(codeBox.Text)
	if not codeValue then
		setStatus("That code is not valid. Try a code like F81208.", true)
		return
	end
	lastCode = string.gsub(codeBox.Text, "%s", "")
	searchGeneration += 1
	local generation = searchGeneration
	searchButton.Text = "Looking up..."
	setStatus("Searching with the game's outfit lookup...", false)
	clearRows()
	outfitIds = {}

	local ok, outfit, responseStatus = pcall(function()
		clientId = clientId or remote:InvokeServer({ Action = "GetClientId" })
		return remote:InvokeServer({
			Action = "GetFromOutfitCode",
			OutfitCode = codeValue,
			ClientId = clientId,
		})
	end)
	searchButton.Text = "Look up"
	if generation ~= searchGeneration then return end
	if not ok then
		setStatus("Lookup failed. Try again in a moment.", true)
		return
	end
	if outfit == "OnCooldown" then
		setStatus("The game is cooling down. Wait a moment, then try again.", true)
		return
	end
	if type(outfit) ~= "table" then
		setStatus(responseStatus == 200 and "No outfit found for that code." or "Search failed. Try again later.", true)
		return
	end
	if outfit.Hidden or outfit.Banned then
		setStatus(outfit.Hidden and "This outfit was deleted by its creator." or "This outfit is unavailable.", true)
		return
	end
	if type(outfit.Items) ~= "table" then
		setStatus("The game returned outfit details without item data.", true)
		return
	end

	local descOk, description = pcall(function()
		return serialization:CreateHumanDescFromPropertyValues(outfit.Items)
	end)
	if not descOk or not description then
		setStatus("Could not read the outfit item list.", true)
		return
	end
	local idsOk, ids = pcall(function()
		return catalog:GetEquippedAssetIds(description)
	end)
	if idsOk and type(ids) == "table" then
		local seen = {}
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
	table.sort(outfitIds)

	heading.Text = tostring(outfit.Name or "Community outfit")
	local rig = tostring(outfit.RigType or "R6")
	local creator = tostring(outfit.Creator or "Unknown creator")
	if tonumber(outfit.Creator) then
		local nameOk, username = pcall(function()
			return Players:GetNameFromUserIdAsync(tonumber(outfit.Creator))
		end)
		if nameOk then creator = "@" .. username end
	end
	local date = tonumber(outfit.Created) and os.date("%m/%d/%Y", tonumber(outfit.Created)) or ""
	metadata.Text = string.format("%s  ·  %s  ·  %d items  ·  by %s%s", lastCode, rig, #outfitIds, creator,
		date ~= "" and ("  ·  " .. date) or "")
	footer.Text = readAppearance(outfit.Items)
	for index, id in ipairs(outfitIds) do
		makeItemRow(index, id, knownNames[id], generation)
	end
	setStatus("Outfit loaded in your custom panel.", false)
end

local function copyIds(mode)
	if #outfitIds == 0 then
		setStatus("Look up an outfit first.", true)
		return
	end
	local ids = {}
	for _, id in ipairs(outfitIds) do table.insert(ids, tostring(id)) end
	if mode == "studio" then
		local lines = {}
		for _, id in ipairs(ids) do table.insert(lines, "\t" .. id .. ",") end
		copyText("local assetIds = {\n" .. table.concat(lines, "\n") .. "\n}", "Copied Studio script")
	elseif mode == "lines" then
		copyText(table.concat(ids, "\n"), "Copied one ID per line")
	else
		copyText(table.concat(ids, ", "), "Copied all " .. #ids .. " IDs")
	end
end

searchButton.MouseButton1Click:Connect(lookup)
codeBox.FocusLost:Connect(function(enterPressed)
	if enterPressed then lookup() end
end)
copyAllButton.MouseButton1Click:Connect(function() copyIds("all") end)
copyLinesButton.MouseButton1Click:Connect(function() copyIds("lines") end)
copyStudioButton.MouseButton1Click:Connect(function() copyIds("studio") end)
refreshButton.MouseButton1Click:Connect(function()
	codeBox.Text = lastCode
	lookup()
end)
closeButton.MouseButton1Click:Connect(function() gui:Destroy() end)

minimizeButton.MouseButton1Click:Connect(function()
	minimized = not minimized
	for _, child in ipairs(window:GetChildren()) do
		if child ~= header and child ~= resizeGrip and child:IsA("GuiObject") then child.Visible = not minimized end
	end
	resizeGrip.Visible = not minimized
	if minimized then
		expandedSize = window.AbsoluteSize
		window.Size = UDim2.fromOffset(720, 64)
	else
		window.Size = UDim2.fromOffset(expandedSize.X, expandedSize.Y)
	end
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
local dragConnection = UserInputService.InputChanged:Connect(function(input)
	if dragging and input == dragInput then
		local delta = input.Position - dragStart
		window.Position = UDim2.new(startPosition.X.Scale, startPosition.X.Offset + delta.X,
			startPosition.Y.Scale, startPosition.Y.Offset + delta.Y)
	end
end)
local hotkeyConnection = UserInputService.InputBegan:Connect(function(input, processed)
	if not processed and input.KeyCode == Enum.KeyCode.RightShift then window.Visible = not window.Visible end
end)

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
local resizeConnection = UserInputService.InputChanged:Connect(function(input)
	if not resizing or input ~= resizeInput or minimized then return end
	local delta = input.Position - resizeStart
	local camera = workspace.CurrentCamera
	local viewport = camera and camera.ViewportSize or Vector2.new(1200, 900)
	local width = math.clamp(resizeStartSize.X + delta.X, 500, math.max(500, math.min(950, viewport.X - 30)))
	local height = math.clamp(resizeStartSize.Y + delta.Y, 420, math.max(420, math.min(820, viewport.Y - 30)))
	local widthDelta = width - window.AbsoluteSize.X
	local heightDelta = height - window.AbsoluteSize.Y
	window.Size = UDim2.fromOffset(width, height)
	window.Position = UDim2.new(window.Position.X.Scale, window.Position.X.Offset + widthDelta / 2,
		window.Position.Y.Scale, window.Position.Y.Offset + heightDelta / 2)
	expandedSize = Vector2.new(width, height)
end)
gui.Destroying:Connect(function()
	dragConnection:Disconnect()
	hotkeyConnection:Disconnect()
	resizeConnection:Disconnect()
end)
