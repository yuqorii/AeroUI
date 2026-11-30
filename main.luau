--[[
	FrostUI v1 - dependency-free Roblox Luau UI library.

	This is a direct Luau/Roblox translation of the "frost.cc UI" HTML/CSS
	panel: 780x505 window, top tab bar, two-column content area and the
	floating "Fov Settings" popup with sliders, dropdowns and swatches.

	Install:
	  1. Insert a ModuleScript named FrostUI into StarterPlayerScripts.
	  2. Paste this file into it.
	  3. Insert a LocalScript next to it and paste Main.client.lua into it.
	  4. Run the game.

	The ScreenGui is parented to gethui() when available, otherwise PlayerGui.
	Pass Parent = someGui to FrostUI.new() to override it.
]]

local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local TextService = game:GetService("TextService")
local Camera = game.Workspace.CurrentCamera

local Library = {}
Library.__index = Library

local Window = {}
Window.__index = Window

local Tab = {}
Tab.__index = Tab

local Container = {}
Container.__index = Container

local Popup = {}
Popup.__index = Popup

-- Forward declarations: the factory helpers are defined further down,
-- but are captured by methods defined above them.
local newContainer
local makeValuePill
local formatNumber

local connections = {}
local dragConnections = {}
local sharedEnv = (typeof(getgenv) == "function" and getgenv()) or _G
local CURRENT_KEY = "__FrostUI_CurrentLibrary__"
local CONFIG_KEY = "__FrostUI_Configs__"
local currentLibrary = sharedEnv[CURRENT_KEY]

local DEFAULT_TABS = { "Main", "Visuals", "Player", "Misc", "Settings" }

local Theme = {
	Window            = Color3.fromRGB(5, 6, 8),
	Border            = Color3.fromRGB(37, 42, 49),
	HeaderLine        = Color3.fromRGB(26, 30, 36),
	Text              = Color3.fromRGB(215, 217, 223),
	BrightText        = Color3.fromRGB(241, 243, 247),
	Label             = Color3.fromRGB(197, 201, 209),
	Muted             = Color3.fromRGB(133, 140, 152),
	ControlText       = Color3.fromRGB(216, 220, 228),
	ValueText         = Color3.fromRGB(191, 197, 207),
	TabBackground     = Color3.fromRGB(8, 10, 13),
	TabActive         = Color3.fromRGB(16, 21, 29),
	TabActiveBorder   = Color3.fromRGB(37, 43, 52),
	TabText           = Color3.fromRGB(133, 140, 152),
	TabActiveText     = Color3.fromRGB(231, 234, 240),
	Control           = Color3.fromRGB(9, 12, 16),
	ControlBorder     = Color3.fromRGB(37, 43, 51),
	Track             = Color3.fromRGB(21, 27, 35),
	TrackBorder       = Color3.fromRGB(41, 49, 58),
	Fill              = Color3.fromRGB(83, 125, 169),
	Knob              = Color3.fromRGB(220, 225, 232),
	KnobBorder        = Color3.fromRGB(138, 149, 164),
	ValueBackground   = Color3.fromRGB(8, 11, 14),
	ToggleBackground  = Color3.fromRGB(16, 21, 27),
	ToggleBorder      = Color3.fromRGB(40, 48, 58),
	ToggleKnob        = Color3.fromRGB(220, 227, 237),
	PopupBackground   = Color3.fromRGB(5, 7, 9),
	PopupBorder       = Color3.fromRGB(85, 91, 100),
	AccentBar         = Color3.fromRGB(138, 168, 203),
	DropdownPanel     = Color3.fromRGB(17, 26, 40),
	DropdownBorder    = Color3.fromRGB(40, 56, 75),
	Snow              = Color3.fromRGB(91, 107, 126),
	Swatch1           = Color3.fromRGB(87, 132, 177),
	Swatch2           = Color3.fromRGB(52, 87, 126),
	Swatch3           = Color3.fromRGB(16, 26, 41),
	Swatch4           = Color3.fromRGB(16, 19, 24),
	SwatchInset       = Color3.fromRGB(220, 225, 232),
}

