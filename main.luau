-- AeroUI - dependency-free Roblox Luau UI library
-- Put this in a ModuleScript named "AeroUI".

local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Players = game:GetService("Players")
local Camera = game.Workspace.CurrentCamera

local Library = {}
Library.__index = Library

local Window = {}
Window.__index = Window

local Tab = {}
Tab.__index = Tab

local Section = {}
Section.__index = Section

-- Global service connections must be disconnected on reload; instance-level
-- events die with the GUI automatically.
local connections = {}
-- Shared across re-requires / loadstring reloads so only one AeroUI exists.
local sharedEnv = (typeof(getgenv) == "function" and getgenv()) or _G
local CURRENT_KEY = "__AeroUI_CurrentLibrary__"
local CONFIG_KEY = "__AeroUI_Configs__"
local currentLibrary = sharedEnv[CURRENT_KEY]

local function watch(connection)
    connections[#connections + 1] = connection
    return connection
end

local Theme = {
    Background  = Color3.fromRGB(11, 13, 17),
    Panel       = Color3.fromRGB(18, 21, 28),
    Section     = Color3.fromRGB(25, 29, 38),
    Element     = Color3.fromRGB(34, 40, 52),
    ElementHover = Color3.fromRGB(43, 50, 64),
    Text        = Color3.fromRGB(236, 239, 247),
    DimText     = Color3.fromRGB(148, 156, 173),
    Accent      = Color3.fromRGB(91, 124, 250),
    AccentDark  = Color3.fromRGB(59, 84, 181),
    Outline     = Color3.fromRGB(48, 55, 70),
    Off         = Color3.fromRGB(58, 65, 80),
    Danger      = Color3.fromRGB(226, 80, 93),
    Success     = Color3.fromRGB(70, 200, 145),
}

local DEFAULT_WIDTH = 760
local DEFAULT_HEIGHT = 500
local TOPBAR_HEIGHT = 46
local SIDEBAR_WIDTH = 174

local function create(className, properties, children, parent)
    local instance = Instance.new(className)
    local minSize = nil

    for property, value in pairs(properties or {}) do
        if property == "MinimumSize" then
            -- GuiObject has no MinimumSize property; convert it to a UISizeConstraint child.
            if typeof(value) == "UDim2" then
                minSize = Vector2.new(value.X.Offset, value.Y.Offset)
            elseif typeof(value) == "Vector2" then
                minSize = value
            end
        else
            instance[property] = value
        end
    end

    for _, child in ipairs(children or {}) do
        child.Parent = instance
    end
    if minSize then
        create("UISizeConstraint", { MinSize = minSize }, {}, instance)
    end
    if parent then
        instance.Parent = parent
    end
    return instance
end

local function corner(parent, radius)
    return create("UICorner", { CornerRadius = UDim.new(0, radius or 8) }, {}, parent)
end

local function stroke(parent, color, transparency, thickness)
    return create("UIStroke", {
        Color = color or Theme.Outline,
        Transparency = transparency or 0.45,
        Thickness = thickness or 1,
    }, {}, parent)
end

local function tween(instance, properties, duration)
    duration = duration or 0.16
    if duration <= 0 then
        for key, value in pairs(properties) do
            instance[key] = value
        end
        return
    end
    local info = TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    TweenService:Create(instance, info, properties):Play()
end

local function addHover(button, normal, hovered)
    button.MouseEnter:Connect(function()
        tween(button, { BackgroundColor3 = hovered }, 0.12)
    end)
    button.MouseLeave:Connect(function()
        tween(button, { BackgroundColor3 = normal }, 0.12)
    end)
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

-- Prefer gethui() when the environment provides it, otherwise fall back to PlayerGui.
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

function Library.new(options)
    -- Reload safety: tear down any previous AeroUI instance before creating a new one.
    if currentLibrary then
        currentLibrary:Destroy()
        currentLibrary = nil
    end

    options = options or {}
    local self = setmetatable({}, Library)
    self.Theme = mergeTheme(options.Theme)
    self.Windows = {}
    self.Elements = {}

    self.Configs = sharedEnv[CONFIG_KEY]
    if type(self.Configs) ~= "table" then
        self.Configs = {}
        sharedEnv[CONFIG_KEY] = self.Configs
    end

    local gui = create("ScreenGui", {
        Name = options.Name or "AeroUI",
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        DisplayOrder = options.DisplayOrder or 50,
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

-- Destroys the GUI and disconnects every global listener so reloads never stack.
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

    if self.Gui then
        self.Gui:Destroy()
        self.Gui = nil
    end
    self.Windows = {}
end

function Library:RegisterElement(element, kind, title, sectionTitle, tabName)
    self.Elements[#self.Elements + 1] = {
        Element = element,
        Kind = kind,
        Title = title or kind,
        Section = sectionTitle or "",
        Tab = tabName or "",
    }
end

local function configKey(entry)
    return entry.Tab .. "." .. entry.Section .. "." .. entry.Title
end

function Library:GetConfig()
    local data = {}
    for _, entry in ipairs(self.Elements) do
        local element = entry.Element
        if element and type(element.Get) == "function" then
            local success, value = pcall(element.Get, element)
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
        local element = entry.Element
        if element and type(element.Set) == "function" then
            local value = data[configKey(entry)]
            if value ~= nil then
                pcall(element.Set, element, value, true)
            end
        end
    end
end

function Library:CreateWindow(options)
    options = options or {}
    local window = setmetatable({}, Window)
    window.Library = self
    window.Theme = self.Theme
    window.Tabs = {}
    window.Collapsed = false
    window.Width = options.Width or DEFAULT_WIDTH
    window.Height = options.Height or DEFAULT_HEIGHT

    local theme = window.Theme
    local width, height = window.Width, window.Height

    local shadow = create("Frame", {
        Name = "Shadow",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromOffset(6, 10),
        Size = UDim2.fromOffset(width, height),
        BackgroundColor3 = Color3.fromRGB(0, 0, 0),
        BackgroundTransparency = 0.55,
        ZIndex = 1,
    }, {
        create("UICorner", { CornerRadius = UDim.new(0, 14) }),
    }, self.Gui)

    local main = create("Frame", {
        Name = options.Name or "MainWindow",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = options.Position or UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(width, height),
        BackgroundColor3 = theme.Background,
        BorderSizePixel = 0,
        ZIndex = 2,
        ClipsDescendants = true,
    }, {
        create("UICorner", { CornerRadius = UDim.new(0, 12) }),
        create("UIStroke", { Color = theme.Outline, Transparency = 0.3, Thickness = 1 }),
        create("UIScale", { Scale = 1 }),
        create("Frame", {
            Size = UDim2.new(1, -24, 0, 1),
            Position = UDim2.fromOffset(12, 0),
            BackgroundColor3 = Color3.fromRGB(255, 255, 255),
            BackgroundTransparency = 0.94,
            BorderSizePixel = 0,
            ZIndex = 3,
        }),
    }, self.Gui)
    window.Main = main
    window.Shadow = shadow
    window.Scale = main:FindFirstChildOfClass("UIScale")

    local function updateScale()
        if not Camera then return end
        local viewport = Camera.ViewportSize
        window.Scale.Scale = math.clamp(math.min(viewport.X / 1280, viewport.Y / 800), 0.55, 1.15)
        shadow.Size = main.Size
    end
    updateScale()
    if Camera then
        watch(Camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale))
    end

    local topbar = create("Frame", {
        Name = "Topbar",
        Size = UDim2.new(1, 0, 0, TOPBAR_HEIGHT),
        BackgroundColor3 = theme.Panel,
        BorderSizePixel = 0,
        ZIndex = 3,
    }, {
        create("UIGradient", {
            Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, theme.Panel),
                ColorSequenceKeypoint.new(1, theme.Section),
            }),
            Rotation = 90,
        }),
    }, main)

    create("Frame", {
        Size = UDim2.new(1, 0, 0, 2),
        Position = UDim2.fromScale(0, 1),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, {}, topbar)

    create("Frame", {
        Name = "BrandMark",
        Position = UDim2.fromOffset(12, 14),
        Size = UDim2.fromOffset(4, 18),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, {
        create("UICorner", { CornerRadius = UDim.new(0, 2) }),
    }, topbar)

    local title = create("TextLabel", {
        Name = "Title",
        Position = UDim2.fromOffset(24, 0),
        Size = UDim2.new(0, 320, 1, 0),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = options.Title or "AeroUI",
        TextColor3 = theme.Text,
        TextSize = 15,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 4,
    }, {}, topbar)

    if options.Subtitle then
        title.Text = (options.Title or "AeroUI") .. "  "
        title.RichText = true
        title.Text = string.format('<font color="#%s">%s</font>  <font color="#%s">%s</font>',
            theme.Text:ToHex(), options.Title or "AeroUI", theme.DimText:ToHex(), options.Subtitle)
    end

    create("TextLabel", {
        Name = "Hint",
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -76, 0, 0),
        Size = UDim2.new(0, 140, 1, 0),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        Text = "drag to move",
        TextColor3 = theme.DimText,
        TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Right,
        ZIndex = 4,
    }, {}, topbar)

    -- Transparent hit area above the labels but below the window buttons.
    local dragArea = create("Frame", {
        Name = "DragArea",
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 5,
    }, {}, topbar)

    local minimize = create("TextButton", {
        Name = "Minimize",
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -40, 0, 9),
        Size = UDim2.fromOffset(28, 28),
        BackgroundColor3 = theme.Element,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamBold,
        Text = "-",
        TextColor3 = theme.Text,
        TextSize = 18,
        ZIndex = 6,
    }, {
        create("UICorner", { CornerRadius = UDim.new(0, 6) }),
    }, topbar)
    addHover(minimize, theme.Element, theme.ElementHover)

    local close = create("TextButton", {
        Name = "Close",
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -8, 0, 9),
        Size = UDim2.fromOffset(28, 28),
        BackgroundColor3 = theme.Element,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamBold,
        Text = "x",
        TextColor3 = theme.Text,
        TextSize = 15,
        ZIndex = 6,
    }, {
        create("UICorner", { CornerRadius = UDim.new(0, 6) }),
    }, topbar)
    addHover(close, theme.Element, theme.Danger)

    local sidebar = create("Frame", {
        Name = "Sidebar",
        Position = UDim2.fromOffset(0, TOPBAR_HEIGHT),
        Size = UDim2.new(0, SIDEBAR_WIDTH, 1, -TOPBAR_HEIGHT),
        BackgroundColor3 = theme.Panel,
        BorderSizePixel = 0,
        ZIndex = 3,
    }, {
        create("UIStroke", { Color = theme.Outline, Transparency = 0.5, Thickness = 1 }),
    }, main)
    window.Sidebar = sidebar

    create("Frame", {
        Size = UDim2.new(0, 1, 1, 0),
        Position = UDim2.fromScale(1, 0),
        BackgroundColor3 = theme.Outline,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, {}, sidebar)

    local tabList = create("Frame", {
        Name = "Tabs",
        Size = UDim2.new(1, -16, 1, -24),
        Position = UDim2.fromOffset(8, 12),
        BackgroundTransparency = 1,
        ZIndex = 4,
    }, {
        create("UIListLayout", {
            Padding = UDim.new(0, 6),
            SortOrder = Enum.SortOrder.LayoutOrder,
            FillDirection = Enum.FillDirection.Vertical,
            HorizontalAlignment = Enum.HorizontalAlignment.Center,
        }),
    }, sidebar)
    window.TabList = tabList

    local content = create("Frame", {
        Name = "Content",
        Position = UDim2.fromOffset(SIDEBAR_WIDTH, TOPBAR_HEIGHT),
        Size = UDim2.new(1, -SIDEBAR_WIDTH, 1, -TOPBAR_HEIGHT),
        BackgroundColor3 = theme.Background,
        BorderSizePixel = 0,
        ZIndex = 3,
        ClipsDescendants = true,
    }, {}, main)
    window.Content = content

    -- Dragging
    local dragging = false
    local dragOffset = Vector2.new(0, 0)

    local function beginDrag(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            local center = main.AbsolutePosition + main.AbsoluteSize / 2
            dragOffset = input.Position - center
        end
    end

    dragArea.InputBegan:Connect(beginDrag)
    topbar.InputBegan:Connect(beginDrag) -- fallback if the executor targets the parent

    watch(UserInputService.InputChanged:Connect(function(input)
        if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
            local center = input.Position - dragOffset
            local size = main.AbsoluteSize
            local viewport = Camera and Camera.ViewportSize or Vector2.new(1920, 1080)
            center = Vector2.new(
                math.clamp(center.X, size.X / 2, viewport.X - size.X / 2),
                math.clamp(center.Y, size.Y / 2, viewport.Y - size.Y / 2)
            )
            main.Position = UDim2.fromOffset(center.X, center.Y)
        end
    end))

    watch(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = false
        end
    end))

    function window:_toggleCollapse()
        self.Collapsed = not self.Collapsed
        self.Sidebar.Visible = not self.Collapsed
        self.Content.Visible = not self.Collapsed
        local targetSize = self.Collapsed and UDim2.fromOffset(width, TOPBAR_HEIGHT) or UDim2.fromOffset(width, height)
        tween(self.Main, { Size = targetSize }, 0.18)
        tween(shadow, { Size = targetSize }, 0.18)
    end

    minimize.MouseButton1Click:Connect(function()
        window:_toggleCollapse()
    end)

    close.MouseButton1Click:Connect(function()
        if options.OnClose then
            options.OnClose(window)
        else
            window:Close()
        end
    end)

    function window:SelectTab(tab)
        for _, other in pairs(self.Tabs) do
            local selected = other == tab
            other.Selected = selected
            other.Button.BackgroundColor3 = selected and theme.Element or theme.Panel
            other.Button.TextColor3 = selected and theme.Accent or theme.Text
            other.Indicator.Visible = selected
            other.Scrolling.Visible = selected
        end
    end

    function window:AddTab(name, options)
        options = options or {}
        local tab = setmetatable({}, Tab)
        tab.Name = name
        tab.Window = window
        tab.Theme = theme
        tab.Sections = {}

        local button = create("TextButton", {
            Name = name .. "Tab",
            Size = UDim2.fromScale(1, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            MinimumSize = UDim2.fromOffset(0, 38),
            BackgroundColor3 = theme.Panel,
            BorderSizePixel = 0,
            Font = Enum.Font.GothamSemibold,
            Text = name,
            TextColor3 = theme.Text,
            TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 5,
        }, {
            create("UICorner", { CornerRadius = UDim.new(0, 8) }),
            create("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 8) }),
        }, tabList)
        tab.Button = button

        local indicator = create("Frame", {
            Size = UDim2.fromOffset(3, 20),
            Position = UDim2.fromOffset(0, 9),
            BackgroundColor3 = theme.Accent,
            BorderSizePixel = 0,
            Visible = false,
            ZIndex = 6,
        }, {
            create("UICorner", { CornerRadius = UDim.new(0, 2) }),
        }, button)
        tab.Indicator = indicator

        local scrolling = create("ScrollingFrame", {
            Name = name .. "Content",
            Size = UDim2.new(1, -24, 1, -24),
            Position = UDim2.fromOffset(12, 12),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            ScrollBarThickness = 4,
            ScrollBarImageColor3 = theme.Accent,
            ScrollBarImageTransparency = 0.25,
            CanvasSize = UDim2.fromOffset(0, 0),
            Visible = false,
            ZIndex = 4,
        }, {
            create("UIPadding", {
                PaddingBottom = UDim.new(0, 8),
                PaddingTop = UDim.new(0, 2),
            }),
        }, content)
        tab.Scrolling = scrolling

        local layout = create("UIListLayout", {
            Padding = UDim.new(0, 12),
            SortOrder = Enum.SortOrder.LayoutOrder,
            FillDirection = Enum.FillDirection.Vertical,
            HorizontalAlignment = Enum.HorizontalAlignment.Center,
        }, {}, scrolling)
        tab.Layout = layout

        button.MouseButton1Click:Connect(function()
            window:SelectTab(tab)
        end)
        button.MouseEnter:Connect(function()
            tween(button, { BackgroundColor3 = theme.Element }, 0.12)
        end)
        button.MouseLeave:Connect(function()
            tween(button, { BackgroundColor3 = tab.Selected and theme.Element or theme.Panel }, 0.12)
        end)

        table.insert(window.Tabs, tab)
        if #window.Tabs == 1 then
            window:SelectTab(tab)
        end

        return tab
    end

    function window:Close()
        self.Main.Visible = false
        self.Shadow.Visible = false
    end

    function window:Open()
        self.Main.Visible = true
        self.Shadow.Visible = true
    end

    function window:Toggle()
        local visible = not self.Main.Visible
        self.Main.Visible = visible
        self.Shadow.Visible = visible
        return visible
    end

    function window:Destroy()
        self.Main:Destroy()
        shadow:Destroy()
    end

    self.Windows[main.Name] = window
    return window
end

-- Debounced: many elements can be added in one frame without spawning a thread each.
function Tab:UpdateCanvas()
    if self._canvasPending then return end
    self._canvasPending = true

    task.spawn(function()
        task.wait()
        self._canvasPending = false
        if not self.Scrolling or not self.Scrolling.Parent then return end

        local height = self.Layout.AbsoluteContentSize.Y + 20
        if self._lastCanvasHeight == height then return end
        self._lastCanvasHeight = height
        self.Scrolling.CanvasSize = UDim2.fromOffset(0, height)
    end)
end

function Tab:AddSection(title, options)
    options = options or {}
    local section = setmetatable({}, Section)
    section.Tab = self
    section.Theme = self.Theme
    section.Title = title

    local frame = create("Frame", {
        Name = title .. "Section",
        Size = UDim2.fromScale(1, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = self.Theme.Section,
        BorderSizePixel = 0,
        ZIndex = 5,
    }, {
        create("UICorner", { CornerRadius = UDim.new(0, 10) }),
        create("UIStroke", { Color = self.Theme.Outline, Transparency = 0.5, Thickness = 1 }),
        create("UIPadding", {
            PaddingTop = UDim.new(0, 10),
            PaddingBottom = UDim.new(0, 12),
            PaddingLeft = UDim.new(0, 12),
            PaddingRight = UDim.new(0, 12),
        }),
        create("UIListLayout", {
            Padding = UDim.new(0, 10),
            SortOrder = Enum.SortOrder.LayoutOrder,
            FillDirection = Enum.FillDirection.Vertical,
        }),
    }, self.Scrolling)
    section.Frame = frame

    local header = create("TextButton", {
        Name = "Header",
        Size = UDim2.fromScale(1, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        MinimumSize = UDim2.fromOffset(0, 22),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = title,
        TextColor3 = self.Theme.Text,
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 6,
    }, {
        create("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 22) }),
        create("Frame", {
            Position = UDim2.fromOffset(0, 3),
            Size = UDim2.fromOffset(3, 16),
            BackgroundColor3 = self.Theme.Accent,
            BorderSizePixel = 0,
            ZIndex = 7,
        }, {
            create("UICorner", { CornerRadius = UDim.new(0, 2) }),
        }),
    }, frame)

    local chevron = create("TextLabel", {
        Name = "Chevron",
        AnchorPoint = Vector2.new(1, 0),
        Size = UDim2.fromOffset(20, 22),
        Position = UDim2.fromScale(1, 0),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = "v",
        TextColor3 = self.Theme.DimText,
        TextSize = 12,
        ZIndex = 6,
    }, {}, header)

    local body = create("Frame", {
        Name = "Body",
        Size = UDim2.fromScale(1, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Visible = not options.Collapsed,
        ZIndex = 6,
    }, {
        create("UIListLayout", {
            Padding = UDim.new(0, 9),
            SortOrder = Enum.SortOrder.LayoutOrder,
            FillDirection = Enum.FillDirection.Vertical,
        }),
    }, frame)
    section.Body = body
    section.Collapsed = options.Collapsed == true

    header.MouseButton1Click:Connect(function()
        section.Collapsed = not section.Collapsed
        body.Visible = not section.Collapsed
        tween(chevron, { Rotation = section.Collapsed and -90 or 0 }, 0.15)
        self:UpdateCanvas()
    end)

    if section.Collapsed then
        chevron.Rotation = -90
    end

    table.insert(self.Sections, section)
    self:UpdateCanvas()
    return section
end

function Section:_add(instance)
    instance.Parent = self.Body
    self.Tab:UpdateCanvas()
    return instance
end

function Section:_register(element, kind, options)
    local window = self.Tab and self.Tab.Window
    local library = window and window.Library
    if library and library.RegisterElement then
        library:RegisterElement(element, kind, options.Title, self.Title, self.Tab.Name)
    end
    return element
end

function Section:Label(text, options)
    options = options or {}
    local label = create("TextLabel", {
        Name = "Label",
        Size = UDim2.fromScale(1, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Font = options.Font or Enum.Font.Gotham,
        Text = text,
        TextColor3 = options.Color or self.Theme.DimText,
        TextSize = options.TextSize or 12,
        TextWrapped = true,
        TextXAlignment = options.Alignment or Enum.TextXAlignment.Left,
        ZIndex = 7,
    })
    return self:_add(label)
end

function Section:Divider()
    return self:_add(create("Frame", {
        Name = "Divider",
        Size = UDim2.fromScale(1, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        MinimumSize = UDim2.fromOffset(0, 1),
        BackgroundColor3 = self.Theme.Outline,
        BackgroundTransparency = 0.2,
        BorderSizePixel = 0,
        ZIndex = 7,
    }))
end

function Section:Toggle(options)
    if type(options) == "string" then options = { Title = options } end
    options = options or {}
    local value = options.Default == true
    local theme = self.Theme

    local row = create("Frame", {
        Name = (options.Title or "Toggle") .. "Row",
        Size = UDim2.fromScale(1, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        MinimumSize = UDim2.fromOffset(0, 30),
        BackgroundTransparency = 1,
        ZIndex = 7,
    }, {
        create("TextLabel", {
            Size = UDim2.new(1, -56, 0, 22),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamMedium,
            Text = options.Title or "Toggle",
            TextColor3 = theme.Text,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 8,
        }),
    })

    local switch = create("TextButton", {
        Name = "Switch",
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.fromScale(1, 0.5),
        Size = UDim2.fromOffset(44, 24),
        BackgroundColor3 = value and theme.Accent or theme.Off,
        BorderSizePixel = 0,
        Text = "",
        ZIndex = 8,
    }, {
        create("UICorner", { CornerRadius = UDim.new(0, 12) }),
    }, row)

    local knob = create("Frame", {
        Name = "Knob",
        AnchorPoint = Vector2.new(0, 0.5),
        Position = value and UDim2.fromOffset(23, 12) or UDim2.fromOffset(3, 12),
        Size = UDim2.fromOffset(18, 18),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BorderSizePixel = 0,
        ZIndex = 9,
    }, {
        create("UICorner", { CornerRadius = UDim.new(1, 0) }),
    }, switch)

    local element = {}

    local function apply(animated, invoke)
        tween(switch, { BackgroundColor3 = value and theme.Accent or theme.Off }, animated and 0.16 or 0)
        tween(knob, { Position = value and UDim2.fromOffset(23, 12) or UDim2.fromOffset(3, 12) }, animated and 0.16 or 0)
        if invoke and options.Callback then
            options.Callback(value)
        end
    end

    switch.MouseButton1Click:Connect(function()
        value = not value
        apply(true, true)
    end)

    function element:Get()
        return value
    end

    function element:Set(newValue, silent)
        value = newValue == true
        apply(true, not silent)
        return element
    end

    apply(false, false)
    self:_register(element, "Toggle", options)
    self:_add(row)
    return element
end

function Section:Slider(options)
    if type(options) == "string" then options = { Title = options } end
    options = options or {}
    local min = options.Min or 0
    local max = options.Max or 100
    if max <= min then max = min + 1 end
    local decimals = options.Decimals or 0
    local value = options.Default or min
    local theme = self.Theme

    local row = create("Frame", {
        Name = (options.Title or "Slider") .. "Row",
        Size = UDim2.fromScale(1, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        MinimumSize = UDim2.fromOffset(0, 48),
        BackgroundTransparency = 1,
        ZIndex = 7,
    }, {
        create("TextLabel", {
            Size = UDim2.new(0.6, 0, 0, 20),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamMedium,
            Text = options.Title or "Slider",
            TextColor3 = theme.Text,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 8,
        }),
    })

    local valueLabel = create("TextLabel", {
        Name = "Value",
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.fromScale(1, 0),
        Size = UDim2.new(0.4, 0, 0, 20),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = "",
        TextColor3 = theme.Accent,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Right,
        ZIndex = 8,
    }, {}, row)

    local track = create("TextButton", {
        Name = "Track",
        Position = UDim2.fromOffset(0, 28),
        Size = UDim2.fromScale(1, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        MinimumSize = UDim2.fromOffset(0, 8),
        BackgroundColor3 = theme.Element,
        BorderSizePixel = 0,
        Text = "",
        ZIndex = 8,
    }, {
        create("UICorner", { CornerRadius = UDim.new(0, 4) }),
    }, row)

    local fill = create("Frame", {
        Name = "Fill",
        Size = UDim2.fromScale(0, 1),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 9,
    }, {
        create("UICorner", { CornerRadius = UDim.new(0, 4) }),
    }, track)

    local knob = create("Frame", {
        Name = "Knob",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0, 0.5),
        Size = UDim2.fromOffset(14, 14),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BorderSizePixel = 0,
        ZIndex = 10,
    }, {
        create("UICorner", { CornerRadius = UDim.new(1, 0) }),
        create("UIStroke", { Color = theme.Accent, Transparency = 0.2, Thickness = 2 }),
    }, track)

    local element = {}
    local dragging = false

    local function format(v)
        local text
        if decimals == 0 then
            text = tostring(math.floor(v + 0.5))
        else
            text = string.format("%." .. decimals .. "f", v)
        end
        return text .. (options.Suffix or "")
    end

    local function apply(invoke)
        local pct = math.clamp((value - min) / (max - min), 0, 1)
        fill.Size = UDim2.fromScale(pct, 1)
        knob.Position = UDim2.fromScale(pct, 0.5)
        valueLabel.Text = format(value)
        if invoke and options.Callback then
            options.Callback(value)
        end
    end

    local function applyFromX(x)
        local pct = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
        value = min + (max - min) * pct
        local mult = 10 ^ decimals
        value = math.floor(value * mult + 0.5) / mult
        apply(true)
    end

    track.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            applyFromX(input.Position.X)
        end
    end)

    track.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch) then
            applyFromX(input.Position.X)
        end
    end)

    watch(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end))

    function element:Get()
        return value
    end

    function element:Set(newValue, silent)
        value = math.clamp(tonumber(newValue) or min, min, max)
        apply(not silent)
        return element
    end

    apply(false)
    self:_register(element, "Slider", options)
    self:_add(row)
    return element
end

function Section:Dropdown(options)
    if type(options) == "string" then options = { Title = options, Options = {} } end
    options = options or {}
    local listOptions = options.Options or {}
    if #listOptions == 0 then listOptions = { "None" } end
    local selected = options.Default or listOptions[1]
    local theme = self.Theme

    local row = create("Frame", {
        Name = (options.Title or "Dropdown") .. "Row",
        Size = UDim2.fromScale(1, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        ZIndex = 7,
    })

    local button = create("TextButton", {
        Name = "DropdownButton",
        Size = UDim2.fromScale(1, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        MinimumSize = UDim2.fromOffset(0, 34),
        BackgroundColor3 = theme.Element,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamMedium,
        Text = "",
        TextColor3 = theme.Text,
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 8,
    }, {
        create("UICorner", { CornerRadius = UDim.new(0, 7) }),
        create("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }),
    }, row)
    addHover(button, theme.Element, theme.ElementHover)

    create("TextLabel", {
        Position = UDim2.fromOffset(10, 0),
        Size = UDim2.new(0.55, -10, 0, 34),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamMedium,
        Text = options.Title or "Dropdown",
        TextColor3 = theme.Text,
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 9,
    }, {}, button)

    local selectedLabel = create("TextLabel", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -18, 0, 0),
        Size = UDim2.new(0.45, 0, 0, 34),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        Text = tostring(selected),
        TextColor3 = theme.DimText,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Right,
        ZIndex = 9,
    }, {}, button)

    local chevron = create("TextLabel", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.fromScale(1, 0),
        Size = UDim2.fromOffset(16, 34),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = "v",
        TextColor3 = theme.DimText,
        TextSize = 11,
        ZIndex = 9,
    }, {}, button)

    local listFrame = create("Frame", {
        Name = "Options",
        Size = UDim2.fromScale(1, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = theme.Panel,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 8,
    }, {
        create("UICorner", { CornerRadius = UDim.new(0, 7) }),
        create("UIStroke", { Color = theme.Outline, Transparency = 0.5, Thickness = 1 }),
        create("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }),
        create("UIPadding", {
            PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4),
            PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4),
        }),
    }, row)

    local element = {}

    local function apply(invoke)
        selectedLabel.Text = tostring(selected)
        if invoke and options.Callback then
            options.Callback(selected)
        end
    end

    local function highlightSelected()
        for _, child in ipairs(listFrame:GetChildren()) do
            if child:IsA("TextButton") then
                local isSelected = tostring(child:GetAttribute("AeroValue")) == tostring(selected)
                child.TextColor3 = isSelected and theme.Accent or theme.Text
            end
        end
    end

    local function findOption(value)
        if value == nil then return nil end
        for _, option in ipairs(listOptions) do
            if tostring(option) == tostring(value) then
                return option
            end
        end
        return nil
    end

    local function setOpen(open)
        listFrame.Visible = open
        tween(chevron, { Rotation = open and 180 or 0 }, 0.15)
        self.Tab:UpdateCanvas()
    end

    local function buildChoices()
        for _, child in ipairs(listFrame:GetChildren()) do
            if child:IsA("TextButton") then
                child:Destroy()
            end
        end

        for index, option in ipairs(listOptions) do
            local choice = create("TextButton", {
                Name = tostring(option),
                Size = UDim2.fromScale(1, 0),
                AutomaticSize = Enum.AutomaticSize.Y,
                MinimumSize = UDim2.fromOffset(0, 28),
                BackgroundColor3 = theme.Panel,
                BorderSizePixel = 0,
                Font = Enum.Font.Gotham,
                Text = tostring(option),
                TextColor3 = tostring(option) == tostring(selected) and theme.Accent or theme.Text,
                TextSize = 12,
                TextXAlignment = Enum.TextXAlignment.Left,
                LayoutOrder = index,
                ZIndex = 9,
            }, {
                create("UICorner", { CornerRadius = UDim.new(0, 5) }),
                create("UIPadding", { PaddingLeft = UDim.new(0, 10) }),
            }, listFrame)

            choice:SetAttribute("AeroValue", tostring(option))
            choice.MouseButton1Click:Connect(function()
                selected = option
                apply(true)
                highlightSelected()
                setOpen(false)
            end)
            addHover(choice, theme.Panel, theme.Element)
        end

        highlightSelected()
        self.Tab:UpdateCanvas()
    end

    button.MouseButton1Click:Connect(function()
        setOpen(not listFrame.Visible)
    end)

    function element:Get()
        return selected
    end

    function element:Set(newValue, silent)
        selected = newValue
        apply(not silent)
        highlightSelected()
        return element
    end

    -- Rebuild the option list in place. The window, tab, section and open state
    -- are left untouched, so refresh works while the UI is visible.
    function element:Refresh(newOptions, newDefault, silent)
        local incoming = newOptions or {}
        if #incoming == 0 then
            incoming = { "None" }
        end
        listOptions = incoming

        local kept = findOption(selected)
        if kept then
            selected = kept
        else
            selected = findOption(newDefault) or listOptions[1]
        end

        buildChoices()
        apply(not silent and not kept)
        return element
    end

    buildChoices()
    self:_register(element, "Dropdown", options)
    self:_add(row)
    return element
end

function Section:Button(options)
    if type(options) == "string" then options = { Title = options } end
    options = options or {}
    local theme = self.Theme
    local accent = options.Danger and theme.Danger or theme.Accent

    local button = create("TextButton", {
        Name = options.Title or "Button",
        Size = UDim2.fromScale(1, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        MinimumSize = UDim2.fromOffset(0, 36),
        BackgroundColor3 = theme.Element,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamSemibold,
        Text = options.Title or "Button",
        TextColor3 = theme.Text,
        TextSize = 13,
        ZIndex = 8,
    }, {
        create("UICorner", { CornerRadius = UDim.new(0, 7) }),
        create("UIStroke", { Color = accent, Transparency = 0.6, Thickness = 1 }),
    })

    button.MouseButton1Click:Connect(function()
        if options.Callback then options.Callback() end
    end)
    addHover(button, theme.Element, theme.ElementHover)

    return self:_add(button)
end

function Section:TextBox(options)
    if type(options) == "string" then options = { Title = options } end
    options = options or {}
    local theme = self.Theme

    local row = create("Frame", {
        Size = UDim2.fromScale(1, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        ZIndex = 7,
    }, {
        create("TextLabel", {
            Size = UDim2.fromScale(1, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamMedium,
            Text = options.Title or "Text",
            TextColor3 = theme.Text,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 8,
        }),
    })

    local box = create("TextBox", {
        Position = UDim2.fromOffset(0, 22),
        Size = UDim2.fromScale(1, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        MinimumSize = UDim2.fromOffset(0, 34),
        BackgroundColor3 = theme.Element,
        BorderSizePixel = 0,
        ClearTextOnFocus = false,
        Font = Enum.Font.Gotham,
        PlaceholderColor3 = theme.DimText,
        PlaceholderText = options.Placeholder or "Type here...",
        Text = options.Default or "",
        TextColor3 = theme.Text,
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 8,
    }, {
        create("UICorner", { CornerRadius = UDim.new(0, 7) }),
        create("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }),
    }, row)

    box.FocusLost:Connect(function(enterPressed)
        if options.Callback then
            options.Callback(box.Text, enterPressed)
        end
    end)

    self:_add(row)
    return box
end

function Section:Keybind(options)
    if type(options) == "string" then options = { Title = options } end
    options = options or {}
    local theme = self.Theme
    local key = options.Default or Enum.KeyCode.Unknown
    local listening = false

    local row = create("Frame", {
        Size = UDim2.fromScale(1, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        MinimumSize = UDim2.fromOffset(0, 30),
        BackgroundTransparency = 1,
        ZIndex = 7,
    }, {
        create("TextLabel", {
            Size = UDim2.new(1, -86, 0, 28),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamMedium,
            Text = options.Title or "Keybind",
            TextColor3 = theme.Text,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 8,
        }),
    })

    local button = create("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.fromScale(1, 0.5),
        Size = UDim2.fromOffset(78, 28),
        BackgroundColor3 = theme.Element,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamBold,
        Text = key.Name,
        TextColor3 = theme.Accent,
        TextSize = 12,
        ZIndex = 8,
    }, {
        create("UICorner", { CornerRadius = UDim.new(0, 6) }),
    }, row)

    local element = {}

    local function apply(invoke)
        button.Text = key.Name
        if invoke and options.Callback then
            options.Callback(key)
        end
    end

    button.MouseButton1Click:Connect(function()
        listening = not listening
        button.Text = listening and "..." or key.Name
        button.TextColor3 = listening and theme.Success or theme.Accent
    end)

    watch(UserInputService.InputBegan:Connect(function(input, gameProcessedEvent)
        if listening then
            if input.UserInputType == Enum.UserInputType.Keyboard then
                if input.KeyCode ~= Enum.KeyCode.Escape then
                    key = input.KeyCode
                end
                listening = false
                button.TextColor3 = theme.Accent
                apply(true)
            end
            return
        end

        -- Ignore keys consumed by a focused TextBox.
        if gameProcessedEvent then return end
        if input.UserInputType == Enum.UserInputType.Keyboard
            and input.KeyCode == key
            and key ~= Enum.KeyCode.Unknown then

            if options.ToggleWindow ~= false and self.Tab and self.Tab.Window then
                self.Tab.Window:Toggle()
            end
            if options.OnPress then
                options.OnPress(key)
            end
        end
    end))

    function element:Get()
        return key
    end

    function element:Set(newKey, silent)
        key = newKey
        apply(not silent)
        return element
    end

    self:_register(element, "Keybind", options)
    self:_add(row)
    return element
end

function Section:ColorPicker(options)
    if type(options) == "string" then options = { Title = options } end
    options = options or {}
    local theme = self.Theme
    local color = options.Default or Color3.fromRGB(91, 124, 250)

    local palette = {
        Color3.fromRGB(91, 124, 250), Color3.fromRGB(0, 170, 255), Color3.fromRGB(70, 200, 145),
        Color3.fromRGB(245, 185, 70), Color3.fromRGB(226, 80, 93), Color3.fromRGB(180, 100, 240),
        Color3.fromRGB(255, 255, 255), Color3.fromRGB(200, 205, 215), Color3.fromRGB(120, 130, 150),
        Color3.fromRGB(40, 45, 58), Color3.fromRGB(90, 60, 45), Color3.fromRGB(60, 150, 110),
        Color3.fromRGB(230, 110, 160), Color3.fromRGB(120, 200, 80), Color3.fromRGB(255, 140, 60),
        Color3.fromRGB(80, 90, 220), Color3.fromRGB(30, 200, 210), Color3.fromRGB(190, 60, 70),
    }

    local row = create("Frame", {
        Size = UDim2.fromScale(1, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        ZIndex = 7,
    })

    local button = create("TextButton", {
        Size = UDim2.fromScale(1, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        MinimumSize = UDim2.fromOffset(0, 34),
        BackgroundColor3 = theme.Element,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamMedium,
        Text = "   " .. (options.Title or "Color"),
        TextColor3 = theme.Text,
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 8,
    }, {
        create("UICorner", { CornerRadius = UDim.new(0, 7) }),
        create("UIPadding", { PaddingRight = UDim.new(0, 10) }),
    }, row)
    addHover(button, theme.Element, theme.ElementHover)

    local preview = create("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.fromScale(1, 0.5),
        Size = UDim2.fromOffset(20, 20),
        BackgroundColor3 = color,
        BorderSizePixel = 0,
        ZIndex = 9,
    }, {
        create("UICorner", { CornerRadius = UDim.new(0, 5) }),
        create("UIStroke", { Color = theme.Text, Transparency = 0.6, Thickness = 1 }),
    }, button)

    local columns = 9
    local gridRows = math.ceil(#palette / columns)
    local list = create("Frame", {
        Size = UDim2.fromScale(1, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = theme.Panel,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 8,
    }, {
        create("UICorner", { CornerRadius = UDim.new(0, 7) }),
        create("UIStroke", { Color = theme.Outline, Transparency = 0.5, Thickness = 1 }),
        create("UIGridLayout", {
            CellSize = UDim2.fromOffset(28, 28),
            CellPadding = UDim2.fromOffset(6, 6),
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalAlignment = Enum.HorizontalAlignment.Center,
            SortOrder = Enum.SortOrder.LayoutOrder,
        }),
        create("UIPadding", {
            PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8),
            PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8),
        }),
    }, row)
    list.Size = UDim2.fromOffset(0, gridRows * 34 + 16)

    local element = {}

    local function apply(invoke)
        preview.BackgroundColor3 = color
        if invoke and options.Callback then
            options.Callback(color)
        end
    end

    button.MouseButton1Click:Connect(function()
        list.Visible = not list.Visible
        self.Tab:UpdateCanvas()
    end)

    for index, swatchColor in ipairs(palette) do
        local swatch = create("TextButton", {
            BackgroundColor3 = swatchColor,
            BorderSizePixel = 0,
            Font = Enum.Font.Gotham,
            Text = "",
            LayoutOrder = index,
            ZIndex = 9,
        }, {
            create("UICorner", { CornerRadius = UDim.new(0, 6) }),
            create("UIStroke", { Color = theme.Text, Transparency = 0.75, Thickness = 1 }),
        }, list)
        swatch.MouseButton1Click:Connect(function()
            color = swatchColor
            apply(true)
            list.Visible = false
            self.Tab:UpdateCanvas()
        end)
    end

    function element:Get()
        return color
    end

    function element:Set(newColor, silent)
        color = newColor
        apply(not silent)
        return element
    end

    self:_register(element, "ColorPicker", options)
    self:_add(row)
    return element
end

-- Saved config manager. Adds a dropdown of every saved config plus the
-- Save / Load / Refresh / Delete actions, without reopening the UI.
function Section:Configs(options)
    options = options or {}
    local library = self.Tab.Window.Library
    if not library then return nil end

    local nameBox = options.NameElement

    local function getNames()
        local names = {}
        for name in pairs(library.Configs) do
            names[#names + 1] = name
        end
        table.sort(names)
        if #names == 0 then
            names = { "No saved configs" }
        end
        return names
    end

    local names = getNames()
    local dropdown = self:Dropdown({
        Title = options.DropdownTitle or "Saved Configs",
        Options = names,
        Default = options.Default or names[1],
        Callback = function(name)
            if options.OnSelect then options.OnSelect(name) end
        end,
    })

    local function currentName()
        if nameBox and nameBox.Text ~= nil and nameBox.Text ~= "" then
            return nameBox.Text
        end
        return options.DefaultName or "config1"
    end

    self:Button({
        Title = "Save Config",
        Callback = function()
            local name = currentName()
            library.Configs[name] = library:GetConfig()
            dropdown:Refresh(getNames(), name)
            if options.OnSave then options.OnSave(name) end
        end,
    })

    self:Button({
        Title = "Load Config",
        Callback = function()
            local name = dropdown:Get()
            if name == "No saved configs" then return end
            library:ApplyConfig(library.Configs[name])
            if options.OnLoad then options.OnLoad(name) end
        end,
    })

    self:Button({
        Title = "Refresh List",
        Callback = function()
            dropdown:Refresh(getNames(), dropdown:Get(), true)
        end,
    })

    self:Button({
        Title = "Delete Config",
        Danger = true,
        Callback = function()
            local name = dropdown:Get()
            if name == "No saved configs" then return end
            library.Configs[name] = nil
            dropdown:Refresh(getNames(), getNames()[1])
            if options.OnDelete then options.OnDelete(name) end
        end,
    })

    return dropdown
end

return Library
