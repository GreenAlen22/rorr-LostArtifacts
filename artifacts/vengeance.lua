-- artifacts/vengeance.lua
-- Every 10 minutes each player's Umbra invades: oMercDoppleganger set up as
-- the player's survivor, with the player's items, -96% damage and +900% health.

local LA  = Lostartifacts
local S   = LA.State
local art = LA.Artifacts.vengeance

local V = {}
LA.Vengeance = V

V.PERIOD_MIN  = 10
V.DAMAGE_MULT = 0.04                        -- -96%
V.HP_MULT     = 10                          -- +900%
V.TINT        = { r = 60, g = 10, b = 90, alpha = 0.22 }
V.OUTLINE     = 15000102                    -- vanilla Umbra outline
V.RANGES      = { z = 250, x = 250, c = 120, v = 350 }   -- px, how close the Umbra uses each skill
V.DROP_WEIGHT = { [0] = 36.04, [1] = 9.01, [2] = 0.45, [4] = 4.5 }   -- by Item tier
V.KEY         = "lostartifacts.umbraOf."    -- .<ns>.<id>.name / .text

local umbras = {}       -- every machine: id -> { drops = bool }
V.is_doppel = function(id) return umbras[id] ~= nil end

local SPRITES = {
    "sprite_idle", "sprite_walk", "sprite_walk_half", "sprite_walk_last", "sprite_jump",
    "sprite_jump_peak", "sprite_fall", "sprite_death", "sprite_climb", "sprite_climb_hurt",
    "sprite_palette",
}
local STATS = {
    "maxhp_base", "maxhp_level", "damage_base", "damage_level", "hp_regen_base",
    "hp_regen_level", "armor_base", "armor_level", "attack_speed_base",
    "attack_speed_level", "critical_chance_base", "critical_chance_level",
    "pHmax_base", "level",
}

local function base_object()
    local ok, obj = pcall(function() return gm.constants.oMercDoppleganger end)
    return ok and obj or nil
end

local function copy_fields(d, p, fields)
    for _, field in ipairs(fields) do
        pcall(function()
            local v = p[field]
            if v ~= nil then d[field] = v end   -- nil would unset the field
        end)
    end
end

-- ========== The name ==========

