-- Thunderstorm induction (2.1; docs/todo.md): an inductor core in the orbit of a planet with lightning
-- (Fulgora's lightning comes only at night) calls its lightning down by day as well.
--   * The strength is a percent of the planet's lightning at midnight (100%: midnight all day long).
--     Each core adds its own share, set beside its window (a button and a slider) or by the signal
--     S.SIGNAL_STORM on the wires chosen there; the shares of a planet's orbit are added up (at most
--     100%). A core's share is at most S.STORM.base_share + share_per_level a quality level.
--   * Only what the planet's own lightning lacks is called down: the strength less the lightning of
--     its time of day (a second sun's lightning, made up for by scripts/sun.lua, counts as its own).
--   * Starting takes S.STORM.startup of the core's charge (waiting until it holds that much), and while
--     it runs each percent takes S.STORM.per_percent; when the charge runs out it waits to start again.
--   * The bolts are S.STORM_BOLT (the planet's lightning in red sprite colours), sent by
--     execute_lightning so lightning rods take them (tools/repro/iosys-repro-rodcatch), on random
--     generated chunks of the planet.
-- Shares, costs and how many bolts a tick: once a second (ST.update); the bolts: every tick (ST.tick),
-- only over planets with a storm.
local flib_gui = require("__flib__.gui")
local S = require("shared")
local U = require("scripts.util")
local T = require("scripts.thunder")
local SU = require("scripts.sun")
local FX = require("scripts.fx")

local ST = {}
local CFG = S.STORM
local DOT = { green = "[img=utility/status_working]", yellow = "[img=utility/status_yellow]", red = "[img=utility/status_not_working]" }
local PANEL = "iosys_storm_panel"
local handlers = {}

function ST.init()
  storage.storms = storage.storms or {}             -- planet name -> { index = surface index, total = %, mean = bolts a tick, natural = % }
  storage.storm_chunks = storage.storm_chunks or {} -- surface index -> chunk list (SU.chunk_list) of a planet with a storm
end

local function mod_data()
  local m = prototypes.mod_data and prototypes.mod_data[S.MOD_DATA]
  return m and m.data or {}
end

------------------------------------------------------------------------------------------------
-- Numbers that need no game (tests)
------------------------------------------------------------------------------------------------
-- The most a core adds (percent) by its quality level; the test core's.
function ST.max_share(level, infinite)
  if infinite then return CFG.test_share end
  return S.storm_max(level)
end

-- The planet's own lightning now as a percent of midnight's (l: its numbers from the data stage,
-- part: how much of its night it is now, SU.night_part).
function ST.natural(l, part)
  local night = l.night or 1
  if night <= 0 then return 100 end
  return 100 * ((l.day or 0) + (night - (l.day or 0)) * part) / night
end

-- Bolts a tick to call down over all its generated chunks for a strength (percent).
function ST.mean(chunks, l, strength, natural)
  return chunks * l.per_chunk * (l.night or 1) * math.max(0, strength - natural) / 100
end

-- W what it adds takes (percent of midnight actually called down, not its strength).
function ST.cost(adding) return adding * CFG.per_percent end

-- One core's state for a second, before paying for it: what it wants (percent), whether it can (nil,
-- or why not), its charge. Returns the new state ("off", "ignite", "on", or the reason), its share of
-- the orbit's strength and its charge after starting (2 GJ to start; nothing by an endless one).
function ST.step(state, want, blocked, charge, endless)
  if blocked then return blocked, 0, charge end
  if want <= 0 then return "off", 0, charge end
  if state ~= "on" and not endless then
    if charge < CFG.startup then return "ignite", 0, charge end
    charge = charge - CFG.startup
  end
  return "on", want, charge
end

-- What the cores of an orbit actually add: the strength (at most 100%) less the planet's own
-- lightning, as a part of the shares added up (0..1; each core adds its share times this).
function ST.part_added(shares, natural)
  if shares <= 0 then return 0 end
  return math.max(0, math.min(100, shares) - natural) / shares
end

-- The most a core can keep up all day long without running out (percent, up to `most`): its charge
-- rate (W) and what it holds (J), over the planet's day (day: dusk, evening, morning, dawn as the
-- surface's, seconds = the day's length; frozen = the planet's own lightning now while the time of
-- day stands still). Days in a row from full at midnight: it must never run out, and the last day
-- must not end lower than the one before (it would run out some day after).
local SUSTAIN_STEPS, SUSTAIN_DAYS = 120, 3
function ST.sustain(l, day, rate, cap, most)
  local function holds(x)
    if x <= 0 then return true end
    if day.frozen then return CFG.per_percent * math.max(0, x - day.frozen) <= rate end
    local dt = day.seconds / SUSTAIN_STEPS
    local charge, before = cap, nil
    for _ = 1, SUSTAIN_DAYS do
      before = charge
      for i = 0, SUSTAIN_STEPS - 1 do
        local t = (0.5 + i / SUSTAIN_STEPS) % 1
        local natural = ST.natural(l, SU.night_part(t, day.dusk, day.evening, day.morning, day.dawn))
        charge = math.min(cap, charge + (rate - CFG.per_percent * math.max(0, x - natural)) * dt)
        if charge < 0 then return false end
      end
    end
    return charge >= before - 1
  end
  for x = most, 1, -1 do
    if holds(x) then return x end
  end
  return 0
