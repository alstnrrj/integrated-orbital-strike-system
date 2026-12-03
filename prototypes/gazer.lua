-- Orbital planet gazer (2.0.0): the building, its item and recipe, and the hidden radar that gives
-- sight of one chunk below.
local S = require("shared")
local C = S.GAZER_CFG

local space_only = { { property = "pressure", min = 0, max = 0 } }
local ROCKET = 1000000 -- g, a rocket's lift

-- The picture: Factorio's old beacon as kept by the Classic Beacon mod (Kirazy, MIT; see credits.txt),
-- recoloured and drawn at 5x5 (the beacon is 3x3). The files are already scaled by 5/3 (64 px a
-- tile); the shifts are that mod's, times 5/3. The antenna on top turns (32 frames).
local k = (C.half * 2) / 3
local E = "__integrated-orbital-strike-system__/graphics/entity/"
local function px(x, y) return { x / 32 * k, y / 32 * k } end
local graphics_set = {
  module_icons_suppressed = false,
  animation_list = {
    {
      render_layer = "lower-object-above-shadow",
      always_draw = true,
      animation = {
        layers = {
          { filename = E .. "gazer-base.png", width = 387, height = 310, scale = 0.5, shift = px(11, 1.5) },
          { filename = E .. "gazer-base-shadow.png", width = 387, height = 310, scale = 0.5, shift = px(11, 1.5), draw_as_shadow = true },
        },
      },
    },
    {
      render_layer = "object",
      always_draw = true,
      animation = {
        layers = {
          {
            filename = E .. "gazer-antenna.png", width = 180, height = 167, line_length = 8, frame_count = 32,
            animation_speed = 0.5, scale = 0.5, shift = px(-1, -55),
          },
          {
            filename = E .. "gazer-antenna-shadow.png", width = 210, height = 163, line_length = 8, frame_count = 32,
            animation_speed = 0.5, scale = 0.5, shift = px(100.5, 15.5), draw_as_shadow = true,
          },
        },
      },
    },
  },
}
local ICON = "__integrated-orbital-strike-system__/graphics/icons/gazer.png"

-- The vanilla beacon's curve (each of n counts 1 / sqrt(n)): the game draws it in the tooltip.
local profile = {}
for n = 1, 100 do profile[n] = 1 / math.sqrt(n) end

-- Tooltip lines (quality_values gives each quality its own value).
local function per_quality(fn)
  local values = {}
  for name, q in pairs(data.raw.quality or {}) do
    if name ~= "quality-unknown" then values[name] = fn(q.level or 0) end
  end
  return values
end
local function seconds(level) return { "iosys-tooltip.seconds", tostring(S.gazer_flash_ticks(level) / 60) } end
local function recover(level) return { "iosys-tooltip.gazer-recover-value", string.format("%g", S.gazer_recover(level)) } end

