-- Melting an asteroid left in the ground with the C.H.E.L.I.O.S. beam (user, 2026-12-30): it takes the
-- photons a beam uses (S.SLINGER.melt.photons by its size), shrinking and glowing, and leaves an ore patch:
-- iron or copper, coal, calcite or stone by what it is made of, its weight / S.SLINGER.melt.per of it.
-- What is melted already stays so when the beam goes away. Only by a beam held by hand or a selective
-- strike with no enemy in its area (scripts/beam.lua), with the player's "melt resources" button on, once
-- the asteroid melting is researched. Before that nothing melts: a beam on one is counted for the research
-- (hidden items made, S.ASTEROID_HEATED, one a second), as the ore evaporation's (scripts/evaporate.lua).
--
-- As it begins, the asteroid is swapped for a twin with no picture (S.ASTEROID_MELT .. its name), over
-- which its picture is drawn smaller and smaller; what is drawn is fastened to it and goes with it.
-- storage.slinger.left[registration number].melt = { photons, ore, need, name, reach, sprite, shade, text }
-- storage.melt_ticks[force index] = ticks on asteroids not yet counted as an item
local S = require("shared")
local U = require("scripts.util")
local CT = require("scripts.crater")

local ML = {}
local M = S.SLINGER.melt
local CR = S.SLINGER.crater

-- (set by scripts/beam.lua: the asteroid is another entity now)
ML.on_swap = function(old, new) end

function ML.researched(force) return U.researched(force, S.TECH_MELT) end

local function size_of(name)
  return S.asteroid_size and prototypes.entity[name] and ML.radius_size(name) or nil
