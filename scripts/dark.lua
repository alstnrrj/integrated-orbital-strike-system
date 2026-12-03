-- Afraid of the dark research (C.H.E.L.I.O.S., S.TECH_DARK): someone of the force spends a whole night
-- on Aquilo (S.DARK_PLANET), from dusk to dawn, standing on its ground as a character, with no night
-- vision equipment in their armor (any of its kind, other mods' too, on or off). Leaving the planet,
-- dying or putting one in ends it for that night, without a word (it is not a challenge: the cold dark
-- night gives the idea of a second sun). Looked at once a second (DK.tick).
-- A night spent before the prerequisite (the photonic weapons) is kept and completes the research
-- once that is done (DK.on_research); the players are told only after it: when the night begins and
-- when it is over.
--   storage.dark = { was_night (of Aquilo when last looked at), players = { [player index] = true:
--     on Aquilo without night vision since the night began }, done = { [force index] = true: a night
--     spent before the prerequisite } }
local S = require("shared")
local U = require("scripts.util")

local DK = {}

function DK.init()
  storage.dark = storage.dark or { players = {}, done = {} }
end

-- Whether the force still needs it (it is there, finished by a night, not done yet).
local function needs(force)
  local t = force.technologies[S.TECH_DARK]
  return t ~= nil and not t.researched
end

-- Whether its players are told (the prerequisite done).
local function told(force) return U.researched(force, S.TECH_CHELIOS) end

-- The kinds of equipment that are night vision (by type: other mods' too).
local NV
local function night_vision_names()
  if not NV then
    NV = {}
    for name in pairs(prototypes.get_equipment_filtered({ { filter = "type", type = "night-vision-equipment" } })) do
      NV[#NV + 1] = name
    end
  end
  return NV
end

-- Whether the player stands on the planet as a character with no night vision in their armor.
local function in_the_dark(player, surface)
  if not (player.connected and player.physical_surface == surface) then return false end
  local character = player.character
  if not (character and character.valid) then return false end
  local grid = character.grid
  if grid then
    for _, name in ipairs(night_vision_names()) do
      if grid.count(name) > 0 then return false end
    end
  end
  return true
end

local function is_night(surface)
  if surface.always_day then return false end
  local t = surface.daytime
  return t >= surface.dusk and t < surface.dawn
end

-- A night was spent by this player: the research done, or kept until its prerequisite is.
local function spent(player)
  local force = player.force
  if not needs(force) then return end
  if told(force) then
    U.complete_research(force, S.TECH_DARK)
    player.print({ "iosys-msg.dark-night-over" })
  else
    storage.dark.done[force.index] = true
  end
end

function DK.tick()
  if not U.trigger_research(S.TECH_DARK) then return end
  local surface = game.surfaces[S.DARK_PLANET]
  local s = storage.dark
  if not (surface and s) then return end
  local night = is_night(surface)
  local was = s.was_night
  s.was_night = night
  if night and was == false then
    -- dusk: those already there in the dark keep watch from now
    s.players = {}
    for _, player in pairs(game.connected_players) do
      if needs(player.force) and not s.done[player.force.index] and in_the_dark(player, surface) then
        s.players[player.index] = true
        if told(player.force) then player.print({ "iosys-msg.dark-night-begins" }) end
      end
    end
  elseif night then
    -- during the night: those who left, died or put on night vision are out for this night
    for index in pairs(s.players) do
      local player = game.get_player(index)
      if not (player and in_the_dark(player, surface)) then s.players[index] = nil end
    end
  elseif was then
    -- dawn: those still there spent the whole night
    for index in pairs(s.players) do
      local player = game.get_player(index)
      if player and in_the_dark(player, surface) then spent(player) end
    end
    s.players = {}
  end
end

-- The prerequisite done: a night spent before completes it now.
function DK.on_research(force, name)
  if name ~= S.TECH_CHELIOS or not storage.dark then return end
  if storage.dark.done[force.index] and needs(force) and U.trigger_research(S.TECH_DARK) then
    U.complete_research(force, S.TECH_DARK)
  end
  storage.dark.done[force.index] = nil
end

return DK
