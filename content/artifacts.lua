-- content/artifacts.lua
-- Declares the artifacts. Tokens go under the mod's root: the game would key
-- them by the bare identifier, which another mod's "chaos" would share.

local LA = Lostartifacts
LA.Artifacts = {}

local failed = {}

for _, name in ipairs(LA.ORDER) do
    local ok, err = pcall(function()
        local art = Artifact.new(name)
        local base = "lostartifacts.artifact."..name.."."
        art.token_name        = base.."name"
        art.token_pickup_name = base.."pickupName"
        art.token_description = base.."description"

        local spr_l = LA.Sprites[name.."_loadout"]
        local spr_p = LA.Sprites[name.."_pickup"]
        if spr_l then art.sprite_loadout_id = spr_l end
        if spr_p then art.sprite_pickup_id  = spr_p end

        LA.Artifacts[name] = art
    end)
    if not ok then failed[#failed + 1] = name.." ("..tostring(err)..")" end
end

if #failed > 0 then
    log.warning("LostArtifacts: artifacts failed -> "..table.concat(failed, "; "))
end
LA.Artifacts.failed = failed
