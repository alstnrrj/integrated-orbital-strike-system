-- Achievements. They are unlocked by script (scripts/achievements.lua); prototypes/disable.lua
-- removes the ones of a weapon that is turned off.
-- Icons: graphics/achievements/, in Factorio's achievement gear frames (copper for one-time
-- achievements, gold for the legendary one), see credits.txt.
local S = require("shared")
local A = "__integrated-orbital-strike-system__/graphics/achievements/"

-- order: the weapon (a K.O.M.E.T., b thunderstrike inductor, c L.U.M.E.N., d C.H.E.L.I.O.S., z for
-- all), then easy to hard within it, the gold ones last
local function achievement(key, letter, file)
  return {
    type = "achievement",
    name = S.ACHIEVEMENTS[key],
    order = "z[iosys]-" .. letter,
    icon = A .. file,
    icon_size = 128,
  }
end

data:extend({
  achievement("water", "a-a", "primal-instinct.png"),
  achievement("carpet", "a-b", "carpet-bombing.png"),
  achievement("comet", "a-c", "artificial-comet.png"),
  achievement("thunder_kill", "b-a", "divine-punishment.png"),
  achievement("zapper", "b-b", "arachnophobia.png"),
  achievement("resonance", "b-c", "perfect-resonance.png"),
  achievement("first_light", "c-a", "first-light.png"),
  achievement("fish", "c-b", "fish-in-the-loop.png"),
  achievement("precrime", "c-c", "precrime.png"),
  achievement("panopticon", "c-d", "panopticon.png"),
  achievement("never_sets", "d-a", "sun-never-sets.png"),
  achievement("three_body", "d-b", "three-body-problem.png"),
  achievement("lava", "d-c", "even-lava-melts.png"),
  achievement("empire", "d-d", "sun-never-sets-empire.png"),
  achievement("self", "z-a", "character-corpse.png"),
})
