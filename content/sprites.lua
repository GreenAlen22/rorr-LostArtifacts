-- content/sprites.lua
-- Artifact and egg sprites. log.error throws in ReturnsAPI, so every load is
-- wrapped and failures are logged together.

local LA = Lostartifacts
LA.Sprites = {}

local PATH = _ENV["!plugins_mod_folder_path"].."\\"
local failed = {}

local function sprite(id, file, frames, ox, oy)
    local path = (PATH.."assets/sprites/"..file):gsub("/", "\\")
    local ok, result = pcall(function()
        return Sprite.new(id, path, frames or 1, ox or 0, oy or 0)
    end)
    if ok and result then
        LA.Sprites[id] = result
    else
        failed[#failed + 1] = id.." ("..tostring(result)..")"
    end
    return result
end

-- Fixed load order: sprite network ids follow it. Missing art falls back to
-- Honor's icons. Only locked artifacts ship a pickup: the game shows it only
-- on the unlock cube and the achievement.
local missing = {}
local function exists(file)
    local f = io.open((PATH.."assets/sprites/"..file):gsub("/", "\\"), "r")
    if f then f:close() return true end
    return false
end

for _, name in ipairs(LA.ORDER) do
    if exists("artifacts/"..name.."_loadout.png") then
        sprite(name.."_loadout", "artifacts/"..name.."_loadout.png", 3, 19, 19)
        if exists("artifacts/"..name.."_pickup.png") then
            sprite(name.."_pickup", "artifacts/"..name.."_pickup.png", 1, 20, 20)
        end
    else
        missing[#missing + 1] = name
    end
end

-- Devotion's egg and its ping, after the artifacts. Origins come from the file:
-- the egg stands on its bottom middle, the ping is centred.
local function place_origin(spr, fx, fy)
    if not spr then return end
    pcall(function()
        local w = tonumber(gm.sprite_get_width(spr.value)) or 0
        local h = tonumber(gm.sprite_get_height(spr.value)) or 0
        spr:set_origin(math.floor(w * fx), math.floor(h * fy))
    end)
end
place_origin(sprite("devotion_egg", "devotion/egg.png", 1), 0.5, 1)
place_origin(sprite("devotion_egg_ping", "devotion/egg_ping.png", 1), 0.5, 0.5)

if #missing > 0 then
    log.info("LostArtifacts: no art yet, Honor's icons stand in -> "..table.concat(missing, ", "))
end
LA.Sprites.missing = missing

if #failed > 0 then
    log.warning("LostArtifacts: sprites failed -> "..table.concat(failed, "; "))
else
    log.info("LostArtifacts: sprites ok")
end

LA.Sprites.failed = failed
