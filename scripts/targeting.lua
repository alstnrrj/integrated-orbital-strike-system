-- The orbital targeting designator: selections, live preview, weapon/ammo/quality choice and the cursor HUD.
local flib_gui = require("__flib__.gui")
local S = require("shared")
local U = require("scripts.util")
local W = require("scripts.weapons")
local O = require("scripts.orders")
local BM = require("scripts.beam")
local G = require("scripts.gazer")
local EV = require("scripts.evaporate")
local RT = require("scripts.reticle")

local TG = {}

function TG.init()
  storage.players = storage.players or {}
end

function TG.state(player)
  local st = storage.players[player.index]
  if not st then
    st = { weapon = 1, ammo = 1, view = "planet" }
    storage.players[player.index] = st
  end
  -- strike density by weapon (st.densities[weapon], an index into S.DENSITIES); st.density, the one
  -- density of saves before it, is where each weapon starts
  st.density = st.density or 2
  st.densities = st.densities or {}
  st.thunder_kind = st.thunder_kind or 1
  st.quality = nil -- 1.0 setting, removed
  return st
end

local function density_index(st, weapon) return (st.densities and st.densities[weapon]) or st.density or 2 end
local function density_of(st, weapon) return S.DENSITIES[density_index(st, weapon)] or "normal" end
function TG.thunder_color_of(st) return W.get("thunder").shot(st) end

local function holding(player)
  local stack = player.cursor_stack
  return stack and stack.valid_for_read and stack.name == S.DESIGNATOR
end

local function tech_for(weapon)
  return W.get(weapon).tech
end

-- The chosen weapon; one that is not researched yet cannot be picked, so the first researched
-- one is used instead (or the first weapon when none is).
-- (st.weapon: its name; a number, from a save before 2026-12-15: its place in the list of then)
local function chosen_weapon(st)
  local w = st.weapon
  if type(w) == "number" then
    local n = 0
    for _, name in ipairs(S.WEAPONS_BEFORE) do
      if U.weapon_enabled(name) then
        n = n + 1
        if n == w then st.weapon = name; return name end
      end
    end
    st.weapon = nil
    return nil
  end
  for _, name in ipairs(S.WEAPONS) do if name == w then return w end end
  return nil
end
local function weapon_of(st, force)
  local w = chosen_weapon(st) or S.WEAPONS[1]
  if force and not U.researched(force, tech_for(w)) then
    for _, other in pairs(S.WEAPONS) do
      if U.researched(force, tech_for(other)) then return other end
    end
  end
  return w
end
-- What the weapon fires: the rod for the bombarder, the bolt kind (blue / red) for the inductor.
local function shot_of(st, weapon) return W.get(weapon).shot(st) end

