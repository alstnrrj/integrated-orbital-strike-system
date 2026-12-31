-- Custom events and the remote interface for other mods.
local S = require("shared")
local U = require("scripts.util")
local O = require("scripts.orders")
local W = require("scripts.weapons")
local K = require("scripts.kinetic")
local T = require("scripts.thunder")
local BM = require("scripts.beam")
local SL = require("scripts.slinger")

local RM = {}

RM.events = {
  on_strike_ordered = script.generate_event_name(),
  on_strike_fired = script.generate_event_name(),
  on_strike_impact = script.generate_event_name(),
  -- C.H.E.L.I.O.S.: an order's beams fire for the first time, and the order is over (scripts/beam.lua)
  on_beam_started = script.generate_event_name(),
  on_beam_stopped = script.generate_event_name(),
}

local function strike_data(s)
  return {
    weapon = s.kind,
    -- (a rod's item name; a thunderstrike's kind, "blue" or "red")
    ammo = s.ammo or s.color,
    quality = s.quality,
    surface_index = s.surface_index,
    position = s.position,
    force_index = s.force_index,
    impact_tick = s.impact_tick,
    blocked = s.blocked,
    order_id = s.order_id,
    scripted = s.scripted, -- (true: another mod's, with no building; spawn_strike below)
  }
end

function RM.raise_ordered(order)
  script.raise_event(RM.events.on_strike_ordered, {
    order_id = order.id, force_index = order.force_index, planet = order.planet, surface_index = order.surface_index,
    weapon = order.weapon, ammo = order.ammo or order.color, quality = order.quality, targets = order.targets,
    player_index = order.player_index, mode = order.mode,
  })
end
function RM.raise_fired(s) script.raise_event(RM.events.on_strike_fired, strike_data(s)) end
function RM.raise_impact(s) script.raise_event(RM.events.on_strike_impact, strike_data(s)) end
-- (info: BM.api_info, the same fields in both)
function RM.raise_beam_started(info) script.raise_event(RM.events.on_beam_started, info) end
function RM.raise_beam_stopped(info) script.raise_event(RM.events.on_beam_stopped, info) end

-- (a name, an index, or the object itself; nil for anything else)
local function resolve(list, class, v)
  local t = type(v)
  if t == "string" or t == "number" then return list[v] end
  if t == "userdata" and v.object_name == class and v.valid then return v end
  return nil
end
local function resolve_force(f) return resolve(game.forces, "LuaForce", f) end
local function resolve_surface(s) return resolve(game.surfaces, "LuaSurface", s) end
-- A position ({ x =, y = } or { x, y }) as { x =, y = }; nil when it is none.
local function resolve_position(p)
  if type(p) ~= "table" then return nil end
  local x, y = p.x or p[1], p.y or p[2]
  if type(x) ~= "number" or type(y) ~= "number" then return nil end
  return { x = x, y = y }
end
local function resolve_area(a)
  if type(a) ~= "table" then return nil end
  local p, q = resolve_position(a.left_top or a[1]), resolve_position(a.right_bottom or a[2])
  if not (p and q) then return nil end
  return { left_top = { x = math.min(p.x, q.x), y = math.min(p.y, q.y) },
    right_bottom = { x = math.max(p.x, q.x), y = math.max(p.y, q.y) } }
end

remote.add_interface("integrated-orbital-strike-system", {
  get_event_ids = function() return RM.events end,

  -- params: force, surface, position or area, weapon ("kinetic"/"thunder"), ammo, quality, mode ("enemy"/"full")
  -- returns order_id or nil, error string
  order_strike = function(params)
    if type(params) ~= "table" then return nil, "params required" end
    local force = resolve_force(params.force)
    local surface = resolve_surface(params.surface)
    if not (force and surface) then return nil, "invalid force or surface" end
    local planet = U.surface_planet(surface)
    if not planet then return nil, "not a planet surface" end
    local weapon = params.weapon or "kinetic"
    local def = W.get(weapon)
    if not (def and def.kind == "strike") then return nil, "unknown weapon" end
    local ammo = params.ammo or S.AMMO_ORDER[1]
    if def.valid_shot and not def.valid_shot(ammo) then return nil, "unknown ammo" end
    if params.quality ~= nil and not (type(params.quality) == "string" and prototypes.quality[params.quality]) then
      return nil, "unknown quality"
    end
    local targets
    if params.area then
      local area = resolve_area(params.area)
      if not area then return nil, "invalid area" end
      -- areas from other mods are cut down to S.MAX_AREA tiles a side (no player to tell)
      targets = O.plan(force, surface, area, weapon, ammo, params.mode or "enemy", nil, { max_side = S.MAX_AREA })
    elseif params.position then
      local p = resolve_position(params.position)
      if not p then return nil, "invalid position" end
      targets = { p }
      -- (ground never made: nothing lands there)
      if not U.generated(surface, targets[1]) then return nil, "not generated" end
    else
      return nil, "position or area required"
    end
    local order, _, err = O.create(force, nil, surface, planet, weapon, ammo, params.quality, targets, params.mode or "single")
    if not order then return nil, err end
    return order.id
  end,

  -- One strike with none of the force's buildings, rods or power: another mod's own strike.
  -- params: force, surface (a planet's), position, weapon ("kinetic"/"thunder"), ammo (a rod's item
  --   name; "blue"/"red"), damage_multiplier (against a rod of normal quality / a bolt of a core with
  --   no coils; the force's damage research counts on top)
  -- returns the tick it lands, or nil, error string
  spawn_strike = function(params)
    if type(params) ~= "table" then return nil, "params required" end
    local force = resolve_force(params.force)
    local surface = resolve_surface(params.surface)
    if not (force and surface) then return nil, "invalid force or surface" end
    if not U.surface_planet(surface) then return nil, "not a planet surface" end
    local pos = resolve_position(params.position)
    if not pos then return nil, "position required" end
    local mult = params.damage_multiplier
    if mult == nil then mult = 1 end
    if type(mult) ~= "number" or mult < 0 then return nil, "invalid damage_multiplier" end
    local weapon = params.weapon or "kinetic"
    -- (ground never made: nothing lands there)
    if not U.generated(surface, pos) then return nil, "not generated" end
    if weapon == "kinetic" then
      -- (the weapon turned off in the startup settings: its rods are gone)
      local ammo = params.ammo or S.AMMO_ORDER[1]
      if not S.AMMO[ammo] then return nil, "unknown ammo" end
      if not prototypes.item[ammo] then return nil, "unknown weapon" end
      return K.spawn(force, surface, pos, ammo, mult).impact_tick
    elseif weapon == "thunder" then
      local kind = params.ammo or "blue"
      if kind ~= "blue" and kind ~= "red" then return nil, "unknown ammo" end
      if not prototypes.entity[S.CORE] then return nil, "unknown weapon" end
      return T.spawn(force, surface, pos, kind, mult).impact_tick
    end
    return nil, "unknown weapon"
  end,

  -- The C.H.E.L.I.O.S. orders of the force whose beams have fired over the planet and are not over:
  -- { beam_id, force_index, surface_index, planet, mode, auto, player_index, position, area,
  --   resting, beams = { { position, radius } ... } } each
  get_beams = function(force, planet)
    force = resolve_force(force)
    if not force then return nil end
    return BM.api_list(force.index, planet)
  end,

  -- For tests (the Asteroid Slinger): the dock of the grappler catches an asteroid there and then, as
  -- from a roll. asteroid: "big-metallic" or its full name; nil: a metallic one of the dock's size.
  -- returns the asteroid's name, or nil, why ("off", "no-grappler", "no-dock", "unknown", "too-big", "busy")
  slinger_catch = function(grappler, asteroid)
    if not SL.on() then return nil, "off" end
    return SL.test_catch(grappler, type(asteroid) == "string" and asteroid or nil)
  end,

  -- returns { kinetic_ready = n, thunder_ready = n, queued = n }
  get_status = function(force, planet)
    force = resolve_force(force)
    if not force then return nil end
    local queued = 0
    for _, o in pairs(O.orders(force.index, planet)) do queued = queued + (#o.targets - o.next + 1) end
    return {
      kinetic_ready = K.ready_count(force, planet, nil, nil),
      thunder_ready = T.ready_count(force, planet),
      queued = queued,
    }
  end,
})

return RM
