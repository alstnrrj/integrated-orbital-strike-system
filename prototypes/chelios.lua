-- C.H.E.L.I.O.S. (orbital photonic weapons), step 1: test buildings and the photon fluid.
-- (docs/sunlight-plan.md, 9. step 1.) Placed with the map editor: no recipe or research yet.
-- Pictures: Hurricane046's fusion reactor (condenser) and photometric lab (cannon), light recoloured.
local S = require("shared")
local G = "__integrated-orbital-strike-system__/graphics/"
local C = S.CHELIOS

local space_only = { { property = "pressure", min = 0, max = 0 } }
local TEST_TINT = { 1, 0.65, 0.4, 1 }
local PHOTON_ICON = { { icon = G .. "icons/superfluid-photons.png", icon_size = 64 } }
local BEAM_ICON = { { icon = G .. "icons/chelios-beam.png", icon_size = 64 } } -- the beam itself (bonus window, research, kills)
local SUN = "__base__/graphics/icons/signal/signal-sun.png"
-- cheliophyll: Space Age's copper bacteria, tinted
-- (cheliophyll: tools/cheliophyll_icons_bact.py; awake = gold rays, stabilized = faded)
local CHELIOPHYLL_ICON = { { icon = G .. "icons/cheliophyll.png", icon_size = 64 } }
local INERT_ICON = { { icon = G .. "icons/inert-cheliophyll.png", icon_size = 64 } }
-- (overgrown: tools/overgrown_cheliophyll_icon.py; vermilion, larger, long hairs)
local OVERGROWN_ICON = { { icon = G .. "icons/overgrown-cheliophyll.png", icon_size = 64 } }

