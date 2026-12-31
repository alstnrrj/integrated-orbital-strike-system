local S = require("shared")
local U = {}

-- Countdown numbers (the "iosys-countdown-digits" setting): the seconds left shown to this many
-- decimal places, rounded up so they reach 0 as it lands, and how often (ticks) each is written again.
U.COUNTDOWN_EVERY = { [0] = 10, [1] = 6, [2] = 1, [3] = 1 }
function U.countdown_digits(player)
  local d = tonumber(U.player_setting(player, "iosys-countdown-digits", "0")) or 0
  return U.COUNTDOWN_EVERY[d] and d or 0
end
function U.countdown_text(ticks, digits)
  ticks = math.max(0, ticks)
  if not digits or digits <= 0 then return tostring(math.ceil(ticks / 60)) end
  local m = 10 ^ digits
  -- (at least 0: the small nudge down would give "-0.00" as it lands)
  return string.format("%." .. digits .. "f", math.max(0, math.ceil(ticks * m / 60 - 1e-9)) / m)
end

function U.quality_mult(entity_or_proto)
  local q = entity_or_proto and entity_or_proto.quality or entity_or_proto
  if type(q) == "string" then q = prototypes.quality[q] end
  return (q and q.default_multiplier) or 1
end

function U.quality_level(name)
  local q = name and prototypes.quality[name]
  return q and q.level or 0
end

-- Name of the planet a platform surface is parked at, or nil while travelling.
-- Asked very often (every building's state, the queue), and the asking is dear (the platform and its
-- location are looked up each time), so each surface's answer is kept until the platform leaves or
-- arrives (U.forget_orbit, from on_space_platform_changed_state and on_surface_deleted) or the whole
-- cache is let go (every 10 seconds, in case). It only keeps what the game itself says, so it is not
-- saved: after loading it is filled again the same way.
local orbit_cache = {} -- surface index -> planet name, or false (not parked over a planet)
local function find_orbit(surface)
  local platform = surface and surface.platform
  if not platform then return nil end
  local loc = platform.space_location
  if not loc then return nil end
  if not (game.planets[loc.name]) then return nil end
  return loc.name
end
function U.orbit_planet(surface)
  local index = surface and surface.index
  if not index then return find_orbit(surface) end
  local v = orbit_cache[index]
  if v == nil then
    v = find_orbit(surface) or false
    orbit_cache[index] = v
  end
  return v or nil
end
-- The same by the surface's index (for those who keep it: nothing is asked of the game when the
-- answer is kept).
function U.orbit_planet_at(index)
  local v = orbit_cache[index]
  if v == nil then
    v = find_orbit(game.surfaces[index]) or false
    orbit_cache[index] = v
  end
  return v or nil
end
function U.forget_orbit(index)
  if index then orbit_cache[index] = nil else orbit_cache = {} end
end

-- Name of the planet a (planet) surface belongs to.
function U.surface_planet(surface)
  local planet = surface and surface.planet
  return planet and planet.name or nil
end

-- A player's view goes to a place they clicked for. With GUI Unifyer (the same for everyone in a game) a
-- moment later (U.look_tick), not in the click's own tick: it counts what happens and looks at the count
-- every 6 ticks, and two at once (the click and the change of surface) leave the count stuck on the
-- server, so whoever joins later desyncs. The tick after its next look: 1 to 7 ticks.
local LOOK_EVERY = 6
local function look(player, surface, position)
  pcall(player.set_controller, { type = defines.controllers.remote, surface = surface, position = position })
end
function U.look_at(player, surface, position)
  if not script.active_mods["GUI_Unifyer"] then return look(player, surface, position) end
  storage.looks = storage.looks or {}
  storage.looks[player.index] = { surface = surface.index, position = position, at = (math.floor(game.tick / LOOK_EVERY) + 1) * LOOK_EVERY + 1 }
end
function U.look_tick(tick)
  for index, l in pairs(storage.looks) do
    if tick >= l.at then
      storage.looks[index] = nil
      local player, surface = game.get_player(index), game.surfaces[l.surface]
      if player and player.connected and surface then
        look(player, surface, l.position)
      end
    end
  end
  if not next(storage.looks) then storage.looks = nil end
end

function U.distance(a, b)
  local dx, dy = a.x - b.x, a.y - b.y
  return math.sqrt(dx * dx + dy * dy)
end

