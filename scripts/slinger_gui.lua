-- Asteroid Slinger: the panel beside an asteroid grappler's window (step 4, docs/asteroid-slinger.md):
-- its dock (or why there is none), catching on or off, the smallest size caught (the same for the
-- whole dock, scripts/slinger.lua "Settings"), and what the dock holds. The wires are the game's own
-- (its enable condition, in the game's window). Made when the window opens, filled again when
-- something of its platform's docks changes (SL.on_changed): nothing runs otherwise.
local S = require("shared")
local SL = require("scripts.slinger")
local flib_gui = require("__flib__.gui")

local SG = {}
local PANEL = "iosys_grappler_panel"
local handlers = {}

-- The grappler whose window a player has open, or nil.
local function opened(player)
  if player.opened_gui_type ~= defines.gui_type.entity then return nil end
  local e = player.opened
  if e and e.valid and e.name == S.GRAPPLER then return e end
  return nil
end

local function grappler_of(player, element)
  local e = opened(player)
  if e and e.unit_number == element.tags.unit then return e end
  return nil
end

-- The sizes to choose from: medium up, big up, and huge only once researched (or chosen already).
local function choices(force, min)
  local list = { "medium", "big" }
  if SL.max_size(force) == "huge" or min == "huge" then list[#list + 1] = "huge" end
  return list
end

handlers.switch = function(e)
  local player = game.get_player(e.player_index)
  local g = player and grappler_of(player, e.element)
  if not g then return end
  local s = SL.setting(g.unit_number)
  s.on = e.element.switch_state == "right"
  SL.set(g, s)
end

handlers.size = function(e)
  local player = game.get_player(e.player_index)
  local g = player and grappler_of(player, e.element)
  if not g then return end
  local s = SL.setting(g.unit_number)
  local list = choices(g.force, s.min)
  s.min = list[e.element.selected_index] or s.min
  SL.set(g, s)
end

-- What it shows, filled again on any change.
local function fill(frame, entity)
  local box = frame.inner and frame.inner.box
  if not box then return end
  local dock = SL.dock_of(entity)
  frame.inner.bar.dock.caption = dock and { "iosys-gui.slinger-dock", { "iosys-gui.slinger-size-" .. dock.size }, #dock.members }
    or { "iosys-gui.grappler-no-dock" }
  local s = SL.setting(entity.unit_number)
  box.catch.switch.switch_state = s.on and "right" or "left"
  local list = choices(entity.force, s.min)
  local items, selected = {}, 1
  for i, size in ipairs(list) do
    items[i] = { "iosys-gui.grappler-min-" .. size }
    if size == s.min then selected = i end
  end
  box.size.choose.items = items
  box.size.choose.selected_index = selected
  local h = dock and dock.held
  box.held.caption = h and { "iosys-gui.grappler-held", "[entity=" .. h.asteroid .. "]", { "entity-name." .. h.asteroid } }
    or { "iosys-gui.grappler-held-none" }
end

-- (from on_gui_opened)
function SG.open_panel(player, entity)
  local old = player.gui.relative[PANEL]
  if old then old.destroy() end
  local unit = entity.unit_number
  local frame = player.gui.relative.add({
    type = "frame", name = PANEL, direction = "vertical", caption = { "iosys-gui.grappler-title" },
    anchor = { gui = defines.relative_gui_type.assembling_machine_gui, position = defines.relative_gui_position.right, name = entity.name },
    tags = { unit = unit },
  })
  local inner = frame.add({ type = "frame", name = "inner", style = "inside_shallow_frame", direction = "vertical" })
  local bar = inner.add({ type = "frame", name = "bar", style = "subheader_frame" })
  bar.style.horizontally_stretchable = true
  bar.add({ type = "label", name = "dock", style = "subheader_caption_label" })
  local box = inner.add({ type = "flow", name = "box", direction = "vertical" })
  box.style.padding = { 8, 12, 10, 12 }
  box.style.vertical_spacing = 8
  local catch = box.add({ type = "flow", name = "catch", direction = "horizontal" })
  catch.style.vertical_align = "center"
  catch.style.horizontal_spacing = 8
  catch.add({ type = "label", caption = { "iosys-gui.grappler-catch" }, tooltip = { "iosys-gui.grappler-catch-tip" } })
  flib_gui.add(catch, {
    type = "switch", name = "switch", allow_none_state = false,
    left_label_caption = { "iosys-gui.grappler-off" }, right_label_caption = { "iosys-gui.grappler-on" },
    tooltip = { "iosys-gui.grappler-catch-tip" }, tags = { unit = unit },
    handler = { [defines.events.on_gui_switch_state_changed] = handlers.switch },
  })
  local size = box.add({ type = "flow", name = "size", direction = "horizontal" })
  size.style.vertical_align = "center"
  size.style.horizontal_spacing = 8
  size.add({ type = "label", caption = { "iosys-gui.grappler-min" }, tooltip = { "iosys-gui.grappler-min-tip" } })
  flib_gui.add(size, {
    type = "drop-down", name = "choose", items = { "" }, selected_index = 1, tags = { unit = unit },
    tooltip = { "iosys-gui.grappler-min-tip" }, style_mods = { width = 140 },
    handler = { [defines.events.on_gui_selection_state_changed] = handlers.size },
  })
  box.add({ type = "label", name = "held" })
  fill(frame, entity)
end

-- Something of a platform's docks changed (built, caught, set): the panels open on it filled again.
function SG.refresh(si)
  for _, player in pairs(game.connected_players) do
    local frame = player.gui.relative[PANEL]
    local e = frame and opened(player)
    if e and e.unit_number == frame.tags.unit and (not si or e.surface_index == si) then
      fill(frame, e)
    end
  end
end

flib_gui.add_handlers(handlers, nil, "iosys_grappler")

return SG