local function watch(connection)
	connections[#connections + 1] = connection
	return connection
end

local function watchDrag(connection)
	dragConnections[#dragConnections + 1] = connection
	return connection
end

local function unwatchDrag(connection)
	for index, existing in ipairs(dragConnections) do
		if existing == connection then
			table.remove(dragConnections, index)
			break
		end
	end
end

local function create(className, properties, children, parent)
	local instance = Instance.new(className)
	for property, value in pairs(properties or {}) do
		instance[property] = value
	end
	for _, child in ipairs(children or {}) do
		child.Parent = instance
	end
	if parent then
		instance.Parent = parent
	end
	return instance
end

local function corner(radius)
	return create("UICorner", { CornerRadius = UDim.new(0, radius) })
end

local function stroke(color, transparency, thickness)
	return create("UIStroke", {
		Color = color,
		Transparency = transparency or 0,
		Thickness = thickness or 1,
	})
end

local function padding(left, right, top, bottom)
	return create("UIPadding", {
		PaddingLeft = UDim.new(0, left or 0),
		PaddingRight = UDim.new(0, right or 0),
		PaddingTop = UDim.new(0, top or 0),
		PaddingBottom = UDim.new(0, bottom or 0),
	})
end

local function tween(instance, properties, duration)
	duration = duration or 0.12
	if duration <= 0 or not instance.Parent then
		for key, value in pairs(properties) do
			instance[key] = value
		end
		return
	end
	local info = TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(instance, info, properties):Play()
end

local function toColor(value, fallback)
	if typeof(value) == "Color3" then
		return value
	end
	if type(value) == "string" then
		local hex = value:gsub("#", "")
		if #hex == 6 then
			local r = tonumber(hex:sub(1, 2), 16)
			local g = tonumber(hex:sub(3, 4), 16)
			local b = tonumber(hex:sub(5, 6), 16)
			if r and g and b then
				return Color3.fromRGB(r, g, b)
			end
		end
	end
	return fallback
end

local function measureText(text, size, font)
	local success, extent = pcall(function()
		return TextService:GetTextSize(tostring(text), size, font or Enum.Font.Gotham, Vector2.new(2000, 100))
	end)
	if success then
		return extent.X
	end
	return #tostring(text) * (size * 0.55)
end

local function mergeTheme(overrides)
	local result = {}
	for key, value in pairs(Theme) do
		result[key] = value
	end
	for key, value in pairs(overrides or {}) do
		if result[key] ~= nil then
			result[key] = value
		end
	end
	return result
end

local function getDefaultParent()
	local success, hui = pcall(function()
		if typeof(gethui) == "function" then
			return gethui()
		end
	end)
	if success and typeof(hui) == "Instance" then
		return hui
	end
	if not Players.LocalPlayer then
		return nil
	end
	local playerGui = Players.LocalPlayer:FindFirstChild("PlayerGui")
	if not playerGui then
		Players.LocalPlayer:WaitForChild("PlayerGui")
		playerGui = Players.LocalPlayer.PlayerGui
	end
	return playerGui
end

-- A snowflake drawn from three intersecting lines. Roblox fonts do not
-- reliably contain the U+2744 glyph, so drawing it avoids tofu boxes.
local function addSnowflake(parent, position, size, color, transparency, zIndex)
	local holder = create("Frame", {
		Name = "Snowflake",
		Position = position,
		Size = UDim2.fromOffset(size, size),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = zIndex or 1,
	}, {}, parent)

	for index = 0, 2 do
		create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(1, size),
			Rotation = index * 60,
			BackgroundColor3 = color,
			BackgroundTransparency = transparency or 0,
			BorderSizePixel = 0,
			ZIndex = zIndex or 1,
		}, { corner(1) }, holder)
	end

	return holder
end

local function addDrag(source, getFrame, getBounds)
	source.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		local frame = getFrame()
		if not frame then return end

		local startPosition = input.Position
		local startOffset = frame.Position
		local connection
		connection = watchDrag(input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End then
				connection:Disconnect()
				unwatchDrag(connection)
				return
			end

			local delta = input.Position - startPosition
			local x = startOffset.X.Offset + delta.X
			local y = startOffset.Y.Offset + delta.Y
			local bounds = getBounds and getBounds() or nil
			if bounds then
				x = math.clamp(x, bounds.MinX or 0, bounds.MaxX or x)
				y = math.clamp(y, bounds.MinY or 0, bounds.MaxY or y)
			end
			frame.Position = UDim2.fromOffset(x, y)
		end))
	end)
end

-- Connect dragging to a whole header area without swallowing button clicks.
local function enableDragForTree(root, getFrame, getBounds)
	addDrag(root, getFrame, getBounds)
	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("GuiObject") and not descendant:IsA("TextButton") then
			addDrag(descendant, getFrame, getBounds)
		end
	end
end

--------------------------------------------------------------------
-- Library
--------------------------------------------------------------------

function Library.new(options)
	if currentLibrary then
		currentLibrary:Destroy()
		currentLibrary = nil
	end

	options = options or {}
	local self = setmetatable({}, Library)
	self.Theme = mergeTheme(options.Theme)
	self.Width = options.Width or 780
	self.Height = options.Height or 505
	self.Windows = {}
	self.Elements = {}

	self.Configs = sharedEnv[CONFIG_KEY]
	if type(self.Configs) ~= "table" then
		self.Configs = {}
		sharedEnv[CONFIG_KEY] = self.Configs
	end

	local gui = create("ScreenGui", {
		Name = options.Name or "FrostUI",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = options.DisplayOrder or 100,
	})
	local parent = options.Parent or getDefaultParent()
	if parent then
		gui.Parent = parent
	end
	self.Gui = gui

	currentLibrary = self
	sharedEnv[CURRENT_KEY] = self
	return self
end

function Library:Destroy()
	if currentLibrary == self then
		currentLibrary = nil
		sharedEnv[CURRENT_KEY] = nil
	end
	for _, connection in ipairs(connections) do
		if connection and connection.Connected then
			connection:Disconnect()
		end
	end
	connections = {}
	for _, connection in ipairs(dragConnections) do
		if connection and connection.Connected then
			connection:Disconnect()
		end
	end
	dragConnections = {}
	if self.Gui then
		self.Gui:Destroy()
		self.Gui = nil
	end
	self.Windows = {}
end

