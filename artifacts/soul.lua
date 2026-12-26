-- artifacts/soul.lua
-- A weaker light-blue Wisp rises from every slain monster and burns out in
-- 12 seconds. It gives no gold or experience, or every kill would pay twice.

local LA  = Lostartifacts
local S   = LA.State
local art = LA.Artifacts.soul

local SO = {}
LA.Soul = SO

SO.CAP         = 30         -- live Wisps of any origin; above it no new ones rise
SO.RISE        = 12         -- px above the body, so a ground corpse does not bury it
SO.HP_MULT     = 0.7        -- 30% weaker
SO.DAMAGE_MULT = 0.7
SO.LIFETIME    = 12 * 60    -- frames from full health to none
SO.LOOK        = "overloading"  -- vanilla elite whose palette row paints it light blue
SO.BAR_FRAMES  = 30         -- alarm[6] kept at this, so the bar never goes down

local souls = {}            -- instance id -> true, on this machine

local function wisp_object()
    local ok, obj = pcall(function() return gm.constants.oWisp end)
    return ok and obj or nil
end

local look_warned = false
local function paint(inst)
    local ok, err = pcall(function()
        local display = Elite.find(SO.LOOK, "ror").effect_display
        gm.actor_effectdisplay_attach(inst.value, Wrap.unwrap(display))
    end)
    if not ok and not look_warned then
        look_warned = true
        log.warning("LostArtifacts: soul wisp colour not applied -> "..tostring(err))
    end
end

-- Every machine. Returns true if the instance is now a Soul Wisp here.
SO.mark = function(inst)
    if not Instance.exists(inst) then return false end
    inst = Instance.wrap(inst)
    if souls[inst.id] then return true end
    souls[inst.id] = true
    S.soul_marks = S.soul_marks + 1

    pcall(function() inst.exp_worth = 0 end)
    paint(inst)
    -- recalculate_stats keeps the bar full when maxhp drops.
    gm.actor_queue_dirty(inst.value)
    return true
end

RecalculateStats.add(function(actor, api)
    if not souls[actor.id] then return end
    api.maxhp_mult(SO.HP_MULT)
    api.damage_mult(SO.DAMAGE_MULT)
    api.hp_regen_mult(0)
end)

SO.raise = function(x, y)
    if not Net.host then return false end
    local obj = wisp_object()
    if not obj then return false end
    if Instance.count(obj) >= SO.CAP then return false end
    local ok, inst = pcall(function() return Instance.create(x, y - SO.RISE, obj) end)
    if not ok then
        log.warning("LostArtifacts: soul wisp not created -> "..tostring(inst))
        return false
    end
    if not SO.mark(inst) then return false end
    LA.Net.send_soul(inst)
    S.souls = S.souls + 1
    return inst
end

Callback.add(Callback.ON_DEATH, function(actor, out_of_bounds)
    if not LA.is_on(art) then return end
    if not Net.host then return end
    if Util.bool(out_of_bounds) then return end
    if not Instance.exists(actor) then return end

    local ok, team, idx, x, y = pcall(function()
        return actor.team, actor.object_index, actor.x, actor.y
    end)
    if not ok or team ~= 2 then return end
    if idx == wisp_object() then return end

    SO.raise(x, y)
end)

-- Not gated on `active`: a risen Wisp burns out even if the artifact goes off.
-- The game can end a Wisp before the step that would take it to 0.
local last = {}         -- id -> { hp = left after the last burn, step = burn per frame }
Callback.add(Callback.ON_STEP, function()
    if next(souls) == nil then return end
    local floor = Net.host and -1 or 1
    for id in pairs(souls) do
        local gone = not Instance.exists(id)
        local inst = not gone and Instance.wrap(id)
        if gone or Util.bool(inst.dead) then
            local l = last[id]
            if Net.host and l and l.hp <= 2 * l.step then S.soul_burned = S.soul_burned + 1 end
            souls[id], last[id] = nil, nil
        else
            local maxhp = tonumber(inst.maxhp) or 0
            local hp = tonumber(inst.hp) or 0
            if maxhp > 0 then
                local step = maxhp / SO.LIFETIME
                local left = math.max(floor, hp - step)
                inst.hp = left
                last[id] = { hp = left, step = step }
            end
            LA.alarm_set(inst, 6, SO.BAR_FRAMES)
        end
    end
end)

Callback.add(Callback.ON_GAME_END, function() souls, last = {}, {} end)

SO.state = function()
    local obj = wisp_object()
    local n = 0
    for _ in pairs(souls) do n = n + 1 end
    return string.format("soul: on=%s raised=%d marked here=%d burned out=%d soul wisps alive=%d live wisps=%d cap=%d",
        tostring(LA.is_on(art)), S.souls, S.soul_marks, S.soul_burned, n, obj and Instance.count(obj) or -1, SO.CAP)
end
