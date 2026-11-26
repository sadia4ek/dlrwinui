--[[
    NeverLose UI  ->  Paladin API wrapper
    Внешний вид и весь функционал Neverlose UI (блюр, тени, конфиги, поиск, watermark,
    notifications, indicators, 3D-renderer), но API полностью как у Paladin UI:

        Library:Window{} -> Window:Page{} -> Page:SubPage{} -> Page/SubPage:Section{}
        Section:Toggle / Button / Slider / Dropdown / Label / Textbox
        Toggle|Label:Colorpicker{} / :Keybind{}
        Library:Notification(Text, Duration, Icon), Library:CreateSettingsPage(Window)
        Library.Flags, Library:GetConfig/LoadConfig/..., Library:Unload()

    ИСПОЛЬЗОВАНИЕ (любой из способов):
      1) Вставь этот код в КОНЕЦ файла Neverlose UI вместо `return NeverLose;`
      2) Или положи Neverlose UI в файл "NeverLose.lua" (workspace) / задай getgenv().NeverLose
]]

local NL = (typeof(NeverLose) == "table" and NeverLose)
    or getgenv().NeverLose
    or loadstring(readfile("NeverLose.lua"))()

NL.UnloadEnabled = true -- чтобы Library:Unload() чисто отключал все сигналы NL

if getgenv().Library then
    pcall(function() getgenv().Library:Unload() end)
end

local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")

local Library = {
    NeverLose = NL,
    Flags = {},
    SetFlags = {},
    Connections = {},
    Threads = {},
    Pages = {},
    Sections = {},
    Theme = { Accent = NL.AccentColor },
    MenuKeybind = tostring(Enum.KeyCode.Z),
    UnnamedFlags = 0,
    IgnoreFlags = { ConfigsList = true, ConfigName = true },
    Title = "Notification",
    Folders = {
        Directory = "NeverLoseUI",
        Configs = "NeverLoseUI/Configs",
    },
}

Library.__index = Library
Library.Pages.__index = Library.Pages
Library.Sections.__index = Library.Sections

-- ============================================================ helpers

function Library:Thread(Function)
    local Thread = task.spawn(Function)
    table.insert(self.Threads, Thread)
    return Thread
end

function Library:SafeCall(Function, ...)
    if type(Function) ~= "function" then return false end
    local Ok, Err = pcall(Function, ...)
    if not Ok then warn(Err) end
    return Ok
end

function Library:Connect(Event, Callback)
    local Connection = Event:Connect(Callback)
    table.insert(self.Connections, Connection)
    return Connection
end

function Library:NextFlag()
    self.UnnamedFlags += 1
    return "flag_" .. self.UnnamedFlags -- детерминированно => конфиги переживают перезапуск
end

local function ResolveIcon(Icon, Default)
    -- Neverlose использует имена иконок Roblox BuilderIcons ("gear", "crosshairs", ...)
    if type(Icon) == "string" and Icon ~= "" and not tonumber(Icon) and not Icon:find("rbxasset") then
        return Icon
    end
    return Default
end

local function ResolveImage(Image)
    if Image and tonumber(Image) then return "rbxassetid://" .. Image end
    return Image
end

local function ParseKey(Key)
    if typeof(Key) == "EnumItem" then
        if Key.EnumType == Enum.UserInputType then
            if Key == Enum.UserInputType.MouseButton1 then return "M1B" end
            if Key == Enum.UserInputType.MouseButton2 then return "M2B" end
            return "None"
        end
        Key = Key.Name
    end

    Key = tostring(Key or "None")
    Key = Key:gsub("^Enum%.KeyCode%.", ""):gsub("^Enum%.UserInputType%.", "")

    if Key == "MouseButton1" then return "M1B" end
    if Key == "MouseButton2" then return "M2B" end
    if Key == "Backspace" or Key == "Unknown" or Key == "" then return "None" end
    return Key
end

