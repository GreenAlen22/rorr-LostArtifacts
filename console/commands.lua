-- console/commands.lua
-- Console commands for this mod's artifacts.
-- Names are lowercase only: the console lowercases what is typed.

local LA = Lostartifacts

local function in_run()
    return Util.bool(Global.__run_exists)
end

local function local_player()
    local ok, p = pcall(function() return Player.get_local() end)
    if ok and Instance.exists(p) then return p end
    return nil
end

Console.new{
    "lostartifacts_evolve [count]",
    {
        "Evolution: grants the next item(s) of the pattern right now.",
        {"[count]", "number", "How many steps. <y>1</c> by default."},
    },
    function(args)
        if not in_run() then Console.print("Not in a run.") return end
        if Net.client then Console.print("Lobby host only.") return end
        if not LA.is_on(LA.Artifacts.evolution) then
            Console.print("Evolution is off in this run.")
            return
        end
        local n = (type(args[1]) == "number") and math.max(1, math.floor(args[1])) or 1
        for _ = 1, n do
            Console.print("LostArtifacts: evolution granted "..tostring(LA.Evolution.grant(1)))
        end
    end
}

-- Metamorphosis without waiting for the next stage.
Console.new{
    "lostartifacts_morph",
    {
        "Metamorphosis: turns every living player into a random survivor now.",
    },
    function()
        if not in_run() then Console.print("Not in a run.") return end
        if Net.client then Console.print("Lobby host only.") return end
        Console.print("LostArtifacts: players changed = "..LA.Metamorphosis.morph_all())
    end
}

-- ========== Locked artifacts (core/unlock.lua) ==========

-- Help texts list the stages and artifacts from U.LOCKED.
local cube_stages, locked_names = {}, {}
for _, e in ipairs(LA.Unlock.LOCKED) do
    cube_stages[#cube_stages + 1] = e.stage.." ("..e.name..")"
    locked_names[#locked_names + 1] = e.name
end
local CUBE_STAGES = table.concat(cube_stages, ", ")
local LOCKED_NAMES = table.concat(locked_names, ", ")

-- Walks the spots of the room one by one: puts the cube on spot n (the next
-- one by default) and, with "tp", your survivor beside it.
local cube_next = 0
Console.new{
    "lostartifacts_cube [n] [tp]",
    {
        "Puts this stage's unlock cube on spot n of this map, prints where it is.",
        {"[n]",  "number", "Spot number on this map. Next spot by default."},
        {"[tp]", "string", "<y>tp</c> to move your survivor next to it."},
    },
    function(args)
        if not in_run() then Console.print("Not in a run.") return end
        if Net.client then Console.print("Lobby host only.") return end
        local U = LA.Unlock
        local room = U.room()
        local e = U.entry_for_room(room)
        local spots = U.spots(room)
        if not (e and spots and #spots > 0) then
            Console.print("No cube on this map ("..tostring(room).."). Cube stages: "..CUBE_STAGES)
            return
        end
        local n = type(args[1]) == "number" and math.floor(args[1]) or (cube_next % #spots) + 1
        if n < 1 or n > #spots then Console.print("Spots on this map: 1-"..#spots) return end
        cube_next = n
        local inst = U.place(e.name, n)
        if not inst then Console.print("Cube not made.") return end
        LA.Net.send_cube(e.name, room, n)
        local tp = args[1] == "tp" or args[2] == "tp"
        local p = local_player()
        if tp and p then
            p.x, p.y = inst.x - 48, inst.y
            p.pVspeed = 0
        end
        Console.print(string.format("LostArtifacts: %s cube on %s spot %d/%d at %d,%d%s",
            e.name, room, n, #spots, inst.x, inst.y, tp and " (you are next to it)" or ""))
    end
}

Console.new{
    "lostartifacts_unlock (artifact|all) [lock]",
    {
        "Unlocks a locked artifact on this machine, or locks it again with \"lock\".",
        {"(artifact)", "string", LOCKED_NAMES.." or all."},
        {"[lock]",     "string", "<y>lock</c> to take the unlock back."},
    },
    function(args)
        local U = LA.Unlock
        local names = {}
        if args[1] == "all" then
            for _, e in ipairs(U.LOCKED) do names[#names + 1] = e.name end
        elseif U.entry(args[1]) then
            names[1] = args[1]
        else
            Console.print("Use "..LOCKED_NAMES.." or all.")
            return
        end
        local lock = args[2] == "lock"
        for _, name in ipairs(names) do
            local ok, err = pcall(U.set_unlocked, name, not lock)
            Console.print("LostArtifacts: "..name.." -> "..(ok and (U.is_unlocked(name) and "open" or "locked")
                or ("failed: "..tostring(err))))
        end
    end
}

LA.Commands = true
