-- C.H.E.L.I.O.S. (orbital photonic weapons), step 1: the photon condenser and the photon cannons.
-- (docs/sunlight-plan.md.) The condenser is an assembling machine: its fixed recipe turns gathered
-- light and water into superfluid photons, kept in its photon box. This file keeps the living
-- light-harvesting complex inside it (water, drying, dying), scatters photons without power and in
-- storage tanks, and limits the buildings of a platform. Solar panels near the condenser become
-- artificial leaves that send it light (through the platform, no pipe). The beam comes later.
local S = require("shared")
local U = require("scripts.util")
local L = require("scripts.link")

local CH = {}
local C = S.CHELIOS
local BOX = { light = 1, water = 2, photons = 3 } -- the condenser's fluid boxes, in prototype order
CH.BOX = BOX

local DOT = { green = "[img=utility/status_working]", yellow = "[img=utility/status_yellow]", red = "[img=utility/status_not_working]" }

function CH.init()
  storage.condensers = storage.condensers or {}
  storage.cannons = storage.cannons or {}
  L.init()
  storage.leaf_owner = storage.leaf_owner or {}           -- leaf unit number -> its link's id (scripts/link.lua)
  storage.link_outline = storage.link_outline or {}       -- player index -> the frames drawn around a link under the mouse
  storage.leaf_jobs = storage.leaf_jobs or { first = 1, last = 0 } -- panels and leaves to settle, a few each tick
  -- the storage tanks of the platforms that have a condenser: surface index -> { [unit number] = entity }
  -- (CH.tanks; photons are only where a condenser is: they cannot be barrelled)
  storage.tanks_on = storage.tanks_on or {}
  storage.photon_tanks = nil -- (an earlier build's: every tank of every platform)
  storage.chelios_live = nil -- (an earlier build's)
  storage.leaf_surveys = storage.leaf_surveys or {}       -- surface index -> tick its leaves are looked at again
end

-- The leaves' names (simple-entity-with-owner twins of the solar panels, prototypes/leaves.lua).
local leaf_names
function CH.leaf_names()
  if not leaf_names then
    leaf_names = {}
    for name in pairs(prototypes.entity) do
      if S.is_leaf(name) then leaf_names[#leaf_names + 1] = name end
    end
    table.sort(leaf_names)
  end
  return leaf_names
end

-- The solar panels and the leaves on a surface (the types filter as in all and only one name list).
local function panels_on(surface, extra_type)
  local list = surface.find_entities_filtered({ type = extra_type and { "solar-panel", extra_type } or "solar-panel" })
  local names = CH.leaf_names()
  if names[1] then
    for _, e in pairs(surface.find_entities_filtered({ name = names })) do list[#list + 1] = e end
  end
  return list
end

-- The storage tanks of a platform, { [unit number] = entity }: looked for once (when its condenser first
-- asks), then kept by the build and removal events.
function CH.tanks(surface)
  storage.tanks_on = storage.tanks_on or {}
  local index = surface.index
  local list = storage.tanks_on[index]
  if not list then
    list = {}
    for _, e in pairs(surface.find_entities_filtered({ type = "storage-tank" })) do
      if e.unit_number then list[e.unit_number] = e end
    end
    storage.tanks_on[index] = list
  end
  return list
end

function CH.forget_surface(index)
  if storage.tanks_on then storage.tanks_on[index] = nil end
end

function CH.names()
  local list = {}
  for _, n in pairs({ S.CONDENSER, S.INF_CONDENSER, S.CANNON }) do
    if prototypes.entity[n] then list[#list + 1] = n end
  end
  return list
end

local function destroy(o) if o and o.valid then o.destroy() end end

-- A drawn animation's speed (frames a tick) changed without a jump: stopped at the frame it shows (0).
local function anim_speed(o, speed, frames)
  if not (o and o.valid) or o.animation_speed == speed then return end
  local now = (game.tick * o.animation_speed + o.animation_offset) % frames
  o.animation_speed = speed
  o.animation_offset = (now - game.tick * speed) % frames
end
-- frames (as their pictures, prototypes/chelios.lua) and speed (frames a tick; the condenser's body,
-- light and hose flow together, and the cannon's body, as their pictures' animation_speed)
local CONDENSER_FRAMES, CONDENSER_SPEED = 60, 0.5
local RING_SPEED = 0.5 -- (the twinkles along the condenser's ring: 120 frames, on their own)
local CANNON_FRAMES, CANNON_SPEED = 80, 0.5

-- A condenser record of the platform's running link (its first living one; else any condenser
-- there, a test one too), or nil.
function CH.condenser_on(surface)
  local link = L.running(surface.index)
  local rec = link and L.recs(link)[1]
  if rec then return rec end
  for _, other in pairs(storage.condensers) do
    if other.entity.valid and other.entity.surface == surface then return other end
  end
end
CH.link_of = L.of

-- Photons the condenser holds at the most, by its quality (its box is as large as a legendary one's).
function CH.capacity(rec)
  return S.condenser_storage(rec.entity.quality.level)
end

local function cannons_on(surface, except)
  local n = 0
  for _, k in pairs(storage.cannons) do
    if k.entity.valid and k.entity.surface == surface and k.entity ~= except then n = n + 1 end
  end
  return n
end

-- Cannons this platform may have: by its linked condensers' beam strength (scripts/link.lua; a
-- normal condenser's number without one).
function CH.cannon_limit(surface)
  L.flush()
  return L.cannon_limit(surface.index)
end

------------------------------------------------------------------------------------------------
-- Artificial leaves
------------------------------------------------------------------------------------------------
-- A link's roster (its condensers share their leaves): link.leaves = { { entity, unit, power, mark } ... }
-- (power = the panel's J/tick on the ground, mark = the leaf drawn over it in alt mode), link.leaf_at =
-- unit -> index, link.leaf_power = their sum. link.chain = { ["x,y"] = true }: where the panels joined
-- to it are (CH.survey: when the link changes, and a little after a solar panel on its platform is
-- built or removed). Only the running link of a platform has leaves, while it has a living condenser
-- or a body being swapped. (In the functions below `rec` is the link where it holds the roster.)
local LIGHT_BOX = C.condense_batch * 4 -- the light box holds 4 times the recipe's amount (80)
local SHORT_WINDOW = 10 -- seconds what a condenser made is summed over before it is held against its light
                        -- (it makes 20 photons at a time: over 5 s a weak light made too few crafts to tell)
local SHORT_SHOWN = 720 -- ticks the info panel says "not enough water" after it made too little (until the
                        -- next sum, and a little more: no flicker)

local function ensure(rec)
  rec.unit = rec.unit or rec.entity.unit_number
  rec.si = rec.si or rec.entity.surface.index
  rec.rate = rec.rate or 0
  rec.owed = rec.owed or 0
end

local function leafy(link) return link.running == true and (#(link.live or {}) > 0 or (link.replacing or 0) > 0) end

local power_cache = {}
local function panel_power(leaf)
  local q = leaf.quality.name
  local key = leaf.name .. "|" .. q
  local p = power_cache[key]
  if not p then
    local panel = S.leaf_panel(leaf.name)
    local proto = prototypes.entity[panel]
    p = (proto and proto.get_max_energy_production(q) or 0) * (C.leaf_bonus[panel] or 1)
    power_cache[key] = p
  end
  return p
end

local function drop_leaf(unit)
  local owner = storage.leaf_owner[unit]
  if not owner then return end
  storage.leaf_owner[unit] = nil
  local rec = storage.links[owner]
  local i = rec and rec.leaf_at and rec.leaf_at[unit]
  if not i then return end
  local list = rec.leaves
  local mark = list[i].mark
  if mark and mark.valid then mark.destroy() end
  rec.leaf_power = math.max(0, rec.leaf_power - list[i].power)
  local last = list[#list]
  list[i] = last
  rec.leaf_at[last.unit] = i
  list[#list] = nil
  rec.leaf_at[unit] = nil
end

local function add_leaf(rec, e)
  local unit = e.unit_number
  if storage.leaf_owner[unit] == rec.id and rec.leaf_at[unit] then return end
  drop_leaf(unit)
  local l = { entity = e, unit = unit, power = panel_power(e) }
  -- (it goes with the leaf by itself when the leaf is gone)
  l.mark = rendering.draw_sprite({
    sprite = S.LEAF_MARK, target = { entity = e }, surface = e.surface, only_in_alt_mode = true, render_layer = "entity-info-icon",
  })
  -- its status (with the light it gathers once the mouse is over it, CH.on_selected)
  pcall(function()
    e.custom_status = { diode = defines.entity_status_diode.green, label = { "iosys-gui.leaf-status" } }
  end)
  rec.leaves[#rec.leaves + 1] = l
  rec.leaf_at[unit] = #rec.leaves
  rec.leaf_power = rec.leaf_power + l.power
  storage.leaf_owner[unit] = rec.id
end

local function place_key(e) local p = e.position; return p.x .. "," .. p.y end

-- The tiles a building stands on: x0 .. x1, y0 .. y1 (tile x is the one from x to x + 1).
local function footprint(e)
  local b = e.bounding_box
  return math.floor(b.left_top.x + 0.001), math.floor(b.left_top.y + 0.001),
    math.ceil(b.right_bottom.x - 0.001) - 1, math.ceil(b.right_bottom.y - 0.001) - 1
end
CH.footprint = footprint

local function tile_key(x, y) return x * 1048576 + y end

-- The solar panels (and leaves) of the list joined to the buildings (a link's condensers, bodies and
-- sites) side by side: by their tiles, from them outwards (the tiles next to each side; corners do
-- not join). A set of indexes.
function CH.joined_to(starts, panels)
  local at = {}
  for i, p in ipairs(panels) do
    local x0, y0, x1, y1 = footprint(p)
    for x = x0, x1 do for y = y0, y1 do at[tile_key(x, y)] = i end end
  end
  local joined, todo = {}, {}
  local n = #starts
  for i = 1, n do todo[i] = starts[i] end
  while n > 0 do
    local e = todo[n]
    todo[n] = nil
    n = n - 1
    local x0, y0, x1, y1 = footprint(e)
    local function look(x, y)
      local i = at[tile_key(x, y)]
      if i and not joined[i] then
        joined[i] = true
        n = n + 1
        todo[n] = panels[i]
      end
    end
    for y = y0, y1 do look(x0 - 1, y); look(x1 + 1, y) end
    for x = x0, x1 do look(x, y0 - 1); look(x, y1 + 1) end
  end
  return joined
end
function CH.joined(condenser, panels) return CH.joined_to({ condenser }, panels) end

-- The link whose light this panel (or leaf) should gather, or nil.
local function covering(e)
  local surface = e.surface
  if not surface.platform then return end
  -- (preparing for the mod's removal: no panel is a leaf, so every leaf turns back)
  if U.setting(S.UNINSTALL) == true then return end
  local rec = L.running(surface.index)
  if not rec or not leafy(rec) then return end
  if rec.chain and rec.chain[place_key(e)] then return rec end
end

-- Someone looks at this place (their view, remote view too): effects are made only then.
local function watched(surface, pos)
  local d2 = C.fx_sight * C.fx_sight
  for _, player in pairs(game.connected_players) do
    if player.surface == surface then
      local q = player.position
      local dx, dy = q.x - pos.x, q.y - pos.y
      if dx * dx + dy * dy <= d2 then return true end
    end
  end
  return false
end
CH.watched = watched

local function half(e)
  local b = e.bounding_box
  return (b.right_bottom.x - b.left_top.x) / 2, (b.right_bottom.y - b.left_top.y) / 2
end

-- up: the green burst rising (a new leaf); else the withered fall (a leaf turning back).
local function scatter(e, name, n, up)
  local s, p = e.surface, e.position
  local hx, hy = half(e)
  for _ = 1, n do
    s.create_particle({
      name = name,
      position = { p.x + (math.random() * 2 - 1) * hx * 0.9, p.y + (math.random() * 2 - 1) * hy * 0.9 },
      movement = { (math.random() - 0.5) * 0.02, (math.random() - 0.5) * 0.02 },
      height = up and 0.3 + math.random() * 0.3 or 0.6 + math.random() * 0.4,
      vertical_speed = up and 0.03 + math.random() * 0.03 or 0,
      frame_speed = 1,
    })
  end
end

-- One building for the other in the same place: quality, health and the orders on it are kept.
local swapping = false
local function swap(e, to)
  local s, pos, force, q, hp = e.surface, e.position, e.force, e.quality, e.health
  local decon = e.to_be_deconstructed()
  local up, upq = e.get_upgrade_target()
  drop_leaf(e.unit_number)
  swapping = true
  e.destroy({ raise_destroy = true })
  local n = s.create_entity({ name = to, position = pos, force = force, quality = q, raise_built = true, create_build_effect_smoke = false })
  swapping = false
  if n then
    if hp then n.health = hp end
    if decon then n.order_deconstruction(force) end
    if up then n.order_upgrade({ force = force, target = { name = up.name, quality = upq or q } }) end
  end
  return n
end

-- A panel near a working condenser becomes a leaf; a leaf without one becomes its panel again.
local function settle(e)
  if not (e and e.valid) then return end
  local leaf = S.is_leaf(e.name)
  local rec = covering(e)
  if rec and leaf then
    add_leaf(rec, e)
  elseif rec then
    local to = S.LEAF_PREFIX .. e.name
    if not prototypes.entity[to] then return end
    local see = watched(e.surface, e.position)
    local n = swap(e, to)
    if n then
      add_leaf(rec, n)
      if see then scatter(n, S.LEAF_BURST, 10, true) end
    end
  elseif leaf then
    local see = watched(e.surface, e.position)
    local n = swap(e, S.leaf_panel(e.name))
    if n and see then scatter(n, S.LEAF_WITHER, 8, false) end
  end
end

local function queue(e)
  local q = storage.leaf_jobs
  q.last = q.last + 1
  q[q.last] = e
end

local function queue_leaves(rec)
  for _, l in pairs(rec.leaves or {}) do queue(l.entity) end
end

-- The panels joined to the link (to any of its condensers, bodies or sites) become leaves, and the
-- leaves no longer joined (or all of them when it has no living condenser, or is stopped) turn back.
-- Only those that change are queued.
function CH.survey(rec)
  local surface = game.surfaces[rec.surface]
  if not (surface and surface.valid) then return end
  if not leafy(rec) then
    rec.chain = {}
    queue_leaves(rec)
    return
  end
  storage.leaf_surveys[rec.surface] = nil
  local panels = panels_on(surface)
  local joined = CH.joined_to(L.entities(rec), panels)
  local chain = {}
  for i, p in ipairs(panels) do
    local leaf = S.is_leaf(p.name)
    if joined[i] then
      chain[place_key(p)] = true
      if not leaf or storage.leaf_owner[p.unit_number] ~= rec.id then queue(p) end
    elseif leaf then
      queue(p)
    end
  end
  rec.chain = chain
end

-- The leaves of a platform looked at again a little later (many panels built at once: once).
local function survey_later(surface)
  if not (surface.platform and L.running(surface.index)) then return end
  local list = storage.leaf_surveys
  list[surface.index] = list[surface.index] or game.tick + C.survey_delay
end

local function surveys_due(tick)
  for index, due in pairs(storage.leaf_surveys) do
    if due <= tick then
      storage.leaf_surveys[index] = nil
      local rec = L.running(index)
      if rec then CH.survey(rec) end
    end
  end
end

-- Solar panels and leaves built or removed anywhere (event filter: type solar-panel, the leaves' names).
function CH.panel_built(e)
  if swapping then return end
  -- (a leaf where no condenser is: turned back)
  if S.is_leaf(e.name) then queue(e) end
  survey_later(e.surface)
end

function CH.panel_removed(e)
  if S.is_leaf(e.name) then drop_leaf(e.unit_number) end
  if not swapping then survey_later(e.surface) end
end

-- Storage tanks on platforms (event filter: type storage-tank): photons in them scatter.
-- (on the list of their platform, if it has one: CH.tanks, a platform with a condenser)
function CH.tank_built(e)
  local list = storage.tanks_on and storage.tanks_on[e.surface.index]
  if list and e.unit_number then list[e.unit_number] = e end
end

function CH.tank_removed(e)
  local list = storage.tanks_on and storage.tanks_on[e.surface.index]
  if list and e.unit_number then list[e.unit_number] = nil end
end

-- Sunlight where the platform is (Nauvis's orbit 300); between two places, by how far along it is.
local function sunlight(surface)
  local platform = surface.platform
  if not platform then return 0 end
  local loc = platform.space_location
  if loc then return loc.solar_power_in_space or 0 end
  local c = platform.space_connection
  if not c then return 0 end
  local a, b = c.from.solar_power_in_space or 0, c.to.solar_power_in_space or 0
  return a + (b - a) * (platform.distance or 0)
end

-- The sunlight where the condenser is (%) and its efficiency (that sunlight / Nauvis's, when stronger).
local function light_on(surface)
  local sun = sunlight(surface)
  local loc = prototypes.space_location and prototypes.space_location.nauvis
  local nauvis = loc and loc.solar_power_in_space or 300
  return sun, math.max(1, sun / nauvis)
end
function CH.light(rec) return light_on(rec.entity.surface) end

-- The light of the leaves in that orbit (MW): this condenser's part of what its link's leaves gather
-- (by its share of what the link's condensers condense at the most; times 1 + its neighbour bonus),
-- and what it condenses at the most (the leaves' power as panels on the ground up to its quality's
-- S.leaf_cap, in that sunlight).
function CH.leaf_light(rec)
  local e = rec.entity
  local sun = CH.light(rec)
  local k = sun / 100 * (e.surface.solar_power_multiplier or 1)
  local link = L.of(rec)
  local power = link and not rec.stopped and (link.leaf_power or 0) * (rec.share or 0) * (1 + (link.bonus or 0)) or 0
  return power * 60 / 1e6 * k, S.leaf_cap(e.quality.level) * k
end

-- Photons a second the leaves gather: the light the condenser condenses (1 MW = 1 photon a second) x
-- efficiency x the cheliophyll's activity.
local function gather_rate(rec)
  if rec.dead or rec.stopped then return 0 end
  local gathered, most = CH.leaf_light(rec)
  if gathered <= 0 then return 0 end
  local _, efficiency = CH.light(rec)
  return math.min(gathered, most) * efficiency * rec.activity
end

-- Every C.gather_ticks: the gathered light into the condenser's light box (what does not fit is lost).
local function gather()
  local dt = C.gather_ticks / 60
  for _, rec in pairs(storage.condensers) do
    -- (no more once it holds its quality's store)
    if (rec.rate or 0) > 0 and rec.entity.valid and rec.entity.get_fluid_count(S.PHOTONS) < CH.capacity(rec) then
      local owed = math.min(LIGHT_BOX, rec.owed + rec.rate * dt)
      local put = owed >= 1e-6 and rec.entity.insert_fluid({ name = S.LIGHT, amount = owed }) or 0
      rec.owed = owed - put
    end
  end
end

-- Every 5 ticks: sunlight twinkling on random leaves, while someone looks.
local function sparkle()
  for _, rec in pairs(storage.links) do
    local list = rec.leaves
    local surface = list and list[1] and (rec.rate or 0) > 0 and game.surfaces[rec.surface]
    local e = surface and surface.valid and { surface = surface, position = { x = rec.cx, y = rec.cy } }
    if e and watched(e.surface, e.position) then
      local n = math.min(#list / C.sparkle_every, C.sparkles_max) / 12 -- (12 calls a second)
      n = math.floor(n) + (math.random() < n % 1 and 1 or 0)
      -- (an overgrown complex: some of them orange -- 1 in 4 at 200 %, 1 in 2 at 300 %)
      local hot = math.min(0.5, math.max(0, ((rec.activity or 1) - 1) / 4))
      for _ = 1, n do
        local l = list[math.random(#list)].entity
        if l.valid then
          local hx, hy = half(l)
          local p = l.position
          e.surface.create_particle({
            name = hot > 0 and math.random() < hot and S.LEAF_SPARKLE_OVER or S.LEAF_SPARKLE,
            position = { p.x + (math.random() * 2 - 1) * hx * 0.8, p.y + (math.random() * 2 - 1) * hy * 0.8 },
            movement = { 0, 0 }, height = 0.2, vertical_speed = 0, frame_speed = 1,
          })
        end
      end
    end
  end
end

-- Every tick: a few panels settled (only while there are some), the light and the sparkles.
function CH.on_tick(tick)
  local q = storage.leaf_jobs
  if q.first <= q.last then
    for _ = 1, C.swaps_per_tick do
      if q.first > q.last then break end
      local e = q[q.first]
      q[q.first] = nil
      q.first = q.first + 1
      settle(e)
    end
    if q.first > q.last then q.first, q.last = 1, 0 end
  end
  -- (a save of this version from before the links)
  if not storage.links then CH.rescan() end
  if next(storage.link_dirty) then L.flush() end
  if not next(storage.condensers) then return end
  if next(storage.leaf_surveys) then surveys_due(tick) end
  if tick % C.gather_ticks == 0 then gather() end
  if tick % 5 == 0 then sparkle() end
  if tick % C.intake_every == 0 then CH.intake() end
end

-- Sunlight rising from the floor around each condensing condenser and drawn into it, while someone looks
-- (its cheliophyll recovering condenses too, while light comes in and it is not full).
local function drawing_light(rec)
  local state = CH.state(rec)
  if state == "making" then return true end
  return state == "recovering" and (rec.rate or 0) > 0 and rec.photons < CH.capacity(rec) - 0.5
end
function CH.intake()
  for _, rec in pairs(storage.condensers) do
    local e = rec.entity
    if e.valid and drawing_light(rec) and watched(e.surface, e.position) then
      local p = e.position
      local a = math.random() * 2 * math.pi
      local d = half(e) + 1.5
      local life = C.intake_life
      e.surface.create_particle({
        name = S.CONDENSER_INTAKE,
        position = { p.x + math.cos(a) * d, p.y + math.sin(a) * d },
        movement = { -math.cos(a) * d / life, -math.sin(a) * d / life },
        height = 0, vertical_speed = 1.6 / life, frame_speed = 16 / life, -- (brightening over half the way)
      })
    end
  end
end

-- Blueprints (and copies) record the panels, not the leaves.
local function fix_blueprint(bp)
  local list = bp.get_blueprint_entities()
  if not list then return end
  local changed = false
  for _, be in pairs(list) do
    if S.is_leaf(be.name) then
      be.name = S.leaf_panel(be.name)
      changed = true
    end
  end
  if changed then bp.set_blueprint_entities(list) end
end

function CH.on_setup_blueprint(e)
  local player = game.get_player(e.player_index)
  local tries = { e.stack or false, e.record or false, false, false }
  if player then
    tries[3] = player.blueprint_to_setup or false
    tries[4] = player.cursor_stack or false
  end
  for _, try in ipairs(tries) do
    local bp = try and U.actual_blueprint(player, try) -- (a book: the blueprint chosen in it)
    if bp then
      local ok, readable = pcall(function() return bp.valid_for_read end)
      if not ok or readable ~= false then pcall(fix_blueprint, bp) end
    end
  end
end

-- The mouse over a condenser, a body or a site of a link of several: a frame around each of them, seen
-- by that player only (pale gold; red around the condensers of a stopped link). Gone when the mouse leaves.
local OUTLINE, OUTLINE_STOPPED = { 1, 0.85, 0.5, 1 }, { 1, 0.25, 0.2, 1 }
local function outline(player, e)
  storage.link_outline = storage.link_outline or {}
  local old = storage.link_outline[player.index]
  if old then
    for _, o in pairs(old) do if o.valid then o.destroy() end end
    storage.link_outline[player.index] = nil
  end
  if not (e and e.valid and e.unit_number and (S.is_condenser(e.name) or S.is_condenser_site(e.name))) then return end
  local rec = storage.condensers[e.unit_number] or storage.condenser_sites and storage.condenser_sites[e.unit_number]
  local link = L.of(rec)
  if not link or (link.count or 1) < 2 then return end
  local list = {}
  local h = C.condenser_half
  for _, m in pairs(L.entities(link)) do
    local p = m.position
    local stopped = not link.running and link.members[m.unit_number] == "condenser"
    list[#list + 1] = rendering.draw_rectangle({
      color = stopped and OUTLINE_STOPPED or OUTLINE, width = 3, filled = false, surface = m.surface, players = { player },
      left_top = { p.x - h, p.y - h }, right_bottom = { p.x + h, p.y + h }, draw_on_ground = false,
    })
  end
  storage.link_outline[player.index] = list
end

-- The mouse over a leaf: its status shows the light it gathers now (its power as a panel on the
-- ground in this orbit's sunlight). Only the one under the mouse, when it comes under it.
function CH.on_selected(player)
  local e = player.selected
  outline(player, e)
  if not (e and e.valid and S.is_leaf(e.name)) then return end
  local rec = storage.links[storage.leaf_owner[e.unit_number] or 0]
  if not rec then return end
  local sun = light_on(e.surface)
  local w = panel_power(e) * 60 * sun / 100 * (e.surface.solar_power_multiplier or 1)
  local n = U.game_number(w)
  local num, unit = n:match("^(.-)([kMGT]?)$")
  local text = num .. " " .. unit .. "W"
  pcall(function()
    e.custom_status = { diode = defines.entity_status_diode.green, label = { "iosys-gui.leaf-status-light", text } }
  end)
end

-- Q (the game's pipette, S.LEAF_PIPETTE) on a leaf: its panel in the hand, of the same quality.
function CH.on_pipette(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local sel = player.selected
  if not (sel and sel.valid) then return end
  local name = sel.type == "entity-ghost" and sel.ghost_name or sel.name
  if not S.is_leaf(name) then return end
  local panel = prototypes.entity[S.leaf_panel(name)]
  if panel then pcall(function() player.pipette(panel, sel.quality, true) end) end
end

-- A leaf that died leaves a ghost no item can build: its panel's ghost instead (which becomes a
-- leaf again once built, if the condenser is still there).
function CH.on_post_died(e)
  local ghost = e.ghost
  if not (ghost and ghost.valid and S.is_leaf(ghost.ghost_name)) then return end
  local s, pos, force, q = ghost.surface, ghost.position, ghost.force, ghost.quality
  local panel = S.leaf_panel(ghost.ghost_name)
  ghost.destroy()
  if prototypes.entity[panel] then
    s.create_entity({ name = "entity-ghost", inner_name = panel, position = pos, force = force, quality = q })
  end
end


------------------------------------------------------------------------------------------------
-- Records
------------------------------------------------------------------------------------------------
local function setup(rec)
  local e = rec.entity
  ensure(rec)
  local function draw(name, speed)
    return rendering.draw_animation({
      animation = name, target = { entity = e }, surface = e.surface, render_layer = "object", animation_speed = speed,
    })
  end
  -- its body moving (the building's own picture is still), drawn first: all the rest goes over it,
  -- so what was drawn before it (an older save's light) is drawn again after it
  if not (rec.body and rec.body.valid) then
    destroy(rec.glow); destroy(rec.sun_light); destroy(rec.flow); destroy(rec.ring); destroy(rec.ring_over)
    rec.glow, rec.sun_light, rec.flow, rec.ring, rec.ring_over = nil, nil, nil, nil, nil
    rec.body = draw(rec.infinite and "iosys-condenser-body-test" or "iosys-condenser-body", CONDENSER_SPEED)
  end
  if not (rec.glow and rec.glow.valid) then
    -- the complex is alive: its glow moves all the time, made or not
    rec.glow = draw("iosys-condenser-glow", CONDENSER_SPEED)
  end
  -- green light along its hoses and pipes (in step with the body) and along its ring
  if not (rec.flow and rec.flow.valid) then rec.flow, rec.flow_over = draw("iosys-condenser-hose-flow", CONDENSER_SPEED), nil end
  if not (rec.ring and rec.ring.valid) then rec.ring = draw("iosys-condenser-ring-sparkle", RING_SPEED) end
  -- (an overgrown complex's orange twinkles over them: shown by CH.in_step)
  if not (rec.ring_over and rec.ring_over.valid) then
    rec.ring_over, rec.over_shown = draw("iosys-condenser-ring-sparkle-over", RING_SPEED), nil
    rec.ring_over.visible = false
  end
  CH.in_step(rec)
  -- alt mode: the state on the first line, the photons on the second
  for i, key in ipairs({ "alt_text", "alt_text2" }) do
    if not (rec[key] and rec[key].valid) then
      rec[key] = rendering.draw_text({
        text = "", surface = e.surface, target = { entity = e, offset = { 0, -C.condenser_half - 1.15 + (i - 1) * 0.55 } },
        color = { 1, 0.902, 0.753 }, scale = 1.1, alignment = "center", vertical_alignment = "middle",
        only_in_alt_mode = true, use_rich_text = true,
      })
      rec.alt_key = nil
    end
  end
  -- its feeder: the hidden box over it that overgrown cheliophyll goes into (CH.feed)
  if not rec.infinite and not (rec.feeder and rec.feeder.valid) and prototypes.entity[S.FEEDER] then
    local box = e.surface.create_entity({ name = S.FEEDER, position = e.position, force = e.force, create_build_effect_smoke = false })
    if box then
      box.destructible = false
      local inv = box.get_inventory(defines.inventory.chest)
      -- (of any quality; a game that does not take the comparator: the plain name)
      if inv and not pcall(function() inv.set_filter(1, { name = S.OVERGROWN, quality = "normal", comparator = ">=" }) end) then
        pcall(function() inv.set_filter(1, S.OVERGROWN) end)
      end
      rec.feeder = box
      rec.feeder_closed = nil
    end
  end
  if not (rec.signal and rec.signal.valid) and prototypes.entity[S.BOMBARDER_SIGNAL] then
    local cc = e.surface.create_entity({ name = S.BOMBARDER_SIGNAL, position = e.position, force = e.force })
    if cc then
      cc.destructible = false
      cc.operable = false
      rec.signal = cc
      rec.signal_value = nil
      rec.signal_wired = {}
      CH.wire_activity(rec)
    end
  end
end

-- The body and the hose flow in step with the light (its speed and frame); the green light shown
-- only while they move (not stopped without power, a dot hanging there).
function CH.in_step(rec)
  local g = rec.glow
  if not (g and g.valid) then return end
  for _, key in ipairs({ "body", "flow" }) do
    local o = rec[key]
    if o and o.valid and (o.animation_speed ~= g.animation_speed or o.animation_offset ~= g.animation_offset) then
      o.animation_speed, o.animation_offset = g.animation_speed, g.animation_offset
    end
  end
  local moving = g.animation_speed > 0
  for _, key in ipairs({ "flow", "ring" }) do
    local o = rec[key]
    if o and o.valid and o.visible ~= moving then o.visible = moving end
  end
  -- An overgrown complex (its activity above 100 %): every other dot of its hoses orange, and orange
  -- twinkles on its ring among the green, brighter the more it is overgrown (in twentieths: written
  -- only when it changes).
  local over = not rec.infinite and not rec.dead and (rec.activity or 1) > 1.005
    and math.min(1, (rec.activity - 1) / (C.over_max - 1)) or 0
  local f = rec.flow
  if f and f.valid and (rec.flow_over or false) ~= (over > 0) then
    rec.flow_over = over > 0 or nil
    f.animation = over > 0 and "iosys-condenser-hose-flow-over" or "iosys-condenser-hose-flow"
  end
  local o = rec.ring_over
  if o and o.valid then
    local k = moving and math.ceil(over * 20) / 20 or 0
    if o.visible ~= (k > 0) then o.visible = k > 0 end
    if k > 0 and rec.over_shown ~= k then
      o.color = { k, k, k, k }
      rec.over_shown = k
    end
  end
end

-- The hidden combinator wired to the condenser on the wires chosen for the activity signal
-- (rec.activity_wires; none at first). (A save from before had it on both: kept so.)
function CH.wire_activity(rec)
  local cc, e = rec.signal, rec.entity
  if not (cc and cc.valid and e.valid) then return end
  if not rec.signal_wired then
    rec.signal_wired = { red = true, green = true }
    rec.activity_wires = rec.activity_wires or { red = true, green = true }
  end
  for color, id in pairs({ red = defines.wire_connector_id.circuit_red, green = defines.wire_connector_id.circuit_green }) do
    local want = rec.activity_wires ~= nil and rec.activity_wires[color] == true
    if want ~= (rec.signal_wired[color] == true) then
      local a, b = e.get_wire_connector(id, true), cc.get_wire_connector(id, true)
      if a and b then
        if want then a.connect_to(b, false, defines.wire_origin.script) else a.disconnect_from(b, defines.wire_origin.script) end
        rec.signal_wired[color] = want or nil
      end
    end
  end
end

-- The cannon's hidden consumer (a fluid turret has no power of its own), made again if it went missing.
local function cannon_setup(k)
  -- turned off for good: the game never fires it (the beam is the script's), so it raises no
  -- "out of ammo"; pipes still fill its photon box
  k.entity.disabled_by_script = true
  k.ready = nil
  CH.show_cannon(k)
  if k.power and k.power.valid then return end
  if not prototypes.entity[S.CANNON_POWER] then return end
  local e = k.entity
  local p = e.surface.create_entity({ name = S.CANNON_POWER, position = e.position, force = e.force, create_build_effect_smoke = false })
  if p then
    p.destructible = false
    p.operable = false
  end
  k.power = p
end

local function record_cannon(e)
  local k = { entity = e }
  storage.cannons[e.unit_number] = k
  cannon_setup(k)
  return k
end

-- activity (optional): the cheliophyll's at the start (1: fresh). It joins the link it stands
-- against (or makes one of its own); the link's activity becomes the mean of its condensers'.
-- link (optional): the id of the link it was part of before (a site that became it), which goes on.
local function record_condenser(e, activity, link)
  local rec = { entity = e, activity = activity or 1, infinite = e.name == S.INF_CONDENSER or nil, born = game.tick, link = link }
  storage.condensers[e.unit_number] = rec
  setup(rec)
  L.mark(rec.si)
  L.flush()
  CH.update_one(rec, 0)
  return rec
end
CH.record_condenser = record_condenser

local function refuse(entity, player, msg, return_item)
  if player then player.create_local_flying_text({ text = msg, create_at_cursor = true }) else entity.force.print(msg) end
  return_item(entity, player)
end

-- return_item(entity, player): gives the building back (registry.lua).
-- activity (optional): a condenser's cheliophyll's at the start (from its item, condenser_site.lua).
function CH.on_built(entity, player, return_item, activity)
  local name = entity.name
  if S.is_condenser(name) then
    -- (from the second on: exactly against another one, a body or the ghost of one)
    if not L.can_attach(entity) then
      refuse(entity, player, { "iosys-msg.condenser-attach" }, return_item)
      return
    end
    record_condenser(entity, activity)
  elseif name == S.CANNON then
    local limit = CH.cannon_limit(entity.surface)
    if cannons_on(entity.surface, entity) >= limit then
      refuse(entity, player, { "iosys-msg.cannon-limit", limit }, return_item)
      return
    end
    record_cannon(entity)
  end
end

-- A condenser record goes: its link is worked out again (L.flush, on the next tick at the latest),
-- and with it whose leaves are whose (CH.link_changed).
local function forget(unit, rec)
  destroy(rec.glow); destroy(rec.alt_text); destroy(rec.alt_text0); destroy(rec.alt_text2); destroy(rec.signal); destroy(rec.hum); destroy(rec.reactor); destroy(rec.sun_light)
  destroy(rec.body); destroy(rec.flow); destroy(rec.ring); destroy(rec.ring_over); destroy(rec.feeder)
  destroy(rec.sun_halo); destroy(rec.sun_halo2); destroy(rec.sun_halo_w); destroy(rec.sun_halo2_w)
  storage.condensers[unit] = nil
  local link = L.of(rec)
  L.mark(rec.si or link and link.surface)
end
CH.forget = forget

-- A link changed (L.flush: a condenser, body or site built, removed, died or done): its leaves are
-- looked at again, and its condensers show what they are now.
function CH.link_changed(link)
  CH.survey(link)
  local rate = 0
  for _, rec in ipairs(L.recs(link)) do
    if rec.photons then -- (not one being recorded just now: CH.update_one follows)
      if rec.stopped then rec.rate = 0 end
      rate = rate + (rec.rate or 0)
      CH.show(rec)
    end
  end
  link.rate = rate
end
-- A link is no more: its leaves turn back (or become another link's: settle).
function CH.link_gone(link)
  queue_leaves(link)
  destroy(link.reactor); destroy(link.hum); destroy(link.grow)
  link.reactor, link.hum, link.grow = nil, nil, nil
end
L.on_change, L.on_gone = CH.link_changed, CH.link_gone

function CH.on_removed(entity)
  local unit = entity.unit_number
  local rec = storage.condensers[unit]
  if rec then forget(unit, rec) end
  local k = storage.cannons[unit]
  if k then for _, key in ipairs({ "power", "glow", "light", "body", "cover" }) do destroy(k[key]) end end
  storage.cannons[unit] = nil
end

function CH.cleanup()
  for unit, rec in pairs(storage.condensers) do
    if not rec.entity.valid then forget(unit, rec) end
  end
  for unit, k in pairs(storage.cannons) do
    if not k.entity.valid then destroy(k.power); storage.cannons[unit] = nil end
  end
end

-- Records again from the map (configuration change), and pictures that went missing. The leaf
-- rosters and the platforms' storage tanks are made again too.
-- Leaves still on some platform, or panels waiting to be settled (preparing for the mod's removal:
-- not done yet). Looked at once a second, only then.
function CH.leaves_left()
  local q = storage.leaf_jobs
  if q and q.first <= q.last then return true end
  local names = CH.leaf_names()
  if not names[1] then return false end
  for _, surface in pairs(game.surfaces) do
    if surface.platform and surface.count_entities_filtered({ name = names, limit = 1 }) > 0 then return true end
  end
  return false
end

function CH.rescan()
  L.init()
  local names = CH.names()
  if not next(names) then return end
  storage.leaf_owner = {}
  storage.tanks_on = {} -- (looked for again when a condenser asks)
  for _, rec in pairs(storage.condensers) do
    -- (a save from before the links: each condenser had its own leaves and its second sun's halos)
    for _, l in pairs(rec.leaves or {}) do destroy(l.mark) end
    rec.leaves, rec.leaf_at, rec.leaf_power, rec.chain = nil, nil, nil, nil
    for _, k in ipairs({ "sun_halo", "sun_halo2", "sun_halo_w", "sun_halo2_w" }) do destroy(rec[k]); rec[k] = nil end
  end
  for _, link in pairs(storage.links) do
    for _, l in pairs(link.leaves or {}) do destroy(l.mark) end
    link.leaves, link.leaf_at, link.leaf_power = {}, {}, 0
  end
  for _, surface in pairs(game.surfaces) do
    if surface.platform then
      for _, e in pairs(panels_on(surface)) do
        if S.is_leaf(e.name) then queue(e) end
      end
      for _, e in pairs(surface.find_entities_filtered({ name = names })) do
        local unit = e.unit_number
        if S.is_condenser(e.name) then
          if storage.condensers[unit] then setup(storage.condensers[unit]) else record_condenser(e) end
        elseif storage.cannons[unit] then
          cannon_setup(storage.cannons[unit])
        else
          record_cannon(e)
        end
      end
    end
  end
  -- every link again (and their leaves: CH.link_changed)
  L.rescan()
end

------------------------------------------------------------------------------------------------
-- The complex, power and scattering (every C.interval ticks)
------------------------------------------------------------------------------------------------
local function pct(activity) return math.floor(activity * 100 + 0.5) end

-- What the condenser is doing now: "dead", "no-power", "dry", "off" (stopped by its circuit condition),
-- "recovering", "full", "making", "waiting".
function CH.state(rec)
  if rec.infinite then return "test" end
  if rec.dead then return "dead" end
  if rec.stopped then return "unlinked" end
  if rec.no_power then return "no-power" end
  if rec.dry or rec.blocked then return "dry" end -- (blocked: no water to condense with)
  if rec.off then return "off" end
  if rec.activity < 1 then return "recovering" end
  if rec.photons >= CH.capacity(rec) - 0.5 then return "full" end
  -- (by the light coming in, not by what the machine does at this moment: it turns light into
  -- photons in one tick and then waits for the next, so that flickered between the two)
  if (rec.rate or 0) > 0 then return "making" end
  return "waiting"
end

local STATE = {
  test = { DOT.green, "chelios-state-test", "green" },
  dead = { DOT.red, "chelios-state-dead", "red" },
  unlinked = { DOT.red, "chelios-state-unlinked", "red" },
  ["no-power"] = { DOT.red, "chelios-state-no-power", "red" },
  off = { DOT.red, nil, "red", text = U.CIRCUIT_OFF_TEXT }, -- (the game's own words)
  dry = { DOT.yellow, "chelios-state-dry", "yellow" },
  recovering = { DOT.yellow, "chelios-state-recovering", "yellow" },
  full = { DOT.green, "chelios-state-full", "green" },
  making = { DOT.green, "chelios-state-making", "green" },
  waiting = { DOT.green, "chelios-state-waiting", "green" },
}
-- "no water" in red while its cheliophyll is drying (its link has none), in yellow while it only has
-- none to condense with (rec.blocked: the cheliophyll lives on the others' water)
local PARCHED = { DOT.red, "chelios-state-dry", "red" }
local function state_look(rec)
  local s = CH.state(rec)
  if s == "dry" and rec.dry then return PARCHED end
  return STATE[s]
end

-- Its light stops without power, and turns faster and brighter while its second sun is up
-- (scripts/sun.lua); its fusion hum (a hidden beam) sounds only while condensing.
local function condenser_look(rec, state)
  local e = rec.entity
  local sun_up = rec.sun ~= nil and rec.sun.state == "up"
  -- (a save from the build before, not looked over since: its moving body drawn now)
  if not (rec.body and rec.body.valid) then setup(rec) end
  anim_speed(rec.glow, state == "no-power" and 0 or sun_up and CONDENSER_SPEED * S.SUN.glow_speed or CONDENSER_SPEED, CONDENSER_FRAMES)
  -- (a second copy of the additive light over it: twice as bright, in step with the first)
  if sun_up and rec.glow and rec.glow.valid then
    -- (a save from the build before holds a light here: drawn again as the glow)
    if rec.sun_light and rec.sun_light.valid and rec.sun_light.type ~= "animation" then destroy(rec.sun_light) end
    if not (rec.sun_light and rec.sun_light.valid) then
      rec.sun_light = rendering.draw_animation({
        animation = "iosys-condenser-glow", target = { entity = e }, surface = e.surface, render_layer = "object",
      })
    end
    rec.sun_light.animation_speed = rec.glow.animation_speed
    rec.sun_light.animation_offset = rec.glow.animation_offset
  elseif rec.sun_light then
    destroy(rec.sun_light); rec.sun_light = nil
  end
  CH.in_step(rec)
end

-- A sound kept on or off: a hidden beam at that place (its working sound plays while it is there).
local function sound(holder, key, name, on, surface, x, y)
  local b = holder[key]
  if on then
    if not (b and b.valid) and prototypes.entity[name] then
      holder[key] = surface.create_entity({ name = name, position = { x, y },
        source_position = { x, y - 1 }, target_position = { x, y } })
    end
  elseif b then
    destroy(b); holder[key] = nil
  end
end

-- A link's sounds, once for all its condensers, from its middle: the reactor while one of them lives
-- with power, the fusion hum while one is condensing, the biochamber while one condenses as its
-- cheliophyll recovers (as the light drawn into it shows). (One for each crackled: see the prototype.)
local function link_sounds(link, recs)
  local alive, making, growing, surface, at = false, false, false, nil, nil
  for _, rec in ipairs(recs) do
    if rec.hum then destroy(rec.hum); rec.hum = nil end -- (a save from when each had its own)
    if rec.entity.valid and not rec.dead then
      surface, at = surface or rec.entity.surface, at or rec.entity.position
      if not rec.no_power then alive = true end
      local state = CH.state(rec)
      if state == "making" then making = true
      elseif state == "recovering" and drawing_light(rec) then growing = true end
    end
  end
  local x, y = link.cx or at and at.x, link.cy or at and at.y
  if link.sound_x ~= x or link.sound_y ~= y then -- (its middle moved)
    destroy(link.reactor); destroy(link.hum); destroy(link.grow)
    link.reactor, link.hum, link.grow, link.sound_x, link.sound_y = nil, nil, nil, x, y
  end
  if not (surface and x) then alive, making, growing = false, false, false end
  sound(link, "reactor", S.CONDENSER_REACTOR, alive, surface, x, y)
  sound(link, "hum", S.CONDENSER_HUM, making, surface, x, y)
  sound(link, "grow", S.CONDENSER_GROW, growing, surface, x, y)
end
CH.link_sounds = link_sounds

CH.condenser_look = condenser_look

-- The status line in its window and the alt-mode text.
local ALT_SHORT = {
  ["chelios-state-full"] = "chelios-alt-full",
  ["chelios-state-waiting"] = "chelios-alt-waiting",
  ["chelios-state-no-power"] = "chelios-alt-no-power",
}
local function show(rec)
  local e = rec.entity
  condenser_look(rec, CH.state(rec))
  local st = state_look(rec)
  local label = st.text or { "iosys-gui." .. st[2], pct(rec.activity) }
  pcall(function()
    e.custom_status = { diode = defines.entity_status_diode[st[3]], label = label }
  end)
  local rate = string.format("%.1f", (rec.blocked or rec.off) and 0 or rec.rate or 0)
  local photons = math.floor(rec.photons + 0.5)
  local sun = rec.sun and rec.sun.state == "up" and CH.sun_alt and CH.sun_alt(rec) or nil
  local key = CH.state(rec) .. (rec.dry and "!" or "") .. "|" .. pct(rec.activity) .. "|" .. photons .. "|" .. rate .. "|" .. (sun and rec.sun.rank or "")
  if rec.alt_key ~= key and rec.alt_text and rec.alt_text.valid and rec.alt_text2 and rec.alt_text2.valid then
    -- (Alt mode: the part before "—" only, so condensers side by side do not write over each other)
    local short = st[2] and ALT_SHORT[st[2]]
    rec.alt_text.text = { "", st[1], " ", short and { "iosys-gui." .. short } or label }
    -- (the second sun on its own line over the state, while it is up)
    if sun and not (rec.alt_text0 and rec.alt_text0.valid) then
      rec.alt_text0 = rendering.draw_text({
        text = "", surface = e.surface, target = { entity = e, offset = { 0, -C.condenser_half - 1.15 - 0.55 } },
        color = { 1, 0.902, 0.753 }, scale = 1.1, alignment = "center", vertical_alignment = "middle",
        only_in_alt_mode = true, use_rich_text = true,
      })
    end
    if rec.alt_text0 and rec.alt_text0.valid then rec.alt_text0.text = sun or "" end
    rec.alt_text2.text = rec.infinite and "" or { "iosys-gui.chelios-alt", photons, math.floor(CH.capacity(rec) + 0.5), rate }
    rec.alt_key = key
  end
  -- the circuit: the cheliophyll's activity (the photons it holds: read from the condenser itself)
  if rec.signal and rec.signal.valid then
    if not rec.signal_wired then CH.wire_activity(rec) end
    local v = rec.dead and 0 or pct(rec.activity)
    if rec.signal_value ~= v or rec.signal_photons then
      local cb = rec.signal.get_or_create_control_behavior()
      local section = cb and (cb.get_section(1) or cb.add_section())
      if section then
        section.set_slot(1, { value = { type = "virtual", name = S.SIGNAL_ACTIVITY, quality = "normal" }, min = v })
        if rec.signal_photons then section.clear_slot(2) end -- (a save from before: the photons too)
      end
      rec.signal_value, rec.signal_photons = v, nil
    end
  end
end
CH.show = show

-- The complex dies: production stops and the photons it held scatter.
function CH.die(rec)
  local e = rec.entity
  rec.dead = true
  rec.activity = 0
  e.disabled_by_script = true
  local n = e.get_fluid_count(S.PHOTONS)
  if n > 0 then e.remove_fluid(BOX.photons, n) end
  local l = e.get_fluid_count(S.LIGHT)
  if l > 0 then e.remove_fluid(BOX.light, l) end
  rec.rate, rec.owed = 0, 0
  L.mark(rec.si) -- (its link has one living condenser fewer: its leaves are looked at again)
  -- the cheliophyll is gone: only the body is left (photons lost, leaves back to panels)
  if CH.become_body then CH.become_body(rec) end
end

-- Takes water out of its water box; returns how much it got.
local function take_water(e, amount)
  if amount <= 0 or e.get_fluid_count("water") <= 0 then return 0 end
  local f = e.remove_fluid(BOX.water, amount)
  return type(f) == "table" and (f.amount or 0) or (tonumber(f) or 0)
end

-- Eats the overgrown cheliophyll in the feeders of a link's condensers: each adds C.over_step to the
-- link's activity (below 100 % too) divided by its living condensers (whichever feeder it went into),
-- up to C.over_max; what comes in past that is eaten all the same (and anything else that got in or
-- spoiled there is thrown out). The feeders are closed (their bar) only at the highest activity, and
-- only touched when that changes.
local function feed(link, recs)
  local n = 0
  for _, rec in ipairs(recs) do
    local box = rec.feeder
    local inv = box and box.valid and box.get_inventory(defines.inventory.chest)
    if inv and not inv.is_empty() then
      for _, it in pairs(inv.get_contents()) do
        if it.name == S.OVERGROWN then n = n + it.count end
      end
      inv.clear()
    end
  end
  if n > 0 then link.activity = math.min(C.over_max, link.activity + n * C.over_step / #recs) end
  local closed = link.activity >= C.over_max - 1e-9
  for _, rec in ipairs(recs) do
    if (rec.feeder_closed == true) ~= closed then -- (a new feeder is open)
      local box = rec.feeder
      local inv = box and box.valid and box.get_inventory(defines.inventory.chest)
      if inv then
        if closed then inv.set_bar(1) else inv.set_bar() end
        rec.feeder_closed = closed
      end
    end
  end
end
-- (one condenser's link fed now)
function CH.feed(rec)
  local link = L.of(rec)
  if not link or rec.dead or rec.infinite then return end
  feed(link, L.recs(link))
  for _, other in ipairs(L.recs(link)) do other.activity = link.activity end
end

-- Water for a link: each condenser gives what it needs from its own box, and what one lacks comes
-- from the others' (needs[i] of recs[i]). Returns what was got in all and what was needed.
local function pool_water(recs, needs)
  local need, got = 0, 0
  for i, rec in ipairs(recs) do
    need = need + needs[i]
    got = got + take_water(rec.entity, needs[i])
  end
  local short = need - got
  if short > 1e-6 then
    for _, rec in ipairs(recs) do
      if short <= 1e-6 then break end
      local more = take_water(rec.entity, short)
      got, short = got + more, short - more
    end
  end
  return got, need
end

-- The test condenser: always full.
local function update_test(rec)
  local e = rec.entity
  local room = CH.capacity(rec) - e.get_fluid_count(S.PHOTONS)
  if room > 0 then e.insert_fluid({ name = S.PHOTONS, amount = room }) end
  rec.photons = e.get_fluid_count(S.PHOTONS)
  show(rec)
  local p = e.position
  sound(rec, "reactor", S.CONDENSER_REACTOR, true, e.surface, p.x, p.y)
end

-- One condenser of a link, before the link's water: its power, what it made against its light, its
-- photons without power and past its store.
local function update_machine(rec, dt)
  local e = rec.entity
  local status = e.status
  rec.no_power = status == defines.entity_status.no_power
  rec.making = status == defines.entity_status.working or status == defines.entity_status.low_power
  -- Stopped by its circuit condition: it condenses nothing, as when full (its share of the light is
  -- lost, as without power; its cheliophyll lives on the link's water). Not short of water for that.
  rec.off = not rec.no_power and U.circuit_off(e) or nil
  -- Light enough for a craft waiting in it and no water for one: it makes nothing, however little
  -- light comes (the sums below only tell above a couple of crafts in SHORT_WINDOW seconds). Seen two
  -- updates running, as the moment after a craft, before its pipes fill it again, looks the same.
  local stuck = not rec.no_power and not rec.off and e.get_fluid_count(S.LIGHT) >= C.condense_batch
    and e.get_fluid_count("water") < C.condense_water
    and e.get_fluid_count(S.PHOTONS) < CH.capacity(rec) - C.condense_batch
  rec.stuck = stuck and (rec.stuck or 0) + 1 or nil
  rec.blocked = (rec.stuck or 0) >= 2 or nil
  if rec.blocked then rec.short_tick = game.tick end
  -- What it made since the last update, against what its light should have made (the light comes in
  -- whatever happens: gather, at rec.rate). Less by more than a couple of crafts means its water did
  -- not come -- the only other thing its recipe takes -- too little of it or none: remembered for the
  -- info panel (CH.info: "not enough water"). Measured by what the machine finished, not by the
  -- water in it (which, joined to pipes, is only its share of theirs) nor by its status (it waits for
  -- light between crafts most of the time). Summed over SHORT_WINDOW seconds, as it makes ten photons
  -- at a time (seen in the game: with half its water a 30 a second condenser makes 10 or 20 a
  -- second, which one second alone does not tell from enough). Not counted without power, nor near
  -- its store's end (no light is put in once it is full): the sum begins again then.
  local done = e.products_finished
  local made = rec.done and done and (done - rec.done) * C.condense_batch
  rec.done = done
  local due = math.min(rec.rate or 0, S.condense_cap()) * dt -- (the machine makes no more than that)
  if made and not rec.no_power and not rec.off and due > 0
    and e.get_fluid_count(S.PHOTONS) < CH.capacity(rec) - due - LIGHT_BOX then
    rec.due_sum, rec.made_sum, rec.sum_time = (rec.due_sum or 0) + due, (rec.made_sum or 0) + made, (rec.sum_time or 0) + dt
    if rec.sum_time >= SHORT_WINDOW - 1e-6 then
      if rec.due_sum - rec.made_sum > math.max(2 * C.condense_batch, rec.due_sum * 0.1) then rec.short_tick = game.tick end
      rec.due_sum, rec.made_sum, rec.sum_time = nil, nil, nil
    end
  else
    rec.due_sum, rec.made_sum, rec.sum_time = nil, nil, nil
  end
  -- without power the photons are no longer kept in
  if rec.no_power then
    local n = e.get_fluid_count(S.PHOTONS)
    if n > 0 then e.remove_fluid(BOX.photons, n * C.outage_loss * dt) end
  end
  -- photons pumped in past its store do not stay
  local over = e.get_fluid_count(S.PHOTONS) - CH.capacity(rec)
  if over > 0 then e.remove_fluid(BOX.photons, over) end
end

-- A link's living condensers, once every C.interval ticks: they have one cheliophyll activity. Their
-- water is counted together (what one lacks is taken from the others); with too little they all
-- weaken, and at nothing they all die (each becomes its body, still standing together).
-- A stopped link (fallen off the platform's running one) only drinks what an idle one does, gathers
-- no light and keeps what it has.
-- dt: seconds since the last update.
function CH.update_link(link, dt)
  local recs = L.recs(link)
  if not recs[1] then link.rate = 0; link_sounds(link, recs); return end
  for _, rec in ipairs(recs) do update_machine(rec, dt) end
  feed(link, recs)
  local a = link.activity
  local needs = {}
  if a > 1 + 1e-9 and link.running then
    -- Overgrown: all its water goes by its activity (S.condenser_water); the script takes what the
    -- recipe does not. Getting less than that, what is above 100 % goes down (to where its water is
    -- enough, as that needs less and less); with none at all it shows dry as well.
    local grace = false
    for i, rec in ipairs(recs) do
      local e = rec.entity
      local condensing = not rec.no_power and not rec.off and (rec.rate or 0) > 0 and e.get_fluid_count(S.PHOTONS) < CH.capacity(rec)
      local by_recipe = condensing and math.min(rec.rate, S.condense_cap()) * C.condense_water / C.condense_batch or 0
      needs[i] = math.max(0, (S.condenser_water(rec.rate, a, condensing) - by_recipe) * dt)
      if rec.born and game.tick - rec.born < C.over_grace then grace = true end
    end
    local got, need = pool_water(recs, needs)
    local enough = got >= need - 1e-6
    for _, rec in ipairs(recs) do
      rec.dry = got <= 1e-6 and not enough and not rec.making
      if not enough and not grace and not rec.dry then rec.short_tick = game.tick end
    end
    if not enough and not grace then link.activity = math.max(1, a - dt / C.over_dry_seconds) end
  else
    -- the complex drinks a little even while nothing is made (the recipe takes water when it is)
    for i, rec in ipairs(recs) do needs[i] = rec.making and 0 or C.idle_water * dt end
    local got, need = pool_water(recs, needs)
    local watered = got >= need - 1e-6
    for _, rec in ipairs(recs) do rec.dry = not watered and not rec.making end
    local step = dt / C.dry_seconds
    if watered then
      if a < 1 then link.activity = math.min(1, a + step) end
    else
      link.activity = a - step
      if link.activity <= 1e-9 then
        link.activity = 0
        for _, rec in ipairs(recs) do
          if rec.entity.valid then
            CH.die(rec) -- (each becomes its body)
            if rec.entity.valid then show(rec) end
          end
        end
        link.rate = 0
        link_sounds(link, {})
        return
      end
    end
  end
  local rate = 0
  for _, rec in ipairs(recs) do
    rec.activity = link.activity
    rec.rate = gather_rate(rec)
    rate = rate + rec.rate
    rec.photons = rec.entity.get_fluid_count(S.PHOTONS)
    show(rec)
  end
  link.rate = rate
  link_sounds(link, recs)
end

-- One condenser's link updated (its test condenser by itself). dt: seconds since the last update.
function CH.update_one(rec, dt)
  local e = rec.entity
  if not e.valid then return end
  if rec.infinite then update_test(rec); return end
  -- (one that died in a save from before the bodies)
  if rec.dead then
    if CH.become_body then CH.become_body(rec) end
    return
  end
  if next(storage.link_dirty) then L.flush() end
  local link = L.of(rec)
  if link then CH.update_link(link, dt) end
end

-- Damage a second of a beam of n photons a second, with the force's research.
function CH.beam_dps(force, n)
  local total = 0
  for _, p in ipairs(S.beam_parts(n, force.get_ammo_damage_modifier(S.AMMO_CATEGORY_PHOTONS))) do
    total = total + p.amount
  end
  return total
end

-- What the condenser's info panel shows (gui.lua): its state line and numbers.
function CH.info(rec)
  local e = rec.entity
  local st = state_look(rec)
  local sun, efficiency = CH.light(rec)
  local gathered, most = CH.leaf_light(rec)
  -- (its beam is as strong as its cannons make it: C.cannon_rate each, up to its own strength)
  -- (a test condenser: also as many cannons as set beside its window, with no limit)
  local virtual = rec.infinite and rec.test_cannons or 0
  local beam_rate = (cannons_on(e.surface) + virtual) * C.cannon_rate
  if virtual == 0 then beam_rate = math.min(L.cap(e.surface.index), beam_rate) end
  local link = L.of(rec)
  -- its link's: the light all its leaves gather, and the photons a second its condensers make
  -- together (none by one with no water to condense with)
  -- (and the photons they hold of what they can, what they condense of the light and at the most)
  local leaf_mw, link_rate, link_photons, link_storage, link_condense, link_most = gathered, 0, 0, 0, 0, 0
  if link and not rec.infinite then
    leaf_mw = rec.stopped and 0 or (link.leaf_power or 0) * (1 + (link.bonus or 0)) * 60 / 1e6 * sun / 100 * (e.surface.solar_power_multiplier or 1)
    for _, r in ipairs(L.recs(link)) do
      if not r.stopped then
        local g, m = CH.leaf_light(r)
        link_most = link_most + m
        link_photons, link_storage = link_photons + (r.photons or 0), link_storage + CH.capacity(r)
        if not r.blocked and not r.off then
          link_rate = link_rate + (r.rate or 0)
          link_condense = link_condense + math.min(g, m) * r.activity
        end
      end
    end
  end
  -- Water a second it needs now (what to supply): a tenth of a photon's worth for the photons it makes
  -- (the recipe), and the little the complex drinks between crafts and while nothing is made. And
  -- whether it got too little lately (CH.update_one: for SHORT_SHOWN ticks after) or has none (dry).
  local making = not rec.off and (rec.rate or 0) > 0 and (rec.photons or 0) < CH.capacity(rec) - 0.5
  -- (an overgrown complex: all of it by its activity, S.condenser_water)
  local water_use = (rec.infinite or rec.dead) and 0 or S.condenser_water(rec.rate, rec.activity, making)
  -- And what it would need with its complex fully alive (what to supply for it to recover: it makes,
  -- and so drinks, less while its activity is down). The same number at full activity.
  local water_full = water_use
  if making and not rec.infinite and not rec.dead and rec.activity > 1e-9 and rec.activity < 1 then
    water_full = C.idle_water + rec.rate / rec.activity * C.condense_water / C.condense_batch
  end
  local water_short = not rec.infinite and not rec.dead
    and (rec.dry == true or rec.short_tick ~= nil and game.tick - rec.short_tick <= SHORT_SHOWN)
  return {
    dot = st[1], label = st.text or { "iosys-gui." .. st[2], pct(rec.activity) }, infinite = rec.infinite,
    photons = math.floor((rec.photons or 0) + 0.5), storage = math.floor(CH.capacity(rec) + 0.5), rate = (rec.blocked or rec.off) and 0 or rec.rate or 0,
    -- the beam at its strongest: photons a second, and their damage a second with the research
    beam_rate = beam_rate, beam_dps = CH.beam_dps(e.force, beam_rate),
    -- (and the most its link gives a beam; none with a test condenser's cannons: no limit)
    beam_cap = virtual == 0 and L.cap(e.surface.index) or nil,
    -- the leaves' light in this sunlight (as panels), and what of it the condenser condenses now and at the most
    leaves = link and not rec.stopped and #(link.leaves or {}) or 0, leaf_mw = leaf_mw, condense_mw = rec.dead and 0 or math.min(gathered, most) * rec.activity, condense_max = most,
    sun = sun, efficiency = efficiency, activity = pct(rec.activity),
    water_use = water_use, water_full = water_full, water_short = water_short or false,
    -- none at all (the panel says so instead of "not enough"); overgrown (its numbers in vermilion)
    dry = water_short and (rec.dry == true or rec.blocked == true), over = not rec.dead and pct(rec.activity) > 100,
    cannons = cannons_on(e.surface), cannon_limit = L.cannon_limit(e.surface.index), virtual = virtual,
    -- its link: how many stand together (bodies and sites too), and what that adds to the beam's
    -- strength (nil alone); stopped: fallen off the platform's running link
    linked = link and (link.count or 1) > 1 and link.count or nil,
    link_bonus = link and link.running and math.floor((link.bonus or 0) * 100 + 0.5) or 0,
    link_cannons = link and link.running and L.cannon_bonus(e.surface.index) or 0, -- (cannons the bonus adds)
    stopped = rec.stopped == true, link_rate = link_rate,
    link_photons = math.floor(link_photons + 0.5), link_storage = math.floor(link_storage + 0.5),
    link_condense = link_condense, link_most = link_most,
  }
end

-- The cannon's status line (the game's own would say it is turned off).
-- Its state: "firing" (a beam took its photons a moment ago), "no-power", "ready" (photons in it) or
-- "empty". Its body moves while it has power (stopped where it was without). The light: off without
-- power or photons, dim when ready, bright, quicker and lighting around while firing.
-- (Only a change of state touches the pictures.)
local CANNON_LOOK = {
  ready = { tint = 0.5, speed = CANNON_SPEED, label = "chelios-cannon-ready", diode = "green" },
  firing = { tint = 1, speed = CANNON_SPEED * 2, label = "chelios-cannon-firing", diode = "green" },
  empty = { label = "chelios-cannon-empty", diode = "yellow" },
  ["no-power"] = { label = "chelios-cannon-no-power", diode = "red", still = true },
}
-- Power: its hidden consumer draws a little all the time, so its stored power falls without any.
local function cannon_powered(k)
  local p = k.power
  if not (p and p.valid) then return true end
  local was, now = k.energy, p.energy
  k.energy = now
  return now > 0 and (was == nil or now >= was - 1)
end
function CH.cannon_state(k)
  if k.firing_until and k.firing_until >= game.tick then return "firing" end
  if not cannon_powered(k) then return "no-power" end
  return k.entity.get_fluid_count(S.PHOTONS) > 0 and "ready" or "empty"
end
local function draw(name, e)
  if not helpers.is_valid_animation_path(name) then return nil end
  return rendering.draw_animation({ animation = name, target = { entity = e }, surface = e.surface, render_layer = "object" })
end
function CH.show_cannon(k)
  local e = k.entity
  local state = CH.cannon_state(k)
  local look = CANNON_LOOK[state]
  local drawn = k.body and k.body.valid and (not look.tint or (k.glow and k.glow.valid))
  if k.ready == state and drawn then return end
  k.ready = state
  -- (its power: more while it fires)
  if k.power and k.power.valid then
    k.power.power_usage = (state == "firing" and C.cannon_firing or C.cannon_standby) / 60
  end
  pcall(function()
    e.custom_status = { diode = defines.entity_status_diode[look.diode], label = { "iosys-gui." .. look.label } }
  end)
  -- the moving body and the cover over it (drawn again, then the light over them)
  if not (k.body and k.body.valid) then
    destroy(k.cover); destroy(k.glow); k.glow = nil
    k.body = draw(S.CANNON_BODY, e)
    if k.body then k.body.animation_speed = CANNON_SPEED end
    k.cover = draw(S.CANNON_COVER, e)
  end
  anim_speed(k.body, look.still and 0 or CANNON_SPEED, CANNON_FRAMES)
  if not look.tint then
    destroy(k.glow); k.glow = nil
  else
    if not (k.glow and k.glow.valid) then k.glow = draw(S.CANNON_GLOW, e) end
    if k.glow then
      local a = look.tint
      k.glow.color = { a, a, a, a }
      anim_speed(k.glow, look.speed, CANNON_FRAMES)
    end
  end
  if state == "firing" then
    if not (k.light and k.light.valid) then
      k.light = rendering.draw_light({ sprite = "utility/light_medium", scale = 4, intensity = 0.6,
        color = { 1, 0.85, 0.5 }, target = { entity = e, offset = { 0, -1 } }, surface = e.surface })
    end
  else
    destroy(k.light); k.light = nil
  end
end

-- A beam took photons from this cannon (scripts/beam.lua): it shows firing for a little while.
function CH.cannon_fired(k, ticks)
  k.firing_until = game.tick + ticks
  if k.ready ~= "firing" then CH.show_cannon(k) end
end

-- Photons in the storage tanks of a platform with a condenser scatter (in pipes and cannons they stay).
-- Only those platforms' tanks are looked at: photons cannot get to another one.
function CH.scatter_tanks(dt)
  local seen = {}
  for _, rec in pairs(storage.condensers) do
    local e = rec.entity
    local surface = e.valid and e.surface
    if surface and not seen[surface.index] then
      seen[surface.index] = true
      local list = CH.tanks(surface)
      for unit, tank in pairs(list) do
        if tank.valid then
          local n = tank.get_fluid_count(S.PHOTONS)
          if n > 0 then tank.remove_fluid(1, n * C.tank_loss * dt) end
        else
          list[unit] = nil
        end
      end
    end
  end
end

function CH.tick()
  local dt = C.interval / 60
  if not storage.links then CH.rescan() end -- (a save of this version from before the links)
  for unit, rec in pairs(storage.condensers) do
    if not rec.entity.valid then
      forget(unit, rec)
    elseif rec.infinite or rec.dead then
      CH.update_one(rec, dt)
    end
  end
  -- the living condensers: link by link (scripts/link.lua)
  L.flush()
  for _, link in pairs(storage.links) do CH.update_link(link, dt) end
  if next(storage.link_dirty) then L.flush() end -- (some died)
  for unit, k in pairs(storage.cannons) do
    if k.entity.valid then
      CH.show_cannon(k)
    else
      destroy(k.power)
      storage.cannons[unit] = nil
    end
  end
  CH.scatter_tanks(dt)
end

return CH
