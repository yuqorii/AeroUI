--[[
	AmiriLib 1.0.0

	Library:CreateWindow{ Title, Version, Logo, Width, Height, Scale, ToggleKey, UserCard }
	Window:AddTab{ Name, Category, Icon }                      -> Tab
	Tab:AddSection(name, "Left"|"Right", { Collapsible, Collapsed }) -> Section
	Tab:AddConfigManager(side) / Tab:AddThemeManager(side)

	Section:AddToggle   { Name, Default, Flag, Callback, Tooltip }      :Set :Get :Toggle :AddKeybind
	Section:AddSlider   { Name, Min, Max, Default, Increment, Decimals, Suffix, Flag, Callback }  :Set :Get :SetRange
	Section:AddDropdown { Name, Options, Default, Multi, AllowNone, Width, Placeholder, Flag, Callback, Refresh }
	                    :Set :Get :SetOptions :AddOption :RemoveOption :SelectAll :Clear :RefreshOptions
	Section:AddKeybind  { Name, Default, Mode = "Hold"|"Toggle"|"Always", MenuToggle, Flag, Callback(state), OnClick }
	                    :Set(key, mode) :Get :GetState :SetMode :GetMode :OnStateChanged :OnClick
	Section:AddButton   { Name, Callback, Confirm }                     :Fire :SetText
	Section:AddTextbox  { Name, Default, Placeholder, Numeric, Live, ClearOnFocus, Flag, Callback }
	Section:AddLabel    { Name }  /  Section:AddDivider()

	Every element: :OnChanged(fn) :SetVisible :SetDisabled :SetText :SetTooltip :Reset :Destroy
	Library: Flags, Options, Notify, SetTheme, SetAccent, SaveConfig, LoadConfig, DeleteConfig,
	         ListConfigs, ExportConfig, ImportConfig, SetAutoload, LoadAutoload, ResetAll, Unload
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer

local Library = {
	Version = "1.0.0",
	Flags = {},
	Options = {},
	ConfigFolder = "AmiriLib",
	Theme = {
		Background = Color3.fromRGB(12, 12, 15),
		Sidebar = Color3.fromRGB(15, 15, 19),
		Section = Color3.fromRGB(17, 17, 21),
		Element = Color3.fromRGB(27, 27, 33),
		Stroke = Color3.fromRGB(34, 34, 41),
		Text = Color3.fromRGB(236, 236, 242),
		SubText = Color3.fromRGB(122, 122, 134),
		Accent = Color3.fromRGB(168, 105, 250),
		AccentDark = Color3.fromRGB(40, 27, 62),
		Off = Color3.fromRGB(78, 78, 88),
	},
	ThemePresets = {
		Amiri = { Accent = Color3.fromRGB(168, 105, 250) },
		Crimson = { Accent = Color3.fromRGB(235, 70, 95) },
		Ocean = { Accent = Color3.fromRGB(64, 156, 255) },
		Emerald = { Accent = Color3.fromRGB(52, 211, 153) },
		Amber = { Accent = Color3.fromRGB(245, 166, 35) },
		Mono = { Accent = Color3.fromRGB(200, 200, 208) },
	},
	_conns = {},
	_themed = {},
	_binds = {},
	_unloadCallbacks = {},
	_tipToken = 0,
}

local function deriveTheme()
	local T = Library.Theme
	T.AccentDark = T.Accent:Lerp(T.Background, 0.78)
end
deriveTheme()

----------------------------------------------------------------------
-- classes
----------------------------------------------------------------------
local Element = {}
Element.__index = Element
local function subclass()
	local c = {}
	c.__index = c
	return setmetatable(c, { __index = Element })
end
local Toggle, Slider, Dropdown, Keybind, Textbox, Button, Label, Divider =
	subclass(), subclass(), subclass(), subclass(), subclass(), subclass(), subclass(), subclass()
local Section = {}
Section.__index = Section
local Tab = {}
Tab.__index = Tab
local Window = {}
Window.__index = Window

----------------------------------------------------------------------
-- helpers
----------------------------------------------------------------------
local TI = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local function tween(inst, props, info)
	local t = TweenService:Create(inst, info or TI, props)
	t:Play()
	return t
end

local function apply(inst, props, instant)
	if instant then
		for k, v in pairs(props) do inst[k] = v end
	else
		tween(inst, props)
	end
end

local function connect(signal, fn)
	local c = signal:Connect(fn)
	table.insert(Library._conns, c)
	return c
end

local function nextOrder(obj)
	obj._order = (obj._order or 0) + 1
	return obj._order
end

local function normalize(opts)
	if type(opts) == "string" then return { Name = opts } end
	return opts or {}
end

local function newSignal()
	local s = { _h = {} }
	function s:Connect(fn)
		table.insert(self._h, fn)
		return {
			Disconnect = function()
				local i = table.find(s._h, fn)
				if i then table.remove(s._h, i) end
			end,
		}
	end
	function s:Fire(...)
		for _, fn in ipairs(table.clone(self._h)) do task.spawn(fn, ...) end
	end
	return s
end

local function create(class, props, children)
	local inst = Instance.new(class)
	local parent
	for k, v in pairs(props or {}) do
		if k == "Parent" then parent = v else inst[k] = v end
	end
	for _, child in ipairs(children or {}) do child.Parent = inst end
	inst.Parent = parent
	return inst
end

local function themed(inst, map)
	for prop, key in pairs(map) do inst[prop] = Library.Theme[key] end
	table.insert(Library._themed, function()
		if not inst.Parent then return false end
		for prop, key in pairs(map) do inst[prop] = Library.Theme[key] end
		return true
	end)
	return inst
end

local function onTheme(owner, fn)
	table.insert(Library._themed, function()
		if not owner.Parent then return false end
		fn()
		return true
	end)
end

local function frame(props, children)
	props.BorderSizePixel = 0
	return create("Frame", props, children)
end

local function textLabel(props, children)
	local p = {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamSemibold,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Library.Theme.Text,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}
	for k, v in pairs(props) do p[k] = v end
	return create("TextLabel", p, children)
end

local function textButton(props, children)
	local p = {
		AutoButtonColor = false,
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		Text = "",
		Font = Enum.Font.GothamSemibold,
		TextSize = 12,
		TextColor3 = Library.Theme.Text,
	}
	for k, v in pairs(props) do p[k] = v end
	return create("TextButton", p, children)
end

local function corner(r, parent)
	return create("UICorner", { CornerRadius = UDim.new(0, r), Parent = parent })
end

local function stroke(key, thickness, parent)
	local s = create("UIStroke", {
		Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = parent,
	})
	return themed(s, { Color = key or "Stroke" })
end

local function padding(top, right, bottom, left, parent)
	return create("UIPadding", {
		PaddingTop = UDim.new(0, top or 0),
		PaddingRight = UDim.new(0, right or 0),
		PaddingBottom = UDim.new(0, bottom or 0),
		PaddingLeft = UDim.new(0, left or 0),
		Parent = parent,
	})
end

local function listLayout(props)
	local p = { SortOrder = Enum.SortOrder.LayoutOrder }
	for k, v in pairs(props or {}) do p[k] = v end
	return create("UIListLayout", p)
end

local function decimalsOf(n)
	local s = string.format("%.6f", n)
	s = s:gsub("0+$", "")
	local dot = s:find(".", 1, true)
	if not dot then return 0 end
	return #s - dot
end

local function chevron(parent)
	local holder = frame({
		Parent = parent,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(1, -13, 0.5, 0),
		Size = UDim2.fromOffset(10, 10),
	})
	for _, s in ipairs({ -1, 1 }) do
		local bar = frame({
			Parent = holder,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, s * 3, 0.5, 0),
			Size = UDim2.fromOffset(7, 2),
			Rotation = -s * 40,
		}, { corner(1) })
		themed(bar, { BackgroundColor3 = "SubText" })
	end
	return holder
end

local function makeIcon(parent, icon)
	local holder = frame({
		Parent = parent,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 10, 0.5, 0),
		Size = UDim2.fromOffset(16, 16),
	})
	local inst, prop
	if type(icon) == "number" or (type(icon) == "string" and icon:find("^rbxasset")) then
		inst = create("ImageLabel", {
			Parent = holder,
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			Image = type(icon) == "number" and ("rbxassetid://" .. icon) or icon,
		})
		prop = "ImageColor3"
	elseif type(icon) == "string" and icon ~= "" then
		inst = textLabel({
			Parent = holder,
			Size = UDim2.fromScale(1, 1),
			Text = icon,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextSize = 14,
		})
		prop = "TextColor3"
	else
		inst = frame({
			Parent = holder,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(6, 6),
			Rotation = 45,
		}, { corner(1) })
		prop = "BackgroundColor3"
	end
	return function(color) inst[prop] = color end
end

local function resolveKey(key)
	if key == nil or key == false then return nil end
	if typeof(key) == "EnumItem" then
		if key == Enum.KeyCode.Unknown then return nil end
		return key
	end
	if type(key) == "string" then
		local ok, v = pcall(function() return Enum.KeyCode[key] end)
		if ok and v then return v end
		ok, v = pcall(function() return Enum.UserInputType[key] end)
		if ok and v then return v end
	end
	return nil
end

local function keyMatches(key, input)
	if not key then return false end
	if key.EnumType == Enum.KeyCode then return input.KeyCode == key end
	return input.UserInputType == key
