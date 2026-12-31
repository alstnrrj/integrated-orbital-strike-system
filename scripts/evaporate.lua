-- C.H.E.L.I.O.S. evaporation (docs/sunlight-plan.md, 5.). A beam fired by hand (a hold or a sweep;
-- not a hunt) heats the resources under it, once the ore evaporation experiment is researched and the
-- player has turned evaporation on (status window): the photons it takes (its strength times its
-- width in cannons: a wider beam loses nothing) take away their amount, and one whose amount runs
-- out is depleted. A solid resource takes the beam's power spread over its circle (C.evap_ore of amount a photon when the circle is full of ore, whatever its width); a
-- resource giving a fluid (an oil well) takes it whole (C.evap_fluid a photon). Resources within the
-- mining area of a friendly mining drill are left alone, and a sweep's beam leaves those outside its
-- area. (A sweep over resources goes to and fro on them until they are gone: scripts/beam.lua.)
-- Before the research nothing evaporates: the time a beam stands on resources is counted as hidden
-- items made (S.ORE_HEATED, one a second), the research's trigger, like the lightning experiment's
-- ice (scripts/experiment.lua).
-- Cracked ore (K.O.M.E.T. with C.H.E.L.I.O.S.): a rod a player dropped with the ore cracking on cracks
-- the ore under its core for a while (EV.crack); there the beams of its force take C.crack_mult times
-- as much. The outer edge of a force's cracks on a surface (their circles made one) is shown to the
-- players of the force holding the designator: drawn again when a crack begins or ends (due.lua,
-- kind "crack_ends"). Cracks that ended are dropped when the list is looked at. Pointing at cracked
-- ore with the designator in hand shows a line in its HUD.
--   storage.evap_ticks[force index] = ticks on resources not yet counted as an item
--   storage.cracks[surface index] = { { x, y, r, ends (tick), force (index), mult }, ... }
--     (mult: how many times as much the beams take there -- an accelerated rod's, S.ACCEL.crack_mult;
--     nil: C.crack_mult. Where cracks overlap the largest counts.)
--   storage.crack_edges[surface index][force index] = { render objects of the edge }
--   storage.crack_holding[player index] = true while the player holds the designator
--   storage.crack_hover[player index] = the tick the crack of the ore they point at ends
--   storage.crack_hover_mult[player index] = how many times as much the beams take there
local S = require("shared")
local U = require("scripts.util")
local D = require("scripts.due")

local EV = {}
local C = S.CHELIOS

