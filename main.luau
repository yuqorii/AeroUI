-- AeroUI v2 - dependency-free Roblox Luau UI library
-- ModuleScript name: AeroUI
-- Uses explicit layout sizes instead of AutomaticSize for executor reliability.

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

local connections = {}
local dragConnections = {}
local sharedEnv = (typeof(getgenv) == "function" and getgenv()) or _G
local CURRENT_KEY = "__AeroUI_CurrentLibrary__"
local CONFIG_KEY = "__AeroUI_Configs__"
local currentLibrary = sharedEnv[CURRENT_KEY]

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

local Theme = {
    Background   = Color3.fromRGB(13, 15, 20),
    Panel        = Color3.fromRGB(19, 22, 30),
    Section      = Color3.fromRGB(27, 31, 41),
    Element      = Color3.fromRGB(36, 42, 55),
    ElementHover = Color3.fromRGB(47, 54, 70),
    Text         = Color3.fromRGB(240, 243, 250),
    DimText      = Color3.fromRGB(151, 160, 179),
    Accent       = Color3.fromRGB(100, 132, 255),
    AccentSoft   = Color3.fromRGB(0, 201, 255),
    Outline      = Color3.fromRGB(51, 59, 76),
    Off          = Color3.fromRGB(63, 71, 87),
    Danger       = Color3.fromRGB(232, 86, 99),
    Success      = Color3.fromRGB(72, 205, 148),
}

