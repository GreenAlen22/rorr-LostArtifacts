-- core/unlock.lua
-- Locked artifacts and their unlock cubes: a vanilla artifact pickup carrying
-- our artifact id, on one hidden spot of its stage.

local LA = Lostartifacts
local S  = LA.State

local U = {}
LA.Unlock = U

-- Chaos, Evolution and Vengeance are open from the start.
U.LOCKED = {
    { name = "soul",          stage = "templeOfTheElders" },
    { name = "frailty",       stage = "ancientValley"     },
    { name = "swarms",        stage = "hiveCluster"       },
    { name = "metamorphosis", stage = "dampCaverns"       },
    { name = "death",         stage = "magmaBarracks"     },
    { name = "devotion",      stage = "desolateForest"    },
    { name = "delusion",      stage = "sunkenTombs"       },
}
U.LIFT = 28             -- cube centre above the floor: a 40 px pickup, floating as vanilla ones do
-- Frames after stage start, so the room and the clients are ready.
U.SEND_DELAY = 60

local by_name = {}
local failed = {}

for _, e in ipairs(U.LOCKED) do
    local ok, err = pcall(function()
        local art = LA.Artifacts[e.name]
        assert(art, "artifact not declared")
        -- Without its own pickup sprite the cube would look like Honor's.
        assert(LA.Sprites[e.name.."_pickup"], "no "..e.name.."_pickup.png")
        -- The save key is the bare identifier, so the mod's name goes into it.
        local ach = Achievement.new("lostartifacts_unlock_"..e.name)
        ach.token_name = "lostartifacts.unlock."..e.name..".name"
        ach.token_desc = "lostartifacts.unlock."..e.name..".description"
        ach.group = Achievement.Group.ARTIFACT
        ach:set_unlock_artifact(art)
        e.art, e.ach = art, ach
        by_name[e.name] = e
    end)
    if not ok then failed[#failed + 1] = e.name.." ("..tostring(err)..")" end
end
if #failed > 0 then log.warning("LostArtifacts: unlocks failed -> "..table.concat(failed, "; ")) end
U.failed = failed

U.entry = function(name) return by_name[name] end

U.is_unlocked = function(name)
    local e = by_name[name]
    if not e then return true end
    local ok, v = pcall(function() return e.ach:is_unlocked() end)
    return ok and Util.bool(v)
end

-- Name of the room loaded, e.g. "hiveCluster_2"; nil if unknown.
U.room = function()
    local ok, name = pcall(function() return GM._mod_room_get_name(GM._mod_room_get_current()) end)
    if not ok or type(name) ~= "string" then return nil end
    return (name:gsub("^.*:", ""))
end

local function entry_for_room(room)
    local stage = room and room:match("^(.-)_%d+$")
    if not stage then return nil end
    for _, e in ipairs(U.LOCKED) do
        if e.stage == stage and e.art then return e end
    end
    return nil
end
U.entry_for_room = entry_for_room

local cube = nil       -- every machine: { inst, name, room, index }

local function clear()
    if cube and Instance.exists(cube.inst) then Instance.wrap(cube.inst):destroy() end
    cube = nil
end

-- Every machine. A cube of `name` floating at x, y.
U.make = function(name, x, y)
    local e = by_name[name]
    if not e then return nil end
    local inst = Instance.create(x, y, gm.constants.oArtifact1)
    if not Instance.exists(inst) then return nil end
    inst.artifact_id = e.art.value
    inst.sprite_index = e.art.sprite_pickup_id
    inst:pickup_init_name(e.art.token_pickup_name, "artifact.unlocked")
    return inst
end

-- Every machine. Puts the cube of `name` at spot `index` of the room loaded.
U.place = function(name, index)
    local room = U.room()
    local spots = room and LA.CubeSpots[room]
    if not (by_name[name] and spots and spots[index]) then return nil end
    clear()
    local s = spots[index]
    local inst = U.make(name, s[1], s[2] - U.LIFT)
    if not inst then return nil end
    cube = { inst = inst.id, name = name, room = room, index = index }
    S.cubes = S.cubes + 1
    return inst
end

U.cube = function() return cube end
U.spots = function(room) return LA.CubeSpots[room or U.room() or ""] end

-- Client: the host picked the spot.
U.receive = function(name, room, index)
    if U.room() ~= room then
        log.warning("LostArtifacts: cube for "..room.." arrived in "..tostring(U.room()))
        return
    end
    U.place(name, index)
end

Callback.add(Callback.ON_STAGE_START, function()
    cube = nil          -- the room change took the old one
    if not Net.host then return end
    LA.after(U.SEND_DELAY, function()
        local room = U.room()
        local e = entry_for_room(room)
        local spots = e and LA.CubeSpots[room]
        if not (spots and #spots > 0) then return end
        local index = math.random(1, #spots)
        if U.place(e.name, index) then
            LA.Net.send_cube(e.name, room, index)
            log.info("LostArtifacts: "..e.name.." cube at spot "..index.." of "..room)
        end
    end)
end)

-- For the debug commands: unlock, or take the unlock back, on this machine.
U.set_unlocked = function(name, on)
    local e = by_name[name]
    if not e then return false end
    local id = e.ach.value
    if on then
        gm.achievement_add_progress(id, 1, true)
    else
        gm.save_flag_set(gm.achievement_get_save_key_completed(id), false)
        gm.save_achievement_progress_set(gm.achievement_get_save_key_progress(id), 0)
    end
    return true
end

U.state = function()
    local parts = {}
    for _, e in ipairs(U.LOCKED) do
        parts[#parts + 1] = e.name.."="..(U.is_unlocked(e.name) and "open" or "locked").."@"..e.stage
    end
    local c = cube and Instance.exists(cube.inst) and Instance.wrap(cube.inst)
    return string.format("unlock: %s; room %s; cube %s",
        table.concat(parts, " "), tostring(U.room()),
        c and string.format("%s #%d at %d,%d", cube.name, cube.index, c.x, c.y) or "none")
end
