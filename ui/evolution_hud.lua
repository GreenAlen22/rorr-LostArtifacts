-- ui/evolution_hud.lua
-- Monster items under the difficulty bar, drawn like the survivor's item bar.
-- In a RedInterstice Interstice run they go into that mode's enemy panel.

local LA  = Lostartifacts
local S   = LA.State
local cfg = LA.Config
local art = LA.Artifacts.evolution

-- What the last frame did, for lostartifacts_state.
local H = { warned = false, mouse_src = "none", look = "none", reason = "not drawn yet", logged = false }
LA.Hud = H

H.SEP     = 28      -- vanilla item bar spacing
H.HALF    = 16      -- half an icon; hover square and edges
H.ALPHA   = 0.6     -- vanilla item bar alpha
H.PER_ROW = 5
H.RIGHT   = 11 + 16 -- view right - 11 is the difficulty block's edge; centre of the last icon
H.TOP     = 150 + 16

H.RED        = "GreenAlen22-RedInterstice"
H.RED_SOURCE = "lostartifacts.evolution"

local cache = {}     -- "ns-id" -> { item, spr, name, text, tier } or false

local function item_info(e)
    local key = e.ns.."-"..e.id
    local v = cache[key]
    if v == nil then
        local ok, info = pcall(function()
            local item = Item.find(e.id, e.ns)
            if not item then return nil end
            return { item = item, spr = item.sprite_id, name = item.token_name,
                     text = item.token_text, tier = item.tier }
        end)
        v = (ok and info and info.spr and info.spr >= 0) and info or false
        cache[key] = v
    end
    return v or nil
end

-- ========== RedInterstice ==========

-- Asked every frame: RedInterstice may load after us or hotload.
local function interstice()
    local ok, Sim = pcall(function()
        local red = mods[H.RED]
        return red and red.Sim
    end)
    if not ok or not Sim or not Sim.run_active then return nil end
    local oka, active = pcall(Sim.run_active)
    if oka and active then return Sim end
    return nil
end