function U.gps(position, surface)
  return string.format("[gps=%d,%d,%s]", math.floor(position.x), math.floor(position.y), surface.name)
end

function U.researched(force, tech)
  local techs = force.technologies
  local t = techs and techs[tech]
  return t ~= nil and t.researched
end

-- Whether a research is finished by a condition (not a science pack one: it may have been turned
-- into one by the startup settings, S.SETTING_TRIGGER_PACKS). False when it is not there.
function U.trigger_research(tech)
  local p = prototypes.technology[tech]
  return p ~= nil and p.research_trigger ~= nil
end

-- Completes a research finished by a script (its prerequisites done).
function U.complete_research(force, tech)
  local t = force.technologies[tech]
  if not t or t.researched then return end
  if not pcall(force.script_trigger_research, tech) or not t.researched then t.researched = true end
end

function U.friendly(force, other)
  if not other then return false end
  -- Trees, rocks and other neutral things are never spared.
  if other.name == "neutral" then return false end
  return other == force or force.is_friend(other)
end

-- "2.6 GJ", "350 MJ", "500 kJ"
function U.format_energy(j)
  local units = { { 1e9, "GJ" }, { 1e6, "MJ" }, { 1e3, "kJ" } }
  for _, u in pairs(units) do
    if j >= u[1] then
      local v = j / u[1]
      local s = v >= 100 and string.format("%d", math.floor(v + 0.5)) or string.format("%.1f", v)
      return s .. " " .. u[2]
    end
  end
  return string.format("%d J", math.floor(j + 0.5))
end

-- Numbers the way the game's tooltips show them, to three significant digits:
-- 660, 40.5, 1.56k, 1.5k, 1.0k, 21.1k, 20k, 165k, 2.5M.
local function three_digits(x, keep_decimal)
  if x >= 99.95 then return string.format("%d", math.floor(x + 0.5)) end
  if x >= 9.995 then return (string.format("%.1f", x):gsub("%.0$", "")) end
  local s = string.format("%.2f", x):gsub("0$", "")
  if not keep_decimal then s = s:gsub("%.0$", "") end
  return s
end
local SUFFIXES = { { 1e12, "T" }, { 1e9, "G" }, { 1e6, "M" }, { 1e3, "k" } }
function U.game_number(v)
  local sign = v < 0 and "-" or ""
  v = math.abs(v)
  if v < 999.5 then return sign .. three_digits(v) end
  for _, u in ipairs(SUFFIXES) do
    if v >= u[1] * 0.9995 then return sign .. three_digits(v / u[1], true) .. u[2] end
  end
  return sign .. three_digits(v)
end

-- A whole number with a space between thousands: 1700 -> "1 700" (user, 2026-12-09: an asteroid's mass).
function U.spaced_number(v)
  local s = string.format("%d", math.floor(math.abs(v) + 0.5))
  s = s:reverse():gsub("(%d%d%d)", "%1 "):reverse():gsub("^ ", "")
  return (v < 0 and "-" or "") .. s
end

-- A circuit signal's value beside the R and G of a panel: "[virtual-signal=name] 12".
function U.signal_text(name, v)
  return "[virtual-signal=" .. name .. "] " .. U.game_number(v or 0)
end

-- Charge and capacity with one unit for both: "15.1", "15.1", "GJ".
function U.energy_pair(j, cap)
  local unit, div = "J", 1
  for _, u in ipairs({ { 1e12, "TJ" }, { 1e9, "GJ" }, { 1e6, "MJ" }, { 1e3, "kJ" } }) do
    if cap >= u[1] then unit, div = u[2], u[1]; break end
  end
  return three_digits(j / div), three_digits(cap / div), unit
end

-- Per-player setting, with a default when it cannot be read.
function U.player_setting(player, name, default)
  local s = settings.get_player_settings(player)[name]
  if s and s.value ~= nil then return s.value end
  return default
end

-- Thunderstrike marker colour: blue, or red for the red sprite kind.
function U.thunder_color(alpha, kind)
  local c = kind == "red" and { 1, 0.12, 0.15 } or { 0.25, 0.6, 1 }
  if alpha then c[4] = alpha end
  return c
end

-- Startup setting value (game rules, fixed for the whole game).
-- A map setting (changeable in game) or, failing that, a startup setting.
function U.setting(name)
  local s = (settings.global and settings.global[name]) or settings.startup[name]
  return s and s.value
end

-- Which weapons are in the game (startup settings "iosys-enable-<weapon>").
function U.weapon_enabled(weapon)
  if not S.WEAPON_INFO[weapon] then return false end
  return U.setting("iosys-enable-" .. weapon) ~= false
end

-- Deals damage around a position. Segmented units (demolishers) are hit once, on the whole unit.
-- falloff(d) returns the damage for an entity at distance d (or nil to skip).
-- Distance from a point to the nearest edge of an entity's body (0 when inside it). sy (optional): an
-- oval's height for its width (north to south counted 1 / sy times as far: within r of it is inside an
-- oval r wide and r x sy tall).
function U.edge_distance(position, e, sy)
  local bb = e.bounding_box
  if not (bb and bb.left_top) then return U.oval_distance(position, e.position, sy) end
  local x = math.max(bb.left_top.x - position.x, 0, position.x - bb.right_bottom.x)
  local y = math.max(bb.left_top.y - position.y, 0, position.y - bb.right_bottom.y) / (sy or 1)
  return math.sqrt(x * x + y * y)
