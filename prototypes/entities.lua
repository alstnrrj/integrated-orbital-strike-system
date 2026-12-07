local S = require("shared")
local sounds = require("__base__.prototypes.entity.sounds")
local G ="__integrated-orbital-strike-system__/graphics/"

local space_only = { { property = "pressure", min = 0, max = 0 } }
local no_collision = { layers = {} }

------------------------------------------------------------------------------------------------
-- Orbital kinetic bombarder (graphics: Hurricane046, gravity-assembler, CC BY)
------------------------------------------------------------------------------------------------
-- Idle picture without the glow layer; the glow only shows in the firing animation.
local bombarder_still = {
  layers = {
    { filename = G .. "entity/bombarder-animation.png", width = 320, height = 320, x = 0, y = 0, scale = 0.5 },
  },
}

-- Tooltip lines. quality_values gives each quality its own value.
local function qualities()
  local list = {}
  for name, q in pairs(data.raw.quality or {}) do
    if name ~= "quality-unknown" then list[#list + 1] = q end
  end
  return list
end
local function tip(name, value, per_quality, header)
  local f = { name = { "iosys-tooltip." .. name }, value = value, quality_header = header }
  if per_quality then
    f.quality_values = {}
    for _, q in pairs(qualities()) do f.quality_values[q.name] = per_quality(q) end
  end
  return f
end
local function num(n) return string.format("%g", math.floor(n * 10 + 0.5) / 10) end
local function seconds(n) return num(n) end
local function mw(w) return num(w / 1e6) end
local function mw2(w) return string.format("%g", math.floor(w / 1e6 * 100 + 0.5) / 100) end
-- Same default as the game: 1 + 0.3 per quality level.
local function qmult(q) return q.default_multiplier or (1 + 0.3 * (q.level or 0)) end

local K = S.KINETIC
local C = S.THUNDER

-- The bombarder's circuit connector, on the machinery at its lower left (the game's connector
-- sprite, as on the gun turret). A turret without directions takes a list with one connector.
local function turret_connectors()
  return {
    circuit_connector_definitions.create_single(universal_connector_template, {
      variation = 17, main_offset = { -1.84, 1.44 }, shadow_offset = { -1.56, 1.72 }, show_shadow = true,
    }),
  }
end

local empty = { filename = "__core__/graphics/empty.png", width = 1, height = 1, direction_count = 1 }

data:extend({
  { type = "trigger-target-type", name = S.NO_TARGET },
  {
    type = "ammo-turret",
    name = S.BOMBARDER,
    icon = G .. "icons/bombarder.png",
    icon_size = 64,
    flags = { "placeable-player", "player-creation" },
    minable = { mining_time = 1, result = S.BOMBARDER },
    max_health = 2000,
    corpse = "big-remnants",
    dying_explosion = "big-explosion",
    collision_box = { { -2.4, -2.4 }, { 2.4, 2.4 } },
    selection_box = { { -2.5, -2.5 }, { 2.5, 2.5 } },
    surface_conditions = space_only,
    inventory_size = 2,
    automated_ammo_count = 2, -- what inserters put in: a rod or two waiting (one fires, then a cooldown)
    energy_source = {
      type = "electric",
      usage_priority = "secondary-input",
      buffer_capacity = tostring(K.power_buffer) .. "J",
      input_flow_limit = tostring(K.power_input) .. "W",
    },
    energy_per_shot = tostring(K.energy_per_shot) .. "J",
    -- It never aims by itself: it only attacks this target type, which no entity has.
    attack_target_mask = { S.NO_TARGET },
    attack_parameters = {
      type = "projectile",
      ammo_category = S.AMMO_CATEGORY_KINETIC,
      cooldown = K.cooldown,
      range = 0,
      min_range = 0,
    },
    rotation_speed = 0.01,
    preparing_speed = 1,
    folding_speed = 1,
    prepare_range = 0,
    alert_when_attacking = false,
    call_for_help_radius = 1,
    open_sound = sounds.turret_open,
    close_sound = sounds.turret_close,
    graphics_set = { base_visualisation = { animation = bombarder_still } },
    folded_animation = empty,
    circuit_wire_max_distance = 9,
    circuit_connector = turret_connectors(),
    custom_tooltip_fields = {
      tip("cooldown", { "iosys-tooltip.seconds", seconds(K.cooldown / 60) }, function(q)
        return { "iosys-tooltip.seconds", seconds(K.cooldown / 60 / qmult(q)) }
      end),
      tip("flight-time", { "iosys-tooltip.seconds", seconds(S.rod_flight(0) / 60) }, function(q)
        return { "iosys-tooltip.seconds", seconds(S.rod_flight(q.level or 0) / 60) }
      end),
    },
  },
  {
    type = "animation",
    name = "iosys-bombarder-fire",
    layers = {
      {
        filename = G .. "entity/bombarder-animation.png", width = 320, height = 320, scale = 0.5,
        frame_count = 100, line_length = 10, animation_speed = 1,
      },
      {
        filename = G .. "entity/bombarder-emission.png", width = 320, height = 320, scale = 0.5,
        frame_count = 100, line_length = 10, animation_speed = 1,
        draw_as_glow = true, blend_mode = "additive",
      },
    },
  },
})

