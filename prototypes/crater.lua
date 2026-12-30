-- Asteroid Slinger: the crater an asteroid leaves (scripts/crater.lua; user, 2026-12-30): its pictures, the
-- light of the hot ground, and (from data-final-fixes, once every mod has its tiles) the earth under each tile.
local S = require("shared")
local CR = S.SLINGER.crater
local GFX = "__integrated-orbital-strike-system__/graphics/effects/impact-crater-"

local out = {}
for size, wh in pairs(CR.picture) do
  out[#out + 1] = { type = "sprite", name = S.CRATER_PICTURE .. size, filename = GFX .. size .. ".png",
    width = wh[1], height = wh[2], priority = "low" }
  local hw = CR.heat.picture[size]
  out[#out + 1] = { type = "sprite", name = S.CRATER_PICTURE .. size .. "-heat", filename = GFX .. size .. "-heat.png",
    width = hw[1], height = hw[2], priority = "low" }
end

-- (the floors of the dry craters till 2026-12-30: S.CRATER_FLOOR, for test saves only; hidden)
for key, name in pairs(S.CRATER_FLOOR) do
  local src = data.raw.tile and (data.raw.tile[S.CRATER_FLOOR_SOURCE[key]] or data.raw.tile["dirt-1"])
  if src then
    local t = table.deepcopy(src)
    t.name = name
    t.localised_name = src.localised_name or { "tile-name." .. src.name }
    t.autoplace, t.minable, t.placeable_by, t.fluid = nil, nil, nil, nil
    t.hidden, t.hidden_in_factoriopedia = true, true
    t.factoriopedia_alternative = nil
    t.can_be_part_of_blueprint = false
    out[#out + 1] = t
  end
end
data:extend(out)

-- (pure, for the tests) The earth under a ground of this colour (0 .. 255): greens are plants, so brown earth;
-- other hues duller; all drawn part of the way to a dark earth (tools/impact_crater_art.py soil).
local M = {}
function M.soil(r, g, b)
  local v, low = math.max(r, g, b) / 255, math.min(r, g, b) / 255
  local d = v - low
  local h, sat = 0, v > 0 and d / v or 0
  if d > 0 then
    if r >= g and r >= b then h = ((g - b) / 255 / d) % 6
    elseif g >= b then h = (b - r) / 255 / d + 2
    else h = (r - g) / 255 / d + 4 end
    h = h * 60
  end
  if h > 46 and h < 200 then h, sat, v = 28, 0.42, v * 0.95 end
  sat = sat * 0.85
  local c = v * sat
  local x, m = c * (1 - math.abs((h / 60) % 2 - 1)), v - c
  local i = math.floor(h / 60) % 6
  local rgb = ({ [0] = { c, x, 0 }, { x, c, 0 }, { 0, c, x }, { 0, x, c }, { x, 0, c }, { c, 0, x } })[i]
  local o = {}
  for k = 1, 3 do o[k] = math.floor(0.62 * (rgb[k] + m) * 255 + 0.38 * 0.8 * CR.earth[k] + 0.5) end
  return o
end

function M.build()
  local colour = require("prototypes.shock_dust").colour
  local soils = {}
  for name, c in pairs(require("prototypes.crater_soil")) do soils[name] = c end
  for name, t in pairs(data.raw.tile or {}) do
    local c = not soils[name] and colour(t.map_color)
    if c then soils[name] = M.soil(c[1] * 255, c[2] * 255, c[3] * 255) end
  end
  data:extend({ { type = "mod-data", name = S.CRATER_SOIL, data = soils } })
end

return M
