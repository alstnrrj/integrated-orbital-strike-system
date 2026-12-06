-- Achievements, unlocked by script when an orbital strike does something worth one.
-- They go to the player who gave the order; an order without one (circuits, other mods) gives
-- them to everyone of the force who is online. Once a player has one, it is not looked at again
-- (storage.achieved[player index][name] = true).
local S = require("shared")

local AC = {}
local A = S.ACHIEVEMENTS

local CARPET_SHOTS = 50  -- rods of one area strike
local ZAP_COUNT = 30     -- pentapods killed by thunderstrikes ...
local ZAP_TICKS = 600    -- ... within this many ticks (10 seconds)
local BIG_DEMOLISHER = "big-demolisher"
local TUNGSTEN = "iosys-tungsten-impact-rod"

local function give(player, name)
  if not (player and player.valid) then return end
  storage.achieved = storage.achieved or {}
  local got = storage.achieved[player.index]
  if not got then got = {}; storage.achieved[player.index] = got end
  if got[name] then return end
  got[name] = true
  player.unlock_achievement(name)
end

-- Whether every player it would go to has it already (then nothing needs to be looked at).
local function done(player_index, name)
  local got = storage.achieved and player_index and storage.achieved[player_index]
  return got ~= nil and got[name] == true
end

local function give_for(force_index, player_index, name)
  if player_index then
    give(game.get_player(player_index), name)
    return
  end
  local force = game.forces[force_index]
  if not force then return end
  for _, p in pairs(force.connected_players) do give(p, name) end
end

-- A pentapod (wriggler, strafer or stomper, and the premature wrigglers from egg rafts) by its
-- entity name. The egg rafts themselves (gleba spawners) do not count.
local function is_pentapod(name)
  return name:find("pentapod$") ~= nil or name:find("pentapod%-premature$") ~= nil
end
AC.is_pentapod = is_pentapod

-- A shot of a predicted strike (it followed its enemy: shot.follow) killed a moving enemy or a
-- demolisher.
local function predicted_kill(shot, died)
  if not (shot.follow and died) then return end
  local hit = (died.mobile or 0) > 0
  if not hit then
    for name in pairs(died.names) do
      if name:find("demolisher") then hit = true; break end
    end
  end
  if hit then give_for(shot.force_index, shot.player_index, A.precrime) end
end

