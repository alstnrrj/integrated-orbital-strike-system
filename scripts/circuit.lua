-- Circuit outputs: the bombarder (its contents plus a "ready" signal, on the wires chosen in the
-- panel beside its window) and the alt-mode texts.
local flib_gui = require("__flib__.gui")
local S = require("shared")
local K = require("scripts.kinetic")
local T = require("scripts.thunder")
local U = require("scripts.util")
local R = require("scripts.registry")
local G = require("scripts.gazer")

local CI = {}

local READY = "iosys-signal-ready" -- (the signal a bombarder sends while it is ready)
local WIRES = { red = defines.wire_connector_id.circuit_red, green = defines.wire_connector_id.circuit_green }

-- The bombarder's hidden combinator wired to it on the wires chosen for the ready signal
-- (b.ready_wires, { red = true, green = true }; none for a new one). b.signal_wired: the wires it is
-- on now. (A bombarder from before 2.0.0 had it on both: kept so, CI.migrate.)
function CI.wire_ready(b)
  local cc, e = b.signal, b.entity
  if not (cc and cc.valid and e.valid) then return end
  b.signal_wired = b.signal_wired or {}
  for color, id in pairs(WIRES) do
    local want = b.ready_wires ~= nil and b.ready_wires[color] == true
    if want ~= (b.signal_wired[color] == true) then
      local x, y = e.get_wire_connector(id, true), cc.get_wire_connector(id, true)
      if x and y then
        if want then x.connect_to(y, false, defines.wire_origin.script) else x.disconnect_from(y, defines.wire_origin.script) end
        b.signal_wired[color] = want or nil
      end
    end
  end
end

-- A bombarder of a save from before 2.0.0: its signal on both wires, as it was.
function CI.migrate(b)
  if b.signal and not b.signal_wired then
    b.signal_wired = { red = true, green = true }
    b.ready_wires = b.ready_wires or { red = true, green = true }
  end
end

-- bombarder status text sits inside the building, low in the middle
local BOMBARDER_TEXT = { offset = { 0, 1.6 }, alignment = "center" }
local PLACE = 5 -- bumped when the placement or look changes, so older texts are drawn again

-- (st: its K.status when already known)
function CI.bombarder_text(b, st)
  local dot, text = K.state(b, st)
  return { "", dot, " ", text }
end

-- "● Ready · 180/180 bolts", "● Charging 72% · 129/180 bolts", "● No coils"
function CI.core_text(c)
  local dot, text, pct = T.state(c)
  if pct then text = { "iosys-gui.state-charging-pct", pct } end
  local st = T.status(c)
  if st == "moving" or st == "no-coils" or st == "disabled" then return { "", dot, " ", text } end
  if T.endless(c) then return { "iosys-gui.alt-inf", dot, text } end
  if dot == T.DOT.red then return { "", dot, " ", text } end
  return { "iosys-gui.alt-bolts", dot, text, T.stored_bolts(c), T.max_bolts(c) }
end

-- The core's status line in its tooltip: the same state as its info window and alt-mode text
-- (written when it changes; the game's own "working" said otherwise).
local DIODE = { [T.DOT.green] = "green", [T.DOT.yellow] = "yellow", [T.DOT.red] = "red" }
-- Stopped by its circuit condition: the game's own line, as for any building.
function CI.core_status(c)
  if T.status(c) == "disabled" then
    if c.status_key ~= "disabled" then c.status_key = "disabled"; c.entity.custom_status = nil end
    return
  end
  local dot, text, pct = T.state(c)
  if pct then text = { "iosys-gui.state-charging-pct", pct } end
  local key = (DIODE[dot] or "red") .. ":" .. (text[1] or "") .. ":" .. tostring(pct)
  if c.status_key == key then return end
  c.status_key = key
  c.entity.custom_status = { diode = defines.entity_status_diode[DIODE[dot] or "red"], label = text }
end

-- The bombarder's status line in its tooltip: the same state as its alt-mode text (the game's own
-- turret status said otherwise). Written when it changes.
-- Stopped by its circuit condition: the game's own line, as for any building.
function CI.bombarder_status(b, st)
  st = st or K.status(b)
  if st == "disabled" then
    if b.status_key ~= "disabled" then b.status_key = "disabled"; b.entity.custom_status = nil end
    return
  end
  local dot, text = K.state(b, st)
  local key = (DIODE[dot] or "red") .. ":" .. (text[1] or "") .. ":" .. tostring(text[2])
  if b.status_key == key then return end
  b.status_key = key
  b.entity.custom_status = { diode = defines.entity_status_diode[DIODE[dot] or "red"], label = text }
