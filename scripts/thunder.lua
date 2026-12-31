-- Orbital thunderstrike inductor: charging, firing bolts and the lightning rod check.
local S = require("shared")
local U = require("scripts.util")
local R = require("scripts.registry")
local FX = require("scripts.fx")
local D = require("scripts.due")
local KL = require("scripts.kills")

local T = {}
local C = S.THUNDER

-- A core's numbers depend only on its coils (research bonuses are applied where
-- the damage is dealt), so they are kept on the core until its coils change. Callers only read them.
function T.stats(c)
  local n = c.coils or 0
  local key = n .. ":" .. tostring(c.coil_rate) .. ":" .. tostring(c.coil_bolts) .. ":" .. tostring(c.coil_energy)
  if c.stats and c.stats_key == key then return c.stats end
  c.stats_key = key
  c.stats = {
    coils = n,
    -- each coil adds bolts and energy per bolt by its own quality (normal coils when not counted yet)
    max_bolts = C.base_bolts + (c.coil_bolts or S.coil_bolts(0) * n),
    damage = C.base_damage + C.damage_per_coil * n,
    bolt_energy = C.base_energy + (c.coil_energy or S.coil_energy(0) * n),
    -- each coil adds its rate times its own quality multiplier (the core's quality does not count)
    rate = C.base_rate + C.rate_per_coil * (c.coil_rate or n),
  }
  return c.stats
end

-- Energy of one bolt of a kind ("blue" or "red"); red sprites take twice as much.
function T.bolt_energy(c, kind)
  return T.stats(c).bolt_energy * (kind == "red" and S.RED.energy or 1)
end

-- Bolts of a kind the stored charge can call down (blue when kind is nil).
function T.stored_bolts(c, kind)
  if (c.coils or 0) <= 0 then return 0 end
  return math.floor((c.charge or 0) / T.bolt_energy(c, kind) + 1e-9)
end

-- A test core never runs out, unless a number of bolts is set in its window: then it holds that
-- many and is full again some seconds after its last bolt.
function T.endless(c)
  return c.infinite and R.core_test(c).bolts <= 0 or false
end

-- Most bolts a core holds (the number set in a test core's window).
function T.max_bolts(c)
  if c.infinite and R.core_test(c).bolts > 0 then return c.test.bolts end
  return T.stats(c).max_bolts
end

-- Bolts as counted for orders and shown to players: a test core counts as S.INF_SHOTS.
function T.shown_bolts(c, kind)
  if T.endless(c) and (c.coils or 0) > 0 then return S.INF_SHOTS end
  return T.stored_bolts(c, kind)
end

-- Charge and capacity in joules.
function T.energy(c)
  if (c.coils or 0) <= 0 then return 0, 0 end
  return c.charge or 0, T.max_bolts(c) * T.stats(c).bolt_energy
end

function T.charge_pct(c)
  if (c.coils or 0) <= 0 then return 0 end
  return math.floor(100 * (c.charge or 0) / (T.max_bolts(c) * T.stats(c).bolt_energy) + 1e-9)
end

-- "moving", "disabled" (stopped by its circuit condition), "no-coils", "ready" (at least one bolt),
-- "stalled" (no power coming in), "charging"
function T.status(c)
  if not U.orbit_planet(c.entity.surface) then return "moving" end
  -- stopped by its circuit condition (a test core has no wires): it neither fires nor charges
  if not c.infinite and U.circuit_off(c.entity) then return "disabled" end
  if (c.coils or 0) <= 0 then return "no-coils" end
  if T.stored_bolts(c) > 0 then return "ready" end
  if not T.is_charging(c) then return "stalled" end
  return "charging"
end

-- What the core is doing, as a status dot and a short text (info window and alt-mode text):
-- green when full or ready, yellow while it charges, red when it cannot work.
local DOT = { green = "[img=utility/status_working]", yellow = "[img=utility/status_yellow]", red = "[img=utility/status_not_working]" }
T.DOT = DOT
function T.state(c)
  local st = T.status(c)
  if st == "moving" then return DOT.red, { "iosys-gui.state-moving" } end
  if st == "no-coils" then return DOT.red, { "iosys-gui.state-no-coils" } end
  if st == "disabled" then return DOT.red, U.CIRCUIT_OFF_TEXT end
  if T.endless(c) or T.charge_pct(c) >= 100 then return DOT.green, { "iosys-gui.state-ready" } end
  if T.is_charging(c) then return DOT.yellow, { "iosys-gui.state-charging" }, T.charge_pct(c) end
  if st == "ready" then return DOT.green, { "iosys-gui.state-ready" } end
  return DOT.red, { "iosys-gui.state-no-power" }
end

-- Whether charge came in during the last couple of charge passes.
function T.is_charging(c)
  return (c.last_charge_tick or -1e9) >= game.tick - C.charge_interval * 3
end

-- In orbit and not stopped by its circuit condition (a test core has no wires).
function T.can_fire(c)
  return U.orbit_planet(c.entity.surface) and (c.infinite or not U.circuit_off(c.entity))
end

function T.ready_count(force, planet, kind)
  local n = 0
  for _, c in pairs(R.cores_in_orbit(force, planet)) do
    if T.can_fire(c) then n = n + T.shown_bolts(c, kind) end
  end
  return n
end

------------------------------------------------------------------------------------------------
-- Impact rod induced acceleration (S.ACCEL): the charge of the cores over a planet, taken for a rod
------------------------------------------------------------------------------------------------
-- The cores whose field can reach a rod over the planet: in its orbit, with coils, not stopped by
-- their circuit condition.
local function field_cores(force, planet)
  local list = {}
  for _, c in pairs(R.cores_in_orbit(force, planet)) do
    if (c.coils or 0) > 0 and U.orbit_planet(c.entity.surface) and (c.infinite or not U.circuit_off(c.entity)) then
      list[#list + 1] = c
    end
  end
  return list
end

-- The charge they hold together, in J (math.huge with a test core that never runs out).
function T.field_charge(force, planet)
  local sum = 0
  for _, c in ipairs(field_cores(force, planet)) do
    if T.endless(c) then return math.huge end
    sum = sum + (c.charge or 0)
  end
  return sum
end

-- Takes that much charge out of them, the fullest core first. Returns the cores it came from, or nil
-- (nothing taken) when they do not hold that much.
function T.take_field_charge(force, planet, joules)
  local list = field_cores(force, planet)
  for _, c in ipairs(list) do
    if T.endless(c) then return { c } end
  end
  local sum = 0
  for _, c in ipairs(list) do sum = sum + (c.charge or 0) end
  if sum < joules - 1 then return nil end
  table.sort(list, function(a, b)
    local ca, cb = a.charge or 0, b.charge or 0
    if ca ~= cb then return ca > cb end
    return a.entity.unit_number < b.entity.unit_number
  end)
  local left, used = joules, {}
  for _, c in ipairs(list) do
    if left <= 0 then break end
    local got = math.min(c.charge or 0, left)
    if got > 0 then
      c.charge = c.charge - got
      c.full_notified = nil
      if c.infinite then
        c.test_full_at = game.tick + math.ceil(c.test.recharge * 60)
        c.last_charge_tick = game.tick
      end
      left = left - got
      used[#used + 1] = c
    end
  end
  return used
end

-- A thunderstrike has landed: where a rod of the same force still falling will land within its
-- radius (the spot S.ANOMALY_MARGIN around the rod's point), the fall trajectory anomaly research
-- counts one (once a bolt). Only until that research is done.
local function fall_anomaly(surface, force, bolt, pos, radius)
  if bolt.scripted then return end
  local t = force.technologies[S.TECH_ANOMALY]
  if not (t and not t.researched and U.trigger_research(S.TECH_ANOMALY)) then return end
  local reach, now = radius + S.ANOMALY_MARGIN, game.tick
  for _, s in pairs(storage.strikes or {}) do
    if s.kind == "kinetic" and not s.scripted and s.surface_index == surface.index
      and s.force_index == bolt.force_index and s.impact_tick > now then
      local dx, dy = s.position.x - pos.x, s.position.y - pos.y
      if dx * dx + dy * dy <= reach * reach then
        force.get_item_production_statistics(surface).on_flow(S.ROD_DEFLECTED, 1)
        return
      end
    end
  end
end

-- Charging. The core is an electric turret (since 2.2.0; an accumulator before) that takes power
-- before the game's accumulators; its buffer holds one tick of its most input. Every tick the charge
-- takes what it can out of the buffer (at most its rate) and the network fills the buffer again, so
-- the core draws as much as it charges, and less when the network is short of power.

-- Every charge_interval ticks: refreshes each core's capacity and rate (c.cap, c.rate_tick, in J and
-- J per tick) from its coils; the test core is kept full, and cores without coils or stopped by
-- their circuit condition take no power (these keep the charge they have).
function T.charge_tick()
  for _, c in pairs(storage.cores) do
    local e = c.entity
    if e.valid and c.infinite then
      -- test core: always full, or (with a number of bolts set) full again after its wait
      local _, cap = T.energy(c)
      if T.endless(c) or game.tick >= (c.test_full_at or 0) then
        c.charge = cap
      else
        c.charge = math.min(c.charge or 0, cap)
        c.last_charge_tick = game.tick -- (shown as charging, not as out of power)
      end
      c.cap, c.rate_tick = nil, nil
    elseif e.valid then
      if (c.coils or 0) <= 0 or U.circuit_off(e) then
        c.cap, c.rate_tick = nil, nil -- (takes nothing: the buffer stays full)
      else
        local st = T.stats(c)
        c.cap = st.max_bolts * st.bolt_energy
        c.rate_tick = st.rate / 60
        c.charge = math.min(c.charge or 0, c.cap)
      end
    end
  end
end

-- Every tick: moves what each core charges with this tick out of its buffer into its charge.
function T.power_tick(tick)
  for _, c in pairs(storage.cores) do
    local cap = c.cap
    if cap then
      local e = c.entity
      if e.valid then
        local charge = c.charge or 0
        local room = cap - charge
        local u = c.rate_tick
        if room < u then u = room end
        if u < 1 then u = 0 end
        local energy = e.energy
        if u > 0 then
          local got = energy
          if got > u then got = u end
          if got > 0 then
            e.energy = energy - got
            charge = charge + got
            c.charge = charge
            c.last_charge_tick = tick
            -- the moment it fills up (once, until it is used again)
            if charge >= cap - 1 then
              if not c.full_notified and T.on_full then T.on_full(c) end
              c.full_notified = true
            end
          end
        end
      end
    end
  end
end

-- Fires one bolt. Returns true, or false and a reason. delay = extra ticks before the strike.
-- The ready core with the most stored bolts fires next.
-- The preferred platform's core first (the one in the targeting HUD camera), then the most stored bolts.
function T.next_core(list, pref, kind)
  local best, best_pref
  for _, c in pairs(list) do
    if T.status(c) == "ready" and T.stored_bolts(c, kind) > 0 then
      local on_pref = pref and c.entity.surface.index == pref or false
      if not best or (on_pref and not best_pref) or (on_pref == best_pref and T.stored_bolts(c, kind) > T.stored_bolts(best, kind)) then
        best, best_pref = c, on_pref
      end
    end
  end
  return best
end

function T.fire(order, target, delay)
  local force = game.forces[order.force_index]
  local list = R.cores_in_orbit(force, order.planet)
  if #list == 0 then return false, "no-weapon" end
  local kind = order.color or "blue"
  local best = T.next_core(list, order.pref_surface, kind)
  if not best then
    local stalled, off
    for _, c in pairs(list) do
      local st = T.status(c)
      -- ready for a blue bolt but not yet for a red one: still charging
      if st == "charging" or st == "ready" then return false, "charging" end
      if st == "stalled" then stalled = true end
      if st == "disabled" then off = true end
    end
    return false, stalled and "stalled" or off and "disabled" or "no-coils"
  end
  local st = T.stats(best)
  local red = kind == "red"
  local energy = T.bolt_energy(best, kind)
  if not T.endless(best) then
    best.charge = best.charge - energy
    best.full_notified = nil
    if best.infinite then
      best.test_full_at = game.tick + math.ceil(best.test.recharge * 60)
      best.last_charge_tick = game.tick
    end
  end
  FX.core_discharge(best, order.color)
  local surface = game.surfaces[order.surface_index]
  local bolt = {
    color = kind,
    kind = "thunder",
    surface_index = order.surface_index,
    position = { x = target.x, y = target.y },
    force_index = order.force_index,
    player_index = order.player_index, -- who gave the order (achievements)
    damage = st.damage * (red and S.RED.damage or 1),
    radius = C.bolt_radius * (red and S.RED.radius or 1),
    energy = energy,
    fork = S.fork_chance(best.entity.quality.level),
    fire_tick = game.tick,
    impact_tick = game.tick + C.strike_delay + (delay or 0),
    order_id = order.id,
    mode = order.mode,
    aimed = target.aimed, -- a player's own single shot: its warning is a broken ring (scripts/reticle.lua)
    -- where it came from, for the kill records
    from_surface = best.entity.surface.index,
    from_unit = best.entity.unit_number,
    -- a predicted strike: it lands where this enemy is then (scripts/gazer_predict.lua)
    follow = target.follow,
  }
  if target.follow then target.follow.land_tick = bolt.impact_tick end -- (for the ring of the predicted strikes)
  FX.bolt_warning(bolt, surface, force)
  D.add("bolts", bolt)
  if T.on_fired then T.on_fired(bolt, best) end
  return true
end

-- A bolt that comes down with no core: another mod's strike (the remote interface's spawn_strike).
-- kind: "blue" or "red"; mult: its damage against a bolt of a core with no coils. Not on the kill
-- records and no achievements from it (bolt.scripted).
function T.spawn(force, surface, position, kind, mult)
  local red = kind == "red"
  local bolt = {
    color = red and "red" or "blue",
    kind = "thunder",
    surface_index = surface.index,
    position = { x = position.x, y = position.y },
    force_index = force.index,
    damage = C.base_damage * (red and S.RED.damage or 1) * (mult or 1),
    radius = C.bolt_radius * (red and S.RED.radius or 1),
    energy = C.base_energy * (red and S.RED.energy or 1),
    fork = S.fork_chance(0),
    fire_tick = game.tick,
    impact_tick = game.tick + C.strike_delay,
    mode = "single",
    scripted = true,
  }
  FX.bolt_warning(bolt, surface, force)
  D.add("bolts", bolt)
  if T.on_fired then T.on_fired(bolt) end
  return bolt
end

-- Returns the attractor that takes the bolt, if any.
-- Lightning attractor data passed on by data-final-fixes: ranges, efficiency, strike offsets.
local function attractor_data()
  local md = prototypes.mod_data[S.MOD_DATA]
  return md and md.data or {}
end

-- How far a rod takes a bolt from, as the game shows it around the rod: its own range at its quality,
-- and the planet's lightning search radius on top (the "+ 10" of its tooltip; a planet without
-- lightning of its own: Fulgora's, so a rod works the same everywhere).
local SEARCH_DEFAULT = 10
local function search_radius(surface)
  local L = attractor_data().lightning or {}
  local planet = surface.planet
  local own = planet and L[planet.name]
  if own and own.search then return own.search end
  return (L.fulgora and L.fulgora.search) or SEARCH_DEFAULT
end
-- (the rod's own range at its quality, asked of the game; the plain one passed on by the data stage if
-- that cannot be asked)
local function own_range(a, ranges)
  local ok, v = pcall(function() return a.prototype.get_attraction_range_elongation(a.quality) end)
  if ok and type(v) == "number" then return v end
  return ranges[a.name] or 0
end
-- The longest own range of any rod at any quality (prototypes do not change in a game: worked out once).
local longest
local function longest_range(ranges)
  if longest then return longest end
  local m = 0
  for _, r in pairs(ranges) do if r > m then m = r end end
  pcall(function()
    for _, p in pairs(prototypes.get_entity_filtered({ { filter = "type", type = "lightning-attractor" } })) do
      for _, q in pairs(prototypes.quality) do
        local v = p.get_attraction_range_elongation(q)
        if type(v) == "number" and v > m then m = v end
      end
    end
  end)
  longest = m
  return m
end

local function find_attractor(surface, pos)
  local ranges = attractor_data().ranges or {}
  local maxr = longest_range(ranges)
  if maxr <= 0 then return nil end
  local search = search_radius(surface)
  local best, best_d
  for _, a in pairs(surface.find_entities_filtered({ type = "lightning-attractor", position = pos, radius = maxr + search })) do
    if a.valid then
      local d = U.distance(a.position, pos)
      local own = own_range(a, ranges)
      if own > 0 and d <= own + search and (not best_d or d < best_d) then best, best_d = a, d end
    end
  end
  return best
end

-- Start height for a bolt at pos: as high as possible while every player looking at it
-- still has the start point close enough to the screen for the game to draw the bolt.
local function source_height(surface, pos)
  local h = C.source_height
  for _, p in pairs(game.connected_players) do
    if p.surface == surface and p.render_mode ~= defines.render_mode.chart then
      local zoom = p.zoom > 0 and p.zoom or 1
      local res = p.display_resolution or { width = 1920, height = 1080 }
      local half_h = res.height / 2 / (32 * zoom)
      local half_w = res.width / 2 / (32 * zoom)
      local c = p.position
      -- only players whose screen (with some room) shows the target
      if math.abs(pos.x - c.x) <= half_w * 1.3 and math.abs(pos.y - c.y) <= half_h * 1.3 then
        local limit = pos.y - (c.y - half_h) + C.view_margin
        if limit < h then h = limit end
      end
    end
  end
  return math.max(C.min_source_height, math.min(C.source_height, h))
end
T.source_height = source_height

-- The bolt bounces to the nearest living enemies like a tesla turret, each hit only once: it starts
-- at the enemy the bolt hit nearest the impact (or the impact itself when it hit none). Every bounce
-- may fork in two. Stops after max_targets enemies or when no enemy is in range.
-- (hit, died: from U.area_damage; returns died with the chain's kills added)
local function chain(surface, force, pos, amount, red, hit, fork, died)
  local beam = red and S.CHAIN_BEAM_RED or S.CHAIN_BEAM
  hit = hit or {}
  local max_targets = red and S.RED.chain_targets or C.chain_targets
  local range = red and S.RED.chain_range or C.chain_range
  local from = { x = pos.x, y = pos.y }
  local start_d
  local struck = {}
  for key, e in pairs(hit) do
    -- (e: an entity, or true for a unit number or key only)
    if type(e) ~= "boolean" and e.valid and e.force and force.is_enemy(e.force) then
      local d = U.distance(pos, e.position)
      if not start_d or d < start_d then start_d, from = d, { x = e.position.x, y = e.position.y } end
    end
    -- (the segment of a demolisher the bolt itself hit: not hit again by its bounces)
    if type(key) == "string" and type(e) ~= "boolean" and e.valid and e.unit_number then struck[#struck + 1] = e.unit_number end
  end
  for _, n in ipairs(struck) do hit[n] = true end
  local function nearest(p)
    local best, best_d, best_key
    for _, e in pairs(surface.find_entities_filtered({ position = p, radius = range })) do
      if e.valid and e.is_entity_with_health and e.destructible and (e.health or 0) > 0
        and e.force and force.is_enemy(e.force) then
        -- (a demolisher: the damage goes to the unit, and each of its segments may be hit once,
        -- so the chain runs along its body)
        local target, key, segmented = e, e.unit_number, false
        if e.type == "segment" or e.type == "segmented-unit" then
          local su = e.segmented_unit
          if su and su.valid and (su.health or 1) > 0 then target, segmented = su, true else key = nil end
        end
        if key and not hit[key] then
          local d = U.distance(p, e.position)
          if not best_d or d < best_d then best, best_d, best_key = { unit = target, entity = e, segmented = segmented }, d, key end
        end
      end
    end
    return best, best_key
  end
  local count, kills, dealt = 0, 0, 0
  local frontier = { { from = from, dmg = amount * C.chain_first } }
  while frontier[1] and count < max_targets do
    local next_frontier = {}
    for _, node in ipairs(frontier) do
      local branches = (math.random() < (fork or 0)) and 2 or 1
      for _ = 1, branches do
        if count >= max_targets then break end
        local best, key = nearest(node.from)
        if not best then break end
        hit[key] = true
        count = count + 1
        local to = { x = best.entity.position.x, y = best.entity.position.y }
        surface.create_entity({
          name = beam, position = node.from, source_position = node.from, target_position = to,
          duration = C.chain_beam_ticks,
        })
        if best.unit.valid then
          -- every target is an enemy; a demolisher always counts, anything else by its type
          local counted = best.segmented or U.counts_as_kill(best.entity, force)
          local name = best.segmented and best.unit.prototype.name or best.entity.name
          local mobile = counted and not best.segmented and U.is_mobile(best.entity)
          -- (a demolisher: its resistance is worked out here, see U.through; a red sprite pierces
          -- some of it, also of what takes no electric damage at all: U.deal_part)
          local parts = S.bolt_parts(node.dmg, red)
          if best.segmented then
            dealt = dealt + (best.unit.damage(U.through(best.unit.prototype, parts), force, "electric") or 0)
          elseif red then
            dealt = dealt + U.deal_part(best.unit, best.unit.prototype, parts[1], force)
          else
            dealt = dealt + (best.unit.damage(node.dmg, force, "electric") or 0)
          end
          if counted and U.died(best.unit) then
            kills = kills + 1
            died = U.note_death(died, name, nil, mobile)
          end
        end
        next_frontier[#next_frontier + 1] = { from = to, dmg = node.dmg * C.chain_falloff }
      end
      if count >= max_targets then break end
    end
    frontier = next_frontier
  end
  return kills, dealt, died
end

-- Living Nauvis trees in the bolt radius turn into ashland trees (some of them burning).
-- inner: only those farther than this (the electric band of an accelerated rod, scripts/kinetic.lua).
local DEAD_TREE = { "dead", "dry", "trunk" }
local function ash_trees(surface, pos, radius, inner)
  if not U.setting("iosys-thunder-ash-trees") then return end
  local planet = surface.planet
  if not (planet and planet.name == "nauvis") then return end
  local ash, burning = "ashland-lichen-tree", "ashland-lichen-tree-flaming"
  for _, t in pairs(surface.find_entities_filtered({ type = "tree", position = pos, radius = radius })) do
    local far = true
    if inner and t.valid then
      local dx, dy = t.position.x - pos.x, t.position.y - pos.y
      far = dx * dx + dy * dy > inner * inner
    end
    if far and t.valid and not t.name:find("^ashland") then
      local dead = false
      for _, w in pairs(DEAD_TREE) do if t.name:find(w) then dead = true; break end end
      if not dead then
        local p = t.position
        t.destroy()
        surface.create_entity({ name = math.random() < C.ash_burning and burning or ash, position = p })
      end
    end
  end
end
T.ash_trees = ash_trees

-- Kills of one bolt (with its chain): on the planet, on the platform it came from and on the core,
-- which also keeps the damage it dealt. The core's own numbers are written on its building too (a
-- turret: the game shows them in its tooltip and window).
local function show_on_core(c)
  local e = c.entity
  if e.valid then e.kills, e.damage_dealt = c.kills or 0, c.damage_dealt or 0 end
end
function T.record_kills(bolt, surface, n, dealt)
  if bolt.scripted then return end -- (another mod's bolt: T.spawn)
  local c = bolt.from_unit and storage.cores[bolt.from_unit]
  if c and dealt > 0 then c.damage_dealt = (c.damage_dealt or 0) + dealt end
  if n <= 0 then
    if c and dealt > 0 then show_on_core(c) end
    return
  end
  local platform_si = bolt.from_surface
  if platform_si and not (game.surfaces[platform_si] and game.surfaces[platform_si].platform) then platform_si = nil end
  KL.add(bolt.force_index, bolt.color == "red" and "red" or "blue", U.surface_planet(surface), platform_si, n)
  if c then c.kills = (c.kills or 0) + n; show_on_core(c) end
end

-- A red sprite taken by a rod: the rod's charge animation in red over it (only the game's rods have
-- one), and one more taken for the red sprite capture research (while the force still needs it).
local function red_taken(surface, force, attractor)
  local ch = (attractor_data().charges or {})[attractor.name]
  if ch then
    pcall(rendering.draw_animation, {
      animation = S.RED_CHARGE .. attractor.name, target = attractor, surface = surface,
      time_to_live = ch.ticks, animation_speed = ch.speed,
      -- (starts at its first frame now)
      animation_offset = (-(game.tick * ch.speed)) % ch.frames,
      render_layer = "higher-object-above",
    })
  end
  local t = force.technologies[S.TECH_CAPTURE]
  if t and not t.researched and U.trigger_research(S.TECH_CAPTURE) then
    force.get_item_production_statistics(surface).on_flow(S.RED_CAUGHT, 1)
  end
end

function T.strike(bolt)
  local surface = game.surfaces[bolt.surface_index]
  local force = game.forces[bolt.force_index]
  if not (surface and force) then return end
  -- a bolt that follows an enemy lands where it is now; near our own entities it is dropped
  if bolt.follow and T.on_follow then
    local p = T.on_follow(bolt)
    if p == false then return end
    if p then bolt.position = p end
  end
  -- ground never made (far out of the explored map, or deleted meanwhile): nothing there to hit
  -- and no tile to read -- it is over with no bolt
  if not U.generated(surface, bolt.position) then
    if T.on_impact then T.on_impact(bolt) end
    return
  end
  local attractor = find_attractor(surface, bolt.position)
  local pos = bolt.position
  if attractor then
    -- the bolt lands on the tip of the rod, like Fulgora's lightning
    local off = (attractor_data().offsets or {})[attractor.name]
    pos = { x = attractor.position.x + (off and off[1] or 0), y = attractor.position.y + (off and off[2] or 0) }
    -- a lightning collector turns the bolt's energy into power, with its efficiency times its quality
    -- multiplier, up to all of it (a legendary collector: 40% x 2.5 = 100%)
    local md = attractor_data()
    local eff = math.min(1, ((md.efficiency or {})[attractor.name] or 0) * U.quality_mult(attractor))
    if eff > 0 then
      local gain = (md.lightning_energy or 1e9) * (S.TAKEN_ENERGY[bolt.color] or S.TAKEN_ENERGY.blue) * eff
      pcall(function()
        local room = attractor.electric_buffer_size - attractor.energy
        attractor.energy = attractor.energy + math.max(0, math.min(room, gain))
      end)
    end
    if bolt.color == "red" then red_taken(surface, force, attractor) end
  end
  local radius = bolt.radius or C.bolt_radius
  fall_anomaly(surface, force, bolt, pos, radius)
  -- The lightning lands source_height tiles south of where it is created.
  -- the tallest bolt prototype that fits the start height for the players watching
  local want = source_height(surface, pos)
  local red = bolt.color == "red"
  local base = red and S.BOLT_RED or S.BOLT
  local h = C.bolt_heights[1]
  for _, bh in pairs(C.bolt_heights) do
    if bh <= want then h = bh end
  end
  surface.create_entity({ name = base .. "-" .. h, position = { x = pos.x, y = pos.y - h } })
  FX.play_for_viewers(surface, pos, "iosys-thunder-sound")
  bolt.blocked = attractor ~= nil
  if not attractor then
    local liquid = U.is_liquid(surface, pos)
    if liquid then FX.play_for_viewers(surface, pos, "iosys-rod-water-carbon-steel") end
    ash_trees(surface, pos, radius)
    local amount = bolt.damage * (1 + force.get_ammo_damage_modifier(S.AMMO_CATEGORY_THUNDER))
    -- anything whose body is inside the bolt radius is hit (the new ashland trees are spared)
    -- (a red sprite as its parts, for its piercing)
    local parts = red and S.bolt_parts(amount, true) or nil
    local hit, kills, dealt, died = U.area_damage(surface, pos, radius, force, "electric", function(d)
      if d <= radius then return parts or amount end
    end, true, true, function(e) return e.type == "tree" and e.name:find("^ashland") ~= nil end)
    if not liquid and U.setting("iosys-strike-fire") and (bolt.mode == "single" or math.random() < C.fire_chance) then
      local name = S.THUNDER_FIRE .. "-" .. math.random(1, #C.fire_lifetimes)
      local r = C.fire_scatter * math.sqrt(math.random())
      local a = math.random() * 2 * math.pi
      surface.create_entity({ name = name, position = { x = pos.x + r * math.cos(a), y = pos.y + r * math.sin(a) } })
    end
    if U.researched(force, S.TECH_CHAIN) then
      local k, d
      k, d, died = chain(surface, force, pos, amount, red, hit, bolt.fork, died)
      kills, dealt = kills + k, dealt + d
    end
    if kills > 0 or dealt > 0 then T.record_kills(bolt, surface, kills, dealt) end
    if T.on_landed and not bolt.scripted then T.on_landed(bolt, kills, died) end
  end
  -- (C.H.E.L.I.O.S.: cheliophyll in chests by the rod that took it, or around its blast, wakes)
  if T.on_struck then T.on_struck(surface, pos, radius, attractor, red) end
  if T.on_impact then T.on_impact(bolt) end
end

------------------------------------------------------------------------------------------------
-- Weapon definition: the parts the shared code asks while the game runs (scripts/weapons.lua)
------------------------------------------------------------------------------------------------
local TD = require("scripts.weapons").get("thunder")

function TD.ready_count(force, planet, shot) return T.ready_count(force, planet, shot == "red" and "red" or nil) end

-- The bolts a core leaves for the automatic strikes (part: 0..1 of the most it holds, rounded up).
local function core_kept(c, part) return math.ceil(part * T.max_bolts(c) - 1e-9) end

-- The ammo the automatic strikes leave over a planet, in bolts (blue): how many, and the most the
-- cores there hold (endless test cores and cores without coils not counted).
function TD.kept(force, planet, part)
  local kept, total = 0, 0
  for _, c in pairs(R.cores_in_orbit(force, planet)) do
    if (c.coils or 0) > 0 and not T.endless(c) and U.orbit_planet(c.entity.surface) then
      kept = kept + core_kept(c, part)
      total = total + T.max_bolts(c)
    end
  end
  return kept, total
end

-- The bolts the automatic strikes may fire now: in each core, what its charge holds above the
-- bolts it leaves (TD.kept).
function TD.auto_ready(force, planet, shot, part)
  local kind = shot == "red" and "red" or nil
  if part <= 0 then return T.ready_count(force, planet, kind) end
  local n = 0
  for _, c in pairs(R.cores_in_orbit(force, planet)) do
    if T.can_fire(c) then
      if T.endless(c) or (c.coils or 0) <= 0 then
        n = n + T.shown_bolts(c, kind)
      else
        local spare = (c.charge or 0) - core_kept(c, part) * T.bolt_energy(c)
        if spare > 0 then n = n + math.floor(spare / T.bolt_energy(c, kind) + 1e-9) end
      end
    end
  end
  return n
end

-- The damage of one bolt at distance d from where it lands: all of it within its radius.
function TD.damage_at(force, planet, shot, d)
  if d > TD.radius(shot) then return 0 end
  return TD.shot_damage(force, planet, shot)
end

-- The same as its parts (electric; a red sprite's with what it pierces): what the shots of the
-- strikes are counted by (W.through).
function TD.parts_at(force, planet, shot, d)
  if d > TD.radius(shot) then return {} end
  return S.bolt_parts(TD.shot_damage(force, planet, shot), shot == "red")
end

-- What the bounces of a bolt add on a segmented unit (a demolisher): the chain runs along its
-- body, each bounce a share of the one before (no fork counted); nothing without the chain.
function TD.extra_on_segmented(force, planet, shot, proto)
  if not U.researched(force, S.TECH_CHAIN) then return 0 end
  local bounces = shot == "red" and S.RED.chain_targets or C.chain_targets
  local dmg = TD.shot_damage(force, planet, shot) * C.chain_first
  local total = 0
  for _ = 1, bounces do
    total = total + U.through(proto, S.bolt_parts(dmg, shot == "red"))
    dmg = dmg * C.chain_falloff
  end
  return total
end

-- The damage of one bolt from this orbit (the strongest core's), with the research bonus.
function TD.shot_damage(force, planet, shot)
  local best = 0
  for _, c in pairs(R.cores_in_orbit(force, planet)) do
    best = math.max(best, T.stats(c).damage)
  end
  return best * (shot == "red" and S.RED.damage or 1) * (1 + force.get_ammo_damage_modifier(S.AMMO_CATEGORY_THUNDER))
end

-- an area salvo is spread over a few seconds
function TD.fire(order, target, salvo_index, salvo_size)
  local delay = 0
  if salvo_size and salvo_size > 1 then
    local spread = math.min(S.THUNDER.salvo_spread, S.THUNDER.salvo_step * salvo_size)
    delay = math.floor(spread * (salvo_index - 1) / salvo_size)
  end
  return T.fire(order, target, delay)
end

-- one soft light per group of nearby strikes of this salvo
function TD.after_salvo(order)
  if order.mode == "single" then return end
  local list = {}
  for _, b in pairs(storage.bolts) do
    -- (not a bolt that follows an enemy: its own light goes with that enemy, this one would stay behind)
    if b.order_id == order.id and b.fire_tick == game.tick and not b.follow then list[#list + 1] = b end
  end
  FX.salvo_lights(game.surfaces[order.surface_index], list)
end

-- Rough impact times for the queue (O.estimate): cores' stored charge and charging speed.
function TD.eta_state(force, planet, now)
  local list = {}
  for _, c in pairs(R.cores_in_orbit(force, planet)) do
    if (c.coils or 0) > 0 and U.orbit_planet(c.entity.surface) and (c.infinite or not U.circuit_off(c.entity)) then
      local st = T.stats(c)
      local _, cap = T.energy(c)
      list[#list + 1] = {
        t = now, charge = c.charge or 0, cap = cap, need = st.bolt_energy, -- (red: S.RED.energy times, below)
        per_tick = T.is_charging(c) and st.rate / 60 or 0, infinite = T.endless(c),
      }
    end
  end
  return list
end
function TD.eta_next(list, order, now)
  local best, best_t
  local m = order.color == "red" and S.RED.energy or 1
  for _, c in pairs(list) do
    local t
    local need = c.need * m
    if c.charge >= need then t = c.t
    elseif c.per_tick > 0 then t = c.t + math.ceil((need - c.charge) / c.per_tick) end
    if t and (not best_t or t < best_t) then best, best_t = c, t end
  end
  if not best then return false end
  if not best.infinite then
    best.charge = math.min(best.cap, best.charge + best.per_tick * (best_t - best.t)) - best.need * m
  end
  best.t = best_t
  return best_t - now + S.THUNDER.strike_delay
end

-- Status window
function TD.records() return storage.cores end
function TD.status(c) return T.status(c) end
function TD.gui_collect(g, c)
  g.bolts = g.bolts + T.shown_bolts(c)
  g.bolts_red = g.bolts_red + T.shown_bolts(c, "red")
end
function TD.gui_building_status(c, status)
  if status == "ready" or status == "charging" then
    return { "iosys-gui.charge", T.charge_pct(c) }
  end
  return U.status_text("iosys-status.", status)
end
function TD.gui_building_detail(c, ui)
  local max = T.max_bolts(c)
  return ui.bolts_line(T.shown_bolts(c), T.shown_bolts(c, "red"), max, math.floor(max / S.RED.energy))
end
function TD.gui_building_tip(c)
  return { "iosys-gui.coils", c.coils or 0, R.max_coils(c.entity) }
end
function TD.gui_platform_add(acc, c, status)
  acc.count = (acc.count or 0) + 1
  acc.ready = (acc.ready or 0) + (status == "ready" and 1 or 0)
  acc.bolts = (acc.bolts or 0) + T.shown_bolts(c)
  acc.bolts_red = (acc.bolts_red or 0) + T.shown_bolts(c, "red")
end

-- Designator HUD camera: cores (amount: bolts they can call down), framed with their coils
function TD.camera_key() return "" end
function TD.camera_add(force, planet, st, add)
  local kind = TD.shot(st)
  for _, c in pairs(R.cores_in_orbit(force, planet)) do
    local n = T.shown_bolts(c, kind)
    add(c.entity, T.status(c) == "ready" and n > 0, n)
  end
end
function TD.camera_extra(force, planet, pick, ents)
  local extra = {}
  for _, c in pairs(R.cores_in_orbit(force, planet)) do
    if c.entity.valid and c.entity.surface.index == pick then
      for _, coil in pairs((R.linked_coils(c))) do extra[#extra + 1] = coil end
    end
  end
  for _, e in pairs(extra) do ents[#ents + 1] = e end
end

return T
