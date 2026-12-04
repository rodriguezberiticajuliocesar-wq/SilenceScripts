--!strict
-- Game Tooling & State Automation Architecture Module (Luau)

local ToolingCore = {}
ToolingCore.__index = ToolingCore

export type Vec3 = {
    x: number,
    y: number,
    z: number,
}

export type BoundBox = {
    minX: number,
    minY: number,
    minZ: number,
    maxX: number,
    maxY: number,
    maxZ: number,
}

export type ModuleState = "Uninitialized" | "Configured" | "Running" | "Paused" | "Stopped"

export type ResolverEntry = {
    key: string,
    path: { string }?,
    enabled: boolean,
    lastValidatedAt: number,
}

export type TaskStats = {
    name: string,
    ticks: number,
    successes: number,
    failures: number,
    lastDurationMs: number,
    avgDurationMs: number,
}

local DEFAULT_CONFIG = {
    version = 1,
    tickIntervalSec = 0.15,
    maxSearchRadius = 500.0,
    stepDistance = 24.0,
    stepDelaySec = 0.08,
    maxStepsPerMove = 40,
    antiAfkIntervalSec = 120.0,
    healthMinRatio = 0.25,
    maxEntitiesPerScan = 256,
    historyCapacity = 128,
    strictValidation = true,
}

local MathUtil = {}

function MathUtil.isFiniteNumber(n: any): boolean
    return typeof(n) == "number" and n == n and n > -math.huge and n < math.huge
end

function MathUtil.vec3(x: number, y: number, z: number): Vec3
    return {
        x = if MathUtil.isFiniteNumber(x) then x else 0,
        y = if MathUtil.isFiniteNumber(y) then y else 0,
        z = if MathUtil.isFiniteNumber(z) then z else 0,
    }
end

function MathUtil.vec3Zero(): Vec3
    return { x = 0, y = 0, z = 0 }
end

function MathUtil.vec3Sub(a: Vec3, b: Vec3): Vec3
    return MathUtil.vec3(a.x - b.x, a.y - b.y, a.z - b.z)
end

function MathUtil.vec3Scale(a: Vec3, s: number): Vec3
    return MathUtil.vec3(a.x * s, a.y * s, a.z * s)
end

function MathUtil.vec3Dot(a: Vec3, b: Vec3): number
    return a.x * b.x + a.y * b.y + a.z * b.z
end

function MathUtil.vec3Length(a: Vec3): number
    return math.sqrt(MathUtil.vec3Dot(a, a))
end

function MathUtil.vec3Distance(a: Vec3, b: Vec3): number
    return MathUtil.vec3Length(MathUtil.vec3Sub(a, b))
end

function MathUtil.clamp(val: number, minVal: number, maxVal: number): number
    if val < minVal then
        return minVal
    elseif val > maxVal then
        return maxVal
    end
    return val
end

function MathUtil.lerp(a: number, b: number, t: number): number
    local clampedT = MathUtil.clamp(t, 0, 1)
    return a + (b - a) * clampedT
end

function MathUtil.vec3Lerp(a: Vec3, b: Vec3, t: number): Vec3
    local clampedT = MathUtil.clamp(t, 0, 1)
    return MathUtil.vec3(
        MathUtil.lerp(a.x, b.x, clampedT),
        MathUtil.lerp(a.y, b.y, clampedT),
        MathUtil.lerp(a.z, b.z, clampedT)
    )
end

local AutoFarmEngine = {}
AutoFarmEngine.__index = AutoFarmEngine

function AutoFarmEngine.new(config: any, telemetry: any)
    local self = setmetatable({}, AutoFarmEngine)
    self._id = 10
    self._tag = "Farm"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function AutoFarmEngine:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function AutoFarmEngine:isEnabled(): boolean
    return self._enabled
end

function AutoFarmEngine:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function AutoFarmEngine:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function AutoFarmEngine:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function AutoFarmEngine:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function AutoFarmEngine:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "AutoFarmEngine",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local QuestTracker = {}
QuestTracker.__index = QuestTracker