local function KeyToString(Name)
    if Name == "None" then return "None" end
    if Name == "M1B" then return "Enum.UserInputType.MouseButton1" end
    if Name == "M2B" then return "Enum.UserInputType.MouseButton2" end
    return "Enum.KeyCode." .. Name
end

local function ToColor3(Value)
    if typeof(Value) == "Color3" then return Value end
    if type(Value) == "string" then return Color3.fromHex(Value) end
    if type(Value) == "table" then return Color3.fromRGB(Value[1] or 255, Value[2] or 255, Value[3] or 255) end
    return Color3.new(1, 1, 1)
end

-- находит handler (контейнер элементов справа) у строки AddLabel
local function GetHandler(Row)
    for _, Child in Row.Root:GetChildren() do
        if Child:IsA("Frame") and Child:FindFirstChildOfClass("UIListLayout") then
            return Child
        end
    end
end

-- выполняет fn и возвращает результат + созданный GuiObject (для Visible)
local function Track(Row, Function)
    local Handler = GetHandler(Row)
    local Before = {}
    for _, Child in Handler:GetChildren() do Before[Child] = true end

    local Object = Function()

    local Instance_
    for _, Child in Handler:GetChildren() do
        if not Before[Child] and Child:IsA("GuiObject") then Instance_ = Child end
    end

    return Object, Instance_
end

-- ============================================================ sub-elements (Colorpicker / Keybind)

local function MakeColorpicker(Row, Data)
    Data = Data or {}

    local Flag = Data.Flag or Data.flag or Library:NextFlag()
    local Default = ToColor3(Data.Default or Data.default or Color3.new(1, 1, 1))
    local Callback = Data.Callback or Data.callback

    local Colorpicker = { Flag = Flag, Color = Default, HexValue = Default:ToHex(), Alpha = 0 }

    local Native, Gui = Track(Row, function()
        return Row:AddColorPicker({
            Default = Default,
            Flag = Flag,
            Callback = function(Color)
                Colorpicker.Color = Color
                Colorpicker.HexValue = Color:ToHex()
                Library.Flags[Flag] = { Color = Color, HexValue = Colorpicker.HexValue, Alpha = Colorpicker.Alpha }
                Library:SafeCall(Callback, Color, Colorpicker.Alpha)
            end,
        })
    end)

    function Colorpicker:Get() return Colorpicker.Color end

    function Colorpicker:Set(Color, Alpha)
        Colorpicker.Alpha = Alpha or Colorpicker.Alpha
        Native:SetValue(ToColor3(Color))
    end

    function Colorpicker:SetVisibility(Bool) if Gui then Gui.Visible = Bool end end
    function Colorpicker:Visible(Bool) Colorpicker:SetVisibility(Bool) end

    Colorpicker.Native = Native

    Library.Flags[Flag] = { Color = Default, HexValue = Colorpicker.HexValue, Alpha = 0 }
    Library:SafeCall(Callback, Default, 0)

    Library.SetFlags[Flag] = function(Color, Alpha) Colorpicker:Set(Color, Alpha) end

    return Colorpicker
end

local Modes = { "Toggle", "Hold", "Always" }

