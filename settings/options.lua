-- settings/options.lua
-- Evolution options in the Mods tab. Keys must live under ui.options.<namespace>,
-- anything else shows a raw token.

local LA  = Lostartifacts
local cfg = LA.Config

local options = ModOptions.new()

local hud = options:add_checkbox("evolution_hud")
hud:add_getter(function() return cfg.evolution_hud end)
hud:add_setter(function(value)
    cfg.evolution_hud = Util.bool(value)
    LA.save()
end)

-- Applies from the next item Evolution grants; stacks already given stay.
local stacks = options:add_slider("evolution_stacks", ModOptionsSlider.DisplayType.RAW,
    LA.STACKS_MIN, LA.STACKS_MAX, true)
stacks:add_getter(function() return cfg.evolution_stacks end)
stacks:add_setter(function(value)
    local n = math.floor((tonumber(value) or cfg.evolution_stacks) + 0.5)
    cfg.evolution_stacks = math.max(LA.STACKS_MIN, math.min(LA.STACKS_MAX, n))
    LA.save()
end)

LA.Options = options
