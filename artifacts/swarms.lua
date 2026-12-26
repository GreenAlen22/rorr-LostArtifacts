-- artifacts/swarms.lua
-- Twice the monsters, bosses included, each with half health and half rewards.
-- Hooks object events, not scripts: YYC inlines short scripts past any hook.

local LA  = Lostartifacts
local S   = LA.State
local art = LA.Artifacts.swarms

local SW = {}
LA.Swarms = SW

SW.HP_MULT     = 0.5
SW.REWARD_MULT = 0.5

local window = nil      -- host: { card, bonus, director, first = id } while Alarm 1 runs
local paired = {}       -- host: ids of regular spawns and their twins; a boss
                        -- among them that registers a party later is not doubled again
local making = false    -- host: a regular twin is being created; its init marks it paired

local function card_object(card)
    local ok, obj = pcall(function() return MonsterCard.wrap(card).object_id end)
    return ok and obj or nil
end

local h_pre = Hook.add_pre("gml_Object_oDirectorControl_Alarm_1", function(self, other)
    window = nil
    if not Net.host or self == nil then return end
    if not LA.is_on(art) then return end
    window = { card = self.card_choice, bonus = self.bonus_rate, director = self, first = nil }
end)

local h_post = Hook.add_post("gml_Object_oDirectorControl_Alarm_1", function(self, other)
    local w = window
    window = nil
    if not w or not w.first or not Instance.exists(w.first) then return end
    local orig = Instance.wrap(w.first)
    local obj = orig.object_index

    -- The event may swap the card for a boss card before spawning and draws a new
    -- one after, so it is read on both sides.
    local card
    for _, c in ipairs({ w.card, self and self.card_choice }) do
        if c ~= nil and card_object(c) == obj then card = c break end
    end

    local ok, twin = pcall(function()
        if card then
            -- player_target is a local of the event, so the player nearest the original
            -- stands in for it.
            local target = Instance.nearest(orig.x, orig.y, gm.constants.oP)
            local tx, ty = orig.x, orig.y
            if Instance.exists(target) then
                target = Instance.wrap(target)
                tx, ty = target.x, target.y
            end
            -- As a director method, never gm.director_spawn_monster_card: with no
            -- instance the script reads a null self and the game crashes.
            making = true
            local made = w.director:director_spawn_monster_card(tx, ty, card, w.bonus or 1)
            making = false
            return Instance.wrap(made)
        end
        making = true
        local made = Instance.create(orig.x, orig.y, obj)
        making = false
        return made
    end)
    making = false
    if not ok or not Instance.exists(twin) then
        log.warning("LostArtifacts: swarms twin not spawned -> "..tostring(twin))
        return
    end

    pcall(function() twin.point_value = orig.point_value end)
    local elite = tonumber(orig.elite_type) or -1
    if elite >= 0 then twin:elite_set(twin.value, elite) end
    paired[orig.id], paired[twin.id] = true, true
    S.twins = S.twins + 1
end)

-- ========== Bosses ==========

local twins = {}        -- boss twin id -> true, on every machine
local twin_of = {}      -- host: original id -> its boss twin's id
local doubling = false  -- host: twins of a party are being made right now

SW.mark_twin = function(inst)
    if not Instance.exists(inst) then return end
    twins[Instance.wrap(inst).id] = true
end

local NOT_TWINNABLE = {}
for _, name in ipairs({ "oWurmHead" }) do
    local ok, obj = pcall(function() return gm.constants[name] end)
    if ok and obj then NOT_TWINNABLE[obj] = true end
end

local function twinnable(obj)
    return not NOT_TWINNABLE[obj]
end

local function double_party(ep)
    local raw = Wrap.unwrap(ep)
    local list = gm.variable_struct_get(raw, "actor_ids")
    -- A copy first: the twins are appended to this same array.
    local ids = {}
    for i = 0, gm.array_length(list) - 1 do ids[#ids + 1] = gm.array_get(list, i) end

    for _, id in ipairs(ids) do
        local key = Instance.exists(id) and Instance.wrap(id).id
        -- A Vengeance Umbra is a survivor set up at spawn; a bare copy would be a
        -- plain Mercenary.
        local doppel = key and LA.Vengeance and LA.Vengeance.is_doppel(key)
        if key and twin_of[key] then
            -- Registered again (the Imp Overlord registers in its Create, then the
            -- teleporter again): its twin follows it into the new bar.
            local t = twin_of[key]
            if Instance.exists(t) then
                local twin = Instance.wrap(t)
                twin:actor_add_to_enemy_party(twin.value, raw)
            end
        elseif key and not twins[key] and not paired[key] and not doppel then
            local orig = Instance.wrap(id)
            local obj = orig.object_index
            if twinnable(obj) then
                local twin = Instance.create(orig.x, orig.y, obj)
                if Instance.exists(twin) then
                    local elite = tonumber(orig.elite_type) or -1
                    if elite >= 0 then twin:elite_set(twin.value, elite) end
                    twin:actor_add_to_enemy_party(twin.value, raw)
                    -- The Scavenger registers its own bar later and would take the twin with it.
                    twin.boss_party_initialized = true
                    twins[twin.id] = true
                    twin_of[key] = twin.id
                    LA.Net.send_twin(twin)
                    S.boss_twins = S.boss_twins + 1
                end
            end
        end
    end
end

local REGISTER = gm.constants["register_boss_party@gml_Object_oDirectorControl_Create_0"]
local h_party = nil
if REGISTER then
    h_party = Hook.add_pre(REGISTER, function(self, other, result, args)
        if not Net.host then return end
        if doubling then return false end
        if not LA.is_on(art) then return end
        local ep = args[1] and args[1].value
        if not ep then return end

        doubling = true
        local ok, err = pcall(double_party, ep)
        doubling = false
        if not ok then log.warning("LostArtifacts: swarms boss twins failed -> "..tostring(err)) end
    end)
else
    log.warning("LostArtifacts: register_boss_party not found; Swarms will not double bosses")
end

-- Not bound to the artifact: a twin left when Swarms goes off must still not
-- run its phase change.
for _, name in ipairs({ "oBoss1", "oBoss3", "oBoss4" }) do
    Hook.add_pre("gml_Object_"..name.."_Destroy_0", function(self, other)
        if self ~= nil and twins[self.id] then return false end
    end)
end

Callback.add(Callback.ON_STAGE_START, function()
    for _, set in ipairs({ twins, paired, twin_of }) do
        for id in pairs(set) do
            if not Instance.exists(id) then set[id] = nil end
        end
    end
end)
Callback.add(Callback.ON_GAME_END, function() twins, paired, twin_of = {}, {}, {} end)

local handles = { h_pre, h_post }
if h_party then handles[#handles + 1] = h_party end
LA.bind(art, handles)

Callback.add(Callback.ON_ENEMY_INIT, function(actor)
    if not LA.is_on(art) then return end
    if window and window.first == nil then
        window.first = actor.id
        paired[actor.id] = true
    end
    if making then paired[actor.id] = true end
    pcall(function()
        actor.exp_worth = (tonumber(actor.exp_worth) or 0) * SW.REWARD_MULT
    end)
end)

RecalculateStats.add(function(actor, api)
    if actor.team ~= 2 then return end
    if not LA.is_on(art) then return end
    api.maxhp_mult(SW.HP_MULT)
end)

SW.state = function()
    local n = 0
    for _ in pairs(twins) do n = n + 1 end
    return string.format("swarms: on=%s twins spawned=%d boss twins=%d boss twins alive here=%d",
        tostring(LA.is_on(art)), S.twins, S.boss_twins, n)
end