end

-- Paying for a running core's second (dt: seconds): its charge after, or nil when it is short.
function ST.pay(charge, adding, dt, endless)
  if endless then return charge end
  local cost = ST.cost(adding) * dt
  if charge < cost then return nil end
  return charge - cost
end

------------------------------------------------------------------------------------------------
-- Each core
------------------------------------------------------------------------------------------------
-- (a core's storm settings: on = the button, share = the slider, wires = the circuit's)
local function settings_of(c)
  local s = c.storm
  if not s then
    s = { share = ST.max_share(c.entity.quality and c.entity.quality.level or 0, c.infinite) }
    c.storm = s
  end
  return s
end

local function max_of(c) return ST.max_share(c.entity.quality and c.entity.quality.level or 0, c.infinite) end

local function by_circuit(wires) return SU.by_circuit(wires) end

local function circuit_value(e, wires)
  local total = 0
  local signal = { type = "virtual", name = S.SIGNAL_STORM }
  for color, id in pairs({ red = defines.wire_connector_id.circuit_red, green = defines.wire_connector_id.circuit_green }) do
    if wires[color] then
      local net = e.get_circuit_network(id)
      if net then total = total + net.get_signal(signal) end
    end
  end
  return total
end

-- The share it wants now (percent): by the circuit, the signal's value (to its step, up to its most).
local function wanted(c)
  local s = settings_of(c)
  local most = max_of(c)
  local v
  if by_circuit(s.wires) then
    v = math.floor(circuit_value(c.entity, s.wires))
  else
    v = s.on and s.share or 0
  end
  return math.max(0, math.min(most, v))
end

