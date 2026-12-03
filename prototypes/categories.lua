local S = require("shared")
data:extend({
  {
    type = "ammo-category",
    name = S.AMMO_CATEGORY_KINETIC,
    -- (grey, as the game's own: tools/ammo_category_icons.py)
    icon = "__integrated-orbital-strike-system__/graphics/icons/ammo-category/impact-rod.png",
    subgroup = "ammo-category",
  },
  {
    type = "ammo-category",
    name = S.AMMO_CATEGORY_THUNDER,
    icon = "__integrated-orbital-strike-system__/graphics/icons/ammo-category/induced-lightning.png",
    subgroup = "ammo-category",
  },
  { type = "item-subgroup", name = "iosys-signals", group = "signals", order = "z-iosys" },
})

-- Orbital ammo: a row of its own in the Combat tab, right below the game's ammo row (the end of
-- the tab when another mod took that row away).
do
  local ammo = data.raw["item-subgroup"]["ammo"]
  data:extend({
    {
      type = "item-subgroup", name = "iosys-orbital-ammo",
      group = ammo and ammo.group or "combat",
      order = (ammo and ammo.order or "z") .. "-z[iosys]",
    },
  })
end

-- Orbital weapons: a row in the Space tab, right below the asteroid collector row.
do
  local near = data.raw["item-subgroup"]["space-interactors"]
  data:extend({
    {
      type = "item-subgroup", name = "iosys-orbital-weapons",
      group = near and near.group or "combat",
      order = (near and near.order or "z") .. "-z[iosys]",
    },
  })
end