function QuestTracker.new(config: any, telemetry: any)
    local self = setmetatable({}, QuestTracker)
    self._id = 11
    self._tag = "Quest"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function QuestTracker:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function QuestTracker:isEnabled(): boolean
    return self._enabled
end

function QuestTracker:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function QuestTracker:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function QuestTracker:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function QuestTracker:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function QuestTracker:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "QuestTracker",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local MobGatherer = {}
MobGatherer.__index = MobGatherer

function MobGatherer.new(config: any, telemetry: any)
    local self = setmetatable({}, MobGatherer)
    self._id = 12
    self._tag = "Mob"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function MobGatherer:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function MobGatherer:isEnabled(): boolean
    return self._enabled
end

function MobGatherer:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function MobGatherer:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function MobGatherer:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function MobGatherer:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function MobGatherer:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "MobGatherer",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local CombatCadence = {}
CombatCadence.__index = CombatCadence

function CombatCadence.new(config: any, telemetry: any)
    local self = setmetatable({}, CombatCadence)
    self._id = 13
    self._tag = "Combat"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function CombatCadence:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function CombatCadence:isEnabled(): boolean
    return self._enabled
end

function CombatCadence:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function CombatCadence:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function CombatCadence:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function CombatCadence:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function CombatCadence:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "CombatCadence",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local SkillSequencer = {}
SkillSequencer.__index = SkillSequencer

function SkillSequencer.new(config: any, telemetry: any)
    local self = setmetatable({}, SkillSequencer)
    self._id = 14
    self._tag = "Skill"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function SkillSequencer:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function SkillSequencer:isEnabled(): boolean
    return self._enabled
end

function SkillSequencer:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function SkillSequencer:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function SkillSequencer:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function SkillSequencer:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function SkillSequencer:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "SkillSequencer",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local RaidCoordinator = {}
RaidCoordinator.__index = RaidCoordinator

function RaidCoordinator.new(config: any, telemetry: any)
    local self = setmetatable({}, RaidCoordinator)
    self._id = 15
    self._tag = "Raid"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function RaidCoordinator:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function RaidCoordinator:isEnabled(): boolean
    return self._enabled
end

function RaidCoordinator:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function RaidCoordinator:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function RaidCoordinator:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function RaidCoordinator:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function RaidCoordinator:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "RaidCoordinator",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local SeaEventMonitor = {}
SeaEventMonitor.__index = SeaEventMonitor

function SeaEventMonitor.new(config: any, telemetry: any)
    local self = setmetatable({}, SeaEventMonitor)
    self._id = 16
    self._tag = "Sea"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function SeaEventMonitor:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function SeaEventMonitor:isEnabled(): boolean
    return self._enabled
end

function SeaEventMonitor:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function SeaEventMonitor:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function SeaEventMonitor:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function SeaEventMonitor:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function SeaEventMonitor:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "SeaEventMonitor",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local FruitScanner = {}
FruitScanner.__index = FruitScanner

function FruitScanner.new(config: any, telemetry: any)
    local self = setmetatable({}, FruitScanner)
    self._id = 17
    self._tag = "Fruit"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function FruitScanner:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function FruitScanner:isEnabled(): boolean
    return self._enabled
end

function FruitScanner:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function FruitScanner:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function FruitScanner:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function FruitScanner:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function FruitScanner:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "FruitScanner",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local FruitCollector = {}
FruitCollector.__index = FruitCollector

function FruitCollector.new(config: any, telemetry: any)
    local self = setmetatable({}, FruitCollector)
    self._id = 18
    self._tag = "Fruit"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function FruitCollector:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function FruitCollector:isEnabled(): boolean
    return self._enabled
end

function FruitCollector:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function FruitCollector:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function FruitCollector:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function FruitCollector:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function FruitCollector:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "FruitCollector",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local StatAllocator = {}
StatAllocator.__index = StatAllocator

function StatAllocator.new(config: any, telemetry: any)
    local self = setmetatable({}, StatAllocator)
    self._id = 19
    self._tag = "Stats"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function StatAllocator:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function StatAllocator:isEnabled(): boolean
    return self._enabled
end

