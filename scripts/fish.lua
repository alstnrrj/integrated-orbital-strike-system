-- Broadening perspectives research (internal name S.TECH_MOVEMENT): completes once the force
-- released fish S.FISH_RELEASES times on planets other than Nauvis (any planet, other mods' too).
-- Releasing is the game's own "drop raw fish (Z) over water": it puts a fish in the water (lava, oil
-- and ammonia oceans as well) for 5 raw fish and raises no event of its own, only "the cursor / main
-- inventory changed". So on those events the player's raw fish are counted; when they went down by
-- 5 or more on such a planet and a fish swims near the player, the fish was released there.
-- Each release is one hidden item made (S.FISH_RELEASED) in the force's production statistics; the
-- research trigger is "craft that item", so the game counts, shows the progress (N/5) and completes
-- the research.
local S = require("shared")
local U = require("scripts.util")

local F = {}
local FISH = "raw-fish"
local PER_RELEASE = 5

-- raw fish of every quality in the player's hand and main inventory
local function fish_count(player)
  local n = 0
  local inv = player.get_main_inventory()
  if inv then n = inv.get_item_count_filtered({ name = FISH }) end
  local cursor = player.cursor_stack
  if cursor and cursor.valid_for_read and cursor.name == FISH then n = n + cursor.count end
  return n
end

-- whether releases count for the force: the research is not done yet (before its prerequisite too:
-- the game counts what was made before, like the lightning experiment's ice) and is finished by them
-- (not turned into a science pack research by the startup settings)
local function waiting(force)
  local t = force.technologies[S.TECH_MOVEMENT]
  if not t or t.researched then return false end
  return U.trigger_research(S.TECH_MOVEMENT)
end

function F.on_inventory(player_index)
  local player = game.get_player(player_index)
  if not (player and player.valid) then return end
  storage.fish = storage.fish or { counts = {} }
  local s = storage.fish
  -- (the research done, or not there: nothing is counted, so the inventory is not looked at)
  if not waiting(player.force) then s.counts[player_index] = nil; return end
  local now = fish_count(player)
  local before = s.counts[player_index]
  s.counts[player_index] = now
  if not before or before - now < PER_RELEASE then return end
  local surface = player.physical_surface
  local planet = surface and surface.planet
  if not planet or planet.name == "nauvis" then return end
  local force = player.force
  local near = surface.find_entities_filtered({ type = "fish", position = player.physical_position,
    radius = S.FISH_RADIUS, limit = 1 })
  if #near == 0 then return end
  force.get_item_production_statistics(surface).on_flow(S.FISH_RELEASED, 1)
end

function F.forget_player(player_index)
  if storage.fish then storage.fish.counts[player_index] = nil end
end

return F