local function MakeKeybind(Row, Data)
    Data = Data or {}

    local Flag = Data.Flag or Data.flag or Library:NextFlag()
    local Callback = Data.Callback or Data.callback
    local Default = Data.Default
    if Default == nil then Default = Data.default end
    if Default == nil then Default = Enum.KeyCode.E end

    local Keybind = {
        Flag = Flag,
        Name = ParseKey(Default),
        Mode = Data.Mode or Data.mode or "Toggle",
        Toggled = false,
    }
    Keybind.Key = KeyToString(Keybind.Name)

    if Keybind.Mode == "Always" then Keybind.Toggled = true end

    local Silent = false
    local Native

    local function Publish()
        Library.Flags[Flag] = { Mode = Keybind.Mode, Key = Keybind.Key, Toggled = Keybind.Toggled }
    end

    local function Fire()
        Publish()
        Library:SafeCall(Callback, Keybind.Toggled)
    end

    local function SetKey(Name)
        Keybind.Name = Name
        Keybind.Key = KeyToString(Name)
        if Native then
            Silent = true
            Native:SetValue(Name)
            Silent = false
        end
    end

    local Gui
    Native, Gui = Track(Row, function()
        return Row:AddKeybind({
            Default = Keybind.Name,
            Flag = Flag,
            Callback = function(KeyName)
                if Silent then return end
                local Name = ParseKey(KeyName)
                SetKey(Name) -- Backspace => None (и обновляет отображение)
                Fire()
            end,
        })
    end)

    function Keybind:Get() return Keybind.Key, Keybind.Mode, Keybind.Toggled end

    function Keybind:SetMode(Mode)
        if not table.find(Modes, Mode) then return end
        Keybind.Mode = Mode
        if Mode == "Always" then Keybind.Toggled = true
        elseif Mode == "Hold" then Keybind.Toggled = false end
        Fire()
    end

    function Keybind:Set(Value)
        if type(Value) == "table" then
            if Value.Key ~= nil then SetKey(ParseKey(Value.Key)) end
            if Value.Mode and table.find(Modes, Value.Mode) then Keybind.Mode = Value.Mode end
        elseif type(Value) == "string" and table.find(Modes, Value) then
            Keybind.Mode = Value
        else
            SetKey(ParseKey(Value))
        end

        if Keybind.Mode == "Always" then Keybind.Toggled = true end
        Fire()
    end

    function Keybind:Press(Bool)
        if Keybind.Mode == "Toggle" then Keybind.Toggled = not Keybind.Toggled
        elseif Keybind.Mode == "Hold" then Keybind.Toggled = Bool and true or false
        else Keybind.Toggled = true end
        Fire()
    end

    function Keybind:SetVisibility(Bool) if Gui then Gui.Visible = Bool end end
    function Keybind:Visible(Bool) Keybind:SetVisibility(Bool) end

    local function Matches(Input)
        local Name = Keybind.Name
        if Name == "None" then return false end
        if Input.KeyCode ~= Enum.KeyCode.Unknown then return Input.KeyCode.Name == Name end
        if Input.UserInputType == Enum.UserInputType.MouseButton1 then return Name == "M1B" end
        if Input.UserInputType == Enum.UserInputType.MouseButton2 then return Name == "M2B" end
        return false
    end

    Library:Connect(UserInputService.InputBegan, function(Input)
        if UserInputService:GetFocusedTextBox() then return end
        if Matches(Input) then
            if Keybind.Mode == "Toggle" then Keybind:Press() else Keybind:Press(true) end
        end
    end)

    Library:Connect(UserInputService.InputEnded, function(Input)
        if Keybind.Mode == "Hold" and Matches(Input) then Keybind:Press(false) end
    end)

    Keybind.Native = Native

    Publish()
    Library.SetFlags[Flag] = function(Value) Keybind:Set(Value) end

    return Keybind
end

-- ============================================================ config / misc

function Library:GetConfig()
    local Config = {}

    for Index, Value in self.Flags do
        if not self.IgnoreFlags[Index] then
            if type(Value) == "table" and Value.Key then
                Config[Index] = { Key = tostring(Value.Key), Mode = Value.Mode }
            elseif type(Value) == "table" and Value.Color then
                Config[Index] = { Color = "#" .. Value.HexValue, Alpha = Value.Alpha }
            else
                Config[Index] = Value
            end
        end
    end

    return HttpService:JSONEncode(Config)
end

function Library:LoadConfig(Config)
    local Decoded = HttpService:JSONDecode(Config)

    return pcall(function()
        for Index, Value in Decoded do
            local SetFunction = self.SetFlags[Index]
            if SetFunction and not self.IgnoreFlags[Index] then
                if type(Value) == "table" and Value.Color then
                    SetFunction(Value.Color, Value.Alpha)
                else
                    SetFunction(Value)
                end
            end
        end
    end)
