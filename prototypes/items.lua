local S = require("shared")
local G = "__integrated-orbital-strike-system__/graphics/"
local item_sounds = require("__base__.prototypes.item_sounds")

local ROCKET = 1000000 -- rocket lift weight
local function n_per_rocket(n) return math.floor(ROCKET / n) end

-- The cooldown multiplier, at the top of the tooltip (above the stack size), for both rods.
-- Under it: what the rod goes through of a target's resistance (of the percentage, and of the
-- flat reduction).
local function rod_tooltip(a)
  local function percent(x) return { "iosys-tooltip.percent", string.format("%g", math.floor((x or 0) * 100 + 0.5)) } end
  return {
    {
      name = { "iosys-tooltip.cooldown-mult" },
      value = { "iosys-tooltip.times", string.format("%.1f", a.cooldown_mult or 1) },
      order = 0,
    },
    { name = { "iosys-tooltip.pierce" }, value = percent(a.pierce), order = 1 },
    { name = { "iosys-tooltip.pierce-flat" }, value = percent(a.pierce_flat), order = 2 },
  }
end

-- Shown under the rod's area: it breaks the cliffs there (the script does, once cliff explosives are
-- researched: kinetic.lua). Display only, as the areas.
local function cliffs(radius)
  return { type = "direct", action_delivery = { type = "instant", target_effects = { { type = "destroy-cliffs", radius = radius } } } }
end

-- The rod's damage areas, as the game shows them in the tooltip (the script deals the real damage).
-- The core first, then the area with the cliffs it breaks (user, 2026-12-09).
local function rod_areas(a)
  local function area(radius, amount, impact)
    local effects = { { type = "damage", damage = { amount = amount, type = "physical" } } }
    if (impact or 0) > 0 then effects[2] = { type = "damage", damage = { amount = impact, type = "impact" } } end
    return { type = "area", radius = radius, action_delivery = { type = "instant", target_effects = effects } }
  end
  return { area(a.core_radius, a.core_damage, a.core_impact), cliffs(a.outer_radius), area(a.outer_radius, a.edge_damage) }
end

