
--!strict
--[[
==============================================================
                    GOIROLA V1
             ROBLOX CLIENT FRAMEWORK
==============================================================

Version: 1.0.0
Language: Luau
Mode: Client
Dependencies: Roblox Native Services

All game-specific bindings are configurable.
No unverified remote names or game offsets are assumed.
==============================================================
]]

--==============================================================
-- 01. SERVICES
--==============================================================

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local Workspace = game:GetService("Workspace")
local Stats = game:GetService("Stats")

local LocalPlayer = Players.LocalPlayer

--==============================================================
-- 02. CONSTANTS
--==============================================================

local VERSION = "1.0.0"
local FRAMEWORK_NAME = "GOIROLA"

local COLORS = {
    Background = Color3.fromRGB(12, 13, 18),
    Secondary = Color3.fromRGB(19, 21, 29),
    Panel = Color3.fromRGB(25, 27, 37),
    Accent = Color3.fromRGB(0, 255, 115),
    Text = Color3.fromRGB(240, 240, 245),
    Muted = Color3.fromRGB(140, 145, 160),
    Danger = Color3.fromRGB(255, 75, 75),
    Warning = Color3.fromRGB(255, 190, 60),
    Border = Color3.fromRGB(48, 52, 65),
}

local CONFIG = {
    Enabled = true,
    UpdateInterval = 0.15,
    MaxLogs = 200,
    MaxWaypoints = 100,
    MaxTrackedObjects = 500,
    ShowMetrics = true,
    ShowNotifications = true,
    AccentColor = COLORS.Accent,
}

--==============================================================
-- 03. TYPES
--==============================================================

type LogEntry = {
    Time: number,
    Level: string,
    Message: string,
}

type ModuleInfo = {
    Name: string,
    Description: string,
    Enabled: boolean,
    Available: boolean,
}

type Waypoint = {
    Name: string,
    Position: Vector3,
}

type GameBinding = {
    Name: string,
    Path: string,
    ExpectedClass: string,
    Verified: boolean,
}

--==============================================================
-- 04. LOGGER
--==============================================================

local Logger = {}

local LogBuffer: {LogEntry} = {}

function Logger.Write(
    level: string,
    message: string
)
    local entry: LogEntry = {
        Time = os.clock(),
        Level = level,
        Message = message,
    }

    table.insert(LogBuffer, entry)

    while #LogBuffer > CONFIG.MaxLogs do
        table.remove(LogBuffer, 1)
    end

    print(
        "[GOIROLA][" .. level .. "] "
        .. message
    )
end

function Logger.Info(message: string)
    Logger.Write("INFO", message)
end

function Logger.Warn(message: string)
    Logger.Write("WARN", message)
end

function Logger.Error(message: string)
    Logger.Write("ERROR", message)
end

function Logger.GetEntries(): {LogEntry}
    return table.clone(LogBuffer)
end

--==============================================================
-- 05. GAME BINDINGS
--==============================================================

local GameBindings: {[string]: GameBinding} = {}

local function RegisterBinding(
    name: string,
    path: string,
    expectedClass: string
)
    GameBindings[name] = {
        Name = name,
        Path = path,
        ExpectedClass = expectedClass,
        Verified = false,
    }
end

RegisterBinding(
    "NPC_CONTAINER",
    "Workspace",
    "Folder"
)

RegisterBinding(
    "FRUIT_CONTAINER",
    "Workspace",
    "Folder"
)

RegisterBinding(
    "QUEST_CONTAINER",
    "Workspace",
    "Folder"
)

RegisterBinding(
    "BOSS_CONTAINER",
    "Workspace",
    "Folder"
)

-- No se asume que estas rutas existan.
-- Deben verificarse antes de utilizarlas.

--==============================================================
-- 06. CHARACTER VALIDATION
--==============================================================

local CharacterValidator = {}

function CharacterValidator.GetCharacter(): Model?
    if not LocalPlayer then
        return nil
    end

    local character = LocalPlayer.Character

    if not character then
        return nil
    end

    return character
end