-- The impact rod induced acceleration (S.ACCEL): on for this player's next single shot (K.O.M.E.T.
-- chosen, after its research). The kinetic weapon's own parts: scripts/kinetic.lua.
-- The tooltip of the ore cracking button: what a rod's crack does, an accelerated rod's once that is
-- researched (not a word of it before), and what is left alone.
local function crack_tip(force)
  local function minutes(ammo) return string.format("%g", (S.AMMO[ammo].crack_ticks or 0) / 3600) end
  local tip = { "", { "iosys-gui.rod-crack" }, "\n", { "iosys-gui.rod-crack-tooltip", string.format("%g", S.CHELIOS.crack_mult),
    minutes("iosys-carbon-steel-impact-rod"), minutes("iosys-tungsten-impact-rod") } }
  if U.researched(force, S.TECH_ACCEL) then
    tip[#tip + 1] = "\n"
    tip[#tip + 1] = { "iosys-gui.rod-crack-accel", string.format("%g", S.ACCEL.crack_mult), string.format("%g", S.ACCEL.crack_time) }
  end
  tip[#tip + 1] = "\n"
  tip[#tip + 1] = { "iosys-gui.rod-crack-miners" }
  return tip
end

local function accel_on(st, force, weapon)
  local def = weapon == "kinetic" and W.get("kinetic")
  return def and def.accel_on and def.accel_on(st, force) or false
end

------------------------------------------------------------------------------------------------
-- Cursor HUD
------------------------------------------------------------------------------------------------
function TG.hud_text(player)
  local st = TG.state(player)
  local weapon = weapon_of(st, player.force)
  local planet = U.surface_planet(player.surface)
  -- shots that may not be used are put back (e.g. red sprites before their research)
  for _, w in ipairs(S.WEAPONS) do
    local d = W.get(w)
    if d.fix_state then d.fix_state(st, player.force) end
  end
  local ready = planet and O.ready_count(player.force, planet, weapon, shot_of(st, weapon)) or 0
  -- (a weapon counting by more than its shot: the Asteroid Slinger's kind chosen)
  local ready_for = W.get(weapon).ready_for
  if planet and ready_for then ready = ready_for(st, player.force, planet, player) end
  local density = density_of(st, weapon)
  local tail = density ~= "normal" and { "", " · ", { "iosys-gui.density-" .. density } } or ""
  -- line 1: the weapon, then what it fires as an icon; line 2: how many are ready (off a planet,
  -- only that, for every weapon)
  local l1, l2, tip = W.get(weapon).hud(st, ready, tail, player)
  if not planet then l2 = { "iosys-gui.not-planet" } end
  return l1, l2, tip
end

local hud_handlers = {}

local HUD_WIDTH = 380
local function default_location(player)
  local res, scale = player.display_resolution, player.display_scale
  return { x = math.floor(res.width / 2 - HUD_WIDTH * scale / 2), y = 0 }
end

------------------------------------------------------------------------------------------------
-- HUD camera: the platform that will fire the chosen weapon, framed around all of those weapons
------------------------------------------------------------------------------------------------
local HUD_W = HUD_WIDTH
local CAM_W, CAM_H = 364, 205 -- fills the HUD width inside its padding and border, 16:9

local function camera_view(player, st)
  local planet = U.surface_planet(player.surface)
  if not planet then return nil end
  local weapon = weapon_of(st, player.force)
  local def = W.get(weapon)
  local groups = {}
  -- amount: what the weapon has left to fire (bolts the cores can call down, rods of the chosen
  -- kind loaded in the bombarders)
  local function add(entity, ready, amount)
    local si = entity.surface.index
    local g = groups[si]
    if not g then g = { ready = 0, amount = 0, ents = {} }; groups[si] = g end
    g.ents[#g.ents + 1] = entity
    if ready then g.ready = g.ready + 1 end
    g.amount = g.amount + amount
  end
  def.camera_add(player.force, planet, st, add)
  -- stay on the same platform while it still has a ready weapon of this kind; otherwise the one
  -- with the most left
  local key = weapon .. "|" .. def.camera_key(st)
  local pick = (st.cam_key == key) and st.cam_surface or nil
  if not (pick and groups[pick] and groups[pick].ready > 0) then
    pick = nil
    local best
    for si, g in pairs(groups) do
      local better = not best
        or (g.ready > 0) ~= (best.ready > 0) and g.ready > 0
        or ((g.ready > 0) == (best.ready > 0) and (g.amount > best.amount or (g.amount == best.amount and g.ready > best.ready)))
      if better then best, pick = g, si end
    end
  end
  st.cam_key, st.cam_surface = key, pick
  if not pick then return nil end
  local g = groups[pick]
  local surface = game.surfaces[pick]
  local ents = g.ents
  -- buildings framed with the weapon (an inductor's coils)
  if def.camera_extra then def.camera_extra(player.force, planet, pick, ents) end
  local x1, y1, x2, y2
  for _, e in pairs(ents) do
    local bb = e.bounding_box or { left_top = e.position, right_bottom = e.position }
    x1 = math.min(x1 or bb.left_top.x, bb.left_top.x); y1 = math.min(y1 or bb.left_top.y, bb.left_top.y)
    x2 = math.max(x2 or bb.right_bottom.x, bb.right_bottom.x); y2 = math.max(y2 or bb.right_bottom.y, bb.right_bottom.y)
    -- (the predictor's hologram stands above it: room for it in the picture)
    if e.name == S.PREDICTOR then y1 = math.min(y1, bb.left_top.y - 4) end
  end
  local pad = 2
  local w, h = (x2 - x1) + pad * 2, (y2 - y1) + pad * 2
  local scale = player.display_scale
  local zoom = math.min(CAM_W * scale / (w * 32), CAM_H * scale / (h * 32))
  zoom = math.max(0.03, math.min(1, zoom))
  local name = surface.platform and surface.platform.name or surface.name
  -- (the other platforms firing with it, when the weapon takes from several: "… +N more")
  local others = def.camera_others and def.camera_others(player, planet, pick) or 0
  return { surface_index = pick, position = { x = (x1 + x2) / 2, y = (y1 + y2) / 2 }, zoom = zoom, name = name, others = others }
end

local function toggle_button_def()
  return {
    type = "button", name = "iosys_hud_cam_toggle", style = "iosys_quiet_frame_action_button", caption = "▲",
    tooltip = { "iosys-gui.hud-camera-toggle" },
    handler = { [defines.events.on_gui_click] = hud_handlers.cam_toggle },
  }
end

local function update_camera(player, frame)
  local st = TG.state(player)
  local view = (not st.cam_closed) and camera_view(player, st) or nil
  if st.cam_closed then camera_view(player, st) end -- keep the chosen platform for sounds even when closed
  local body = frame.iosys_hud_cam_body
  if not view then
    if body then body.destroy() end
    if frame.iosys_hud_cam_name then frame.iosys_hud_cam_name.destroy() end
    return
  end
  if not body then
    local elems = flib_gui.add(frame, {
      type = "frame", name = "iosys_hud_cam_body", style = "inside_deep_frame",
      style_mods = { top_margin = 4 },
      {
        type = "camera", name = "iosys_hud_camera", position = view.position, surface_index = view.surface_index, zoom = view.zoom,
        style_mods = { width = CAM_W, height = CAM_H }, tooltip = { "iosys-gui.hud-camera-click" },
        handler = { [defines.events.on_gui_click] = hud_handlers.cam_click },
      },
    })
    body = elems.iosys_hud_cam_body
    -- platform name drawn over the camera picture (falls back to a line under it)
    local def = { type = "label", name = "iosys_hud_cam_name" }
    local ok, name_label = pcall(body.iosys_hud_camera.add, def)
    if not ok then name_label = frame.add(def) end
    name_label.style.font = "default-bold"
    name_label.style.font_color = { 1, 1, 1 }
    name_label.style.left_padding = 6
    name_label.style.top_padding = 2
  end
  local cam = body.iosys_hud_camera
  cam.surface_index = view.surface_index
  cam.position = view.position
  cam.zoom = view.zoom
  local name_label = cam.iosys_hud_cam_name or frame.iosys_hud_cam_name
  if name_label then
    name_label.caption = view.others > 0 and { "iosys-gui.hud-camera-name-more", view.name, view.others }
      or { "iosys-gui.hud-camera-name", view.name }
  end
end

-- The HUD can be dragged by the handle on its left; the place is kept per player.
-- Right-clicking the handle (or the text) puts it back in its default place.
-- On its right: C.H.E.L.I.O.S.'s ore evaporation (while it is chosen, after its research), K.O.M.E.T.'s
-- ore cracking (while it is chosen, after the same research), the
-- controls ("?": its tooltip, and a click shows them under the lines or hides them; kept per player,
-- shown at first) and the camera.
local function evap_tip(force)
  local tip = { "", { "iosys-gui.beam-evaporate" }, "\n", { "iosys-gui.beam-evaporate-tooltip" } }
  if U.researched(force, S.TECH_MELT) then
    tip[#tip + 1] = "\n"
    tip[#tip + 1] = { "iosys-gui.beam-melt-tooltip" }
  end
  return tip
end
local HELP_GREY = { 0.72, 0.72, 0.72 }
-- Room for the lines beside the buttons: the width inside the HUD (as the camera's) less its handle
-- (10 and its margin 4) and the row's spacing, then less each button shown with its spacing.
local BUTTON_W, ROW_SPACING = 24, 4
local TEXT_W = CAM_W - 14 - ROW_SPACING
local HUD_LINES = { "iosys_hud_text", "iosys_hud_text2", "iosys_hud_text3" }
function TG.update_hud(player)
  local screen = player.gui.screen
  local frame = screen.iosys_hud
  if not holding(player) then
    if frame then frame.destroy() end
    TG.clear_preview(player)
    BM.release(player) -- (the beam stops when the designator is put away)
    return
  end
  if frame and not (frame.iosys_hud_row and frame.iosys_hud_row.iosys_hud_lines and frame.iosys_hud_help
    and frame.iosys_hud_row.iosys_hud_crack and frame.iosys_hud_row.iosys_hud_accel and frame.iosys_hud_row.iosys_hud_catalyst
    and frame.iosys_hud_row.iosys_hud_lines.iosys_hud_text3) then frame.destroy(); frame = nil end -- older layout
  if not frame then
    local elems = flib_gui.add(screen, {
      type = "frame", name = "iosys_hud", direction = "vertical",
      handler = { [defines.events.on_gui_location_changed] = hud_handlers.moved },
      style_mods = { padding = 4, width = HUD_W },
      {
        type = "flow", name = "iosys_hud_row", direction = "horizontal", style_mods = { vertical_align = "center" },
        {
          type = "empty-widget", name = "iosys_hud_handle", style = "draggable_space",
          style_mods = { width = 10, height = 40, right_margin = 4 }, drag_target = "iosys_hud",
          tooltip = { "iosys-gui.hud-move" },
          handler = { [defines.events.on_gui_click] = hud_handlers.reset },
        },
        {
          type = "flow", name = "iosys_hud_lines", direction = "vertical", style_mods = { vertical_spacing = 0, horizontally_stretchable = true },
          {
            type = "label", name = "iosys_hud_text", style_mods = { font = "default-bold" },
            handler = { [defines.events.on_gui_click] = hud_handlers.reset },
          },
          {
            type = "label", name = "iosys_hud_text2",
            handler = { [defines.events.on_gui_click] = hud_handlers.reset },
          },
          {
            -- cracked ore pointed at (scripts/evaporate.lua)
            type = "label", name = "iosys_hud_text3", visible = false,
            style_mods = { font_color = { 0.85, 0.85, 0.85 } },
          },
        },
        {
          type = "sprite-button", name = "iosys_hud_evaporate", style = "iosys_quiet_frame_action_button", sprite = "virtual-signal/signal-fire",
          tooltip = evap_tip(player.force),
          visible = false,
          handler = { [defines.events.on_gui_click] = hud_handlers.evaporate },
        },
        {
          type = "sprite-button", name = "iosys_hud_crack", style = "iosys_quiet_frame_action_button", sprite = "virtual-signal/signal-explosion",
          tooltip = crack_tip(player.force),
          visible = false,
          handler = { [defines.events.on_gui_click] = hud_handlers.crack },
        },
        {
          -- the induced acceleration of the next single shot, or kept on with a right click (its
          -- sprite: the accelerated rod chosen)
          type = "sprite-button", name = "iosys_hud_accel", style = "iosys_quiet_frame_action_button", sprite = "iosys-bolt-blue",
          tooltip = { "", { "iosys-gui.rod-accel" }, "\n", { "iosys-gui.rod-accel-tooltip" } },
          mouse_button_filter = { "left", "right" },
          visible = false,
          handler = { [defines.events.on_gui_click] = hud_handlers.accel },
        },
        {
          -- the Asteroid Slinger's catalyst put in the one dropped (kept with the player; user, 2026-12-15)
          type = "sprite-button", name = "iosys_hud_catalyst", style = "iosys_quiet_colour_action_button", sprite = "item/" .. S.CATALYST,
          visible = false,
          handler = { [defines.events.on_gui_click] = hud_handlers.catalyst },
        },
        {
          type = "button", name = "iosys_hud_help_toggle", style = "frame_action_button", caption = "?",
          handler = { [defines.events.on_gui_click] = hud_handlers.help_toggle },
        },
        toggle_button_def(),
      },
      {
        type = "label", name = "iosys_hud_help",
        style_mods = { single_line = false, maximal_width = HUD_W - 24, left_margin = 14, top_margin = 2,
          font = "default-small", font_color = HELP_GREY },
      },
    })
    frame = elems.iosys_hud
    local st = TG.state(player)
    frame.location = st.hud_location or default_location(player)
  end
  local st = TG.state(player)
  local row = frame.iosys_hud_row
  local lines = row.iosys_hud_lines
  local l1, l2, tip = TG.hud_text(player)
  lines.iosys_hud_text.caption, lines.iosys_hud_text2.caption = l1, l2
  local cracked = EV.hover_line(player)
  lines.iosys_hud_text3.visible = cracked ~= nil
  if cracked then lines.iosys_hud_text3.caption = cracked end
  -- the controls: on the "?" and, unless hidden, under the lines
  row.iosys_hud_help_toggle.tooltip = tip
  row.iosys_hud_help_toggle.toggled = not st.help_closed
  frame.iosys_hud_help.caption = tip
  frame.iosys_hud_help.visible = not st.help_closed
  -- ore evaporation: with C.H.E.L.I.O.S. chosen, after its research (pressed while on)
  local evap = row.iosys_hud_evaporate
  -- (a HUD an earlier build made had it as a larger tool button)
  if evap.style.name ~= "frame_action_button" then evap.style = "frame_action_button" end
  evap.visible = W.get(weapon_of(st, player.force)).kind == "beam" and BM.researched_evaporation(player.force)
  evap.toggled = st.evaporate == true
  if evap.visible then evap.tooltip = evap_tip(player.force) end -- (its line about asteroids: once researched)
  -- ore cracking: with K.O.M.E.T. chosen, after the evaporation research
  local crack = row.iosys_hud_crack
  crack.visible = weapon_of(st, player.force) == "kinetic" and EV.crack_unlocked(player.force)
  crack.toggled = st.crack == true
  if crack.visible then crack.tooltip = crack_tip(player.force) end -- (its line about the acceleration: once researched)
  -- induced acceleration: with K.O.M.E.T. chosen, after its research
  local accel = row.iosys_hud_accel
  local kdef = W.get("kinetic")
  accel.visible = weapon_of(st, player.force) == "kinetic" and kdef ~= nil and kdef.accel_on ~= nil
    and U.researched(player.force, S.TECH_ACCEL)
  if accel.visible then
    local x = S.ACCEL.rods[shot_of(st, "kinetic")]
    local sprite = x and ("item/" .. x.item) or "iosys-bolt-blue"
    if accel.sprite ~= sprite then accel.sprite = sprite end
    -- its tooltip begins with how it is on now: off, the next shot only, or kept on
    local now = not st.accel and "rod-accel-off" or (st.accel_keep and "rod-accel-keep" or "rod-accel-once")
    accel.tooltip = { "", { "iosys-gui.rod-accel" }, "\n", { "iosys-gui." .. now }, "\n", { "iosys-gui.rod-accel-tooltip" } }
  end
  accel.toggled = st.accel == true
  -- the catalyst: with the Asteroid Slinger chosen, after its research
  local cat = row.iosys_hud_catalyst
  local sdef = W.get("slinger")
  local shown, usable, on = false, false, false
  if weapon_of(st, player.force) == "slinger" and sdef and sdef.catalyst_state then shown, usable, on = sdef.catalyst_state(st, player.force, U.surface_planet(player.surface)) end
  cat.visible = shown
  if shown then
    cat.enabled = usable
    cat.toggled = on
    cat.tooltip = { "", { "iosys-gui.slinger-catalyst" }, "\n", { on and "iosys-gui.slinger-catalyst-on" or "iosys-gui.slinger-catalyst-off" },
      "\n", { "iosys-gui.slinger-catalyst-tip", tostring(S.SLINGER.catalyst.need.medium), tostring(S.SLINGER.catalyst.need.big),
        tostring(S.SLINGER.catalyst.need.huge) } }
    if U.surface_planet(player.surface) == S.SLINGER.ice.planet then
      cat.tooltip = { "", cat.tooltip, "\n", { "iosys-gui.slinger-catalyst-ice" } }
    end
  end
  row.iosys_hud_cam_toggle.caption = st.cam_closed and "▼" or "▲"
  -- the lines wrap where the buttons begin (a long line would push them out of the HUD)
  local buttons = 2
  if evap.visible then buttons = buttons + 1 end
  if crack.visible then buttons = buttons + 1 end
  if accel.visible then buttons = buttons + 1 end
  if cat.visible then buttons = buttons + 1 end
  local text_w = TEXT_W - buttons * (BUTTON_W + ROW_SPACING)
  for _, name in ipairs(HUD_LINES) do
    local l = lines[name]
    if l.style.maximal_width ~= text_w then
      l.style.single_line = false
      l.style.maximal_width = text_w
    end
  end
  update_camera(player, frame)
end

hud_handlers.cam_toggle = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local st = TG.state(player)
  st.cam_closed = not st.cam_closed
  player.play_sound({ path = st.cam_closed and "iosys-camera-close" or "iosys-camera-open" })
  TG.update_hud(player)
end

hud_handlers.help_toggle = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local st = TG.state(player)
  st.help_closed = (not st.help_closed) or nil
  TG.update_hud(player)
end

-- (the same choice the queue tab's checkbox kept: storage.players[i].evaporate)
hud_handlers.evaporate = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local st = TG.state(player)
  st.evaporate = (not st.evaporate) or nil
  player.play_sound({ path = st.evaporate and "iosys-evaporate-on" or "iosys-evaporate-off" })
  TG.update_hud(player)
end

-- (kept with the player: storage.players[i].crack; an order takes it as it is when it is given)
hud_handlers.crack = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local st = TG.state(player)
  st.crack = (not st.crack) or nil
  player.play_sound({ path = st.crack and "iosys-crack-on" or "iosys-crack-off" })
  TG.update_hud(player)
end

-- (kept with the player: storage.players[i].accel; a left click turns it on for the next single shot
-- (off again once one has fired with it), a right click keeps it on (st.accel_keep); either click
-- turns it off while it is on)
hud_handlers.accel = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local st = TG.state(player)
  if st.accel then
    st.accel, st.accel_keep = nil, nil
  else
    st.accel = true
    st.accel_keep = (e.button == defines.mouse_button_type.right) or nil
  end
  player.play_sound({ path = st.accel and "iosys-accel-on" or "iosys-accel-off" })
  TG.update_hud(player)
end

hud_handlers.catalyst = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local st = TG.state(player)
  st.slinger_catalyst = (not st.slinger_catalyst) or nil
  player.play_sound({ path = "utility/gui_click" })
  TG.update_hud(player)
end

hud_handlers.cam_click = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local cam = e.element
  local surface = game.surfaces[cam.surface_index]
  if surface then pcall(player.set_controller, { type = defines.controllers.remote, surface = surface, position = cam.position }) end
end

hud_handlers.moved = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local loc = e.element.location
  local d = default_location(player)
  if loc.x == d.x and loc.y == d.y then TG.state(player).hud_location = nil; return end
  TG.state(player).hud_location = { x = loc.x, y = loc.y }
end

hud_handlers.reset = function(e)
  if e.button ~= defines.mouse_button_type.right then return end
  local player = game.get_player(e.player_index)
  if not player then return end
  TG.state(player).hud_location = nil
  local frame = player.gui.screen.iosys_hud
  if frame then frame.location = default_location(player) end
end

flib_gui.add_handlers(hud_handlers, nil, "iosys_hud")

-- Whether the player holds the designator with the gazer in its zone mode (the zones are shown on
-- the map then).
function TG.zone_mode(player)
  if not holding(player) then return false end
  local st = TG.state(player)
  local weapon = weapon_of(st, player.force)
  return weapon == "gazer" and shot_of(st, weapon) == "watch"
end

function TG.update_all_huds()
  for _, player in pairs(game.connected_players) do
    if holding(player) or player.gui.screen.iosys_hud then TG.update_hud(player) end
  end
end

------------------------------------------------------------------------------------------------
-- Cycling weapon / ammo / quality
------------------------------------------------------------------------------------------------
local function cycle(i, n, dir) return ((i - 1 + dir) % n) + 1 end

-- A UI sound for this player only, when the choice really changed.
local CYCLE_SOUND = { weapon = "utility/switch_gun", ammo = "utility/switch_gun", density = "utility/rotated_small" }
local function cycle_sound(player, what)
  local path = CYCLE_SOUND[what]
  if path then player.play_sound({ path = path }) end
end

function TG.cycle(player, what, dir)
  if not holding(player) then return end
  local st = TG.state(player)
  local function choice()
    local w = weapon_of(st, player.force)
    return w .. ":" .. tostring(shot_of(st, w)) .. ":" .. tostring(density_index(st, w)) .. ":"
      .. tostring(BM.merge_of(player.index, U.surface_planet(player.surface))) .. ":" .. tostring(st.slinger_kind)
  end
  local before = choice()
  if what == "weapon" then
    -- skip weapons that are not researched yet
    -- (from the one shown: the chosen one may not be researched, weapon_of shows another then)
    local n = #S.WEAPONS
    local shown = weapon_of(st, player.force)
    local i = 1
    for k, w in ipairs(S.WEAPONS) do if w == shown then i = k end end
    for _ = 1, n do
      i = cycle(i, n, dir)
      if U.researched(player.force, tech_for(S.WEAPONS[i])) then break end
    end
    st.weapon = S.WEAPONS[i]
    -- (a beam stops when another weapon is chosen)
    if W.get(weapon_of(st, player.force)).kind ~= "beam" then BM.release(player) end
  elseif what == "density" and W.get(weapon_of(st, player.force)).kind == "beam" then
    -- (C.H.E.L.I.O.S. has no density: its cannons are merged with Ctrl + Shift + wheel)
  elseif what == "ammo" and W.get(weapon_of(st, player.force)).kind == "beam" then
    -- C.H.E.L.I.O.S.: the cannons merged into one beam (a beam held down takes them at once), up to as many as there
    -- are over the planet (without any: as many as make it wider)
    local most = S.CHELIOS.beam_wide_max
    local planet = U.surface_planet(player.surface)
    if planet then
      local n = 0
      for _, src in ipairs(BM.sources(player.force, planet)) do n = n + #src.cannons end
      if n > 0 then most = n end
    end
    -- (the wheel the other way round from the ammo list: up merges more)
    BM.set_merge(st, planet, math.max(1, math.min(most, math.min(most, BM.merge_of(player.index, planet)) - dir)))
    BM.rewiden(player)
  elseif what == "ammo" then
    W.get(weapon_of(st, player.force)).cycle_shot(st, player.force, dir, cycle)
  elseif what == "density" and W.get(weapon_of(st, player.force)).cycle_kind then
    -- (the Asteroid Slinger has no density: the kind of asteroid it drops)
    W.get(weapon_of(st, player.force)).cycle_kind(st, player, dir)
  elseif what == "density" then
    -- the chosen weapon's own; stops at the ends: wheel up is denser
    local w = weapon_of(st, player.force)
    st.densities = st.densities or {}
    st.densities[w] = math.max(1, math.min(#S.DENSITIES, density_index(st, w) + dir))
  end
  if choice() ~= before then cycle_sound(player, what) end
  TG.update_hud(player)
end

------------------------------------------------------------------------------------------------
-- Preview while dragging
------------------------------------------------------------------------------------------------
-- Preview objects are kept in pools and moved on each update instead of being drawn again.
-- st.preview: the pools and the text; st.preview_key: their surface and render mode.
local function pools(st)
  local p = st.preview
  if not (p and p.circles) then
    -- older saves kept a plain list of objects
    for _, obj in pairs(p or {}) do if type(obj) == "userdata" and obj.valid then obj.destroy() end end
    p = { circles = {}, fills = {}, lines = {}, texts = {} }
    st.preview = p
  end
  -- what was last written to each pooled object (only changes are written again)
  if not p.last_circles then p.last_circles, p.last_fills, p.last_lines = {}, {}, {} end
  return p
end

local function destroy_list(list)
  for i = #list, 1, -1 do
    local obj = list[i]
    if obj and obj.valid then obj.destroy() end
    list[i] = nil
  end
end

-- keep_sig: cleared by the preview itself while drawing (a warning, or a change of view), which
-- still counts as drawn for that area
function TG.clear_preview(player, keep_sig)
  BM.clear_preview(player)
  local st = storage.players[player.index]
  if not (st and st.preview) then return end
  local p = pools(st)
  for _, list in pairs(p) do destroy_list(list) end
  st.preview_key = nil
  st.preview_count = nil
  if not keep_sig then st.preview_sig, st.support_key = nil, nil end
end

-- The corner a drag began at: the one across from the cursor (where it is let go).
function TG.drag_start(area, cursor)
  local lt, rb = area.left_top, area.right_bottom
  if not cursor then return { x = lt.x, y = lt.y } end
  local x = math.abs(cursor.x - lt.x) < math.abs(cursor.x - rb.x) and rb.x or lt.x
  local y = math.abs(cursor.y - lt.y) < math.abs(cursor.y - rb.y) and rb.y or lt.y
  return { x = x, y = y }
end

-- right drag: whole area; shift + right drag: enemies only (needs the target analysis research)
-- Whether a selection is one spot (a click, or the button held without dragging).
local function is_point(area)
  return (area.right_bottom.x - area.left_top.x) < 1 and (area.right_bottom.y - area.left_top.y) < 1
end

local function mode_of(selection_mode)
  if selection_mode == defines.selection_mode.reverse_select then return "full" end
  if selection_mode == defines.selection_mode.alt_reverse_select then return "enemy" end
  return nil
end

-- Texts are drawn in the world and again on the map, so they show however the player looks.
local function draw_text_both(st, args)
  local texts = pools(st).texts
  texts[#texts + 1] = rendering.draw_text(args)
  args.render_mode = "chart"
  texts[#texts + 1] = rendering.draw_text(args)
end

-- Whether two values written to a render object are the same (numbers, or flat tables such as
-- colours and positions).
local function same(a, b)
  if a == b then return true end
  if type(a) ~= "table" or type(b) ~= "table" then return false end
  -- positions: only where they are (targets carry other fields too)
  if a.x ~= nil then return a.x == b.x and a.y == b.y end
  for k, v in pairs(a) do if b[k] ~= v then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

-- What may change on a pooled object; the rest stays as drawn.
local MOVABLE = { "color", "radius", "width", "target", "from", "to" }

-- Takes the next object of a pool (moving it) or draws a new one. last[n] keeps what was written
-- to it, so only the values that changed are written again.
local function pooled(list, last, n, draw, args)
  local obj = list[n]
  local now = {}
  for _, k in pairs(MOVABLE) do now[k] = args[k] end
  if obj and obj.valid then
    local prev = last[n]
    for _, k in pairs(MOVABLE) do
      local v = args[k]
      if v ~= nil and not (prev and same(prev[k], v)) then obj[k] = v end
    end
    last[n] = now
    return obj
  end
  list[n] = draw(args)
  last[n] = now
  return list[n]
end

local function trim(list, n)
  for i = #list, n + 1, -1 do
    local obj = list[i]
    if obj and obj.valid then obj.destroy() end
    list[i] = nil
  end
end

-- Preview colours: { bright edge, faint circle, hit area }, for shots that are ready or not.
local function preview_colors(weapon, kind, ready)
  if not ready then return { 0.85, 0.85, 0.85, 0.9 }, { 0.75, 0.75, 0.75, 0.2 }, { 0.25, 0.25, 0.25, 0.22 } end
  return W.get(weapon).preview_colors(kind)
end

-- Research the weapon needs for area orders (and the message when it is missing), or nil.
local function area_research_missing(force, weapon)
  local def = W.get(weapon)
  if def.area_tech and not U.researched(force, def.area_tech) then return def.area_msg end
  return nil
end

------------------------------------------------------------------------------------------------
-- Large drags
------------------------------------------------------------------------------------------------
-- While a drag goes on the game pays every tick for its whole rectangle (more the larger it is; Lua
-- cannot make it less). Past S.DRAG.big_side tiles the mod keeps the corner the drag began at and
-- begins the drag again at the cursor whenever it grows past S.DRAG.keep_side, so the game's
-- rectangle stays tiny; the mod draws the whole rectangle's edge itself, and the previews and the
-- orders use the whole area. The left button (one shot where it is let go) draws no rectangle: it
-- begins again past S.DRAG.point_side, as the beam does.
-- What the game does (tools/repro/a-iosys-repro-restart): a drag begun again while the button is
-- held goes on quietly (no end, no start for the old one), some ticks later in multiplayer, so the
-- drag let go may have begun at any spot sent. One begun again after the button is let go starts
-- and ends at once (a start, then an end the next tick): that end is left out.
local function corners(area)
  local lt, rb = area.left_top or area[1], area.right_bottom or area[2]
  return lt.x or lt[1], lt.y or lt[2], rb.x or rb[1], rb.y or rb[2]
end
local function near(a, b) return math.abs(a - b) < 1 end
local function box_of(ax, ay, bx, by)
  return { left_top = { x = math.min(ax, bx), y = math.min(ay, by) },
    right_bottom = { x = math.max(ax, bx), y = math.max(ay, by) } }
end
local function side_of(area)
  local x1, y1, x2, y2 = corners(area)
  return math.max(x2 - x1, y2 - y1)
end

local function drop_drag(st)
  local d = st.drag
  if not d then return end
  for _, o in pairs(d.box or {}) do if o.valid then o.destroy() end end
  st.drag = nil
end

-- A right drag and a shift + right drag are one drag: shift can go down or up while it goes on
-- (the game keeps the drag and changes its mode). Every other mode (the left button with shift,
-- or control and shift, too) is the left button.
local function right_drag(sm)
  return sm == defines.selection_mode.reverse_select or sm == defines.selection_mode.alt_reverse_select
end
local function same_drag(a, b) return a == b or (right_drag(a) and right_drag(b)) end
local function box_color(sm)
  return sm == defines.selection_mode.alt_reverse_select and { 1, 0.2, 0.15 } or { 1, 0.55, 0.1 }
end

-- the whole rectangle's edge, in the world and on the map, in the colour the game draws it in
local function draw_box(player, d, surface, area)
  if d.box and d.box[1].valid and d.box[2].valid then
    for _, o in ipairs(d.box) do o.left_top = area.left_top; o.right_bottom = area.right_bottom end
    return
  end
  local color = box_color(d.mode)
  d.box = {}
  for _, rm in ipairs({ "game", "chart" }) do
    d.box[#d.box + 1] = rendering.draw_rectangle({
      color = color, width = rm == "chart" and 3 or 4, filled = false,
      left_top = area.left_top, right_bottom = area.right_bottom,
      surface = surface, players = { player }, render_mode = rm,
    })
  end
end

-- A spot a drag was begun again at (by this file or by the beam): kept for S.DRAG.sent_ticks.
function TG.note_sent(st, x, y)
  local keep = {}
  for _, p in ipairs(st.drag_sent or {}) do
    if game.tick - p.tick <= S.DRAG.sent_ticks then keep[#keep + 1] = p end
  end
  keep[#keep + 1] = { x = x, y = y, tick = game.tick }
  st.drag_sent = keep
end

local function sent_at(st, x, y)
  for _, p in ipairs(st.drag_sent or {}) do
    if game.tick - p.tick <= S.DRAG.sent_ticks and near(x, p.x) and near(y, p.y) then return p end
  end
  return nil
end

-- Begins the drag again at the cursor, unless one sent is still on its way (until a drag from it
-- shows, a second at the most). w: the one sent last ({ x, y, tick }, nil when it showed).
-- Returns the one on its way now.
local function begin_again(player, st, w, cursor, sm)
  if w and game.tick - w.tick < S.DRAG.wait_ticks then return w end
  player.start_selection({ x = cursor.x, y = cursor.y }, sm)
  TG.note_sent(st, cursor.x, cursor.y)
  return { x = cursor.x, y = cursor.y, tick = game.tick }
end

-- The spot of the drag's start s among the spots it may have begun at (d.starts), or nil.
local function start_among(d, s)
  for _, p in ipairs(d.starts) do
    if near(s.x, p.x) and near(s.y, p.y) then return p end
  end
  return nil
end

-- Whether the kept corner belongs to this drag (area: the game's rectangle now); the spot it began
-- at is then marked as shown.
local function kept_for(st, area, cursor, sm, surface)
  local d = st.drag
  if not (d and cursor) then return nil end
  if not (same_drag(d.mode, sm) and d.surface == surface.index) then return nil end
  local p = start_among(d, TG.drag_start(area, cursor))
  if not p then return nil end
  if d.wait and near(p.x, d.wait.x) and near(p.y, d.wait.y) then d.wait = nil end
  return d
end

-- Whether a selection event is the start or the end of a drag begun again after the button was
-- let go (to be left out).
local function phantom(st)
  return st.drag_phantom ~= nil and game.tick - st.drag_phantom <= 2
end

-- A drag begins (on_player_start_selected_area): at a spot sent before the button was let go, it is
-- one begun again too late, which ends at once.
function TG.on_start(event)
  if event.item ~= S.DESIGNATOR then return end
  local player = game.get_player(event.player_index)
  if not (player and event.area) then return end
  local st = TG.state(player)
  local x1, y1 = corners(event.area)
  local p = sent_at(st, x1, y1)
  if p and st.drag_released and st.drag_released >= p.tick then
    st.drag_phantom = game.tick
    return
  end
  -- (the C.H.E.L.I.O.S. beam's drag begun again by the beam, in whatever mode shift or control made
  -- it: still the left button's)
  if p and BM.firing(player) then
    st.left_drag = true
    return
  end
  -- (a new drag: a kept corner left from one cancelled some other way goes)
  st.drag_phantom = nil
  st.left_cancel = nil
  drop_drag(st)
  st.point_wait = nil
  local sm = event.selection_mode
  st.left_drag = sm == defines.selection_mode.select or nil
  -- shift + left or control + shift + left does nothing: the drag is cleared at once
  if sm and not st.left_drag and not right_drag(sm) then TG.cancel_left(player, st) end
end

-- The left button's drag is cleared (shift or control went down while it was held, or it began
-- with them): no shot, the beam stops. Whatever comes of it before the clearing shows (a second at
-- the most: multiplayer latency), its end too, is left out.
function TG.cancel_left(player, st)
  player.clear_selection()
  st.left_drag = nil
  st.left_cancel = game.tick
  st.point_wait = nil
  TG.clear_preview(player)
  BM.release(player)
end

-- Whether what comes is of a left drag cleared (to be left out).
local function left_cancelled(st)
  return st.left_cancel ~= nil and game.tick - st.left_cancel <= S.DRAG.wait_ticks
end

-- A drag going on: the event to preview (the same one, or one with the whole area), nil when it
-- is a drag begun again too late. beam: the left button is the beam's own (scripts/beam.lua begins
-- it again).
function TG.big_drag(player, st, event, beam)
  if phantom(st) then return nil end
  local cursor = event.cursor_position
  local sm = event.selection_mode
  if not (cursor and event.area and event.surface and sm) then return event end
  local side = side_of(event.area)
  local s = TG.drag_start(event.area, cursor)
  if not right_drag(sm) then
    if beam then return event end
    local w = st.point_wait
    if w and near(s.x, w.x) and near(s.y, w.y) then w = nil end
    if side > S.DRAG.point_side then w = begin_again(player, st, w, cursor, sm) end
    st.point_wait = w
    return event
  end
  -- (every right drag's box is drawn here, the game's being clear: see prototypes/items.lua; past
  -- big_side the corner is kept and the drag begun again at the cursor)
  local d = kept_for(st, event.area, cursor, sm, event.surface)
  if not d then
    drop_drag(st)
    d = { ax = s.x, ay = s.y, mode = sm, surface = event.surface.index, starts = { { x = s.x, y = s.y } } }
    st.drag = d
  end
  if not d.big and side > S.DRAG.big_side then d.big = true end
  if d.mode ~= sm then
    -- (shift went down or up: the same drag, its edge in the new mode's colour)
    d.mode = sm
    for _, o in ipairs(d.box or {}) do if o.valid then o.color = box_color(sm) end end
  end
  if d.big and side > S.DRAG.keep_side then
    local w = begin_again(player, st, d.wait, cursor, sm)
    if w ~= d.wait then
      d.wait = w
      d.starts[#d.starts + 1] = { x = w.x, y = w.y }
      if #d.starts > 30 then table.remove(d.starts, 2) end -- (the first is where it began)
    end
  end
  if not d.big then
    draw_box(player, d, event.surface, event.area)
    return event
  end
  local area = box_of(d.ax, d.ay, cursor.x, cursor.y)
  draw_box(player, d, event.surface, area)
  local e = {}
  for k, v in pairs(event) do e[k] = v end
  e.area = area
  return e
end

-- A drag ended (let go or cancelled): nil when it is a drag begun again too late (to be left out),
-- else the event, with the whole area when the corner was kept. The kept corner is forgotten.
-- sm: the drag's selection mode (the end events do not carry it).
function TG.drag_end(event, sm)
  local player = game.get_player(event.player_index)
  if not player then return event end
  local st = TG.state(player)
  if phantom(st) then st.drag_phantom = nil; return nil end
  st.left_drag = nil
  if left_cancelled(st) then st.left_cancel = nil; return nil end
  st.drag_released = game.tick
  st.point_wait = nil
  local d, c
  local dd = st.drag
  if dd and same_drag(dd.mode, sm) and event.area and event.surface and dd.surface == event.surface.index then
    local x1, y1, x2, y2 = corners(event.area)
    if event.cursor_position then
      if kept_for(st, event.area, event.cursor_position, sm, event.surface) then d, c = dd, event.cursor_position end
    else
      -- (no cursor given: the corner across from the one it began at)
      for _, p in ipairs(dd.starts) do
        if (near(x1, p.x) or near(x2, p.x)) and (near(y1, p.y) or near(y2, p.y)) then
          d, c = dd, { x = near(x1, p.x) and x2 or x1, y = near(y1, p.y) and y2 or y1 }
          break
        end
      end
    end
  end
  drop_drag(st)
  if not (d and d.big) then return event end -- (never begun again: the game's area is the whole)
  local e = {}
  for k, v in pairs(event) do e[k] = v end
  e.cursor_position = { x = c.x, y = c.y }
  e.area = box_of(d.ax, d.ay, c.x, c.y)
  return e
end

-- How often the preview is redrawn: every 4 ticks, up to 10 when it has many circles.
local function preview_interval(st)
  local n = st.preview_count or 0
  if n <= 200 then return 4 end
  return math.min(10, 4 + math.floor(n / 200))
end

function TG.preview(event)
  if event.item ~= S.DESIGNATOR then return end
  local player = game.get_player(event.player_index)
  if not player then return end
  local st = TG.state(player)
  local beam = W.get(weapon_of(st, player.force)).kind == "beam"
  -- (a left drag cleared: what comes before the clearing shows is left out; shift or control going
  -- down while the left button is held clears it)
  if left_cancelled(st) then return end
  if st.left_drag and event.selection_mode ~= defines.selection_mode.select then
    -- (but the C.H.E.L.I.O.S. beam goes on: shift and control + shift + wheel merge its cannons while
    -- it is held; the drag's box in those modes is not drawn)
    if beam and BM.firing(player) then
      local pos = event.cursor_position
      if pos and BM.move(player, pos, event.selection_mode) then TG.note_sent(st, pos.x, pos.y) end
      return
    end
    TG.cancel_left(player, st)
    return
  end
  -- (a large drag: the whole area, the game's rectangle kept tiny)
  event = TG.big_drag(player, st, event, beam)
  if not event then return end -- (a drag begun again too late, ending at once)
  -- C.H.E.L.I.O.S.: the left button held moves the beam (every event, no preview to draw); a right
  -- drag shows the sweep's way or the enemies a hunt takes (drawn again only when the area changes,
  -- every 4 ticks at the most)
  if beam then
    if event.selection_mode == defines.selection_mode.select then
      local pos = event.cursor_position
      if BM.move(player, pos, event.selection_mode) then TG.note_sent(st, pos.x, pos.y) end
      return
    end
    local mode = mode_of(event.selection_mode)
    if not mode then return end
    BM.preview_follow(player, event.area)
    if st.preview_tick and game.tick - st.preview_tick < 4 then return end
    local a = event.area
    local sig = table.concat({ math.floor(a.left_top.x), math.floor(a.left_top.y), math.floor(a.right_bottom.x),
      math.floor(a.right_bottom.y), event.surface.index, mode,
      tostring(BM.merge_of(player.index, U.surface_planet(event.surface))) }, ",")
    if st.beam_preview_sig == sig and st.beam_preview_drawn and game.tick - st.beam_preview_drawn < 60 then return end
    st.preview_tick, st.beam_preview_sig, st.beam_preview_drawn = game.tick, sig, game.tick
    BM.preview(player, event.surface, a, mode, TG.drag_start(a, event.cursor_position))
    return
  end
  if st.preview_tick and game.tick - st.preview_tick < preview_interval(st) then return end
  local mode = mode_of(event.selection_mode)
  local surface = event.surface
  local weapon = weapon_of(st, player.force)
  -- the left button held: the shot fires where it is let go, and shows under the cursor until then
  local point = event.selection_mode == defines.selection_mode.select
  local cursor = event.cursor_position
  -- the same area, view and choices as last time: nothing to redraw (but at least once a second,
  -- for the ready count and moving enemies)
  local a0 = event.area
  local sig = table.concat({
    math.floor(a0.left_top.x * 4), math.floor(a0.left_top.y * 4), math.floor(a0.right_bottom.x * 4), math.floor(a0.right_bottom.y * 4),
    cursor and math.floor(cursor.x * 4) or "", cursor and math.floor(cursor.y * 4) or "",
    surface.index, tostring(mode), tostring(point), tostring(weapon), tostring(shot_of(st, weapon)), tostring(density_of(st, weapon)),
    tostring(TG.thunder_color_of(st)), tostring(player.render_mode), tostring(accel_on(st, player.force, weapon)),
  }, ",")
  if st.preview_sig == sig and st.preview_drawn and game.tick - st.preview_drawn < 60 then return end
  st.preview_tick = game.tick
  st.preview_sig, st.preview_drawn = sig, game.tick
  local planet = U.surface_planet(surface)
  -- a support weapon (the gazer): its own preview, on a right drag only. It covers whole chunks,
  -- so it is drawn again only when the chunks change (and once a second).
  local def = W.get(weapon)
  if def.kind == "support" then
    -- (its mode is its "shot"; the key is nil when this drag does nothing in that mode)
    local shot = shot_of(st, weapon)
    -- (a left click does what a right drag over that spot does: the 3 x 3 chunks around it, and
    -- that spot is where the cursor is now)
    local parea = event.area
    if point then
      mode = "full"
      if cursor then parea = { left_top = { x = cursor.x, y = cursor.y }, right_bottom = { x = cursor.x, y = cursor.y } } end
    end
    local pkey = mode and planet and def.preview_info and def.preview_key(parea, mode, shot)
    if not pkey then
      TG.clear_preview(player, true)
      return
    end
    local key = pkey .. "|" .. surface.index .. "|" .. tostring(player.render_mode)
    if st.support_key == key and st.support_drawn and game.tick - st.support_drawn < 60 then return end
    TG.clear_preview(player, true)
    st.support_key, st.support_drawn = key, game.tick
    -- a large area is drawn again less often (preview_interval: every 4 to 10 ticks)
    st.preview_count = def.preview_size and def.preview_size(parea, mode, shot) or nil
    local rect, rows, text, ok = def.preview_info(player.force, surface, planet, parea, mode, shot)
    local color = ok and { 0.45, 0.85, 1, 0.9 } or { 1, 0.3, 0.25, 0.9 }
    local texts = pools(st).texts
    -- exploring: chunks it lights (blue), chunks already in sight (grey), chunks left out for
    -- lack of gaze power (red). Zones: chunks it paints (green), chunks painted already (grey),
    -- chunks it erases (orange). Colours are premultiplied by their alpha.
    local FILL = {
      light = { 0.07, 0.17, 0.22, 0.22 }, seen = { 0.09, 0.09, 0.09, 0.16 }, short = { 0.24, 0.05, 0.04, 0.22 },
      paint = { 0.06, 0.2, 0.09, 0.22 }, have = { 0.09, 0.09, 0.09, 0.16 }, erase = { 0.26, 0.13, 0.02, 0.24 },
    }
    for _, rm in ipairs({ "game", "chart" }) do
      for _, row in ipairs(rows) do
        texts[#texts + 1] = rendering.draw_rectangle({
          color = FILL[row.state], filled = true,
          left_top = row.left_top, right_bottom = row.right_bottom,
          surface = surface, players = { player }, draw_on_ground = rm == "game" or nil, render_mode = rm,
        })
      end
      texts[#texts + 1] = rendering.draw_rectangle({
        color = color, width = rm == "chart" and 3 or 4, filled = false,
        left_top = rect.left_top, right_bottom = rect.right_bottom,
        surface = surface, players = { player }, draw_on_ground = rm == "game" or nil, render_mode = rm,
      })
    end
    draw_text_both(st, {
      text = text, color = ok and { 1, 1, 1 } or { 1, 0.3, 0.25 }, scale = 1.6, scale_with_zoom = true,
      target = { x = (rect.left_top.x + rect.right_bottom.x) / 2, y = rect.left_top.y - 0.5 },
      surface = surface, players = { player }, alignment = "center", vertical_alignment = "bottom",
    })
    return
  end
  local p = pools(st)
  destroy_list(p.texts)
  if point and planet then
    -- one shot where the button is held: its blast and its core, grey when nothing is ready
    TG.clear_preview(player, true)
    p = pools(st)
    local a0c = cursor and { x = cursor.x, y = cursor.y }
      or { x = (a0.left_top.x + a0.right_bottom.x) / 2, y = (a0.left_top.y + a0.right_bottom.y) / 2 }
    local ammo = shot_of(st, weapon)
    local radius = O.radius(weapon, ammo)
    local core = W.get(weapon).core_radius(ammo, radius)
    local ready = O.ready_count(player.force, planet, weapon, ammo)
    local can = ready > 0
    -- the induced acceleration on: twice the radii, grey too when the cores cannot give the charge
    local accel = accel_on(st, player.force, weapon)
    if accel then
      radius, core = radius * S.ACCEL.radius, core * S.ACCEL.radius
      can = can and (W.get("kinetic").accel_state(player.force, planet, ammo))
    end
    local edge, _, fill = preview_colors(weapon, TG.thunder_color_of(st), can)
    -- (its outer edge in the lightning's blue, the core as ever)
    local inner = edge
    if accel and can then edge = RT.ACCEL_EDGE end
    for _, rm in ipairs({ "game", "chart" }) do
      local chart = rm == "chart"
      local base = RT.base(surface, { player }, chart)
      if weapon == "thunder" then
        -- a broken ring (no filled centre: it deals the same all over its circle)
        RT.bolt(p.texts, base, a0c, radius, edge, chart)
      elseif weapon == "slinger" then
        -- its own mark, the rock in the colour of the asteroid that would fall (grey: none held)
        local sdef = W.get(weapon)
        local name = sdef.next_name and sdef.next_name(st, player, ammo)
        RT.rock(p.texts, base, a0c, radius, core, can and RT.ROCK_LINE or edge, can and RT.rock_color(S, name) or edge,
          S.AMMO[ammo].asteroid, chart)
      else
        p.texts[#p.texts + 1] = rendering.draw_circle({
          color = edge, radius = radius, width = chart and 3 or 4, filled = false, target = a0c,
          surface = surface, players = { player }, draw_on_ground = rm == "game" or nil, render_mode = rm,
        })
        p.texts[#p.texts + 1] = rendering.draw_circle({
          color = fill, radius = core, filled = true, target = a0c,
          surface = surface, players = { player }, draw_on_ground = rm == "game" or nil, render_mode = rm,
        })
        if weapon == "kinetic" then
          -- a crosshair; an accelerated rod: the band beyond its area where only its electricity goes
          RT.rod(p.texts, base, a0c, radius, core, edge, inner, chart)
          if accel then
            RT.dashed(p.texts, base, a0c, radius * S.ACCEL.band, can and RT.ACCEL_BAND or edge, chart)
          end
        end
      end
    end
    return
  end
  -- (the Asteroid Slinger strikes one spot only: no area to preview)
  if def.kind == "direct" then
    TG.clear_preview(player)
    return
  end
  if not mode or not planet
    or (mode == "enemy" and not U.researched(player.force, S.TECH_AREA))
    or area_research_missing(player.force, weapon) then
    TG.clear_preview(player)
    return
  end
  local ammo = shot_of(st, weapon)
  local a = event.area
  local top = { x = (a.left_top.x + a.right_bottom.x) / 2, y = a.left_top.y - 0.5 }
  local function warning_text(text)
    TG.clear_preview(player, true)
    draw_text_both(st, {
      text = text,
      color = { 1, 0.3, 0.25 }, scale = 1.6, scale_with_zoom = true,
      target = top, surface = surface, players = { player }, alignment = "center", vertical_alignment = "bottom",
    })
  end
  local function too_many_text(n) warning_text({ "iosys-msg.too-many-targets", n, TG.max_targets(player) }) end
  -- an area with too many grid cells: refused before looking at the map
  local cells, cell_limit = O.too_large(a, weapon, ammo, density_of(st, weapon))
  if cells then warning_text({ "iosys-msg.area-too-large", cells, cell_limit }); return end
  -- a whole-area order over the limit: no need to look at the map at all
  if mode == "full" then
    local cells = O.cell_count(a, weapon, ammo, density_of(st, weapon))
    if TG.too_many(player, cells) then too_many_text(cells); return end
  end
  st.scan_cache = st.scan_cache or {}
  local plan_opts = { exact = true, cache = st.scan_cache }
  local targets, skipped, _, hidden = O.plan(player.force, surface, a, weapon, ammo, mode, density_of(st, weapon), plan_opts)
  if TG.too_many(player, #targets) then too_many_text(#targets); return end
  local ready = O.ready_count(player.force, planet, weapon, ammo)
  local radius = O.radius(weapon, ammo)
  local core = W.get(weapon).core_radius(ammo, radius)

  -- only for the view the player is in (world or map); a change of view or surface starts afresh
  local chart = player.render_mode == defines.render_mode.chart
  local key = surface.index .. (chart and ":chart" or ":game")
  if st.preview_key ~= key then TG.clear_preview(player, true); p = pools(st); st.preview_key = key end
  local render_mode = chart and "chart" or "game"
  local players = { player }
  local limit = TG.max_targets(player)
  local n = math.min(#targets, (limit > 0 and math.min(limit, S.MAX_PREVIEW)) or S.MAX_PREVIEW)
  st.preview_count = n
  local kind = TG.thunder_color_of(st)

  -- the faint inner circles break up into dots when zoomed out on the map, so they are left out there
  local faint_n = chart and 0 or n
  -- (the thunderstrike has no filled centres, but on the map, where they are the only mark of each shot)
  local fill_n = (weapon == "thunder" and not chart) and 0 or n
  for i = 1, n do
    local t = targets[i]
    local edge, faint, fill = preview_colors(weapon, kind, i <= ready)
    if i <= faint_n then
      pooled(p.circles, p.last_circles, i, rendering.draw_circle, {
        color = faint, radius = radius, width = 2, filled = false, target = t,
        surface = surface, players = players, draw_on_ground = true, render_mode = render_mode,
      })
    end
    if i <= fill_n then
      pooled(p.fills, p.last_fills, i, rendering.draw_circle, {
        color = fill, radius = core, filled = true, target = t,
        surface = surface, players = players, draw_on_ground = true, render_mode = render_mode,
      })
    end
  end
  trim(p.circles, faint_n); trim(p.last_circles, faint_n)
  trim(p.fills, fill_n); trim(p.last_fills, fill_n)

  -- the outer edge of all the circles together, bright and thick (as short straight lines,
  -- whose width stays the same when zoomed out)
  local m = 0
  for _, sg in pairs(U.edge_segments(targets, n, radius, plan_opts.grid)) do
    m = m + 1
    pooled(p.lines, p.last_lines, m, rendering.draw_line, {
      color = (preview_colors(weapon, kind, sg.i <= ready)), width = 4,
      from = { x = sg[1], y = sg[2] }, to = { x = sg[3], y = sg[4] },
      surface = surface, players = players, draw_on_ground = true, render_mode = render_mode,
    })
  end
  trim(p.lines, m); trim(p.last_lines, m)

  -- above the top row of circles, growing upwards so it never covers them
  local text = { "", { "iosys-gui.preview", #targets, S.count_text(ready) } }
  if skipped > 0 then text[#text + 1] = { "iosys-gui.preview-skipped", skipped } end
  if hidden > 0 then text[#text + 1] = { "iosys-gui.preview-hidden" } end
  draw_text_both(st, {
    text = text,
    color = { 1, 1, 1 }, scale = 1.6, scale_with_zoom = true,
    target = { x = top.x, y = a.left_top.y - radius - 0.5 },
    surface = surface, players = players, alignment = "center", vertical_alignment = "bottom",
  })
end

------------------------------------------------------------------------------------------------
-- Selections
------------------------------------------------------------------------------------------------
-- Order results in the chat, unless the player turned them off.
local function report_print(player, msg)
  if U.player_setting(player, "iosys-chat-report", true) then player.print(msg, { skip = defines.print_skip.never }) end
end

local function fail(player, msg) player.create_local_flying_text({ text = msg, create_at_cursor = true }) end

-- Most targets one area order of this player may have (0 = no limit).
function TG.max_targets(player)
  return tonumber(U.player_setting(player, "iosys-max-targets", S.MAX_TARGETS)) or S.MAX_TARGETS
end

-- Area orders above the player's target limit are refused.
function TG.too_many(player, n)
  local limit = TG.max_targets(player)
  return limit > 0 and n > limit
end

local function reason_text(reason)
  return U.status_text("iosys-reason.", reason or "no-weapon")
end

local function report(player, order, fired, total, skipped_own, skipped_void)
  if not order then return end
  if order.cancelled and order.cancelled > 0 then
    if fired > 0 then
      report_print(player, { "iosys-msg.partly-cancelled", fired, order.cancelled, reason_text(order.status) })
    else
      report_print(player, { "iosys-msg.none-fired", order.cancelled, reason_text(order.status) })
    end
  elseif fired >= total then
    report_print(player, { "iosys-msg.fired", fired })
  elseif fired > 0 then
    report_print(player, { "iosys-msg.partly-fired", fired, total - fired, reason_text(order.status) })
  else
    report_print(player, { "iosys-msg.queued", total, reason_text(order.status) })
  end
  if skipped_own and skipped_own > 0 then report_print(player, { "iosys-msg.skipped-own", skipped_own }) end
  if skipped_void and skipped_void > 0 then report_print(player, { "iosys-msg.skipped-void", skipped_void }) end
end

local function common(event)
  if event.item ~= S.DESIGNATOR then return end
  local player = game.get_player(event.player_index)
  if not player then return end
  TG.clear_preview(player)
  local surface = event.surface
  local planet = U.surface_planet(surface)
  if not planet then fail(player, { "iosys-msg.not-planet" }); return end
  local st = TG.state(player)
  local weapon = weapon_of(st, player.force)
  if not U.researched(player.force, tech_for(weapon)) then fail(player, { "iosys-msg.not-researched" }); return end
  return player, surface, planet, st, weapon
end

-- The left button goes down with the designator in hand (the custom input tied to the game's
-- "select" control): the single shot's preview where the cursor is, as if a selection of one
-- spot had begun.
function TG.point_press(event)
  local player = game.get_player(event.player_index)
  if not (player and event.cursor_position) or event.in_gui then return end
  local stack = player.cursor_stack
  if not (stack and stack.valid_for_read and stack.name == S.DESIGNATOR) then return end
  local p = event.cursor_position
  -- C.H.E.L.I.O.S.: the beam begins where the button went down
  local st = TG.state(player)
  local weapon = weapon_of(st, player.force)
  if W.get(weapon).kind == "beam" then
    if U.researched(player.force, tech_for(weapon)) then
      BM.press(player, player.surface, p)
    else
      fail(player, { "iosys-msg.not-researched" })
    end
    return
  end
  TG.preview({
    item = S.DESIGNATOR, player_index = event.player_index, surface = player.surface,
    selection_mode = defines.selection_mode.select, cursor_position = p,
    area = { left_top = { x = p.x, y = p.y }, right_bottom = { x = p.x, y = p.y } },
  })
end

-- The Asteroid Slinger's huge asteroid: the first click draws the reservoir it would make and how
-- many of the force's buildings it would take; a second one within S.SLINGER.confirm_ticks and
-- confirm_distance tiles of it returns where to drop it (the first spot). Elsewhere: begins again.
-- (The drawings go by themselves: nothing runs meanwhile.)
local function forget_confirm(st)
  local c = st.slinger_confirm
  if c then for _, r in pairs(c.renders or {}) do if r.valid then r.destroy() end end end
  st.slinger_confirm = nil
end
TG.forget_confirm = forget_confirm

function TG.slinger_confirm(player, st, surface, target)
  local C = S.SLINGER
  local c = st.slinger_confirm
  if c and c.surface == surface.index and game.tick - c.tick <= C.confirm_ticks then
    local dx, dy = target.x - c.x, target.y - c.y
    if dx * dx + dy * dy <= C.confirm_distance * C.confirm_distance then
      forget_confirm(st)
      return { x = c.x, y = c.y }
    end
  end
  forget_confirm(st)
  local sdef = W.get("slinger")
  local r = sdef and sdef.confirm_radius and sdef.confirm_radius(st) or C.reservoir.radius
  -- the force's own buildings there (not ghosts or characters)
  local all = surface.count_entities_filtered({ position = target, radius = r, force = player.force })
  local not_built = surface.count_entities_filtered({ position = target, radius = r, force = player.force,
    type = { "entity-ghost", "tile-ghost", "character", "item-request-proxy", "deconstructible-tile-proxy" } })
  local renders = {}
  -- (as its warning will be -- the same mark -- and round it what the crater takes; heard and told
  -- in the chat too: user, 2026-12-15)
  local shot = sdef and sdef.shot(st)
  local a = shot and S.AMMO[shot]
  local lost = math.max(0, all - not_built)
  for _, rm in ipairs({ "game", "chart" }) do
    if a then
      RT.rock(renders, RT.base(surface, { player }, rm == "chart", C.confirm_ticks), target, a.outer_radius, a.core_radius,
        RT.ROCK_LINE, RT.rock_color(S, sdef.next_name and sdef.next_name(st, player, shot)), a.asteroid, rm == "chart")
    end
    renders[#renders + 1] = rendering.draw_circle({
      color = RT.ROCK_LINE, radius = r, width = rm == "chart" and 2 or 3, filled = false,
      target = target, surface = surface, players = { player }, draw_on_ground = rm == "game" or nil,
      render_mode = rm, time_to_live = C.confirm_ticks,
    })
    renders[#renders + 1] = rendering.draw_text({
      text = { "iosys-msg.slinger-confirm", lost },
      color = { 1, 0.45, 0.35 }, scale = 1.6, scale_with_zoom = true,
      target = { x = target.x, y = target.y - r - 1 }, surface = surface, players = { player },
      alignment = "center", vertical_alignment = "bottom", render_mode = rm, time_to_live = C.confirm_ticks,
    })
  end
  st.slinger_confirm = { surface = surface.index, x = target.x, y = target.y, tick = game.tick, renders = renders }
  player.play_sound({ path = "iosys-confirm-wait" })
  player.print({ "iosys-msg.slinger-confirm-wait", tostring(math.floor(C.confirm_ticks / 60 + 0.5)), lost },
    { skip = defines.print_skip.never, sound = defines.print_sound.never })
  return nil
end

-- The left button let go: one shot where the cursor is then (however far it was dragged).
function TG.on_select(event)
  if event.item ~= S.DESIGNATOR then return end
  event = TG.drag_end(event, defines.selection_mode.select)
  if not event then return end -- (the drag began again: the button is still down)
  do
    -- C.H.E.L.I.O.S.: letting go stops the beam
    local p = game.get_player(event.player_index)
    if p and W.get(weapon_of(TG.state(p), p.force)).kind == "beam" then
      if BM.old_drag_end(p, event.area) then return end -- (the drag began again: the button is still down)
      BM.release(p)
      TG.clear_preview(p)
      return
    end
  end
  if not event.cursor_position and not is_point(event.area) then
    -- (no cursor given and no single spot: nowhere to fire at)
    local p = game.get_player(event.player_index)
    if p then TG.clear_preview(p) end
    return
  end
  local player, surface, planet, st, weapon = common(event)
  if not player then return end
  TG.clear_preview(player)
  local a = event.area
  local target = event.cursor_position and { x = event.cursor_position.x, y = event.cursor_position.y }
    or { x = (a.left_top.x + a.right_bottom.x) / 2, y = (a.left_top.y + a.right_bottom.y) / 2 }
  local def = W.get(weapon)
  if def.kind == "support" then
    if def.on_point then def.on_point(player, surface, planet, target, shot_of(st, weapon)) end
    TG.update_hud(player)
    return
  end
  -- the Asteroid Slinger: one asteroid held over this planet dropped here (scripts/slinger.lua).
  -- A huge one only on a second click near the first (TG.slinger_confirm), where the first was.
  if def.kind == "direct" then
    local shot = shot_of(st, weapon)
    local a = S.AMMO[shot]
    if not U.generated(surface, target) and not G.make_ground(player.force, surface, planet, target) then
      fail(player, { "iosys-msg.skipped-void", 1 })
    else
      local msg = def.can_fire and def.can_fire(player, planet, shot, st)
      -- (a crater or reservoir, asked for twice: with the catalyst put in, scripts/slinger.lua)
      local twice = def.twice and def.twice(st, player, shot, surface, target)
      if msg and def.init_order and O.queue_allowed(player.force, player) then
        -- (none held: it waits in the queue for one, as an order of this one target)
        local at = target
        if twice then at = TG.slinger_confirm(player, st, surface, target) end
        if at then
          local order, fired = O.create(player.force, player, surface, planet, weapon, shot, nil, { { x = at.x, y = at.y } }, "single")
          -- (one caught in that moment: told by the weapon itself)
          if order and fired == 0 then report(player, order, fired, 1) end
        end
      elseif msg then
        fail(player, msg)
      else
        local at = target
        if twice then at = TG.slinger_confirm(player, st, surface, target) end
        if at then
          local done
          msg, done = def.on_point(player, surface, planet, at, shot, st)
          if msg then
            fail(player, msg)
          elseif done then
            -- (it goes through no order: told here, as an order's report is; heard: its dock's own
            -- sounds, scripts/slinger.lua)
            report_print(player, done)
          end
        end
      end
    end
    TG.update_hud(player)
    return
  end
  -- ground never made (far out of what was ever explored): only with L.U.M.E.N. lighting where
  -- strikes land, which asks for the ground now; otherwise nothing is fired (as an area strike
  -- leaves such targets out)
  if not U.generated(surface, target) and not G.make_ground(player.force, surface, planet, target) then
    fail(player, { "iosys-msg.skipped-void", 1 })
    return
  end
  -- The induced acceleration (S.ACCEL): this shot with the cores' charge, or not at all -- it does not
  -- wait in the queue and is not fired as a plain rod. Once it has fired it is off again, unless
  -- it was turned on to stay (a right click).
  target.aimed = true -- (a player's own shot: its warning is the weapon's reticle, scripts/reticle.lua)
  local accel = accel_on(st, player.force, weapon)
  if accel then
    local ok, why, have, need = W.get("kinetic").accel_state(player.force, planet, shot_of(st, weapon))
    if not ok then
      if why == "tech" then
        fail(player, { "iosys-msg.accel-needs-red" })
      else
        local msg = { "iosys-msg.accel-no-power", string.format("%.1f", math.floor(have / 1e8) / 10), string.format("%g", need / 1e9) }
        -- kept on, every single shot is held back until it is turned off: say how
        if st.accel_keep then msg = { "", msg, " ", { "iosys-msg.accel-off-hint" } } end
        fail(player, msg)
      end
      return
    end
    target.accel = true
  end
  local order, fired = O.create(player.force, player, surface, planet, weapon, shot_of(st, weapon), nil, { target }, "single", accel or nil)
  if accel and fired > 0 and not st.accel_keep then st.accel = nil end
  report(player, order, fired, 1)
  TG.update_hud(player)
end

local function area_order(event, mode)
  local player, surface, planet, st, weapon = common(event)
  if not player then return end
  TG.clear_preview(player)
  -- (the induced acceleration is for single shots: an area is struck with plain rods, and it stays on)
  if accel_on(st, player.force, weapon) then fail(player, { "iosys-msg.accel-not-area" }) end
  -- a support weapon (the gazer): what the drag does depends on its mode (its "shot")
  local def = W.get(weapon)
  if def.kind == "beam" then
    -- C.H.E.L.I.O.S.: a sweep (whole area) or a hunt (enemies only), going on by itself
    if mode == "enemy" and not U.researched(player.force, S.TECH_AREA) then fail(player, { "iosys-msg.area-not-researched" }); return end
    local task, why, n = BM.order(player, surface, planet, event.area, mode, TG.drag_start(event.area, event.cursor_position))
    if not task then fail(player, { "iosys-msg." .. why, n }) end
    TG.update_hud(player)
    return
  end
  if def.kind == "support" then
    if def.on_area then def.on_area(player, surface, planet, event.area, mode, shot_of(st, weapon)) end
    TG.update_hud(player)
    return
  end
  if def.kind == "direct" then fail(player, { "iosys-msg.slinger-single-only" }); return end
  if mode == "enemy" and not U.researched(player.force, S.TECH_AREA) then fail(player, { "iosys-msg.area-not-researched" }); return end
  local missing = area_research_missing(player.force, weapon)
  if missing then fail(player, { missing }); return end
  local targets, skipped_own, skipped_void, hidden
  local all_hidden = false
  if is_point(event.area) then
    local p = event.cursor_position or event.area.left_top
    -- ground never made: only with L.U.M.E.N. lighting where strikes land, which asks for it now;
    -- otherwise nothing is fired (as an area strike leaves such targets out)
    if not U.generated(surface, p) and not G.make_ground(player.force, surface, planet, p) then
      fail(player, { "iosys-msg.skipped-void", 1 })
      return
    end
    targets, skipped_own, skipped_void = { p }, 0, 0
  else
    local cells, limit = O.too_large(event.area, weapon, shot_of(st, weapon), density_of(st, weapon))
    if cells then
      fail(player, { "iosys-msg.area-too-large", cells, limit })
      return
    end
    -- enemies only: L.U.M.E.N. first lights the hidden part of the area (the force's lighting checkbox)
    local seen = mode == "enemy" and G.light_strike(player.force, surface, planet, event.area, player) or nil
    targets, skipped_own, skipped_void, hidden = O.plan(player.force, surface, event.area, weapon, shot_of(st, weapon), mode, density_of(st, weapon), { seen = seen })
    all_hidden = hidden > 0 and hidden == O.cell_count(event.area, weapon, shot_of(st, weapon), density_of(st, weapon))
  end
  if TG.too_many(player, #targets) then
    fail(player, { "iosys-msg.too-many-targets", #targets, TG.max_targets(player) })
    return
  end
  if #targets == 0 then
    -- an enemy-only strike over ground the force does not see now: no enemies can be found there
    fail(player, { all_hidden and "iosys-msg.no-visible" or "iosys-msg.no-targets" })
    if skipped_own > 0 then report_print(player, { "iosys-msg.skipped-own", skipped_own }) end
    return
  end
  local order, fired = O.create(player.force, player, surface, planet, weapon, shot_of(st, weapon), nil, targets, mode)
  report(player, order, fired, #targets, skipped_own, skipped_void)
  TG.update_hud(player)
end

-- The left button let go while it held the C.H.E.L.I.O.S. beam with control down (the game made its
-- drag a right one): the beam stops, no area strike. True when it was.
local function hold_let_go(event, sm)
  local player = game.get_player(event.player_index)
  if not (player and TG.state(player).left_drag and BM.firing(player)) then return false end
  if BM.old_drag_end(player, event.area) then return true end -- (the drag began again: still held)
  TG.drag_end(event, sm)
  BM.release(player)
  TG.clear_preview(player)
  return true
end

function TG.on_reverse_select(event)
  if event.item ~= S.DESIGNATOR then return end
  if hold_let_go(event, defines.selection_mode.reverse_select) then return end
  event = TG.drag_end(event, defines.selection_mode.reverse_select)
  if event then area_order(event, "full") end
end
function TG.on_alt_reverse_select(event)
  if event.item ~= S.DESIGNATOR then return end
  if hold_let_go(event, defines.selection_mode.alt_reverse_select) then return end
  event = TG.drag_end(event, defines.selection_mode.alt_reverse_select)
  if event then area_order(event, "enemy") end
end

-- Shift + left or control + shift + left let go: nothing (such a drag is cleared when it begins or
-- when they go down; this comes when it was not, as with the drag preview setting off).
function TG.on_alt_select(event)
  if event.item ~= S.DESIGNATOR then return end
  TG.drag_end(event, event.selection_mode)
  local player = game.get_player(event.player_index)
  if player then
    TG.clear_preview(player)
    BM.release(player)
  end
end

------------------------------------------------------------------------------------------------
-- Shortcut availability (the orbital weapons research unlocks it)
------------------------------------------------------------------------------------------------
local function unlocked(force)
  return U.researched(force, S.TECH_BASE)
end

-- Shortcut / hotkey: puts the designator in hand, or puts it away if it is already there.
function TG.give_designator(player)
  if holding(player) then
    player.clear_cursor()
    return
  end
  if not unlocked(player.force) then
    player.create_local_flying_text({ text = { "iosys-msg.not-researched" }, create_at_cursor = true })
    return
  end
  if player.clear_cursor() and player.cursor_stack then
    player.cursor_stack.set_stack({ name = S.DESIGNATOR, count = 1 })
    player.play_sound({ path = "iosys-designator-pick" })
  end
end

function TG.update_shortcut(player)
  local f = player.force
  player.set_shortcut_available(S.SHORTCUT, U.researched(f, S.TECH_BASE))
end

return TG