-- The same for an accelerated rod (a = S.accel_ammo): the electric damage with the physical, and the
-- band beyond its area where only the electricity goes.
local function accel_areas(a)
  local e = a.accel.electric
  local function area(radius, list)
    local effects = {}
    for _, d in ipairs(list) do
      if d[2] > 0 then effects[#effects + 1] = { type = "damage", damage = { amount = d[2], type = d[1] } } end
    end
    return { type = "area", radius = radius, action_delivery = { type = "instant", target_effects = effects } }
  end
  return {
    area(a.core_radius, { { "physical", a.core_damage }, { "impact", a.core_impact }, { "electric", e.core } }),
    cliffs(a.outer_radius),
    area(a.outer_radius, { { "physical", a.edge_damage }, { "electric", e.edge } }),
    area(a.band_radius, { { "electric", e.band } }),
  }
end

-- Never created: the rod "fires" this projectile only so that the tooltip shows its piercing power
-- in the effect section, like a cannon shell's, with the damage areas under it.
local function tooltip_projectile(name, a)
  return {
    type = "projectile",
    name = name .. "-tooltip",
    hidden = true,
    hidden_in_factoriopedia = true,
    flags = { "not-on-map" },
    acceleration = 0,
    piercing_damage = a.piercing or 0,
    action = a.accel and accel_areas(a) or rod_areas(a),
  }
end

-- Display only, as the bolts below: an accelerated rod (S.ACCEL) for its tooltip, Factoriopedia and
-- the bonus window, and its icon on the designator's HUD. No recipe and never given out: the script
-- accelerates the real rod. On top of its tooltip: the charge it takes out of the cores and its fall.
local function accel_display(ammo, icon, order)
  local a = S.accel_ammo(ammo)
  local name = a.accel.item
  data:extend({ tooltip_projectile(name, a) })
  local fields = rod_tooltip(a)
  fields[#fields + 1] = { name = { "iosys-tooltip.accel-energy" },
    value = { "iosys-tooltip.gigajoules", string.format("%g", a.accel.energy / 1e9) }, order = 2 }
  fields[#fields + 1] = { name = { "iosys-tooltip.accel-fall" },
    value = { "iosys-tooltip.times", string.format("%g", S.ACCEL.flight) }, order = 1 }
  -- (shown: the cooldown, the fall, the charge, then what it pierces -- user, 2026-12-03)
  fields[2].order, fields[3].order = 3, 4
  return {
    type = "ammo",
    name = name,
    icon = G .. "icons/" .. icon,
    icon_size = 64,
    subgroup = "iosys-orbital-ammo",
    order = "a[impact-rod]-" .. order,
    stack_size = 1,
    weight = ROCKET,
    auto_recycle = false,
    ammo_category = S.AMMO_CATEGORY_KINETIC,
    custom_tooltip_fields = fields,
    ammo_type = {
      target_type = "position",
      action = {
        type = "direct",
        action_delivery = { type = "projectile", projectile = name .. "-tooltip", starting_speed = 1 },
      },
    },
  }
end

local function rod_item(name, icon, order, stack, per_rocket)
  local a = S.AMMO[name]
  data:extend({ tooltip_projectile(name, a) })
  return {
    type = "ammo",
    name = name,
    icon = G .. "icons/" .. icon,
    icon_size = 64,
    subgroup = "iosys-orbital-ammo",
    order = "a[impact-rod]-" .. order,
    stack_size = stack,
    weight = n_per_rocket(per_rocket),
    ammo_category = S.AMMO_CATEGORY_KINETIC,
    custom_tooltip_fields = rod_tooltip(a),
    -- Never fired by the game itself; this only makes the tooltip show the piercing power and the
    -- damage. The script uses shared.lua.
    ammo_type = {
      target_type = "position",
      action = {
        type = "direct",
        action_delivery = { type = "projectile", projectile = name .. "-tooltip", starting_speed = 1 },
      },
    },
  }
end

-- Display only: lets the bonus window show the thunderstrike damage bonus, and Factoriopedia the
-- bolt's damage (a core with no coils). No recipe and never given out; the core fires its bolts by
-- script. Not hidden (a hidden item is not in Factoriopedia either, and its ammo category shows
-- empty); with no recipe it is in no crafting menu, only in Factoriopedia and the item lists.
local function bolt_display(name, icon, order, mult)
  -- the power a bolt takes against a thunderstrike's (at the top, as the rods' cooldown); a red
  -- sprite: what it pierces of a resistance to electric damage
  local fields = {
    { name = { "iosys-tooltip.power-mult" }, value = { "iosys-tooltip.times", string.format("%.1f", mult and S.RED.energy or 1) }, order = 0 },
  }
  if mult then
    fields[2] = { name = { "iosys-tooltip.pierce" }, value = { "iosys-tooltip.percent", string.format("%.2f", S.RED.pierce * 100) }, order = 1 }
  end
  return {
    type = "ammo",
    name = name,
    icon = icon,
    icon_size = 64,
    subgroup = "iosys-orbital-ammo",
    order = "b[bolt]-" .. order,
    stack_size = 1,
    weight = ROCKET, -- (one to a rocket: nothing else to say about a display item's weight)
    auto_recycle = false,
    custom_tooltip_fields = fields,
    ammo_category = S.AMMO_CATEGORY_THUNDER,
    ammo_type = {
      target_type = "position",
      action = {
        type = "area",
        radius = S.THUNDER.bolt_radius * (mult and S.RED.radius or 1),
        action_delivery = {
          type = "instant",
          target_effects = { { type = "damage", damage = { amount = S.THUNDER.base_damage * (mult and S.RED.damage or 1), type = "electric" } } },
        },
      },
    },
  }
end

data:extend({
  -- (the game's lightning icon; the red sprite's: the same, red)
  bolt_display(S.THUNDER_DISPLAY, "__space-age__/graphics/icons/lightning.png", "a"),
  bolt_display(S.RED_DISPLAY, G .. "icons/induced-lightning.png", "b", true),
  rod_item("iosys-carbon-steel-impact-rod", "carbon-steel-rod.png", "a", 5, 5),
  rod_item("iosys-tungsten-impact-rod", "tungsten-rod.png", "c", 2, 2),
  -- (dropped with the researches when K.O.M.E.T. or the inductor is off: prototypes/disable.lua)
  accel_display("iosys-carbon-steel-impact-rod", "accelerated-carbon-steel-rod.png", "b"),
  accel_display("iosys-tungsten-impact-rod", "accelerated-tungsten-rod.png", "d"),
  {
    type = "item",
    name = S.BOMBARDER,
    icon = G .. "icons/bombarder.png",
    icon_size = 64,
    subgroup = "iosys-orbital-weapons",
    order = "a[bombarder]",
    place_result = S.BOMBARDER,
    stack_size = 10,
    weight = n_per_rocket(5),
  },
  {
    type = "item",
    name = S.CORE,
    icon = G .. "icons/core.png",
    icon_size = 64,
    subgroup = "iosys-orbital-weapons",
    order = "b[core]",
    place_result = S.CORE,
    stack_size = 1,
    weight = n_per_rocket(1),
  },
  {
    type = "item",
    name = S.COIL,
    icon = G .. "icons/coil.png",
    icon_size = 64,
    subgroup = "iosys-orbital-weapons",
    order = "c[coil]",
    place_result = S.COIL,
    stack_size = 20,
    weight = n_per_rocket(5),
  },
  {
    type = "selection-tool",
    name = S.DESIGNATOR,
    icon = G .. "icons/designator.png",
    icon_size = 64,
    flags = { "only-in-cursor", "not-stackable", "spawnable" },
    -- next to the artillery targeting remote
    subgroup = "spawnables",
    order = "b[turret]-d[artillery-turret]-c[iosys-designator]",
    stack_size = 1,
    auto_recycle = false,
    -- the artillery targeting remote's sounds
    inventory_move_sound = item_sounds.artillery_remote_inventory_move,
    pick_sound = item_sounds.mechanical_inventory_pickup,
    drop_sound = item_sounds.artillery_remote_inventory_move,
    -- The preview while dragging and the beam following the cursor need these events. (The game
    -- spends time on each of them in proportion to the area dragged, measured about 1.5 ms for 1000
    -- chunks; the startup setting that turned them off was dropped in 2.0.0, the grid limit keeps
    -- the area in check.)
    send_pre_selection_events = true,
    skip_fog_of_war = true,
    always_include_tiles = false,
    -- left click: one shot. Dragging does nothing, so its box is not drawn.
    select = {
      border_color = { 0, 0, 0, 0 },
      cursor_box_type = "entity",
      mode = { "nothing" },
    },
    -- shift + left: nothing (scripts/targeting.lua clears such a drag); no box, so none flashes first
    alt_select = {
      border_color = { 0, 0, 0, 0 },
      cursor_box_type = "entity",
      mode = { "nothing" },
    },
    -- control + shift + left: nothing, as shift + left
    super_forced_select = {
      border_color = { 0, 0, 0, 0 },
      cursor_box_type = "entity",
      mode = { "nothing" },
    },
    -- right drag: area, full coverage. Its box (and shift + right's) drawn by scripts/targeting.lua,
    -- in these colours (box_color): control going down while the left button holds the C.H.E.L.I.O.S.
    -- beam turns the drag into this one, and the beam goes on with no box
    reverse_select = {
      border_color = { 0, 0, 0, 0 },
      cursor_box_type = "copy",
      mode = { "nothing" },
    },
    -- shift + right drag: area, enemies only (needs the target analysis research)
    alt_reverse_select = {
      border_color = { 0, 0, 0, 0 },
      cursor_box_type = "not-allowed",
      mode = { "nothing" },
    },
  },
})

-- Circuit signals
local function signal(name, icon, order)
  return {
    type = "virtual-signal",
    name = name,
    icon = G .. "signal/" .. icon,
    icon_size = 64,
    subgroup = "iosys-signals",
    order = order,
  }
end
data:extend({
  signal("iosys-signal-ready", "ready.png", "a"),
  signal("iosys-signal-stored-bolts", "stored-bolts.png", "b"),
  signal(S.SIGNAL_STORM, "stored-bolts-red.png", "c"),
})

-- Ice thrown into space: never exists as an item, only counted for the lightning experiment
-- (scripts/experiment.lua adds it to the production statistics).
data:extend({
  {
    type = "item",
    name = S.ICE_THROWN,
    icon = "__space-age__/graphics/icons/ice.png",
    icon_size = 64,
    stack_size = 1,
    hidden = true,
    hidden_in_factoriopedia = true,
    auto_recycle = false,
  },
  -- A second a C.H.E.L.I.O.S. beam stood on resources: never exists as an item, only counted for the
  -- ore evaporation experiment (scripts/evaporate.lua).
  {
    type = "item",
    name = S.ORE_HEATED,
    icon = "__base__/graphics/icons/iron-ore.png",
    icon_size = 64,
    stack_size = 1,
    hidden = true,
    hidden_in_factoriopedia = true,
    auto_recycle = false,
  },
  -- A second a C.H.E.L.I.O.S. beam stood on an asteroid left in the ground: only counted, for the asteroid
  -- melting (scripts/melt.lua).
  {
    type = "item",
    name = S.ASTEROID_HEATED,
    icon = "__space-age__/graphics/icons/big-metallic-asteroid.png",
    icon_size = 64,
    stack_size = 1,
    hidden = true,
    hidden_in_factoriopedia = true,
    auto_recycle = false,
  },
  -- Fish released on a planet other than Nauvis: never exists as an item, only counted for
  -- the broadening perspectives research (scripts/fish.lua).
  {
    type = "item",
    name = S.FISH_RELEASED,
    icon = "__base__/graphics/icons/fish.png",
    icon_size = 64,
    stack_size = 1,
    hidden = true,
    hidden_in_factoriopedia = true,
    auto_recycle = false,
  },
  -- A thunderstrike landed where a rod still falling will land: never exists as an item, only counted
  -- for the fall trajectory anomaly research (scripts/thunder.lua).
  {
    type = "item",
    name = S.ROD_DEFLECTED,
    icon = G .. "icons/accelerated-carbon-steel-rod.png",
    icon_size = 64,
    stack_size = 1,
    hidden = true,
    hidden_in_factoriopedia = true,
    auto_recycle = false,
  },
  -- A red sprite taken by a lightning rod: never exists as an item, only counted for the red sprite
  -- capture research (scripts/thunder.lua).
  {
    type = "item",
    name = S.RED_CAUGHT,
    icon = G .. "icons/induced-lightning.png",
    icon_size = 64,
    stack_size = 1,
    hidden = true,
    hidden_in_factoriopedia = true,
    auto_recycle = false,
  },
})

-- Taking the designator with its shortcut or key: the pick sound the artillery targeting remote makes
-- when its shortcut spawns it (the script puts the designator in the cursor, which makes no sound).
data:extend({
  { type = "sound", name = "iosys-designator-pick", category = "gui-effect",
    filename = "__base__/sound/item/mechanical-inventory-pickup.ogg", volume = 0.8 },
})
