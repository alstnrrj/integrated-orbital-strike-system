-- Tips and tricks: each page shown after its research. Pages with a picture (1408x704, the game's
-- picture box; placeholders for now: tools/make_tip_placeholders.ps1) have room for five lines of text
-- below it before a scroll bar; the integrated / automatic strikes page is text only.
-- prototypes/disable.lua removes the pages of a weapon that is turned off.
local S = require("shared")
local T = S.TIPS
local G = "__integrated-orbital-strike-system__/graphics/tips/"

local function research(tech) return { type = "research", technology = tech } end

local function tip(key, order, tag, tech, indent, title, image)
  return {
    type = "tips-and-tricks-item",
    name = T[key],
    category = T.category,
    order = order,
    tag = tag,
    indent = indent,
    is_title = title,
    trigger = research(tech),
    image = image and (G .. image .. ".jpg") or nil,
  }
end

data:extend({
  { type = "tips-and-tricks-item-category", name = T.category, order = "z-[iosys]" },
  tip("system", "a", "[technology=" .. S.TECH_BASE .. "]", S.TECH_BASE, nil, true, "system"),
  tip("status", "a-a", "[virtual-signal=signal-info]", S.TECH_BASE, 1, nil, "status"),
  tip("designator", "b", "[item=" .. S.DESIGNATOR .. "]", S.TECH_BASE, 1, nil, "designator"),
  tip("kinetic", "c", "[item=" .. S.BOMBARDER .. "]", S.TECH_KINETIC, 1, nil, "kinetic"),
  tip("thunder", "d", "[item=" .. S.CORE .. "]", S.TECH_THUNDER, 1, nil, "thunder"),
  tip("chelios", "d-a", "[item=" .. S.CONDENSER .. "]", S.TECH_CHELIOS, 1, nil, "chelios"),
  -- (in this order: the beam, the condenser and cheliophyll, the leaves, the overclock)
  tip("chelios_beam", "d-a-a", "[fluid=" .. S.PHOTONS .. "]", S.TECH_CHELIOS, 2, nil, "chelios-beam"),
  tip("chelios_build", "d-a-b", "[item=" .. S.CHELIOPHYLL .. "]", S.TECH_CHELIOS, 2, nil, "chelios-build"),
  tip("chelios_leaf", "d-b", "[entity=solar-panel]", S.TECH_CHELIOS, 2, nil, "chelios-leaf"),
  tip("chelios_overclock", "d-c", "[item=" .. S.OVERGROWN .. "]", S.TECH_OVERGROWTH, 2),
  tip("gazer", "e", "[item=" .. S.GAZER .. "]", S.TECH_GAZER, 1, nil, "gazer"),
  tip("explore", "e-a", S.GAZER_MODE_ICON.explore, S.TECH_GAZER, 2, nil, "explore"),
  tip("watch", "e-b", S.GAZER_MODE_ICON.watch, S.TECH_GAZER, 2, nil, "watch"),
  tip("auto", "f", "[technology=" .. S.TECH_AUTO .. "]", S.TECH_AUTO, 1),
  tip("predict", "f-a", "[technology=" .. S.TECH_PREDICT .. "]", S.TECH_PREDICT, 2, nil, "predict"),
})
-- (the Asteroid Slinger and its craters: with it on; text only. Above L.U.M.E.N., as in the designator:
-- user, 2026-12-15)
if data.raw.technology[S.TECH_SLINGER] then
  data:extend({ tip("slinger", "d-d", "[item=" .. S.GRAPPLER .. "]", S.TECH_SLINGER, 1) })
end
-- (melting what it leaves: only with C.H.E.L.I.O.S. too, prototypes/disable.lua)
data:extend({ tip("melt", "d-d-a", "[entity=iron-ore]", S.TECH_MELT, 2) })
if data.raw.technology[S.TECH_CATALYST] then
  data:extend({ tip("crater", "d-d-b", "[item=" .. S.CATALYST .. "]", S.TECH_CATALYST, 2) })
end
