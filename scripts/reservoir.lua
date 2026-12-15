-- Asteroid Slinger: what an asteroid with the catalyst leaves (docs/asteroid-slinger.md).
-- (A medium one's, 2026-12-15: small and round -- not fitted to the cliffs' grid, no cliffs.)
-- Where the liquid lies under the ground (lava, oil, ammonia; or a lake reaching into it): a reservoir --
-- a ragged circle of the planet's own liquid (S.SLINGER.reservoir; a big one's: its big) fills from the
-- outside in over a few seconds, starting a moment after the impact.
-- On solid ground (a planet of water: Nauvis, Gleba): a dry crater (2026-12-15) -- the same circle fitted
-- to the cliffs' 4-tile grid, dug from its middle out: a floor of ours (S.CRATER_FLOOR: walked on, not
-- built on, landfill only), a broken ring of cliffs round it, a shade laid on it, the asteroid left in
-- its middle. Remembered (storage.craters) only for its shade, which fades as its floor is covered,
-- and to turn its floor back when the mod is to be removed.
-- What stands where either comes is destroyed (it dies, so kill records and other mods know), and
-- what is left over -- ghosts, remains, items on the ground, ore, cliffs, decoratives -- is cleared.
-- A planet with no liquid of its own gets neither: only the impact. Nor does a place within
-- S.SLINGER.crater.spawn tiles of where players start (the map setting S.CRATER_SPAWN_GUARD).
--
-- The liquid of each planet is chosen when the game loads (prototypes/reservoir_tiles.lua, mod-data):
-- { deep = { tile, ... }, mid = { ... }, edge = { ... }, dry = true or nil, lake = { tile, ... } };
-- where a band has several, the one most common round the impact.
--
-- storage.reservoirs = { [id] = job }: job = { surface_index, x, y, size, dry, phases, start_tick, strike,
--   (once begun) xs, ys, bands, names, per, steps, step, buckets, kills, (dry) tally }
-- storage.craters = { [id] = { surface_index, x, y, r, reach, total, left, ground, shade } }: the dry
--   ones; left of total floor tiles within r still bare, ground: what most of it was dug out of.
local S = require("shared")

local RS = {}
local C = S.SLINGER.reservoir
local CR = S.SLINGER.crater

function RS.cfg(size) return size == "big" and C.big or size == "medium" and C.medium or C end

function RS.init()
  storage.reservoirs = storage.reservoirs or {}
  storage.next_reservoir = storage.next_reservoir or 0
  storage.craters = storage.craters or {}
  storage.next_crater = storage.next_crater or 0
end

------------------------------------------------------------------------------------------------
-- Shape (pure, for the tests)
------------------------------------------------------------------------------------------------
-- The edge's distance from the middle at angle t: the radius, give or take rough (three waves with
-- the given phases).
function RS.edge_at(t, phases, cfg)
  cfg = cfg or C
  local w = math.sin(2 * t + phases[1]) + 0.7 * math.sin(3 * t + phases[2]) + 0.5 * math.sin(5 * t + phases[3])
  return cfg.radius + cfg.rough * w / 2.2
end

