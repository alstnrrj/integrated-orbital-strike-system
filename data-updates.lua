local S = require("shared")
local G = "__integrated-orbital-strike-system__/graphics/"

local function on(name) return settings.startup[name] and settings.startup[name].value ~= false end

-- Orbital thunderstrike damage rides on the electric weapons damage research: +30% at level 3,
-- then +15% per level from level 4 (infinite).
if on("iosys-enable-thunder") then
  for name, modifier in pairs({ ["electric-weapons-damage-3"] = 0.3, ["electric-weapons-damage-4"] = 0.15 }) do
    local tech = data.raw.technology[name]
    if tech then
      tech.effects = tech.effects or {}
      table.insert(tech.effects, {
        type = "ammo-damage", ammo_category = S.AMMO_CATEGORY_THUNDER, modifier = modifier,
        icons = { { icon = G .. "signal/stored-bolts.png", icon_size = 64 } },
      })
    end
  end
end

-- Impact rods ride on the physical projectile damage research from level 5 (where tank shells start
-- getting it too): +10% at level 5, +20% at 6, then +15% a level (infinite).
-- Every orbital weapon gets +30% from its finite levels and +15% per infinite level.
if on("iosys-enable-kinetic") then
  for level, modifier in pairs({ [5] = 0.1, [6] = 0.2, [7] = 0.15 }) do
    local tech = data.raw.technology["physical-projectile-damage-" .. level]
    if tech then
      tech.effects = tech.effects or {}
      table.insert(tech.effects, {
        type = "ammo-damage", ammo_category = S.AMMO_CATEGORY_KINETIC, modifier = modifier,
        icons = { { icon = G .. "icons/tungsten-rod.png", icon_size = 64 } },
      })
    end
  end
end

-- The C.H.E.L.I.O.S. beam (its laser and fire parts alike) rides on the laser weapons damage research:
-- +10% at level 5, +20% at 6, then +15% a level (infinite).
if data.raw.fluid[S.PHOTONS] then
  local BEAM_ICON = { { icon = G .. "icons/chelios-beam.png", icon_size = 64 } }
  for level, modifier in pairs({ [5] = 0.1, [6] = 0.2, [7] = 0.15 }) do
    local tech = data.raw.technology["laser-weapons-damage-" .. level]
    if tech then
      tech.effects = tech.effects or {}
      table.insert(tech.effects, { type = "ammo-damage", ammo_category = S.AMMO_CATEGORY_PHOTONS, modifier = modifier, icons = BEAM_ICON })
    end
  end
end

-- Cliff explosives research: impact rods break cliffs where they land.
if on("iosys-enable-kinetic") and data.raw.technology["cliff-explosives"] then
  local tech = data.raw.technology["cliff-explosives"]
  tech.effects = tech.effects or {}
  table.insert(tech.effects, {
    type = "nothing", icon = G .. "icons/carbon-steel-rod.png", icon_size = 64,
    effect_description = { "modifier-description.iosys-rod-cliffs" },
  })
end