function StatAllocator:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function StatAllocator:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function StatAllocator:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function StatAllocator:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function StatAllocator:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "StatAllocator",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local MasteryPlanner = {}
MasteryPlanner.__index = MasteryPlanner

function MasteryPlanner.new(config: any, telemetry: any)
    local self = setmetatable({}, MasteryPlanner)
    self._id = 20
    self._tag = "Mastery"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function MasteryPlanner:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function MasteryPlanner:isEnabled(): boolean
    return self._enabled
end

function MasteryPlanner:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function MasteryPlanner:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function MasteryPlanner:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function MasteryPlanner:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function MasteryPlanner:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "MasteryPlanner",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local EspProjection = {}
EspProjection.__index = EspProjection

function EspProjection.new(config: any, telemetry: any)
    local self = setmetatable({}, EspProjection)
    self._id = 21
    self._tag = "ESP"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function EspProjection:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function EspProjection:isEnabled(): boolean
    return self._enabled
end

function EspProjection:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function EspProjection:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function EspProjection:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function EspProjection:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function EspProjection:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "EspProjection",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local EspFilter = {}
EspFilter.__index = EspFilter

function EspFilter.new(config: any, telemetry: any)
    local self = setmetatable({}, EspFilter)
    self._id = 22
    self._tag = "ESP"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function EspFilter:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function EspFilter:isEnabled(): boolean
    return self._enabled
end

function EspFilter:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function EspFilter:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function EspFilter:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function EspFilter:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function EspFilter:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "EspFilter",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local WaypointNavigator = {}
WaypointNavigator.__index = WaypointNavigator

function WaypointNavigator.new(config: any, telemetry: any)
    local self = setmetatable({}, WaypointNavigator)
    self._id = 23
    self._tag = "Nav"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function WaypointNavigator:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function WaypointNavigator:isEnabled(): boolean
    return self._enabled
end

function WaypointNavigator:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function WaypointNavigator:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function WaypointNavigator:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function WaypointNavigator:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function WaypointNavigator:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "WaypointNavigator",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local PortalRouter = {}
PortalRouter.__index = PortalRouter

function PortalRouter.new(config: any, telemetry: any)
    local self = setmetatable({}, PortalRouter)
    self._id = 24
    self._tag = "Nav"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function PortalRouter:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function PortalRouter:isEnabled(): boolean
    return self._enabled
end

function PortalRouter:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function PortalRouter:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function PortalRouter:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function PortalRouter:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function PortalRouter:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "PortalRouter",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local SafetyGuard = {}
SafetyGuard.__index = SafetyGuard

function SafetyGuard.new(config: any, telemetry: any)
    local self = setmetatable({}, SafetyGuard)
    self._id = 25
    self._tag = "Safety"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function SafetyGuard:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function SafetyGuard:isEnabled(): boolean
    return self._enabled
end

function SafetyGuard:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function SafetyGuard:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function SafetyGuard:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function SafetyGuard:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function SafetyGuard:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "SafetyGuard",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local AntiIdlePulse = {}
AntiIdlePulse.__index = AntiIdlePulse

function AntiIdlePulse.new(config: any, telemetry: any)
    local self = setmetatable({}, AntiIdlePulse)
    self._id = 26
    self._tag = "Safety"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function AntiIdlePulse:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function AntiIdlePulse:isEnabled(): boolean
    return self._enabled
end

function AntiIdlePulse:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function AntiIdlePulse:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function AntiIdlePulse:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function AntiIdlePulse:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function AntiIdlePulse:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "AntiIdlePulse",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local ServerHopPlanner = {}
ServerHopPlanner.__index = ServerHopPlanner

function ServerHopPlanner.new(config: any, telemetry: any)
    local self = setmetatable({}, ServerHopPlanner)
    self._id = 27
    self._tag = "Server"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function ServerHopPlanner:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function ServerHopPlanner:isEnabled(): boolean
    return self._enabled
end

function ServerHopPlanner:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function ServerHopPlanner:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function ServerHopPlanner:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function ServerHopPlanner:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function ServerHopPlanner:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "ServerHopPlanner",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local LootFilter = {}
LootFilter.__index = LootFilter

