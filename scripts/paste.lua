-- The mod's own settings of its buildings, carried along as the game's own are:
--   copy and paste (Shift + right click, Shift + left click), between buildings of the same kind,
--     onto a ghost (kept in its tags until it is built) and from one;
--   blueprints (and copies, cuts): in each building's tags, put into it when built from them
--     (by hand, robots or a platform), and into the ones a blueprint is pasted over;
--   a building replaced in its place within one tick (a quality upgrade: the old one is mined and
--     the new one built with no tags; seen in the game, tools/repro/iosys-repro-quality-upgrade);
--   a building destroyed: in the tags of the ghost it leaves, put into it when built again.
-- The condenser and the core have the game's own settings only while wired: their prototypes list
-- each other as pastable (data-final-fixes.lua), so the game pastes, and tells of it, either way.
-- Only when a player pastes, makes a blueprint or builds, or one of these buildings goes: nothing
-- runs otherwise.
--   K.O.M.E.T. dropper: the wires its ready signal goes out on (b.ready_wires; the test droppers
--     have no circuit connection)
--   thunderstrike inductor core: its storm settings (c.storm: on, share, wires; the share is kept
--     to the core's own most by the storm itself, scripts/storm.lua)
--   C.H.E.L.I.O.S. photon condenser: the wires of its activity signal, its second sun's switch and
--     wires, its plant growth's switch, strength and wires
--   Asteroid Slinger grappler: catching on or off and the smallest size (its whole dock's); the test
--     grappler: the asteroid it holds (kind "grappler-test", to another test grappler only)
--   the test buildings (map editor): what is set in their windows (s.test), from one test building
--     to another only: the test dropper's rod (s.test_ammo), its quality, shots and cooldown; the
--     test core's bolts, coils and recharge; the test condenser's cannons; the test gazer's numbers.
--     P.on_test_applied (control.lua) does what their windows do after a change.
local S = require("shared")
local CI = require("scripts.circuit")
local CH = require("scripts.chelios")
local LN = require("scripts.link")
local U = require("scripts.util")

local P = {}
P.TAG = "iosys" -- (the tag on blueprint entities and ghosts)

local function copy(t)
  if t == nil then return nil end
  local o = {}
  for k, v in pairs(t) do o[k] = v end
  return o
end

local CONDENSER_KEYS = { "sun_switch", "sun_circuit", "plant_on", "plant_boost" }
local CONDENSER_WIRES = { "activity_wires", "sun_wires", "plant_wires" }

-- The kind of building by its name ("bombarder", "core", "condenser", "gazer": the test one only),
-- or nil.
local function kind_of(name)
  if name == S.BOMBARDER or S.INF_BOMBARDERS[name] then return "bombarder" end
  if S.is_core(name) then return "core" end
  if S.is_condenser(name) then return "condenser" end
  if name == S.INF_GAZER then return "gazer" end
  if name == S.GRAPPLER then return "grappler" end
  if name == S.INF_GRAPPLER then return "grappler-test" end
  return nil
end

local LISTS = { bombarder = "bombarders", core = "cores", condenser = "condensers", gazer = "gazers" }
-- Its kind and record (a built one the mod keeps), or nil.
local function record_of(entity)
  local u = entity.unit_number
  if not u then return nil end
  local kind = kind_of(entity.name)
  local list = kind and storage[LISTS[kind]]
  local rec = list and list[u]
  if rec then return kind, rec end
  return nil
end

-- The numbers set in a test building's window, by kind (their defaults say their types).
local TEST_DEFAULTS = { bombarder = S.BOMBARDER_TEST, core = S.CORE_TEST, gazer = S.GAZER_TEST }

-- A test building's numbers from settings: each of the right type, the others kept as they are.
local function test_from(kind, have, given)
  local defaults = TEST_DEFAULTS[kind]
  local out = {}
  for k, v in pairs(defaults) do
    local g = given[k]
    if type(g) == type(v) and (type(g) ~= "number" or g >= 0) then out[k] = g
    elseif have and have[k] ~= nil then out[k] = have[k]
    else out[k] = v end
  end
  return out
end

-- A test building's numbers to copy (one built before its window existed has none: the defaults,
-- the dropper's rods in its own quality, as registry.lua gives it).
local function test_of(kind, rec)
  if rec.test then return copy(rec.test) end
  local t = copy(TEST_DEFAULTS[kind])
  if kind == "bombarder" and rec.entity.quality then t.quality = rec.entity.quality.name end
  return t
end

-- Its settings as a plain table ({ kind = ..., ... }), or nil.
function P.settings_of(entity)
  if not (entity and entity.valid) then return nil end
  -- (the Asteroid Slinger's grappler: catching on or off, the smallest size; set by control.lua)
  if S.is_grappler(entity.name) then return entity.unit_number and P.grappler_get and P.grappler_get(entity) or nil end
  local kind, rec = record_of(entity)
  if kind == "bombarder" then
    if rec.infinite then return { kind = kind, test = test_of(kind, rec), test_ammo = rec.infinite } end
    if not rec.signal then return nil end
    CI.migrate(rec)
    return { kind = kind, ready_wires = copy(rec.ready_wires) }
  elseif kind == "core" then
    local s = rec.storm
    return { kind = kind, storm = s and { on = s.on, share = s.share, wires = copy(s.wires) } or nil,
      test = rec.infinite and test_of(kind, rec) or nil }
  elseif kind == "condenser" then
    local out = { kind = kind }
    for _, k in ipairs(CONDENSER_KEYS) do out[k] = rec[k] end
    for _, k in ipairs(CONDENSER_WIRES) do out[k] = copy(rec[k]) end
    if rec.infinite then out.test = { cannons = rec.test_cannons } end
    return out
  elseif kind == "gazer" then
    if rec.infinite then return { kind = kind, test = test_of(kind, rec) } end
  end
  return nil
end

-- Puts settings into a built building of their kind. Returns the kind, or nil.
function P.apply(entity, s)
  if not (entity and entity.valid and type(s) == "table") then return nil end
  if S.is_grappler(entity.name) then
    if not P.grappler_set then return nil end
    return P.grappler_set(entity, s) -- (its whole dock's, scripts/slinger.lua; the kind, or nil)
  end
  local kind, rec = record_of(entity)
  if not kind or s.kind ~= kind then return nil end
  local test = type(s.test) == "table" and rec.infinite and s.test or nil
  if kind == "bombarder" then
    if rec.infinite then
      -- (a test dropper takes only a test dropper's settings)
      if not test then return nil end
      local ammo = s.test_ammo
      if type(ammo) == "string" and S.AMMO[ammo] and not (prototypes and not prototypes.item[ammo]) then
        rec.infinite = ammo
      end
      rec.test = test_from(kind, rec.test, test)
      if prototypes and not prototypes.quality[rec.test.quality] then rec.test.quality = "normal" end
    else
      if not rec.signal or s.test then return nil end
      CI.migrate(rec)
      rec.ready_wires = copy(s.ready_wires)
      CI.wire_ready(rec)
      return kind
    end
  elseif kind == "core" then
    local st = s.storm
    rec.storm = st and { on = st.on, share = st.share, wires = copy(st.wires) } or nil
    if test then rec.test = test_from(kind, rec.test, test) end
  elseif kind == "condenser" then
    for _, k in ipairs(CONDENSER_KEYS) do rec[k] = s[k] end
    for _, k in ipairs(CONDENSER_WIRES) do rec[k] = copy(s[k]) end
    CH.wire_activity(rec)
    LN.share_settings(rec) -- (its second sun's switches: the same on the others of its link)
    if test then
      local n = test.cannons
      rec.test_cannons = type(n) == "number" and n >= 1 and math.floor(n) or nil
    end
  else -- (the test gazer)
    if not test then return nil end
    rec.test = test_from(kind, rec.test, test)
  end
  if test and P.on_test_applied then P.on_test_applied(kind, rec) end
  return kind
end

local function is_ghost(e) return e.name == "entity-ghost" end

-- on_entity_settings_pasted. Returns what was pasted (its kind), or nil.
function P.on_pasted(source, destination)
  if not (source and source.valid and destination and destination.valid) then return nil end
  if source.unit_number and source.unit_number == destination.unit_number then return nil end
  local s
  if is_ghost(source) then
    s = source.tags and source.tags[P.TAG]
  else
    s = P.settings_of(source)
  end
  if type(s) ~= "table" then return nil end
  if is_ghost(destination) then
    if kind_of(destination.ghost_name) ~= s.kind then return nil end
    local tags = destination.tags or {}
    tags[P.TAG] = s
    destination.tags = tags
    return s.kind
  end
  return P.apply(destination, s)
end

-- The settings of the buildings that went in this tick (mined, destroyed by a script or dead), by
-- their unit number and by their place: what comes right after in the same tick takes them (the
-- ghost of a dead one, the building of a quality upgrade). Not in storage: it is empty again on the
-- next tick, the same for every player in multiplayer.
local gone = { tick = -1, by_unit = {}, by_place = {} }
local function place_key(entity, kind)
  local p = entity.position
  return entity.surface_index .. ":" .. p.x .. ":" .. p.y .. ":" .. kind
end

-- One of the mod's buildings is about to go (called before its record is forgotten).
function P.on_gone(entity)
  local s = P.settings_of(entity)
  if not s then return end
  local tick = game.tick
  if gone.tick ~= tick then gone = { tick = tick, by_unit = {}, by_place = {} } end
  gone.by_unit[entity.unit_number] = s
  gone.by_place[place_key(entity, s.kind)] = s
end

-- on_post_entity_died: the ghost a dead building left gets its settings in its tags.
function P.on_post_died(e)
  if gone.tick ~= game.tick or not e.unit_number then return end
  local s = gone.by_unit[e.unit_number]
  if not s then return end
  gone.by_unit[e.unit_number] = nil
  local ghost = e.ghost
  if not (ghost and ghost.valid and ghost.name == "entity-ghost") then return end
  gone.by_place[place_key(ghost, s.kind)] = nil
  if kind_of(ghost.ghost_name) ~= s.kind then return end
  local tags = ghost.tags or {}
  tags[P.TAG] = s
  ghost.tags = tags
end

-- A building built (its record made): the settings in the tags of what it was built from, or those
-- of the building of its kind that went from its place in this tick.
function P.on_built(entity, tags)
  local s = tags and tags[P.TAG]
  if s == nil and gone.tick == game.tick and entity and entity.valid then
    local kind = kind_of(entity.name)
    if kind then
      local key = place_key(entity, kind)
      s = gone.by_place[key]
      gone.by_place[key] = nil
    end
  end
  if s then P.apply(entity, s) end
end

-- A blueprint pasted over a built one (on_blueprint_settings_pasted): the settings in its tags.
function P.on_pasted_over(entity, tags)
  local s = tags and tags[P.TAG]
  if s then P.apply(entity, s) end
end

-- on_player_setup_blueprint: each of the mod's buildings in it gets its settings in its tags.
function P.on_setup_blueprint(e)
  local ok, mapping = pcall(function() return e.mapping and e.mapping.valid and e.mapping.get() end)
  if not (ok and mapping) then return end
  local found = {}
  for i, ent in pairs(mapping) do
    local s = ent.valid and P.settings_of(ent)
    if s then found[i] = s end
  end
  if not next(found) then return end
  local player = game.get_player(e.player_index)
  local tries = { e.stack or false, e.record or false, player and player.blueprint_to_setup or false, player and player.cursor_stack or false }
  -- (the first that takes them: the blueprint being made, not another one in the hand)
  for _, try in ipairs(tries) do
    local bp = try and U.actual_blueprint(player, try) -- (a book: the blueprint chosen in it)
    if bp then
      local ok = pcall(function()
        if bp.valid_for_read == false then error("empty") end
        if (bp.get_blueprint_entity_count() or 0) == 0 then error("empty") end
        for i, s in pairs(found) do bp.set_blueprint_entity_tag(i, P.TAG, s) end
      end)
      if ok then return end
    end
  end
end

return P
