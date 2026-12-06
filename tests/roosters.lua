local STATE = "/Game/BP/BP_GameState.BP_GameState_C"
local START = "OnRep_LevelHasStarted?"

local function object(fields)
    fields.IsValid = function(self) return not self.destroyed end
    fields.K2_DestroyActor = function(self) self.destroyed = true end
    return fields
end

local function boot(config)
    local game = { hooks = {}, pending = {}, originals = {}, spawned = {}, log = {} }
    local class = object({})
    local world = object({ GetAddress = function() return 0x1234 end })
    local sameWorld = object({ GetAddress = world.GetAddress })
    local otherWorld = object({ GetAddress = function() return 0x5678 end })
    local function actor(x, actorWorld)
        return object({
            GetWorld = function() return actorWorld end,
            K2_GetActorLocation = function() return { X = x, Y = 0, Z = 45 } end,
            GetClass = function() return class end,
            CapsuleComponent = { GetScaledCapsuleHalfHeight = function() return 45 end },
        })
    end
    function game.original(x, foreign)
        local rooster = actor(x, foreign and otherWorld or sameWorld)
        game.originals[#game.originals + 1] = rooster
        return rooster
    end
    local nav = object({})
    function nav:K2_GetRandomReachablePointInRadius(state, origin, out, radius)
        assert(state == game.state and origin.Z == 0 and radius == 900)
        assert(origin.X % 2000 == 0, "navigation must use a same-world original as its anchor")
        if game.noNavPoint then return false end
        game.queries = (game.queries or 0) + 1
        out.X, out.Y, out.Z = origin.X + ((game.queries - 1) // #game.originals + 1) * 300, 0, 0
        return true
    end
    local gameplay = {}
    function gameplay:BeginDeferredActorSpawnFromClass(state, actorClass, transform, collision, owner, scale)
        assert(state == game.state and actorClass == class and collision == 3 and owner == nil and scale == 1)
        if game.blocked then return nil end
        local new = actor(transform.Translation.X, world)
        function new:SpawnDefaultController()
            if not game.noController then self.Controller = object({}) end
        end
        function new:SetReplicates(replicates) self.replicates = replicates end
        game.spawned[#game.spawned + 1] = new
        return new
    end
    function gameplay:FinishSpawningActor(new, transform, scale)
        assert(transform.Translation.Z == 47 and scale == 1)
        return new
    end
    local env = setmetatable({
        loadfile = config and function() return load(config, "@test-config.lua", "t", {}) end or loadfile,
        require = function(name)
            assert(name == "UEHelpers")
            return {
                GetKismetSystemLibrary = function()
                    return { IsStandalone = function(_, mode) return mode.standalone end }
                end,
                GetGameplayStatics = function() return gameplay end,
            }
        end,
        RegisterInitGameStatePostHook = function(fn) game.init = fn end,
        RegisterHook = function(path, fn) game.hooks[path:sub(#STATE + 2)] = fn end,
        ExecuteInGameThread = function(fn) game.pending[#game.pending + 1] = fn end,
        FindAllOf = function(name) assert(name == "BP_MinorAI_Rooster_C"); return game.originals end,
        StaticFindObject = function() if not game.noNav then return nav end end,
        print = function(message) game.log[#game.log + 1] = message end,
    }, { __index = _G })
    local function ref(value) return { get = function() return value end } end
    function game.newRound(count, standalone)
        local state = object({
            IsA = function(_, path) return path == STATE end,
            GetWorld = function() return world end,
            PlayerArray = {},
        })
        for i = 1, count do state.PlayerArray[i] = object({}) end
        game.state = state
        if game.init then game.init(ref({ GameState = state, standalone = standalone })) end
        return state
    end
    function game.emit(name, state)
        if game.hooks[name] then game.hooks[name](ref(state or game.state)) end
    end
    function game.start()
        game.state["LevelHasStarted?"] = true
        game.emit(START)
    end
    function game.drain()
        while #game.pending > 0 do table.remove(game.pending, 1)() end
    end
    assert(loadfile("Mods/DumpsterRoosters/scripts/main.lua", "t", env))()
    return game
end

for _, case in ipairs({ {1, 0}, {5, 0}, {6, 1}, {10, 1}, {11, 2}, {15, 2}, {16, 3}, {20, 3}, {21, 4}, {40, 7}, {41, 8}, {250, 8} }) do
    local game = boot()
    local players, expected = case[1], case[2]
    game.newRound(players)
    for i = 0, 9 do game.original(i * 2000) end
    game.start()
    game.drain()
    assert(#game.spawned == expected, ("%d players should produce %d extra roosters"):format(players, expected))
end

local game = boot()
local state = game.newRound(9)
state.PlayerArray[7].bOnlySpectator = true
state.PlayerArray[8].bIsInactive = true
state.PlayerArray[9].destroyed = true
local original = game.original(0)
game.original(321, true)
game.emit(START)
game.drain()
assert(#game.spawned == 0, "do not spawn before the level starts")
game.start()
game.start()
game.drain()
local extra = assert(game.spawned[1])
assert(extra.replicates and extra.Controller:IsValid() and #game.spawned == 1)
assert(game.log[#game.log]:find("players=6 vanilla=1 requested_extra=1 spawned_extra=1", 1, true))
game.emit("RaccoonsWinThisLevel")
assert(not extra:IsValid() and not extra.Controller:IsValid() and original:IsValid(), "settlement must remove only extras")
game.newRound(6)
game.start()
game.drain()
assert(#game.spawned == 2, "a new round may spawn again")
game.emit("RaccoonsLoseThisLevel")
assert(not game.spawned[2]:IsValid())

for _, test in ipairs({ "travel", "settlement", "standalone", "foreign", "noNav", "noNavPoint", "blocked", "noController" }) do
    local g = boot()
    g.newRound(6, test == "standalone")
    g.original(test == "foreign" and 321 or 0, test == "foreign")
    g[test] = true
    g.start()
    if test == "travel" then g.newRound(6) end
    if test == "settlement" then g.emit("RaccoonsLoseThisLevel") end
    g.drain()
    for _, rooster in ipairs(g.spawned) do assert(not rooster:IsValid(), test .. " left an extra live rooster") end
    if test == "noController" or test == "blocked" or test == "noNav" or test == "noNavPoint" then
        assert(g.log[#g.log]:find("spawned_extra=0", 1, true), test .. " did not report the shortfall")
    end
end

for _, case in ipairs({
    { "return {PlayerTiers = {[2] = 1, [6] = 0}}", 5, 1 },
    { "return {PlayerTiers = {[2] = 1, [6] = 0}}", 6, 0 },
    { "return {PlayerTiers = {}}", 250, 0 },
    { "return {PlayerTiers = {[6] = 33}}", 6, 0 },
    { "return {PlayerTiers = {[1] = 1}}", 6, 0 },
}) do
    local g = boot(case[1])
    g.newRound(case[2])
    g.original(0)
    g.start()
    g.drain()
    assert(#g.spawned == case[3], "incorrect custom tier handling: " .. case[1])
end

print("DumpsterRoosters regression: PASS")