function LootFilter.new(config: any, telemetry: any)
    local self = setmetatable({}, LootFilter)
    self._id = 28
    self._tag = "Loot"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function LootFilter:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function LootFilter:isEnabled(): boolean
    return self._enabled
end

function LootFilter:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function LootFilter:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function LootFilter:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function LootFilter:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function LootFilter:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "LootFilter",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local InventoryAuditor = {}
InventoryAuditor.__index = InventoryAuditor

function InventoryAuditor.new(config: any, telemetry: any)
    local self = setmetatable({}, InventoryAuditor)
    self._id = 29
    self._tag = "Inv"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function InventoryAuditor:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function InventoryAuditor:isEnabled(): boolean
    return self._enabled
end

function InventoryAuditor:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function InventoryAuditor:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function InventoryAuditor:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function InventoryAuditor:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function InventoryAuditor:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "InventoryAuditor",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local WeaponSelector = {}
WeaponSelector.__index = WeaponSelector

function WeaponSelector.new(config: any, telemetry: any)
    local self = setmetatable({}, WeaponSelector)
    self._id = 30
    self._tag = "Loadout"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function WeaponSelector:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function WeaponSelector:isEnabled(): boolean
    return self._enabled
end

function WeaponSelector:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function WeaponSelector:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function WeaponSelector:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function WeaponSelector:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function WeaponSelector:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "WeaponSelector",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local BossTracker = {}
BossTracker.__index = BossTracker

function BossTracker.new(config: any, telemetry: any)
    local self = setmetatable({}, BossTracker)
    self._id = 31
    self._tag = "Boss"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function BossTracker:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function BossTracker:isEnabled(): boolean
    return self._enabled
end

function BossTracker:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function BossTracker:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function BossTracker:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function BossTracker:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function BossTracker:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "BossTracker",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local EventScheduler = {}
EventScheduler.__index = EventScheduler

function EventScheduler.new(config: any, telemetry: any)
    local self = setmetatable({}, EventScheduler)
    self._id = 32
    self._tag = "Event"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function EventScheduler:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function EventScheduler:isEnabled(): boolean
    return self._enabled
end

function EventScheduler:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function EventScheduler:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function EventScheduler:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function EventScheduler:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function EventScheduler:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "EventScheduler",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local ProfileStore = {}
ProfileStore.__index = ProfileStore

function ProfileStore.new(config: any, telemetry: any)
    local self = setmetatable({}, ProfileStore)
    self._id = 33
    self._tag = "Config"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function ProfileStore:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function ProfileStore:isEnabled(): boolean
    return self._enabled
end

function ProfileStore:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function ProfileStore:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function ProfileStore:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function ProfileStore:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function ProfileStore:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "ProfileStore",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local HotkeyDispatcher = {}
HotkeyDispatcher.__index = HotkeyDispatcher

function HotkeyDispatcher.new(config: any, telemetry: any)
    local self = setmetatable({}, HotkeyDispatcher)
    self._id = 34
    self._tag = "Input"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function HotkeyDispatcher:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function HotkeyDispatcher:isEnabled(): boolean
    return self._enabled
end

function HotkeyDispatcher:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function HotkeyDispatcher:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function HotkeyDispatcher:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function HotkeyDispatcher:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function HotkeyDispatcher:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "HotkeyDispatcher",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local OverlayLayout = {}
OverlayLayout.__index = OverlayLayout

function OverlayLayout.new(config: any, telemetry: any)
    local self = setmetatable({}, OverlayLayout)
    self._id = 35
    self._tag = "UI"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function OverlayLayout:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function OverlayLayout:isEnabled(): boolean
    return self._enabled
end

function OverlayLayout:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function OverlayLayout:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function OverlayLayout:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function OverlayLayout:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function OverlayLayout:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "OverlayLayout",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local RateLimiter = {}
RateLimiter.__index = RateLimiter

function RateLimiter.new(config: any, telemetry: any)
    local self = setmetatable({}, RateLimiter)
    self._id = 36
    self._tag = "Net"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function RateLimiter:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function RateLimiter:isEnabled(): boolean
    return self._enabled
