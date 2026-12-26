-- core/net.lua
-- Every packet of the mod. Registered at load, never lazily: packet numbers
-- are matched by name when a client joins.

local LA = Lostartifacts
local S  = LA.State

local N = { sent = 0, received = 0 }
LA.Net = N

local MAX = 60      -- entries; the pattern adds one per stage, so a long run fits

local packet = Packet.new("evolution")

packet:set_serializers(
    function(buffer, list)
        local n = math.min(#list, MAX)
        buffer:write_byte(n)
        for i = 1, n do
            local e = list[i]
            buffer:write_string(e.ns)
            buffer:write_string(e.id)
            buffer:write_byte(math.max(0, math.min(255, e.count)))
        end
    end,

    function(buffer, sender)
        -- The whole buffer first, the role check after: the reads stay aligned.
        local n = math.floor(tonumber(buffer:read_byte()) or 0)
        local list = {}
        for i = 1, n do
            list[i] = {
                ns    = tostring(buffer:read_string() or ""),
                id    = tostring(buffer:read_string() or ""),
                count = math.floor(tonumber(buffer:read_byte()) or 0),
            }
        end

        if Net.host then return end
        S.evo_list = list
        N.received = N.received + 1
    end
)

-- Host only. send_to_all from a client would bounce through the host.
N.send_evolution = function()
    if not (Net.online and Net.host) then return end
    local ok, err = pcall(function() packet:send_to_all(S.evo_list) end)
    if ok then
        N.sent = N.sent + 1
    else
        log.warning("LostArtifacts: evolution packet not sent -> "..tostring(err))
    end
end

-- By the game's network reference, never by id: ids are per machine.
local soul = Packet.new("soul")

soul:set_serializers(
    function(buffer, inst)
        buffer:write_instance(inst)
    end,

    function(buffer, sender)
        local inst = buffer:read_instance()
        if Net.host then return end
        N.received = N.received + 1
        -- Loaded after this file; a packet cannot arrive before the run starts.
        if LA.Soul then LA.Soul.mark(inst) end
    end
)

N.send_soul = function(inst)
    if not (Net.online and Net.host) then return end
    local ok, err = pcall(function() soul:send_to_all(inst) end)
    if ok then
        N.sent = N.sent + 1
    else
        log.warning("LostArtifacts: soul packet not sent -> "..tostring(err))
    end
end

-- Swarms' boss twins skip their Destroy code on every machine, so every
-- machine has to know which they are.
local twin = Packet.new("twin")

twin:set_serializers(
    function(buffer, inst)
        buffer:write_instance(inst)
    end,

    function(buffer, sender)
        local inst = buffer:read_instance()
        if Net.host then return end
        N.received = N.received + 1
        if LA.Swarms then LA.Swarms.mark_twin(inst) end
    end
)

N.send_twin = function(inst)
    if not (Net.online and Net.host) then return end
    local ok, err = pcall(function() twin:send_to_all(inst) end)
    if ok then
        N.sent = N.sent + 1
    else
        log.warning("LostArtifacts: twin packet not sent -> "..tostring(err))
    end
end

-- Metamorphosis: the host picks the survivor, the client answers with its own
-- saved loadout for it. Survivors go by namespace and identifier.
local morph = Packet.new("morph")

morph:set_serializers(
    function(buffer, ns, id)
        buffer:write_string(ns)
        buffer:write_string(id)
    end,

    function(buffer, sender)
        local ns = tostring(buffer:read_string() or "")
        local id = tostring(buffer:read_string() or "")
        if Net.host then return end
        N.received = N.received + 1
        if LA.Metamorphosis then LA.Metamorphosis.answer(ns, id) end
    end
)

local morph_loadout = Packet.new("morphLoadout")

morph_loadout:set_serializers(
    function(buffer, ns, id, loadout)
        buffer:write_string(ns)
        buffer:write_string(id)
        gm.write_playerloadoutselection(buffer.value, loadout)
    end,

    function(buffer, sender)
        local ns = tostring(buffer:read_string() or "")
        local id = tostring(buffer:read_string() or "")
        local loadout = gm.read_playerloadoutselection(buffer.value)
        if not Net.host then return end
        N.received = N.received + 1
        if LA.Metamorphosis then LA.Metamorphosis.apply_loadout(sender, ns, id, loadout) end
    end
)

N.send_morph = function(player, ns, id)
    if not (Net.online and Net.host) then return end
    local ok, err = pcall(function() morph:send_direct(player, ns, id) end)
    if ok then N.sent = N.sent + 1
    else log.warning("LostArtifacts: morph packet not sent -> "..tostring(err)) end
end

N.send_morph_loadout = function(ns, id, loadout)
    if not (Net.online and Net.client) then return end
    local ok, err = pcall(function() morph_loadout:send_to_host(ns, id, loadout) end)
    if ok then N.sent = N.sent + 1
    else log.warning("LostArtifacts: morph loadout not sent -> "..tostring(err)) end
end

local doppel = Packet.new("doppel")

doppel:set_serializers(
    function(buffer, d, p, drops)
        buffer:write_instance(d)
        buffer:write_instance(p)
        buffer:write_bool(drops == true)
    end,

    function(buffer, sender)
        local d = buffer:read_instance()
        local p = buffer:read_instance()
        local drops = buffer:read_bool()
        if Net.host then return end
        N.received = N.received + 1
        if LA.Vengeance then LA.Vengeance.dress(d, p, drops) end
    end
)

N.send_doppel = function(d, p, drops)
    if not (Net.online and Net.host) then return end
    local ok, err = pcall(function() doppel:send_to_all(d, p, drops) end)
    if ok then N.sent = N.sent + 1
    else log.warning("LostArtifacts: doppel packet not sent -> "..tostring(err)) end
end

-- Choice crates: the picked item itself goes client -> host, then the host's "done".
local choice = Packet.new("choice")

choice:set_serializers(
    function(buffer, inst, item)
        buffer:write_instance(inst)
        buffer:write_string(item.namespace)
        buffer:write_string(item.identifier)
    end,

    function(buffer, sender)
        local inst = buffer:read_instance()
        local ns = tostring(buffer:read_string() or "")
        local id = tostring(buffer:read_string() or "")
        if not Net.host then return end
        N.received = N.received + 1
        local item = Item.find(id, ns)
        if item and LA.Choice then LA.Choice.resolve(inst, sender, item) end
    end
)

local choice_done = Packet.new("choiceDone")

choice_done:set_serializers(
    function(buffer, inst)
        buffer:write_instance(inst)
    end,

    function(buffer, sender)
        local inst = buffer:read_instance()
        if Net.host then return end
        N.received = N.received + 1
        if LA.Choice then LA.Choice.close(inst) end
    end
)

-- Unlock cube: artifact, room and spot. The room guards against a late packet
-- landing in the next stage.
local cube = Packet.new("cube")

cube:set_serializers(
    function(buffer, name, room, index)
        buffer:write_string(name)
        buffer:write_string(room)
        buffer:write_byte(index)
    end,

    function(buffer, sender)
        local name = tostring(buffer:read_string() or "")
        local room = tostring(buffer:read_string() or "")
        local index = math.floor(tonumber(buffer:read_byte()) or 0)
        if Net.host then return end
        N.received = N.received + 1
        if LA.Unlock then LA.Unlock.receive(name, room, index) end
    end
)

N.send_cube = function(name, room, index)
    if not (Net.online and Net.host) then return end
    local ok, err = pcall(function() cube:send_to_all(name, room, index) end)
    if ok then N.sent = N.sent + 1
    else log.warning("LostArtifacts: cube packet not sent -> "..tostring(err)) end
end

N.send_choice = function(inst, item)
    if not (Net.online and Net.client) then return end
    local ok, err = pcall(function() choice:send_to_host(inst, item) end)
    if ok then N.sent = N.sent + 1
    else log.warning("LostArtifacts: choice packet not sent -> "..tostring(err)) end
end

N.send_choice_done = function(inst)
    if not (Net.online and Net.host) then return end
    local ok, err = pcall(function() choice_done:send_to_all(inst) end)
    if ok then N.sent = N.sent + 1
    else log.warning("LostArtifacts: choice-done packet not sent -> "..tostring(err)) end
end