local function num(n) return string.format("%g", math.floor(n * 10 + 0.5) / 10) end
local function qualities()
  local list = {}
  for name, q in pairs(data.raw.quality or {}) do
    if name ~= "quality-unknown" then list[#list + 1] = q end
  end
  return list
end
local function tip(name, value, per_quality)
  local f = { name = { "iosys-tooltip." .. name }, value = value }
  if per_quality then
    f.quality_values = {}
    for _, q in pairs(qualities()) do f.quality_values[q.name] = per_quality(q) end
  end
  return f
end

------------------------------------------------------------------------------------------------
-- Fluids: the photons, and two hidden ones that only live in boxes with no pipe
------------------------------------------------------------------------------------------------
local function hidden_fluid(name, color, icons)
  return {
    type = "fluid", name = name, icons = icons or PHOTON_ICON, hidden = true, hidden_in_factoriopedia = true,
    default_temperature = 15, base_color = color, flow_color = color, subgroup = "fluid", order = "z[iosys]",
    auto_barrel = false,
  }
end
data:extend({
  {
    type = "fluid",
    name = S.PHOTONS,
    icons = PHOTON_ICON,
    -- room temperature: light made superfluid by living organic matter (the complex lives in it)
    default_temperature = 25,
    base_color = { 1, 0.85, 0.45 },
    flow_color = { 1, 0.95, 0.75 },
    subgroup = "fluid",
    order = "z[iosys]-a[photons]",
    -- no barrels: photons stay on the platform of the condenser that made them
    auto_barrel = false,
  },
  hidden_fluid(S.LIGHT, { 1, 1, 0.7 }, { { icon = SUN, icon_size = 64 } }), -- (gathered sunlight)
  { type = "recipe-category", name = S.CONDENSE_RECIPE },
  -- the beam's, for its research bonus (data-updates.lua); the cannon uses it too, so that it shows
  -- among this category's related things in Factoriopedia
  -- (grey, as the game's own: tools/ammo_category_icons.py)
  { type = "ammo-category", name = S.AMMO_CATEGORY_PHOTONS, icon = G .. "icons/ammo-category/chelios-beam.png", subgroup = "ammo-category" },
  -- Display only: the beam in the bonus window and in Factoriopedia, with the damage of one photon. No
  -- recipe and never given out; the script deals the beam's damage. Not hidden (as the thunderstrike's).
  {
    type = "ammo", name = S.PHOTONS_DISPLAY,
    icons = BEAM_ICON, subgroup = "iosys-orbital-ammo", order = "c[photons]", stack_size = 1, auto_recycle = false,
    weight = 1000000, -- (one to a rocket: nothing else to say about a display item's weight)
    ammo_category = S.AMMO_CATEGORY_PHOTONS,
    -- what the beam goes through of a resistance at first (as the rods' tooltip says it): "7.40%"
    custom_tooltip_fields = {
      -- "7.40% + rises with time on target" (how it rises: S.beam_pierce)
      { name = { "iosys-tooltip.pierce" }, value = { "iosys-tooltip.pierce-rising", string.format("%.2f", C.beam_pierce * 100) } },
      -- "Demolisher: damage by the body under the beam" (S.CHELIOS: each segment in it takes its share)
      { name = { "iosys-tooltip.beam-demolisher" }, value = { "iosys-tooltip.beam-demolisher-value" } },
    },
    ammo_type = {
      target_type = "position",
      action = {
        type = "direct",
        action_delivery = {
          type = "instant",
          target_effects = {
            { type = "damage", damage = { amount = C.photon_damage, type = "laser" } },
          },
        },
      },
    },
  },
  {
    type = "recipe", name = S.CONDENSE_RECIPE, categories = { S.CONDENSE_RECIPE }, icons = PHOTON_ICON,
    hidden = true, hidden_in_factoriopedia = true, enabled = true, allow_productivity = false,
    energy_required = C.condense_ticks / 60,
    ingredients = {
      { type = "fluid", name = S.LIGHT, amount = C.condense_batch },
      { type = "fluid", name = "water", amount = C.condense_water },
    },
    results = { { type = "fluid", name = S.PHOTONS, amount = C.condense_batch } },
  },
  {
    type = "virtual-signal", name = S.SIGNAL_ACTIVITY, icons = CHELIOPHYLL_ICON,
    subgroup = "iosys-signals", order = "c",
  },
  -- Second sun: the signal that turns it on (when the condenser is set to go by its circuit). Its
  -- icon: the sun and a smaller second one below it (shifts in the icon's 32 px)
  {
    type = "virtual-signal", name = S.SIGNAL_SUN,
    icons = { { icon = SUN, icon_size = 64, scale = 0.36, shift = { -3, -3 } }, { icon = SUN, icon_size = 64, scale = 0.234, shift = { 7, 7 } } },
    subgroup = "iosys-signals", order = "d",
  },
  -- ... and the strength of its plant growth
  {
    type = "virtual-signal", name = S.SIGNAL_PLANT, icons = { { icon = G .. "icons/leaf-mark.png", icon_size = 64 } },
    subgroup = "iosys-signals", order = "e",
  },
})

------------------------------------------------------------------------------------------------
-- Pictures
------------------------------------------------------------------------------------------------
-- Hurricane046's art (CC BY; tools/chelios_graphics.py made the files and recoloured the light):
-- the condenser = the fusion reactor (a ring), the cannon = the photometric lab.
local CS = 0.62 -- condenser: 400x400 frames over 7x7
local function condenser_layer(file, extra)
  local l = {
    filename = file, width = 400, height = 400, scale = CS,
    frame_count = 60, line_length = 8, animation_speed = 0.5, shift = { 0, -0.3 },
  }
  for k, v in pairs(extra or {}) do l[k] = v end
  return l
end
-- (still: its first frame only -- the condenser's, whose moving body the script draws over it, as
-- the game plays a machine's picture only while it works and the condenser works one tick in many)
local function condenser_animation(tint, file, still_body)
  local body = condenser_layer(file or (G .. "entity/condenser-animation.png"), { tint = tint })
  if still_body then
    body.frame_count, body.repeat_count, body.animation_speed = 1, 60, nil
  end
  return {
    layers = {
      -- a soft shade on the ground around its base, so it does not look as if it floated
      {
        filename = G .. "entity/condenser-ground-shade.png", width = 512, height = 448, scale = 0.5,
        frame_count = 1, repeat_count = 60, draw_as_shadow = true, shift = { 0, 0.9 },
      },
      body,
      {
        filename = G .. "entity/condenser-shadow.png", width = 700, height = 600, scale = CS,
        frame_count = 1, repeat_count = 60, draw_as_shadow = true, shift = { 0.2, 0.1 },
      },
    },
  }
end
-- The light, drawn by the script all the time: the complex inside is alive even when nothing is made.
local glow = condenser_layer(G .. "entity/condenser-emission.png", { draw_as_glow = true, blend_mode = "additive" })
glow.type = "animation"
glow.name = "iosys-condenser-glow"
data:extend({ glow })
-- Its body moving, drawn by the script under the light and in step with it (the test condenser's
-- tinted as its picture).
for name, tint in pairs({ ["iosys-condenser-body"] = false, ["iosys-condenser-body-test"] = TEST_TINT }) do
  local body = condenser_layer(G .. "entity/condenser-animation.png", { tint = tint or nil })
  body.type = "animation"
  body.name = name
  data:extend({ body })
end
-- Green light over it, drawn ahead (tools/make_condenser_fx.py; the script draws them, nothing to
-- work out while they play): along its hoses into it and out along its pipes, in step with the body;
-- the leaves' twinkle along its ring (4 s, on its own). Half the body's resolution, at twice its scale.
data:extend({
  {
    type = "animation", name = "iosys-condenser-hose-flow", filename = G .. "entity/condenser-hose-flow.png",
    width = 158, height = 118, frame_count = 60, line_length = 8, scale = CS * 2, shift = { 0.3681, -1.8113 },
    draw_as_glow = true, blend_mode = "additive",
  },
  {
    type = "animation", name = "iosys-condenser-ring-sparkle", filename = G .. "entity/condenser-ring-sparkle.png",
    width = 135, height = 119, frame_count = 120, line_length = 12, scale = CS * 2, shift = { -0.0387, -1.4431 },
    draw_as_glow = true, blend_mode = "additive",
  },
  -- An overgrown complex's (its activity above 100 %; make_condenser_fx.py --over): the hose flow with
  -- every other dot orange, shown in its place, and orange twinkles on the ring, shown over the green.
  {
    type = "animation", name = "iosys-condenser-hose-flow-over", filename = G .. "entity/condenser-hose-flow-over.png",
    width = 158, height = 118, frame_count = 60, line_length = 8, scale = CS * 2, shift = { 0.3681, -1.8113 },
    draw_as_glow = true, blend_mode = "additive",
  },
  {
    type = "animation", name = "iosys-condenser-ring-sparkle-over", filename = G .. "entity/condenser-ring-sparkle-over.png",
    width = 141, height = 116, frame_count = 120, line_length = 12, scale = CS * 2, shift = { -0.0581, -1.6369 },
    draw_as_glow = true, blend_mode = "additive",
  },
})
-- The second sun's halo over its platform (the game's own light picture, drawn large by the script).
data:extend({ {
  type = "animation", name = "iosys-sun-halo",
  filename = "__core__/graphics/light-medium.png", width = 300, height = 300, frame_count = 1,
  draw_as_glow = true, blend_mode = "additive",
} })
-- A heated demolisher's glow on its segments (the same light picture; tinted orange by the script).
data:extend({ {
  type = "sprite", name = "iosys-heat-glow",
  filename = "__core__/graphics/light-medium.png", width = 300, height = 300,
  draw_as_glow = true, blend_mode = "additive",
} })
-- Its embers: the game's sparks, bigger, orange and floating up for longer (the plain ones were too
-- small and short to be seen on a demolisher).
do
  local base = data.raw["optimized-particle"] and data.raw["optimized-particle"]["spark-particle"]
  if base then
    local ember = table.deepcopy(base)
    ember.name = "iosys-heat-ember"
    ember.life_time = 90
    ember.fade_away_duration = 30
    ember.vertical_acceleration = -0.0004 -- (hardly falling: drifts up)
    local sheet = ember.pictures and ember.pictures.sheet
    if sheet then
      sheet.scale = (sheet.scale or 1) * 4
      sheet.tint = { 1, 0.55, 0.2, 1 }
    end
    data:extend({ ember })
  end
end

local KS = 0.5 -- cannon: 330x390 frames over 5x5
local function cannon_layer(files, extra)
  local l = {
    filenames = files, width = 330, height = 390, scale = KS,
    frame_count = 80, line_length = 8, lines_per_file = 8, animation_speed = 0.5, shift = { 0, -0.42 },
  }
  for k, v in pairs(extra or {}) do l[k] = v end
  return l
end
-- The building shows its body still (ghosts, blueprints); the script draws it moving over that while
-- the cannon has power (stopped where it was without), then its south cover again over the moving
-- body, then its light.
local CANNON_FILES = { G .. "entity/cannon-animation-1.png", G .. "entity/cannon-animation-2.png" }
local function cannon_picture()
  return {
    layers = {
      { filename = CANNON_FILES[1], width = 330, height = 390, scale = KS, frame_count = 1, shift = { 0, -0.42 } },
      {
        filename = G .. "entity/cannon-shadow.png", width = 800, height = 500, scale = KS,
        frame_count = 1, draw_as_shadow = true, shift = { 0.67, 0.25 },
      },
    },
  }
end
local cannon_body = cannon_layer(CANNON_FILES)
cannon_body.type = "animation"
cannon_body.name = S.CANNON_BODY
-- The cannon's light, drawn by the script only while it holds photons (dim; bright while firing).
local cannon_glow = cannon_layer({ G .. "entity/cannon-emission-1.png", G .. "entity/cannon-emission-2.png" },
  { draw_as_glow = true, blend_mode = "additive" })
cannon_glow.type = "animation"
cannon_glow.name = S.CANNON_GLOW
data:extend({ cannon_body, cannon_glow })

------------------------------------------------------------------------------------------------
-- Buildings
------------------------------------------------------------------------------------------------
-- A box with no pipe: a "linked" connection that is never linked.
local function no_pipe()
  return { { connection_type = "linked", linked_connection_id = 1, flow_direction = "input", direction = defines.direction.north, position = { 0, 0 } } }
end
local function pipe(x, y, dir)
  return { flow_direction = "input-output", direction = defines.direction[dir], position = { x, y } }
end
local function connectors(variation, offset)
  local one = { variation = variation, main_offset = offset, shadow_offset = { offset[1] + 0.3, offset[2] + 0.3 }, show_shadow = true }
  return circuit_connector_definitions.create_vector(universal_connector_template, { one, one, one, one })
end

------------------------------------------------------------------------------------------------
-- Pipe connection pictures (checked in the game with tools/repro/zz-iosys-repro-pipes and -rotate)
------------------------------------------------------------------------------------------------
local util = require("util")
local NONE = { filename = "__core__/graphics/empty.png", width = 1, height = 1, priority = "extra-high" }
local LETTER = { north = "N", east = "E", south = "S", west = "W" }

-- The assembling machine 2's joint for a connection facing d, made for the tile just outside it
-- (as pipe_picture is): at (x, y) = that tile, from the building's centre.
local function joint(d, x, y)
  local sp = util.sprite_load("__base__/graphics/entity/assembling-machine-2/assembling-machine-2-pipe-" .. LETTER[d],
    { priority = "extra-high", scale = 0.5 })
  if x then sp.shift = { (sp.shift and sp.shift[1] or 0) + x, (sp.shift and sp.shift[2] or 0) + y } end
  return sp
end
-- The game's pipe cover for a connection facing d, on the tile (x, y) just outside it.
local function cover(d, x, y)
  local c = table.deepcopy(pipecoverspictures()[d])
  for _, l in pairs(c.layers) do l.shift = { x, y } end
  return c
end
-- One still picture repeated over the condenser's frames.
local function still(sp)
  sp.repeat_count = 60
  return sp
end

-- The condenser's connection pictures (checked in the game with tools/repro/zz-iosys-repro-rotate).
-- Its picture does not turn with R (only its connections do), and every side has a connection
-- whichever way it faces, so the top and the sides are drawn as part of its picture, always the same:
-- a joint behind it on the top, a short pipe behind it and the game's cover on each side. The bottom
-- (where a fixed piece looked like a plug): a joint only while a pipe is connected there, as the fluid
-- boxes' own south picture (draw_only_when_connected), whichever box is at the bottom.
local function condenser_pictures(body)
  local layers = { still(joint("north", 0, -4)) }
  for _, x in ipairs({ -3, 3 }) do
    layers[#layers + 1] = still({ filename = "__base__/graphics/entity/pipe/pipe-straight-horizontal.png",
      priority = "extra-high", width = 128, height = 128, scale = 0.5, shift = { x, 0 } })
  end
  for _, l in ipairs(body.layers) do layers[#layers + 1] = l end
  for _, side in ipairs({ { "west", -4 }, { "east", 4 } }) do
    for _, l in ipairs(cover(side[1], side[2], 0).layers) do layers[#layers + 1] = still(l) end
  end
  return { layers = layers }
end
local BOTTOM_ONLY = { north = NONE, east = NONE, south = joint("south"), west = NONE }

local CH_HALF = C.condenser_half
-- Turns with R like the fusion reactor: only its pipe connections turn, the picture stays.
local condenser = {
  type = "assembling-machine",
  name = S.CONDENSER,
  icons = { { icon = G .. "icons/condenser.png", icon_size = 64 } },
  flags = { "placeable-player", "player-creation", "no-automated-item-removal", "no-automated-item-insertion" },
  minable = { mining_time = 1, result = S.CONDENSER },
  corpse = "big-remnants",
  dying_explosion = "big-explosion",
  collision_box = { { -CH_HALF + 0.1, -CH_HALF + 0.1 }, { CH_HALF - 0.1, CH_HALF - 0.1 } },
  selection_box = { { -CH_HALF, -CH_HALF }, { CH_HALF, CH_HALF } },
  surface_conditions = space_only,
  crafting_categories = { S.CONDENSE_RECIPE },
  fixed_recipe = S.CONDENSE_RECIPE,
  crafting_speed = 1,
  module_slots = 0,
  allowed_effects = { "consumption" },
  fluid_boxes_off_when_no_fluid_recipe = false,
  show_recipe_icon = false,
  show_recipe_icon_on_map = false,
}
condenser.max_health = 5000
condenser.energy_usage = "1kW"
condenser.energy_source = { type = "electric", usage_priority = "secondary-input", drain = tostring(C.usage) .. "W" }
-- 1: gathered light (no pipe), 2: water (the middle of the west and east sides), 3: photons = the
-- store (the middle of the north and south sides, both ways)
condenser.fluid_boxes = {
  { production_type = "input", volume = C.condense_batch * 4, filter = S.LIGHT, pipe_connections = no_pipe() },
  { production_type = "input", volume = C.water_box, filter = "water", draw_only_when_connected = true,
    pipe_picture = BOTTOM_ONLY, pipe_connections = { pipe(-3, 0, "west"), pipe(3, 0, "east") } },
  -- (as large as a legendary condenser's store; the script stops at its own quality's)
  { production_type = "output", volume = C.photon_box, filter = S.PHOTONS, draw_only_when_connected = true,
    pipe_picture = BOTTOM_ONLY, pipe_connections = { pipe(0, -3, "north"), pipe(0, 3, "south") } },
}
condenser.graphics_set = { animation = condenser_pictures(condenser_animation(nil, nil, true)) }
-- Its sounds are the script's, from hidden beams in the middle of its link (below): the nuclear
-- reactor all the time (the complex lives on) and the quiet, lowered fusion reactor over it while
-- condensing. Not the machine's own working sound: it condenses in one tick and waits, and the game
-- changing between its working and its idle sound at every craft crackled (heard with several
-- linked, each getting a part of the light), as did the nearest two of many changing with the view.
local REACTOR_SOUND = { variations = {
  { filename = "__base__/sound/nuclear-reactor-1.ogg", volume = 0.55 },
  { filename = "__base__/sound/nuclear-reactor-2.ogg", volume = 0.55 },
} }
condenser.working_sound = nil
condenser.open_sound = { filename = "__base__/sound/open-close/reactor-open.ogg", volume = 1.0 }
condenser.close_sound = { filename = "__base__/sound/open-close/reactor-close.ogg", volume = 1.0 }
condenser.circuit_wire_max_distance = 9
condenser.circuit_connector = connectors(26, { 1.0, 2.5 }) -- (on the part sticking out below)
-- ("10k", as the game writes a fluid amount)
local function kilo(n) return n >= 1000 and num(n / 1000) .. "k" or num(n) end
condenser.custom_tooltip_fields = {
  -- in the order the light goes: condensed, stored, let out to the cannons.
  -- The light it condenses at the most where the solar power is 100% (as the leaves' power as panels
  -- on the ground), "× sunlight": an orbit's solar power multiplies it (the info panel shows that)
  tip("condense-base", { "iosys-tooltip.mw-sunlight", num(S.leaf_cap(0)) },
    function(q) return { "iosys-tooltip.mw-sunlight", num(S.leaf_cap(q.level or 0)) } end),
  tip("photon-storage", { "iosys-tooltip.photons", kilo(C.storage) },
    function(q) return { "iosys-tooltip.photons", kilo(S.condenser_storage(q.level or 0)) } end),
  -- photons a second it supplies at the most: its beam's strength times the cannons merged into the
  -- beam, as a merged beam takes as many times the photons as it is wide (in photons, not damage: a
  -- photon's damage, with its research bonus, is on the beam in the bonus window and Factoriopedia)
  tip("photon-rate", { "iosys-tooltip.per-second-merged", num(C.max_rate) },
    function(q) return { "iosys-tooltip.per-second-merged", num(S.condenser_rate(q.level or 0)) } end),
  tip("max-cannons", tostring(S.max_cannons(0)), function(q) return tostring(S.max_cannons(q.level or 0)) end),
  -- (the beam's damage is on the cannon; no power line: the game shows its electricity use already)
}
-- Before the game's own lines of an assembling machine (crafting speed, health: Factoriopedia put
-- them first), so the health comes last as on the mod's other buildings. (The game's lines have
-- orders of their own, not documented: a field's default is 100.)
for i, f in ipairs(condenser.custom_tooltip_fields) do f.order = i end

-- The cannon: a fluid turret (the flamethrower turret's kind, so its window shows the photons like
-- ammunition) that never aims by itself: it only attacks a target type no entity has (as the
-- K.O.M.E.T. dropper). It has two photon boxes: 1 = the pipe box, 2 = the turret's own buffer,
-- which the game fills from the pipe box.
local KH = C.cannon_half
local empty = { filename = "__core__/graphics/empty.png", width = 1, height = 1, direction_count = 1 }
local cannon = table.deepcopy(data.raw["fluid-turret"]["flamethrower-turret"])
cannon.name = S.CANNON
cannon.icon = nil
cannon.icons = { { icon = G .. "icons/cannon.png", icon_size = 64 } }
cannon.flags = { "placeable-player", "player-creation" }
cannon.minable = { mining_time = 1, result = S.CANNON }
cannon.fast_replaceable_group = nil
cannon.max_health = 2000
cannon.corpse = "big-remnants"
cannon.dying_explosion = "big-explosion"
cannon.resistances = nil
cannon.collision_box = { { -KH + 0.1, -KH + 0.1 }, { KH - 0.1, KH - 0.1 } }
cannon.selection_box = { { -KH, -KH }, { KH, KH } }
cannon.surface_conditions = space_only
-- photons on all four sides, so pipes can run through. A turret cannot change its pictures by what
-- is connected: joints always on the west and east, nothing on the north (a pipe there goes behind
-- the body), and on the south a cover always, drawn with the body (graphics_set below).
cannon.fluid_box = {
  production_type = "none", volume = C.cannon_box, filter = S.PHOTONS,
  pipe_connections = { pipe(0, -2, "north"), pipe(2, 0, "east"), pipe(0, 2, "south"), pipe(-2, 0, "west") },
  pipe_picture = { north = NONE, east = joint("east"), south = NONE, west = joint("west") },
}
cannon.fluid_buffer_size = C.cannon_box
cannon.attack_target_mask = { S.NO_TARGET }
-- Only what the game needs: no flamethrower stream (its numbers would show in the tooltip), no
-- flamethrower ammo category (its research bonus), no aiming values or firing sound. Range 0 hides
-- the range in the tooltip, as on the K.O.M.E.T. dropper. The rate of fire is only for the tooltip:
-- a photon a shot, as many as it converts a second (C.cannon_rate).
cannon.attack_parameters = {
  type = "stream",
  cooldown = 60 / C.cannon_rate,
  range = 0,
  min_range = 0,
  ammo_category = S.AMMO_CATEGORY_PHOTONS,
  ammo_type = { target_type = "entity" },
  fluids = { { type = S.PHOTONS } },
}
-- the script keeps the cannon turned off (the beam is the script's), and no red fuel icon on it
cannon.out_of_ammo_alert_icon = { filename = "__core__/graphics/empty.png", width = 1, height = 1, priority = "extra-high-no-scale", flags = { "icon" } }
cannon.prepare_range = 0
cannon.shoot_in_prepare_state = nil
for _, k in pairs({ "folded", "preparing", "prepared", "attacking", "ending_attack", "folding" }) do
  cannon[k .. "_muzzle_animation_shift"] = nil
end
cannon.alert_when_attacking = false
cannon.call_for_help_radius = 1
-- drawn as other buildings ("object"; a turret's base is under pipes by default, so a pipe just
-- above it went over its body), with the south cover
cannon.graphics_set = { base_visualisation = {
  { animation = cannon_picture(), render_layer = "object" },
  { animation = cover("south", 0, KH + 0.5), render_layer = "object" },
} }
-- (the same cover for the script to draw over its moving body)
local cannon_cover = cover("south", 0, KH + 0.5)
cannon_cover.type = "animation"
cannon_cover.name = S.CANNON_COVER
data:extend({ cannon_cover })
cannon.folded_animation = empty
cannon.preparing_animation = nil
cannon.prepared_animation = nil
cannon.attacking_animation = nil
cannon.ending_attack_animation = nil
cannon.folding_animation = nil
cannon.preparing_sound = nil
cannon.folding_sound = nil
cannon.not_enough_fuel_indicator_picture = nil
cannon.not_enough_fuel_indicator_light = nil
cannon.enough_fuel_indicator_picture = nil
cannon.enough_fuel_indicator_light = nil
cannon.muzzle_animation = nil
cannon.muzzle_light = nil
cannon.circuit_connector = nil
cannon.circuit_wire_max_distance = 0
cannon.water_reflection = nil
local function efficiency(level) return { "iosys-tooltip.photon-efficiency-value", num(S.cannon_efficiency(level) * 100) } end
-- (the beam's damage is shown by the photons in the bonus window: the display-only ammo above; a
-- cannon's own share of it is no line here, as it goes by its condenser and the beam's width)
cannon.custom_tooltip_fields = {
  -- (its power goes through a hidden consumer, whose use the game does not show here)
  tip("gazer-usage", { "iosys-tooltip.cannon-power", num(C.cannon_standby / 1e3), num(C.cannon_firing / 1e3) }),
  -- photons a second it passes at the most: what it adds to the beam's strength, times the cannons
  -- merged (each cannon in a merged beam passes the beam's strength; the condenser's supply caps it).
  -- The same for every quality: a better one takes fewer photons for it, the efficiency below
  tip("photon-convert", { "iosys-tooltip.plus-per-second-merged", num(C.cannon_rate) }),
  tip("photon-efficiency", efficiency(0), function(q) return efficiency(q.level or 0) end),
}

-- The cannon's hidden consumer: draws the cannon's power.
local cannon_power = {
  type = "electric-energy-interface",
  name = S.CANNON_POWER,
  localised_name = { "entity-name." .. S.CANNON },
  icons = cannon.icons,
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
    buffer_capacity = tostring(C.cannon_firing * C.cannon_buffer) .. "J",
    input_flow_limit = tostring(C.cannon_input) .. "W",
    output_flow_limit = "0W",
  },
  energy_production = "0W",
  -- a little all the time (the script doubles it while the cannon fires): its stored power falls when
  -- the network gives none (the script's "no power")
  energy_usage = tostring(C.cannon_standby) .. "W",
}

-- Test condenser: always full, no water or power, never dies.
local inf = table.deepcopy(condenser)
inf.name = S.INF_CONDENSER
inf.icons = { { icon = G .. "icons/condenser.png", icon_size = 64, tint = TEST_TINT } }
inf.minable = { mining_time = 0.5, result = S.INF_CONDENSER }
-- (hidden: out of Factoriopedia's lists of what makes or uses what; placed from its hidden item in
-- the map editor)
inf.hidden = true
inf.hidden_in_factoriopedia = true
inf.energy_source = { type = "void" }
inf.graphics_set = { animation = condenser_pictures(condenser_animation(TEST_TINT, nil, true)) }
inf.custom_tooltip_fields = {
  tip("max-cannons", tostring(S.max_cannons(0)), function(q) return tostring(S.max_cannons(q.level or 0)) end),
}
inf.custom_tooltip_fields[1].order = 1 -- (as the condenser's)

-- The feeder: a hidden box as large as the condenser, laid over it (the condenser itself takes no
-- items). An inserter facing the condenser puts overgrown cheliophyll in it; the script eats what is in
-- it every second (scripts/chelios.lua) and closes it (its bar) at the highest activity. One slot,
-- filtered by the script; nothing takes from it. (Checked in the game: tools/repro/z-iosys-repro-hiddenbox.)
local feeder = {
  type = "container",
  name = S.FEEDER,
  localised_name = { "entity-name." .. S.CONDENSER },
  icons = condenser.icons,
  flags = { "not-on-map", "not-blueprintable", "not-deconstructable", "no-copy-paste", "placeable-off-grid",
    "no-automated-item-removal" },
  hidden = true,
  hidden_in_factoriopedia = true,
  selectable_in_game = false,
  allow_copy_paste = false,
  max_health = 1,
  collision_box = { { -CH_HALF + 0.1, -CH_HALF + 0.1 }, { CH_HALF - 0.1, CH_HALF - 0.1 } },
  selection_box = { { -CH_HALF, -CH_HALF }, { CH_HALF, CH_HALF } },
  collision_mask = { layers = {} },
  inventory_size = 1,
  inventory_type = "with_filters_and_bar",
}

data:extend({ condenser, cannon, cannon_power, inf, feeder })

-- The condenser's fusion hum while it condenses: a hidden beam (nothing drawn) the script puts on it.
data:extend({ {
  type = "beam", name = S.CONDENSER_HUM, hidden = true, flags = { "not-on-map" },
  width = 0.5, damage_interval = 600, graphics_set = { beam = {} },
  working_sound = {
    sound = { filename = "__space-age__/sound/entity/fusion/fusion-reactor.ogg", volume = 0.12, speed = 0.65 },
    fade_in_ticks = 8, fade_out_ticks = 20, max_sounds_per_prototype = 2, use_doppler_shift = false,
  },
}, {
  -- while its cheliophyll recovers and it still condenses (light coming in, not full): the biochamber at
  -- work, as loud as the game's (user, 2026-12-05)
  type = "beam", name = S.CONDENSER_GROW, hidden = true, flags = { "not-on-map" },
  width = 0.5, damage_interval = 600, graphics_set = { beam = {} },
  working_sound = {
    sound = { filename = "__space-age__/sound/entity/biochamber/biochamber-loop.ogg", volume = 0.4 },
    fade_in_ticks = 20, fade_out_ticks = 30, max_sounds_per_prototype = 2, use_doppler_shift = false,
  },
}, {
  type = "beam", name = S.CONDENSER_REACTOR, hidden = true, flags = { "not-on-map" },
  width = 0.5, damage_interval = 600, graphics_set = { beam = {} },
  working_sound = {
    sound = REACTOR_SOUND,
    fade_in_ticks = 20, fade_out_ticks = 30, max_sounds_per_prototype = 2, use_doppler_shift = false,
  },
} })

------------------------------------------------------------------------------------------------
-- Items (no recipe yet: the map editor's item list has them)
------------------------------------------------------------------------------------------------
local function item(entity, order, hidden)
  return {
    type = "item", name = entity.name, icons = entity.icons, place_result = entity.name,
    subgroup = hidden and "other" or "iosys-orbital-weapons", order = order, stack_size = 10,
    hidden = hidden or nil, hidden_in_factoriopedia = hidden or nil,
    auto_recycle = not hidden, -- (the test condenser is never recycled)
  }
end
data:extend({
  item(condenser, "d[chelios]-b[condenser]"),
  item(cannon, "d[chelios]-c[cannon]"),
  item(inf, "z[iosys-test]-z[condenser]", true),
})

-- Q (the game's pipette) on an artificial leaf takes its solar panel (a leaf has no item of its own).
-- Tied to that control, so it has no key of its own to set.
data:extend({
  { type = "custom-input", name = S.LEAF_PIPETTE, key_sequence = "", linked_game_control = "pipette", consuming = "none" },
})

------------------------------------------------------------------------------------------------
-- Artificial leaf effects (particles, made by the script only while someone looks at that place):
-- green = the complex (chlorophyll), which stays where it is; white-gold = sunlight.
------------------------------------------------------------------------------------------------
local DOT = "__core__/graphics/light-small.png"
local function dot(tint, scale, glow)
  return {
    filename = DOT, width = 150, height = 150, frame_count = 1, scale = scale, tint = tint,
    draw_as_glow = glow or nil, blend_mode = glow and "additive" or nil,
  }
end
local INTAKE_SEQUENCE = { 1, 2, 3, 4, 5, 6, 7, 8 }
for i = 9, 24 do INTAKE_SEQUENCE[i] = 8 end
local function intake_dot(tint, scale)
  return {
    filename = G .. "effects/intake-dot.png", width = 150, height = 150, frame_count = 8, line_length = 8,
    frame_sequence = INTAKE_SEQUENCE, scale = scale, tint = tint, draw_as_glow = true, blend_mode = "additive",
  }
end
local function particle(name, t)
  return {
    type = "optimized-particle",
    name = name,
    life_time = t.life,
    fade_away_duration = t.fade,
    render_layer = "air-object",
    render_layer_when_on_ground = "lower-object-above-shadow",
    pictures = t.pictures,
    vertical_acceleration = t.gravity,
    movement_modifier = 1,
    movement_modifier_when_on_ground = t.ground,
  }
end
data:extend({
  -- the complex spreading over a panel that becomes a leaf: green dots that hop and settle
  particle(S.LEAF_BURST, { life = 50, fade = 25, gravity = -0.003, ground = 0.3,
    pictures = { dot({ 0.35, 1, 0.4 }, 0.07, true), dot({ 0.55, 1, 0.3 }, 0.05, true), dot({ 0.2, 0.85, 0.35 }, 0.09, true) } }),
  -- the dried complex dropping off a leaf that turns back into a panel
  particle(S.LEAF_WITHER, { life = 70, fade = 30, gravity = -0.0025, ground = 0,
    pictures = { dot({ 0.42, 0.45, 0.18, 0.9 }, 0.06), dot({ 0.5, 0.38, 0.2, 0.9 }, 0.05), dot({ 0.35, 0.4, 0.2, 0.9 }, 0.07) } }),
  -- sunlight twinkling on a leaf, fading where it is
  -- (about 1 in 4 green: the complex answering the light)
  particle(S.LEAF_SPARKLE, { life = 45, fade = 40, gravity = 0, ground = 0,
    pictures = { dot({ 1, 0.92, 0.65 }, 0.14, true), dot({ 1, 0.85, 0.5 }, 0.11, true),
      dot({ 1, 0.9, 0.6 }, 0.125, true), dot({ 0.45, 1, 0.4 }, 0.12, true) } }),
  -- an overgrown complex's twinkle among them (the vermilion of its numbers), more of them the more it is overgrown
  particle(S.LEAF_SPARKLE_OVER, { life = 45, fade = 40, gravity = 0, ground = 0,
    pictures = { dot({ 1, 0.43, 0.24 }, 0.13, true), dot({ 1, 0.5, 0.2 }, 0.11, true) } }),
  -- sunlight rising from the floor around the condenser and drawn into it (while it condenses),
  -- faint at first and brighter on the way (graphics/effects/intake-dot.png, tools/make_intake_dot.py:
  -- 8 frames, the last held; the script plays them over half its life)
  particle(S.CONDENSER_INTAKE, { life = C.intake_life, fade = 12, gravity = 0, ground = 1,
    pictures = { intake_dot({ 1, 0.92, 0.65 }, 0.15), intake_dot({ 1, 0.85, 0.5 }, 0.12) } }),
})

------------------------------------------------------------------------------------------------
-- Step 5: cheliophyll, the condenser's body and the recipes (docs/todo.md, "5단계 결정")
------------------------------------------------------------------------------------------------
local SC = S.BODY_CFG
local ROCKET = 1000000 -- g, a rocket's lift
local DARK = { 0.5, 0.5, 0.5, 1 }
local E = G .. "entity/"

-- The condenser's item spoils into a body of its quality (the script sets how far along it is when
-- a condenser is mined: as far as its cheliophyll's activity has fallen).
local condenser_item = data.raw.item[S.CONDENSER]
condenser_item.spoil_ticks = SC.spoil_ticks
condenser_item.quality_affects_spoil_ticks = false -- (the same time at every quality)
condenser_item.spoil_result = S.BODY
condenser_item.weight = ROCKET
condenser_item.stack_size = 1
-- (photon cannons: 5 a stack, 5 a rocket)
data.raw.item[S.CANNON].stack_size = 5
data.raw.item[S.CANNON].weight = ROCKET / 5

-- The body and its sites: the condenser's picture without the complex in it (drained, colourless:
-- graphics/entity/condenser-body-animation.png, tools/make_condenser_body.py), no light.
local function site_pictures()
  return { animation = condenser_pictures(condenser_animation(nil, G .. "entity/condenser-body-animation.png")) }
end

-- The body: the condenser without cheliophyll, dark, and its construction site. Its fixed recipe
-- takes cheliophyll and water; when that is done the script makes it the condenser.
local body = table.deepcopy(condenser)
body.name = S.BODY
body.icons = { { icon = G .. "icons/condenser.png", icon_size = 64, tint = DARK } }
body.flags = { "placeable-player", "player-creation", "no-automated-item-removal" }
body.minable = { mining_time = 1, result = S.BODY }
body.crafting_categories = { SC.category }
body.fixed_recipe = SC.implant
-- (its fuel is the unstable cheliophyll, with its own words for the fuel slot and the rest)
body.energy_source = {
  type = "burner", fuel_categories = { SC.fuel_category }, burner_usage = SC.fuel_category,
  effectivity = 1, fuel_inventory_size = SC.fuel_slots,
}
body.energy_usage = string.format("%.0fW", SC.implant_cheliophyll * SC.fuel_value / SC.implant_seconds / SC.implant_margin)
body.allowed_effects = nil
-- (its photon box only lets photons by, between the condensers linked north and south of it: as the
-- condenser's connections, so a row of linked condensers is not cut where one died)
body.fluid_boxes = {
  { production_type = "input", volume = SC.implant_water, filter = "water", draw_only_when_connected = true,
    pipe_picture = BOTTOM_ONLY, pipe_connections = { pipe(-3, 0, "west"), pipe(3, 0, "east") } },
  { production_type = "output", volume = SC.pass_box, filter = S.PHOTONS, draw_only_when_connected = true,
    pipe_picture = BOTTOM_ONLY, pipe_connections = { pipe(0, -3, "north"), pipe(0, 3, "south") } },
}
body.graphics_set = site_pictures()
body.working_sound = {
  sound = { filename = "__space-age__/sound/entity/biochamber/biochamber-loop.ogg", volume = 0.4 },
  fade_in_ticks = 4, fade_out_ticks = 20,
}
body.circuit_connector = nil
body.circuit_wire_max_distance = 0
body.custom_tooltip_fields = nil

-- The replacing site: a condenser whose body is swapped for one of the next quality (the script sets
-- its recipe in that quality). Mined, it gives the condenser back.
local replacing = table.deepcopy(body)
replacing.name = S.BODY_REPLACE
replacing.icons = condenser.icons
replacing.flags = { "placeable-player", "player-creation", "not-blueprintable", "not-upgradable", "no-automated-item-removal" }
replacing.minable = { mining_time = 1, result = S.CONDENSER }
-- (only while a body is swapped: not a building of its own in the Factoriopedia)
replacing.hidden_in_factoriopedia = true
replacing.fixed_recipe = nil
replacing.energy_source = { type = "electric", usage_priority = "secondary-input" }
replacing.energy_usage = tostring(SC.usage) .. "W"
-- (water and photons only go by, between the condensers linked on each side: its recipe takes neither)
replacing.fluid_boxes = {
  { production_type = "input", volume = SC.pass_box, filter = "water", draw_only_when_connected = true,
    pipe_picture = BOTTOM_ONLY, pipe_connections = { pipe(-3, 0, "west"), pipe(3, 0, "east") } },
  { production_type = "output", volume = SC.pass_box, filter = S.PHOTONS, draw_only_when_connected = true,
    pipe_picture = BOTTOM_ONLY, pipe_connections = { pipe(0, -3, "north"), pipe(0, 3, "south") } },
}
replacing.allow_copy_paste = false
replacing.graphics_set = site_pictures()
replacing.working_sound = {
  sound = { filename = "__base__/sound/assembling-machine-t3-1.ogg", volume = 0.45, audible_distance_modifier = 0.5 },
  fade_in_ticks = 4, fade_out_ticks = 20,
}
replacing.placeable_by = { item = S.CONDENSER, count = 1 }

local function stack(name, n) return { type = "item", name = name, amount = n } end
local done_icons = INERT_ICON
data:extend({
  body, replacing,
  { type = "recipe-category", name = SC.category },
  {
    type = "item", name = SC.done, icons = done_icons, stack_size = 1,
    hidden = true, hidden_in_factoriopedia = true, auto_recycle = false,
  },
  -- (enabled from the start: the game does not craft a recipe that is not; only the sites use them)
  {
    type = "recipe", name = SC.implant, categories = { SC.category },
    icons = CHELIOPHYLL_ICON,
    enabled = true, hidden = true, hidden_in_factoriopedia = true, hide_from_player_crafting = true,
    auto_recycle = false, allow_productivity = false, energy_required = SC.implant_seconds,
    ingredients = { { type = "fluid", name = "water", amount = SC.implant_water } },
    results = { stack(SC.done, 1), { type = "fluid", name = S.PHOTONS, amount = 0 } },
  },
  {
    type = "recipe", name = SC.replace, categories = { SC.category },
    icons = { { icon = G .. "icons/condenser.png", icon_size = 64, tint = DARK } },
    enabled = true, hidden = true, hidden_in_factoriopedia = true, hide_from_player_crafting = true,
    auto_recycle = false, allow_productivity = false, energy_required = SC.replace_seconds,
    ingredients = { stack(S.BODY, 1) },
    results = { stack(SC.done, 1) },
  },
  -- cheliophyll
  {
    -- (in the Intermediate products tab, right after Space Age's bacteria)
    type = "item", name = S.INERT_CHELIOPHYLL, icons = INERT_ICON,
    subgroup = "agriculture-processes", order = "b[agriculture]-d[bacteria]-z[iosys]-a[inert-cheliophyll]",
    stack_size = 1000, weight = 100,
  },
  {
    type = "item", name = S.CHELIOPHYLL, icons = CHELIOPHYLL_ICON,
    subgroup = "agriculture-processes", order = "b[agriculture]-d[bacteria]-z[iosys]-b[cheliophyll]",
    stack_size = 1000, weight = 100,
    spoil_ticks = SC.cheliophyll_spoil_ticks, spoil_result = "spoilage",
    fuel_categories = { SC.fuel_category }, fuel_value = string.format("%.0fJ", SC.fuel_value),
  },
  -- Overgrown cheliophyll (research: cheliophyll overgrowth): far bulkier (100 a stack, 1000 a rocket),
  -- dries in 10 minutes. Fed to a condenser it raises its activity; the body burns it too (100 make one).
  {
    type = "item", name = S.OVERGROWN, icons = OVERGROWN_ICON,
    subgroup = "agriculture-processes", order = "b[agriculture]-d[bacteria]-z[iosys]-c[overgrown-cheliophyll]",
    stack_size = 100, weight = ROCKET / 1000,
    spoil_ticks = SC.overgrown_spoil_ticks, spoil_result = "spoilage",
    fuel_categories = { SC.fuel_category }, fuel_value = string.format("%.0fJ", SC.overgrown_fuel_value),
  },
  { type = "fuel-category", name = SC.fuel_category, fuel_value_type = { "description.iosys-implant-value" } },
  {
    type = "burner-usage", name = SC.fuel_category,
    empty_slot_sprite = { filename = "__core__/graphics/icons/mip/empty-fuel-slot.png", priority = "extra-high-no-scale",
      size = 64, mipmap_count = 2, flags = { "gui-icon" } },
    empty_slot_caption = { "gui.iosys-cheliophyll-slot" },
    empty_slot_description = { "gui.iosys-cheliophyll-slot-description" },
    icon = { filename = "__core__/graphics/icons/alerts/fuel-icon-red.png", priority = "extra-high-no-scale",
      width = 64, height = 64, flags = { "icon" } },
    no_fuel_status = { "entity-status.iosys-no-cheliophyll" },
    accepted_fuel_key = "description.iosys-implanted-cheliophyll",
    burned_in_key = "iosys-implanted-into",
  },
  item(body, "d[chelios]-a[body]"), -- (the body first: it becomes the condenser)
  -- recipes (research: orbital photonic weapons)
  {
    type = "recipe", name = S.INERT_RECIPE, categories = { "organic" }, enabled = false,
    energy_required = 10, allow_productivity = true,
    icons = INERT_ICON,
    subgroup = "agriculture-processes", order = "b[agriculture]-d[bacteria]-z[iosys]-a[inert-cheliophyll]-a",
    ingredients = { stack("bioflux", 1), stack("copper-bacteria", 2), stack("iron-bacteria", 2),
      { type = "fluid", name = "water", amount = 20 } },
    results = { { type = "item", name = S.INERT_CHELIOPHYLL, amount = 1, independent_probability = S.INERT_CHANCE } },
  },
  {
    -- (no productivity: it already grows from itself)
    type = "recipe", name = S.CULTIVATION_RECIPE, categories = { "organic" }, enabled = false,
    energy_required = 10, allow_productivity = false,
    icons = { INERT_ICON[1], { icon = INERT_ICON[1].icon, icon_size = 64, scale = 0.25, shift = { -8, -8 } } },
    subgroup = "agriculture-processes", order = "b[agriculture]-d[bacteria]-z[iosys]-a[inert-cheliophyll]-b",
    ingredients = { stack(S.INERT_CHELIOPHYLL, 1), stack("bioflux", 1), { type = "fluid", name = "water", amount = 20 } },
    results = { stack(S.INERT_CHELIOPHYLL, 100) },
  },
  {
    -- Only where the pressure is Gleba's (as the game's overgrowth soils); made fresh whatever went in.
    type = "recipe", name = S.OVERGROWN, categories = { "organic" }, enabled = false,
    energy_required = 120, allow_productivity = true,
    subgroup = "agriculture-processes", order = "b[agriculture]-d[bacteria]-z[iosys]-c[overgrown-cheliophyll]",
    surface_conditions = { { property = "pressure", min = 2000, max = 2000 } },
    ingredients = { stack(S.CHELIOPHYLL, 100), stack("nutrients", 20), stack("raw-fish", 1),
      { type = "fluid", name = "water", amount = 1000 } },
    results = { { type = "item", name = S.OVERGROWN, amount = 10, reset_freshness_on_craft = true } },
  },
  {
    type = "recipe", name = S.BODY, categories = { "advanced-crafting" }, -- not by hand
    enabled = false, energy_required = 60,
    ingredients = { stack("low-density-structure", 200), stack("processing-unit", 200), stack("steel-plate", 400),
      stack("carbon-fiber", 200), stack("biochamber", 4), stack("efficiency-module-3", 10) },
    results = { stack(S.BODY, 1) },
  },
  {
    type = "recipe", name = S.CANNON, categories = { "advanced-crafting" }, -- not by hand
    enabled = false, energy_required = 30,
    ingredients = { stack("laser-turret", 4), stack("processing-unit", 50), stack("low-density-structure", 50),
      stack("carbon-fiber", 50) },
    results = { stack(S.CANNON, 1) },
  },
})
data.raw.item[S.BODY].weight = ROCKET
data.raw.item[S.BODY].stack_size = 1
