-- Asteroid Slinger: the dry crater's floor and shade (scripts/reservoir.lua; user, 2026-12-09 .. 15).
-- The floor: a tile of ours for each planet with the look of a game tile (S.CRATER_FLOOR_SOURCE), as
-- shallow water to what stands on it -- walked and driven on, nothing built on it, no fluid to pump --
-- and landfill laid on it (the landfill item's tiles; no other item names it, so foundation is not).
-- No picture files of its own but the shade: one round picture laid on a crater (rendering).
local S = require("shared")

-- (a layer no tile has yet, from the source's up: two tiles of one layer draw their edges at random)
local used = {}
local TILES = data.raw.tile or {}
for _, t in pairs(TILES) do if t.layer then used[t.layer] = true end end
local function free_layer(from)
  for l = from, 255 do if not used[l] then used[l] = true; return l end end
  for l = from, 1, -1 do if not used[l] then used[l] = true; return l end end
  return from
end

-- (shown in Factoriopedia and with the game's special tiles, each named by its look; no pollution
-- taken up -- the source's was kept by mistake: user, 2026-12-15)
local made = {}
for at, key in ipairs(S.CRATER_FLOOR_ORDER) do
  local name = S.CRATER_FLOOR[key]
  local src = TILES[S.CRATER_FLOOR_SOURCE[key]] or TILES["volcanic-jagged-ground"] or TILES["dirt-1"]
  if src then
    local t = table.deepcopy(src)
    t.name = name
    t.localised_name = { "tile-name." .. name }
    t.localised_description = { "tile-description.iosys-crater-floor" }
    t.absorptions_per_second = nil
    t.autoplace = nil
    t.minable = nil
    t.placeable_by = nil
    t.factoriopedia_alternative = nil
    t.hidden_in_factoriopedia = nil
    t.hidden = nil
    t.subgroup = "special-tiles"
    t.order = "z[iosys]-" .. at
    t.fluid = nil
    t.can_be_part_of_blueprint = false
    t.collision_mask = { layers = { water_tile = true, resource = true, floor = true } }
    t.layer = free_layer(src.layer or 1)
    made[#made + 1] = t
  end
end
if made[1] then data:extend(made) end

data:extend({ {
  type = "sprite", name = S.CRATER_SHADE,
  filename = "__integrated-orbital-strike-system__/graphics/effects/crater-shade.png",
  size = S.SLINGER.crater.shade.size,
} })

-- landfill on it
local landfill = (data.raw.item or {})["landfill"]
local place = landfill and landfill.place_as_tile
if place and place.tile_condition then
  for _, t in ipairs(made) do place.tile_condition[#place.tile_condition + 1] = t.name end
end