function Library:RegisterElement(element, kind, title, tabName)
	self.Elements[#self.Elements + 1] = {
		Element = element,
		Kind = kind,
		Title = title or kind,
		Tab = tabName or "",
	}
	return element
end

local function configKey(entry)
	return entry.Tab .. "." .. entry.Title .. "." .. entry.Kind
end

function Library:GetConfig()
	local data = {}
	for _, entry in ipairs(self.Elements) do
		if type(entry.Element.Get) == "function" then
			local success, value = pcall(entry.Element.Get, entry.Element)
			if success then
				data[configKey(entry)] = value
			end
		end
	end
	return data
end

function Library:ApplyConfig(data)
	if type(data) ~= "table" then return end
	for _, entry in ipairs(self.Elements) do
		local value = data[configKey(entry)]
		if value ~= nil and type(entry.Element.Set) == "function" then
			pcall(entry.Element.Set, entry.Element, value, true)
		end
	end
end

function Library:CloseDropdowns(except)
	for _, window in pairs(self.Windows) do
		for _, dropdown in ipairs(window.Dropdowns or {}) do
			if dropdown ~= except and dropdown.IsOpen then
				dropdown:Close()
			end
		end
	end
end

function Library:CreateWindow(options)
	options = options or {}
	local self = self
	local theme = self.Theme
	local width = options.Width or self.Width
	local height = options.Height or self.Height
	local headerHeight = 57

	local window = setmetatable({}, Window)
	window.Library = self
	window.Theme = theme
	window.Width = width
	window.Height = height
	window.Tabs = {}
	window.Dropdowns = {}
	window.Collapsed = false

	local viewport = Camera and Camera.ViewportSize or Vector2.new(1920, 1080)

	local shadow = create("Frame", {
		Name = "Shadow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(0, 10),
		Size = UDim2.fromOffset(width, height),
		BackgroundColor3 = Color3.fromRGB(0, 0, 0),
		BackgroundTransparency = 0.65,
		BorderSizePixel = 0,
	}, { corner(15) }, self.Gui)

	local main = create("Frame", {
		Name = options.Name or "FrostWindow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = options.Position or UDim2.fromOffset(viewport.X / 2, viewport.Y / 2),
		Size = UDim2.fromOffset(width, height),
		BackgroundColor3 = theme.Window,
		BackgroundTransparency = 0.06,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, {
		corner(15),
		stroke(theme.Border, 0, 1),
		create("UIScale", { Scale = 1 }),
	}, self.Gui)

	window.Main = main
	window.Shadow = shadow
	window.Scale = main:FindFirstChildOfClass("UIScale")

	local function updateScale()
		if not Camera then return end
		local size = Camera.ViewportSize
		window.Scale.Scale = math.clamp(math.min(size.X / 1280, size.Y / 820), 0.55, 1)
		shadow.Size = main.Size
	end
	updateScale()
	if Camera then
		watch(Camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale))
	end

	----------------------------------------------------------------
	-- Header
	----------------------------------------------------------------

	local header = create("Frame", {
		Name = "Header",
		Size = UDim2.new(1, 0, 0, headerHeight),
		BackgroundColor3 = theme.Window,
		BackgroundTransparency = 0.06,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, {}, main)

	create("Frame", {
		Name = "BottomBorder",
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = theme.HeaderLine,
		BorderSizePixel = 0,
	}, {}, header)

	local brand = create("Frame", {
		Name = "Brand",
		Position = UDim2.fromOffset(20, 0),
		Size = UDim2.fromOffset(105, headerHeight),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, {}, header)

	addSnowflake(brand, UDim2.fromOffset(0, 19), 19, theme.BrightText, 0)

	create("TextLabel", {
		Name = "BrandText",
		Position = UDim2.fromOffset(28, 0),
		Size = UDim2.new(0, 90, 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamSemibold,
		Text = options.Brand or "frost.cc",
		TextColor3 = theme.BrightText,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, {}, brand)

	local nav = create("Frame", {
		Name = "Tabs",
		Position = UDim2.fromOffset(149, 7),
		Size = UDim2.fromOffset(380, 43),
		BackgroundColor3 = theme.TabBackground,
		BorderSizePixel = 0,
	}, {
		corner(9),
		stroke(theme.Border, 0, 1),
		padding(4, 4, 4, 4),
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0, 3),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	}, header)
	window.Nav = nav

	local minimize = create("TextButton", {
		Name = "Minimize",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -20, 0.5, 0),
		Size = UDim2.fromOffset(30, 30),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = "-",
		TextColor3 = Color3.fromRGB(139, 144, 152),
		TextSize = 20,
	}, {}, header)

	local tabButtons = {}
	local tabWidths = {}
	local tabOrder = {}

	local function layoutTabs()
		local total = 8
		for index, name in ipairs(tabOrder) do
			total = total + tabWidths[name] + (index > 1 and 3 or 0)
		end
		nav.Size = UDim2.fromOffset(total, 43)
	end

	local function makeTabButton(name)
		local textWidth = measureText(name, 13, Enum.Font.Gotham)
		local buttonWidth = math.max(46, math.floor(textWidth + 30))
		tabWidths[name] = buttonWidth
		table.insert(tabOrder, name)

		local button = create("TextButton", {
			Name = name .. "Tab",
			Size = UDim2.fromOffset(buttonWidth, 35),
			BackgroundColor3 = theme.TabBackground,
			BorderSizePixel = 0,
			Font = Enum.Font.Gotham,
			Text = name,
			TextColor3 = theme.TabText,
			TextSize = 13,
		}, {
			corner(6),
			stroke(theme.TabActiveBorder, 1, 1),
		}, nav)

		return button
	end

	for _, name in ipairs(options.Tabs or DEFAULT_TABS) do
		tabButtons[name] = makeTabButton(name)
	end
	layoutTabs()

	enableDragForTree(header, function() return main end, function()
		local size = main.AbsoluteSize
		return {
			MinX = size.X / 2,
			MaxX = viewport.X - size.X / 2,
			MinY = size.Y / 2,
			MaxY = viewport.Y - size.Y / 2,
		}
	end)

	----------------------------------------------------------------
	-- Content
	----------------------------------------------------------------

	local content = create("Frame", {
		Name = "Content",
		Position = UDim2.fromOffset(0, headerHeight),
		Size = UDim2.new(1, 0, 1, -headerHeight),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ClipsDescendants = false,
	}, {}, main)
	window.Content = content

	local columnHeight = height - headerHeight - 36
	local leftWidth = math.floor(width * 0.49)
	local rightWidth = math.floor(width * 0.43)

	addSnowflake(content, UDim2.fromOffset(width - 42, 100), 16, theme.Snow, 0.8, 1)
	addSnowflake(content, UDim2.fromOffset(math.floor(width * 0.57), 260), 14, theme.Snow, 0.8, 1)
	addSnowflake(content, UDim2.fromOffset(math.floor(width * 0.45), columnHeight - 29), 13, theme.Snow, 0.8, 1)

	function window:SelectTab(tab)
		for _, other in ipairs(self.Tabs) do
			local selected = other == tab
			if other.LeftContainer then
				other.LeftContainer.Frame.Visible = selected
				other.RightContainer.Frame.Visible = selected
			end
			local button = other.Button
			if button and button.Parent then
				button.BackgroundColor3 = selected and theme.TabActive or theme.TabBackground
				button.TextColor3 = selected and theme.TabActiveText or theme.TabText
				local outline = button:FindFirstChildOfClass("UIStroke")
				if outline then
					outline.Transparency = selected and 0 or 1
				end
			end
		end
		self.SelectedTab = tab
	end

	function window:AddTab(name)
		for _, existing in ipairs(self.Tabs) do
			if existing.Name == name then
				return existing
			end
		end

		local button = tabButtons[name]
		if not button then
			button = makeTabButton(name)
			tabButtons[name] = button
			layoutTabs()
		end

		local tab = setmetatable({}, Tab)
		tab.Name = name
		tab.Window = self
		tab.Theme = theme
		tab.Button = button

		local leftFrame = create("Frame", {
			Name = name .. "Left",
			Position = UDim2.fromOffset(24, 18),
			Size = UDim2.fromOffset(leftWidth, columnHeight),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Visible = false,
		}, {}, content)

		local rightFrame = create("Frame", {
			Name = name .. "Right",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -20, 0, 18),
			Size = UDim2.fromOffset(rightWidth, columnHeight),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Visible = false,
		}, {}, content)

		tab.LeftContainer = newContainer(leftFrame, theme, 18, self, false)
		tab.RightContainer = newContainer(rightFrame, theme, 16, self, false)

		function tab:Left() return self.LeftContainer end
		function tab:Right() return self.RightContainer end

		button.MouseButton1Click:Connect(function()
			self:SelectTab(tab)
		end)
		button.MouseEnter:Connect(function()
			if self.SelectedTab ~= tab then
				button.BackgroundColor3 = theme.TabActive
			end
		end)
		button.MouseLeave:Connect(function()
			if self.SelectedTab ~= tab then
				button.BackgroundColor3 = theme.TabBackground
			end
		end)

		table.insert(self.Tabs, tab)
		if #self.Tabs == 1 then
			self:SelectTab(tab)
		end
		return tab
	end

	function window:_toggleCollapse()
		self.Collapsed = not self.Collapsed
		content.Visible = not self.Collapsed
		local target = self.Collapsed and UDim2.fromOffset(width, headerHeight) or UDim2.fromOffset(width, height)
		tween(main, { Size = target }, 0.18)
		tween(shadow, { Size = target }, 0.18)
	end

	minimize.MouseButton1Click:Connect(function()
		window:_toggleCollapse()
	end)

	function window:Close()
		main.Visible = false
		shadow.Visible = false
		self.Library:CloseDropdowns()
	end

	function window:Open()
		main.Visible = true
		shadow.Visible = true
	end

	function window:Toggle()
		local visible = not main.Visible
		if visible then
			self:Open()
		else
			self:Close()
		end
		return visible
	end

	function window:Destroy()
		self.Library:CloseDropdowns()
		main:Destroy()
		shadow:Destroy()
	end

	self.Windows[main.Name] = window
	return window
end

--------------------------------------------------------------------
-- Container (column or popup body)
--------------------------------------------------------------------

newContainer = function(frame, theme, spacing, window, autoHeight)
	local self = setmetatable({}, Container)
	self.Frame = frame
	self.Theme = theme
	self.Spacing = spacing
	self.Window = window
	self.AutoHeight = autoHeight
	self.Count = 0
	self.Height = 0

	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical,
		Padding = UDim.new(0, spacing),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, {}, frame)

	return self
