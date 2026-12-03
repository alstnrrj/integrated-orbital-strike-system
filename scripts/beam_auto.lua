-- L.U.M.E.N.'s automatic strikes with the C.H.E.L.I.O.S. beam (docs/sunlight-plan.md, 4.).
--
-- Where the beam is chosen for the enemies that stay where they are, or for the moving ones
-- (scripts/gazer_auto.lua, A.choice), nothing is fired through the orders: a hunt no player ordered
-- goes on there instead (scripts/beam.lua, BM.auto_start), by a hunt's rules -- as many cannons on
-- an enemy as kill it in a few seconds, beams whose columns would overlap become one, only enemies
-- are hurt. Every second (BA.tick) its enemies are looked at again:
--   static ones come off the roll of static enemies in sight (A.roll_take),
--   moving ones are those the predicted strikes follow (PR.moving_targets: their research and a
--     predictor at work are needed, as for the other weapons).
-- Our own entities: the beam hurts them only with the friendly fire map setting on (U.area_damage).
-- Then, and while the force keeps the automatic strikes clear of them (A.avoids_own), an enemy
-- within the widest beam's reach and own_margin of them is not taken, or let go (own_reach).
-- It rests while a player of the force fires a beam at that planet, and below the part of the
-- condensers' store chosen for the planet (it goes on when that and a little more is there again).
-- Nothing is done for a planet where the beam is not chosen.
--   storage.beam_auto["force:planet"] = { task (its hunt's, while it goes on), low (resting for
--     photons), wait (the tick until which it waits after its beams went out for want of power),
--     why (why it rests now: "photons", "hold", "wait", "off"), immune = { [unit] = true } (enemies
--     nothing gets through) }
--   storage.gazer_auto.reserve[force index] = the part of the store it leaves (nil: C.auto_reserve; older
--     saves: ["force:planet"])
local S = require("shared")
local U = require("scripts.util")
local W = require("scripts.weapons")
local G = require("scripts.gazer")
local A = require("scripts.gazer_auto")
local PR = require("scripts.gazer_predict")
local BM = require("scripts.beam")
local AC = require("scripts.achievements")

local BA = {}
local C = S.CHELIOS

function BA.init()
  storage.beam_auto = storage.beam_auto or {}
end

local function beam_choice(force, planet, kind)
  local c = A.choice(force, planet, kind)
  return c and W.get(c.weapon).kind == "beam" and c or nil
end

-- Whether the force can choose the beam for its automatic strikes at all (the settings window).
function BA.offered(force)
  for _, o in ipairs(A.options(force)) do
    if W.get(o.weapon).kind == "beam" then return true end
  end
  return false
end

-- The part of the condensers' store the automatic strikes leave: one for the whole force, on every
-- planet (planet: not looked at). Before that it was kept for each planet ("force:planet"): an old
-- save goes on with Nauvis's, or another planet's, until it is set again.
function BA.reserve(force, planet)
  local r = storage.gazer_auto and storage.gazer_auto.reserve
  if not r then return C.auto_reserve end
  local v = r[force.index]
  if v then return v end
  local prefix = force.index .. ":"
  v = r[prefix .. "nauvis"]
  if v == nil then
    for k, part in pairs(r) do
      if type(k) == "string" and k:sub(1, #prefix) == prefix then v = part; break end
    end
  end
  return v or C.auto_reserve
end

function BA.set_reserve(force, part)
  local auto = storage.gazer_auto
  auto.reserve = auto.reserve or {}
  auto.reserve[force.index] = part
end

local function alive(e) return e.valid and (e.health or 1) > 0 end

-- How far from our own entities an enemy has to be: the widest beam's damage radius (a hunt puts as
-- many cannons into one as it takes) and the margin the other weapons keep.
local function own_reach() return BM.width_of(C.beam_wide_max) / 2 + S.GAZER_AUTO.own_margin end
BA.own_reach = own_reach