end

function CI.on_bombarder_created(b)
  local e = b.entity
  CI.alt_text(b, BOMBARDER_TEXT)
  if b.infinite then return end -- the test bombarders have no circuit connection
  local cc = e.surface.create_entity({ name = S.BOMBARDER_SIGNAL, position = e.position, force = e.force })
  if not cc then return end
  cc.destructible = false
  cc.operable = false
  b.signal = cc
  b.signal_wired = {} -- (not wired: the ready signal is off until chosen in the panel)
end

function CI.on_core_created(c)
  CI.alt_text(c)
end

-- gazer text sits above it
local GAZER_TEXT = { offset = { 0, -S.GAZER_CFG.half - 0.6 }, alignment = "center" }

-- "● Ready · Gaze [30/45]", "● No power", "● No radar", "● Moving"
function CI.gazer_text(g)
  local e = g.entity
  if not U.orbit_planet(e.surface) then return { "", T.DOT.red, " ", { "iosys-gui.state-moving" } } end
  if g.infinite then return { "", T.DOT.green, " ", { "iosys-gui.state-ready" }, " · ", G.test_text(g) } end
  if not g.on then return { "", T.DOT.red, " ", { "iosys-msg.gazer-no-power" } } end
  if (g.radars or 0) == 0 then return { "", T.DOT.red, " ", { "iosys-msg.gazer-no-radar" } } end
  return { "", T.DOT.green, " ", { "iosys-gui.state-ready" }, " · ",
    { "iosys-gui.gazer-alt", math.floor((g.gaze or 0) + 1e-6), math.floor((g.max or g.cap or 0) + 1e-6) } }
end

function CI.on_gazer_created(g)
  G.update(g, game.tick)
  CI.alt_text(g, GAZER_TEXT)
end

-- Alt-mode text over the core (above it) or a bombarder (inside it, low in the middle).
function CI.alt_text(c, place)
  local e = c.entity
  if c.alt_text and c.alt_text.valid then
    if c.alt_text_place == PLACE then return c.alt_text end
    c.alt_text.destroy() -- older placement or look
  end
  c.alt_text = rendering.draw_text({
    text = "", surface = e.surface, target = { entity = e, offset = place and place.offset or { 0, -3.4 } },
    color = { 1, 0.902, 0.753 }, scale = 1.1, alignment = place and place.alignment or "center", vertical_alignment = "middle",
    only_in_alt_mode = true, use_rich_text = true,
  })
  c.alt_text_place = PLACE
  return c.alt_text
end

local function set_signals(entity, values)
  local cb = entity.get_or_create_control_behavior()
  if not cb then return end
  local section = cb.get_section(1) or cb.add_section()
  if not section then return end
  for i, v in pairs(values) do
    section.set_slot(i, { value = { type = "virtual", name = v[1], quality = "normal" }, min = v[2] })
  end
end

-- Signals and alt-mode texts are only written when they change. Every 10 seconds they are all
-- written again anyway, in case another mod changed the signal slots or removed a text.
local REWRITE = 600 -- ticks
local SLICES = 30   -- ticks a round of all the buildings takes (CI.tick)

local function key_of(t)
  if type(t) ~= "table" then return tostring(t) end
  local parts = {}
  for i, v in ipairs(t) do parts[i] = key_of(v) end
  return "{" .. table.concat(parts, ",") .. "}"
end

local function write_text(rec, place, text, all)
  local obj = CI.alt_text(rec, place)
  local key = key_of(text)
  if all or rec.alt_key ~= key or obj ~= rec.alt_obj then
    obj.text = text
    rec.alt_key, rec.alt_obj = key, obj
  end