local WIDTH = 780
local HEIGHT = 520
local TOPBAR = 50
local SIDEBAR = 180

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
        Transparency = transparency or 0.5,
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
    duration = duration or 0.15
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
    window.Width = options.Width or WIDTH
    window.Height = options.Height or HEIGHT

    local theme = window.Theme
    local width, height = window.Width, window.Height
    local viewport = Camera and Camera.ViewportSize or Vector2.new(1920, 1080)

    local shadow = create("Frame", {
        Name = "Shadow",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromOffset(0, 8),
        Size = UDim2.fromOffset(width, height),
        BackgroundColor3 = Color3.fromRGB(0, 0, 0),
        BackgroundTransparency = 0.62,
        BorderSizePixel = 0,
        ZIndex = 1,
    }, { corner(14) }, self.Gui)

    local main = create("Frame", {
        Name = options.Name or "MainWindow",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = options.Position or UDim2.fromOffset(viewport.X / 2, viewport.Y / 2),
        Size = UDim2.fromOffset(width, height),
        BackgroundColor3 = theme.Background,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 2,
    }, {
        corner(14),
        stroke(theme.Outline, 0.28, 1),
        create("UIScale", { Scale = 1 }),
        create("Frame", {
            Size = UDim2.new(1, -28, 0, 1),
            Position = UDim2.fromOffset(14, 0),
            BackgroundColor3 = Color3.fromRGB(255, 255, 255),
            BackgroundTransparency = 0.92,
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
        Size = UDim2.new(1, 0, 0, TOPBAR),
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
        Name = "BrandMark",
        Position = UDim2.fromOffset(14, 15),
        Size = UDim2.fromOffset(4, 20),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, { corner(2) }, topbar)

    local title = create("TextLabel", {
        Name = "Title",
        Position = UDim2.fromOffset(28, 0),
        Size = UDim2.new(0, 340, 0, TOPBAR),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = options.Title or "AeroUI",
        TextColor3 = theme.Text,
        TextSize = 16,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 4,
    }, {}, topbar)

    if options.Subtitle then
        title.RichText = true
        title.Text = string.format('<font color="#%s">%s</font> <font color="#%s">%s</font>',
            theme.Text:ToHex(), options.Title or "AeroUI", theme.DimText:ToHex(), options.Subtitle)
    end

    create("TextLabel", {
        Name = "DragHint",
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -76, 0, 0),
        Size = UDim2.new(0, 120, 0, TOPBAR),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        Text = "DRAG TO MOVE",
        TextColor3 = theme.DimText,
        TextSize = 9,
        TextXAlignment = Enum.TextXAlignment.Right,
        ZIndex = 4,
    }, {}, topbar)

    create("Frame", {
        Name = "AccentLine",
        Size = UDim2.new(1, 0, 0, 2),
        Position = UDim2.fromScale(0, 1),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, {}, topbar)

    local minimize = create("TextButton", {
        Name = "Minimize",
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -44, 0.5, 0),
        Size = UDim2.fromOffset(30, 30),
        BackgroundColor3 = theme.Element,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamBold,
        Text = "-",
        TextColor3 = theme.Text,
        TextSize = 18,
        ZIndex = 6,
    }, { corner(8) }, topbar)
    addHover(minimize, theme.Element, theme.ElementHover)

    local close = create("TextButton", {
        Name = "Close",
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, 0),
        Size = UDim2.fromOffset(30, 30),
        BackgroundColor3 = theme.Element,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamBold,
        Text = "x",
        TextColor3 = theme.Text,
        TextSize = 15,
        ZIndex = 6,
    }, { corner(8) }, topbar)
    addHover(close, theme.Element, theme.Danger)

    local sidebar = create("Frame", {
        Name = "Sidebar",
        Position = UDim2.fromOffset(0, TOPBAR),
        Size = UDim2.new(0, SIDEBAR, 1, -TOPBAR),
        BackgroundColor3 = theme.Panel,
        BorderSizePixel = 0,
        ZIndex = 3,
    }, {
        create("Frame", {
            Size = UDim2.new(0, 1, 1, 0),
            Position = UDim2.fromScale(1, 0),
            BackgroundColor3 = theme.Outline,
            BorderSizePixel = 0,
            ZIndex = 4,
        }),
    }, main)
    window.Sidebar = sidebar

    local tabList = create("Frame", {
        Name = "Tabs",
        Position = UDim2.fromOffset(10, 12),
        Size = UDim2.new(1, -20, 1, -24),
        BackgroundTransparency = 1,
        ZIndex = 4,
    }, {
        create("UIListLayout", {
            Padding = UDim.new(0, 7),
            SortOrder = Enum.SortOrder.LayoutOrder,
            FillDirection = Enum.FillDirection.Vertical,
        }),
    }, sidebar)
    window.TabList = tabList

    local content = create("Frame", {
        Name = "Content",
        Position = UDim2.fromOffset(SIDEBAR, TOPBAR),
        Size = UDim2.new(1, -SIDEBAR, 1, -TOPBAR),
        BackgroundColor3 = theme.Background,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 3,
    }, {}, main)
    window.Content = content

    -- Drag: use the InputObject's own Changed event. Works across executors.
    local function startDrag(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
        local startPosition = input.Position
        local startOffset = main.Position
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
            local size = main.AbsoluteSize
            local viewport = Camera and Camera.ViewportSize or Vector2.new(1920, 1080)
            x = math.clamp(x, size.X / 2, viewport.X - size.X / 2)
            y = math.clamp(y, size.Y / 2, viewport.Y - size.Y / 2)
            main.Position = UDim2.fromOffset(x, y)
        end))
    end

    topbar.InputBegan:Connect(startDrag)
    for _, instance in ipairs(topbar:GetDescendants()) do
        if instance:IsA("GuiObject") and not instance:IsA("TextButton") then
            instance.InputBegan:Connect(startDrag)
        end
    end

    function window:_toggleCollapse()
        self.Collapsed = not self.Collapsed
        self.Sidebar.Visible = not self.Collapsed
        self.Content.Visible = not self.Collapsed
        local target = self.Collapsed and UDim2.fromOffset(width, TOPBAR) or UDim2.fromOffset(width, height)
        tween(self.Main, { Size = target }, 0.18)
        tween(self.Shadow, { Size = target }, 0.18)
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
            BackgroundColor3 = theme.Panel,
            BorderSizePixel = 0,
            Font = Enum.Font.GothamSemibold,
            Text = name,
            TextColor3 = theme.Text,
            TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 5,
        }, {
            corner(8),
            padding(14, 8),
        }, tabList)
        button.Size = UDim2.new(1, 0, 0, 40)
        tab.Button = button

        tab.Indicator = create("Frame", {
            Size = UDim2.fromOffset(3, 22),
            Position = UDim2.fromOffset(0, 9),
            BackgroundColor3 = theme.Accent,
            BorderSizePixel = 0,
            Visible = false,
            ZIndex = 6,
        }, { corner(2) }, button)

        button.MouseButton1Click:Connect(function()
            window:SelectTab(tab)
        end)
        button.MouseEnter:Connect(function()
            tween(button, { BackgroundColor3 = theme.ElementHover }, 0.12)
        end)
        button.MouseLeave:Connect(function()
            tween(button, { BackgroundColor3 = tab.Selected and theme.Element or theme.Panel }, 0.12)
        end)

        local scrolling = create("ScrollingFrame", {
            Name = name .. "Content",
            Position = UDim2.fromOffset(14, 14),
            Size = UDim2.new(1, -28, 1, -28),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            CanvasSize = UDim2.fromOffset(0, 0),
            ScrollBarThickness = 5,
            ScrollBarImageColor3 = theme.Accent,
            ScrollBarImageTransparency = 0.35,
            Visible = false,
            ZIndex = 4,
        }, {
            create("UIListLayout", {
                Padding = UDim.new(0, 12),
                SortOrder = Enum.SortOrder.LayoutOrder,
                FillDirection = Enum.FillDirection.Vertical,
            }),
            padding(0, 4, 0, 8),
        }, content)
        tab.Scrolling = scrolling
        tab.Layout = scrolling:FindFirstChildOfClass("UIListLayout")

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
        self.Shadow:Destroy()
    end

    self.Windows[main.Name] = window
    return window
