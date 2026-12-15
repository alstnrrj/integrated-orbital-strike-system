-- Asteroid Slinger: the panel beside an asteroid grappler's window (step 4, docs/asteroid-slinger.md):
-- its dock (or why there is none), the sizes caught (a box each) and the kinds (slots as the
-- collector's filter: those chosen and one empty, each kind shown as its smallest asteroid; none:
-- every kind), the same for the whole dock
-- (scripts/slinger.lua "Settings"), and what the dock holds. Stopping it is the game's own (its
-- enable condition, in the game's window). Made when the window opens, filled again when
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

-- The largest size its dock holds (rank; no dock: what the force can).
local function can_of(entity, dock)
  if dock then return SL.size_rank(dock.size) end
  return SL.size_rank(SL.max_size(entity.force))
end

handlers.discard = function(e)
  local player = game.get_player(e.player_index)
  local g = player and grappler_of(player, e.element)
  if g then SL.discard(g) end
end

handlers.size = function(e)
  local player = game.get_player(e.player_index)
  local g = player and grappler_of(player, e.element)
  if not g then return end
  local s = SL.setting(g.unit_number)
  s.sizes[e.element.tags.size] = e.element.state
  SL.set(g, s)
end

-- A kind put in or taken out of a slot: the kinds of all its slots (one chosen twice taken out), and
-- the slots drawn again.
handlers.kind = function(e)
  local player = game.get_player(e.player_index)
  local g = player and grappler_of(player, e.element)
  if not g then return end
  local kinds, seen = {}, {}
  for _, slot in ipairs(e.element.parent.children) do
    local name = slot.elem_value
    local k = name and SL.kind_of(name)
    if k and SL.kind_rep(k) and not seen[k] then
      seen[k] = true
      kinds[#kinds + 1] = k
    end
  end
  local s = SL.setting(g.unit_number)
  s.kinds = kinds
  SL.set(g, s)
  SG.refresh(g.surface_index)
end

-- Its kind slots: one for each kind chosen and one empty (none when every kind is in).
local function draw_slots(slots, unit, kinds)
  slots.clear()
  local reps = {}
  for _, k in ipairs(SL.kind_choices()) do reps[#reps + 1] = SL.kind_rep(k) end
  local n = math.min(#kinds + 1, #reps)
  for i = 1, n do
    local _, b = flib_gui.add(slots, { -- (flib returns its table of named elements, then the element)
      type = "choose-elem-button", elem_type = "entity", style = "slot_button", tags = { unit = unit },
      elem_filters = { { filter = "name", name = reps } },
      handler = { [defines.events.on_gui_elem_changed] = handlers.kind },
    })
    b.elem_value = kinds[i] and SL.kind_rep(kinds[i]) or nil
  end
end

-- What it shows, filled again on any change.
local function fill(frame, entity)
  local box = frame.inner and frame.inner.box
  if not (box and box.sizes and box.kinds) then return end -- (a panel of an older version: made again when opened)
  local dock = SL.dock_of(entity)
  frame.inner.bar.dock.caption = dock and dock.box and SL.dock_caption(dock)
    or (SL.floor_blocked(entity) and { "iosys-gui.grappler-dock-floor" } or { "iosys-gui.grappler-no-dock" })
  local s = SL.setting(entity.unit_number)
  local can, any = can_of(entity, dock), false
  for _, b in ipairs(box.sizes.children) do
    local size = b.tags and b.tags.size
    if size then
      b.state = s.sizes[size] == true
      b.enabled = SL.size_rank(size) <= can
      b.tooltip = b.enabled and { "iosys-gui.grappler-min-tip" } or { "iosys-gui.grappler-size-cant" }
      any = any or (b.state and b.enabled)
    end
  end
  box.nosize.visible = not any
  draw_slots(box.kinds.slots, entity.unit_number, s.kinds)
  local h = dock and dock.held
  box.heldrow.held.caption = h and { "iosys-gui.grappler-held", "[entity=" .. h.asteroid .. "]", { "entity-name." .. h.asteroid } }
    or { "iosys-gui.grappler-held-none" }
  box.heldrow.discard.visible = h ~= nil
  -- (the catalyst its dock is charged with: once researched)
  if box.catalyst then
    box.catalyst.visible = prototypes.technology[S.TECH_CATALYST] ~= nil and entity.force.technologies[S.TECH_CATALYST].researched
    -- (its dock's; one of no dock: what is in its own box)
    local docked = dock and dock.box and not dock.test
    box.catalyst.caption = { "iosys-gui.grappler-catalyst", "[item=" .. S.CATALYST .. "]",
      tostring(docked and SL.catalyst_of(dock) or SL.catalyst_in(entity)),
      tostring(docked and SL.catalyst_cap(dock) or S.SLINGER.catalyst.box) }
  end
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
  local sizes = box.add({ type = "flow", name = "sizes", direction = "horizontal" })
  sizes.style.vertical_align = "center"
  sizes.style.horizontal_spacing = 8
  local label = sizes.add({ type = "label", caption = { "iosys-gui.grappler-min" }, tooltip = { "iosys-gui.grappler-min-tip" } })
  label.style.minimal_width = 70 -- (as wide as its words: cut short at 70; user, 2026-12-10)
  for _, size in ipairs(S.SLINGER.sizes) do
    flib_gui.add(sizes, {
      type = "checkbox", state = true, caption = { "iosys-gui.slinger-size-" .. size }, tags = { unit = unit, size = size },
      handler = { [defines.events.on_gui_checked_state_changed] = handlers.size },
    })
  end
  local nosize = box.add({ type = "label", name = "nosize", caption = { "iosys-gui.grappler-size-none" } })
  nosize.style.font_color = { 1, 0.4, 0.3 }
  local kinds = box.add({ type = "flow", name = "kinds", direction = "horizontal" })
  kinds.style.vertical_align = "center"
  kinds.style.horizontal_spacing = 8
  label = kinds.add({ type = "label", caption = { "", { "iosys-gui.grappler-kinds" }, " [img=info]" },
    tooltip = { "iosys-gui.grappler-kinds-tip" } })
  label.style.minimal_width = 70 -- (as wide as its words: cut short at 70; user, 2026-12-10)
  local slots = kinds.add({ type = "flow", name = "slots", direction = "horizontal" })
  slots.style.horizontal_spacing = 0
  kinds.visible = SL.kind_choices()[1] ~= nil
  local heldrow = box.add({ type = "flow", name = "heldrow", direction = "horizontal" })
  heldrow.style.vertical_align = "center"
  heldrow.style.horizontal_spacing = 8
  heldrow.add({ type = "label", name = "held" })
  box.add({ type = "label", name = "catalyst", visible = false })
  flib_gui.add(heldrow, {
    type = "button", name = "discard", style = "red_button", caption = { "iosys-gui.grappler-discard" },
    tooltip = { "iosys-gui.grappler-discard-tip" }, tags = { unit = unit }, style_mods = { height = 28, minimal_width = 0 },
    handler = { [defines.events.on_gui_click] = handlers.discard },
  })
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

------------------------------------------------------------------------------------------------
-- The test grappler's panel (map editor only): the asteroid it holds, one button each, a row for
-- each size, the chosen one pressed in. Filled again with the others (SG.refresh).
------------------------------------------------------------------------------------------------
local TEST_PANEL = "iosys_grappler_test_panel"

local function opened_test(player)
  if player.opened_gui_type ~= defines.gui_type.entity then return nil end
  local e = player.opened
  if e and e.valid and e.name == S.INF_GRAPPLER then return e end
  return nil
end

handlers.test_pick = function(e)
  local player = game.get_player(e.player_index)
  local g = player and opened_test(player)
  if not (g and g.unit_number == e.element.tags.unit) then return end
  SL.set_test(g, e.element.tags.asteroid)
end

local function fill_test(frame, entity)
  local on = {}
  local icons = ""
  for _, name in ipairs(SL.test_asteroids(entity.unit_number)) do
    on[name] = true
    icons = icons .. "[entity=" .. name .. "]"
  end
  for _, row in pairs(frame.inner.box.children) do
    for _, b in pairs(row.children) do
      if b.tags and b.tags.asteroid then b.toggled = on[b.tags.asteroid] == true end
    end
  end
  -- (as many as chosen: their icons, in the order chosen -- the last is the one drawn)
  frame.inner.box.held.caption = icons ~= "" and { "iosys-gui.grappler-held", icons, "" } or { "iosys-gui.grappler-held-none" }
end

function SG.open_test(player, entity)
  local old = player.gui.relative[TEST_PANEL]
  if old then old.destroy() end
  local unit = entity.unit_number
  local frame = player.gui.relative.add({
    type = "frame", name = TEST_PANEL, direction = "vertical", caption = { "iosys-gui.grappler-test-title" },
    anchor = { gui = defines.relative_gui_type.assembling_machine_gui, position = defines.relative_gui_position.right, name = entity.name },
    tags = { unit = unit },
  })
  local inner = frame.add({ type = "frame", name = "inner", style = "inside_shallow_frame", direction = "vertical" })
  local box = inner.add({ type = "flow", name = "box", direction = "vertical" })
  box.style.padding = { 8, 12, 10, 12 }
  box.style.vertical_spacing = 8
  box.add({ type = "label", caption = { "iosys-gui.grappler-test-pick" } })
  -- (a row for each size, its asteroids as buttons)
  local rows = {}
  for _, name in ipairs(SL.test_choices()) do
    local size = SL.size_of(name)
    local row = rows[size]
    if not row then
      row = box.add({ type = "flow", name = "row_" .. size, direction = "horizontal" })
      row.style.vertical_align = "center"
      local label = row.add({ type = "label", caption = { "iosys-gui.slinger-size-" .. size } })
      label.style.width = 50
      rows[size] = row
    end
    flib_gui.add(row, {
      type = "sprite-button", style = "slot_button", sprite = "entity/" .. name, tooltip = { "entity-name." .. name },
      tags = { unit = unit, asteroid = name },
      handler = { [defines.events.on_gui_click] = handlers.test_pick },
    })
  end
  box.add({ type = "label", name = "held" })
  fill_test(frame, entity)
end

local refresh_docks = SG.refresh
function SG.refresh(si)
  refresh_docks(si)
  for _, player in pairs(game.connected_players) do
    local frame = player.gui.relative[TEST_PANEL]
    local e = frame and opened_test(player)
    if e and e.unit_number == frame.tags.unit and (not si or e.surface_index == si) then fill_test(frame, e) end
  end
end

flib_gui.add_handlers(handlers, nil, "iosys_grappler")

return SG
