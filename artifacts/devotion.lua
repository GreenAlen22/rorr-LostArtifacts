-- artifacts/devotion.lua
-- Broken drones become Lemurian Eggs; an offered item hatches an allied
-- Lemurian. All of a player's Lemurians share the offered items.

local LA  = Lostartifacts
local S   = LA.State
local art = LA.Artifacts.devotion

local D = {}
LA.Devotion = D

D.LEASH         = 700       -- px
D.LEASH_PERIOD  = 30        -- frames
D.RESPAWN_DELAY = 60        -- frames after stage start, players placed
D.ELITES_T1     = { 1, 2, 3, 4, 5 }
D.DRONE_PERIOD  = 30        -- frames between sweeps for broken drones
D.LIFT          = 24        -- px above the player's origin when brought to it: it lands, not sinks
D.ALLY_COLOUR   = 6804360   -- the game's ally health bar colour
D.BODIES        = { "oLizard", "oLizardRLG" }
-- Ally bonuses as the game gives its own monster ally, the friendly Imp:
-- health x2, damage x1.5, armour 20, about 1% regen a second. Evolution on top.
D.ALLY_HP       = 2
D.ALLY_DAMAGE   = 1.5
D.ALLY_ARMOR    = 20
D.ALLY_REGEN    = 0.000167  -- of max health, per frame

local followers = {}        -- host: list of { owner = player id, ns, id, evo, elite, inst }
local by_inst = {}          -- host: actor id -> follower
D.spawning = false          -- Evolution leaves the Lemurian being made alone

-- A newline cannot be in a namespace or an identifier; "-" can ("Author-Mod").
local function key(ns, id) return ns.."\n"..id end

local function mult(evo)
    if evo <= 0 then return 1 end
    if evo == 1 or evo == 3 then return 2 end
    if evo == 2 or evo == 4 then return 3 end
    return 3 * (1 + 0.1 * (evo - 4))
end

-- A player's pool: item key -> stacks. Each follower adds its item once,
-- plus once per evolution.
local function pool_of(owner)
    local pool = {}
    for _, f in ipairs(followers) do
        if f.owner == owner then
            local k = key(f.ns, f.id)
            pool[k] = (pool[k] or 0) + 1 + f.evo
        end
    end
    return pool
end

-- Make the actor carry exactly its owner's pool.
local function sync_items(f)
    if not f.inst or not Instance.exists(f.inst) then return end
    local actor = Instance.wrap(f.inst)
    local want = pool_of(f.owner)
    f.given = f.given or {}
    local keys = {}
    for k in pairs(want) do keys[k] = true end
    for k in pairs(f.given) do keys[k] = true end
    for k in pairs(keys) do
        local diff = (want[k] or 0) - (f.given[k] or 0)
        if diff ~= 0 then
            local ns, id = k:match("^(.-)\n(.+)$")
            local item = Item.find(id, ns)
            if item then
                if diff > 0 then actor:item_give(item, diff, Item.StackKind.NORMAL)
                else actor:item_take(item, -diff, Item.StackKind.NORMAL) end
                f.given[k] = (f.given[k] or 0) + diff
            end
        end
    end
end

local function sync_owner(owner)
    for _, f in ipairs(followers) do
        if f.owner == owner then sync_items(f) end
    end
end

-- Game frame counter for the death log line; 0 if unreadable.
local function timer_frame()
    local ok, v = pcall(function() return Global._current_frame end)
    return (ok and tonumber(v)) or 0
end

-- Host: a follower's actor at x, y for its evolution.
local function spawn(f, x, y)
    local obj = (f.evo >= 3) and gm.constants.oLizardRLG or gm.constants.oLizard
    D.spawning = true
    local ok, inst = pcall(function() return Instance.create(x, y, obj) end)
    D.spawning = false
    if not ok or not Instance.exists(inst) then
        log.warning("LostArtifacts: devotion Lemurian not made -> "..tostring(inst))
        return nil
    end
    f.inst = inst.id
    f.given = {}
    f.born = timer_frame()
    by_inst[inst.id] = f
    inst.is_character_enemy_targettable = true
    inst:actor_team_set(inst.value, 1)
    inst.exp_worth = 0
    if f.elite then inst:elite_set(inst.value, f.elite) end
    sync_items(f)
    inst:actor_queue_dirty(inst.value)
    return inst