-- Why it cannot call a storm down (nil: it can), and its planet.
local function blocked(c, L)
  local e = c.entity
  if not U.researched(e.force, S.TECH_STORM) then return "research" end
  local planet = U.orbit_planet(e.surface)
  if not planet then return "moving" end
  if not c.infinite and U.circuit_off(e) then return "disabled", planet end
  if not L[planet] then return "no-lightning", planet end
  -- (lightning only to look at, carrying no energy: Carna's)
  if (L[planet].energy or 1) <= 0 then return "no-power", planet end
  local p = game.planets[planet]
  if not (p and p.surface) then return "no-surface", planet end
  if not c.infinite and (c.coils or 0) <= 0 then return "no-coils", planet end
  return nil, planet
end

local function spend(c, left)
  if left < (c.charge or 0) then
    c.charge = left
    c.full_notified = nil
  end
end

-- Once a second: each core's state (starting), then each planet's strength, then what each running
-- core adds and pays for it (and its glow every few seconds while it adds), then the bolts a tick
-- over each planet. A core that cannot pay stops and waits to start again (the planet's strength
-- without it at once).
function ST.update(dt)
  local L = mod_data().lightning or {}
  local running, totals = {}, {}
  for _, c in pairs(storage.cores) do
    local e = c.entity
    if e.valid and (c.storm or U.researched(e.force, S.TECH_STORM)) then
      local s = settings_of(c)
      local want = wanted(c)
      local why, planet = blocked(c, L)
      local state, share, left = ST.step(s.state, want, why, c.charge or 0, c.infinite and true or false)
      spend(c, left)
      s.state, s.active, s.want, s.adding = state, share, want, 0
      if share > 0 then
        running[#running + 1] = { c = c, planet = planet }
        totals[planet] = (totals[planet] or 0) + share
      end
    end
  end
  -- what the planet's own lightning leaves to add now
  local natural, part = {}, {}
  for planet, total in pairs(totals) do
    natural[planet] = ST.natural(L[planet], SU.night_now(planet, game.planets[planet].surface))
    part[planet] = ST.part_added(total, natural[planet])
  end
  for _, r in ipairs(running) do
    local c = r.c
    local s = c.storm
    local adding = s.active * part[r.planet]
    local left = ST.pay(c.charge or 0, adding, dt, c.infinite and true or false)
    if left then
      spend(c, left)
      s.adding = adding
      if adding > 0 and game.tick >= (s.fx_tick or 0) then
        s.fx_tick = game.tick + CFG.fx_every
        FX.core_discharge(c, "red")
      end
    else
      totals[r.planet] = totals[r.planet] - s.active
      s.state, s.active = "ignite", 0
    end
  end
  -- the planets: their strength, and the bolts a tick that makes now
  for planet, s in pairs(storage.storms) do
    if not (totals[planet] and totals[planet] > 0) then
      storage.storm_chunks[s.index] = nil
      storage.storms[planet] = nil
    end
  end
  for planet, total in pairs(totals) do
    if total > 0 then
      local surface = game.planets[planet].surface
      local s = storage.storms[planet] or { index = surface.index }
      storage.storms[planet] = s
      if not storage.storm_chunks[surface.index] then storage.storm_chunks[surface.index] = SU.chunk_list(surface, planet) end
      s.total = math.min(100, total)
      s.natural = natural[planet]
      s.mean = ST.mean(#storage.storm_chunks[surface.index].list, L[planet], s.total, s.natural)
    end
  end
end

-- Every tick: the bolts over each planet with a storm.
function ST.tick()
  for _, s in pairs(storage.storms) do
    local mean = s.mean
    if mean and mean > 0 then
      local n = SU.poisson(mean)
      if n > 0 then
        local surface = game.surfaces[s.index]
        local ch = storage.storm_chunks[s.index]
        if surface and surface.valid and ch and ch.list[1] then
          local list = ch.list
          for _ = 1, n do
            local c = list[math.random(#list)]
            surface.execute_lightning({ name = S.STORM_BOLT, position = { c[1] * 32 + math.random() * 32, c[2] * 32 + math.random() * 32 } })
          end
        end
      end
    end
  end
end

function ST.on_chunk_generated(e)
  local ch = storage.storm_chunks[e.surface.index]
  if ch then SU.add_chunk(ch, e.position.x, e.position.y) end
end

function ST.on_chunk_deleted(e)
  local ch = storage.storm_chunks[e.surface_index]
  if not ch then return end
  for _, p in pairs(e.positions) do SU.remove_chunk(ch, p.x, p.y) end
end

------------------------------------------------------------------------------------------------
-- Texts
------------------------------------------------------------------------------------------------
local function mw(w) return U.game_number(w / 1e6) end
local function percent(x) return math.floor((x or 0) + 0.5) end

-- The line over the core's alt-mode text: "(dot) Thunderstorm induction · 20%" while it runs ("" otherwise).
function ST.alt_line(c)
  local s = c.storm
  if not (s and s.state == "on") then return "" end
  return { "iosys-gui.storm-alt", DOT.green, percent(s.adding) }
end

-- The planet with lightning whose orbit the core is in (nil: moving, or a planet without lightning).
local function storm_planet(c)
  local planet = U.orbit_planet(c.entity.surface)
  local l = planet and (mod_data().lightning or {})[planet]
  if l and (l.energy or 1) > 0 then return planet end
end

-- The most this core keeps up all day long over its planet (ST.sustain; nil: not over a planet with
-- lightning, or the test core, which pays nothing).
function ST.keep(c)
  if c.infinite then return nil end
  local planet = storm_planet(c)
  local p = planet and game.planets[planet]
  local surface = p and p.surface
  if not surface then return nil end
  local l = mod_data().lightning[planet]
  local sun = storage.suns and storage.suns[planet]
  local frozen
  if sun and sun.since then frozen = sun.frozen else frozen = surface.freeze_daytime end
  local day = {
    dusk = surface.dusk, evening = surface.evening, morning = surface.morning, dawn = surface.dawn,
    seconds = (surface.ticks_per_day or 25000) / 60,
    frozen = frozen and ST.natural(l, SU.night_now(planet, surface)) or nil,
  }
  local _, cap = T.energy(c)
  return ST.sustain(l, day, T.stats(c).rate, cap, max_of(c))
end

-- The orbit's total: "[planet] Fulgora orbit total: 75% of midnight" (nil away from a planet with
-- lightning), and the cores' shares of it.
local function total_text(c)
  local planet = storm_planet(c)
  if not planet then return nil end
  local s = storage.storms[planet]
  local total = s and s.total or 0
  local mine = c.storm and c.storm.active or 0
  return { "iosys-gui.storm-info-target", "[planet=" .. planet .. "]", { "space-location-name." .. planet }, total }, planet, mine,
    math.max(0, total - mine)
end

-- The core's box in its info window (nil while it is off), as the condenser's sun box: what it adds
-- (or its state), its power, the orbit's target and the planet's time (over a planet with lightning).
function ST.info_lines(c)
  local s = c.storm
  if not (s and s.state and s.state ~= "off") then return nil end
  -- (none over a planet whose lightning carries no energy: it can never be used there)
  if s.state == "no-lightning" or s.state == "no-power" then return nil end
  local lines
  if s.state == "on" then
    local cost = c.infinite and 0 or ST.cost(s.adding or 0)
    lines = { { "iosys-gui.storm-info-on", percent(s.adding) }, { "iosys-gui.storm-info-power", mw(cost) } }
  elseif s.state == "ignite" then
    local now, max, unit = U.energy_pair(c.charge or 0, CFG.startup)
    lines = { { "iosys-gui.storm-info-state", DOT.yellow, { "iosys-gui.storm-ignite", now, max, unit } } }
  else
    lines = { { "iosys-gui.storm-info-state", DOT.red, U.status_text("iosys-gui.storm-state-", s.state) } }
  end
  local planet = storm_planet(c)
  if planet then
    local orbit = storage.storms[planet]
    lines[#lines + 1] = { "iosys-gui.storm-info-target", "[planet=" .. planet .. "]", { "space-location-name." .. planet },
      orbit and orbit.total or 0 }
    local t = SU.time_text(planet)
    if t then lines[#lines + 1] = { "iosys-gui.storm-info-time", t[2], t[3], t[4], t[5] } end
  end
  return lines
end

------------------------------------------------------------------------------------------------
-- The panel beside the core's window (and in the test core's window)
------------------------------------------------------------------------------------------------
local function label(parent, name)
  local l = parent.add({ type = "label", name = name })
  l.style.single_line = false
  l.style.maximal_width = 320
  return l
end

local function fill(root, c)
  local s = settings_of(c)
  local researched = U.researched(c.entity.force, S.TECH_STORM)
  local circuit = by_circuit(s.wires)
  -- the orbit's target (none away from a planet with lightning: the state says why); its parts in
  -- its tooltip
  local total, planet, mine, others = total_text(c)
  root.total.visible = total ~= nil
  if total then
    root.total.caption = total
    root.total.tooltip = { "iosys-gui.storm-total-tip", mine, others }
  end
  local box = root.inner.share
  local top = box.top
  local on = circuit and (s.want or 0) > 0 or not circuit and s.on == true
  top.button.caption = on and { "iosys-gui.storm-off" } or { "iosys-gui.storm-on" }
  top.button.toggled = on
  top.button.enabled = researched and not circuit
  local most = max_of(c)
  -- (a strength set before the most was lowered, or on a core of better quality before)
  if s.share and s.share > most then s.share = most end
  local slider = box.strength.slider
  slider.enabled = researched and not circuit
  local share = circuit and (s.want or 0) or s.share or most
  if not circuit and slider.slider_value ~= share then slider.slider_value = share end
  box.strength.percent.caption = { "iosys-gui.storm-percent", share }
  -- power: what it takes (or would) against what it charges with
  local cost = c.infinite and 0 or ST.cost(share)
  local rate = T.stats(c).rate
  if s.state == "on" then
    cost = c.infinite and 0 or ST.cost(s.adding or 0)
    box.power.caption = { "iosys-gui.storm-power", mw(cost), mw(rate) }
  else
    box.power.caption = { "iosys-gui.storm-power-off", mw(cost), mw(rate) }
  end
  box.power.tooltip = { "iosys-gui.storm-power-tip", mw(CFG.per_percent), U.game_number(CFG.startup / 1e9) }
  -- the most it keeps up all day long at its charge rate (over a planet with lightning; not the test core)
  local keep = ST.keep(c)
  box.keep.visible = keep ~= nil
  if keep then box.keep.caption = { "iosys-gui.storm-keep", keep } end
  -- the planet's time (over a planet with lightning)
  local time = planet and SU.time_text(planet)
  box.time.visible = time ~= nil
  if time then box.time.caption = time end
  -- its state beside the button; the lightning now in its tooltip
  local state = s.state or "off"
  if state == "on" then
    top.status.caption = { "", DOT.green, " ", { "iosys-gui.storm-state-on" } }
  elseif state == "ignite" then
    local now, max, unit = U.energy_pair(c.charge or 0, CFG.startup)
    top.status.caption = { "", DOT.yellow, " ", { "iosys-gui.storm-ignite", now, max, unit } }
  elseif state == "off" then
    top.status.caption = { "", DOT.red, " ", { "iosys-gui.storm-state-off" } }
  else
    top.status.caption = { "", DOT.red, " ", U.status_text("iosys-gui.storm-state-", state) }
  end
  local storm = planet and storage.storms[planet]
  local L = mod_data().lightning or {}
  local l = planet and L[planet]
  local ch = storm and storage.storm_chunks[storm.index]
  if l and storm and ch then
    local per_second = #ch.list * l.per_chunk * (l.night or 1) * 60 / 100
    top.status.tooltip = { "iosys-gui.storm-now", U.game_number(per_second * (storm.natural + math.max(0, storm.total - storm.natural))),
      U.game_number(per_second * storm.natural), U.game_number(storm.mean * 60) }
  else
    top.status.tooltip = ""
  end
  for _, color in ipairs({ "red", "green" }) do
    local b = box.wires[color]
    b.state = s.wires ~= nil and s.wires[color] == true
    b.enabled = researched
  end
  -- the signal's value on the wires chosen (none on a panel of an older version)
  local value = box.wires.signal_value
  if value then
    value.visible = circuit
    if circuit then value.caption = U.signal_text(S.SIGNAL_STORM, circuit_value(c.entity, s.wires)) end
  end
end

local function build(parent, c, name)
  local unit = c.entity.unit_number
  local root = parent.add({ type = "flow", name = name, direction = "vertical" })
  root.style.vertical_spacing = 4
  label(root, "total")
  local inner = root.add({ type = "frame", name = "inner", style = "inside_shallow_frame", direction = "vertical" })
  local box = inner.add({ type = "flow", name = "share", direction = "vertical" })
  box.style.padding = { 8, 12, 10, 12 }
  box.style.vertical_spacing = 6
  -- the button and its state beside it
  local top = box.add({ type = "flow", name = "top", direction = "horizontal" })
  top.style.vertical_align = "center"
  top.style.horizontal_spacing = 10
  flib_gui.add(top, {
    type = "button", name = "button", tooltip = { "iosys-gui.storm-button-tip", U.game_number(CFG.startup / 1e9), mw(CFG.per_percent) },
    tags = { unit = unit },
    handler = { [defines.events.on_gui_click] = handlers.toggle },
  })
  top.add({ type = "label", name = "status" })
  local row = box.add({ type = "flow", name = "strength", direction = "horizontal" })
  row.style.vertical_align = "center"
  local strength_tip = { "iosys-gui.storm-strength-tip", mw(CFG.per_percent) }
  row.add({ type = "label", caption = { "iosys-gui.storm-strength" }, tooltip = strength_tip })
  flib_gui.add(row, {
    type = "slider", name = "slider", minimum_value = 0, maximum_value = max_of(c), value = settings_of(c).share or 0,
    value_step = CFG.step, discrete_values = true, tooltip = strength_tip,
    tags = { unit = unit },
    handler = { [defines.events.on_gui_value_changed] = handlers.strength },
  })
  local percent = row.add({ type = "label", name = "percent" })
  percent.style.minimal_width = 90
  label(box, "power")
  label(box, "keep")
  label(box, "time")
  local wires = box.add({ type = "flow", name = "wires", direction = "horizontal" })
  wires.style.vertical_align = "center"
  wires.style.horizontal_spacing = 8
  wires.add({ type = "label", caption = { "iosys-gui.circuit-control" }, tooltip = { "iosys-gui.storm-circuit-tip" } })
  for _, color in ipairs({ "red", "green" }) do
    flib_gui.add(wires, {
      type = "checkbox", name = color, caption = { "iosys-gui.wire-" .. color }, tooltip = { "iosys-gui.storm-circuit-tip" }, state = false,
      tags = { unit = unit, wire = color },
      handler = { [defines.events.on_gui_checked_state_changed] = handlers.wire },
    })
  end
  wires.add({ type = "label", name = "signal_value" }) -- (not "value": an element's own property)
  fill(root, c)
  return root
end

-- Beside the core's window (from on_gui_opened).
function ST.open_panel(player, entity)
  local old = player.gui.relative[PANEL]
  if old then old.destroy() end
  local c = storage.cores and storage.cores[entity.unit_number]
  if not c then return end
  local frame = player.gui.relative.add({
    type = "frame", name = PANEL, direction = "vertical", caption = { "iosys-gui.storm-title" },
    anchor = { gui = defines.relative_gui_type.turret_gui, position = defines.relative_gui_position.right, name = entity.name },
    tags = { unit = entity.unit_number },
  })
  build(frame, c, "storm")
end

-- In the test core's own window (scripts/gui.lua).
function ST.add_to(parent, c)
  local head = parent.add({ type = "label", style = "caption_label", caption = { "iosys-gui.storm-title" } })
  head.style.top_margin = 8
  build(parent, c, "iosys_storm")
end

-- While a panel is open: its numbers (the elements stay, so a slider being dragged is not lost).
function ST.refresh_panels()
  for _, player in pairs(game.connected_players) do
    local frame = player.gui.relative[PANEL]
    if frame then
      local c = storage.cores[frame.tags.unit]
      if c and c.entity.valid and player.opened == c.entity and frame.storm then fill(frame.storm, c) end
    end
    local opened = player.opened_gui_type == defines.gui_type.custom and player.opened
    local root = opened and opened.valid and opened.iosys_storm
    if root then
      local c = storage.cores[root.inner.share.top.button.tags.unit]
      if c and c.entity.valid then fill(root, c) end
    end
  end
end

local function core_of(e)
  local player = game.get_player(e.player_index)
  local c = storage.cores and storage.cores[e.element.tags.unit]
  if not (player and c and c.entity.valid and c.entity.force == player.force) then return end
  return c
end

-- The root of the panel an element is in.
local function root_of(element)
  local el = element
  while el and el.valid do
    if el.name == "storm" or el.name == "iosys_storm" then return el end
    el = el.parent
  end
end

local function changed(e, c)
  ST.update(0) -- (at once: starting pays, but no time has gone by)
  local root = root_of(e.element)
  if root then fill(root, c) end
end

handlers.toggle = function(e)
  local c = core_of(e)
  if not c then return end
  local s = settings_of(c)
  s.on = not s.on or nil
  -- (to the one who pressed it: a strike turning on, the core's discharge turning off)
  local player = game.get_player(e.player_index)
  if player then player.play_sound({ path = s.on and "iosys-storm-on" or "iosys-core-discharge" }) end
  changed(e, c)
end

handlers.strength = function(e)
  local c = core_of(e)
  if not c then return end
  local s = settings_of(c)
  local v = math.floor(e.element.slider_value / CFG.step + 0.5) * CFG.step
  s.share = math.max(0, math.min(max_of(c), v))
  changed(e, c)
end

handlers.wire = function(e)
  local c = core_of(e)
  if not c then return end
  local s = settings_of(c)
  local wires = s.wires or {}
  wires[e.element.tags.wire] = e.element.state or nil
  s.wires = by_circuit(wires) and wires or nil
  changed(e, c)
end

flib_gui.add_handlers(handlers, nil, "iosys_storm")

return ST
