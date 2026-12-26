-- main.lua
-- Load order and a check that every module ran.

mods["ReturnsAPI-ReturnsAPI"].auto{
    namespace = "lostartifacts",
    mp        = true
}

local PATH = _ENV["!plugins_mod_folder_path"].."\\"

-- Order: state -> net -> sprites -> content -> artifacts -> ui -> settings, console.
local modules = {
    "core/state",
    "core/net",
    "core/events",
    "core/choice",
    "content/sprites",
    "content/artifacts",
    "content/cube_spots",
    "core/unlock",
    "artifacts/chaos",
    "artifacts/evolution",
    "artifacts/soul",
    "artifacts/frailty",
    "artifacts/swarms",
    "artifacts/death",
    "artifacts/metamorphosis",
    "artifacts/vengeance",
    "artifacts/devotion",
    "artifacts/delusion",
    "ui/evolution_hud",
    "settings/options",
    "console/commands",
}

-- A missing file and a file that threw halfway both fail silently:
-- io.open catches the first, pcall the second.
local function load(name)
    local file = (PATH..name..".lua"):gsub("/", "\\")

    local f = io.open(file, "r")
    if not f then
        log.warning("LostArtifacts: file not found -> "..file)
        return false
    end
    f:close()

    -- pcall(function() require(file) end), not pcall(require, file): ReturnOfModding
    -- finds the calling mod one stack frame up.
    local ok, err = pcall(function() require(file) end)
    if not ok then
        log.warning("LostArtifacts: FAILED to load "..name.." -> "..tostring(err))
        return false
    end
    return true
end

-- require returns nil either way; the module's global table proves it ran.
local expected = {"Sprites", "Net", "Artifacts", "Chaos", "Evolution", "Soul", "Frailty", "Swarms", "Death", "Metamorphosis", "Vengeance", "Devotion", "Delusion", "Events", "Choice", "CubeSpots", "Unlock", "Hud", "Options", "Commands"}

Initialize.add_hotloadable(Callback.Priority.BEFORE, function()
    local loaded = 0
    for _, name in ipairs(modules) do
        if load(name) then loaded = loaded + 1 end
    end

    local missing = {}
    for _, key in ipairs(expected) do
        if not (Lostartifacts and Lostartifacts[key]) then missing[#missing + 1] = key end
    end

    if loaded == #modules and #missing == 0 then
        log.info("LostArtifacts: initialized ("..loaded.."/"..#modules.." modules)")
    else
        log.warning("LostArtifacts: initialized PARTIALLY ("..loaded.."/"..#modules
            .." modules; missing: "..(#missing > 0 and table.concat(missing, ", ") or "-")..")")
    end
end)