end

local function keyName(key)
	if not key then return "None" end
	if key.EnumType == Enum.UserInputType then
		local n = key.Name:match("^MouseButton(%d)$")
		return n and ("MB" .. n) or key.Name
	end
	local n = key.Name
	n = n:gsub("^Left", "L"):gsub("^Right", "R")
	return n
end

local function getGuiParent()
	local ok, hui = pcall(function() return gethui and gethui() end)
	if ok and hui then return hui end
	local ok2 = pcall(function() return CoreGui.Name end)
	if ok2 then return CoreGui end
	return LocalPlayer:WaitForChild("PlayerGui")
end

local function fsReady()
	return type(writefile) == "function" and type(readfile) == "function" and type(isfolder) == "function"
		and type(makefolder) == "function" and type(isfile) == "function" and type(listfiles) == "function"
end

local function safeName(name)
	return (tostring(name):gsub("[^%w%-%_ ]", ""))
end

----------------------------------------------------------------------
-- library level: theme, overlays, notifications, config
----------------------------------------------------------------------
function Library:SetTheme(tbl)
	for k, v in pairs(tbl) do
		if self.Theme[k] ~= nil then self.Theme[k] = v end
	end
	deriveTheme()
	local keep = {}
	for _, fn in ipairs(self._themed) do
		if fn() then table.insert(keep, fn) end
	end
	self._themed = keep
end

function Library:SetAccent(color)
	self:SetTheme({ Accent = color })
end

function Library:_closeOverlays()
	if self._closeDropdown then self._closeDropdown() end
end

function Library:OnUnload(fn)
	table.insert(self._unloadCallbacks, fn)
end

function Library:Unload()
	for _, cb in ipairs(self._unloadCallbacks) do pcall(cb) end
	self._unloadCallbacks = {}
	for _, c in ipairs(self._conns) do pcall(function() c:Disconnect() end) end
	self._conns = {}
	if self._gui then self._gui:Destroy() end
	self._gui, self._overlay, self._notifHolder, self._tip, self._tipLabel, self.Window = nil, nil, nil, nil, nil, nil
	self._closeDropdown, self._listening = nil, nil
	self.Flags, self.Options, self._binds, self._themed = {}, {}, {}, {}
end

function Library:SetFlag(flag, value)
	local el = self.Options[flag]
	if el and el.Set then el:Set(value) end
end

function Library:GetFlag(flag)
	return self.Flags[flag]
end

function Library:ResetAll()
	for _, el in pairs(self.Options) do
		if el.Reset then pcall(el.Reset, el) end
	end
end

function Library:Notify(opts)
	if type(opts) == "string" then opts = { Content = opts } end
	local holder = self._notifHolder
	if not holder then return end
	local T = self.Theme
	local duration = opts.Duration or 4
	local colors = {
		Info = T.Accent,
		Success = Color3.fromRGB(80, 200, 120),
		Warning = Color3.fromRGB(245, 180, 60),
		Error = Color3.fromRGB(235, 80, 90),
	}
	local accent = colors[opts.Type or "Info"] or T.Accent
	self._notifOrder = (self._notifOrder or 0) + 1
	local wrapper = frame({
		Parent = holder,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = self._notifOrder,
	})
	local card = frame({
		Parent = wrapper,
		Position = UDim2.new(1, 30, 0, 0),
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = T.Section,
	}, {
		corner(6),
		padding(10, 12, 12, 12),
		listLayout({ Padding = UDim.new(0, 3) }),
	})
	stroke("Stroke", 1, card)
	if opts.Title and opts.Title ~= "" then
		textLabel({
			Parent = card,
			LayoutOrder = 1,
			Size = UDim2.new(1, 0, 0, 14),
			Text = opts.Title,
			Font = Enum.Font.GothamBold,
			TextColor3 = accent,
		})
	end
	textLabel({
		Parent = card,
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Text = tostring(opts.Content or ""),
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = T.SubText,
	})
	local bar = frame({
		Parent = card,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, -12, 1, 12),
		Size = UDim2.new(1, 24, 0, 2),
		BackgroundColor3 = accent,
		ZIndex = 2,
	})
	tween(card, { Position = UDim2.new(0, 0, 0, 0) }, TweenInfo.new(0.25, Enum.EasingStyle.Quad))
	tween(bar, { Size = UDim2.new(0, 0, 0, 2) }, TweenInfo.new(duration, Enum.EasingStyle.Linear))
	task.delay(duration, function()
		if not card.Parent then return end
		tween(card, { Position = UDim2.new(1, 30, 0, 0) }, TweenInfo.new(0.25, Enum.EasingStyle.Quad))
		task.wait(0.28)
		wrapper:Destroy()
	end)
end

function Library:_configDir()
	local root = self.ConfigFolder
	if not isfolder(root) then makefolder(root) end
	local dir = root .. "/configs"
	if not isfolder(dir) then makefolder(dir) end
	return dir
end

function Library:GetData()
	local data = {}
	for flag, el in pairs(self.Options) do
		if el.Serialize and not el.NoSave then data[flag] = el:Serialize() end
	end
	return data
end

function Library:LoadData(data)
	if type(data) ~= "table" then return false end
	for flag, value in pairs(data) do
		local el = self.Options[flag]
		if el and el.Deserialize then pcall(el.Deserialize, el, value) end
	end
	return true
end

function Library:ExportConfig()
	return HttpService:JSONEncode(self:GetData())
end

function Library:ImportConfig(json)
	local ok, data = pcall(HttpService.JSONDecode, HttpService, json)
	if not ok then return false, "invalid json" end
	return self:LoadData(data)
end

function Library:ListConfigs()
	if not fsReady() then return {} end
	local out = {}
	local ok, files = pcall(function() return listfiles(self:_configDir()) end)
	if not ok then return out end
	for _, path in ipairs(files) do
		local name = path:match("([^/\\]+)%.json$")
		if name then table.insert(out, name) end
	end
	table.sort(out)
	return out
end

function Library:SaveConfig(name)
	name = safeName(name or "")
	if name == "" then return false, "empty name" end
	if not fsReady() then return false, "filesystem unavailable" end
	local ok, err = pcall(function()
		writefile(self:_configDir() .. "/" .. name .. ".json", self:ExportConfig())
	end)
	return ok, (not ok) and tostring(err) or nil
end

function Library:LoadConfig(name)
	name = safeName(name or "")
	if name == "" then return false, "empty name" end
	if not fsReady() then return false, "filesystem unavailable" end
	local path = self:_configDir() .. "/" .. name .. ".json"
	if not isfile(path) then return false, "not found" end
	local ok, raw = pcall(readfile, path)
	if not ok then return false, tostring(raw) end
	return self:ImportConfig(raw)
end

function Library:DeleteConfig(name)
	name = safeName(name or "")
	if name == "" then return false, "empty name" end
	if not fsReady() or type(delfile) ~= "function" then return false, "filesystem unavailable" end
	local path = self:_configDir() .. "/" .. name .. ".json"
	if not isfile(path) then return false, "not found" end
	local ok, err = pcall(delfile, path)
	return ok, (not ok) and tostring(err) or nil
end

function Library:SetAutoload(name)
	if not fsReady() then return false, "filesystem unavailable" end
	local ok, err = pcall(function()
		self:_configDir()
		writefile(self.ConfigFolder .. "/autoload.txt", safeName(name or ""))
	end)
	return ok, (not ok) and tostring(err) or nil
end

function Library:GetAutoload()
	if not fsReady() then return nil end
	local path = self.ConfigFolder .. "/autoload.txt"
	if not isfile(path) then return nil end
	local ok, raw = pcall(readfile, path)
	if ok and raw ~= "" then return raw end
	return nil
end

function Library:LoadAutoload()
	local name = self:GetAutoload()
	if not name then return false, "no autoload set" end
	return self:LoadConfig(name)
end

----------------------------------------------------------------------
-- element base
----------------------------------------------------------------------
local function register(el, opts)
	if not opts.Flag then return end
	el.Flag = opts.Flag
	Library.Options[opts.Flag] = el
end

local function newElement(section, opts, class, height)
	local el = setmetatable({}, class)
	el.Section, el.Tab, el.Window = section, section.Tab, section.Window
	el.Name = opts.Name or ""
	el.Tooltip = opts.Tooltip
	el.Changed = newSignal()
	el.Disabled = false
	el._hidden, el._searchHidden = false, false
	el._callback = opts.Callback
	el.Row = frame({
		Name = "Row",
		Parent = section.Body,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, height or 30),
		LayoutOrder = nextOrder(section),
	})
	el._label = themed(textLabel({
		Parent = el.Row,
		Position = UDim2.fromOffset(10, 0),
		Size = UDim2.new(1, -20, 1, 0),
		Text = el.Name,
	}), { TextColor3 = "Text" })
	el._blocker = themed(textButton({
		Parent = el.Row,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 0.4,
		ZIndex = 10,
		Visible = false,
	}), { BackgroundColor3 = "Section" })

	el.Row.MouseEnter:Connect(function()
		if not el.Tooltip then return end
		Library._tipToken += 1
		local token = Library._tipToken
		task.delay(0.5, function()
			if Library._tipToken == token and el.Tooltip and Library._tip and not Library._closeDropdown then
				local m = UserInputService:GetMouseLocation()
				Library._tipLabel.Text = el.Tooltip
				Library._tip.Position = UDim2.fromOffset(m.X + 14, m.Y + 18)
				Library._tip.Visible = true
			end
		end)
	end)
	el.Row.MouseLeave:Connect(function()
		Library._tipToken += 1
		if Library._tip then Library._tip.Visible = false end
	end)

	table.insert(section.Elements, el)
	register(el, opts)
	if opts.Disabled then el:SetDisabled(true) end
	if opts.Visible == false then el:SetVisible(false) end
	return el
