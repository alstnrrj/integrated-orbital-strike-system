-- Asteroid Slinger: a picture of every asteroid a dock may hold (S.HELD_SPRITE .. name), from its own
-- first picture, for the script to draw it held and falling. Every mod's asteroids, so this runs in
-- data-final-fixes. (Only its colour: the game lights asteroids with their normal maps, which a
-- sprite cannot; good enough for the draft.)
-- And the suitable asteroids: the mod's own copy of each (S.SUITABLE .. name).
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
local suitables = {} -- (added after the loop: it goes over the asteroids)
-- (the suitable asteroids take no damage of any kind)
local resist_all = {}
for dt in pairs(data.raw["damage-type"] or {}) do resist_all[#resist_all + 1] = { type = dt, percent = 100 } end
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
      -- the suitable asteroid (2026-12-06): the mod's own copy of this one, of a path, spin and size
      -- fit to catch. Untouched by turrets (scripts give it the neutral force) and by damage. Placed in
      -- the map editor or made by /iosys-catch, it drifts down into a dock (scripts/slinger.lua
      -- "Test buildings"), taken away before it meets the floor.
      local suitable = table.deepcopy(a)
      suitable.name = S.SUITABLE .. name
      suitable.hidden = true
      suitable.hidden_in_factoriopedia = true
      suitable.resistances = resist_all
      suitable.damage_per_hp = 0 -- (meeting the platform breaks nothing; scripts take it away before)
      -- only the look its picture has (the first), so it does not change shape when the picture takes
      -- over: the game neither tells nor lets a script set which look an asteroid has (2026-12-07)
      if v and v[1] then suitable.graphics_set.variations = { table.deepcopy(v[1]) } end
      suitable.localised_name = { "entity-name.iosys-suitable-asteroid", { "entity-name." .. name } }
      suitable.localised_description = { "entity-description.iosys-suitable-asteroid" }
      suitables[#suitables + 1] = suitable
      local icons = a.icons or (a.icon and { { icon = a.icon, icon_size = a.icon_size or 64 } }) or nil
      if icons then
        suitables[#suitables + 1] = {
          type = "item", name = suitable.name, icons = icons, hidden = true, hidden_in_factoriopedia = true,
          subgroup = "other", order = "z[iosys-test]-z[test]-e[asteroid]-" .. name, place_result = suitable.name,
          stack_size = 50, auto_recycle = false, localised_name = suitable.localised_name,
        }
      end
    end
  end
end
if sprites[1] then data:extend(sprites) end
if suitables[1] then data:extend(suitables) end
