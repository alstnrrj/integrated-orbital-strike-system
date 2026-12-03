-- Lightning experiment research: completes when inserters on space platforms throw enough ice
-- into space (out over the edge of the platform). The game has no event for it, so the inserters
-- that drop into space are watched while some force that has the research before it (the orbital
-- electromagnetic weapons) still needs this one; with no such force the check is off and its list
-- cleared (so nothing runs before that research, nor once every force is done).
-- Each ice thrown is added to the force's production statistics as one hidden item (S.ICE_THROWN).
-- The research trigger is "craft that item", so the game itself counts it, shows the progress
-- in the research window and completes the research.
local S = require("shared")
local U = require("scripts.util")

local E = {}
local INTERVAL = 4 -- ticks; an inserter holds an item for longer than this on its way out
local ICE = "ice"

-- Whether the force's ice counts now: the research before it done, this one not yet.
local function counting(force)
  return U.researched(force, S.TECH_THUNDER) and not U.researched(force, S.TECH_EXPERIMENT)
end

local function needed()
  if not U.trigger_research(S.TECH_EXPERIMENT) then return false end
  for _, force in pairs(game.forces) do
    if #force.players > 0 and force.technologies[S.TECH_EXPERIMENT] and counting(force) then return true end
  end
  return false
end

-- Whether this inserter drops into space: on a platform, and nothing but empty space where it drops.
local function drops_into_space(e)
  if not (e and e.valid and e.type == "inserter") then return false end
  if not e.surface.platform then return false end
  if e.drop_target then return false end
  local p = e.drop_position
  return e.surface.get_tile(p.x, p.y).name == "empty-space"
end

local tick_handler

local function set_active(on)
  storage.ice = storage.ice or { inserters = {} }
  storage.ice.active = on or nil
  if not on then storage.ice.inserters = {} end
  script.on_nth_tick(INTERVAL, on and tick_handler or nil)
end

function E.watch(e)
  local s = storage.ice
  if not (s and s.active and e and e.valid and e.unit_number) then return end
  if drops_into_space(e) then
    -- (one watched already keeps what it holds, so ice in hand is not lost when looked at again)
    s.inserters[e.unit_number] = s.inserters[e.unit_number] or { entity = e, held = 0 }
  else
    s.inserters[e.unit_number] = nil
  end
end

-- Every platform inserter looked at, once when the check is switched on: those dropping into space
-- are watched. After that only the ones built or turned are looked at (E.watch, from control.lua); one
-- whose floor tile is mined away later is not watched until then (looking at them all again every so
-- often cost too much on large platforms).
local function scan()
  local s = storage.ice
  s.next_scan = nil -- (an earlier build's)
  for _, surface in pairs(game.surfaces) do
    if surface.platform then
      for _, e in pairs(surface.find_entities_filtered({ type = "inserter" })) do E.watch(e) end
    end
  end
end

-- n ice of this force went out into space (from a platform surface).
local function thrown(force, surface, n)
  force.get_item_production_statistics(surface).on_flow(S.ICE_THROWN, n)
end

tick_handler = function()
  local s = storage.ice
  if not s then return end
  for id, w in pairs(s.inserters) do
    local e = w.entity
    if not e.valid then
      s.inserters[id] = nil
    else
      local stack = e.held_stack
      local held = (stack and stack.valid_for_read and stack.name == ICE) and stack.count or 0
      -- ice that was in hand and is gone now went out into space (looked at only then: a floor may
      -- have been laid where it drops since it was built)
      if held < w.held then
        if not drops_into_space(e) then
          s.inserters[id] = nil
        elseif counting(e.force) then
          thrown(e.force, e.surface, w.held - held)
        end
      end
      w.held = held
    end
  end
end

-- Ice counted by 1.3.4 and older (storage.ice.counts) goes into the statistics once.
local function migrate_counts()
  local counts = storage.ice.counts
  if not counts then return end
  storage.ice.counts = nil
  for index, n in pairs(counts) do
    local force = game.forces[index]
    local surface = game.surfaces["nauvis"] or game.surfaces[1]
    if force and surface and n > 0 and not U.researched(force, S.TECH_EXPERIMENT) then
      thrown(force, surface, n)
    end
  end
end

-- Called from on_init / on_configuration_changed, after research changes and when players come.
function E.refresh()
  storage.ice = storage.ice or { inserters = {} }
  migrate_counts()
  storage.ice.shown = nil -- 1.3.5 test builds
  local on = needed()
  local was = storage.ice.active
  set_active(on)
  if on and not was then scan() end
end

-- Called from on_load: the handler is registered again only while it is needed.
function E.on_load()
  if storage.ice and storage.ice.active then script.on_nth_tick(INTERVAL, tick_handler) end
end

return E