-- What the mode's block draws from us: its own shape, { item, count }.
H.stacks = function()
    if not cfg.evolution_hud or not LA.is_on(art) then return {} end
    local out = {}
    for _, e in ipairs(S.evo_list) do
        local info = item_info(e)
        if info then out[#out + 1] = { item = info.item, count = e.count } end
    end
    return out
end

local linked = nil      -- the Sim.EnemyHud table we registered with
local red_warned = false

-- True when the mode's block now shows our list.
local function link(Sim)
    local hud = Sim.EnemyHud
    if linked ~= nil and linked == hud then return true end
    if not (hud and hud.add_source) then
        if not red_warned then
            red_warned = true
            log.warning("LostArtifacts: this RedInterstice has no EnemyHud.add_source; Evolution draws its own row")
        end
        return false
    end
    local ok, err = pcall(hud.add_source, H.RED_SOURCE, H.stacks)
    if not ok then
        if not red_warned then
            red_warned = true
            log.warning("LostArtifacts: RedInterstice refused the Evolution list -> "..tostring(err))
        end
        return false
    end
    linked = hud
    return true
end

-- ========== Our row ==========

-- global.mouse_view_x/y as the game reads it here; else the window fraction.
local function mouse_fallback()
    local ok, mx, my = pcall(function()
        local gw, gh = gm.display_get_gui_width(), gm.display_get_gui_height()
        if not (gw and gh and gw > 0 and gh > 0) then return nil end
        return gm.device_mouse_x_to_gui(0) / gw * Global.___view_l_w,
               gm.device_mouse_y_to_gui(0) / gh * Global.___view_l_h
    end)
    if ok and mx and my then H.mouse_src = "gui" return mx, my end
    return nil
end

local function mouse()
    local okm, on = pcall(function() return Global.mouse_on end)
    if okm and on ~= nil and not Util.bool(on) then return nil end   -- gamepad in use
    local ok, mx, my = pcall(function() return Global.mouse_view_x, Global.mouse_view_y end)
    if ok and type(mx) == "number" and type(my) == "number" then
        H.mouse_src = "view"
        return mx, my
    end
    return mouse_fallback()
end

-- Position 0, 0, not nil: a nil argument never reaches the game and the rest
-- slide left. With the mouse in use the tooltip goes to the cursor anyway.
local function tooltip(info)
    local colour = gm.item_tier_to_colour(info.tier)
    gm.ui_hover_tooltip(0, 0, gm.translate(info.name), gm.translate(info.text), colour, Color.WHITE)
end

-- The reason the row is hidden goes to the log whenever it changes.
local last_said = nil
local function say(reason)
    H.reason = reason
    if reason ~= last_said then
        last_said = reason
        log.info("LostArtifacts: evolution HUD not drawn -> "..reason)
    end
end

-- GreenAlen22-DeerQOL clears oHUD.show_time while it draws its own clock,
-- so ask DeerQOL first.
H.DEER = "GreenAlen22-DeerQOL"
local function shown()
    local hud = GM._mod_game_getHUD()
    if not Instance.exists(hud) then return false end
    local okd, deer = pcall(function()
        local m = mods[H.DEER]
        local timer = m and m.DeerQOL and m.DeerQOL.HudTimer
        return timer and timer.time_shown and timer.time_shown(hud)
    end)
    if okd and deer ~= nil then return Util.bool(deer) end
    return Util.bool(hud.show_time)
end

local function draw()
    if not shown() then say("HUD hidden (oHUD.show_time off)") return end
    local x0 = Global.___view_l_w - H.RIGHT

    local font
    pcall(function() font = Global.fntClassicNumSmall end)
    if font then gm.draw_set_font(font) end
    gm.draw_set_halign(0)
    gm.draw_set_valign(2)
    gm.draw_set_colour(Color.WHITE)

    local mx, my = mouse()
    local hovered
    local drawn, no_sprite = 0, {}

    for i, e in ipairs(S.evo_list) do
        local col = (i - 1) % H.PER_ROW
        local row = math.floor((i - 1) / H.PER_ROW)
        local x = x0 - col * H.SEP
        local y = H.TOP + row * H.SEP
        local info = item_info(e)
        if info then
            gm.draw_sprite_ext(info.spr, 0, x, y, 1, 1, 0, Color.WHITE, H.ALPHA)
            drawn = drawn + 1
            if mx and math.abs(mx - x) <= H.HALF and math.abs(my - y) <= H.HALF then
                hovered = info
            end
        else
            no_sprite[#no_sprite + 1] = e.ns.."-"..e.id
        end
        if e.count > 1 and font then
            gm.draw_text(x + 2, y + 18, "x"..e.count)
        end
    end

    if hovered then tooltip(hovered) end

    H.reason = string.format("drew %d of %d at x %d..%d, y %d (view %dx%d)%s",
        drawn, #S.evo_list, x0 - (H.PER_ROW - 1) * H.SEP, x0, H.TOP,
        tonumber(Global.___view_l_w) or -1, tonumber(Global.___view_l_h) or -1,
        #no_sprite > 0 and ("; no sprite: "..table.concat(no_sprite, ", ")) or "")
    if not H.logged then
        H.logged = true
        last_said = nil
        log.info("LostArtifacts: evolution HUD "..H.reason)
    end
end

Callback.add(Callback.ON_HUD_DRAW, function()
    if not cfg.evolution_hud then say("option off") return end
    if not LA.is_on(art) then return end        -- nothing to say: the artifact is off
    if #S.evo_list == 0 then return end         -- nothing yet: before the first roll
    if not H.reached then
        H.reached = true
        log.info("LostArtifacts: evolution HUD pass reached with "..#S.evo_list.." kinds")
    end

    local Sim = interstice()
    if Sim and link(Sim) then
        H.look = "interstice"
        return
    end
    H.look = "vanilla"

    local okf, old_font = pcall(function() return gm.draw_get_font() end)
    local ok, err = pcall(draw)
    pcall(function()
        if okf and old_font then gm.draw_set_font(old_font) end
        gm.draw_set_halign(0)
        gm.draw_set_valign(0)
        gm.draw_set_alpha(1)
        gm.draw_set_colour(Color.WHITE)
    end)
    if not ok and not H.warned then
        H.warned = true
        log.warning("LostArtifacts: evolution HUD failed -> "..tostring(err))
    end
end)

Callback.add(Callback.ON_GAME_START, function()
    cache = {}
    H.logged = false
    H.reached = false
    last_said = nil
end)