end

local function despawn(f)
    if f.inst then
        by_inst[f.inst] = nil
        if Instance.exists(f.inst) then
            local inst = Instance.wrap(f.inst)
            f.inst = nil
            -- Destroying an actor tells the clients nothing; the removal message does.
            pcall(function() inst:net_send_instance_message(34, false) end)
            inst:destroy()
        end
        f.inst = nil
    end
end

RecalculateStats.add(function(actor, api)
    local f = by_inst[actor.id]
    if not f then return end
    local m = mult(f.evo)
    local hp = D.ALLY_HP * m
    api.maxhp_mult(hp)
    api.damage_mult(D.ALLY_DAMAGE * m)
    api.armor_add(D.ALLY_ARMOR)
    api.hp_regen_add((tonumber(actor.maxhp_base) or 0) * hp * D.ALLY_REGEN)
end)

-- ========== The egg ==========

-- A player's items minus those that crash the game on a monster-side actor.
D.offerable = function(actor)
    local out = {}
    for _, item in ipairs(LA.Choice.player_items(actor)) do
        if not LA.CRASH_ITEMS[item.identifier] then out[#out + 1] = item end
    end
    return out
end

local function sprite_id(key, fallback)
    local spr = LA.Sprites[key]
    return spr and spr.value or fallback
end

local egg = LA.Choice.new("lemurianEgg", {
    name   = "devotion",
    sprite = sprite_id("devotion_egg", gm.constants.sEgg),
    ping   = sprite_id("devotion_egg_ping", nil),
    key    = "lostartifacts.devotionEgg",
    -- The egg's origin may differ from the drone's: let it fall to the floor.
    setup  = function(inst)
        pcall(function() gm.call("move_contact_solid", inst.value, inst.value, 270, -1) end)
        LA.Choice.settle(inst)
    end,
    allowed = function(inst, actor)
        return #D.offerable(actor) > 0
    end,
    options = function(inst, actor)
        return D.offerable(actor)
    end,
    resolve = function(inst, actor, item)
        if actor:item_count(item, Item.StackKind.NORMAL) <= 0 then return end
        actor:item_take(item, 1, Item.StackKind.NORMAL)
        local f = { owner = actor.id, ns = item.namespace, id = item.identifier, evo = 0 }
        followers[#followers + 1] = f
        spawn(f, inst.x, inst.y - 8)
        sync_owner(f.owner)
        S.hatched = S.hatched + 1
        log.info("LostArtifacts: devotion Lemurian hatched with "..f.ns.."-"..f.id)
    end,
})
D.egg = egg

-- Host: an egg where a broken drone stood. Every machine: no broken drones.
local tick = 0
Callback.add(Callback.ON_STEP, function()
    if not LA.is_on(art) then return end
    tick = tick + 1
    if tick < D.DRONE_PERIOD then return end
    tick = 0
    for _, drone in ipairs(Instance.find_all(gm.constants.pInteractableDrone)) do
        local x, y = drone.x, drone.y
        drone:destroy()
        if Net.host then
            egg.object:create(x, y)
            S.eggs = S.eggs + 1
        end
    end
end)

-- ========== Followers ==========

local leash_tick = 0
Callback.add(Callback.ON_STEP, function()
    if not Net.host or #followers == 0 then return end
    leash_tick = leash_tick + 1
    if leash_tick < D.LEASH_PERIOD then return end
    leash_tick = 0
    for _, f in ipairs(followers) do
        if f.inst and Instance.exists(f.inst) and Instance.exists(f.owner) then
            local a, p = Instance.wrap(f.inst), Instance.wrap(f.owner)
            local dx, dy = a.x - p.x, a.y - p.y
            if dx * dx + dy * dy > D.LEASH * D.LEASH then
                a.x, a.y = p.x, p.y - D.LIFT
                a.pVspeed = 0
            end
        end
    end
end)

Callback.add(Callback.ON_STAGE_START, function()
    tick = 0
    by_inst = {}
    for _, f in ipairs(followers) do f.inst = nil end
    if not Net.host or #followers == 0 then return end
    LA.after(D.RESPAWN_DELAY, function()
        for i = #followers, 1, -1 do
            local f = followers[i]
            if Instance.exists(f.owner) then
                local p = Instance.wrap(f.owner)
                spawn(f, p.x + (i % 5) * 12, p.y - D.LIFT)
            else
                table.remove(followers, i)      -- the player left the game
            end
        end
    end)
end)

local function pick(list) return list[math.random(1, #list)] end

D.evolve_all = function()
    if not Net.host or #followers == 0 then return end
    for _, f in ipairs(followers) do
        f.evo = f.evo + 1
        -- One elite for life: elite_set over an elite only swaps the look and the
        -- old passives would stay.
        if f.evo == 2 then f.elite = pick(D.ELITES_T1) end
        if f.inst and Instance.exists(f.inst) then
            local a = Instance.wrap(f.inst)
            local x, y = a.x, a.y
            -- Cavalry from the third evolution on: a new body; otherwise in place.
            if f.evo == 3 then
                despawn(f)
                spawn(f, x, y)
            elseif f.evo == 2 and f.elite then
                a:elite_set(a.value, f.elite)
            end
            if f.inst and Instance.exists(f.inst) then
                Instance.wrap(f.inst):actor_queue_dirty(f.inst)
            end
        end
    end
    local owners = {}
    for _, f in ipairs(followers) do owners[f.owner] = true end
    for owner in pairs(owners) do sync_owner(owner) end
    S.evolutions = S.evolutions + 1
    log.info("LostArtifacts: devotion evolution "..S.evolutions.." for "..#followers.." Lemurians")
end

LA.Events.on_teleporter_done(function()
    if LA.is_on(art) then D.evolve_all() end
end)

Callback.add(Callback.ON_DEATH, function(actor, out_of_bounds)
    local f = by_inst[actor.id]
    if not f then return end
    by_inst[actor.id] = nil
    if not Net.host then return end
    for i, g in ipairs(followers) do
        if g == f then table.remove(followers, i) break end
    end
    f.inst = nil
    local ok, err = pcall(function()
        local item = Item.find(f.id, f.ns)
        if item then item:create(actor.x, actor.y - 16) end
    end)
    if not ok then log.warning("LostArtifacts: devotion drop failed -> "..tostring(err)) end
    sync_owner(f.owner)
    S.lemurians_lost = S.lemurians_lost + 1
    log.info(string.format("LostArtifacts: devotion Lemurian (%s-%s, evolution %d) died after %.1f s%s, max health %s, armour %s",
        f.ns, f.id, f.evo, (timer_frame() - (f.born or 0)) / 60,
        Util.bool(out_of_bounds) and " out of bounds" or "",
        tostring(actor.maxhp), tostring(actor.armor)))
end)

Callback.add(Callback.ON_GAME_END, function()
    followers, by_inst = {}, {}
end)

-- Every machine: the ally health bar over each Lemurian on the survivors' side.
local bodies = nil
Callback.add(Callback.ON_DRAW, function()
    if not LA.is_on(art) then return end
    if not bodies then
        bodies = {}
        for _, name in ipairs(D.BODIES) do bodies[#bodies + 1] = gm.constants[name] end
    end
    for _, obj in ipairs(bodies) do
        for _, a in ipairs(Instance.find_all(obj)) do
            if tonumber(a.team) == 1 and not Util.bool(a.dead) then
                pcall(function()
                    a.hud_health_color = D.ALLY_COLOUR
                    gm.call("draw_hp_bar_ally", a.value, a.value)
                end)
            end
        end
    end
end)

D.state = function()
    local alive = 0
    for _, f in ipairs(followers) do
        if f.inst and Instance.exists(f.inst) then alive = alive + 1 end
    end
    return string.format("devotion: on=%s eggs=%d hatched=%d followers=%d alive=%d evolutions=%d lost=%d",
        tostring(LA.is_on(art)), S.eggs, S.hatched, #followers, alive, S.evolutions, S.lemurians_lost)
end