end

function Container:_add(instance, height)
	instance.Parent = self.Frame
	self.Count = self.Count + 1
	instance.LayoutOrder = self.Count

	if self.AutoHeight then
		self.Height = self.Height + height + (self.Count > 1 and self.Spacing or 0)
		self.Frame.Size = UDim2.fromOffset(self.Frame.Size.X.Offset, self.Height)
		if self.OnResize then
			self.OnResize(self.Height)
		end
	end
	return instance
end

function Container:_register(element, kind, options)
	local window = self.Window
	local library = window and window.Library
	if library then
		library:RegisterElement(element, kind, options.Title, window.SelectedTab and window.SelectedTab.Name or "Popup")
	end
	return element
end

function Container:Label(text, options)
	options = options or {}
	local height = options.Height or 20
	local label = create("TextLabel", {
		Size = UDim2.new(1, 0, 0, height),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = tostring(text),
		TextColor3 = options.Color or self.Theme.Label,
		TextSize = options.TextSize or 13,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = options.Wrapped == true,
	})
	return self:_add(label, height)
end

function Container:Status(text, options)
	options = options or {}
	local height = options.Height or 20
	local frame = create("Frame", {
		Size = UDim2.new(1, 0, 0, height),
		BackgroundColor3 = self.Theme.Control,
		BorderSizePixel = 0,
	}, {
		corner(8),
		stroke(self.Theme.ControlBorder, 0, 1),
		padding(12, 8),
	})

	create("TextLabel", {
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = tostring(text),
		TextColor3 = options.Color or self.Theme.Muted,
		TextSize = options.TextSize or 12,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, {}, frame)

	return self:_add(frame, height)
end

function Container:SectionRow(options)
	options = options or {}
	local height = options.Height or 25
	local icon = options.Icon
	local button = create("TextButton", {
		Size = UDim2.new(1, 0, 0, height),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = "",
	}, {}, nil)

	create("TextLabel", {
		Size = UDim2.new(1, icon and 26 or 0, 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = options.Title or "Section",
		TextColor3 = options.Color or self.Theme.Label,
		TextSize = options.TextSize or 13,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, {}, button)

	if icon == "gear" then
		-- Drawn gear: the ⚙ glyph is not present in every Roblox font.
		local gear = create("Frame", {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -2, 0.5, 0),
			Size = UDim2.fromOffset(18, 18),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
		}, {}, button)

		for index = 0, 7 do
			create("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromOffset(9 + math.cos(math.rad(index * 45)) * 6, 9 + math.sin(math.rad(index * 45)) * 6),
				Size = UDim2.fromOffset(3, 6),
				Rotation = index * 45 + 90,
				BackgroundColor3 = self.Theme.Muted,
				BorderSizePixel = 0,
			}, { corner(1) }, gear)
		end

		create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(9, 9),
			Size = UDim2.fromOffset(9, 9),
			BackgroundColor3 = self.Theme.Muted,
			BorderSizePixel = 0,
		}, { corner(4) }, gear)

		create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(9, 9),
			Size = UDim2.fromOffset(4, 4),
			BackgroundColor3 = self.Theme.Window,
			BackgroundTransparency = 0.06,
			BorderSizePixel = 0,
		}, { corner(2) }, gear)

		button.IconLabel = gear
	elseif icon then
		local iconLabel = create("TextLabel", {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, 0, 0.5, 0),
			Size = UDim2.fromOffset(24, 24),
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			Text = icon,
			TextColor3 = self.Theme.Muted,
			TextSize = options.IconSize or 14,
		}, {}, button)
		button.IconLabel = iconLabel
	end

	if options.Callback then
		button.MouseButton1Click:Connect(options.Callback)
	end

	return self:_add(button, height)
