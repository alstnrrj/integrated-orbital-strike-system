-- Asteroid Slinger: what an asteroid with the catalyst leaves (docs/asteroid-slinger.md): a reservoir --
-- a ragged circle of the planet's own liquid (S.SLINGER.reservoir; a big one's: its big; water on Nauvis
-- and Gleba) fills from the outside in over a few seconds, starting a moment after the impact. The
-- asteroid sinks out of reach. (Until 2026-12-30 a dry crater was dug on a planet of water.)
-- What stands where it comes is destroyed (it dies, so kill records and other mods know), and
-- what is left over -- ghosts, remains, items on the ground, ore, cliffs, decoratives -- is cleared.
-- On Aquilo (S.SLINGER.ice) any asteroid breaks the ice that way, with no catalyst; an oxide one with it
-- makes ice instead: on the sea there, from the middle out, what is ice or built on left as it is.
-- A planet with no liquid of its own gets none: only the impact. Nor does a place within
-- S.SLINGER.crater.spawn tiles of where players start (the map setting S.CRATER_SPAWN_GUARD).
--
-- The liquid of each planet is chosen when the game loads (prototypes/reservoir_tiles.lua, mod-data):
-- { deep = { tile, ... }, mid = { ... }, edge = { ... } }; where a band has several, the one most common
-- round the impact.
--
-- storage.reservoirs = { [id] = job }: job = { surface_index, x, y, size, phases, start_tick, strike,
--   ice = it makes ice, sinks = nothing is left of it whatever comes (on Aquilo), (once begun) xs, ys, bands, names, per, steps, step, buckets, kills }
local S = require("shared")
local U = require("scripts.util")
local CT = require("scripts.crater")

local RS = {}
local C = S.SLINGER.reservoir
local CR = S.SLINGER.crater
local C_ICE = S.SLINGER.ice

function RS.cfg(size) return size == "big" and C.big or size == "medium" and C.medium or C end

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
    local ex = dx
    for dy = -reach, reach do
      local ey = dy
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
-- Where it may be
------------------------------------------------------------------------------------------------
-- Whether a tile is liquid as deep as the band to be laid on it, or deeper (1 deep, 2 mid, 3 edge).
-- rank: the reservoir's own tiles; another liquid by what it is to what stands on it.
function RS.as_deep(tile, band, rank)
  if not (tile and tile.valid) then return false end
  local name = tile.name
  local r = rank and rank[name]
  if not r then
    local kind = U.tile_kind(tile)
    if kind == "land" then return false end
    r = kind == "shallow" and 3 or (name:find("deep", 1, true) and 1 or 2)
  end
  return r <= band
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

------------------------------------------------------------------------------------------------
-- Filling it
------------------------------------------------------------------------------------------------
-- Whether a strike landed on the planet of ice, where every asteroid comes here (control.lua K.on_left).
function RS.on_ice(strike)
  local surface = game.surfaces[strike.surface_index]
  return surface ~= nil and surface.planet ~= nil and surface.planet.name == C_ICE.planet
end

