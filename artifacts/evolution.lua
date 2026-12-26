-- artifacts/evolution.lua
-- Monsters share one inventory that gains an item every stage, in the tier
-- pattern below. Rolls and item_give are host only.

local LA  = Lostartifacts
local S   = LA.State
local cfg = LA.Config
local art = LA.Artifacts.evolution

local E = {}
LA.Evolution = E

E.PATTERN = { "common", "common", "uncommon", "uncommon", "rare" }
E.STAND_DELAY = 180     -- frames, as the packet resend below
E.REROLLS = 12

local POOL = {
    common   = LootPool.COMMON,
    uncommon = LootPool.UNCOMMON,
    rare     = LootPool.RARE,
}

local DISALLOWED = Item.LootTag.ITEM_BLACKLIST_ENGI_TURRETS

-- Items that make monsters unfair rather than harder: evade, block, contact
-- damage, stuns and creature spawns. Crash items are in LA.CRASH_ITEMS.
local BANNED = {
    hermitsScarf = true, bustlingFungus = true, taser = true, spikestrip = true,
    fireShield = true, barbedWire = true, theToxin = true,
    concussionGrenade = true, deadMansFoot = true, panicMines = true,
    orbiter = true, prophetsCape = true,
    repulsionArmor = true, teslaCoil = true, firemansBoots = true,
    telescopicSight = true, permafrost = true, thallium = true,
    prisonShackles = true, boxingGloves = true, shatteringJustice = true,
    filialImprinting = true, timeKeepersSecret = true, timeKeepersSecretUsed = true,
    oldBox = true,
}

-- Checked at the first roll, not at load, while the API is still starting.
local checked = false
local function check_names()
    if checked then return end
    checked = true
    local missing = {}
    local all = {}
    for id in pairs(BANNED) do all[id] = true end
    for id in pairs(LA.CRASH_ITEMS) do all[id] = true end
    for id in pairs(all) do
        local ok, item = pcall(Item.find, id, "ror")
        if not ok or not item then missing[#missing + 1] = id end
    end
    if #missing > 0 then
        table.sort(missing)
        log.warning("LostArtifacts: evolution bans that match no item: "..table.concat(missing, ", "))
    end
end

local function roll_one(tier)
    local pool = LootPool.wrap(POOL[tier])
    for _ = 1, E.REROLLS do
        local item = pool:roll(0, DISALLOWED)
        local id = item and item.identifier
        if id and not BANNED[id] and not LA.CRASH_ITEMS[id] then return item end
    end
    return nil
end

local function find_item(ns, id)
    local ok, item = pcall(function() return Item.find(id, ns) end)
    if ok then return item end
    return nil
end

-- Monsters only: the team check skips anything put on the survivors' side.
local function is_monster(actor)
    local ok, team = pcall(function() return actor.team end)
    return ok and team == 2
end

local function give(actor, ns, id, count)
    local item = find_item(ns, id)
    if not item then return end
    local ok, err = pcall(function() actor:item_give(item, count, Item.StackKind.NORMAL) end)
    if ok then
        S.evo_given = S.evo_given + 1
    else
        log.warning("LostArtifacts: evolution item_give failed -> "..tostring(err))
    end
end

-- Host only. Everything in the history this monster has not had yet.
local function sync(actor)
    local data = Instance.get_data(actor, "evolution")
    local from = data.step or 0
    local to = #S.evo_history
    if from >= to then return end
    -- Set before giving: a half-stocked monster beats a doubled one.
    data.step = to
    for i = from + 1, to do
        local e = S.evo_history[i]
        give(actor, e.ns, e.id, e.count)
    end
end

local function add_to_list(ns, id, count)
    for _, e in ipairs(S.evo_list) do
        if e.ns == ns and e.id == id then
            e.count = e.count + count
            return
        end
    end
    S.evo_list[#S.evo_list + 1] = { ns = ns, id = id, count = count }
end

-- One step of the pattern. Returns the identifier granted, or nil.
-- `delay`: frames before monsters already standing get the item.
E.grant = function(delay)
    if not Net.host then return nil end
    check_names()
    S.evo_step = S.evo_step + 1
    local tier = E.PATTERN[((S.evo_step - 1) % #E.PATTERN) + 1]
    local item = roll_one(tier)
    if not item then
        log.warning("LostArtifacts: evolution could not roll a "..tier.." item")
        return nil
    end
    local ns, id, count = item.namespace, item.identifier, cfg.evolution_stacks
    S.evo_history[#S.evo_history + 1] = { ns = ns, id = id, count = count }
    add_to_list(ns, id, count)

    -- Monsters already standing get it later: at stage start a client may still
    -- be loading and miss item_give's packets.
    LA.after(delay or 1, function()
        if not LA.is_on(art) then return end
        local before, n = S.evo_given, 0
        for _, actor in ipairs(Instance.find_all(gm.constants.pActor)) do
            if is_monster(actor) then
                sync(actor)
                n = n + 1
            end
        end
        log.info(string.format("LostArtifacts: evolution step %d reached %d monsters standing (%d item_give calls)",
            S.evo_step, n, S.evo_given - before))
    end)

    log.info(string.format("LostArtifacts: evolution step %d (%s) -> %s-%s x%d; %d kinds in the list",
        S.evo_step, tier, ns, id, count, #S.evo_list))

    LA.Net.send_evolution()
    return id
end

Callback.add(Callback.ON_STAGE_START, function()
    if not LA.is_on(art) then return end
    if not Net.host then return end
    E.grant(E.STAND_DELAY)
    -- The list is whole every time, so resending it for late clients is harmless.
    LA.after(180, function()
        if LA.is_on(art) then LA.Net.send_evolution() end
    end)
end)

Callback.add(Callback.ON_ENEMY_INIT, function(actor)
    if not LA.is_on(art) then return end
    if not Net.host then return end
    if not is_monster(actor) then return end
    -- A Devotion Lemurian is made as a monster before it joins the survivors.
    if LA.Devotion and LA.Devotion.spawning then return end
    sync(actor)
end)

-- Turning the artifact off mid-run stops new grants; items already given stay.

E.state = function()
    local names = {}
    for _, e in ipairs(S.evo_list) do names[#names + 1] = e.id.."x"..e.count end
    return string.format("evolution: on=%s step=%d rolled=%d given=%d list=[%s]",
        tostring(LA.is_on(art)), S.evo_step, #S.evo_history, S.evo_given, table.concat(names, ", "))
end