end

function Container:Toggle(options)
	options = options or {}
	local theme = self.Theme
	local height = options.Height or 25
	local value = options.Default == true

	local row = create("Frame", {
		Size = UDim2.new(1, 0, 0, height),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	})

	create("TextLabel", {
		Size = UDim2.new(1, -56, 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = options.Title or "Toggle",
		TextColor3 = theme.Label,
		TextSize = options.TextSize or 13,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, {}, row)

	local switch = create("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(44, 25),
		BackgroundColor3 = theme.ToggleBackground,
		BorderSizePixel = 0,
		Text = "",
	}, {
		corner(7),
		stroke(theme.ToggleBorder, 0, 1),
	}, row)

	local knob = create("Frame", {
		Position = UDim2.fromOffset(4, 5),
		Size = UDim2.fromOffset(14, 14),
		BackgroundColor3 = theme.ToggleKnob,
		BorderSizePixel = 0,
	}, { corner(3) }, switch)

	local element = {}
	local function apply(animated, invoke)
		local knobX = value and 26 or 4
		tween(switch, { BackgroundColor3 = value and theme.Fill or theme.ToggleBackground }, animated and 0.12 or 0)
		tween(knob, { Position = UDim2.fromOffset(knobX, 5) }, animated and 0.12 or 0)
		if invoke and options.Callback then
			options.Callback(value)
		end
	end

	switch.MouseButton1Click:Connect(function()
		value = not value
		apply(true, true)
	end)

	function element:Get() return value end
	function element:Set(newValue, silent)
		value = newValue == true
		apply(true, not silent)
		return element
	end

	apply(false, false)
	self:_register(element, "Toggle", options)
	return self:_add(row, height)
end

makeValuePill = function(parent, theme, text, anchor)
	local pillWidth = math.max(72, math.floor(measureText(text, 12, Enum.Font.Gotham) + 18))
	local pill = create("Frame", {
		AnchorPoint = anchor or Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.fromOffset(pillWidth, 24),
		BackgroundColor3 = theme.ValueBackground,
		BorderSizePixel = 0,
	}, {
		corner(8),
		stroke(theme.ControlBorder, 0, 1),
	}, parent)

	local label = create("TextLabel", {
		Size = UDim2.new(1, -18, 1, 0),
		Position = UDim2.fromOffset(9, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = text,
		TextColor3 = theme.ValueText,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, {}, pill)

	return pill, label
end

formatNumber = function(value, decimals, suffix)
	local text
	if (decimals or 0) <= 0 then
		text = tostring(math.floor(value + 0.5))
	else
		text = string.format("%." .. decimals .. "f", value)
	end
	return text .. (suffix or "")
end

function Container:Slider(options)
	options = options or {}
	local theme = self.Theme
	local min = options.Min or 0
	local max = options.Max or 100
	if max <= min then max = min + 1 end
	local decimals = options.Decimals or 0
	local value = math.clamp(tonumber(options.Default) or min, min, max)
	local fillColor = options.Fill or theme.Fill

	local row = create("Frame", {
		Size = UDim2.new(1, 0, 0, 33),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	})

	create("TextLabel", {
		Size = UDim2.new(0.55, 0, 0, 20),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = options.Title or "Slider",
		TextColor3 = theme.Label,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, {}, row)

	local _, valueLabel = makeValuePill(row, theme, formatNumber(value, decimals, options.Suffix))

	local hit = create("TextButton", {
		Position = UDim2.fromOffset(0, 25),
		Size = UDim2.new(1, 0, 0, 14),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Text = "",
	}, {}, row)

	local track = create("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(1, 0, 0, 5),
		BackgroundColor3 = theme.Track,
		BorderSizePixel = 0,
	}, {
		corner(5),
		stroke(theme.TrackBorder, 0, 1),
	}, hit)

	local fill = create("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = fillColor,
		BorderSizePixel = 0,
	}, { corner(5) }, track)

	local knob = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(13, 13),
		BackgroundColor3 = theme.Knob,
		BorderSizePixel = 0,
	}, {
		corner(7),
		stroke(theme.KnobBorder, 0, 1),
	}, hit)

	local element = {}
	local function apply(invoke)
		local percentage = math.clamp((value - min) / (max - min), 0, 1)
		fill.Size = UDim2.fromScale(percentage, 1)
		knob.Position = UDim2.fromScale(percentage, 0.5)
		valueLabel.Text = formatNumber(value, decimals, options.Suffix)
		if invoke and options.Callback then
			options.Callback(value)
		end
	end

	local function applyFromX(x)
		local percentage = math.clamp((x - hit.AbsolutePosition.X) / math.max(hit.AbsoluteSize.X, 1), 0, 1)
		value = min + (max - min) * percentage
		local multiplier = 10 ^ decimals
		value = math.floor(value * multiplier + 0.5) / multiplier
		apply(true)
	end

	hit.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch then return end
		self.Window.Library:CloseDropdowns()
		applyFromX(input.Position.X)
		local connection
		connection = watchDrag(input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End then
				connection:Disconnect()
				unwatchDrag(connection)
				return
			end
			applyFromX(input.Position.X)
		end))
	end)

	function element:Get() return value end
	function element:Set(newValue, silent)
		value = math.clamp(tonumber(newValue) or min, min, max)
		apply(not silent)
		return element
	end

	apply(false)
	self:_register(element, "Slider", options)
	return self:_add(row, 33)
