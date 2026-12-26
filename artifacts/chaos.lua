-- artifacts/chaos.lua
-- Friendly fire: for one Begin Step of every bullet and explosion its team is 3,
-- which team_canhit lets hit everyone.

local LA = Lostartifacts
local S  = LA.State
local art = LA.Artifacts.chaos

local C = {}
LA.Chaos = C

C.NEUTRAL = 3

-- `active`, cached: reading it through the API on every attack is slow.
local on = LA.is_on(art)
Callback.add(art.on_set_active, function(active) on = Util.bool(active) end)
Callback.add(Callback.ON_GAME_END, function() on = false end)

local armed = nil

local function disarm()
    if not armed then return end
    local a = armed
    armed = nil
    pcall(function() a.info.team = a.team end)
    if a.parent then
        pcall(function()
            if Instance.exists(a.parent) then a.parent.intangible = a.intangible end
        end)
    end
end

-- Explosion id -> blast or swing. A blast carries its burst sprite into its
-- first step; a swing has -1 or, made through the API, sNone. Blasts hit their owner.
local SNONE = gm.constants.sNone
local blasts = {}

local function is_blast(self)
    local id = self.id
    local b = blasts[id]
    if b == nil then
        local spr = tonumber(self.sprite_index) or -1
        b = spr >= 0 and spr ~= SNONE
        blasts[id] = b
    end
    return b
end

local function arm(self, explosion)
    -- A post-hook lost to an error must not leave a team or an owner changed.
    disarm()
    if not on or self == nil then return end

    local info = self.attack_info
    if not info or info.value == nil then return end
    local team = info.team
    if team ~= 1 and team ~= 2 then return end
    local parent = info.parent
    local spares_owner = Instance.exists(parent) and not (explosion and is_blast(self))

    -- Remember first, change after: whatever throws below is undone by disarm.
    local a = { info = info, team = team }
    armed = a
    info.team = C.NEUTRAL
    if spares_owner then
        parent = Instance.wrap(parent)
        if not Util.bool(parent.intangible) then
            a.parent, a.intangible = parent, parent.intangible
            parent.intangible = true
        end
    end
    S.ff_armed = S.ff_armed + 1
end

local hooks = {}
for event, explosion in pairs({ gml_Object_oBulletAttack_Step_1 = false, gml_Object_oExplosionAttack_Step_1 = true }) do
    hooks[#hooks + 1] = Hook.add_pre(event, function(self, other) arm(self, explosion) end)
    hooks[#hooks + 1] = Hook.add_post(event, function(self, other) disarm() end)
end
LA.bind(art, hooks)

Callback.add(Callback.ON_STAGE_START, function()
    disarm()
    blasts = {}
    on = LA.is_on(art)
end)

-- Same-team hits, for lostartifacts_state.
Callback.add(Callback.ON_ATTACK_HIT, function(hit_info)
    if not on then return end
    local ok, same = pcall(function()
        local a, t = hit_info.inflictor, hit_info.target_true
        if not (Instance.exists(a) and Instance.exists(t)) then return false end
        a, t = Instance.wrap(a), Instance.wrap(t)
        return a.id ~= t.id and a.team == t.team
    end)
    if ok and same then S.ff_hits = S.ff_hits + 1 end
end)

C.state = function()
    return string.format("chaos: on=%s cached=%s attacks made friendly=%d same-team hits=%d armed now=%s",
        tostring(LA.is_on(art)), tostring(on), S.ff_armed, S.ff_hits, tostring(armed ~= nil))
end