end
-- n points round an oval rx wide and ry tall (half sizes) about c ({ x, y }), for lines between them.
function U.oval_points(c, rx, ry, n)
  local pts = {}
  for i = 0, n - 1 do
    local a = 2 * math.pi * i / n
    pts[#pts + 1] = { x = c.x + rx * math.cos(a), y = c.y + ry * math.sin(a) }
  end
  return pts
end
-- U.distance with north to south counted 1 / sy times as far (sy nil: the plain distance).
function U.oval_distance(a, b, sy)
  local dx, dy = a.x - b.x, (a.y - b.y) / (sy or 1)
  return math.sqrt(dx * dx + dy * dy)
end

-- Enemies whose death counts as a kill: units, nests, worms, spiders, demolishers and enemy turrets.
local KILL_TYPES = {
  ["unit"] = true, ["unit-spawner"] = true, ["turret"] = true, ["spider-unit"] = true, ["segmented-unit"] = true,
  ["ammo-turret"] = true, ["electric-turret"] = true, ["fluid-turret"] = true, ["artillery-turret"] = true,
}
function U.counts_as_kill(e, force)
  return KILL_TYPES[e.type] == true and e.force ~= nil and force.is_enemy(e.force)
end

-- What is left of an amount of damage of a type for a prototype, by its resistance (as the game
-- works it out: the flat decrease first, then the percentage).
function U.damage_after(proto, damage_type, amount)
  local r = proto and proto.resistances and proto.resistances[damage_type]
  if not r then return amount end
  return math.max(0, amount - (r.decrease or 0)) * (1 - (r.percent or 0))
end

-- What the parts of a hit ({ type, amount, pierce, pierce_flat } each, see S.rod_parts) do to a
-- prototype, all together: for each kind of damage the flat reduction first, then the percentage,
-- each less the share the hit goes through (pierce_flat, pierce). mult (optional): on every amount.
-- (The same for everything: where the game itself would take all of a hit -- a resistance of 100 %
-- on anything but a segmented unit -- U.deal_part takes what the hit pierces off the health itself.
-- The fourth argument of older callers is not used any more.)
function U.through(proto, parts, mult)
  local total = 0
  for _, p in ipairs(parts) do
    local amount = p.amount * (mult or 1)
    local r = proto and proto.resistances and proto.resistances[p.type]
    if r then
      amount = math.max(0, amount - (r.decrease or 0) * (1 - (p.pierce_flat or 0))) * (1 - (r.percent or 0) * (1 - (p.pierce or 0)))
    end
    total = total + amount
  end
  return total
end

-- Deals one part of a hit to an entity (not a segmented unit) for a force; returns what it took.
-- Against a resistance of 100 % the game lets nothing through, whatever is handed to it (measured:
-- tools/repro/iosys-repro-immune -- but it still tells of the hit, with nothing dealt, so what
-- hangs on being hit goes on). There the part is dealt as it is, for that, and what it pierces is
-- taken off the health by the mod; an entity that has none left is killed for the force.
function U.deal_part(e, proto, part, force)
  local r = proto and proto.resistances and proto.resistances[part.type]
  if not (r and (r.percent or 0) >= 1) then
    return e.damage(U.raw_for(proto, part), force, part.type) or 0
  end
  local done = e.damage(part.amount, force, part.type) or 0
  local through = U.through(proto, { part })
  if through <= 0 or not e.valid then return done end
  local health = e.health or 0
  if health - through <= 0 then
    e.die(force)
    return done + health
  end
  e.health = health - through
  return done + through
end

-- The amount to hand to the game for one part of a hit, so that what is left after the game's own
-- resistance is what the part does with its piercing (U.through). Without piercing, or against
-- a resistance of 100 %: the amount itself.
function U.raw_for(proto, part)
  local r = proto and proto.resistances and proto.resistances[part.type]
  if not r or ((part.pierce or 0) <= 0 and (part.pierce_flat or 0) <= 0) then return part.amount end
  local percent = r.percent or 0
  if percent >= 1 then return part.amount end
  return U.through(proto, { part }) / (1 - percent) + (r.decrease or 0)
end

-- What a hit does to a segmented unit (a demolisher). The game's own damage on such a unit
-- (LuaSegmentedUnit.damage) takes all of the amount, whatever its resistance (measured in the game:
-- tools/repro/iosys-repro-worm), so the resistance is worked out here, before the damage is dealt.
-- ignore (optional, 0..1): the share of what the resistance would take that gets through all the
-- same (for a weapon that pierces armour; nothing does yet).
function U.segmented_damage(su, damage_type, amount, ignore)
  local after = U.damage_after(su.prototype, damage_type, amount)
  if ignore and ignore > 0 then after = after + (amount - after) * math.min(1, ignore) end
  return after
end

-- Whether an enemy is one that moves (a biter, a spitter, a pentapod; not a nest or a worm).
-- Such enemies killed by orbital weapons count for the enemy movement prediction research.
function U.is_mobile(e)
  return e.type == "unit" or e.type == "spider-unit"
end

-- Whether a damaged thing died (an entity is gone at once; a segmented unit may linger at 0 health).
function U.died(obj)
  return not obj.valid or (obj.health or 1) <= 0
end

-- Deals damage around a position. falloff(d) gives the amount at distance d (nil or 0: none),
-- or the parts of the hit there (a list, see U.through: several kinds of damage, with piercing).
-- (It is also given what is hit: falloff(d, entity), and falloff(d, segment, unit, n) once for a
-- segmented unit, d to its nearest segment and n its segments within the radius -- for a hit that is
-- not the same for everything, as the beam's on what it heated and on the part of a body under it.)
-- d is measured to the entity's centre, or to the nearest edge of its body when by_edge is set.
-- Returns the hit things: unit number (or "su<n>" for a segmented unit) -> the entity that was hit,
-- how many enemies it killed (see U.counts_as_kill), the damage dealt to enemies (after resistances)
-- and what died, for the achievements (nil when nothing did, see U.note_death).
-- spare(e): optional, true for things that are left alone.
-- later(d): optional, a number for what is to be hit later instead (a segmented unit by its nearest
-- segment): what is found is kept in lists by that number, the fifth thing returned
-- ({ [n] = list } or nil), to be hit with U.deal_later -- the rods' shockwave hits each ring of
-- its area as it goes by, of what was there when the rod landed.
-- Everything found is hit (or kept) once: a segmented unit once, whatever its segments.
local function hit_one(r, e, d, force, damage_type, falloff)
  local amount = falloff(d, e)
  local parts = type(amount) == "table" and amount or nil
  if parts then amount = parts[1] and 1 or 0 end
  if not (amount and amount > 0) then return end
  if e.unit_number then r.hit[e.unit_number] = e end
  local counted = U.counts_as_kill(e, force)
  local enemy = e.force ~= nil and force.is_enemy(e.force)
  local name = e.name
  local owner = e.type == "character" and (e.player or e.associated_player) or nil
  local mobile = counted and U.is_mobile(e)
  local done
  if parts then
    -- (each kind of damage on its own; what the hit pierces is added before the game takes it off)
    local proto = e.prototype
    done = 0
    for _, p in ipairs(parts) do
      if e.valid then done = done + U.deal_part(e, proto, p, force) end
    end
  else
    done = e.damage(amount, force, damage_type)
  end
  if enemy then r.dealt = r.dealt + (done or 0) end
  if counted and U.died(e) then
    r.kills = r.kills + 1
    r.died = U.note_death(r.died, name, nil, mobile)
  elseif owner then
    -- (a player's character that was hit, dead or not: for the achievement)
    r.died = U.note_death(r.died, nil, owner.index)
  end
end

local function hit_unit(r, s, force, damage_type, falloff)
  local amount = falloff(s.d, s.entity, s.unit, s.n)
  local kind = damage_type
  if type(amount) == "table" then
    -- (the parts of the hit: worked out here, the game takes no resistance off a segmented unit)
    kind = amount[1] and amount[1].type or damage_type
    amount = U.through(s.unit.prototype, amount)
  elseif amount then
    amount = U.segmented_damage(s.unit, damage_type, amount)
  end
  if not (amount and amount > 0) then return end
  r.hit["su" .. s.unit.unit_number] = s.entity
  local name = s.unit.prototype.name
  local done = s.unit.damage(amount, force, kind)
  if s.counted then r.dealt = r.dealt + (done or 0) end
  if s.counted and U.died(s.unit) then
    r.kills = r.kills + 1
    r.died = U.note_death(r.died, name)
  end
end

-- The kinds of entity that never have health (those not an EntityWithHealth in the game's prototype
-- documentation, 2.0): left out as the area is searched. Where rods land one after another the
-- explosions, flying stones, fires and corpses of those before were most of what was found (about
-- 800 a rod, 8 of them with health), each asked in turn whether it has health.
local NO_HEALTH_TYPES = {
  "arrow", "artillery-flare", "artillery-projectile", "beam", "character-corpse", "cliff", "corpse",
  "deconstructible-tile-proxy", "entity-ghost", "explosion", "fire", "highlight-box", "item-entity",
  "item-request-proxy", "lightning", "particle-source", "projectile", "rail-remnants", "resource",
  "rocket-silo-rocket", "rocket-silo-rocket-shadow", "smoke-with-trigger", "speech-bubble", "sticker",
  "stream", "tile-ghost",
}
-- sy (optional): it hits an oval radius wide and radius x sy tall instead of a circle (d is counted so).
function U.area_damage(surface, position, radius, force, damage_type, falloff, skip_rocks, by_edge, spare, later, sy)
  local ff = U.setting("iosys-friendly-fire")
  local segmented, order = {}, {}
  local r = { hit = {}, kills = 0, dealt = 0 }
  local kept
  local function keep(n, x)
    kept = kept or {}
    local list = kept[n]
    if not list then list = {}; kept[n] = list end
    list[#list + 1] = x
  end
  -- a little wider when going by the body, so big things whose centre is outside are found too
  local search = by_edge and radius + 4 or radius
  -- (not what has no health: see NO_HEALTH_TYPES)
  for _, e in pairs(surface.find_entities_filtered({ position = position, radius = search, type = NO_HEALTH_TYPES, invert = true })) do
    if e.valid and e.is_entity_with_health and e.destructible then
      local skip = (not ff) and U.friendly(force, e.force)
      if skip_rocks and e.type == "simple-entity" then skip = true end
      if spare and not skip and spare(e) then skip = true end
      if not skip then
        local d = by_edge and U.edge_distance(position, e, sy) or U.oval_distance(position, e.position, sy)
        if e.type == "segment" or e.type == "segmented-unit" then
          local su = e.segmented_unit
          if su and su.valid then
            local cur = segmented[su.unit_number]
            if not cur then
              cur = { unit = su, d = d, entity = e, counted = e.force ~= nil and force.is_enemy(e.force), n = 0 }
              segmented[su.unit_number] = cur
              order[#order + 1] = cur
            elseif d < cur.d then
              cur.d, cur.entity = d, e
            end
            if d <= radius then cur.n = cur.n + 1 end
          end
        else
          local n = later and later(d)
          if n then keep(n, { e = e, d = d }) else hit_one(r, e, d, force, damage_type, falloff) end
        end
      end
    end
  end
  for _, s in ipairs(order) do
    if s.unit.valid then
      local n = later and later(s.d)
      if n then keep(n, s) else hit_unit(r, s, force, damage_type, falloff) end
    end
  end
  return r.hit, r.kills, r.dealt, r.died, kept
end

-- Hits what U.area_damage kept for later (one of its lists), as it would have then: what is gone
-- or dead since is left out. Returns the same as U.area_damage (but the lists).
function U.deal_later(list, force, damage_type, falloff)
  local r = { hit = {}, kills = 0, dealt = 0 }
  for _, x in ipairs(list or {}) do
    if x.unit then
      if x.unit.valid and (x.unit.health or 1) > 0 then
        if not (x.entity and x.entity.valid) then x.entity = nil end
        hit_unit(r, x, force, damage_type, falloff)
      end
    elseif x.e.valid and (x.e.health or 1) > 0 then
      hit_one(r, x.e, x.d, force, damage_type, falloff)
    end
  end
  return r.hit, r.kills, r.dealt, r.died
end

-- What died to one strike: names = { [entity name] = count } of the killed enemies, players = list
-- of the player indexes whose character was hit (killed or not), mobile = how many of the killed were enemies that
-- move (U.is_mobile; nil when none). Made on the first death or hit character (nil until then).
function U.note_death(died, name, player_index, mobile)
  died = died or { names = {}, players = {} }
  if mobile then died.mobile = (died.mobile or 0) + 1 end
  if name then died.names[name] = (died.names[name] or 0) + 1 end
  if player_index then died.players[#died.players + 1] = player_index end
  return died
end

-- Whether the ground at a position has been made: far out of what was ever explored the map has no
-- chunk yet (and no tiles: reading one there is an error). Nothing lands there and nothing is aimed
-- there but what asks for the ground first (G.make_ground, scripts/gazer.lua).
function U.generated(surface, pos)
  return surface.is_chunk_generated({ x = math.floor(pos.x / 32), y = math.floor(pos.y / 32) })
end

-- Liquid under a position (water, lava, oil or ammonia ocean).
local LIQUID_NAMES = { "lava", "oil%-ocean", "ammonia%-ocean" }
-- What a tile is, by its name: "land", "shallow" (a liquid that is walked in: the game's shallow
-- waters and wetlands) or "deep" -- and Fulgora's oil ocean, walked in but deep (user, 2026-12-15:
-- nothing stands in it but foundation and rail supports). Worked out once a name and kept while the
-- game runs (not saved: it is the prototype's, the same for everyone and for as long as the mods are).
local TILE_KIND = {}
function U.tile_kind(tile)
  local name = tile.name
  local kind = TILE_KIND[name]
  if kind then return kind end
  local layers = tile.prototype.collision_mask.layers
  local liquid = layers["water_tile"] or layers["lava_tile"]
  if not liquid then
    for _, n in pairs(LIQUID_NAMES) do
      if name:find(n) then liquid = true; break end
    end
  end
  kind = not liquid and "land" or ((layers["player"] or name:find("oil%-ocean")) and "deep" or "shallow")
  TILE_KIND[name] = kind
  return kind
end

function U.is_liquid(surface, pos)
  local tile = surface.get_tile(pos.x, pos.y)
  if tile.valid == false then return false end -- (ground never made: no tile there)
  return U.tile_kind(tile) ~= "land"
end

-- What a body radius tiles wide lands on at pos, by every tile whose middle it covers (user,
-- 2026-12-15: an asteroid's, not the one tile under its middle): "land" with any land under it,
-- else "shallow" with any shallow liquid, else "deep". Read as it lands
-- (the ground may change while it falls; 64 tiles at most).
function U.ground_under(surface, pos, radius)
  local cx, cy, r2 = pos.x, pos.y, radius * radius
  local mx, my = math.floor(cx), math.floor(cy)
  local made, shallow = {}, false
  for x = math.floor(cx - radius), math.floor(cx + radius) do
    for y = math.floor(cy - radius), math.floor(cy + radius) do
      local dx, dy = x + 0.5 - cx, y + 0.5 - cy
      if dx * dx + dy * dy <= r2 or (x == mx and y == my) then
        -- (ground never made: no tile to read there)
        local key = math.floor(x / 32) * 65536 + math.floor(y / 32)
        local ok = made[key]
        if ok == nil then
          ok = surface.is_chunk_generated({ x = math.floor(x / 32), y = math.floor(y / 32) })
          made[key] = ok
        end
        local tile = ok and surface.get_tile(x, y)
        if tile and tile.valid ~= false then
          local kind = U.tile_kind(tile)
          if kind == "land" then return "land" end
          if kind == "shallow" then shallow = true end
        end
      end
    end
  end
  return shallow and "shallow" or "deep"
end

-- Which liquid a tile is, for the colour of a splash: lava, oil, ammonia or water (all others).
function U.liquid_kind(surface, pos)
  local tile = surface.get_tile(pos.x, pos.y)
  if tile.valid == false then return "water" end -- (ground never made: no tile there)
  local name = tile.name
  if name:find("lava") then return "lava" end
  if name:find("oil%-ocean") then return "oil" end
  if name:find("ammonia%-ocean") then return "ammonia" end
  return "water"
end

-- The parts of a circle's edge (centre x, y) that the given other circles do not cover, as angle
-- ranges (radians); nil when another circle on the same spot draws it instead.
local TWO_PI = 2 * math.pi
local atan2, acos, sqrt = math.atan2, math.acos, math.sqrt
local function sort_by_start(p, q) return p[1] < q[1] end
local function open_arc_list(x, y, r, others, i)
  local segs = {}
  for _, o in pairs(others) do
    local ox, oy = o.x - x, o.y - y
    local d = sqrt(ox * ox + oy * oy)
    if d < 1e-6 then
      if o.n and o.n < i then return nil end -- same spot: the first one draws it
    elseif d < 2 * r then
      local mid = atan2(oy, ox)
      local half = acos(d / (2 * r))
      -- normalise to [0, 2pi), splitting ranges that wrap
      local a, b = (mid - half) % TWO_PI, (mid + half) % TWO_PI
      if a <= b then segs[#segs + 1] = { a, b } else segs[#segs + 1] = { a, TWO_PI }; segs[#segs + 1] = { 0, b } end
    end
  end
  table.sort(segs, sort_by_start)
  local open, at = {}, 0
  for _, sg in pairs(segs) do
    if sg[1] > at then open[#open + 1] = { at, sg[1] } end
    if sg[2] > at then at = sg[2] end
  end
  if at < TWO_PI then open[#open + 1] = { at, TWO_PI } end
  return open
end

-- The parts of each circle's edge that no other circle covers, as angle ranges (radians).
-- grid (optional, the preview): targets on a plain grid with cells cw x ch, each with its cell .i, .j.
-- If a circle is fully covered by its 8 grid neighbours, every circle that has all 8 of them is
-- too, so only the circles at the edge of the grid are worked out.
local KEY = 2097152 -- 2^21: cell keys stay apart for any map position
local function open_arcs_now(targets, n, r, grid)
  local inner
  if grid and grid.cw and n > 0 and targets[1].i then
    local cw, ch = grid.cw, grid.ch
    local around = {}
    for dx = -1, 1 do
      for dy = -1, 1 do
        if dx ~= 0 or dy ~= 0 then around[#around + 1] = { x = dx * cw, y = dy * ch } end
      end
    end
    local open = open_arc_list(0, 0, r, around, 0)
    if open and #open == 0 then
      local at = {}
      for i = 1, n do local t = targets[i]; at[t.i * KEY + t.j] = true end
      inner = function(t)
        local i, j = t.i, t.j
        return at[(i - 1) * KEY + j - 1] and at[(i - 1) * KEY + j] and at[(i - 1) * KEY + j + 1]
          and at[i * KEY + j - 1] and at[i * KEY + j + 1]
          and at[(i + 1) * KEY + j - 1] and at[(i + 1) * KEY + j] and at[(i + 1) * KEY + j + 1]
      end
    end
  end
  local cell = 2 * r
  local floor = math.floor
  local hash = {}
  for i = 1, n do
    local t = targets[i]
    local k = floor(t.x / cell) * KEY + floor(t.y / cell)
    local l = hash[k]
    if not l then l = {}; hash[k] = l end
    l[#l + 1] = i
  end
  local out = {}
  for i = 1, n do
    local t = targets[i]
    if inner and inner(t) then
      out[i] = {}
    else
      local cx, cy = floor(t.x / cell), floor(t.y / cell)
      local others = {}
      for dx = -1, 1 do
        for dy = -1, 1 do
          local l = hash[(cx + dx) * KEY + cy + dy]
          if l then
            for _, j in pairs(l) do
              if j ~= i then local o = targets[j]; others[#others + 1] = { x = o.x, y = o.y, n = j } end
            end
          end
        end
      end
      out[i] = open_arc_list(t.x, t.y, r, others, i) or {}
    end
  end
  return out
end

-- (An order that goes into the queue whole asks twice in one tick, for the rods inside -- the
-- lighter effects -- and for the outline of what waits: the second time gets what the first worked
-- out. Only within the tick, for the very same list; those who ask do not write on the answer.)
local arcs_last
local function open_arcs(targets, n, r, grid)
  if grid then return open_arcs_now(targets, n, r, grid) end
  local tick = game.tick
  local l = arcs_last
  if l and l.targets == targets and l.n == n and l.r == r and l.tick == tick then return l.arcs end
  local arcs = open_arcs_now(targets, n, r)
  arcs_last = { targets = targets, n = n, r = r, tick = tick, arcs = arcs }
  return arcs
end

-- Which of the circles (targets 1..n) are wholly covered by the others: { [i] = true }.
function U.inside_circles(targets, n, r)
  local out = {}
  local arcs = open_arcs(targets, n, r)
  for i = 1, n do
    if arcs[i] and #arcs[i] == 0 then out[i] = true end
  end
  return out
end

-- The outer edge of a set of same-sized circles (targets 1..n), as short straight lines
-- { x1, y1, x2, y2, i = circle index }. Lines keep their width in pixels when zoomed out.
-- grid (optional): see open_arcs; the preview passes it to skip the circles inside.
function U.edge_segments(targets, n, r, grid)
  local out = {}
  local arcs = open_arcs(targets, n, r, grid)
  local step = math.max(0.12, math.min(0.35, 2.5 / r))
  for i = 1, n do
    local t = targets[i]
    for _, arc in pairs(arcs[i]) do
      local from, to = arc[1], arc[2]
      local parts = math.max(1, math.ceil((to - from) / step))
      local d = (to - from) / parts
      local px, py = t.x + r * math.cos(from), t.y + r * math.sin(from)
      for k = 1, parts do
        local ang = from + d * k
        local qx, qy = t.x + r * math.cos(ang), t.y + r * math.sin(ang)
        out[#out + 1] = { px, py, qx, qy, i = i }
        px, py = qx, qy
      end
    end
  end
  return out
end


-- Keeps the items of a list for which keep(item) is true, in place (no new table each tick).
-- Items added to the list while it runs are kept too.
function U.keep_if(list, keep)
  local n = #list
  local j = 0
  for i = 1, n do
    local v = list[i]
    if keep(v) then
      j = j + 1
      list[j] = v
    end
  end
  local m = #list
  for i = n + 1, m do
    j = j + 1
    list[j] = list[i]
  end
  for i = j + 1, m do list[i] = nil end
end

-- Picker Dollies (a mod that pushes built entities along) is told to leave these entities where they
-- are: the mod's buildings have hidden entities at their place and links kept by position, which
-- would stay behind. Nothing when that mod is not there. Returns how many names it was told.
function U.block_dollies(names)
  local dollies = remote.interfaces["PickerDollies"]
  if not (dollies and dollies["add_blacklist_name"]) then return 0 end
  local n = 0
  for _, name in pairs(names) do
    remote.call("PickerDollies", "add_blacklist_name", name)
    n = n + 1
  end
  return n
end

-- What a blueprint event hands over (a stack or a library record), followed down to the blueprint
-- itself when it is a book: the one chosen in it. Anything that is not a book comes back as it is.
-- nil: an empty book, or a record only shown (another player's, not writable).
function U.actual_blueprint(player, bp)
  local ok, out = pcall(function()
    local cur = bp
    for _ = 1, 20 do
      if cur.object_name == "LuaRecord" then
        if cur.type ~= "blueprint-book" then
          if cur.is_preview then return nil end
          return cur
        end
        cur = cur.get_selected_record(player)
      else
        if not (cur.valid_for_read and cur.is_blueprint_book) then return cur end
        local inv = cur.get_inventory(defines.inventory.item_main)
        cur = inv and cur.active_index and inv[cur.active_index] or nil
      end
      if not cur then return nil end
    end
    return nil
  end)
  if ok then return out end
  return bp
end

-- Stopped by its own circuit condition (the enable condition in its window): the game's own state.
-- The words for it are the game's own too (U.status_text).
function U.circuit_off(e)
  local st = defines.entity_status
  local off = st and st.disabled_by_control_behavior
  return off ~= nil and e.status == off
end

-- A status or reason key as words: prefix .. key, or the game's own words for "disabled" (stopped by
-- its circuit condition, U.circuit_off).
U.CIRCUIT_OFF_TEXT = { "entity-status.disabled-by-control-behavior" }
function U.status_text(prefix, key)
  if key == "disabled" then return U.CIRCUIT_OFF_TEXT end
  return { prefix .. key }
end

return U