end

function RateLimiter:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function RateLimiter:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function RateLimiter:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function RateLimiter:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function RateLimiter:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "RateLimiter",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local RemoteQueue = {}
RemoteQueue.__index = RemoteQueue

function RemoteQueue.new(config: any, telemetry: any)
    local self = setmetatable({}, RemoteQueue)
    self._id = 37
    self._tag = "Net"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function RemoteQueue:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function RemoteQueue:isEnabled(): boolean
    return self._enabled
end

function RemoteQueue:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function RemoteQueue:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function RemoteQueue:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function RemoteQueue:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function RemoteQueue:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "RemoteQueue",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local StateSnapshot = {}
StateSnapshot.__index = StateSnapshot

function StateSnapshot.new(config: any, telemetry: any)
    local self = setmetatable({}, StateSnapshot)
    self._id = 38
    self._tag = "Core"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function StateSnapshot:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function StateSnapshot:isEnabled(): boolean
    return self._enabled
end

function StateSnapshot:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function StateSnapshot:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function StateSnapshot:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function StateSnapshot:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function StateSnapshot:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "StateSnapshot",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local TargetScorer = {}
TargetScorer.__index = TargetScorer

function TargetScorer.new(config: any, telemetry: any)
    local self = setmetatable({}, TargetScorer)
    self._id = 39
    self._tag = "Target"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function TargetScorer:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function TargetScorer:isEnabled(): boolean
    return self._enabled
end

function TargetScorer:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function TargetScorer:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function TargetScorer:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function TargetScorer:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function TargetScorer:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "TargetScorer",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local PathValidator = {}
PathValidator.__index = PathValidator

function PathValidator.new(config: any, telemetry: any)
    local self = setmetatable({}, PathValidator)
    self._id = 40
    self._tag = "Nav"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function PathValidator:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function PathValidator:isEnabled(): boolean
    return self._enabled
end

function PathValidator:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function PathValidator:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function PathValidator:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function PathValidator:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function PathValidator:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "PathValidator",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local DamageMeter = {}
DamageMeter.__index = DamageMeter

function DamageMeter.new(config: any, telemetry: any)
    local self = setmetatable({}, DamageMeter)
    self._id = 41
    self._tag = "Metrics"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function DamageMeter:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function DamageMeter:isEnabled(): boolean
    return self._enabled
end

function DamageMeter:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function DamageMeter:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function DamageMeter:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function DamageMeter:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function DamageMeter:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "DamageMeter",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local SessionStopwatch = {}
SessionStopwatch.__index = SessionStopwatch

function SessionStopwatch.new(config: any, telemetry: any)
    local self = setmetatable({}, SessionStopwatch)
    self._id = 42
    self._tag = "Metrics"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function SessionStopwatch:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function SessionStopwatch:isEnabled(): boolean
    return self._enabled
end

function SessionStopwatch:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function SessionStopwatch:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function SessionStopwatch:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function SessionStopwatch:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function SessionStopwatch:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "SessionStopwatch",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local ErrorCircuitBreaker = {}
ErrorCircuitBreaker.__index = ErrorCircuitBreaker

function ErrorCircuitBreaker.new(config: any, telemetry: any)
    local self = setmetatable({}, ErrorCircuitBreaker)
    self._id = 43
    self._tag = "Core"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function ErrorCircuitBreaker:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function ErrorCircuitBreaker:isEnabled(): boolean
    return self._enabled
end

function ErrorCircuitBreaker:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function ErrorCircuitBreaker:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function ErrorCircuitBreaker:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function ErrorCircuitBreaker:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function ErrorCircuitBreaker:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "ErrorCircuitBreaker",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local DependencyGraph = {}
DependencyGraph.__index = DependencyGraph

function DependencyGraph.new(config: any, telemetry: any)
    local self = setmetatable({}, DependencyGraph)
    self._id = 44
    self._tag = "Core"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function DependencyGraph:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function DependencyGraph:isEnabled(): boolean
    return self._enabled
end