end

function Element:_fire(...)
	if self._callback then task.spawn(self._callback, ...) end
	self.Changed:Fire(...)
end
function Element:OnChanged(fn) return self.Changed:Connect(fn) end
function Element:_applyVisibility()
	self.Row.Visible = (not self._hidden) and (not self._searchHidden)
end
function Element:SetVisible(v)
	self._hidden = not v
	self:_applyVisibility()
	self.Section:_refreshVisible()
end
function Element:GetVisible() return not self._hidden end
function Element:SetDisabled(d)
	self.Disabled = d and true or false
	self._blocker.Visible = self.Disabled
end
function Element:SetText(t)
	self.Name = tostring(t)
	self._label.Text = self.Name
end
function Element:SetTooltip(t) self.Tooltip = t end
function Element:Get() return self.Value end
function Element:Reset()
	if self._default ~= nil and self.Set then self:Set(self._default) end
end
function Element:Serialize() return self.Value end
function Element:Deserialize(v) self:Set(v) end
function Element:Destroy()
	if self.Flag then
		Library.Options[self.Flag] = nil
		Library.Flags[self.Flag] = nil
	end
	if self.Keybind then self.Keybind:Destroy() end
	local list = self.Section.Elements
	local i = table.find(list, self)
	if i then table.remove(list, i) end
	self.Row:Destroy()
	self.Section:_refreshVisible()
end

----------------------------------------------------------------------
-- toggle
----------------------------------------------------------------------
function Section:AddToggle(opts)
	opts = normalize(opts)
	local el = newElement(self, opts, Toggle, 30)
	el._default = opts.Default == true
	el.Value = el._default
	el._label.Size = UDim2.new(1, -60, 1, 0)

	local track = frame({
		Parent = el.Row,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.fromOffset(30, 16),
		BackgroundColor3 = Library.Theme.Element,
	}, { corner(8) })
	stroke("Stroke", 1, track)
	local knob = frame({
		Parent = track,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 3, 0.5, 0),
		Size = UDim2.fromOffset(10, 10),
		BackgroundColor3 = Library.Theme.Off,
	}, { corner(5) })
	local hit = textButton({ Parent = el.Row, Size = UDim2.fromScale(1, 1), ZIndex = 2 })
	hit.Activated:Connect(function() el:Toggle() end)

	function el:_render(instant)
		local T = Library.Theme
		local on = self.Value
		apply(track, { BackgroundColor3 = on and T.Accent or T.Element }, instant)
		apply(knob, {
			Position = on and UDim2.new(1, -13, 0.5, 0) or UDim2.new(0, 3, 0.5, 0),
			BackgroundColor3 = on and Color3.new(1, 1, 1) or T.Off,
		}, instant)
	end
	onTheme(track, function() el:_render(true) end)
	el:_render(true)
	if el.Flag then Library.Flags[el.Flag] = el.Value end
	return el
end

function Toggle:Set(v, silent)
	v = v and true or false
	local changed = v ~= self.Value
	self.Value = v
	if self.Flag then Library.Flags[self.Flag] = v end
	self:_render()
	if changed and not silent then self:_fire(v) end
end
function Toggle:Toggle() self:Set(not self.Value) end
function Toggle:Deserialize(v)
	if type(v) == "boolean" then self:Set(v) end
end
function Toggle:AddKeybind(opts)
	opts = normalize(opts)
	if opts.Mode == nil then opts.Mode = "Toggle" end
	local bind = setmetatable({
		Name = self.Name .. " Keybind",
		Row = self.Row,
		Section = self.Section,
		Tab = self.Tab,
		Window = self.Window,
		Disabled = false,
		_sub = true,
		_linked = self,
	}, Keybind)
	bind._callback = opts.Callback
	bind._onClick = opts.OnClick
	register(bind, opts)
	self:_initBindBox(bind, opts)
	self.Keybind = bind
	return bind
end

----------------------------------------------------------------------
-- keybind
----------------------------------------------------------------------
local function initBind(bind, opts, rightOffset, width)
	bind.Changed = bind.Changed or newSignal()
	bind.StateChanged = newSignal()
	bind.Clicked = newSignal()
	bind._onClick = bind._onClick or opts.OnClick
	bind.Key = resolveKey(opts.Default)
	bind.Mode = (opts.Mode == "Toggle" or opts.Mode == "Always") and opts.Mode or "Hold"
	bind.State = false
	bind.ModeCycle = opts.ModeCycle ~= false
	bind._menuToggle = opts.MenuToggle == true
	bind._default = { Key = bind.Key, Mode = bind.Mode }

	bind.Box = textButton({
		Parent = bind.Row,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -rightOffset, 0.5, 0),
		Size = UDim2.fromOffset(width, 20),
		BackgroundTransparency = 0,
		Text = "None",
		TextSize = 11,
		ZIndex = 3,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, { corner(4) })
	themed(bind.Box, { BackgroundColor3 = "Element" })
	stroke("Stroke", 1, bind.Box)

	function bind:_renderBox()
		local T = Library.Theme
		if Library._listening == self then
			self.Box.Text = "..."
			self.Box.TextColor3 = T.Accent
		else
			self.Box.Text = keyName(self.Key)
			self.Box.TextColor3 = self.Key and T.Text or T.SubText
		end
	end
	onTheme(bind.Box, function() bind:_renderBox() end)

	bind.Box.Activated:Connect(function()
		if bind.Disabled then return end
		local old = Library._listening
		Library._listening = bind
		if old and old ~= bind then old:_renderBox() end
		bind:_renderBox()
	end)
	local function openModeDropdown()
		if bind.Disabled then return end
		Library:_closeOverlays()
		local overlay = Library._overlay
		if not overlay then return end

		local T = Library.Theme
		local rowH = 24
		local height = rowH * 3 + 8
		local pos, size = bind.ModeBox.AbsolutePosition, bind.ModeBox.AbsoluteSize
		local screenH = Library._gui.AbsoluteSize.Y
		local y = pos.Y + size.Y + 4
		if y + height > screenH then y = pos.Y - height - 4 end

		local catcher = textButton({ Parent = overlay, Size = UDim2.fromScale(1, 1), ZIndex = 1 })
		local panel = frame({
			Parent = overlay,
			Position = UDim2.fromOffset(pos.X, y),
			Size = UDim2.fromOffset(size.X, height),
			BackgroundColor3 = T.Element,
			ZIndex = 2,
		}, { corner(6) })
		stroke("Stroke", 1, panel)

		local list = frame({
			Parent = panel,
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(4, 4),
			Size = UDim2.new(1, -8, 1, -8),
			ZIndex = 2,
		}, { listLayout({ Padding = UDim.new(0, 2) }) })

		local closed = false
		local function close()
			if closed then return end
			closed = true
			if Library._closeDropdown == close then Library._closeDropdown = nil end
			catcher:Destroy()
			panel:Destroy()
		end

		for i, mode in ipairs({ "Hold", "Toggle", "Always" }) do
			local b = textButton({
				Parent = list,
				LayoutOrder = i,
				Size = UDim2.new(1, 0, 0, rowH),
				Text = mode,
				TextXAlignment = Enum.TextXAlignment.Center,
				TextColor3 = bind.Mode == mode and T.Accent or T.Text,
				BackgroundColor3 = T.Stroke,
				ZIndex = 3,
			}, { corner(4) })
			b.MouseEnter:Connect(function() b.BackgroundTransparency = 0 end)
			b.MouseLeave:Connect(function() b.BackgroundTransparency = 1 end)
			b.Activated:Connect(function()
				bind:SetMode(mode)
				close()
			end)
		end

		Library._closeDropdown = close
		catcher.Activated:Connect(close)
	end

	bind.ModeBox = textButton({
		Parent = bind.Row,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -rightOffset - width - 58, 0.5, 0),
		Size = UDim2.fromOffset(56, 20),
		BackgroundTransparency = 0,
		Text = bind.Mode,
		TextSize = 10,
		ZIndex = 3,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, { corner(4) })
	themed(bind.ModeBox, { BackgroundColor3 = "Element" })
	stroke("Stroke", 1, bind.ModeBox)

	function bind:_renderModeBox()
		self.ModeBox.Text = self.Mode
		self.ModeBox.TextColor3 = Library.Theme.Text
	end
	onTheme(bind.ModeBox, function() bind:_renderModeBox() end)

	bind.ModeBox.Activated:Connect(openModeDropdown)
	bind.Box.MouseButton2Click:Connect(openModeDropdown)

	table.insert(Library._binds, bind)
	bind:_renderBox()
	if bind._menuToggle and bind.Window then
		bind.Window:SetToggleKey(bind.Key)
	end
	if bind.Mode == "Always" then bind:_setState(true) end
	if bind.Flag then Library.Flags[bind.Flag] = bind.State end
