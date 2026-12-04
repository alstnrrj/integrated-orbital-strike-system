-- Second sun (C.H.E.L.I.O.S. step 4; docs/sunlight-plan.md 6.): a photon condenser in a planet's
-- orbit spreads its photons over the planet's night side. While a sun is up over a planet, the planet
-- is always day (LuaSurface.always_day: the screen and solar power by day; the game then reads noon, so the
-- script counts the real time of day itself and puts it back when the sun goes down).
--   * Turned on by a button beside the condenser's window, or by the signal S.SIGNAL_SUN (> 0) on the
--     wires chosen there. It is up only while the condenser's platform stays in a planet's orbit, the
--     research is done, the planet is not left out by the map setting, and the condenser has power,
--     a living cheliophyll and photons.
--   * The planet's real sun is the first: the suns over a planet are numbered second, third... in
--     the order they came up. Coming up takes S.SUN.ignite photons; then they share S.SUN.photons a
--     second times how much of the planet's night it is now (none by day). One that runs out stops.
--   * A planet another mod made always day is left alone (no photons taken).
--   * Lightning stops by day: under a sun the script makes up what the night would have brought
--     (per generated chunk, by the planet's lightning numbers from the data stage).
--   * Plant growth (each sun's own switch and strength, or the signal S.SIGNAL_PLANT): while its
--     sun is up, the game's own plants near agricultural towers and those planted by hand or by robots
--     grow faster by the strengths of the planet's suns added up, each paying S.SUN.plant_cost
--     photons a second a percent (brought on a little every S.SUN.plant_every ticks, so they do not jump).
--   * Linked condensers (scripts/link.lua) have one sun between them: one place in the order, one
--     plant growth, the same switches (set on one, copied to all), a signal on any of them; they pay
--     by the photons each holds. A stopped link has none. Its halos are drawn once, in its middle.
--   * The condenser's cheliophyll activity goes out as a signal on the wires chosen (scripts/chelios.lua).
-- Every C.interval ticks (after the condensers, CH.tick), and the lightning and fades every tick.
local flib_gui = require("__flib__.gui")
local S = require("shared")
local U = require("scripts.util")
local CH = require("scripts.chelios")
local L = require("scripts.link")
local AC = require("scripts.achievements")

local SU = {}
local CFG = S.SUN
local DOT = { green = "[img=utility/status_working]", yellow = "[img=utility/status_yellow]", red = "[img=utility/status_not_working]" }

function SU.init()
  storage.suns = storage.suns or {}             -- planet name -> { order = { unit... } (up, in order), ours = true when we made it day }
  storage.sun_chunks = storage.sun_chunks or {} -- surface index -> { planet, list = { {x, y}... }, at = { ["x,y"] = i } } (lit lightning planets)
  storage.sun_plants = storage.sun_plants or {} -- surface index -> { list = { { e, at, frac, key }... }, keys = { ["x,y"] = record }, cursor, rate } plants under a sun
  for index, l in pairs(storage.sun_plants) do -- (an older save's: plants set once when it came up)
    if type(l) ~= "table" or not l.list then storage.sun_plants[index] = nil end
  end
  storage.sun_hand = storage.sun_hand or {}     -- surface index -> { list = { plant... }, pruned } plants planted by hand or by robots
  storage.sun_warned = storage.sun_warned or {} -- "force index:planet" -> true (told of other mods' things once)
  storage.sun_fades = storage.sun_fades or {}   -- darkenings fading out: { obj, start, ticks }
  storage.sun_planted = storage.sun_planted or {} -- plants planted under a sun this tick (hastened on the next)
  storage.sun_lit = storage.sun_lit or {}       -- sun key -> what holds its halos (a link, or a test condenser's record), while it is up
  storage.sun_tints = storage.sun_tints or {}   -- platform surface index -> the white over it while a sun of it is up
  storage.sun_viewers = nil                     -- (who chose which strength of its light: counted again when needed)
end

local function mod_data()
  local m = prototypes.mod_data and prototypes.mod_data[S.MOD_DATA]
  return m and m.data or {}
end

------------------------------------------------------------------------------------------------
-- Numbers that need no game (tests)
------------------------------------------------------------------------------------------------
-- The planets left out by the map setting (names by commas or spaces).
function SU.parse_excluded(text)
  local list = {}
  for name in string.gmatch(text or "", "[^,%s]+") do list[name] = true end
  return list
end

function SU.excluded()
  local s = settings.global[S.SETTING_SUN_EXCLUDED]
  return SU.parse_excluded(s and s.value or "")
end

-- How much of the night's lightning there is at this time of day (0 by day, 1 at night), as the
-- game counts it: a straight line from dusk to evening and back from morning to dawn (measured on
-- Fulgora; the darkness itself stops at 0.85 but the lightning goes on to all of it).
function SU.night_part(t, dusk, evening, morning, dawn)
  if t <= dusk or t >= dawn then return 0 end
  if t < evening then return evening > dusk and (t - dusk) / (evening - dusk) or 1 end
  if t <= morning then return 1 end
  return dawn > morning and 1 - (t - morning) / (dawn - morning) or 1
end

-- Bolts a tick the game would add at night beyond what it still makes by day (always day): over all
-- generated chunks.
function SU.lightning_mean(chunks, l, part)
  return chunks * l.per_chunk * math.max(0, l.night - l.day) * part
end

-- The planet's own time of day under a sun: the game reads 0 (noon) while it is always day, so the
-- time is counted from when the sun came up (in ticks, like the game's day; a frozen day stays).
function SU.clock(daytime, since, tick, ticks_per_day, frozen)
  if frozen or not (ticks_per_day and ticks_per_day > 0) then return daytime end
  return (daytime + (tick - since) / ticks_per_day) % 1
end

-- A random count with that mean (Poisson; near a normal one for large means).
function SU.poisson(mean)
  if mean <= 0 then return 0 end
  if mean > 30 then
    local u1, u2 = math.random(), math.random()
    local z = math.sqrt(-2 * math.log(math.max(u1, 1e-12))) * math.cos(2 * math.pi * u2)
    return math.max(0, math.floor(mean + math.sqrt(mean) * z + 0.5))
  end
  local limit, k, p = math.exp(-mean), 0, 1
  repeat
    k = k + 1
    p = p * math.random()
  until p <= limit
  return k - 1
end

-- How many ticks sooner a plant is done after `ticks` under a sun growing `rate` times faster than
-- usual (+50% is 0.5), with what was left over from before, under a tick: the whole ticks, and what
-- is left over now.
function SU.brought_on(ticks, frac, rate)
  local amount = ticks * (rate or 0) + (frac or 0)
  local whole = math.floor(amount)
  return whole, amount - whole
end

-- How much of the night there is over a whole day, on average (the night part's mean): half of the
-- evening and of the morning, and all of the night. (0.3 on every planet of the game.)
function SU.day_part(dusk, evening, morning, dawn)
  return 0.5 * (evening - dusk) + (morning - evening) + 0.5 * (dawn - morning)
end

-- The ordinal of a sun ("second" for 2): a localised string.
function SU.ordinal(n)
  if n <= 10 then return { "iosys-gui.sun-ordinal-" .. n } end
  local last, tens = n % 10, n % 100
  local suffix = "th"
  if tens < 11 or tens > 13 then
    suffix = last == 1 and "st" or last == 2 and "nd" or last == 3 and "rd" or "th"
  end
  return { "iosys-gui.sun-ordinal-n-" .. suffix, n }
end

------------------------------------------------------------------------------------------------
-- Each condenser: may its sun be up, and does it want to be?
------------------------------------------------------------------------------------------------
-- Wires chosen for a control ({ red = true, green = true }; none: the button and slider).
function SU.by_circuit(wires) return wires ~= nil and (wires.red == true or wires.green == true) end

-- A signal's value on the wires chosen.
local function circuit_value(e, wires, name)
  local total = 0
  local signal = { type = "virtual", name = name }
  for color, id in pairs({ red = defines.wire_connector_id.circuit_red, green = defines.wire_connector_id.circuit_green }) do
    if wires[color] then
      local net = e.get_circuit_network(id)
      if net then total = total + net.get_signal(signal) end
    end
  end
  return total
end

-- (an older save's one checkbox for the circuit: both wires)
local function migrate(rec)
  if rec.sun_circuit then
    rec.sun_wires = { red = true, green = true }
    rec.sun_circuit = nil
  end
end

-- g: the condensers that have one sun between them ({ key, recs, lead, holder }; SU.groups).
local function wanted(g)
  local rec = g.lead
  if SU.by_circuit(rec.sun_wires) then
    for _, r in ipairs(g.recs) do
      if circuit_value(r.entity, rec.sun_wires, S.SIGNAL_SUN) > 0 then return true end
    end
    return false
  end
  return rec.sun_switch == true
end

-- The strength of plant growth set on the slider (percent).
function SU.boost_of(rec) return rec.plant_boost or CFG.plant_default end

-- The plant growth this condenser wants now (percent; 0: none). By the circuit: the signal's value,
-- up to the most.
local function plant_wanted(g)
  local rec = g.lead
  if SU.by_circuit(rec.plant_wires) then
    local v = 0
    for _, r in ipairs(g.recs) do
      v = math.max(v, math.floor(circuit_value(r.entity, rec.plant_wires, S.SIGNAL_PLANT)))
    end
    return math.max(0, math.min(CFG.plant_max, v))
  end
  return rec.plant_on and SU.boost_of(rec) or 0
end

-- Why the condenser's sun cannot be up (nil: it can), and the planet and its surface.
-- ("research", "moving", "excluded", "no-surface", "already-day", "dead", "unlinked", "no-power")
function SU.blocked(rec, excluded)
  local e = rec.entity
  if not U.researched(e.force, S.TECH_SUN) then return "research" end
  local planet = U.orbit_planet(e.surface)
  if not planet then return "moving" end
  if excluded[planet] then return "excluded", planet end
  local p = game.planets[planet]
  local surface = p and p.surface
  if not surface then return "no-surface", planet end
  local sun = storage.suns[planet]
  if surface.always_day and not (sun and sun.ours) then return "already-day", planet end
  if not rec.infinite then
    if rec.dead then return "dead", planet end
    if rec.stopped then return "unlinked", planet end -- (fallen off its platform's running link)
    if rec.no_power then return "no-power", planet end
  end
  return nil, planet, surface
end

-- The condensers that have one sun between them: each link's living condensers, and each test
-- condenser by itself. { key (a link: minus its id; a test condenser: its unit number), recs, lead
-- (its first: what the sun is set to), holder (what keeps its halos: the link, or the record) } each.
function SU.groups()
  local list = {}
  for id, link in pairs(storage.links or {}) do
    local recs = L.recs(link)
    if recs[1] then list[#list + 1] = { key = -id, recs = recs, lead = recs[1], holder = link, link = link } end
  end
  for unit, rec in pairs(storage.condensers or {}) do
    if rec.infinite and rec.entity.valid then list[#list + 1] = { key = unit, recs = { rec }, lead = rec, holder = rec } end
  end
  return list
end

-- Takes photons from the group, from each condenser by what it holds; false when they do not hold
-- that many together.
local function pay(g, n)
  if g.lead.infinite then return true end
  local total = 0
  for _, rec in ipairs(g.recs) do total = total + rec.entity.get_fluid_count(S.PHOTONS) end
  if total < n then return false end
  if n > 0 then
    for _, rec in ipairs(g.recs) do
      local e = rec.entity
      local have = e.get_fluid_count(S.PHOTONS)
      if have > 0 then e.remove_fluid(CH.BOX.photons, n * have / total) end
      rec.photons = e.get_fluid_count(S.PHOTONS)
    end
  end
  return true
end

------------------------------------------------------------------------------------------------
-- Lightning made up for under a sun
------------------------------------------------------------------------------------------------
local function chunk_key(x, y) return x .. "," .. y end

local function add_chunk(ch, x, y)
  local k = chunk_key(x, y)
  if ch.at[k] then return end
  ch.list[#ch.list + 1] = { x, y }
  ch.at[k] = #ch.list
end

local function remove_chunk(ch, x, y)
  local k = chunk_key(x, y)
  local i = ch.at[k]
  if not i then return end
  local last = ch.list[#ch.list]
  ch.list[i] = last
  ch.at[chunk_key(last[1], last[2])] = i
  ch.list[#ch.list] = nil
  ch.at[k] = nil
end

-- The generated chunks of a lightning planet, once when its sun comes up (then kept by the events).
local function start_lightning(planet, surface)
  local L = mod_data().lightning
  if not (L and L[planet]) then return end
  storage.sun_chunks[surface.index] = SU.chunk_list(surface, planet)
end

-- A surface's generated chunks, as a list to pick a random one from (then kept by the chunk events;
-- the thunderstorm induction keeps its own: scripts/storm.lua).
function SU.chunk_list(surface, planet)
  local ch = { planet = planet, list = {}, at = {} }
  for chunk in surface.get_chunks() do
    if surface.is_chunk_generated(chunk) then add_chunk(ch, chunk.x, chunk.y) end
  end
  return ch
end
SU.add_chunk, SU.remove_chunk = add_chunk, remove_chunk

function SU.on_chunk_generated(e)
  local ch = storage.sun_chunks[e.surface.index]
  if ch then add_chunk(ch, e.position.x, e.position.y) end
end

function SU.on_chunk_deleted(e)
  local ch = storage.sun_chunks[e.surface_index]
  if not ch then return end
  for _, p in pairs(e.positions) do remove_chunk(ch, p.x, p.y) end
end

-- The planet's own time of day now (sun: storage.suns[planet] with the time it came up). (Always day
-- also reads as a frozen day, so whether the day was frozen is the one seen when the sun came up.)
local function real_daytime(sun, surface, tick)
  if not (sun and sun.since) then return surface.daytime end
  return SU.clock(sun.daytime, sun.since, tick, surface.ticks_per_day, sun.frozen)
end

local function lightning_tick()
  local L
  for index, ch in pairs(storage.sun_chunks) do
    L = L or mod_data().lightning or {}
    local surface = game.surfaces[index]
    local l = L[ch.planet]
    if not (surface and surface.valid and l and surface.always_day) then
      storage.sun_chunks[index] = nil
    elseif ch.list[1] then
      local t = real_daytime(storage.suns[ch.planet], surface, game.tick)
      local part = SU.night_part(t, surface.dusk, surface.evening, surface.morning, surface.dawn)
      local n = SU.poisson(SU.lightning_mean(#ch.list, l, part))
      for _ = 1, n do
        local c = ch.list[math.random(#ch.list)]
        surface.execute_lightning({
          name = l.types[math.random(#l.types)],
          position = { c[1] * 32 + math.random() * 32, c[2] * 32 + math.random() * 32 },
        })
      end
    end
  end
end

------------------------------------------------------------------------------------------------
-- Plants
------------------------------------------------------------------------------------------------
local function plant_key(e) local p = e.position; return p.x .. "," .. p.y end

-- Every plant grows faster, other mods' too, but those the map setting leaves out (other mods' things
-- made as plants that light does not grow: sums worked out, fish fed under the sea; its default lists
-- the known ones, docs/compatibility.md). Looked up once a name, again when the setting changes.
local GROWS = {}
local plants_excluded
local function grows(name)
  local v = GROWS[name]
  if v == nil then
    if not plants_excluded then
      local s = settings.global[S.SETTING_SUN_PLANTS_EXCLUDED]
      plants_excluded = SU.parse_excluded(s and s.value or "")
    end
    v = not plants_excluded[name]
    GROWS[name] = v
  end
  return v
end

-- The plants setting changed: looked up again, and those now left out are let go.
function SU.plants_setting_changed()
  GROWS, plants_excluded = {}, nil
  for _, l in pairs(storage.sun_plants or {}) do
    local list = {}
    for _, r in ipairs(l.list) do
      if r.e.valid and grows(r.e.name) then list[#list + 1] = r else l.keys[r.key] = nil end
    end
    l.list = list
    if (l.cursor or 1) > #list then l.cursor = 1 end
  end
end

-- Under a sun the growing plants of a planet are on a list; each is brought on by the planet's plant
-- growth (its rate: +50% is 0.5) times the ticks gone by since it last was, once every
-- CFG.plant_every ticks (a share of the list a tick). When it goes down the list is let go: they just
-- grow at the usual speed again.
local function plant_list(index)
  local l = storage.sun_plants[index]
  if not l then
    l = { list = {}, keys = {}, cursor = 1 }
    storage.sun_plants[index] = l
  end
  return l
end

local function add_plant(index, plant, tick)
  if not (plant.valid and grows(plant.name)) or plant.tick_grown <= tick then return end
  local l = plant_list(index)
  local key = plant_key(plant)
  local r = l.keys[key]
  if r and r.e.valid and r.e == plant then return end
  r = { e = plant, at = tick, frac = 0, key = key }
  l.keys[key] = r
  l.list[#l.list + 1] = r
end

-- Brings one plant on; false when it is done with (gone, or grown).
local function bring_on(r, tick, rate)
  local e = r.e
  if not e.valid then return false end
  local grown = e.tick_grown
  if grown <= tick then return false end
  local whole
  whole, r.frac = SU.brought_on(tick - r.at, r.frac, rate)
  r.at = tick
  if whole > 0 then e.tick_grown = math.max(tick + 1, grown - whole) end
  return true
end

local function plants_tick(tick)
  for _, l in pairs(storage.sun_plants) do
    local list = l.list
    for _ = 1, math.ceil(#list / CFG.plant_every) do
      local i = l.cursor
      if i > #list then i = 1 end
      local r = list[i]
      if not r then break end
      if bring_on(r, tick, l.rate) then
        l.cursor = i + 1
      else
        list[i] = list[#list]
        list[#list] = nil
        if l.keys[r.key] == r then l.keys[r.key] = nil end
        l.cursor = i
      end
    end
  end
end

-- Plants planted by hand or by robots (not by a tower) are kept on a list of their own so a sun
-- coming up finds them without searching the whole planet; the gone and grown are let go now and then.
local function prune_hand(h, tick)
  local kept = {}
  for _, plant in ipairs(h.list) do
    if plant.valid and plant.tick_grown > tick then kept[#kept + 1] = plant end
  end
  h.list, h.pruned = kept, #kept
end

-- The growing plants around the agricultural towers of a planet and those planted by hand, when its
-- sun comes up. (Only these: a planet's wild plants can be very many, and are grown.)
local function gather_plants(surface, tick)
  local index = surface.index
  storage.sun_plants[index] = nil
  plant_list(index)
  for _, tower in pairs(surface.find_entities_filtered({ type = "agricultural-tower" })) do
    local proto = tower.prototype
    local reach = (proto.agricultural_tower_radius or 3) * (proto.growth_grid_tile_size or 3) + 2
    local p = tower.position
    for _, plant in pairs(surface.find_entities_filtered({
      type = "plant", area = { { p.x - reach, p.y - reach }, { p.x + reach, p.y + reach } },
    })) do
      add_plant(index, plant, tick)
    end
  end
  local h = storage.sun_hand[index]
  if h then
    prune_hand(h, tick)
    for _, plant in ipairs(h.list) do add_plant(index, plant, tick) end
  end
end

local function lit(surface)
  local planet = U.surface_planet(surface)
  local sun = planet and storage.suns[planet]
  return sun ~= nil and sun.ours == true and surface.always_day
end

-- A plant planted under a sun grows faster. On the next tick, so a mod that sets the plant's time
-- itself when it is planted has done so.
local function planted(plant)
  if lit(plant.surface) then
    storage.sun_planted = storage.sun_planted or {}
    storage.sun_planted[#storage.sun_planted + 1] = plant
  end
end

-- An agricultural tower planted a seed.
function SU.on_planted(e)
  local plant = e.plant
  if plant and plant.valid then planted(plant) end
end

-- A plant planted by hand or by a robot: kept on its surface's list (for a sun coming up later).
function SU.plant_built(plant)
  if not grows(plant.name) then return end
  local index = plant.surface.index
  local h = storage.sun_hand[index]
  if not h then
    h = { list = {}, pruned = 0 }
    storage.sun_hand[index] = h
  end
  h.list[#h.list + 1] = plant
  if #h.list > 2 * h.pruned + 100 then prune_hand(h, game.tick) end
  planted(plant)
end

local function planted_tick(tick)
  for _, plant in ipairs(storage.sun_planted) do
    if plant.valid and lit(plant.surface) then add_plant(plant.surface.index, plant, tick) end
  end
  storage.sun_planted = {}
end

------------------------------------------------------------------------------------------------
-- Coming up and going down: what the players see, and other mods' things they are told of
------------------------------------------------------------------------------------------------
local function viewers(surface)
  local list = {}
  for _, player in pairs(game.connected_players) do
    if player.surface == surface then list[#list + 1] = player end
  end
  return list
end

-- A colour over each viewer's screen, fading out: white when a sun comes up, dark when it goes down.
local function veil(surface, shade, alpha, ticks, sound)
  sound = sound and helpers.is_valid_sound_path(sound) and sound
  for _, player in pairs(viewers(surface)) do
    if sound then player.play_sound({ path = sound }) end
    local p = player.position
    local obj = rendering.draw_rectangle({
      color = { shade * alpha, shade * alpha, shade * alpha, alpha }, filled = true, surface = surface, players = { player },
      left_top = { p.x - 300, p.y - 200 }, right_bottom = { p.x + 300, p.y + 200 }, render_layer = "cursor",
    })
    storage.sun_fades[#storage.sun_fades + 1] = { obj = obj, start = game.tick, ticks = ticks, shade = shade, alpha = alpha }
  end
end

-- (sounds for now: a thruster starting and stopping)
local function flash(surface) veil(surface, 1, CFG.flash_alpha, CFG.flash_ticks, S.BEAM_LOOK .. "impact-whoosh") end
local function darken(surface) veil(surface, 0, CFG.dark_alpha, CFG.dark_ticks, S.BEAM_LOOK .. "close") end

local function fades_tick(tick)
  local list = storage.sun_fades
  for i = #list, 1, -1 do
    local f = list[i]
    local t = (tick - f.start) / f.ticks
    if t >= 1 or not f.obj.valid then
      if f.obj.valid then f.obj.destroy() end
      table.remove(list, i)
    else
      local shade, a = f.shade or 0, (f.alpha or CFG.dark_alpha) * (1 - t)
      -- (the rectangle's colour is premultiplied: white fading is { a, a, a, a })
      f.obj.color = { shade * a, shade * a, shade * a, a }
    end
  end
end

------------------------------------------------------------------------------------------------
-- Its light over the platform: halos breathing over the condenser, a white over the screen; a
-- flash when it comes up there, a darkening when it goes down
------------------------------------------------------------------------------------------------
local HALO_TILES = 300 / 32 -- the light picture's width in tiles at scale 1
-- each player's choice (iosys-second-sun-light): the halos drawn for "normal" and for "weak"
-- (half as bright), each set seen only by those who chose it; the white by both
local LEVELS = { normal = { inner = "sun_halo", outer = "sun_halo2", light = 1 },
  weak = { inner = "sun_halo_w", outer = "sun_halo2_w", light = 0.5 } }

local function drop(obj) if obj and obj.valid then obj.destroy() end end

-- at: { target, surface } (a test condenser itself; a link's middle)
local function halo(at, tiles, tint)
  return rendering.draw_animation({
    animation = "iosys-sun-halo", target = at.target, surface = at.surface, render_layer = "light-effect",
    x_scale = tiles / HALO_TILES, y_scale = tiles / HALO_TILES, tint = tint,
  })
end

-- Where a group's halos are drawn and how much wider than one condenser's (tiles): a link's once in
-- its middle, wider by what it is across beyond one condenser.
local function halo_place(g)
  local link = g.link
  local e = g.lead.entity
  if not link then return { target = { entity = e }, surface = e.surface }, 0 end
  return { target = { link.cx, link.cy }, surface = e.surface }, math.max(0, (link.span or 0) - S.CHELIOS.condenser_half * 2)
end

local function shade(tint, k) return { tint[1] * k, tint[2] * k, tint[3] * k, k } end

-- The players who chose each strength (and "any": either), as lists of player indexes.
local function light_viewers()
  if not storage.sun_viewers then
    local v = { normal = {}, weak = {}, any = {} }
    for _, player in pairs(game.players) do
      local level = U.player_setting(player, S.SETTING_SUN_LIGHT, "weak")
      if v[level] then
        v[level][#v[level] + 1] = player.index
        v.any[#v.any + 1] = player.index
      end
    end
    storage.sun_viewers = v
  end
  return storage.sun_viewers
end

-- (an empty players list would be everyone's: hidden instead)
local function show_to(obj, list)
  if not (obj and obj.valid) then return end
  if list[1] then obj.players = list; obj.visible = true else obj.visible = false end
end

local function show_halos(rec, v)
  for level, k in pairs(LEVELS) do
    show_to(rec[k.inner], v[level]); show_to(rec[k.outer], v[level])
  end
end

local function drop_halos(rec)
  for _, k in pairs(LEVELS) do
    drop(rec[k.inner]); drop(rec[k.outer]); rec[k.inner], rec[k.outer] = nil, nil
  end
end

-- (at each update: the suns that came up or went down since the last; groups: SU.groups)
local function platform_light(groups)
  -- (a save of the same version from before these: made here)
  storage.sun_lit = storage.sun_lit or {}
  storage.sun_tints = storage.sun_tints or {}
  local v = light_viewers()
  local lit, flashed, gone, up = {}, {}, {}, {}
  for _, g in ipairs(groups) do
    local s = g.lead.sun
    if s and s.state == "up" then
      local holder = g.holder
      local surface = g.lead.entity.surface
      up[g.key] = true
      lit[surface.index] = surface
      local drawn = holder.sun_halo and holder.sun_halo.valid
      -- (a link that changed: drawn again where its middle is now, without the flash)
      if not drawn or holder.stale then
        drop_halos(holder)
        local at, extra = halo_place(g)
        holder.halo_extra = extra
        for _, k in pairs(LEVELS) do
          holder[k.outer] = halo(at, CFG.halo_outer + extra, shade(CFG.halo_outer_tint, k.light))
          holder[k.inner] = halo(at, CFG.halo_inner + extra, shade(CFG.halo_inner_tint, k.light))
        end
        show_halos(holder, v)
        holder.halo_surface = surface
        storage.sun_lit[g.key] = holder
        if not drawn then flashed[surface.index] = surface end
      end
    end
    g.holder.stale = nil
  end
  for key, holder in pairs(storage.sun_lit) do
    if not up[key] then
      drop_halos(holder)
      storage.sun_lit[key] = nil
      local surface = holder.halo_surface
      holder.halo_surface = nil
      if surface and surface.valid then gone[surface.index] = surface end
    end
  end
  for _, surface in pairs(flashed) do flash(surface) end
  for index, surface in pairs(gone) do
    if not lit[index] and surface.valid then darken(surface) end
  end
  for index, obj in pairs(storage.sun_tints) do
    if not (lit[index] and obj.valid) then drop(obj); storage.sun_tints[index] = nil end
  end
  local a = CFG.platform_tint
  for index, surface in pairs(lit) do
    if a > 0 and not storage.sun_tints[index] then
      storage.sun_tints[index] = rendering.draw_rectangle({
        color = { a, a, a, a }, filled = true, surface = surface,
        left_top = { -5000, -5000 }, right_bottom = { 5000, 5000 }, render_layer = "cursor",
      })
      show_to(storage.sun_tints[index], v.any)
    end
  end
end

-- A player chose another strength, or came or went: who sees what, again.
function SU.light_viewers_changed()
  storage.sun_viewers = nil
  if not storage.sun_lit then return end
  local v = light_viewers()
  for _, rec in pairs(storage.sun_lit) do show_halos(rec, v) end
  for _, obj in pairs(storage.sun_tints or {}) do show_to(obj, v.any) end
end

-- (every few ticks: each halo a little larger and brighter, then smaller and dimmer; the hidden
-- ones left)
local function halos_tick(tick)
  local t = math.sin(2 * math.pi * (tick % CFG.halo_breath_ticks) / CFG.halo_breath_ticks)
  local size = 1 + CFG.halo_breath_size * t
  local light = 1 - CFG.halo_breath_light + CFG.halo_breath_light * t
  for unit, rec in pairs(storage.sun_lit) do
    if rec.sun_halo and rec.sun_halo.valid then
      for _, k in pairs(LEVELS) do
        local a, b = rec[k.inner], rec[k.outer]
        if a and a.valid and a.visible then
          a.x_scale = (CFG.halo_inner + (rec.halo_extra or 0)) / HALO_TILES * size; a.y_scale = a.x_scale
          a.color = shade(CFG.halo_inner_tint, light * k.light)
        end
        if b and b.valid and b.visible then
          b.x_scale = (CFG.halo_outer + (rec.halo_extra or 0)) / HALO_TILES * size; b.y_scale = b.x_scale
          b.color = shade(CFG.halo_outer_tint, light * k.light)
        end
      end
    else
      storage.sun_lit[unit] = nil
    end
  end
end

local function created_by(kind, name)
  local ok, h = pcall(prototypes.get_history, kind, name)
  return ok and h and h.created or nil
end

-- What other mods put on this planet that a sun changes: localised lines (empty: nothing found).
-- (Only what the data stage can tell; a mod's own scripts reading the time of day cannot be known.)
function SU.affected(planet, surface)
  local lines = {}
  local m = mod_data()
  local pmod = created_by("planet", planet)
  local modded = pmod and not CFG.vanilla[pmod]
  if modded then
    lines[#lines + 1] = { "iosys-msg.sun-affects-planet", pmod }
    if m.lightning and m.lightning[planet] then lines[#lines + 1] = { "iosys-msg.sun-affects-lightning", pmod } end
  end
  for _, name in pairs(m.dark_spawners or {}) do
    local mod = created_by("unit-spawner", name)
    if mod and not CFG.vanilla[mod] and surface and surface.count_entities_filtered({ name = name, limit = 1 }) > 0 then
      lines[#lines + 1] = { "iosys-msg.sun-affects-spawner", name, mod }
    end
  end
  return lines
end

local function tell(force, planet, surface)
  local key = force.index .. ":" .. planet
  if storage.sun_warned[key] then return end
  local lines = SU.affected(planet, surface)
  if not lines[1] then return end -- (looked at again next time: a night nest may come later)
  storage.sun_warned[key] = true
  force.print({ "iosys-msg.sun-affects-intro", planet })
  for _, l in ipairs(lines) do force.print(l) end
  force.print({ "iosys-msg.sun-affects-exclude", { "mod-setting-name." .. S.SETTING_SUN_EXCLUDED }, planet })
end

local function come_up(planet, surface, forces)
  local sun = storage.suns[planet]
  -- (the time of day before it turns to noon, counted on from here)
  sun.daytime, sun.since, sun.frozen = surface.daytime, game.tick, surface.freeze_daytime
  surface.always_day = true
  sun.ours = true
  flash(surface)
  start_lightning(planet, surface)
  gather_plants(surface, game.tick)
  for _, force in pairs(forces) do tell(force, planet, surface) end
end

local function go_down(planet, surface)
  local sun = storage.suns[planet]
  local t, frozen = sun.since and real_daytime(sun, surface, game.tick), sun.frozen
  sun.ours, sun.daytime, sun.since, sun.frozen = nil, nil, nil, nil
  storage.sun_chunks[surface.index] = nil
  storage.sun_plants[surface.index] = nil
  if surface.always_day then
    surface.always_day = false
    -- the day goes on where it would have been (always day set it to noon and froze it)
    -- (a sun up from before this was counted: the day just runs again)
    if t then surface.daytime, surface.freeze_daytime = t, frozen == true else surface.freeze_daytime = false end
    darken(surface)
  end
end

------------------------------------------------------------------------------------------------
-- Every C.interval ticks
------------------------------------------------------------------------------------------------
-- How much of the planet's night it is now (0 by day, 1 at night), by its own time of day.
local function night_now(planet, surface)
  local t = real_daytime(storage.suns[planet], surface, game.tick)
  return SU.night_part(t, surface.dusk, surface.evening, surface.morning, surface.dawn)
end
SU.night_now = night_now

-- The planets a space platform can stop over: those of some space connection (prototypes do not
-- change while the game runs, so they are counted once).
local reachable
local function reachable_planets()
  if reachable then return reachable end
  reachable = { count = 0, names = {} }
  for _, c in pairs(prototypes.space_connection or {}) do
    for _, loc in pairs({ c.from, c.to }) do
      if loc and game.planets[loc.name] and not reachable.names[loc.name] then
        reachable.names[loc.name] = true
        reachable.count = reachable.count + 1
      end
    end
  end
  return reachable
end
-- The planets that count for the empire achievement: those a platform can stop over, not left out
-- by the map setting, and not always day without a sun of ours (one cannot be raised there).
function SU.empire_planets(excluded)
  local list = {}
  for name in pairs(reachable_planets().names) do
    local p = game.planets[name]
    local surface = p and p.surface
    local sun = storage.suns[name]
    if not excluded[name] and not (surface and surface.always_day and not (sun and sun.ours)) then list[#list + 1] = name end
  end
  table.sort(list)
  return list
end

function SU.update(dt)
  local excluded = SU.excluded()
  -- (preparing for the mod's removal: every sun goes down, whatever its switch)
  local removing = U.setting(S.UNINSTALL) == true
  local up = {} -- planet -> { [key] = group } that may be up and want to
  local forces = {} -- planet -> { force... } of those
  local surfaces = {} -- planet -> its surface
  local groups = SU.groups()
  for _, g in ipairs(groups) do
    local lead = g.lead
    for _, rec in ipairs(g.recs) do migrate(rec) end
    local reason, planet, surface = SU.blocked(lead, excluded)
    -- (without power only when none of them has any)
    if not reason and not lead.infinite then
      local powered = false
      for _, rec in ipairs(g.recs) do if not rec.no_power then powered = true end end
      if not powered then reason = "no-power" end
    elseif reason == "no-power" then
      for _, rec in ipairs(g.recs) do if not rec.no_power then reason = nil end end
      if not reason then
        local p = game.planets[planet]
        surface = p and p.surface
      end
    end
    local want = not removing and wanted(g)
    local boost = plant_wanted(g)
    -- (one sun for all of them: the same table on each record)
    local s = {
      state = reason or (want and "up" or "off"), planet = planet, want = want,
      boost = boost, plant = boost > 0 and "no-sun" or "off",
    }
    g.sun = s
    for _, rec in ipairs(g.recs) do rec.sun = s end
    if not reason and want then
      up[planet] = up[planet] or {}
      up[planet][g.key] = g
      forces[planet] = forces[planet] or {}
      forces[planet][lead.entity.force.index] = lead.entity.force
      surfaces[planet] = surface
    end
  end
  -- (one whose cheliophyll is dead, until it becomes its body: no sun)
  for _, rec in pairs(storage.condensers or {}) do
    if rec.dead and not rec.infinite then rec.sun = { state = "dead", want = false, boost = 0, plant = "off" } end
  end
  -- each planet: the suns still up in their order, then the new ones (paying to come up); they
  -- share the photons by how much of the night it is, then each pays for its plant growth
  local held, held_count = {}, 0 -- planet -> { [force index] = true } of the suns up now
  for planet, recs in pairs(up) do
    storage.suns[planet] = storage.suns[planet] or { order = {} }
    local sun = storage.suns[planet]
    local was, order, seen, new = {}, {}, {}, {}
    for i, unit in ipairs(sun.order) do
      -- (a save from before the links: a condenser's own sun is its link's now)
      local old = unit > 0 and storage.condensers[unit]
      if old and not old.infinite and old.link then unit = -old.link; sun.order[i] = unit end
      was[unit] = true
      if recs[unit] then order[#order + 1] = unit; seen[unit] = true end
    end
    for unit in pairs(recs) do if not seen[unit] then new[#new + 1] = unit end end
    table.sort(new)
    for _, unit in ipairs(new) do order[#order + 1] = unit end
    local lit = {}
    for _, unit in ipairs(order) do
      if was[unit] or pay(recs[unit], CFG.ignite) then lit[#lit + 1] = unit else recs[unit].sun.state = "ignite" end
    end
    local per = CFG.photons * night_now(planet, surfaces[planet])
    local paid = {}
    for _, unit in ipairs(lit) do
      local rec = recs[unit]
      if pay(rec, per / #lit * dt) then paid[#paid + 1] = unit else rec.sun.state = "ignite" end
    end
    sun.order = paid
    if paid[1] then
      local owners = {}
      for _, unit in ipairs(paid) do owners[recs[unit].lead.entity.force.index] = true end
      AC.suns_up(#paid, owners)
      -- since when each force has held it up without a break (a force that drops out starts again);
      -- held = the forces that have for a whole day of the planet (the sun never sets, the empire)
      local was_held, kept = sun.held_since or {}, {}
      local day = surfaces[planet].ticks_per_day
      local full = {}
      for index in pairs(owners) do
        kept[index] = was_held[index] or game.tick
        if day and game.tick - kept[index] >= day then full[index] = true end
      end
      sun.held_since = kept
      if next(full) then
        AC.sun_kept(full)
        held[planet] = full
        held_count = held_count + 1
      end
    end
    local boost = 0
    for i, unit in ipairs(paid) do
      local s = recs[unit].sun
      s.rank, s.sharers, s.share = i + 1, #paid, per / #paid
      if s.boost > 0 then
        local cost = s.boost * CFG.plant_cost
        if pay(recs[unit], cost * dt) then
          s.plant, s.plant_cost = "on", cost
          boost = boost + s.boost
        else
          s.plant = "starved"
        end
      end
    end
    sun.boost = boost
  end
  -- the planets' day on or off
  for planet, sun in pairs(storage.suns) do
    if not up[planet] then sun.order = {} end
    local p = game.planets[planet]
    local surface = p and p.surface
    if not surface then
      storage.suns[planet] = nil
    elseif sun.order[1] then
      if not sun.ours then come_up(planet, surface, forces[planet] or {}) end
      local l = storage.sun_plants[surface.index]
      if l then l.rate = (sun.boost or 0) / 100 end
    else
      if sun.ours then go_down(planet, surface) end
      storage.suns[planet] = nil
    end
  end
  -- every planet lit at once, each for a whole day of it (only looked at when as many planets are
  -- as could count; planets always day without a sun of ours do not count)
  if held_count > 0 then
    local needed = SU.empire_planets(excluded)
    if held_count >= #needed then AC.empire(held, needed) end
  end
  -- how many suns are up over each planet now, and its plant growth (for the windows)
  for _, g in ipairs(groups) do
    local s = g.sun
    local sun = s.planet and storage.suns[s.planet]
    s.count = sun and #sun.order or 0
    s.total = sun and sun.boost or 0
    for _, rec in ipairs(g.recs) do CH.show(rec) end
  end
  platform_light(groups)
  SU.refresh_panels()
end

function SU.tick(tick)
  if next(storage.sun_chunks) then lightning_tick() end
  if storage.sun_fades[1] then fades_tick(tick) end
  if tick % CFG.halo_every == 0 and storage.sun_lit and next(storage.sun_lit) then halos_tick(tick) end
  if storage.sun_planted and storage.sun_planted[1] then planted_tick(tick) end
  if next(storage.sun_plants) then plants_tick(tick) end
end

------------------------------------------------------------------------------------------------
-- What the windows show
------------------------------------------------------------------------------------------------
local STATE_DOT = {
  up = "green", ignite = "yellow", ["no-power"] = "red", dead = "red", unlinked = "red", moving = "yellow",
  research = "red", excluded = "red", ["no-surface"] = "red", ["already-day"] = "yellow",
}

local num = U.game_number

-- The sun's line (localised), or nil while it is off and nothing stands in its way. Without `full`
-- (the info panel under the mouse) only while it is up or turned on.
function SU.state_text(rec, full)
  local s = rec.sun
  if not s or s.state == "off" then return nil end
  if not full and not s.want and s.state ~= "up" then return nil end
  local text
  if s.state == "ignite" then
    text = { "iosys-gui.sun-state-ignite", CFG.ignite }
  else
    text = { "iosys-gui.sun-state-" .. s.state }
  end
  return { "", DOT[STATE_DOT[s.state] or "yellow"], " ", text }
end

-- The photons it uses a second now: all, its sun's and its plant growth's.
function SU.cost(rec)
  local s = rec.sun
  if not (s and s.state == "up") then return 0, 0, 0 end
  local sun, plant = s.share or 0, s.plant == "on" and s.plant_cost or 0
  return sun + plant, sun, plant
end

-- The planet's own time of day (the one the script counts under a sun) and the length of its day,
-- as a localised line.
function SU.time_text(planet)
  local p = game.planets[planet]
  local surface = p and p.surface
  if not surface then return nil end
  local sun = storage.suns[planet]
  local counted = sun and sun.since
  local t = counted and real_daytime(sun, surface, game.tick) or surface.daytime
  local frozen = counted and sun.frozen or not counted and surface.freeze_daytime
  local minutes = math.floor((surface.ticks_per_day or 25000) / 3600 * 10 + 0.5) / 10
  return { "iosys-gui.sun-time", SU.clock_text(t),
    { "iosys-gui.sun-phase-" .. SU.phase(t, surface.dusk, surface.evening, surface.morning, surface.dawn) },
    frozen and { "iosys-gui.sun-time-frozen" } or "", string.format("%g", minutes) }
end

-- The condenser's info panel: what its sun does, while it is up (nil otherwise). The lightning line
-- only on a planet with lightning.
function SU.info_lines(rec)
  local s = rec.sun
  if not (s and s.state == "up" and s.planet) then return nil end
  local total, sun, plant = SU.cost(rec)
  local lines = { { "iosys-gui.condenser-info-sun-up", SU.ordinal(s.rank or 2) } }
  -- (what it is spent on only while the plant growth takes some)
  if s.plant == "on" then
    lines[2] = { "iosys-gui.condenser-info-sun-cost-parts", num(total), num(sun), num(plant) }
  else
    lines[2] = { "iosys-gui.condenser-info-sun-cost", num(total) }
  end
  local t = SU.time_text(s.planet)
  if t then lines[#lines + 1] = { "iosys-gui.condenser-info-sun-time", t[2], t[3], t[4], t[5] } end
  lines[#lines + 1] = { "iosys-gui.condenser-info-sun-solar" }
  local p = game.planets[s.planet]
  local surface = p and p.surface
  local l = surface and storage.sun_plants[surface.index]
  local n, all = l and #l.list or 0, s.total or 0
  if s.plant == "on" then
    lines[#lines + 1] = { "iosys-gui.condenser-info-sun-plants", all, s.boost, n }
  elseif all > 0 then
    lines[#lines + 1] = { "iosys-gui.condenser-info-sun-plants-others", all, n }
  else
    lines[#lines + 1] = { "iosys-gui.condenser-info-sun-plants-off", n }
  end
  local L = mod_data().lightning
  if L and L[s.planet] then lines[#lines + 1] = { "iosys-gui.condenser-info-sun-lightning" } end
  return lines
end

-- For the line over the condenser's alt-mode text: "(dot) Second sun" while it is up.
function SU.alt_text(rec)
  local s = rec.sun
  if s and s.state == "up" then return { "iosys-gui.sun-alt", "[img=utility/status_working]", SU.ordinal(s.rank or 2) } end
end

local PANEL = "iosys_sun_panel"
local handlers = {}

-- A time of day as a clock (0 noon "12:00", 0.5 midnight "00:00").
function SU.clock_text(t)
  local m = math.floor(((t * 24 + 12) % 24) * 60 + 1e-6) % (24 * 60) -- (a clock shows the minute it is in)
  return string.format("%02d:%02d", math.floor(m / 60), m % 60)
end

-- Which part of the planet's day a time is: day, evening, night or morning.
function SU.phase(t, dusk, evening, morning, dawn)
  if t < dusk or t >= dawn then return "day" end
  if t < evening then return "evening" end
  if t <= morning then return "night" end
  return "morning"
end

-- What its sun takes a second (localised): now, at midnight and over a whole day, shared by the suns
-- up with it (or that would be, when it came up). nil when it is not over a planet.
function SU.cost_text(rec)
  local s = rec.sun
  local planet = s and s.planet
  local p = planet and game.planets[planet]
  local surface = p and p.surface
  if not surface then return nil end
  local n = s.state == "up" and s.sharers or (s.count or 0) + 1
  local now = s.state == "up" and s.share or CFG.photons * night_now(planet, surface) / n
  local day = SU.day_part(surface.dusk, surface.evening, surface.morning, surface.dawn)
  return { "iosys-gui.sun-cost", num(now), num(CFG.photons / n), num(CFG.photons * day / n) }
end

-- A section's title bar, as in the game's own windows.
local function head(parent, name, caption)
  local bar = parent.add({ type = "frame", name = name, style = "subheader_frame" })
  bar.style.horizontally_stretchable = true
  bar.add({ type = "label", name = "title", style = "subheader_caption_label", caption = caption }) -- (not "caption": a frame's own)
  return bar
end

local function body(parent, name)
  local f = parent.add({ type = "flow", name = name, direction = "vertical" })
  f.style.padding = { 8, 12, 10, 12 }
  f.style.vertical_spacing = 6
  return f
end

local function label(parent, name)
  local l = parent.add({ type = "label", name = name })
  l.style.single_line = false
  l.style.maximal_width = 320
  return l
end

-- "Controlled by circuit: [R] [G]" (or another caption): the wires a control reads, or writes.
local function wire_row(parent, unit, which, caption, tip)
  local row = parent.add({ type = "flow", name = "wires", direction = "horizontal" })
  row.style.vertical_align = "center"
  row.style.horizontal_spacing = 8
  row.add({ type = "label", caption = caption, tooltip = tip })
  for _, color in ipairs({ "red", "green" }) do
    flib_gui.add(row, {
      type = "checkbox", name = color, caption = { "iosys-gui.wire-" .. color }, tooltip = tip, state = false,
      tags = { unit = unit, which = which, wire = color },
      handler = { [defines.events.on_gui_checked_state_changed] = handlers.wire },
    })
  end
  -- (the signal's value on the wires chosen: what it reads, or what it sends)
  row.add({ type = "label", name = "signal_value" }) -- (not "value": an element's own property)
end

-- The R and G of a row, and the signal's value beside them (value: nil while no wire is chosen).
local function set_wires(row, wires, enabled, name, value)
  for _, color in ipairs({ "red", "green" }) do
    local box = row[color]
    if box then
      box.state = wires ~= nil and wires[color] == true
      box.enabled = enabled
    end
  end
  local l = row.signal_value -- (none on a panel of an older version)
  if l then
    l.visible = value ~= nil
    if value then l.caption = U.signal_text(name, value) end
  end
end

-- The sun button's tooltip: what it does, and other mods' things on this planet it changes.
local function sun_tip(rec)
  local tip = { "", { "iosys-gui.sun-button-tip", CFG.ignite, CFG.photons } }
  if SU.by_circuit(rec.sun_wires) then tip = { "", { "iosys-gui.sun-button-circuit" }, "\n", tip } end
  local planet = rec.sun and rec.sun.planet
  if planet then
    local p = game.planets[planet]
    local lines = SU.affected(planet, p and p.surface)
    if lines[1] then
      tip[#tip + 1] = "\n\n"
      tip[#tip + 1] = { "iosys-gui.sun-affects-title" }
      for _, a in ipairs(lines) do tip[#tip + 1] = "\n"; tip[#tip + 1] = a end
    end
  end
  return tip
end

-- Brings the panel's numbers, captions and switches up to date (the elements stay, so a slider
-- being dragged or a number being typed is not lost).
local function fill(frame, rec)
  local inner = frame.inner
  if not inner then return end
  local e = rec.entity
  local s = rec.sun or { state = "off", count = 0, boost = 0, plant = "off", total = 0 }
  local researched = U.researched(e.force, S.TECH_SUN)
  -- all it uses a second
  local total, sun, plant = SU.cost(rec)
  frame.total.caption = s.state == "up"
    and { "iosys-gui.panel-total", num(total), { "iosys-gui.panel-total-parts", SU.ordinal(s.rank or 2), num(sun), num(plant) } }
    or { "iosys-gui.panel-total", "0", "" }
  -- the sun
  inner.sun_head.title.caption = { "iosys-gui.sun-header", SU.ordinal(s.state == "up" and s.rank or (s.count or 0) + 2) }
  local box = inner.sun
  box.button.caption = rec.sun_switch and { "iosys-gui.sun-off-plain" } or { "iosys-gui.sun-on-plain" }
  box.button.tooltip = sun_tip(rec)
  box.button.enabled = researched and not SU.by_circuit(rec.sun_wires)
  -- (pressed while on: by the circuit, while its signal turns it on)
  box.button.toggled = SU.by_circuit(rec.sun_wires) and s.want == true or not SU.by_circuit(rec.sun_wires) and rec.sun_switch == true
  box.status.caption = SU.state_text(rec, true) or { "iosys-gui.sun-state-off" }
  local orbit = U.orbit_planet(e.surface)
  local time = orbit and SU.time_text(orbit)
  box.time.visible = time ~= nil
  if time then box.time.caption = time end
  local cost = SU.cost_text(rec)
  box.cost.visible = cost ~= nil
  if cost then box.cost.caption = cost end
  set_wires(box.wires, rec.sun_wires, researched, S.SIGNAL_SUN,
    SU.by_circuit(rec.sun_wires) and circuit_value(e, rec.sun_wires, S.SIGNAL_SUN) or nil)
  -- plant growth
  box = inner.plant
  local circuit = SU.by_circuit(rec.plant_wires)
  box.button.caption = rec.plant_on and { "iosys-gui.plant-off" } or { "iosys-gui.plant-on" }
  box.button.enabled = researched and not circuit
  box.button.toggled = circuit and (s.boost or 0) > 0 or not circuit and rec.plant_on == true
  local slider = box.strength.slider
  slider.enabled = researched and not circuit
  local strength = circuit and (s.boost or 0) or SU.boost_of(rec)
  if not circuit and slider.slider_value ~= strength then slider.slider_value = strength end
  box.strength.percent.caption = { "iosys-gui.plant-percent", strength }
  if s.plant == "starved" then
    box.cost.caption = { "", DOT.yellow, " ", { "iosys-gui.plant-starved" } }
  elseif s.plant == "no-sun" then
    box.cost.caption = { "", DOT.yellow, " ", { "iosys-gui.plant-no-sun" } }
  else
    box.cost.caption = { "iosys-gui.plant-cost", num(strength * CFG.plant_cost), s.total or 0 }
  end
  set_wires(box.wires, rec.plant_wires, researched, S.SIGNAL_PLANT,
    circuit and circuit_value(e, rec.plant_wires, S.SIGNAL_PLANT) or nil)
  -- the signal out (what it sends now: the hidden combinator's value)
  local sending = SU.by_circuit(rec.activity_wires) and rec.signal and rec.signal.valid
  set_wires(inner.out.wires, rec.activity_wires, true, S.SIGNAL_ACTIVITY, sending and (rec.signal_value or 0) or nil)
end

-- Beside the condenser's window (from on_gui_opened).
function SU.open_panel(player, entity)
  local old = player.gui.relative[PANEL]
  if old then old.destroy() end
  local rec = storage.condensers and storage.condensers[entity.unit_number]
  if not rec then return end
  local unit = entity.unit_number
  local frame = player.gui.relative.add({
    type = "frame", name = PANEL, direction = "vertical", caption = { "iosys-gui.panel-title" },
    anchor = { gui = defines.relative_gui_type.assembling_machine_gui, position = defines.relative_gui_position.right, name = entity.name },
    tags = { unit = unit },
  })
  local total = label(frame, "total")
  total.style.bottom_margin = 4
  local inner = frame.add({ type = "frame", name = "inner", style = "inside_shallow_frame", direction = "vertical" })
  -- the sun
  head(inner, "sun_head", "")
  local box = body(inner, "sun")
  flib_gui.add(box, {
    type = "button", name = "button", tags = { unit = unit },
    handler = { [defines.events.on_gui_click] = handlers.sun_toggle },
  })
  label(box, "status") -- (not "state": an element's own)
  label(box, "time")
  label(box, "cost")
  wire_row(box, unit, "sun", { "iosys-gui.circuit-control" }, { "iosys-gui.sun-circuit-tip" })
  -- plant growth
  head(inner, "plant_head", { "iosys-gui.plant-title" })
  box = body(inner, "plant")
  flib_gui.add(box, {
    type = "button", name = "button", tooltip = { "iosys-gui.plant-button-tip", CFG.plant_cost },
    tags = { unit = unit },
    handler = { [defines.events.on_gui_click] = handlers.plant_toggle },
  })
  local row = box.add({ type = "flow", name = "strength", direction = "horizontal" })
  row.style.vertical_align = "center"
  row.add({ type = "label", caption = { "iosys-gui.plant-strength" }, tooltip = { "iosys-gui.plant-strength-tip" } })
  flib_gui.add(row, {
    type = "slider", name = "slider", minimum_value = 0, maximum_value = CFG.plant_max, value = SU.boost_of(rec),
    value_step = CFG.plant_step, discrete_values = true, tooltip = { "iosys-gui.plant-strength-tip" },
    tags = { unit = unit },
    handler = { [defines.events.on_gui_value_changed] = handlers.plant_strength },
  })
  local percent = row.add({ type = "label", name = "percent" })
  percent.style.minimal_width = 48
  label(box, "cost")
  wire_row(box, unit, "plant", { "iosys-gui.circuit-control" }, { "iosys-gui.plant-circuit-tip" })
  -- the signal out
  head(inner, "out_head", { "iosys-gui.output-title" })
  box = body(inner, "out")
  wire_row(box, unit, "activity", { "iosys-gui.activity-read" }, { "iosys-gui.activity-read-tip" })
  -- the test condenser: counted as this many photon cannons for the beam (scripts/beam.lua)
  if rec.infinite then
    head(inner, "test_head", { "iosys-gui.test-title" })
    box = body(inner, "test")
    row = box.add({ type = "flow", direction = "horizontal" })
    row.style.vertical_align = "center"
    row.add({ type = "label", caption = { "iosys-gui.sun-test-cannons" }, tooltip = { "iosys-gui.sun-test-cannons-tip" } })
    local field = flib_gui.add(row, {
      type = "textfield", name = "iosys_test_cannons", text = tostring(rec.test_cannons or 0),
      numeric = true, allow_decimal = false, allow_negative = false, lose_focus_on_confirm = true,
      tooltip = { "iosys-gui.sun-test-cannons-tip" }, tags = { unit = unit },
      handler = { [defines.events.on_gui_text_changed] = handlers.test_cannons },
    }).iosys_test_cannons
    field.style.width = 80
  end
  fill(frame, rec)
end

function SU.refresh_panels()
  for _, player in pairs(game.connected_players) do
    local frame = player.gui.relative[PANEL]
    if frame then
      local opened = player.opened
      local rec = storage.condensers and storage.condensers[frame.tags.unit]
      if rec and rec.entity.valid and opened == rec.entity then
        -- (a panel of an older version: made again)
        if frame.inner then fill(frame, rec) else SU.open_panel(player, rec.entity) end
      end
    end
  end
end

local function rec_of(e)
  local player = game.get_player(e.player_index)
  local rec = storage.condensers and storage.condensers[e.element.tags.unit]
  if not (player and rec and rec.entity.valid and rec.entity.force == player.force) then return end
  return player, rec
end

handlers.sun_toggle = function(e)
  local player, rec = rec_of(e)
  if not rec then return end
  rec.sun_switch = not rec.sun_switch or nil
  L.share_settings(rec) -- (the others of its link: the same)
  SU.update(0) -- (at once: it pays to come up, but no time has gone by)
end

handlers.plant_toggle = function(e)
  local player, rec = rec_of(e)
  if not rec then return end
  rec.plant_on = not rec.plant_on or nil
  L.share_settings(rec)
  SU.update(0)
end

handlers.plant_strength = function(e)
  local player, rec = rec_of(e)
  if not rec then return end
  local v = math.floor(e.element.slider_value / CFG.plant_step + 0.5) * CFG.plant_step
  rec.plant_boost = math.max(0, math.min(CFG.plant_max, v))
  L.share_settings(rec)
  local percent = e.element.parent.percent
  if percent then percent.caption = { "iosys-gui.plant-percent", rec.plant_boost } end
end

-- An R or G checkbox: the wires the sun or plant growth reads, or the activity goes out on.
handlers.wire = function(e)
  local player, rec = rec_of(e)
  if not rec then return end
  local which, color = e.element.tags.which, e.element.tags.wire
  local key = which == "sun" and "sun_wires" or which == "plant" and "plant_wires" or "activity_wires"
  local wires = rec[key] or {}
  wires[color] = e.element.state or nil
  rec[key] = SU.by_circuit(wires) and wires or nil
  if which == "activity" then CH.wire_activity(rec) else L.share_settings(rec); SU.update(0) end
end

handlers.test_cannons = function(e)
  local player, rec = rec_of(e)
  if not (rec and rec.infinite) then return end
  local n = math.floor(tonumber(e.element.text) or 0)
  rec.test_cannons = n > 0 and n or nil
end

flib_gui.add_handlers(handlers, nil, "iosys_sun")

return SU