function DependencyGraph:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function DependencyGraph:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function DependencyGraph:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function DependencyGraph:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function DependencyGraph:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "DependencyGraph",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

local DiagnosticExporter = {}
DiagnosticExporter.__index = DiagnosticExporter

function DiagnosticExporter.new(config: any, telemetry: any)
    local self = setmetatable({}, DiagnosticExporter)
    self._id = 45
    self._tag = "Diag"
    self._enabled = false
    self._config = config or DEFAULT_CONFIG
    self._telemetry = telemetry
    self._ticks = 0
    self._okCount = 0
    self._errCount = 0
    self._lastValue = nil :: any
    self._history = {} :: { number }
    return self
end

function DiagnosticExporter:setEnabled(enabled: boolean)
    self._enabled = (enabled == true)
end

function DiagnosticExporter:isEnabled(): boolean
    return self._enabled
end

function DiagnosticExporter:validateContext(ctx: { [string]: any }?): boolean
    if typeof(ctx) ~= "table" then
        return false
    end
    local cfg = self._config
    if cfg and cfg.strictValidation then
        if ctx.now ~= nil and not MathUtil.isFiniteNumber(ctx.now) then
            return false
        end
    end
    return true
end

function DiagnosticExporter:computeScore(weight: number, distance: number, maxRadius: number): number
    local safeWeight = if MathUtil.isFiniteNumber(weight) then weight else 1.0
    local safeDist = math.max(if MathUtil.isFiniteNumber(distance) then distance else 0.0, 0.0)
    local safeMax = math.max(if MathUtil.isFiniteNumber(maxRadius) then maxRadius else 500.0, 1.0)
    local proximity = MathUtil.clamp(1.0 - (safeDist / safeMax), 0.0, 1.0)
    return safeWeight * proximity
end

function DiagnosticExporter:recordMetric(value: number)
    if not MathUtil.isFiniteNumber(value) then
        return
    end
    table.insert(self._history, value)
    local cap = (self._config and self._config.historyCapacity) or 128
    while #self._history > cap do
        table.remove(self._history, 1)
    end
    self._lastValue = value
end

function DiagnosticExporter:step(ctx: { [string]: any }?): (boolean, any)
    self._ticks += 1
    if not self._enabled then
        return false, "disabled"
    end
    if not self:validateContext(ctx) then
        self._errCount += 1
        return false, "invalid_context"
    end
    local dist = if ctx and ctx.distance then ctx.distance else 0
    local score = self:computeScore(1.0, dist, (self._config and self._config.maxSearchRadius) or 500.0)
    self:recordMetric(score)
    self._okCount += 1
    return true, score
end

function DiagnosticExporter:stats(): TaskStats
    local sum = 0
    for _, v in ipairs(self._history) do
        sum += v
    end
    local avg = if #self._history > 0 then (sum / #self._history) else 0
    return {
        name = "DiagnosticExporter",
        ticks = self._ticks,
        successes = self._okCount,
        failures = self._errCount,
        lastDurationMs = 0,
        avgDurationMs = avg,
    }
end

