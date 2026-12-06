-- Asteroid Slinger: a picture of every asteroid a dock may hold (S.HELD_SPRITE .. name), from its own
-- first picture, for the script to draw it held and falling. Every mod's asteroids, so this runs in
-- data-final-fixes. (Only its colour: the game lights asteroids with their normal maps, which a
-- sprite cannot; good enough for the draft.)
local S = require("shared")

local function radius_of(box)
  if not box then return nil end
  local lt, rb = box[1] or box.left_top, box[2] or box.right_bottom
  if not (lt and rb) then return nil end
  local x1, y1 = lt[1] or lt.x, lt[2] or lt.y
  local x2, y2 = rb[1] or rb.x, rb[2] or rb.y
  return math.max(math.abs(x1), math.abs(y1), math.abs(x2), math.abs(y2))
end

local sprites = {}
for name, a in pairs(data.raw.asteroid or {}) do
  if S.asteroid_size(radius_of(a.collision_box)) then
    local v = a.graphics_set and a.graphics_set.variations
    local one = v and (v[1] or v)
    local tex = one and one.color_texture
    if tex and tex.filename then
      sprites[#sprites + 1] = {
        type = "sprite",
        name = S.HELD_SPRITE .. name,
        filename = tex.filename,
        size = tex.size,
        width = tex.width, height = tex.height,
        scale = tex.scale or 0.5,
        flags = { "no-crop" },
      }
      -- the test asteroid (map editor only, scripts/slinger.lua "Test buildings"): this picture,
      -- placeable over empty space, caught by a dock near it when placed
      local r = radius_of(a.collision_box)
      local icons = a.icons or (a.icon and { { icon = a.icon, icon_size = a.icon_size or 64 } }) or nil
      local test = S.TEST_ASTEROID .. name
      sprites[#sprites + 1] = {
        type = "simple-entity",
        name = test,
        icons = icons,
        flags = { "placeable-neutral", "not-on-map" },
        hidden = true,
        hidden_in_factoriopedia = true,
        collision_mask = { layers = {} },
        collision_box = { { -r, -r }, { r, r } },
        selection_box = { { -r, -r }, { r, r } },
        render_layer = "object",
        picture = { filename = tex.filename, size = tex.size, width = tex.width, height = tex.height, scale = tex.scale or 0.5 },
        localised_name = { "entity-name.iosys-test-asteroid", { "entity-name." .. name } },
        localised_description = { "entity-description.iosys-test-asteroid" },
      }
      if icons then
        sprites[#sprites + 1] = {
          type = "item", name = test, icons = icons, hidden = true, hidden_in_factoriopedia = true,
          subgroup = "other", order = "z[iosys-test]-z[test]-e[asteroid]-" .. name, place_result = test,
          stack_size = 50, auto_recycle = false,
          localised_name = { "entity-name.iosys-test-asteroid", { "entity-name." .. name } },
        }
      end
    end
  end
end
if sprites[1] then data:extend(sprites) end