end

-- One building's signal, alt-mode text and status line (its state worked out once for all three).
-- In a round (CI.tick) the state is also kept for the status window, which then asks the game
-- nothing about it (seen_status, seen_tick); every 10 seconds the surface and force it is on (si,
-- fi: the window keeps those too); and while a weapons tab is open, once a second its rods
-- (rods_seen, rods_tick), so the window does not read every dropper on one tick.
local function update_bombarder(b, all, round)
  local e = b.entity
  if not e.valid then return end
  CI.migrate(b)
  local st = K.status(b)
  if round then
    b.seen_status, b.seen_tick = st, round.now
    if all then b.si, b.fi = e.surface.index, e.force.index end
    if round.rods then
      b.rods_seen, b.rods_tick = K.rod_list(b), round.now
    elseif b.rods_seen and not round.watch then
      b.rods_seen, b.rods_tick = nil, nil
    end
  end
  if b.signal and b.signal.valid then
    local v = st == "ready" and 1 or 0
    if all or b.signal_value ~= v then
      set_signals(b.signal, { { READY, v } })
      b.signal_value = v
    end
  end
  write_text(b, BOMBARDER_TEXT, CI.bombarder_text(b, st), all)
  CI.bombarder_status(b, st)
end
-- The line over the core's text: thunderstorm induction while it runs (scripts/storm.lua, CI.core_top_line).
local function write_core_top(c, all)
  local text = CI.core_top_line and CI.core_top_line(c) or ""
  local obj = c.alt_top
  if text == "" and not (obj and obj.valid) then return end
  if not (obj and obj.valid) then
    local e = c.entity
    obj = rendering.draw_text({
      text = "", surface = e.surface, target = { entity = e, offset = { 0, -3.4 - 0.55 } },
      color = { 1, 0.902, 0.753 }, scale = 1.1, alignment = "center", vertical_alignment = "middle",
      only_in_alt_mode = true, use_rich_text = true,
    })
    c.alt_top, c.alt_top_key = obj, nil
  end
  local key = key_of(text)
  if all or c.alt_top_key ~= key then
    obj.text = text
    c.alt_top_key = key
  end
end

local function update_core(c, all, round)
  local e = c.entity
  if not e.valid then return end
  if round and all then c.si, c.fi = e.surface.index, e.force.index end
  write_text(c, nil, CI.core_text(c), all)
  write_core_top(c, all)
  CI.core_status(c)
end
local function update_gazer(g, all)
  if not g.entity.valid then return end
  G.update(g, game.tick)
  write_text(g, GAZER_TEXT, CI.gazer_text(g), all)
end

-- Every building at once (tests; the game uses CI.tick).
function CI.update()
  local all = game.tick % REWRITE < SLICES
  for _, b in pairs(storage.bombarders) do update_bombarder(b, all) end
  for _, c in pairs(storage.cores) do update_core(c, all) end
  for _, g in pairs(storage.gazers or {}) do update_gazer(g, all) end
end

