-- artifacts/delusion.lua
-- After the teleporter event opened chests close again. Pick the item that was
-- inside for a copy, pick wrong and lose one.

local LA  = Lostartifacts
local S   = LA.State
local art = LA.Artifacts.delusion

local DL = {}
LA.Delusion = DL

DL.CHESTS = { "oChest1", "oChest2", "oChest5", "oChestDamage1", "oChestDamage2",
              "oChestHealing1", "oChestHealing2", "oChestUtility1", "oChestUtility2" }
DL.DROP_Y = 40      -- where the chest itself drops its item
DL.RANDOM_TIERS = { LootPool.COMMON, LootPool.UNCOMMON }

local pickups = {}      -- host: pickup id -> chest id
local memory = {}       -- host: chest id -> { ns, id }
local crate_chest = {}  -- every machine: crate id -> chest id

local function sacrifice_on()
    local ok, on = pcall(function() return Artifact.find("sacrifice", "ror").active end)
    return ok and Util.bool(on)
end

local function enabled()
    return LA.is_on(art) and not sacrifice_on()
end

-- ========== What each chest gave ==========

local function link(chest)
    if chest == nil or not Net.host or not enabled() or LA.Events.done then return end
    local x, y = chest.x, chest.y - 40
    for _, p in ipairs(Instance.find_all(gm.constants.pPickupItem)) do
        if not pickups[p.id] and math.abs(p.x - x) < 1 and math.abs(p.y - y) < 1 then
            pickups[p.id] = chest.id
        end
    end
end

local hooks = {}
for _, name in ipairs(DL.CHESTS) do
    hooks[#hooks + 1] = Hook.add_post("gml_Object_"..name.."_Alarm_0", function(self, other) link(self) end)
end

Callback.add(Callback.ON_PICKUP_COLLECTED, function(pickup, actor)
    if not Net.host then return end
    local chest = pickups[pickup.id]
    if not chest then return end
    pickups[pickup.id] = nil
    if LA.Events.done then return end      -- picked up after the event: not remembered
    local ok, item = pcall(function() return Item.wrap(pickup.item_id) end)
    if ok and item then memory[chest] = { ns = item.namespace, id = item.identifier } end
end)

LA.bind(art, hooks)

-- ========== The closed chest ==========

local function random_item()
    local pool = LootPool.wrap(DL.RANDOM_TIERS[math.random(1, #DL.RANDOM_TIERS)])
    return pool:roll(0, 0)
end

local function shuffle(t)
    for i = #t, 2, -1 do
        local j = math.random(1, i)
        t[i], t[j] = t[j], t[i]
    end
    return t
end

-- Every machine: look like the chest, closed, and hide the chest.
local function dress(crate)
    local chest = crate_chest[crate.id]
    if not chest or not Instance.exists(chest) then return end
    local c = Instance.wrap(chest)
    crate.sprite_index = c.sprite_index
    LA.Choice.settle(crate)
end

local remember = LA.Choice.new("delusionChest", {
    name   = "delusion",
    sprite = gm.constants.sChest1,
    key    = "lostartifacts.delusionChest",
    setup  = function(inst) dress(inst) end,
    options = function(inst, actor)
        -- Options are made on the picking player's machine; the right one comes
        -- from the host with the crate.
        local right = Instance.get_data(inst, "delusion").right
        local options = {}
        if right then options[1] = right end
        local own = shuffle(LA.Choice.player_items(actor))
        for _, item in ipairs(own) do
            if #options >= 3 then break end
            if right == nil or item.value ~= right.value then options[#options + 1] = item end
        end
        while #options < 3 do
            local item = random_item()
            if item then options[#options + 1] = item else break end
        end
        return shuffle(options)
    end,
    resolve = function(inst, actor, item)
        local chest = crate_chest[inst.id]
        local mem = memory[chest]
        -- One pick per chest: it stays open after it (RoR2).
        if chest then memory[chest] = nil end
        if mem and item.namespace == mem.ns and item.identifier == mem.id then
            item:create(inst.x, inst.y - DL.DROP_Y)
            S.remembered = S.remembered + 1
        else
            if actor:item_count(item, Item.StackKind.NORMAL) > 0 then
                actor:item_take(item, 1, Item.StackKind.NORMAL)
            end
            S.forgotten = S.forgotten + 1
        end
    end,
})
DL.crate = remember

Object.add_serializers(remember.object,
    function(inst, buffer)
        local chest = crate_chest[inst.id]
        local mem = chest and memory[chest]
        buffer:write_instance(chest or -4)
        buffer:write_string(mem and mem.ns or "")
        buffer:write_string(mem and mem.id or "")
    end,
    function(inst, buffer)
        local chest = buffer:read_instance()
        local ns = buffer:read_string()
        local id = buffer:read_string()
        if Instance.exists(chest) then crate_chest[inst.id] = chest.id end
        if ns ~= "" then Instance.get_data(inst, "delusion").right = Item.find(id, ns) end
        dress(inst)
    end
)

-- Host. A closed chest over this chest; returns the crate or nil.
DL.close = function(chest)
    local mem = memory[chest]
    if not mem or not Instance.exists(chest) then return nil end
    for _, c in pairs(crate_chest) do
        if c == chest then return nil end       -- closed already
    end
    local c = Instance.wrap(chest)
    local crate = remember.object:create(c.x, c.y)
    if not Instance.exists(crate) then return nil end
    crate_chest[crate.id] = chest
    Instance.get_data(crate, "delusion").right = Item.find(mem.id, mem.ns)
    dress(crate)
    pcall(function() crate:instance_resync() end)
    S.closed_chests = S.closed_chests + 1
    return crate
end

-- Host, when the teleporter event ends: a closed chest over every chest
-- whose item was taken during the stage.
LA.Events.on_teleporter_done(function()
    if not enabled() then return end
    local n = 0
    for chest in pairs(memory) do
        if DL.close(chest) then n = n + 1 end
    end
    log.info("LostArtifacts: delusion closed "..n.." chests")
end)

-- Every machine: a chest under its crate stays hidden; back once the crate goes.
Callback.add(Callback.ON_STEP, function()
    for crate, chest in pairs(crate_chest) do
        if Instance.exists(crate) then
            if Instance.exists(chest) then Instance.wrap(chest).image_alpha = 0 end
        else
            if Instance.exists(chest) then Instance.wrap(chest).image_alpha = 1 end
            crate_chest[crate] = nil
        end
    end
end)

Callback.add(Callback.ON_STAGE_START, function()
    pickups, memory, crate_chest = {}, {}, {}
end)

DL.state = function()
    local n = 0
    for _ in pairs(memory) do n = n + 1 end
    return string.format("delusion: on=%s%s chests remembered=%d closed=%d right=%d wrong=%d",
        tostring(LA.is_on(art)), sacrifice_on() and " (off: Sacrifice)" or "",
        n, S.closed_chests, S.remembered, S.forgotten)
end