end

function Toggle:_initBindBox(bind, opts)
	initBind(bind, opts, 48, 46)
	self._label.Size = UDim2.new(1, -164, 1, 0)
end

function Section:AddKeybind(opts)
	opts = normalize(opts)
	local el = newElement(self, opts, Keybind, 30)
	el._onClick = opts.OnClick
	el._label.Size = UDim2.new(1, -156, 1, 0)
	initBind(el, opts, 10, 76)
	return el
end

function Keybind:_setState(s)
	s = s and true or false
	local linked = self._linked
	if linked and self.Mode ~= "Toggle" then linked:Set(s) end
	if s == self.State then return end
	self.State = s
	if self.Flag then Library.Flags[self.Flag] = s end
	if self._callback then task.spawn(self._callback, s) end
	self.StateChanged:Fire(s)
end

function Keybind:Set(key, mode, silent)
	self.Key = resolveKey(key)
	if mode then self:SetMode(mode, true) end
	if self._menuToggle and self.Window then
		self.Window:SetToggleKey(self.Key)
	end
	self:_renderBox()
	if not silent then self.Changed:Fire(self:Serialize()) end
end

function Keybind:SetMode(mode, silent)
	if mode ~= "Hold" and mode ~= "Toggle" and mode ~= "Always" then return end
	self.Mode = mode
	if self.ModeBox and self._renderModeBox then self:_renderModeBox() end
	self:_setState(mode == "Always")
	if not silent then self.Changed:Fire(self:Serialize()) end
end

function Keybind:Get() return self.Key end
function Keybind:GetMode() return self.Mode end
function Keybind:GetState() return self.State end
function Keybind:OnStateChanged(fn) return self.StateChanged:Connect(fn) end
function Keybind:OnClick(fn) return self.Clicked:Connect(fn) end
function Keybind:Clear() self:Set(nil) end
function Keybind:Reset() self:Set(self._default.Key, self._default.Mode) end

function Keybind:Serialize()
	local key = self.Key
	return {
		Key = key and key.Name or nil,
		Type = key and (key.EnumType == Enum.KeyCode and "KeyCode" or "UserInputType") or nil,
		Mode = self.Mode,
	}
end

function Keybind:Deserialize(data)
	if type(data) ~= "table" then return end
	local key
	if data.Key and data.Type then
		local ok, v = pcall(function() return Enum[data.Type][data.Key] end)
		if ok then key = v end
	end
	self:Set(key, data.Mode)
end

function Keybind:SetDisabled(d)
	self.Disabled = d and true or false
	if self._sub then
		self.Box.Interactable = not self.Disabled
		self.Box.TextTransparency = self.Disabled and 0.5 or 0
		if self.ModeBox then
			self.ModeBox.Interactable = not self.Disabled
			self.ModeBox.TextTransparency = self.Disabled and 0.5 or 0
		end
	else
		self._blocker.Visible = self.Disabled
	end
end

function Keybind:SetVisible(v)
	if self._sub then
		self.Box.Visible = v and true or false
		if self.ModeBox then self.ModeBox.Visible = v and true or false end
	else
		Element.SetVisible(self, v)
	end
end

function Keybind:Destroy()
	local i = table.find(Library._binds, self)
	if i then table.remove(Library._binds, i) end
	if Library._listening == self then Library._listening = nil end
	if self._sub then
		if self.Flag then
			Library.Options[self.Flag] = nil
			Library.Flags[self.Flag] = nil
		end
		self.Box:Destroy()
		if self.ModeBox then self.ModeBox:Destroy() end
	else
		Element.Destroy(self)
	end
end

local function bindPress(b)
	if b.Mode == "Always" then return end
	if b.Mode == "Hold" then
		b:_setState(true)
	elseif b._linked then
		b._linked:Toggle()
		b:_setState(b._linked.Value)
	else
		b:_setState(not b.State)
	end
	b.Clicked:Fire()
	if b._onClick then task.spawn(b._onClick) end
end