end

function Tab:UpdateCanvas()
    if self._canvasPending then return end
    self._canvasPending = true
    task.spawn(function()
        task.wait()
        self._canvasPending = false
        if not self.Scrolling or not self.Scrolling.Parent then return end
        local value = self.Layout.AbsoluteContentSize.Y + 16
        if self._lastCanvas == value then return end
        self._lastCanvas = value
        self.Scrolling.CanvasSize = UDim2.fromOffset(0, value)
    end)
end

function Tab:AddSection(title, options)
    options = options or {}
    local section = setmetatable({}, Section)
    section.Tab = self
    section.Theme = self.Theme
    section.Title = title
    section.Rows = {}
    section.Collapsed = options.Collapsed == true

    local frame = create("Frame", {
        Name = title .. "Section",
        Size = UDim2.new(1, 0, 0, 62),
        BackgroundColor3 = self.Theme.Section,
        BorderSizePixel = 0,
        ZIndex = 5,
    }, {
        corner(10),
        stroke(self.Theme.Outline, 0.45, 1),
    }, self.Scrolling)
    section.Frame = frame

    local header = create("TextButton", {
        Name = "Header",
        Position = UDim2.fromOffset(12, 12),
        Size = UDim2.new(1, -24, 0, 28),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = title,
        TextColor3 = self.Theme.Text,
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 6,
    }, { padding(12, 24) }, frame)

    create("Frame", {
        Position = UDim2.fromOffset(0, 7),
        Size = UDim2.fromOffset(3, 14),
        BackgroundColor3 = self.Theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 7,
    }, { corner(2) }, header)

    local chevron = create("TextLabel", {
        Name = "Chevron",
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -4, 0.5, 0),
        Size = UDim2.fromOffset(18, 20),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = "v",
        TextColor3 = self.Theme.DimText,
        TextSize = 11,
        ZIndex = 7,
    }, {}, header)

    local body = create("Frame", {
        Name = "Body",
        Position = UDim2.fromOffset(12, 50),
        Size = UDim2.new(1, -24, 0, 0),
        BackgroundTransparency = 1,
        Visible = not section.Collapsed,
        ZIndex = 6,
    }, {
        create("UIListLayout", {
            Padding = UDim.new(0, 10),
            SortOrder = Enum.SortOrder.LayoutOrder,
            FillDirection = Enum.FillDirection.Vertical,
        }),
    }, frame)
    section.Body = body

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
    return section
end

function Section:_reflow()
    local total = 0
    local count = #self.Rows
    for _, entry in ipairs(self.Rows) do
        total = total + entry.Height
    end
    if count > 1 then
        total = total + (count - 1) * 10
    end
    self.Body.Size = UDim2.new(1, -24, 0, total)
    self.Frame.Size = UDim2.new(1, 0, 0, total + 62)
    self.Tab:UpdateCanvas()
