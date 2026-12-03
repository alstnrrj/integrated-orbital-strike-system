-- Automatic strikes of the orbital planet gazer (research "orbital auto intercept").
--
-- Like the vanilla artillery: for each planet (gazer tab) a weapon and what it fires can be chosen
-- for the enemies that stay where they are (nests and turrets of every kind, the worms among
-- them); it then fires at them by itself. It looks where the radars and the gazer show the
-- ground: the live range of the force's working radars on the ground, each chunk those radars
-- scan further away (at that moment), and the zones of continuous coverage that are on. (Not
-- what the gazer's exploration coverage lights, and not what a character sees.)
-- A gazer has to work in that planet's orbit. Only weapons that are ready fire; nothing waits in
-- the queue, so the players' own orders always go first. A target is left alone for a while
-- after it was fired at, and targets near our own entities are never fired at.
-- Moving enemies and demolishers are fired at by the predicted strikes, a research of their own
-- (scripts/gazer_predict.lua); the choice is kept here for each kind of target (KINDS below).
--
-- The one-off version, the integrated strike (exploration coverage, shift + right drag): lights the
-- area and fires once at what is there, with what was chosen for each kind of target on that planet
-- (by default rods at nests and worms, bolts at the moving enemies).
local S = require("shared")
local U = require("scripts.util")
local W = require("scripts.weapons")
local O = require("scripts.orders")
local G = require("scripts.gazer")
local Z = require("scripts.gazer_zones")
local AC = require("scripts.achievements")
local FX = require("scripts.fx")

local A = {}
local C = S.GAZER_AUTO

-- The kinds of target a weapon can be chosen for: what stays where it is, and (after the orbital
-- predictive strike research) the moving enemies and the demolishers, which are fired at where
-- they will be.
A.KINDS = { "static", "moving", "demolisher" }
A.PREDICTED = { moving = true, demolisher = true }

-- The kinds the force can choose for now.
function A.kinds(force)
  if U.researched(force, S.TECH_PREDICT) then return A.KINDS end
  return { "static" }
end

function A.init()
  -- pick: "force:planet" -> { [kind] = { weapon, shot } }; scan: "force:planet" -> { chunks, at, built };
  -- marks: unit number -> tick until which it is left alone
  storage.gazer_auto = storage.gazer_auto or { pick = {}, scan = {}, marks = {} }
  local auto = storage.gazer_auto
  auto.pick = auto.pick or {}
  -- before the choice of weapon there was only on or off, and it fired rods
  for k in pairs(auto.on or {}) do
    local fi = tonumber(k:match("^(%d+):"))
    local force = fi and game.forces[fi]
    local rod = S.AMMO_ORDER[(force and U.researched(force, S.TECH_TUNGSTEN)) and 2 or 1]
    auto.pick[k] = auto.pick[k] or { static = { weapon = "kinetic", shot = rod } }
  end
  auto.on = nil
end

function A.researched(force) return U.researched(force, S.TECH_AUTO) end

-- A strike is taken note of (and, for the players who turned the chat on, told of), once for
-- each block of TELL_CHUNKS x TELL_CHUNKS chunks and each kind of shot, until the strikes there
-- have ended. (An alert on every target piled up as one long list.) A block quiet for TELL_TICKS
-- is forgotten.
local TELL_CHUNKS = 2
local TELL_TICKS = 30 * 60
-- What the automatic and the predicted strikes are doing is shown, not told: the status window
-- says where each kind is striking and how many shots that took (A.progress), and the map shows
-- where. The chat is off unless a player turns it on ("iosys-chat-automatic"); then the starts
-- within TELL_WAIT are told of in one line for each kind, and so are the ends.
local DONE_TICKS = 10 * 60 -- (for what an earlier build left in the save without its landing time)
-- The strikes into a block have ended DONE_AFTER ticks after its last shot has landed (a rod falls
-- for up to ten seconds, a bolt for three: the end is not told of before the shot is down).
local DONE_AFTER = 180
local TELL_WAIT = 120
local CHAT = "iosys-chat-automatic"
local function tell_players(force, surface, msg)
  for _, p in pairs(force.players) do
    if p.connected and p.surface == surface and U.player_setting(p, CHAT, false) then
      p.print(msg, { skip = defines.print_skip.never })
    end
  end
end

-- A mark on the map where the automatic strikes at static enemies are at work, for the players
-- who do not see the outlines of the shots there (their impact warning is not set to "all").
local function map_mark(force, surface, at)
  local sees = {}
  for _, p in ipairs(FX.warning_players(force, "enemy", "kinetic")) do sees[p.index] = true end
  local others = {}
  for _, p in pairs(force.connected_players) do
    if not sees[p.index] then others[#others + 1] = p end
  end
  if #others == 0 then return nil end
  return rendering.draw_sprite({
    sprite = "iosys-gui-button", target = { x = at.x, y = at.y }, surface = surface, players = others,
    render_mode = "chart", x_scale = 10, y_scale = 10,
  })
end

-- storage.gazer_auto.told["force:surface:block x:block y"] = { tick (of the last shot into the
-- block), force_index, surface_index, shots = { ["kind|weapon|shot"] = { n, kind, name (the
-- weapon's, as the alert names it), at (where its first shot went) } }, mark (the map mark) }.
-- (Before the count it was the tick alone.)
-- storage.gazer_auto.tell_queue["force:surface:kind|weapon|shot"] = { tick, places, kind, name,
-- at, force_index, surface_index }: the starts waiting to be told of together.
function A.tell(force, surface, order, target, kind)
  local auto = storage.gazer_auto
  auto.told = auto.told or {}
  local size = 32 * TELL_CHUNKS
  local key = force.index .. ":" .. surface.index .. ":" .. math.floor(target.x / size) .. ":" .. math.floor(target.y / size)
  local now = game.tick
  local rec = auto.told[key]
  if type(rec) ~= "table" then rec = { tick = type(rec) == "number" and rec or nil, shots = {} } end
  auto.told[key] = rec
  rec.tick = now
  -- when its last shot lands: as the shot itself says (one that follows its enemy), else by the
  -- weapon's longest fall
  local def = W.get(order.weapon)
  local lands = target.follow and target.follow.land_tick
    or (now + (def.land_ticks and def.land_ticks(order.ammo or order.color) or 0))
  rec.done_at = math.max(rec.done_at or 0, lands + DONE_AFTER)
  rec.force_index, rec.surface_index = force.index, surface.index
  kind = kind or "static"
  local name = W.get(order.weapon).alert_name(order)
  -- the shot is counted: for the status window, and for the line that comes when the strikes there have ended
  local sk = kind .. "|" .. order.weapon .. "|" .. tostring(order.ammo or order.color or "")
  local shots = rec.shots[sk]
  local begins = shots == nil
  if not shots then
    -- (beam: a beam at work there, told of every second while it is; it has no shots to count)
    shots = { n = 0, kind = kind, name = name, at = { x = target.x, y = target.y }, beam = order.beam or nil }
    rec.shots[sk] = shots
  end
  shots.n = shots.n + (order.beam and 0 or 1)
  if kind == "static" and not order.beam and not (rec.mark and rec.mark.valid) then rec.mark = map_mark(force, surface, target) end
  -- (a start is the first shot of its kind into a block where none is counted: so every start has
  -- its end, told of once the block has been quiet for DONE_TICKS, and every end its start)
  if not begins then return end
  -- a start: told of together with the others of its kind that begin within TELL_WAIT
  auto.tell_queue = auto.tell_queue or {}
  local qk = force.index .. ":" .. surface.index .. ":" .. sk
  local q = auto.tell_queue[qk]
  if not q then
    q = { tick = now, places = 0, kind = kind, name = name, at = { x = target.x, y = target.y }, force_index = force.index, surface_index = surface.index }
    auto.tell_queue[qk] = q
  end
  q.places = q.places + 1
end

local function sorted(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys) -- (the same order of lines for everyone)
  return keys
end

-- Every pass (from A.tick): the starts that have waited TELL_WAIT are told of, one line for each kind.
function A.tell_starts(tick)
  local queue = storage.gazer_auto.tell_queue
  if not (queue and next(queue)) then return end
  for _, qk in ipairs(sorted(queue)) do
    local q = queue[qk]
    if tick - q.tick >= TELL_WAIT then
      queue[qk] = nil
      local force, surface = game.forces[q.force_index], game.surfaces[q.surface_index]
      if force and surface then
        local line = (A.PREDICTED[q.kind] and "iosys-msg.predict-chat" or "iosys-msg.auto-chat") .. (q.places > 1 and "-many" or "")
        local kind = { "iosys-gui.auto-kind-" .. q.kind }
        if q.places > 1 then
          tell_players(force, surface, { line, kind, q.name, q.places, U.gps(q.at, surface) })
        else
          tell_players(force, surface, { line, kind, q.name, U.gps(q.at, surface) })
        end
      end
    end
  end
end

-- Every second (from A.tick): a block whose last shot landed DONE_AFTER ticks ago has ended (its count and
-- its map mark go); the ends of this second are told of in one line for each kind, with the shots
-- they took; and the blocks long quiet are forgotten.
function A.tell_done(tick)
  local told = storage.gazer_auto.told
  if not (told and next(told)) then return end
  local ends = {} -- "force:surface:kind|weapon|shot" -> { n, places, kind, name, at, force_index, surface_index }
  for _, k in ipairs(sorted(told)) do
    local rec = told[k]
    if type(rec) ~= "table" then
      if tick - rec >= TELL_TICKS then told[k] = nil end
    else
      local quiet = tick - (rec.tick or 0)
      local ended = rec.done_at and tick >= rec.done_at or (not rec.done_at and quiet >= DONE_TICKS)
      if ended and next(rec.shots) then
        for _, sk in ipairs(sorted(rec.shots)) do
          local s = rec.shots[sk]
          local ek = rec.force_index .. ":" .. rec.surface_index .. ":" .. sk
          local e = ends[ek]
          if not e then
            e = { n = 0, places = 0, kind = s.kind, name = s.name, at = s.at, force_index = rec.force_index, surface_index = rec.surface_index, beam = s.beam }
            ends[ek] = e
          end
          e.n, e.places = e.n + s.n, e.places + 1
        end
        rec.shots = {}
        if rec.mark then
          if rec.mark.valid then rec.mark.destroy() end
          rec.mark = nil
        end
      end
      if quiet >= TELL_TICKS and not next(rec.shots) then told[k] = nil end
    end
  end
  for _, ek in ipairs(sorted(ends)) do
    local e = ends[ek]
    local force, surface = game.forces[e.force_index], game.surfaces[e.surface_index]
    if force and surface then
      local line = (A.PREDICTED[e.kind] and "iosys-msg.predict-done" or "iosys-msg.auto-done") .. (e.places > 1 and "-many" or "")
      local kind = { "iosys-gui.auto-kind-" .. e.kind }
      if e.beam then
        -- (a beam: no shots to tell of)
        if e.places > 1 then
          tell_players(force, surface, { "iosys-msg.auto-beam-done-many", kind, e.name, e.places, U.gps(e.at, surface) })
        else
          tell_players(force, surface, { "iosys-msg.auto-beam-done", kind, e.name, U.gps(e.at, surface) })
        end
      elseif e.places > 1 then
        tell_players(force, surface, { line, kind, e.name, e.n, e.places, U.gps(e.at, surface) })
      else
        tell_players(force, surface, { line, kind, e.name, e.n, U.gps(e.at, surface) })
      end
    end
  end
end

-- What the strikes of a force on a surface are doing now, for the status window: kind ->
-- { places (blocks being struck), shots (fired there since they began) }.
function A.progress(force, surface)
  local out = {}
  local told = storage.gazer_auto.told
  if not (told and surface) then return out end
  local prefix = force.index .. ":" .. surface.index .. ":"
  for k, rec in pairs(told) do
    if type(rec) == "table" and k:sub(1, #prefix) == prefix then
      for _, s in pairs(rec.shots) do
        -- (a beam's are shown by its own line: scripts/beam_auto.lua)
        if not s.beam then
          local p = out[s.kind]
          if not p then p = { places = 0, shots = 0 }; out[s.kind] = p end
          p.places, p.shots = p.places + 1, p.shots + s.n
        end
      end
    end
  end
  return out
end

local function weapon_there(weapon)
  for _, w in ipairs(S.WEAPONS) do if w == weapon then return true end end
  return false
end

-- The ammo the automatic strikes leave, for each weapon that counts it (the rods and the bolts;
-- the beam's photons are scripts/beam_auto.lua's): a part 0..1, one for the whole force, on every
-- planet (0: all of it may be fired; nothing set: S.AUTO_RESERVE).
--   storage.gazer_auto.keep[force index] = { [weapon] = part }
function A.reserve(force, weapon)
  local keep = storage.gazer_auto and storage.gazer_auto.keep
  local own = keep and keep[force.index]
  local v = own and own[weapon]
  if v == nil then return S.AUTO_RESERVE end
  return v
end

function A.set_reserve(force, weapon, part)
  local auto = storage.gazer_auto
  auto.keep = auto.keep or {}
  auto.keep[force.index] = auto.keep[force.index] or {}
  auto.keep[force.index][weapon] = part -- (0 kept too: else it would be the default again)
end

-- Whether the automatic strikes keep clear of the force's own buildings: a tick box in the auto
-- strike settings, one for the whole force, on every planet; on unless turned off. (Integrated
-- strikes always keep clear: A.strike_targets below.)
--   storage.gazer_auto.own_off[force index] = true when off
function A.avoids_own(force)
  local off = storage.gazer_auto and storage.gazer_auto.own_off
  return not (off and off[force.index])
end

function A.set_avoids_own(force, on)
  local auto = storage.gazer_auto
  auto.own_off = auto.own_off or {}
  auto.own_off[force.index] = (not on) or nil
end

-- The check for our own buildings within r that the automatic strikes use: none when turned off.
local function never() return false end
function A.own_checker(surface, force, r)
  if not A.avoids_own(force) then return never end
  return O.own_checker(surface, force, r)
end

-- Whether a static enemy on the roll is too near our own buildings: kept with the roll for
-- OWN_KEEP ticks (it does not move, and the automatic and predicted strikes ask about the same
-- ones again and again); asked again sooner when the reach r is another (another weapon chosen).
-- (A building put up next to a nest shows within OWN_KEEP ticks: about as long as a shot takes to
-- come down, so no more is hit than before.)
local OWN_KEEP = 600
function A.static_near_own(roll, unit, p, near_own, r, tick)
  if near_own == never then return false end
  if not (roll and unit) then return near_own(p) end
  local own = roll.own
  if not own then own = {}; roll.own = own end
  local c = own[unit]
  if c and c.r == r and tick - c.t < OWN_KEEP then return c.near end
  local near = near_own(p) and true or false
  own[unit] = { t = tick, r = r, near = near }
  return near
end

-- How many shots the automatic strikes may fire now with a weapon: its ready ones but the ammo
-- they leave (A.reserve).
-- (Counting them means looking into every weapon building over the planet, and the passes ask
-- often: a count is kept READY_KEEP ticks, less what the automatic strikes fire meanwhile, A.spent.
-- Ammo put in, power back, a cooldown over or a platform come shows that much later; a player's
-- own shots too -- the strikes then fire what is really ready, never more.)
--   storage.gazer_auto.ready["force:planet"] = { [weapon .. ":" .. shot .. ":" .. part] = { n, t } }
local READY_KEEP = 30
A.READY_KEEP = READY_KEEP
function A.auto_ready(force, planet, weapon, shot)
  local def = W.get(weapon)
  local part = def.auto_ready and A.reserve(force, weapon) or 0
  local auto = storage.gazer_auto
  local fk = force.index .. ":" .. planet
  local key = weapon .. ":" .. tostring(shot) .. ":" .. part
  local tick = game.tick
  local kept = auto and auto.ready and auto.ready[fk] and auto.ready[fk][key]
  if kept and tick - kept.t < READY_KEEP then return kept.n end
  local n
  if def.auto_ready then n = def.auto_ready(force, planet, shot, part) else n = O.ready_count(force, planet, weapon, shot) end
  if auto then
    auto.ready = auto.ready or {}
    local per = auto.ready[fk]
    if not per then per = {}; auto.ready[fk] = per end
    per[key] = { n = n, t = tick }
  end
  return n
end

-- The automatic strikes fired n shots of a weapon over a planet: the counts kept for it go down
-- by that many (whatever the shot: one building fires one).
function A.spent(force, planet, weapon, n)
  local per = n and n > 0 and storage.gazer_auto and storage.gazer_auto.ready
  per = per and per[force.index .. ":" .. planet]
  if not per then return end
  local head = weapon .. ":"
  for key, c in pairs(per) do
    if key:sub(1, #head) == head then c.n = math.max(0, c.n - n) end
  end
end

-- Whether the predictive strike research is done and a predictor of the force works
-- (A.predictor_works is set by scripts/gazer_predict.lua).
function A.predictor_ready(force)
  return A.predictor_works ~= nil and A.predictor_works(force) == true
end

-- What is chosen for a kind there but cannot be used now for want of a predictor at work (the
-- beam): the weapon's name, else nil. which: "auto" (the automatic strikes) or "strike".
function A.waits_for_predictor(force, planet, kind, which)
  local auto = storage.gazer_auto
  local recs
  if which == "strike" then recs = auto.strike else recs = auto.pick end
  local rec = recs and recs[force.index .. ":" .. planet]
  local c = rec and rec[kind]
  if not (c and c.weapon) then return nil end
  local def = W.get(c.weapon)
  if def and def.needs_predictor and weapon_there(c.weapon) and not A.predictor_ready(force) then return c.weapon end
  return nil
end

-- What can be chosen: every shot of every weapon the force may use, as { weapon, shot, caption }.
function A.options(force)
  local list = {}
  for _, weapon in ipairs(S.WEAPONS) do
    local def = W.get(weapon)
    -- (a weapon that follows its enemies itself, the beam: only with a predictor at work)
    if def.auto_shots and (not def.needs_predictor or A.predictor_ready(force)) then
      for _, o in ipairs(def.auto_shots(force)) do
        list[#list + 1] = { weapon = weapon, shot = o.shot, caption = o.caption }
      end
    end
  end
  return list
end

-- What can be chosen for a kind: every shot for what stays where it is; for moving enemies only
-- the weapons that land fast enough, for demolishers the ones that may be used against them.
function A.kind_options(force, kind)
  if kind == "static" then return A.options(force) end
  local list = {}
  for _, o in ipairs(A.options(force)) do
    local def = W.get(o.weapon)
    if (kind == "moving" and def.hits_moving) or (kind == "demolisher" and def.hits_demolisher) then list[#list + 1] = o end
  end
  return list
end

-- The choice for a kind of target on a planet ({ weapon, shot, caption }), or nil when it is off
-- or what was chosen cannot be used any more.
function A.choice(force, planet, kind)
  local pick = storage.gazer_auto.pick[force.index .. ":" .. planet]
  local c = pick and pick[kind]
  if not c then return nil end
  if A.PREDICTED[kind] and not U.researched(force, S.TECH_PREDICT) then return nil end
  for _, o in ipairs(A.kind_options(force, kind)) do
    if o.weapon == c.weapon and o.shot == c.shot then return o end
  end
  return nil
end

-- Chooses (weapon nil: off).
function A.choose(force, planet, kind, weapon, shot)
  local auto = storage.gazer_auto
  local k = force.index .. ":" .. planet
  local pick = auto.pick[k] or {}
  pick[kind] = weapon and { weapon = weapon, shot = shot } or nil
  auto.pick[k] = next(pick) and pick or nil
  auto.scan[k] = nil
  -- (the roll of static enemies is kept only while a weapon is chosen for some kind of target)
  if not auto.pick[k] and auto.roll then auto.roll[k] = nil end
  if auto.far then auto.far[k] = nil end
end

function A.is_on(force, planet) return storage.gazer_auto.pick[force.index .. ":" .. planet] ~= nil end

------------------------------------------------------------------------------------------------
-- What the integrated strike (exploration coverage, shift + right drag) fires at each kind of
-- target, chosen for each planet in the same window. storage.gazer_auto.strike: "force:planet" ->
-- { [kind] = { weapon, shot } or false (off) }; nothing stored = the default below.
------------------------------------------------------------------------------------------------
A.STRIKE_KINDS = { "static", "moving", "demolisher" }

-- What can be chosen for a kind: as for the automatic strikes (every shot for what stays where it
-- is, the weapons that land fast enough for moving enemies, the ones for demolishers).
-- (The beam too: what it is chosen for is handed to a hunt of its own, see strike below.)
function A.strike_options(force, kind)
  return A.kind_options(force, kind)
end

-- The default: the best rod for what stays where it is, the plain bolt for what moves; else the
-- first that can be chosen.
local function strike_default(force, kind)
  local options = A.strike_options(force, kind)
  local want = kind == "static" and { weapon = "kinetic", shot = S.AMMO_ORDER[U.researched(force, S.TECH_TUNGSTEN) and 2 or 1] }
    or { weapon = "thunder", shot = "blue" }
  for _, o in ipairs(options) do
    if o.weapon == want.weapon and o.shot == want.shot then return o end
  end
  return options[1]
end

-- The choice for a kind on a planet ({ weapon, shot, caption }), and whether it was turned off
-- (nil, true) as against nothing there to choose (nil, false).
function A.strike_choice(force, planet, kind)
  local rec = storage.gazer_auto.strike and storage.gazer_auto.strike[force.index .. ":" .. planet]
  local c = rec and rec[kind]
  if c == false then return nil, true end
  if c then
    for _, o in ipairs(A.strike_options(force, kind)) do
      if o.weapon == c.weapon and o.shot == c.shot then return o, false end
    end
    -- (the beam chosen, and no predictor at work now: nothing fires at that kind, and the strike
    -- says so -- not the default weapon in its place)
    if A.waits_for_predictor(force, planet, kind, "strike") then return nil, false end
  end
  -- (demolishers are left alone until something is chosen for them: dragging over one by mistake
  -- should not wake it)
  if kind == "demolisher" then return nil, true end
  return strike_default(force, kind), false
end

-- Chooses for the integrated strike (weapon nil: off).
function A.strike_choose(force, planet, kind, weapon, shot)
  local auto = storage.gazer_auto
  auto.strike = auto.strike or {}
  local k = force.index .. ":" .. planet
  local rec = auto.strike[k] or {}
  rec[kind] = weapon and { weapon = weapon, shot = shot } or false
  auto.strike[k] = rec
end

------------------------------------------------------------------------------------------------
-- The weapon
------------------------------------------------------------------------------------------------
-- The rod of the one-off strike: tungsten when it is researched and a bombarder has one ready, else carbon
-- steel; nil and 0 when no bombarder is ready. Returns the rod and how many can fire now.
function A.rod(force, planet)
  if not (weapon_there("kinetic") and U.researched(force, S.TECH_KINETIC)) then return nil, 0 end
  for i = #S.AMMO_ORDER, 1, -1 do
    local ammo = S.AMMO_ORDER[i]
    if i == 1 or U.researched(force, S.TECH_TUNGSTEN) then
      local n = O.ready_count(force, planet, "kinetic", ammo)
      if n > 0 then return ammo, n end
    end
  end
  return nil, 0
end

------------------------------------------------------------------------------------------------
-- Where it looks
------------------------------------------------------------------------------------------------
-- The chunks of the surface the force keeps in sight all the time, as a list of { x, y } in a
-- fixed order: the live range of its working radars and its zones that are on.
-- The radars are asked for by name, all but the gazer's hidden one: a zone of a thousand chunks
-- has as many of those, and fetching them only to skip them took most of the time.
local ground_radars -- the names, made once when first needed
local function radar_names()
  if not ground_radars then
    ground_radars = {}
    for name in pairs(prototypes.get_entity_filtered({ { filter = "type", type = "radar" } })) do
      if name ~= S.GAZER_MARKER then ground_radars[#ground_radars + 1] = name end
    end
  end
  return ground_radars
end

-- The surface's radars of the force (not the gazer's hidden ones), with the chunk each stands in and
-- its range. Kept: one built or gone is put on or taken off at once (A.radar_built, A.radar_gone),
-- one gone without a word is taken off when met, and they are looked for again only every
-- RADAR_RESCAN ticks (in case another mod made or removed one without telling, or one changed hands).
local RADAR_RESCAN = 18000 -- 5 minutes
local function radar_record(r)
  return { entity = r, unit = r.unit_number or 0, rad = r.prototype.get_max_distance_of_nearby_sector_revealed(r.quality) or 0,
    cx = math.floor(r.position.x / 32), cy = math.floor(r.position.y / 32) }
end

local function radars_of(cache, force, surface, tick)
  local kept = cache.radars
  if kept and tick < (cache.scan or 0) + RADAR_RESCAN then
    for i = #kept, 1, -1 do
      if not kept[i].entity.valid then kept[i] = kept[#kept]; kept[#kept] = nil end
    end
    return kept
  end
  local names = radar_names()
  local list = {}
  for _, r in pairs(#names > 0 and surface.find_entities_filtered({ type = "radar", name = names, force = force }) or {}) do
    list[#list + 1] = radar_record(r)
  end
  cache.radars, cache.scan = list, tick
  return list
end

-- The kept radars of the surface the radar is on, for its force (nil when none are kept yet).
local function kept_radars(entity)
  local all = storage.ground_sight
  if not (all and entity.valid) or entity.name == S.GAZER_MARKER then return nil end
  local cache = all[entity.force.index .. ":" .. entity.surface.index]
  return cache and cache.radars
end

-- A radar built (from control.lua): on the list at once.
function A.radar_built(entity)
  local list = kept_radars(entity)
  if not list then return end
  local unit = entity.unit_number
  for _, r in ipairs(list) do
    if r.unit == unit then return end
  end
  list[#list + 1] = radar_record(entity)
end

-- A radar mined or destroyed (from control.lua): off the list at once.
function A.radar_gone(entity)
  local list = kept_radars(entity)
  if not list then return end
  local unit = entity.unit_number
  for i = #list, 1, -1 do
    if list[i].unit == unit then list[i] = list[#list]; list[#list] = nil; return end
  end
end

-- What is in sight is kept as a count for each chunk: how many radars with power and zones that are
-- on cover it. When a radar gets or loses power, is built or goes, only its own chunks are counted
-- up or down; when the zones change, only theirs. (Made again from nothing every SIGHT_RECOUNT
-- ticks, in case a count went astray.) Both the automatic and the predicted strikes ask for it
-- (each every 10 seconds) and share the same tables.
-- storage.ground_sight["force:surface"] = { radars, scan (radars_of), on = { [unit] = the
-- radar as counted }, zrec, zver, zkeys (the zone chunks counted), count = { [key] = n },
-- set = { [key] = chunk }, list = { chunk, ... } (no fixed order), at = { [key] = its place in list },
-- log = { chunk, ... } (what came into sight, oldest first), log_base (how many were dropped off
-- the front of log), full (when it was last made from nothing) }
local SIGHT_RECOUNT = 18000 -- 5 minutes
local LOG_KEEP = 2048

local function sight_add(cache, k, x, y)
  local n = cache.count[k]
  if n then cache.count[k] = n + 1; return end
  cache.count[k] = 1
  local c = { x = x, y = y, k = k }
  local list = cache.list
  list[#list + 1] = c
  cache.at[k], cache.set[k] = #list, c
  cache.log[#cache.log + 1] = c
end

local function sight_drop(cache, k)
  local n = cache.count[k]
  if not n then return end
  if n > 1 then cache.count[k] = n - 1; return end
  cache.count[k] = nil
  local list, at = cache.list, cache.at
  local i, last = at[k], list[#list]
  list[i] = last
  at[last.k] = i
  list[#list] = nil
  at[k], cache.set[k] = nil, nil
end

local function radar_chunks(cache, r, f)
  local key = G.chunk_key
  local rad, cx, cy = r.rad, r.cx, r.cy
  for x = cx - rad, cx + rad do
    for y = cy - rad, cy + rad do f(cache, key(x, y), x, y) end
  end
end

-- The zone chunks that are on, as { key, x, y } in the order they are met.
local function zone_chunks(zrec)
  local out = {}
  if zrec then
    for k, c in pairs(zrec.chunks) do
      if not zrec.zones[c.zone].off then out[#out + 1] = { k, c.x, c.y } end
    end
  end
  return out
end

-- Made again from nothing, keeping the same tables: what is no longer covered leaves, what came
-- into sight goes on the log.
local function sight_recount(cache, on, zkeys)
  local count, order = {}, {}
  local function note(_, k, x, y)
    local n = count[k]
    if n then count[k] = n + 1 else count[k] = 1; order[#order + 1] = { k, x, y } end
  end
  for _, r in ipairs(on) do radar_chunks(nil, r, note) end
  for _, z in ipairs(zkeys) do note(nil, z[1], z[2], z[3]) end
  local list = cache.list
  for i = #list, 1, -1 do
    local k = list[i].k
    if not count[k] then cache.count[k] = 1; sight_drop(cache, k) end
  end
  for _, o in ipairs(order) do
    if not cache.set[o[1]] then cache.count[o[1]] = nil; sight_add(cache, o[1], o[2], o[3]) end
  end
  cache.count = count
end

function A.sight(force, surface)
  storage.ground_sight = storage.ground_sight or {}
  local ck = force.index .. ":" .. surface.index
  local cache = storage.ground_sight[ck]
  -- (one an older build left in another shape is made anew)
  if not (cache and cache.count and cache.set and cache.log) then
    cache = { on = {}, count = {}, set = {}, list = {}, at = {}, zkeys = {}, log = {}, log_base = 0 }
    storage.ground_sight[ck] = cache
  end
  local tick = game.tick
  -- (what came into sight before this call has been read by now: the automatic strikes are the
  -- only ones reading it, once for each call)
  if #cache.log > LOG_KEEP then
    cache.log_base = cache.log_base + #cache.log
    cache.log = {}
  end
  local radars = radars_of(cache, force, surface, tick)
  local on, now = {}, {}
  for _, r in ipairs(radars) do
    local e = r.entity
    if e.energy > 0 and e.status ~= defines.entity_status.no_power then
      on[#on + 1] = r
      now[r.unit] = r
    end
  end
  local zrec = Z.get(force, surface)
  local zver = zrec and zrec.version or 0
  local zones_changed = cache.zrec ~= zrec or cache.zver ~= zver
  if not cache.full or tick >= cache.full + SIGHT_RECOUNT then
    local zkeys = zone_chunks(zrec)
    sight_recount(cache, on, zkeys)
    cache.on, cache.zkeys, cache.full = now, zkeys, tick
  else
    -- the radars that lost power or went first, then those that got it or came
    local old = cache.on
    for unit, r in pairs(old) do
      if not now[unit] then radar_chunks(cache, r, sight_drop); old[unit] = nil end
    end
    for _, r in ipairs(on) do
      if not old[r.unit] then radar_chunks(cache, r, sight_add); old[r.unit] = r end
    end
    if zones_changed then
      for _, z in ipairs(cache.zkeys) do sight_drop(cache, z[1]) end
      local zkeys = zone_chunks(zrec)
      for _, z in ipairs(zkeys) do sight_add(cache, z[1], z[2], z[3]) end
      cache.zkeys = zkeys
    end
  end
  cache.zrec, cache.zver = zrec, zver
  return cache
end

-- The chunks of the surface the force keeps in sight all the time, as a list of { x, y, k }.
function A.chunks_in_sight(force, surface)
  return A.sight(force, surface).list
end

-- A surface that is gone takes what was in sight there with it.
function A.forget_surface(index)
  local all = storage.ground_sight
  if not all then return end
  local tail = ":" .. index
  for k in pairs(all) do
    if k:sub(-#tail) == tail then all[k] = nil end
  end
end

------------------------------------------------------------------------------------------------
-- Looking and firing
------------------------------------------------------------------------------------------------
local function chunk_area(c) return { { c.x * 32, c.y * 32 }, { c.x * 32 + 32, c.y * 32 + 32 } } end

local function forget_old_marks(tick)
  local marks = storage.gazer_auto.marks
  for unit, until_tick in pairs(marks) do
    if tick >= until_tick then marks[unit] = nil end
  end
end

-- Enemy nests and turrets in an area that may be fired at now: { x, y, unit } each.
-- near_own: says whether a position is too near our own entities.
local found = {} -- unit number -> the entity, for the alert of the shot (only between a look and its shot)
local function structures(surface, force, area, near_own, out)
  local marks = storage.gazer_auto.marks
  for _, e in pairs(surface.find_entities_filtered({ area = area, type = C.types })) do
    if e.valid and force.is_enemy(e.force) and not marks[e.unit_number] then
      local p = e.position
      if not near_own(p) then
        out[#out + 1] = { x = p.x, y = p.y, unit = e.unit_number }
        found[e.unit_number] = e
      end
    end
  end
  return out
end

-- One shot for several: the target and the other static enemies around it that fit, with it,
-- within the distance the shot does its full damage at (a rod's core). The shot is aimed at
-- their middle. (Near our own entities the aim stays on the target itself, which is clear of them.)
-- near: the others around the target, as { x, y, d (how far from the target), unit (a number to
-- order them by) }.
local function aim_for(reach, t, near, near_own)
  local aim = { x = t.x, y = t.y, unit = t.unit }
  if reach <= 0 or #near == 0 then return aim end
  table.sort(near, function(a, b)
    if a.d ~= b.d then return a.d < b.d end
    return a.unit < b.unit
  end)
  local members = { { x = t.x, y = t.y } }
  local cx, cy = t.x, t.y
  for _, m in ipairs(near) do
    local n = #members
    local c = { x = (cx * n + m.x) / (n + 1), y = (cy * n + m.y) / (n + 1) }
    local fits = U.distance(m, c) <= reach
    for _, o in ipairs(members) do
      if U.distance(o, c) > reach then fits = false; break end
    end
    if fits then
      members[n + 1] = m
      cx, cy = c.x, c.y
    end
  end
  if #members > 1 and not near_own({ x = cx, y = cy }) then aim.x, aim.y = cx, cy end
  return aim
end

-- The same for an automatic strike: the others are the static enemies on the ground around the
-- target that are not left alone already.
local function gather(surface, force, choice, t, near_own)
  local def = W.get(choice.weapon)
  local reach = def.kill_radius and def.kill_radius(choice.shot) or 0
  if reach <= 0 then return { x = t.x, y = t.y, unit = t.unit } end
  local marks = storage.gazer_auto.marks
  local near = {}
  for _, e in pairs(surface.find_entities_filtered({ position = { x = t.x, y = t.y }, radius = reach * 2, type = C.types })) do
    if e.valid and e.unit_number ~= t.unit and force.is_enemy(e.force) and not marks[e.unit_number] then
      local p = e.position
      local d = U.distance(p, t)
      if d <= reach * 2 then near[#near + 1] = { x = p.x, y = p.y, d = d, unit = e.unit_number } end
    end
  end
  return aim_for(reach, t, near, near_own)
end

-- After a shot at a place: every static enemy there that the shot will kill is left alone as
-- long as the one it was fired at (by what the weapon does at that distance, and the enemy's
-- health and resistance now).
local function mark_killed(surface, force, planet, choice, at, until_tick)
  local def = W.get(choice.weapon)
  if not def.damage_at then return end
  local radius = O.radius(choice.weapon, choice.shot)
  local marks = storage.gazer_auto.marks
  for _, e in pairs(surface.find_entities_filtered({ position = { x = at.x, y = at.y }, radius = radius, type = C.types })) do
    if e.valid and e.unit_number and e.health and force.is_enemy(e.force) then
      local d = U.distance(e.position, at)
      if d <= radius and W.through(def, force, planet, choice.shot, d, e.prototype) >= e.health then
        marks[e.unit_number] = until_tick
      end
    end
  end
end

-- The targets without those the chosen weapon cannot hurt at all, even where it lands (a bolt on a
-- nest that takes no electric damage: Rampant's by its default setting). Those are marked as if
-- fired at, so the roll goes on to the others.
local function drop_harmless(force, planet, choice, targets)
  local def = W.get(choice.weapon)
  if not def.damage_at then return targets end
  local marks, out = storage.gazer_auto.marks, {}
  local until_tick = game.tick + C.mark_ticks
  for _, t in ipairs(targets) do
    local e = found[t.unit]
    if e and e.valid and W.through(def, force, planet, choice.shot, 0, e.prototype) <= 0 then
      marks[t.unit] = until_tick
      found[t.unit] = nil
    else
      out[#out + 1] = t
    end
  end
  return out
end

-- Fires at the targets with the chosen weapon, as far as it is ready (never queued), and marks the
-- ones fired at. Returns how many were fired.
local function fire(force, surface, planet, choice, targets)
  if #targets == 0 then found = {}; return 0 end
  -- (quiet: a shot every moment would fill the chat and the map with its alerts)
  local order, fired = O.create(force, nil, surface, planet, choice.weapon, choice.shot, nil, targets, "enemy", true, true)
  if not order then found = {}; return 0 end
  A.spent(force, planet, choice.weapon, fired)
  local until_tick = game.tick + C.mark_ticks
  for i = 1, fired do
    local t = order.targets[i]
    if t and t.unit then storage.gazer_auto.marks[t.unit] = until_tick end
    if t then mark_killed(surface, force, planet, choice, t, until_tick) end
    -- instead: one line in the chat for each block of chunks it starts firing into
    if t then A.tell(force, surface, order, t) end
  end
  if fired > 0 then AC.auto_fired(force.index) end
  found = {}
  return fired
end

-- What is needed to fire at the static enemies of a planet now: the choice, how many can fire and
-- the check for our own entities; nil when it is off, not researched, without a working gazer in
-- orbit, or nothing is ready.
local function ready_to_fire(force, surface, planet)
  if not A.researched(force) then return nil end
  local choice = A.choice(force, planet, "static")
  if not choice or not weapon_there(choice.weapon) then return nil end
  -- (a beam takes its enemies off the roll itself and follows them: scripts/beam_auto.lua)
  if W.get(choice.weapon).kind == "beam" then return nil end
  if not G.system(force, planet) then return nil end
  local ready = A.auto_ready(force, planet, choice.weapon, choice.shot)
  if ready <= 0 then return nil end
  local r = O.radius(choice.weapon, choice.shot) + C.own_margin
  return choice, ready, A.own_checker(surface, force, r), r
end

-- Whether a planet keeps its roll of static enemies: a weapon is chosen there for any kind of
-- target (the predicted strikes use the roll too).
function A.keeps_roll(force, planet)
  for _, kind in ipairs(A.KINDS) do
    if A.choice(force, planet, kind) then return true end
  end
  return false
end

-- How many of the chosen weapon could fire at static enemies now (0 when none; nil when it is off).
function A.ready(force, planet)
  local choice = A.choice(force, planet, "static")
  if not choice then return nil end
  return A.auto_ready(force, planet, choice.weapon, choice.shot)
end

------------------------------------------------------------------------------------------------
-- The roll of static enemies in sight
------------------------------------------------------------------------------------------------
-- storage.gazer_auto.roll["force:planet"] = { force_index, surface_index, list = { { e, unit, x,
-- y, ck (its chunk's key) }, ... }, known = { [unit] = true }, at (the entry fired at last), chunks
-- and set (what is in sight, as last worked out), built (when), zver (the zones' version then),
-- todo = chunks that came into sight and are still to be looked at, sweep_at (the safety net),
-- by = { [chunk key] = { [unit] = entry } } (the same entries, by their chunk), nests = { [chunk
-- key] = { n (nests on the roll there), x, y, gone (the tick its last nest left the roll: kept a
-- while longer, see A.nest_chunks) } }, nver (counted up when the chunks there change) }
-- It is kept only while a weapon is chosen for static enemies on that planet.
local function roll_of(auto, k, force, surface)
  auto.roll = auto.roll or {}
  local roll = auto.roll[k]
  -- (what another build left there in another shape is made anew)
  if roll and not (roll.list and roll.known and roll.set and roll.todo and roll.by and roll.nests) then roll = nil end
  if not roll then
    roll = { force_index = force.index, surface_index = surface.index, list = {}, known = {}, at = 0,
      chunks = {}, set = {}, todo = {}, sweep_at = 0, by = {}, nests = {}, nver = 0 }
    auto.roll[k] = roll
  end
  return roll
end

-- Puts a static enemy on the roll.
local function enroll(roll, e, unit, p, ck)
  local entry = { e = e, unit = unit, x = p.x, y = p.y, ck = ck, nest = e.type == "unit-spawner" or nil }
  roll.known[unit] = true
  roll.list[#roll.list + 1] = entry
  local cell = roll.by[ck]
  if not cell then
    cell = {}
    roll.by[ck] = cell
  end
  cell[unit] = entry
  if entry.nest then
    local c = roll.nests[ck]
    if c then
      c.n = c.n + 1
      c.gone = nil
    else
      roll.nests[ck] = { n = 1, x = math.floor(p.x / 32), y = math.floor(p.y / 32) }
      roll.nver = roll.nver + 1
    end
  end
end

-- Takes an entry off what the roll keeps beside its list (the list is the caller's).
local function unroll(roll, entry)
  roll.known[entry.unit] = nil
  if roll.own then roll.own[entry.unit] = nil end
  local cell = roll.by[entry.ck]
  if cell then
    cell[entry.unit] = nil
    if not next(cell) then roll.by[entry.ck] = nil end
  end
  if entry.nest then
    local c = roll.nests[entry.ck]
    if c then
      c.n = c.n - 1
      -- (its chunk stays among the nests' chunks a while longer: what lived around it is still there)
      if c.n <= 0 then c.n, c.gone = 0, game.tick end
    end
  end
end

-- The roll of a planet ("force:planet"), for the predicted strikes: nil where there is none.
function A.roll_for(k)
  local rolls = storage.gazer_auto and storage.gazer_auto.roll
  local roll = rolls and rolls[k]
  return roll and roll.by and roll.nests and roll or nil
end

-- The chunks with a nest on the roll, in a fixed order, and those whose last nest left it no
-- longer than keep ticks ago (the others are forgotten here). Returns them as { x, y } and the tick
-- at which the next of them is to be forgotten (nil when none is).
function A.nest_chunks(roll, tick, keep)
  local keys = {}
  for ck, c in pairs(roll.nests) do
    if c.gone and tick - c.gone >= keep then
      roll.nests[ck] = nil
      roll.nver = roll.nver + 1
    else
      keys[#keys + 1] = ck
    end
  end
  table.sort(keys) -- (the same order for every player in multiplayer)
  local out, soonest = {}, nil
  for i, ck in ipairs(keys) do
    local c = roll.nests[ck]
    out[i] = { x = c.x, y = c.y }
    if c.gone and (not soonest or c.gone + keep < soonest) then soonest = c.gone + keep end
  end
  return out, soonest
end

-- Whether the automatic strikes at static enemies can fire on a planet at all (their weapon is
-- on, and a gazer works in the orbit): the predicted strikes wait for their shots only then.
function A.static_can_fire(force, planet)
  local choice = A.choice(force, planet, "static")
  return choice ~= nil and weapon_there(choice.weapon) and G.system(force, planet) ~= nil
end

-- The static enemies on the roll within reach of a place.
function A.statics_around(roll, x, y, reach)
  local out = {}
  local r2 = reach * reach
  for cx = math.floor((x - reach) / 32), math.floor((x + reach) / 32) do
    for cy = math.floor((y - reach) / 32), math.floor((y + reach) / 32) do
      local cell = roll.by[G.chunk_key(cx, cy)]
      if cell then
        for _, entry in pairs(cell) do
          local dx, dy = entry.x - x, entry.y - y
          if dx * dx + dy * dy <= r2 and entry.e.valid then out[#out + 1] = entry.e end
        end
      end
    end
  end
  return out
end

-- Looks at one chunk: the static enemies in it that are not on the roll yet are put on it.
local function look(roll, surface, force, c)
  for _, e in pairs(surface.find_entities_filtered({ area = chunk_area(c), type = C.types })) do
    local unit = e.valid and e.unit_number
    if unit and not roll.known[unit] and force.is_enemy(e.force) then
      local p = e.position
      enroll(roll, e, unit, p, G.chunk_key(math.floor(p.x / 32), math.floor(p.y / 32)))
    end
  end
end

-- What is in sight is worked out again when the zones changed, and every C.rebuild ticks (radars
-- built, gone or without power: the game does not tell of those). The roll shares the tables of
-- A.sight; the chunks that came into sight (its log) wait to be looked at; what is on the roll in
-- chunks that left it is taken off when its turn comes.
local function refresh_sight(roll, force, surface, tick)
  local rec = Z.get(force, surface)
  local zver = rec and rec.version or 0
  if roll.built and roll.zver == zver and tick - roll.built < C.rebuild then return end
  local sight = A.sight(force, surface)
  local todo, list, log = roll.todo, sight.list, sight.log
  if roll.set ~= sight.set then
    -- (the first time, or tables an older build left: what came into sight against what was there)
    local old = roll.set or {}
    for _, c in ipairs(list) do
      if not old[c.k] then todo[#todo + 1] = c end
    end
    roll.chunks, roll.set = list, sight.set
  elseif (roll.log_at or 0) < sight.log_base then
    -- (missed part of the log: everything in sight is looked at again)
    for _, c in ipairs(list) do todo[#todo + 1] = c end
  else
    for i = roll.log_at - sight.log_base + 1, #log do
      local c = log[i]
      if sight.set[c.k] then todo[#todo + 1] = c end
    end
  end
  roll.log_at = sight.log_base + #log
  roll.built, roll.zver = tick, zver
end

-- Every tick (from control.lua): the chunks that came into sight are looked at, a few at a time
-- (a large zone painted at once would stall the game otherwise).
function A.look_tick()
  local rolls = storage.gazer_auto.roll
  if not rolls then return end
  for _, roll in pairs(rolls) do
    local todo = roll.todo
    if todo and todo[1] then
      local force, surface = game.forces[roll.force_index], game.surfaces[roll.surface_index]
      if force and surface then
        for _ = 1, math.min(C.look_per_tick, #todo) do
          local c = todo[#todo]
          todo[#todo] = nil
          if roll.set[c.k] then look(roll, surface, force, c) end -- (still in sight)
        end
      else
        roll.todo = {}
      end
    end
  end
end

-- The enemy has built a nest or a worm (an expansion): on the roll at once, where it is in sight.
function A.on_base_built(event)
  local e = event.entity
  local rolls = storage.gazer_auto and storage.gazer_auto.roll
  if not (rolls and e and e.valid and e.unit_number) then return end
  local static = false
  for _, t in ipairs(C.types) do if e.type == t then static = true; break end end
  if not static then return end
  local p = e.position
  local ck = G.chunk_key(math.floor(p.x / 32), math.floor(p.y / 32))
  for _, roll in pairs(rolls) do
    if roll.surface_index == e.surface.index and roll.set and roll.set[ck] and not roll.known[e.unit_number] then
      local force = game.forces[roll.force_index]
      if force and force.is_enemy(e.force) then enroll(roll, e, e.unit_number, p, ck) end
    end
  end
end

-- The next targets off the roll: up to limit of them, looking through C.roll_tries entries at
-- most. What died or is out of sight now is taken off; what was fired at lately or stands near
-- our own entities is passed over and stays.
local function next_targets(roll, near_own, limit, own_r, tick)
  local list, marks = roll.list, storage.gazer_auto.marks
  local targets = {}
  local tries = math.min(#list, C.roll_tries)
  while tries > 0 and #targets < limit and #list > 0 do
    tries = tries - 1
    local n = #list
    if roll.at >= n then roll.at = 0 end
    roll.at = roll.at + 1
    local entry = list[roll.at]
    if not entry.e.valid or not roll.set[entry.ck] then
      -- (the last one takes its place, and is looked at next)
      unroll(roll, entry)
      list[roll.at] = list[n]
      list[n] = nil
      roll.at = roll.at - 1
    elseif not marks[entry.unit] and not A.static_near_own(roll, entry.unit, entry, near_own, own_r, tick) then
      targets[#targets + 1] = { x = entry.x, y = entry.y, unit = entry.unit }
      found[entry.unit] = entry.e
    end
  end
  return targets
end

-- The next entries off the roll for a weapon that takes its enemies itself (a beam): up to limit
-- of them, looking through tries entries at most, without those in skip (unit number -> true).
-- What died or is out of sight now is taken off, as above. (Near our own entities too: a hunting
-- beam hurts only enemies.)
function A.roll_take(roll, tries, limit, skip)
  local list, out, seen = roll.list, {}, {}
  tries = math.min(#list, tries)
  while tries > 0 and #out < limit and #list > 0 do
    tries = tries - 1
    local n = #list
    if roll.at >= n then roll.at = 0 end
    roll.at = roll.at + 1
    local entry = list[roll.at]
    if not entry.e.valid or not roll.set[entry.ck] then
      unroll(roll, entry)
      list[roll.at] = list[n]
      list[n] = nil
      roll.at = roll.at - 1
    elseif not seen[entry.unit] and not (skip and skip[entry.unit]) then
      seen[entry.unit] = true
      out[#out + 1] = entry
    end
  end
  return out
end

-- One pass for a planet: fires at most C.per_pass shots (so they fall one after the other, not
-- all at once). First the chunks a radar scanned far away, in the order they came; then the next
-- on the roll of static enemies in sight. Returns how many shots were fired.
function A.pass(force, planet, tick)
  local auto = storage.gazer_auto
  local k = force.index .. ":" .. planet
  local surface = game.planets[planet] and game.planets[planet].surface
  if not surface then return 0 end
  -- the roll is kept while a weapon is chosen for any kind of target there, ready or not: the
  -- predicted strikes look around its nests (with nothing chosen for static enemies it is only
  -- kept, nothing on it is fired at: ready_to_fire below needs that choice)
  if not (A.researched(force) and A.keeps_roll(force, planet)) then
    if auto.roll then auto.roll[k] = nil end
    return 0
  end
  local roll = roll_of(auto, k, force, surface)
  refresh_sight(roll, force, surface, tick)
  -- the safety net: everything in sight is looked at again once every C.sweep ticks
  local n = #roll.chunks
  if n > 0 then
    for _ = 1, math.min(n, math.max(C.chunks_per_pass, math.ceil(n * C.interval / C.sweep))) do
      roll.sweep_at = roll.sweep_at % n + 1
      look(roll, surface, force, roll.chunks[roll.sweep_at])
    end
  end
  local choice, ready, near_own, own_r = ready_to_fire(force, surface, planet)
  if not choice then return 0 end
  local limit = math.min(ready, C.per_pass)
  -- chunks scanned far away: each stays in the list until nothing is left to fire at there
  local far = auto.far and auto.far[k]
  while far and far[1] do
    local c = far[1]
    local targets = (tick - c.tick <= C.far_ticks) and structures(surface, force, chunk_area(c), near_own, {}) or {}
    targets = drop_harmless(force, planet, choice, targets)
    if #targets <= limit then table.remove(far, 1) end
    if #targets > 0 then
      for i = #targets, limit + 1, -1 do targets[i] = nil end
      for i, t in ipairs(targets) do targets[i] = gather(surface, force, choice, t, near_own) end
      return fire(force, surface, planet, choice, targets)
    end
  end
  local targets = drop_harmless(force, planet, choice, next_targets(roll, near_own, limit, own_r, tick))
  for i, t in ipairs(targets) do targets[i] = gather(surface, force, choice, t, near_own) end
  return fire(force, surface, planet, choice, targets)
end

-- After a shot of a one-off strike has gone: what it was meant for is left alone by the automatic
-- and the predicted strikes while it falls (static enemies as long as after an automatic shot,
-- moving enemies and demolishers until it has landed); and a shot that follows its enemy is told
-- to the predicted strikes' script, which keeps it up to date and draws its ring.
-- (storage.gazer_auto.marks: unit number -> tick, and "w" .. a demolisher's number -> tick.)
local STRIKE_SHOWN = 300 -- ticks the shots of an integrated strike stay counted in the status window after its last one
local function strike_fired(force, surface, line, target, order)
  local marks = storage.gazer_auto.marks
  local tick = game.tick
  local want = target.want
  local def = W.get(line.weapon)
  local land = def.land_ticks and def.land_ticks(line.shot) or 0
  if want and want.su then
    if want.su.valid and want.su.unit_number then marks["w" .. want.su.unit_number] = tick + land + 30 end
  elseif want then
    for _, e in ipairs(want.entities or {}) do
      if e.valid and e.unit_number then
        local static = e.type ~= "unit" and e.type ~= "spider-unit"
        marks[e.unit_number] = math.max(marks[e.unit_number] or 0, tick + (static and C.mark_ticks or land + 30))
      end
    end
  end
  -- the shot is counted, for the status window
  if line.kind then
    local auto = storage.gazer_auto
    auto.strike_told = auto.strike_told or {}
    local k = force.index .. ":" .. surface.index
    local rec = auto.strike_told[k]
    if not rec then rec = {}; auto.strike_told[k] = rec end
    local r = rec[line.kind]
    if not r or tick - r.tick > STRIKE_SHOWN then r = { n = 0 }; rec[line.kind] = r end
    r.n, r.tick = r.n + 1, tick
  end
  local f = target.follow
  if f and A.strike_follow then
    local key = f.su and f.su.valid and ("w" .. f.su.unit_number) or ("c" .. order.id)
    A.strike_follow(force, surface, { weapon = line.weapon, shot = line.shot }, key, f, target.spread or 0, tick)
  end
end

-- One step of a one-off strike (see below): its next rod and its next bolt. True while shots are left.
-- Whether the shots of this line that have gone at a demolisher are enough for it already: what
-- they will do (each by the quality of its rod) is its health and a little more.
local function enough(line, target)
  local su = target.want and target.want.su
  if not (su and su.valid and su.unit_number and line.dealt) then return false end
  -- (with a predictor: what the shots have to do in all was worked out with what it heals)
  return (line.dealt[su.unit_number] or 0) >= (target.want.goal or (su.health or 0) * C.kill_margin)
end

-- Each line of a strike goes at its own pace, the pace of the automatic strikes at the same kind
-- of enemy: line.every ticks between its shots (line.next_tick: when its next one may go).
local function fire_volley(v)
  local force, surface = game.forces[v.force_index], game.surfaces[v.surface_index]
  if not (force and surface) then return false end
  local left = false
  local now = game.tick
  local player = v.player_index and game.get_player(v.player_index) or nil
  for _, line in ipairs(v.lines or {}) do -- (a strike from before the lines: dropped)
    if line.targets[line.at] and now < (line.next_tick or 0) then
      left = true
    else
      local target = line.targets[line.at]
      -- (what a shot was meant for died meanwhile, or has enough coming: that shot is left out)
      while target and (O.gone(target) or enough(line, target)) do
        line.at = line.at + 1
        target = line.targets[line.at]
      end
      if target then
        -- (a shot that follows its enemy is fired from where that is now)
        if target.follow and A.follow_position then
          local p = A.follow_position(target.follow)
          if p then target.x, target.y = p.x, p.y end
        end
        -- the first shot of each weapon tells of the strike (chat alert, map tag); the others are quiet
        local order, fired = O.create(force, player, surface, v.planet, line.weapon, line.shot, nil, { target }, "single", false, line.told)
        if order and fired > 0 then
          A.spent(force, v.planet, line.weapon, fired)
          strike_fired(force, surface, line, target, order)
          line.fired = (line.fired or 0) + 1
          -- (what it will do to the demolisher it was meant for)
          local su = target.want and target.want.su
          local def = W.get(line.weapon)
          if su and su.valid and su.unit_number and def.shot_damage then
            line.dealt = line.dealt or {}
            line.dealt[su.unit_number] = (line.dealt[su.unit_number] or 0)
              + W.through(def, force, v.planet, line.shot, 0, su.prototype, target.rod_mult or 1, true) - (target.want.lost or 0)
          end
        elseif order and not order.cancelled then
          line.queued = (line.queued or 0) + 1 -- (it waits in the queue)
        end
        line.told = true
        line.at = line.at + 1
        -- (a shot that ends a wave at a demolisher: a pause after it, target.pause)
        line.next_tick = now + (line.every or C.volley_ticks) + (target.pause or 0)
        if line.targets[line.at] then left = true end
      end
    end
  end
  return left
end

-- "Integrated strike: part, part, ..." (the parts: localised strings).
local function strike_line(parts)
  local msg = { "", { "iosys-msg.integrated-head" }, " " }
  for i, part in ipairs(parts) do
    if i > 1 then msg[#msg + 1] = ", " end
    msg[#msg + 1] = part
  end
  return msg
end

-- Once the shots of a strike have gone: one line in the chat for the player who gave it (when
-- they have the reports on) -- for each kind struck how many of them, with what, how many shots
-- went, and how many wait in the queue; then what could not be struck (v.missed).
local function report_strike(v)
  if not v.report then return end
  local player = v.player_index and game.get_player(v.player_index) or nil
  if not player then return end
  local parts = {}
  for _, line in ipairs(v.lines or {}) do
    local fired, queued = line.fired or 0, line.queued or 0
    if line.kind and fired + queued > 0 then
      local part = { "iosys-msg.integrated-part-" .. line.kind, line.places or fired, line.caption or "", fired }
      if queued > 0 then part = { "", part, " ", { "iosys-msg.integrated-queued", queued } } end
      parts[#parts + 1] = part
    end
  end
  for _, part in ipairs(v.missed or {}) do parts[#parts + 1] = part end
  if not parts[1] then return end
  player.print(strike_line(parts), { skip = defines.print_skip.never })
end

-- The shots of the one-off strikes that still wait: every C.volley_ticks (from control.lua) each
-- line of each strike whose time has come fires its next shot; a strike whose shots have all
-- gone is told of and forgotten.
function A.fire_volleys()
  local volleys = storage.gazer_auto.volleys
  if not (volleys and volleys[1]) then return end
  for i = #volleys, 1, -1 do
    if not fire_volley(volleys[i]) then
      report_strike(volleys[i])
      table.remove(volleys, i)
    end
  end
end

function A.tick(tick)
  local auto = storage.gazer_auto
  A.tell_starts(tick)
  if tick % 60 == 0 then A.tell_done(tick) end
  if not next(auto.pick) then return end
  forget_old_marks(tick)
  for k in pairs(auto.pick) do
    local fi, planet = k:match("^(%d+):(.+)$")
    local force = game.forces[tonumber(fi)]
    if force then A.pass(force, planet, tick) else auto.pick[k] = nil end
  end
end

-- A radar on the ground has scanned a chunk far away (the vanilla radar's exploration coverage):
-- that chunk goes on the list of the planet, to be looked at on the next passes.
function A.on_sector_scanned(event)
  local radar = event.radar
  if not (radar and radar.valid) or radar.name == S.GAZER_MARKER then return end
  local surface, force = radar.surface, radar.force
  local planet = U.surface_planet(surface)
  local auto = storage.gazer_auto
  local k = planet and (force.index .. ":" .. planet)
  if not k or not auto.pick[k] then return end
  auto.far = auto.far or {}
  local far = auto.far[k]
  if not far then far = {}; auto.far[k] = far end
  local c = event.chunk_position
  -- (not endlessly: with nothing ready to fire the list would only grow)
  if #far < C.far_max then far[#far + 1] = { x = c.x, y = c.y, tick = event.tick or game.tick } end
end

------------------------------------------------------------------------------------------------
-- The one-off strike with the designator: exploration coverage, shift + right drag
------------------------------------------------------------------------------------------------
local GD = W.get("gazer")
local before = { on_area = GD.on_area, preview_key = GD.preview_key, preview_size = GD.preview_size, preview_info = GD.preview_info }

local function fly(player, text)
  player.create_local_flying_text({ text = text, create_at_cursor = true })
end

-- The places along a demolisher's body, head first (none when the game does not say).
local function body_nodes(su)
  local ok, nodes = pcall(function() return su.get_body_nodes() end)
  local list = {}
  for i, p in ipairs(ok and nodes or {}) do list[i] = { x = p.x or p[1], y = p.y or p[2] } end
  return list
end

-- The head of a demolisher as an entity (what follows it hangs its marks there), if the game says.
local function head_entity(su)
  local ok, e = pcall(function()
    local seg = su.segments and su.segments[1]
    return seg and seg.entity or nil
  end)
  return ok and e and e.valid and e or nil
end

-- How fast a demolisher heals (a tick), and its full health, as the game says of its kind.
local function worm_heal(su)
  local ok, v = pcall(function() return su.prototype.healing_per_tick end)
  return ok and tonumber(v) or 0
end
local function worm_max(su)
  local ok, v = pcall(function() return su.max_health end)
  return ok and tonumber(v) or su.health or 0
end
A.worm_heal, A.worm_max = worm_heal, worm_max -- (for the beam's hunt: scripts/beam_auto.lua)

-- How long n shots at a demolisher take, one every gap ticks in waves (S.GAZER_PREDICT.wave_shots,
-- wave_pause ticks more between two waves): what it heals meanwhile is counted against them.
local function worm_time(n, gap)
  local P = S.GAZER_PREDICT
  return gap * n + P.wave_pause * math.floor((n - 1) / P.wave_shots)
end

-- How many shots, one every gap ticks in waves, it takes to kill a demolisher that heals: what a
-- shot does to it (resistance and piercing counted) less what it heals while they go (worm_time),
-- against its health when the first shot lands (land ticks from now; its full health at most) and
-- a little more. Returns the shots, what they have to do in all, and what is lost to healing with
-- each (on the average); nil when it heals faster than the shots hurt.
function A.worm_need(force, planet, def, shot, su, gap, land)
  local P = S.GAZER_PREDICT
  local each = W.through(def, force, planet, shot, 0, su.prototype, 1, true)
  local heal = worm_heal(su)
  -- (with the pauses: what a shot does, less what is healed in its share of the time)
  local per = each - heal * (gap + P.wave_pause / P.wave_shots)
  if per <= 0 then return nil end
  local health = math.min(worm_max(su), (su.health or 0) + heal * land)
  local goal = health * C.kill_margin
  -- (at most: as if every shot had its share of a pause; enough, and never far off)
  local upper = math.max(1, math.ceil(goal / per))
  local n = math.max(1, math.ceil(goal / (each - heal * gap)))
  if upper - n > 1000 then n = upper end
  while n < upper and n * each - heal * worm_time(n, gap) < goal do n = n + 1 end
  return n, goal, heal * worm_time(n, gap) / n
end

-- The j-th of n shots at a demolisher (j from 0) in waves: its wave, its place in it, how many
-- shots the wave has, and whether a pause comes after it (it ends a wave and more follow).
function A.worm_wave(j, n)
  local W_ = S.GAZER_PREDICT.wave_shots
  local wave = math.floor(j / W_)
  local size = math.min(W_, n - wave * W_)
  return wave, j - wave * W_, size, (j - wave * W_ == size - 1) and j < n - 1
end

-- The segment of a demolisher's body the j-th of n shots is for (j from 0): spread from its head
-- to its tail. Returns the segment's entity and where it is; without the entities (the game does
-- not say), nil and where its head is. (The shots of a salvo go in waves, each wave from its head
-- to its tail: A.worm_wave_segment.)
function A.worm_wave_segment(su, j, n)
  local _, k, size = A.worm_wave(j, n)
  return A.worm_segment(su, k, size)
end

function A.worm_segment(su, j, n)
  local ok, segs = pcall(function() return su.segments end)
  local list = {}
  for _, sg in ipairs(ok and segs or {}) do
    local e = sg.entity
    if e and e.valid then list[#list + 1] = e end
  end
  if not list[1] then return nil, body_nodes(su)[1] end
  local e = list[1 + math.floor(j * (#list - 1) / math.max(1, n - 1) + 0.5)] or list[1]
  return e, { x = e.position.x, y = e.position.y }
end

-- What is in the box now: rods at the nests and worms, and one bolt for each group of moving
-- enemies (a grid as wide as the bolts are spaced). Chunks the lighting left out are not looked at.
-- opts (the strike itself gives it): { planet, static = the choice for what stays where it is,
-- demolisher = the choice for demolishers }. With a choice for the static enemies one shot is
-- aimed at those that fit in its core, what a shot will kill gets no shot of its own, and moving
-- enemies those shots will kill get no bolt. With a choice for demolishers each one in the box
-- gets as many shots as it takes (no limit; C.demolisher_shots when what a shot does to it is not
-- known), from its head along its body.
-- Returns the shots at static enemies, at moving enemies, at demolishers, and how many demolishers.
function A.strike_targets(force, surface, box, plan, rod_r, bolt_spacing, opts)
  opts = opts or {}
  local near_rod = O.own_checker(surface, force, rod_r + C.own_margin)
  local near_bolt = O.own_checker(surface, force, bolt_spacing / 2 + C.own_margin)
  local area = { { box.x1 * 32, box.y1 * 32 }, { box.x2 * 32 + 32, box.y2 * 32 + 32 } }
  local static = {}
  for _, t in ipairs(C.types) do static[t] = true end
  local statics, movers, worms, worm_ids = {}, {}, {}, {}
  for _, e in pairs(surface.find_entities_filtered({ area = area, type = S.HOSTILE_TYPES })) do
    if e.valid and force.is_enemy(e.force) then
      local p = e.position
      local state = plan and G.plan_state(plan, math.floor(p.x / 32), math.floor(p.y / 32))
      if state ~= G.SHORT then
        if static[e.type] then
          if not near_rod(p) then statics[#statics + 1] = { x = p.x, y = p.y, health = e.health, proto = e.prototype, entity = e } end
        elseif e.type == "segment" or e.type == "segmented-unit" then
          local su = e.segmented_unit
          if su and su.valid and not worms[su.unit_number] then
            worms[su.unit_number] = su
            worm_ids[#worm_ids + 1] = su.unit_number
          end
        elseif not near_bolt(p) then
          movers[#movers + 1] = { x = p.x, y = p.y, health = e.health, proto = e.prototype, entity = e }
        end
      end
    end
  end

  -- the static enemies: one shot each; or with a choice one for those that fit in its core, and
  -- as many more as it takes for one a shot does not kill (C.static_shots at most). The shots are
  -- counted against a little more than the health (C.kill_margin: it heals while they fall), and
  -- what the shots before did to the others around is counted with them. Each shot names what it
  -- is meant for (want), so it is not fired once those are gone.
  local rods = {}
  local cs = opts.static
  local sdef = cs and W.get(cs.weapon)
  local margin = C.kill_margin
  -- what a shot at a place does to an enemy, after its resistance
  local function dealt_to(def, choice, at, o)
    return W.through(def, force, opts.planet, choice.shot, U.distance(o, at), o.proto)
  end
  local function kills(def, choice, at, o)
    if def.damage_at and o.health then return dealt_to(def, choice, at, o) >= o.health * margin end
    return U.distance(o, at) <= (def.kill_radius and def.kill_radius(choice.shot) or 0)
  end
  -- what the weapon cannot hurt at all, even where it lands (a bolt on a nest that takes no electric
  -- damage: Rampant's by its default setting) is not fired at
  local function harmless(def, choice, o)
    return def.damage_at and o.proto and W.through(def, force, opts.planet, choice.shot, 0, o.proto) <= 0
  end
  if sdef then
    local reach = sdef.kill_radius and sdef.kill_radius(cs.shot) or 0
    local done, dealt = {}, {}
    for i, t in ipairs(statics) do
      if not done[i] and harmless(sdef, cs, t) then done[i] = true end
      if not done[i] then
        local near = {}
        for j, o in ipairs(statics) do
          if j ~= i and not done[j] then
            local d = U.distance(o, t)
            if d <= reach * 2 then near[#near + 1] = { x = o.x, y = o.y, d = d, unit = j } end
          end
        end
        local aim = aim_for(reach, t, near, near_rod)
        local shots = 0
        repeat
          local before = dealt[i] or 0
          local want = { t.entity }
          for j, o in ipairs(statics) do
            if not done[j] then
              local dead
              if sdef.damage_at and o.health then
                dealt[j] = (dealt[j] or 0) + dealt_to(sdef, cs, aim, o)
                dead = dealt[j] >= o.health * margin
              else
                dead = U.distance(o, aim) <= reach
              end
              if dead then
                done[j] = true
                if j ~= i then want[#want + 1] = o.entity end
              end
            end
          end
          rods[#rods + 1] = { x = aim.x, y = aim.y, want = { entities = want } }
          shots = shots + 1
          -- (a shot that does nothing to it, or nothing that can be counted: no more of them)
          if not done[i] and (dealt[i] or 0) <= before then done[i] = true end
        until done[i] or shots >= C.static_shots
        done[i] = true
      end
    end
  else
    for i, t in ipairs(statics) do rods[i] = { x = t.x, y = t.y, want = { entities = { t.entity } } } end
  end

  -- the moving enemies: one bolt for each cell, without those the shots above will kill (and
  -- those the weapon chosen for them cannot hurt at all)
  local cells, bolts = {}, {}
  local cm = opts.moving
  local mdef = cm and W.get(cm.weapon)
  for _, m in ipairs(movers) do
    local doomed = mdef ~= nil and harmless(mdef, cm, m)
    if sdef and sdef.damage_at and m.health then
      for _, r in ipairs(rods) do
        if kills(sdef, cs, r, m) then doomed = true; break end
      end
    end
    if not doomed then
      local ck = math.floor(m.x / bolt_spacing) .. ":" .. math.floor(m.y / bolt_spacing)
      local cell = cells[ck]
      if not cell then
        cell = { x = 0, y = 0, n = 0, members = {} }
        cells[ck] = cell
        bolts[#bolts + 1] = cell
      end
      cell.x, cell.y, cell.n = cell.x + m.x, cell.y + m.y, cell.n + 1
      cell.members[cell.n] = m
    end
  end
  -- (each bolt names the enemies of its cell; with a predictor at work it follows the one nearest
  -- the middle, to land where that one is then, and the ring is as wide as the cell's enemies reach)
  for i, cell in ipairs(bolts) do
    local bolt = { x = cell.x / cell.n, y = cell.y / cell.n, want = { entities = {} } }
    local anchor, anchor_d, spread = nil, math.huge, 0
    for k, m in ipairs(cell.members) do
      bolt.want.entities[k] = m.entity
      local d = U.distance(m, bolt)
      if d > spread then spread = d end
      if d < anchor_d then anchor, anchor_d = m, d end
    end
    if opts.follow and anchor and anchor.entity then
      bolt.follow = { entity = anchor.entity, last = { x = anchor.x, y = anchor.y }, safe = { x = anchor.x, y = anchor.y } }
      bolt.spread = spread
    end
    bolts[i] = bolt
  end

  -- the demolishers: only with a choice for them
  local worm_shots, n_worms, skipped = {}, 0, {}
  local cd = opts.demolisher
  if cd then
    local def = W.get(cd.weapon)
    local radius = O.radius(cd.weapon, cd.shot)
    local near_own = O.own_checker(surface, force, radius + C.own_margin)
    local core = def.core_radius and def.core_radius(cd.shot, radius) or radius
    local step = math.max(4, core * 2)
    local damage = def.shot_damage and def.shot_damage(force, opts.planet, cd.shot) or 0
    table.sort(worm_ids)
    for _, id in ipairs(worm_ids) do
      local su = worms[id]
      local nodes = body_nodes(su)
      if nodes[1] then
        local need = C.demolisher_shots
        if damage > 0 then
          local left = W.through(def, force, opts.planet, cd.shot, 0, su.prototype, 1, true)
          need = left > 0 and math.max(1, math.ceil((su.health or 0) * margin / left)) or C.demolisher_shots
        end
        local shots, last = 0, nil
        if opts.follow then
          -- with a predictor at work: as many shots as it takes with what it heals (A.worm_need),
          -- and only when all of them are ready; they go in waves (a pause after the last shot
          -- of each, target.pause), each shot following a segment of its body, each wave from its
          -- head to its tail, to land where that is then. One that cannot be killed so is left
          -- alone, and said so (skipped). (No limit to the shots: the strike is given by hand.)
          local n, goal, lost = A.worm_need(force, opts.planet, def, cd.shot, su, S.GAZER_PREDICT.salvo_ticks,
            def.land_ticks and def.land_ticks(cd.shot) or 0)
          local have = opts.ready and opts.ready.n or math.huge
          if not n then
            skipped[#skipped + 1] = { never = true }
          elseif n > have then
            skipped[#skipped + 1] = { ready = have, need = n }
          else
            if opts.ready then opts.ready.n = have - n end
            for j = 0, n - 1 do
              local ent, p = A.worm_wave_segment(su, j, n)
              if not p or near_own(p) then ent, p = A.worm_segment(su, 0, 1) end
              local _, _, _, pause = A.worm_wave(j, n)
              if p and not near_own(p) then
                worm_shots[#worm_shots + 1] = {
                  x = p.x, y = p.y, want = { su = su, goal = goal, lost = lost },
                  follow = { su = su, seg = true, entity = ent, last = { x = p.x, y = p.y }, safe = { x = p.x, y = p.y } },
                  pause = pause and S.GAZER_PREDICT.wave_pause or nil,
                }
                shots = shots + 1
              elseif pause and worm_shots[1] and worm_shots[#worm_shots].want.su == su then
                -- (the wave's last shot left out: the pause after the one before)
                worm_shots[#worm_shots].pause = S.GAZER_PREDICT.wave_pause
              end
            end
          end
        else
          -- from the head along the body, a step apart
          for _, p in ipairs(nodes) do
            if shots >= need then break end
            if (not last or U.distance(p, last) >= step) and not near_own(p) then
              worm_shots[#worm_shots + 1] = { x = p.x, y = p.y, want = { su = su } }
              shots, last = shots + 1, p
            end
          end
          -- (a short body: the rest on its head)
          while shots > 0 and shots < need do
            worm_shots[#worm_shots + 1] = { x = nodes[1].x, y = nodes[1].y, want = { su = su } }
            shots = shots + 1
          end
        end
        if shots > 0 then n_worms = n_worms + 1 end
      end
    end
  end
  -- (and the demolishers in the box, whatever is chosen for them: for a weapon that hunts them itself)
  local worm_list = {}
  table.sort(worm_ids)
  for i, id in ipairs(worm_ids) do worm_list[i] = worms[id] end
  return rods, bolts, worm_shots, n_worms, #statics, skipped, worm_list
end

-- What the integrated strikes of a force on a surface have fired just now, for the status window:
-- kind -> { shots }. (storage.gazer_auto.strike_told["force:surface"][kind] = { n, tick (of its
-- last shot) }: counted by strike_fired, shown until STRIKE_SHOWN ticks after the last shot.)
function A.strike_progress(force, surface)
  local out = {}
  local told = storage.gazer_auto.strike_told
  local rec = told and surface and told[force.index .. ":" .. surface.index]
  if not rec then return out end
  local now = game.tick
  for kind, r in pairs(rec) do
    if now - r.tick <= STRIKE_SHOWN then out[kind] = { shots = r.n } end
  end
  return out
end

local function strike(player, surface, planet, area)
  local force = player.force
  if not A.researched(force) then fly(player, { "iosys-msg.auto-not-researched" }); return end
  local box, center = G.order_box(area)
  local lit, err, plan = G.light(force, surface, planet, box, center, player)
  if not lit then fly(player, err); return end
  -- what fires at each kind, as chosen for this planet (or the default)
  local cs, static_off = A.strike_choice(force, planet, "static")
  local cm, moving_off = A.strike_choice(force, planet, "moving")
  local cd = A.strike_choice(force, planet, "demolisher") -- (nil unless something is chosen)
  -- The beam chosen for a kind (bs, bm, bd): nothing is fired at it; the enemies of that kind are
  -- handed to one hunt of the beam's own (A.beam_hunt, scripts/beam_auto.lua), as if the area had
  -- been given with its own designator. They are those the shots below would be for: clear of our
  -- own entities, and without the moving enemies the shots at static enemies will kill.
  local function is_beam(c) return c ~= nil and W.get(c.weapon).kind == "beam" end
  local bs, bm, bd = is_beam(cs) and cs or nil, is_beam(cm) and cm or nil, is_beam(cd) and cd or nil
  local radius = (cs and not bs) and O.radius(cs.weapon, cs.shot) or 8
  local spacing = (cm and not bm) and O.spacing(cm.weapon, cm.shot, "normal") or 16
  -- (with a predictor of the force at work the shots at moving enemies and at demolishers follow
  -- them, and a demolisher is fired at only when the shots it takes are all ready)
  local follow = A.predictor_works ~= nil and A.predictor_works(force, planet)
  local shot_cd = not bd and cd or nil
  local statics, groups, worm_shots, n_worms, n_nests, skipped, worm_list = A.strike_targets(force, surface, box, plan, radius, spacing,
    { planet = planet, static = not bs and cs or nil, moving = not bm and cm or nil, demolisher = shot_cd, follow = follow,
      ready = (follow and shot_cd) and { n = O.ready_count(force, planet, shot_cd.weapon, shot_cd.shot) } or nil })
  if static_off then statics = {} end
  if moving_off then groups = {} end
  local hunted, beam_parts = {}, {}
  local refused = false
  if bs then
    for _, t in ipairs(statics) do
      for _, e in ipairs(t.want and t.want.entities or {}) do hunted[#hunted + 1] = { e = e, unit = e.unit_number, kind = "static" } end
    end
    if #statics > 0 then beam_parts[#beam_parts + 1] = { "iosys-msg.integrated-part-beam-static", n_nests, bs.caption } end
    statics = {}
  end
  if bm then
    for _, t in ipairs(groups) do
      for _, e in ipairs(t.want and t.want.entities or {}) do hunted[#hunted + 1] = { e = e, unit = e.unit_number, kind = "moving" } end
    end
    if #groups > 0 then beam_parts[#beam_parts + 1] = { "iosys-msg.integrated-part-beam-moving", #groups, bm.caption } end
    groups = {}
  end
  if bd and A.beam_worm then
    -- (a demolisher only when the photons there are take it all the way; else it is left alone and said so)
    local spare, taken = nil, 0
    skipped = skipped or {}
    for _, su in ipairs(worm_list or {}) do
      local target, why
      target, why, spare = A.beam_worm(force, planet, su, spare)
      if target then
        hunted[#hunted + 1] = target
        taken = taken + 1
      elseif why then
        skipped[#skipped + 1] = why
      end
    end
    if taken > 0 then beam_parts[#beam_parts + 1] = { "iosys-msg.integrated-part-beam-demolisher", taken, bd.caption } end
  end
  if hunted[1] then
    local task, why, n = nil, "chelios-no-cannons", nil
    if A.beam_hunt then task, why, n = A.beam_hunt(player, surface, planet, area, hunted) end
    if not task then
      -- (no hunt: why, at the cursor; what the other weapons were chosen for is struck all the same)
      fly(player, { "iosys-msg." .. tostring(why), n })
      beam_parts, refused = {}, true
    end
  end
  local limit = tonumber(U.player_setting(player, "iosys-max-targets", S.MAX_TARGETS)) or S.MAX_TARGETS
  if limit > 0 and #statics + #groups + #worm_shots > limit then
    fly(player, { "iosys-msg.too-many-targets", #statics + #groups + #worm_shots, limit })
    return
  end
  -- the shots go one after the other, the two kinds side by side (A.fire_volleys)
  local lines = {}
  local n_static, n_moving = 0, 0
  cd = shot_cd
  if cs and #statics > 0 then
    lines[#lines + 1] = { weapon = cs.weapon, shot = cs.shot, targets = statics, at = 1, kind = "static",
      every = C.interval, places = n_nests, caption = cs.caption }
    n_static = #statics
  end
  if cm and #groups > 0 then
    lines[#lines + 1] = { weapon = cm.weapon, shot = cm.shot, targets = groups, at = 1, kind = "moving",
      every = S.GAZER_PREDICT.fire_ticks, places = #groups, caption = cm.caption }
    n_moving = #groups
  end
  if cd and #worm_shots > 0 then
    lines[#lines + 1] = { weapon = cd.weapon, shot = cd.shot, targets = worm_shots, at = 1, kind = "demolisher",
      every = follow and S.GAZER_PREDICT.salvo_ticks or S.GAZER_PREDICT.fire_ticks, places = n_worms, caption = cd.caption }
  end
  -- what is not struck: kinds with no weapon chosen for them, demolishers left alone
  local missed = {}
  if #statics > 0 and not cs then missed[#missed + 1] = { "iosys-msg.integrated-miss-static", n_nests } end
  if #groups > 0 and not cm then missed[#missed + 1] = { "iosys-msg.integrated-miss-moving", #groups } end
  local short_n, short_ready, short_need, never_n = 0, nil, 0, 0
  for _, sk in ipairs(skipped or {}) do
    if sk.never then
      never_n = never_n + 1
    else
      short_n = short_n + 1
      short_ready = short_ready or sk.ready
      short_need = math.max(short_need, sk.need or 0)
    end
  end
  if short_n > 0 then missed[#missed + 1] = { "iosys-msg.integrated-miss-worm-short", short_n, short_ready or 0, short_need } end
  if never_n > 0 then missed[#missed + 1] = { "iosys-msg.integrated-miss-worm-never", never_n } end
  -- (what went to the beam's hunt is said first, then what was not struck)
  local hunting = beam_parts[1] ~= nil
  for _, part in ipairs(missed) do beam_parts[#beam_parts + 1] = part end
  missed = beam_parts
  if #lines == 0 and hunting then
    -- only the beam's hunt: its line now, in the chat when the player has the reports on
    if U.player_setting(player, "iosys-chat-report", true) then
      player.print(strike_line(missed), { skip = defines.print_skip.never })
    end
    return
  end
  if #lines > 0 then
    -- the first shots go now; the report comes once the last has gone, with the shots that went
    -- (report_strike: fewer than planned when a target died first or had enough coming) and
    -- what was not struck, in the chat when the player has the reports on
    local v = { force_index = force.index, player_index = player.index, surface_index = surface.index, planet = planet, lines = lines,
      missed = missed[1] and missed or nil, report = U.player_setting(player, "iosys-chat-report", true) and true or nil }
    if fire_volley(v) then
      local auto = storage.gazer_auto
      auto.volleys = auto.volleys or {}
      auto.volleys[#auto.volleys + 1] = v
    else
      report_strike(v)
    end
  elseif missed[1] then
    -- not one shot: why, at the cursor, whatever the reports are set to (like the other failures)
    fly(player, strike_line(missed))
  elseif not refused then
    fly(player, { "iosys-msg.no-targets" })
  end
end

function GD.on_area(player, surface, planet, area, mode, shot)
  if shot ~= "watch" and mode == "enemy" then return strike(player, surface, planet, area) end
  return before.on_area(player, surface, planet, area, mode, shot)
end

-- (the preview does not know the force: the research is looked at when the order is given)
function GD.preview_key(area, mode, shot)
  if shot ~= "watch" and mode == "enemy" then return "strike:" .. before.preview_key(area, "full", shot) end
  return before.preview_key(area, mode, shot)
end

function GD.preview_size(area, mode, shot)
  if shot ~= "watch" and mode == "enemy" then return before.preview_size(area, "full", shot) end
  return before.preview_size(area, mode, shot)
end

function GD.preview_info(force, surface, planet, area, mode, shot)
  if shot ~= "watch" and mode == "enemy" then
    if not A.researched(force) then
      local rect = G.box_rect((G.order_box(area)))
      return rect, {}, { "iosys-msg.auto-not-researched" }, false
    end
    local rect, rows, text, ok = before.preview_info(force, surface, planet, area, "full", shot)
    if ok then text = { "iosys-gui.preview-gazer-strike", text } end
    return rect, rows, text, ok
  end
  return before.preview_info(force, surface, planet, area, mode, shot)
end

return A
