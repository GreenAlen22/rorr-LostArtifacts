-- core/choice.lua
-- A "pick one item" interactable on the Command crate, for Devotion's egg and
-- Delusion's closed chest. Options are built on the picker's machine.

local LA = Lostartifacts
local S  = LA.State

local CH = { kinds = {} }
LA.Choice = CH

CH.WAIT = 100           -- active while the host decides: no vanilla case for it

-- Every machine. Makes the crate stand still with its current sprite.
CH.settle = function(inst)
    inst.spawned = true
    inst.mask_index = -1
    inst.image_speed = 0
    inst.image_index = 0
    local spr = inst.sprite_index
    local xo = tonumber(gm.sprite_get_xoffset(spr)) or 0
    local yo = tonumber(gm.sprite_get_yoffset(spr)) or 0
    local w = tonumber(gm.sprite_get_width(spr)) or 32
    local h = tonumber(gm.sprite_get_height(spr)) or 32
    inst.cam_rect_x1 = inst.x - xo
    inst.cam_rect_x2 = inst.x - xo + w
    inst.cam_rect_y1 = inst.y - yo
    inst.cam_rect_y2 = inst.y - yo + h + 24
end

local function kind_of(inst)
    local ok, idx = pcall(function() return inst:get_object_index() end)
    return ok and CH.kinds[idx] or nil
end
CH.kind_of = kind_of

local function is_local(actor)
    return Instance.exists(actor) and Util.bool(Instance.wrap(actor).is_local)
end

-- Host: the item is final. Resolve, then fade the crate out everywhere.
CH.resolve = function(inst, actor, item)
    if not Net.host or not Instance.exists(inst) then return end
    inst = Instance.wrap(inst)
    local kind = kind_of(inst)
    local data = Instance.get_data(inst, "choice")
    if not kind or data.resolved then return end
    data.resolved = true
    local ok, err = pcall(kind.resolve, inst, Instance.wrap(actor), item)
    if not ok then log.warning("LostArtifacts: "..kind.name.." choice failed -> "..tostring(err)) end
    inst.active = 2
    LA.Net.send_choice_done(inst)
    S.choices = S.choices + 1
end

-- Client: marked resolved, so a late "picked" cannot reopen it.
CH.close = function(inst)
    if not Instance.exists(inst) then return end
    inst = Instance.wrap(inst)
    Instance.get_data(inst, "choice").resolved = true
    inst.active = 2
end

local function step(inst, kind)
    local data = Instance.get_data(inst, "choice")
    inst.image_speed = 0
    local active = tonumber(inst.active) or 0

    if active == 0 then
        data.options = nil
        return
    end

    if active == 1 then
        if data.options then return end
        local actor = inst.activator
        if not is_local(actor) then return end
        local options = kind.options(inst, Instance.wrap(actor))
        data.options = options
        local arr = Array.new()
        for _, item in ipairs(options) do arr:push(item.object_id) end
        inst.contents = arr
        return
    end

    if active == 3 then
        pcall(function()
            local owner = inst.owner
            if Instance.exists(owner) then
                owner = Instance.wrap(owner)
                if tonumber(owner.activity) == 95 then owner:actor_activity_set(owner.value, 0, 0) end
            end
        end)
        if data.resolved then inst.active = 2 return end
        inst.active = CH.WAIT
        local actor = inst.activator
        if not is_local(actor) then return end      -- the picker's machine sends it
        local item = data.options and data.options[(tonumber(inst.selection) or 0) + 1]
        if not item then return end
        if Net.host then
            CH.resolve(inst, actor, item)
        else
            LA.Net.send_choice(inst, item)
        end
    end
end

-- def: name, sprite, key, ping (optional: without it the crate cannot be
-- pinged), options, allowed, resolve (host), setup (every machine, optional).
CH.new = function(identifier, def)
    local obj = Object.new(identifier, Object.Parent.INTERACTABLE_CRATE)
    obj:set_sprite(def.sprite)
    obj:set_depth(90)       -- vanilla interactable depth
    def.object = obj
    CH.kinds[obj.value] = def

    Callback.add(obj.on_create, function(inst)
        inst.sprite_death = def.sprite
        if def.ping then inst.sprite_ping = def.ping end
        inst.translation_key = def.key
        inst.text = gm.translate(def.key..".text")
        CH.settle(inst)
        if def.setup then def.setup(inst) end
    end)
    Callback.add(obj.on_step, function(inst) step(inst, def) end)
    return def
end

Hook.add_post(gm.constants.interactable_check_cost, function(self, other, result, args)
    if self == nil then return end
    local kind = kind_of(self)
    if not kind or not kind.allowed then return end
    local actor = args[3] and args[3].value
    if not Instance.exists(actor) then return end
    if not kind.allowed(self, Instance.wrap(actor)) then result.value = false end
end)

-- One stack of something real: common, uncommon, rare or boss, minus what
-- the game strips from an inventory copied onto a turret.
CH.TIERS = { [0] = true, [1] = true, [2] = true, [4] = true }
CH.player_items = function(actor)
    local out = {}
    local order = actor.inventory_item_order
    for i = 0, #order - 1 do
        local item = Item.wrap(order:get(i))
        local okt, tier = pcall(function() return tonumber(item.tier) end)
        if okt and CH.TIERS[tier] and not Util.bool(item.is_hidden)
        and (tonumber(item.loot_tags) or 0) & Item.LootTag.ITEM_BLACKLIST_ENGI_TURRETS == 0
        and actor:item_count(item, Item.StackKind.NORMAL) > 0 then
            out[#out + 1] = item
        end
    end
    return out
end