-- The tiles of a reservoir round tile (cx, cy) (its middle at cx + 0.5, cy + 0.5), outside first:
-- xs, ys, bands (1 deep, 2 mid, 3 edge). Filed by how far in from the edge, a quarter tile a bin,
-- rather than sorted, and a few rows at a time (RS.shape_rows), so no tick of the game does much.
-- snap = { cx, cy } (a dry crater): each tile as the 4 x 4 cell of the cliffs' grid it is in -- in or
-- out by the cell's middle, so its edge runs where the cliffs stand (RS.cells).
local BIN = 4
local SNAP = 3
-- (the cliffs' grid: its corners at tiles 4k + GRID -- where the game puts a cliff, seen in the game)
local GRID = 2
RS.GRID = GRID
function RS.reach(cfg, snap) cfg = cfg or C; return math.ceil(cfg.radius + cfg.rough) + 1 + (snap and SNAP or 0) end

-- Rows dx = from .. to of the square round the middle, into bins.
function RS.shape_rows(bins, from, to, phases, cfg, snap)
  cfg = cfg or C
  local reach = RS.reach(cfg, snap)
  local edge_w, mid_w, out = cfg.edge, cfg.edge + cfg.mid, cfg.radius + cfg.rough
  local sqrt, atan2, floor = math.sqrt, math.atan2, math.floor
  for dx = math.max(from, -reach), math.min(to, reach) do
    local ex = dx
    if snap then ex = floor((snap[1] + dx - GRID) / 4) * 4 + GRID + 2 - (snap[1] + 0.5) end
    for dy = -reach, reach do
      local ey = dy
      if snap then ey = floor((snap[2] + dy - GRID) / 4) * 4 + GRID + 2 - (snap[2] + 0.5) end
      local d = sqrt(ex * ex + ey * ey)
      if d <= out then
        local e = RS.edge_at(atan2(ey, ex), phases, cfg)
        if d <= e then
          local depth = e - d -- (how far in from the edge)
          local band = depth < edge_w and 3 or depth < mid_w and 2 or 1
          local k = floor(depth * BIN)
          local b = bins[k]
          if not b then b = {}; bins[k] = b end
          b[#b + 1] = dx; b[#b + 1] = dy; b[#b + 1] = band
        end
      end
    end
  end
end

-- The bins in order: xs, ys, bands round tile (cx, cy).
function RS.shape_list(bins, cx, cy, cfg)
  local xs, ys, bands, n = {}, {}, {}, 0
  for k = 0, math.floor(2 * RS.reach(cfg) * BIN) do
    local b = bins[k]
    if b then
      for i = 1, #b, 3 do
        n = n + 1
        xs[n], ys[n], bands[n] = cx + b[i], cy + b[i + 1], b[i + 2]
      end
    end
  end
  return xs, ys, bands
end

-- All of it at once (the tests).
function RS.shape(cx, cy, phases, cfg, snap)
  local bins = {}
  RS.shape_rows(bins, -RS.reach(cfg, snap), RS.reach(cfg, snap), phases, cfg, snap)
  return RS.shape_list(bins, cx, cy, cfg)
end

------------------------------------------------------------------------------------------------
-- The dry crater's ring of cliffs (pure, for the tests)
------------------------------------------------------------------------------------------------
-- Cliffs stand on a 4-tile grid, each a piece of a path from one side to another ("west-to-east",
-- "north-to-west", ..., its ends "x-to-none" and "none-to-x"). The crater is the cells of that grid whose
-- middle is in the circle; the ring is their outline, walked with the crater on the right hand (so its
-- low side faces in -- inside_low; the other way round the high side would).
local function key(i, j) return (i + 32768) * 65536 + (j + 32768) end
local DIR = { east = { 1, 0 }, south = { 0, 1 }, west = { -1, 0 }, north = { 0, -1 } }
local OPP = { east = "west", west = "east", north = "south", south = "north" }

-- The cells (i, j: tiles 4i + GRID .. 4i + GRID + 3, and so down) of a crater round tile (cx, cy): set, list.
function RS.cells(cx, cy, phases, cfg)
  cfg = cfg or C
  local set, list = {}, {}
  local reach = RS.reach(cfg, true)
  local mx, my = cx + 0.5, cy + 0.5
  for i = math.floor((cx - reach - GRID) / 4), math.floor((cx + reach - GRID) / 4) do
    for j = math.floor((cy - reach - GRID) / 4), math.floor((cy + reach - GRID) / 4) do
      local ex, ey = 4 * i + GRID + 2 - mx, 4 * j + GRID + 2 - my
      local d = math.sqrt(ex * ex + ey * ey)
      if d <= cfg.radius + cfg.rough and d <= RS.edge_at(math.atan2(ey, ex), phases, cfg) then
        set[key(i, j)] = true
        list[#list + 1] = { i, j }
      end
    end
  end
  return set, list
end

-- Their outline: loops of nodes { i, j (the grid corner at tile 4i + GRID, 4j + GRID), into, out (the ways the path
-- comes and goes: "east", ...) }, each loop in the order walked.
function RS.ring(list, set, inside_low)
  local nodes, order = {}, {}
  local function node(i, j)
    local k = key(i, j)
    local n = nodes[k]
    if not n then n = { i = i, j = j }; nodes[k] = n; order[#order + 1] = n end
    return n
  end
  local function edge(i1, j1, i2, j2, dir)
    if not inside_low then i1, j1, i2, j2, dir = i2, j2, i1, j1, OPP[dir] end
    node(i1, j1).out = dir
    node(i2, j2).into = dir
  end
  for _, c in ipairs(list) do
    local i, j = c[1], c[2]
    if not set[key(i, j - 1)] then edge(i, j, i + 1, j, "east") end
    if not set[key(i + 1, j)] then edge(i + 1, j, i + 1, j + 1, "south") end
    if not set[key(i, j + 1)] then edge(i + 1, j + 1, i, j + 1, "west") end
    if not set[key(i - 1, j)] then edge(i, j + 1, i, j, "north") end
  end
  -- (where the set holds cells beyond the list -- an older crater's, RS.raise_cliffs -- the outline
  -- is not closed: those pieces first, each from its open end -- loop.open)
  local loops = {}
  local function walk(start, open)
    local loop, n = { open = open or nil }, start
    while n and not n.seen and n.out do
      n.seen = true
      loop[#loop + 1] = n
      local d = DIR[n.out]
      n = nodes[key(n.i + d[1], n.j + d[2])]
    end
    if loop[1] then loops[#loops + 1] = loop end
  end
  for _, start in ipairs(order) do
    if not start.seen and start.out and not start.into then walk(start, true) end
  end
  for _, start in ipairs(order) do
    if not start.seen and start.out and start.into then walk(start, false) end
  end
  return loops
end

-- Which of a loop's n pieces stand: gaps of CR.gap pieces every CR.gap_every or so (about a third of
-- it open, as the game's own cliffs; no gap narrower than two pieces). rnd(a, b): a whole number.
function RS.gaps(n, rnd)
  local present = {}
  for k = 1, n do present[k] = true end
  local g = math.floor(n / CR.gap_every + 0.5)
  if g < 1 or n < 8 then return present end
  for k = 0, g - 1 do
    local start = math.floor(k * n / g) + rnd(0, 2)
    for m = 0, rnd(CR.gap[1], CR.gap[2]) - 1 do present[(start + m) % n + 1] = false end
  end
  return present
end

-- A piece's name: how it comes and goes, "none" where its neighbour does not stand.
function RS.piece(node, before, after)
  return (before and OPP[node.into] or "none") .. "-to-" .. (after and node.out or "none")
end

------------------------------------------------------------------------------------------------
-- The planet's liquid
------------------------------------------------------------------------------------------------
-- (read once a session: reading the mod data copies all of it each time. The same in every game of
-- the same mods, so keeping it outside storage is safe.)
local liquids
local function liquids_of(planet)
  if liquids == nil then
    local m = prototypes.mod_data and prototypes.mod_data[S.MOD_DATA]
    liquids = m and m.data and m.data.reservoir or false
  end
  return liquids and planet and liquids[planet] or nil
end

-- The tile of a band: the only one, or the one most common round the impact (the first if none is).
local function pick(surface, x, y, names)
  local ok = {}
  for _, n in ipairs(names or {}) do if prototypes.tile[n] then ok[#ok + 1] = n end end
  if #ok <= 1 then return ok[1] end
  local best, most = ok[1], 0
  for _, n in ipairs(ok) do
    local c = surface.count_tiles_filtered({ position = { x, y }, radius = 96, name = n })
    if c > most then best, most = n, c end
  end
  return best
end

-- The three tiles of a reservoir there (deep, mid, edge), or nil: no liquid on that planet.
function RS.tiles_for(surface, x, y)
  local planet = surface.planet and surface.planet.name
  local l = liquids_of(planet)
  if not l then return nil end
  local deep = pick(surface, x, y, l.deep)
  if not deep then return nil end
  local mid = pick(surface, x, y, l.mid) or deep
  local edge = pick(surface, x, y, l.edge) or mid
  return { deep, mid, edge }
end

------------------------------------------------------------------------------------------------
-- Where it may be
------------------------------------------------------------------------------------------------
local FLOORS
local function floors()
  if not FLOORS then
    FLOORS = {}
    for _, n in pairs(S.CRATER_FLOOR) do if prototypes.tile[n] then FLOORS[#FLOORS + 1] = n end end
  end
  return FLOORS
end
local function floor_of(planet)
  local n = S.CRATER_FLOOR[planet] or S.CRATER_FLOOR.default
  return prototypes.tile[n] and n or nil
end

-- Near where players start (a force with players, not the enemy's nor the neutral one; asked of the
-- game each time: another mod may have moved it): no ground is changed. The map setting turns it off.
function RS.guarded(surface, x, y, cfg)
  local g = settings.global[S.CRATER_SPAWN_GUARD]
  if g and g.value == false then return false end
  local reach = cfg.radius + cfg.rough + CR.spawn
  for _, force in pairs(game.forces) do
    if force.name ~= "enemy" and force.name ~= "neutral" and #force.players > 0 then
      local p = force.get_spawn_position(surface)
      if p and (p.x - x) ^ 2 + (p.y - y) ^ 2 < reach * reach then return true end
    end
  end
  return false
end

local function tell(strike, msg)
  local p = strike.player_index and game.get_player(strike.player_index)
  if p and p.connected then p.print(msg, { skip = defines.print_skip.never }) return end
  local force = game.forces[strike.force_index]
  if force then force.print(msg) end
end

-- A lake reaching into the circle (its deep water): the crater fills at once, a reservoir.
local function lake_in(surface, x, y, cfg, l)
  local names = {}
  for _, n in ipairs(l.lake or l.deep or {}) do if prototypes.tile[n] then names[#names + 1] = n end end
  return names[1] ~= nil and surface.count_tiles_filtered({ position = { x, y }, radius = cfg.radius, name = names }) > 0
end

------------------------------------------------------------------------------------------------
-- Filling it, digging it
------------------------------------------------------------------------------------------------
-- An asteroid with the catalyst landed (scripts/kinetic.lua K.impact): its reservoir or crater begins
-- after its delay.
function RS.start(strike)
  local surface = game.surfaces[strike.surface_index]
  if not surface then return end
  local a = S.AMMO[strike.ammo]
  local size = a and a.asteroid
  local sized = size == "big" or size == "huge" or size == "medium"
  local planet = surface.planet and surface.planet.name
  local l = liquids_of(planet)
  local x, y = math.floor(strike.position.x), math.floor(strike.position.y)
  local cfg = RS.cfg(size)
  local guarded = l and sized and not storage.uninstall and RS.guarded(surface, x + 0.5, y + 0.5, cfg)
  if guarded then tell(strike, { "iosys-msg.crater-spawn" }) end
  if not l or guarded or storage.uninstall or not sized then
    -- (no crater: left as any asteroid is, by the ground it landed on)
    if RS.on_strike_left then RS.on_strike_left(strike)
    elseif RS.on_left then RS.on_left(surface, strike.position, strike, false) end
    return
  end
  RS.init()
  local dry = l.dry and floor_of(planet) and not lake_in(surface, x + 0.5, y + 0.5, cfg, l) or nil
  storage.next_reservoir = storage.next_reservoir + 1
  local tau = 2 * math.pi
  storage.reservoirs[storage.next_reservoir] = {
    surface_index = strike.surface_index,
    x = x, y = y, size = size, dry = dry and true or nil,
    pit = l.dry and true or nil, -- (dug in solid ground: what fills it runs in, the asteroid lies on its floor)
    snap = dry and not cfg.round or false, -- (fitted to the cliffs' grid: one that gets cliffs)
    phases = { math.random() * tau, math.random() * tau, math.random() * tau },
    start_tick = game.tick + cfg.delay,
    bins = {}, row = -RS.reach(cfg, dry and not cfg.round), -- (its shape, worked out a few rows a tick while it waits)
    strike = {
      force_index = strike.force_index, ammo = strike.ammo, from_surface = strike.from_surface,
      player_index = strike.player_index, weapon = strike.weapon, asteroid = strike.asteroid, look = strike.look,
    },
  }
end

-- What is cleared away rather than destroyed (no health, or remains).
local CLEAR = {
  ["entity-ghost"] = true, ["tile-ghost"] = true, ["item-entity"] = true, ["corpse"] = true,
  ["resource"] = true, ["item-request-proxy"] = true, ["deconstructible-tile-proxy"] = true,
}
local CLEAR_LIST = {}
for t in pairs(CLEAR) do CLEAR_LIST[#CLEAR_LIST + 1] = t end

-- (passing effects that the search leaves out: they go by themselves)
local PASSING = { "explosion", "particle-source", "smoke-with-trigger", "projectile", "sticker", "speech-bubble",
  "highlight-box", "fire", "stream", "beam", "artillery-projectile" }

-- (rows of the shape worked out a tick, while it waits for its start)
local ROWS = 3

-- (bins of the shape put in order a tick)
local BINS = 24

-- Once the shape is done: its tiles in order (on ground that was made), a few bins a tick, and the
-- planet's liquid (a dry one: its floor). false: nothing to fill; true: done; nil: more next tick.
local function begin(job, surface)
  local cfg = RS.cfg(job.size)
  local o = job.order
  if not o then
    local tiles
    if job.dry then
      local f = floor_of(surface.planet and surface.planet.name)
      tiles = f and { f, f, f }
    else
      tiles = RS.tiles_for(surface, job.x + 0.5, job.y + 0.5)
    end
    if not tiles then return false end
    o = { k = 0, last = math.floor(2 * RS.reach(cfg) * BIN), made = {}, xs = {}, ys = {}, bands = {}, names = tiles }
    job.order = o
  end
  -- (ground never made, even after the request at firing: left as it is)
  local bins, made, xs, ys, bands, cx, cy = job.bins, o.made, o.xs, o.ys, o.bands, job.x, job.y
  local floor, n = math.floor, #xs
  for k = o.k, math.min(o.k + BINS - 1, o.last) do
    local b = bins[k]
    if b then
      for i = 1, #b, 3 do
        local x, y = cx + b[i], cy + b[i + 1]
        local cxk, cyk = floor(x / 32), floor(y / 32)
        local ck = cxk * 100000 + cyk
        local m = made[ck]
        if m == nil then m = surface.is_chunk_generated({ cxk, cyk }); made[ck] = m end
        if m then n = n + 1; xs[n], ys[n], bands[n] = x, y, b[i + 2] end
      end
      bins[k] = nil
    end
  end
  o.k = o.k + BINS
  if o.k <= o.last then return nil end
  job.bins, job.order = nil, nil
  if n == 0 then return false end
  -- (a dry one is dug from its middle out)
  if job.dry then
    for i = 1, floor(n / 2) do
      local j = n + 1 - i
      xs[i], xs[j], ys[i], ys[j] = xs[j], xs[i], ys[j], ys[i]
    end
    job.tally = {}
  end
  local tiles, per = o.names, math.ceil(n / (job.dry and cfg.dig or cfg.fill))
  job.xs, job.ys, job.bands, job.names = xs, ys, bands, tiles
  job.per, job.steps, job.step, job.kills = per, math.ceil(n / per), 0, 0
  job.nameset = { [tiles[1]] = true, [tiles[2]] = true, [tiles[3]] = true }
  return true
end

-- Second tick: what stands there filed by the step its first tile is flooded at.
local function file(job, surface)
  local kxs, kys, n, per = job.xs, job.ys, #job.xs, job.per
  -- the step each tile floods at, by its place in a grid round the middle
  local reach = RS.reach(RS.cfg(job.size), job.snap)
  local side = 2 * reach + 1
  local at = {}
  for i = 1, n do at[(kxs[i] - job.x + reach) * side + (kys[i] - job.y + reach)] = math.floor((i - 1) / per) + 1 end
  local function step_of(x1, y1, x2, y2)
    local best
    for x = math.floor(x1), math.ceil(x2) - 1 do
      for y = math.floor(y1), math.ceil(y2) - 1 do
        local dx, dy = x - job.x + reach, y - job.y + reach
        if dx >= 0 and dx < side and dy >= 0 and dy < side then
          local s = at[dx * side + dy]
          if s and (not best or s < best) then best = s end
        end
      end
    end
    return best
  end
  local buckets = {}
  for _, e in pairs(surface.find_entities_filtered({ position = { job.x + 0.5, job.y + 0.5 }, radius = reach + 2, type = PASSING, invert = true })) do
    if e.valid and e.type ~= "character-corpse" then
      local b = e.bounding_box
      local s = step_of(b.left_top.x, b.left_top.y, math.max(b.right_bottom.x, b.left_top.x + 0.01), math.max(b.right_bottom.y, b.left_top.y + 0.01))
      if s then
        buckets[s] = buckets[s] or {}
        table.insert(buckets[s], e)
      end
    end
  end
  job.buckets = buckets
end

-- One thing where the liquid comes: destroyed (it dies) or cleared. Returns whether it died.
local function take(e, force, job)
  if not e.valid then return false end
  local t = e.type
  if t == "cliff" then e.destroy({ do_cliff_correction = true }); return false end
  if CLEAR[t] then e.destroy({ raise_destroy = true }); return false end
  if e.is_entity_with_health then
    if e.destructible then
      local enemy = force.is_enemy(e.force)
      if e.die(force) then
        if enemy then job.kills = job.kills + 1 end
        return true
      end
    end
    if e.valid then e.destroy({ raise_destroy = true }) end
  end
  -- (anything else -- smoke, projectiles -- is left; what collides goes with the tiles)
  return false
end

-- Remains, items and ghosts in an area that now stand in the reservoir's liquid: cleared.
local function clear_in(surface, job, area)
  for _, e in pairs(surface.find_entities_filtered({ area = area, type = CLEAR_LIST })) do
    if e.valid then
      local p = e.position
      local tile = surface.get_tile(math.floor(p.x), math.floor(p.y))
      -- (not the picture of an asteroid left under an earlier reservoir)
      if tile.valid and job.nameset[tile.name] and not (e.type == "corpse" and S.is_left(e.name)) then
        e.destroy({ raise_destroy = true })
      end
    end
  end
end

-- One step of a job: the things filed for it, then its tiles. Returns true when it is done.
local function advance(job, surface, force)
  job.step = job.step + 1
  local died
  for _, e in ipairs(job.buckets[job.step] or {}) do
    if e.valid then
      local b = e.bounding_box
      if take(e, force, job) then
        died = died or { b.left_top.x, b.left_top.y, b.right_bottom.x, b.right_bottom.y }
        died[1], died[2] = math.min(died[1], b.left_top.x), math.min(died[2], b.left_top.y)
        died[3], died[4] = math.max(died[3], b.right_bottom.x), math.max(died[4], b.right_bottom.y)
      end
    end
  end
  job.buckets[job.step] = nil
  local tiles = {}
  local first = (job.step - 1) * job.per + 1
  for i = first, math.min(job.step * job.per, #job.xs) do
    tiles[#tiles + 1] = { name = job.names[job.bands[i]], position = { job.xs[i], job.ys[i] } }
  end
  -- (a dry one: the ground each tile was, kept under its floor -- the tile hidden under it -- for the
  -- landfill laid on it to be taken up again, RS.tiles_built; what was a floor already keeps its own)
  local under
  if job.dry and tiles[1] then
    under = {}
    local tally = job.tally
    for i, t in ipairs(tiles) do
      local p = t.position
      local name = surface.get_tile(p[1], p[2]).name
      local u
      if S.is_crater_floor(name) then
        u = surface.get_hidden_tile(p)
      else
        u = surface.get_double_hidden_tile(p) or surface.get_hidden_tile(p) or name
        if S.is_crater_floor(u) then u = name end
        tally[u] = (tally[u] or 0) + 1
      end
      under[i] = u or false
    end
  end
  if tiles[1] then surface.set_tiles(tiles, true, true, true, true) end
  if under then
    for i, t in ipairs(tiles) do
      if under[i] then surface.set_hidden_tile(t.position, under[i]) end
    end
  end
  -- what those that died left behind
  if died then
    clear_in(surface, job, { { died[1] - 1, died[2] - 1 }, { died[3] + 1, died[4] + 1 } })
  end
  return job.step >= job.steps
end

------------------------------------------------------------------------------------------------
-- The dry crater: its cliffs, its shade, what is remembered of it
------------------------------------------------------------------------------------------------
local function cliff_name(surface)
  local m = surface.map_gen_settings
  local name = m and m.cliff_settings and m.cliff_settings.name or "cliff"
  local p = prototypes.entity[name]
  if not (p and p.type == "cliff") then name = "cliff"; p = prototypes.entity[name] end
  return p and p.type == "cliff" and name or nil
end

-- Its ring (RS.ring), broken by gaps (RS.gaps) and where something built stands. Returns how many pieces.
function RS.raise_cliffs(surface, job)
  local name = cliff_name(surface)
  if not name then return 0 end
  local set, list = RS.cells(job.x, job.y, job.phases, RS.cfg(job.size))
  -- (an older crater it runs into: no cliffs between the two, only round both)
  for _, c in ipairs(list) do
    for _, d in pairs(DIR) do
      local i, j = c[1] + d[1], c[2] + d[2]
      if not set[key(i, j)] then
        local t = surface.get_tile(4 * i + GRID + 2, 4 * j + GRID + 2)
        if t.valid and S.is_crater_floor(t.name) then set[key(i, j)] = true end
      end
    end
  end
  local made = 0
  for _, loop in ipairs(RS.ring(list, set, CR.inside_low)) do
    local n = #loop
    local present = RS.gaps(n, math.random)
    for k = 1, n do
      if present[k] then
        for _, e in pairs(surface.find_entities_filtered({ position = { 4 * loop[k].i + GRID, 4 * loop[k].j + GRID }, radius = 2.5 })) do
          if e.valid and e.prototype.is_building then present[k] = false; break end
        end
      end
    end
    local function stands(k)
      if loop.open and (k < 1 or k > n) then return false end
      return present[(k - 1) % n + 1]
    end
    for k = 1, n do
      local before, after = stands(k - 1), stands(k + 1)
      -- (a piece by itself has no way to stand)
      if present[k] and (before or after) then
        local node = loop[k]
        local ok, e = pcall(surface.create_entity, { name = name, position = { 4 * node.i + GRID, 4 * node.j + GRID + 0.5 },
          cliff_orientation = RS.piece(node, before, after) })
        if ok and e then made = made + 1 end
      end
    end
  end
  return made
end

-- A crater's shade as much as is left of its floor; none left (counted again: another crater or a
-- reservoir may have taken some): forgotten.
local function shade(surface, id, c)
  if c.left <= 0 then
    c.left = surface.count_tiles_filtered({ position = { c.x, c.y }, radius = c.r, name = floors() })
  end
  if c.left <= 0 then
    if c.shade and c.shade.valid then c.shade.destroy() end
    storage.craters[id] = nil
    return
  end
  if c.shade and c.shade.valid then
    local a = math.min(1, c.left / c.total)
    c.shade.color = { a, a, a, a }
  end
end

-- The craters near a place counted again (a crater or a reservoir made over them).
local function recount(surface, x, y, reach)
  for id, c in pairs(storage.craters or {}) do
    if c.surface_index == surface.index and (c.x - x) ^ 2 + (c.y - y) ^ 2 <= (reach + c.reach) ^ 2 then
      c.left = surface.count_tiles_filtered({ position = { c.x, c.y }, radius = c.r, name = floors() })
      shade(surface, id, c)
    end
  end
end

local function remember(job, surface)
  RS.init()
  local cfg = RS.cfg(job.size)
  local x, y = job.x + 0.5, job.y + 0.5
  local total = surface.count_tiles_filtered({ position = { x, y }, radius = cfg.radius, name = floors() })
  if total <= 0 then return end
  local ground, most = nil, 0
  for name, n in pairs(job.tally or {}) do
    if n > most and prototypes.tile[name] then ground, most = name, n end
  end
  local sh = CR.shade
  local k = cfg.radius * sh.fit * 32 / sh.radius
  storage.next_crater = storage.next_crater + 1
  storage.craters[storage.next_crater] = {
    surface_index = surface.index, x = x, y = y, r = cfg.radius, reach = RS.reach(cfg, true),
    total = total, left = total, ground = ground,
    shade = rendering.draw_sprite({ sprite = S.CRATER_SHADE, surface = surface, target = { x, y },
      x_scale = k, y_scale = k, render_layer = sh.layer }),
  }
end

-- The last step done: everything left in the liquid cleared (the impact's flames on it too), and the
-- kills recorded.
local function finish(job, surface)
  local span = RS.reach(RS.cfg(job.size), job.snap)
  local reach = span + 1
  local area = { { job.x - reach, job.y - reach }, { job.x + reach + 1, job.y + reach + 1 } }
  clear_in(surface, job, area)
  for _, e in pairs(surface.find_entities_filtered({ area = area, type = "fire" })) do
    local p = e.position
    local tile = surface.get_tile(math.floor(p.x), math.floor(p.y))
    if tile.valid and job.nameset[tile.name] then e.destroy() end
  end
  if job.kills > 0 and RS.on_kills then RS.on_kills(job.strike, surface, job.kills, 0) end
  recount(surface, job.x + 0.5, job.y + 0.5, span)
  if job.dry then
    if job.snap then RS.raise_cliffs(surface, job) end
    remember(job, surface)
    -- (the asteroid itself in its middle, on the floor: no mark under it -- the impact's went with the ground)
    if RS.on_left then RS.on_left(surface, { x = job.x + 0.5, y = job.y + 0.5 }, job.strike, false, true) end
    return
  end
  -- (the asteroid itself in its middle, under the liquid, where a lake ran into a crater dug in solid
  -- ground: scripts/slinger.lua SL.leave. Where the liquid lies under the ground it broke through and
  -- sank out of reach -- none left; user, 2026-12-15)
  if job.pit and RS.on_left then RS.on_left(surface, { x = job.x + 0.5, y = job.y + 0.5 }, job.strike, true) end
end

-- Every tick while a reservoir is filling or a crater is dug.
function RS.tick(tick)
  local list = storage.reservoirs
  if not (list and next(list)) then return end
  for id, job in pairs(list) do
    local surface = game.surfaces[job.surface_index]
    local force = game.forces[job.strike.force_index]
    job.size = job.size or "huge" -- (one begun before a big one had its own)
    local cfg = RS.cfg(job.size)
    if job.snap == nil then job.snap = job.dry or false end -- (one begun before a round one was)
    if not (surface and force) then
      list[id] = nil
    elseif job.bins and job.row <= RS.reach(cfg, job.snap) then
      -- waiting: its shape, a few rows a tick
      RS.shape_rows(job.bins, job.row, job.row + ROWS - 1, job.phases, cfg, job.snap and { job.x, job.y } or nil)
      job.row = job.row + ROWS
    elseif not job.xs then
      if begin(job, surface) == false then
        -- (no liquid there: the asteroid left where it landed, as a big one)
        list[id] = nil
        if RS.on_left then RS.on_left(surface, { x = job.x + 0.5, y = job.y + 0.5 }, job.strike, false) end
      end
    elseif tick >= job.start_tick then
      -- (one tick files what stands there; then the steps)
      if not job.buckets then
        file(job, surface)
      elseif advance(job, surface, force) then
        finish(job, surface)
        list[id] = nil
      end
    end
  end
end

------------------------------------------------------------------------------------------------
-- The floor covered (control.lua: a tile laid by a player or a robot)
------------------------------------------------------------------------------------------------
-- Landfill laid on a crater's floor: the tile hidden under it is the ground the crater was dug out of,
-- not its floor -- taken up again, the land is as it was (user, 2026-12-15). The craters it lies in have
-- one tile less left; their shade fades. Nothing is done for any other tile laid.
function RS.tiles_built(surface, tiles)
  local list = storage.craters
  if not (list and next(list)) then return end
  local si, touched = surface.index, nil
  for _, t in pairs(tiles) do
    local old = t.old_tile
    if old and S.is_crater_floor(old.name) then
      local p = t.position
      local h, dh = surface.get_hidden_tile(p), surface.get_double_hidden_tile(p)
      local under = (h and not S.is_crater_floor(h) and h) or (dh and not S.is_crater_floor(dh) and dh) or nil
      for id, c in pairs(list) do
        if c.surface_index == si and (p.x + 0.5 - c.x) ^ 2 + (p.y + 0.5 - c.y) ^ 2 <= c.r * c.r then
          under = under or c.ground
          c.left = c.left - 1
          touched = touched or {}
          touched[id] = c
        end
      end
      if under and prototypes.tile[under] then
        surface.set_hidden_tile(p, under)
        if dh then surface.set_double_hidden_tile(p, nil) end
      end
    end
  end
  for id, c in pairs(touched or {}) do shade(surface, id, c) end
end

------------------------------------------------------------------------------------------------
-- The mod to be removed (scripts/uninstall.lua): one crater a call turned back into the ground it
-- was dug out of, its shade gone. Returns whether there was one.
------------------------------------------------------------------------------------------------
function RS.restore_one()
  local id, c = next(storage.craters or {})
  if not id then return false end
  local surface = game.surfaces[c.surface_index]
  if surface then
    local tiles = {}
    for _, t in pairs(surface.find_tiles_filtered({ position = { c.x, c.y }, radius = c.reach + 1, name = floors() })) do
      local p = t.position
      local under = surface.get_hidden_tile(p)
      if not under or S.is_crater_floor(under) then under = c.ground end
      if under and prototypes.tile[under] then tiles[#tiles + 1] = { name = under, position = p } end
    end
    if tiles[1] then
      surface.set_tiles(tiles, true, false, true, false)
      for _, t in ipairs(tiles) do surface.set_hidden_tile(t.position, nil) end
    end
    if c.shade and c.shade.valid then c.shade.destroy() end
  end
  storage.craters[id] = nil
  return true
end
function RS.craters_left() return next(storage.craters or {}) ~= nil end

return RS
