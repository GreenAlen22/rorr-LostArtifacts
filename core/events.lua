-- core/events.lua
-- "Teleporter event over", once per stage, for Delusion and Devotion.
-- The game has no callback: the host watches the teleporter state reach 3.

local LA = Lostartifacts

local EV = { listeners = {}, done = false }
LA.Events = EV

EV.PERIOD = 30

-- fn() runs on the host when the teleporter event of the stage is over.
EV.on_teleporter_done = function(fn)
    EV.listeners[#EV.listeners + 1] = fn
end

EV.fire_teleporter_done = function()
    EV.done = true
    for _, fn in ipairs(EV.listeners) do
        local ok, err = pcall(fn)
        if not ok then log.warning("LostArtifacts: teleporter-done listener failed -> "..tostring(err)) end
    end
end

local function teleporter_finished()
    for _, name in ipairs({ "oTeleporter", "oTeleporterEpic" }) do
        local ok, tp = pcall(function() return Instance.find(gm.constants[name]) end)
        if ok and Instance.exists(tp) and (tonumber(tp.active) or 0) >= 3 then return true end
    end
    return false
end

local tick = 0
Callback.add(Callback.ON_STEP, function()
    if EV.done or not Net.host then return end
    tick = tick + 1
    if tick < EV.PERIOD then return end
    tick = 0
    if teleporter_finished() then EV.fire_teleporter_done() end
end)

Callback.add(Callback.ON_STAGE_START, function()
    EV.done = false
    tick = 0
end)