-- What it takes to kill a demolisher with all the cannons over the planet in one beam on it, from
-- the heat it has now: the seconds and the photons, worked out second by second (what the beam
-- pierces grows as it heats, the demolisher heals all the while); nil when it takes longer than
-- C.auto_worm_seconds.
function BA.worm_need(force, planet, su, tick)
  local rate, takes, cannons = BM.all_in_one(force, planet)
  if rate <= 0 then return nil end
  -- (it takes the part of its body the beam covers: S.CHELIOS, BM.worm_cover)
  rate = rate * BM.worm_cover(su, BM.width_of(cannons) / 2)
  local bonus = force.get_ammo_damage_modifier(S.AMMO_CATEGORY_PHOTONS)
  local proto = su.prototype
  local health, full, heals = su.health or 0, A.worm_max(su), A.worm_heal(su) * 60
  local heat = BM.heat_of("su" .. su.unit_number, tick)
  local hits = 60 / C.beam_pulse
  for s = 1, C.auto_worm_seconds do
    -- (hit by hit as the beam deals it: a flat reduction would come off each hit)
    local dealt = U.through(proto, S.beam_parts(rate / hits, bonus, S.beam_pierce(heat + s - 0.5))) * hits
    health = math.min(full, health + heals) - dealt
    if health <= 0 then return s, s * takes end
  end
  return nil
end

