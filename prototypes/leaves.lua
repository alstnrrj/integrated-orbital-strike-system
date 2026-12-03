-- C.H.E.L.I.O.S. artificial leaves (data-final-fixes, so other mods' panels are there too): a twin
-- of every solar panel, with the same picture, of a kind that has nothing to do with electricity
-- (simple-entity-with-owner: not on the power network, no power line in its tooltip; the light
-- goes to the photon condenser by the script). It is mined as the panel's own item and placed by it
-- (blueprints and ghosts; the script writes the panel instead); a panel built over it replaces it
-- (the same fast-replace group). The upgrade planner turns leaves into leaves of a better quality
-- (not into panels: another kind).
-- The script swaps panels joined to a condenser for their twins and back (scripts/chelios.lua).
-- Looks: a faint green light added on the picture (the vanilla panel: on its glass only, a picture
-- made from it; other panels: their own picture again, tinted, added), green on the map, and a
-- small leaf over it in alt mode (drawn by the script).
local S = require("shared")
if not data.raw["assembling-machine"][S.CONDENSER] then return end -- C.H.E.L.I.O.S. turned off

local G = "__integrated-orbital-strike-system__/graphics/"
local VANILLA = "__base__/graphics/entity/solar-panel/solar-panel.png"
local GLOW = 0.5 -- as tools/chelios_graphics.py LEAF_GLOW
-- Other mods' panels whose whole picture turns too green under the full glow: half of it (a purple
-- one going grey, a green one going too bright, a sci-fi one's grey frame)
local GLOW_OF = { ["kr-advanced-solar-panel"] = 0.25, ["solar-matrix"] = 0.25, ["bio-solar-panel"] = 0.25 }
local function glow_tint(g) return { 0.15 * g, g, 0.3 * g, 1 } end
local MAP = { 0.35, 0.75, 0.3 }

-- the item that places a panel
local function item_of(panel)
  if panel.placeable_by then return table.deepcopy(panel.placeable_by) end
  for _, it in pairs(data.raw.item) do
    if it.place_result == panel.name then return { item = it.name, count = 1 } end
  end
end

-- Layers that are not the panel itself (shadows, lights, a mask painted in the owner's colour) get no glow.
local function plain(layer)
  for _, f in ipairs(layer.flags or {}) do
    if f == "mask" then return false end
  end
  return not (layer.draw_as_shadow or layer.draw_as_light or layer.draw_as_glow or layer.blend_mode)
end

local function glow_of(layer, tint)
  if layer.filename == VANILLA then
    return {
      filename = G .. "entity/leaf-glow.png", priority = layer.priority, width = layer.width, height = layer.height,
      shift = layer.shift, scale = layer.scale, blend_mode = "additive",
    }
  end
  local g = table.deepcopy(layer)
  g.tint = tint
  g.blend_mode = "additive"
  return g
end

-- One sprite (with layers or a single picture) with its glow on top; nil when it is of another kind.
-- A layer painted in the owner's colour stays as it is on the panel (white): a leaf is another kind of
-- building, which the game would paint in the player's colour (Solar Matrix's frame turned yellow).
local function glowing(sprite, tint)
  if type(sprite) ~= "table" then return end
  local layers
  if sprite.layers then layers = sprite.layers
  elseif sprite.filename or sprite.filenames then layers = { sprite }
  else return end
  local out = {}
  for _, l in ipairs(layers) do
    if type(l) == "table" then l.apply_runtime_tint = nil end
    out[#out + 1] = l
  end
  for _, l in ipairs(layers) do
    if type(l) == "table" and plain(l) and (l.filename or l.filenames) and not l.layers then out[#out + 1] = glow_of(l, tint) end
  end
  return { layers = out }
end

-- picture is SpriteVariations: one sprite, a list of them, or a sheet (left as it is).
local function glow_picture(picture, tint)
  if type(picture) ~= "table" or picture.sheet or picture.sheets then return picture end
  if picture.layers or picture.filename or picture.filenames then return glowing(picture, tint) or picture end
  local out = {}
  for i, sp in ipairs(picture) do out[i] = glowing(sp, tint) or sp end
  return out[1] and out or picture
end

-- The panel's overlay (the vanilla one: the shadows on its glass) drawn as part of the picture.
local function overlay_layers(overlay)
  if type(overlay) ~= "table" then return {} end
  if overlay.layers then return table.deepcopy(overlay.layers) end
  if overlay.filename or overlay.filenames then return { table.deepcopy(overlay) } end
  return {}
end

local function add_layers(sprite, extra)
  if not (type(sprite) == "table" and sprite.layers) then return end
  for _, l in ipairs(extra) do sprite.layers[#sprite.layers + 1] = table.deepcopy(l) end
end

local function with_overlay(picture, overlay)
  local extra = overlay_layers(overlay)
  if not extra[1] or type(picture) ~= "table" then return picture end
  if picture.layers then add_layers(picture, extra)
  elseif not (picture.sheet or picture.sheets or picture.filename or picture.filenames) then
    for _, sp in ipairs(picture) do add_layers(sp, extra) end
  end
  return picture
end

-- What the leaf takes from its panel as it is.
local KEEP = {
  "icon", "icons", "icon_size", "flags", "minable", "max_health", "corpse", "dying_explosion", "dying_trigger_effect",
  "collision_box", "selection_box", "collision_mask", "resistances", "damaged_trigger_effect", "surface_conditions",
  "heating_energy", "impact_category", "tile_buildability_rules", "mined_sound", "open_sound", "close_sound",
  "build_sound", "working_sound", "water_reflection", "alert_icon_shift", "drawing_box_vertical_extension",
  -- (a panel drawn by this instead of a picture)
  "stateless_visualisation",
}

-- Whether a "solar panel" is one for sunlight: not one whose output goes by another surface property
-- (a wind turbine made as a solar panel: Krastorio 2 Spaced Out's goes by the wind speed), and one
-- that can be seen (a picture, or stateless visualisations).
local function sunlit(panel)
  local by = panel.solar_coefficient_property
  if by and by ~= "solar-power" then return false end
  return panel.picture ~= nil or panel.stateless_visualisation ~= nil
end

local made = {}
for name, panel in pairs(data.raw["solar-panel"] or {}) do
  if not S.is_leaf(name) and not panel.hidden and panel.minable and sunlit(panel) then
    local by = item_of(panel)
    if by then
      local leaf = { type = "simple-entity-with-owner", name = S.LEAF_PREFIX .. name }
      for _, k in pairs(KEEP) do leaf[k] = table.deepcopy(panel[k]) end
      leaf.working_sound = nil
      leaf.render_layer = "object"
      -- Placed by the panel's item: blueprints and a dead leaf's ghost (the script writes the panel
      -- instead), and Q on it takes the panel (scripts/chelios.lua). A panel built over it replaces it.
      leaf.placeable_by = by
      -- (a panel that had no group gets one of its own, shared only with its leaf: the vanilla panels'
      -- group would make it replaceable by every other panel of its size)
      panel.fast_replaceable_group = panel.fast_replaceable_group or (S.LEAF_PREFIX .. "group-" .. name)
      leaf.fast_replaceable_group = panel.fast_replaceable_group
      -- In lists (the upgrade planner's "from"): next to its panel, not under "unsorted".
      local it = data.raw.item[by.item]
      if it and it.subgroup then
        leaf.subgroup = it.subgroup
        -- (the game makes a placed entity's order "z-" .. its item's order: the same shape, just after)
        leaf.order = (panel.order or ("z-" .. (it.order or ""))) .. "-z[iosys-leaf]"
      end
      -- The panel's picture is SpriteVariations; the leaf's `picture` takes one sprite only (Sprite4Way),
      -- so a list of variations or a sheet goes in `pictures` (SpriteVariations, as the panel's).
      local pic = with_overlay(glow_picture(table.deepcopy(panel.picture), glow_tint(GLOW_OF[name] or GLOW)), panel.overlay)
      if type(pic) == "table" and (pic.sheet or pic.sheets or not (pic.layers or pic.filename or pic.filenames)) then
        leaf.pictures = pic
      else
        leaf.picture = pic
      end
      leaf.map_color = MAP
      leaf.friendly_map_color = MAP
      leaf.localised_name = name == "solar-panel" and { "entity-name.iosys-artificial-leaf" }
        or { "entity-name.iosys-artificial-leaf-of", panel.localised_name or { "entity-name." .. name } }
      leaf.localised_description = { "entity-description.iosys-artificial-leaf" }
      leaf.hidden_in_factoriopedia = true
      leaf.factoriopedia_alternative = name
      -- A bonus panel (S.CHELIOS.leaf_bonus): a line in the tooltips of it, its item and its leaf.
      local bonus = S.CHELIOS.leaf_bonus[name]
      if bonus then
        for _, p in pairs({ panel, it, leaf }) do
          p.custom_tooltip_fields = p.custom_tooltip_fields or {}
          table.insert(p.custom_tooltip_fields, { name = { "iosys-gui.leaf-output-bonus" }, value = "×" .. bonus })
        end
      end
      made[#made + 1] = leaf
    end
  end
end
made[#made + 1] = {
  type = "sprite", name = S.LEAF_MARK, filename = G .. "icons/leaf-mark.png", size = 64, scale = 0.5, flags = { "icon" },
}
data:extend(made)