end
-- (the size by the name first: the game's; another mod's by its body)
function ML.radius_size(name)
  for size in pairs(M.photons) do if name:sub(1, #size + 1) == size .. "-" then return size end end
  local b = prototypes.entity[name].collision_box
  return S.asteroid_size(math.max(math.abs(b.left_top.x), math.abs(b.left_top.y), math.abs(b.right_bottom.x), math.abs(b.right_bottom.y)))
end

------------------------------------------------------------------------------------------------
-- What it turns into
------------------------------------------------------------------------------------------------
-- (pure, for the tests) The ore of an asteroid, by its name and a roll 0 .. 1; there(ore): whether there is such.
function ML.ore_of(name, roll, there)
  local list
  for kind, l in pairs(M.ores) do if name:find(kind, 1, true) then list = l end end
  for _, o in ipairs(list or {}) do
    if there(o[1]) and roll < o[2] then return o[1] end
    roll = roll - o[2]
  end
  for _, o in ipairs(list or {}) do if there(o[1]) then return o[1] end end
  return there(M.other) and M.other or nil
end
local function there(ore)
  local p = prototypes.entity[ore]
  return p ~= nil and p.type == "resource"
end

function ML.amount_of(name, size)
  return math.floor((S.SLINGER.mass_of[name] or S.SLINGER.mass[size]) / M.per + 0.5)
end

-- (pure, for the tests) The tiles round the middle, the nearest to it first: { dx, dy, d } (d: 1 at the
-- patch's ragged edge), out to three times as far; and how many of them are within the edge.
function ML.shape(width, phases)
  local R, out, n = width / 2, {}, 0
  local reach = math.ceil(R * 3)
  for dx = -reach, reach do
    for dy = -reach, reach do
      local t = math.atan2(dy, dx)
      local edge = R * (1 + 0.14 * (math.sin(2 * t + phases[1]) + 0.7 * math.sin(3 * t + phases[2]) + 0.5 * math.sin(5 * t + phases[3])) / 2.2)
      local d = math.sqrt(dx * dx + dy * dy) / edge
      if d < 1 then n = n + 1 end
      if d <= 3 then out[#out + 1] = { dx, dy, d } end
    end
  end
  table.sort(out, function(a, b)
    if a[3] ~= b[3] then return a[3] < b[3] end
    if a[1] ~= b[1] then return a[1] < b[1] end
    return a[2] < b[2]
  end)
  return out, n
end

-- An ore patch of total, about width tiles wide, richest in the middle. On tiles ore cannot lie on (a
-- liquid, another ore) none: as many further out instead; on the same ore it is added. Returns the tiles.
function ML.patch(surface, pos, ore, total, width)
  local tau = 2 * math.pi
  local list, n = ML.shape(width, { math.random() * tau, math.random() * tau, math.random() * tau })
  local cx, cy = math.floor(pos.x), math.floor(pos.y)
  local reach = math.ceil(width * 1.5) + 1
  local lying = {}
  for _, e in pairs(surface.find_entities_filtered({ type = "resource",
    area = { { cx - reach, cy - reach }, { cx + reach + 1, cy + reach + 1 } } })) do
    lying[math.floor(e.position.x) .. "," .. math.floor(e.position.y)] = e
  end
  local spots, sum = {}, 0
  for _, q in ipairs(list) do
    if #spots >= n then break end
    local x, y = cx + q[1], cy + q[2]
    local e = lying[x .. "," .. y]
    local at = { x = x + 0.5, y = y + 0.5 }
    if (e and e.name == ore) or (not e and surface.can_place_entity({ name = ore, position = at })) then
      -- (as rich as its place in the patch: the ones put further out take the edge's)
      local w = math.max(0.03, 1 - list[#spots + 1][3]) * (0.75 + 0.5 * math.random())
      spots[#spots + 1] = { at = at, e = e, w = w }
      sum = sum + w
    end
  end
  for _, s in ipairs(spots) do
    local amount = math.max(1, math.floor(total * s.w / sum + 0.5))
    if s.e then s.e.amount = s.e.amount + amount
    else
      surface.create_entity({ name = ore, position = s.at, amount = amount, enable_tree_removal = false,
        enable_cliff_removal = false, snap_to_tile_center = true })
    end
  end
  return #spots
end

------------------------------------------------------------------------------------------------
-- The asteroid under a beam
------------------------------------------------------------------------------------------------
-- The nearest one the oval of a beam at pos reaches (radius wide, squash as tall), or nil.
function ML.under(surface, pos, radius, squash)
  local st = storage.slinger
  if not (st and st.left and next(st.left)) then return nil end
  local best, near
  for _, e in pairs(surface.find_entities_filtered({ type = "simple-entity", position = pos, radius = radius + 6 })) do
    if e.valid and S.is_left(e.name) then
      local size = size_of(S.left_asteroid(e.name))
      local d = U.oval_distance(pos, e.position, squash)
      if d <= radius + (S.SLINGER.left.body[size] or 1) * 0.5 and (not near or d < near) then best, near = e, d end
    end
  end
  return best
end

-- Those in an area the force knows of, for a selective strike: { { e, melt = true } ... }.
function ML.targets(force, surface, area)
  local out = {}
  local st = storage.slinger
  if not (st and st.left and next(st.left)) then return out end
  for _, e in pairs(surface.find_entities_filtered({ type = "simple-entity", area = area })) do
    local p = e.position
    if S.is_left(e.name) and force.is_chunk_charted(surface, { math.floor(p.x / 32), math.floor(p.y / 32) }) then
      out[#out + 1] = { e = e, melt = true }
    end
  end
  return out
end

local function look(rec, e)
  local m = rec.melt
  local u = math.min(1, m.photons / m.need)
  local sx = 1 - M.shrink * u
  local sy = sx * (1 - M.sink * u)
  local dy = m.reach * (1 - sy) -- (its foot stays where it is)
  local function put(o, x, y)
    if o and o.valid then
      o.target = { entity = e, offset = { x, y } }
      o.x_scale, o.y_scale = sx, sy
    end
  end
  put(m.sprite, 0, dy)
  put(m.shade, m.reach * 0.2 * sx, dy + m.reach * 0.12 * sy)
  if m.text and m.text.valid then m.text.text = { "iosys-gui.melt-progress", { "entity-name." .. m.ore }, math.floor(u * 100) } end
  local c = rec.crater and storage.impact_craters[rec.crater]
  if c then
    if not (c.rock and c.rock.valid) then
      local hot
      hot, c.hot = CT.rock_sprite(m.name)
      c.rock = rendering.draw_sprite({ sprite = hot, surface = e.surface, target = { entity = e, offset = { 0, dy } },
        tint = { 0, 0, 0, 0 }, render_layer = "higher-object-under", light_mode = "glow" })
    end
    put(c.rock, 0, dy)
    CT.reheat(rec.crater, 0.6 + 0.4 * u)
  end
end

-- It begins to melt: the twin in its place. Returns it and its record, or nil (no ore for it here).
local function begin(e)
  local st = storage.slinger
  local number = script.register_on_object_destroyed(e)
  local rec = st.left[number] or {}
  if rec.melt then return e, rec end
  local name = S.left_asteroid(e.name)
  local size = size_of(name)
  local ore = ML.ore_of(name, math.random(), there)
  if not (size and ore and prototypes.entity[S.ASTEROID_MELT .. name]) then return nil end
  local variation = e.graphics_variation or 1
  local sprite = S.HELD_SPRITE .. name .. "-" .. variation
  if not helpers.is_valid_sprite_path(sprite) then sprite = S.HELD_SPRITE .. name end
  if not helpers.is_valid_sprite_path(sprite) then return nil end
  local surface = e.surface
  local new = surface.create_entity({ name = S.ASTEROID_MELT .. name, position = e.position, force = "neutral" })
  if not new then return nil end
  new.health = e.health
  local reach = new.prototype.selection_box.right_bottom.y
  rec.melt = { photons = 0, ore = ore, need = M.photons[size], name = sprite, reach = reach, asteroid = name, size = size,
    shade = rendering.draw_sprite({ sprite = sprite, surface = surface, target = new, tint = { 0, 0, 0, 0.45 }, render_layer = "object" }),
    sprite = rendering.draw_sprite({ sprite = sprite, surface = surface, target = new, render_layer = "object" }),
    text = rendering.draw_text({ text = "", surface = surface, target = { entity = new, offset = { 0, -reach - 1 } }, color = { 1, 0.9, 0.75 },
      scale = 1.5, alignment = "center", vertical_alignment = "bottom", scale_with_zoom = true }) }
  local c = rec.crater and storage.impact_craters[rec.crater]
  if c then
    c.entity = new
    if c.rock and c.rock.valid then c.rock.destroy() end
    c.rock, c.rock_start = nil, nil
  end
  st.left[number] = nil
  st.left[script.register_on_object_destroyed(new)] = rec
  ML.on_swap(e, new)
  e.destroy()
  return new, rec
end

-- One hit of a beam of this radius at pos taking this many photons. on: whether it melts them (its player's
-- button). Returns nil: nothing for it here; "stood": it stood on one before the research; "melting";
-- "done" and the ore: it is an ore patch now.
function ML.hit(force, surface, pos, radius, power, on)
  local known = ML.researched(force)
  if known and not on then return nil end
  if not known and not (U.researched(force, S.TECH_SLINGER) and U.researched(force, S.TECH_EVAPORATE)) then return nil end
  local e = ML.under(surface, pos, radius, S.CHELIOS.beam_squash)
  if not e then return nil end
  if not known then return "stood" end
  local rec
  e, rec = begin(e)
  if not e then return nil end
  local m = rec.melt
  m.photons = m.photons + power
  if m.photons < m.need then
    look(rec, e)
    return "melting"
  end
  local at = e.position
  if rec.crater then CT.reheat(rec.crater, 0.8) end
  e.destroy() -- (what is drawn goes with it; its crater in its time: scripts/slinger.lua SL.left_gone)
  ML.patch(surface, at, m.ore, ML.amount_of(m.asteroid, m.size), M.width[m.size])
  return "done", m.ore
end

-- A beam of the force stood on one for this many ticks before the research: counted for its trigger.
function ML.count(force, surface, ticks)
  if not U.trigger_research(S.TECH_MELT) or ML.researched(force) then return end
  storage.melt_ticks = storage.melt_ticks or {}
  local t = (storage.melt_ticks[force.index] or 0) + ticks
  local whole = math.floor(t / 60)
  if whole > 0 then force.get_item_production_statistics(surface).on_flow(S.ASTEROID_HEATED, whole) end
  storage.melt_ticks[force.index] = t - whole * 60
end

return ML