end

function Section:_add(instance, height)
    instance.Parent = self.Body
    local index = #self.Rows + 1
    self.Rows[index] = { Instance = instance, Height = height }
    instance.LayoutOrder = index
    self:_reflow()
    return instance
end

function Section:_setHeight(instance, height)
    for _, entry in ipairs(self.Rows) do
        if entry.Instance == instance then
            entry.Height = height
            break
        end
    end
    self:_reflow()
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
    local size = math.max(20, math.ceil(#tostring(text) / 54) * 18 + 6)
    local label = create("TextLabel", {
        Size = UDim2.new(1, 0, 0, size),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        Text = text,
        TextColor3 = options.Color or self.Theme.DimText,
        TextSize = options.TextSize or 12,
        TextWrapped = true,
        TextXAlignment = options.Alignment or Enum.TextXAlignment.Left,
        ZIndex = 7,
    })
    return self:_add(label, size)
end

function Section:Divider()
    local row = create("Frame", {
        Size = UDim2.new(1, 0, 0, 12),
        BackgroundTransparency = 1,
        ZIndex = 7,
    }, {
        create("Frame", {
            Position = UDim2.fromOffset(0, 5),
            Size = UDim2.new(1, 0, 0, 1),
            BackgroundColor3 = self.Theme.Outline,
            BackgroundTransparency = 0.15,
            BorderSizePixel = 0,
            ZIndex = 7,
        }),
    })
    return self:_add(row, 12)
end

function Section:Toggle(options)
    if type(options) == "string" then options = { Title = options } end
    options = options or {}
    local theme = self.Theme
    local value = options.Default == true

    local row = create("Frame", {
        Size = UDim2.new(1, 0, 0, 38),
        BackgroundTransparency = 1,
        ZIndex = 7,
    }, {
        create("TextLabel", {
            Size = UDim2.new(1, -58, 0, 38),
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
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, 0, 0.5, 0),
        Size = UDim2.fromOffset(46, 26),
        BackgroundColor3 = value and theme.Accent or theme.Off,
        BorderSizePixel = 0,
        Text = "",
        ZIndex = 8,
    }, { corner(13) }, row)

    local knob = create("Frame", {
        Position = value and UDim2.fromOffset(24, 3) or UDim2.fromOffset(3, 3),
        Size = UDim2.fromOffset(20, 20),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BorderSizePixel = 0,
        ZIndex = 9,
    }, { corner(10) }, switch)

    local element = {}
    local function apply(animated, invoke)
        tween(switch, { BackgroundColor3 = value and theme.Accent or theme.Off }, animated and 0.16 or 0)
        tween(knob, {
            Position = value and UDim2.fromOffset(24, 3) or UDim2.fromOffset(3, 3),
        }, animated and 0.16 or 0)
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
    self:_add(row, 38)
    return element
end

function Section:Slider(options)
    if type(options) == "string" then options = { Title = options } end
    options = options or {}
    local theme = self.Theme
    local min = options.Min or 0
    local max = options.Max or 100
    if max <= min then max = min + 1 end
    local decimals = options.Decimals or 0
    local value = options.Default or min

    local row = create("Frame", {
        Size = UDim2.new(1, 0, 0, 52),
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
        Position = UDim2.fromOffset(0, 30),
        Size = UDim2.new(1, 0, 0, 8),
        BackgroundColor3 = theme.Element,
        BorderSizePixel = 0,
        Text = "",
        ZIndex = 8,
    }, { corner(4) }, row)

    local fill = create("Frame", {
        Size = UDim2.fromScale(0, 1),
        BackgroundColor3 = theme.Accent,
        BorderSizePixel = 0,
        ZIndex = 9,
    }, { corner(4) }, track)

    local knob = create("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0, 0.5),
        Size = UDim2.fromOffset(16, 16),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BorderSizePixel = 0,
        ZIndex = 10,
    }, {
        corner(8),
        stroke(theme.Accent, 0.25, 2),
    }, track)

    local element = {}
    local function format(value)
        local text
        if decimals == 0 then
            text = tostring(math.floor(value + 0.5))
        else
            text = string.format("%." .. decimals .. "f", value)
        end
        return text .. (options.Suffix or "")
    end

    local function apply(invoke)
        local percentage = math.clamp((value - min) / (max - min), 0, 1)
        fill.Size = UDim2.fromScale(percentage, 1)
        knob.Position = UDim2.fromScale(percentage, 0.5)
        valueLabel.Text = format(value)
        if invoke and options.Callback then
            options.Callback(value)
        end
    end

    local function applyFromX(x)
        local percentage = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
        value = min + (max - min) * percentage
        local multiplier = 10 ^ decimals
        value = math.floor(value * multiplier + 0.5) / multiplier
        apply(true)
    end

    track.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1
            and input.UserInputType ~= Enum.UserInputType.Touch then return end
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
    self:_add(row, 52)
    return element
end

function Section:Dropdown(options)
    if type(options) == "string" then options = { Title = options, Options = {} } end
    options = options or {}
    local theme = self.Theme
    local listOptions = options.Options or {}
    if #listOptions == 0 then listOptions = { "None" } end
    local selected = options.Default or listOptions[1]

    local row = create("Frame", {
        Size = UDim2.new(1, 0, 0, 38),
        BackgroundTransparency = 1,
        ZIndex = 7,
    })

    local button = create("TextButton", {
        Size = UDim2.new(1, 0, 0, 38),
        BackgroundColor3 = theme.Element,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamMedium,
        Text = "",
        TextColor3 = theme.Text,
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 8,
    }, {
        corner(8),
        padding(10, 10),
    }, row)
    addHover(button, theme.Element, theme.ElementHover)

    create("TextLabel", {
        Position = UDim2.fromOffset(10, 0),
        Size = UDim2.new(0.55, -10, 0, 38),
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
        Position = UDim2.new(1, -22, 0, 0),
        Size = UDim2.new(0.45, 0, 0, 38),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        Text = tostring(selected),
        TextColor3 = theme.Accent,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Right,
        ZIndex = 9,
    }, {}, button)

    local chevron = create("TextLabel", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -6, 0.5, 0),
        Size = UDim2.fromOffset(16, 20),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = "v",
        TextColor3 = theme.DimText,
        TextSize = 11,
        ZIndex = 9,
    }, {}, button)

    local list = create("Frame", {
        Name = "Options",
        Position = UDim2.fromOffset(0, 44),
        Size = UDim2.new(1, 0, 0, 0),
        BackgroundColor3 = theme.Panel,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 8,
    }, {
        corner(8),
        stroke(theme.Outline, 0.4, 1),
        create("UIListLayout", { Padding = UDim.new(0, 4) }),
        padding(5, 5, 5, 5),
    }, row)

    local element = {}
    local listHeight = 0

    local function apply(invoke)
        selectedLabel.Text = tostring(selected)
        if invoke and options.Callback then
            options.Callback(selected)
        end
    end

    local function highlight()
        for _, child in ipairs(list:GetChildren()) do
            if child:IsA("TextButton") then
                local active = child:GetAttribute("AeroValue") == tostring(selected)
                child.TextColor3 = active and theme.Accent or theme.Text
                child.BackgroundColor3 = active and theme.Element or theme.Panel
            end
        end
    end

    local function findOption(value)
        if value == nil then return nil end
        for _, option in ipairs(listOptions) do
            if tostring(option) == tostring(value) then return option end
        end
        return nil
    end

    local function setOpen(open)
        list.Visible = open
        tween(chevron, { Rotation = open and 180 or 0 }, 0.15)
        self:_setHeight(row, 38 + (open and 44 + listHeight or 0))
    end

    local function buildChoices()
        for _, child in ipairs(list:GetChildren()) do
            if child:IsA("TextButton") then child:Destroy() end
        end
        listHeight = #listOptions * 30 + math.max(0, #listOptions - 1) * 4 + 10
        list.Size = UDim2.new(1, 0, 0, listHeight)

        for index, option in ipairs(listOptions) do
            local choice = create("TextButton", {
                Size = UDim2.new(1, 0, 0, 30),
                BackgroundColor3 = theme.Panel,
                BorderSizePixel = 0,
                Font = Enum.Font.Gotham,
                Text = tostring(option),
                TextColor3 = theme.Text,
                TextSize = 12,
                TextXAlignment = Enum.TextXAlignment.Left,
                LayoutOrder = index,
                ZIndex = 9,
            }, { corner(6), padding(10, 6) }, list)
            choice:SetAttribute("AeroValue", tostring(option))
            choice.MouseButton1Click:Connect(function()
                selected = option
                apply(true)
                highlight()
                setOpen(false)
            end)
            addHover(choice, theme.Panel, theme.ElementHover)
        end
        highlight()
        self:_setHeight(row, 38 + (list.Visible and 44 + listHeight or 0))
    end

    button.MouseButton1Click:Connect(function()
        setOpen(not list.Visible)
    end)

    function element:Get() return selected end
    function element:Set(newValue, silent)
        selected = newValue
        apply(not silent)
        highlight()
        return element
    end
    function element:Refresh(newOptions, newDefault, silent)
        local incoming = newOptions or {}
        if #incoming == 0 then incoming = { "None" } end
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
    self:_add(row, 38)
    return element
