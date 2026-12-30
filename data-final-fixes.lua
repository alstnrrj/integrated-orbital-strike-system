local S = require("shared")

-- The runtime cannot read lightning attractor ranges, so they are passed on here.
-- (also their efficiency and where a bolt lands on them, for bolts they take)
local ranges, efficiency, offsets = {}, {}, {}
for name, proto in pairs(data.raw["lightning-attractor"] or {}) do
  ranges[name] = proto.range_elongation or 0
  efficiency[name] = proto.efficiency or 0
  local o = proto.lightning_strike_offset
  if o then offsets[name] = { o[1] or o.x or 0, o[2] or o.y or 0 } end
end
-- energy of one of Fulgora's lightning bolts (a taken thunderstrike gives a part of it)
local fl = data.raw.lightning and data.raw.lightning["lightning"]
local function joules(v)
  if type(v) == "number" then return v end
  if type(v) ~= "string" then return nil end
  local n, unit = v:match("^([%d%.]+)%s*(%a*)J$")
  n = tonumber(n)
  if not n then return nil end
  local m = ({ [""] = 1, k = 1e3, K = 1e3, M = 1e6, G = 1e9, T = 1e12 })[unit] or 1
  return n * m
end
local lightning_energy = fl and joules(fl.energy) or 1e9
-- Second sun (scripts/sun.lua): the lightning of each planet, which stops by day (the script makes up
-- for it under a second sun), and the nests that come out only in the dark (other mods' only; the
-- players are told). Only planets and nests are looked at, so loading takes no longer.
local lightning = {}
for name, planet in pairs(data.raw.planet or {}) do
  local l = planet.lightning_properties
  local types = {}
  for _, t in pairs(l and l.lightning_types or {}) do types[#types + 1] = t end
  if l and (l.lightnings_per_chunk_per_tick or 0) > 0 and types[1] then
    -- the most energy one of its bolts carries (0: lightning only to look at, as Carna's -- no
    -- storm is called down there)
    local energy = 0
    for _, t in ipairs(types) do
      local lp = data.raw.lightning and data.raw.lightning[t]
      energy = math.max(energy, lp and joules(lp.energy) or 0)
    end
    lightning[name] = {
      energy = energy,
      per_chunk = l.lightnings_per_chunk_per_tick,
      day = l.lightning_multiplier_at_day or 0,
      night = l.lightning_multiplier_at_night or 1,
      types = types,
      -- how far past a rod's own range its lightning still finds the rod (the "+ 10" of a rod's tooltip)
      search = l.search_radius,
    }
  end