end

function Library:DeleteConfig(Config)
    local Path = self.Folders.Configs .. "/" .. Config
    if isfile(Path) then delfile(Path) end
end

function Library:RefreshConfigsList(Element)
    local List = {}
    for _, Path in listfiles(self.Folders.Configs) do
        table.insert(List, (tostring(Path):match("[^/\\]+$")))
    end
    Element:Refresh(List)
end

function Library:ChangeTheme(Name, Color)
    self.Theme[Name] = Color
    if Name == "Accent" then NL.AccentColor = Color end -- влияет на элементы, созданные после
end

function Library:Notification(Text, Duration, Icon)
    NL:CreateNotification().new({
        Title = self.Title,
        Content = tostring(Text),
        Duration = Duration or 3,
        Logo = ResolveImage(Icon),
    })
end

function Library:Log(Icon, Text, Duration) NL:CreateLogger().new(ResolveIcon(Icon, "crosshairs"), tostring(Text), Duration) end
function Library:Indicator(Data) return NL:CreateIndicator() end
function Library:Watermark() return self.Raw and self.Raw:Watermark() end

function Library:Unload()
    for _, Connection in self.Connections do pcall(Connection.Disconnect, Connection) end
    for _, Thread in self.Threads do pcall(task.cancel, Thread) end
    pcall(function() NL:Unload() end)
    getgenv().Library = nil
end

-- ============================================================ Window / Page / SubPage / Section

Library.Window = function(self, Data)
    Data = Data or {}

    local Folder = Data.Folder or Data.folder or "NeverLoseUI"
    Library.Folders = {
        Directory = Folder,
        Configs = Folder .. "/Configs",
    }
    for _, Path in { Folder, Folder .. "/Configs", Folder .. "/Native" } do
        if not isfolder(Path) then makefolder(Path) end
    end

    local Size = Data.Size or Data.size or NL.Scales.Default
    if typeof(Size) == "Vector2" then Size = UDim2.fromOffset(Size.X, Size.Y) end

    local Name = Data.Name or Data.name or "Window"
    Library.Title = Name

    local Raw = NL:CreateWindow({
        Name = Name,
        Content = Data.SubTitle or Data.subtitle or "Neverlose",
        Logo = ResolveImage(Data.Icon or Data.icon),
        Size = Size,
        ConfigFolder = Folder .. "/Native",
        Enable3DRenderer = Data.Enable3DRenderer or false,
        Keybind = "__paladin", -- переключение меню делаем сами через Library.MenuKeybind
    })

    Raw:SetAccount({
        Username = Data.Username or Data.username,
        Expires = Data.ExpiresIn or Data.expiresin,
    })

    local Window = {
        Raw = Raw,
        Name = Name,
        Pages = {},
        IsOpen = true,
    }

    Library.Raw = Raw
    Raw.Signal:Connect(function(Value) Window.IsOpen = Value end)

    function Window:SetOpen(Bool)
        Bool = Bool and true or false
        if Raw.Signal:GetValue() ~= Bool then Raw:ToggleInterface() end
    end

    function Window:Visible(Bool) Window:SetOpen(Bool) end
    function Window:SetCenter() end
    function Window:SetSize(NewSize) Raw:SetSize(NewSize) end
    function Window:SetAccount(Config) Raw:SetAccount(Config) end
    function Window:Set3DRender(Value) if Raw.Set3DRender then Raw:Set3DRender(Value) end end

    Library:Connect(UserInputService.InputBegan, function(Input)
        if UserInputService:GetFocusedTextBox() then return end
        if tostring(Input.KeyCode) == Library.MenuKeybind or tostring(Input.UserInputType) == Library.MenuKeybind then
            Window:SetOpen(not Window.IsOpen)
        end
    end)

    return setmetatable(Window, Library)
end

