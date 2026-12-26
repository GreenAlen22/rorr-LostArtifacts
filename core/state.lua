-- core/state.lua
-- Mod-wide table, settings, run state and shared helpers.

Lostartifacts = Lostartifacts or {}
local LA = Lostartifacts

-- Order is part of the lobby asset hash: an array, walked with ipairs.
LA.ORDER = { "chaos", "evolution", "soul", "frailty", "swarms", "death", "metamorphosis", "vengeance", "devotion", "delusion" }

local DEFAULTS = {
    evolution_hud    = true,   -- monster items under the difficulty bar
    evolution_stacks = 1,      -- stacks of each new item per stage
}
LA.STACKS_MIN = 1
LA.STACKS_MAX = 3

LA.Config = {}
for k, v in pairs(DEFAULTS) do LA.Config[k] = v end

local toml = TOML.new()

-- A malformed file makes read() throw (log.error throws here): keep defaults.
local ok, saved = pcall(function() return toml:read() end)
if ok and type(saved) == "table" then
    for k, v in pairs(DEFAULTS) do
        if type(saved[k]) == type(v) then LA.Config[k] = saved[k] end
    end
elseif not ok then
    log.warning("LostArtifacts: settings unreadable, defaults used -> "..tostring(saved))
end
do
    local n = math.floor(tonumber(LA.Config.evolution_stacks) or DEFAULTS.evolution_stacks)
    LA.Config.evolution_stacks = math.max(LA.STACKS_MIN, math.min(LA.STACKS_MAX, n))
end

LA.save = function()
    local okw, err = pcall(function() toml:write(LA.Config) end)
    if not okw then log.warning("LostArtifacts: settings not saved -> "..tostring(err)) end
end

-- Survives a hotload, so a reload mid-run keeps Evolution's list.
local S = LA.State or {}
LA.State = S

S.reset = function()
    S.evo_list  = {}    -- { {ns = "ror", id = "soldiersSyringe", count = 1}, ... } one per kind, first-roll order
    S.evo_history = {}  -- same entries, one per roll (host); what each monster is synced against
    S.evo_step  = 0     -- stages granted so far (host); position in the tier pattern
    S.evo_given = 0     -- item_give calls made by Evolution this run (host)
    S.ff_armed  = 0     -- attacks Chaos made hit-everyone on this machine
    S.ff_hits   = 0     -- same-team hits seen on this machine while Chaos is on
    S.souls     = 0     -- Wisps Soul raised this run (host)
    S.soul_marks = 0    -- Soul Wisps marked on this machine (host: raised; client: by packet)
    S.soul_burned = 0   -- Soul Wisps whose burn took them to 0 (host)
    S.falls     = 0     -- landings Frailty took over on this machine
    S.fall_mobs = 0     -- of them, monsters
    S.fall_kill = 0     -- of them, how many left the actor at 0 health or less
    S.twins     = 0     -- second monsters Swarms spawned (host)
    S.boss_twins = 0    -- of them, put into a boss party (host)
    S.deaths    = 0     -- survivors Death took along with a fallen one (host)
    S.morphs    = 0     -- survivor changes Metamorphosis made (host)
    S.morph_loadouts = 0 -- clients' own loadouts applied after a change (host)
    S.doppels   = 0     -- Vengeance doppelgangers made (host)
    S.doppel_items = 0  -- item stacks copied onto them (host)
    S.doppel_drops = 0  -- items they dropped on death (host)
    S.choices   = 0     -- choice crates resolved (host)
    S.eggs      = 0     -- Devotion eggs put down (host)
    S.hatched   = 0     -- Lemurians hatched (host)
    S.evolutions = 0    -- Devotion evolutions (host)
    S.lemurians_lost = 0 -- Lemurians that died (host)
    S.closed_chests = 0 -- chests Delusion closed again (host)
    S.cubes = 0         -- unlock cubes placed (core/unlock.lua)
    S.remembered = 0    -- right picks (host)
    S.forgotten = 0     -- wrong picks (host)
end
if S.evo_list == nil or S.evo_history == nil then S.reset() end

Callback.add(Callback.ON_GAME_START, function() S.reset() end)
Callback.add(Callback.ON_GAME_END,   function() S.reset() end)

-- Items that crash the game on a monster-side actor (monster, Umbra, Lemurian).
-- Read by Evolution, Vengeance and Devotion.
LA.CRASH_ITEMS = { mocha = true, medkit = true, impOverlordsTentacle = true }

-- `active` is a GML bool: a number, and a bare `if` on it is always true.
LA.is_on = function(art)
    if not art then return false end
    local okv, v = pcall(function() return art.active end)
    return okv and Util.bool(v) or false
end

-- Heavy hooks are toggled off while their artifact is off; each hook still
-- checks `active` itself.
LA.bind = function(art, handles)
    local function apply(on)
        for _, h in ipairs(handles) do
            local okt, err = pcall(function() h:toggle(on) end)
            if not okt then log.warning("LostArtifacts: toggle failed -> "..tostring(err)) end
        end
    end
    apply(LA.is_on(art))
    Callback.add(art.on_set_active, function(active)
        apply(Util.bool(active))
    end)
end

-- Replaces Alarm.add: after N paused frames it silently drops any timer of
-- N frames or more. This counts only unpaused frames.
local timers, timer_frame = {}, 0

LA.after = function(frames, fn)
    local n = math.max(1, math.floor((tonumber(frames) or 1) + 0.5))
    timers[#timers + 1] = { at = timer_frame + n, fn = fn }
end

Callback.add(Callback.ON_STEP, function()
    local okp, paused = pcall(function() return Global.pause end)
    if okp and Util.bool(paused) then return end
    timer_frame = timer_frame + 1
    if #timers == 0 then return end
    -- Split first: a call may add new timers while the due ones run.
    local due, keep = {}, {}
    for _, t in ipairs(timers) do
        if t.at <= timer_frame then due[#due + 1] = t else keep[#keep + 1] = t end
    end
    timers = keep
    for _, t in ipairs(due) do
        local okc, err = pcall(t.fn)
        if not okc then log.warning("LostArtifacts: delayed call failed -> "..tostring(err)) end
    end
end)

-- alarm_set is a GameMaker built-in, not an API method: gm.call is the fallback.
local alarm_warned = false
LA.alarm_set = function(inst, i, frames)
    if pcall(function() inst:alarm_set(i, frames) end) then return true end
    local ok, err = pcall(function() gm.call("alarm_set", inst.value, inst.value, i, frames) end)
    if not ok and not alarm_warned then
        alarm_warned = true
        log.warning("LostArtifacts: alarm_set reached no way in -> "..tostring(err))
    end
    return ok
end