function EV.init()
  storage.evap = nil -- (a test build's progress records)
  storage.evap_ticks = storage.evap_ticks or {}
  storage.cracks = storage.cracks or {}
  storage.crack_holding = storage.crack_holding or {}
  storage.crack_edges = storage.crack_edges or {}
  storage.crack_hover = storage.crack_hover or {}
end

------------------------------------------------------------------------------------------------
-- Cracked ore
------------------------------------------------------------------------------------------------
-- Whether the force's rods may crack ore (the evaporation research: only with C.H.E.L.I.O.S.).
function EV.crack_unlocked(force) return U.researched(force, S.TECH_EVAPORATE) end

-- The cracks of a surface that have not ended (those that have are dropped); nil without any.
local function cracks_of(surface_index)
  local list = storage.cracks and storage.cracks[surface_index]
  if not list then return nil end
  local now = game.tick
  for i = #list, 1, -1 do
    if list[i].ends <= now then table.remove(list, i) end
  end
  if not list[1] then storage.cracks[surface_index] = nil; return nil end
  return list
end
EV.cracks_of = cracks_of

-- The players of the force a crack's circle is shown to: those holding the designator.
local function viewers(force)
  local out = {}
  for _, p in pairs(force.connected_players) do
    if storage.crack_holding and storage.crack_holding[p.index] then out[#out + 1] = p end
  end
  return out
end

local function show(objs, list)
  for _, o in ipairs(objs) do
    if o.valid then
      if list[1] then
        o.players = list
        o.visible = true
      else
        o.visible = false
      end
    end
  end
end

local TAU = 2 * math.pi

-- The parts of circle i (as arcs: { start angle, angle }) no other circle of the list covers; angles
-- in the game's way (from east, turning south: y points down). Of two equal circles on one spot
-- only the first is kept.
function EV.edge_arcs(circles, i)
  local a = circles[i]
  local covered = {}
  for j, b in ipairs(circles) do
    if j ~= i then
      local dx, dy = b.x - a.x, b.y - a.y
      local d = math.sqrt(dx * dx + dy * dy)
      if d + a.r <= b.r and not (d == 0 and a.r == b.r and j > i) then
        return {} -- inside another: nothing of it shows
      elseif d < a.r + b.r and d + b.r > a.r then
        local mid = math.atan2(dy, dx)
        local half = math.acos(math.max(-1, math.min(1, (a.r * a.r + d * d - b.r * b.r) / (2 * a.r * d))))
        local s = (mid - half) % TAU
        local e = s + 2 * half
        if e > TAU then
          covered[#covered + 1] = { s, TAU }
          covered[#covered + 1] = { 0, e - TAU }
        else
          covered[#covered + 1] = { s, e }
        end
      end
    end
  end
  table.sort(covered, function(p, q) return p[1] < q[1] end)
  local arcs, at = {}, 0
  for _, c in ipairs(covered) do
    if c[1] > at then arcs[#arcs + 1] = { at, c[1] - at } end
    if c[2] > at then at = c[2] end
  end
  if at < TAU then arcs[#arcs + 1] = { at, TAU - at } end
  return arcs
end

-- The edge of the force's cracks on the surface drawn again (a light line under a dark one).
local function redraw(surface_index, force_index)
  storage.crack_edges = storage.crack_edges or {}
  local by_force = storage.crack_edges[surface_index]
  if by_force then
    for _, o in ipairs(by_force[force_index] or {}) do if o.valid then o.destroy() end end
    by_force[force_index] = nil
    if not next(by_force) then storage.crack_edges[surface_index] = nil end
  end
  local surface = game.surfaces[surface_index]
  local force = game.forces[force_index]
  if not (surface and force) then return end
  local circles = {}
  for _, c in ipairs(cracks_of(surface_index) or {}) do
    if c.circle then
      -- (a circle drawn by an earlier build)
      if c.circle.valid then c.circle.destroy() end
      c.circle = nil
    end
    if c.force == force_index then circles[#circles + 1] = c end
  end
  if not circles[1] then return end
  local objs = {}
  -- (widths in pixels, 32 a tile; the line's half on each side of the circle)
  local line, edge = C.crack_line / 64, C.crack_line / 64 + C.crack_edge / 32
  for i, c in ipairs(circles) do
    for _, arc in ipairs(EV.edge_arcs(circles, i)) do
      for _, w in ipairs({ { edge, C.crack_edge_color }, { line, C.crack_color } }) do
        objs[#objs + 1] = rendering.draw_arc({
          color = w[2], max_radius = c.r + w[1], min_radius = c.r - w[1], start_angle = arc[1], angle = arc[2],
          target = { x = c.x, y = c.y }, surface = surface, forces = { force }, draw_on_ground = true, visible = false,
        })
      end
    end
  end
  show(objs, viewers(force))
  storage.crack_edges[surface_index] = storage.crack_edges[surface_index] or {}
  storage.crack_edges[surface_index][force_index] = objs
end

-- The edges that changed are drawn again a few times a second, however many rods land meanwhile (each
-- drawing looks at every crack of the force there).
local REDRAW_TICKS = 15
local function mark(surface_index, force_index)
  storage.crack_dirty = storage.crack_dirty or {}
  storage.crack_dirty[surface_index] = storage.crack_dirty[surface_index] or {}
  storage.crack_dirty[surface_index][force_index] = true
end
function EV.crack_tick(tick)
  if tick % REDRAW_TICKS ~= 0 then return end
  local dirty = storage.crack_dirty
  storage.crack_dirty = nil
  for surface_index, forces in pairs(dirty) do
    for force_index in pairs(forces) do redraw(surface_index, force_index) end
  end
end

-- A crack ended (due.lua): the edge without it.
function EV.crack_ended(record) mark(record.surface, record.force) end

-- A rod of the force cracks the ore within radius r of pos for ticks ticks (only where there is ore).
-- mult: how many times as much the beams take there (nil: C.crack_mult).
function EV.crack(force, surface, pos, r, ticks, mult)
  if not surface.find_entities_filtered({ type = "resource", position = pos, radius = r, limit = 1 })[1] then return end
  storage.cracks = storage.cracks or {}
  local list = cracks_of(surface.index) or {}
  storage.cracks[surface.index] = list
  local c = { x = pos.x, y = pos.y, r = r, ends = game.tick + ticks, force = force.index, mult = mult }
  list[#list + 1] = c
  D.add("crack_ends", { impact_tick = c.ends, surface = surface.index, force = force.index })
  mark(surface.index, force.index)
end

-- A player took the designator in hand or put it away: the edges of their force shown or hidden.
function EV.on_cursor(player, holding)
  storage.crack_holding = storage.crack_holding or {}
  local was = storage.crack_holding[player.index] == true
  if was == holding then return end
  storage.crack_holding[player.index] = holding or nil
  if not holding and storage.crack_hover then storage.crack_hover[player.index] = nil end
  if not storage.crack_edges or not next(storage.crack_edges) then return end
  local force = player.force
  local list = viewers(force)
  for _, by_force in pairs(storage.crack_edges) do
    show(by_force[force.index] or {}, list)
  end
end

-- The player points at something: with the designator in hand, cracked ore of their force is noted
-- for the HUD (EV.hover_line). Whether that changed.
function EV.on_selected(player)
  storage.crack_hover = storage.crack_hover or {}
  storage.crack_hover_mult = storage.crack_hover_mult or {}
  local before, mult_before = storage.crack_hover[player.index], storage.crack_hover_mult[player.index]
  local ends, mult
  local e = player.selected
  if e and e.valid and e.type == "resource" and storage.crack_holding and storage.crack_holding[player.index] then
    local at = e.position
    for _, c in ipairs(cracks_of(e.surface.index) or {}) do
      if c.force == player.force.index and (at.x - c.x) ^ 2 + (at.y - c.y) ^ 2 <= c.r * c.r then
        ends = math.max(ends or 0, c.ends)
        mult = math.max(mult or 0, c.mult or C.crack_mult)
      end
    end
  end
  storage.crack_hover[player.index] = ends
  storage.crack_hover_mult[player.index] = mult
  return ends ~= before or mult ~= mult_before
end

-- The HUD's line about the cracked ore pointed at (nil without any).
function EV.hover_line(player)
  local ends = storage.crack_hover and storage.crack_hover[player.index]
  if not ends or ends <= game.tick then return nil end
  local mult = storage.crack_hover_mult and storage.crack_hover_mult[player.index] or C.crack_mult
  return { "iosys-gui.crack-hover", mult, math.ceil((ends - game.tick) / 3600) }
end

-- The cracks of the force near a beam's circle (nil without any).
local function cracks_near(force, surface, pos, radius)
  local list = cracks_of(surface.index)
  if not list then return nil end
  local out
  for _, c in ipairs(list) do
    local reach = radius + c.r
    if c.force == force.index and (c.x - pos.x) ^ 2 + (c.y - pos.y) ^ 2 <= reach * reach then
      out = out or {}
      out[#out + 1] = c
    end
  end
  return out
end

-- How many times as much the beams take at this spot: the largest of the cracks it is in (nil: in none).
local function cracked(near, at)
  local mult
  for _, c in ipairs(near) do
    if (at.x - c.x) ^ 2 + (at.y - c.y) ^ 2 <= c.r * c.r then
      local m = c.mult or C.crack_mult
      if not mult or m > mult then mult = m end
    end
  end
  return mult
end

-- The largest mining radius of any mining drill (how far around drills are looked for).
local max_reach
local function drill_reach()
  if not max_reach then
    max_reach = 0
    for _, p in pairs(prototypes.get_entity_filtered({ { filter = "type", type = "mining-drill" } })) do
      max_reach = math.max(max_reach, p.mining_drill_radius or 0)
    end
  end
  return max_reach
end

-- The mining areas of the friendly drills among these: { x, y, r } each.
local function drill_areas(drills, force)
  local out = {}
  for _, d in pairs(drills) do
    if d.valid and U.friendly(force, d.force) then
      local q = d.position
      out[#out + 1] = { q.x, q.y, d.prototype.mining_drill_radius or 0 }
    end
  end
  return out
end

local function protected(areas, pos)
  for _, a in ipairs(areas) do
    if math.abs(pos.x - a[1]) <= a[3] and math.abs(pos.y - a[2]) <= a[3] then return true end
  end
  return false
end

local function inside(area, pos)
  return pos.x >= area.left_top.x and pos.x <= area.right_bottom.x
    and pos.y >= area.left_top.y and pos.y <= area.right_bottom.y
end

-- Whether a resource gives a fluid (an oil well, a geyser, a vent), by its name.
local fluid = {}
local function gives_fluid(e)
  local name = e.name
  local f = fluid[name]
  if f == nil then
    f = false
    for _, product in pairs((e.prototype.mineable_properties or {}).products or {}) do
      if product.type == "fluid" then f = true end
    end
    fluid[name] = f
  end
  return f
end

function EV.researched(force) return U.researched(force, S.TECH_EVAPORATE) end

-- One hit of a beam of this radius at pos with this power (the photons it takes, with the damage
-- research's bonus), on the oval it hits (radius wide, C.beam_squash as tall). on: whether its player evaporates; area: a sweep's (nil: all under the beam); part: the
-- beam (keeps what is less than one of amount for the next hit). Returns whether it took anything
-- away, and whether it stood on resources before the research (counted for it).
function EV.hit(force, surface, pos, radius, power, on, area, part)
  local done = EV.researched(force)
  if done and not on then return false, false end
  local found = {}
  for _, e in pairs(surface.find_entities_filtered({ type = "resource", position = pos, radius = radius })) do
    if U.oval_distance(pos, e.position, C.beam_squash) <= radius then found[#found + 1] = e end
  end
  if not found[1] then return false, false end
  if not done then
    return false, true
  end
  local areas = drill_areas(surface.find_entities_filtered({ type = "mining-drill", position = pos,
    radius = radius + drill_reach() + 2 }), force)
  local ore = power * C.evap_ore / (math.pi * radius * radius * C.beam_squash) + (part.ev_ore or 0)
  local well = power * C.evap_fluid + (part.ev_well or 0)
  local take_ore, take_well = math.floor(ore), math.floor(well)
  part.ev_ore, part.ev_well = ore - take_ore, well - take_well
  -- (cracked ore takes crack_mult times as much)
  -- (cracked by an accelerated rod: its own, larger number -- the largest where cracks overlap)
  local near = cracks_near(force, surface, pos, radius)
  local heated = {}
  for _, e in pairs(found) do
    local at = e.position
    if e.valid and not (area and not inside(area, at)) and not (areas[1] and protected(areas, at)) then
      local take
      local mult = near and cracked(near, at)
      if mult then
        take = math.floor((gives_fluid(e) and well or ore) * mult)
      else
        take = gives_fluid(e) and take_well or take_ore
      end
      heated[#heated + 1] = e
      if take >= e.amount then
        e.deplete()
      elseif take > 0 then
        e.amount = e.amount - take
      end
    end
  end
  return heated[1] ~= nil, false
end

-- The resources in an area a beam of the force would evaporate: how many, the box around them
-- (nil without any), and how many more are left alone: the ones the drills keep, and the ones on
-- chunks the force has never charted (it does not know of them; looked at once for each chunk). Then how
-- many only reach into the area (a well whose middle is outside it): the beams never take from those.
function EV.survey(force, surface, area)
  local found = surface.find_entities_filtered({ type = "resource", area = area })
  if not found[1] then return 0, nil, 0, 0 end
  local reach = drill_reach() + 2
  local areas = drill_areas(surface.find_entities_filtered({ type = "mining-drill", area = {
    left_top = { x = area.left_top.x - reach, y = area.left_top.y - reach },
    right_bottom = { x = area.right_bottom.x + reach, y = area.right_bottom.y + reach } } }), force)
  local n, kept, edge = 0, 0, 0
  local x1, y1, x2, y2
  local charted = {}
  local function known(at)
    local cx, cy = math.floor(at.x / 32), math.floor(at.y / 32)
    local key = cx .. "," .. cy
    local v = charted[key]
    if v == nil then
      v = force.is_chunk_charted(surface, { cx, cy })
      charted[key] = v
    end
    return v
  end
  for _, e in pairs(found) do
    local at = e.position
    if not inside(area, at) then
      edge = edge + 1
    elseif (areas[1] and protected(areas, at)) or not known(at) then
      kept = kept + 1
    else
      n = n + 1
      if not x1 then x1, y1, x2, y2 = at.x, at.y, at.x, at.y end
      if at.x < x1 then x1 = at.x elseif at.x > x2 then x2 = at.x end
      if at.y < y1 then y1 = at.y elseif at.y > y2 then y2 = at.y end
    end
  end
  if n == 0 then return 0, nil, kept, edge end
  -- (the tiles' edges, not their middles)
  return n, { left_top = { x = x1 - 0.5, y = y1 - 0.5 }, right_bottom = { x = x2 + 0.5, y = y2 + 0.5 } }, kept, edge
end

-- A beam of the force stood on resources for this many ticks before the research: counted for its trigger.
function EV.count(force, surface, ticks)
  if not U.trigger_research(S.TECH_EVAPORATE) or EV.researched(force) then return end
  local t = (storage.evap_ticks[force.index] or 0) + ticks
  local whole = math.floor(t / 60)
  if whole > 0 then
    force.get_item_production_statistics(surface).on_flow(S.ORE_HEATED, whole)
    t = t - whole * 60
  end
  storage.evap_ticks[force.index] = t
end

return EV
