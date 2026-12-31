-- Asteroid Slinger: a picture of every asteroid a dock may hold, for the script to draw it caught,
-- held and falling (the asteroid itself is only ever a picture). Every mod's asteroids, so this runs in
-- data-final-fixes.
-- The game lights asteroids with their normal maps, which a picture cannot; so for the game's own
-- asteroid pictures the mod has its own with the light baked in, each at 4 quarter turns (prototypes/slinger_shapes.lua,
-- 2026-12-07, tools/asteroid_bake_light.py): an asteroid whose looks include any of them gets those
--   S.HELD_SPRITE .. name .. "-" .. i  (one picked for each catch; listed in mod-data S.SLINGER_LOOKS,
--                                       with the key of each, "<key>@<turns>", for its outline),
-- and S.HELD_SPRITE .. name is its first of them. Any other: S.HELD_SPRITE .. name is its own first
-- picture, colour only, caught as a circle.
local S = require("shared")
local SHAPES = require("prototypes.slinger_shapes")

local function radius_of(box)
  if not box then return nil end
  local lt, rb = box[1] or box.left_top, box[2] or box.right_bottom
  if not (lt and rb) then return nil end
  local x1, y1 = lt[1] or lt.x, lt[2] or lt.y
  local x2, y2 = rb[1] or rb.x, rb[2] or rb.y
  return math.max(math.abs(x1), math.abs(y1), math.abs(x2), math.abs(y2))
end

local function sprite(name, tex, filename)
  return {
    type = "sprite",
    name = name,
    filename = filename or tex.filename,
    size = tex.size,
    width = tex.width, height = tex.height,
    scale = tex.scale or 0.5,
    tint = tex.tint, -- (another mod's asteroid tinting the game's picture: the baked one too)
    flags = { "no-crop" },
  }
end

-- (an asteroid a dock may hold: one of its sizes)
local function looks_sizes(a) return S.asteroid_size(radius_of(a.collision_box)) end

local sprites = {}
local looks = {} -- asteroid name -> { key, ... } (its baked looks, S.HELD_SPRITE .. name .. "-" .. i)
-- The weight of an asteroid held (user, 2026-12-09; one tile for each asteroid, named after it,
-- 2026-12-10): the platform's foundation again, heavier by that asteroid -- only tiles (and the hub)
-- add to a platform's weight. The script swaps the foundation under one of the dock's grapplers for it
-- while the dock holds one (scripts/slinger.lua SL.weigh). Placed by the foundation's item (a tile no
-- item places crashes the game as a ghost; a blueprint takes it as the foundation:
-- tools/heavytile_probe.ps1), mined into it.
local floor = data.raw.tile and data.raw.tile[S.FOUNDATION]
local mass_tiles = {}
for name, a in pairs(data.raw.asteroid or {}) do
  local held_size = S.asteroid_size(radius_of(a.collision_box))
  if held_size and floor and S.asteroid_mass(name, held_size) then
    local t = table.deepcopy(floor)
    t.name = S.GRAPPLER_MASS .. name
    t.weight = (floor.weight or 0) + S.asteroid_mass(name, held_size)
    t.localised_name = { "iosys-gui.grappler-mass-tile", a.localised_name or { "entity-name." .. name } }
    t.placeable_by = { item = S.FOUNDATION, count = 1 }
    t.hidden = true
    t.hidden_in_factoriopedia = true
    mass_tiles[#mass_tiles + 1] = t
  end
  if held_size then
    local v = a.graphics_set and a.graphics_set.variations
    local list = v and (v[1] and v or { v }) or {}
    local keys = {}
    for _, one in ipairs(list) do
      local tex = one.color_texture
      local baked = tex and tex.filename and SHAPES[tex.filename]
      if baked then
        for q, file in ipairs(baked.files) do
          keys[#keys + 1] = baked.key .. "@" .. (q - 1)
          sprites[#sprites + 1] = sprite(S.HELD_SPRITE .. name .. "-" .. #keys, tex, file)
          if #keys == 1 then sprites[#sprites + 1] = sprite(S.HELD_SPRITE .. name, tex, file) end
          -- (the light of it hot, half as large: scripts/crater.lua; an icy one has none)
          if not name:find("oxide", 1, true) and not baked.key:find("oxide", 1, true) then
            local hot = sprite(S.HELD_SPRITE .. name .. "-" .. #keys .. "-heat", tex, (file:gsub("/asteroid%-held/", "/asteroid-heat/")))
            hot.size = tex.size and (type(tex.size) == "table" and { tex.size[1] / 2, tex.size[2] / 2 } or tex.size / 2)
            hot.width, hot.height = tex.width and tex.width / 2, tex.height and tex.height / 2
            hot.scale, hot.tint = hot.scale * 2, nil
            sprites[#sprites + 1] = hot
          end
        end
      end
    end
    if keys[1] then
      looks[name] = keys
    else
      local tex = list[1] and list[1].color_texture
      if tex and tex.filename then sprites[#sprites + 1] = sprite(S.HELD_SPRITE .. name, tex) end
    end
  end
end
if sprites[1] then data:extend(sprites) end
if mass_tiles[1] then data:extend(mass_tiles) end
if next(looks) then data:extend({ { type = "mod-data", name = S.SLINGER_LOOKS, data = looks } }) end

-- Broken pieces (user, 2026-12-07): an asteroid breaking makes smaller ones (the game's: 3 of the next
-- size down). Each of its effects making one a dock may hold is told to the script
-- (trigger_created_entity: on_trigger_created_entity), for a dock to take one now and then; and which
-- asteroids each one breaks into, for "none of the selected asteroids here" (mod-data S.SLINGER_PIECES).
local pieces, piece_counts = {}, {}
local function each_effect(t, f)
  if type(t) ~= "table" then return end
  if t.type then return f(t) end
  for _, one in pairs(t) do each_effect(one, f) end
end
for name, a in pairs(data.raw.asteroid or {}) do
  each_effect(a.dying_trigger_effect, function(eff)
    local child = eff.type == "create-entity" and eff.entity_name and data.raw.asteroid[eff.entity_name]
    if child and looks_sizes(child) then
      eff.trigger_created_entity = true
      pieces[name] = pieces[name] or {}
      table.insert(pieces[name], eff.entity_name)
      -- (how many: one at each of its offsets, that many times)
      local n = (type(eff.offsets) == "table" and #eff.offsets > 0 and #eff.offsets or 1) * (eff.repeat_count or 1)
      piece_counts[name] = piece_counts[name] or {}
      piece_counts[name][eff.entity_name] = (piece_counts[name][eff.entity_name] or 0) + n
    end
  end)
end
if next(pieces) then
  data:extend({ { type = "mod-data", name = S.SLINGER_PIECES, data = pieces },
    { type = "mod-data", name = S.SLINGER_PIECE_COUNTS, data = piece_counts } })
end
