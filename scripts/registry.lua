-- Keeps track of the mod's buildings and their hidden helper entities.
local S = require("shared")
local U = require("scripts.util")

local R = {}

-- Names of the mod's buildings that exist in this game (some weapons can be turned off).
function R.names()
  local list = {}
  local all = { S.BOMBARDER, S.CORE, S.COIL, S.INF_CORE, S.GAZER, S.INF_GAZER, S.PREDICTOR, S.PREDICTOR_SITE, S.PREDICTOR_RAISE_SITE }
  for n in pairs(S.INF_BOMBARDERS) do all[#all + 1] = n end
  for _, n in pairs({ S.CONDENSER, S.INF_CONDENSER, S.CANNON, S.BODY, S.BODY_REPLACE }) do all[#all + 1] = n end
  for _, n in pairs(all) do if prototypes.entity[n] then list[#list + 1] = n end end
  return list
end

function R.init()
  storage.bombarders = storage.bombarders or {}
  storage.cores = storage.cores or {}
  storage.coils = storage.coils or {}
  storage.gazers = storage.gazers or {}
  -- predictors under construction (scripts/predictor.lua): unit number -> { entity, from_name,
  -- from_quality (what it was, and is again when cancelled), target (quality), stage }
  storage.sites = storage.sites or {}
end

------------------------------------------------------------------------------------------------
-- Thunderstrike coils
------------------------------------------------------------------------------------------------
function R.max_coils(core_entity)
  return S.max_coils(core_entity.quality and core_entity.quality.level or 0)
end

function R.coil_range(core_entity)
  return S.coil_range(core_entity.quality and core_entity.quality.level or 0)
end

-- Whether a coil at this offset from the core centre links: at least one tile of its body inside
-- the range square, and at least min_gap tiles clear of the core.
function R.coil_fits(dx, dy, range)
  local C = S.THUNDER
  local ax, ay = math.abs(dx), math.abs(dy)
  local far = C.core_half + range + C.coil_half - 1
  local near = C.core_half + C.min_gap + C.coil_half
  return ax <= far + 0.01 and ay <= far + 0.01 and math.max(ax, ay) >= near - 0.01
end

-- Coils of the core's force touching its range square (clear of the core).
function R.coils_in_range(core_entity)
  local C = S.THUNDER
  local p = core_entity.position
  local reach = C.core_half + R.coil_range(core_entity) + C.coil_half
  local list = {}
  for _, coil in pairs(core_entity.surface.find_entities_filtered({
    name = S.COIL, force = core_entity.force,
    area = { { p.x - reach, p.y - reach }, { p.x + reach, p.y + reach } },
  })) do
    if R.coil_fits(coil.position.x - p.x, coil.position.y - p.y, R.coil_range(core_entity)) then list[#list + 1] = coil end
  end
  return list
end

-- The coils that count for the core (c.linked, written by R.recount_coils: each coil links to one
-- core only, the first built of those in range that still has room, best coils first).
function R.linked_coils(c)
  local e = c.entity
  if not (e and e.valid) then return {} end
  local out = {}
  for _, coil in pairs(c.linked or {}) do
    if coil.valid then out[#out + 1] = coil end
  end
  return out
end

-- The core record a coil is linked to, or nil.
function R.core_of_coil(coil)
  local rec = coil and coil.valid and coil.unit_number and storage.coils[coil.unit_number]
  local c = rec and rec.core and storage.cores[rec.core]
  if c and c.entity.valid then return c end
end

-- Each coil's status line in its tooltip: linked to a core, in a core's range past its limit, or
-- no core in range (state: { [unit number] = "linked" | "over" }; written when it changes).
local COIL_STATUS = {
  linked = { "green", "iosys-gui.coil-linked" },
  over = { "yellow", "iosys-gui.coil-over" },
  none = { "red", "iosys-gui.coil-none" },
}
local function coil_status(surface, state)
  for unit, rec in pairs(storage.coils) do
    local e = rec.entity
    if e.valid and e.surface == surface then
      local key = state[unit] or "none"
      if rec.status_key ~= key then
        rec.status_key = key
        local look = COIL_STATUS[key]
        e.custom_status = { diode = defines.entity_status_diode[look[1]], label = { look[2] } }
      end
    end
  end
end

-- player: who built something just now, if anyone (passed on to R.on_coils_counted).
function R.recount_coils(surface, player)
  local state = {}
  -- the cores of the surface in the order they were built (c.seq, given by core_record; a core from
  -- before it, 0, by its unit number: a ghost rebuilt can get back the unit number of what it was)
  local cores = {}
  for unit, c in pairs(storage.cores) do
    if c.entity.valid and c.entity.surface == surface then cores[#cores + 1] = { unit = unit, seq = c.seq or 0, c = c } end
  end
  table.sort(cores, function(a, b)
    if a.seq ~= b.seq then return a.seq < b.seq end
    return a.unit < b.unit
  end)
  for _, rec in pairs(storage.coils) do
    if rec.entity.valid and rec.entity.surface == surface then rec.core = nil end
  end
  local taken = {} -- coil unit number -> true once a core has it
  for _, item in ipairs(cores) do
    local c, e = item.c, item.c.entity
    -- the coils in range no earlier core has: the best first, then the nearest (its own ring before
    -- the coils at the edge of its range)
    local free, dist = {}, {}
    local p = e.position
    for _, coil in pairs(R.coils_in_range(e)) do
      local u = coil.unit_number
      if u and not taken[u] then
        free[#free + 1] = coil
        local dx, dy = coil.position.x - p.x, coil.position.y - p.y
        dist[u] = dx * dx + dy * dy
      end
    end
    table.sort(free, function(a, b)
      local qa, qb = U.quality_mult(a), U.quality_mult(b)
      if qa ~= qb then return qa > qb end
      local da, db = dist[a.unit_number], dist[b.unit_number]
      if da ~= db then return da < db end
      return a.unit_number < b.unit_number
    end)
    local linked = {}
    if c.infinite then
      -- the test core takes the coils in range, but counts as having all its coils (or the number set
      -- in its window), of normal quality
      for _, coil in pairs(free) do linked[#linked + 1] = coil end
    else
      for i = 1, math.min(#free, R.max_coils(e)) do linked[i] = free[i] end
    end
    for _, coil in pairs(free) do
      local u = coil.unit_number
      state[u] = state[u] or "over"
    end
    for _, coil in pairs(linked) do
      local u = coil.unit_number
      taken[u] = true
      state[u] = "linked"
      if storage.coils[u] then storage.coils[u].core = item.unit end
    end
    c.linked = linked
    if c.infinite then
      local set = R.core_test(c).coils
      c.coils = set > 0 and math.min(set, R.max_coils(e)) or R.max_coils(e)
      c.coils_in_range = c.coils
      c.coil_rate = c.coils
      c.coil_bolts = S.coil_bolts(0) * c.coils
      c.coil_energy = S.coil_energy(0) * c.coils
    else
      local in_range = #free
      local rate, bolts, energy = 0, 0, 0
      for _, coil in pairs(linked) do
        local level = coil.quality.level
        rate = rate + U.quality_mult(coil)
        bolts = bolts + S.coil_bolts(level)
        energy = energy + S.coil_energy(level)
      end
      c.coils_in_range = in_range
      c.coils = #linked
      c.coil_rate = rate
      c.coil_bolts = bolts
      c.coil_energy = energy
      if R.on_coils_counted then R.on_coils_counted(c, linked, R.max_coils(e), player) end
    end
  end
  coil_status(surface, state)
end

------------------------------------------------------------------------------------------------
-- Build
------------------------------------------------------------------------------------------------
local function return_item(entity, player)
  local stack = { name = entity.name, quality = entity.quality.name, count = 1 }
  if player then
    player.mine_entity(entity, true)
    return
  end
  local platform = entity.surface.platform
  local hub = platform and platform.hub
  local inv = hub and hub.valid and hub.get_inventory(defines.inventory.hub_main)
  if inv and inv.insert(stack) > 0 then
    entity.destroy()
  else
    entity.surface.spill_item_stack({ position = entity.position, stack = stack, force = entity.force })
    entity.destroy()
  end
end

-- The numbers a test building works with (set in its window). One built before the window existed
-- gets them here: the bombarder keeps its rods in its own quality, as it had them.
function R.bombarder_test(b)
  if not b.test then
    b.test = {}
    for k, v in pairs(S.BOMBARDER_TEST) do b.test[k] = v end
    if b.entity.valid then b.test.quality = b.entity.quality.name end
  end
  return b.test
end
function R.core_test(c)
  if not c.test then
    c.test = {}
    for k, v in pairs(S.CORE_TEST) do c.test[k] = v end
  end
  return c.test
end

-- Keeps a test bombarder's slot full of its rod (in the quality set in its window).
function R.refill(b)
  if not b.infinite then return end
  local e = b.entity
  local inv = e.valid and e.get_inventory(defines.inventory.turret_ammo)
  if not inv then return end
  local quality = R.bombarder_test(b).quality
  if not prototypes.quality[quality] then quality = "normal" end
  local stack = { name = b.infinite, quality = quality, count = prototypes.item[b.infinite].stack_size }
  local have = inv.get_item_count({ name = b.infinite, quality = quality })
  if have < stack.count then
    if not inv.is_empty() and have == 0 then inv.clear() end
    stack.count = stack.count - have
    inv.insert(stack)
  end
end

function R.on_bombarder_built(entity)
  local b = { entity = entity, cooldown_until = 0, infinite = S.INF_BOMBARDERS[entity.name] }
  if b.infinite then
    b.test = {}
    for k, v in pairs(S.BOMBARDER_TEST) do b.test[k] = v end
  end
  storage.bombarders[entity.unit_number] = b
  R.refill(b)
  if R.on_bombarder_created then R.on_bombarder_created(b) end
end

-- A new core record.
local function core_record(entity)
  -- seq: the order cores were built in (each coil links to the first built of the cores reaching it)
  storage.core_seq = (storage.core_seq or 0) + 1
  local c = { entity = entity, charge = 0, coils = 0, coils_in_range = 0, infinite = entity.name == S.INF_CORE or nil,
    seq = storage.core_seq }
  storage.cores[entity.unit_number] = c
  return c
end

-- (any number of cores on a platform: each coil links to one of them only, R.recount_coils)
function R.on_core_built(entity, player)
  local c = core_record(entity)
  R.recount_coils(entity.surface, player)
  if R.on_core_created then R.on_core_created(c) end
  -- the coils it took light up with arcs from it, in the order of its discharge
  if R.on_core_linked and (c.linked or {})[1] then R.on_core_linked(c) end
  -- (at the cursor, only while no coil is linked to it)
  if player and not c.infinite and (c.coils or 0) == 0 then
    player.create_local_flying_text({ text = { "iosys-msg.core-needs-coils", R.coil_range(entity) }, create_at_cursor = true })
  end
end

function R.on_coil_built(entity, player)
  storage.coils[entity.unit_number] = { entity = entity }
  R.recount_coils(entity.surface, player)
  -- an arc to the core it linked to
  local c = R.core_of_coil(entity)
  if c and R.on_coil_linked then R.on_coil_linked(entity, c) end
end

-- The gazer's hidden consumer (its power draw), made again if it went missing.
function R.gazer_power(g)
  if g.infinite then return nil end -- the test gazer draws nothing
  if g.power and g.power.valid then return g.power end
  local e = g.entity
  local name = e.name == S.PREDICTOR and S.PREDICTOR_POWER or S.GAZER_POWER
  local p = e.surface.create_entity({ name = name, position = e.position, force = e.force, create_build_effect_smoke = false })
  if p then
    p.destructible = false
    p.operable = false
  end
  g.power = p
  g.usage = nil -- written again by the next update
  return p
end

-- One per platform.
local function gazer_record(entity)
  local g = { entity = entity }
  if entity.name == S.INF_GAZER then
    -- the test gazer: its own numbers, changed in its window
    g.infinite = true
    g.test = {}
    for k, v in pairs(S.GAZER_TEST) do g.test[k] = v end
  end
  storage.gazers[entity.unit_number] = g
  R.gazer_power(g)
  if R.on_gazer_created then R.on_gazer_created(g) end
  return g
end
R.gazer_record = gazer_record

-- Forgets a gazer whose entity is about to be replaced (by a construction site, or back).
function R.drop_gazer(unit)
  local g = storage.gazers[unit]
  if not g then return end
  if g.power and g.power.valid then g.power.destroy() end
  if g.alt_text and g.alt_text.valid then g.alt_text.destroy() end
  storage.gazers[unit] = nil
end

function R.on_gazer_built(entity, player)
  for _, g in pairs(storage.gazers) do
    if g.entity.valid and g.entity.surface == entity.surface and g.entity ~= entity then
      local msg = { "iosys-msg.gazer-limit" }
      if player then player.create_local_flying_text({ text = msg, create_at_cursor = true }) else entity.force.print(msg) end
      return_item(entity, player)
      return
    end
  end
  -- a predictor under construction there counts as the platform's one
  for _, site in pairs(storage.sites or {}) do
    if site.entity.valid and site.entity.surface == entity.surface then
      local msg = { "iosys-msg.gazer-limit" }
      if player then player.create_local_flying_text({ text = msg, create_at_cursor = true }) else entity.force.print(msg) end
      return_item(entity, player)
      return
    end
  end
  gazer_record(entity)
end

-- ev (optional): the build event (C.H.E.L.I.O.S.: the condenser item used, its spoilage).
function R.on_built(entity, player, ev)
  R.forget_orbits()
  if not (entity and entity.valid) then return end
  local name = entity.name
  if S.is_bombarder(name) then R.on_bombarder_built(entity)
  elseif S.is_core(name) then R.on_core_built(entity, player)
  elseif name == S.COIL then R.on_coil_built(entity, player)
  elseif S.is_gazer(name) then R.on_gazer_built(entity, player)
  elseif S.is_condenser(name) or name == S.CANNON or S.is_condenser_site(name) then
    if R.on_chelios_built then R.on_chelios_built(entity, player, return_item, ev) end
  elseif S.is_predictor_site(name) then
    -- (made by a script that raised the event; the mod's own sites are recorded where they are made)
    if not storage.sites[entity.unit_number] and R.on_site_found then R.on_site_found(entity) end
  end
end

------------------------------------------------------------------------------------------------
-- Removal
------------------------------------------------------------------------------------------------
local function destroy(e) if e and e.valid then e.destroy() end end

-- buffer: what the one who mined it gets (nil when it died or was removed by a script).
function R.on_removed(entity, buffer)
  R.forget_orbits()
  if not (entity and entity.valid) then return end
  local unit = entity.unit_number
  local name = entity.name
  if S.is_bombarder(name) then
    local b = storage.bombarders[unit]
    if b then destroy(b.power); destroy(b.signal); destroy(b.alt_text) end
    storage.bombarders[unit] = nil
  elseif S.is_core(name) then
    local c = storage.cores[unit]
    if c then destroy(c.port); destroy(c.alt_text); destroy(c.alt_top) end
    storage.cores[unit] = nil
    -- (its coils: to another core in reach, after it is gone)
    storage.recount_surfaces = storage.recount_surfaces or {}
    storage.recount_surfaces[entity.surface.index] = true
  elseif S.is_gazer(name) then
    local g = storage.gazers[unit]
    if g then destroy(g.power); destroy(g.alt_text) end
    storage.gazers[unit] = nil
    -- (the test gazer never touched the radars)
    if name ~= S.INF_GAZER and R.on_gazer_removed then R.on_gazer_removed(entity) end
  elseif S.is_predictor_site(name) then
    if R.on_site_removed then R.on_site_removed(entity, buffer) end
    storage.sites[unit] = nil
    if R.on_gazer_removed then R.on_gazer_removed(entity) end
  elseif S.is_condenser(name) or name == S.CANNON or S.is_condenser_site(name) then
    if R.on_chelios_removed then R.on_chelios_removed(entity, buffer) end
  elseif name == S.COIL then
    storage.coils[unit] = nil
    local surface = entity.surface
    -- recount after the entity is gone
    storage.recount_surfaces = storage.recount_surfaces or {}
    storage.recount_surfaces[surface.index] = true
  end
end

function R.process_deferred()
  if not storage.recount_surfaces then return end
  for index in pairs(storage.recount_surfaces) do
    local surface = game.surfaces[index]
    if surface then R.recount_coils(surface) end
  end
  storage.recount_surfaces = nil
end

function R.cleanup()
  R.forget_orbits()
  for unit, b in pairs(storage.bombarders) do
    if not b.entity.valid then destroy(b.power); destroy(b.signal); destroy(b.alt_text); storage.bombarders[unit] = nil end
  end
  for unit, c in pairs(storage.cores) do
    if not c.entity.valid then destroy(c.port); destroy(c.alt_text); destroy(c.alt_top); storage.cores[unit] = nil end
  end
  for unit, c in pairs(storage.coils) do
    if not c.entity.valid then storage.coils[unit] = nil end
  end
  for unit, g in pairs(storage.gazers) do
    if not g.entity.valid then destroy(g.power); destroy(g.alt_text); storage.gazers[unit] = nil end
  end
  for unit, site in pairs(storage.sites or {}) do
    if not site.entity.valid then storage.sites[unit] = nil end
  end
end

-- Rebuilds the registry from the map (used on configuration change).
function R.rescan()
  R.forget_orbits()
  for _, surface in pairs(game.surfaces) do
    if surface.platform then
      local names = {}
      for _, n in pairs(R.names()) do names[#names + 1] = n end
      for _, e in pairs(next(names) and surface.find_entities_filtered({ name = names }) or {}) do
        local unit = e.unit_number
        if S.is_bombarder(e.name) and not storage.bombarders[unit] then R.on_bombarder_built(e)
        elseif S.is_core(e.name) and not storage.cores[unit] then
          -- (also a core of a save from before 2.2.0: an accumulator then, which the game built again
          -- as the turret it is now, a new building with none of its record)
          local c = core_record(e)
          if R.on_core_created then R.on_core_created(c) end
        elseif e.name == S.COIL and not storage.coils[unit] then storage.coils[unit] = { entity = e }
        elseif S.is_gazer(e.name) and not storage.gazers[unit] then gazer_record(e)
        elseif S.is_predictor_site(e.name) and not storage.sites[unit] and R.on_site_found then R.on_site_found(e)
        end
      end
      R.recount_coils(surface)
    end
  end
end

------------------------------------------------------------------------------------------------
-- Queries
------------------------------------------------------------------------------------------------
-- The weapons over a planet are looked up many times in one tick (HUD, preview, orders), so the
-- lists are kept for the rest of the tick. They are only read, never changed, by the callers, and
-- every entity is checked again before it is used. Building or removing a weapon empties the cache.
-- (Not in storage: it starts empty on every tick, the same for every player in multiplayer.)
local orbit_cache = { tick = -1 }
function R.forget_orbits() orbit_cache = { tick = -1 } end

local function in_orbit(records, kind, force, planet)
  if orbit_cache.tick ~= game.tick then orbit_cache = { tick = game.tick } end
  local key = kind .. ":" .. force.index .. ":" .. tostring(planet)
  local list = orbit_cache[key]
  if list then return list end
  list = {}
  for _, r in pairs(records) do
    local e = r.entity
    if e.valid and e.force == force and U.orbit_planet(e.surface) == planet then list[#list + 1] = r end
  end
  orbit_cache[key] = list
  return list
end

function R.bombarders_in_orbit(force, planet)
  local list = in_orbit(storage.bombarders, "b", force, planet)
  -- drop entries whose building went away earlier in this tick
  for i = #list, 1, -1 do if not list[i].entity.valid then table.remove(list, i) end end
  return list
end

function R.cores_in_orbit(force, planet)
  local list = in_orbit(storage.cores, "c", force, planet)
  for i = #list, 1, -1 do if not list[i].entity.valid then table.remove(list, i) end end
  return list
end

-- The gazers over a planet (one per platform), oldest first.
function R.gazers_in_orbit(force, planet)
  local list = in_orbit(storage.gazers, "g", force, planet)
  for i = #list, 1, -1 do if not list[i].entity.valid then table.remove(list, i) end end
  if not list.sorted then
    table.sort(list, function(a, b) return a.entity.unit_number < b.entity.unit_number end)
    list.sorted = true
  end
  return list
end

return R