-- One planet, once a second.
local function pass(k, tick)
  local states = storage.beam_auto
  local st = states[k]
  local fi, planet = k:match("^(%d+):(.+)$")
  local force = game.forces[tonumber(fi)]
  local cs = force and beam_choice(force, planet, "static")
  local cm = force and beam_choice(force, planet, "moving")
  local cd = force and beam_choice(force, planet, "demolisher")
  if not (cs or cm or cd) or not A.researched(force) then
    if st then
      BM.auto_stop(k)
      states[k] = nil
    end
    return
  end
  if not st then
    st = { immune = {} }
    states[k] = st
  end
  local function rest(why)
    BM.auto_stop(k)
    st.task, st.why = nil, why
  end
  -- its hunt ended by itself since the last look: for want of power (or of photons in the cannons
  -- while the condensers have them), it waits a while before it comes down again
  local task = st.task
  if task and task.ended then
    if task.ended == "chelios-beam-no-power" or task.ended == "chelios-beam-no-photons" then
      st.wait = tick + C.auto_backoff
    end
    st.task, task = nil, nil
  end
  local surface = game.planets[planet] and game.planets[planet].surface
  if not (surface and G.system(force, planet)) then return rest("off") end
  local photons = BM.available(force, planet)
  if not photons then return rest("off") end
  -- the photons it leaves
  local cap = BM.capacity(force, planet)
  local reserve = BA.reserve(force, planet)
  local part = cap > 0 and photons / cap or 1
  if st.low then
    if photons >= 1 and part >= math.min(1, reserve + C.auto_resume) then st.low = nil end
  elseif photons < 1 or part < reserve then
    st.low = true
  end
  if st.low then
    -- (for the status window: what there is, and what it goes on at)
    st.have, st.need = photons, math.min(1, reserve + C.auto_resume) * cap
    return rest("photons")
  end
  if st.wait and tick < st.wait then return rest("wait") end
  st.wait = nil
  if BM.firing_at(force.index, planet) > 0 then return rest("hold") end

  -- its enemies now: those it holds that are still there, and more off the roll and the bands
  local old = task and task.targets or {}
  local list, have = {}, {}
  local marks = storage.gazer_auto.marks or {}
  local roll = cs and A.roll_for(k)
  -- (our own entities: only when the beam would hurt them, see the top)
  local own_r = own_reach()
  local near_own = U.setting("iosys-friendly-fire") and A.own_checker(surface, force, own_r) or nil
  local function clear(p) return not near_own or not near_own(p) end
  local function clear_static(t) return not near_own or not A.static_near_own(roll, t.unit, t.e.position, near_own, own_r, tick) end
  if roll then
    for _, t in ipairs(old) do
      if t.kind == "static" and alive(t.e) and roll.set[t.ck] and not st.immune[t.unit] and clear_static(t) then
        list[#list + 1] = t
        have[t.unit] = true
      end
    end
    local want = C.auto_targets - #list
    if want > 0 then
      local skip = {}
      for u in pairs(st.immune) do skip[u] = true end
      for u in pairs(have) do skip[u] = true end
      for _, entry in ipairs(A.roll_take(roll, C.auto_tries, want, skip)) do
        -- (not one another weapon's shot is on its way to: storage.gazer_auto.marks)
        if (marks[entry.unit] or 0) <= tick and clear_static(entry) then
          list[#list + 1] = { e = entry.e, unit = entry.unit, ck = entry.ck, kind = "static" }
          have[entry.unit] = true
        end
      end
    end
  end
  if cm then
    local by = {}
    for _, t in ipairs(old) do
      if t.kind == "moving" then by[t.unit] = t end
    end
    for _, m in ipairs(PR.moving_targets(k, tick, C.auto_targets) or {}) do
      local u = m.unit_number
      if u and not have[u] and not st.immune[u] and alive(m) and (by[u] or (marks[u] or 0) <= tick) and clear(m.position) then
        local t = by[u] or { e = m, unit = u, kind = "moving" }
        t.out_since = nil
        list[#list + 1] = t
        have[u] = true
      end
    end
    -- one it holds that left where the automatic strikes look: followed on while L.U.M.E.N. can
    -- light where it is (a gaze power a chunk), for S.GAZER_PREDICT.chase_ticks out there at the most
    for _, t in ipairs(old) do
      if t.kind == "moving" and not have[t.unit] and alive(t.e) and clear(t.e.position) then
        t.out_since = t.out_since or tick
        if tick - t.out_since <= S.GAZER_PREDICT.chase_ticks and PR.light_chase(force, surface, planet, t.e.position, tick) then
          list[#list + 1] = t
          have[t.unit] = true
        end
      end
    end
  end
  -- demolishers the predicted strikes follow: one it is on already stays its enemy; another is
  -- taken up only when the photons that may be spent take it all the way (else it is left alone,
  -- and the status window says what is missing: st.worm)
  st.worm = nil
  if cd then
    local by = {}
    for _, t in ipairs(old) do
      if t.kind == "demolisher" then by[t.unit] = t end
    end
    local spare = photons - reserve * cap
    for _, w in ipairs(PR.worm_targets(k, tick) or {}) do
      local u = "su" .. w.su.unit_number
      if not clear(w.head.position) then
        -- (near our own entities: left alone while it is there)
      elseif by[u] then
        list[#list + 1] = by[u]
        have[u] = true
      elseif (marks["w" .. w.su.unit_number] or 0) > tick then
        -- (another weapon's shots are on their way to it)
      else
        local seconds, need = BA.worm_need(force, planet, w.su, tick)
        if not seconds then
          st.worm = st.worm or { never = true }
        elseif need > spare then
          st.worm = { have = math.max(0, spare), need = need }
        else
          list[#list + 1] = { e = w.head, su = w.su, unit = u, kind = "demolisher" }
          have[u] = true
          spare = spare - need
        end
      end
    end
    -- one it is on that left where the automatic strikes look: followed on, with no limit, while
    -- L.U.M.E.N. can light where it is
    for _, t in ipairs(old) do
      if t.kind == "demolisher" and not have[t.unit] and t.su.valid and (t.su.health or 1) > 0 then
        local at = (t.mid and t.mid.valid and t.mid.position) or (t.e and t.e.valid and t.e.position)
        if at and clear(at) and PR.light_chase(force, surface, planet, at, tick) then
          list[#list + 1] = t
          have[t.unit] = true
        end
      end
    end
  end
  if not list[1] then
    rest(nil)
    return
  end
  -- (who died is the hunt's own business: it looks again by itself; here only who came or left)
  local was = {}
  local changed = false
  for _, t in ipairs(old) do
    was[t.unit] = true
    local lives
    if t.su then lives = t.su.valid and (t.su.health or 1) > 0 else lives = t.e ~= nil and alive(t.e) end
    if not have[t.unit] and lives then changed = true end
  end
  for u in pairs(have) do
    if not was[u] then changed = true end
  end
  local all = {}
  for i, t in ipairs(list) do all[i] = t end
  if task then
    task.targets, task.total = list, #list
    if changed and not BM.auto_regroup(k) then st.task = nil end
  else
    st.task = BM.auto_start(k, force, surface, planet, list)
    if st.task then AC.auto_fired(force.index) end
  end
  st.why = nil
  -- (enemies nothing gets through are not taken again)
  for _, t in ipairs(all) do
    if t.immune then st.immune[t.unit] = true end
  end
  -- what it is doing, for the chat of those who turned it on (a start and an end for each block,
  -- as the other weapons' automatic strikes)
  local g = BM.auto_group(k)
  for _, p in ipairs(g and g.parts or {}) do
    if p.target then
      A.tell(force, surface, { weapon = "chelios", beam = true }, { x = p.x, y = p.y }, p.target.kind)
    end
  end
end

-- What a hunt's beam is on (a player's hunt or the automatic strikes') is marked, so that the
-- other weapons' automatic strikes leave it alone (storage.gazer_auto.marks, as after a shot of
-- theirs); the automatic strikes with the beam leave alone what those marked, see pass above.
-- (Only while automatic strikes are chosen somewhere: no one else reads the marks.)
local function mark_hunted(tick)
  local auto = storage.gazer_auto
  if not (auto.marks and next(auto.pick) and storage.beams and next(storage.beams)) then return end
  local marks, until_tick = auto.marks, tick + C.auto_mark
  for _, t in ipairs(BM.hunted()) do
    if t.su then
      if t.su.valid and t.su.unit_number then marks["w" .. t.su.unit_number] = until_tick end
    elseif t.e and t.e.valid and t.e.unit_number then
      marks[t.e.unit_number] = math.max(marks[t.e.unit_number] or 0, until_tick)
    end
  end
end

-- The integrated strike (scripts/gazer_auto.lua) hands what the beam is chosen for to a hunt of
-- the player's, as the beam's own designator gives one.
A.beam_hunt = function(player, surface, planet, area, targets)
  local lt, rb = area.left_top or area[1], area.right_bottom or area[2]
  local a = { left_top = { x = lt.x or lt[1], y = lt.y or lt[2] }, right_bottom = { x = rb.x or rb[1], y = rb.y or rb[2] } }
  return BM.order(player, surface, planet, a, "enemy", nil, targets)
end
-- ... and a demolisher only when the photons there are (spare: what is left of them for the next
-- one; nil at first) take it all the way. Returns the hunt's target, or nil and why not
-- ({ never } or { ready, need }, as the other weapons say it), and what is spare after it.
A.beam_worm = function(force, planet, su, spare)
  if spare == nil then spare = BM.available(force, planet) or 0 end
  local seconds, need = BA.worm_need(force, planet, su, game.tick)
  if not seconds then return nil, { never = true }, spare end
  if need > spare then return nil, { ready = math.floor(spare), need = math.ceil(need) }, spare end
  local ok, head = pcall(function() return su.segments[1].entity end)
  return { e = ok and head or nil, su = su, unit = "su" .. su.unit_number, kind = "demolisher" }, nil, spare - need
end

-- A note for the status window: the beam is chosen for the automatic strikes on a planet, and no
-- predictor of the force works (they rest until one does).
function BA.paused_note(force, planet)
  for _, kind in ipairs(A.KINDS) do
    if A.waits_for_predictor(force, planet, kind, "auto") then return { "iosys-gui.auto-no-predictor" } end
  end
  return nil
end

-- Every second (from control.lua).
function BA.tick(tick)
  local auto, states = storage.gazer_auto, storage.beam_auto
  if not (auto and states) then return end
  mark_hunted(tick)
  if not (next(auto.pick) or next(states)) then return end
  local keys, seen = {}, {}
  for k in pairs(auto.pick) do keys[#keys + 1] = k; seen[k] = true end
  for k in pairs(states) do
    if not seen[k] then keys[#keys + 1] = k end
  end
  table.sort(keys) -- (the same order for every player in multiplayer)
  for _, k in ipairs(keys) do pass(k, tick) end
end

-- A whole number with its thousands apart ("12,500").
local function whole(v)
  local s = string.format("%d", math.floor((v or 0) + 0.5))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (out:gsub("^,", ""))
end

-- For the status window: what the beam is doing for each kind of target it is chosen for on a
-- planet -- kind -> a note (beams at work there, or resting until the photons are back); nil when
-- there is nothing to say.
function BA.notes(force, planet)
  local k = force.index .. ":" .. planet
  local st = storage.beam_auto and storage.beam_auto[k]
  if not st then return nil end
  local out
  local g = BM.auto_group(k)
  local n = {}
  for _, p in ipairs(g and g.parts or {}) do
    local kind = p.target and p.target.kind
    if kind then n[kind] = (n[kind] or 0) + 1 end
  end
  for _, kind in ipairs({ "static", "moving", "demolisher" }) do
    if beam_choice(force, planet, kind) then
      local note
      if st.why == "photons" then
        note = { "iosys-gui.auto-beam-charging", whole(st.have), whole(st.need) }
      elseif n[kind] then
        note = { "iosys-gui.auto-beams", n[kind] }
      elseif kind == "demolisher" and st.worm then
        -- (a demolisher in sight that is left alone: too few photons for it, or none would do)
        note = st.worm.never and { "iosys-gui.auto-beam-never" }
          or { "iosys-gui.auto-beam-worm-photons", whole(st.worm.have), whole(st.worm.need) }
      end
      if note then
        out = out or {}
        out[kind] = note
      end
    end
  end
  return out
end

return BA