function CharacterValidator.GetHumanoid(): Humanoid?
    local character = CharacterValidator.GetCharacter()

    if not character then
        return nil
    end

    local humanoid = character:FindFirstChildOfClass(
        "Humanoid"
    )

    if not humanoid then
        return nil
    end

    if humanoid.Health <= 0 then
        return nil
    end

    return humanoid
end

function CharacterValidator.GetRoot(): BasePart?
    local character = CharacterValidator.GetCharacter()

    if not character then
        return nil
    end

    local root = character:FindFirstChild(
        "HumanoidRootPart"
    )

    if root and root:IsA("BasePart") then
        return root
    end

    return nil
end

function CharacterValidator.IsAlive(): boolean
    local humanoid = CharacterValidator.GetHumanoid()
    local root = CharacterValidator.GetRoot()

    return humanoid ~= nil and root ~= nil
end

--==============================================================
-- 07. GEOMETRY
--==============================================================

local Geometry = {}

function Geometry.Distance(
    a: Vector3,
    b: Vector3
): number
    return (a - b).Magnitude
end

function Geometry.IsFinite(value: number): boolean
    return value == value
        and value ~= math.huge
        and value ~= -math.huge
end

function Geometry.IsValidVector(
    position: Vector3
): boolean
    return Geometry.IsFinite(position.X)
        and Geometry.IsFinite(position.Y)
        and Geometry.IsFinite(position.Z)
end

function Geometry.Lerp(
    a: Vector3,
    b: Vector3,
    alpha: number
): Vector3
    return a:Lerp(
        b,
        math.clamp(alpha, 0, 1)
    )
end

function Geometry.Project(
    position: Vector3
): (Vector2?, boolean)
    local camera = Workspace.CurrentCamera

    if not camera then
        return nil, false
    end

    local projected, visible =
        camera:WorldToViewportPoint(position)

    if not Geometry.IsFinite(projected.X)
        or not Geometry.IsFinite(projected.Y) then
        return nil, false
    end

    return Vector2.new(
        projected.X,
        projected.Y
    ), visible
end

--==============================================================
-- 08. PROFILE STORE
--==============================================================

local ProfileStore = {}

local Profiles: {[string]: {[string]: any}} = {}

function ProfileStore.Create(name: string)
    if #name == 0 or #name > 40 then
        return false
    end

    Profiles[name] = {
        Created = os.time(),
        Settings = {},
    }

    return true
end

function ProfileStore.Set(
    profile: string,
    key: string,
    value: any
)
    local selected = Profiles[profile]

    if not selected then
        return false
    end

    selected.Settings[key] = value

    return true
end

function ProfileStore.Get(
    profile: string,
    key: string
): any
    local selected = Profiles[profile]

    if not selected then
        return nil
    end

    return selected.Settings[key]
end

--==============================================================
-- 09. MODULE REGISTRY
--==============================================================

local Modules: {[string]: ModuleInfo} = {}

local function RegisterModule(
    name: string,
    description: string
)
    Modules[name] = {
        Name = name,
        Description = description,
        Enabled = false,
        Available = true,
    }
end

RegisterModule("ESP", "Visual object projection")
RegisterModule("FruitScanner", "Fruit monitoring")
RegisterModule("QuestTracker", "Quest monitoring")
RegisterModule("BossTracker", "Boss monitoring")
RegisterModule("RaidMonitor", "Raid monitoring")
RegisterModule("InventoryAuditor", "Inventory inspection")
RegisterModule("MasteryPlanner", "Mastery planning")
RegisterModule("WaypointNavigator", "Waypoint navigation")
RegisterModule("DamageMeter", "Session statistics")
RegisterModule("AntiIdleMonitor", "Idle status monitoring")

--==============================================================
-- 10. TRACKING MODULES
--==============================================================

local Tracker = {}

Tracker.Objects = {}

function Tracker.Clear()
    table.clear(Tracker.Objects)
end

function Tracker.Count(): number
    return #Tracker.Objects
end

function Tracker.Add(
    name: string,
    position: Vector3
): boolean
    if not Geometry.IsValidVector(position) then
        return false
    end

    if #Tracker.Objects >= CONFIG.MaxTrackedObjects then
        return false
    end

    table.insert(Tracker.Objects, {
        Name = name,
        Position = position,
        Timestamp = os.clock(),
    })

    return true
