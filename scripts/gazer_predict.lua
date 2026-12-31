-- Predicted strikes (research: orbital predictive strike): the automatic strikes at what moves.
--
-- Two more kinds of target can be chosen for each planet (scripts/gazer_auto.lua, A.KINDS):
-- "moving" (every moving enemy in sight; a weapon that lands fast enough) and "demolisher". A
-- predictor of the force has to work, over any planet (one serves them all). It looks where the automatic strikes look (the
-- live range of the radars on the ground and the zones of continuous coverage that are on).
--
-- Nothing is worked out ahead: a shot is fired at an enemy, not at a place, and lands where that
-- enemy is when it lands (the shot carries a "follow" record; scripts/thunder.lua and
-- scripts/kinetic.lua ask PR.land for the place as it comes down). A demolisher is hit on its head.
-- The enemies are taken in bands: a group the game leads (a unit group) is one band, and the
-- enemies on their own are banded by where they stand when they are found (a square of
-- C.band_cell tiles). Every C.fire_ticks a band gets one shot, at another of its members each
-- time, up to a number of shots in flight that goes with its size (one enemy alone: as many as
-- it takes to kill it). A shot whose enemy died lands where it was last seen; a shot that would
-- land near our own entities is dropped as it comes down (the enemy has reached the turrets).
-- Only weapons that are ready fire, and nothing waits in the queue.
--
-- What shows the prediction is the look of it: each band (and each demolisher) fired at gets one
-- large ring that follows it and closes in on it until the first shot lands -- wider the faster
-- the band moves -- and stays on it while it is fired at. Each shot has the weapon's own small
-- warning ring on the enemy it follows.
--
-- How they are found: the game tells of a group as it is made and of a demolisher as it comes
-- to be (PR.on_group_created, PR.on_worm_created), and the demolishers already there are asked
-- of the surface once; those stay followed while they live, and far from what is in sight only
-- where they are is asked. The enemies on their own (and the groups from before the strikes were
-- turned on) are found by looking through the chunks in sight, a few every tick.
--
-- storage.gazer_auto.sight["force:planet"] = { chunks, set (chunk key -> true), at, built }
-- storage.gazer_auto.tracks["force:planet"] = { bands, worms, loose, banded, next_band }:
--   bands[id] = { group (the game's, or nil), members (of a band of loners), seen, shots (the
--     follow records in flight), at, c and ct (its middle and when), speed, spread, ring, last_fire }
--   worms[unit number] = { su, head (the head's entity), seen, shots, ring, last_fire }
--   loose[unit number] = an enemy on its own, found and not banded yet; banded[unit number] = its band
-- A follow record: { entity, su (a demolisher), last = { x, y }, done (it has landed) }
-- storage.gazer_auto.rings = the rings to resize: { objs, spread, blast, speed, until_tick, land }
local S = require("shared")
local U = require("scripts.util")
local W = require("scripts.weapons")
local O = require("scripts.orders")
local R = require("scripts.registry")
local G = require("scripts.gazer")
local A = require("scripts.gazer_auto")
local AC = require("scripts.achievements")
local FX = require("scripts.fx")

local PR = {}
local C = S.GAZER_PREDICT
local CA = S.GAZER_AUTO

function PR.researched(force) return U.researched(force, S.TECH_PREDICT) end

-- Whether a gazer is a predictor: the building, or the test gazer set to work as one in its window.
function PR.is_predictor(g)
  if g.entity.name == S.PREDICTOR then return true end
  return g.infinite == true and g.test ~= nil and g.test.predictor == true
end

-- A predictor of the force that works, over any planet (one is enough for every planet); or nil
-- and one without power. (The lowest unit number of each, so the answer is the same every time.)
function PR.predictor(force)
  local on, off
  for unit, g in pairs(storage.gazers or {}) do
    local e = g.entity
    if e.valid and e.force == force and PR.is_predictor(g) then
      if g.on then
        if not on or unit < on.entity.unit_number then on = g end
      elseif not off or unit < off.entity.unit_number then
        off = g
      end
    end
  end
  if on then return on end
  return nil, off
end

-- What the force chose against moving enemies and against demolishers on the planet (each nil
-- when off).
local function choices(force, planet)
  return A.choice(force, planet, "moving"), A.choice(force, planet, "demolisher")
end

-- A note for the status window: something is chosen, and no predictor of the force works.
function PR.note(force, planet)
  if not PR.researched(force) then return nil end
  local cm, cd = choices(force, planet)
  if not (cm or cd) then return nil end
  if PR.predictor(force) then return nil end
  return { "iosys-gui.auto-no-predictor" }
end

------------------------------------------------------------------------------------------------
-- Where it looks
------------------------------------------------------------------------------------------------
local function sight_of(auto, k, force, surface, tick)
  auto.sight = auto.sight or {}
  local s = auto.sight[k]
  if not s or tick - s.built >= CA.rebuild then
    -- (the tables of A.sight, shared: kept up to date there)
    local sight = A.sight(force, surface)
    if s and s.set == sight.set then
      s.built = tick
    else
      s = { chunks = sight.list, set = sight.set, at = s and s.at or 0, built = tick }
      auto.sight[k] = s
    end
  end
  return s
end

local function in_sight(s, p)
  return s.set[G.chunk_key(math.floor(p.x / 32), math.floor(p.y / 32))] ~= nil
end

local function chunk_area(c) return { { c.x * 32, c.y * 32 }, { c.x * 32 + 32, c.y * 32 + 32 } } end

-- The group the game leads this enemy in, if any.
local function group_of(e)
  local ok, group = pcall(function()
    local c = e.commandable
    local g = c and c.parent_group
    return g and g.valid and g or nil
  end)
  return ok and group or nil
end

local function kill(obj) if obj and obj.valid then obj.destroy() end end
local strike_pass -- (the shots of an integrated strike that follow their enemy: below)
local worm_alert -- (a demolisher that cannot be fired at: below)

local function drop_ring(t)
  if t.ring then
    for _, obj in ipairs(t.ring.objs) do kill(obj) end
    t.ring = nil
  end
end

local function new_tracks() return { bands = {}, worms = {}, loose = {}, banded = {}, next_band = 1 } end

local function drop_tracks(auto, k)
  local tr = auto.tracks and auto.tracks[k]
  if not tr then return end
  for _, b in pairs(tr.bands or {}) do drop_ring(b) end
  for _, w in pairs(tr.worms or {}) do drop_ring(w) end
  auto.tracks[k] = nil
end

-- The tracks of a planet as this version keeps them. What an earlier build left in the save in
-- another shape (groups and units instead of bands; worms without their shots) is dropped: the
-- enemies are found again within a sweep.
local function tracks_of(auto, k, make)
  local tr = auto.tracks[k]
  if tr and not (tr.bands and tr.worms and tr.loose and tr.banded and tr.next_band) then
    auto.tracks[k] = nil
    tr = nil
  end
  if tr then
    for id, w in pairs(tr.worms) do
      if not w.shots then tr.worms[id] = nil end
    end
  elseif make then
    tr = new_tracks()
    auto.tracks[k] = tr
  end
  return tr
end

-- The chunks in sight around the nests on the roll of static enemies (each nest's chunk and the
-- eight around it): where the enemies on their own stand. Made again when the nests' chunks or
-- what is in sight changed. Nil where there is no roll (no weapon chosen for static enemies).
local function near_nests(s, k, tick)
  local roll = A.roll_for(k)
  if not roll then
    s.near = nil
    return
  end
  if s.near and s.near_ver == roll.nver and s.near_built == s.built and s.near_roll == roll
    and not (s.near_until and tick >= s.near_until) then return end
  -- (with the chunks whose last nest died lately: what lived around it is still there)
  local chunks, soonest = A.nest_chunks(roll, tick, C.near_keep)
  s.near_until = soonest
  local near, seen = {}, {}
  for _, c in ipairs(chunks) do
    for dx = -1, 1 do
      for dy = -1, 1 do
        local nk = G.chunk_key(c.x + dx, c.y + dy)
        if s.set[nk] and not seen[nk] then
          seen[nk] = true
          near[#near + 1] = { x = c.x + dx, y = c.y + dy }
        end
      end
    end
  end
  s.near, s.near_ver, s.near_built, s.near_roll, s.near_at = near, roll.nver, s.built, roll, 0
end

-- Looks through the next part of what is in sight for enemies not followed yet (every tick).
-- With a roll of static enemies: the chunks around its nests within C.sweep ticks, and all in
-- sight within C.sweep_all (the safety net: an enemy on its own far from any nest). Without one:
-- all in sight within C.sweep.
local function discover(s, surface, force, tr, moving, worms, tick)
  local n = #s.chunks
  if n == 0 then return end
  local types = {}
  if moving then types[#types + 1] = "unit"; types[#types + 1] = "spider-unit" end
  if worms then types[#types + 1] = "segmented-unit"; types[#types + 1] = "segment" end
  local todo = {}
  local near = s.near
  if near then
    local m = #near
    for _ = 1, math.min(m, math.max(1, math.ceil(m / C.sweep))) do
      s.near_at = (s.near_at or 0) % m + 1
      todo[#todo + 1] = near[s.near_at]
    end
    s.owed = (s.owed or 0) + n / C.sweep_all
    while s.owed >= 1 do
      s.owed = s.owed - 1
      s.at = s.at % n + 1
      todo[#todo + 1] = s.chunks[s.at]
    end
  else
    for _ = 1, math.min(n, math.max(1, math.ceil(n / C.sweep))) do
      s.at = s.at % n + 1
      todo[#todo + 1] = s.chunks[s.at]
    end
  end
  for _, chunk in ipairs(todo) do
    for _, e in pairs(surface.find_entities_filtered({ area = chunk_area(chunk), type = types })) do
      if e.valid and force.is_enemy(e.force) then
        if e.type == "segment" or e.type == "segmented-unit" then
          local su = e.segmented_unit
          if su and su.valid then
            local w = tr.worms[su.unit_number]
            if not w then
              w = { su = su, seen = tick, shots = {} }
              tr.worms[su.unit_number] = w
            end
            -- (the head's entity: the small ring of a shot sits on it)
            if e.type == "segmented-unit" then w.head = e end
          end
        else
          local group = group_of(e)
          if group then
            local id = "g" .. group.unique_id
            if not tr.bands[id] then tr.bands[id] = { group = group, seen = tick, shots = {}, at = 0 } end
          elseif e.unit_number and not tr.banded[e.unit_number] then
            tr.loose[e.unit_number] = e
          end
        end
      end
    end
  end
end

-- The enemies on their own that were found are banded by the square they stand in.
local function band_loose(tr, tick)
  if not next(tr.loose) then return end
  local units = {}
  for unit in pairs(tr.loose) do units[#units + 1] = unit end
  table.sort(units) -- (the same bands for every player in multiplayer)
  local cells = {}
  for _, unit in ipairs(units) do
    local e = tr.loose[unit]
    if e.valid and not group_of(e) then
      local p = e.position
      local ck = math.floor(p.x / C.band_cell) .. ":" .. math.floor(p.y / C.band_cell)
      local band = cells[ck]
      if not band then
        band = { members = {}, seen = tick, shots = {}, at = 0 }
        cells[ck] = band
        tr.bands["c" .. tr.next_band] = band
        band.id = "c" .. tr.next_band
        tr.next_band = tr.next_band + 1
      end
      band.members[#band.members + 1] = e
      tr.banded[unit] = band.id
    end
  end
  tr.loose = {}
end

------------------------------------------------------------------------------------------------
-- What a shot does to an enemy
------------------------------------------------------------------------------------------------
-- The share of a kind of damage a prototype takes (by its resistance), kept by name.
local taken = {}
local function share_taken(proto, damage_type)
  local key = proto.name .. "/" .. damage_type
  local v = taken[key]
  if v == nil then
    local r = proto.resistances and proto.resistances[damage_type]
    v = math.max(0.05, 1 - (r and r.percent or 0))
    taken[key] = v
  end
  return v
end

-- How many shots it takes to kill: the health (as shots of that damage see it) over what a shot does.
local function shots_for(health, damage, most)
  if damage <= 0 then return 1 end
  return math.max(1, math.min(most, math.ceil(health / damage)))
end

-- The most shots a band of n enemies has in flight: as many as it takes for its toughest, more
-- for a larger band, never more than C.max_shots.
function PR.band_cap(n, tough, damage)
  return math.min(C.max_shots, math.max(shots_for(tough, damage, C.repeat_max), math.ceil(n / 2)))
end

------------------------------------------------------------------------------------------------
-- The shot that follows its enemy
------------------------------------------------------------------------------------------------
local function xy(p) return p and { x = p.x or p[1], y = p.y or p[2] } or nil end

-- The head of a demolisher (its body's places come front to back).
local function head_of(su)
  local ok, nodes = pcall(function() return su.get_body_nodes() end)
  if ok and nodes and nodes[1] then return xy(nodes[1]) end
  return nil
end

-- Where the enemy a shot follows is now; where it was last seen when it is gone.
function PR.follow_position(f)
  local p
  if f.su then
    -- (a shot for a segment of its body: where that segment is; else its head)
    if f.su.valid then p = (f.seg and f.entity and f.entity.valid and xy(f.entity.position)) or head_of(f.su) end
  elseif f.entity and f.entity.valid then
    p = xy(f.entity.position)
  end
  if p then f.last = p end
  return f.last
end

-- Asked by the weapon's script as a shot that follows an enemy comes down: where it lands. When
-- the enemy has come near our own entities the shot lands where it was last seen clear of them
-- (f.safe, kept while it flies), so it is not wasted and our entities are not hit; false (the
-- shot is dropped) only when there is no such place.
function PR.land(shot)
  local f = shot.follow
  f.done = true
  local p = PR.follow_position(f) or shot.position
  local surface, force = game.surfaces[shot.surface_index], game.forces[shot.force_index]
  if surface and force then
    local radius = shot.radius or (shot.ammo and S.AMMO[shot.ammo] and S.AMMO[shot.ammo].outer_radius) or S.THUNDER.bolt_radius
    -- (a shot of the automatic strikes fired while they did not keep clear: where its enemy is)
    if not f.free and O.own_checker(surface, force, radius + CA.own_margin)(p) then
      if not f.safe then return false end
      p = f.safe
    end
  end
  return { x = p.x, y = p.y }
end

-- The rods on their way down to a surface (in flight, or about to be let go).
local function incoming_rods(surface_index)
  local list = {}
  for _, s in pairs(storage.strikes or {}) do
    if s.surface_index == surface_index and s.ammo and S.AMMO[s.ammo] then list[#list + 1] = s end
  end
  for _, l in pairs(storage.launches or {}) do
    local s = l.strike
    if s and s.surface_index == surface_index and s.ammo and S.AMMO[s.ammo] then list[#list + 1] = s end
  end
  return list
end

-- Whether one of those rods will kill this enemy where it stands now (by what the rod does at
-- that distance, and the enemy's health and resistance): a shot at it would be wasted.
function PR.doomed(rods, e)
  local health = e.health
  if not health or not rods[1] then return false end
  local p = e.position
  for _, s in ipairs(rods) do
    local a = S.strike_ammo(s) -- (an accelerated rod: its own radii and damage)
    local at = s.follow and s.follow.last or s.position
    local d = U.distance(p, at)
    if d <= a.outer_radius then
      local f = game.forces[s.force_index]
      local bonus = f and f.get_ammo_damage_modifier(S.AMMO_CATEGORY_KINETIC) or 0
      if U.through(e.prototype, S.rod_parts(a, d, (s.ammo_mult or 1) * (1 + bonus)), nil, true) >= health then return true end
    end
  end
  return false
end

-- The automatic strikes at what stays where it is go first: what they need to fire now on a
-- planet (the choice, and the weapon's definition), or nil when they are off or nothing is ready.
local function static_strikes(force, planet)
  if not A.researched(force) then return nil end
  local cs = A.choice(force, planet, "static")
  if not cs then return nil end
  local def = W.get(cs.weapon)
  if not def.damage_at or A.auto_ready(force, planet, cs.weapon, cs.shot) <= 0 then return nil end
  -- (and only where those strikes can fire at all: else nothing would ever come for what waits)
  if not A.static_can_fire(force, planet) then return nil end
  return { choice = cs, def = def, radius = O.radius(cs.weapon, cs.shot) }
end

-- The static enemies around a band that the automatic strikes will fire at (in sight, clear of
-- our own entities), looked up every C.static_ticks: off the roll of static enemies (the surface
-- is asked where there is none yet).
local function statics_near(band, st, surface, force, planet, s, c, spread, tick)
  if band.statics and tick - band.statics_at < C.static_ticks then return band.statics end
  local list = {}
  local reach = spread + st.radius
  local own_r = st.radius + CA.own_margin
  local near_own = A.own_checker(surface, force, own_r)
  local roll = A.roll_for(force.index .. ":" .. planet)
  local around = roll and A.statics_around(roll, c.x, c.y, reach)
    or surface.find_entities_filtered({ position = { x = c.x, y = c.y }, radius = reach, type = CA.types })
  for _, e in pairs(around) do
    if e.valid and force.is_enemy(e.force) then
      local p = e.position
      if in_sight(s, p) and not A.static_near_own(roll, e.unit_number, p, near_own, own_r, tick) then list[#list + 1] = e end
    end
  end
  band.statics, band.statics_at = list, tick
  return list
end

-- Whether a shot of the automatic strikes at one of those static enemies will kill this enemy
-- where it stands (it is inside that shot's blast, and the damage there is its health or more):
-- the predicted strike waits for it.
function PR.waits(st, planet, force, statics, e)
  local health = e.health
  if not health then return false end
  local p = e.position
  for _, se in ipairs(statics) do
    if se.valid then
      local d = U.distance(p, se.position)
      if d <= st.radius and W.through(st.def, force, planet, st.choice.shot, d, e.prototype) >= health then
        return true
      end
    end
  end
  return false
end

-- Where an enemy the strikes are at has gone out of sight (a shot's enemy while the shot falls; a
-- band, a demolisher or a beam's enemy that left where the automatic strikes look), L.U.M.E.N.
-- lights its chunk as its exploration coverage does: for one gaze power, for as long as that
-- lasts. Returns whether the place can be seen: in sight already, lit by this before and still,
-- or lit now; false when no gaze power is free for it (what follows the enemy gives it up then).
-- The automatic strikes do not look for new enemies there (their sight is the radars on the
-- ground and the zones).
--   storage.gazer_auto.chase["force:planet"] = { lit (the record of scripts/gazer.lua these chunks
--     are added to), at = { [chunk key] = the tick until which it is lit } }
-- (the record of a planet's chunks lit this way, made when first needed)
local function chase_record(force, planet)
  local auto = storage.gazer_auto
  auto.chase = auto.chase or {}
  local k = force.index .. ":" .. planet
  local rec = auto.chase[k]
  if not rec then
    rec = { at = {} }
    auto.chase[k] = rec
  end
  return rec
end

-- Lights chunks ({ x, y }, out of sight and not lit by this before) for one gaze power each, as
-- far as it goes. Returns how many.
local function light_chunks(force, surface, planet, rec, chunks, center, tick)
  local lit, n = G.light_more(force, surface, planet, rec.lit, chunks, center)
  if n < 1 then return 0 end
  rec.lit = lit
  for i = 1, n do rec.at[G.chunk_key(chunks[i].x, chunks[i].y)] = tick + (lit.ticks or 0) end
  -- (what has gone out is forgotten, now and then)
  if tick >= (rec.sweep or 0) then
    rec.sweep = tick + 600
    for key, until_tick in pairs(rec.at) do
      if until_tick <= tick then rec.at[key] = nil end
    end
  end
  return n
end

function PR.light_chase(force, surface, planet, p, tick)
  local cx, cy = math.floor(p.x / 32), math.floor(p.y / 32)
  if force.is_chunk_visible(surface, { cx, cy }) then return true end
  if not (planet and prototypes.entity[S.GAZER_MARKER]) then return false end -- (the gazer is off in the startup settings)
  if not G.light_on(force) then return false end -- (the force turned the lighting off)
  local rec = chase_record(force, planet)
  -- (lit a moment ago: the game shows it from the next tick on)
  if (rec.at[G.chunk_key(cx, cy)] or 0) > tick then return true end
  return light_chunks(force, surface, planet, rec, { { x = cx, y = cy } }, { x = p.x, y = p.y }, tick) > 0
end

-- Where a rod or a bolt of the force lands out of sight (rec: its record; radius: how far its
-- blast reaches), L.U.M.E.N. lights the chunks the blast touches (one most often, up to four at
-- an edge) just before, with the same record as the chase: a chunk lit for one shot of an area
-- strike is not lit again for the next. Not for the shots that follow an enemy (that is lit
-- while they fall, PR.light_chase), and nothing without free gaze power.
function PR.light_impact(rec, radius, tick)
  if rec.follow then return end
  local force = game.forces[rec.force_index]
  local surface = game.surfaces[rec.surface_index]
  if not (force and surface and prototypes.entity[S.GAZER_MARKER] and G.light_on(force)) then return end
  local planet = U.surface_planet(surface)
  if not (planet and G.system(force, planet)) then return end
  local p = rec.position
  local chase = chase_record(force, planet)
  local list
  for cy = math.floor((p.y - radius) / 32), math.floor((p.y + radius) / 32) do
    for cx = math.floor((p.x - radius) / 32), math.floor((p.x + radius) / 32) do
      if (chase.at[G.chunk_key(cx, cy)] or 0) <= tick and not force.is_chunk_visible(surface, { cx, cy }) then
        list = list or {}
        list[#list + 1] = { x = cx, y = cy }
      end
    end
  end
  if list then light_chunks(force, surface, planet, chase, list, { x = p.x, y = p.y }, tick) end
end

-- The rods that land a second from now: where they land is lit (PR.light_impact; the bolts are
-- lit as they are fired, three seconds before they land).
local IMPACT_LEAD = 60
function PR.light_landing(tick)
  local ids = storage.due and storage.due.strikes and storage.due.strikes[tick + IMPACT_LEAD]
  if not ids then return end
  local def = W.get("kinetic")
  for _, id in ipairs(ids) do
    local s = storage.strikes[id]
    if s and S.AMMO[s.ammo] then PR.light_impact(s, s.accel and S.strike_ammo(s).outer_radius or def.radius(s.ammo), tick) end
  end
end

-- Whether the strikes still reach something they follow (t: a band or a demolisher) at p. In
-- sight: yes. Out of where they look: only what was struck lately (C.chase_recent) is struck on,
-- for as long as L.U.M.E.N. can light it (PR.light_chase), and no longer than limit ticks out
-- there (nil: no limit, a demolisher); back in sight that time starts anew.
local function in_reach(t, s, p, force, surface, planet, tick, limit)
  if in_sight(s, p) then
    t.out_since = nil
    return true
  end
  if not (t.last_fire and tick - t.last_fire <= C.chase_recent) then return false end
  t.out_since = t.out_since or tick
  if limit and tick - t.out_since > limit then return false end
  return PR.light_chase(force, surface, planet, p, tick)
end

-- Takes away the hidden radars of the chunks an earlier version lit for shots (without gaze power).
local function unlight_follow(tick)
  local lits = storage.gazer_auto.follow_lit
  if not (lits and next(lits)) then return end
  for k, lit in pairs(lits) do
    if tick > lit.until_tick or not (lit.marker and lit.marker.valid) then
      kill(lit.marker)
      lits[k] = nil
    end
  end
end

-- The shots of a track that are still in flight (the others are forgotten), and the enemies they follow.
-- (force, surface, tick: for lighting where the enemies have gone out of sight)
local function in_flight(t, near_own, force, surface, tick)
  local keep, busy = {}, {}
  -- (the lighting asked once for each chunk the enemies are in: a demolisher's many shots follow
  -- parts of one body)
  local planet, lit
  for _, f in ipairs(t.shots) do
    if not f.done then
      keep[#keep + 1] = f
      -- (kept up to date: a falling rod is drawn where its enemy is; and the last place it was
      -- clear of our own entities is where the shot lands should it come near them -- looked at
      -- every C.safe_ticks for each shot, PR.land looking again as it comes down)
      local p = PR.follow_position(f)
      if p and (f.free or not (f.own_at and tick - f.own_at < C.safe_ticks)) then
        if not f.free then f.own_at = tick end
        if f.free or not near_own(p) then f.safe = { x = p.x, y = p.y } end
      end
      -- (its enemy out of sight: lit for a gaze power, so the shot is seen to land; without one it lands unseen)
      if p and force then
        if not lit then planet, lit = U.surface_planet(surface), {} end
        local ck = math.floor(p.x / 32) * 1048576 + math.floor(p.y / 32)
        if not lit[ck] then
          lit[ck] = true
          PR.light_chase(force, surface, planet, p, tick)
        end
      end
      if f.entity and f.entity.valid and f.entity.unit_number then busy[f.entity.unit_number] = true end
    end
  end
  t.shots = keep
  return busy
end

PR._in_flight_for_test = function(...) return in_flight(...) end

-- Fires one shot that follows an enemy, with what is ready (never queued). True when it went.
local function fire(force, surface, planet, choice, f, kind)
  -- (fired while the automatic strikes do not keep clear of our own buildings: it lands where its
  -- enemy is, whatever is there, even should the setting be turned on while it falls)
  f.free = not A.avoids_own(force) or nil
  local target = { x = f.last.x, y = f.last.y, follow = f }
  local order, fired = O.create(force, nil, surface, planet, choice.weapon, choice.shot, nil, { target }, "enemy", true, true)
  if not order or fired <= 0 then return false end
  A.spent(force, planet, choice.weapon, fired)
  A.tell(force, surface, order, target, kind)
  AC.auto_fired(force.index)
  return true
end

------------------------------------------------------------------------------------------------
-- The large ring on a band that is fired at
------------------------------------------------------------------------------------------------
-- (sky blue whatever fires: it is the predictor's mark, not the weapon's)
local RING_COLOR = { 0.45, 0.85, 1, 1 }

-- How wide the ring is: around the band, and wider the more it can still move before the first
-- shot lands. A band that stands still closes in from twice the blast to "aim": the ring is a
-- mark of the aiming, not of what the shot reaches (the small ring on the enemy shows that), so
-- it ends small -- the weapon's core (the centre its preview fills). Without aim: the blast.
function PR.ring_radius(spread, blast, speed, left, land, aim)
  aim = aim or blast
  return spread + aim + math.max(speed * left * 0.5, (2 * blast - aim) * left / math.max(1, land))
end

-- Puts the ring on the band (made with its first shot), around its middle: it hangs on the member
-- nearest the middle, so the game moves it with the band between the passes.
-- the marks across the ring: tiles each way, and tiles wide; on the map (zoomed out) much larger
local TICK = { long = 1.2, wide = 0.35 }
local TICK_MAP = { long = 6, wide = 2 }

-- A mark across the ring at an angle: a short arc from inside it to outside it.
local function tick_shape(base, radius, size)
  size = size or TICK
  local angle = size.wide / math.max(1, radius)
  return math.max(0.1, radius - size.long), radius + size.long, base - angle / 2, angle
end

local function ring_on(t, force, surface, choice, anchor, c, spread, speed, blast, land, tick)
  local target = { entity = anchor, offset = { c.x - anchor.position.x, c.y - anchor.position.y } }
  local ring = t.ring
  if not ring then
    -- (it closes in until its first shot lands: when that shot itself says, which is sooner from
    -- a bombarder of better quality; else the weapon's longest fall)
    local first = t.shots and t.shots[1]
    if first and first.land_tick and first.land_tick > tick then land = first.land_tick - tick end
    local viewers = FX.warning_players(force, "single", choice.weapon)
    if #viewers == 0 then return end
    local def = W.get(choice.weapon)
    local aim = def.core_radius and choice.shot and def.core_radius(choice.shot, blast) or blast
    ring = { objs = {}, circles = {}, ticks = {}, until_tick = tick + land, land = land, blast = blast, aim = math.min(aim, blast) }
    local radius = PR.ring_radius(spread, blast, speed, land, land, ring.aim)
    -- (not on the ground: there it sinks into the terrain and can hardly be seen)
    ring.circles[1] = rendering.draw_circle({
      color = RING_COLOR, radius = radius, width = 10, filled = false, target = target, surface = surface,
      players = viewers,
    })
    ring.circles[2] = rendering.draw_circle({
      color = RING_COLOR, radius = radius, width = 5, filled = false, target = target, surface = surface,
      players = viewers, render_mode = "chart",
    })
    -- the four marks, east, south, west and north: in the world, and larger ones on the map
    for _, size in ipairs({ TICK, TICK_MAP }) do
      for i = 0, 3 do
        local base = i * math.pi / 2
        local min_r, max_r, start, angle = tick_shape(base, radius, size)
        ring.ticks[#ring.ticks + 1] = {
          base = base, size = size,
          obj = rendering.draw_arc({
            color = RING_COLOR, min_radius = min_r, max_radius = max_r, start_angle = start, angle = angle,
            target = target, surface = surface, players = viewers, render_mode = size == TICK_MAP and "chart" or nil,
          }),
        }
      end
    end
    for _, obj in ipairs(ring.circles) do ring.objs[#ring.objs + 1] = obj end
    for _, tk in ipairs(ring.ticks) do ring.objs[#ring.objs + 1] = tk.obj end
    t.ring = ring
  else
    for _, obj in ipairs(ring.objs) do
      if obj.valid then obj.target = target end
    end
  end
  ring.spread, ring.speed = spread, speed
end

-- Every few ticks (from control.lua): the rings close in. (Once a ring has closed in it is
-- written again only when its band's reach changes.)
function PR.rings_tick(tick)
  local rings = storage.gazer_auto and storage.gazer_auto.rings
  if not (rings and rings[1]) then return end
  for _, ring in ipairs(rings) do
    local left = math.max(0, ring.until_tick - tick)
    -- (a ring an earlier build left in the save has no aim: it closes in to the blast, as then)
    local radius = PR.ring_radius(ring.spread or 0, ring.blast, ring.speed or 0, left, ring.land, ring.aim)
    if ring.radius ~= radius then
      ring.radius = radius
      -- (a ring an earlier build left in the save has only its circles, in objs)
      for _, obj in ipairs(ring.circles or ring.objs) do
        if obj.valid then obj.radius = radius end
      end
      for _, tk in ipairs(ring.ticks or {}) do
        if tk.obj.valid then
          local min_r, max_r, start, angle = tick_shape(tk.base, radius, tk.size)
          tk.obj.min_radius, tk.obj.max_radius, tk.obj.start_angle, tk.obj.angle = min_r, max_r, start, angle
        end
      end
    end
  end
end

------------------------------------------------------------------------------------------------
-- Firing: one shot for each band and each demolisher, every C.fire_ticks
------------------------------------------------------------------------------------------------
-- The members of a band that are there now.
local function members_of(band, tr, tick)
  local list = {}
  if band.group then
    if not band.group.valid then return list end
    local ok, members = pcall(function() return band.group.members end)
    for _, m in pairs(ok and members or {}) do
      if m.valid then list[#list + 1] = m end
    end
  else
    for _, m in ipairs(band.members) do
      -- (one that joined a group of the game is followed with that group from now on: the group
      -- is taken up here and now, whether the game told of it or not)
      local group = m.valid and group_of(m)
      if m.valid and not group then
        list[#list + 1] = m
      elseif m.valid then
        if m.unit_number then tr.banded[m.unit_number] = nil end
        local id = "g" .. group.unique_id
        if not tr.bands[id] then tr.bands[id] = { group = group, seen = tick, shots = {}, at = 0 } end
      end
    end
    band.members = list
  end
  return list
end

-- One pass over the bands of a planet. ready: shots that can fire now. Returns the shots fired.
local function fire_bands(force, surface, planet, choice, tr, s, tick, ready, rings, rods, st)
  local def = W.get(choice.weapon)
  local land = def.land_ticks(choice.shot)
  local blast = O.radius(choice.weapon, choice.shot)
  local damage = def.shot_damage and def.shot_damage(force, planet, choice.shot) or 0
  local near_own = A.own_checker(surface, force, blast + CA.own_margin)
  local fired = 0
  -- (in a fixed order: the same for every player in multiplayer)
  local ids = {}
  for id in pairs(tr.bands) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local band = tr.bands[id]
    -- a group of the game with no shot on its way: far from what is in sight only where it is
    -- is asked (the game told of it when it was made, wherever that was)
    if band.group and not band.shots[1] then
      if not band.group.valid then
        drop_ring(band)
        tr.bands[id] = nil
        goto next_band
      end
      local ok, gp = pcall(function() return band.group.position end)
      if ok and gp and not in_reach(band, s, gp, force, surface, planet, tick, C.chase_ticks) then
        band.c = nil -- (its speed is taken anew when it comes into sight)
        if band.ring and tick - (band.last_fire or 0) > C.ring_idle then drop_ring(band) end
        goto next_band
      end
    end
    local list = members_of(band, tr, tick)
    local n = #list
    if n == 0 then
      -- (a group just made has no members yet: it stays while it is the game's)
      drop_ring(band)
      if not (band.group and band.group.valid) then tr.bands[id] = nil end
    else
      -- its middle, how far it reaches, its toughest, and how fast its middle moves
      local x, y = 0, 0
      for _, m in ipairs(list) do x, y = x + m.position.x, y + m.position.y end
      local c = { x = x / n, y = y / n }
      local spread, tough, anchor, anchor_d = 0, 0, list[1], math.huge
      for _, m in ipairs(list) do
        local d = U.distance(m.position, c)
        if d > spread then spread = d end
        if d < anchor_d then anchor, anchor_d = m, d end
        tough = math.max(tough, (m.health or 0) / share_taken(m.prototype, def.damage_type))
      end
      spread = math.min(spread, C.ring_spread_max)
      -- (known from its second pass on: a band is not fired at before, so its ring starts as wide
      -- as its speed makes it)
      local speed
      if band.c and tick - band.ct <= C.fire_ticks * 3 and tick > band.ct then
        speed = U.distance(c, band.c) / (tick - band.ct)
      end
      band.c, band.ct = c, tick
      local busy = in_flight(band, near_own, force, surface, tick)
      -- (a band struck lately that left where the strikes look is struck on, lit by L.U.M.E.N.,
      -- for C.chase_ticks at the most)
      if not in_reach(band, s, c, force, surface, planet, tick, C.chase_ticks) then
        -- (a band of loners out of sight for long is forgotten; a group of the game stays)
        if not band.group and tick - band.seen > C.lost then
          drop_ring(band)
          tr.bands[id] = nil
        end
      else
        band.seen = tick
        -- (the members a rod on its way down will kill anyway, and those a shot of the automatic
        -- strikes at a static enemy next to them will kill, are not counted and not fired at)
        local statics = st and statics_near(band, st, surface, force, planet, s, c, spread, tick) or nil
        if statics and not statics[1] then statics = nil end
        -- (and those an integrated strike has just fired at: marked until that shot has landed)
        local marks = storage.gazer_auto.marks
        local marked = false
        for _, m in ipairs(list) do
          if (marks[m.unit_number] or 0) > tick then marked = true; break end
        end
        -- (and those the band's own shots in flight will kill where they are aimed now, by what
        -- the weapon does at that distance: a shot at one of a tight band is a shot at its neighbours)
        local dealt, following = nil, {}
        if def.damage_at and band.shots[1] then
          dealt = {}
          for _, f in ipairs(band.shots) do
            local at = f.last
            if f.entity and f.entity.valid and f.entity.unit_number then
              following[f.entity.unit_number] = (following[f.entity.unit_number] or 0) + 1
            end
            for _, m in ipairs(list) do
              local d = U.distance(m.position, at)
              if d <= blast then
                dealt[m.unit_number] = (dealt[m.unit_number] or 0)
                  + W.through(def, force, planet, choice.shot, d, m.prototype)
              end
            end
          end
        end
        local function spared(m)
          return (dealt ~= nil and m.health ~= nil and (dealt[m.unit_number] or 0) >= m.health)
            or (marked and (marks[m.unit_number] or 0) > tick) or (rods[1] and PR.doomed(rods, m))
            or (statics ~= nil and PR.waits(st, planet, force, statics, m))
        end
        local live = n
        if rods[1] or statics or marked or dealt then
          live = 0
          for _, m in ipairs(list) do
            if not spared(m) then live = live + 1 end
          end
        end
        -- (how many at once: with a weapon whose damage is known, as many as are needed for
        -- those no shot will kill yet; else by the size of the band)
        local cap = def.damage_at and C.max_shots or PR.band_cap(live, tough, damage)
        -- (a band none of whose members was clear of our own entities -- one at our walls -- is not
        -- asked about again for C.safe_ticks: band.own_wait)
        if band.own_wait and tick >= band.own_wait then band.own_wait = nil end
        if speed and live > 0 and #band.shots < cap and ready - fired > 0 and not band.own_wait then
          -- the next member, one no shot follows yet if there is one, and not near our own entities
          local pick, fallback
          local clear = false
          for i = 1, n do
            local m = list[(band.at + i - 1) % n + 1]
            local near = near_own(m.position)
            if not near then clear = true end
            if not near and not (live < n and spared(m)) then
              if not busy[m.unit_number] then pick = pick or m; break end
              -- (one a shot follows already and will not kill: another, a few at most)
              if not def.damage_at or (following[m.unit_number] or 0) < C.repeat_max then fallback = fallback or m end
            end
          end
          pick = pick or fallback
          if not clear then band.own_wait = tick + C.safe_ticks end
          band.at = (band.at + 1) % math.max(1, n)
          if pick then
            local f = { entity = pick, last = xy(pick.position), safe = xy(pick.position) }
            if fire(force, surface, planet, choice, f, "moving") then
              band.shots[#band.shots + 1] = f
              band.last_fire = tick
              fired = fired + 1
              ring_on(band, force, surface, choice, anchor, c, spread, speed, blast, land, tick)
            end
          end
        end
      end
      -- the ring stays on the band while it is fired at
      local ring = band.ring
      if ring and tr.bands[id] then
        if #band.shots == 0 and tick - (band.last_fire or 0) > C.ring_idle then
          drop_ring(band)
        else
          ring_on(band, force, surface, choice, anchor, c, spread, speed or ring.speed or 0, blast, land, tick)
          rings[#rings + 1] = ring
        end
      end
    end
    ::next_band::
  end
  return fired
end

local head_entity -- (below)
local UNSEEN_EVERY = 7 -- passes between two looks at a demolisher never seen yet (63 ticks)

-- One pass over the demolishers of a planet. Returns the shots fired.
local function fire_worms(force, surface, planet, choice, tr, s, tick, ready, rings)
  local def = W.get(choice.weapon)
  local land = def.land_ticks(choice.shot)
  local blast = O.radius(choice.weapon, choice.shot)
  local damage = def.shot_damage and def.shot_damage(force, planet, choice.shot) or 0
  local near_own = A.own_checker(surface, force, blast + CA.own_margin)
  local fired, reserved = 0, 0
  local ids = {}
  for id in pairs(tr.worms) do ids[#ids + 1] = id end
  table.sort(ids)
  local pass = math.floor(tick / C.fire_ticks)
  for _, id in ipairs(ids) do
    local w = tr.worms[id]
    local su = w.su
    -- One never seen yet (no head entity: the look for new enemies gives it one as it sees it) with
    -- nothing going on is looked at only every UNSEEN_EVERY passes, each on its own pass: the places
    -- of its body would be asked for every time. Its head entity is asked for again then.
    if su.valid and su.unit_number and not (w.head and w.head.valid) and not w.shots[1] and not w.salvo and not w.ring then
      if (pass + su.unit_number) % UNSEEN_EVERY ~= 0 then goto next_worm end
      w.head = head_entity(su)
    end
    -- with no shot on its way and its head far from what is in sight: nothing more is asked
    local far = false
    -- (one struck lately that left where the strikes look is struck on while L.U.M.E.N. can light it)
    local reached = su.valid and w.head and w.head.valid and in_reach(w, s, w.head.position, force, surface, planet, tick, nil)
    if su.valid and not w.shots[1] and w.head and w.head.valid and not reached then
      far = true
      if w.ring and tick - (w.last_fire or 0) > C.ring_idle then drop_ring(w) end
    end
    -- (where its head is: its head's entity, a cheap look; all the places of its body are asked for
    -- only when that entity is gone. The two are up to a couple of tiles apart.)
    local head = not far and su.valid and (su.health or 1) > 0
      and ((w.head and w.head.valid and xy(w.head.position)) or head_of(su)) or nil
    if far then
      -- (stays followed)
    elseif not head then
      drop_ring(w)
      tr.worms[id] = nil
    else
      in_flight(w, near_own, force, surface, tick)
      if not (reached or in_sight(s, head)) then
        -- (stays followed while it lives: the game told of it)
      else
        w.seen = tick
        -- A demolisher heals fast: it gets all the shots it takes in one go (PR.salvo_tick, a
        -- few ticks apart), and only when that many are ready -- fewer would be healed away.
        -- How many: A.worm_need (what a shot does to it, less what it heals between two, against
        -- its health when the first lands). One that cannot be killed so is left alone, and the
        -- status window says why (w.cannot).
        -- (not while a salvo is going or its shots are falling, nor while the shots of an
        -- integrated strike at it are on their way)
        local struck = (storage.gazer_auto.marks["w" .. id] or 0) > tick
        w.cannot = nil
        if not w.salvo and not w.shots[1] and not struck and not near_own(head) then
          local n, goal, lost = A.worm_need(force, planet, def, choice.shot, su, C.salvo_ticks, land)
          local have = ready - reserved
          if not n or n > C.worm_max_shots then
            w.cannot = { never = true }
          elseif n > have then
            w.cannot = { ready = math.max(0, have), need = n }
          else
            w.salvo = { n = n, at = 0, goal = goal, lost = lost, dealt = 0 }
            w.cannot_told = nil
            reserved = reserved + n
            storage.gazer_auto.salvo_on = true
          end
        end
        -- a demolisher in sight that is not fired at: the players are told (an alert on it while
        -- that lasts; one line in the chat for those who have the automatic strikes there)
        if w.cannot then worm_alert(force, surface, choice, w, head, tick) end
      end
      if tr.worms[id] and w.head and w.head.valid then
        if #w.shots == 0 and tick - (w.last_fire or 0) > C.ring_idle then
          drop_ring(w)
        elseif #w.shots > 0 or w.ring then
          ring_on(w, force, surface, choice, w.head, head, 0, su.speed or 0, blast, land, tick)
          if w.ring then rings[#rings + 1] = w.ring end
        end
      end
    end
    ::next_worm::
  end
  return fired
end

-- A demolisher the predicted strikes cannot fire at (w.cannot: too few shots ready, or a weapon
-- that cannot kill it): an alert on its head for the players of the force, every C.alert_ticks
-- while that lasts (the game drops an alert that is not given again). Nothing in the chat: the
-- alert says it all the while.
function worm_alert(force, surface, choice, w, head, tick)
  local c = w.cannot
  local msg = c.never and { "iosys-msg.predict-worm-never" } or { "iosys-msg.predict-worm-short", c.ready, c.need }
  local kind = c.never and "never" or "short"
  if w.cannot_told ~= kind then w.alert_tick = nil end -- (another kind of trouble: told of at once)
  if w.head and w.head.valid and tick - (w.alert_tick or -C.alert_ticks) >= C.alert_ticks then
    w.alert_tick = tick
    -- (the icon: the shot chosen when it is an item, a rod; else the predictor)
    local icon = { type = "item", name = prototypes.item[choice.shot] and choice.shot or S.PREDICTOR }
    for _, player in pairs(force.connected_players) do
      player.add_custom_alert(w.head, icon, msg, true)
    end
  end
  w.cannot_told = kind
end

-- A predictor without power: the players of the force are told (an alert on it), now and then.
local function warn(force, g, auto, k, tick)
  auto.warned = auto.warned or {}
  if tick - (auto.warned[k] or -C.alert_ticks) < C.alert_ticks then return end
  auto.warned[k] = tick
  for _, player in pairs(force.connected_players) do
    player.add_custom_alert(g.entity, { type = "item", name = S.PREDICTOR }, { "iosys-msg.predictor-no-power" }, true)
  end
end

-- What a planet's predicted strikes work with now: the force, the surface, the two choices; nil
-- when they are off (nothing chosen, not researched, no predictor of the force working).
local function setup(auto, k, tick)
  local fi, planet = k:match("^(%d+):(.+)$")
  local force = game.forces[tonumber(fi)]
  if not force or not PR.researched(force) then return nil end
  local cm, cd = choices(force, planet)
  if not (cm or cd) then return nil end
  local surface = game.planets[planet] and game.planets[planet].surface
  if not surface then return nil end
  local g, off = PR.predictor(force)
  if not g then
    if off and tick then warn(force, off, auto, k, tick) end
    return nil
  end
  return force, planet, surface, cm, cd
end

local function sorted_keys(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys)
  return keys
end

-- Every C.salvo_ticks (from control.lua): the next shot of each salvo at a demolisher. The shots
-- go in waves of C.wave_shots, C.wave_pause ticks more between two (sv.wait: until when); each
-- shot follows a segment of its body, each wave from its head to its tail; what it will do is
-- counted by the quality of its rod, and the salvo ends when that is enough, when its shots have
-- all gone, or when nothing is ready any more.
function PR.salvo_tick(tick)
  local auto = storage.gazer_auto
  if not (auto and auto.salvo_on and auto.tracks) then return 0 end
  local any, fired = false, 0
  for _, k in ipairs(sorted_keys(auto.tracks)) do
    local tr = auto.tracks[k]
    if tr.worms then
      local force, planet, surface, _, cd = setup(auto, k, nil)
      local ids = {}
      for id, w in pairs(tr.worms) do
        if w.salvo then ids[#ids + 1] = id end
      end
      table.sort(ids)
      for _, id in ipairs(ids) do
        local w = tr.worms[id]
        local sv, su = w.salvo, w.su
        -- (the photon cannon chosen meanwhile: it follows demolishers itself)
        if not (force and cd and W.get(cd.weapon).kind ~= "beam" and su.valid and (su.health or 1) > 0) then
          w.salvo = nil
        elseif sv.wait and tick < sv.wait then
          any = true -- (between two waves)
        else
          sv.wait = nil
          local def = W.get(cd.weapon)
          local near_own = A.own_checker(surface, force, O.radius(cd.weapon, cd.shot) + CA.own_margin)
          local ent, p = A.worm_wave_segment(su, sv.at, sv.n)
          if not p or near_own(p) then ent, p = A.worm_segment(su, 0, 1) end
          local went = false
          if p and not near_own(p) then
            local f = { su = su, seg = true, entity = ent, last = { x = p.x, y = p.y }, safe = { x = p.x, y = p.y } }
            if fire(force, surface, planet, cd, f, "demolisher") then
              went = true
              fired = fired + 1
              w.shots[#w.shots + 1] = f
              w.last_fire = tick
              sv.dealt = sv.dealt + W.through(def, force, planet, cd.shot, 0, su.prototype, f.mult or 1, true) - sv.lost
            end
          end
          local _, _, _, pause = A.worm_wave(sv.at, sv.n)
          sv.at = sv.at + 1
          if not went or sv.at >= sv.n or sv.dealt >= sv.goal then
            w.salvo = nil
          else
            any = true
            if pause then sv.wait = tick + C.salvo_ticks + C.wave_pause end
          end
        end
      end
    end
  end
  auto.salvo_on = any or nil
  return fired
end

-- What keeps the predicted strikes from a demolisher in sight on a planet, for the status window:
-- too few shots ready ({ ready, need }), or a weapon that cannot kill it ({ never }); nil when
-- nothing does.
function PR.worm_note(force, planet)
  local auto = storage.gazer_auto
  local tr = auto and auto.tracks and auto.tracks[force.index .. ":" .. planet]
  if not (tr and tr.worms) then return nil end
  local note
  for _, id in ipairs(sorted_keys(tr.worms)) do
    local c = tr.worms[id].cannot
    if c and c.need then return { "iosys-gui.auto-worm-short", c.ready, c.need } end
    if c and c.never then note = { "iosys-gui.auto-worm-never" } end
  end
  return note
end

-- Every C.interval ticks: looks for enemies not followed yet.
function PR.pass(k, tick)
  local auto = storage.gazer_auto
  auto.tracks = auto.tracks or {}
  local force, planet, surface, cm, cd = setup(auto, k, tick)
  if not force then drop_tracks(auto, k); return end
  local tr = tracks_of(auto, k, true)
  if not cm then
    for _, b in pairs(tr.bands) do drop_ring(b) end
    tr.bands, tr.loose, tr.banded = {}, {}, {}
  else
    -- (an enemy whose band was forgotten may be found again)
    for unit, id in pairs(tr.banded) do if not tr.bands[id] then tr.banded[unit] = nil end end
    -- (a beam draws no rings of these: what the weapon before it left goes)
    if W.get(cm.weapon).kind == "beam" then for _, b in pairs(tr.bands) do drop_ring(b) end end
  end
  if cd and W.get(cd.weapon).kind == "beam" then
    for _, w in pairs(tr.worms) do
      drop_ring(w)
      w.salvo, w.cannot, w.cannot_told = nil, nil, nil
    end
  end
  if not cd then
    for _, w in pairs(tr.worms) do drop_ring(w) end
    tr.worms = {}
    tr.worms_listed = nil
  elseif not tr.worms_listed or tick - (tr.worms_at or 0) >= C.worm_list_ticks then
    -- the demolishers that are there already: asked of the surface at first, and again now and
    -- then for those the game did not tell of (placed in the editor, or made by another mod)
    tr.worms_listed, tr.worms_at = true, tick
    local ok, list = pcall(function() return surface.get_segmented_units() end)
    for _, su in pairs(ok and list or {}) do PR.follow_worm(tr, force, su, tick) end
  end
  near_nests(sight_of(auto, k, force, surface, tick), k, tick)
  -- what the search of every tick looks for (PR.discover_tick), and what the game's word of a
  -- new group or demolisher is taken for (groups, demolishers)
  tr.look = { moving = cm ~= nil, worms = false, groups = cm ~= nil, demolishers = cd ~= nil,
    force_index = force.index, surface_index = surface.index }
  band_loose(tr, tick)
end

-- The head of a demolisher as an entity (the ring and the marks of its shots hang on it).
function head_entity(su)
  local ok, e = pcall(function()
    local seg = su.segments and su.segments[1]
    return seg and seg.entity or nil
  end)
  return ok and e and e.valid and e or nil
end

-- Puts a demolisher among the followed ones (when it is an enemy's and not there yet).
function PR.follow_worm(tr, force, su, tick)
  if not (su and su.valid and su.unit_number) or tr.worms[su.unit_number] then return end
  if not force.is_enemy(su.force) then return end
  tr.worms[su.unit_number] = { su = su, seen = tick, shots = {}, head = head_entity(su) }
end

-- The tracks of the planets whose surface this is, with what each looks for.
local function tracks_on(surface_index)
  local out = {}
  local tracks = storage.gazer_auto and storage.gazer_auto.tracks
  for _, tr in pairs(tracks or {}) do
    local want = tr.look
    if want and tr.bands and want.surface_index == surface_index then out[#out + 1] = tr end
  end
  return out
end

-- The game has made a group (from control.lua): followed from now on, wherever it is.
function PR.on_group_created(event)
  local group = event.group
  if not (group and group.valid) then return end
  for _, tr in ipairs(tracks_on(group.surface.index)) do
    local force = game.forces[tr.look.force_index]
    if tr.look.groups and force and force.is_enemy(group.force) then
      local id = "g" .. group.unique_id
      if not tr.bands[id] then tr.bands[id] = { group = group, seen = event.tick, shots = {}, at = 0 } end
    end
  end
end

-- A demolisher has come to be (from control.lua): followed from now on.
function PR.on_worm_created(event)
  local su = event.segmented_unit
  if not (su and su.valid) then return end
  for _, tr in ipairs(tracks_on(su.surface.index)) do
    local force = game.forces[tr.look.force_index]
    if tr.look.demolishers and force then PR.follow_worm(tr, force, su, event.tick) end
  end
end

------------------------------------------------------------------------------------------------
-- The shots of an integrated strike that follow their enemy (with a predictor at work)
------------------------------------------------------------------------------------------------
-- storage.gazer_auto.strike_tracks[key] = { shots (follow records in flight), ring, anchor,
-- force_index, surface_index, blast, land, until_tick }: one for each bolt at a cell of moving
-- enemies ("c" .. its order) and one for each demolisher ("w" .. its number).
A.follow_position = PR.follow_position

-- Whether a predictor of the force works, over any planet (and its research is done).
A.predictor_works = function(force, planet)
  return PR.researched(force) and PR.predictor(force) ~= nil
end

-- A shot of an integrated strike that follows its enemy has gone (from gazer_auto.lua): it is
-- kept up to date while it falls, and its ring is drawn with the first one.
A.strike_follow = function(force, surface, choice, key, f, spread, tick)
  local auto = storage.gazer_auto
  auto.strike_tracks = auto.strike_tracks or {}
  local land = W.get(choice.weapon).land_ticks(choice.shot)
  local h = auto.strike_tracks[key]
  if not h then
    h = { shots = {}, force_index = force.index, surface_index = surface.index, blast = O.radius(choice.weapon, choice.shot), land = land }
    auto.strike_tracks[key] = h
  end
  h.shots[#h.shots + 1] = f
  h.until_tick = math.max(h.until_tick or 0, (f.land_tick or (tick + land)) + 120)
  local anchor = f.entity
  if not h.ring and anchor and anchor.valid then
    local c = PR.follow_position(f) or anchor.position
    ring_on(h, force, surface, choice, anchor, c, math.min(spread, C.ring_spread_max), f.su and f.su.valid and f.su.speed or 0, h.blast, land, tick)
    if h.ring then
      auto.rings = auto.rings or {}
      auto.rings[#auto.rings + 1] = h.ring
    end
  end
end

-- Every C.fire_ticks (from PR.fire_tick): those shots are kept up to date (a falling rod is drawn
-- where its enemy is), and what has landed is forgotten with its ring.
function strike_pass(auto, tick, rings)
  local tracks = auto.strike_tracks
  if not (tracks and next(tracks)) then return end
  for _, key in ipairs(sorted_keys(tracks)) do
    local h = tracks[key]
    local force, surface = game.forces[h.force_index], game.surfaces[h.surface_index]
    if force and surface then in_flight(h, O.own_checker(surface, force, h.blast + CA.own_margin), force, surface, tick) end
    if not (force and surface) or #h.shots == 0 or tick > h.until_tick then
      drop_ring(h)
      tracks[key] = nil
    elseif h.ring then
      rings[#rings + 1] = h.ring
    end
  end
end

-- Every tick (from control.lua): the search for enemies not followed yet, a few chunks at a time.
-- (All of it at once every C.interval ticks made the game stall at each of those ticks.)
function PR.discover_tick(tick)
  local auto = storage.gazer_auto
  local tracks = auto and auto.tracks
  if not (tracks and next(tracks)) then return end
  for k, tr in pairs(tracks) do
    local want, s = tr.look, auto.sight and auto.sight[k]
    if want and s and tr.bands then
      local force, surface = game.forces[want.force_index], game.surfaces[want.surface_index]
      if force and surface then discover(s, surface, force, tr, want.moving, want.worms, tick) end
    end
  end
end

-- Every C.fire_ticks (from control.lua): one shot for each band and each demolisher followed.
-- Returns the shots fired.
function PR.fire_tick(tick)
  local auto = storage.gazer_auto
  if not auto then return 0 end
  unlight_follow(tick)
  local rings = {}
  strike_pass(auto, tick, rings)
  if not (auto.tracks and next(auto.tracks)) then
    auto.rings = rings[1] and rings or nil
    return 0
  end
  local fired = 0
  for _, k in ipairs(sorted_keys(auto.tracks)) do
    local force, planet, surface, cm, cd = setup(auto, k, nil)
    local tr = tracks_of(auto, k, false)
    if not force then
      drop_tracks(auto, k)
    elseif tr then
      local s = sight_of(auto, k, force, surface, tick)
      -- (a beam follows the bands itself: PR.moving_targets below, scripts/beam_auto.lua)
      if cm and W.get(cm.weapon).kind ~= "beam" then
        fired = fired + fire_bands(force, surface, planet, cm, tr, s, tick, A.auto_ready(force, planet, cm.weapon, cm.shot), rings,
          incoming_rods(surface.index), static_strikes(force, planet))
      end
      if cd and W.get(cd.weapon).kind ~= "beam" then
        fired = fired + fire_worms(force, surface, planet, cd, tr, s, tick, A.auto_ready(force, planet, cd.weapon, cd.shot), rings)
      end
    end
  end
  auto.rings = rings[1] and rings or nil
  return fired
end

-- The moving enemies followed on a planet ("force:planet") that are in sight now, for a weapon that
-- follows them itself (a beam: scripts/beam_auto.lua): up to limit of them, band after band in a
-- fixed order; nil where the predicted strikes are off (nothing chosen, no predictor at work).
-- The bands are kept as a pass of shots keeps them: what is gone, or a band of loners out of sight
-- for long, is forgotten.
function PR.moving_targets(k, tick, limit)
  local auto = storage.gazer_auto
  if not (auto and auto.tracks) then return nil end
  local force, _, surface, cm = setup(auto, k, nil)
  local tr = force and cm and tracks_of(auto, k, false)
  if not tr then return nil end
  local s = sight_of(auto, k, force, surface, tick)
  -- (not those a rod on its way down will kill anyway)
  local rods = incoming_rods(surface.index)
  local out = {}
  for _, id in ipairs(sorted_keys(tr.bands)) do
    if #out >= limit then break end
    local band = tr.bands[id]
    if band.group and not band.group.valid then
      drop_ring(band)
      tr.bands[id] = nil
    else
      local list = members_of(band, tr, tick)
      if #list == 0 then
        -- (a group just made has no members yet: it stays while it is the game's)
        if not (band.group and band.group.valid) then tr.bands[id] = nil end
      else
        local seen = false
        for _, m in ipairs(list) do
          if in_sight(s, m.position) then
            seen = true
            if #out < limit and not (rods[1] and PR.doomed(rods, m)) then out[#out + 1] = m end
          end
        end
        if seen then
          band.seen = tick
        elseif not band.group and tick - (band.seen or tick) > C.lost then
          tr.bands[id] = nil
        end
      end
    end
  end
  return out
end

-- The demolishers followed on a planet whose head is in sight now, for the beam's own hunt, in a
-- fixed order: { su, head (its head's entity) } each; nil where the predicted strikes are off.
-- (Those gone are forgotten, as a pass of shots forgets them.)
function PR.worm_targets(k, tick)
  local auto = storage.gazer_auto
  if not (auto and auto.tracks) then return nil end
  local force, _, surface, _, cd = setup(auto, k, nil)
  local tr = force and cd and tracks_of(auto, k, false)
  if not tr then return nil end
  local s = sight_of(auto, k, force, surface, tick)
  local out = {}
  for _, id in ipairs(sorted_keys(tr.worms)) do
    local w = tr.worms[id]
    local su = w.su
    if not (su.valid and (su.health or 1) > 0) then
      drop_ring(w)
      tr.worms[id] = nil
    else
      if not (w.head and w.head.valid) then w.head = head_entity(su) end
      if w.head and in_sight(s, w.head.position) then
        w.seen = tick
        out[#out + 1] = { su = su, head = w.head }
      end
    end
  end
  return out
end

------------------------------------------------------------------------------------------------
-- The look of a predictor that is ready: a cyan light, and glowing dots rising from its antenna
------------------------------------------------------------------------------------------------
-- Ready: researched, with power, and something chosen against moving enemies or demolishers on
-- any planet (one predictor serves them all). (Whether enemies are about does not matter.)
function PR.is_ready(g)
  local e = g.entity
  if not PR.is_predictor(g) or not g.on or not PR.researched(e.force) then return false end
  local prefix = e.force.index .. ":"
  for k in pairs(storage.gazer_auto and storage.gazer_auto.pick or {}) do
    if k:sub(1, #prefix) == prefix then
      local cm, cd = choices(e.force, k:sub(#prefix + 1))
      if cm or cd then return true end
    end
  end
  return false
end

-- the middle of the antenna, from the middle of the building
local ANTENNA = { x = -0.05, y = -2.87 }

-- Every C.interval ticks: the light of each predictor on or off, and the list of the ready ones.
function PR.update_looks()
  local lit = {}
  for _, g in pairs(storage.gazers or {}) do
    local e = g.entity
    -- (also a test gazer: one that no longer works as a predictor loses its light here)
    if e.valid and (PR.is_predictor(g) or g.light) then
      if PR.is_ready(g) then
        lit[#lit + 1] = e
        if not (g.light and g.light.valid) then
          g.light = rendering.draw_light({
            sprite = "utility/light_medium", scale = 1.6, intensity = 0.6, color = { 0.47, 0.86, 1 },
            target = { entity = e, offset = { ANTENNA.x, ANTENNA.y - 0.8 } }, surface = e.surface,
          })
        end
      elseif g.light then
        if g.light.valid then g.light.destroy() end
        g.light = nil
      end
    end
  end
  storage.predictors_lit = lit
end

-- Every C.spark_ticks (from control.lua): each ready predictor sends up a glowing dot.
function PR.sparks()
  local lit = storage.predictors_lit
  if not (lit and lit[1]) then return end
  for _, e in ipairs(lit) do
    if e.valid then
      local p = e.position
      -- (the dot's picture is 2 tiles tall and starts at its lower end)
      e.surface.create_entity({
        name = S.PREDICTOR_SPARK,
        position = { p.x + ANTENNA.x + (math.random() - 0.5) * 0.7, p.y + ANTENNA.y - 0.85 },
      })
    end
  end
end

-- Every C.interval ticks (from control.lua): the look of the predictors, and for each planet
-- something is chosen for, the search for enemies.
function PR.tick(tick)
  PR.update_looks()
  local auto = storage.gazer_auto
  if not auto then return end
  auto.tracks = auto.tracks or {}
  -- (in a fixed order, so the alerts come the same for everyone; the planets nothing is chosen
  -- for any more lose their tracks)
  local keys = {}
  for k in pairs(auto.pick) do keys[k] = true end
  for k in pairs(auto.tracks) do keys[k] = true end
  for _, k in ipairs(sorted_keys(keys)) do PR.pass(k, tick) end
end

return PR