end

function Container:ValueRow(options)
	options = options or {}
	local theme = self.Theme
	local height = options.Height or 24
	local value = options.Value or options.Default or 0
	local formatted = options.Format and options.Format(value) or tostring(value)

	local row = create("Frame", {
		Size = UDim2.new(1, 0, 0, height),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	})

	create("TextLabel", {
		Size = UDim2.new(0.55, 0, 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = options.Title or "Value",
		TextColor3 = theme.Label,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, {}, row)

	local _, valueLabel = makeValuePill(row, theme, formatted)

	local element = {}
	function element:Get() return value end
	function element:Set(newValue, silent)
		value = newValue
		valueLabel.Text = options.Format and options.Format(value) or tostring(value)
		if not silent and options.Callback then
			options.Callback(value)
		end
		return element
	end

	self:_register(element, "Value", options)
	return self:_add(row, height)
end

function Container:Dropdown(options)
	options = options or {}
	local theme = self.Theme
	local choices = options.Options or { "None" }
	if #choices == 0 then choices = { "None" } end
	local selected = options.Default or choices[1]
	local hasTitle = options.Title ~= nil and options.Title ~= ""
	local titleHeight = hasTitle and 19 or 0
	local rowHeight = titleHeight + (hasTitle and 7 or 0) + 36

	local row = create("Frame", {
		Size = UDim2.new(1, 0, 0, rowHeight),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	})

	if hasTitle then
		create("TextLabel", {
			Size = UDim2.new(1, 0, 0, titleHeight),
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			Text = options.Title,
			TextColor3 = theme.Label,
			TextSize = 13,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, {}, row)
	end

	local controlY = titleHeight + (hasTitle and 7 or 0)
	local control = create("TextButton", {
		Position = UDim2.fromOffset(0, controlY),
		Size = UDim2.new(1, 0, 0, 36),
		BackgroundColor3 = theme.Control,
		BorderSizePixel = 0,
		Font = Enum.Font.Gotham,
		Text = "",
	}, {
		corner(8),
		stroke(theme.ControlBorder, 0, 1),
		padding(12, 12),
	}, row)

	local selectedLabel = create("TextLabel", {
		Size = UDim2.new(1, -24, 1, 0),
		Position = UDim2.fromOffset(12, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = tostring(selected),
		TextColor3 = theme.ControlText,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, {}, control)

	create("TextLabel", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(18, 24),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = options.Arrow or "v",
		TextColor3 = theme.Muted,
		TextSize = 17,
	}, {}, control)

	local element = {}
	element.IsOpen = false
	element.Menu = nil

	local function close()
		if element.Menu then
			element.Menu:Destroy()
			element.Menu = nil
		end
		element.IsOpen = false
	end

	local function open()
		self.Window.Library:CloseDropdowns(element)
		close()

		local menuHeight = #choices * 30 + 8
		local origin = control.AbsolutePosition
		local y = origin.Y + 40
		local viewportSize = Camera and Camera.ViewportSize or Vector2.new(1920, 1080)
		if y + menuHeight > viewportSize.Y - 8 then
			y = origin.Y - menuHeight - 4
		end

		local menu = create("Frame", {
			Name = "DropdownMenu",
			Position = UDim2.fromOffset(origin.X, math.max(4, y)),
			Size = UDim2.fromOffset(control.AbsoluteSize.X, menuHeight),
			BackgroundColor3 = theme.DropdownPanel,
			BorderSizePixel = 0,
			ZIndex = 1000,
			ClipsDescendants = true,
		}, {
			corner(8),
			stroke(theme.DropdownBorder, 0, 1),
			padding(4, 4, 4, 4),
			create("UIListLayout", {
				FillDirection = Enum.FillDirection.Vertical,
				Padding = UDim.new(0, 2),
				SortOrder = Enum.SortOrder.LayoutOrder,
			}),
		}, self.Window.Library.Gui)
		element.Menu = menu
		element.IsOpen = true

		for index, choice in ipairs(choices) do
			local active = tostring(choice) == tostring(selected)
			local optionButton = create("TextButton", {
				Size = UDim2.new(1, 0, 0, 30),
				BackgroundColor3 = active and Color3.fromRGB(17, 26, 40) or Color3.fromRGB(0, 0, 0),
				BackgroundTransparency = active and 0 or 1,
				BorderSizePixel = 0,
				Font = Enum.Font.Gotham,
				Text = tostring(choice),
				TextColor3 = active and theme.BrightText or theme.ControlText,
				TextSize = 13,
				TextXAlignment = Enum.TextXAlignment.Left,
				LayoutOrder = index,
				ZIndex = 1001,
			}, {
				corner(6),
				padding(10, 8),
				active and stroke(theme.DropdownBorder, 0, 1) or nil,
			}, menu)

			optionButton.MouseButton1Click:Connect(function()
				if tostring(selected) ~= tostring(choice) then
					selected = choice
					selectedLabel.Text = tostring(selected)
					if options.Callback then
						options.Callback(selected)
					end
				end
				close()
			end)
		end
	end

	control.MouseButton1Click:Connect(function()
		if element.IsOpen then
			close()
		else
			open()
		end
	end)

	function element:Get() return selected end
	function element:Set(newValue, silent)
		selected = newValue
		selectedLabel.Text = tostring(selected)
		if not silent and options.Callback then
			options.Callback(selected)
		end
		close()
		return element
	end
	function element:Refresh(newOptions, newDefault, silent)
		choices = newOptions and #newOptions > 0 and newOptions or { "None" }
		selected = newDefault or choices[1]
		selectedLabel.Text = tostring(selected)
		close()
		if not silent and options.Callback then
			options.Callback(selected)
		end
		return element
	end
	element.Close = close

	self:_register(element, "Dropdown", options)
	table.insert(self.Window.Dropdowns, element)
	return self:_add(row, rowHeight)
end

function Container:Swatches(options)
	options = options or {}
	local theme = self.Theme
	local height = options.Height or 25
	local swatchColors = {}
	for index = 1, 4 do
		local value = options.Colors and options.Colors[index] or theme["Swatch" .. index]
		swatchColors[index] = toColor(value, theme["Swatch" .. index])
	end

	local row = create("Frame", {
		Size = UDim2.new(1, 0, 0, height),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	})

	create("TextLabel", {
		Size = UDim2.new(0.5, 0, 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = options.Title or "Fill Color",
		TextColor3 = theme.Label,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, {}, row)

	local holder = create("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(123, height),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, {
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0, 5),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	}, row)

	local buttons = {}
	for index, color in ipairs(swatchColors) do
		local button = create("TextButton", {
			Size = UDim2.fromOffset(27, 17),
			BackgroundColor3 = color,
			BorderSizePixel = 0,
			Text = "",
			LayoutOrder = index,
		}, {
			corner(5),
			stroke(Color3.fromRGB(40, 51, 64), 0, 1),
		}, holder)

		if index == 4 then
			create("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(12, 12),
				BackgroundColor3 = theme.SwatchInset,
				BorderSizePixel = 0,
			}, { corner(3) }, button)
		end

		button.MouseButton1Click:Connect(function()
			if options.Callback then
				options.Callback(index, swatchColors[index])
			end
		end)
		buttons[index] = button
	end

	local element = {}
	function element:Get(index) return swatchColors[index] end
	function element:SetColor(index, color)
		if buttons[index] then
			swatchColors[index] = toColor(color, swatchColors[index])
			buttons[index].BackgroundColor3 = swatchColors[index]
		end
		return element
	end

	return self:_add(row, height)
end

function Container:Spacer(height)
	height = height or 10
	local frame = create("Frame", {
		Size = UDim2.new(1, 0, 0, height),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	})
	return self:_add(frame, height)
end

--------------------------------------------------------------------
-- Popup
--------------------------------------------------------------------

function Window:AddPopup(options)
	options = options or {}
	local theme = self.Theme
	local width = options.Width or 314
	local popup = setmetatable({}, Popup)
	popup.Window = self
	popup.Theme = theme

	local defaultPosition = UDim2.fromOffset(math.max(8, self.Width - 46 - width), 50)

	local shadow = create("Frame", {
		Name = "PopupShadow",
		Position = (options.Position or defaultPosition) + UDim2.fromOffset(0, 12),
		Size = UDim2.fromOffset(width, 200),
		BackgroundColor3 = Color3.fromRGB(0, 0, 0),
		BackgroundTransparency = 0.72,
		BorderSizePixel = 0,
		Visible = options.Visible ~= false,
		ZIndex = 9,
	}, { corner(14) }, self.Content)

	local frame = create("Frame", {
		Name = options.Name or "Popup",
		Position = options.Position or defaultPosition,
		Size = UDim2.fromOffset(width, 200),
		BackgroundColor3 = theme.PopupBackground,
		BorderSizePixel = 0,
		Visible = options.Visible ~= false,
		ZIndex = 10,
		ClipsDescendants = true,
	}, {
		corner(14),
		stroke(theme.PopupBorder, 0.05, 1),
	}, self.Content)

	popup.Frame = frame
	popup.Shadow = shadow

	local titleRow = create("Frame", {
		Name = "Title",
		Position = UDim2.fromOffset(15, 16),
		Size = UDim2.fromOffset(width - 30, 24),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, {}, frame)

	create("Frame", {
		Position = UDim2.fromOffset(0, 5),
		Size = UDim2.fromOffset(3, 14),
		BackgroundColor3 = theme.AccentBar,
		BorderSizePixel = 0,
	}, { corner(2) }, titleRow)

	local titleLabel = create("TextLabel", {
		Position = UDim2.fromOffset(10, 0),
		Size = UDim2.new(1, -40, 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = options.Title or "Popup",
		TextColor3 = theme.BrightText,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, {}, titleRow)

	local close = create("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(22, 22),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = "x",
		TextColor3 = Color3.fromRGB(136, 136, 136),
		TextSize = 14,
	}, {}, titleRow)

	local bodyFrame = create("Frame", {
		Name = "Body",
		Position = UDim2.fromOffset(15, 60),
		Size = UDim2.fromOffset(width - 30, 100),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, {}, frame)

	popup.Body = newContainer(bodyFrame, theme, 14, self, true)
	popup.Body.OnResize = function(height)
		local total = math.max(120, height + 60 + 13)
		frame.Size = UDim2.fromOffset(width, total)
		shadow.Size = UDim2.fromOffset(width, total)
	end
	popup.Body:Spacer(0)

	enableDragForTree(titleRow, function() return frame end, function()
		return {
			MinX = 4,
			MaxX = self.Content.AbsoluteSize.X - width - 4,
			MinY = 4,
			MaxY = math.max(4, self.Content.AbsoluteSize.Y - frame.AbsoluteSize.Y - 4),
		}
	end)

	function popup:Open()
		frame.Visible = true
		shadow.Visible = true
	end

	function popup:Close()
		frame.Visible = false
		shadow.Visible = false
		self.Window.Library:CloseDropdowns()
	end

	function popup:Toggle()
		if frame.Visible then
			self:Close()
		else
			self:Open()
		end
		return frame.Visible
	end

	function popup:BodyContainer()
		return self.Body
	end

	function popup:SetTitle(text)
		titleLabel.Text = tostring(text)
	end

	close.MouseButton1Click:Connect(function()
		popup:Close()
	end)

	if options.Visible == false then
		popup:Close()
	end

	return popup
end

return Library
