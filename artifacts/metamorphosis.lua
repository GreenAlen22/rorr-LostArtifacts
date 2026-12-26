-- artifacts/metamorphosis.lua
-- Every player becomes a random survivor each stage, with the loadout last set
-- for it on their own machine. Items stay.

local LA  = Lostartifacts
local S   = LA.State
local art = LA.Artifacts.metamorphosis

local M = {}
LA.Metamorphosis = M

M.ONLINE_DELAY = 120    -- frames

local function unlocked(survivor)
    local ok, res = pcall(function()
        local a = survivor.achievement_id
        if a == nil or a < 0 then return true end
        return Util.bool(gm.achievement_is_unlocked_or_null_any_player(a))
    end)
    return ok and res
end

local function candidates(current)
    local out = {}
    local n = math.floor(tonumber(Global.count_survivor) or 0)
    for i = 0, n - 1 do
        if i ~= current and unlocked(Survivor.wrap(i)) then out[#out + 1] = i end
    end
    return out
end

-- The player's own saved loadout for this survivor, on this machine.
local function loadout_for(survivor)
    local loadout = gm.save_get_survivor_loadout(survivor)
    gm.validate_PlayerLoadoutSelection(loadout, survivor)
    return loadout
end

local function find_survivor(ns, id)
    local ok, s = pcall(function() return Survivor.find(id, ns) end)
    if ok and s then return s end
    return nil
end

-- Client: the host made our player this survivor; send back our loadout for it.
M.answer = function(ns, id)
    local s = find_survivor(ns, id)
    if not s then
        log.warning("LostArtifacts: metamorphosis to a survivor this machine does not have: "..ns.."-"..id)
        return
    end
    LA.Net.send_morph_loadout(ns, id, loadout_for(s.value))
end

-- Host. Applied only if the player still is that survivor: a reply can arrive
-- after the next stage has drawn another one.
M.apply_loadout = function(player, ns, id, loadout)
    if not Net.host or not Instance.exists(player) then return end
    local s = find_survivor(ns, id)
    if not s then return end
    player = Instance.wrap(player)
    if math.floor(tonumber(player.class) or -1) ~= s.value then return end
    gm.validate_PlayerLoadoutSelection(loadout, s.value)
    local ok, err = pcall(function() gm.player_set_class(player.value, s.value, loadout) end)
    if ok then
        S.morph_loadouts = S.morph_loadouts + 1
    else
        log.warning("LostArtifacts: metamorphosis loadout not applied -> "..tostring(err))
    end
end

-- Host only. Returns how many players changed.
M.morph_all = function()
    if not Net.host then return 0 end
    local n = 0
    for _, p in ipairs(Instance.find_all(gm.constants.oP)) do
        if not Util.bool(p.dead) then
            local current = math.floor(tonumber(p.class) or -1)
            local pool = candidates(current)
            if #pool > 0 then
                local pick = pool[math.random(1, #pool)]
                local own = (not Net.online) or Util.bool(p.is_local)
                local ok, err = pcall(function()
                    if own then
                        gm.player_set_class(p.value, pick, loadout_for(pick))
                    else
                        gm.player_set_class(p.value, pick)
                        local s = Survivor.wrap(pick)
                        LA.Net.send_morph(p, s.namespace, s.identifier)
                    end
                end)
                if ok then
                    n = n + 1
                else
                    log.warning("LostArtifacts: metamorphosis could not change a player -> "..tostring(err))
                end
            end
        end
    end
    S.morphs = S.morphs + n
    return n
end

Callback.add(Callback.ON_STAGE_START, function()
    if not Net.host then return end
    if not LA.is_on(art) then return end
    LA.after(Net.online and M.ONLINE_DELAY or 1, function()
        if LA.is_on(art) then M.morph_all() end
    end)
end)

M.state = function()
    local names = {}
    for _, p in ipairs(Instance.find_all(gm.constants.oP)) do
        local ok, id = pcall(function() return Survivor.wrap(p.class).identifier end)
        names[#names + 1] = ok and tostring(id) or "?"
    end
    return string.format("metamorphosis: on=%s changes=%d client loadouts applied=%d survivors now=[%s] unlocked=%d",
        tostring(LA.is_on(art)), S.morphs, S.morph_loadouts, table.concat(names, ", "), #candidates(-1))
end
