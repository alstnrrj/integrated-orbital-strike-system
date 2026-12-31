-- C.H.E.L.I.O.S. beam (docs/sunlight-plan.md, 3.). Held down with the designator's left button: an
-- aim circle brightens where the cursor is (C.beam_prepare ticks), then one beam (as wide as the
-- cannons the player merges; the others wait) comes down there and follows the cursor at up to C.beam_speed tiles a second. Every C.beam_pulse ticks they take photons
-- from the photon cannons of the platforms over that planet that have power (each platform up to its
-- condenser's strength, shared by the players firing there), and hit everything within their
-- radius with the damage of those photons. A hold stops when the button is let go, the designator is
-- put away, the weapon is changed, the photons or the power run out, or after C.beam_max_ticks.
-- A right drag sweeps the area once (zigzag along its long side; several beams stand side by side
-- like a comb and go up and down, so their columns do not overlap); a shift + right drag hunts the
-- enemies in it then (beams whose columns would overlap become one) (a moving one or a demolisher only after the
-- predictive strike research). Those go on by themselves as the player's orders (tasks), in turn:
-- the next sweep comes down beside the ones going on when the cannons they leave make one beam of
-- what the player merges (a hunt goes on alone). A sweep wider than tall is one beam going across.
-- A hold takes the cannons the player merges first: the tasks take what it leaves, and those that
-- cannot (the last ones first) rest while it fires (lifted "hold").
--   storage.beams[player index] = the player's hold; storage.beams["task:" .. player index .. ":" ..
--     task id] = the group of a task of theirs going on (key: its key there, when it is not the
--     player's index):
--   group { player, key, force, surface, planet, mode ("hold", "sweep",
--     "hunt"), task, x, y (the middle of the beams), tx, ty (the cursor), ax, ay (where the drag
--     began), old (where the drag began before it began again), start, fire_at, ends, empty, firing,
--     lit (its L.U.M.E.N. record), width, radius (of each beam), power = { pct, why = { reason ... } }
--     (the strength of its last hit and why it is less, for the HUD), alloc (a task's: the cannons
--     it may take now), parts = { beam ... } }
--   beam = { player, force, surface, x, y, dx, dy (from the middle), k (cannons in it when it came
--     down), km (cannons it may take at the most: the player's choice; a hunt's beam none), width,
--     radius, fire_at, quiet, target (a hunt's), lk (its look: scripts/beam_look.lua) }
--   storage.beam_tasks[player index] = { task ... } (in turn: the first ones are those going on)
--   storage.beam_dirty[player index] = true: who takes which cannons looked at again on the next tick
--   task = { id, kind ("sweep", "hunt"), force, surface, planet, area, start (the corner it begins
--     at), fired (ticks fired), path, wp, cx, cy (a sweep's way and where it is), n, k, dwell,
--     targets = { { e, su } ... } (a hunt's), total, next_assign, lifted (why it waits), begun,
--     evap = { box, left, kept, next } (a sweep over resources its player evaporates: the box
--     around them, how many are left, how many the drills keep, when it may look again),
--     melt = true (a hunt of asteroids left in the ground, to melt them: scripts/melt.lua),
--     marks (its position warning: render objects), marks_wp (the sweep's way drawn from there) }
local S = require("shared")
local U = require("scripts.util")
local KL = require("scripts.kills")
local W = require("scripts.weapons")
local CH = require("scripts.chelios")
local AC = require("scripts.achievements")
local G = require("scripts.gazer")
local LK = require("scripts.beam_look")
local EV = require("scripts.evaporate")
local ML = require("scripts.melt")
local LN = require("scripts.link")

local BM = {}
local C = S.CHELIOS

-- Whether orders of the player may wait (scripts/orders.lua; set by control.lua).
BM.queue_allowed = function(force, player) return true end

-- (an asteroid the Asteroid Slinger left in the ground: the beam does not break it -- user, 2026-12-11)
local function spare_left(e) return e.type == "simple-entity" and S.is_left(e.name) end

function BM.init()
  storage.beams = storage.beams or {}
  storage.beam_tasks = storage.beam_tasks or {}
  storage.next_beam_task = storage.next_beam_task or 1
  storage.beam_heat = storage.beam_heat or {}
  storage.beam_dirty = storage.beam_dirty or {}
  -- (a beam of an older version: the beam was the group; a task's group under its player's index,
  -- then under "task:" .. its player's index)
  local moved = {}
  for index, g in pairs(storage.beams) do
    if not g.parts then
      LK.close(g)
      storage.beams[index] = nil
    elseif g.task and not g.auto and (type(index) == "number" or index == "task:" .. tostring(g.player)) then
      moved[#moved + 1] = index
    end
  end
  for _, index in ipairs(moved) do
    local g = storage.beams[index]
    storage.beams[index] = nil
    g.key = "task:" .. g.player .. ":" .. g.task.id
    g.task.begun = true
    storage.beams[g.key] = g
  end
  -- (tasks of an older version: told already whether they wait; the ones going on came down first)
  for _, list in pairs(storage.beam_tasks) do
    for _, t in ipairs(list) do
      t.noted = true
      if storage.beams["task:" .. t.player .. ":" .. t.id] then t.begun, t.claimed = true, t.claimed or 0 end
    end
  end
  LK.init()
  EV.init()
end

------------------------------------------------------------------------------------------------
-- Where the photons come from
------------------------------------------------------------------------------------------------
-- A test condenser's stand-in cannons ({ entity = the condenser, virtual = true }), kept between
-- calls (not saved: made again the same way after a load).
local VIRTUAL = {}
local function virtual_cannons(rec, n)
  local unit = rec.entity.unit_number
  local v = VIRTUAL[unit]
  if not (v and v.entity == rec.entity) then v = { entity = rec.entity }; VIRTUAL[unit] = v end
  for i = #v + 1, n do v[i] = { entity = rec.entity, virtual = true } end
  return v
end

-- The platforms over a planet with photon cannons of a force: { surface, cannons = { record ... },
-- cap = photons a second (its linked condensers' strength; a normal one's without a condenser) } each.
function BM.sources(force, planet)
  local by, list = {}, {}
  for _, k in pairs(storage.cannons or {}) do
    local e = k.entity
    if e.valid and e.force.index == force.index then
      local s = e.surface
      local src = by[s.index]
      if src == nil then
        src = false
        if U.orbit_planet(s) == planet then
          -- (its linked condensers' strength: scripts/link.lua)
          src = { surface = s, cannons = {}, cap = LN.cap(s.index) }
          list[#list + 1] = src
        end
        by[s.index] = src
      end
      if src then src.cannons[#src.cannons + 1] = k end
    end
  end
  -- a test condenser counts as the photon cannons set beside its window (no quality limit)
  for _, rec in pairs(storage.condensers or {}) do
    local e = rec.entity
    local n = rec.infinite and rec.test_cannons or 0
    if n > 0 and e.valid and e.force.index == force.index and U.orbit_planet(e.surface) == planet then
      local s = e.surface
      local src = by[s.index]
      if not src then
        src = { surface = s, cannons = {}, cap = 0 }
        list[#list + 1] = src
        by[s.index] = src
      end
      src.test = true
      local v = virtual_cannons(rec, n)
      for i = 1, n do src.cannons[#src.cannons + 1] = v[i] end
    end
  end
  -- (a platform's beam is as strong as its cannons make it, C.cannon_rate each, up to its condenser's
  -- strength; with a test condenser, with no limit)
  for _, src in ipairs(list) do
    src.cap = src.test and #src.cannons * C.cannon_rate or math.min(src.cap, #src.cannons * C.cannon_rate)
  end
  return list
end

-- What the platforms over a planet have for the beam: photons in their condensers, storage tanks
-- and cannons, and photons a second at the most (nil when no platform there has a cannon).
function BM.available(force, planet)
  local sources = BM.sources(force, planet)
  if not sources[1] then return nil end
  local photons, rate = 0, 0
  local on = {}
  for _, src in ipairs(sources) do
    rate = rate + src.cap
    on[src.surface.index] = true
    for _, k in ipairs(src.cannons) do
      if not k.virtual then photons = photons + k.entity.get_fluid_count(S.PHOTONS) end
    end
  end
  local tanks = {}
  for _, rec in pairs(storage.condensers or {}) do
    local e = rec.entity
    if e.valid and on[e.surface.index] then
      photons = photons + e.get_fluid_count(S.PHOTONS)
      -- (and the storage tanks of its platform, once for all its condensers)
      if not tanks[e.surface.index] then
        tanks[e.surface.index] = true
        for _, tank in pairs(CH.tanks(e.surface)) do
          if tank.valid then photons = photons + tank.get_fluid_count(S.PHOTONS) end
        end
      end
    end
  end
  return photons, rate
end

local function amount_of(f) return type(f) == "table" and (f.amount or 0) or (tonumber(f) or 0) end
-- Takes up to n photons from a cannon: its turret buffer (box 2) first, then its pipe box (1).
local function take_photons(e, n)
  local got = 0
  for _, box in ipairs({ 2, 1 }) do
    if got >= n - 1e-9 then break end
    local ok, f = pcall(e.remove_fluid, box, n - got)
    if ok then got = got + amount_of(f) end
  end
  return got
end

local function count_cannons(sources)
  local n = 0
  for _, src in ipairs(sources) do n = n + #src.cannons end
  return n
end

------------------------------------------------------------------------------------------------
-- How many beams, how wide, and where
------------------------------------------------------------------------------------------------
local function say(player, key, ...)
  if player and player.valid and player.connected and key then
    player.create_local_flying_text({ text = { "iosys-msg." .. key, ... }, create_at_cursor = true })
  end
end

-- Whose a group or a task is (the automatic strikes' are no one's: their key is not a player's index).
local function player_of(index) return type(index) == "number" and game.get_player(index) or nil end

-- Cannons a player puts into one beam (chosen with the density keys; all of them at first).
-- Whether a player's beams evaporate resources (status window; after the research).
function BM.evaporates(player)
  local st = storage.players and storage.players[player.index]
  return (st and st.evaporate and EV.researched(player.force)) or false
end

function BM.researched_evaporation(force) return EV.researched(force) end

-- The cannons a player merges into one beam over a planet (each planet its own: st.beam_merges;
-- a planet not chosen yet, or no planet, as the one kept before that: st.beam_merge).
function BM.merge_of(player_index, planet)
  local st = storage.players and storage.players[player_index]
  if not st then return C.beam_merge_first end
  local m = planet and st.beam_merges and st.beam_merges[planet]
  return m or st.beam_merge or C.beam_merge_first
end

function BM.set_merge(st, planet, n)
  if planet then
    st.beam_merges = st.beam_merges or {}
    st.beam_merges[planet] = n
  else
    st.beam_merge = n
  end
end

-- Where a task's group is kept in storage.beams (the automatic strikes': under their own key).
local function task_key(task) return task.auto and task.player or "task:" .. task.player .. ":" .. task.id end
local function key_of(g) return g.key or g.player end

-- The groups of a player's tasks going on (at a planet, or anywhere).
local function task_groups(player_index, planet)
  local out = {}
  for _, t in ipairs(storage.beam_tasks and storage.beam_tasks[player_index] or {}) do
    local g = storage.beams[task_key(t)]
    if g and (not planet or g.planet == planet) then out[#out + 1] = g end
  end
  return out
end
BM.task_groups = task_groups

-- Who takes which cannons is looked at again for a player on the next tick.
local function dirty(player_index)
  if storage.beam_dirty and type(player_index) == "number" then storage.beam_dirty[player_index] = true end
end

-- Players firing at a planet (their beams come down already, with firing_only), each once (a hold
-- and the tasks of the same player share that player's cannons). (The automatic strikes' beams are
-- not counted: they rest while a player fires.)
local function count_firing(force_index, planet, firing_only)
  local n, now, seen = 0, game.tick, {}
  for _, o in pairs(storage.beams) do
    if not o.auto and not seen[o.player] and o.force == force_index and o.planet == planet
      and (not firing_only or now >= o.fire_at) then
      seen[o.player] = true
      n = n + 1
    end
  end
  return n
end

-- The cannons a group is made of.
local function demand(g)
  local n = 0
  for _, p in ipairs(g.parts) do n = n + p.k end
  return n
end

-- The beams of a player with share cannons who merges merge cannons into one: as many beams as fill
-- merge each (the rest wait), or one of all of them when they are fewer. Returns the number of beams
-- and the cannons in each.
function BM.split(share, merge)
  if share < merge then return 1, share end
  return math.max(1, math.floor(share / merge + 1e-9)), merge
end

-- How wide a beam of k cannons is, in cannons, and how many times the photons it takes for that.
local function wide(k) return math.max(1, math.min(k, C.beam_wide_max)) end
local function thirst(k) return 1 + (wide(k) - 1) * C.beam_wide_cost end
local function width_of(k) return C.beam_width * wide(k) end
BM.width_of = width_of

-- How many of n beams of width w a sweep over a box takes: one going across when it is wider than
-- tall; otherwise as many side by side as cover it across (BM.evap_beams below).
function BM.sweep_beams(box, n, w)
  if n > 1 and box.right_bottom.x - box.left_top.x > box.right_bottom.y - box.left_top.y + 1e-6 then return 1 end
  return BM.evap_beams(box, n, w)
end

local function new_part(g, x, y, k, quiet)
  local w = width_of(k)
  return { player = g.player, force = g.force, surface = g.surface, x = x, y = y, dx = 0, dy = 0, k = k,
    width = w, radius = w / 2, fire_at = g.fire_at, quiet = quiet or nil }
end

------------------------------------------------------------------------------------------------
-- Who takes which cannons: a cannon is one beam's worth, given whole, first come first served.
-- The holds (players') take theirs when pressed, of what no one else uses (their player's own tasks
-- rest for it); the tasks what the holds leave, those going on first (see allocate_all below).
------------------------------------------------------------------------------------------------
-- The players' holds at a planet, the first pressed first.
local function holds_at(force_index, planet)
  local list = {}
  for _, g in pairs(storage.beams) do
    if g.mode == "hold" and g.force == force_index and g.planet == planet and g.parts[1] then list[#list + 1] = g end
  end
  table.sort(list, function(a, b)
    if a.start ~= b.start then return a.start < b.start end
    return a.player < b.player
  end)
  return list
end

-- The players' task groups going on at a planet.
local function task_groups_at(force_index, planet)
  local out = {}
  for _, list in pairs(storage.beam_tasks) do
    for _, t in ipairs(list) do
      if t.force == force_index and t.planet == planet then
        local g = storage.beams[task_key(t)]
        if g then out[#out + 1] = g end
      end
    end
  end
  return out
end

-- What a task's group takes now.
local function taken_by(g) return g.alloc or demand(g) end

-- The cannons over a planet the players' beams use now (but those of player_index, when given).
local function used_at(force_index, planet, but)
  local n = 0
  for _, h in ipairs(holds_at(force_index, planet)) do
    if h.player ~= but then n = n + h.parts[1].k end
  end
  for _, g in ipairs(task_groups_at(force_index, planet)) do
    if g.player ~= but then n = n + taken_by(g) end
  end
  return n
end

-- The cannons in a hold the player would press now (for its width and the HUD): as many as they
-- merge, of those no one else uses (their own tasks rest for it). Nil without cannons, 0 when the
-- others use them all.
function BM.hold_cannons(player, planet)
  local cannons = count_cannons(BM.sources(player.force, planet))
  if cannons == 0 then return nil end
  local free = math.max(0, cannons - used_at(player.force.index, planet, player.index))
  return math.min(BM.merge_of(player.index, planet), cannons, free)
end

-- The beams of a new task of a player now (for the preview): their number and the cannons in each,
-- of the cannons no beam uses (one beam of what they merge when fewer: it waits for them then); nil
-- without cannons.
function BM.plan_of(player, planet)
  local cannons = count_cannons(BM.sources(player.force, planet))
  if cannons == 0 then return nil end
  local merge = math.min(BM.merge_of(player.index, planet), cannons)
  local left = cannons - used_at(player.force.index, planet)
  return BM.split(math.max(left, merge), merge)
end

-- The cannons a group may take in a hit: a task's what it was given, a hold's its own (as far as
-- the holds pressed before it leave, when cannons were lost).
local function group_share(g, cannons)
  if g.auto then return cannons end
  if g.task then
    local T = demand(g)
    return math.min(taken_by(g), T, cannons)
  end
  local before = 0
  for _, h in ipairs(holds_at(g.force, g.planet)) do
    if h == g then break end
    before = before + h.parts[1].k
  end
  local p = g.parts[1]
  return math.max(0, math.min(p and p.k or 0, cannons - before))
end

------------------------------------------------------------------------------------------------
-- Groups of beams
------------------------------------------------------------------------------------------------
local function close_parts(g)
  for _, p in ipairs(g.parts or {}) do LK.close(p) end
  g.parts = {}
end

-- For other mods (scripts/remote.lua): an order is told of once when its beams first fire
-- (BM.on_started) and once when it is over (BM.on_stopped); not while it rests, and not at all when
-- it never fired. What lasts as long as the order keeps its number (api_id): a task, or a hold's group.
--   o: the task or the hold's group; g: its group now (nil: a task resting)
local function api_info(o, g)
  local task = (g and g.task) or (o.kind and o) or nil
  local src = g or o
  local auto = (task and task.auto) and true or false
  return {
    beam_id = o.api_id,
    force_index = src.force, surface_index = src.surface, planet = src.planet,
    mode = task and task.kind or "hold",
    auto = auto,
    player_index = (not auto and type(src.player) == "number") and src.player or nil,
    -- (the middle of its beams; a task resting: where its sweep is, or where it first came down)
    position = { x = g and g.x or o.cx or o.api_x, y = g and g.y or o.cy or o.api_y },
    area = (task and not auto and task.area) and {
      left_top = { x = task.area.left_top.x, y = task.area.left_top.y },
      right_bottom = { x = task.area.right_bottom.x, y = task.area.right_bottom.y },
    } or nil,
  }
end
local function api_started(g)
  local o = g.task or g
  if o.api_id then return end
  storage.next_beam_api_id = (storage.next_beam_api_id or 0) + 1
  o.api_id = storage.next_beam_api_id
  o.api_x, o.api_y = g.x, g.y
  if BM.on_started then BM.on_started(api_info(o, g)) end
end
local function api_stopped(o, g)
  if not o.api_id then return end
  local info = api_info(o, g)
  o.api_id = nil
  if BM.on_stopped then BM.on_stopped(info) end
end

-- The orders of a force whose beams have fired over a planet and are not over (the remote
-- interface's get_beams): as told when they began, with resting and beams = { { position, radius } ... }.
function BM.api_list(force_index, planet)
  local out, seen = {}, {}
  for _, g in pairs(storage.beams or {}) do
    local o = g.task or g
    if o.api_id and g.force == force_index and g.planet == planet then
      local info = api_info(o, g)
      info.resting, info.beams = false, {}
      for i, p in ipairs(g.parts or {}) do info.beams[i] = { position = { x = p.x, y = p.y }, radius = p.radius } end
      out[#out + 1] = info
      seen[o] = true
    end
  end
  for _, list in pairs(storage.beam_tasks or {}) do
    for _, t in ipairs(list) do
      if t.api_id and not seen[t] and t.force == force_index and t.planet == planet then
        local info = api_info(t, nil)
        info.resting, info.beams = true, {}
        out[#out + 1] = info
      end
    end
  end
  table.sort(out, function(a, b) return a.beam_id < b.beam_id end)
  return out
end

local function stop(g, reason, ...)
  if not g.task then api_stopped(g, g) end -- (a hold; a task's: end_task)
  close_parts(g)
  if storage.beams[key_of(g)] == g then storage.beams[key_of(g)] = nil end
  -- (a hold gone: the tasks it rested take its cannons again)
  if g.mode == "hold" then dirty(g.player) end
  if reason then say(player_of(g.player), reason, ...) end
end

local function new_group(player_index, force_index, surface, planet, mode, x, y)
  local now = game.tick
  return {
    player = player_index, force = force_index, surface = surface.index, planet = planet, mode = mode,
    x = x, y = y, tx = x, ty = y, ax = x, ay = y,
    start = now, fire_at = now + C.beam_prepare, empty = 0, parts = {},
  }
end

-- Aims the group's beams where they stand.
local function aim_parts(g, surface)
  for _, p in ipairs(g.parts) do LK.aim(p, surface) end
end

------------------------------------------------------------------------------------------------
-- Position warnings of tasks (per-player setting): a waiting task's area dashed; a sweep going on
-- its way still ahead, a hunt going on rings on its enemies (fastened to them: they go with them
-- and go out when they die); on the ground and on the map.
------------------------------------------------------------------------------------------------
local WARN_GOLD = { 0.9, 0.72, 0.3, 0.85 }

local function warn_viewers(force)
  local list = {}
  for _, p in pairs(force.connected_players) do
    if U.player_setting(p, "iosys-strike-warning-chelios", "all") ~= "none" then list[#list + 1] = p end
  end
  return list
end

local function clear_marks(task)
  for _, o in pairs(task.marks or {}) do if o.valid then o.destroy() end end
  task.marks = nil
end

-- A line or circle on the ground and on the map (a little wider there: map lines keep their width in pixels).
local function warn_draw(task, f, args, surface, viewers)
  args.surface, args.players, args.draw_on_ground = surface, viewers, true
  task.marks[#task.marks + 1] = f(args)
  local a2 = {}
  for k, v in pairs(args) do a2[k] = v end
  a2.render_mode, a2.draw_on_ground, a2.width = "chart", nil, (args.width or 2) + 1
  task.marks[#task.marks + 1] = f(a2)
end

-- Draws the task's warning again: going (it is the one going on) or waiting.
function BM.draw_marks(task, going)
  clear_marks(task)
  local surface, force = game.surfaces[task.surface], game.forces[task.force]
  if not (surface and force) then return end
  local viewers = warn_viewers(force)
  task.marks = {}
  if not viewers[1] then return end
  if not going then
    -- the area's edge, every other 4 tiles
    local lt, rb = task.area.left_top, task.area.right_bottom
    local function dashes(x1, y1, x2, y2)
      local len = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
      local n = math.max(1, math.floor(len / 4))
      for i = 0, n - 1, 2 do
        local a, b = i / n, math.min(1, (i + 1) / n)
        warn_draw(task, rendering.draw_line, { color = WARN_GOLD, width = 2,
          from = { x1 + (x2 - x1) * a, y1 + (y2 - y1) * a }, to = { x1 + (x2 - x1) * b, y1 + (y2 - y1) * b } }, surface, viewers)
      end
    end
    dashes(lt.x, lt.y, rb.x, lt.y); dashes(rb.x, lt.y, rb.x, rb.y)
    dashes(rb.x, rb.y, lt.x, rb.y); dashes(lt.x, rb.y, lt.x, lt.y)
    return
  end
  if task.kind == "sweep" and task.path then
    task.marks_wp = task.wp
    local x, y = task.cx, task.cy
    for i = task.wp, #task.path do
      local q = task.path[i]
      warn_draw(task, rendering.draw_line, { color = WARN_GOLD, width = 2, from = { x, y }, to = { q[1], q[2] } }, surface, viewers)
      x, y = q[1], q[2]
    end
  elseif task.kind == "hunt" then
    for _, t in ipairs(task.targets or {}) do
      if t.e.valid then
        warn_draw(task, rendering.draw_circle, { color = WARN_GOLD, width = 2, radius = 2, filled = false, target = t.e }, surface, viewers)
      end
    end
  end
end

------------------------------------------------------------------------------------------------
-- Tasks (sweeps and hunts): the player's orders, one going on at a time
------------------------------------------------------------------------------------------------
local function tasks_of(player_index)
  local list = storage.beam_tasks[player_index]
  if not list then list = {}; storage.beam_tasks[player_index] = list end
  return list
end

-- The task going on (or waiting to go on) for a player.
function BM.task_of(player_index)
  local list = storage.beam_tasks[player_index]
  return list and list[1] or nil
end

-- A task leaves the list (done, cancelled or failed); its beams stop.
local function end_task(task, reason, ...)
  local list = storage.beam_tasks[task.player] or {}
  for i, t in ipairs(list) do
    if t == task then table.remove(list, i); break end
  end
  if not list[1] then storage.beam_tasks[task.player] = nil end
  dirty(task.player)
  clear_marks(task)
  task.ended = reason or true -- (why, for the automatic strikes: scripts/beam_auto.lua)
  local g = storage.beams[task_key(task)]
  if not (g and g.task == task) then g = nil end
  api_stopped(task, g)
  if g then stop(g) end
  if reason then say(player_of(task.player), reason, ...) end
end

-- Cancels a player's task (status window).
function BM.cancel_task(player_index, id)
  for _, t in ipairs(storage.beam_tasks[player_index] or {}) do
    if t.id == id then end_task(t); return true end
  end
  return false
end

-- Cancels the tasks of a player that wait (not the one going on: they stopped using the queue).
function BM.cancel_waiting(player_index)
  local list = storage.beam_tasks[player_index] or {}
  for i = #list, 2, -1 do end_task(list[i]) end
end

-- Cancels the tasks of a force at a planet (status window: cancel all).
function BM.cancel_planet(force_index, planet)
  for _, list in pairs(storage.beam_tasks) do
    for i = #list, 1, -1 do
      local t = list[i]
      if t and t.force == force_index and t.planet == planet then end_task(t) end
    end
  end
end

-- The tasks of a force at a planet (status window), first = going on (or resting while its player
-- fires, or the queue is paused) rather than waiting for those ahead.
function BM.tasks(force_index, planet)
  local out = {}
  for _, list in pairs(storage.beam_tasks) do
    for i, t in ipairs(list) do
      if t.force == force_index and t.planet == planet then
        local on = storage.beams[task_key(t)] ~= nil or t.lifted == "hold" or t.lifted == "paused"
          or (i == 1 and t.lifted ~= "waiting")
        out[#out + 1] = { task = t, first = on }
      end
    end
  end
  table.sort(out, function(a, b) return a.task.id < b.task.id end)
  return out
end

-- Rough ticks a task has left: a sweep by the rest of its way, a hunt not known (nil).
function BM.task_eta(task)
  if task.kind ~= "sweep" or not task.path or task.evap then return nil end
  local d, x, y = 0, task.cx, task.cy
  for i = task.wp, #task.path do
    local q = task.path[i]
    d = d + math.sqrt((q[1] - x) ^ 2 + (q[2] - y) ^ 2)
    x, y = q[1], q[2]
  end
  return math.ceil(d / C.beam_speed * 60) + (task.dwell or 0)
end

-- What is left of a hunt: enemies alive of all.
local function alive(t)
  if t.su then return t.su.valid and (t.su.health or 1) > 0 end
  return t.e.valid and (t.e.health or 1) > 0
end
function BM.hunt_left(task)
  local n = 0
  for _, t in ipairs(task.targets or {}) do if alive(t) then n = n + 1 end end
  return n, task.total or 0
end

------------------------------------------------------------------------------------------------
-- How many of n beams of width w side by side it takes to cover a box across (several beams go up and
-- down, side by side across x): a sweep's area or its resources' box; the others rest.
function BM.evap_beams(box, n, w)
  if n <= 1 then return n end
  local need = math.ceil((box.right_bottom.x - box.left_top.x) / w - 1e-6)
  return math.max(1, math.min(n, need))
end

------------------------------------------------------------------------------------------------
-- A sweep's way: the middle of the comb of n beams of width w, zigzag up and down (a beam hits an oval
-- only C.beam_squash as tall as it is wide: going up and down it covers its whole width; one beam goes
-- across instead only when that takes fewer turns, an area much wider than tall), from the corner it
-- begins at; band after band n beams wide (the last one against the far edge).
-- Returns the way ({ x, y } each) and the comb's direction across ({ x, y }, a unit).
-- phase (evaporation, nil otherwise): the beams' lines put on the world's grid of width w, moved by
-- phase across (0 or w / 2 on every other pass), so what lay between two lines (only touched by the
-- beams' edges) is under the middle of one the next time.
------------------------------------------------------------------------------------------------
function BM.sweep_path(area, start, n, w, phase)
  local x1, y1, x2, y2 = area.left_top.x, area.left_top.y, area.right_bottom.x, area.right_bottom.y
  -- (several beams always side by side, going up and down: their columns do not overlap)
  local q = C.beam_squash
  local long_x = n <= 1 and (x2 - x1) * math.ceil((y2 - y1) / (w * q) - 1e-6) < (y2 - y1) * math.ceil((x2 - x1) / w - 1e-6)
  -- long (l) and short (s) sides from the corner it begins at
  local l0, l1, s0, s1
  if long_x then
    l0, l1 = x1, x2; s0, s1 = y1, y2
    if math.abs(start.x - x2) < math.abs(start.x - x1) then l0, l1 = x2, x1 end
    if math.abs(start.y - y2) < math.abs(start.y - y1) then s0, s1 = y2, y1 end
  else
    l0, l1 = y1, y2; s0, s1 = x1, x2
    if math.abs(start.y - y2) < math.abs(start.y - y1) then l0, l1 = y2, y1 end
    if math.abs(start.x - x2) < math.abs(start.x - x1) then s0, s1 = x2, x1 end
  end
  -- (wa: what a beam covers across its way, wl: along it)
  local wa, wl = long_x and w * q or w, long_x and w or w * q
  local r, B = wa / 2, n * wa
  local dl, ds = l1 >= l0 and 1 or -1, s1 >= s0 and 1 or -1
  local a, b
  if math.abs(l1 - l0) <= wl then a = (l0 + l1) / 2; b = a
  else a, b = l0 + dl * wl / 2, l1 - dl * wl / 2 end
  local bands = {}
  local short = math.abs(s1 - s0)
  if short <= B then bands[1] = (s0 + s1) / 2
  else
    local m = math.ceil(short / B - 1e-6)
    for i = 0, m - 2 do bands[#bands + 1] = s0 + ds * (B / 2 + i * B) end
    bands[#bands + 1] = s1 - ds * B / 2
  end
  if phase then
    -- (the comb's lines are its middle +- whole widths, and half a width off it with n even)
    -- (phase given in widths: across a way that goes across, as much of the oval's height)
    local t = phase * wa / w + (n % 2 == 0 and r or 0)
    local snapped = {}
    for _, s in ipairs(bands) do
      local v = t + math.floor((s - t) / wa + 0.5) * wa
      if not (snapped[#snapped] and math.abs(snapped[#snapped] - v) < 1e-6) then snapped[#snapped + 1] = v end
    end
    bands = snapped
  end
  local path = {}
  local function put(l, s)
    local q = long_x and { l, s } or { s, l }
    local last = path[#path]
    if not (last and math.abs(last[1] - q[1]) < 1e-6 and math.abs(last[2] - q[2]) < 1e-6) then path[#path + 1] = q end
  end
  for i, s in ipairs(bands) do
    if i % 2 == 1 then put(a, s); put(b, s) else put(b, s); put(a, s) end
  end
  return path, long_x and { 0, 1 } or { 1, 0 }
end

------------------------------------------------------------------------------------------------
-- A hunt: who is hunted with how many cannons
------------------------------------------------------------------------------------------------
-- The enemies in an area the force sees now, for a hunt: moving ones (and demolishers) only with the
-- predictive strike research. Returns the list ({ e, su } each) and how many moving ones were left out.
-- lit: chunks counted as seen besides (just lit by L.U.M.E.N., G.light_strike).
function BM.hunt_targets(surface, force, area, lit)
  local predict = U.researched(force, S.TECH_PREDICT)
  local list, seen, left_out = {}, {}, 0
  local vis = {}
  local function visible(p)
    local cx, cy = math.floor(p.x / 32), math.floor(p.y / 32)
    local key = cx * 1048576 + cy
    local v = vis[key]
    if v == nil then v = ((lit and lit[key]) or force.is_chunk_visible(surface, { x = cx, y = cy })) and true or false; vis[key] = v end
    return v
  end
  for _, e in pairs(surface.find_entities_filtered({ area = area, type = S.HOSTILE_TYPES })) do
    if e.valid and e.force and force.is_enemy(e.force) and visible(e.position) then
      if e.type == "segment" or e.type == "segmented-unit" then
        local su = e.segmented_unit
        if su and su.valid and not seen["su" .. su.unit_number] then
          seen["su" .. su.unit_number] = true
          if predict then list[#list + 1] = { e = e, su = su } else left_out = left_out + 1 end
        end
      elseif U.is_mobile(e) and not predict then
        left_out = left_out + 1
      else
        list[#list + 1] = { e = e }
      end
    end
  end
  return list, left_out
end

-- Where a hunted enemy is. A demolisher: behind its head by about its beam's radius (t.aim_r, set
-- when it is given its cannons), so that the beam's circle reaches from its head back over its
-- body -- the first segment that far from the head (the middle one of a body that is shorter).
-- That segment is kept (t.mid) and chosen again every C.hunt_every ticks: the body bends.
local function target_pos(t)
  if t.su then
    local now = game.tick
    if t.mid and t.mid.valid and now < (t.mid_until or 0) then return t.mid.position end
    local ok, e = pcall(function()
      local segs = t.su.segments
      local hp = segs[1].entity.position
      local r = (t.aim_r or 0) * 0.9 -- (the head a little inside the circle)
      for i = 1, #segs do
        local se = segs[i].entity
        local p = se.position
        if (p.x - hp.x) ^ 2 + (p.y - hp.y) ^ 2 >= r * r then return se end
      end
      return segs[math.ceil(#segs / 2)].entity
    end)
    if ok and e and e.valid then
      t.mid, t.mid_until = e, now + C.hunt_every
      return e.position
    end
    if t.mid and t.mid.valid then return t.mid.position end
    if t.e and t.e.valid then return t.e.position end
    return nil
  end
  return t.e.valid and t.e.position or nil
end

-- A demolisher takes the part of its body under the beam (S.CHELIOS): each of its segments in the
-- beam's circle 1 / its segments of a hit. Their number, by the unit (the same all its life; kept
-- here only, worked out again after a load).
local seg_totals = {}
local function seg_total(su)
  local n = seg_totals[su.unit_number]
  if not n then
    local ok, segs = pcall(function() return su.segments end)
    n = ok and segs and #segs or 0
    if n <= 0 then n = 1 end
    seg_totals[su.unit_number] = n
  end
  return n
end
-- The part of a hit a demolisher takes with n of its segments under the beam (all of it once
-- C.body_full of its body is under it).
function BM.body_share(su, n)
  return math.min(1, (n or 0) / (seg_total(su) * C.body_full))
end
-- The part of its body a beam of this radius covers when it is aimed as a hunt aims it (target_pos:
-- behind its head by about the radius), for the sums of what a hunt needs (1 when that cannot be said).
function BM.worm_cover(su, R)
  local ok, share = pcall(function()
    local segs = su.segments
    local total = #segs
    if total == 0 then return 1 end
    local hp = segs[1].entity.position
    local r = R * 0.9
    local aim
    for i = 1, total do
      local p = segs[i].entity.position
      if (p.x - hp.x) ^ 2 + (p.y - hp.y) ^ 2 >= r * r then aim = p; break end
    end
    aim = aim or segs[math.ceil(total / 2)].entity.position
    local n = 0
    for i = 1, total do
      if U.edge_distance(aim, segs[i].entity, C.beam_squash) <= R then n = n + 1 end
    end
    return math.min(1, n / (total * C.body_full))
  end)
  return ok and share or 1
end

-- Whether two beams' columns overlap (a column stands C.beam_column tiles high above its foot).
function BM.overlap(a, wa, b, wb)
  if not (a and b) then return false end
  return math.abs(a.x - b.x) < (wa + wb) / 2 and math.abs(a.y - b.y) < C.beam_column
end

-- Cannons a hunt puts on an enemy: as few as kill it in C.hunt_seconds with per_cannon photons a
-- second each (its resistance and the research taken in), all of them (most) when even those are
-- too few; 0 when nothing gets through. A demolisher always gets all of them: it heals fast (2400 to
-- 24000 a second), which the sum below leaves out, so fewer near its end would let it heal back.
function BM.cannons_for(t, per_cannon, bonus, most)
  if t.melt then return most end -- (one asteroid after the other, with all of them)
  local proto = t.su and t.su.prototype or t.e.prototype
  local health = t.su and (t.su.health or 0) or (t.e.health or 0)
  local per_second = 60 / C.beam_pulse
  local function dps(k)
    -- (a demolisher: the part of its body a beam that wide covers)
    local share = t.su and BM.worm_cover(t.su, width_of(k) / 2) or 1
    return U.through(proto, S.beam_parts(per_cannon * k * share / per_second, bonus), nil, not t.su) * per_second
  end
  if dps(most) <= 1e-9 then return 0 end
  if t.su then return most end
  for k = 1, most do
    if health / dps(k) <= C.hunt_seconds then return k end
  end
  return most
end

-- Who is hunted now: the toughest first, each with the cannons it needs, as far as the cannons go
-- (the rest wait); cannons left over go to the toughest, unless rest is set (the automatic strikes:
-- they rest, so as not to spend photons a wider beam does not need). Returns { { t, k } ... }.
function BM.assign(targets, avail, per_cannon, bonus, from, rest)
  local list = {}
  for _, t in ipairs(targets) do
    if alive(t) then
      local p = target_pos(t)
      if p then
        local k = BM.cannons_for(t, per_cannon, bonus, avail)
        if k > 0 then
          local d = from and ((p.x - from.x) ^ 2 + (p.y - from.y) ^ 2) or 0
          list[#list + 1] = { t = t, k = k, d = d }
        else
          t.immune = true
        end
      end
    end
  end
  table.sort(list, function(a, b)
    if a.k ~= b.k then return a.k > b.k end
    return a.d < b.d
  end)
  local out, left = {}, avail
  for _, q in ipairs(list) do
    if left <= 0 then break end
    if q.k <= left then
      out[#out + 1] = { t = q.t, k = q.k }
      left = left - q.k
    end
  end
  if out[1] and left > 0 and not rest then out[1].k = out[1].k + left end
  -- beams whose columns would overlap become one (the tougher enemy's, with the cannons of both)
  local again = true
  while again do
    again = false
    for i = 1, #out do
      for j = i + 1, #out do
        if BM.overlap(target_pos(out[i].t), width_of(out[i].k), target_pos(out[j].t), width_of(out[j].k)) then
          out[i].k = out[i].k + out[j].k
          table.remove(out, j)
          again = true
          break
        end
      end
      if again then break end
    end
  end
  return out
end

local function hunt_done(task) return task.melt and "chelios-melt-all-done" or "chelios-hunt-done" end

-- Hunts with the group's cannons: keeps the beams that go on as they were, aims the others again
-- (a beam as wide as before goes to its new enemy; another comes down at once in the place of one
-- that goes out, or at the enemy when that is far).
local function hunt_regroup(g, task, surface, aiming)
  local force = game.forces[g.force]
  local sources = BM.sources(force, g.planet)
  local cannons = count_cannons(sources)
  local rate = 0
  for _, src in ipairs(sources) do rate = rate + src.cap end
  task.next_assign = game.tick + C.hunt_every
  if cannons == 0 then return false end
  -- (a player's hunt: the cannons it was given, see allocate_all below; the automatic strikes' all,
  -- as they rest while a player fires there)
  local share = (not g.auto and g.alloc) or cannons
  local avail = math.max(1, math.floor(share + 1e-9))
  local from = { x = g.x, y = g.y }
  local plan = BM.assign(task.targets, avail, rate / cannons, force.get_ammo_damage_modifier(S.AMMO_CATEGORY_PHOTONS), from, g.auto)
  -- (enemies nothing gets through are left)
  for i = #task.targets, 1, -1 do
    local t = task.targets[i]
    if t.immune or not alive(t) then table.remove(task.targets, i) end
  end
  if not plan[1] then return false end
  -- (a demolisher is aimed at behind its head by the radius of the beam it is given)
  for _, q in ipairs(plan) do
    if q.t.su then
      local r = width_of(q.k) / 2
      if q.t.aim_r ~= r then q.t.aim_r, q.t.mid_until = r, nil end
    end
  end
  local old, keep = g.parts, {}
  local used = {}
  -- the same enemy with the same cannons: kept
  for i, q in ipairs(plan) do
    for j, p in ipairs(old) do
      if not used[j] and p.target == q.t and p.k == q.k then used[j] = true; keep[i] = p; break end
    end
  end
  -- as wide: goes to its new enemy, if that is near (C.hunt_jump; farther, it goes out and another
  -- comes down there)
  local function near(p, t)
    local at = target_pos(t)
    return at and (at.x - p.x) ^ 2 + (at.y - p.y) ^ 2 <= C.hunt_jump * C.hunt_jump
  end
  for i, q in ipairs(plan) do
    if not keep[i] then
      for j, p in ipairs(old) do
        if not used[j] and p.k == q.k and near(p, q.t) then used[j] = true; keep[i] = p; p.target = q.t; break end
      end
    end
  end
  -- the others come down where one went out (or at the enemy)
  local free = {}
  for j, p in ipairs(old) do if not used[j] then free[#free + 1] = p end end
  -- (one already down near its new enemy is made wider or narrower where it is: it grows or narrows
  -- to the new width, LK.rewidth)
  local parts, fresh, gone, rewide = {}, {}, {}, {}
  for i, q in ipairs(plan) do
    local p = keep[i]
    if not p then
      local was = table.remove(free, 1)
      if was and not aiming and was.lk and was.lk.gp and near(was, q.t) then
        rewide[#rewide + 1] = { p = was, old = was.width }
        p = was
        p.k, p.width, p.target = q.k, width_of(q.k), q.t
        p.radius = p.width / 2
      else
        local pos = was and near(was, q.t) and { x = was.x, y = was.y } or target_pos(q.t)
        p = new_part(g, pos.x, pos.y, q.k, true)
        p.target = q.t
        fresh[p] = true
        if was then gone[#gone + 1] = was end
      end
    end
    parts[#parts + 1] = p
  end
  for _, p in ipairs(free) do gone[#gone + 1] = p end
  -- one of them heard (a new one before it comes down, one going on from now)
  local heard = false
  for _, p in ipairs(parts) do if not p.quiet then heard = true end end
  if not heard then
    if fresh[parts[1]] then parts[1].quiet = nil else LK.voice(parts[1], surface) end
  end
  for _, p in ipairs(gone) do LK.close(p) end
  for _, r in ipairs(rewide) do LK.rewidth(r.p, r.old, surface) end
  for _, p in ipairs(parts) do
    if fresh[p] then
      if aiming then
        LK.aim(p, surface)
      else
        -- (its column opens on the next tick)
        p.fire_at = game.tick + 1 - LK.G_LINE
        LK.drop(p, surface)
      end
    end
  end
  g.parts = parts
  return true
end

------------------------------------------------------------------------------------------------
-- Holding the left button
------------------------------------------------------------------------------------------------
-- Room for a hold of k cannons (more than its own, more): the player's sweeps going on there rest for
-- it when the cannons no beam uses (and their hunts': they hunt with fewer) are too few, the last to
-- come down first.
local function make_room(player, planet, k)
  local cannons = count_cannons(BM.sources(player.force, planet))
  local spare = cannons - used_at(player.force.index, planet)
  local mine = {}
  for _, tg in ipairs(task_groups(player.index, planet)) do
    if tg.mode == "hunt" then spare = spare + taken_by(tg) else mine[#mine + 1] = tg end
  end
  table.sort(mine, function(a, b)
    local x, y = a.task.claimed or 0, b.task.claimed or 0
    if x ~= y then return x > y end
    return a.task.id > b.task.id
  end)
  for _, tg in ipairs(mine) do
    if spare >= k then break end
    spare = spare + taken_by(tg)
    tg.task.lifted, tg.task.yield = "hold", true
    stop(tg)
  end
end

-- The left button goes down with C.H.E.L.I.O.S. chosen (the designator checked the research).
function BM.press(player, surface, pos)
  BM.release(player)
  local planet = U.surface_planet(surface)
  if not planet then say(player, "not-planet"); return end
  local photons = BM.available(player.force, planet)
  if not photons then say(player, "chelios-no-cannons"); return end
  if photons < 1 then say(player, "chelios-beam-no-photons"); return end
  -- one beam, its width set now and kept until it is let go: the cannons the player merges, of those
  -- no one else uses (none: the others' beams use them all)
  local k = BM.hold_cannons(player, planet) or 0
  if k < 1 then say(player, "chelios-cannons-busy"); return end
  make_room(player, planet, k)
  local g = new_group(player.index, player.force.index, surface, planet, "hold", pos.x, pos.y)
  g.ends = g.fire_at + C.beam_max_ticks
  g.width = width_of(k)
  g.radius = g.width / 2
  local p = new_part(g, pos.x, pos.y, k)
  p.km = k
  g.parts[1] = p
  aim_parts(g, surface)
  storage.beams[player.index] = g
  -- (their hunts take what it leaves: looked at on the next tick)
  dirty(player.index)
end

-- The cursor moved while the button is held: where the beams go. Far from where the drag began, the
-- drag begins again at the cursor (the game pays every tick for the drag's whole rectangle; the
-- left button draws no rectangle, so nothing shows). The old drag's end is then left out.
-- sm: the drag's selection mode (the left button, or shift + left), to begin it again in.
function BM.move(player, pos, sm)
  local g = storage.beams and storage.beams[player.index]
  if not (g and pos and g.mode == "hold") then return end
  g.tx, g.ty = pos.x, pos.y
  if math.max(math.abs(pos.x - g.ax), math.abs(pos.y - g.ay)) > C.beam_reanchor then
    g.old = { x = g.ax, y = g.ay, tick = game.tick }
    g.ax, g.ay = pos.x, pos.y
    player.start_selection({ x = pos.x, y = pos.y }, sm or defines.selection_mode.select)
    return true -- (begun again: scripts/targeting.lua keeps the spot)
  end
end

-- Whether a drag that ended (area) is one the beam already began again from (not the button let go).
function BM.old_drag_end(player, area)
  local g = storage.beams and storage.beams[player.index]
  local o = g and g.mode == "hold" and g.old
  local lt, rb = area and (area.left_top or area[1]), area and (area.right_bottom or area[2])
  if not (o and lt and rb) then return false end
  local near = function(v, w) return math.abs(v - w) < 0.6 end
  local x1, y1, x2, y2 = lt.x or lt[1], lt.y or lt[2], rb.x or rb[1], rb.y or rb[2]
  -- (only soon after it began again: later, a drag let go back at the old place is this one)
  if game.tick - o.tick > 60 then return false end
  return (near(x1, o.x) or near(x2, o.x)) and (near(y1, o.y) or near(y2, o.y))
end

-- The button let go, the designator put away or another weapon chosen (a sweep or a hunt goes on).
function BM.release(player)
  local g = storage.beams and storage.beams[player.index]
  if g and g.mode == "hold" then
    stop(g)
    dirty(player.index)
  end
end

-- Whether the player holds the beam down.
function BM.firing(player)
  local g = storage.beams and storage.beams[player.index]
  return g ~= nil and g.mode == "hold"
end

-- The player chose how many cannons they merge while holding the beam down: it takes as many as a
-- press would now (BM.hold_cannons: its own counted free; more, the player's sweeps rest for them),
-- wider or narrower at once (its look growing or narrowing to it).
function BM.rewiden(player)
  local g = storage.beams and storage.beams[player.index]
  local p = g and g.mode == "hold" and g.parts[1]
  if not p then return end
  local k = BM.hold_cannons(player, g.planet)
  if not k or k < 1 or k == p.k then return end
  if k > p.k then make_room(player, g.planet, k - p.k) end
  local old = p.width
  p.k, p.km = k, k
  p.width = width_of(k)
  p.radius = p.width / 2
  g.width, g.radius = p.width, p.radius
  local surface = game.surfaces[g.surface]
  if surface then LK.rewidth(p, old, surface) end
  dirty(player.index)
end

local function holding(player)
  local stack = player.cursor_stack
  return stack and stack.valid_for_read and stack.name == S.DESIGNATOR
end

------------------------------------------------------------------------------------------------
-- Sweeps and hunts given
------------------------------------------------------------------------------------------------
-- A right drag (mode "full": sweep) or shift + right drag ("enemy": hunt) with C.H.E.L.I.O.S.
-- start: the corner the drag began at. Returns the task, or nil and why not (a message key and its
-- parameters).
-- given (optional): a hunt of these enemies ({ e, su, unit, kind } each) instead of those in the
-- area now -- the integrated strike's (scripts/gazer_auto.lua), whatever the area's size.
function BM.order(player, surface, planet, area, mode, start, given)
  local w, h = area.right_bottom.x - area.left_top.x, area.right_bottom.y - area.left_top.y
  if not given then
    if w < 1 and h < 1 then return nil, "chelios-area-drag" end
    if w > C.task_max_side or h > C.task_max_side then return nil, "chelios-area-too-large", C.task_max_side end
  end
  local photons = BM.available(player.force, planet)
  if not photons then return nil, "chelios-no-cannons" end
  if photons < 1 then return nil, "chelios-beam-no-photons" end
  local task = {
    id = storage.next_beam_task, kind = mode == "enemy" and "hunt" or "sweep",
    player = player.index, force = player.force.index, surface = surface.index, planet = planet,
    area = { left_top = { x = area.left_top.x, y = area.left_top.y }, right_bottom = { x = area.right_bottom.x, y = area.right_bottom.y } },
    start = start or { x = area.left_top.x, y = area.left_top.y }, fired = 0, created = game.tick,
  }
  local note
  if given then
    if not given[1] then return nil, "no-targets" end
    task.targets, task.total = given, #given
  elseif task.kind == "hunt" then
    -- L.U.M.E.N. first lights the hidden part of the area (the force's lighting checkbox)
    local seen = G.light_strike(player.force, surface, planet, area, player)
    local list, left_out = BM.hunt_targets(surface, player.force, area, seen)
    if not list[1] then
      if left_out > 0 then return nil, "chelios-hunt-needs-predict" end
      -- no enemy there, evaporation on: the resources in it evaporated instead (a sweep over them)
      -- (asteroids left in the ground first, and only those: melted into ore; user, 2026-12-30)
      local on = BM.evaporates(player)
      local rocks = on and ML.researched(player.force) and ML.targets(player.force, surface, task.area) or {}
      if rocks[1] then
        task.melt, task.targets, task.total = true, rocks, #rocks
        note = { "chelios-hunt-melt", #rocks }
      else
        local n, box, kept, edge = 0, nil, nil, nil
        if on then n, box, kept, edge = EV.survey(player.force, surface, task.area) end
        if n == 0 then return nil, "no-targets" end
        task.kind = "sweep"
        task.evap = { box = box, left = n, kept = kept, edge = edge }
        note = { "chelios-hunt-evap", n }
      end
    else
      task.targets, task.total = list, #list
      if left_out > 0 then note = { "chelios-hunt-left-out", left_out } end
    end
  end
  -- (an area strike never evaporates, 2.2.3: only a selective strike with no enemy, or a held beam)
  local list = tasks_of(player.index)
  if not BM.queue_allowed(player.force, player) then
    -- without the queue: the new one takes the place of what goes on
    for i = #list, 1, -1 do end_task(list[i]) end
    list = tasks_of(player.index)
  elseif #list >= S.MAX_QUEUE then
    return nil, "queue-full", S.MAX_QUEUE
  end
  storage.next_beam_task = storage.next_beam_task + 1
  list[#list + 1] = task
  BM.draw_marks(task, false)
  if note then say(player, note[1], note[2]) end
  -- (whether it waits is told on the next tick, when the cannons are given: see allocate_all)
  dirty(player.index)
  return task
end

-- Brings a task's beams down (first, or again after it rested) with left cannons: those no beam
-- uses. Returns its group (nil when it ended).
local function begin(task, surface, left)
  local force = game.forces[task.force]
  local sources = BM.sources(force, task.planet)
  local cannons = count_cannons(sources)
  if cannons == 0 then end_task(task, "chelios-no-cannons"); return nil end
  local photons = BM.available(force, task.planet)
  if (photons or 0) < 1 then end_task(task, "chelios-beam-no-photons"); return nil end
  local x, y
  if task.kind == "sweep" then
    if not task.path then
      task.n, task.k = BM.split(left, math.min(BM.merge_of(task.player, task.planet), cannons))
      -- (one going across when it is wider than tall; otherwise only the beams the area's width
      -- takes, over resources their box's)
      task.n = BM.sweep_beams(task.evap and task.evap.box or task.area, task.n, width_of(task.k))
      local across
      task.path, across = BM.sweep_path(task.evap and task.evap.box or task.area, task.start, task.n, width_of(task.k),
        task.evap and 0 or nil)
      task.across = across
      task.cx, task.cy = task.path[1][1], task.path[1][2]
      task.wp = 2
      if #task.path == 1 and not task.evap then task.dwell = math.ceil(width_of(task.k) / C.beam_speed * 60) end
    end
    x, y = task.cx, task.cy
  else
    local first = task.targets[1] and target_pos(task.targets[1])
    x, y = first and first.x or task.start.x, first and first.y or task.start.y
  end
  local g = new_group(task.player, task.force, surface, task.planet, task.kind, x, y)
  g.task, g.key, g.alloc = task, task_key(task), left
  task.lifted, task.yield, task.begun, task.noted = nil, nil, true, true
  task.claimed = task.claimed or game.tick
  if task.kind == "sweep" then
    g.width = width_of(task.k)
    g.radius = g.width / 2
    local n, w, a = task.n, g.width, task.across
    for j = 1, n do
      local o = (j - (n + 1) / 2) * w
      local p = new_part(g, x + a[1] * o, y + a[2] * o, task.k, j > 1)
      -- (as wide and as strong as it began, whatever the player merges later)
      p.dx, p.dy, p.km = a[1] * o, a[2] * o, task.k
      g.parts[#g.parts + 1] = p
    end
    aim_parts(g, surface)
  else
    if not hunt_regroup(g, task, surface, true) then end_task(task, hunt_done(task)); return nil end
  end
  storage.beams[g.key] = g
  BM.draw_marks(task, true)
  return g
end

-- Why a player's task waits now (nil: it may go on).
local function waits(task)
  local st = storage.players and storage.players[task.player]
  if st and st.queue_paused then return "paused" end
  return nil
end

-- A task waits (rests, when it was going on: its beams lifted): why, for the status window.
local function rest(task, why)
  local g = storage.beams[task_key(task)]
  task.lifted = why
  if g then stop(g) end
end

-- Who of the players' tasks goes on with which cannons, at every planet with tasks. The holds keep
-- theirs; then, of what they leave, whole cannons first come first served: the sweeps going on (or
-- resting) by when they first came down, as many as they began with (fewer: they rest); the hunts
-- going on, all that is left (fewer than they hunt with: they hunt with fewer); then the new ones in
-- the order they were given (a sweep when what is left makes one beam of what its player merges, a
-- hunt only first in its player's list). A task that cannot go on keeps its player's later ones
-- waiting too. A sweep resting for its own player's hold rests until the hold is let go.
local function allocate_all()
  local at = {}
  for index, list in pairs(storage.beam_tasks) do
    local paused = list[1] and waits(list[1])
    for pos, t in ipairs(list) do
      if paused then
        rest(t, paused)
      else
        local key = t.force .. "|" .. t.planet
        local b = at[key]
        if not b then
          b = { force = t.force, planet = t.planet, sweeps = {}, hunts = {}, new = {} }
          at[key] = b
        end
        local e = { task = t, pos = pos, player = index }
        if not t.begun then b.new[#b.new + 1] = e
        elseif t.kind == "hunt" then b.hunts[#b.hunts + 1] = e
        else b.sweeps[#b.sweeps + 1] = e end
      end
    end
  end
  local function by_claim(a, b)
    local x, y = a.task.claimed or 0, b.task.claimed or 0
    if x ~= y then return x < y end
    return a.task.id < b.task.id
  end
  local function by_id(a, b) return a.task.id < b.task.id end
  for _, b in pairs(at) do
    local force = game.forces[b.force]
    local cannons = count_cannons(BM.sources(force, b.planet))
    local free = cannons
    local holding = {}
    for _, h in ipairs(holds_at(b.force, b.planet)) do
      free = free - h.parts[1].k
      holding[h.player] = true
    end
    free = math.max(0, free)
    local blocked, ahead = {}, 0
    local function wait(e)
      blocked[e.player] = true
      local t = e.task
      local why = holding[e.player] and "hold" or "waiting"
      rest(t, why)
      -- (a new one told once that it waits, with the orders ahead of it there)
      if not t.noted then
        t.noted = true
        if ahead > 0 then say(player_of(e.player), "chelios-task-queued", ahead) end
      end
      ahead = ahead + 1
    end
    local function go(e, g, take)
      if g then
        g.alloc = take
        free = free - take
      end
      ahead = ahead + 1
    end
    table.sort(b.sweeps, by_claim)
    for _, e in ipairs(b.sweeps) do
      local t = e.task
      local g = storage.beams[task_key(t)]
      if t.yield and holding[e.player] then
        blocked[e.player] = true
        ahead = ahead + 1
      elseif blocked[e.player] then
        wait(e)
      else
        local need = g and demand(g) or (t.n or 1) * (t.k or 1)
        if free >= need - 1e-9 or cannons == 0 then
          if not g then g = begin(t, game.surfaces[t.surface], free) end
          go(e, g, g and demand(g) or 0)
        else
          wait(e)
        end
      end
    end
    table.sort(b.hunts, by_claim)
    for _, e in ipairs(b.hunts) do
      local t = e.task
      local g = storage.beams[task_key(t)]
      if blocked[e.player] or (free < 1 and cannons > 0) then
        wait(e)
      else
        local surface = game.surfaces[t.surface]
        if not g then
          g = begin(t, surface, free)
          go(e, g, free)
        else
          local was = g.alloc
          g.alloc = free
          -- (fewer cannons than its beams are made of: who hunts whom again)
          if free < demand(g) - 1e-9 and was ~= free then
            if not hunt_regroup(g, t, surface, not g.firing) then end_task(t, hunt_done(t)); g = nil end
          end
          go(e, g, free)
        end
      end
    end
    table.sort(b.new, by_id)
    for _, e in ipairs(b.new) do
      local t = e.task
      if blocked[e.player] then
        wait(e)
      else
        local merge = math.min(BM.merge_of(e.player, b.planet), cannons)
        local ok
        if t.kind == "hunt" then ok = e.pos == 1 and free >= 1
        else ok = free >= merge - 1e-9 and free >= 1 end
        if ok or cannons == 0 then
          local g = begin(t, game.surfaces[t.surface], free)
          go(e, g, g and (t.kind == "hunt" and free or demand(g)) or 0)
        else
          wait(e)
        end
      end
    end
  end
end

-- Every tick: tasks of players or surfaces gone end; who takes which cannons is looked at again
-- every C.beam_pulse ticks, and at once when something changed (an order given or ended, a hold
-- pressed or let go, the queue paused or let go on).
local function tasks_tick(tick)
  local look = tick % C.beam_pulse == 0 or next(storage.beam_dirty) ~= nil
  for index, list in pairs(storage.beam_tasks) do
    if not list[1] then
      storage.beam_tasks[index] = nil
    elseif not game.get_player(index) then
      for i = #list, 1, -1 do end_task(list[i]) end
    else
      for i = #list, 1, -1 do
        -- (its surface gone, or its force: merged into another)
        if list[i] and not (game.surfaces[list[i].surface] and game.forces[list[i].force]) then end_task(list[i]) end
      end
      local first = list[1]
      if first and not look then
        local paused = waits(first)
        local g = storage.beams[task_key(first)]
        if (paused and (g or first.lifted ~= "paused")) or (not paused and first.lifted == "paused") then look = true end
      end
    end
  end
  if look then
    storage.beam_dirty = {}
    if next(storage.beam_tasks) then allocate_all() end
  end
end

------------------------------------------------------------------------------------------------
-- The automatic strikes' hunt (scripts/beam_auto.lua): a hunt no player ordered, one for a force and
-- a planet. Its group is kept in storage.beams under a key of its own ("force:planet", not a
-- player's index) with auto set; its task is in no player's list (it does not wait, is not shown in
-- the queue, and has no longest time). It rests while a player of the force fires at that planet.
------------------------------------------------------------------------------------------------
-- Players of a force whose beams are at a planet now (coming down too).
function BM.firing_at(force_index, planet) return count_firing(force_index, planet, false) end

-- Photons the condensers of the platforms with cannons over a planet hold at the most.
function BM.capacity(force, planet)
  local on = {}
  for _, src in ipairs(BM.sources(force, planet)) do on[src.surface.index] = true end
  local n = 0
  for _, rec in pairs(storage.condensers or {}) do
    local e = rec.entity
    if e.valid and on[e.surface.index] then n = n + S.condenser_storage(e.quality and e.quality.level or 0) end
  end
  return n
end

function BM.auto_group(key)
  local g = storage.beams[key]
  return g and g.auto and g or nil
end

-- Begins it on the targets ({ e, unit, kind } each); returns its task, nil when nothing can be hunted.
function BM.auto_start(key, force, surface, planet, targets)
  local first
  for _, t in ipairs(targets) do
    first = target_pos(t)
    if first then break end
  end
  if not first then return nil end
  local task = { id = 0, kind = "hunt", auto = true, player = key, force = force.index, surface = surface.index,
    planet = planet, targets = targets, total = #targets, fired = 0, created = game.tick }
  local g = new_group(key, force.index, surface, planet, "hunt", first.x, first.y)
  g.task, g.auto = task, true
  if not hunt_regroup(g, task, surface, true) then return nil end
  storage.beams[key] = g
  BM.draw_marks(task, true)
  return task
end

-- Its targets changed: who hunts whom again. False when it ended (nothing left to hunt).
function BM.auto_regroup(key)
  local g = BM.auto_group(key)
  if not g then return false end
  local surface = game.surfaces[g.surface]
  if not surface then end_task(g.task); return false end
  if not hunt_regroup(g, g.task, surface, not g.firing) then end_task(g.task, "chelios-hunt-done"); return false end
  BM.draw_marks(g.task, true)
  return true
end

function BM.auto_stop(key)
  local g = BM.auto_group(key)
  if g then end_task(g.task) end
end

-- What the hunts' beams are on now, players' and the automatic strikes': the enemies ({ e, su }
-- each) of all their beams. (For the marks that keep the other weapons' automatic strikes off
-- them: scripts/beam_auto.lua.)
function BM.hunted()
  local out = {}
  for _, g in pairs(storage.beams) do
    if g.mode == "hunt" then
      for _, p in ipairs(g.parts) do
        if p.target then out[#out + 1] = p.target end
      end
    end
  end
  return out
end

-- All the cannons over a planet in one beam: the photons a second its hits are made of (its
-- strength), the photons a second it takes (as many times those as it is wide), and the cannons.
-- (Better cannons take fewer photons for the same beam: by the mean of what each platform's take.)
function BM.all_in_one(force, planet)
  local sources = BM.sources(force, planet)
  local cannons, rate, takes = count_cannons(sources), 0, 0
  local wider = thirst(math.max(1, cannons))
  for _, src in ipairs(sources) do
    rate = rate + src.cap
    local per, n = 0, 0
    for _, k in ipairs(src.cannons) do
      local e = k.entity
      per = per + 1 / S.cannon_efficiency(e.quality and e.quality.level or 0)
      n = n + 1
    end
    takes = takes + src.cap * wider * (n > 0 and per / n or 1)
  end
  return rate, takes, cannons
end

-- The photons really taken from the cannons by a group's hits in the last second (for the HUD: the
-- pipes may bring less than the beam asks for).
--   g.drawn = { { tick, photons }, ... } (the hits of the last DRAWN_TICKS)
local DRAWN_TICKS = 60
local function note_drawn(g, n)
  local list = g.drawn or {}
  g.drawn = list
  local now = game.tick
  list[#list + 1] = { now, n }
  while list[1] and list[1][1] <= now - DRAWN_TICKS do table.remove(list, 1) end
end

local function drawn_of(g)
  if not (g and g.drawn and g.drawn[1]) then return nil end
  local now = game.tick
  if now < g.fire_at then return nil end
  local sum = 0
  for _, d in ipairs(g.drawn) do
    if d[1] > now - DRAWN_TICKS then sum = sum + d[2] end
  end
  -- (in its first second, over the time it has fired)
  local span = math.max(C.beam_pulse, math.min(DRAWN_TICKS, now - g.fire_at))
  return sum * 60 / span
end

-- The player's groups: their hold's and their tasks' going on.
-- planet: only those over it (the HUD shows the planet the player looks at).
local function groups_of(player_index, planet)
  local list = task_groups(player_index)
  local hold = storage.beams[player_index]
  if hold then table.insert(list, 1, hold) end
  if planet then
    local out = {}
    for _, g in ipairs(list) do if g.planet == planet then out[#out + 1] = g end end
    list = out
  end
  return list
end

-- The cannons the player's enemy selection strikes over the planet fire with now (they choose them,
-- whatever the player merges: a demolisher gets all of them), nil when none of them is firing.
function BM.hunt_cannons(player_index, planet)
  if not storage.beams then return nil end
  local sum
  for _, g in ipairs(groups_of(player_index, planet)) do
    if g.mode == "hunt" and g.firing then
      for _, p in ipairs(g.parts) do sum = (sum or 0) + (p.k or 0) end
    end
  end
  return sum
end

-- Photons a second the player's beams (their hold's and their tasks') really take now, nil when
-- none of them is firing (planet: only those over it).
function BM.drawn_rate(player_index, planet)
  if not storage.beams then return nil end
  local sum
  for _, g in ipairs(groups_of(player_index, planet)) do
    local d = drawn_of(g)
    if d then sum = (sum or 0) + d end
  end
  return sum
end

-- The strength of the player's beams firing now ({ pct, why }: the weakest of their hold's and their
-- tasks' last hits), nil when none of them is firing (planet: only those over it).
function BM.power_of(player_index, planet)
  if not storage.beams then return nil end
  local out
  for _, g in ipairs(groups_of(player_index, planet)) do
    if g.power and game.tick >= g.fire_at and (not out or g.power.pct < out.pct) then out = g.power end
  end
  return out
end

-- Photons a second one beam of the player would take, as many cannons merged as they chose (as far
-- as their share goes), from the platforms over the planet (each takes less by its cannons'
-- quality); nil without cannons there.
function BM.predicted_draw(player, planet)
  local sources = BM.sources(player.force, planet)
  local cannons = count_cannons(sources)
  if cannons == 0 then return nil end
  local k = BM.hold_cannons(player, planet)
  local part = k * thirst(k) / cannons
  local sum = 0
  for _, src in ipairs(sources) do
    local per = 0
    for _, c in ipairs(src.cannons) do
      local e = c.entity
      per = per + 1 / S.cannon_efficiency(e.quality and e.quality.level or 0)
    end
    if #src.cannons > 0 then sum = sum + src.cap * part * per / #src.cannons end
  end
  return sum
end

------------------------------------------------------------------------------------------------
-- Heat: the longer a beam stays on the same enemy, the more of its resistance is pierced
-- (S.beam_pierce). Kept only for what the piercing matters to: an enemy that resists laser, and
-- every segmented unit (a demolisher).
--   storage.beam_heat[key] = { t (seconds of heat when it was last hit), at (that tick) }
--   key: an entity's unit number, "su" .. a segmented unit's
------------------------------------------------------------------------------------------------
local function resists_in_part(e)
  local res = e.prototype and e.prototype.resistances
  return (res and res.laser and res.laser.percent or 0) > 0
end
-- (by the prototype's name: the same for every one of its kind; worked out again after a load)
local resists = {}
local function heat_key(e, su)
  if su then return su.unit_number and ("su" .. su.unit_number) or nil end
  if not (e and e.unit_number) then return nil end
  local name = e.name
  if not name then return resists_in_part(e) and e.unit_number or nil end
  local r = resists[name]
  if r == nil then
    r = resists_in_part(e)
    resists[name] = r
  end
  return r and e.unit_number or nil
end

-- The seconds an enemy is heated for now (key as above): cooled by the time it was out of a beam.
function BM.heat_of(key, tick)
  local h = storage.beam_heat and storage.beam_heat[key]
  if not h then return 0 end
  local out = tick - h.at - C.beam_pulse
  if out <= 0 then return h.t end
  return math.max(0, h.t - out / 60 * C.heat_cool)
end

-- A hit on it now: returns its heat before the hit, and heats it by the time of one hit (a
-- demolisher: kept with it, for its glow below).
local function heat_up(key, tick, su)
  local t = BM.heat_of(key, tick)
  storage.beam_heat = storage.beam_heat or {}
  local h = storage.beam_heat[key]
  if not h then
    h = { t = 0, at = tick - C.beam_pulse }
    storage.beam_heat[key] = h
  end
  if su then h.su = su end
  -- (two beams on it in the same tick heat it once)
  if h.at ~= tick then
    h.t = math.min(C.heat_max, t + C.beam_pulse / 60)
    h.at = tick
  end
  return t
end

-- A heated demolisher glows: an orange glow on every other segment of it (following them), as
-- bright as the beam pierces it (S.beam_pierce), spilling onto the ground; once all of it is pierced
-- (heat_max), sparks and smoke rise from it too, and stop as soon as it cools. Drawn only while
-- someone watches it (as the beam's pictures: LK.watched), looked at every HEAT_FX_EVERY ticks.
--   storage.heat_fx[key] = { objs = { render objects } } (key as storage.beam_heat's)
local HEAT_FX_EVERY = 6
local HEAT_GLOW = 0.4         -- the glow's brightness at all pierced (the glows overlap each other)
local HEAT_GLOW_SIZE = 2.4    -- the glow's width, in the segment's widths
local seg_width = {}          -- by the segment's name (worked out again after a load)
local function width_of_segment(e)
  local name = e.name or ""
  local w = seg_width[name]
  if not w then
    local ok, b = pcall(function() return e.prototype.selection_box end)
    w = ok and b and (b.right_bottom.x - b.left_top.x) or 2
    if w <= 0 then w = 2 end
    seg_width[name] = w
  end
  return w
end

local function heat_fx_off(key)
  local fx = storage.heat_fx and storage.heat_fx[key]
  if not fx then return end
  for _, o in pairs(fx.objs) do if o.valid then o.destroy() end end
  storage.heat_fx[key] = nil
end

local function heat_fx_on(key, h, segs, pierce, full)
  storage.heat_fx = storage.heat_fx or {}
  local fx = storage.heat_fx[key]
  if not fx then
    fx = { objs = {} }
    storage.heat_fx[key] = fx
  end
  local a = HEAT_GLOW * pierce
  local tint = { 1 * a, 0.42 * a, 0.15 * a, a }
  for i = 1, #segs, 2 do
    local e = segs[i].entity
    if e and e.valid then
      local o = fx.objs[i]
      if o and o.valid then
        o.color = tint
      else
        local s = width_of_segment(e) * HEAT_GLOW_SIZE * 32 / 300 -- (the picture: 300 pixels)
        fx.objs[i] = rendering.draw_sprite({ sprite = "iosys-heat-glow", target = e, surface = e.surface,
          x_scale = s, y_scale = s, tint = tint, render_layer = "air-object" })
      end
    end
  end
  if not full then return end
  -- embers (big, long-lived sparks: prototypes/chelios.lua) and smoke from a few of its segments
  local surface = segs[1].entity.surface
  for _ = 1, 5 do
    local e = segs[math.random(#segs)].entity
    if e and e.valid then
      local p, r = e.position, width_of_segment(e) * 0.4
      surface.create_particle({ name = "iosys-heat-ember",
        position = { p.x + (math.random() * 2 - 1) * r, p.y + (math.random() * 2 - 1) * r },
        movement = { (math.random() - 0.5) * 0.03, (math.random() - 0.5) * 0.03 },
        height = 1 + math.random(), vertical_speed = 0.03 + math.random() * 0.03, frame_speed = 0.25 })
    end
  end
  local e = segs[math.random(#segs)].entity
  if e and e.valid then
    surface.create_trivial_smoke({ name = "smoke-fast", position = e.position })
  end
end

local function heat_fx(tick)
  local views = LK.views(tick)
  local heat = storage.beam_heat or {}
  for key, h in pairs(heat) do
    local su = h.su
    if su then
      local t = BM.heat_of(key, tick)
      local ok, segs = pcall(function() return su.valid and su.segments or nil end)
      local head = ok and segs and segs[1] and segs[1].entity
      if t > 0 and head and head.valid then
        local p = head.position
        if LK.watched(head.surface_index, p.x, p.y, views) then
          heat_fx_on(key, h, segs, S.beam_pierce(t), t >= C.heat_max)
        else
          heat_fx_off(key)
        end
      else
        heat_fx_off(key)
      end
    end
  end
  -- (forgotten, or no longer a demolisher's)
  for key in pairs(storage.heat_fx or {}) do
    if not (heat[key] and heat[key].su) then heat_fx_off(key) end
  end
end
BM.heat_fx = heat_fx

-- What has cooled is forgotten (from BM.cleanup).
local function forget_cold(tick)
  for key in pairs(storage.beam_heat) do
    if BM.heat_of(key, tick) <= 0 then storage.beam_heat[key] = nil end
  end
end

------------------------------------------------------------------------------------------------
-- Hits
------------------------------------------------------------------------------------------------
-- Kills and damage: the damage to each cannon by the photons it gave, the kills to the one that gave
-- the most (and to its platform in the kill records).
local function record(g, shares, total, kills, dealt)
  local best
  for _, s in ipairs(shares) do
    local e = s.k.entity
    if e.valid and dealt > 0 and not s.k.virtual then e.damage_dealt = e.damage_dealt + dealt * s.n / total end
    if not best or s.n > best.n then best = s end
  end
  if kills <= 0 or not best then return end
  local si = best.si
  if not (game.surfaces[si] and game.surfaces[si].platform) then si = nil end
  KL.add(g.force, "chelios", g.planet, si, kills)
  if best.k.entity.valid and not best.k.virtual then best.k.entity.kills = best.k.entity.kills + kills end
end

-- What each platform gave in this pulse's time, whichever groups took it ({ [surface index] =
-- photons }): a group pulses once every C.beam_pulse ticks, so once in each window of them; a
-- platform gives no more than its strength in a window. (In storage: the same for every player.)
local function pulse_budget()
  local w = math.floor(game.tick / C.beam_pulse)
  local b = storage.beam_budget
  if not (b and b.w == w) then
    b = { w = w, used = {} }
    storage.beam_budget = b
  end
  return b.used
end

-- The platforms a group takes photons from, in turn: the one in its player's HUD camera (while it
-- shows C.H.E.L.I.O.S.) first, the others as they are.
local function camera_first(g, sources)
  local st = type(g.player) == "number" and storage.players and storage.players[g.player]
  local cam = st and type(st.cam_key) == "string" and st.cam_key:sub(1, 8) == "chelios|" and st.cam_surface
  if not cam then return sources end
  local out = {}
  for _, src in ipairs(sources) do if src.surface.index == cam then out[#out + 1] = src end end
  for _, src in ipairs(sources) do if src.surface.index ~= cam then out[#out + 1] = src end end
  return out
end

-- One hit: the photons of C.beam_pulse ticks from the cannons, then the damage of each beam.
function BM.pulse(g, surface)
  if g.mode == "hold" then
    local player = game.get_player(g.player)
    if not (player and player.connected and holding(player) and player.surface.index == g.surface) then
      stop(g)
      return
    end
  end
  local force = game.forces[g.force]
  -- the beams of this group take the strength of the whole cannons it was given
  local sources = BM.sources(force, g.planet)
  local cannons = count_cannons(sources)
  -- (fewer only when cannons were lost since)
  local share = group_share(g, cannons)
  local want, strength = 0, {}
  -- (what they would take without sharing: for the strength shown in the HUD)
  local full = 0
  for i, p in ipairs(g.parts) do
    strength[i] = p.km and math.min(p.km, share / #g.parts) or p.k
    want = want + strength[i]
    full = full + (p.km and math.min(p.km, cannons / #g.parts) or p.k) * thirst(p.k)
  end
  if want > share and want > 0 then
    for i in ipairs(strength) do strength[i] = strength[i] * share / want end
    want = share
  end
  -- (a beam takes as many times the photons as it is wide)
  local cost = 0
  for i, p in ipairs(g.parts) do cost = cost + strength[i] * thirst(p.k) end
  local part = cannons > 0 and cost / cannons or 0
  local dt = C.beam_pulse / 60
  local total, had_photons, drawn = 0, false, 0
  local shares = {}
  -- what the beams ask for: each platform's share of its strength (as if every cannon could fire)
  local needed = 0
  for _, src in ipairs(sources) do needed = needed + src.cap * part * dt end
  -- taken from the cannons that can fire, the platform in its player's HUD camera first, then the
  -- others; each platform gives in a pulse's time no more than its strength, whichever groups take it
  -- (the budget counts strength: a wide beam takes more photons for the same, cost / want times)
  local left = needed
  local budget = pulse_budget()
  local wide = want > 0 and cost / want or 1
  g.from, g.from_tick = {}, game.tick
  for _, src in ipairs(camera_first(g, sources)) do
    local si = src.surface.index
    local room = math.max(0, src.cap * dt - (budget[si] or 0)) * wide
    local need = math.min(left, room)
    -- what each cannon can give: the strength of its photons (more of each by its quality), if it
    -- has power stored
    local can, eff, sum = {}, {}, 0
    for i, k in ipairs(src.cannons) do
      local e = k.entity
      -- (a test condenser's stand-ins: never empty, no power needed)
      local f = k.virtual and 1e9 or e.get_fluid_count(S.PHOTONS)
      if f > 0 then had_photons = true end
      eff[i] = S.cannon_efficiency(e.quality and e.quality.level or 0)
      local powered = k.virtual or (k.power and k.power.valid and k.power.energy > 0)
      can[i] = powered and math.max(0, f) * eff[i] or 0
      sum = sum + can[i]
    end
    if sum > 1e-9 and need > 0 then
      local take = math.min(need, sum)
      local gave = 0
      -- Only as many cannons as the beams' strength takes fire (their light shows it): the fullest
      -- first, each up to one cannon's strength in a pulse (as wide as the beams; its quality only
      -- spends fewer photons for it, so a merged cannon is one lit at any quality), then the next. What
      -- they could not give (photons short in some) is taken from any with photons left.
      local order = {}
      for i = 1, #src.cannons do if can[i] > 0 then order[#order + 1] = i end end
      table.sort(order, function(a, b) if can[a] ~= can[b] then return can[a] > can[b] end return a < b end)
      local per = C.cannon_rate * dt * wide
      local function give(i, w)
        local k = src.cannons[i]
        local raw = k.virtual and w / eff[i] or take_photons(k.entity, w / eff[i])
        local got = raw * eff[i]
        drawn = drawn + raw
        if got > 0 then
          -- (firing until a little after the next hit: no blinking between hits)
          if not k.virtual then CH.cannon_fired(k, C.beam_pulse + 8) end
          total = total + got
          gave = gave + got
          can[i] = math.max(0, can[i] - got)
          shares[#shares + 1] = { k = k, n = got, si = si }
        end
      end
      for _, i in ipairs(order) do
        local w = math.min(take - gave, per, can[i])
        if take - gave <= 1e-6 then break end
        if w > 1e-9 then give(i, w) end
      end
      for _, i in ipairs(order) do
        local w = math.min(take - gave, can[i])
        if take - gave <= 1e-6 then break end
        if w > 1e-9 then give(i, w) end
      end
      if gave > 0 then
        left = left - gave
        budget[si] = (budget[si] or 0) + gave / wide
        g.from[si] = true
      end
    end
    if left <= 1e-9 then break end
  end
  note_drawn(g, drawn)
  -- its strength (of what it would be with all it asks, at full photons, as strong as the condensers
  -- let it: their limit is how strong it is, not a lack), and why it is less: the photons running
  -- short (or, with no reason shown, cannons lost since it came down)
  local f_share = full > 0 and cost / full or 1
  local f_photons = needed > 0 and total / needed or 1
  local why = {}
  if f_photons < 0.995 then why[#why + 1] = "photons" end
  g.power = { pct = math.min(100, math.floor(f_share * f_photons * 100 + 0.5)), why = why }
  if total <= 1e-6 then
    -- (one empty hit is let pass: the pipes may be refilling the cannons)
    g.empty = g.empty + 1
    if g.empty >= 2 then
      local why = had_photons and "chelios-beam-no-power" or "chelios-beam-no-photons"
      if g.task then
        -- the tasks waiting at that planet could not fire either
        local t = g.task
        for _, o in ipairs(storage.beam_tasks[g.player] or {}) do
          if o ~= t and o.planet == t.planet then o.dead = true end
        end
        end_task(t, why)
        local list = storage.beam_tasks[g.player] or {}
        for i = #list, 1, -1 do if list[i].dead then end_task(list[i]) end end
      else
        stop(g, why)
      end
    end
    return
  end
  g.empty = 0
  local bonus = force.get_ammo_damage_modifier(S.AMMO_CATEGORY_PHOTONS)
  local kills, dealt = 0, 0
  local now = game.tick
  -- fired by hand (not a hunt): the resources under it evaporate, if its player has that on (a
  -- sweep's as it was ordered, and only those in its area)
  local stood = false
  local warmed, melted -- (an asteroid left in the ground: scripts/melt.lua)
  local evap, evap_area
  if g.task then
    evap, evap_area = g.task.evap ~= nil, g.task.area
  elseif g.mode == "hold" then
    local st = storage.players and storage.players[g.player]
    evap = (st and st.evaporate) or false
  end
  for i, p in ipairs(g.parts) do
    local n = total * strength[i] / cost
    local parts = S.beam_parts(n, bonus)
    local R = p.radius
    -- (whose damage this is, for Even Lava Melts: see AC.on_worm_damaged)
    AC.beam_dealing = { force = force.index, player = (not g.auto and type(g.player) == "number") and g.player or nil }
    local _, kp, dp, died = U.area_damage(surface, { x = p.x, y = p.y }, R, force, "laser", function(d, e, su, segs)
      if d > R then return nil end
      -- (a demolisher: the part of its body under the beam)
      local m = su and n * BM.body_share(su, segs) or n
      -- (what it has heated lets more through: see Heat above)
      local key = heat_key(e, su)
      if not key then return su and S.beam_parts(m, bonus) or parts end
      return S.beam_parts(m, bonus, S.beam_pierce(heat_up(key, now, su)))
    end, false, true, spare_left, nil, C.beam_squash) -- (rocks and trees too, a hunt's as well; one's own by the
    -- friendly fire setting; an oval: S.CHELIOS.beam_squash; not an asteroid left in the ground)
    AC.beam_dealing = nil
    kills, dealt = kills + kp, dealt + dp
    if BM.on_hit then BM.on_hit(g, died) end
    local melts = g.task and g.task.melt
    if g.mode ~= "hunt" or melts then
      -- (by the photons it takes: its strength times its width)
      local at, power = { x = p.x, y = p.y }, n * thirst(p.k) * (1 + bonus)
      -- (an asteroid under it first: the ore round it is left alone meanwhile; an area strike melts none)
      local state, ore = ML.hit(force, surface, at, R, power, melts or (g.mode == "hold" and evap))
      if state == "stood" then warmed = true elseif state == "done" then melted = ore end
      if g.mode ~= "hunt" and state ~= "melting" and state ~= "done" then
        local _, on = EV.hit(force, surface, at, R, power, evap, evap_area, p)
        stood = stood or on
      end
    end
  end
  if stood then EV.count(force, surface, C.beam_pulse) end
  if warmed then ML.count(force, surface, C.beam_pulse) end
  record(g, shares, total, kills, dealt)
  -- (held on the asteroid until it was ore: it goes out, or it would evaporate that at once)
  if melted and g.mode == "hold" then stop(g, "chelios-melt-done", { "entity-name." .. melted }) end
end

-- The ground around the beams in sight (the button is held down, so the player cannot light it):
-- with L.U.M.E.N., the chunks around each beam not in sight yet (3 x 3, nearest first, as far as the
-- gaze power goes, quietly); then, if a beam's own chunk is still out of sight, its own ground is
-- charted (sounds are not heard in the fog of war).
function BM.light_around(g, surface)
  local force = game.forces[g.force]
  if not force then return end
  -- (the automatic strikes' beams too: in sight already where they look, so gaze power is spent
  -- only where what they follow has left that; the force's lighting checkbox, G.light_on)
  local gaze = G.light_on(force) and G.system(force, g.planet)
  for _, p in ipairs(g.parts) do
    local cx, cy = math.floor(p.x / 32), math.floor(p.y / 32)
    if gaze then
      local own = {}
      if g.lit and storage.gazer_lit[g.lit.id] then
        for _, c in ipairs(g.lit.chunks) do
          if not c.done then own[G.chunk_key(c.x, c.y)] = true end
        end
      end
      local list = {}
      for dy = -1, 1 do
        for dx = -1, 1 do
          local c = { x = cx + dx, y = cy + dy }
          if not own[G.chunk_key(c.x, c.y)] and not force.is_chunk_visible(surface, c) then
            local ex, ey = c.x * 32 + 16 - p.x, c.y * 32 + 16 - p.y
            c.d = ex * ex + ey * ey
            list[#list + 1] = c
          end
        end
      end
      if list[1] then
        table.sort(list, function(a, b) return a.d < b.d end)
        g.lit = G.light_more(force, surface, g.planet, g.lit, list, { x = p.x, y = p.y })
      end
    end
    if not force.is_chunk_visible(surface, { x = cx, y = cy }) then
      local R = p.radius
      force.chart(surface, { { p.x - R, p.y - R }, { p.x + R, p.y + R } })
    end
  end
end

------------------------------------------------------------------------------------------------
-- Moving
------------------------------------------------------------------------------------------------
-- Moves a beam (or a group's middle, o) towards x, y by C.beam_speed at the most; returns how far.
local function towards(o, x, y, s)
  local dx, dy = x - o.x, y - o.y
  local d = math.sqrt(dx * dx + dy * dy)
  if d <= 1e-6 then return 0, 0 end
  local m = math.min(d, s)
  o.x, o.y = o.x + dx / d * m, o.y + dy / d * m
  return m, d - m
end

-- The comb along its way; true when it is at the end.
local function sweep_move(g, task)
  local s = (task.evap and C.evap_speed or C.beam_speed) / 60
  while s > 1e-9 and task.wp <= #task.path do
    local q = task.path[task.wp]
    local m, rest = towards(g, q[1], q[2], s)
    s = s - m
    if rest <= 1e-6 then task.wp = task.wp + 1 end
  end
  task.cx, task.cy = g.x, g.y
  return task.wp > #task.path
end

-- A sweep over resources at the end of its way: what is left of them in its area looked at again,
-- and its way over those from where it is. False when none are left.
local function evap_again(g, task, surface)
  local n, box, kept, edge = EV.survey(game.forces[task.force], surface, task.area)
  if n == 0 then return false end
  local ev = task.evap
  ev.box, ev.left, ev.kept, ev.edge = box, n, kept, edge
  -- (every other pass half a width aside: see BM.sweep_path)
  ev.pass = (ev.pass or 0) + 1
  local w = width_of(task.k)
  -- (narrower now, or wider than tall: the beams it does not take any more go out from the side, the
  -- others close up)
  local n = BM.sweep_beams(box, task.n, w)
  local across
  task.path, across = BM.sweep_path(box, { x = g.x, y = g.y }, n, w, (ev.pass % 2) * w / 2)
  if n < task.n then
    for j = #g.parts, n + 1, -1 do
      LK.close(g.parts[j])
      g.parts[j] = nil
    end
    task.n, task.across = n, across
    for j, p in ipairs(g.parts) do
      local o = (j - (n + 1) / 2) * w
      p.dx, p.dy = across[1] * o, across[2] * o
    end
  end
  task.wp, task.marks_wp = 1, nil
  return true
end

-- What is left of them, between those looks: counted only (the ones the drills keep taken off).
local function evap_left(task, surface)
  local ev = task.evap
  local c = surface.count_entities_filtered({ type = "resource", area = ev.box })
  if c > 0 and c <= ev.kept + (ev.edge or 0) then
    -- (as few as the drills keep and as only reach in: looked at one by one)
    local n, box, kept, edge = EV.survey(game.forces[task.force], surface, task.area)
    ev.left, ev.kept, ev.edge = n, kept, edge
    if box then ev.box = box end
  else
    ev.left = math.max(0, c - ev.kept)
  end
  return ev.left
end

local function move_parts(g)
  local s = C.beam_speed / 60
  if g.mode == "hunt" then
    for _, p in ipairs(g.parts) do
      local pos = p.target and target_pos(p.target)
      if pos then
        local ox, oy = p.x, p.y
        towards(p, pos.x, pos.y, s)
        local m = math.sqrt((p.x - ox) ^ 2 + (p.y - oy) ^ 2)
        if m > 0 then LK.move(p, m) end
      end
    end
    return
  end
  for _, p in ipairs(g.parts) do
    local ox, oy = p.x, p.y
    p.x, p.y = g.x + p.dx, g.y + p.dy
    local m = math.sqrt((p.x - ox) ^ 2 + (p.y - oy) ^ 2)
    if m > 0 then LK.move(p, m) end
  end
end

-- A player's enemy selection strike on a demolisher that heals faster than it is hit: once all of
-- it is pierced (heat_max), its health has not gone down for C.stall_seconds. Its player is told
-- once a strike (it goes on: the player may bring more cannons). Looked at once a second.
local function check_stall(g, task, tick)
  if task.auto or task.stall_told then return end
  for _, p in ipairs(g.parts) do
    local t = p.target
    if t and t.su and alive(t) then
      local key = heat_key(nil, t.su)
      if key and BM.heat_of(key, tick) >= C.heat_max then
        local hp = t.su.health or 0
        local w = t.stall
        if not w or hp < w.hp - 1e-6 then
          -- (going down: looked at again from here)
          t.stall = { hp = hp, at = tick }
        elseif tick - w.at >= C.stall_seconds * 60 then
          task.stall_told = true
          local player = player_of(task.player)
          -- (at the cursor where they look at it; looking at another planet, in the chat with its name)
          if player and player.valid and player.connected and U.surface_planet(player.surface) ~= task.planet then
            player.print({ "iosys-msg.chelios-demolisher-heals-far",
              { "", "[planet=" .. task.planet .. "] ", { "space-location-name." .. task.planet } } })
          else
            say(player, "chelios-demolisher-heals")
          end
          return
        end
      else
        t.stall = nil
      end
    end
  end
end
BM.check_stall = check_stall

local function step(g, tick)
  local surface = game.surfaces[g.surface]
  if not surface then
    if g.task then end_task(g.task) else stop(g) end
    return
  end
  local task = g.task
  -- the automatic strikes' beams rest while a player of the force fires there
  if g.auto and count_firing(g.force, g.planet, false) > 0 then end_task(task); return end
  local done = false
  if g.mode == "hold" then
    towards(g, g.tx, g.ty, C.beam_speed / 60)
  elseif g.mode == "sweep" and tick >= g.fire_at then
    -- (the comb waits where it began while it aims)
    if task.evap then
      -- over resources: at the end of its way, over what is left of them again (looked at once in
      -- a while at the most; it stands there meanwhile)
      if sweep_move(g, task) and tick >= (task.evap.next or 0) then
        task.evap.next = tick + C.evap_look_every
        if not evap_again(g, task, surface) then end_task(task, "chelios-evap-done"); return end
      end
      if task.marks_wp ~= task.wp then BM.draw_marks(task, true) end
    elseif task.dwell then
      task.dwell = task.dwell - 1
      done = task.dwell <= 0
    else
      done = sweep_move(g, task)
      -- (the way ahead drawn again at each corner passed)
      if not done and task.marks_wp ~= task.wp then BM.draw_marks(task, true) end
    end
  end
  move_parts(g)
  if tick < g.fire_at then
    -- the sight brightens (the energy beam opening the way)
    if (tick - g.start) % 3 == 0 then
      for _, p in ipairs(g.parts) do LK.aim_tick(p, (tick - g.start) / C.beam_prepare) end
    end
    return
  end
  g.firing = true
  api_started(g) -- (once an order: for other mods)
  for _, p in ipairs(g.parts) do LK.tick(p, tick - p.fire_at, surface) end
  if (tick - g.fire_at) % C.beam_light_every == 0 then BM.light_around(g, surface) end
  if (tick - g.fire_at) % C.beam_pulse == 0 then
    BM.pulse(g, surface)
    if storage.beams[key_of(g)] ~= g then return end
  end
  if task then
    task.fired = task.fired + 1
    if g.mode == "hunt" then
      -- someone died: who hunts whom again (once a second at the most); none left: done
      local gone = false
      for _, p in ipairs(g.parts) do if not (p.target and alive(p.target)) then gone = true end end
      -- (or the enemies of two of them came near enough for their columns to overlap there)
      if not gone and g.parts[2] and tick >= (task.next_assign or 0) then
        for i = 1, #g.parts do
          for j = i + 1, #g.parts do
            local a, b = g.parts[i], g.parts[j]
            if BM.overlap(target_pos(a.target), a.width, target_pos(b.target), b.width) then gone = true end
          end
        end
        if not gone then task.next_assign = tick + C.hunt_every end
      end
      if gone and tick >= (task.next_assign or 0) then
        if not hunt_regroup(g, task, surface, false) then end_task(task, hunt_done(task)); return end
      end
      if task.fired % 60 == 0 then check_stall(g, task, tick) end
    end
    -- a sweep over resources: done as soon as none are left
    if task.evap and task.fired % C.evap_look_every == 0 and evap_left(task, surface) == 0 then
      end_task(task, "chelios-evap-done")
      return
    end
    if done then end_task(task, "chelios-sweep-done"); return end
    -- (a sweep over resources has no longest time: it ends with them, or with the photons)
    if task.fired >= C.task_max_ticks and not task.evap and not task.melt and not task.auto then end_task(task, "chelios-task-time", math.floor(C.task_max_ticks / 3600)); return end
  elseif tick >= g.ends then
    stop(g, "chelios-beam-time")
  end
end

-- An asteroid began to melt, another entity now: the strikes that hunt it go on with that.
ML.on_swap = function(old, new)
  for _, list in pairs(storage.beam_tasks or {}) do
    for _, t in ipairs(list) do
      local mine = false
      for _, q in ipairs(t.melt and t.targets or {}) do
        if q.e == old then q.e, mine = new, true end
      end
      if mine and storage.beams[task_key(t)] then BM.draw_marks(t, true) end
    end
  end
end

-- Every tick (nothing to do while no one fires and nothing of a beam is left to fade).
function BM.tick(tick)
  if LK.busy() then LK.tick_rest(tick) end
  -- (the glow of heated demolishers, while any is heated or still glows)
  if tick % HEAT_FX_EVERY == 0 and ((storage.beam_heat and next(storage.beam_heat)) or (storage.heat_fx and next(storage.heat_fx))) then
    heat_fx(tick)
  end
  if next(storage.beam_tasks) then tasks_tick(tick) end
  if not next(storage.beams) then return end
  for _, g in pairs(storage.beams) do
    if game.forces[g.force] then step(g, tick)
    elseif g.task then end_task(g.task) else stop(g) end -- (its force merged into another)
  end
end

-- Beams of players that left, or of surfaces that are gone (a sweep or a hunt goes on while its
-- player is away; it ends when the player is removed).
function BM.cleanup()
  if storage.beam_heat and next(storage.beam_heat) then forget_cold(game.tick) end
  for _, g in pairs(storage.beams) do
    local p = player_of(g.player)
    if g.auto then
      if not game.surfaces[g.surface] then end_task(g.task) end
    elseif not game.surfaces[g.surface] or not p then
      if g.task then end_task(g.task) else stop(g) end
    elseif g.mode == "hold" and not p.connected then
      stop(g)
    end
  end
end

------------------------------------------------------------------------------------------------
-- The preview of a right drag: a sweep's way, or rings on the enemies a hunt would take
------------------------------------------------------------------------------------------------
local function clear_preview(st)
  for _, o in pairs(st.beam_preview or {}) do if o.valid then o.destroy() end end
  st.beam_preview, st.beam_preview_box = nil, nil
end

function BM.clear_preview(player)
  local st = storage.players and storage.players[player.index]
  if st and st.beam_preview then clear_preview(st) end
end

-- The drag moved (every tick): an area too large shows only its edge, moved with it at once (the
-- rest of the preview is drawn again every few ticks).
function BM.preview_follow(player, area)
  local st = storage.players and storage.players[player.index]
  if not (st and st.beam_preview_box and area) then return end
  for _, o in pairs(st.beam_preview) do
    if o.valid then o.left_top, o.right_bottom = area.left_top, area.right_bottom end
  end
end

-- Draws it again (the caller keeps it from being drawn too often).
function BM.preview(player, surface, area, mode, start)
  local st = storage.players[player.index]
  clear_preview(st)
  local list = {}
  st.beam_preview = list
  local planet = U.surface_planet(surface)
  if not planet then return end
  local w, h = area.right_bottom.x - area.left_top.x, area.right_bottom.y - area.left_top.y
  if w < 1 and h < 1 then return end
  local ok = w <= C.task_max_side and h <= C.task_max_side
  local gold = ok and { 0.9, 0.75, 0.35, 0.9 } or { 0.9, 0.25, 0.2, 0.9 }
  local function both(f, args)
    args.surface, args.players = surface, { player }
    list[#list + 1] = f(args)
    local a2 = {}
    for k, v in pairs(args) do a2[k] = v end
    a2.render_mode = "chart"
    list[#list + 1] = f(a2)
  end
  if not ok then
    both(rendering.draw_rectangle, { color = gold, width = 2, filled = false, left_top = area.left_top, right_bottom = area.right_bottom })
    st.beam_preview_box = true -- (it follows the drag every tick: BM.preview_follow)
    return
  end
  if mode == "enemy" then
    local targets = BM.hunt_targets(surface, player.force, area)
    for i, t in ipairs(targets) do
      if i > 300 then break end
      local p = target_pos(t)
      if p then both(rendering.draw_circle, { color = gold, radius = 1.5, width = 2, filled = false, target = p }) end
    end
    return
  end
  local n, k = BM.plan_of(player, planet)
  if not n then return end
  n = BM.sweep_beams(area, n, width_of(k))
  local path = BM.sweep_path(area, start or area.left_top, n, width_of(k))
  for i = 1, #path - 1 do
    both(rendering.draw_line, { color = gold, width = 2, from = { path[i][1], path[i][2] }, to = { path[i + 1][1], path[i + 1][2] } })
  end
  -- (where the comb begins: n ovals side by side, drawn as one)
  local pts = U.oval_points({ x = path[1][1], y = path[1][2] }, width_of(k) * n / 2, width_of(k) / 2 * C.beam_squash, 32)
  for i = 1, #pts do
    both(rendering.draw_line, { color = gold, width = 2, from = pts[i], to = pts[i % #pts + 1] })
  end
end

------------------------------------------------------------------------------------------------
-- Weapon definition: what the designator asks (scripts/weapons.lua)
------------------------------------------------------------------------------------------------
local CD = W.get("chelios")

function CD.ready_count(force, planet)
  local photons = BM.available(force, planet)
  return math.floor(photons or 0)
end

function CD.hud(st, ready, tail, player)
  local planet = U.surface_planet(player.surface)
  local photons
  if planet then photons = BM.available(player.force, planet) end
  local l1 = { "", S.weapon_icon("chelios"), " ", S.weapon_hud_name("chelios") }
  local l2
  if photons then
    -- the cannons merged into one beam (those a hold would take now: of those no one else uses);
    -- while an enemy selection strike of theirs fires, the cannons it fires with instead
    l1[#l1 + 1] = "  [entity=" .. S.CANNON .. "] "
    local hunting = BM.hunt_cannons(player.index, planet)
    if hunting then
      l1[#l1 + 1] = { "iosys-gui.hud-chelios-hunting", U.game_number(hunting) }
    else
      l1[#l1 + 1] = { "iosys-gui.hud-chelios-merge", U.game_number(BM.hold_cannons(player, planet) or 0) }
    end
    -- photons a second: while the player's beams fire, what they really take (gold); otherwise what
    -- one beam would take as merged now
    local drawn = BM.drawn_rate(player.index, planet)
    local use
    if drawn then
      use = { "", "[color=255,200,90]", { "iosys-tooltip.per-second", U.game_number(drawn) }, "[/color]" }
    else
      use = { "iosys-tooltip.per-second", U.game_number(BM.predicted_draw(player, planet) or 0) }
    end
    -- while they fire: the beams' strength after it (red when less than full; the photons red too
    -- when they are why)
    local power = BM.power_of(player.index, planet)
    local shown = math.floor(photons + 0.5)
    if power and power.pct < 100 then
      for _, w in ipairs(power.why) do
        if w == "photons" then shown = "[color=255,90,80]" .. shown .. "[/color]" end
      end
    end
    l2 = { "", { "iosys-gui.hud-chelios-2", shown, use } }
    if power then
      l2[#l2 + 1] = " · "
      if power.pct < 100 then
        l2[#l2 + 1] = { "iosys-gui.hud-chelios-weak-only", power.pct }
      else
        l2[#l2 + 1] = { "iosys-gui.hud-chelios-power", power.pct }
      end
    end
  else
    l2 = { "iosys-msg.chelios-no-cannons" }
  end
  local tip = { "", { "iosys-gui.hud-chelios-tip" },
    "\n", { "iosys-gui.hud-tip-chelios-sweep" } }
  if U.researched(player.force, S.TECH_AREA) then
    tip[#tip + 1] = "\n"
    tip[#tip + 1] = { "iosys-gui.hud-tip-chelios-hunt" }
  end
  tip[#tip + 1] = "\n"
  tip[#tip + 1] = { "iosys-gui.hud-tip-chelios-merge" }
  return l1, l2, tip
end

function CD.camera_key() return "" end
-- The other platforms the player's beams over the planet took photons from in their last hits (the
-- camera shows one: "… +N more" by its name).
function CD.camera_others(player, planet, shown)
  local from = {}
  for _, g in ipairs(groups_of(player.index, planet)) do
    if g.firing and g.from and (g.from_tick or 0) >= game.tick - C.beam_pulse * 2 then
      for si in pairs(g.from) do from[si] = true end
    end
  end
  local n = 0
  for si in pairs(from) do if si ~= shown then n = n + 1 end end
  return n
end
function CD.camera_add(force, planet, st, add)
  for _, src in ipairs(BM.sources(force, planet)) do
    local test
    for _, k in ipairs(src.cannons) do
      if not k.virtual then
        local n = k.entity.get_fluid_count(S.PHOTONS)
        add(k.entity, n > 0, n)
      elseif not test then
        -- (a test condenser's stand-ins: the condenser, once)
        test = true
        add(k.entity, true, k.entity.get_fluid_count(S.PHOTONS))
      end
    end
  end
end

return BM