end

--==============================================================
-- 11. QUEST TRACKER
--==============================================================

local QuestTracker = {}

QuestTracker.ActiveQuest = nil
QuestTracker.LastUpdate = 0

function QuestTracker.Update()
    QuestTracker.LastUpdate = os.clock()
end

function QuestTracker.GetStatus(): string
    if QuestTracker.ActiveQuest == nil then
        return "No quest selected"
    end

    return tostring(QuestTracker.ActiveQuest)
end

--==============================================================
-- 12. FRUIT MONITOR
--==============================================================

local FruitScanner = {}

FruitScanner.Results = {}

function FruitScanner.Clear()
    table.clear(FruitScanner.Results)
end

function FruitScanner.Add(
    object: Instance
): boolean
    if not object:IsA("Model")
        and not object:IsA("BasePart") then
        return false
    end

    if #FruitScanner.Results >= 100 then
        return false
    end

    table.insert(
        FruitScanner.Results,
        object
    )

    return true
end

function FruitScanner.Count(): number
    return #FruitScanner.Results
end

--==============================================================
-- 13. BOSS MONITOR
--==============================================================

local BossTracker = {}

BossTracker.Targets = {}

function BossTracker.Clear()
    table.clear(BossTracker.Targets)
end

function BossTracker.Add(model: Model)
    if not model:IsA("Model") then
        return
    end

    local humanoid =
        model:FindFirstChildOfClass("Humanoid")

    if not humanoid then
        return
    end

    table.insert(
        BossTracker.Targets,
        {
            Model = model,
            Health = humanoid.Health,
            MaxHealth = humanoid.MaxHealth,
        }
    )
end

--==============================================================
-- 14. WAYPOINT SYSTEM
--==============================================================

local WaypointNavigator = {}

local Waypoints: {Waypoint} = {}

function WaypointNavigator.Add(
    name: string,
    position: Vector3
): boolean
    if #Waypoints >= CONFIG.MaxWaypoints then
        return false
    end

    if not Geometry.IsValidVector(position) then
        return false
    end

    table.insert(Waypoints, {
        Name = name,
        Position = position,
    })

    return true
end

function WaypointNavigator.Remove(index: number)
    if index < 1 or index > #Waypoints then
        return
    end

    table.remove(Waypoints, index)
end

function WaypointNavigator.GetAll(): {Waypoint}
    return table.clone(Waypoints)
end

--==============================================================
-- 15. SESSION METRICS
--==============================================================

local SessionMetrics = {}

SessionMetrics.StartTime = os.clock()
SessionMetrics.Frames = 0
SessionMetrics.LastFPS = 0

function SessionMetrics.Update(deltaTime: number)
    SessionMetrics.Frames += 1

    if deltaTime > 0 then
        SessionMetrics.LastFPS =
            math.floor(1 / deltaTime)
    end
end

function SessionMetrics.GetUptime(): number
    return os.clock() - SessionMetrics.StartTime
end

--==============================================================
-- 16. GUI UTILITIES
--==============================================================

local GUI = {}

local function Create(
    className: string,
    properties: {[string]: any},
    parent: Instance
): Instance
    local object = Instance.new(className)

    for property, value in pairs(properties) do
        (object :: any)[property] = value
    end

    object.Parent = parent

    return object
end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "GoirolaInterface"
ScreenGui.ResetOnSpawn = false
ScreenGui.IgnoreGuiInset = true

local success, err = pcall(function()
    ScreenGui.Parent = LocalPlayer:WaitForChild("PlayerGui")
end)

if not success then
    Logger.Error(tostring(err))
    return
end

--==============================================================
-- 17. MAIN WINDOW
--==============================================================

local Main = Create("Frame", {
    Name = "Main",
    Size = UDim2.fromOffset(650, 430),
    Position = UDim2.new(0.5, -325, 0.5, -215),
    BackgroundColor3 = COLORS.Background,
    BorderSizePixel = 0,
}, ScreenGui) :: Frame

