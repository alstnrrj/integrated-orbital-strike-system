-- Prepare for mod removal (the startup setting S.UNINSTALL, turned on in the main menu before the
-- save is loaded). While it is on, what would stay in the save after the mod is gone is undone:
-- second suns go down (sun.lua), artificial leaves turn back into their solar panels (chelios.lua)
-- the platform radars L.U.M.E.N. kept waiting run (gazer.lua) and the Asteroid Slinger's dry craters
-- turn back into the ground they were dug out of, one a second (reservoir.lua). The chat says when it is done;
-- a save loaded again with it off goes back to normal.
local S = require("shared")
local U = require("scripts.util")
local UN = {}

-- (set by control.lua: chelios.lua and gazer.lua)
UN.rescan_leaves = function() end
UN.leaves_left = function() return false end
UN.release_radars = function() end
-- (scripts/reservoir.lua: one dry crater turned back into ground a call; whether there was one)
UN.restore_crater = function() return false end

function UN.on() return U.setting(S.UNINSTALL) == true end

local function suns_left()
  for _, sun in pairs(storage.suns or {}) do
    if sun.ours then return true end
  end
  return false
end

-- Once a second. storage.uninstall: nil (off), "working" (started, not done yet), "done" (the chat
-- told). Started in the save loaded with the setting on; done when no second sun and no leaf is
-- left; cancelled in a save it was started in, loaded again with the setting off.
function UN.tick()
  if not UN.on() then
    if storage.uninstall then
      storage.uninstall = nil
      game.print({ "iosys-msg.uninstall-cancel" })
      UN.rescan_leaves() -- the panels by condensers become leaves again
    end
    return
  end
  if not storage.uninstall then
    storage.uninstall = "working"
    game.print({ "iosys-msg.uninstall-start" })
    UN.release_radars()
    UN.rescan_leaves()
    return
  end
  if storage.uninstall ~= "working" then return end
  if UN.restore_crater() then return end
  if suns_left() or UN.leaves_left() then return end
  storage.uninstall = "done"
  game.print({ "iosys-msg.uninstall-done" })
end

return UN
