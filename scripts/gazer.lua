-- Orbital planet gazer (2.0.0): lights up chunks of the planet below for a while.
--
-- Every gazer in an orbit adds the gaze power of the radars on its own platform (the vanilla beacon
-- formula, S.gazer_platform_power): that is the most gaze power it can hold. Lighting a chunk
-- ("exploration coverage", the vanilla radar's word for its far, passing sight) takes one gaze
-- power, which comes back at a speed set by the gazer's quality. How long the chunks stay in sight
-- is the sum of what each gazer in the orbit adds (by its quality), 120 s at most.
-- The radars of a gazer's platform run only as far as its gaze power is in use; the rest wait.
-- A lit chunk gets a hidden radar (S.GAZER_MARKER) that gives live sight of it, so enemy-only
-- strikes find the enemies there too; the map keeps what was seen after it is removed.
-- Chunks not made yet are asked for a few at a time, nearest to the centre first, and lit as soon
-- as they are made.
local S = require("shared")
local U = require("scripts.util")
local R = require("scripts.registry")
local AC = require("scripts.achievements")

local G = {}
local C = S.GAZER_CFG
local GIVE_UP = 3600 -- ticks: chunks still not made by then are left out

function G.init()
  storage.radar_version = storage.radar_version or {} -- surface index -> bumped when a radar there is built or goes
  storage.gazer_lit = storage.gazer_lit or {}
  storage.next_lit_id = storage.next_lit_id or 1
end

------------------------------------------------------------------------------------------------
-- The gazer's power draw
------------------------------------------------------------------------------------------------
-- Watts the gazer draws: always the same (it takes no modules); the predictor draws more.
function G.usage(g)
  if g.entity.name == S.PREDICTOR then return S.PREDICTOR_CFG.usage end
  return C.usage
end

-- The quality level a gazer works at: its own, and the predictor as one some levels higher.
function G.level(e)
  local level = e.quality and e.quality.level or 0
  if e.name == S.PREDICTOR then level = level + S.PREDICTOR_CFG.levels end
  return level
end

-- Writes the draw to the hidden consumer when it changed (every half second, from control.lua).
function G.update_power(g)
  local p = R.gazer_power(g)
  if not p then return end
  local u = G.usage(g)
  if g.usage ~= u then
    g.usage = u
    p.power_usage = u / 60
    p.electric_buffer_size = u / 60
  end
end

-- Whether the gazer gets (at least half of) its power.
function G.powered(g)
  local p = g.power
  if not (p and p.valid) then return false end
  if not g.usage then return p.energy > 0 end
  return p.energy >= g.usage / 60 * 0.5
end

------------------------------------------------------------------------------------------------
-- A gazer and the radars of its platform
------------------------------------------------------------------------------------------------
local function live_radius(e)
  return e.prototype.get_max_distance_of_nearby_sector_revealed(e.quality) or 0
end

-- A radar was built or went on this surface: the gazers there look for their radars again at their
-- next update, and on a planet the automatic strikes at what is in sight (once, however many came
-- or went at once).
function G.radars_changed(surface)
  if not surface then return end
  local v = storage.radar_version
  v[surface.index] = (v[surface.index] or 0) + 1
end

-- A radar with a red or green wire someone put on it (not the hidden radar-to-radar ones): it is
-- used for signals, which a waiting radar no longer passes on (its radar link is cut), so it never waits.
local function wired(e)
  local ids = defines.wire_connector_id
  for _, id in ipairs({ ids.circuit_red, ids.circuit_green }) do
    local c = e.get_wire_connector(id, false)
    if c then
      for _, w in pairs(c.real_connections) do
        if w.origin ~= defines.wire_origin.radars then return true end
      end
    end
  end
  return false
end
G.wired = wired

-- The platform's radars with live sight, best first (the gazer switches them on and off itself,
-- so they count whether they are running or not). Kept with the gazer (g.radar_list) and looked for
-- again only when a radar was built or went there (G.radars_changed), one on the list is gone, or
-- every RADAR_RESCAN ticks (in case another mod made or removed one, or a wire was put on or taken
-- off, without telling).
local RADAR_RESCAN = 600
local function platform_radars(g, tick)
  local e = g.entity
  local version = storage.radar_version and storage.radar_version[e.surface.index] or 0
  local kept = g.radar_list
  if kept and g.radar_version == version and tick and tick < (g.radar_scan or 0) + RADAR_RESCAN then
    local whole = true
    for i = 1, #kept do
      if not kept[i].entity.valid then whole = false; break end
    end
    if whole then return kept end
  end
  local list = {}
  for _, r in pairs(e.surface.find_entities_filtered({ type = "radar", force = e.force })) do
    local rad = live_radius(r)
    if rad > 0 then list[#list + 1] = { entity = r, radius = rad, wired = wired(r) } end
  end
  table.sort(list, function(a, b)
    if a.radius ~= b.radius then return a.radius > b.radius end
    return (a.entity.unit_number or 0) < (b.entity.unit_number or 0)
  end)
  g.radar_list, g.radar_version, g.radar_scan = list, version, tick
  return list
end

-- Runs only as many of the radars as give the gaze power in use (the best ones first); the rest
-- wait, drawing no power. A radar with a wire on it (r.wired) always runs.
local function switch_radars(list, running)
  -- (preparing for the mod's removal: every radar runs, none is left off)
  if U.setting(S.UNINSTALL) == true then running = #list end
  for i, r in ipairs(list) do
    local e = r.entity
    local on = i <= running or r.wired
    -- (LuaEntity.active can only be read; disabled_by_script is the one a script writes)
    if e.disabled_by_script ~= (not on) then
      e.disabled_by_script = not on
      e.custom_status = (not on) and { diode = defines.entity_status_diode.yellow, label = { "iosys-status.radar-waiting" } } or nil
    end
  end
end

-- Every radar of the platform waits (a predictor is under construction there: nothing uses them),
-- but those with a wire on them.
function G.hold_radars(surface, force)
  local list = {}
  for _, r in pairs(surface.find_entities_filtered({ type = "radar", force = force })) do
    if live_radius(r) > 0 then list[#list + 1] = { entity = r, wired = wired(r) } end
  end
  switch_radars(list, 0)
end

-- Every radar of the platform runs again (the gazer is gone).
function G.release_radars(surface, force)
  for _, r in pairs(surface.find_entities_filtered({ type = "radar", force = force })) do
    if r.disabled_by_script then
      r.disabled_by_script = false
      r.custom_status = nil
    end
  end
end

-- Every radar on every platform that L.U.M.E.N. keeps waiting runs again (preparing for the mod's
-- removal; radars another mod turned off stay so).
function G.release_all_radars()
  for _, surface in pairs(game.surfaces) do
    if surface.platform then
      for _, r in pairs(surface.find_entities_filtered({ type = "radar" })) do
        local st = r.custom_status
        local label = st and st.label
        if r.disabled_by_script and type(label) == "table" and label[1] == "iosys-status.radar-waiting" then
          r.disabled_by_script = false
          r.custom_status = nil
        end
      end
    end
  end
end

-- "Gaze ∞ · 100 at a time" / "Gaze 40 / 100": what the test gazer holds.
function G.test_text(g)
  local t = g.test
  local most = math.floor((g.max or t.cap) + 1e-6)
  if t.infinite then return { "iosys-gui.gazer-test-inf", most } end
  return { "iosys-gui.gazer-test-status", math.floor((g.gaze or 0) + 1e-6), most }
end

-- A number for a chunk position (a table key without making a string).
function G.chunk_key(x, y) return (x + 40000) * 100000 + (y + 40000) end

-- The share of its most gaze power a gazer has for exploring: the chunks kept in sight all the
-- time (continuous coverage, scripts/gazer_zones.lua) hold the rest, shared out between the gazers
-- of the orbit by how much each can hold.
local function kept_share(g)
  local e = g.entity
  local planet = U.orbit_planet(e.surface)
  if not planet then return 1 end
  local held = storage.gazer_held and storage.gazer_held[e.force.index .. ":" .. planet] or 0
  if held <= 0 then return 1 end
  local cap = 0
  for _, o in ipairs(R.gazers_in_orbit(e.force, planet)) do
    if o.on then cap = cap + (o.cap or 0) end
  end
  if cap <= 0 then return 0 end
  return math.max(0, 1 - held / cap)
end

-- What is kept on the gazer between updates: g.cap (most gaze power, from its platform's radars),
-- g.max (what is left of that for exploring: continuous coverage holds the rest), g.gaze (what it
-- has now, up to g.max), g.radars, g.running (radars switched on), g.on (it has power).
-- Every half second (from control.lua): the power draw, the radars, the gaze power coming back,
-- and the status line in the gazer's tooltip.
function G.update(g, tick)
  local e = g.entity
  if g.infinite then
    -- the test gazer: no radars or power; its numbers come from its window (g.test)
    local t = g.test
    g.on, g.radars, g.running, g.cap = true, 0, 0, t.cap
    local dt = math.min(60, math.max(0, tick - (g.updated or tick)))
    g.updated = tick
    g.max = t.cap * kept_share(g)
    g.gaze = t.infinite and g.max or math.min(g.max, (g.gaze or 0) + t.recover * dt / 60)
    local now = math.floor(g.gaze + 1e-6)
    local key = "test/" .. tostring(t.infinite) .. "/" .. now .. "/" .. math.floor(g.max + 1e-6)
    if g.status_key ~= key then
      g.status_key = key
      e.custom_status = { diode = defines.entity_status_diode.green, label = { "", { "iosys-gui.state-ready" }, " · ", G.test_text(g) } }
    end
    return
  end
  G.update_power(g)
  local level = G.level(e)
  local list = platform_radars(g, tick)
  local radii = {}
  for i, r in ipairs(list) do radii[i] = r.radius end
  local on = G.powered(g)
  g.on = on
  g.radars = #list
  g.cap = S.gazer_platform_power(radii, level)
  g.gaze = g.gaze or 0
  local dt = math.min(60, math.max(0, tick - (g.updated or tick)))
  g.updated = tick
  if on then g.gaze = g.gaze + S.gazer_recover(level) * dt / 60 end
  g.max = g.cap * kept_share(g)
  if g.gaze > g.max then g.gaze = g.max end
  -- the radars that give what is in use (what continuous coverage holds is in use all the time)
  g.running = S.gazer_radars_for(radii, level, g.cap - g.gaze)
  switch_radars(list, g.running)
  -- the status line of the gazer (instead of the beacon's "no modules")
  local key, status
  if not U.orbit_planet(e.surface) then key, status = "moving", { diode = defines.entity_status_diode.red, label = { "iosys-gui.state-moving" } }
  elseif not on then key, status = "no-power", { diode = defines.entity_status_diode.red, label = { "iosys-msg.gazer-no-power" } }
  elseif g.radars == 0 then key, status = "no-radar", { diode = defines.entity_status_diode.red, label = { "iosys-msg.gazer-no-radar" } }
  else
    -- (the state only, as the other buildings: the numbers are in its tooltip and info window)
    key, status = "ready", { diode = defines.entity_status_diode.green, label = { "iosys-gui.state-ready" } }
  end
  if g.status_key ~= key then
    g.status_key = key
    e.custom_status = status
  end
end

------------------------------------------------------------------------------------------------
-- The system over a planet
------------------------------------------------------------------------------------------------
-- Kept for the rest of the tick only (several players' HUDs and the window ask in one tick; the
-- same for everyone in multiplayer, as nothing outlives the tick).
local cache = { tick = -1 }

-- { gazers, cap (most gaze power of the gazers), held (what continuous coverage holds of it),
-- total (the rest: what the screens show as the most), free (gaze power to use now), ticks (how
-- long exploration coverage lasts) }, or nil and why not ("no-gazer", "no-power", "no-radar") and
-- what there is.
function G.system(force, planet)
  if cache.tick ~= game.tick then cache = { tick = game.tick } end
  local key = force.index .. ":" .. tostring(planet)
  local s = cache[key]
  if s == nil then
    s = { gazers = {}, cap = 0, held = 0, total = 0, free = 0, ticks = 0, recover = 0 }
    local cap, gaze, on = 0, 0, 0
    for _, g in ipairs(planet and R.gazers_in_orbit(force, planet) or {}) do
      s.gazers[#s.gazers + 1] = g
      if g.on then
        on = on + 1
        cap = cap + (g.cap or 0)
        gaze = gaze + (g.gaze or 0)
        if g.infinite then
          s.ticks = s.ticks + g.test.seconds * 60
          if g.test.infinite then s.recover_inf = true else s.recover = s.recover + (g.test.recover or 0) end
        else
          local level = G.level(g.entity)
          s.ticks = s.ticks + S.gazer_flash_ticks(level)
          s.recover = s.recover + S.gazer_recover(level)
        end
      end
    end
    s.cap = math.floor(cap + 1e-6)
    s.held = planet and storage.gazer_held and storage.gazer_held[force.index .. ":" .. planet] or 0
    s.total = math.max(0, s.cap - s.held)
    s.free = math.min(math.floor(gaze + 1e-6), s.total)
    s.ticks = math.min(s.ticks, C.flash_max_seconds * 60)
    if #s.gazers == 0 then s.reason = "no-gazer"
    elseif on == 0 then s.reason = "no-power"
    elseif s.cap <= 0 then s.reason = "no-radar"
    end
    cache[key] = s
  end
  if s.reason then return nil, s.reason, s end
  return s
end

function G.forget() cache = { tick = -1 } end

-- Whether L.U.M.E.N. lights where the force strikes (one checkbox for the whole force, in the
-- status window's recon tab): the beams' ground, where its rods and bolts land, the enemies the
-- automatic strikes chase and those their shots follow. On unless turned off.
--   storage.gazer_light_off[force index] = true when off
function G.light_on(force)
  return not (storage.gazer_light_off and storage.gazer_light_off[force.index])
end

function G.set_light(force, on)
  storage.gazer_light_off = storage.gazer_light_off or {}
  storage.gazer_light_off[force.index] = (not on) or nil
end

-- The most gaze power the working gazers over a planet can hold together.
function G.capacity(force, planet)
  local cap = 0
  for _, g in ipairs(R.gazers_in_orbit(force, planet)) do
    if g.on then cap = cap + (g.cap or 0) end
  end
  return cap
end

-- Takes gaze power from the gazers over a planet, the fullest first.
function G.spend(force, planet, n)
  local list = {}
  for _, g in ipairs(R.gazers_in_orbit(force, planet)) do
    if g.on and (g.gaze or 0) > 0 then list[#list + 1] = g end
  end
  table.sort(list, function(a, b)
    if a.gaze ~= b.gaze then return a.gaze > b.gaze end
    return a.entity.unit_number < b.entity.unit_number
  end)
  for _, g in ipairs(list) do
    if n <= 0 then break end
    local take = math.min(g.gaze, n)
    -- (a test gazer set to "never goes down" gives without losing any)
    if not (g.infinite and g.test.infinite) then g.gaze = g.gaze - take end
    n = n - take
  end
  G.forget()
end

------------------------------------------------------------------------------------------------
-- Which chunks an order lights
------------------------------------------------------------------------------------------------
-- The chunks an area covers ({ x, y } chunk positions), the centre of the area, and the chunk box.
-- The chunk box an area covers and the centre of the area (no list of the chunks: the preview
-- asks this for every step of a drag, however large).
function G.area_box(area)
  local lt, rb = area.left_top, area.right_bottom
  local x1, y1 = math.floor(lt.x / 32), math.floor(lt.y / 32)
  local x2, y2 = math.floor((rb.x - 0.001) / 32), math.floor((rb.y - 0.001) / 32)
  if x2 < x1 then x2 = x1 end
  if y2 < y1 then y2 = y1 end
  return { x1 = x1, y1 = y1, x2 = x2, y2 = y2 }, { x = (lt.x + rb.x) / 2, y = (lt.y + rb.y) / 2 }
end

function G.chunks_in(area)
  local lt, rb = area.left_top, area.right_bottom
  local x1, y1 = math.floor(lt.x / 32), math.floor(lt.y / 32)
  local x2, y2 = math.floor((rb.x - 0.001) / 32), math.floor((rb.y - 0.001) / 32)
  if x2 < x1 then x2 = x1 end
  if y2 < y1 then y2 = y1 end
  local list = {}
  for x = x1, x2 do
    for y = y1, y2 do list[#list + 1] = { x = x, y = y } end
  end
  return list, { x = (lt.x + rb.x) / 2, y = (lt.y + rb.y) / 2 }, { x1 = x1, y1 = y1, x2 = x2, y2 = y2 }
end

-- The chunk box an order covers: the area's chunks, and at least 3 each way (a click: 3 x 3). A
-- side that is too short grows evenly around the area (an odd chunk goes to the right or below).
function G.order_box(area)
  local box, center = G.area_box(area)
  local function widen(a, b)
    local add = C.flash_min - (b - a + 1)
    if add <= 0 then return a, b end
    local before = math.floor(add / 2)
    return a - before, b + (add - before)
  end
  local x1, x2 = widen(box.x1, box.x2)
  local y1, y2 = widen(box.y1, box.y2)
  return { x1 = x1, y1 = y1, x2 = x2, y2 = y2 }, center
end

-- States of a chunk in a plan.
G.LIGHT, G.SHORT = 2, 3

-- What an order over the box would do: { box, w, total, lit (chunks it lights: all of them, or
-- none), short (chunks it cannot light), light (the chunks it lights, { x, y } each), ticks }, and
-- a message when it lights nothing.
-- An order lights all of its box or nothing: every chunk takes one gaze power, and when there is
-- not enough the order is refused (as painting a zone is). ordered: plan.light nearest to the
-- centre first (for the order itself: ground not made yet is made in that order).
function G.plan(force, surface, planet, box, center, ordered)
  local x1, y1, x2, y2 = box.x1, box.y1, box.x2, box.y2
  local w, h = x2 - x1 + 1, y2 - y1 + 1
  local plan = { box = box, w = w, total = w * h, lit = 0, short = 0, light = {} }
  local s, reason = G.system(force, planet)
  if not s then return plan, { "iosys-msg.gazer-" .. reason } end
  plan.ticks = s.ticks
  if s.free < plan.total then
    plan.short = plan.total
    return plan, { "iosys-msg.gazer-no-free", plan.total, s.free }
  end
  plan.lit = plan.total
  if ordered then
    local light = plan.light
    for x = x1, x2 do
      for y = y1, y2 do light[#light + 1] = { x = x, y = y } end
    end
    local cx, cy = center.x / 32 - 0.5, center.y / 32 - 0.5
    table.sort(light, function(a, b)
      local da, db = (a.x - cx) ^ 2 + (a.y - cy) ^ 2, (b.x - cx) ^ 2 + (b.y - cy) ^ 2
      if da ~= db then return da < db end
      if a.x ~= b.x then return a.x < b.x end
      return a.y < b.y
    end)
  end
  return plan
end

-- The state of a chunk in a plan: G.LIGHT, G.SHORT, or nil outside its box.
function G.plan_state(plan, x, y)
  local box = plan.box
  if x < box.x1 or x > box.x2 or y < box.y1 or y > box.y2 then return nil end
  return plan.lit > 0 and G.LIGHT or G.SHORT
end

-- The filled rectangle of a plan's preview: { left_top, right_bottom, state } in tiles ("light" /
-- "short") in a list; nothing without a working gazer.
function G.plan_rects(plan)
  if not plan.ticks then return {} end
  local r = G.box_rect(plan.box)
  r.state = plan.lit > 0 and "light" or "short"
  return { r }
end

------------------------------------------------------------------------------------------------
-- Lighting chunks
------------------------------------------------------------------------------------------------
-- Puts the hidden radar on a chunk ({ x, y }, which must exist) and returns it.
function G.place_marker(surface, force, c)
  local p = { x = c.x * 32 + 16, y = c.y * 32 + 16 }
  local marker = surface.create_entity({ name = S.GAZER_MARKER, position = p, force = force, create_build_effect_smoke = false })
  if marker then marker.destructible = false end
  -- the map shows the chunk at once (the marker keeps it live from then on)
  force.chart(surface, { { c.x * 32, c.y * 32 }, { c.x * 32 + 31, c.y * 32 + 31 } })
  return marker
end

local function place(lit, c, surface, force, tick)
  c.marker = G.place_marker(surface, force, c)
  c.until_tick = tick + lit.ticks
end

-- The sound of an order: the player who gave it hears it wherever they look, as an interface sound
-- (a game effect, with or without a place, fades away as the view zooms out); the others of the
-- force looking at that surface hear it at its centre.
-- path: another sound than the scan (the zones' erasing has its own, lower one).
local SCAN_SOUND = "iosys-gazer-scan"
function G.scan_sound(force, surface, center, player, path)
  path = path or SCAN_SOUND
  if not helpers.is_valid_sound_path(path) then return end
  for _, p in pairs(game.connected_players) do
    if p == player then
      p.play_sound({ path = path, override_sound_type = "gui-effect" })
    elseif p.force == force and p.surface == surface then
      p.play_sound({ path = path, position = center })
    end
  end
end
local scan_sound = G.scan_sound

-- Lights what the plan can light (player: who gave the order, if anyone). Returns the record and
-- the plan, or nil, why not, and the plan.
function G.light(force, surface, planet, box, center, player)
  local plan, err = G.plan(force, surface, planet, box, center, true)
  if err then return nil, err, plan end
  local chunks = plan.light
  local lit = {
    id = storage.next_lit_id, force_index = force.index, surface_index = surface.index, planet = planet,
    ticks = plan.ticks, chunks = chunks, center = center, created = game.tick,
  }
  storage.next_lit_id = storage.next_lit_id + 1
  local tick = game.tick
  for _, c in ipairs(chunks) do
    if surface.is_chunk_generated(c) then place(lit, c, surface, force, tick) end
  end
  storage.gazer_lit[lit.id] = lit
  G.spend(force, planet, #chunks)
  G.tick_one(lit, tick)
  scan_sound(force, surface, center, player)
  if player then AC.gazed(player) end
  return lit, nil, plan
end

-- Lights more chunks for something that goes on (the C.H.E.L.I.O.S. beam): of `chunks` ({ x, y },
-- nearest first) as many as the free gaze power allows, added to `lit` (made at the first call), with
-- no sound and no message. The caller leaves out chunks already in sight. Returns the record (nil
-- while nothing was lit) and how many chunks it lit now.
function G.light_more(force, surface, planet, lit, chunks, center)
  local s = G.system(force, planet)
  if not s or s.free < 1 then return lit, 0 end
  local new = {}
  for _, c in ipairs(chunks) do
    if #new >= s.free then break end
    new[#new + 1] = { x = c.x, y = c.y }
  end
  if #new == 0 then return lit, 0 end
  local tick = game.tick
  if not (lit and storage.gazer_lit[lit.id]) then
    lit = {
      id = storage.next_lit_id, force_index = force.index, surface_index = surface.index, planet = planet,
      ticks = s.ticks, chunks = {}, center = center, created = tick,
    }
    storage.next_lit_id = storage.next_lit_id + 1
    storage.gazer_lit[lit.id] = lit
  end
  lit.more = true -- (goes on for long: what went out is let go of, G.tick_one)
  lit.ticks = s.ticks
  lit.created = tick -- (chunks not made yet are waited for from now)
  for _, c in ipairs(new) do
    lit.chunks[#lit.chunks + 1] = c
    if surface.is_chunk_generated(c) then place(lit, c, surface, force, tick) end
  end
  G.spend(force, planet, #new)
  return lit, #new
end

-- A single shot aimed at ground never made: with the force's lighting checkbox on and a working
-- gazer with free gaze power over the planet, the ground there (and around it, for the blast) is
-- asked for now -- it is made while the shot is on its way, and lit as it lands (PR.light_impact).
-- Returns whether it was asked; without that the shot is not fired (scripts/targeting.lua).
function G.make_ground(force, surface, planet, pos)
  if not (planet and G.light_on(force) and prototypes.entity[S.GAZER_MARKER]) then return false end
  local s = G.system(force, planet)
  if not s or s.free < 1 then return false end
  surface.request_to_generate_chunks({ pos.x, pos.y }, 1)
  return true
end

-- Before an enemy-only strike (a shift + right drag with the designator): the hidden chunks of the
-- area that are made (ground never made is not lit), nearest the centre first, as many as the free
-- gaze power allows -- only with the force's lighting checkbox on and a working gazer over the
-- planet. Done once when the drag is let go. The marker shows a chunk a little later, so the
-- chunks lit now are given back as seen ({ [cx * 1048576 + cy] = true }), or nil when none were.
function G.light_strike(force, surface, planet, area, player)
  if not (planet and G.light_on(force) and prototypes.entity[S.GAZER_MARKER]) then return nil end
  local s = G.system(force, planet)
  if not s or s.free < 1 then return nil end
  local chunks, center = G.chunks_in(area)
  local list = {}
  for _, c in ipairs(chunks) do
    if surface.is_chunk_generated(c) and not force.is_chunk_visible(surface, c) then
      c.d = (c.x * 32 + 16 - center.x) ^ 2 + (c.y * 32 + 16 - center.y) ^ 2
      list[#list + 1] = c
    end
  end
  if not list[1] then return nil end
  table.sort(list, function(a, b)
    if a.d ~= b.d then return a.d < b.d end
    if a.x ~= b.x then return a.x < b.x end
    return a.y < b.y
  end)
  local lit, n = G.light_more(force, surface, planet, nil, list, center)
  if n < 1 then return nil end
  local seen = {}
  for _, c in ipairs(lit.chunks) do seen[c.x * 1048576 + c.y] = true end
  scan_sound(force, surface, center, player)
  return seen
end

-- One pass over a lit order: asks for the next chunks not made yet, lights the ones made since,
-- and takes away the markers whose time is up. Returns whether anything is left of it.
function G.tick_one(lit, tick)
  local surface = game.surfaces[lit.surface_index]
  local force = game.forces[lit.force_index]
  if not (surface and force) then return false end
  local asked = 0
  local left, over = false, false
  for i, c in ipairs(lit.chunks) do
    if c.until_tick then
      if tick >= c.until_tick then
        if c.marker and c.marker.valid then c.marker.destroy() end
        c.marker = nil
        c.done = true
        c.until_tick = nil
      else
        left = true
      end
    elseif not c.done then
      if surface.is_chunk_generated(c) then
        place(lit, c, surface, force, tick)
        left = true
      elseif tick - lit.created > GIVE_UP then
        c.done = true -- never made (outside the map's edge, for one)
      else
        left = true
        if not c.asked and asked < C.generate_per_pass then
          surface.request_to_generate_chunks({ c.x * 32 + 16, c.y * 32 + 16 }, 0)
          c.asked = true
          asked = asked + 1
        end
      end
    end
    if c.done then over = true end
  end
  if over and lit.more then
    local keep = {}
    for _, c in ipairs(lit.chunks) do if not c.done then keep[#keep + 1] = c end end
    lit.chunks = keep
  end
  return left
end

-- Ends the exploration coverage of a force over a planet that still runs: its markers go, and
-- with them the sight of those chunks. (The gaze power it took is not given back: it comes back
-- with time as always.) Returns how many orders were ended.
function G.cancel_lit(force, planet)
  local n = 0
  for id, lit in pairs(storage.gazer_lit) do
    if lit.force_index == force.index and lit.planet == planet then
      for _, c in ipairs(lit.chunks) do
        if c.marker and c.marker.valid then c.marker.destroy() end
        c.marker = nil
      end
      storage.gazer_lit[id] = nil
      n = n + 1
    end
  end
  return n
end

function G.tick(tick)
  for id, lit in pairs(storage.gazer_lit) do
    if not G.tick_one(lit, tick) then storage.gazer_lit[id] = nil end
  end
end

-- What a lit order still has: chunks in sight now, chunks waiting to be made, and the ticks left
-- of the longest one.
function G.lit_state(lit, tick)
  local seen, waiting, last = 0, 0, 0
  for _, c in ipairs(lit.chunks) do
    if c.until_tick then
      seen = seen + 1
      last = math.max(last, c.until_tick - tick)
    elseif not c.done then
      waiting = waiting + 1
    end
  end
  return seen, waiting, last
end

------------------------------------------------------------------------------------------------
-- Weapon definition: what the designator and the status window ask (scripts/weapons.lua)
------------------------------------------------------------------------------------------------
local GD = require("scripts.weapons").get("gazer")

-- the HUD's "ready" number: gaze power that is free now
function GD.ready_count(force, planet)
  local s = G.system(force, planet)
  return s and s.free or 0
end

function GD.hud(st, ready, tail, player)
  local planet = U.surface_planet(player.surface)
  local l1 = { "", S.weapon_icon("gazer"), " ", S.weapon_hud_name("gazer") }
  local s, reason = nil, "no-gazer"
  if planet then s, reason = G.system(player.force, planet) end
  local l2
  if s then
    l2 = { "iosys-gui.hud-gazer-2", S.count_text(s.free), S.count_text(s.total) }
  else
    l2 = { "iosys-msg.gazer-" .. reason }
  end
  return l1, l2, { "iosys-gui.hud-gazer-tip" }
end

function GD.camera_key() return "" end
function GD.camera_add(force, planet, st, add)
  local s, _, raw = G.system(force, planet)
  local info = s or raw
  for _, g in ipairs(info and info.gazers or {}) do
    add(g.entity, s ~= nil and s.free > 0, g.on and math.floor((g.gaze or 0) + 1e-6) or 0)
  end
end

-- Designator: left click lights the chunk under the cursor and the ones around it (3 x 3), a
-- right drag the chunks of the area (at least 3 each way).
local function report(player, lit, err, plan)
  if not lit then
    player.create_local_flying_text({ text = err, create_at_cursor = true })
    return
  end
  if U.player_setting(player, "iosys-chat-report", true) then
    player.print({ "iosys-msg.gazer-lit", #lit.chunks, math.floor(lit.ticks / 60) }, { skip = defines.print_skip.never })
  end
end

function GD.on_point(player, surface, planet, pos)
  local box, center = G.order_box({ left_top = pos, right_bottom = pos })
  -- the middle of the clicked chunk, so the chunks around it are equally near
  local cx, cy = math.floor(pos.x / 32), math.floor(pos.y / 32)
  center = { x = cx * 32 + 16, y = cy * 32 + 16 }
  report(player, G.light(player.force, surface, planet, box, center, player))
end

function GD.on_area(player, surface, planet, area)
  local box, center = G.order_box(area)
  report(player, G.light(player.force, surface, planet, box, center, player))
end

-- Preview while dragging. preview_key says when it has to be drawn again (the chunk box changed).
function GD.preview_key(area)
  local box = G.order_box(area)
  return box.x1 .. "," .. box.y1 .. "," .. box.x2 .. "," .. box.y2
end

-- How many chunks the preview of this area covers (the larger, the less often it is drawn again).
function GD.preview_size(area)
  local box = G.order_box(area)
  return (box.x2 - box.x1 + 1) * (box.y2 - box.y1 + 1)
end

-- The filled rectangles of a preview: a list of { left_top, right_bottom, state } in tiles, from
-- a grid of chunk states over the box (index (y - y1) * w + (x - x1) + 1; names: state -> its
-- name; chunks without a state are left empty). Chunks next to each other in the same state are
-- one rectangle: runs along a row, and rows with the same runs joined.
function G.grid_rects(box, w, grid, names)
  local rows = {}
  local above = {} -- runs of the row above: "from,to,state" -> its rectangle
  for y = box.y1, box.y2 do
    local base = (y - box.y1) * w - box.x1 + 1
    local here = {}
    local from, state = box.x1, grid[base + box.x1]
    for x = box.x1 + 1, box.x2 + 1 do
      local st = x <= box.x2 and grid[base + x] or nil
      if st ~= state then
        if state then
          local key = from .. "," .. x .. "," .. state
          local r = above[key]
          if r then
            r.right_bottom.y = y * 32 + 32 -- the same run as in the row above: one taller rectangle
          else
            r = { left_top = { x = from * 32, y = y * 32 }, right_bottom = { x = x * 32, y = y * 32 + 32 }, state = names[state] }
            rows[#rows + 1] = r
          end
          here[key] = r
        end
        from, state = x, st
      end
    end
    above = here
  end
  return rows
end

-- The box of a preview in tiles.
function G.box_rect(box)
  return { left_top = { x = box.x1 * 32, y = box.y1 * 32 }, right_bottom = { x = box.x2 * 32 + 32, y = box.y2 * 32 + 32 } }
end

-- What to draw: the box (tiles), the filled rectangles ("light", "short"), the text and whether
-- anything gets lit.
function GD.preview_info(force, surface, planet, area)
  local box, center = G.order_box(area)
  local plan, err = G.plan(force, surface, planet, box, center)
  local rect = G.box_rect(box)
  local rows = G.plan_rects(plan)
  if err then return rect, rows, err, false end
  -- (all of it or nothing, so only what it lights and the gaze power that takes: one a chunk; short, err says so)
  return rect, rows, { "iosys-gui.preview-gazer", plan.lit, plan.lit }, true
end

return G