-- A rod landed. water: it landed in a liquid. died: from U.area_damage (nil when nothing died and
-- no player's character was hit; died.players: the characters hit, for Shot Yourself in the Foot).
function AC.rod_impact(strike, water, died)
  local who = strike.player_index
  -- (the impact rod's achievement: not for an asteroid of the Asteroid Slinger)
  if water and strike.weapon ~= "slinger" then give_for(strike.force_index, who, A.water) end
  if not died then return end
  predicted_kill(strike, died)
  if strike.ammo == TUNGSTEN and died.names[BIG_DEMOLISHER] then give_for(strike.force_index, who, A.comet) end
  if who then
    for _, index in pairs(died.players) do
      if index == who then give(game.get_player(who), A.self) end
    end
  end
end

-- A thunderstrike landed. kills: enemies it killed (with its chain). died: as above.
function AC.bolt_impact(bolt, kills, died)
  local who = bolt.player_index
  if kills > 0 then give_for(bolt.force_index, who, A.thunder_kill) end
  if not died then return end
  predicted_kill(bolt, died)
  if who then
    for _, index in pairs(died.players) do
      if index == who then give(game.get_player(who), A.self) end
    end
  end
  if done(who, A.zapper) then return end
  local n = 0
  for name, count in pairs(died.names) do
    if is_pentapod(name) then n = n + count end
  end
  if n == 0 then return end
  -- recent pentapod kills of this player (or of the force, for orders without a player)
  storage.zaps = storage.zaps or {}
  local key = who and ("p" .. who) or ("f" .. bolt.force_index)
  local now = game.tick
  local old = storage.zaps[key] or {}
  local list, total = {}, n
  for _, z in ipairs(old) do
    if now - z.tick < ZAP_TICKS then list[#list + 1] = z; total = total + z.n end
  end
  list[#list + 1] = { tick = now, n = n }
  if total >= ZAP_COUNT then
    storage.zaps[key] = nil
    give_for(bolt.force_index, who, A.zapper)
  else
    storage.zaps[key] = list
  end
end

-- A C.H.E.L.I.O.S. beam hit (scripts/beam.lua): its player's own character in it.
function AC.beam_hit(beam, died)
  if not died then return end
  for _, index in pairs(died.players) do
    if index == beam.player then give(game.get_player(beam.player), A.self) end
  end
end

-- An order fired some of its targets.
function AC.order_fired(order)
  if order.weapon == "kinetic" and order.mode ~= "single" and order.fired >= CARPET_SHOTS then
    if not done(order.player_index, A.carpet) then give_for(order.force_index, order.player_index, A.carpet) end
  end
end

-- A player lit chunks (exploration coverage) or painted a zone (continuous coverage) with L.U.M.E.N.
function AC.gazed(player)
  give(player, A.first_light)
end

-- An automatic strike fired (no player gave it: everyone of the force who is online gets it).
function AC.auto_fired(force_index)
  give_for(force_index, nil, A.fish)
end

-- What the continuous coverage zones that are on hold over a planet now hold (chunks).
function AC.zones_held(force_index, chunks)
  if chunks >= S.PANOPTICON_CHUNKS then give_for(force_index, nil, A.panopticon) end
end

-- The suns up over a planet were counted: forces are those of the condensers holding them up.
-- A third sun (two second suns) gives it to everyone of those forces who is online.
function AC.suns_up(count, forces)
  if count < 2 then return end
  for index in pairs(forces) do give_for(index, nil, A.three_body) end
end

-- The forces (index -> true) that have each held a second sun up over a planet, without a break,
-- for a whole day of it (counted by force: one that joined late has not).
function AC.sun_kept(forces)
  for index in pairs(forces) do give_for(index, nil, A.never_sets) end
end

-- Suns up now: held = planet -> { [force index] = true } of the forces whose condensers hold one up
-- there; needed = the planets that count (SU.empire_planets). A force with a sun over every one of
-- them gets it, everyone of it who is online.
function AC.empire(held, needed)
  if not needed[1] then return end
  for index in pairs(held[needed[1]] or {}) do
    local all = true
    for i = 2, #needed do
      local h = held[needed[i]]
      if not (h and h[index]) then all = false; break end
    end
    if all then give_for(index, nil, A.empire) end
  end
end

-- Even Lava Melts. While a beam deals its damage, AC.beam_dealing holds whose it is ({ force,
-- player }; player nil for an automatic one). The game tells of a demolisher's damage at once, inside
-- the damage call (measured: tools/repro/iosys-repro-lava-events), so a hit of a big demolisher
-- that gets through outside of it (a rod, a bolt, a turret, a gun...) marks that demolisher for good
-- (storage.lava_mixed[unit number]); a beam hit that brings an unmarked one to 0 gives it.
AC.beam_dealing = nil

function AC.on_worm_damaged(e)
  local su = e.segmented_unit
  if not (su and su.valid and su.prototype.name == BIG_DEMOLISHER) then return end
  if (e.final_damage_amount or 0) <= 0 then return end -- (fire on a demolisher: nothing gets through)
  storage.lava_mixed = storage.lava_mixed or {}
  local n = su.unit_number
  local by = AC.beam_dealing
  if not by then storage.lava_mixed[n] = true; return end
  if (e.final_health or 1) <= 0 and not storage.lava_mixed[n] then give_for(by.force, by.player, A.lava) end
end

-- A demolisher is gone: its mark too.
function AC.on_worm_gone(e)
  if storage.lava_mixed and e.unit_number then storage.lava_mixed[e.unit_number] = nil end
end

-- A core's coils were counted. linked: the coils that count for it. player: who built
-- something just now, if anyone (else the whole force).
local function legendary_level()
  local q = prototypes.quality["legendary"]
  return q and q.level or nil
end

function AC.coils_counted(c, linked, max, player)
  local e = c.entity
  if c.infinite or max <= 0 or #linked < max then return end
  local level = legendary_level()
  if not level or e.quality.level < level then return end
  for _, coil in pairs(linked) do
    if coil.quality.level < level then return end
  end
  if player then give(player, A.resonance) else give_for(e.force.index, nil, A.resonance) end
end

return AC