------------------------------------------------------------------------------------------------
-- Thunderstrike inductor core (graphics: Hurricane046, quantum-stabilizer, CC BY), scaled to 6x6
-- (2026-12-07: 0.8 times as large and stretched 110 % up, tools/core_stretch.py 451 496, so it fits its 6x6)
------------------------------------------------------------------------------------------------
local core_scale = 0.48
local function core_layer(files, extra)
  local l = {
    filenames = files, width = 410, height = 496, scale = core_scale,
    frame_count = 100, line_length = 8, lines_per_file = 8, animation_speed = 0.5,
    shift = { -0.05, -0.355 },
  }
  for k, v in pairs(extra or {}) do l[k] = v end
  return l
end

-- The core's circuit connector, on the machinery at its lower right (the game's connector sprite).
-- (A turret without directions takes a list with one connector.)
local core_plug = { circuit_connector_definitions.create_single(universal_connector_template, {
  variation = 0, main_offset = { 1.8, 1.8 }, shadow_offset = { 2.0, 2.0 }, show_shadow = true,
}) }

-- An electric turret (since 2.2.0; before, an accumulator), so it has the induced lightning's ammo
-- category (Factoriopedia, the bonus window) and the game's kills and damage lines, and circuit
-- wires go on the core itself. It never aims by itself (as the K.O.M.E.T. dropper: a target type no
-- entity has, range 0) and has no attack of its own (no effect lines in the tooltip): the script
-- strikes. It takes power before the game's accumulators (secondary-input) and its buffer holds one
-- tick of its most input: scripts/thunder.lua takes what it charges with out of the buffer every
-- tick, so the script sets the speed (by coils). A turret's input is not multiplied by its quality
-- (an accumulator's was), so the limit is the most of any quality's (legendary 187.5 MW).
-- Its picture always moves.
local core_input = S.THUNDER.max_input
do
  local top = 1
  for _, q in pairs(qualities()) do top = math.max(top, qmult(q)) end
  core_input = core_input * top
end
local core_shadow = { filename = G .. "entity/core-shadow.png", width = 900, height = 420, scale = core_scale, draw_as_shadow = true,
  shift = { 0.66, 0.58 }, repeat_count = 100, animation_speed = 0.5 }
data:extend({
  {
    type = "electric-turret",
    name = S.CORE,
    icon = G .. "icons/core.png",
    icon_size = 64,
    flags = { "placeable-player", "player-creation" },
    minable = { mining_time = 2, result = S.CORE },
    max_health = 3000,
    corpse = "big-remnants",
    dying_explosion = "big-explosion",
    collision_box = { { -2.9, -2.9 }, { 2.9, 2.9 } },
    selection_box = { { -3, -3 }, { 3, 3 } },
    -- the picture reaches about 0.4 tiles above the box: the window and tooltip previews show it all
    drawing_box_vertical_extension = 0.5,
    surface_conditions = space_only,
    -- (copy and paste: the game's own circuit settings and the mod's storm settings, scripts/paste.lua)
    allow_copy_paste = true,
    energy_source = {
      type = "electric",
      usage_priority = "secondary-input",
      buffer_capacity = tostring(core_input / 60) .. "J",
      input_flow_limit = tostring(core_input) .. "W",
      drain = "0W",
    },
    -- It never aims by itself: it only attacks this target type, which no entity has.
    attack_target_mask = { S.NO_TARGET },
    -- Only for the tooltip's rate of fire and energy per shot: a bolt's energy at the base charging
    -- speed (30 MW / 75 MJ = 0.4 a second; normal coils add both in the same ratio).
    attack_parameters = {
      type = "projectile",
      ammo_category = S.AMMO_CATEGORY_THUNDER,
      cooldown = 60 * C.base_energy / C.base_rate,
      range = 0,
      min_range = 0,
      ammo_type = { target_type = "entity", energy_consumption = tostring(C.base_energy) .. "J" },
    },
    rotation_speed = 0.01,
    preparing_speed = 1,
    folding_speed = 1,
    prepare_range = 0,
    alert_when_attacking = false,
    call_for_help_radius = 1,
    -- as the accumulator it was: no target for enemies, grey on the map
    is_military_target = false,
    friendly_map_color = { 0.48, 0.48, 0.48 },
    -- drawn as other buildings ("object"; a turret's base is under pipes by default)
    graphics_set = { base_visualisation = { {
      render_layer = "object",
      animation = {
        layers = {
          core_layer({ G .. "entity/core-animation-1.png", G .. "entity/core-animation-2.png" }),
          core_shadow,
          core_layer({ G .. "entity/core-emission-1.png", G .. "entity/core-emission-2.png" },
            { draw_as_glow = true, blend_mode = "additive" }),
        },
      },
    } } },
    folded_animation = empty,
    circuit_connector = core_plug,
    circuit_wire_max_distance = default_circuit_wire_max_distance or 9,
    open_sound = sounds.turret_open,
    close_sound = sounds.turret_close,
    -- the tesla turret's hum, as loud as on it: played by the game while the core has power
    working_sound = {
      sound = { filename = "__space-age__/sound/entity/tesla-turret/tesla-turret-base.ogg", volume = 0.3 },
      use_doppler_shift = false,
      fade_in_ticks = 4,
      fade_out_ticks = 20,
      max_sounds_per_prototype = 3,
    },
    custom_tooltip_fields = {
      -- the core's own charging speed; coils add to it (the core's quality does not change it)
      tip("base-charge-rate", { "iosys-tooltip.mw", mw(C.base_rate) }),
      tip("max-coils", tostring(S.max_coils(0)), function(q)
        return tostring(S.max_coils(q.level or 0))
      end),
      tip("coil-range", { "iosys-tooltip.tiles", tostring(S.coil_range(0)) }, function(q)
        return { "iosys-tooltip.tiles", tostring(S.coil_range(q.level or 0)) }
      end),
      tip("coil-min-gap", { "iosys-tooltip.tiles", tostring(C.min_gap) }),
    },
  },
})

-- Bounce lines on the core
do
  local core = data.raw["electric-turret"][S.CORE]
  if core then
    local f = core.custom_tooltip_fields
    f[#f + 1] = tip("chain-targets", { "iosys-tooltip.chain-targets-value", tostring(C.chain_targets), tostring(S.RED.chain_targets) })
    f[#f + 1] = tip("chain-fork", { "iosys-tooltip.percent", tostring(math.floor(S.fork_chance(0) * 100 + 0.5)) }, function(q)
      return { "iosys-tooltip.percent", tostring(math.floor(S.fork_chance(q.level or 0) * 100 + 0.5)) }
    end)
    -- thunderstorm induction: the most it adds by its quality
    f[#f + 1] = tip("storm-max", { "iosys-tooltip.storm-max-value", tostring(S.storm_max(0)) }, function(q)
      return { "iosys-tooltip.storm-max-value", tostring(S.storm_max(q.level or 0)) }
    end)
  end
end

------------------------------------------------------------------------------------------------
-- Auxiliary resonant induction coil (graphics: Hurricane046, research-center, CC BY), resized to 4x4
------------------------------------------------------------------------------------------------
data:extend({
  {
    type = "simple-entity-with-owner",
    name = S.COIL,
    icon = G .. "icons/coil.png",
    icon_size = 64,
    flags = { "placeable-player", "player-creation" },
    minable = { mining_time = 1, result = S.COIL },
    max_health = 1000,
    corpse = "medium-remnants",
    dying_explosion = "medium-explosion",
    collision_box = { { -1.9, -1.9 }, { 1.9, 1.9 } },
    selection_box = { { -2, -2 }, { 2, 2 } },
    surface_conditions = space_only,
    custom_tooltip_fields = {
      -- charging first (speed, then what a bolt costs), then striking (bolts, damage)
      -- (to two decimals: 3.75 MW, 3.25 MJ)
      tip("coil-rate", { "iosys-tooltip.plus-mw", mw2(C.rate_per_coil) }, function(q)
        return { "iosys-tooltip.plus-mw", mw2(C.rate_per_coil * qmult(q)) }
      end),
      tip("coil-energy", { "iosys-tooltip.plus-mj", mw2(S.coil_energy(0)) }, function(q)
        return { "iosys-tooltip.plus-mj", mw2(S.coil_energy(q.level or 0)) }
      end, "quality-tooltip.reduced-energy"),
      tip("coil-bolts", { "iosys-tooltip.plus-bolts", tostring(S.coil_bolts(0)) }, function(q)
        return { "iosys-tooltip.plus-bolts", tostring(S.coil_bolts(q.level or 0)) }
      end),
      -- ("+10 electric": the damage type after the number, as the game writes damage)
      tip("coil-damage", { "iosys-tooltip.plus-damage", tostring(C.damage_per_coil), { "damage-type-name.electric" } }),
    },
    random_animation_offset = true,
    animations = {
      layers = {
        {
          filename = G .. "entity/coil-animation.png", width = 262, height = 284, scale = 0.5,
          frame_count = 80, line_length = 10, animation_speed = 0.5, shift = { 0, -0.2 },
        },
        {
          filename = G .. "entity/coil-emission.png", width = 262, height = 284, scale = 0.5,
          frame_count = 80, line_length = 10, animation_speed = 0.5, shift = { 0, -0.2 },
          draw_as_glow = true, blend_mode = "additive",
        },
        {
          filename = G .. "entity/coil-shadow.png", width = 533, height = 311, scale = 0.5,
          frame_count = 1, repeat_count = 80, draw_as_shadow = true, shift = { 0.9, 0.3 },
        },
      },
    },
  },
})

-- Coil and core glow drawn when the core fires (script, tinted with the thunderstrike colour)
local core_glow = core_layer({ G .. "entity/core-emission-1.png", G .. "entity/core-emission-2.png" },
  { draw_as_glow = true, blend_mode = "additive" })
core_glow.type = "animation"
core_glow.name = "iosys-core-glow"
data:extend({
  core_glow,
  {
    type = "animation",
    name = "iosys-coil-glow",
    filename = G .. "entity/coil-emission.png", width = 262, height = 284, scale = 0.5,
    frame_count = 80, line_length = 10, animation_speed = 0.5, shift = { 0, -0.2 },
    draw_as_glow = true, blend_mode = "additive",
  },
})

------------------------------------------------------------------------------------------------
-- Circuit helpers
------------------------------------------------------------------------------------------------
local base_cc = data.raw["constant-combinator"]["constant-combinator"]

local hidden_cc = table.deepcopy(base_cc)
hidden_cc.name = S.BOMBARDER_SIGNAL
hidden_cc.hidden = true
hidden_cc.minable = nil
hidden_cc.flags = { "not-on-map", "not-blueprintable", "not-deconstructable", "hide-alt-info", "no-copy-paste", "not-upgradable", "placeable-off-grid", "not-in-kill-statistics" }
hidden_cc.selectable_in_game = false
hidden_cc.selection_box = nil -- (not even in the map editor; its wires are made by the script)
hidden_cc.collision_mask = no_collision
hidden_cc.collision_box = { { -0.1, -0.1 }, { 0.1, 0.1 } }
hidden_cc.sprites = nil
hidden_cc.activity_led_sprites = nil
hidden_cc.draw_circuit_wires = false
hidden_cc.next_upgrade = nil
hidden_cc.fast_replaceable_group = nil
hidden_cc.corpse = nil
hidden_cc.dying_explosion = nil

data:extend({ hidden_cc })

------------------------------------------------------------------------------------------------
-- Test buildings for the map editor: no item, recipe or research, and tinted a little.
-- Infinite bombarders (one per rod) need no rods, power or cooldown; the infinite core needs
-- no coils or power and strikes as hard as a core with all its coils.
------------------------------------------------------------------------------------------------
local function tint_all(t, tint, seen)
  if type(t) ~= "table" or seen[t] then return end
  seen[t] = true
  if (t.filename or t.filenames) and not t.draw_as_shadow then t.tint = tint end
  for k, v in pairs(t) do
    if type(v) == "table" and k ~= "flags" then tint_all(v, tint, seen) end
  end
end
local function test_entity(base, name, icon, tint, order)
  local e = table.deepcopy(base)
  e.name = name
  e.icon = nil
  e.icons = { { icon = icon, icon_size = 64, tint = tint } }
  e.minable = { mining_time = 0.5, result = name }
  e.placeable_by = nil
  e.hidden = true -- (out of Factoriopedia's lists too; placed from its hidden item in the map editor)
  e.hidden_in_factoriopedia = true
  e.subgroup = "iosys-orbital-weapons"
  e.order = order
  e.fast_replaceable_group = nil
  e.next_upgrade = nil
  return e
end
-- A hidden item for it, so it shows in the map editor's Unsorted item tab (like the infinity chest).
local function test_item(e)
  data:extend({ {
    type = "item", name = e.name, icons = e.icons, hidden = true, hidden_in_factoriopedia = true,
    subgroup = "other", order = "z[iosys-test]-" .. e.order, place_result = e.name, stack_size = 50,
    auto_recycle = false,
    localised_name = e.localised_name, localised_description = e.localised_description,
  } })
end

local base_bombarder = data.raw["ammo-turret"][S.BOMBARDER]
local INF_TINT = {
  ["iosys-carbon-steel-impact-rod"] = { 1, 0.8, 0.65, 1 },
  ["iosys-tungsten-impact-rod"] = { 0.7, 0.85, 1, 1 },
}
for name, ammo in pairs(S.INF_BOMBARDERS) do
  local tint = INF_TINT[ammo]
  local e = test_entity(base_bombarder, name, G .. "icons/bombarder.png", tint, "z[test]-a[" .. name .. "]")
  e.energy_source = nil
  e.energy_per_shot = nil
  e.inventory_size = 1
  e.automated_ammo_count = 0
  e.circuit_connector = nil
  e.circuit_wire_max_distance = 0
  e.custom_tooltip_fields = {
    tip("flight-time", { "iosys-tooltip.seconds", seconds(S.rod_flight(0) / 60) }, function(q)
      return { "iosys-tooltip.seconds", seconds(S.rod_flight(q.level or 0) / 60) }
    end),
  }
  -- (one test bombarder for every rod: the rod is chosen in its window)
  e.localised_name = { "entity-name.iosys-infinite-bombarder" }
  e.localised_description = { "entity-description.iosys-infinite-bombarder" }
  tint_all(e.graphics_set, tint, {})
  data:extend({ e })
  test_item(e)
end

local base_core = data.raw["electric-turret"][S.CORE]
do
  local tint = { 0.85, 0.75, 1, 1 }
  local e = test_entity(base_core, S.INF_CORE, G .. "icons/core.png", tint, "z[test]-b[core]")
  e.localised_name = { "entity-name." .. S.INF_CORE }
  e.localised_description = { "entity-description." .. S.INF_CORE }
  -- (clicking it opens the game's turret window: control.lua puts the test window in its place;
  -- it takes no power)
  e.energy_source = { type = "void" }
  e.custom_tooltip_fields = {
    tip("strike-damage", tostring(C.base_damage + C.damage_per_coil * S.max_coils(0)), function(q)
      return tostring(C.base_damage + C.damage_per_coil * S.max_coils(q.level or 0))
    end),
  }
  tint_all(e.graphics_set, tint, {})
  data:extend({ e })
  test_item(e)
end
