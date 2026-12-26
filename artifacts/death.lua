-- artifacts/death.lua
-- When one player dies, everyone dies. The others die a frame later through
-- actor_kill, never inside the death being processed.

local LA  = Lostartifacts
local S   = LA.State
local art = LA.Artifacts.death

local D = {}
LA.Death = D

local cascading = false

local function is_player(actor)
    local ok, idx = pcall(function() return actor.object_index end)
    return ok and idx == gm.constants.oP
end

D.take_all = function(except_id)
    if not Net.host then return 0 end
    local n = 0
    cascading = true
    for _, p in ipairs(Instance.find_all(gm.constants.oP)) do
        if p.id ~= except_id and not Util.bool(p.dead) then
            local ok, err = pcall(function() p:kill() end)
            if ok then
                n = n + 1
            else
                log.warning("LostArtifacts: death could not take a player -> "..tostring(err))
            end
        end
    end
    cascading = false
    S.deaths = S.deaths + n
    return n
end

Callback.add(Callback.ON_DEATH, function(actor, out_of_bounds)
    if cascading then return end
    if not Net.host then return end
    if not LA.is_on(art) then return end
    if not is_player(actor) then return end

    local id = actor.id
    LA.after(1, function()
        if LA.is_on(art) then D.take_all(id) end
    end)
end)

D.state = function()
    return string.format("death: on=%s players taken along=%d", tostring(LA.is_on(art)), S.deaths)
end
