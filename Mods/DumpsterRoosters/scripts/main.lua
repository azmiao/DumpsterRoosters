local function log(message, ...)
    print(string.format("[DumpsterRoosters] " .. message .. "\n", ...))
end

local scriptDir = assert(debug.getinfo(1, "S").source:match("^@(.*[/\\])"))
local loadConfig = loadfile(scriptDir .. "config.lua", "t", {})
local ok, config
if loadConfig then ok, config = pcall(loadConfig) end
local function integer(value, low, high)
    return type(value) == "number" and value % 1 == 0 and value >= low and value <= high
end
local tiers = ok and type(config) == "table" and config.PlayerTiers
if type(tiers) ~= "table" then
    log("Disabled: expected PlayerTiers = { [minimum players] = extra roosters } in config.lua.")
    return
end
local enabled = false
for minimum, extra in pairs(tiers) do
    if not integer(minimum, 2, 250) or not integer(extra, 0, 32) then
        log("Disabled: PlayerTiers requires integer player thresholds 2–250 and extra counts 0–32.")
        return
    end
    if extra > 0 then enabled = true end
end
if not enabled then return end

local UEHelpers = require("UEHelpers")
local STATE = "/Game/BP/BP_GameState.BP_GameState_C"
local ROOSTER = "BP_MinorAI_Rooster_C"
local NAVIGATION = "/Script/NavigationSystem.Default__NavigationSystemV1"
local SEARCH_RADIUS = 900
local MIN_DISTANCE_SQ = 250 ^ 2
local ADJUST_OR_REJECT = 3 -- ESpawnActorCollisionHandlingMethod
local MULTIPLY_WITH_ROOT = 1 -- ESpawnActorScaleMethod
local round

local function valid(object)
    return object ~= nil and object:IsValid()
end

local function playerCount(state)
    local count = 0
    for i = 1, #state.PlayerArray do
        local player = state.PlayerArray[i]
        if valid(player) and not player.bIsInactive and not player.bOnlySpectator then
            count = count + 1
        end
    end
    return count
end

local function clearPosition(location, used)
    for _, point in ipairs(used) do
        if (location.X - point.X)^2 + (location.Y - point.Y)^2 + (location.Z - point.Z)^2 < MIN_DISTANCE_SQ then
            return false
        end
    end
    return true
end

local function spawn(state, gameplay, class, location)
    local transform = {
        Translation = location,
        Rotation = { X = 0, Y = 0, Z = 0, W = 1 },
        Scale3D = { X = 1, Y = 1, Z = 1 },
    }
    local actor = gameplay:BeginDeferredActorSpawnFromClass(state, class, transform, ADJUST_OR_REJECT, nil, MULTIPLY_WITH_ROOT)
    if not valid(actor) then return end
    gameplay:FinishSpawningActor(actor, transform, MULTIPLY_WITH_ROOT)
    if not valid(actor) then return end
    if not valid(actor.Controller) then actor:SpawnDefaultController() end
    if not valid(actor.Controller) then
        actor:K2_DestroyActor()
        return
    end
    actor:SetReplicates(true)
    return actor
end

local function addRoosters(current)
    local state = current.state
    if round ~= current or current.finished or not valid(state) or not state["LevelHasStarted?"] then return end
    current.started = true
    local players = playerCount(state)
    local threshold, requested = 0, 0
    for minimum, extra in pairs(tiers) do
        if minimum <= players and minimum > threshold then
            threshold, requested = minimum, extra
        end
    end
    if requested == 0 then return end

    local world = state:GetWorld()
    if not valid(world) then return end
    local worldAddress = world:GetAddress()
    local originals, used = {}, {}
    local class
    for _, actor in ipairs(FindAllOf(ROOSTER) or {}) do
        local actorWorld = valid(actor) and actor:GetWorld() or nil
        if valid(actorWorld) and actorWorld:GetAddress() == worldAddress then
            local location = actor:K2_GetActorLocation()
            local halfHeight = actor.CapsuleComponent:GetScaledCapsuleHalfHeight()
            originals[#originals + 1] = { origin = { X = location.X, Y = location.Y, Z = location.Z - halfHeight }, height = halfHeight }
            used[#used + 1] = location
            if not class then class = actor:GetClass() end
        end
    end
    if #originals == 0 then return end

    local nav = StaticFindObject(NAVIGATION)
    if not valid(nav) then
        log("ROOSTERS players=%d vanilla=%d requested_extra=%d spawned_extra=0 reason=no_navigation", players, #originals, requested)
        return
    end
    local gameplay = UEHelpers.GetGameplayStatics()
    local point = {}
    for attempt = 1, requested * 8 do
        local anchor = originals[(attempt - 1) % #originals + 1]
        if nav:K2_GetRandomReachablePointInRadius(state, anchor.origin, point, SEARCH_RADIUS, nil, nil) then
            local location = { X = point.X, Y = point.Y, Z = point.Z + anchor.height + 2 }
            if clearPosition(location, used) then
                local actor = spawn(state, gameplay, class, location)
                if actor then
                    current.extra[#current.extra + 1] = actor
                    used[#used + 1] = actor:K2_GetActorLocation()
                    if #current.extra == requested then break end
                end
            end
        end
    end
    log("ROOSTERS players=%d vanilla=%d requested_extra=%d spawned_extra=%d", players, #originals, requested, #current.extra)
end

local function started(context)
    local current = round
    local state = context:get()
    if not current or state ~= current.state or current.finished or current.started or current.pending
            or not state["LevelHasStarted?"] then return end
    current.pending = true
    ExecuteInGameThread(function()
        current.pending = false
        addRoosters(current)
    end)
end

local function cleanup(context)
    local current = round
    if not current or context:get() ~= current.state or current.finished then return end
    current.finished = true
    for _, actor in ipairs(current.extra) do
        if valid(actor) then
            local controller = actor.Controller
            actor:K2_DestroyActor()
            if valid(controller) then controller:K2_DestroyActor() end
        end
    end
    current.extra = nil
end

local installed = false
RegisterInitGameStatePostHook(function(context)
    local mode = context:get()
    local state = mode.GameState
    round = nil
    if not valid(state) or not state:IsA(STATE) or UEHelpers.GetKismetSystemLibrary():IsStandalone(mode) then return end
    round = { state = state, extra = {} }
    if not installed then
        RegisterHook(STATE .. ":OnRep_LevelHasStarted?", started)
        RegisterHook(STATE .. ":RaccoonsWinThisLevel", cleanup)
        RegisterHook(STATE .. ":RaccoonsLoseThisLevel", cleanup)
        installed = true
        log("Ready: using PlayerTiers")
    end
end)
