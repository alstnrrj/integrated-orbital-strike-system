-- Asteroid Slinger (2.3.0, draft): the asteroid grappler, its research, and the hidden recipe that
-- keeps it working. The asteroids' pictures are made in data-final-fixes (prototypes/slinger_sprites.lua),
-- once every mod has added its asteroids. Pictures, sounds and icons are the game's own for now
-- (the asteroid collector's); the grappler's own come with step 5 (docs/asteroid-slinger.md).
local S = require("shared")
local C = S.SLINGER

local space_only = { { property = "pressure", min = 0, max = 0 } }
local collector = data.raw["asteroid-collector"] and data.raw["asteroid-collector"]["asteroid-collector"]
local pictures = require("__space-age__.prototypes.entity.asteroid-collector-pictures")
local ICON = "__space-age__/graphics/icons/asteroid-collector.png"

-- 4 x 4 tiles (user, 2026-12-06): the collector's 3 x 3 picture made larger by K. Its back three rows
-- on the platform's floor, its front row out over space (the collector: two and one).
local K = 4 / 3
local function enlarge(animation)
  local a = table.deepcopy(animation)
  for _, way in pairs(a) do
    for _, layer in pairs(way.layers or { way }) do
      layer.scale = (layer.scale or 1) * K
      local s = layer.shift
      if s then layer.shift = { (s[1] or s.x or 0) * K, (s[2] or s.y or 0) * K } end
    end
  end
  return a
end

-- Its own look (5단계 1, S.SLINGER.look): the collector's body in grey, its plates (a still picture
-- of them over the body) in plate blue, the tungsten cover on top. (Before enlarge: at the collector's size.)
local LOOK = C.look
local G = "__integrated-orbital-strike-system__/graphics/entity/grappler/"
local function painted(animation)
  local a = table.deepcopy(animation)
  for dir, way in pairs(a) do
    local layers = way.layers
    for _, layer in pairs(layers) do
      if not layer.draw_as_shadow then layer.tint = LOOK.body end
    end
    local shadow = table.remove(layers)
    for _, part in ipairs({ { "plates", LOOK.plate }, { "cover" } }) do
      layers[#layers + 1] = { filename = G .. "grappler-" .. part[1] .. "-" .. dir .. ".png", width = 320, height = 320,
        scale = 0.5, repeat_count = 16, tint = part[2] }
    end
    layers[#layers + 1] = shadow
  end
  return a
end

-- Its body (2026-12-07, user): one picture -- it is always working (its hidden recipe never ends), so
-- the game would turn its pictures; its works move only while its dock catches or lets go, drawn over
-- it by the script from S.GRAPPLER_WORK (below: the same layers, no shadow, the works moving). Each
-- layer cut to one frame: the works' first, the shadow the one of its way (frame_sequence).
local BODY = enlarge(painted(pictures.animation))
local function still(animation)
  local a = table.deepcopy(animation)
  for _, way in pairs(a) do
    for _, layer in pairs(way.layers) do
      local n = (layer.frame_sequence and layer.frame_sequence[1] or 1) - 1
      if n > 0 then
        local per = layer.line_length or 1
        layer.x = (n % per) * layer.width
        layer.y = math.floor(n / per) * layer.height
      end
      layer.frame_count, layer.repeat_count, layer.frame_sequence, layer.animation_speed = 1, nil, nil, nil
    end
  end
  return a
end
local function working(dir)
  local layers = {}
  for _, layer in ipairs(table.deepcopy(BODY[dir].layers)) do
    if not layer.draw_as_shadow then
      layer.animation_speed = 1
      layers[#layers + 1] = layer
    end
  end
  return { type = "animation", name = S.GRAPPLER_WORK .. dir, layers = layers }
end

-- The collector's circuit connectors, moved out with its picture (their sprites kept their size).
local function v_scale(v)
  if type(v) ~= "table" then return v end
  if v.x or v.y then return { x = (v.x or 0) * K, y = (v.y or 0) * K } end
  return { (v[1] or 0) * K, (v[2] or 0) * K }
end
local function enlarge_connectors(list)
  if not list then return nil end
  local out = table.deepcopy(list)
  for _, def in pairs(out) do
    for _, kind in pairs(def.points or {}) do
      for color, v in pairs(kind) do kind[color] = v_scale(v) end
    end
    for _, sprite in pairs(def.sprites or {}) do
      if type(sprite) == "table" then
        for _, layer in pairs(sprite.layers or { sprite }) do
          if layer.shift then layer.shift = v_scale(layer.shift) end
        end
      end
    end
  end
  return out
end

-- An assembling machine turns only with a fluid box: one with no pipe to connect (as the C.H.E.L.I.O.S.
-- condenser's), so it can be built facing any way.
local no_pipe = { { connection_type = "linked", linked_connection_id = 1, flow_direction = "input",
  direction = defines.direction.north, position = { 0, 0 } } }

-- Its reach while placing one: the game draws the picture as a square of side 2 x distance about the
-- offset, and moves the offset by its direction but never turns the picture (game, 2026-12-07), so
-- it is the whole square of normal quality's reach (tools/grappler_reach_vis.py), C.gap in front of
-- it, in every direction. Higher qualities' larger reach is drawn by the script as soon as one is
-- built, over empty space only (scripts/slinger.lua "Reach drawn"); the tooltip gives it (◆).
local reach_spec = {
  sprite = { filename = G .. "reach-visualization.png", width = 64, height = 64, priority = "extra-high-no-scale" },
  distance = C.reach / 2,
  offset = { 0, -(C.wall + C.gap + C.reach / 2) },
  draw_in_cursor = true,
  draw_on_selection = false,
}

local grappler = {
  type = "assembling-machine",
  name = S.GRAPPLER,
  icon = ICON,
  icon_size = 64,
  flags = { "placeable-neutral", "placeable-player", "player-creation" },
  minable = { mining_time = 0.5, result = S.GRAPPLER },
  max_health = 1000,
  corpse = S.GRAPPLER .. "-remnants",
  dying_explosion = "asteroid-collector-explosion",
  collision_box = { { -1.7, -1.7 }, { 1.7, 1.7 } },
  collision_mask = { layers = { is_object = true, is_lower_object = true, transport_belt = true } },
  selection_box = { { -2, -2 }, { 2, 2 } },
  -- (as the collector's: on the platform's edge, the space in front of it empty -- its back three
  -- rows on the floor, and about five tiles of space in front of the floor's edge)
  tile_buildability_rules = {
    { area = { { -1.9, -0.9 }, { 1.9, 1.9 } }, required_tiles = { layers = { ground_tile = true } },
      colliding_tiles = { layers = { empty_space = true } }, remove_on_collision = true },
    { area = { { -1.9, -6.1 }, { 1.9, -1.1 } }, required_tiles = { layers = { empty_space = true } }, remove_on_collision = true },
  },
  surface_conditions = space_only,
  crafting_categories = { S.GRAPPLER_CATEGORY },
  crafting_speed = 1,
  fixed_recipe = S.GRAPPLER_RECIPE,
  show_recipe_icon = false,
  show_recipe_icon_on_map = false,
  energy_source = { type = "electric", usage_priority = "secondary-input" },
  energy_usage = tostring(C.power) .. "W",
  fluid_boxes = { { production_type = "input", volume = 1, pipe_connections = no_pipe } },
  fluid_boxes_off_when_no_fluid_recipe = false,
  graphics_set = { animation = still(BODY) },
  radius_visualisation_specification = reach_spec,
  -- (wires: the game's enable condition stops it catching, scripts/slinger.lua; step 4)
  circuit_wire_max_distance = collector and collector.circuit_wire_max_distance or 9,
  circuit_connector = enlarge_connectors(collector and collector.circuit_connector),
  impact_category = "metal",
  open_sound = collector and collector.open_sound or nil,
  close_sound = collector and collector.close_sound or nil,
}

-- Its remnants: the collector's in body grey.
local remnants = table.deepcopy(data.raw.corpse["asteroid-collector-remnants"])
if remnants then
  remnants.name = S.GRAPPLER .. "-remnants"
  for _, layer in pairs(remnants.animation.layers or { remnants.animation }) do layer.tint = LOOK.body end
  data:extend({ remnants })
else
  grappler.corpse = nil
end

-- What scripts/slinger.lua draws for it: its status lamp (tinted there by its state), and the collector's
-- two lower parts an assembling machine does not draw: the bottom hanging under the platform's edge and
-- the arm's socket (north has neither: its body covers them). Larger by K, as the body.
local COL = "__space-age__/graphics/entity/asteroid-collector/asteroid-collector-"
local DIRS = { "north", "east", "south", "west" }
local function px(x, y) return { x / 32 * K, y / 32 * K } end
local looks = {}
for i, dir in ipairs(DIRS) do
  looks[#looks + 1] = {
    type = "sprite", name = S.GRAPPLER_LAMP .. dir, filename = COL .. "status-lamp.png",
    width = 320, height = 310, x = (i - 1) * 320, shift = px(0, 12.5), scale = 0.5 * K,
    blend_mode = "additive", draw_as_glow = true,
  }
  -- (its coil's light in blue, laid over the cover's orange-red one while it is of a dock: the cover's
  -- size and place; tools/grappler_export.py)
  looks[#looks + 1] = {
    type = "sprite", name = S.GRAPPLER_COIL .. dir, filename = G .. "grappler-coil-" .. dir .. ".png",
    width = 320, height = 320, scale = 0.5 * K,
  }
  if dir ~= "north" then
    for part, frame in pairs({ bottom = { 106, 64 }, middle = { 140, 44 } }) do
      looks[#looks + 1] = {
        type = "sprite", name = S.GRAPPLER_LOWER .. part .. "-" .. dir,
        layers = {
          { filename = COL .. part .. ".png", width = 322, height = frame[1], x = (i - 1) * 322,
            shift = px(0, frame[2]), scale = 0.5 * K, tint = LOOK.body },
          { filename = G .. "grappler-" .. part .. "-plates-" .. dir .. ".png", width = 322, height = frame[1],
            shift = px(0, frame[2]), scale = 0.5 * K, tint = LOOK.plate },
        },
      }
    end
  end
end
-- Its arm (scripts/slinger.lua): the collector's hand and its top (32 ways, 5 frames each: frame
-- way x 5 + frame) and its link (64 ways), as animations the script stands still on one frame of.
for _, a in ipairs({ { "hand", "head", 108, 84, -12, 160, 5 }, { "hand-top", "head-top", 76, 82, -12.5, 160, 5 },
  { "link", "link", 36, 40, -3, 64, 16 } }) do
  looks[#looks + 1] = {
    type = "animation", name = S.GRAPPLER_ARM .. a[1], filename = COL .. a[2] .. ".png",
    width = a[3], height = a[4], shift = px(0, a[5]), scale = 0.5 * K, frame_count = a[6], line_length = a[7],
  }
  -- The same pictures drawn arm.sort tiles from their targets (2026-12-07): pictures on one layer are
  -- ordered by their targets, lower on the screen over higher (tools/repro/zz-iosys-shot-layers), so
  -- one seen in its place with its target far above is under the asteroids, far below over them. The
  -- shift turns with the picture, so the hand's have one each way (the script picks by how it is turned);
  -- the link's is not turned: up only.
  local D = S.SLINGER.arm.sort
  for key, by in pairs(a[1] == "link" and { u = { 0, -D } } or { d = { 0, D }, u = { 0, -D }, l = { -D, 0 }, r = { D, 0 } }) do
    local base = px(0, a[5])
    looks[#looks + 1] = {
      type = "animation", name = S.GRAPPLER_ARM .. a[1] .. "-" .. key, filename = COL .. a[2] .. ".png",
      width = a[3], height = a[4], shift = { base[1] + by[1], base[2] + by[2] }, scale = 0.5 * K, frame_count = a[6],
      line_length = a[7],
    }
  end
end
data:extend(looks)

-- Its works moving, drawn over it while its dock catches or lets go (scripts/slinger.lua).
data:extend({ working("north"), working("east"), working("south"), working("west") })

-- Catching (2026-12-07, user): the collector's arm shooting out, its chunk going in (louder) as the
-- hands close, its arm coming back as it reels the asteroid in; played by scripts/slinger.lua.
local SND = "__space-age__/sound/entity/asteroid-collector/"
local function sound(name, file, volume)
  local variations = {}
  for i = 1, 5 do variations[i] = { filename = SND .. file .. "-" .. i .. ".ogg", volume = volume } end
  return { type = "sound", name = S.GRAPPLER_SOUND .. name, variations = variations,
    aggregation = { max_count = 3, remove = true, count_already_playing = true } }
end
data:extend({ sound("extend", "arm-extend", 0.7), sound("grab", "asteroid-deposit", 1),
  sound("retract", "arm-retract", 0.63) })
-- The harpoons (user, 2026-12-07; for now): the shot (a heavy machine gun's, Pixabay), the hit (the game's
-- bullet on stone), the reel (a piece of a grappling gun's, Pixabay, an octave lower; played again and
-- again by scripts/slinger.lua while it is reeled in). credits.txt.
local hits = {}
for i = 1, 7 do hits[i] = { filename = "__base__/sound/bullets/bullet-impact-stone-" .. i .. ".ogg", volume = 1 } end
local AGG = { max_count = 3, remove = true, count_already_playing = true }
data:extend({
  { type = "sound", name = S.GRAPPLER_SOUND .. "fire", filename = "__integrated-orbital-strike-system__/sound/harpoon-fire.ogg",
    volume = 0.6, aggregation = AGG },
  { type = "sound", name = S.GRAPPLER_SOUND .. "hit", variations = hits, aggregation = AGG },
  { type = "sound", name = S.GRAPPLER_SOUND .. "reel", filename = "__integrated-orbital-strike-system__/sound/harpoon-reel.ogg",
    volume = 0.15, aggregation = AGG },
  -- (a big and a huge one's: the same piece longer and a little lower; user, 2026-12-09)
  { type = "sound", name = S.GRAPPLER_SOUND .. "reel-big", filename = "__integrated-orbital-strike-system__/sound/harpoon-reel-big.ogg",
    volume = 0.15, aggregation = AGG },
  { type = "sound", name = S.GRAPPLER_SOUND .. "reel-huge", filename = "__integrated-orbital-strike-system__/sound/harpoon-reel-huge.ogg",
    volume = 0.15, aggregation = AGG },
})

-- The four corners round one coming in (2026-12-07, user; tools/grappler_tow_mark.py): white, glowing,
-- 2 tiles a side at scale 1, tinted and sized by scripts/slinger.lua.
data:extend({ {
  type = "sprite", name = S.GRAPPLER_MARK, filename = G .. "tow-mark.png", width = 128, height = 128,
  scale = 0.5, blend_mode = "additive", draw_as_glow = true,
} })

-- A harpoon's line and tip (2026-12-07, user): the game's lines cannot be drawn under the floor (no
-- layer to choose), so the line is the core's white square (10 px: a tile at this scale) stretched and
-- tinted by scripts/slinger.lua; the tip a picture pointing north (tools/grappler_harpoon_tip.py, 64 px a tile).
data:extend({
  { type = "sprite", name = S.GRAPPLER_ROPE, filename = "__core__/graphics/white-square.png", width = 10, height = 10,
    scale = 3.2 },
  { type = "sprite", name = S.GRAPPLER_TIP, filename = G .. "harpoon-tip.png", width = 48, height = 48, scale = 0.5 },
})
-- The tip drawn arm.sort tiles from its target, one each way (as the arm's hand above: the script picks
-- the one that keeps its target above it as it is turned, so it is under the asteroid it is in; user,
-- 2026-12-07: its front hidden in the rock, as if stuck in it).
do
  local D = S.SLINGER.arm.sort
  for key, by in pairs({ d = { 0, D }, u = { 0, -D }, l = { -D, 0 }, r = { D, 0 } }) do
    data:extend({ { type = "sprite", name = S.GRAPPLER_TIP .. "-" .. key, filename = G .. "harpoon-tip.png", width = 48, height = 48,
      scale = 0.5, shift = by } })
  end
end

data:extend({
  { type = "recipe-category", name = S.GRAPPLER_CATEGORY },
  -- keeps the grappler working: nothing in, nothing out
  {
    type = "recipe",
    name = S.GRAPPLER_RECIPE,
    icon = "__space-age__/graphics/icons/medium-metallic-asteroid.png",
    icon_size = 64,
    categories = { S.GRAPPLER_CATEGORY },
    enabled = true,
    hidden = true,
    hidden_in_factoriopedia = true,
    -- (never ends: its bar stays at 0% and nothing is counted finished; user, 2026-12-07)
    energy_required = 1e9,
  },
  grappler,
  {
    type = "item",
    name = S.GRAPPLER,
    icon = ICON,
    icon_size = 64,
    subgroup = "iosys-orbital-weapons",
    order = "e[grappler]",
    place_result = S.GRAPPLER,
    stack_size = 4,
    weight = math.floor(1000000 / 2), -- two to a rocket
  },
  {
    type = "recipe",
    name = S.GRAPPLER,
    categories = { "advanced-crafting" }, -- not by hand
    enabled = false,
    energy_required = 30,
    ingredients = {
      { type = "item", name = "asteroid-collector", amount = 2 },
      { type = "item", name = "tungsten-plate", amount = 100 },
      { type = "item", name = "superconductor", amount = 30 },
      { type = "item", name = "carbon-fiber", amount = 50 },
      { type = "item", name = "electric-engine-unit", amount = 40 },
      { type = "item", name = "processing-unit", amount = 50 },
    },
    results = { { type = "item", name = S.GRAPPLER, amount = 1 } },
  },
})

-- (The weight of an asteroid held: a heavier foundation tile for each asteroid, prototypes/slinger_sprites.lua.)

-- The test grappler (map editor only, scripts/slinger.lua "Test buildings"): the grappler, pale
-- violet as the other test buildings, taking no power. A dock by itself, holding the asteroid chosen
-- in its window. Its hidden item puts it in the map editor's Unsorted tab.
do
  local TINT = { 0.85, 0.75, 1, 1 }
  local e = table.deepcopy(grappler)
  e.name = S.INF_GRAPPLER
  e.icon, e.icon_size = nil, nil
  e.icons = { { icon = ICON, icon_size = 64, tint = TINT } }
  e.minable = { mining_time = 0.5, result = S.INF_GRAPPLER }
  e.hidden = true
  e.hidden_in_factoriopedia = true
  e.subgroup = "iosys-orbital-weapons"
  e.order = "z[test]-d[grappler]"
  e.energy_source = { type = "void" }
  for _, way in pairs(e.graphics_set.animation) do
    for _, layer in pairs(way.layers or { way }) do
      if not layer.draw_as_shadow then layer.tint = TINT end
    end
  end
  data:extend({ e, {
    type = "item", name = S.INF_GRAPPLER, icons = e.icons, hidden = true, hidden_in_factoriopedia = true,
    subgroup = "other", order = "z[iosys-test]-z[test]-d[grappler]", place_result = S.INF_GRAPPLER, stack_size = 50,
    auto_recycle = false, localised_name = { "entity-name." .. S.INF_GRAPPLER },
  } })
end

local CATALYST_ICON = { { icon = "__integrated-orbital-strike-system__/graphics/icons/promethium-catalyst.png", icon_size = 64 } }
data:extend({
  -- The promethium catalyst (user, 2026-12-10): charged into the grapplers, it draws out the asteroid's
  -- own power when it is let go (the crater: docs/todo.md). Ten to a stack, as a grappler's hidden box holds.
  {
    type = "item", name = S.CATALYST, icons = CATALYST_ICON,
    -- (with the intermediate products, at the end of Aquilo's row; ten to a rocket: user, 2026-12-15)
    subgroup = "aquilo-processes", order = "z[iosys]-a[catalyst]",
    stack_size = 10,
    weight = 100 * 1000,
  },
  -- The box it is charged into: hidden, as large as the grappler, laid over it (as the condenser's
  -- feeder, prototypes/chelios.lua). One slot, filtered by the script; nothing takes from it.
  {
    type = "container", name = S.CATALYST_BOX,
    localised_name = { "entity-name." .. S.GRAPPLER }, icon = ICON, icon_size = 64,
    flags = { "not-on-map", "not-blueprintable", "not-deconstructable", "no-copy-paste", "placeable-off-grid",
      "no-automated-item-removal" },
    hidden = true, hidden_in_factoriopedia = true, selectable_in_game = false, allow_copy_paste = false,
    max_health = 1,
    collision_box = { { -1.6, -1.6 }, { 1.6, 1.6 } },
    selection_box = { { -2, -2 }, { 2, 2 } },
    collision_mask = { layers = {} },
    inventory_size = 1,
    inventory_type = "with_filters_and_bar",
  },
  {
    type = "recipe", name = S.CATALYST, categories = { "cryogenics" }, enabled = false,
    subgroup = "aquilo-processes", order = "z[iosys]-a[catalyst]",
    energy_required = 10,
    ingredients = {
      { type = "item", name = "promethium-asteroid-chunk", amount = 5 },
      { type = "item", name = "nuclear-fuel", amount = 1 },
      { type = "item", name = "lithium-plate", amount = 2 },
      { type = "fluid", name = "fluoroketone-cold", amount = 50 },
    },
    results = { { type = "item", name = S.CATALYST, amount = 1 } },
    allow_productivity = false,
  },
})
data:extend({
  -- its own weapon system (user, 2026-12-06): after the orbital weapons and the space platform (the
  -- asteroid collector's research); the inner three planets' science packs, whose research is a prerequisite too (user, 2026-12-10)
  {
    type = "technology",
    name = S.TECH_SLINGER,
    icon = "__space-age__/graphics/icons/big-metallic-asteroid.png",
    icon_size = 64,
    effects = { { type = "unlock-recipe", recipe = S.GRAPPLER } },
    prerequisites = { S.TECH_BASE, "space-platform", "metallurgic-science-pack", "electromagnetic-science-pack", "agricultural-science-pack" },
    unit = {
      count = 3000,
      ingredients = {
        { "automation-science-pack", 1 }, { "logistic-science-pack", 1 }, { "military-science-pack", 1 },
        { "chemical-science-pack", 1 }, { "utility-science-pack", 1 }, { "space-science-pack", 1 },
        { "metallurgic-science-pack", 1 }, { "electromagnetic-science-pack", 1 }, { "agricultural-science-pack", 1 },
      },
      time = 60,
    },
  },
  -- The promethium catalyst (user, 2026-12-15; the huge ones' own research till then): after promethium
  -- (2026-12-06: it makes water tiles, so it comes last). Every science pack.
  -- Its icon: tools/catalyst_tech_icon.py A; the item's: tools/catalyst_icon.py (credits.txt).
  {
    type = "technology",
    name = S.TECH_CATALYST,
    icon = "__integrated-orbital-strike-system__/graphics/technology/promethium-catalyst.png",
    icon_size = 256,
    effects = {
      { type = "unlock-recipe", recipe = S.CATALYST },
      -- (the designator with the catalyst on its corner; a huge asteroid: user, 2026-12-15)
      { type = "nothing", effect_description = { "modifier-description.iosys-catalyst-button" }, icons = {
        { icon = "__integrated-orbital-strike-system__/graphics/icons/designator.png", icon_size = 64 },
        { icon = CATALYST_ICON[1].icon, icon_size = 64, scale = 0.25, shift = { 8, 8 } } } },
      { type = "nothing", effect_description = { "modifier-description.iosys-catalyst-crater" },
        icon = "__space-age__/graphics/icons/huge-metallic-asteroid.png", icon_size = 64 },
    },
    prerequisites = { S.TECH_SLINGER, "promethium-science-pack" },
    unit = {
      count = 3000,
      ingredients = {
        { "automation-science-pack", 1 }, { "logistic-science-pack", 1 }, { "military-science-pack", 1 },
        { "chemical-science-pack", 1 }, { "production-science-pack", 1 }, { "utility-science-pack", 1 },
        { "space-science-pack", 1 }, { "metallurgic-science-pack", 1 }, { "electromagnetic-science-pack", 1 },
        { "agricultural-science-pack", 1 }, { "cryogenic-science-pack", 1 }, { "promethium-science-pack", 1 },
      },
      time = 60,
    },
  },
})