end
local dark_spawners = {}
for name, sp in pairs(data.raw["unit-spawner"] or {}) do
  if (sp.min_darkness_to_spawn or 0) > 0 or (sp.max_darkness_to_spawn or 1) < 1 then dark_spawners[#dark_spawners + 1] = name end
end
-- The red charge animations (prototypes/effects.lua): how many ticks each plays, by rod name.
local charges = {}
for name in pairs(data.raw["lightning-attractor"] or {}) do
  local a = data.raw.animation and data.raw.animation[S.RED_CHARGE .. name]
  local l = a and a.layers and a.layers[1]
  if l then
    local speed = l.animation_speed or 1
    charges[name] = { ticks = math.ceil((l.frame_count or 1) / speed), speed = speed, frames = l.frame_count or 1 }
  end
end
-- Asteroid Slinger: the liquid of each planet's reservoir (other mods' planets too, so here)
local reservoir = data.raw.technology[S.TECH_CATALYST] and require("prototypes.reservoir_tiles")() or nil
-- (and the asteroid left in the ground: every mod's asteroids, so here too)
if data.raw.technology[S.TECH_SLINGER] then
  require("prototypes.slinger_left")()
  require("prototypes.crater").build() -- (and the earth under every mod's tiles, for its crater)
end
data:extend({ { type = "mod-data", name = S.MOD_DATA, data = {
  reservoir = reservoir,
  ranges = ranges, efficiency = efficiency, offsets = offsets, lightning_energy = lightning_energy,
  charges = next(charges) and charges or nil,
  -- (nil rather than an empty table)
  lightning = next(lightning) and lightning or nil, dark_spawners = dark_spawners[1] and dark_spawners or nil,
} } })


-- Icons on the scripted research triggers (like the item icon on a crafting trigger).
local function icons_of(proto)
  if not proto then return nil end
  if proto.icons then return table.deepcopy(proto.icons) end
  if proto.icon then return { { icon = proto.icon, icon_size = proto.icon_size or 64 } } end
end
local function first(list)
  for _, p in pairs(list) do
    local t = data.raw[p[1]]
    local i = icons_of(t and t[p[2]])
    if i then return i end
  end
end
local function trigger_icon(tech_name, icons)
  local tech = data.raw.technology[tech_name]
  if tech and tech.research_trigger and icons then tech.research_trigger.icons = icons end
end
trigger_icon(S.TECH_BASE, first({ { "item", "space-platform-foundation" }, { "tile", "space-platform-foundation" } }))
-- Orbital weapons shows up once the rocket silo (and with it the space platform) is researched.
local base = data.raw.technology[S.TECH_BASE]
if base and data.raw.technology["rocket-silo"] then base.prerequisites = { "rocket-silo" } end
local demolisher = first({ { "segmented-unit", "small-demolisher" }, { "segmented-unit", "medium-demolisher" } })
trigger_icon(S.TECH_DEMOLISHER, demolisher)
trigger_icon(S.TECH_DARK, first({ { "planet", S.DARK_PLANET } }))

-- C.H.E.L.I.O.S. condensers: the same crafting speed at every quality (other mods' qualities too, so
-- here at the end). The light coming in is what limits them, so a faster one would only look better.
-- The body too: its implanting burns cheliophyll as fuel for a fixed time, so a faster one would take
-- fewer (always S.BODY_CFG.implant_cheliophyll, as its tooltip and the tips say).
for _, name in ipairs({ S.CONDENSER, S.INF_CONDENSER, S.BODY }) do
  local c = data.raw["assembling-machine"][name]
  if c then
    local same = {}
    for q in pairs(data.raw.quality or {}) do same[q] = 1 end
    if next(same) then c.crafting_speed_quality_multiplier = same end
  end
end

-- C.H.E.L.I.O.S. cheliophyll: every lightning (other mods' too) tells the script when a lightning rod
-- takes it (scripts/condenser_site.lua). Lightning on bare ground does not: most of a planet's
-- lightning falls far from any chest, and each one told of costs a look around it. The thunderstrike
-- inductor's bolts tell nothing here: the script that makes them wakes what is around them itself
-- (the game would tell of them only at a rod's tip).
if data.raw.item[S.INERT_CHELIOPHYLL] then
  local done = {} -- (trigger lists that have it already: one list may serve several lightnings)
  local function add(l, field)
    local t = l[field]
    if t and done[t] then return end
    if t and t.type then t = { t } end -- (a single trigger)
    t = t or {}
    t[#t + 1] = { type = "direct", action_delivery = { type = "instant",
      target_effects = { { type = "script", effect_id = S.WAKE.effect_id } } } }
    done[t] = true
    l[field] = t
  end
  for name, l in pairs(data.raw.lightning or {}) do
    -- (not the inductor's bolts: S.BOLT, S.BOLT_RED and their shorter copies, all named from S.BOLT)
    if name:sub(1, #S.BOLT) ~= S.BOLT then add(l, "attractor_hit_effect") end
  end
end

-- Recycling (the recycler made these in data-updates): a condenser gives back its body, a predictor its
-- observatory, as a vanilla building gives back what it was made of (the cheliophyll and the
-- construction are lost). The time is the making time / 16, as the recycler takes it.
local function recycle_into(item, result, seconds)
  local r = data.raw.recipe[item .. "-recycling"]
  if not (r and data.raw.item[result]) then return end
  r.results = { { type = "item", name = result, amount = 0, extra_count_fraction = 0.25 } }
  r.energy_required = seconds / 16
end
recycle_into(S.CONDENSER, S.BODY, S.BODY_CFG.implant_seconds)
local predictor_seconds = 0
for _, step in ipairs(S.PREDICTOR_CFG.steps) do predictor_seconds = predictor_seconds + step.seconds end
recycle_into(S.PREDICTOR, S.GAZER, predictor_seconds)

-- The L.U.M.E.N. buildings are beacons, and a mod that puts every beacon in a row of its own (Assembler
-- Group: the production tab's beacons) takes them, their items and recipes along. Put back where they
-- were made (prototypes/gazer.lua): the orbital weapons' row, the test one among the test buildings.
-- (Only against mods loaded before this one.)
do
  local ROW = "iosys-orbital-weapons"
  local function place(kind, name, subgroup)
    local p = data.raw[kind] and data.raw[kind][name]
    if p then p.subgroup = subgroup end
  end
  place("beacon", S.GAZER, nil); place("item", S.GAZER, ROW); place("recipe", S.GAZER, nil)
  place("beacon", S.PREDICTOR, nil); place("item", S.PREDICTOR, ROW); place("recipe", S.PREDICTOR, nil)
  place("beacon", S.INF_GAZER, ROW); place("item", S.INF_GAZER, "other"); place("recipe", S.INF_GAZER, nil)
end

-- Copy and paste between the mod's buildings of a kind, with or without the game's own settings to
-- paste (a condenser or core with no circuit wire has none, and the game would not paste at all):
-- the script pastes the mod's settings (scripts/paste.lua). Only names that exist (weapons turned off).
for _, group in ipairs({
  { "assembling-machine", { S.CONDENSER, S.INF_CONDENSER } },
  { "electric-turret", { S.CORE, S.INF_CORE } },
  -- (grapplers: the game's paste and its sound even with no wire; the test one only onto itself)
  { "assembling-machine", { S.GRAPPLER } },
  { "assembling-machine", { S.INF_GRAPPLER } },
}) do
  local kind, names = group[1], {}
  for _, n in ipairs(group[2]) do if data.raw[kind] and data.raw[kind][n] then names[#names + 1] = n end end
  for _, n in ipairs(names) do data.raw[kind][n].additional_pastable_entities = { table.unpack(names) } end
end

-- C.H.E.L.I.O.S. artificial leaves: a twin of every solar panel (other mods' too, so here at the end)
require("prototypes.leaves")

-- Asteroid Slinger: the pictures of the asteroids its docks may hold (other mods' too, so here)
if data.raw.technology[S.TECH_SLINGER] then
  require("prototypes.slinger_sprites")
  -- The grappler's tooltip (every mod's qualities, so here): its reach by quality (◆), and the same
  -- crafting speed for all (its hidden recipe never ends; user, 2026-12-07). The test grappler
  -- reaches as normal quality and leaves the reach out.
  local function side(level)
    local best = 0
    for l in pairs(S.SLINGER.reach_level) do if l <= (level or 0) and l > best then best = l end end
    return S.SLINGER.reach_level[best]
  end
  local function reach(level) return { "iosys-tooltip.tiles", tostring(side(level)) } end
  -- (its holding force by quality: user, 2026-12-09)
  local function hold(level)
    local best = 0
    for l in pairs(S.SLINGER.hold_level) do if l <= (level or 0) and l > best then best = l end end
    return tostring(S.SLINGER.hold_level[best])
  end
  local speeds, reaches, holds = {}, {}, {}
  for name, q in pairs(data.raw.quality or {}) do
    if name ~= "quality-unknown" then
      speeds[name] = 1
      reaches[name] = reach(q.level)
      holds[name] = hold(q.level)
    end
  end
  local g = data.raw["assembling-machine"][S.GRAPPLER]
  if g then
    g.crafting_speed_quality_multiplier = next(speeds) and speeds or nil
    g.custom_tooltip_fields = { { name = { "iosys-tooltip.grappler-reach" }, value = reach(0),
      quality_values = next(reaches) and reaches or nil },
      { name = { "iosys-tooltip.grappler-hold" }, value = hold(0), quality_values = next(holds) and holds or nil } }
  end
  local t = data.raw["assembling-machine"][S.INF_GRAPPLER]
  if t then t.crafting_speed_quality_multiplier = next(speeds) and speeds or nil end
end

-- The impact rods' shockwave dust in the colour of each planet's ground (other mods' planets too)
require("prototypes.shock_dust").build()

-- HeroTurrets_Redux (Langmans Fork): no ranked copies of the mod's turrets (prototypes/hero_turrets.lua)
if mods and mods["HeroTurretsReduxFork"] then require("prototypes.hero_turrets").exclude() end
