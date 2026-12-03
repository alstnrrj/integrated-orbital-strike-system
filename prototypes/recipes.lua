local S = require("shared")

local function item(name, amount) return { type = "item", name = name, amount = amount } end

data:extend({
  {
    type = "recipe",
    name = S.BOMBARDER,
    categories = { "advanced-crafting" }, -- not by hand
    enabled = false,
    energy_required = 30,
    ingredients = {
      item("artillery-turret", 1),
      item("tungsten-plate", 100),
      item("low-density-structure", 50),
      item("processing-unit", 50),
      item("electric-engine-unit", 40),
      item("bulk-inserter", 2),
    },
    results = { item(S.BOMBARDER, 1) },
  },
  {
    type = "recipe",
    name = "iosys-tungsten-impact-rod",
    categories = { "metallurgy" },
    enabled = false,
    energy_required = 30,
    ingredients = {
      item("tungsten-plate", 80),
      item("tungsten-carbide", 40),
      { type = "fluid", name = "molten-iron", amount = 1500 },
    },
    results = { item("iosys-tungsten-impact-rod", 1) },
    allow_productivity = true,
  },
  {
    type = "recipe",
    name = "iosys-carbon-steel-impact-rod",
    categories = { "advanced-crafting" }, -- not by hand
    enabled = false,
    energy_required = 15,
    ingredients = {
      item("steel-plate", 50),
      item("iron-plate", 20),
      item("carbon", 10),
    },
    results = { item("iosys-carbon-steel-impact-rod", 1) },
    allow_productivity = true,
  },
  {
    type = "recipe",
    name = "iosys-carbon-steel-impact-rod-casting",
    categories = { "metallurgy" },
    hide_from_player_crafting = true, -- made only in a foundry: kept out of the character's crafting menu
    icons = {
      { icon = "__integrated-orbital-strike-system__/graphics/icons/carbon-steel-rod.png", icon_size = 64 },
      -- (the game's own picture when another mod has taken the fluid away or given it layered icons)
      { icon = (data.raw.fluid["molten-iron"] and data.raw.fluid["molten-iron"].icon)
          or "__space-age__/graphics/icons/fluid/molten-iron.png", icon_size = 64, scale = 0.25, shift = { -8, 8 } },
    },
    subgroup = "iosys-orbital-ammo",
    order = "a[impact-rod]-b",
    enabled = false,
    energy_required = 15,
    ingredients = {
      { type = "fluid", name = "molten-iron", amount = 1800 },
      item("carbon", 10),
    },
    results = { item("iosys-carbon-steel-impact-rod", 1) },
    allow_productivity = true,
    allow_decomposition = false,
  },
  {
    type = "recipe",
    name = S.CORE,
    categories = { "electromagnetics" },
    enabled = false,
    energy_required = 60,
    ingredients = {
      item("superconductor", 200),
      item("supercapacitor", 100),
      item("low-density-structure", 200),
      item("processing-unit", 200),
      item("lightning-collector", 2),
      { type = "fluid", name = "electrolyte", amount = 500 },
    },
    results = { item(S.CORE, 1) },
  },
  {
    type = "recipe",
    name = S.COIL,
    categories = { "electromagnetics" },
    enabled = false,
    energy_required = 20,
    ingredients = {
      item("superconductor", 40),
      item("holmium-plate", 20),
      item("copper-plate", 100),
      item("steel-plate", 50),
    },
    results = { item(S.COIL, 1) },
  },
})
