-- artifacts/frailty.lua
-- Fall damage x2 of maximum health (vanilla takes a share of current health,
-- which can never kill), armor ignored, no non-lethal clamp.

local LA  = Lostartifacts
local S   = LA.State
local art = LA.Artifacts.frailty

local F = {}
LA.Frailty = F

F.THRESHOLD         = 26    -- vanilla fall threshold
F.MONSTER_THRESHOLD = 16    -- the same for monsters
F.MULTIPLIER        = 2     -- RoR2: doubled
F.FLAGS             = 1     -- ignore armor; flag 2 (non-lethal) dropped

local pending = {}      -- actor id -> pVspeed at landing, between pre and post

local function authority(actor)
    local ok, res = pcall(function() return actor:is_authority() end)
    return ok and Util.bool(res)
end

local h_pre = Hook.add_pre(gm.constants.actor_phy_on_landed, function(self, other, result, args)
    if not LA.is_on(art) then return end
    if self == nil then return end
    local ok, v, inv, team = pcall(function() return self.pVspeed, self.invincible, self.team end)
    if not ok or v == nil then return end
    if v < (team == 2 and F.MONSTER_THRESHOLD or F.THRESHOLD) then return end
    if inv ~= 0 then return end
    if not authority(self) then return end

    -- invincible = 1 for the call fails only the fall-damage check; the rest of
    -- the landing (Headstompers) runs as usual.
    pending[self.id] = v
    self.invincible = 1
end)

local h_post = Hook.add_post(gm.constants.actor_phy_on_landed, function(self, other, result, args)
    if self == nil then return end
    local id = self.id
    local v = pending[id]
    if not v then return end
    pending[id] = nil
    self.invincible = 0

    -- Turned off between pre and post: deal the vanilla hit by hand.
    local maxhp = tonumber(self.maxhp) or 0
    local dmg, flags
    if LA.is_on(art) then
        dmg   = math.ceil(maxhp * v * F.MULTIPLIER / 100)
        flags = F.FLAGS
    elseif v >= F.THRESHOLD then
        dmg   = math.ceil((tonumber(self.hp) or 0) * v / 100)
        flags = 3
    else
        return
    end
    if dmg <= 0 then return end

    gm.damage_inflict(self.value, dmg, flags, -4, self.x, self.y, dmg, 2, Color.WHITE, false)
    gm.sound_play_networked(gm.constants.wFallDamage, 1, 1, self.x, self.y)

    if flags == F.FLAGS then
        S.falls = S.falls + 1
        if self.team == 2 then S.fall_mobs = S.fall_mobs + 1 end
        if (tonumber(self.hp) or 1) <= 0 then S.fall_kill = S.fall_kill + 1 end
    end
end)

LA.bind(art, { h_pre, h_post })

-- Clears what a death between pre and post might leave behind.
Callback.add(Callback.ON_STAGE_START, function() pending = {} end)

F.state = function()
    local n = 0
    for _ in pairs(pending) do n = n + 1 end
    return string.format("frailty: on=%s landings=%d of them monsters=%d left at 0 hp=%d pending=%d",
        tostring(LA.is_on(art)), S.falls, S.fall_mobs, S.fall_kill, n)
end