Create("UICorner", {
    CornerRadius = UDim.new(0, 10),
}, Main)

Create("UIStroke", {
    Color = COLORS.Border,
    Thickness = 1,
}, Main)

--==============================================================
-- 18. HEADER
--==============================================================

local Header = Create("Frame", {
    Size = UDim2.new(1, 0, 0, 48),
    BackgroundColor3 = COLORS.Secondary,
    BorderSizePixel = 0,
}, Main) :: Frame

Create("UICorner", {
    CornerRadius = UDim.new(0, 10),
}, Header)

local Title = Create("TextLabel", {
    Size = UDim2.new(0, 250, 1, 0),
    Position = UDim2.fromOffset(15, 0),
    BackgroundTransparency = 1,
    Text = "GOIROLA  /  V1",
    TextColor3 = COLORS.Accent,
    TextSize = 19,
    Font = Enum.Font.GothamBold,
    TextXAlignment = Enum.TextXAlignment.Left,
}, Header)

local CloseButton = Create("TextButton", {
    Size = UDim2.fromOffset(35, 30),
    Position = UDim2.new(1, -43, 0, 9),
    BackgroundColor3 = COLORS.Panel,
    Text = "X",
    TextColor3 = COLORS.Text,
    TextSize = 15,
    Font = Enum.Font.GothamBold,
}, Header) :: TextButton

--==============================================================
-- 19. NAVIGATION
--==============================================================

local Sidebar = Create("Frame", {
    Size = UDim2.new(0, 145, 1, -58),
    Position = UDim2.fromOffset(8, 54),
    BackgroundColor3 = COLORS.Secondary,
    BorderSizePixel = 0,
}, Main) :: Frame

Create("UICorner", {
    CornerRadius = UDim.new(0, 8),
}, Sidebar)

local Content = Create("Frame", {
    Size = UDim2.new(1, -168, 1, -65),
    Position = UDim2.fromOffset(160, 55),
    BackgroundColor3 = COLORS.Background,
    BorderSizePixel = 0,
}, Main) :: Frame

local PageTitle = Create("TextLabel", {
    Size = UDim2.new(1, -20, 0, 38),
    Position = UDim2.fromOffset(12, 5),
    BackgroundTransparency = 1,
    Text = "Dashboard",
    TextColor3 = COLORS.Text,
    Font = Enum.Font.GothamBold,
    TextSize = 20,
    TextXAlignment = Enum.TextXAlignment.Left,
}, Content)