-- An asteroid with the catalyst landed (scripts/kinetic.lua K.impact): its reservoir begins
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
  local icy = RS.on_ice(strike)
  local ice = (icy and strike.catalyst and tostring(strike.asteroid):find(C_ICE.kind, 1, true) ~= nil) or nil
  -- (in the sea there: it sinks)
  if icy and not ice and strike.ground ~= "land" then return end
  local guarded = l and sized and not ice and not storage.uninstall and RS.guarded(surface, x + 0.5, y + 0.5, cfg)
  if guarded then tell(strike, { "iosys-msg.crater-spawn" }) end
  if not l or guarded or storage.uninstall or not sized then
    -- (none: left as any asteroid is, by the ground it landed on)
    if icy then return end
    if RS.on_strike_left then RS.on_strike_left(strike)
    elseif RS.on_left then RS.on_left(surface, strike.position, strike, false) end
    return
  end
  RS.init()
  storage.next_reservoir = storage.next_reservoir + 1
  local tau = 2 * math.pi
  storage.reservoirs[storage.next_reservoir] = {
    surface_index = strike.surface_index,
    x = x, y = y, size = size, ice = ice, sinks = icy or nil,
    phases = { math.random() * tau, math.random() * tau, math.random() * tau },
    start_tick = game.tick + cfg.delay,
    bins = {}, row = -RS.reach(cfg), -- (its shape, worked out a few rows a tick while it waits)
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
-- planet's liquid. false: nothing to fill; true: done; nil: more next tick.
local function begin(job, surface)
  local cfg = RS.cfg(job.size)
  local o = job.order
  if not o then
    local tiles
    if job.ice then
      tiles = C_ICE.tiles
      for _, n in ipairs(tiles) do if not prototypes.tile[n] then return false end end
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
    local at = job.ice and o.last - k or k -- (ice: from the middle out)
    local b = bins[at]
    if b then
      for i = 1, #b, 3 do
        local x, y = cx + b[i], cy + b[i + 1]
        local cxk, cyk = floor(x / 32), floor(y / 32)
        local ck = cxk * 100000 + cyk
        local m = made[ck]
        if m == nil then m = surface.is_chunk_generated({ cxk, cyk }); made[ck] = m end
        if m then n = n + 1; xs[n], ys[n], bands[n] = x, y, b[i + 2] end
      end
      bins[at] = nil
    end
  end
  o.k = o.k + BINS
  if o.k <= o.last then return nil end
  job.bins, job.order = nil, nil
  if n == 0 then return false end
  local tiles, per = o.names, math.ceil(n / (job.ice and C_ICE.fill[job.size] or cfg.fill))
  job.xs, job.ys, job.bands, job.names = xs, ys, bands, tiles
  job.per, job.steps, job.step, job.kills = per, math.ceil(n / per), 0, 0
  job.nameset = { [tiles[1]] = true, [tiles[2]] = true, [tiles[3]] = true }
  job.rank = { [tiles[3]] = 3, [tiles[2]] = 2, [tiles[1]] = 1 }
  return true
end

-- Second tick: what stands there filed by the step its first tile is flooded at.
local function file(job, surface)
  local kxs, kys, n, per = job.xs, job.ys, #job.xs, job.per
  -- the step each tile floods at, by its place in a grid round the middle
  local reach = RS.reach(RS.cfg(job.size))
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
      if tile.valid and job.nameset[tile.name] then e.destroy({ raise_destroy = true }) end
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
    local x, y, band = job.xs[i], job.ys[i], job.bands[i]
    if job.ice then
      -- (only over the sea)
      local tile = surface.get_tile(x, y)
      if tile.valid and U.tile_kind(tile) ~= "land" then
        tiles[#tiles + 1] = { name = job.names[3], position = { x, y } }
        if band < 3 then job.rough[#job.rough + 1] = { name = job.names[band], position = { x, y } } end
      end
    elseif not RS.as_deep(surface.get_tile(x, y), band, job.rank) then
      -- (a tile of liquid as deep already, or deeper, stays as it is -- the lake it was
      -- dropped in is made no shallower, only deeper; user, 2026-12-15)
      tiles[#tiles + 1] = { name = job.names[band], position = { x, y } }
    end
  end
  if tiles[1] then surface.set_tiles(tiles, true, not job.ice, true, true) end
  -- what those that died left behind
  if died then
    clear_in(surface, job, { { died[1] - 1, died[2] - 1 }, { died[3] + 1, died[4] + 1 } })
  end
  return job.step >= job.steps
end

------------------------------------------------------------------------------------------------
-- Its end
------------------------------------------------------------------------------------------------
-- The last step done: everything left in the liquid cleared (the impact's flames on it too), and the
-- kills recorded.
local function finish(job, surface)
  local span = RS.reach(RS.cfg(job.size))
  local reach = span + 1
  local area = { { job.x - reach, job.y - reach }, { job.x + reach + 1, job.y + reach + 1 } }
  clear_in(surface, job, area)
  for _, e in pairs(surface.find_entities_filtered({ area = area, type = "fire" })) do
    local p = e.position
    local tile = surface.get_tile(math.floor(p.x), math.floor(p.y))
    if tile.valid and job.nameset[tile.name] then e.destroy() end
  end
  if job.kills > 0 and RS.on_kills then RS.on_kills(job.strike, surface, job.kills, 0) end
  CT.flooded(surface, job.x + 0.5, job.y + 0.5, span)
end

-- Every tick while a reservoir is filling.
function RS.tick(tick)
  local list = storage.reservoirs
  if not (list and next(list)) then return end
  for id, job in pairs(list) do
    local surface = game.surfaces[job.surface_index]
    local force = game.forces[job.strike.force_index]
    job.size = job.size or "huge" -- (one begun before a big one had its own)
    local cfg = RS.cfg(job.size)
    if not (surface and force) then
      list[id] = nil
    elseif job.bins and job.row <= RS.reach(cfg) then
      -- waiting: its shape, a few rows a tick
      RS.shape_rows(job.bins, job.row, job.row + ROWS - 1, job.phases, cfg)
      job.row = job.row + ROWS
    elseif not job.xs then
      if begin(job, surface) == false then
        -- (no liquid there: the asteroid left where it landed, as a big one)
        list[id] = nil
        if RS.on_left and not job.sinks then RS.on_left(surface, { x = job.x + 0.5, y = job.y + 0.5 }, job.strike, false) end
      end
    elseif tick >= job.start_tick then
      -- (one tick files what stands there; then the steps)
      if not job.buckets and job.ice then
        job.buckets = {} -- (nothing there is in its way)
        job.rough = {} -- (its rough middle, laid at the end and at once: the game puts its big pictures only
        -- where many of one tile come together, and lays a grid of small ones otherwise)
      elseif not job.buckets then
        file(job, surface)
        CT.flooded(surface, job.x + 0.5, job.y + 0.5, RS.reach(cfg)) -- (craters of asteroids gone before)
      elseif advance(job, surface, force) then
        if not job.ice then finish(job, surface)
        elseif job.rough[1] then surface.set_tiles(job.rough, true, false, true, true) end
        list[id] = nil
      end
    end
  end
end

------------------------------------------------------------------------------------------------
-- Test saves of 2.3.0 made till 2026-12-30 (control.lua, on_configuration_changed): the dry craters there
-- were turned back into the ground they were dug out of, all at once. storage.craters = { [id] = {
-- surface_index, x, y, r, reach, ground, shade } }. To be dropped with their floors (S.CRATER_FLOOR).
------------------------------------------------------------------------------------------------
function RS.restore_dry()
  for id, job in pairs(storage.reservoirs or {}) do if job.dry then storage.reservoirs[id] = nil end end
  local floors = {}
  for _, n in pairs(S.CRATER_FLOOR) do if prototypes.tile[n] then floors[#floors + 1] = n end end
  for _, c in pairs(storage.craters or {}) do
    local surface = game.surfaces[c.surface_index]
    local tiles = {}
    for _, t in pairs(surface and floors[1]
      and surface.find_tiles_filtered({ position = { c.x, c.y }, radius = c.reach + 1, name = floors }) or {}) do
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
  storage.craters, storage.next_crater = nil, nil
end

return RS