function ToolingCore.new(userConfig: { [string]: any }?)
    local cfg = {}
    for k, v in pairs(DEFAULT_CONFIG) do
        cfg[k] = v
    end
    local self = setmetatable({}, ToolingCore)
    self.config = cfg
    self.state = "Configured" :: ModuleState
    self.modules = {} :: { [string]: any }
    self._order = {} :: { string }
    self.modules.AutoFarmEngine = AutoFarmEngine.new(self.config, nil)
    table.insert(self._order, "AutoFarmEngine")
    self.modules.QuestTracker = QuestTracker.new(self.config, nil)
    table.insert(self._order, "QuestTracker")
    self.modules.MobGatherer = MobGatherer.new(self.config, nil)
    table.insert(self._order, "MobGatherer")
    self.modules.CombatCadence = CombatCadence.new(self.config, nil)
    table.insert(self._order, "CombatCadence")
    self.modules.SkillSequencer = SkillSequencer.new(self.config, nil)
    table.insert(self._order, "SkillSequencer")
    self.modules.RaidCoordinator = RaidCoordinator.new(self.config, nil)
    table.insert(self._order, "RaidCoordinator")
    self.modules.SeaEventMonitor = SeaEventMonitor.new(self.config, nil)
    table.insert(self._order, "SeaEventMonitor")
    self.modules.FruitScanner = FruitScanner.new(self.config, nil)
    table.insert(self._order, "FruitScanner")
    self.modules.FruitCollector = FruitCollector.new(self.config, nil)
    table.insert(self._order, "FruitCollector")
    self.modules.StatAllocator = StatAllocator.new(self.config, nil)
    table.insert(self._order, "StatAllocator")
    self.modules.MasteryPlanner = MasteryPlanner.new(self.config, nil)
    table.insert(self._order, "MasteryPlanner")
    self.modules.EspProjection = EspProjection.new(self.config, nil)
    table.insert(self._order, "EspProjection")
    self.modules.EspFilter = EspFilter.new(self.config, nil)
    table.insert(self._order, "EspFilter")
    self.modules.WaypointNavigator = WaypointNavigator.new(self.config, nil)
    table.insert(self._order, "WaypointNavigator")
    self.modules.PortalRouter = PortalRouter.new(self.config, nil)
    table.insert(self._order, "PortalRouter")
    self.modules.SafetyGuard = SafetyGuard.new(self.config, nil)
    table.insert(self._order, "SafetyGuard")
    self.modules.AntiIdlePulse = AntiIdlePulse.new(self.config, nil)
    table.insert(self._order, "AntiIdlePulse")
    self.modules.ServerHopPlanner = ServerHopPlanner.new(self.config, nil)
    table.insert(self._order, "ServerHopPlanner")
    self.modules.LootFilter = LootFilter.new(self.config, nil)
    table.insert(self._order, "LootFilter")
    self.modules.InventoryAuditor = InventoryAuditor.new(self.config, nil)
    table.insert(self._order, "InventoryAuditor")
    self.modules.WeaponSelector = WeaponSelector.new(self.config, nil)
    table.insert(self._order, "WeaponSelector")
    self.modules.BossTracker = BossTracker.new(self.config, nil)
    table.insert(self._order, "BossTracker")
    self.modules.EventScheduler = EventScheduler.new(self.config, nil)
    table.insert(self._order, "EventScheduler")
    self.modules.ProfileStore = ProfileStore.new(self.config, nil)
    table.insert(self._order, "ProfileStore")
    self.modules.HotkeyDispatcher = HotkeyDispatcher.new(self.config, nil)
    table.insert(self._order, "HotkeyDispatcher")
    self.modules.OverlayLayout = OverlayLayout.new(self.config, nil)
    table.insert(self._order, "OverlayLayout")
    self.modules.RateLimiter = RateLimiter.new(self.config, nil)
    table.insert(self._order, "RateLimiter")
    self.modules.RemoteQueue = RemoteQueue.new(self.config, nil)
    table.insert(self._order, "RemoteQueue")
    self.modules.StateSnapshot = StateSnapshot.new(self.config, nil)
    table.insert(self._order, "StateSnapshot")
    self.modules.TargetScorer = TargetScorer.new(self.config, nil)
    table.insert(self._order, "TargetScorer")
    self.modules.PathValidator = PathValidator.new(self.config, nil)
    table.insert(self._order, "PathValidator")
    self.modules.DamageMeter = DamageMeter.new(self.config, nil)
    table.insert(self._order, "DamageMeter")
    self.modules.SessionStopwatch = SessionStopwatch.new(self.config, nil)
    table.insert(self._order, "SessionStopwatch")
    self.modules.ErrorCircuitBreaker = ErrorCircuitBreaker.new(self.config, nil)
    table.insert(self._order, "ErrorCircuitBreaker")
    self.modules.DependencyGraph = DependencyGraph.new(self.config, nil)
    table.insert(self._order, "DependencyGraph")
    self.modules.DiagnosticExporter = DiagnosticExporter.new(self.config, nil)
    table.insert(self._order, "DiagnosticExporter")

    return self
end

return ToolingCore