-- "lostartifacts.umbraOf.<ns>.<id>.name" -> "Umbra of <survivor>".
local h_translate = Hook.add_post(gm.constants.translate, function(self, other, result, args)
    local key = args[1] and args[1].value
    if type(key) ~= "string" or key:sub(1, #V.KEY) ~= V.KEY then return end
    local rest = key:sub(#V.KEY + 1)
    local ns, id, field = rest:match("^([^%.]+)%.([^%.]+)%.(%a+)$")
    if field == "text" then
        result.value = gm.translate("lostartifacts.vengeance.text")
    elseif field == "name" then
        local ok, name = pcall(function()
            return gm.translate(Survivor.find(id, ns).token_name)
        end)
        local pattern = gm.translate("lostartifacts.vengeance.name")
        local text = tostring(ok and name or id)
        -- A function as the replacement: a "%" in a survivor's name stays a "%".
        result.value = (pattern:gsub("%%s", function() return text end))
    end
end)

-- ========== Stats ==========

LA.bind(art, { h_translate })

RecalculateStats.add(function(actor, api)
    if not umbras[actor.id] then return end
    api.damage_mult(V.DAMAGE_MULT)
    api.maxhp_mult(V.HP_MULT)
end)

-- ========== Look, on every machine ==========

local function umbra_look(d, p)
    copy_fields(d, p, SPRITES)
    d.sprite_index = d.sprite_idle

    local spr = d.sprite_idle
    local h = tonumber(gm.sprite_get_height(spr)) or 32
    local yo = tonumber(gm.sprite_get_yoffset(spr)) or 16
    d.umbra_shader_outline_col = V.OUTLINE
    d.umbra_shader_stars_index = 0
    d.umbra_eye_sprite = gm.constants.sUmbraEyeA
    d.umbra_eye_x = 0
    d.umbra_eye_y = math.floor(-yo + h * 0.3)

    d:actor_drawscript_remove(d.value, Wrap.unwrap(Global.DrawScript_actor_default))
    d:actor_drawscript_attach(d.value, Wrap.unwrap(Global.DrawScript_actor_umbra_body))
end

local function copy_skills(d, p)
    for slot = 0, 3 do
        local skill = p:actor_get_skill_active(slot)
        local id = skill and skill.skill_id
        if id ~= nil then d:actor_skill_set(d.value, slot, id) end
    end
end

-- Every machine; on the clients from the packet.
V.dress = function(d, p, drops)
    if not (Instance.exists(d) and Instance.exists(p)) then return end
    d, p = Instance.wrap(d), Instance.wrap(p)
    umbras[d.id] = umbras[d.id] or { drops = drops == true }
    local ok, err = pcall(function()
        -- A client sets up the survivor here so its stats and skill fields match.
        if not Net.host then
            local class = math.floor(tonumber(p.class) or 0)
            d.class = class
            d:init_class(class, false)
            copy_fields(d, p, STATS)
        end
        d.is_local = false
        d.bunker = false
        d.empower = 0
        copy_skills(d, p)
        umbra_look(d, p)
        d:actor_queue_dirty(d.value)
    end)
    if not ok then log.warning("LostArtifacts: vengeance look not applied -> "..tostring(err)) end
end

-- ========== Host ==========

local function copy_items(d, p)
    local order = Wrap.unwrap(p.inventory_item_order)
    local stack = Wrap.unwrap(p.inventory_item_stack)
    local n = 0
    for i = 0, gm.array_length(order) - 1 do
        local item_id = gm.array_get(order, i)
        local count = tonumber(gm.array_get(stack, item_id)) or 0
        local item = Item.wrap(item_id)
        if count > 0 and not LA.CRASH_ITEMS[item.identifier] then
            d:item_give(item, count, Item.StackKind.NORMAL)
            n = n + count
        end
    end
    return n
end

-- The teleporter if the stage has one (RoR2), else the player.
local function spawn_point(p)
    for _, name in ipairs({ "oTeleporter", "oTeleporterEpic" }) do
        local ok, tp = pcall(function() return Instance.find(gm.constants[name]) end)
        if ok and Instance.exists(tp) then return tp.x, tp.y - 16 end
    end
    return p.x, p.y
end

local function make(p, x, y, with_items)
    local d = Instance.create(x, y, base_object())
    if not Instance.exists(d) then return nil end
    -- Before any boss party is registered: Swarms reads this there.
    umbras[d.id] = { drops = with_items }

    local ok, err = pcall(function()
        local class = math.floor(tonumber(p.class) or 0)
        local survivor = Survivor.wrap(class)
        d.class = class
        d:init_class(class, false)
        copy_fields(d, p, STATS)
        for slot, range in pairs(V.RANGES) do d[slot.."_range"] = range end
        if with_items then S.doppel_items = S.doppel_items + copy_items(d, p) end
        d.translation_key = V.KEY..survivor.namespace.."."..survivor.identifier
    end)
    if not ok then
        log.warning("LostArtifacts: vengeance Umbra not made -> "..tostring(err))
        umbras[d.id] = nil
        d:destroy()
        return nil
    end

    V.dress(d, p, with_items)

    local okp, errp = pcall(function()
        local party = d:actor_create_enemy_party_from_ids(Array.new({ d }))
        -- The subtitle shows only if its key exists, and the per-survivor key does
        -- not, so it is set by hand.
        party.text2_key = "lostartifacts.vengeance.text"
        party.text2 = gm.translate("lostartifacts.vengeance.text")
        local director = GM._mod_game_getDirector()
        gm.call("register_boss_party@gml_Object_oDirectorControl_Create_0",
            director.value, director.value, Wrap.unwrap(party))
    end)
    if not okp then log.warning("LostArtifacts: vengeance boss bar failed -> "..tostring(errp)) end

    LA.Net.send_doppel(d, p, with_items)
    S.doppels = S.doppels + 1
    log.info(string.format("LostArtifacts: vengeance Umbra %d made at %d,%d (%s)",
        d.id, math.floor(d.x), math.floor(d.y), with_items and "carries the items" or "twin"))
    return d
end

-- Host. The Umbra(s) of player p.
V.invade = function(p)
    if not Net.host or not base_object() or not Instance.exists(p) then return 0 end
    p = Instance.wrap(p)
    local x, y = spawn_point(p)
    local n = make(p, x, y, true) and 1 or 0
    if LA.is_on(LA.Artifacts.swarms) and make(p, x, y, false) then n = n + 1 end
    return n
end

V.invade_all = function()
    if not Net.host then return 0 end
    local n = 0
    for _, p in ipairs(Instance.find_all(gm.constants.oP)) do
        if not Util.bool(p.dead) then n = n + V.invade(p) end
    end
    return n
end

-- One item of the Umbra's inventory, each eligible item weighted by its tier.
local function roll_drop(d)
    local order = Wrap.unwrap(d.inventory_item_order)
    local stack = Wrap.unwrap(d.inventory_item_stack)
    local pool, total = {}, 0
    for i = 0, gm.array_length(order) - 1 do
        local item_id = gm.array_get(order, i)
        if (tonumber(gm.array_get(stack, item_id)) or 0) > 0 then
            local item = Item.wrap(item_id)
            local w = V.DROP_WEIGHT[tonumber(item.tier) or -1]
            if w and not Util.bool(item.is_hidden) then
                pool[#pool + 1] = { item = item, w = w }
                total = total + w
            end
        end
    end
    if total <= 0 then return nil end
    local r = math.random() * total
    for _, e in ipairs(pool) do
        r = r - e.w
        if r <= 0 then return e.item end
    end
    return pool[#pool].item
end

Callback.add(Callback.ON_DEATH, function(actor, out_of_bounds)
    local u = umbras[actor.id]
    if not u then return end
    umbras[actor.id] = nil
    if not Net.host then return end
    -- RoR2: an Umbra's death evolves Devotion's Lemurians.
    if LA.Devotion and LA.is_on(LA.Artifacts.devotion) then LA.Devotion.evolve_all() end
    if not u.drops then
        log.info("LostArtifacts: vengeance Umbra "..actor.id.." died (the twin: no drop)")
        return
    end
    local ok, err = pcall(function()
        local item = roll_drop(actor)
        if item then
            item:create(actor.x, actor.y - 16)
            S.doppel_drops = S.doppel_drops + 1
        end
        log.info("LostArtifacts: vengeance Umbra "..actor.id.." died, dropped "
            ..(item and (item.namespace.."-"..item.identifier) or "nothing (no eligible item)"))
    end)
    if not ok then log.warning("LostArtifacts: vengeance drop failed -> "..tostring(err)) end
end)

Callback.add(Callback.ON_MINUTE, function(minute, second)
    if not Net.host then return end
    if not LA.is_on(art) then return end
    minute = math.floor(tonumber(minute) or 0)
    if minute <= 0 or minute % V.PERIOD_MIN ~= 0 then return end
    local n = V.invade_all()
    log.info("LostArtifacts: vengeance at minute "..minute.." -> "..n.." Umbras")
end)

-- ========== The tint, on every machine ==========

-- Under the HUD. The HUD may draw into a surface, where the default blend
-- squares alpha and the tint vanishes: alpha is written straight.
local tint_col = Color.from_rgb(V.TINT.r, V.TINT.g, V.TINT.b)
local BM_ONE, BM_SRC_ALPHA, BM_INV_SRC_ALPHA = 2, 5, 6
local tint_logged = false

Callback.add(Callback.PRE_HUD_DRAW, function()
    local alive = false
    for id in pairs(umbras) do
        if Instance.exists(id) and not Util.bool(Instance.wrap(id).dead) then
            alive = true
            break
        end
    end
    if not alive then tint_logged = false return end
    local ok, err = pcall(function()
        gm.gpu_set_blendmode_ext_sepalpha(BM_SRC_ALPHA, BM_INV_SRC_ALPHA, BM_ONE, BM_INV_SRC_ALPHA)
        gm.draw_set_alpha(V.TINT.alpha)
        gm.draw_set_colour(tint_col)
        local x, y = Global.___view_l_x, Global.___view_l_y
        gm.draw_rectangle(x, y, x + Global.___view_l_w, y + Global.___view_l_h, false)
    end)
    pcall(function()
        gm.gpu_set_blendmode(0)
        gm.draw_set_alpha(1)
        gm.draw_set_colour(Color.WHITE)
    end)
    if not tint_logged then
        tint_logged = true
        log.info("LostArtifacts: vengeance tint "..(ok and string.format("drawn over %dx%d",
            tonumber(Global.___view_l_w) or -1, tonumber(Global.___view_l_h) or -1) or ("failed -> "..tostring(err))))
    end
end)

Callback.add(Callback.ON_STAGE_START, function()
    for id in pairs(umbras) do
        if not Instance.exists(id) then umbras[id] = nil end
    end
end)
Callback.add(Callback.ON_GAME_END, function() umbras = {} end)

V.state = function()
    local n = 0
    for _ in pairs(umbras) do n = n + 1 end
    return string.format("vengeance: on=%s Umbras made=%d alive here=%d items copied=%d drops=%d (every %d min)%s",
        tostring(LA.is_on(art)), S.doppels, n, S.doppel_items, S.doppel_drops, V.PERIOD_MIN,
        h_translate and "" or " NO TRANSLATE HOOK")
end
