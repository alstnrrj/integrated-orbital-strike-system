local flib_gui = require("__flib__.gui")
local S = require("shared")
local U = require("scripts.util")
local R = require("scripts.registry")
local FX = require("scripts.fx")
local K = require("scripts.kinetic")
local T = require("scripts.thunder")
local G = require("scripts.gazer")
local Z = require("scripts.gazer_zones")
local A = require("scripts.gazer_auto")
local P = require("scripts.predictor")
local PR = require("scripts.gazer_predict")
local O = require("scripts.orders")
local TG = require("scripts.targeting")
local CI = require("scripts.circuit")
local RM = require("scripts.remote")
local GUI = require("scripts.gui")
local EX = require("scripts.experiment")
local D = require("scripts.due")
local KL = require("scripts.kills")
local AC = require("scripts.achievements")
local FI = require("scripts.fish")
local CH = require("scripts.chelios")
local BM = require("scripts.beam")
local EV = require("scripts.evaporate")
local BA = require("scripts.beam_auto")
local SU = require("scripts.sun")
local CS = require("scripts.condenser_site")
local DK = require("scripts.dark")
local UN = require("scripts.uninstall")
local ST = require("scripts.storm")
local PA = require("scripts.paste")
local SL = require("scripts.slinger")
local RS = require("scripts.reservoir")
local CT = require("scripts.crater")
local SG = require("scripts.slinger_gui")

-- Only the weapons turned on in the startup settings exist in this game.
for i = #S.WEAPONS, 1, -1 do
  if not U.weapon_enabled(S.WEAPONS[i]) then table.remove(S.WEAPONS, i) end
end
if #S.WEAPONS == 0 then return end -- every weapon is off: the mod does nothing

-- hooks between modules
R.on_bombarder_created = CI.on_bombarder_created
R.on_core_created = CI.on_core_created
R.on_gazer_created = CI.on_gazer_created
-- the radars the gazer kept waiting run again
R.on_gazer_removed = function(entity) G.release_radars(entity.surface, entity.force) end
-- a test building's window settings pasted into it (scripts/paste.lua): what its window does after a change
PA.on_test_applied = function(kind, rec)
  if kind == "bombarder" then
    rec.cooldown_until = 0 -- (a wait that was running ends with the old number)
    R.refill(rec)
  elseif kind == "core" then
    rec.test_full_at = nil
    if rec.entity.valid then R.recount_coils(rec.entity.surface) end
    T.charge_tick()
  elseif kind == "gazer" then
    G.forget()
    G.update(rec, game.tick)
  end