-- Every tick: a thirtieth of the buildings, so each is still looked at every half second but the
-- work is not all on one tick (with many droppers that tick stood out). The buildings of a round
-- are listed when it starts (storage.ci_round; those built later wait for the next round, at most
-- half a second, those gone are passed over).
local KINDS = {
  { "bombarders", update_bombarder },
  { "cores", update_core },
  { "gazers", update_gazer },
}
function CI.tick(tick)
  local k = tick % SLICES
  local round = storage.ci_round
  if k == 0 or not round then
    -- (watch: a weapons tab was shown lately, GUI.refresh; rods: this round reads the droppers' rods)
    local shown = storage.gui_weapons_tick
    local watch = shown ~= nil and tick - shown <= 120
    round = { all = tick % REWRITE < SLICES, keys = {}, watch = watch, rods = watch and tick % 60 == 0 }
    for i, kind in ipairs(KINDS) do
      local list = {}
      for unit in pairs(storage[kind[1]] or {}) do list[#list + 1] = unit end
      round.keys[i] = list
    end
    storage.ci_round = round
  end
  round.now = tick
  for i, kind in ipairs(KINDS) do
    local list = round.keys[i]
    local n = #list
    if n > 0 then
      local per = math.ceil(n / SLICES)
      local records = storage[kind[1]] or {}
      for j = k * per + 1, math.min(n, (k + 1) * per) do
        local rec = records[list[j]]
        if rec then kind[2](rec, round.all, round) end
      end
    end
  end
end

------------------------------------------------------------------------------------------------
-- Panel beside the bombarder's window: the wires its ready signal goes out on
------------------------------------------------------------------------------------------------
local PANEL = "iosys_bombarder_panel"
local handlers = {}

handlers.wire = function(e)
  local b = storage.bombarders[e.element.tags.unit]
  if not (b and b.entity.valid) then return end
  CI.migrate(b)
  local wires = b.ready_wires or {}
  wires[e.element.tags.wire] = e.element.state or nil
  b.ready_wires = (wires.red or wires.green) and wires or nil
  CI.wire_ready(b)
end

-- (from on_gui_opened)
function CI.open_panel(player, entity)
  local old = player.gui.relative[PANEL]
  if old then old.destroy() end
  local b = storage.bombarders[entity.unit_number]
  if not (b and b.signal) then return end -- (the test bombarders have no circuit connection)
  CI.migrate(b)
  local unit = entity.unit_number
  local frame = player.gui.relative.add({
    type = "frame", name = PANEL, direction = "vertical", caption = { "iosys-gui.circuit-panel-title" },
    anchor = { gui = defines.relative_gui_type.turret_gui, position = defines.relative_gui_position.right, name = entity.name },
    tags = { unit = unit },
  })
  local inner = frame.add({ type = "frame", name = "inner", style = "inside_shallow_frame", direction = "vertical" })
  local bar = inner.add({ type = "frame", style = "subheader_frame" })
  bar.style.horizontally_stretchable = true
  bar.add({ type = "label", style = "subheader_caption_label", caption = { "iosys-gui.output-title" } })
  local box = inner.add({ type = "flow", name = "box", direction = "vertical" })
  box.style.padding = { 8, 12, 10, 12 }
  local row = box.add({ type = "flow", name = "wires", direction = "horizontal" })
  row.style.vertical_align = "center"
  row.style.horizontal_spacing = 8
  local tip = { "iosys-gui.ready-read-tip" }
  row.add({ type = "label", caption = { "iosys-gui.ready-read" }, tooltip = tip })
  for _, color in ipairs({ "red", "green" }) do
    flib_gui.add(row, {
      type = "checkbox", name = color, caption = { "iosys-gui.wire-" .. color }, tooltip = tip,
      state = b.ready_wires ~= nil and b.ready_wires[color] == true,
      tags = { unit = unit, wire = color },
      handler = { [defines.events.on_gui_checked_state_changed] = handlers.wire },
    })
  end
  -- (not "value": an element's own property, the game refuses it as a name)
  row.add({ type = "label", name = "signal_value" })
  CI.fill_panel(frame, b)
end

-- The ready signal it sends now beside the R and G (hidden while no wire is chosen).
function CI.fill_panel(frame, b)
  local inner = frame.inner
  local row = inner and inner.box and inner.box.wires
  local l = row and row.signal_value -- (none on a panel of an older version)
  if not l then return end
  local on = b.ready_wires ~= nil and (b.ready_wires.red or b.ready_wires.green) and true or false
  l.visible = on
  if on then l.caption = U.signal_text(READY, b.signal_value or 0) end
end

-- Once a second: the panels open now.
function CI.refresh_panels()
  for _, player in pairs(game.connected_players) do
    local frame = player.gui.relative[PANEL]
    if frame then
      local b = storage.bombarders[frame.tags.unit]
      if b and b.entity.valid and player.opened == b.entity then CI.fill_panel(frame, b) end
    end
  end
end

flib_gui.add_handlers(handlers, nil, "iosys_bombarder")

return CI
