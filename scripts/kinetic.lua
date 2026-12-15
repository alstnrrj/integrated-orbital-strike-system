-- Orbital kinetic bombarder: picking a ready bombarder, the hatch launch and the impact.
local S = require("shared")
local U = require("scripts.util")
local R = require("scripts.registry")
local FX = require("scripts.fx")
local D = require("scripts.due")
local KL = require("scripts.kills")
local EV = require("scripts.evaporate")
local T = require("scripts.thunder")

local K = {}

------------------------------------------------------------------------------------------------
-- Impact rod induced acceleration (S.ACCEL): one rod of a player's single shot, with the charge of
-- the thunderstrike inductor cores in the same orbit
------------------------------------------------------------------------------------------------
function K.accel_unlocked(force) return U.researched(force, S.TECH_ACCEL) end

-- Whether a rod of this kind can be accelerated over the planet now: true, or false and why
-- ("tech": tungsten before the red sprite research; "power": the cores hold too little); then the
-- charge the cores hold and what the rod takes, in J.
function K.accel_state(force, planet, ammo)
  local x = S.ACCEL.rods[ammo]
  if not x then return false, "tech", 0, 0 end
  local have = planet and T.field_charge(force, planet) or 0
  if x.tech and not U.researched(force, x.tech) then return false, "tech", have, x.energy end
  if have < x.energy - 1 then return false, "power", have, x.energy end
  return true, nil, have, x.energy
end

-- The designator HUD's words about it: "induced acceleration 5.2 / 8 GJ" (red when it cannot fire).
function K.accel_text(force, planet, ammo)
  local ok, why, have, need = K.accel_state(force, planet, ammo)
  local text
  if why == "tech" then
    text = { "iosys-gui.hud-accel-tech" }
  else
    local shown = have == math.huge and "∞" or string.format("%.1f", math.floor(have / 1e8) / 10)
    text = { "iosys-gui.hud-accel", shown, string.format("%g", need / 1e9) }
  end
  if ok then return text end
  return { "", "[color=1,0.3,0.25]", text, "[/color]" }
end

-- Rods in a bombarder as a list of { name, quality, count }; a test bombarder's own rod counts
-- as S.INF_SHOTS.
function K.rod_list(b)
  local inv = b.entity.get_inventory(defines.inventory.turret_ammo)
  local list = inv and inv.get_contents() or {}
  if b.infinite then
    for _, item in pairs(list) do
      if item.name == b.infinite then item.count = S.INF_SHOTS end
    end
  end
  return list
end

-- Count of each rod in a bombarder, by quality: { [ammo] = { [quality] = count } }
function K.contents(b)
  local out = {}
  for _, item in pairs(K.rod_list(b)) do
    if S.AMMO[item.name] then
      out[item.name] = out[item.name] or {}
      out[item.name][item.quality] = (out[item.name][item.quality] or 0) + item.count
    end
  end
  return out
end

-- No rods in it at all (only rods go into its ammo slots). Asks the inventory only whether it is
-- empty, which is far cheaper than listing it; the inventory is kept with the dropper's record.
function K.ammo_empty(b)
  local inv = b.ammo_inv
  if not (inv and inv.valid) then
    inv = b.entity.get_inventory(defines.inventory.turret_ammo)
    if not inv then return true end
    b.ammo_inv = inv
  end
  return inv.is_empty()
end

-- Picks the quality to use: the requested one, or the lowest available when quality is nil.
local function pick_quality(contents, ammo, quality)
  local per = contents[ammo]
  if not per then return nil end
  if quality then return (per[quality] or 0) > 0 and quality or nil end
  local best, best_level
  for q, n in pairs(per) do
    if n > 0 then
      local lvl = U.quality_level(q)
      if not best_level or lvl < best_level then best, best_level = q, lvl end
    end
  end
  return best
end

-- Status of one bombarder for the given ammo/quality: "ready", "cooldown", "no-ammo", "no-power",
-- "disabled" (stopped by its circuit condition; a test bombarder has no wires).
function K.status(b, ammo, quality)
  local e = b.entity
  if not U.orbit_planet(e.surface) then return "moving" end
  if not b.infinite and U.circuit_off(e) then return "disabled" end
  local has
  if ammo then has = pick_quality(K.contents(b), ammo, quality) ~= nil else has = not K.ammo_empty(b) end
  if not has then return "no-ammo" end
  if game.tick < (b.cooldown_until or 0) then return "cooldown" end
  if b.infinite then return "ready" end -- test bombarder: no power (and a cooldown only if set in its window)
  if e.energy < S.KINETIC.energy_per_shot - 1 then return "no-power" end
  return "ready"
end

-- What the bombarder is doing, as a status dot and a short text (alt-mode text).
local STATE = { ["no-ammo"] = "state-no-ammo", ["no-power"] = "state-no-power", moving = "state-moving" }
function K.state(b, st)
  st = st or K.status(b)
  if st == "ready" then return "[img=utility/status_working]", { "iosys-gui.state-ready" } end
  if st == "disabled" then return "[img=utility/status_not_working]", U.CIRCUIT_OFF_TEXT end
  if st == "cooldown" then
    return "[img=utility/status_yellow]", { "iosys-gui.state-cooldown", math.ceil(K.cooldown_left(b) / 60) }
  end
  return "[img=utility/status_not_working]", { "iosys-gui." .. (STATE[st] or "state-no-power") }
end

function K.cooldown_left(b)
  return math.max(0, (b.cooldown_until or 0) - game.tick)
end

-- Rods a test bombarder drops at once: the number set in its window, or any number.
function K.test_shots(b)
  local n = R.bombarder_test(b).shots
  return n > 0 and n or S.INF_SHOTS
end

-- Ready shots over a planet for an ammo/quality (one per ready bombarder).
-- (the cooldown and the power are looked at first: they cost next to nothing, the ammo inside
-- does not, and most droppers are cooling down most of the time)
function K.ready_count(force, planet, ammo, quality)
  local n = 0
  local tick = game.tick
  for _, b in pairs(R.bombarders_in_orbit(force, planet)) do
    local busy = tick < (b.cooldown_until or 0)
      or not b.infinite and b.entity.valid and (b.entity.energy < S.KINETIC.energy_per_shot - 1 or U.circuit_off(b.entity))
    -- a test bombarder fires any number of rods at once (or the number set in its window)
    if not busy and K.status(b, ammo, quality) == "ready" then n = n + (b.infinite and K.test_shots(b) or 1) end
  end
  return n
