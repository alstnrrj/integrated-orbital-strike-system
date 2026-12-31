-- Afraid of the dark research (C.H.E.L.I.O.S., S.TECH_DARK): someone of the force is out in the full dark
-- of night on a freezing planet (one whose buildings need heating: Aquilo, and other mods' planets like
-- it), if only for a moment, standing on its ground as a character, with no night vision equipment in
-- their armor (any of its kind, other mods' too, on or off): the cold dark night gives the idea of a
-- second sun. Looked at once a second (DK.tick), only while a force still needs it.
-- A night seen before the prerequisite (the photonic weapons) is kept and completes the research within
-- a second or so of that (DK.on_research, DK.tick): two researches done in one tick set mods that keep
-- what they count out of the save (GUI Unifyer) apart between a server and who joins it. The players are
-- told only after the prerequisite.
--   storage.dark = { done = { [force index] = true: a night seen before the prerequisite, or the tick
--     the prerequisite was done after it } }
local S = require("shared")
local U = require("scripts.util")

local DK = {}

function DK.init()
  storage.dark = storage.dark or { done = {} }
  -- (kept while a whole night was needed, up to 2.2.2)
  storage.dark.players, storage.dark.was_night = nil, nil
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

-- Whether it is a freezing planet in the full dark of its night (evening to morning, not the dusk and
-- the dawn around it).
local function cold_night(surface)
  local planet = surface.planet
  if not (planet and planet.prototype.entities_require_heating) or surface.always_day then return false end
  local t = surface.daytime
  return t >= surface.evening and t <= surface.morning
end

-- Whether the player stands there as a character with no night vision in their armor.
local function in_the_dark(player)
  local character = player.character
  if not (character and character.valid) then return false end
  if not cold_night(player.physical_surface) then return false end
  local grid = character.grid
  if grid then
    for _, name in ipairs(night_vision_names()) do
      if grid.count(name) > 0 then return false end
    end
  end
  return true
end

function DK.tick()
  if not U.trigger_research(S.TECH_DARK) then return end
  local s = storage.dark
  if not s then return end
  for index, at in pairs(s.done) do
    if at ~= true and game.tick - at >= 10 then
      s.done[index] = nil
      local force = game.forces[index]
      if force and needs(force) then U.complete_research(force, S.TECH_DARK) end
    end
  end
  for _, player in pairs(game.connected_players) do
    local force = player.force
    if needs(force) and not s.done[force.index] and in_the_dark(player) then
      if told(force) then
        U.complete_research(force, S.TECH_DARK)
        player.print({ "iosys-msg.dark-night" })
      else
        s.done[force.index] = true
      end
    end
  end
end

-- The prerequisite done: a night seen before completes it soon (DK.tick).
function DK.on_research(force, name)
  if name ~= S.TECH_CHELIOS or not storage.dark then return end
  local seen = storage.dark.done[force.index] and needs(force) and U.trigger_research(S.TECH_DARK)
  storage.dark.done[force.index] = seen and game.tick or nil
end

return DK