Library.Category = function(self, Name)
    return self.Raw:AddTabLabel(Name)
end

Library.Page = function(self, Data)
    Data = Data or {}

    local Page = {
        Window = self,
        Name = Data.Name or Data.name or "Page",
        Icon = ResolveIcon(Data.Icon or Data.icon, "crosshairs"),
        SubPages = {},
        TabType = "Single", -- Section прямо на Page => одна колонка (как у Paladin)
    }

    table.insert(self.Pages, Page)
    return setmetatable(Page, Library.Pages)
end

function Library.Pages:_EnsureTab()
    if not self.Tab then
        self.Tab = self.Window.Raw:AddTab({ Name = self.Name, Icon = self.Icon, Type = self.TabType })
    end
    return self.Tab
end

Library.Pages.SubPage = function(self, Data)
    Data = Data or {}

    local SubPage = {
        Window = self.Window,
        Page = self,
        Name = Data.Name or Data.name or "SubPage",
        Icon = self.Icon,
        Columns = Data.Columns or Data.columns or 2,
    }
    SubPage.TabType = (SubPage.Columns == 1) and "Single" or "Double"

    -- у Neverlose нет под-страниц: страница = заголовок-группа, под-страница = вкладка
    if not self.GroupLabel then
        self.GroupLabel = true
        self.Window.Raw:AddTabLabel(self.Name)
    end

    table.insert(self.SubPages, SubPage)
    setmetatable(SubPage, Library.Pages)
    SubPage:_EnsureTab()

    return SubPage
end

function Library.Pages:Visible(Bool)
    self:_EnsureTab().Idx.Visible = Bool
end

function Library.Pages:Turn(Bool)
    if not Bool then return end
    local Raw = self.Window.Raw
    local Tab = self:_EnsureTab()
    for Index, Value in Raw.Tabs do
        Value.SetValue(Value == Tab)
        if Value == Tab then Raw.CurrentTab = Index end
    end
end

Library.Pages.Section = function(self, Data)
    Data = Data or {}

    local Tab = self:_EnsureTab()
    local Side = Data.Side or Data.side or 1
    local Name = Data.Name or Data.name or "Section"

    local Raw = Tab:AddSection({
        Name = Name,
        Position = (Side == 2) and "right" or "left",
    })

    return setmetatable({
        Window = self.Window,
        Page = self,
        Name = Name,
        Side = Side,
        Raw = Raw,
        Elements = {},
    }, Library.Sections)
end

function Library.Sections:Visible(Bool)
    for _, Element in self.Elements do
        if Element.SetVisibility then Element:SetVisibility(Bool) end
    end
end

-- ============================================================ Section elements

Library.Sections.Toggle = function(self, Data)
    Data = Data or {}

    local Name = Data.Name or Data.name or "Toggle"
    local Flag = Data.Flag or Data.flag or Library:NextFlag()
    local Default = Data.Default or Data.default or false
    local Callback = Data.Callback or Data.callback

    local Row = self.Raw:AddLabel(Name)
    local Toggle = { Window = self.Window, Page = self.Page, Section = self, Name = Name, Flag = Flag, Value = false }

    local Native = Row:AddToggle({
        Default = Default,
        Flag = Flag,
        Callback = function(Value)
            Toggle.Value = Value
            Library.Flags[Flag] = Value
            Library:SafeCall(Callback, Value)
        end,
    })

    function Toggle:Get() return Toggle.Value end
    function Toggle:Set(Value) Native:SetValue(Value and true or false) end
    function Toggle:SetVisibility(Bool) Row:SetVisible(Bool) end
    function Toggle:Visible(Bool) Row:SetVisible(Bool) end
    function Toggle:Colorpicker(Info) return MakeColorpicker(Row, Info) end
    function Toggle:Keybind(Info) return MakeKeybind(Row, Info) end

    Toggle.Native = Native
    Library.SetFlags[Flag] = function(Value) Toggle:Set(Value) end
    table.insert(self.Elements, Toggle)

    Toggle:Set(Default)
    return Toggle