data:extend({
  -- Heard where an area is lit (the beep of the vanilla radar's sound, cut out of it).
  { type = "sound", name = "iosys-gazer-scan", filename = "__integrated-orbital-strike-system__/sound/gazer-scan.ogg", volume = 1.0, category = "game-effect" },
  -- Heard where a zone of continuous coverage is erased: the same beep, lower.
  { type = "sound", name = "iosys-gazer-erase", filename = "__integrated-orbital-strike-system__/sound/gazer-scan.ogg", volume = 1.0, speed = 0.8, category = "game-effect" },
  -- A beacon that reaches nothing (its area is its own body, and it has no module slots): the game
  -- gives it the transmission graph. The radars of its platform are what the graph calls beacons.
  {
    type = "beacon",
    name = S.GAZER,
    icon = ICON,
    icon_size = 64,
    flags = { "placeable-player", "player-creation" },
    minable = { mining_time = 1, result = S.GAZER },
    max_health = 2000,
    corpse = "big-remnants",
    dying_explosion = "big-explosion",
    collision_box = { { -C.half + 0.1, -C.half + 0.1 }, { C.half - 0.1, C.half - 0.1 } },
    selection_box = { { -C.half, -C.half }, { C.half, C.half } },
    surface_conditions = space_only,
    -- its power is drawn by the hidden consumer below
    energy_source = { type = "void" },
    energy_usage = "1W",
    supply_area_distance = 0,
    distribution_effectivity = C.effectivity,
    distribution_effectivity_bonus_per_quality_level = C.effectivity_per_level,
    module_slots = 0,
    allowed_effects = { "consumption" },
    profile = profile,
    beacon_counter = "total",
    graphics_set = graphics_set,
    -- the vanilla beacon's sounds
    open_sound = { filename = "__base__/sound/open-close/beacon-open.ogg", volume = 0.25 },
    close_sound = { filename = "__base__/sound/open-close/beacon-close.ogg", volume = 0.25 },
    working_sound = {
      sound = {
        variations = {
          { filename = "__base__/sound/beacon-1.ogg", volume = 0.3 },
          { filename = "__base__/sound/beacon-2.ogg", volume = 0.3 },
        },
        audible_distance_modifier = 0.33,
      },
      max_sounds_per_prototype = 3,
    },
    custom_tooltip_fields = {
      { name = { "iosys-tooltip.gazer-usage" }, value = { "iosys-tooltip.mw", string.format("%g", C.usage / 1e6) } },
      { name = { "iosys-tooltip.gazer-recover" }, value = recover(0), quality_values = per_quality(recover) },
      { name = { "iosys-tooltip.gazer-flash" }, value = seconds(0), quality_values = per_quality(seconds) },
    },
  },
  -- Hidden consumer on the gazer: draws its power.
  {
    type = "electric-energy-interface",
    name = S.GAZER_POWER,
    localised_name = { "entity-name." .. S.GAZER },
    icon = ICON,
    icon_size = 64,
    flags = { "not-on-map", "not-blueprintable", "not-deconstructable", "placeable-off-grid",
      "no-automated-item-removal", "no-automated-item-insertion" },
    hidden = true,
    hidden_in_factoriopedia = true,
    selectable_in_game = false,
    max_health = 1,
    collision_box = { { -0.1, -0.1 }, { 0.1, 0.1 } },
    collision_mask = { layers = {} },
    gui_mode = "none",
    allow_copy_paste = false,
    energy_source = {
      type = "electric",
      usage_priority = "secondary-input",
      buffer_capacity = tostring(C.usage) .. "J",
      input_flow_limit = tostring(C.usage * 2) .. "W",
      output_flow_limit = "0W",
    },
    energy_production = "0W",
    energy_usage = tostring(C.usage) .. "W",
  },
  -- Hidden radar placed in each chunk being lit: live sight of its own chunk, then removed.
  {
    type = "radar",
    name = S.GAZER_MARKER,
    icon = ICON,
    icon_size = 64,
    flags = { "not-on-map", "not-blueprintable", "not-deconstructable", "placeable-off-grid",
      "no-automated-item-removal", "no-automated-item-insertion" },
    hidden = true,
    hidden_in_factoriopedia = true,
    selectable_in_game = false,
    max_health = 1,
    is_military_target = false,
    collision_box = { { -0.1, -0.1 }, { 0.1, 0.1 } },
    collision_mask = { layers = {} },
    energy_source = { type = "void" },
    energy_usage = "1W",
    -- never: it has no far range to scan, and each scan would be an event for the script
    energy_per_sector = "1YJ",
    -- with its 1 W: draws its chunk on the map again every 30 seconds, about as often as a
    -- vanilla radar does for each of its chunks (the live sight of the chunk does not wait for it)
    energy_per_nearby_scan = "1J",
    max_distance_of_sector_revealed = 0,
    max_distance_of_nearby_sector_revealed = 0,
    connects_to_other_radars = false,
  },
  {
    type = "item",
    name = S.GAZER,
    icon = ICON,
    icon_size = 64,
    subgroup = "iosys-orbital-weapons",
    order = "d[gazer]",
    place_result = S.GAZER,
    stack_size = 1,
    weight = ROCKET,
  },
  {
    type = "recipe",
    name = S.GAZER,
    enabled = false,
    energy_required = 60,
    categories = { "crafting-with-fluid" }, -- the water: not by hand
    -- all made on Nauvis; the fish is the one who picks the targets (like the spidertron's)
    ingredients = {
      { type = "fluid", name = "water", amount = 50 },
      { type = "item", name = "processing-unit", amount = 200 },
      { type = "item", name = "steel-plate", amount = 500 },
      { type = "item", name = "beacon", amount = 5 },
      { type = "item", name = "selector-combinator", amount = 20 },
      { type = "item", name = "raw-fish", amount = 1 },
    },
    results = { { type = "item", name = S.GAZER, amount = 1 } },
  },
})

-- Test gazer for the map editor: no recipe or research, tinted a little. It needs no radars or
-- power; its numbers are set in its own window (it opens instead of the module slots).
do
  local tint = { 0.75, 1, 0.85, 1 }
  local e = table.deepcopy(data.raw.beacon[S.GAZER])
  e.name = S.INF_GAZER
  e.icon = nil
  e.icons = { { icon = ICON, icon_size = 64, tint = tint } }
  e.minable = { mining_time = 0.5, result = S.INF_GAZER }
  e.hidden = true -- (out of Factoriopedia's lists too; placed from its hidden item in the map editor)
  e.hidden_in_factoriopedia = true
  e.subgroup = "iosys-orbital-weapons"
  e.order = "z[test]-c[gazer]"
  -- (it keeps module slots, unlike the real one: clicking it opens a window for the script to
  -- replace with its own; the game refuses a beacon with slots and no effect allowed)
  e.module_slots = 2
  e.custom_tooltip_fields = nil
  e.localised_name = { "entity-name." .. S.INF_GAZER }
  e.localised_description = { "entity-description." .. S.INF_GAZER }
  for _, part in pairs(e.graphics_set.animation_list) do
    for _, layer in pairs(part.animation.layers) do
      if not layer.draw_as_shadow then layer.tint = tint end
    end
  end
  data:extend({
    e,
    -- a hidden item, so it shows in the map editor's Unsorted item tab (like the infinity chest)
    {
      type = "item", name = S.INF_GAZER, icons = e.icons, hidden = true, hidden_in_factoriopedia = true,
      subgroup = "other", order = "z[iosys-test]-z[test]-c[gazer]", place_result = S.INF_GAZER, stack_size = 50,
      auto_recycle = false,
      localised_name = e.localised_name, localised_description = e.localised_description,
    },
  })
end

-- L.U.M.E.N. predictor (2.0.0): what an observatory is upgraded to, in its place. The same
-- building in a lighter colour; it works as an observatory S.PREDICTOR_CFG.levels quality levels
-- higher and draws more power. It has an item (what mining it gives) but no recipe: the way to
-- one is the construction site below (scripts/predictor.lua).
do
  local PC = S.PREDICTOR_CFG
  local PICON = "__integrated-orbital-strike-system__/graphics/icons/predictor.png"
  local p = table.deepcopy(data.raw.beacon[S.GAZER])
  p.name = S.PREDICTOR
  p.icon = PICON
  p.minable = { mining_time = 1, result = S.PREDICTOR }
  p.max_health = 3000
  -- (the hologram stands well above the building: the pictures of it in tooltips make room for it)
  p.drawing_box_vertical_extension = 3.5
  p.distribution_effectivity = C.effectivity + C.effectivity_per_level * PC.levels
  p.graphics_set.animation_list[1].animation.layers[1].filename = E .. "predictor-base.png"
  p.graphics_set.animation_list[2].animation.layers[1].filename = E .. "predictor-antenna.png"
  -- the hologram over the antenna, always there (made with tools/predictor_fx.ps1: 64 px a tile;
  -- the tip of its beam is the middle of the antenna)
  p.graphics_set.animation_list[3] = {
    render_layer = "higher-object-above",
    always_draw = true,
    animation = {
      filename = E .. "predictor-hologram.png", width = 220, height = 190, line_length = 7, frame_count = 42,
      animation_speed = 0.25, scale = 0.5, shift = { -2.8 / 64, -275 / 64 }, draw_as_glow = true,
    },
  }
  local function p_recover(level) return recover(level + PC.levels) end
  local function p_seconds(level) return seconds(level + PC.levels) end
  p.custom_tooltip_fields = {
    { name = { "iosys-tooltip.gazer-usage" }, value = { "iosys-tooltip.mw", string.format("%g", PC.usage / 1e6) } },
    { name = { "iosys-tooltip.gazer-recover" }, value = p_recover(0), quality_values = per_quality(p_recover) },
    { name = { "iosys-tooltip.gazer-flash" }, value = p_seconds(0), quality_values = per_quality(p_seconds) },
  }

  local power = table.deepcopy(data.raw["electric-energy-interface"][S.GAZER_POWER])
  power.name = S.PREDICTOR_POWER
  power.localised_name = { "entity-name." .. S.PREDICTOR }
  power.icon = PICON
  power.energy_source.buffer_capacity = tostring(PC.usage) .. "J"
  power.energy_source.input_flow_limit = tostring(PC.usage * 2) .. "W"
  power.energy_usage = tostring(PC.usage) .. "W"

  -- The construction site: the predictor's picture, dark and with the antenna standing still.
  -- An assembler without an item; the script sets and locks its recipe (one of the two steps).
  local dark = { 0.5, 0.5, 0.5, 1 }
  local site = {
    type = "assembling-machine",
    name = S.PREDICTOR_SITE,
    icon = PICON,
    icon_size = 64,
    flags = { "placeable-player", "player-creation", "not-blueprintable", "not-upgradable" },
    minable = { mining_time = 1 }, -- what it gives is added by the script (what it was, and the materials)
    max_health = 2000,
    corpse = "big-remnants",
    dying_explosion = "big-explosion",
    collision_box = { { -C.half + 0.1, -C.half + 0.1 }, { C.half - 0.1, C.half - 0.1 } },
    selection_box = { { -C.half, -C.half }, { C.half, C.half } },
    surface_conditions = space_only,
    allow_copy_paste = false,
    crafting_categories = { PC.category },
    crafting_speed = 1,
    energy_source = { type = "electric", usage_priority = "secondary-input" },
    energy_usage = tostring(PC.site_usage) .. "W",
    open_sound = { filename = "__base__/sound/open-close/beacon-open.ogg", volume = 0.25 },
    close_sound = { filename = "__base__/sound/open-close/beacon-close.ogg", volume = 0.25 },
    -- the sound of the vanilla assembling machine 3, while a step is being worked on
    working_sound = {
      sound = { filename = "__base__/sound/assembling-machine-t3-1.ogg", volume = 0.45, audible_distance_modifier = 0.5 },
      fade_in_ticks = 4,
      fade_out_ticks = 20,
    },
    graphics_set = {
      animation = {
        layers = {
          { filename = E .. "predictor-base.png", width = 387, height = 310, scale = 0.5, shift = px(11, 1.5), tint = dark },
          { filename = E .. "gazer-base-shadow.png", width = 387, height = 310, scale = 0.5, shift = px(11, 1.5), draw_as_shadow = true },
          { filename = E .. "predictor-antenna.png", width = 180, height = 167, scale = 0.5, shift = px(-1, -55), tint = dark },
          { filename = E .. "gazer-antenna-shadow.png", width = 210, height = 163, scale = 0.5, shift = px(100.5, 15.5), draw_as_shadow = true },
          -- the construction lamps, unlit (made with tools/site_lamps.ps1: 64 px a tile, their box is
          -- 7, 22 px off the middle of the building)
          { filename = E .. "predictor-site-lamps-off.png", width = 314, height = 256, scale = 0.5, shift = { 7 / 64, 22 / 64 } },
        },
      },
      -- while a step is being worked on the lamps blink (about once a second)
      working_visualisations = {
        {
          animation = {
            filename = E .. "predictor-site-lamps.png", width = 314, height = 256, frame_count = 8, line_length = 8,
            scale = 0.5, shift = { 7 / 64, 22 / 64 }, animation_speed = 0.13, draw_as_glow = true,
          },
        },
      },
    },
  }

  -- the site for raising a built predictor's quality: the same, but the predictor in its own colours
  -- (it is already finished; only the lamps say work is going on)
  local raise_site = table.deepcopy(site)
  raise_site.name = S.PREDICTOR_RAISE_SITE
  for _, layer in ipairs(raise_site.graphics_set.animation.layers) do layer.tint = nil end

  local protos = {
    p, power, site, raise_site,
    {
      type = "item",
      name = S.PREDICTOR,
      icon = PICON,
      icon_size = 64,
      subgroup = "iosys-orbital-weapons",
      order = "d[gazer]-b[predictor]",
      place_result = S.PREDICTOR,
      stack_size = 1,
      weight = ROCKET,
    },
    { type = "recipe-category", name = PC.category },
    -- a glowing dot that rises from the antenna, sways and fades (three ways of swaying); the script
    -- makes one every few ticks while predicted strikes are ready (scripts/gazer_predict.lua)
    {
      type = "explosion",
      name = S.PREDICTOR_SPARK,
      flags = { "not-on-map", "placeable-off-grid" },
      hidden = true,
      animations = {
        { filename = E .. "predictor-spark.png", width = 48, height = 128, y = 0, frame_count = 20, line_length = 20, animation_speed = 0.33, scale = 0.5, draw_as_glow = true },
        { filename = E .. "predictor-spark.png", width = 48, height = 128, y = 128, frame_count = 20, line_length = 20, animation_speed = 0.33, scale = 0.5, draw_as_glow = true },
        { filename = E .. "predictor-spark.png", width = 48, height = 128, y = 256, frame_count = 20, line_length = 20, animation_speed = 0.33, scale = 0.5, draw_as_glow = true },
      },
    },
    -- made by each step: never leaves the site (the script takes it as "this step is finished")
    {
      type = "item", name = PC.done, icon = PICON, icon_size = 64, stack_size = 1,
      hidden = true, hidden_in_factoriopedia = true, auto_recycle = false,
    },
  }
  -- (enabled from the start: the game does not craft a recipe that is not; only the script sets them)
  local all_steps = {}
  for _, list in ipairs({ PC.steps, PC.raise_steps }) do
    for _, step in ipairs(list) do all_steps[#all_steps + 1] = step end
  end
  -- each step's icon, from the game's own icons: fish + speed module 3, biter egg + pentapod egg;
  -- the quality-raise steps add an orange up arrow at the top left
  -- (shift is in pixels of a 32-pixel icon, from its centre; scale 0.5 = a whole 64-pixel icon)
  local FISH = { icon = "__base__/graphics/icons/fish.png", icon_size = 64, scale = 0.5 }
  local QP = { icon = "__base__/graphics/icons/speed-module-3.png", icon_size = 64, scale = 0.297, shift = { 6.5, 6.5 } }
  local BITER = { icon = "__space-age__/graphics/icons/biter-egg.png", icon_size = 64, scale = 0.344, shift = { -5, -4 } }
  local PENTA = { icon = "__space-age__/graphics/icons/pentapod-egg.png", icon_size = 64, scale = 0.344, shift = { 5, 4 } }
  local UP = { icon = "__base__/graphics/icons/arrows/up-arrow.png", icon_size = 64, scale = 0.219, shift = { -9, -9 }, tint = { 1, 0.6, 0.1 } }
  local step_icons = {
    [PC.steps[1].recipe] = { FISH, QP },
    [PC.raise_steps[1].recipe] = { FISH, QP, UP },
    [PC.steps[2].recipe] = { BITER, PENTA },
    [PC.raise_steps[2].recipe] = { BITER, PENTA, UP },
  }
  for _, step in ipairs(all_steps) do
    local ingredients = {}
    for i, ing in ipairs(step.ingredients) do ingredients[i] = { type = "item", name = ing[1], amount = ing[2] } end
    protos[#protos + 1] = {
      type = "recipe",
      name = step.recipe,
      icons = step_icons[step.recipe],
      categories = { PC.category },
      enabled = true,
      hidden = true,
      hidden_in_factoriopedia = true,
      hide_from_player_crafting = true,
      auto_recycle = false,
      energy_required = step.seconds,
      ingredients = ingredients,
      results = { { type = "item", name = PC.done, amount = 1 } },
    }
  end
  data:extend(protos)
end
