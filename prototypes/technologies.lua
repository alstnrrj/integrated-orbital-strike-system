local S = require("shared")
local G = "__integrated-orbital-strike-system__/graphics/technology/"

local function packs(extra, no_production)
  local p = {
    { "automation-science-pack", 1 }, { "logistic-science-pack", 1 }, { "military-science-pack", 1 },
    { "chemical-science-pack", 1 },
  }
  if not no_production then p[#p + 1] = { "production-science-pack", 1 } end
  p[#p + 1] = { "utility-science-pack", 1 }
  p[#p + 1] = { "space-science-pack", 1 }
  for _, e in pairs(extra or {}) do p[#p + 1] = { e, 1 } end
  return p
end

local function unlock(recipe) return { type = "unlock-recipe", recipe = recipe } end

local M = "__integrated-orbital-strike-system__/graphics/"

-- Icon of a research effect that only describes something ("nothing" modifier).
local function note(icon, size, key)
  return { type = "nothing", icon = icon, icon_size = size, effect_description = { "modifier-description." .. key } }
end
local DESIGNATOR = M .. "icons/designator.png"
local STATUS = M .. "shortcut/status-x56.png"

data:extend({
  -- Orbital weapons: no prerequisites, completes by itself once someone of the force is on a
  -- space platform. Unlocks the targeting designator and the status window; every orbital weapon
  -- research follows it.
  {
    type = "technology",
    name = S.TECH_BASE,
    icon = G .. "orbital-weapons.png",
    icon_size = 256,
    effects = {
      note(DESIGNATOR, 64, "iosys-designator"),
      note(STATUS, 56, "iosys-status-window"),
      note("__base__/graphics/icons/big-biter-corpse.png", 64, "iosys-kill-records"),
    },
    research_trigger = { type = "scripted", trigger_description = { "technology-trigger.iosys-board-platform" } },
  },
  {
    type = "technology",
    name = S.TECH_KINETIC,
    icon = G .. "orbital-kinetic-bombarder.png",
    icon_size = 256,
    effects = {
      unlock(S.BOMBARDER),
      unlock("iosys-carbon-steel-impact-rod"),
      unlock("iosys-carbon-steel-impact-rod-casting"),
    },
    prerequisites = { S.TECH_BASE, "artillery", "metallurgic-science-pack" },
    unit = { count = 2000, ingredients = packs({ "metallurgic-science-pack" }, true), time = 60 },
  },
  -- Carpet strike: impact rods can strike areas, row by row.
  {
    type = "technology",
    name = S.TECH_CARPET,
    icon = G .. "impact-rod-carpet-strike.png",
    icon_size = 256,
    effects = {
      note(M .. "icons/bombarder.png", 64, "iosys-carpet-strike"),
    },
    prerequisites = { S.TECH_KINETIC },
    unit = { count = 2500, ingredients = packs({ "metallurgic-science-pack" }, true), time = 60 },
  },
  -- Demolisher armor analysis: completes when a carbon steel rod kills a demolisher.
  -- (the trigger icon is set in data-final-fixes)
  {
    type = "technology",
    name = S.TECH_DEMOLISHER,
    icon = G .. "demolisher-armor-analysis.png",
    icon_size = 256,
    effects = {},
    prerequisites = { S.TECH_KINETIC },
    research_trigger = { type = "scripted", trigger_description = { "technology-trigger.iosys-carbon-kills-demolisher" } },
  },
  {
    type = "technology",
    name = S.TECH_TUNGSTEN,
    icon = G .. "tungsten-impact-rod.png",
    icon_size = 256,
    effects = { unlock("iosys-tungsten-impact-rod") },
    prerequisites = { S.TECH_DEMOLISHER },
    unit = { count = 2500, ingredients = packs({ "metallurgic-science-pack" }, true), time = 60 },
  },
  {
    type = "technology",
    name = S.TECH_THUNDER,
    icon = G .. "orbital-thunderstrike-inductor.png",
    icon_size = 256,
    effects = {
      unlock(S.CORE),
      unlock(S.COIL),
      note(M .. "signal/stored-bolts.png", 64, "iosys-thunder-area"),
    },
    prerequisites = { S.TECH_BASE, "lightning-collector" },
    unit = { count = 2000, ingredients = packs({ "electromagnetic-science-pack" }, true), time = 60 },
  },
  -- Lightning experiment: completes when inserters throw ice into space (lightning from ice friction).
  -- Each ice thrown counts as one hidden item made (see S.ICE_THROWN), so the research window
  -- shows the progress like any crafting trigger.
  {
    type = "technology",
    name = S.TECH_EXPERIMENT,
    icon = G .. "lightning-experiment.png",
    icon_size = 256,
    effects = {},
    prerequisites = { S.TECH_THUNDER },
    research_trigger = { type = "craft-item", item = S.ICE_THROWN, count = S.EXPERIMENT_ICE },
  },
  -- Orbital photonic weapons (C.H.E.L.I.O.S.): inert cheliophyll, the condenser's body, the cannon.
  -- (for now: the game's laser turret picture)
  {
    type = "technology",
    name = S.TECH_CHELIOS,
    icon = G .. "orbital-photonic-weapons.png",
    icon_size = 256,
    effects = { unlock(S.INERT_RECIPE), unlock(S.CULTIVATION_RECIPE), unlock(S.BODY), unlock(S.CANNON) },
    prerequisites = { S.TECH_BASE, "laser-turret", "agricultural-science-pack" },
    unit = {
      count = 3000,
      ingredients = {
        { "automation-science-pack", 1 }, { "logistic-science-pack", 1 }, { "military-science-pack", 1 },
        { "chemical-science-pack", 1 }, { "utility-science-pack", 1 }, { "space-science-pack", 1 },
        { "agricultural-science-pack", 1 },
      },
      time = 60,
    },
  },
  -- Ore patch evaporation experiment (C.H.E.L.I.O.S.): completes when beams fired by hand have stood on
  -- resources for S.EVAPORATE_SECONDS seconds (each counts as one hidden item made, S.ORE_HEATED).
  {
    type = "technology",
    name = S.TECH_EVAPORATE,
    icon = G .. "resource-patch-removal.png",
    icon_size = 256,
    effects = {
      note("__base__/graphics/icons/signal/signal-fire.png", 64, "iosys-ore-evaporation"),
      -- (left out when K.O.M.E.T. is off: prototypes/disable.lua)
      note("__base__/graphics/icons/signal/signal-explosion.png", 64, "iosys-rod-crack"),
    },
    prerequisites = { S.TECH_CHELIOS },
    research_trigger = { type = "craft-item", item = S.ORE_HEATED, count = S.EVAPORATE_SECONDS },
  },
  -- Asteroid melting (C.H.E.L.I.O.S. and the asteroid siege cannon): completes when beams have stood on an
  -- asteroid left in the ground for S.MELT_SECONDS seconds. (Its picture: the game's icons, for now.)
  {
    type = "technology",
    name = S.TECH_MELT,
    icons = {
      { icon = "__space-age__/graphics/icons/big-metallic-asteroid.png", icon_size = 64 },
      { icon = "__base__/graphics/icons/signal/signal-fire.png", icon_size = 64, scale = 0.5, shift = { 32, 32 } },
    },
    effects = { note("__base__/graphics/icons/signal/signal-fire.png", 64, "iosys-asteroid-melt") },
    prerequisites = { S.TECH_SLINGER, S.TECH_EVAPORATE },
    research_trigger = { type = "craft-item", item = S.ASTEROID_HEATED, count = S.MELT_SECONDS },
  },
  -- Afraid of the dark (C.H.E.L.I.O.S.): a moment of night on a freezing planet without night vision
  -- (scripts/dark.lua) gives the idea of the second sun.
  {
    type = "technology",
    name = S.TECH_DARK,
    icon = G .. "afraid-of-the-dark.png",
    icon_size = 256,
    prerequisites = { S.TECH_CHELIOS },
    research_trigger = { type = "scripted", trigger_description = { "technology-trigger.iosys-dark-night" } },
  },
  -- Second sun (C.H.E.L.I.O.S.): the condenser can make the planet below it always day.
  {
    type = "technology",
    name = S.TECH_SUN,
    icon = G .. "second-sun.png",
    icon_size = 256,
    effects = {
      -- (the icon of the second sun's circuit signal, prototypes/chelios.lua: a sun and a smaller one)
      { type = "nothing", effect_description = { "modifier-description.iosys-second-sun" }, icons = {
        { icon = "__base__/graphics/icons/signal/signal-sun.png", icon_size = 64, scale = 0.36, shift = { -3, -3 } },
        { icon = "__base__/graphics/icons/signal/signal-sun.png", icon_size = 64, scale = 0.234, shift = { 7, 7 } },
      } },
    },
    prerequisites = { S.TECH_DARK, "cryogenic-science-pack" },
    unit = {
      count = 3000,
      ingredients = packs({ "metallurgic-science-pack", "electromagnetic-science-pack", "agricultural-science-pack",
        "cryogenic-science-pack" }),
      time = 60,
    },
  },
  -- Cheliophyll overgrowth (C.H.E.L.I.O.S.): overgrown cheliophyll, which raises a condenser's
  -- cheliophyll's activity past 100 %. (Its picture: tools/overgrowth_tech_icon.py.)
  {
    type = "technology",
    name = S.TECH_OVERGROWTH,
    icon = G .. "cheliophyll-overgrowth.png",
    icon_size = 256,
    effects = {
      unlock(S.OVERGROWN),
      note(M .. "icons/overgrown-cheliophyll.png", 64, "iosys-cheliophyll-overgrowth"),
    },
    prerequisites = { S.TECH_CHELIOS, "cryogenic-science-pack", "overgrowth-soil" },
    unit = { count = 3000, ingredients = packs({ "agricultural-science-pack", "cryogenic-science-pack" }), time = 60 },
  },
  -- Red sprite: the inductor can call down red sprites.
  {
    type = "technology",
    name = S.TECH_RED,
    icon = G .. "red-sprite.png",
    icon_size = 256,
    effects = {
      note(M .. "signal/stored-bolts-red.png", 64, "iosys-red-sprite"),
    },
    prerequisites = { S.TECH_EXPERIMENT },
    unit = { count = 2500, ingredients = packs({ "electromagnetic-science-pack" }, true), time = 60 },
  },
  -- Red sprite capture: completes when lightning rods have taken our red sprites S.CAPTURE_COUNT times
  -- (scripts/thunder.lua; each one counts as one hidden item made, S.RED_CAUGHT).
  {
    type = "technology",
    name = S.TECH_CAPTURE,
    icon = G .. "red-sprite-capture.png",
    icon_size = 256,
    effects = {},
    prerequisites = { S.TECH_RED },
    research_trigger = { type = "craft-item", item = S.RED_CAUGHT, count = S.CAPTURE_COUNT },
  },
  -- Thunderstorm induction: the cores call down a lightning planet's lightning by day as well.
  {
    type = "technology",
    name = S.TECH_STORM,
    icon = G .. "storm-induction.png",
    icon_size = 256,
    effects = {
      note(M .. "icons/induced-lightning.png", 64, "iosys-thunderstorm"),
    },
    prerequisites = { S.TECH_CAPTURE, "cryogenic-science-pack" },
    unit = {
      count = 3000,
      ingredients = packs({ "metallurgic-science-pack", "electromagnetic-science-pack", "agricultural-science-pack",
        "cryogenic-science-pack" }),
      time = 60,
    },
  },
  {
    type = "technology",
    name = S.TECH_CHAIN,
    icon = G .. "orbital-thunderstrike-chain.png",
    icon_size = 256,
    effects = { note("__space-age__/graphics/icons/tesla-turret.png", 64, "iosys-thunder-chain") },
    prerequisites = { S.TECH_THUNDER, "tesla-weapons" },
    unit = { count = 2500, ingredients = packs({ "electromagnetic-science-pack" }, true), time = 60 },
  },
  -- Orbital planet surveillance: the gazer, which lights up the map below (2.0.0).
  {
    type = "technology",
    name = S.TECH_GAZER,
    icon = G .. "orbital-planet-surveillance.png",
    icon_size = 256,
    -- (the icons of the two modes are the game's own, as in the tips: a magnifier, an arrow going round)
    effects = {
      unlock(S.GAZER),
      note("__core__/graphics/icons/search.png", 32, "iosys-gazer-explore"),
      note("__core__/graphics/icons/mip/reset-white.png", 32, "iosys-gazer-watch"),
      note("__base__/graphics/icons/small-lamp.png", 64, "iosys-gazer-autolight"),
    },
    prerequisites = { S.TECH_BASE, "radar", "effect-transmission", "advanced-combinators" },
    unit = {
      count = 1000,
      ingredients = { { "automation-science-pack", 1 }, { "logistic-science-pack", 1 }, { "chemical-science-pack", 1 }, { "space-science-pack", 1 } },
      time = 30,
    },
  },
  -- Orbital auto intercept: rods fall on nests and worms in sight by themselves, like the vanilla
  -- artillery; and the one-off strike of an area with the designator (2.0.0).
  {
    type = "technology",
    name = S.TECH_AUTO,
    icon = G .. "orbital-auto-strike.png",
    icon_size = 256,
    effects = {
      note(STATUS, 56, "iosys-auto-strike"),
      note(DESIGNATOR, 64, "iosys-auto-strike-once"),
    },
    prerequisites = { S.TECH_GAZER, S.TECH_AREA },
    unit = {
      count = 2000,
      ingredients = packs(nil, true),
      time = 30,
    },
  },
  -- Broadening perspectives (internal name older): completes once fish were released S.FISH_RELEASES
  -- times on planets other than Nauvis. Each release counts as one hidden item made (S.FISH_RELEASED),
  -- so the research window shows the progress like any crafting trigger.
  {
    type = "technology",
    name = S.TECH_MOVEMENT,
    icon = G .. "enemy-movement-prediction.png",
    icon_size = 256,
    effects = {},
    prerequisites = { S.TECH_AUTO },
    research_trigger = { type = "craft-item", item = S.FISH_RELEASED, count = S.FISH_RELEASES },
  },
  -- Orbital predictive strike: automatic strikes at moving enemies, aimed at where they will be
  -- (2.0.0). Takes the packs of all three inner planets.
  {
    type = "technology",
    name = S.TECH_PREDICT,
    icon = G .. "orbital-predictive-strike.png",
    icon_size = 256,
    effects = {
      note(M .. "icons/predictor.png", 64, "iosys-predictor-upgrade"),
      note(STATUS, 56, "iosys-predictive-strike"),
      note(DESIGNATOR, 64, "iosys-predictive-integrated"),
    },
    prerequisites = { S.TECH_MOVEMENT, "speed-module-3" },
    unit = {
      count = 3000,
      ingredients = packs({ "metallurgic-science-pack", "electromagnetic-science-pack", "agricultural-science-pack" }, true),
      time = 30,
    },
  },
  -- Fall trajectory anomaly analysis: completes when thunderstrikes have landed S.ANOMALY_COUNT times
  -- where a rod still falling will land (scripts/thunder.lua; each counts as one hidden item made,
  -- S.ROD_DEFLECTED). Both left out when K.O.M.E.T. or the inductor is off (prototypes/disable.lua).
  -- (their pictures: the kinetic researches' with a lightning icon in the corner, for now)
  {
    type = "technology",
    name = S.TECH_ANOMALY,
    icon = G .. "fall-trajectory-anomaly.png",
    icon_size = 256,
    prerequisites = { S.TECH_KINETIC, S.TECH_THUNDER },
    research_trigger = { type = "craft-item", item = S.ROD_DEFLECTED, count = S.ANOMALY_COUNT },
  },
  -- Impact rod induced acceleration: the cores' induction field accelerates one rod (S.ACCEL).
  {
    type = "technology",
    name = S.TECH_ACCEL,
    icon = G .. "impact-rod-induced-acceleration.png",
    icon_size = 256,
    effects = {
      note(M .. "icons/accelerated-carbon-steel-rod.png", 64, "iosys-induced-acceleration"),
    },
    prerequisites = { S.TECH_ANOMALY },
    unit = { count = 3500, ingredients = packs({ "metallurgic-science-pack", "electromagnetic-science-pack" }, true), time = 60 },
  },
  -- Strike queue: orders that cannot all fire at once wait for the weapons (each player can turn it off).
  {
    type = "technology",
    name = S.TECH_QUEUE,
    icon = G .. "orbital-strike-queue.png",
    icon_size = 256,
    effects = {
      note(STATUS, 56, "iosys-strike-queue"),
    },
    prerequisites = { S.TECH_BASE, "space-science-pack" },
    unit = {
      count = 1000,
      ingredients = { { "automation-science-pack", 1 }, { "logistic-science-pack", 1 }, { "chemical-science-pack", 1 }, { "space-science-pack", 1 } },
      time = 30,
    },
  },
  {
    type = "technology",
    name = S.TECH_AREA,
    icon = G .. "orbital-target-analysis.png",
    icon_size = 256,
    effects = {
      note(DESIGNATOR, 64, "iosys-area-targeting"),
      note("__base__/graphics/icons/wall.png", 64, "iosys-avoid-own"),
    },
    prerequisites = { S.TECH_BASE, "space-science-pack" },
    unit = { count = 1000, ingredients = packs(nil, true), time = 60 },
  },
})

-- Startup setting (S.SETTING_TRIGGER_PACKS): the researches finished by a condition become science
-- pack researches: the packs of the research each leads to and half its count (the ore evaporation,
-- which leads to none: half the photonic weapons'); the orbital weapons the four packs every one takes.
if settings.startup[S.SETTING_TRIGGER_PACKS] and settings.startup[S.SETTING_TRIGGER_PACKS].value then
  local function with(extra)
    local p = { { "automation-science-pack", 1 }, { "logistic-science-pack", 1 }, { "chemical-science-pack", 1 },
      { "space-science-pack", 1 } }
    for _, e in ipairs(extra) do p[#p + 1] = { e, 1 } end
    return p
  end
  local MIL, PRO, UTI = "military-science-pack", "production-science-pack", "utility-science-pack"
  local MET, ELE, AGR, CRY = "metallurgic-science-pack", "electromagnetic-science-pack", "agricultural-science-pack",
    "cryogenic-science-pack"
  local AS_PACKS = {
    [S.TECH_BASE] = { 500, {}, { "space-science-pack" } },
    [S.TECH_DEMOLISHER] = { 1250, { MIL, UTI, MET } },
    [S.TECH_EXPERIMENT] = { 1250, { MIL, UTI, ELE } },
    [S.TECH_CAPTURE] = { 1500, { MIL, UTI, ELE } },
    [S.TECH_ANOMALY] = { 1750, { MIL, UTI, MET, ELE } },
    [S.TECH_EVAPORATE] = { 1500, { MIL, UTI, AGR } },
    [S.TECH_MELT] = { 1500, { MIL, UTI, MET, ELE, AGR } },
    [S.TECH_MOVEMENT] = { 1500, { MIL, UTI, MET, ELE, AGR } },
    [S.TECH_DARK] = { 1500, { MIL, PRO, UTI, MET, ELE, AGR, CRY } },
  }
  for name, c in pairs(AS_PACKS) do
    local t = data.raw.technology[name]
    if t then
      t.research_trigger = nil
      t.unit = { count = c[1], ingredients = with(c[2]), time = 60 }
      if c[3] then t.prerequisites = c[3] end
    end
  end
end