end
-- a predictor under construction: mined (its materials come back) or found without a record
R.on_site_removed = P.on_removed
R.on_site_found = P.on_found
-- C.H.E.L.I.O.S. buildings
-- (and the condenser's body: built, mined, its cheliophyll dying, a body being replaced)
R.on_chelios_built = CS.on_built
R.on_chelios_removed = CS.on_removed
CH.become_body = CS.become_body
-- preparing for the mod's removal (the startup setting): leaves looked at again, radars run
UN.rescan_leaves = CH.rescan
UN.leaves_left = CH.leaves_left
UN.release_radars = G.release_all_radars
O.on_ordered = function(order)
  FX.order_outline(order)
  -- waiting in the queue (not all fired at once, and not dropped): yellow marks until it leaves
  if order.status ~= "done" and not order.cancelled then FX.wait_marks(order) end
  RM.raise_ordered(order)
end
K.on_fired = function(strike) RM.raise_fired(strike) end
-- (L.U.M.E.N. is off in the startup settings without its marker)
local gazer_on = prototypes.entity[S.GAZER_MARKER] ~= nil
T.on_fired = function(bolt)
  -- (where it lands is lit, out of sight: the force's lighting checkbox)
  if gazer_on then PR.light_impact(bolt, bolt.radius, game.tick) end
  RM.raise_fired(bolt)
end
K.on_impact = RM.raise_impact
T.on_impact = RM.raise_impact
T.on_full = FX.core_charged
-- a shot of a predicted strike lands where its enemy is then
T.on_follow = PR.land
-- a thunderstrike wakes the cheliophyll in the chests around it (C.H.E.L.I.O.S. on)
if prototypes.item[S.INERT_CHELIOPHYLL] then T.on_struck = CS.bolt_struck end
K.on_follow = PR.land
-- achievements
K.on_landed = AC.rod_impact
-- the Asteroid Slinger: a huge asteroid leaves a reservoir, and what it drowns is in the kill records
K.on_reservoir = RS.start
RS.on_kills = K.record_kills
-- (the asteroid left in the ground: S.SLINGER.left; and gone again, with what was kept for it)
K.on_left = function(strike) if RS.on_ice(strike) then RS.start(strike) else SL.leave_strike(strike) end end
RS.on_left = SL.leave_crater
RS.on_strike_left = SL.leave_strike
script.on_event(defines.events.on_object_destroyed, function(e) SL.left_gone(e.registration_number) end)
-- (a grappler's settings in copies and blueprints, scripts/paste.lua; a test grappler's: its asteroid)
PA.grappler_get = function(entity)
  if entity.name == S.INF_GRAPPLER then return { kind = "grappler-test", asteroids = SL.test_asteroids(entity.unit_number) } end
  local s = SL.setting(entity.unit_number)
  return { kind = "grappler", sizes = s.sizes, kinds = s.kinds }
end
PA.grappler_set = function(entity, s)
  if entity.name == S.INF_GRAPPLER then
    -- (asteroid: a copy made before it held several)
    if s.kind == "grappler-test" then SL.set_test(entity, s.asteroids or { s.asteroid }); return "grappler-test" end
    return nil
  end
  if s.kind ~= "grappler" then return nil end
  SL.set(entity, s)
  return "grappler"
end
-- (its panel filled again when its platform's docks change)
SL.on_changed = SG.refresh
T.on_landed = AC.bolt_impact
BM.on_hit = AC.beam_hit
-- (for other mods: scripts/remote.lua)
BM.on_started = RM.raise_beam_started
BM.on_stopped = RM.raise_beam_stopped
BM.queue_allowed = O.queue_allowed
CH.sun_alt = SU.alt_text
-- thunderstorm induction: a box in the core's info window, its panel in the test core's window
GUI.core_storm_lines = ST.info_lines
GUI.core_test_storm = ST.add_to
CI.core_top_line = ST.alt_line
-- (the cores and their storms are there unless the electromagnetic weapons are off)
local thunder_on = prototypes.entity[S.CORE] ~= nil
O.on_fired = AC.order_fired
R.on_coils_counted = AC.coils_counted
-- a coil or core built: arcs to what it linked to
R.on_coil_linked = FX.coil_linked
R.on_core_linked = FX.core_linked

local function init_storage()
  R.init()
  FX.init()
  D.init()
  O.init()
  TG.init()
  G.init()
  Z.init()
  A.init()
  storage.kills = storage.kills or {}
  CH.init()
  CS.init()
  BM.init()
  BA.init()
  SU.init()
  DK.init()
  ST.init()
  SL.init()
  RS.init()
  CT.init()
end

-- The orbital weapons research completes by itself once someone of the force is on a space
-- platform (or, in an older save, once the force has a platform).
local function grant_base(force)
  -- (a science pack research by the startup settings: not given)
  if not U.trigger_research(S.TECH_BASE) then return false end
  local t = force.technologies[S.TECH_BASE]
  if not t or t.researched then return false end
  t.researched = true
  return true
end

-- (one at a time: whether it finished one)
local function check_base_research()
  for _, force in pairs(game.forces) do
    if next(force.platforms) and grant_base(force) then return true end
  end
  for _, player in pairs(game.players) do
    local surface = player.physical_surface
    if surface and surface.platform and grant_base(player.force) then return true end
  end
  return false
end

-- Saves from before the demolisher armor analysis research: tungsten done means it is done too.
local function check_demolisher_research()
  for _, force in pairs(game.forces) do
    local d = force.technologies[S.TECH_DEMOLISHER]
    if d and not d.researched and U.researched(force, S.TECH_TUNGSTEN) then
      d.researched = true
      return true
    end
  end
  return false
end

-- Both are looked at a moment after the mod comes into a save or changes, once the game runs, or someone
-- goes onto a platform, and one a second is finished: a research finished while the save loads, or in one
-- tick with another event, sets mods that keep what they count out of the save (GUI Unifyer) apart
-- between a server and who joins it.
local function finish_due_research()
  if storage.research_due > 1 then storage.research_due = storage.research_due - 1; return end
  if check_base_research() or check_demolisher_research() then return true end
  storage.research_due = nil
end

-- What no recipe makes: unlocked with its research (S.UNLOCKS; the test buildings from the start).
local function unlock(force, tech_name)
  for _, u in pairs(S.UNLOCKS) do
    if tech_name == nil or u[1] == tech_name then
      local on = u[1] == nil or U.researched(force, u[1])
      for _, id in pairs(u[2]) do
        if prototypes[id[1]][id[2]] then force.set_script_visible({ type = id[1], name = id[2] }, on) end
      end
    end
  end
end
local function unlock_all()
  for _, force in pairs(game.forces) do unlock(force) end
end
script.on_event(defines.events.on_force_created, function(e) unlock(e.force) end)

local function refresh_players()
  for _, player in pairs(game.players) do
    TG.update_shortcut(player)
    GUI.update_button(player)
  end
end

-- Picker Dollies may not move the mod's buildings or the artificial leaves (U.block_dollies): told
-- when the mod comes into a save and when the mods change; that mod keeps the names in the save. Not in
-- on_load: nothing in a save may change there (a player who joins would differ from the server).
local function block_dollies()
  local names = R.names()
  for _, name in pairs(CH.leaf_names()) do names[#names + 1] = name end
  U.block_dollies(names)
end

script.on_init(function()
  init_storage()
  storage.due_version = 1
  storage.research_due = 2
  unlock_all()
  refresh_players()
  EX.refresh()
  block_dollies()
end)

script.on_load(function()
  EX.on_load()
end)

script.on_configuration_changed(function()
  init_storage()
  block_dollies()
  D.migrate()
  storage.due_sweep = true
  -- numbers kept on the cores may come from an older version
  for _, c in pairs(storage.cores) do c.stats, c.stats_key = nil, nil end
  R.cleanup()
  R.rescan()
  -- the gazer was turned off in the startup settings: the radars it kept waiting run again
  if not prototypes.entity[S.GAZER] then
    for _, surface in pairs(game.surfaces) do
      if surface.platform then G.release_radars(surface) end
    end
  end
  KL.cleanup()
  CH.cleanup()
  CH.rescan()
  CS.rescan()
  if SL.on() then
    SL.rescan()
    -- (test saves of 2.3.0 before its craters were pictures)
    RS.restore_dry()
    SL.missing_craters()
  end
  storage.research_due = 2
  unlock_all()
  GUI.forget_plans() -- (the status windows are built whole once: their plans may be an older version's)
  refresh_players()
  EX.refresh()
end)

------------------------------------------------------------------------------------------------
-- Building and removal
------------------------------------------------------------------------------------------------
local build_filter = {}
for _, name in pairs(R.names()) do
  build_filter[#build_filter + 1] = { filter = "name", name = name }
end
-- the Asteroid Slinger's grapplers (scripts/slinger.lua: not in the registry)
local slinger_on = SL.on()
if slinger_on then build_filter[#build_filter + 1] = { filter = "name", name = S.GRAPPLER } end
if prototypes.entity[S.INF_GRAPPLER] then build_filter[#build_filter + 1] = { filter = "name", name = S.INF_GRAPPLER } end
-- an asteroid's broken piece, made by an effect the slinger asked to be told of (prototypes/slinger_sprites.lua)
if slinger_on then
  script.on_event(defines.events.on_trigger_created_entity, function(e) SL.on_piece(e.entity) end)
end

-- C.H.E.L.I.O.S.: solar panels (artificial leaves near the condenser) and storage tanks (photons scatter)
local chelios_on = prototypes.entity[S.CONDENSER] ~= nil
if chelios_on then
  build_filter[#build_filter + 1] = { filter = "type", type = "solar-panel" }
  for _, name in pairs(CH.leaf_names()) do build_filter[#build_filter + 1] = { filter = "name", name = name } end
  build_filter[#build_filter + 1] = { filter = "type", type = "storage-tank" }
end

local sun_on = prototypes.technology[S.TECH_SUN] ~= nil -- second sun: plants planted by hand or by robots
local function on_built(e)
  local entity = e.entity or e.destination
  if not (entity and entity.valid) then return end
  local t = entity.type
  if t == "inserter" then EX.watch(entity); return end
  if t == "solar-panel" or t == "simple-entity-with-owner" and S.is_leaf(entity.name) then if chelios_on then CH.panel_built(entity) end return end
  if t == "storage-tank" then if chelios_on then CH.tank_built(entity) end return end
  if t == "plant" then if sun_on then SU.plant_built(entity) end return end
  if t == "radar" then G.radars_changed(entity.surface); A.radar_built(entity) return end
  if S.is_grappler(entity.name) then
    SL.built(entity)
    PA.on_built(entity, e.tags) -- (its settings, scripts/paste.lua: then its whole dock's)
    return
  end
  local player = e.player_index and game.get_player(e.player_index) or nil
  R.on_built(entity, player, e)
  -- built from a blueprint or a ghost with the mod's settings in its tags, or in the place of one
  -- that went in this tick (a quality upgrade) (scripts/paste.lua)
  PA.on_built(entity, e.tags)
end
-- inserters too: the ones on platforms that drop into space count ice for the lightning experiment
local built_filter = {}
for _, f in pairs(build_filter) do built_filter[#built_filter + 1] = f end
if prototypes.technology[S.TECH_EXPERIMENT] then built_filter[#built_filter + 1] = { filter = "type", type = "inserter" } end
-- and plants: second sun, those planted by hand or by robots (the towers' have their own event;
-- only when built, so the many plants dying or mined on Gleba do not reach on_removed)
if sun_on then built_filter[#built_filter + 1] = { filter = "type", type = "plant" } end
-- and radars, built or gone: the gazers of that platform look for their radars again
if gazer_on then
  built_filter[#built_filter + 1] = { filter = "type", type = "radar" }
  build_filter[#build_filter + 1] = { filter = "type", type = "radar" }
end

for _, ev in pairs({
  defines.events.on_built_entity, defines.events.on_robot_built_entity, defines.events.on_space_platform_built_entity,
  defines.events.script_raised_built, defines.events.script_raised_revive,
}) do
  script.on_event(ev, on_built, next(built_filter) and built_filter or nil)
end

local function on_removed(e)
  local entity = e.entity
  if not (entity and entity.valid) then return end
  local t = entity.type
  if t == "solar-panel" or t == "simple-entity-with-owner" and S.is_leaf(entity.name) then if chelios_on then CH.panel_removed(entity) end return end
  if t == "storage-tank" then if chelios_on then CH.tank_removed(entity) end return end
  if t == "radar" then G.radars_changed(entity.surface); A.radar_gone(entity) return end
  if S.is_grappler(entity.name) then
    PA.on_gone(entity) -- (its settings kept for the rest of the tick, as below)
    SL.removed(entity, e.buffer) -- (the catalyst in its box: to who mined it)
    return
  end
  -- (only on_entity_died has them)
  if t == "accumulator" then CS.accumulator_died(entity) return end
  -- (its settings kept for the rest of the tick: a dead one's ghost, a quality upgrade; scripts/paste.lua)
  PA.on_gone(entity)
  R.on_removed(entity, e.buffer)
end
-- and accumulators destroyed: their charge wakes the cheliophyll in the chests by them
local died_filter = {}
for _, f in pairs(build_filter) do died_filter[#died_filter + 1] = f end
if prototypes.item[S.INERT_CHELIOPHYLL] then died_filter[#died_filter + 1] = { filter = "type", type = "accumulator" } end
for _, ev in pairs({
  defines.events.on_player_mined_entity, defines.events.on_robot_mined_entity, defines.events.on_space_platform_mined_entity,
  defines.events.on_entity_died, defines.events.script_raised_destroy,
}) do
  local filter = ev == defines.events.on_entity_died and died_filter or build_filter
  script.on_event(ev, on_removed, next(filter) and filter or nil)
end

script.on_event(defines.events.on_surface_deleted, function(e)
  U.forget_orbit(e.surface_index)
  R.cleanup()
  KL.forget_surface(e.surface_index) -- a deleted platform's kill record goes with it
  A.forget_surface(e.surface_index) -- and what the automatic strikes had in sight there
  CH.forget_surface(e.surface_index) -- and its storage tanks
  SL.forget_surface(e.surface_index) -- and its docks and the asteroids they held
end)
-- a platform leaving or arriving: the planet it is over is asked again (U.orbit_planet), and its
-- gazers look at their radars again
script.on_event(defines.events.on_space_platform_changed_state, function(e)
  local surface = e.platform and e.platform.valid and e.platform.surface
  if surface then
    U.forget_orbit(surface.index)
    G.radars_changed(surface)
  end
end)
-- the Asteroid Slinger: floor laid or taken up where grapplers are, their docks worked out again next
-- tick (a dock's space must be all empty)
if slinger_on then
  local laid = { [defines.events.on_player_built_tile] = true, [defines.events.on_robot_built_tile] = true,
    [defines.events.on_space_platform_built_tile] = true }
  local function tiles(e)
    local si = e.surface_index or (e.platform and e.platform.valid and e.platform.surface.index)
    if si then SL.tiles_changed(game.surfaces[si], e.tiles, laid[e.name]) end -- (and its box, SL.box)
  end
  for _, ev in ipairs({ defines.events.on_player_built_tile, defines.events.on_robot_built_tile,
    defines.events.on_space_platform_built_tile, defines.events.on_player_mined_tile,
    defines.events.on_robot_mined_tile, defines.events.on_space_platform_mined_tile,
    defines.events.script_raised_set_tiles }) do
    script.on_event(ev, tiles)
  end
end
script.on_event(defines.events.on_player_rotated_entity, function(e)
  if e.entity and e.entity.valid and e.entity.type == "inserter" then EX.watch(e.entity) end
  -- a grappler turned: its reach, so the docks, and its look
  if slinger_on and e.entity and e.entity.valid and S.is_grappler(e.entity.name) then SL.refresh(e.entity.surface) end
end)

------------------------------------------------------------------------------------------------
-- Ticks
------------------------------------------------------------------------------------------------
script.on_event(defines.events.on_tick, function(e)
  local tick = e.tick
  -- (the kept planets of the platforms let go now and then, in case: U.orbit_planet)
  if tick % 600 == 0 then U.forget_orbit() end
  R.process_deferred()
  -- a view a player clicked for a moment ago, and the edges of cracks that changed
  if storage.looks then U.look_tick(tick) end
  if storage.crack_dirty then EV.crack_tick(tick) end
  -- the droppers', cores' and gazers' signals, alt-mode texts and status, a thirtieth each tick
  CI.tick(tick)
  T.power_tick(tick)
  K.process_launches(tick)
  -- the gazer's one-off strike of an area: its next shots
  if tick % S.GAZER_AUTO.volley_ticks == 0 then A.fire_volleys() end
  -- the gazer's automatic strikes at what stays where it is: only ready weapons, never queued
  if tick % S.GAZER_AUTO.interval == 0 then A.tick(tick) end
  -- chunks that came into sight are looked at for static enemies, and for moving ones, a few each tick
  A.look_tick()
  PR.discover_tick(tick)
  -- a predictor that is ready sends up its glowing dots
  if tick % S.GAZER_PREDICT.spark_ticks == 0 then PR.sparks() end
  -- predicted strikes: one shot for each band of enemies followed, and their large rings close in
  if tick % S.GAZER_PREDICT.fire_ticks == 0 then PR.fire_tick(tick) end
  -- ... and the shots at a demolisher go one close after the other
  if tick % S.GAZER_PREDICT.salvo_ticks == 0 then PR.salvo_tick(tick) end
  if tick % S.GAZER_PREDICT.ring_ticks == 0 then PR.rings_tick(tick) end
  FX.tick(tick)
  -- C.H.E.L.I.O.S.: panels turning into leaves (a few a tick), gathered light, sparkles
  if chelios_on then
    CH.on_tick(tick)
    -- the beams being fired: following the cursor, and their hits
    BM.tick(tick)
    -- second suns: the lightning made up for, and the darkening fading when one goes down
    SU.tick(tick)
  end
  -- thunderstorm induction: the bolts over each planet with a storm
  if thunder_on and next(storage.storms) then ST.tick() end
  -- the Asteroid Slinger: reservoirs filling (only while one is)
  if slinger_on and storage.reservoirs and next(storage.reservoirs) then RS.tick(tick) end
  -- craters cooling or fading (only when one is due)
  if slinger_on and storage.impact_crater_at then CT.tick(tick) end
  -- and the docks of platforms whose floor or grapplers changed (only when they did)
  if slinger_on then SL.tiles_tick() end
  -- and asteroids being caught or let go, with the arms of their docks (only while any is)
  if slinger_on and SL.animating() then SL.animate(tick) end

  -- where the rods landing a second from now come down is lit, out of sight
  if gazer_on then PR.light_landing(tick) end
  -- only the rods and thunderstrikes landing on this tick
  local landing = D.take("strikes", tick)
  if landing then
    for _, s in ipairs(landing) do
      FX.clear_strike(s)
      if game.surfaces[s.surface_index] then K.impact(s) end
    end
  end
  landing = D.take("bolts", tick)
  if landing then
    for _, b in ipairs(landing) do T.strike(b) end
  end
  -- the rings of the rods' shockwaves going by
  landing = D.take("waves", tick)
  if landing then
    for _, w in ipairs(landing) do K.wave(w) end
  end
  -- ore cracks ending: their edge drawn again
  landing = D.take("crack_ends", tick)
  if landing then
    for _, c in ipairs(landing) do EV.crack_ended(c) end
  end
  storage.due_sweep = nil
end)

-- (the same interval may serve several jobs, so each one is listed once)
local intervals, seen_interval = {}, {}
for _, n in ipairs({ S.THUNDER.charge_interval, S.GAZER_CFG.interval, S.QUEUE_INTERVAL, 30, 60, S.SLINGER.roll_ticks }) do
  if not seen_interval[n] then seen_interval[n] = true; intervals[#intervals + 1] = n end
end
script.on_nth_tick(intervals, function(e)
  local n = e.nth_tick
  -- the Asteroid Slinger's empty docks roll for an asteroid
  if n == S.SLINGER.roll_ticks and slinger_on then SL.tick() end
  -- (the catalyst put in its docks' grapplers: counted for the dock)
  if n == 60 and slinger_on then SL.charge_tick() end
  if n == S.GAZER_CFG.interval then
    G.tick(e.tick)
    Z.tick(e.tick)
  end
  if n == S.THUNDER.charge_interval then
    T.charge_tick()
  elseif n == S.QUEUE_INTERVAL then
    O.process_all()
  elseif n == 30 then
    TG.update_all_huds()
    O.cleanup_tags()
    FX.cleanup_flash_rows(e.tick)
    FX.cleanup_outlines()
    -- predictors under construction: the next step, or done
    P.tick()
    -- condenser bodies: the cheliophyll put in, or a body swapped
    if chelios_on then CS.tick() end
    -- zones of continuous coverage: on or off by what the gazers hold now, and drawn on the map
    -- for the players who paint them or look at their list
    Z.update()
    for _, player in pairs(game.connected_players) do
      Z.sync_view(player, TG.zone_mode(player) or GUI.gazer_tab_open(player))
    end
    GUI.refresh_core_infos()
    FX.charging_sounds()
    -- predicted strikes at moving enemies and demolishers (after the gazers were looked at above)
    PR.tick(e.tick)
  elseif n == 60 then
    GUI.refresh_all()
    CI.refresh_panels() -- (the ready signal beside a bombarder's window)
    K.cleanup_load()
    local finished = storage.research_due and finish_due_research()
    -- C.H.E.L.I.O.S.: the condensers' complex, power and scattering (S.CHELIOS.interval)
    CH.tick()
    -- second suns (after the condensers): up or down, and the photons they take
    SU.update(S.CHELIOS.interval / 60)
    BM.cleanup()
    -- the Asteroid Slinger's grapplers: their lamps and lines as their power and docks' wires are now
    if slinger_on then SL.watch(e.tick) end
    -- thunderstorm induction: each core's share and payment, each planet's strength; open panels
    if thunder_on then
      ST.update(1)
      ST.refresh_panels()
    end
    -- L.U.M.E.N.'s automatic strikes with the beam: their enemies looked at again
    if chelios_on then BA.tick(e.tick) end
    -- the afraid of the dark research: night on a freezing planet
    -- (not in the second one of those above was finished: never two at once)
    if not finished then DK.tick() end
    -- preparing for the mod's removal: started, done or cancelled
    UN.tick()
  end
end)

------------------------------------------------------------------------------------------------
-- Designator
------------------------------------------------------------------------------------------------
script.on_event(defines.events.on_player_selected_area, TG.on_select)
-- blueprints and copies: the mod's settings of its buildings in their tags (scripts/paste.lua), and
-- artificial leaves recorded as their solar panels
script.on_event(defines.events.on_player_setup_blueprint, function(e)
  if chelios_on then CH.on_setup_blueprint(e) end
  PA.on_setup_blueprint(e)
end)
-- a blueprint pasted over the mod's buildings: their settings from it (a ghost keeps the blueprint's
-- tags itself, and gets them when built)
script.on_event(defines.events.on_blueprint_settings_pasted, function(e)
  local entity = e.entity
  if e.tags and entity and entity.valid and entity.name ~= "entity-ghost" then PA.on_pasted_over(entity, e.tags) end
end)
-- a building of the mod's destroyed: its ghost keeps its settings (scripts/paste.lua); a dead leaf's
-- ghost becomes its panel's. (This event's filter has no names: the types, the names checked there.)
do
  local types, filter = {}, {}
  if chelios_on then types["simple-entity-with-owner"] = true end
  for _, name in pairs({ S.BOMBARDER, S.CORE, S.CONDENSER, S.GRAPPLER }) do
    local proto = prototypes.entity[name]
    if proto then types[proto.type] = true end
  end
  for t in pairs(types) do filter[#filter + 1] = { filter = "type", type = t } end
  if next(filter) then
    script.on_event(defines.events.on_post_entity_died, function(e)
      if chelios_on then CH.on_post_died(e) end
      PA.on_post_died(e)
    end, filter)
  end
end
if chelios_on then
  -- Q on a leaf takes its panel
  script.on_event(S.LEAF_PIPETTE, CH.on_pipette)
  -- second sun: plants grow faster under it, and the chunks its lightning falls on
  script.on_event(defines.events.on_tower_planted_seed, SU.on_planted)
  -- lightning wakes inert cheliophyll in chests near where it strikes
  script.on_event(defines.events.on_script_trigger_effect, CS.on_trigger)
end
-- the chunks the lightning of a second sun or of a thunderstorm falls on
if chelios_on or thunder_on then
  script.on_event(defines.events.on_chunk_generated, function(e)
    if chelios_on then SU.on_chunk_generated(e) end
    if thunder_on then ST.on_chunk_generated(e) end
  end)
  script.on_event(defines.events.on_chunk_deleted, function(e)
    if chelios_on then SU.on_chunk_deleted(e) end
    if thunder_on then ST.on_chunk_deleted(e) end
  end)
end
script.on_event(defines.events.on_player_alt_selected_area, TG.on_alt_select)
script.on_event(defines.events.on_player_reverse_selected_area, TG.on_reverse_select)
script.on_event(defines.events.on_player_alt_reverse_selected_area, TG.on_alt_reverse_select)
script.on_event(defines.events.on_player_super_forced_selected_area, TG.on_alt_select)
script.on_event(defines.events.on_player_start_selected_area, TG.on_start)
script.on_event(defines.events.on_player_change_selected_area, TG.preview)
script.on_event(defines.events.on_player_cancel_selected_area, function(e)
  local player = game.get_player(e.player_index)
  if player then
    if e.item == S.DESIGNATOR and BM.old_drag_end(player, e.area) then return end -- (the drag began again)
    if e.item == S.DESIGNATOR and not TG.drag_end(e) then return end -- (a large drag began again)
    TG.clear_preview(player)
    BM.release(player)
  end
end)

script.on_event(defines.events.on_selected_entity_changed, function(e)
  local player = game.get_player(e.player_index)
  if player then
    GUI.update_core_info(player)
    GUI.update_coil_ranges(player)
    if chelios_on then CH.on_selected(player) end
    -- cracked ore pointed at with the designator: a line in its HUD
    if EV.on_selected(player) then TG.update_hud(player) end
    if slinger_on then SL.reach_view(player) end -- (a grappler pointed at: its reach)
  end
end)

-- The game has made a group of enemies, or a demolisher has come to be: the predicted strikes follow it.
script.on_event(defines.events.on_unit_group_created, PR.on_group_created)
script.on_event(defines.events.on_segmented_unit_created, PR.on_worm_created)

-- A demolisher was hurt, or is gone: for the Even Lava Melts achievement (C.H.E.L.I.O.S. alone).
script.on_event(defines.events.on_segmented_unit_damaged, AC.on_worm_damaged)
script.on_event(defines.events.on_post_segmented_unit_died, AC.on_worm_gone)

-- The enemy has built a nest or a worm: on the roll of the automatic strikes, where it is in sight.
script.on_event(defines.events.on_biter_base_built, A.on_base_built)

-- A radar on the ground has scanned a chunk far away: the gazer's automatic strikes look at it.
script.on_event(defines.events.on_sector_scanned, A.on_sector_scanned)

-- Clicking a test building opens its own window (its numbers) instead of the game's; an observatory,
-- a predictor or its construction site gets the upgrade panel beside the game's window.
script.on_event(defines.events.on_gui_opened, function(e)
  if e.gui_type ~= defines.gui_type.entity then return end
  local entity = e.entity
  if not (entity and entity.valid) then return end
  local name = entity.name
  local player = game.get_player(e.player_index)
  if not player then return end
  if name == S.GAZER or name == S.PREDICTOR or S.is_predictor_site(name) then
    P.open_panel(player, entity)
  elseif S.is_condenser(name) then
    SU.open_panel(player, entity)
    CS.open_panel(player, entity)
  elseif name == S.BOMBARDER then
    CI.open_panel(player, entity)
  elseif name == S.GRAPPLER then
    SG.open_panel(player, entity)
  elseif name == S.INF_GRAPPLER then
    SG.open_test(player, entity)
  elseif name == S.BODY_REPLACE then
    CS.open_panel(player, entity)
  elseif name == S.CORE then
    ST.open_panel(player, entity)
  elseif name == S.INF_GAZER then
    GUI.open_gazer_test(player, storage.gazers[entity.unit_number])
  elseif S.INF_BOMBARDERS[name] then
    GUI.open_weapon_test(player, "bombarder", storage.bombarders[entity.unit_number])
  elseif name == S.INF_CORE then
    GUI.open_weapon_test(player, "core", storage.cores[entity.unit_number])
  end
end)

-- A radar's window closed or its settings pasted on a platform: a wire may have been put on or
-- taken off, so the gazers there look at their radars again (a radar with a wire never waits).
-- (on_gui_closed is also flib's: its own windows go to it first)
local function radar_touched(entity)
  if entity and entity.valid and entity.type == "radar" and entity.surface.platform then
    G.radars_changed(entity.surface)
  end
end
script.on_event(defines.events.on_gui_closed, function(e)
  if flib_gui.dispatch(e) then return end
  if e.gui_type == defines.gui_type.entity then radar_touched(e.entity) end
end)
script.on_event(defines.events.on_entity_settings_pasted, function(e)
  radar_touched(e.destination)
  PA.on_pasted(e.source, e.destination)
end)

script.on_event(defines.events.on_player_cursor_stack_changed, function(e)
  local player = game.get_player(e.player_index)
  if player then
    TG.update_hud(player)
    GUI.update_coil_ranges(player)
    -- (the cracks' circles are shown while the designator is held)
    local stack = player.cursor_stack
    EV.on_cursor(player, (stack and stack.valid_for_read and stack.name == S.DESIGNATOR) or false)
    if slinger_on then SL.reach_view(player) end -- (a grappler held: every grappler's reach there)
  end
  FI.on_inventory(e.player_index)
end)

-- raw fish released over water (the broadening perspectives research) takes from the hand or the inventory
script.on_event(defines.events.on_player_main_inventory_changed, function(e) FI.on_inventory(e.player_index) end)

script.on_event(defines.events.on_player_changed_surface, function(e)
  local player = game.get_player(e.player_index)
  if player then
    BM.release(player) -- (a beam stays on the surface it was fired at)
    local physical = player.physical_surface
    if physical and physical.platform then storage.research_due = 2 end -- (finish_due_research)
    GUI.update_coil_ranges(player)
    GUI.refresh(player)
    if slinger_on then SL.reach_view(player) end
  end
end)

local function cycler(what, dir)
  return function(e)
    local player = game.get_player(e.player_index)
    if player then TG.cycle(player, what, dir) end
  end
end
script.on_event("iosys-weapon-next", cycler("weapon", 1))
script.on_event("iosys-weapon-previous", cycler("weapon", -1))
script.on_event("iosys-ammo-next", cycler("ammo", 1))
script.on_event("iosys-ammo-previous", cycler("ammo", -1))
script.on_event("iosys-density-up", cycler("density", 1))
script.on_event("iosys-density-down", cycler("density", -1))

-- the left button goes down: the single shot's preview at once
script.on_event("iosys-point-preview", TG.point_press)
script.on_event("iosys-give-designator", function(e)
  local player = game.get_player(e.player_index)
  if player then TG.give_designator(player) end
end)

script.on_event(defines.events.on_lua_shortcut, function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  if e.prototype_name == S.SHORTCUT then TG.give_designator(player)
  elseif e.prototype_name == S.SHORTCUT_STATUS then GUI.toggle(player) end
end)

script.on_event("iosys-toggle-gui", function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  if U.researched(player.force, S.TECH_BASE) then GUI.toggle(player) end
end)

------------------------------------------------------------------------------------------------
-- Players and research
------------------------------------------------------------------------------------------------
local function on_player(e)
  local player = game.get_player(e.player_index)
  if player then
    TG.update_shortcut(player)
    GUI.update_button(player)
  end
  -- a new map has no players at on_init: the ice count of the lightning experiment starts now
  EX.refresh()
  SU.light_viewers_changed()
end
script.on_event(defines.events.on_player_created, on_player)
script.on_event(defines.events.on_player_joined_game, on_player)
script.on_event(defines.events.on_player_changed_force, on_player)

script.on_event(defines.events.on_player_removed, function(e)
  storage.players[e.player_index] = nil
  if storage.achieved then storage.achieved[e.player_index] = nil end
  if storage.zaps then storage.zaps["p" .. e.player_index] = nil end
  FI.forget_player(e.player_index)
  if slinger_on then SL.forget_player(e.player_index) end
  SU.light_viewers_changed()
end)

-- a player chose another strength for the second sun's light over a platform; the plants its plant
-- growth leaves out changed
script.on_event(defines.events.on_runtime_mod_setting_changed, function(e)
  if e.setting == S.SETTING_SUN_LIGHT then SU.light_viewers_changed() end
  if e.setting == S.SETTING_SUN_PLANTS_EXCLUDED then SU.plants_setting_changed() end
end)

local function on_research(e)
  local name = e.research.name
  unlock(e.research.force, name)
  if name == S.TECH_BASE or name == S.TECH_KINETIC or name == S.TECH_THUNDER or name == S.TECH_GAZER then
    for _, player in pairs(e.research.force.players) do
      TG.update_shortcut(player)
      GUI.update_button(player)
    end
  elseif name == S.TECH_QUEUE or name == S.TECH_RED or name == S.TECH_AUTO or name == S.TECH_PREDICT
    or name == S.TECH_EVAPORATE or name == S.TECH_MELT then
    for _, player in pairs(e.research.force.players) do
      GUI.refresh(player)
      TG.update_hud(player)
    end
  end
  if name == S.TECH_EXPERIMENT or name == S.TECH_THUNDER then EX.refresh() end
  if e.name == defines.events.on_research_finished then DK.on_research(e.research.force, name) end
end
script.on_event(defines.events.on_research_finished, on_research)
script.on_event(defines.events.on_research_reversed, on_research)


-- GUI events go through flib (registered last so it never overwrites the handlers above)
flib_gui.handle_events()