end

-- Why nothing could fire: the most useful reason for the player.
-- A dropper cooling down with the rod: "cooldown"; else one with the rod and no power: "no-power";
-- else one stopped by its circuit condition: "disabled"; else "no-ammo". (Looked at once for a pass
-- -- ctx.why -- and kept right as its droppers fire: K.fire. The rods inside are read only where they
-- decide it: of those cooling down until one has the rod, and of those without power.)
local function blocked_reason(ctx, ammo, quality)
  local list = ctx.list
  if #list == 0 then return "no-weapon" end
  local why = ctx.why
  if not why then
    local tick = game.tick
    local need = S.KINETIC.energy_per_shot - 1
    local no_power, off
    for _, b in pairs(list) do
      if tick < (b.cooldown_until or 0) then
        if K.status(b, ammo, quality) == "cooldown" then why = "cooldown"; break end
      elseif not no_power and not b.infinite and b.entity.valid and b.entity.energy < need then
        if K.status(b, ammo, quality) == "no-power" then no_power = true end
      end
      if not off and not b.infinite and b.entity.valid and U.circuit_off(b.entity) then off = true end
    end
    why = why or (no_power and "no-power") or (off and "disabled") or "no-ammo"
    ctx.why = why
  end
  return why
end

-- Ready bombarders of an order with the ammo they hold, counted once: { list (all of them over the
-- planet), cands = { { b, n (rods of the order's kind), si (its surface) } } (as K.status says
-- "ready": the list holds only those in orbit) }. The cooldown is looked at first (it costs
-- nothing, the rods inside do: most droppers are cooling down most of the time), and the rods are
-- read once. wake: when to look again if there are no candidates (the first cooldown to end, or in
-- a second: rods put in raise no event).
local WAKE_MAX = 60 -- ticks
function K.context(order)
  local force = game.forces[order.force_index]
  local list = R.bombarders_in_orbit(force, order.planet)
  local cands = {}
  local tick = game.tick
  local ammo, quality = order.ammo, order.quality
  local need = S.KINETIC.energy_per_shot - 1
  local soonest
  for _, b in pairs(list) do
    local cool = b.cooldown_until or 0
    if tick < cool then
      if not soonest or cool < soonest then soonest = cool end
    else
      local per = K.contents(b)[ammo]
      if per then
        local n = 0
        if quality then n = per[quality] or 0 else for _, c in pairs(per) do n = n + c end end
        local e = b.entity
        if n > 0 and (b.infinite or e.energy >= need and not U.circuit_off(e)) then
          cands[#cands + 1] = { b = b, n = n, si = e.surface.index }
        end
      end
    end
  end
  return { list = list, cands = cands, wake = math.min(soonest or math.huge, tick + WAKE_MAX) }
end

-- The same context for the next order of the same pass with the same rod: as if looked at anew.
-- The droppers that fired are out (c.out: cooling down now), those that fired another rod for an
-- order in between too; a test dropper is one again when it has no cooldown set (it fires as often
-- as its window says for each order).
function K.context_again(ctx)
  local tick = game.tick
  for _, c in pairs(ctx.cands) do
    if not c.out then
      if tick < (c.b.cooldown_until or 0) then
        c.out = true
        ctx.why = nil -- (not by this context's own shots: why the next one waits is looked at anew)
      elseif c.b.infinite then
        c.used, c.rest = nil, nil
      end
    end
  end
  return ctx
end

-- Bombarders on the preferred platform first, then the one with the most of this ammo left.
-- (those that fired stay in the list, marked: the order of the others is what a new look would give)
local function take_candidate(ctx, pref)
  local best
  local best_pref, best_n
  for _, c in pairs(ctx.cands) do
    if not c.out and not c.rest then
      local on_pref = pref and c.si == pref
      local better = not best
        or (on_pref and not best_pref)
        or (on_pref == best_pref and c.n > best_n)
      if better then best, best_pref, best_n = c, on_pref, c.n end
    end
  end
  if not best then return nil end
  -- a test bombarder stays a candidate: it can fire again in the same pass, as often as its window says
  local c = best
  c.used = (c.used or 0) + 1
  if not c.b.infinite then c.out = true
  elseif c.used >= K.test_shots(c.b) then c.rest = true end
  return c.b, c
end

-- Fall time of a rod from this bombarder (better quality falls faster).
function K.flight(b)
  local q = b.entity.quality
  return S.rod_flight(q and q.level or 0)
end

-- The longest fall among the ready bombarders of an order (carpet strikes line up on it).
-- (all: of those that fired too)
function K.max_flight(ctx, all)
  local f = 0
  for _, c in pairs(ctx.cands) do
    if all or (not c.out and not c.rest) then
      -- (asked once of each dropper: K.flight asks the game)
      if c.flight == nil then c.flight = c.b.entity.valid and K.flight(c.b) or 0 end
      if c.flight > f then f = c.flight end
    end
  end
  return f > 0 and f or S.KINETIC.flight
end

-- Opens the hatch and sends the rod down (now, or at its planned launch tick).
local function launch(l)
  local b = l.b
  if not (b and b.entity and b.entity.valid) then return end
  local surface = game.surfaces[l.strike.surface_index]
  local force = game.forces[l.strike.force_index]
  FX.hatch_launch(b.entity, l.strike.ammo)
  local strike = l.strike
  -- (an accelerated rod: those watching the dropper through the HUD camera hear the cores' discharge too)
  FX.camera_sound(b.entity.surface, strike.accel
    and { "iosys-hatch-release", "iosys-bombarder-launch", FX.ACCEL_FIRE_SOUND }
    or { "iosys-hatch-release", "iosys-bombarder-launch" })
  -- where it came from, for the kill records
  strike.from_surface = b.entity.surface.index
  strike.from_unit = b.entity.unit_number
  strike.fire_tick = game.tick
  strike.impact_tick = game.tick + l.flight
  -- (an accelerated rod: the lightning wraps round it as it is let go, heard where it will land --
  -- not as it lands, on top of its blast)
  if strike.accel and surface then FX.play_for_viewers(surface, strike.position, FX.ACCEL_FIRE_SOUND, 0.8) end
  if surface and force then FX.kinetic_incoming(strike, surface, force) end
  D.add("strikes", strike)
  if K.on_fired then K.on_fired(strike, b) end
end

-- A rod that comes down with no dropper: another mod's strike (the remote interface's spawn_strike).
-- mult: its damage against a rod of normal quality. It falls as long as from a dropper of normal
-- quality. Not on the kill records, no achievements and no research from it (strike.scripted).
function K.spawn(force, surface, position, ammo, mult)
  local strike = {
    kind = "kinetic",
    ammo = ammo,
    ammo_mult = mult or 1,
    quality = "normal",
    surface_index = surface.index,
    position = { x = position.x, y = position.y },
    force_index = force.index,
    mode = "single",
    scripted = true,
    fire_tick = game.tick,
    impact_tick = game.tick + S.rod_flight(0),
  }
  FX.kinetic_incoming(strike, surface, force)
  D.add("strikes", strike)
  if K.on_fired then K.on_fired(strike) end
  return strike
end

-- Planned launches of carpet strikes, fired when their tick comes.
function K.process_launches(tick)
  local list = storage.launches
  if not (list and list[1]) then return end
  local keep = {}
  for _, l in pairs(list) do
    if tick >= l.tick then launch(l) else keep[#keep + 1] = l end
  end
  storage.launches = keep
end

-- Fires one rod at target. impact_at: when it should land (carpet strikes); the bombarder then
-- launches at impact_at minus its fall time, or now if that has passed. The rod, the power and the
-- bombarder are taken at once. Returns true, or false and a reason.
function K.fire(order, target, ctx, impact_at)
  ctx = ctx or K.context(order)
  local list = ctx.list
  local best, cand = take_candidate(ctx, order.pref_surface)
  for _, b in pairs({ best }) do
    if b and b.entity.valid then
      local contents = K.contents(b)
      local q = pick_quality(contents, order.ammo, order.quality)
      local inv = b.entity.get_inventory(defines.inventory.turret_ammo)
      -- an accelerated rod (target.accel, a player's single shot: scripts/targeting.lua): the cores'
      -- charge first, and without it nothing is fired or used up
      local accel = target.accel and S.ACCEL.rods[order.ammo] or nil
      local cores
      if q and accel then
        cores = T.take_field_charge(game.forces[order.force_index], order.planet, accel.energy)
        if not cores then return false, "accel-power" end
      end
      -- a test bombarder never uses up its rods (taking one out, even for a moment, makes the game
      -- raise an out-of-ammo alert)
      if q and (b.infinite or inv.remove({ name = order.ammo, quality = q, count = 1 }) > 0) then
        local a = S.AMMO[order.ammo]
        local mult = U.quality_mult(b.entity)
        local flight = K.flight(b)
        if accel then
          flight = math.ceil(flight * S.ACCEL.flight)
          -- (the cores that gave the field discharge on their platforms; on the dropper's own the
          -- HUD camera hears it with the launch -- launch() -- not before it, which would leave the
          -- launch unheard: FX.camera_sound plays one set of sounds at a time)
          for _, c in ipairs(cores) do
            FX.accel_discharge(c, accel.kind, c.entity.valid and c.entity.surface == b.entity.surface)
          end
        end
        local at = math.max(game.tick, impact_at and (impact_at - flight) or game.tick)
        if not b.infinite then
          b.cooldown_until = at + math.ceil(S.KINETIC.cooldown * (a.cooldown_mult or 1) / mult)
          b.entity.energy = math.max(0, b.entity.energy - S.KINETIC.energy_per_shot)
        elseif R.bombarder_test(b).cooldown > 0 then
          b.cooldown_until = at + math.ceil(b.test.cooldown * 60)
        end
        -- (why the next one waits, were it looked at now: this one is cooling down, unless that was
        -- its last rod of the kind -- K.status says "no-ammo" before "cooldown")
        if ctx.why and game.tick < (b.cooldown_until or 0) and (b.infinite or cand.n > 1) then ctx.why = "cooldown" end
        if not b.infinite then cand.n = cand.n - 1 end
        local l = {
          tick = at, b = b, flight = flight,
          strike = {
            kind = "kinetic",
            ammo = order.ammo,
            ammo_mult = U.quality_mult(q),
            quality = q,
            surface_index = order.surface_index,
            position = { x = target.x, y = target.y },
            force_index = order.force_index,
            player_index = order.player_index, -- who gave the order (achievements)
            crack = order.crack, -- it cracks the ore it lands on (scripts/evaporate.lua)
            accel = accel and true or nil, -- accelerated by the cores' field (S.ACCEL)
            aimed = target.aimed, -- a player's own single shot: its warning is a crosshair (scripts/reticle.lua)
            order_id = order.id,
            mode = order.mode,
            lite = target.lite, -- inside a large area strike: lighter impact effects
            follow = target.follow, -- a predicted strike: it lands where this enemy is then
            impact_tick = at + flight, -- updated at launch
          },
        }
        -- (when it lands, for the ring of the predicted strikes: the fall is shorter from a better bombarder)
        if target.follow then target.follow.land_tick = at + flight end
        -- (and how much more than a rod of normal quality it does, for those who count the shots)
        target.rod_mult = U.quality_mult(q)
        if target.follow then target.follow.mult = target.rod_mult end
        if at <= game.tick then
          launch(l)
        else
          storage.launches = storage.launches or {}
          storage.launches[#storage.launches + 1] = l
        end
        return true
      end
    end
  end
  return false, blocked_reason(ctx, order.ammo, order.quality)
end

-- Whether another rod lands near this one within the next second (then the echo waits for it).
local function more_coming(surface_index, pos, now)
  local function near(s)
    if s.surface_index ~= surface_index then return false end
    local dx, dy = s.position.x - pos.x, s.position.y - pos.y
    return dx * dx + dy * dy <= S.THUNDER.sound_range ^ 2
  end
  for _, s in pairs(storage.strikes) do
    if s.impact_tick > now and s.impact_tick <= now + 60 and near(s) then return true end
  end
  for _, l in pairs(storage.launches or {}) do
    if l.strike.impact_tick <= now + 60 and near(l.strike) then return true end
  end
  return false
end

-- (the Maraxsis mod's planets, "maraxsis" and "maraxsis-trench", lie under the sea: water everywhere)
local function under_sea(surface) return surface.name:sub(1, 8) == "maraxsis" end
-- (a dry crater's floor is ground to what lands on it, though nothing is built on it: user, 2026-12-15)
local function is_water(surface, pos)
  if under_sea(surface) then return true end
  local tile = surface.get_tile(pos.x, pos.y)
  if tile.valid == false then return false end -- (ground never made: no tile there)
  return not S.is_crater_floor(tile.name) and U.tile_kind(tile) ~= "land"
end

-- Whether a tile is a foundation (landfill, foundation, ice platform, Gleba's artificial soils, other
-- mods' too): what is under it is water, lava or an ocean, so it is never broken. Asked once a name.
local foundation = {}
local function is_foundation(name)
  local v = foundation[name]
  if v == nil then
    local p = prototypes.tile[name]
    v = (p and p.is_foundation) or false
    foundation[name] = v
  end
  return v
end

-- Placed floor (concrete, stone path, ...) is broken back to the ground under it: all of it in the
-- core, and outside it less and less (down to a quarter at the edge of the shockwave). Foundations
-- stay (concrete on one goes back to it), and so does a dry crater's floor (the ground it was dug in
-- is kept under it as under a placed floor).
local function break_floor(surface, pos, core, outer)
  local tiles = surface.find_tiles_filtered({ position = pos, radius = outer, has_hidden_tile = true })
  local list = {}
  for _, t in pairs(tiles) do
    local under = t.hidden_tile
    if under and not is_foundation(t.name) and not S.is_crater_floor(t.name) then
      local p = t.position
      local d = U.distance({ x = p.x + 0.5, y = p.y + 0.5 }, pos)
      local chance = d <= core and 1 or (1 - 0.75 * math.min(1, (d - core) / (outer - core)))
      if math.random() < chance then list[#list + 1] = { name = under, position = p } end
    end
  end
  if #list > 0 then pcall(surface.set_tiles, list, true, false, true, true) end
end

-- Corpses, stumps and remnants in the blast are cleared away (startup setting), so the crater
-- is not covered with leftovers that would fade on their own anyway.
local function clear_corpses(surface, pos, radius)
  if not U.setting("iosys-impact-clear-corpses") then return end
  for _, c in pairs(surface.find_entities_filtered({ type = "corpse", position = pos, radius = radius })) do
    -- keep the crater itself (scorch marks are corpses too)
    if c.valid and not c.name:find("scorchmark") and not c.name:find("^iosys%-") then c.destroy() end
  end
end

local function break_cliffs(surface, pos, radius)
  for _, c in pairs(surface.find_entities_filtered({ type = "cliff", position = pos, radius = radius })) do
    if c.valid then c.destroy({ do_cliff_correction = true }) end
  end
end

-- Impact effects are lighter when many rods land close together within a second (map setting
-- "iosys-impact-effect-optimization"): counted per 64-tile square, per second.
local LOAD_CELL = 64
local function crowded(surface_index, pos, now)
  local limit = S.effect_optimization(U.setting("iosys-impact-effect-optimization")).crowd
  if limit <= 0 then return false end
  storage.impact_load = storage.impact_load or {}
  local key = surface_index .. ":" .. math.floor(pos.x / LOAD_CELL) .. ":" .. math.floor(pos.y / LOAD_CELL)
  local l = storage.impact_load[key]
  if not l or now - l.start >= 60 then
    l = { start = now, n = 0 }
    storage.impact_load[key] = l
  end
  l.n = l.n + 1
  return l.n > limit
end

-- Forgets the counts of squares nothing landed in lately (every second).
function K.cleanup_load()
  local now = game.tick
  for key, l in pairs(storage.impact_load or {}) do
    if now - l.start >= 120 then storage.impact_load[key] = nil end
  end
end

-- Kills of one rod: on the planet, on the platform it came from and on the bombarder itself,
-- which also counts the damage it dealt (both shown by the game like any turret's).
function K.record_kills(strike, surface, n, dealt)
  if strike.scripted then return end -- (another mod's rod: K.spawn)
  local b = strike.from_unit and storage.bombarders[strike.from_unit]
  if b and b.entity.valid and dealt > 0 then b.entity.damage_dealt = b.entity.damage_dealt + dealt end
  if n <= 0 then return end
  local platform_si = strike.from_surface
  if platform_si and not (game.surfaces[platform_si] and game.surfaces[platform_si].platform) then platform_si = nil end
  KL.add(strike.force_index, strike.ammo, U.surface_planet(surface), platform_si, n)
  if b and b.entity.valid then b.entity.kills = b.entity.kills + n end
end

-- A demolisher killed by a carbon steel rod completes the demolisher armor analysis research
-- (hit: what the rod or a ring of its shockwave hit).
local function demolisher_research(strike, force, hit)
  if strike.scripted then return end -- (another mod's rod: K.spawn)
  if not (strike.ammo == "iosys-carbon-steel-impact-rod" and force.technologies[S.TECH_DEMOLISHER]
    and not U.researched(force, S.TECH_DEMOLISHER) and U.trigger_research(S.TECH_DEMOLISHER)) then return end
  for key, e in pairs(hit or {}) do
    if type(key) == "string" and key:sub(1, 2) == "su" then
      local dead = not (e and e.valid)
      if not dead then
        local su = e.segmented_unit
        dead = not (su and su.valid) or (su.health or 1) <= 0
      end
      if dead then
        local t = force.technologies[S.TECH_DEMOLISHER]
        if t and not t.researched then
          if not pcall(force.script_trigger_research, S.TECH_DEMOLISHER) then t.researched = true end
        end
        return
      end
    end
  end
end

-- Pieces of a landed asteroid flying out every way (S.SLINGER pieces; 5단계 7): its material's chunk
-- pictures (S.ASTEROID_PIECE), other mods' asteroids metallic ones. Once, where it lands.
function K.piece_material(name)
  for _, m in ipairs({ "metallic", "carbonic", "oxide", "promethium" }) do
    if name and name:find(m, 1, true) then return m end
  end
  return "metallic"
end

function K.asteroid_pieces(surface, pos, a, asteroid)
  local SLc = S.SLINGER
  local name = S.ASTEROID_PIECE .. K.piece_material(asteroid)
  local pp = prototypes.particle
  if not (pp and pp[name]) then return end
  local k = a.core_radius / 25                     -- (the numbers are a big one's)
  local sp, up = SLc.piece_speed, SLc.piece_up
  -- (most thrown the way it was going -- down the screen, angle to the right -- in a quarter turn round
  -- that and faster; the rest every way: user, 2026-12-10)
  local way = math.atan2(math.cos(math.rad(SLc.angle)), math.sin(math.rad(SLc.angle)))
  for _ = 1, SLc.pieces[a.asteroid] or 30 do
    local ahead = math.random() < SLc.pieces_forward
    local ang = ahead and (way + (math.random() - 0.5) * math.pi / 2) or math.random() * 2 * math.pi
    local v = (sp[1] + (sp[2] - sp[1]) * math.random()) * k * (ahead and SLc.piece_forward_speed or 1)
    surface.create_particle({ name = name, position = { x = pos.x + math.cos(ang) * 2, y = pos.y + math.sin(ang) * 2 },
      movement = { math.cos(ang) * v, math.sin(ang) * v * 0.8 }, height = 1,
      vertical_speed = up[1] + (up[2] - up[1]) * math.random(), frame_speed = 1 })
  end
end

function K.impact(strike)
  local surface = game.surfaces[strike.surface_index]
  local force = game.forces[strike.force_index]
  if not (surface and force) then return end
  -- a rod that follows an enemy lands where it is now; near our own entities it is dropped
  if strike.follow and K.on_follow then
    local p = K.on_follow(strike)
    if p == false then return end
    if p then strike.position = p end
  end
  -- ground never made (far out of the explored map, or deleted while the rod fell): nothing there
  -- to hit and no tile to read -- it is over with no blast
  if not U.generated(surface, strike.position) then
    if K.on_impact then K.on_impact(strike) end
    return
  end
  local a = S.strike_ammo(strike) -- (an accelerated rod: its own numbers and effects, S.accel_ammo)
  local accel = a.accel
  local pos = strike.position
  local now = game.tick
  local water
  if a.asteroid then
    -- (an asteroid: by all the ground its body covers, kept for what is left of it -- scripts/slinger.lua
    -- SL.leave_strike; user, 2026-12-15)
    local ground = under_sea(surface) and "deep" or U.ground_under(surface, pos, S.SLINGER.left.body[a.asteroid] or 1)
    strike.ground = ground
    water = ground ~= "land"
  else
    water = is_water(surface, pos)
  end
  if not water then
    -- on land: the blast, dust and crater
    -- the inside of a large area strike, or a crowded spot: the lighter version
    -- With the impact effect optimization on, the explosions leave out their stone particles
    -- (they cost a lot of frame time in large strikes and hardly show under the dust).
    local optimized = U.setting("iosys-impact-effect-optimization") ~= "none"
    -- (an accelerated rod, an asteroid: one at a time, always the full version, the only one they have)
    local single = accel or a.asteroid ~= nil
    local lite = not single and (strike.lite or crowded(strike.surface_index, pos, now))
    local effect = lite and (a.effect .. "-lite") or (optimized and not single and (a.effect .. "-opt")) or a.effect
    surface.create_entity({ name = effect, position = pos })
    -- the shockwave dust, in the colour of the planet's ground (none of its own: the default)
    local shock = S.shock_name(a.effect, lite)
    local planet = surface.planet
    if planet then
      local own = S.shock_name(a.effect, lite, planet.name)
      if prototypes.entity[own] then shock = own end
    end
    surface.create_entity({ name = shock, position = pos })
    FX.impact_flash(surface, pos, a.flash_radius or 8, accel and FX.ACCEL_FLASH or nil)
    if a.scatter then
      FX.scatter_explosions(surface, pos, a.outer_radius, {
        count = lite and math.ceil(a.scatter.count / 2) or a.scatter.count,
        spread = a.scatter.spread,
        names = a.scatter.names,
        clean = optimized,
      })
    end
    if U.setting("iosys-strike-fire") and a.fire_effect then
      surface.create_entity({ name = a.fire_effect, position = pos })
    end
    if a.asteroid then K.asteroid_pieces(surface, pos, a, strike.asteroid) end
    break_floor(surface, pos, a.core_radius, a.outer_radius)
  else
    -- in a liquid: a mist in its colour (lighter inside large strikes and crowded spots), a smaller flash
    local kind = under_sea(surface) and "water" or U.liquid_kind(surface, pos)
    local lite = not accel and (strike.lite or crowded(strike.surface_index, pos, now))
    surface.create_entity({ name = a.splash .. "-" .. kind .. (lite and "-lite" or ""), position = pos })
    local r = a.flash_radius or 8
    FX.impact_flash(surface, pos, kind == "lava" and r or r * 0.5, accel and FX.ACCEL_FLASH or nil)
  end
  -- (no research needed: user, 2026-12-09; an asteroid of the Asteroid Slinger breaks them too: 2026-12-15)
  break_cliffs(surface, pos, a.outer_radius)
  -- a splash in water; on land the blast every time, and the echo only after the last rod of a quick run
  -- (players who picked the legacy sound hear the 1.2.0 nuclear blast for every rod instead)
  if water then
    FX.play_for_viewers(surface, pos, a.sound_water)
  else
    -- (an asteroid's is its own, heard whichever rod sound is picked)
    FX.play_for_viewers(surface, pos, a.sound_impact, nil, not a.asteroid and "new" or nil)
    -- (an accelerated rod: the railgun shot under its blast)
    if a.sound_rail then FX.play_for_viewers(surface, pos, a.sound_rail, nil, "new") end
    for _, path in pairs(a.sound_legacy or {}) do FX.play_for_viewers(surface, pos, path, nil, "legacy") end
  end
  if not water and not more_coming(strike.surface_index, pos, now) then
    for _, path in pairs(a.sound_echo or {}) do FX.queue_sound(surface, pos, path, now + 28, "new") end
  end
  -- quality, and the physical projectile damage research (half of the bullet bonus)
  local mult = (strike.ammo_mult or 1) * S.rod_bonus(a, force) -- (none for the Asteroid Slinger's)
  local core, outer = a.core_radius, a.outer_radius
  -- Core: core damage plus the area damage, now. Outside the core the area damage falls to a quarter
  -- at the edge, carried by the shockwave on land: what is there now is hit ring by ring as it goes
  -- by (K.wave; in water there is no wave, all of it is hit now).
  -- Distances to the nearest edge of each body (user, 2026-12-02): a nest whose body the core or the
  -- area reaches is hit, not only one whose centre is in it.
  -- An accelerated rod: electric damage with it, and alone in the band beyond its area where only the
  -- shockwave's dust goes (one more ring). It takes the rod's bonus as the rest does (user, 2026-12-03:
  -- what the game shows on the accelerated rod's tooltip).
  local emult = accel and mult or nil
  local later = not water and function(d) return K.ring_of(a, d) end or nil
  -- (an asteroid left in the ground: broken by the core only, spared by the area -- user, 2026-12-11)
  local function spare(e) return e.type == "simple-entity" and S.is_left(e.name) and U.edge_distance(pos, e) > core end
  local hit, kills, dealt, died, kept = U.area_damage(surface, pos, accel and a.band_radius or outer, force, "physical",
    K.falloff(a, mult, emult), not a.break_rocks, true, spare, later)
  if kills > 0 or dealt > 0 then K.record_kills(strike, surface, kills, dealt) end
  if K.on_landed and not strike.scripted then K.on_landed(strike, water, died) end
  if not water then clear_corpses(surface, pos, outer) end
  demolisher_research(strike, force, hit)
  -- (a player's rod with the ore cracking on: the ore under its core, for the beams)
  if strike.crack and not water and a.crack_ticks and EV.crack_unlocked(force) then
    -- (an accelerated rod: cracked longer, and the beams take more there)
    EV.crack(force, surface, pos, core, a.crack_ticks * (accel and S.ACCEL.crack_time or 1),
      accel and S.ACCEL.crack_mult or nil)
  end
  local heard
  if accel and not water then
    FX.accel_residual(surface, pos, a) -- (the field left over its crater for a while)
    -- (every ring goes by, hit or not: the electricity shows along the dust)
    kept = kept or {}
    for n = 1, S.KINETIC.shock_rings + 1 do kept[n] = kept[n] or {} end
    heard = {} -- (shared by its rings: the crackle is played once a rod, K.wave)
  end
  if kept then
    for n, list in pairs(kept) do
      D.add("waves", {
        impact_tick = now + K.ring_ticks(a, n),
        surface_index = strike.surface_index, force_index = strike.force_index, position = pos,
        ammo = strike.ammo, variant = strike.variant, mult = mult, list = list, player_index = strike.player_index,
        follow = strike.follow, from_unit = strike.from_unit, from_surface = strike.from_surface,
        scripted = strike.scripted,
        accel = accel and true or nil, emult = emult, ring = accel and n or nil, heard = heard,
      })
    end
  end
  if K.on_impact then K.on_impact(strike) end
  -- (an asteroid of the Asteroid Slinger the catalyst was put in: its crater or reservoir,
  -- scripts/reservoir.lua -- which leaves the asteroid itself too)
  if strike.asteroid and strike.catalyst and K.on_reservoir then K.on_reservoir(strike)
  -- (the others: the asteroid itself left there, past the impact's own damage, scripts/slinger.lua)
  elseif strike.asteroid and K.on_left then K.on_left(strike) end
end

-- The ring of a rod's shockwave something at distance d is hit in (nil: in the core, hit as it
-- lands; or beyond the edge, not hit at all).
function K.ring_of(a, d)
  local core, rings = a.core_radius, S.KINETIC.shock_rings
  -- (an accelerated rod: one more ring, the band beyond its area where only the dust goes)
  if a.accel and d > a.outer_radius and d <= a.band_radius then return rings + 1 end
  if d <= core or d > a.outer_radius then return nil end
  local width = (a.outer_radius - core) / rings
  return math.min(rings, math.floor((d - core) / width) + 1)
end

-- Ticks after the rod lands until its shockwave goes by ring n (its middle; the wave's dust is a few
-- tiles wide ahead of where it is, prototypes/effects.lua).
function K.ring_ticks(a, n)
  local core = a.core_radius
  local width = (a.outer_radius - core) / S.KINETIC.shock_rings
  local speed = S.KINETIC.shock_speed * (a.shock_speed or 1)
  return math.max(1, math.floor((K.ring_radius(a, n) - 3) / speed + 0.5))
end

-- The middle of ring n, in tiles from where the rod landed (an accelerated rod's last: its band).
function K.ring_radius(a, n)
  local rings = S.KINETIC.shock_rings
  if n > rings then return (a.outer_radius + (a.band_radius or a.outer_radius)) / 2 end
  return a.core_radius + (n - 0.5) * (a.outer_radius - a.core_radius) / rings
end

-- A rod's damage by the distance from where it landed (and quality and research: mult).
-- emult (an accelerated rod, a = S.accel_ammo): its electric damage with it, and alone out in its band.
function K.falloff(a, mult, emult)
  local outer = a.outer_radius
  -- (an asteroid left in the ground takes the core's damage without the area's: S.rod_parts no_edge)
  local function left(e) return e ~= nil and e.valid and e.type == "simple-entity" and S.is_left(e.name) end
  if emult and a.accel then
    return function(d, hit)
      local parts = S.rod_parts(a, d, mult, left(hit))
      local e = S.accel_electric(a, d, emult)
      if e then parts[#parts + 1] = e end
      return parts[1] and parts or nil
    end
  end
  return function(d, hit)
    if d > outer then return nil end
    return S.rod_parts(a, d, mult, left(hit)) -- (physical and impact damage, each with what the rod pierces)
  end
end

-- One ring of a rod's shockwave goes by: what was there when the rod landed is hit.
function K.wave(w)
  local surface = game.surfaces[w.surface_index]
  local force = game.forces[w.force_index]
  local a = S.strike_ammo(w)
  if not (surface and force and a) then return end
  -- (an accelerated rod: strands from the wave to some of what it goes by, sparks along its dust)
  -- (their crackle once a rod, at the first ring with enemies in it, and quiet: the rod's own blast and
  -- echo are as loud as a sound gets, and more on top of them is cut off)
  if w.accel and a.accel then
    local struck = FX.accel_wave(surface, w.position, K.ring_radius(a, w.ring or 1), a.accel, w.list, force)
    if struck and not (w.heard and w.heard.done) then
      if w.heard then w.heard.done = true end
      FX.play_for_viewers(surface, w.position, "iosys-core-discharge", S.ACCEL.wave_volume)
    end
  end
  -- (its last ring, the electric band: the living trees there turn into ashland trees as a bolt's do;
  -- those are gone from the list, and the new ones are not in it)
  if w.accel and a.accel and w.ring == S.KINETIC.shock_rings + 1 then
    T.ash_trees(surface, w.position, a.band_radius, a.outer_radius)
  end
  local hit, kills, dealt, died = U.deal_later(w.list, force, "physical", K.falloff(a, w.mult, w.emult))
  if kills > 0 or dealt > 0 then K.record_kills(w, surface, kills, dealt) end
  if died and K.on_landed and not w.scripted then K.on_landed(w, false, died) end
  demolisher_research(w, force, hit)
end

------------------------------------------------------------------------------------------------
-- Weapon definition: the parts the shared code asks while the game runs (scripts/weapons.lua)
------------------------------------------------------------------------------------------------
local KD = require("scripts.weapons").get("kinetic")

function KD.ready_count(force, planet, shot, quality) return K.ready_count(force, planet, shot, quality) end

-- The induced acceleration on the designator HUD (scripts/weapons.lua KD.hud, scripts/targeting.lua):
-- whether the player has it on (st: their designator state), and its words.
function KD.accel_on(st, force) return st.accel == true and K.accel_unlocked(force) end
function KD.accel_text(force, planet, ammo) return K.accel_text(force, planet, ammo) end
function KD.accel_state(force, planet, ammo) return K.accel_state(force, planet, ammo) end

-- The ammo the automatic strikes leave (part: 0..1 of the bombarders over the planet, rounded up;
-- test bombarders not counted): how many bombarders that is, and how many there are.
function KD.kept(force, planet, part)
  local total = 0
  for _, b in pairs(R.bombarders_in_orbit(force, planet)) do
    if not b.infinite then total = total + 1 end
  end
  return math.min(total, math.ceil(part * total - 1e-9)), total
end

-- The rods the automatic strikes may fire now: the ready ones but those left (KD.kept).
function KD.auto_ready(force, planet, shot, part)
  local ready = K.ready_count(force, planet, shot)
  if part <= 0 then return ready end
  return math.max(0, ready - (KD.kept(force, planet, part)))
end

-- The damage of one rod at distance d from where it lands (a rod of normal quality), with the
-- research bonus: what automatic strikes reckon with.
function KD.damage_at(force, planet, shot, d)
  return S.rod_damage(S.AMMO[shot], d) * S.rod_bonus(S.AMMO[shot], force)
end

-- The damage of one rod where it lands (a rod of normal quality), with the research bonus.
function KD.shot_damage(force, planet, shot)
  return S.rod_damage(S.AMMO[shot], 0) * S.rod_bonus(S.AMMO[shot], force)
end

-- The same as its parts (the kinds of damage, with what the rod pierces): what the shots of the
-- strikes are counted by (W.through).
function KD.parts_at(force, planet, shot, d)
  return S.rod_parts(S.AMMO[shot], d, S.rod_bonus(S.AMMO[shot], force))
end
-- bombarders and their ammo are counted once per pass, then kept up to date shot by shot
-- (pass: what the orders of one pass of the queue over a planet share -- orders of the same rod
-- look at the droppers once. Without it, an order given just now: looked at anew)
local function rod_key(order) return tostring(order.ammo) .. "/" .. tostring(order.quality) end
function KD.context(order, pass, wake_key)
  if not pass then return K.context(order) end
  local key = "kinetic/" .. rod_key(order)
  local ctx = pass[key]
  if ctx then return K.context_again(ctx) end
  ctx = K.context(order)
  pass[key] = ctx
  -- no dropper ready with this rod: its orders are not looked at again until one may be
  -- (KD.order_asleep), and wait for the reason found now
  if #ctx.cands == 0 and wake_key then
    local k = wake_key .. "/" .. rod_key(order)
    storage.queue_wake[k] = ctx.wake
    storage.queue_why = storage.queue_why or {}
    storage.queue_why[k] = blocked_reason(ctx, order.ammo, order.quality)
  end
  return ctx
end
-- Whether the order's rod has no ready dropper for now (found by an earlier look), and why.
function KD.order_asleep(order, wake_key, tick)
  local k = wake_key .. "/" .. rod_key(order)
  local wake = storage.queue_wake
  if wake and (wake[k] or 0) > tick then
    return true, storage.queue_why and storage.queue_why[k]
  end
  return false
end

-- carpet strikes: each rod lands at the order's start plus its row delay
-- The rows of the carpet strikes over a planet come down one after another, one order at a time:
-- storage.kinetic_lane[force:planet] = { impact (when the last row given out lands), order (whose
-- it is) }. An order's rows are counted from order.t0, set as its first rod is fired; a row whose
-- time has passed (the order waited for droppers), or that comes after another order's rows were
-- given out, starts the count anew: as soon as a rod can land, and a step after the other order's
-- last row. Single shots stand in no line.
function KD.fire(order, target, salvo_index, salvo_size, ctx)
  if not target.delay then return K.fire(order, target, ctx) end
  ctx = ctx or K.context(order)
  local lanes = storage.kinetic_lane
  if not lanes then lanes = {}; storage.kinetic_lane = lanes end
  local key = order.force_index .. ":" .. order.planet
  local lane = lanes[key]
  local t0 = order.t0
  local impact_at = t0 and (t0 + target.delay)
  local others = lane and lane.order ~= order.id
  -- (the longest fall of the droppers there were: no rod lands sooner than the tick plus the
  -- longest fall of those left, looked at only when the row could be late)
  local upper = ctx.fall
  if not upper then
    upper = K.max_flight(ctx, true)
    ctx.fall = upper
  end
  if not impact_at or others or impact_at < game.tick + upper then
    local soonest = game.tick + K.max_flight(ctx)
    if not impact_at or others or impact_at < soonest then
      impact_at = soonest
      if others and lane.impact + S.KINETIC.carpet_step > impact_at then impact_at = lane.impact + S.KINETIC.carpet_step end
      t0 = impact_at - target.delay
    end
  end
  local ok, reason = K.fire(order, target, ctx, impact_at)
  if ok then
    order.t0 = t0
    if not lane then lane = { impact = 0 }; lanes[key] = lane end
    lane.order = order.id
    if impact_at > lane.impact then lane.impact = impact_at end
  end
  return ok, reason
end

-- Waiting rod orders over a planet are only looked at when some bombarder there could fire. When
-- none can, the next look is when the first cooldown ends, or in a second at the latest (rods put
-- in by inserters, robots or other mods raise no event).
function KD.asleep(force, planet, key)
  local wake = storage.queue_wake
  if (wake[key] or 0) > game.tick then return true end
  local soonest
  for _, b in pairs(R.bombarders_in_orbit(force, planet)) do
    local st = K.status(b)
    if st == "ready" then wake[key] = nil; return false end
    if st == "cooldown" then soonest = math.min(soonest or math.huge, b.cooldown_until) end
  end
  wake[key] = math.min(soonest or math.huge, game.tick + WAKE_MAX)
  return true
end

-- Rough impact times for the queue (O.estimate): bombarders' cooldowns and loaded rods.
function KD.eta_state(force, planet, now)
  local list = {}
  for _, b in pairs(R.bombarders_in_orbit(force, planet)) do
    local st = K.status(b)
    if st ~= "moving" and st ~= "no-power" and st ~= "disabled" then
      local rods = {}
      for name, per in pairs(K.contents(b)) do
        local n = 0
        for _, c in pairs(per) do n = n + c end
        rods[name] = b.infinite == name and math.huge or n
      end
      list[#list + 1] = {
        free = math.max(now, b.cooldown_until or 0), rods = rods,
        mult = U.quality_mult(b.entity), flight = K.flight(b), infinite = b.infinite,
        -- a test bombarder with a cooldown set: so many rods, then the wait
        test_shots = b.infinite and K.test_shots(b), test_cooldown = b.infinite and math.ceil(R.bombarder_test(b).cooldown * 60),
      }
    end
  end
  return list
end
function KD.eta_next(list, order, now)
  local best
  for _, b in pairs(list) do
    if (b.rods[order.ammo] or 0) > 0 and (not best or b.free < best.free) then best = b end
  end
  if not best then return false end
  local eta = best.free - now + best.flight
  local a = S.AMMO[order.ammo]
  if not best.infinite then
    best.free = best.free + math.ceil(S.KINETIC.cooldown * (a and a.cooldown_mult or 1) / best.mult)
  elseif best.test_cooldown > 0 then
    best.used = (best.used or 0) + 1
    if best.used % best.test_shots == 0 then best.free = best.free + best.test_cooldown end
  end
  best.rods[order.ammo] = best.rods[order.ammo] - 1
  return eta
end

-- Status window
function KD.records() return storage.bombarders end
function KD.status(b) return K.status(b) end
-- rods loaded in bombarders, plus each platform's hub once if the player wants
function KD.gui_collect(g, b, ui)
  ui.rod_counts_into(g.ammo, (ui.rod_list or K.rod_list)(b))
  if ui.with_hub then
    local si = b.si or b.entity.surface.index
    if not ui.hub_seen[si] then
      ui.hub_seen[si] = true
      ui.rod_counts_into(g.ammo, ui.hub_contents(b.entity.surface))
    end
  end
end
function KD.gui_building_status(b, status, ui)
  if status == "cooldown" then return { "iosys-gui.cooldown-left", ui.seconds(K.cooldown_left(b)) } end
  return U.status_text("iosys-status.", status)
end
function KD.gui_building_detail(b, ui)
  local parts = { "" }
  local merged, order = {}, {}
  for _, item in pairs((ui and ui.rod_list or K.rod_list)(b)) do
    local key = item.name
    if not merged[key] then
      merged[key] = { name = item.name, quality = item.quality, count = 0 }
      order[#order + 1] = key
    end
    merged[key].count = merged[key].count + item.count
  end
  for _, key in pairs(order) do
    local item = merged[key]
    local icon = "[item=" .. item.name .. "]"
    parts[#parts + 1] = icon .. (item.count > 1 and ("×" .. S.count_text(item.count)) or "") .. " "
  end
  if #parts == 1 then return { "iosys-gui.no-rods" } end
  return parts
end
function KD.gui_building_tip() return nil end
function KD.gui_platform_add(acc, b, status, ui)
  acc.count = (acc.count or 0) + 1
  acc.ready = (acc.ready or 0) + (status == "ready" and 1 or 0)
  acc.rods = acc.rods or {}
  for _, item in pairs((ui.rod_list or K.rod_list)(b)) do
    if S.AMMO[item.name] then acc.rods[item.name] = (acc.rods[item.name] or 0) + item.count end
  end
  if ui.with_hub and not ui.platform.hub_counted then
    ui.platform.hub_counted = true
    for _, item in pairs(ui.hub_contents(b.entity.surface)) do
      if S.AMMO[item.name] then acc.rods[item.name] = (acc.rods[item.name] or 0) + item.count end
    end
  end
end

-- Designator HUD camera: bombarders with the chosen rod (amount: rods of that kind loaded)
function KD.camera_key(st) return KD.shot(st) end
function KD.camera_add(force, planet, st, add)
  local ammo = KD.shot(st)
  for _, b in pairs(R.bombarders_in_orbit(force, planet)) do
    local n = 0
    for _, c in pairs(K.contents(b)[ammo] or {}) do n = n + c end
    add(b.entity, K.status(b, ammo) == "ready", n)
  end
end

return K