end

Library.Sections.Button = function(self, Data)
    Data = Data or {}

    local Callback = Data.Callback or Data.callback
    local Button = { Window = self.Window, Page = self.Page, Section = self, Name = Data.Name or Data.name or "Button" }

    local Native = self.Raw:AddButton({
        Name = Button.Name,
        Icon = Data.Icon or Data.icon,
        ToolTip = Data.ToolTip or Data.tooltip,
        Callback = function() Library:SafeCall(Callback) end,
    })

    local Registry = NL.NameRegisitry[#NL.NameRegisitry]
    local Root = Registry and Registry.Root

    function Button:Press() Library:SafeCall(Callback) end
    function Button:SetText(Text) Native:SetText(Text) end
    function Button:SetVisibility(Bool) if Root then Root.Visible = Bool end end
    function Button:Visible(Bool) Button:SetVisibility(Bool) end

    Button.Native = Native
    table.insert(self.Elements, Button)
    return Button
end

Library.Sections.Slider = function(self, Data)
    Data = Data or {}

    local Name = Data.Name or Data.name or "Slider"
    local Min = Data.Min or Data.min or 0
    local Max = Data.Max or Data.max or 100
    local Flag = Data.Flag or Data.flag or Library:NextFlag()
    local Callback = Data.Callback or Data.callback
    local Decimals = Data.Decimals or Data.decimals or 1
    local Places = math.max(0, math.floor(-math.log10(Decimals) + 0.5)) -- 0.01 => 2 знака
    local Default = math.clamp(Data.Default or Data.default or Min, Min, Max)

    local Row = self.Raw:AddLabel(Name)
    local Slider = { Window = self.Window, Page = self.Page, Section = self, Name = Name, Flag = Flag, Min = Min, Max = Max, Value = Default }

    local Native = Row:AddSlider({
        Default = Default,
        Min = Min,
        Max = Max,
        Type = Data.Suffix or Data.suffix or "",
        Rounding = Places,
        Size = Data.Size or 130,
        Flag = Flag,
        Callback = function(Value)
            Slider.Value = Value
            Library.Flags[Flag] = Value
            Library:SafeCall(Callback, Value)
        end,
    })

    function Slider:Get() return Slider.Value end
    function Slider:Set(Value)
        Value = NL.Rounding(math.clamp(tonumber(Value) or Min, Min, Max), Places)
        Native:SetValue(Value)
    end
    function Slider:SetVisibility(Bool) Row:SetVisible(Bool) end
    function Slider:Visible(Bool) Row:SetVisible(Bool) end

    Slider.Native = Native
    Library.SetFlags[Flag] = function(Value) Slider:Set(Value) end
    table.insert(self.Elements, Slider)

    Slider:Set(Default)
    return Slider
end

Library.Sections.Dropdown = function(self, Data)
    Data = Data or {}

    local Name = Data.Name or Data.name or "Dropdown"
    local Flag = Data.Flag or Data.flag or Library:NextFlag()
    local Multi = Data.Multi or Data.multi or false
    local Callback = Data.Callback or Data.callback
    local Default = Data.Default
    if Default == nil then Default = Data.default end

    local Items = {}
    for _, Value in Data.Items or Data.items or {} do table.insert(Items, tostring(Value)) end

    local function ToMap(Value)
        local Map = {}
        if type(Value) == "table" then
            for _, Option in Value do Map[tostring(Option)] = true end
        elseif Value ~= nil and Value ~= "" then
            Map[tostring(Value)] = true
        end
        return Map
    end

    local function ToArray(Map)
        local Out = {}
        for _, Option in Items do
            if Map[Option] then table.insert(Out, Option) end
        end
        return Out
    end

    local Initial
    if Multi then
        Initial = ToMap(Default)
    elseif Default ~= nil and Default ~= "" then
        Initial = tostring(Default)
    end

    local Row = self.Raw:AddLabel(Name)
    local Dropdown = { Window = self.Window, Page = self.Page, Section = self, Name = Name, Flag = Flag, Items = Items, Multi = Multi }
    local Silent = false

    local Native = Row:AddDropdown({
        Values = Items,
        Default = Initial,
        Multi = Multi,
        Size = Data.Size or 130,
        Flag = Flag,
        Callback = function(Value)
            Dropdown.Value = Multi and ToArray(Value) or Value
            Library.Flags[Flag] = Dropdown.Value
            if not Silent then Library:SafeCall(Callback, Dropdown.Value) end
        end,
    })

    Dropdown.Value = Multi and ToArray(Initial) or Initial
    Library.Flags[Flag] = Dropdown.Value

    local function Quiet(Function)
        Silent = true
        Function()
        Silent = false
    end

    function Dropdown:Get() return Dropdown.Value end

    function Dropdown:Set(Option)
        if Multi then
            Native:SetValue(ToMap(Option))
        else
            Option = tostring(Option)
            if not table.find(Items, Option) then return end
            Native:SetValue(Option)
        end
    end

    function Dropdown:Add(Option)
        Option = tostring(Option)
        if table.find(Items, Option) then return end
        table.insert(Items, Option)
        Native:SetValues(Items)
    end

    function Dropdown:Remove(Option)
        Option = tostring(Option)
        local Index = table.find(Items, Option)
        if not Index then return end
        table.remove(Items, Index)
        Native:SetValues(Items)

        Quiet(function()
            if Multi then
                local Map = Native:GetValue()
                Map[Option] = nil
                Native:SetValue(Map)
            elseif Dropdown.Value == Option then
                Native:SetValue(nil)
            end
        end)
    end

    function Dropdown:Refresh(List)
        table.clear(Items)
        for _, Value in List do table.insert(Items, tostring(Value)) end
        Native:SetValues(Items)

        Quiet(function()
            if Multi then
                local Map = Native:GetValue()
                for Key in Map do
                    if not table.find(Items, Key) then Map[Key] = nil end
                end
                Native:SetValue(Map)
            elseif Dropdown.Value ~= nil and not table.find(Items, Dropdown.Value) then
                Native:SetValue(nil)
            end
        end)
    end

    function Dropdown:SetVisibility(Bool) Row:SetVisible(Bool) end
    function Dropdown:Visible(Bool) Row:SetVisible(Bool) end

    Dropdown.Native = Native
    Library.SetFlags[Flag] = function(Value) Dropdown:Set(Value) end
    table.insert(self.Elements, Dropdown)

    if Initial ~= nil and (not Multi or next(Initial) ~= nil) then
        Library:SafeCall(Callback, Dropdown.Value)
    end

    return Dropdown
end

Library.Sections.Label = function(self, Name)
    if type(Name) == "table" then Name = Name.Name or Name.name end
    Name = Name or "Label"

    local Row = self.Raw:AddLabel(Name)
    local Label = { Window = self.Window, Page = self.Page, Section = self, Name = Name }

    function Label:SetText(Text) Row:SetText(tostring(Text)) end
    function Label:SetVisibility(Bool) Row:SetVisible(Bool) end
    function Label:Visible(Bool) Row:SetVisible(Bool) end
    function Label:Colorpicker(Info) return MakeColorpicker(Row, Info) end
    function Label:Keybind(Info) return MakeKeybind(Row, Info) end

    table.insert(self.Elements, Label)
    return Label
end

Library.Sections.Textbox = function(self, Data)
    Data = Data or {}

    local Flag = Data.Flag or Data.flag or Library:NextFlag()
    local Callback = Data.Callback or Data.callback
    local Placeholder = Data.Placeholder or Data.placeholder or "Placeholder"
    local Numeric = Data.Numeric or Data.numeric or false
    local Finished = Data.Finished or Data.finished or false
    local Default = Data.Default or Data.default or ""

    local Row = self.Raw:AddLabel(Data.Name or Data.name or Placeholder)
    local Textbox = { Window = self.Window, Page = self.Page, Section = self, Flag = Flag, Value = Default }

    local Token = 0
    local Native = Row:AddTextInput({
        Default = Default,
        Placeholder = Placeholder,
        Numeric = Numeric,
        Size = Data.Size or 130,
        Flag = Flag,
        Callback = function(Value)
            Textbox.Value = Value
            Library.Flags[Flag] = Value

            if Finished then
                Token += 1
                local Current = Token
                task.delay(0.6, function()
                    if Current == Token then Library:SafeCall(Callback, Value) end
                end)
            else
                Library:SafeCall(Callback, Value)
            end
        end,
    })

    function Textbox:Get() return Textbox.Value end
    function Textbox:Set(Value)
        if Numeric and not tonumber(Value) and #tostring(Value) > 0 then Value = Textbox.Value end
        Native:SetValue(Value)
    end
    function Textbox:SetVisibility(Bool) Row:SetVisible(Bool) end
    function Textbox:Visible(Bool) Row:SetVisible(Bool) end

    Textbox.Native = Native
    Library.Flags[Flag] = Default
    Library.SetFlags[Flag] = function(Value) Textbox:Set(Value) end
    table.insert(self.Elements, Textbox)

    if Default ~= "" then Library:SafeCall(Callback, Default) end
    return Textbox
end

-- ============================================================ Settings page

Library.CreateSettingsPage = function(self, Window)
    Window = Window or self

    local Page = Window:Page({ Name = "Settings", Icon = "gear" })
    local ConfigsSub = Page:SubPage({ Name = "Configs", Columns = 1 })
    local SettingsSub = Page:SubPage({ Name = "Settings", Columns = 1 })

    do -- Configs
        local Section = ConfigsSub:Section({ Name = "Configs" })
        local Selected, ConfigName = nil, ""

        local List = Section:Dropdown({
            Name = "Configs", Flag = "ConfigsList", Items = {},
            Callback = function(Value) Selected = Value end,
        })

        Section:Textbox({
            Name = "Config name", Placeholder = "Config name", Flag = "ConfigName",
            Callback = function(Value) ConfigName = Value end,
        })

        local function Path(Name) return Library.Folders.Configs .. "/" .. Name end

        Section:Button({ Name = "Create", Callback = function()
            if ConfigName ~= "" and not isfile(Path(ConfigName .. ".json")) then
                writefile(Path(ConfigName .. ".json"), Library:GetConfig())
                Library:RefreshConfigsList(List)
            end
        end })

        Section:Button({ Name = "Save", Callback = function()
            if ConfigName ~= "" then
                writefile(Path(ConfigName .. ".json"), Library:GetConfig())
                Library:RefreshConfigsList(List)
            end
        end })

        Section:Button({ Name = "Load", Callback = function()
            if Selected and isfile(Path(Selected)) then Library:LoadConfig(readfile(Path(Selected))) end
        end })

        Section:Button({ Name = "Delete", Callback = function()
            if Selected then
                Library:DeleteConfig(Selected)
                Library:RefreshConfigsList(List)
            end
        end })

        Section:Button({ Name = "Refresh", Callback = function() Library:RefreshConfigsList(List) end })

        Library:RefreshConfigsList(List)
    end

    do -- Settings
        local Section = SettingsSub:Section({ Name = "Settings" })

        Section:Button({ Name = "Unload", Callback = function() Library:Unload() end })

        Section:Label("Menu Keybind"):Keybind({
            Flag = "MenuKeybind",
            Default = Library.MenuKeybind,
            Mode = "Toggle",
            Callback = function()
                local Value = Library.Flags["MenuKeybind"]
                if Value and Value.Key ~= "None" then Library.MenuKeybind = Value.Key end
            end,
        })
    end

    return Page
end

getgenv().Library = Library
return Library