----------------------------------------------------------------------
-- slider
----------------------------------------------------------------------
function Section:AddSlider(opts)
	opts = normalize(opts)
	local el = newElement(self, opts, Slider, 30)
	el.Min = opts.Min or 0
	el.Max = opts.Max or 100
	el.Increment = (opts.Increment and opts.Increment > 0) and opts.Increment or 1
	el.Suffix = opts.Suffix or ""
	el.Decimals = opts.Decimals or decimalsOf(el.Increment)
	el._label.Size = UDim2.new(1, -170, 1, 0)

	local valueBox = create("TextBox", {
		Parent = el.Row,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.fromOffset(46, 20),
		BorderSizePixel = 0,
		Font = Enum.Font.GothamSemibold,
		TextSize = 11,
		ClearTextOnFocus = false,
		TextXAlignment = Enum.TextXAlignment.Center,
		ClipsDescendants = true,
		Text = "",
		ZIndex = 2,
	}, { corner(4) })
	themed(valueBox, { BackgroundColor3 = "Element", TextColor3 = "Text" })
	stroke("Stroke", 1, valueBox)

	local hit = textButton({
		Parent = el.Row,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -64, 0.5, 0),
		Size = UDim2.fromOffset(92, 20),
		ZIndex = 2,
	})
	local bar = themed(frame({
		Parent = hit,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(1, 0, 0, 4),
	}, { corner(2) }), { BackgroundColor3 = "Element" })
	local fill = themed(frame({
		Parent = bar,
		Size = UDim2.fromScale(0, 1),
	}, { corner(2) }), { BackgroundColor3 = "Accent" })
	local knob = themed(frame({
		Parent = bar,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(10, 10),
	}, { corner(5) }), { BackgroundColor3 = "Accent" })

	function el:_format(v)
		return string.format("%." .. self.Decimals .. "f", v) .. self.Suffix
	end
	function el:_render()
		local range = self.Max - self.Min
		local a = range > 0 and (self.Value - self.Min) / range or 0
		fill.Size = UDim2.fromScale(a, 1)
		knob.Position = UDim2.fromScale(a, 0.5)
		if not valueBox:IsFocused() then valueBox.Text = self:_format(self.Value) end
	end

	el.Value = el:_snap(opts.Default or el.Min)
	el._default = el.Value
	el:_render()
	if el.Flag then Library.Flags[el.Flag] = el.Value end

	valueBox.Focused:Connect(function() valueBox.Text = tostring(el.Value) end)
	valueBox.FocusLost:Connect(function()
		local n = tonumber((valueBox.Text:gsub("[^%d%.%-]", "")))
		if n then el:Set(n) end
		el:_render()
	end)

	local dragging = false
	local function fromX(x)
		local w = hit.AbsoluteSize.X
		if w <= 0 then return end
		local a = math.clamp((x - hit.AbsolutePosition.X) / w, 0, 1)
		el:Set(el.Min + a * (el.Max - el.Min))
	end
	hit.InputBegan:Connect(function(input)
		if el.Disabled then return end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			Library:_closeOverlays()
			fromX(input.Position.X)
		end
	end)
	connect(UserInputService.InputChanged, function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			fromX(input.Position.X)
		end
	end)
	connect(UserInputService.InputEnded, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
	return el
end

function Slider:_snap(v)
	v = math.clamp(v, self.Min, self.Max)
	local steps = math.floor((v - self.Min) / self.Increment + 0.5)
	v = self.Min + steps * self.Increment
	local m = 10 ^ self.Decimals
	return math.clamp(math.floor(v * m + 0.5) / m, self.Min, self.Max)
end

function Slider:Set(v, silent)
	v = tonumber(v)
	if not v then return end
	v = self:_snap(v)
	local changed = v ~= self.Value
	self.Value = v
	if self.Flag then Library.Flags[self.Flag] = v end
	self:_render()
	if changed and not silent then self:_fire(v) end
end

function Slider:SetRange(min, max)
	if type(min) ~= "number" or type(max) ~= "number" or max <= min then return end
	self.Min, self.Max = min, max
	self:Set(self.Value, true)
end

----------------------------------------------------------------------
-- dropdown
----------------------------------------------------------------------
function Section:AddDropdown(opts)
	opts = normalize(opts)
	local el = newElement(self, opts, Dropdown, 30)
	el.Multi = opts.Multi == true
	el.AllowNone = opts.AllowNone == true or el.Multi
	el.Placeholder = opts.Placeholder or "None"
	el.Refresh = opts.Refresh
	el.Values, el.Selected = {}, {}
	for _, v in ipairs(opts.Options or opts.Values or {}) do table.insert(el.Values, tostring(v)) end

	local width = opts.Width or 140
	el._label.Size = UDim2.new(1, -(width + 20), 1, 0)
	el.Box = textButton({
		Parent = el.Row,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.fromOffset(width, 22),
		BackgroundTransparency = 0,
		ZIndex = 2,
	}, { corner(5) })
	themed(el.Box, { BackgroundColor3 = "Element" })
	stroke("Stroke", 1, el.Box)
	el._text = textLabel({
		Parent = el.Box,
		Position = UDim2.fromOffset(8, 0),
		Size = UDim2.new(1, -26, 1, 0),
		Text = el.Placeholder,
	})
	el._chev = chevron(el.Box)
	onTheme(el.Box, function() el:_renderText() end)
	el.Box.Activated:Connect(function() el:_open() end)

	if el.Multi then
		el:Set(opts.Default or {}, true)
		el._default = table.clone(el:Get())
	else
		if opts.Default ~= nil then
			el:Set(opts.Default, true)
		elseif not el.AllowNone and #el.Values > 0 then
			el:Set(el.Values[1], true)
		else
			el:_renderText()
		end
		el._default = el:Get()
	end
	return el
end

function Dropdown:_has(name) return table.find(self.Values, name) ~= nil end

function Dropdown:_list()
	local out = {}
	for _, v in ipairs(self.Values) do
		if self.Selected[v] then table.insert(out, v) end
	end
	return out
end

function Dropdown:Get()
	local list = self:_list()
	if self.Multi then return list end
	return list[1]
end

function Dropdown:_renderText()
	local list = self:_list()
	local T = Library.Theme
	self._text.Text = (#list == 0) and self.Placeholder or table.concat(list, ", ")
	self._text.TextColor3 = (#list == 0) and T.SubText or T.Text
end

function Dropdown:_syncOpen()
	if self._openRefresh then
		self._openRefresh()
	end
end

function Dropdown:_apply(new, silent)
	local before = table.concat(self:_list(), "\0")
	self.Selected = new
	local after = table.concat(self:_list(), "\0")
	if self.Flag then Library.Flags[self.Flag] = self:Get() end
	self:_renderText()
	if before ~= after and not silent then self:_fire(self:Get()) end
end

function Dropdown:Set(value, silent)
	local new = {}
	if self.Multi then
		if type(value) == "table" then
			for k, v in pairs(value) do
				local name = (type(k) == "number") and v or (v and k)
				if name and self:_has(tostring(name)) then new[tostring(name)] = true end
			end
		end
	else
		if value == nil then
			if not self.AllowNone then return end
		elseif self:_has(tostring(value)) then
			new[tostring(value)] = true
		else
			return
		end
	end
	self:_apply(new, silent)
	self:_syncOpen()
end

function Dropdown:_sanitize(silent)
	local keep = {}
	for name in pairs(self.Selected) do
		if self:_has(name) then keep[name] = true end
	end
	if not self.Multi and not self.AllowNone and next(keep) == nil and #self.Values > 0 then
		keep[self.Values[1]] = true
	end
	self:_apply(keep, silent)
	self:_syncOpen()
end

function Dropdown:SetOptions(values, silent)
	self.Values = {}
	for _, v in ipairs(values or {}) do table.insert(self.Values, tostring(v)) end
	self:_sanitize(silent)
end

function Dropdown:GetOptions() return table.clone(self.Values) end

function Dropdown:RefreshOptions()
	if self.Refresh then
		local ok, result = pcall(self.Refresh, self)
		if ok and type(result) == "table" then
			self:SetOptions(result)
		end
	end
	self:_syncOpen()
end

function Dropdown:AddOption(name)
	name = tostring(name)
	if self:_has(name) then return end
	table.insert(self.Values, name)
	self:_sanitize(true)
end

function Dropdown:RemoveOption(name)
	local i = table.find(self.Values, tostring(name))
	if not i then return end
	table.remove(self.Values, i)
	self:_sanitize()
end

function Dropdown:SelectAll()
	if not self.Multi then return end
	local all = {}
	for _, v in ipairs(self.Values) do all[v] = true end
	self:_apply(all)
	self:_syncOpen()
end

function Dropdown:Clear()
	if self.Multi or self.AllowNone then self:_apply({}) end
	self:_syncOpen()
end

function Dropdown:Reset()
	if self.Multi then self:Set(self._default) else self:Set(self._default) end
end

function Dropdown:Serialize() return self:Get() end

function Dropdown:Deserialize(v)
	if self.Multi then
		if type(v) == "table" then self:Set(v) end
	elseif v == nil or type(v) == "string" then
		self:Set(v)
	end
end

function Dropdown:_open()
	if self.Disabled then return end
	Library:_closeOverlays()
	local overlay = Library._overlay
	if not overlay then return end
	local T = Library.Theme
	local rowH, maxRows = 24, 7
	local searchable = #self.Values > 8 or self.Refresh ~= nil
	local searchH = searchable and 30 or 0
	local refreshH = self.Refresh and 28 or 0

	local function computeHeight()
		local h = math.min(#self.Values, maxRows) * rowH + 8 + searchH + refreshH
		if #self.Values == 0 then h = 32 + searchH + refreshH end
		return h
	end

	local pos, size = self.Box.AbsolutePosition, self.Box.AbsoluteSize
	local height = computeHeight()
	local screenH = Library._gui.AbsoluteSize.Y
	local y = pos.Y + size.Y + 4
	if y + height > screenH then y = pos.Y - height - 4 end

	local catcher = textButton({ Parent = overlay, Size = UDim2.fromScale(1, 1), ZIndex = 1 })
	local panel = frame({
		Parent = overlay,
		Position = UDim2.fromOffset(pos.X, y),
		Size = UDim2.fromOffset(size.X, height),
		BackgroundColor3 = T.Element,
		ZIndex = 2,
	}, { corner(6) })
	stroke("Stroke", 1, panel)

	local scroller = create("ScrollingFrame", {
		Parent = panel,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(4, 4 + searchH),
		Size = UDim2.new(1, -8, 1, -8 - searchH - refreshH),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 2,
		ScrollBarImageColor3 = T.Accent,
		ScrollingDirection = Enum.ScrollingDirection.Y,
	}, { listLayout() })

	local emptyLabel = textLabel({
		Parent = panel,
		Visible = false,
		Position = UDim2.fromOffset(0, searchH),
		Size = UDim2.new(1, 0, 1, -(searchH + refreshH)),
		Text = "No options",
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = T.SubText,
	})

	local buttons = {}
	local closed = false
	local filter = ""

	local function close()
		if closed then return end
		closed = true
		if Library._closeDropdown == close then Library._closeDropdown = nil end
		self._openRefresh, self._openClose = nil, nil
		catcher:Destroy()
		panel:Destroy()
		tween(self._chev, { Rotation = 0 })
	end

	local function recolor()
		for name, b in pairs(buttons) do
			b.TextColor3 = self.Selected[name] and Library.Theme.Accent or Library.Theme.Text
		end
	end

	local function populate()
		for _, b in pairs(buttons) do b:Destroy() end
		buttons = {}
		local order = 0
		for _, name in ipairs(self.Values) do
			if filter == "" or name:lower():find(filter, 1, true) then
				order += 1
				local b = textButton({
					Parent = scroller,
					Size = UDim2.new(1, 0, 0, rowH),
					LayoutOrder = order,
					Text = name,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTruncate = Enum.TextTruncate.AtEnd,
					BackgroundColor3 = Library.Theme.Stroke,
				}, { corner(4), padding(0, 6, 0, 8) })
				buttons[name] = b
				b.MouseEnter:Connect(function() b.BackgroundTransparency = 0 end)
				b.MouseLeave:Connect(function() b.BackgroundTransparency = 1 end)
				b.Activated:Connect(function()
					if self.Multi then
						local sel = {}
						for k in pairs(self.Selected) do sel[k] = true end
						if sel[name] then sel[name] = nil else sel[name] = true end
						self:Set(sel)
						recolor()
					else
						if self.AllowNone and self.Selected[name] then self:Set(nil) else self:Set(name) end
						close()
					end
				end)
			end
		end
		recolor()
		emptyLabel.Visible = (#self.Values == 0)
	end

	local function resize()
		local h = computeHeight()
		local p = self.Box.AbsolutePosition
		local s = self.Box.AbsoluteSize
		local ny = p.Y + s.Y + 4
		local sh = Library._gui.AbsoluteSize.Y
		if ny + h > sh then ny = p.Y - h - 4 end
		panel.Position = UDim2.fromOffset(p.X, ny)
		panel.Size = UDim2.fromOffset(s.X, h)
		scroller.Size = UDim2.new(1, -8, 1, -8 - searchH - refreshH)
	end

	local function refreshPanel()
		if closed then return end
		resize()
		populate()
	end

	if searchable then
		local search = create("TextBox", {
			Parent = panel,
			Position = UDim2.fromOffset(4, 4),
			Size = UDim2.new(1, -8, 0, 22),
			BorderSizePixel = 0,
			Font = Enum.Font.GothamSemibold,
			TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Left,
			PlaceholderText = "Search...",
			PlaceholderColor3 = T.SubText,
			TextColor3 = T.Text,
			BackgroundColor3 = T.Section,
			ClearTextOnFocus = false,
			Text = "",
		}, { corner(4), padding(0, 6, 0, 8) })
		search:GetPropertyChangedSignal("Text"):Connect(function()
			filter = search.Text:lower()
			populate()
		end)
	end

	if self.Refresh then
		local refreshBtn = textButton({
			Parent = panel,
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -4),
			Size = UDim2.new(1, -8, 0, 22),
			BackgroundColor3 = T.Section,
			BackgroundTransparency = 0,
			Text = "Refresh",
			TextSize = 11,
			TextColor3 = T.SubText,
			ZIndex = 3,
		}, { corner(4) })
		refreshBtn.MouseEnter:Connect(function()
			refreshBtn.TextColor3 = Library.Theme.Text
			refreshBtn.BackgroundColor3 = Library.Theme.Stroke
		end)
		refreshBtn.MouseLeave:Connect(function()
			refreshBtn.TextColor3 = Library.Theme.SubText
			refreshBtn.BackgroundColor3 = Library.Theme.Section
		end)
		refreshBtn.Activated:Connect(function()
			refreshBtn.Text = "Refreshing..."
			local ok, result = pcall(self.Refresh, self)
			if ok and type(result) == "table" then
				self:SetOptions(result)
			end
			if not closed and refreshBtn.Parent then
				refreshBtn.Text = "Refresh"
				refreshPanel()
			end
		end)
	end

	populate()
	self._openRefresh = refreshPanel
	self._openClose = close
	Library._closeDropdown = close
	catcher.Activated:Connect(close)
	tween(self._chev, { Rotation = 180 })
end

----------------------------------------------------------------------
-- textbox
----------------------------------------------------------------------
function Section:AddTextbox(opts)
	opts = normalize(opts)
	local el = newElement(self, opts, Textbox, 30)
	el.Numeric = opts.Numeric == true
	local width = opts.Width or 140
	el._label.Size = UDim2.new(1, -(width + 20), 1, 0)

	local box = create("TextBox", {
		Parent = el.Row,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.fromOffset(width, 22),
		BorderSizePixel = 0,
		Font = Enum.Font.GothamSemibold,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		ClipsDescendants = true,
		ClearTextOnFocus = opts.ClearOnFocus == true,
		PlaceholderText = opts.Placeholder or "",
		Text = "",
		ZIndex = 2,
	}, { corner(5), padding(0, 8, 0, 8) })
	themed(box, { BackgroundColor3 = "Element", TextColor3 = "Text", PlaceholderColor3 = "SubText" })
	stroke("Stroke", 1, box)
	el._box = box

	el.Value = ""
	el:Set(opts.Default or "", true)
	el._default = el.Value

	box.FocusLost:Connect(function()
		el:Set(box.Text)
		box.Text = el.Value
	end)
	if opts.Live then
		box:GetPropertyChangedSignal("Text"):Connect(function()
			if box.Text ~= el.Value then el:Set(box.Text) end
		end)
	end
	return el
end

function Textbox:Set(v, silent)
	v = tostring(v == nil and "" or v)
	if self.Numeric and v ~= "" then
		local n = tonumber(v)
		if not n then return end
		v = tostring(n)
	end
	local changed = v ~= self.Value
	self.Value = v
	self._box.Text = v
	if self.Flag then Library.Flags[self.Flag] = v end
	if changed and not silent then self:_fire(v) end
end

function Textbox:Deserialize(v)
	if type(v) == "string" then self:Set(v) end
end

----------------------------------------------------------------------
-- button
----------------------------------------------------------------------
function Section:AddButton(opts)
	opts = normalize(opts)
	local el = newElement(self, opts, Button, 30)
	el._label.Visible = false
	local btn = textButton({
		Parent = el.Row,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -20, 0, 26),
		BackgroundTransparency = 0,
		Text = el.Name,
		ZIndex = 2,
	}, { corner(5) })
	themed(btn, { BackgroundColor3 = "Element", TextColor3 = "Text" })
	stroke("Stroke", 1, btn)
	el._btn = btn

	local armed = false
	btn.MouseEnter:Connect(function() tween(btn, { BackgroundColor3 = Library.Theme.Stroke }) end)
	btn.MouseLeave:Connect(function() tween(btn, { BackgroundColor3 = Library.Theme.Element }) end)
	btn.Activated:Connect(function()
		if el.Disabled then return end
		if opts.Confirm and not armed then
			armed = true
			btn.Text = "Click again to confirm"
			btn.TextColor3 = Library.Theme.Accent
			task.delay(2.5, function()
				if armed and btn.Parent then
					armed = false
					btn.Text = el.Name
					btn.TextColor3 = Library.Theme.Text
				end
			end)
			return
		end
		armed = false
		btn.Text = el.Name
		btn.TextColor3 = Library.Theme.Text
		btn.BackgroundColor3 = Library.Theme.Accent
		tween(btn, { BackgroundColor3 = Library.Theme.Element }, TweenInfo.new(0.3))
		el:_fire()
	end)
	return el
end

function Button:Fire() self:_fire() end
function Button:SetText(t)
	self.Name = tostring(t)
	self._btn.Text = self.Name
end
function Button:Serialize() return nil end
function Button:Deserialize() end

----------------------------------------------------------------------
-- label / divider
----------------------------------------------------------------------
function Section:AddLabel(opts)
	opts = normalize(opts)
	local el = newElement(self, opts, Label, 24)
	themed(el._label, { TextColor3 = "SubText" })
	if opts.Color then
		el._label.TextColor3 = opts.Color
	end
	return el
end

function Label:Serialize() return nil end
function Label:Deserialize() end

function Section:AddDivider()
	local el = newElement(self, { Name = "" }, Divider, 9)
	el._label.Visible = false
	themed(frame({
		Parent = el.Row,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -20, 0, 1),
	}), { BackgroundColor3 = "Stroke" })
	return el
end

function Divider:Serialize() return nil end
function Divider:Deserialize() end

----------------------------------------------------------------------
-- section
----------------------------------------------------------------------
function Section:_refreshVisible()
	local any = false
	for _, el in ipairs(self.Elements) do
		if el.Row.Visible then any = true break end
	end
	self.Frame.Visible = (not self._hidden) and (any or #self.Elements == 0)
end

function Section:SetVisible(v)
	self._hidden = not v
	self:_refreshVisible()
end

function Section:SetCollapsed(c)
	self.Collapsed = c and true or false
	self.Body.Visible = not self.Collapsed
end

function Section:SetTitle(t)
	self.Name = tostring(t)
	self.Header.Text = self.Name:upper()
end

function Tab:AddSection(name, side, opts)
	opts = opts or {}
	self._sectionCount += 1
	side = side or (self._sectionCount % 2 == 1 and "Left" or "Right")
	local column = (tostring(side):lower() == "right") and self.Right or self.Left
	local section = setmetatable({
		Name = name or "",
		Tab = self,
		Window = self.Window,
		Elements = {},
		_hidden = false,
	}, Section)

	section.Frame = frame({
		Name = "Section",
		Parent = column,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = self._sectionCount,
	}, { listLayout({ Padding = UDim.new(0, 6) }) })

	section.Header = textButton({
		Parent = section.Frame,
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 14),
		Text = section.Name:upper(),
		TextSize = 9,
		Font = Enum.Font.GothamBold,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, { padding(0, 0, 0, 4) })
	themed(section.Header, { TextColor3 = "SubText" })

	section.Body = frame({
		Name = "Body",
		Parent = section.Frame,
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
	}, { corner(6), padding(7, 0, 7, 0), listLayout({ Padding = UDim.new(0, 7) }) })
	themed(section.Body, { BackgroundColor3 = "Section" })
	stroke("Stroke", 1, section.Body)

	if opts.Collapsible then
		section.Header.Activated:Connect(function() section:SetCollapsed(not section.Collapsed) end)
	end
	if opts.Collapsed then section:SetCollapsed(true) end

	table.insert(self.Sections, section)
	return section
end

----------------------------------------------------------------------
-- tab managers
----------------------------------------------------------------------
function Tab:AddConfigManager(side)
	local sec = self:AddSection("CONFIG", side)
	local nameBox = sec:AddTextbox({ Name = "Config Name", Placeholder = "name..." })
	local list = sec:AddDropdown({
		Name = "Configs",
		Options = Library:ListConfigs(),
		AllowNone = true,
		Placeholder = "None",
		Refresh = function()
			return Library:ListConfigs()
		end,
	})
	local function refresh() list:SetOptions(Library:ListConfigs()) end
	local function pick()
		local n = nameBox:Get()
		if n == "" then n = list:Get() or "" end
		return n
	end
	local function report(ok, err, okText)
		Library:Notify({
			Title = "Config",
			Content = ok and okText or ("Failed: " .. tostring(err)),
			Type = ok and "Success" or "Error",
		})
	end
	sec:AddButton({ Name = "Save / Create", Callback = function()
		local n = pick()
		local ok, err = Library:SaveConfig(n)
		report(ok, err, "Saved " .. n)
		refresh()
	end })
	sec:AddButton({ Name = "Load", Callback = function()
		local n = list:Get() or nameBox:Get()
		local ok, err = Library:LoadConfig(n or "")
		report(ok, err, "Loaded " .. tostring(n))
	end })
	sec:AddButton({ Name = "Delete", Confirm = true, Callback = function()
		local n = list:Get() or ""
		local ok, err = Library:DeleteConfig(n)
		report(ok, err, "Deleted " .. n)
		refresh()
	end })
	sec:AddButton({ Name = "Set Autoload", Callback = function()
		local n = list:Get() or ""
		local ok, err = Library:SetAutoload(n)
		report(ok, err, "Autoload: " .. n)
	end })
	sec:AddButton({ Name = "Refresh List", Callback = refresh })
	return sec
end

function Tab:AddThemeManager(side)
	local sec = self:AddSection("THEME", side)
	local names = {}
	for n in pairs(Library.ThemePresets) do table.insert(names, n) end
	table.sort(names)
	local c = Library.Theme.Accent
	local sliders = {}
	local function apply3()
		Library:SetAccent(Color3.fromRGB(sliders.r.Value, sliders.g.Value, sliders.b.Value))
	end
	sec:AddDropdown({
		Name = "Preset",
		Options = names,
		AllowNone = true,
		Callback = function(n)
			if n and Library.ThemePresets[n] then
				Library:SetTheme(Library.ThemePresets[n])
				local a = Library.Theme.Accent
				sliders.r:Set(math.floor(a.R * 255 + 0.5), true)
				sliders.g:Set(math.floor(a.G * 255 + 0.5), true)
				sliders.b:Set(math.floor(a.B * 255 + 0.5), true)
			end
		end,
	})
	sliders.r = sec:AddSlider({ Name = "Accent R", Min = 0, Max = 255, Default = math.floor(c.R * 255 + 0.5), Flag = "__theme_r", Callback = apply3 })
	sliders.g = sec:AddSlider({ Name = "Accent G", Min = 0, Max = 255, Default = math.floor(c.G * 255 + 0.5), Flag = "__theme_g", Callback = apply3 })
	sliders.b = sec:AddSlider({ Name = "Accent B", Min = 0, Max = 255, Default = math.floor(c.B * 255 + 0.5), Flag = "__theme_b", Callback = apply3 })
	return sec
end

----------------------------------------------------------------------
-- tab
----------------------------------------------------------------------
function Tab:_render(instant)
	local T = Library.Theme
	local active = self.Window.Current == self
	apply(self.Button, { BackgroundTransparency = active and 0 or 1, BackgroundColor3 = T.AccentDark }, instant)
	apply(self._stroke, { Transparency = active and 0 or 1 }, instant)
	apply(self._text, { TextColor3 = (active or self._hover) and T.Text or T.SubText }, instant)
	self._setIcon(active and T.Accent or (self._hover and T.Text or T.SubText))
end

function Tab:_setDim(d)
	self._text.TextTransparency = d and 0.65 or 0
end

function Tab:Select()
	local w = self.Window
	if w.Current == self then return end
	Library:_closeOverlays()
	local prev = w.Current
	w.Current = self
	if prev then
		prev.Page.Visible = false
		prev:_render()
	end
	self.Page.Visible = true
	self:_render()
	w._crumb.Text = self.Name:upper()
end

function Window:AddTab(opts)
	opts = normalize(opts)
	local tab = setmetatable({
		Name = opts.Name or "Tab",
		Window = self,
		Sections = {},
		_sectionCount = 0,
		_hover = false,
	}, Tab)

	local cat = opts.Category
	if cat and cat ~= self._lastCategory then
		self._lastCategory = cat
		themed(textLabel({
			Parent = self._tabList,
			Size = UDim2.new(1, 0, 0, 20),
			LayoutOrder = nextOrder(self),
			Text = tostring(cat):upper(),
			TextSize = 9,
			Font = Enum.Font.GothamBold,
		}, { padding(4, 0, 0, 8) }), { TextColor3 = "SubText" })
	end

	tab.Button = textButton({
		Name = tab.Name,
		Parent = self._tabList,
		Size = UDim2.new(1, 0, 0, 30),
		LayoutOrder = nextOrder(self),
	}, { corner(6) })
	tab._stroke = stroke("Accent", 1, tab.Button)
	tab._setIcon = makeIcon(tab.Button, opts.Icon)
	tab._text = textLabel({
		Parent = tab.Button,
		Position = UDim2.fromOffset(34, 0),
		Size = UDim2.new(1, -38, 1, 0),
		Text = tab.Name,
	})

	tab.Page = create("ScrollingFrame", {
		Name = tab.Name,
		Parent = self._content,
		Visible = false,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 3,
		ScrollingDirection = Enum.ScrollingDirection.Y,
	})
	themed(tab.Page, { ScrollBarImageColor3 = "Accent" })
	tab.Page:GetPropertyChangedSignal("CanvasPosition"):Connect(function() Library:_closeOverlays() end)

	local holder = frame({
		Parent = tab.Page,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(16, 14),
		Size = UDim2.new(1, -32, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
	})
	tab.Left = frame({
		Name = "Left",
		Parent = holder,
		BackgroundTransparency = 1,
		Size = UDim2.new(0.5, -7, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
	}, { listLayout({ Padding = UDim.new(0, 12) }) })
	tab.Right = frame({
		Name = "Right",
		Parent = holder,
		BackgroundTransparency = 1,
		Position = UDim2.new(0.5, 7, 0, 0),
		Size = UDim2.new(0.5, -7, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
	}, { listLayout({ Padding = UDim.new(0, 12) }) })
	for _, col in ipairs({ tab.Left, tab.Right }) do
		frame({ Parent = col, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 8), LayoutOrder = 1000000 })
	end

	tab.Button.MouseEnter:Connect(function() tab._hover = true; tab:_render() end)
	tab.Button.MouseLeave:Connect(function() tab._hover = false; tab:_render() end)
	tab.Button.Activated:Connect(function() tab:Select() end)
	onTheme(tab.Button, function() tab:_render(true) end)

	table.insert(self.Tabs, tab)
	tab:_render(true)
	if not self.Current then tab:Select() end
	return tab
end

----------------------------------------------------------------------
-- window
----------------------------------------------------------------------
function Window:SelectTab(ref)
	local tab
	if type(ref) == "number" then
		tab = self.Tabs[ref]
	elseif type(ref) == "string" then
		for _, t in ipairs(self.Tabs) do
			if t.Name == ref then tab = t break end
		end
	else
		tab = ref
	end
	if tab then tab:Select() end
end

function Window:GetTab(name)
	for _, t in ipairs(self.Tabs) do
		if t.Name == name then return t end
	end
end

function Window:SetVisible(v)
	self.Visible = v and true or false
	self.Main.Visible = self.Visible
	if not self.Visible then
		Library:_closeOverlays()
		local l = Library._listening
		Library._listening = nil
		if l then l:_renderBox() end
		if Library._tip then Library._tip.Visible = false end
	end
end
function Window:Toggle() self:SetVisible(not self.Visible) end
function Window:IsVisible() return self.Visible end
function Window:SetToggleKey(key)
	if key == nil or key == false then
		self.ToggleKey = nil
		return
	end
	local resolved = resolveKey(key)
	if resolved then
		self.ToggleKey = resolved
	end
end
function Window:SetScale(s) self._scale.Scale = math.clamp(tonumber(s) or 1, 0.5, 2) end
function Window:SetTitle(t)
	self.Title = tostring(t)
	self._title.Text = self.Title:upper()
end
function Window:SetVersion(v) self._version.Text = tostring(v) end
function Window:SetUser(name, sub, image)
	if name then self._userName.Text = tostring(name) end
	if sub then self._userSub.Text = tostring(sub) end
	if image then self._avatar.Image = image end
end
function Window:Notify(opts) Library:Notify(opts) end
function Window:Destroy() Library:Unload() end

function Window:_applySearch(q)
	q = (q or ""):lower():match("^%s*(.-)%s*$")
	self._query = q
	local firstHit, currentHit
	for _, tab in ipairs(self.Tabs) do
		local hits = 0
		local tabMatch = q ~= "" and tab.Name:lower():find(q, 1, true) ~= nil
		if tabMatch then hits += 1 end
		for _, section in ipairs(tab.Sections) do
			local secMatch = q ~= "" and section.Name:lower():find(q, 1, true) ~= nil
			for _, el in ipairs(section.Elements) do
				local match = q == "" or tabMatch or secMatch
					or (el.Name ~= "" and el.Name:lower():find(q, 1, true) ~= nil)
				el._searchHidden = not match
				el:_applyVisibility()
				if match and q ~= "" and not el._hidden then hits += 1 end
			end
			section:_refreshVisible()
		end
		tab:_setDim(q ~= "" and hits == 0)
		if q ~= "" and hits > 0 then
			firstHit = firstHit or tab
			if tab == self.Current then currentHit = true end
		end
	end
	if q ~= "" and firstHit and not currentHit then firstHit:Select() end
end

function Library:CreateWindow(opts)
	opts = opts or {}
	if self._gui then self:Unload() end
	local T = self.Theme

	local window = setmetatable({
		Tabs = {},
		Title = opts.Title or "AMIRI",
		Visible = true,
		ToggleKey = resolveKey(opts.ToggleKey) or Enum.KeyCode.Insert,
		_query = "",
	}, Window)

	local gui = create("ScreenGui", {
		Name = HttpService:GenerateGUID(false),
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 1000,
	})
	pcall(function()
		if syn and syn.protect_gui then syn.protect_gui(gui) end
	end)
	gui.Parent = getGuiParent()
	self._gui = gui

	local main = frame({
		Name = "Main",
		Parent = gui,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(opts.Width or 800, opts.Height or 650),
		ZIndex = 1,
	}, { corner(6) })
	themed(main, { BackgroundColor3 = "Background" })
	stroke("Stroke", 1, main)
	window.Main = main
	window._scale = create("UIScale", { Scale = opts.Scale or 1, Parent = main })

	self._overlay = frame({ Name = "Overlay", Parent = gui, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 100 })
	self._notifHolder = frame({
		Name = "Notifications",
		Parent = gui,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -14, 1, -14),
		Size = UDim2.new(0, 270, 1, -28),
		ZIndex = 90,
	}, { listLayout({ Padding = UDim.new(0, 8), VerticalAlignment = Enum.VerticalAlignment.Bottom, HorizontalAlignment = Enum.HorizontalAlignment.Right }) })

	local tip = frame({
		Name = "Tip",
		Parent = gui,
		Visible = false,
		Size = UDim2.new(),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundColor3 = T.Element,
		ZIndex = 200,
	}, { corner(5), padding(5, 8, 5, 8) })
	themed(tip, { BackgroundColor3 = "Element" })
	stroke("Stroke", 1, tip)
	self._tip = tip
	self._tipLabel = textLabel({
		Parent = tip,
		Size = UDim2.new(),
		AutomaticSize = Enum.AutomaticSize.XY,
		TextTruncate = Enum.TextTruncate.None,
		Text = "",
		TextSize = 11,
	})

	-- sidebar
	local sidebar = frame({ Name = "Sidebar", Parent = main, Size = UDim2.new(0, 138, 1, 0) }, { corner(6) })
	themed(sidebar, { BackgroundColor3 = "Sidebar" })
	themed(frame({ Parent = sidebar, Position = UDim2.new(1, -8, 0, 0), Size = UDim2.new(0, 8, 1, 0) }), { BackgroundColor3 = "Sidebar" })
	themed(frame({ Parent = main, Position = UDim2.fromOffset(138, 0), Size = UDim2.new(0, 1, 1, 0) }), { BackgroundColor3 = "Stroke" })

	local logoHolder = frame({ Parent = sidebar, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 74) })
	if opts.Logo then
		create("ImageLabel", {
			Parent = logoHolder,
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(46, 46),
			Image = type(opts.Logo) == "number" and ("rbxassetid://" .. opts.Logo) or opts.Logo,
		})
	else
		themed(textLabel({
			Parent = logoHolder,
			Size = UDim2.fromScale(1, 1),
			Text = window.Title:sub(1, 1):upper(),
			Font = Enum.Font.GothamBold,
			TextSize = 30,
			TextXAlignment = Enum.TextXAlignment.Center,
		}), { TextColor3 = "Accent" })
	end

	window._tabList = create("ScrollingFrame", {
		Parent = sidebar,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 78),
		Size = UDim2.new(1, 0, 1, -146),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 0,
	}, { listLayout({ Padding = UDim.new(0, 4) }), padding(2, 8, 2, 8) })

	-- user card
	if opts.UserCard ~= false then
		local uc = type(opts.UserCard) == "table" and opts.UserCard or {}
		local card = frame({
			Parent = sidebar,
			Position = UDim2.new(0, 6, 1, -58),
			Size = UDim2.new(1, -12, 0, 46),
		}, { corner(6) })
		themed(card, { BackgroundColor3 = "Section" })
		stroke("Stroke", 1, card)
		window._avatar = create("ImageLabel", {
			Parent = card,
			BackgroundColor3 = T.Element,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(8, 9),
			Size = UDim2.fromOffset(28, 28),
			Image = uc.Image or "",
		}, { corner(14) })
		window._userName = textLabel({
			Parent = card,
			Position = UDim2.fromOffset(44, 9),
			Size = UDim2.new(1, -48, 0, 14),
			Text = uc.Name or (LocalPlayer and LocalPlayer.DisplayName) or "player",
			Font = Enum.Font.GothamBold,
			TextSize = 11,
		})
		window._userSub = themed(textLabel({
			Parent = card,
			Position = UDim2.fromOffset(44, 23),
			Size = UDim2.new(1, -48, 0, 14),
			Text = uc.Sub or ("@" .. ((LocalPlayer and LocalPlayer.Name) or "player")),
			TextSize = 10,
		}), { TextColor3 = "SubText" })
		if not uc.Image and LocalPlayer then
			task.spawn(function()
				local ok, img = pcall(Players.GetUserThumbnailAsync, Players, LocalPlayer.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
				if ok and img and window._avatar.Parent then window._avatar.Image = img end
			end)
		end
	end

	-- header
	local header = frame({
		Name = "Header",
		Parent = main,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(139, 0),
		Size = UDim2.new(1, -139, 0, 46),
	})
	themed(frame({ Parent = main, Position = UDim2.fromOffset(139, 46), Size = UDim2.new(1, -139, 0, 1) }), { BackgroundColor3 = "Stroke" })

	local crumbs = frame({
		Parent = header,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -272, 1, 0),
	}, {
		listLayout({ FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 7) }),
		padding(0, 0, 0, 18),
	})
	window._title = textLabel({
		Parent = crumbs,
		LayoutOrder = 1,
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		Text = window.Title:upper(),
		Font = Enum.Font.GothamBold,
		TextTruncate = Enum.TextTruncate.None,
	})
	themed(textLabel({
		Parent = crumbs,
		LayoutOrder = 2,
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		Text = "/",
		TextTruncate = Enum.TextTruncate.None,
	}), { TextColor3 = "SubText" })
	window._crumb = themed(textLabel({
		Parent = crumbs,
		LayoutOrder = 3,
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		Text = "",
		TextSize = 11,
		TextTruncate = Enum.TextTruncate.None,
	}), { TextColor3 = "SubText" })

	local badge = frame({
		Parent = header,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -18, 0.5, 0),
		Size = UDim2.fromOffset(56, 20),
	}, { corner(5) })
	themed(badge, { BackgroundColor3 = "AccentDark" })
	window._version = themed(textLabel({
		Parent = badge,
		Size = UDim2.fromScale(1, 1),
		Text = opts.Version or ("v" .. Library.Version),
		Font = Enum.Font.GothamBold,
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Center,
	}), { TextColor3 = "Accent" })

	local searchWrap = frame({
		Parent = header,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -84, 0.5, 0),
		Size = UDim2.fromOffset(176, 26),
	}, { corner(5) })
	themed(searchWrap, { BackgroundColor3 = "Section" })
	stroke("Stroke", 1, searchWrap)
	local sIcon = frame({ Parent = searchWrap, BackgroundTransparency = 1, Position = UDim2.fromOffset(9, 6), Size = UDim2.fromOffset(14, 14) })
	local circle = frame({ Parent = sIcon, BackgroundTransparency = 1, Size = UDim2.fromOffset(9, 9) }, { corner(5) })
	stroke("SubText", 1, circle)
	themed(frame({
		Parent = sIcon,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(10, 10),
		Size = UDim2.fromOffset(5, 2),
		Rotation = 45,
	}), { BackgroundColor3 = "SubText" })
	local searchBox = create("TextBox", {
		Parent = searchWrap,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(28, 0),
		Size = UDim2.new(1, -34, 1, 0),
		Font = Enum.Font.GothamSemibold,
		TextSize = 11,
		TextXAlignment = Enum.TextXAlignment.Left,
		PlaceholderText = "Search features, tabs..",
		ClearTextOnFocus = false,
		Text = "",
		ClipsDescendants = true,
	})
	themed(searchBox, { TextColor3 = "Text", PlaceholderColor3 = "SubText" })
	searchBox:GetPropertyChangedSignal("Text"):Connect(function() window:_applySearch(searchBox.Text) end)

	-- content
	window._content = frame({
		Name = "Content",
		Parent = main,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(139, 47),
		Size = UDim2.new(1, -139, 1, -47),
		ClipsDescendants = true,
	})

	-- dragging
	local dragging, dragStart, startPos = false, nil, nil
	local function makeDraggable(target)
		target.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				dragging, dragStart, startPos = true, input.Position, main.Position
				Library:_closeOverlays()
			end
		end)
	end
	makeDraggable(crumbs)
	makeDraggable(logoHolder)
	connect(UserInputService.InputChanged, function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local d = input.Position - dragStart
			main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
		elseif Library._tip and Library._tip.Visible and input.UserInputType == Enum.UserInputType.MouseMovement then
			local m = UserInputService:GetMouseLocation()
			Library._tip.Position = UDim2.fromOffset(m.X + 14, m.Y + 18)
		end
	end)

	-- global input: keybind capture, menu toggle, bind press/release
	connect(UserInputService.InputBegan, function(input, gp)
		local listener = Library._listening
		if listener then
			local picked
			if input.UserInputType == Enum.UserInputType.Keyboard then
				if input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.Backspace then
					picked = false
				else
					picked = input.KeyCode
				end
			elseif input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.MouseButton2
				or input.UserInputType == Enum.UserInputType.MouseButton3 then
				picked = input.UserInputType
			end
			if picked ~= nil then
				Library._listening = nil
				listener:Set(picked or nil)
			end
			return
		end
		if UserInputService:GetFocusedTextBox() then return end
		if window.ToggleKey and keyMatches(window.ToggleKey, input) and input.UserInputType == Enum.UserInputType.Keyboard then
			window:Toggle()
			return
		end
		for _, b in ipairs(table.clone(Library._binds)) do
			if not b.Disabled and b.Key and keyMatches(b.Key, input)
				and (input.UserInputType == Enum.UserInputType.Keyboard or not gp) then
				bindPress(b)
			end
		end
	end)
	connect(UserInputService.InputEnded, function(input)
		dragging = dragging and not (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch)
		for _, b in ipairs(table.clone(Library._binds)) do
			if b.Mode == "Hold" and b.State and keyMatches(b.Key, input) then b:_setState(false) end
		end
	end)

	self.Window = window
	return window
end

return Library
