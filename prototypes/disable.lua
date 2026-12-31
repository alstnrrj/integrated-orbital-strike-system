-- Removes what belongs to a weapon that is turned off in the startup settings.
local S = require("shared")

local function on(name) return settings.startup[name] and settings.startup[name].value ~= false end
local kinetic = on("iosys-enable-kinetic")
local thunder = on("iosys-enable-thunder")
local gazer = on("iosys-enable-gazer")
local chelios = on("iosys-enable-chelios")

local function drop(list)
  for _, p in pairs(list) do
    local t = data.raw[p[1]]
    if t then t[p[2]] = nil end
  end
end

if not kinetic then
  drop({
    { "ammo-turret", S.BOMBARDER }, { "item", S.BOMBARDER }, { "recipe", S.BOMBARDER },
    { "ammo", "iosys-carbon-steel-impact-rod" }, { "ammo", "iosys-tungsten-impact-rod" },
    { "recipe", "iosys-carbon-steel-impact-rod" }, { "recipe", "iosys-carbon-steel-impact-rod-casting" },
    { "recipe", "iosys-tungsten-impact-rod" },
    { "technology", S.TECH_KINETIC }, { "technology", S.TECH_TUNGSTEN }, { "technology", S.TECH_CARPET },
    { "technology", S.TECH_DEMOLISHER },
    { "virtual-signal", "iosys-signal-ready" },
    { "achievement", S.ACHIEVEMENTS.water }, { "achievement", S.ACHIEVEMENTS.comet }, { "achievement", S.ACHIEVEMENTS.carpet },
    { "tips-and-tricks-item", S.TIPS.kinetic },
  })
  for name in pairs(S.INF_BOMBARDERS) do drop({ { "ammo-turret", name }, { "item", name } }) end
  -- (the hidden combinator of the dropper's signal also carries the condenser's: scripts/chelios.lua)
  if not chelios then drop({ { "constant-combinator", S.BOMBARDER_SIGNAL } }) end
  -- (the evaporation research's line about the rods cracking ore)
  local evap = data.raw.technology[S.TECH_EVAPORATE]
  if evap and evap.effects then
    for i = #evap.effects, 1, -1 do
      local d = evap.effects[i].effect_description
      if d and d[1] == "modifier-description.iosys-rod-crack" then table.remove(evap.effects, i) end
    end
  end
end

if not thunder then
  drop({
    { "electric-turret", S.CORE }, { "item", S.CORE }, { "recipe", S.CORE },
    { "simple-entity-with-owner", S.COIL }, { "item", S.COIL }, { "recipe", S.COIL },
    { "ammo", S.THUNDER_DISPLAY }, { "ammo", S.RED_DISPLAY },
    { "technology", S.TECH_THUNDER }, { "technology", S.TECH_EXPERIMENT }, { "technology", S.TECH_RED },
    { "technology", S.TECH_CAPTURE }, { "item", S.RED_CAUGHT },
    { "technology", S.TECH_STORM }, { "lightning", S.STORM_BOLT }, { "virtual-signal", S.SIGNAL_STORM },
    { "virtual-signal", "iosys-signal-stored-bolts" },
    { "electric-turret", S.INF_CORE }, { "item", S.INF_CORE },
    { "item", S.ICE_THROWN },
    { "achievement", S.ACHIEVEMENTS.thunder_kill }, { "achievement", S.ACHIEVEMENTS.resonance }, { "achievement", S.ACHIEVEMENTS.zapper },
    { "tips-and-tricks-item", S.TIPS.thunder },
  })
end

if not thunder then
  drop({ { "technology", S.TECH_CHAIN } })
  -- texts of C.H.E.L.I.O.S. that name the orbital lightning (its icon would show broken): without it
  local inert = (data.raw.item or {})[S.INERT_CHELIOPHYLL]
  if inert then inert.localised_description = { "item-description.iosys-inert-cheliophyll-no-thunder" } end
  local tip = (data.raw["tips-and-tricks-item"] or {})[S.TIPS.chelios_build]
  if tip then tip.localised_description = { "tips-and-tricks-item-description.iosys-tips-chelios-build-no-thunder" } end
end

-- the impact rod induced acceleration takes both: the rods and the cores' field
if not (kinetic and thunder) then
  drop({
    { "technology", S.TECH_ANOMALY }, { "technology", S.TECH_ACCEL }, { "item", S.ROD_DEFLECTED },
  })
  for _, x in pairs(S.ACCEL.rods) do drop({ { "ammo", x.item }, { "projectile", x.item .. "-tooltip" } }) end
  -- the K.O.M.E.T. tip without its line on the acceleration (it names the research and the core)
  local tip = (data.raw["tips-and-tricks-item"] or {})[S.TIPS.kinetic]
  if tip then tip.localised_description = { "tips-and-tricks-item-description.iosys-tips-kinetic-no-thunder" } end
end

if not gazer then
  drop({
    { "beacon", S.GAZER }, { "beacon", S.INF_GAZER }, { "item", S.INF_GAZER },
{ "electric-energy-interface", S.GAZER_POWER }, { "item", S.GAZER }, { "recipe", S.GAZER },
    { "radar", S.GAZER_MARKER }, { "technology", S.TECH_GAZER }, { "technology", S.TECH_AUTO },
    { "technology", S.TECH_PREDICT }, { "technology", S.TECH_MOVEMENT }, { "item", S.FISH_RELEASED },
    { "beacon", S.PREDICTOR }, { "item", S.PREDICTOR }, { "electric-energy-interface", S.PREDICTOR_POWER },
    { "assembling-machine", S.PREDICTOR_SITE }, { "assembling-machine", S.PREDICTOR_RAISE_SITE }, { "item", S.PREDICTOR_CFG.done },
    { "recipe", S.PREDICTOR_CFG.steps[1].recipe }, { "recipe", S.PREDICTOR_CFG.steps[2].recipe },
    { "recipe", S.PREDICTOR_CFG.raise_steps[1].recipe }, { "recipe", S.PREDICTOR_CFG.raise_steps[2].recipe },
    { "recipe-category", S.PREDICTOR_CFG.category }, { "explosion", S.PREDICTOR_SPARK },
    { "achievement", S.ACHIEVEMENTS.first_light }, { "achievement", S.ACHIEVEMENTS.fish },
    { "achievement", S.ACHIEVEMENTS.precrime }, { "achievement", S.ACHIEVEMENTS.panopticon },
    { "tips-and-tricks-item", S.TIPS.gazer }, { "tips-and-tricks-item", S.TIPS.explore },
    { "tips-and-tricks-item", S.TIPS.watch }, { "tips-and-tricks-item", S.TIPS.auto },
    { "tips-and-tricks-item", S.TIPS.predict },
  })
end

-- (its buildings, items and recipes were never made: data.lua)
if not chelios then
  drop({
    { "technology", S.TECH_CHELIOS }, { "technology", S.TECH_EVAPORATE }, { "technology", S.TECH_SUN },
    { "technology", S.TECH_DARK }, { "technology", S.TECH_OVERGROWTH },
    { "tips-and-tricks-item", S.TIPS.chelios_overclock },
    { "item", S.ORE_HEATED }, { "tips-and-tricks-item", S.TIPS.chelios },
    { "tips-and-tricks-item", S.TIPS.chelios_leaf }, { "tips-and-tricks-item", S.TIPS.chelios_beam },
    { "tips-and-tricks-item", S.TIPS.chelios_build }, { "achievement", S.ACHIEVEMENTS.three_body },
    { "achievement", S.ACHIEVEMENTS.never_sets }, { "achievement", S.ACHIEVEMENTS.empire },
    { "achievement", S.ACHIEVEMENTS.lava },
  })
end

-- melting an asteroid takes both: the beam and the asteroid siege cannon
if not (chelios and data.raw.technology[S.TECH_SLINGER]) then
  drop({ { "technology", S.TECH_MELT }, { "item", S.ASTEROID_HEATED }, { "tips-and-tricks-item", S.TIPS.melt } })
end

-- nothing that kills: no predictive strike, so nothing for the broadening perspectives research to lead to
-- (the predictive strike tip goes with its research: a tip may not wait for a research not there)
if not (kinetic or thunder) then
  drop({ { "technology", S.TECH_PREDICT }, { "technology", S.TECH_MOVEMENT }, { "item", S.FISH_RELEASED },
    { "tips-and-tricks-item", S.TIPS.predict }, { "achievement", S.ACHIEVEMENTS.precrime } })
end

if not (kinetic or thunder or gazer or chelios or data.raw.technology[S.TECH_SLINGER]) then
  drop({
    { "selection-tool", S.DESIGNATOR }, { "shortcut", "iosys-give-designator" }, { "shortcut", "iosys-toggle-status" },
    { "technology", S.TECH_AREA }, { "technology", S.TECH_BASE }, { "technology", S.TECH_QUEUE },
    { "achievement", S.ACHIEVEMENTS.self },
    { "tips-and-tricks-item", S.TIPS.system }, { "tips-and-tricks-item", S.TIPS.designator },
    { "tips-and-tricks-item", S.TIPS.chelios }, { "tips-and-tricks-item", S.TIPS.chelios_leaf },
    { "tips-and-tricks-item", S.TIPS.chelios_beam }, { "tips-and-tricks-item", S.TIPS.status },
    { "tips-and-tricks-item", S.TIPS.chelios_build }, { "tips-and-tricks-item", S.TIPS.chelios_overclock },
    { "tips-and-tricks-item-category", S.TIPS.category },
  })
  for _, name in pairs({ "iosys-ammo-next", "iosys-ammo-previous", "iosys-density-down", "iosys-density-up", "iosys-point-preview",
    "iosys-give-designator", "iosys-toggle-gui", "iosys-weapon-next", "iosys-weapon-previous" }) do
    data.raw["custom-input"][name] = nil
  end
else
  -- the area targeting research only needs the weapons that exist
  local area = data.raw.technology[S.TECH_AREA]
  if area then
    local keep = {}
    for _, pre in pairs(area.prerequisites or {}) do
      if data.raw.technology[pre] then keep[#keep + 1] = pre end
    end
    area.prerequisites = keep
  end
end