local PageContainer = Create("ScrollingFrame", {
    Size = UDim2.new(1, -15, 1, -55),
    Position = UDim2.fromOffset(8, 48),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ScrollBarThickness = 3,
    CanvasSize = UDim2.fromOffset(0, 0),
    AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, Content) :: ScrollingFrame

local PageLayout = Create("UIListLayout", {
    Padding = UDim.new(0, 8),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, PageContainer) :: UIListLayout

--==============================================================
-- 20. PAGE MANAGEMENT
--==============================================================

local Pages = {
    "Dashboard",
    "Visuals",
    "Fruits",
    "Quests",
    "Bosses",
    "Raids",
    "Player",
    "Navigation",
    "Settings",
}

local CurrentPage = "Dashboard"
local PageButtons: {[string]: TextButton} = {}

local function ClearPage()
    for _, child in ipairs(PageContainer:GetChildren()) do
        if child:IsA("GuiObject")
            and not child:IsA("UIListLayout") then
            child:Destroy()
        end
    end
end

local function CreatePageLabel(
    text: string
)
    Create("TextLabel", {
        Size = UDim2.new(1, -10, 0, 30),
        BackgroundTransparency = 1,
        Text = text,
        TextColor3 = COLORS.Muted,
        TextSize = 13,
        Font = Enum.Font.Gotham,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, PageContainer)
end

local function CreateInfoCard(
    title: string,
    description: string
)
    local card = Create("Frame", {
        Size = UDim2.new(1, -8, 0, 75),
        BackgroundColor3 = COLORS.Panel,
        BorderSizePixel = 0,
    }, PageContainer)

    Create("UICorner", {
        CornerRadius = UDim.new(0, 7),
    }, card)

    Create("TextLabel", {
        Size = UDim2.new(1, -20, 0, 25),
        Position = UDim2.fromOffset(10, 7),
        BackgroundTransparency = 1,
        Text = title,
        TextColor3 = COLORS.Text,
        TextSize = 14,
        Font = Enum.Font.GothamBold,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, card)

    Create("TextLabel", {
        Size = UDim2.new(1, -20, 0, 30),
        Position = UDim2.fromOffset(10, 34),
        BackgroundTransparency = 1,
        Text = description,
        TextColor3 = COLORS.Muted,
        TextSize = 11,
        Font = Enum.Font.Gotham,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, card)
end

--==============================================================
-- 21. MODULE TOGGLE
--==============================================================

local function CreateModuleToggle(
    moduleName: string
)
    local module = Modules[moduleName]

    if not module then
        return
    end

    local button = Create("TextButton", {
        Size = UDim2.new(1, -8, 0, 48),
        BackgroundColor3 = COLORS.Panel,
        Text = "",
        AutoButtonColor = false,
    }, PageContainer) :: TextButton

    Create("UICorner", {
        CornerRadius = UDim.new(0, 7),
    }, button)

    local label = Create("TextLabel", {
        Size = UDim2.new(0.7, 0, 1, 0),
        Position = UDim2.fromOffset(12, 0),
        BackgroundTransparency = 1,
        Text = module.Name,
        TextColor3 = COLORS.Text,
        TextSize = 13,
        Font = Enum.Font.GothamBold,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, button)

    local status = Create("TextLabel", {
        Size = UDim2.fromOffset(65, 25),
        Position = UDim2.new(1, -76, 0.5, -12),
        BackgroundColor3 = COLORS.Border,
        Text = "OFF",
        TextColor3 = COLORS.Text,
        TextSize = 11,
        Font = Enum.Font.GothamBold,
    }, button) :: TextLabel

    Create("UICorner", {
        CornerRadius = UDim.new(0, 5),
    }, status)

    button.MouseButton1Click:Connect(function()
        module.Enabled = not module.Enabled

        status.Text = module.Enabled and "ON" or "OFF"

        status.BackgroundColor3 =
            module.Enabled and COLORS.Accent
            or COLORS.Border

        status.TextColor3 =
            module.Enabled and COLORS.Background
            or COLORS.Text

        Logger.Info(
            module.Name
            .. (module.Enabled and " enabled" or " disabled")
        )
    end)
end

--==============================================================
-- 22. DASHBOARD
--==============================================================

local function RenderDashboard()
    CreatePageLabel("SYSTEM STATUS")

    CreateInfoCard(
        "Framework",
        "GOIROLA V1 - Client framework initialized."
    )

    CreateInfoCard(
        "Player",
        LocalPlayer.Name
    )

    CreateInfoCard(
        "Character",
        CharacterValidator.IsAlive()
            and "Alive"
            or "Unavailable"
    )

    CreateInfoCard(
        "Tracked objects",
        tostring(Tracker.Count())
    )

    CreateInfoCard(
        "Fruit results",
        tostring(FruitScanner.Count())
    )

    CreateInfoCard(
        "Session uptime",
        string.format(
            "%.1f seconds",
            SessionMetrics.GetUptime()
        )
    )

    CreatePageLabel("QUICK MODULES")

    CreateModuleToggle("ESP")
    CreateModuleToggle("FruitScanner")
    CreateModuleToggle("QuestTracker")
    CreateModuleToggle("BossTracker")
end

--==============================================================
-- 23. VISUAL PAGE
--==============================================================

local function RenderVisuals()
    CreatePageLabel("VISUAL SYSTEM")

    CreateInfoCard(
        "Projection",
        "WorldToViewportPoint projection utilities."
    )

    CreateInfoCard(
        "ESP",
        "Visual monitoring module configuration."
    )

    CreateModuleToggle("ESP")

    CreateInfoCard(
        "Object filtering",
        "Only validated objects can enter the tracking registry."
    )
end

--==============================================================
-- 24. FRUIT PAGE
--==============================================================

local function RenderFruits()
    CreatePageLabel("FRUIT MONITOR")

    CreateInfoCard(
        "Scanner",
        "Tracks configured fruit objects."
    )

    CreateInfoCard(
        "Results",
        tostring(FruitScanner.Count())
    )

    CreateModuleToggle("FruitScanner")
end

--==============================================================
-- 25. QUEST PAGE
--==============================================================

local function RenderQuests()
    CreatePageLabel("QUEST TRACKER")

    CreateInfoCard(
        "Current quest",
        QuestTracker.GetStatus()
    )

    CreateInfoCard(
        "Last update",
        string.format(
            "%.2f",
            QuestTracker.LastUpdate
        )
    )

    CreateModuleToggle("QuestTracker")
end

--==============================================================
-- 26. BOSS PAGE
--==============================================================

local function RenderBosses()
    CreatePageLabel("BOSS MONITOR")

    CreateInfoCard(
        "Tracked bosses",
        tostring(#BossTracker.Targets)
    )

    CreateModuleToggle("BossTracker")
end

--==============================================================
-- 27. RAID PAGE
--==============================================================

local function RenderRaids()
    CreatePageLabel("RAID MONITOR")

    CreateInfoCard(
        "Raid status",
        "Waiting for verified game information."
    )

    CreateModuleToggle("RaidMonitor")
end

--==============================================================
-- 28. PLAYER PAGE
--==============================================================

local function RenderPlayer()
    CreatePageLabel("PLAYER ANALYTICS")

    CreateInfoCard(
        "Player name",
        LocalPlayer.Name
    )

    CreateInfoCard(
        "Mastery planner",
        "Planning and progress monitoring."
    )

    CreateModuleToggle("MasteryPlanner")
    CreateModuleToggle("InventoryAuditor")
    CreateModuleToggle("DamageMeter")
end

--==============================================================
-- 29. NAVIGATION PAGE
--==============================================================

local function RenderNavigation()
    CreatePageLabel("WAYPOINT NAVIGATION")

    CreateInfoCard(
        "Waypoints",
        tostring(#Waypoints)
    )

    CreateInfoCard(
        "Navigation",
        "Authorized waypoint planning."
    )

    CreateModuleToggle("WaypointNavigator")
end

--==============================================================
-- 30. SETTINGS PAGE
--==============================================================

local function RenderSettings()
    CreatePageLabel("FRAMEWORK SETTINGS")

    CreateInfoCard(
        "Version",
        VERSION
    )

    CreateInfoCard(
        "Update interval",
        tostring(CONFIG.UpdateInterval)
    )

    CreateInfoCard(
        "Maximum logs",
        tostring(CONFIG.MaxLogs)
    )

    CreateInfoCard(
        "Bindings",
        "Game-specific bindings require verification."
    )

    CreateInfoCard(
        "Diagnostics",
        "Errors and events are stored in a circular buffer."
    )
end

--==============================================================
-- 31. PAGE ROUTER
--==============================================================

local function RenderPage(name: string)
    CurrentPage = name
    PageTitle.Text = name

    ClearPage()

    if name == "Dashboard" then
        RenderDashboard()
    elseif name == "Visuals" then
        RenderVisuals()
    elseif name == "Fruits" then
        RenderFruits()
    elseif name == "Quests" then
        RenderQuests()
    elseif name == "Bosses" then
        RenderBosses()
    elseif name == "Raids" then
        RenderRaids()
    elseif name == "Player" then
        RenderPlayer()
    elseif name == "Navigation" then
        RenderNavigation()
    elseif name == "Settings" then
        RenderSettings()
    end
end

--==============================================================
-- 32. SIDEBAR BUTTONS
--==============================================================

local SidebarLayout = Create("UIListLayout", {
    Padding = UDim.new(0, 5),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, Sidebar)

for index, pageName in ipairs(Pages) do
    local button = Create("TextButton", {
        Size = UDim2.new(1, -12, 0, 34),
        Position = UDim2.fromOffset(6, 0),
        BackgroundColor3 = COLORS.Secondary,
        Text = pageName,
        TextColor3 = COLORS.Muted,
        Font = Enum.Font.Gotham,
        TextSize = 12,
        LayoutOrder = index,
    }, Sidebar) :: TextButton

    Create("UICorner", {
        CornerRadius = UDim.new(0, 5),
    }, button)

    PageButtons[pageName] = button

    button.MouseButton1Click:Connect(function()
        for _, other in pairs(PageButtons) do
            other.BackgroundColor3 = COLORS.Secondary
            other.TextColor3 = COLORS.Muted
        end

        button.BackgroundColor3 = COLORS.Panel
        button.TextColor3 = COLORS.Accent

        RenderPage(pageName)
    end)
end

--==============================================================
-- 33. DRAGGING
--==============================================================

local dragging = false
local dragStart = Vector2.zero
local startPosition = UDim2.new()

Header.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then

        dragging = true
        dragStart = input.Position
        startPosition = Main.Position
    end
end)

UserInputService.InputChanged:Connect(function(input)
    if not dragging then
        return
    end

    if input.UserInputType == Enum.UserInputType.MouseMovement
        or input.UserInputType == Enum.UserInputType.Touch then

        local delta = input.Position - dragStart

        Main.Position = UDim2.new(
            startPosition.X.Scale,
            startPosition.X.Offset + delta.X,
            startPosition.Y.Scale,
            startPosition.Y.Offset + delta.Y
        )
    end
end)

UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
        dragging = false
    end
end)

--==============================================================
-- 34. MINIMIZE
--==============================================================

local minimized = false

local MinimizeButton = Create("TextButton", {
    Size = UDim2.fromOffset(35, 30),
    Position = UDim2.new(1, -83, 0, 9),
    BackgroundColor3 = COLORS.Panel,
    Text = "-",
    TextColor3 = COLORS.Text,
    TextSize = 18,
    Font = Enum.Font.GothamBold,
}, Header) :: TextButton

MinimizeButton.MouseButton1Click:Connect(function()
    minimized = not minimized

    Sidebar.Visible = not minimized
    Content.Visible = not minimized

    Main.Size = minimized
        and UDim2.fromOffset(650, 48)
        or UDim2.fromOffset(650, 430)
end)

--==============================================================
-- 35. CLOSE
--==============================================================

local stopped = false

local function Shutdown()
    if stopped then
        return
    end

    stopped = true

    Logger.Info("Shutting down GOIROLA")

    for _, connection in ipairs(Connections) do
        connection:Disconnect()
    end

    table.clear(Connections)

    ScreenGui:Destroy()

    Tracker.Clear()
    FruitScanner.Clear()
    BossTracker.Clear()
end

CloseButton.MouseButton1Click:Connect(Shutdown)

--==============================================================
-- 36. MAIN LOOP
--==============================================================

Connections = {}

local accumulator = 0

table.insert(
    Connections,
    RunService.Heartbeat:Connect(function(deltaTime)
        if stopped then
            return
        end

        accumulator += deltaTime

        if accumulator < CONFIG.UpdateInterval then
            return
        end

        accumulator = 0

        SessionMetrics.Update(deltaTime)

        QuestTracker.Update()
    end)
)

--==============================================================
-- 37. KEYBOARD SHORTCUTS
--==============================================================

table.insert(
    Connections,
    UserInputService.InputBegan:Connect(function(input, processed)
        if processed or stopped then
            return
        end

        if input.KeyCode == Enum.KeyCode.RightControl then
            Main.Visible = not Main.Visible
        end
    end)
)

--==============================================================
-- 38. INITIALIZATION
--==============================================================

RenderPage("Dashboard")

PageButtons["Dashboard"].BackgroundColor3 = COLORS.Panel
PageButtons["Dashboard"].TextColor3 = COLORS.Accent

Logger.Info("GOIROLA initialized")
Logger.Info("Version: " .. VERSION)
Logger.Info("Client: " .. LocalPlayer.Name)

print("================================")
print(" GOIROLA V1 INITIALIZED")
print(" Press RIGHT CTRL to toggle UI")
print("================================")
