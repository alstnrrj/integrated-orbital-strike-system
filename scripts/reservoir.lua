-- Asteroid Slinger: the reservoir a huge asteroid leaves (docs/asteroid-slinger.md, step 2).
-- A ragged circle of the planet's own liquid (S.SLINGER.reservoir) fills from the outside in over a
-- few seconds, starting a moment after the impact. What stands where the liquid comes is destroyed
-- (it dies, so kill records and other mods know), and what is left over -- ghosts, remains, items
-- on the ground, ore, cliffs, decoratives -- is cleared. A planet with no liquid of its own gets none:
-- only the impact.
--
-- The liquid of each planet is chosen when the game loads (prototypes/reservoir_tiles.lua, mod-data):
-- { deep = { tile, ... }, mid = { ... }, edge = { ... } }; where a band has several, the one most
-- common round the impact.
--
-- storage.reservoirs = { [id] = job }: job = { surface_index, x, y, phases, start_tick, strike,
--   (once begun) xs, ys, bands, names, per, steps, step, buckets, kills }
local S = require("shared")

local RS = {}
local C = S.SLINGER.reservoir

function RS.init()
  storage.reservoirs = storage.reservoirs or {}
  storage.next_reservoir = storage.next_reservoir or 0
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
local BIN = 4
function RS.reach(cfg) cfg = cfg or C; return math.ceil(cfg.radius + cfg.rough) + 1 end

-- Rows dx = from .. to of the square round the middle, into bins.
function RS.shape_rows(bins, from, to, phases, cfg)
  cfg = cfg or C
  local reach = RS.reach(cfg)
  local edge_w, mid_w, out = cfg.edge, cfg.edge + cfg.mid, cfg.radius + cfg.rough
  local sqrt, atan2, floor = math.sqrt, math.atan2, math.floor
  for dx = math.max(from, -reach), math.min(to, reach) do
    for dy = -reach, reach do
      local d = sqrt(dx * dx + dy * dy)
      if d <= out then
        local e = RS.edge_at(atan2(dy, dx), phases, cfg)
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
function RS.shape(cx, cy, phases, cfg)
  local bins = {}
  RS.shape_rows(bins, -RS.reach(cfg), RS.reach(cfg), phases, cfg)
  return RS.shape_list(bins, cx, cy, cfg)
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
-- Filling it
------------------------------------------------------------------------------------------------
-- A huge asteroid landed (scripts/kinetic.lua K.impact): its reservoir begins after C.delay.
function RS.start(strike)
  local surface = game.surfaces[strike.surface_index]
  if not surface then return end
  if not surface.planet then
    if RS.on_left then RS.on_left(surface, strike.position, strike, false) end
    return
  end
  RS.init()
  storage.next_reservoir = storage.next_reservoir + 1
  local tau = 2 * math.pi
  storage.reservoirs[storage.next_reservoir] = {
    surface_index = strike.surface_index,
    x = math.floor(strike.position.x), y = math.floor(strike.position.y),
    phases = { math.random() * tau, math.random() * tau, math.random() * tau },
    start_tick = game.tick + C.delay,
    bins = {}, row = -RS.reach(), -- (its shape, worked out a few rows a tick while it waits)
    strike = {
      force_index = strike.force_index, ammo = strike.ammo, from_surface = strike.from_surface,
      player_index = strike.player_index, weapon = strike.weapon, asteroid = strike.asteroid,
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
-- planet's liquid. false: nothing to fill; true: done; nil: more next tick.
local function begin(job, surface)
  local o = job.order
  if not o then
    local tiles = RS.tiles_for(surface, job.x + 0.5, job.y + 0.5)
    if not tiles then return false end
    o = { k = 0, last = math.floor(2 * RS.reach() * BIN), made = {}, xs = {}, ys = {}, bands = {}, names = tiles }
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
        local key = cxk * 100000 + cyk
        local m = made[key]
        if m == nil then m = surface.is_chunk_generated({ cxk, cyk }); made[key] = m end
        if m then n = n + 1; xs[n], ys[n], bands[n] = x, y, b[i + 2] end
      end
      bins[k] = nil
    end
  end
  o.k = o.k + BINS
  if o.k <= o.last then return nil end
  job.bins, job.order = nil, nil
  if n == 0 then return false end
  local tiles, per = o.names, math.ceil(n / C.fill)
  job.xs, job.ys, job.bands, job.names = xs, ys, bands, tiles
  job.per, job.steps, job.step, job.kills = per, math.ceil(n / per), 0, 0
  job.nameset = { [tiles[1]] = true, [tiles[2]] = true, [tiles[3]] = true }
  return true
end

-- Second tick: what stands there filed by the step its first tile is flooded at.
local function file(job, surface)
  local kxs, kys, n, per = job.xs, job.ys, #job.xs, job.per
  -- the step each tile floods at, by its place in a grid round the middle
  local reach = math.ceil(C.radius + C.rough) + 1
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
  if tiles[1] then surface.set_tiles(tiles, true, true, true, true) end
  -- what those that died left behind
  if died then
    clear_in(surface, job, { { died[1] - 1, died[2] - 1 }, { died[3] + 1, died[4] + 1 } })
  end
  return job.step >= job.steps
end

-- The last step done: everything left in the liquid cleared (the impact's flames on it too), and the
-- kills recorded.
local function finish(job, surface)
  local reach = math.ceil(C.radius + C.rough) + 2
  local area = { { job.x - reach, job.y - reach }, { job.x + reach + 1, job.y + reach + 1 } }
  clear_in(surface, job, area)
  for _, e in pairs(surface.find_entities_filtered({ area = area, type = "fire" })) do
    local p = e.position
    local tile = surface.get_tile(math.floor(p.x), math.floor(p.y))
    if tile.valid and job.nameset[tile.name] then e.destroy() end
  end
  if job.kills > 0 and RS.on_kills then RS.on_kills(job.strike, surface, job.kills, 0) end
  -- (the asteroid itself in its middle, under the liquid: scripts/slinger.lua SL.leave)
  if RS.on_left then RS.on_left(surface, { x = job.x + 0.5, y = job.y + 0.5 }, job.strike, true) end
end

-- Every tick while a reservoir is filling.
function RS.tick(tick)
  local list = storage.reservoirs
  if not (list and next(list)) then return end
  for id, job in pairs(list) do
    local surface = game.surfaces[job.surface_index]
    local force = game.forces[job.strike.force_index]
    if not (surface and force) then
      list[id] = nil
    elseif job.bins and job.row <= RS.reach() then
      -- waiting: its shape, a few rows a tick
      RS.shape_rows(job.bins, job.row, job.row + ROWS - 1, job.phases)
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

return RS