end

function Section:Button(options)
    if type(options) == "string" then options = { Title = options } end
    options = options or {}
    local theme = self.Theme
    local accent = options.Danger and theme.Danger or theme.Accent

    local button = create("TextButton", {
        Size = UDim2.new(1, 0, 0, 38),
        BackgroundColor3 = theme.Element,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamSemibold,
        Text = options.Title or "Button",
        TextColor3 = theme.Text,
        TextSize = 13,
        ZIndex = 8,
    }, {
        corner(8),
        stroke(accent, 0.55, 1),
    })
    addHover(button, theme.Element, theme.ElementHover)
    button.MouseButton1Click:Connect(function()
        if options.Callback then options.Callback() end
    end)
    return self:_add(button, 38)
end

function Section:TextBox(options)
    if type(options) == "string" then options = { Title = options } end
    options = options or {}
    local theme = self.Theme

    local row = create("Frame", {
        Size = UDim2.new(1, 0, 0, 62),
        BackgroundTransparency = 1,
        ZIndex = 7,
    }, {
        create("TextLabel", {
            Size = UDim2.new(1, 0, 0, 20),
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
        Position = UDim2.fromOffset(0, 24),
        Size = UDim2.new(1, 0, 0, 36),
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
    }, { corner(8), padding(10, 10) }, row)

    box.FocusLost:Connect(function(enterPressed)
        if options.Callback then
            options.Callback(box.Text, enterPressed)
        end
    end)

    self:_add(row, 62)
    return box
end

function Section:Keybind(options)
    if type(options) == "string" then options = { Title = options } end
    options = options or {}
    local theme = self.Theme
    local key = options.Default or Enum.KeyCode.Unknown
    local listening = false

    local row = create("Frame", {
        Size = UDim2.new(1, 0, 0, 38),
        BackgroundTransparency = 1,
        ZIndex = 7,
    }, {
        create("TextLabel", {
            Size = UDim2.new(1, -92, 0, 38),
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
        Position = UDim2.new(1, 0, 0.5, 0),
        Size = UDim2.fromOffset(84, 30),
        BackgroundColor3 = theme.Element,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamBold,
        Text = key.Name,
        TextColor3 = theme.Accent,
        TextSize = 12,
        ZIndex = 8,
    }, { corner(7) }, row)

    local element = {}
    local function apply(invoke)
        button.Text = key.Name
        if invoke and options.Callback then options.Callback(key) end
    end

    button.MouseButton1Click:Connect(function()
        listening = not listening
        button.Text = listening and "..." or key.Name
        button.TextColor3 = listening and theme.Success or theme.Accent
    end)

    watch(UserInputService.InputBegan:Connect(function(input, gameProcessedEvent)
        if listening then
            if input.UserInputType == Enum.UserInputType.Keyboard then
                if input.KeyCode ~= Enum.KeyCode.Escape then key = input.KeyCode end
                listening = false
                button.TextColor3 = theme.Accent
                apply(true)
            end
            return
        end
        if gameProcessedEvent then return end
        if input.UserInputType == Enum.UserInputType.Keyboard
            and input.KeyCode == key
            and key ~= Enum.KeyCode.Unknown then

            if options.ToggleWindow ~= false and self.Tab and self.Tab.Window then
                self.Tab.Window:Toggle()
            end
            if options.OnPress then options.OnPress(key) end
        end
    end))

    function element:Get() return key end
    function element:Set(newKey, silent)
        key = newKey
        apply(not silent)
        return element
    end

    self:_register(element, "Keybind", options)
    self:_add(row, 38)
    return element
end

function Section:ColorPicker(options)
    if type(options) == "string" then options = { Title = options } end
    options = options or {}
    local theme = self.Theme
    local color = options.Default or theme.Accent

    local palette = {
        Color3.fromRGB(100, 132, 255), Color3.fromRGB(0, 201, 255), Color3.fromRGB(72, 205, 148),
        Color3.fromRGB(245, 190, 80), Color3.fromRGB(232, 86, 99), Color3.fromRGB(183, 108, 255),
        Color3.fromRGB(255, 255, 255), Color3.fromRGB(205, 211, 224), Color3.fromRGB(125, 136, 158),
        Color3.fromRGB(45, 51, 66), Color3.fromRGB(98, 68, 52), Color3.fromRGB(62, 158, 118),
        Color3.fromRGB(235, 120, 170), Color3.fromRGB(128, 206, 88), Color3.fromRGB(255, 150, 70),
        Color3.fromRGB(88, 100, 232), Color3.fromRGB(35, 205, 215), Color3.fromRGB(198, 70, 82),
    }

    local row = create("Frame", {
        Size = UDim2.new(1, 0, 0, 38),
        BackgroundTransparency = 1,
        ZIndex = 7,
    })

    local button = create("TextButton", {
        Size = UDim2.new(1, 0, 0, 38),
        BackgroundColor3 = theme.Element,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamMedium,
        Text = options.Title or "Color",
        TextColor3 = theme.Text,
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 8,
    }, { corner(8), padding(10, 10) }, row)
    addHover(button, theme.Element, theme.ElementHover)

    local preview = create("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, 0),
        Size = UDim2.fromOffset(20, 20),
        BackgroundColor3 = color,
        BorderSizePixel = 0,
        ZIndex = 9,
    }, {
        corner(5),
        stroke(theme.Text, 0.65, 1),
    }, button)

    local columns = 9
    local rows = math.ceil(#palette / columns)
    local gridHeight = rows * 30 + (rows - 1) * 6 + 12

    local list = create("Frame", {
        Position = UDim2.fromOffset(0, 44),
        Size = UDim2.new(1, 0, 0, gridHeight),
        BackgroundColor3 = theme.Panel,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 8,
    }, {
        corner(8),
        stroke(theme.Outline, 0.4, 1),
        create("UIGridLayout", {
            CellSize = UDim2.fromOffset(30, 30),
            CellPadding = UDim2.fromOffset(6, 6),
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalAlignment = Enum.HorizontalAlignment.Center,
            SortOrder = Enum.SortOrder.LayoutOrder,
        }),
        padding(6, 6, 6, 6),
    }, row)

    local element = {}
    local function apply(invoke)
        preview.BackgroundColor3 = color
        if invoke and options.Callback then options.Callback(color) end
    end

    button.MouseButton1Click:Connect(function()
        list.Visible = not list.Visible
        self:_setHeight(row, 38 + (list.Visible and 44 + gridHeight or 0))
    end)

    for index, swatchColor in ipairs(palette) do
        local swatch = create("TextButton", {
            BackgroundColor3 = swatchColor,
            BorderSizePixel = 0,
            Text = "",
            LayoutOrder = index,
            ZIndex = 9,
        }, { corner(6), stroke(theme.Text, 0.78, 1) }, list)
        swatch.MouseButton1Click:Connect(function()
            color = swatchColor
            apply(true)
            list.Visible = false
            self:_setHeight(row, 38)
        end)
    end

    function element:Get() return color end
    function element:Set(newColor, silent)
        color = newColor
        apply(not silent)
        return element
    end

    self:_register(element, "ColorPicker", options)
    self:_add(row, 38)
    return element
end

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
        if #names == 0 then names = { "No saved configs" } end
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
