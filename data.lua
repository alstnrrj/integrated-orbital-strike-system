require("prototypes.categories")
require("prototypes.items")
require("prototypes.entities")
require("prototypes.effects")
require("prototypes.recipes")
require("prototypes.gazer")
-- C.H.E.L.I.O.S. (turned off in the startup settings: none of it; prototypes/disable.lua drops the rest)
if settings.startup["iosys-enable-chelios"] == nil or settings.startup["iosys-enable-chelios"].value ~= false then
  require("prototypes.chelios")
  require("prototypes.chelios_beam")
end
require("prototypes.technologies")
-- Asteroid Slinger (turned off in the startup settings: none of it)
if settings.startup["iosys-enable-slinger"] == nil or settings.startup["iosys-enable-slinger"].value ~= false then
  require("prototypes.slinger")
  require("prototypes.crater")
end
require("prototypes.controls")
require("prototypes.achievements")
require("prototypes.tips")
require("prototypes.sounds")
require("prototypes.disable")
