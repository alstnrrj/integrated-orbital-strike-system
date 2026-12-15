-- Visual effects drawn by the script (hatch launch, incoming rod, thunderstrike warning).
local S = require("shared")
local U = require("scripts.util")
local R = require("scripts.registry")
local W = require("scripts.weapons")
local RT = require("scripts.reticle")

local FX = {}

function FX.init()
  storage.fx = storage.fx or {}
  storage.fx_queue = storage.fx_queue or {}
  storage.launches = storage.launches or {}
  storage.sound_queue = storage.sound_queue or {}
  storage.fx_glows = storage.fx_glows or {}
end

local function kill(obj) if obj and obj.valid then obj.destroy() end end

------------------------------------------------------------------------------------------------
-- Platform side: the hatch animation and the launch sounds
------------------------------------------------------------------------------------------------
function FX.hatch_launch(entity, ammo)
  local surface = entity.surface
  local tick = game.tick
  rendering.draw_animation({
    animation = "iosys-bombarder-fire",
    target = entity,
    surface = surface,
    time_to_live = 100,
    animation_offset = (100 - tick % 100) % 100,
    render_layer = "higher-object-under",
  })
  FX.play_for_viewers(surface, entity.position, "iosys-hatch-release")
  FX.play_for_viewers(surface, entity.position, "iosys-bombarder-launch")
end

------------------------------------------------------------------------------------------------
-- Planet side: warning, shadow growing darker, the rod coming down
------------------------------------------------------------------------------------------------
-- Players of the force who want to see the impact warning for this kind of order
-- (per-player setting: single shots only, all strikes, or none).
-- weapon: "kinetic", "thunder", ... (each has its own setting; its default is in the weapon's
-- definition).
local function warning_default(weapon) return W.get(weapon).warning_default end
function FX.warning_players(force, mode, weapon)
  weapon = weapon or "kinetic"
  local list = {}
  for _, p in pairs(force.connected_players) do
    local v = U.player_setting(p, "iosys-strike-warning-" .. weapon, warning_default(weapon))
    if v == "all" or (v == "single" and (mode or "single") == "single") then list[#list + 1] = p end
  end
  return list
end

-- Of those, the ones who also want the countdown number for this weapon.
local function countdown_players(viewers, weapon)
  local list = {}
  for _, p in pairs(viewers) do
    -- (what the setting starts with, as in settings.lua: on for the rods, off for the bolts)
    if U.player_setting(p, "iosys-countdown-" .. weapon, weapon ~= "thunder") then list[#list + 1] = p end
  end
  return list
end

-- Those players by the decimal places they chose for it (iosys-countdown-digits): a number is drawn
-- for each choice. Its key in the strike's or bolt's table: the whole seconds keep the old key
-- (saves from before the setting), the others get the places after it.
local function countdown_groups(players)
  local groups = {}
  for _, p in pairs(players) do
    local d = U.countdown_digits(p)
    groups[d] = groups[d] or {}
    groups[d][#groups[d] + 1] = p
  end
  return groups
end
local TEXT_KEYS = { [0] = "text", "text1", "text2", "text3" }                     -- (a rod's, in its renders)
local WARN_KEYS = { [0] = "warn_text", "warn_text1", "warn_text2", "warn_text3" } -- (a bolt's)
-- A strike or bolt remembers the places its numbers were drawn with (`counting`: a list, or false
-- for none), so every tick of its flight looks only for those. One from an older save (nil, or true)
-- looks for all of them.
local ALL_DIGITS = { 0, 1, 2, 3 }
local COUNTDOWN_EVERY = U.COUNTDOWN_EVERY

local MAP_SPOT_MIN = 3 -- tiles: smallest landing spot drawn on the map

-- Area orders on the zoomed-out map: one bright outline around the targets fired at once, from the
-- order until the last of its shots has landed (or it is cancelled). What waits in the queue gets a
-- dashed outline instead (FX.wait_marks).
function FX.order_outline(order)
  if order.mode == "single" then return end
  local surface = game.surfaces[order.surface_index]
  local force = game.forces[order.force_index]
  if not (surface and force) then return end
  local viewers = FX.warning_players(force, order.mode, order.weapon)
  if #viewers == 0 then return end
  -- the targets fired at once (not the ones waiting in the queue or cancelled)
  local n = order.next - 1
  if n <= 0 then return end
  local r, _, color = W.get(order.weapon).mark_style(order)
  local objs = {}
  for _, sg in pairs(U.edge_segments(order.targets, n, r)) do
    objs[#objs + 1] = rendering.draw_line({
      color = color, width = 3, from = { x = sg[1], y = sg[2] }, to = { x = sg[3], y = sg[4] },
      surface = surface, players = viewers, render_mode = "chart",
    })
  end
  storage.order_outlines = storage.order_outlines or {}
  storage.order_outlines[#storage.order_outlines + 1] = { order_id = order.id, objs = objs, tick = game.tick }
end

-- Orders waiting in the queue: dashed marks in the weapon's own colour (like the warnings and the
-- designator preview) for what has not been fired yet, on the ground and on the map, until the order
-- leaves the queue (all fired or cancelled). Dashed: every other short line of the outline. A single shot gets the same rings as its warning (a rod: outer ring and
-- filled centre), an area order one outline around its waiting targets.
function FX.wait_marks(order)
  local surface = game.surfaces[order.surface_index]
  local force = game.forces[order.force_index]
  if not (surface and force) then return end
  -- one outline per order: everyone sees it unless their warnings for this weapon are off
  local viewers = {}
  for _, p in pairs(force.connected_players) do
    local v = U.player_setting(p, "iosys-strike-warning-" .. order.weapon, warning_default(order.weapon))
    if v ~= "none" then viewers[#viewers + 1] = p end
  end
  if #viewers == 0 then return end
  -- (nothing fired yet: the order's own list, whose circles were just worked out for the lighter
  -- effects -- U.edge_segments gets them again)
  local waiting = order.targets
  if order.next > 1 then
    waiting = {}
    for i = order.next, #order.targets do waiting[#waiting + 1] = order.targets[i] end
  end
  if #waiting == 0 then return end
  -- the weapon's mark: radius, filled centre (a rod) and colour
  local r, core, color = W.get(order.weapon).mark_style(order)
  local single = order.mode == "single"
  local objs = {}
  for k, sg in ipairs(U.edge_segments(waiting, #waiting, r)) do
    if k % 2 == 1 then
      local line = { color = color, width = 2, from = { x = sg[1], y = sg[2] }, to = { x = sg[3], y = sg[4] },
        surface = surface, players = viewers, draw_on_ground = true }
      objs[#objs + 1] = rendering.draw_line(line)
      -- and on the map, a little wider (map lines keep their width in pixels)
      line.render_mode = "chart"
      line.draw_on_ground = nil
      line.width = 3
      objs[#objs + 1] = rendering.draw_line(line)
    end
  end
  if single and core then
    objs[#objs + 1] = rendering.draw_circle({
      color = { 0.35, 0.03, 0.02, 0.25 }, radius = core, filled = true,
      target = waiting[1], surface = surface, draw_on_ground = true, players = viewers,
    })
  end
  storage.wait_marks = storage.wait_marks or {}
  storage.wait_marks[order.id] = objs
end

local function clear_wait_marks(live)
  for id, objs in pairs(storage.wait_marks or {}) do
    if not live[id] then
      for _, obj in pairs(objs) do if obj.valid then obj.destroy() end end
      storage.wait_marks[id] = nil
    end
  end
end

-- Removes the outlines of orders with nothing left to land, and the waiting marks of orders no
-- longer in the queue (called every 30 ticks).
function FX.cleanup_outlines()
  local queued = {}
  for _, planets in pairs(storage.queues or {}) do
    for _, orders in pairs(planets) do
      for _, o in pairs(orders) do queued[o.id] = true end
    end
  end
  if storage.wait_marks and next(storage.wait_marks) then clear_wait_marks(queued) end
  local list = storage.order_outlines
  if not (list and list[1]) then return end
  local live = {}
  for id in pairs(queued) do live[id] = true end
  for _, s in pairs(storage.strikes or {}) do if s.order_id then live[s.order_id] = true end end
  for _, l in pairs(storage.launches or {}) do if l.strike and l.strike.order_id then live[l.strike.order_id] = true end end
  for _, b in pairs(storage.bolts or {}) do if b.order_id then live[b.order_id] = true end end
  local keep = {}
  for _, o in pairs(list) do
    if live[o.order_id] or game.tick - o.tick < 30 then
      keep[#keep + 1] = o
    else
      for _, obj in pairs(o.objs) do if obj.valid then obj.destroy() end end
    end
  end
  storage.order_outlines = keep
end

function FX.kinetic_incoming(strike, surface, force)
  local a = S.strike_ammo(strike) -- (an accelerated rod: twice the radii)
  -- (a rod that follows an enemy: its marks sit on that enemy, and it counts as a single shot)
  local fe = strike.follow and strike.follow.entity
  local followed = fe ~= nil and fe.valid
  local pos = followed and fe or strike.position
  local mode = strike.follow and "single" or strike.mode
  local r = {}
  -- (the countdown numbers it has to keep up, by their decimal places: see ALL_DIGITS)
  strike.counting = false
  local viewers = FX.warning_players(force, mode, "kinetic")
  -- (an asteroid a player aimed: a mark of its own in place of the ring and the core -- RT.rock)
  local rock = a.asteroid and strike.aimed and not followed and (mode == "single" or not mode)
  if #viewers > 0 and rock then
    local marks = {}
    for _, chart in ipairs({ false, true }) do
      RT.rock(marks, RT.base(surface, viewers, chart), strike.position, a.outer_radius, a.core_radius, RT.ROCK_LINE,
        RT.rock_color(S, strike.asteroid), a.asteroid, chart)
    end
    for i, obj in ipairs(marks) do r["mark" .. i] = obj end
  end
  if #viewers > 0 and not rock then
    -- a single shot gets a bold ring; in area strikes the many overlapping rings are thin and faint
    local single = mode == "single" or not mode
    -- (an accelerated rod: its ring in the lightning's blue, as its preview)
    local edge = a.accel and { 0.3, 0.65, 1, 0.9 } or { 0.9, 0.12, 0.08, 0.9 }
    r.ring = rendering.draw_circle({
      color = single and edge or { 0.9, 0.12, 0.08, 0.25 }, radius = a.outer_radius,
      width = single and 3 or 2, filled = false,
      target = pos, surface = surface, draw_on_ground = true, players = viewers,
    })
    r.core = rendering.draw_circle({
      color = { 0.35, 0.03, 0.02, 0.25 }, radius = a.core_radius, filled = true,
      target = pos, surface = surface, draw_on_ground = true, players = viewers,
    })
    -- on the zoomed-out map: a filled spot where it will land; single shots also get their blast
    -- ring (area strikes get one outline for the whole order, FX.order_outline)
    r.map = rendering.draw_circle({
      color = { 0.6, 0.06, 0.04, 0.4 }, radius = math.max(MAP_SPOT_MIN, a.core_radius), filled = true,
      target = pos, surface = surface, players = viewers, render_mode = "chart",
    })
    if single then
      r.map_ring = rendering.draw_circle({
        color = edge, radius = a.outer_radius, width = 3, filled = false,
        target = pos, surface = surface, players = viewers, render_mode = "chart",
      })
    end
    -- a shot a player aimed: the rod's crosshair on its ring (and an accelerated rod's band beyond it),
    -- on the ground and on the map
    if single and strike.aimed and not followed then
      local marks = {}
      for _, chart in ipairs({ false, true }) do
        local base = RT.base(surface, viewers, chart)
        RT.rod(marks, base, strike.position, a.outer_radius, a.core_radius, edge, { 0.9, 0.12, 0.08, 0.9 }, chart)
        if a.accel then RT.dashed(marks, base, strike.position, a.band_radius, RT.ACCEL_BAND, chart) end
      end
      for i, obj in ipairs(marks) do r["mark" .. i] = obj end
    end
  end
  if #viewers > 0 then
    for d, counting in pairs(countdown_groups(countdown_players(viewers, "kinetic"))) do
      strike.counting = strike.counting or {}
      strike.counting[#strike.counting + 1] = d
      r[TEXT_KEYS[d]] = rendering.draw_text({
        text = U.countdown_text(strike.impact_tick - game.tick, d), color = { 1, 0.3, 0.2 }, scale = 3,
        target = followed and { entity = fe, offset = { 0, -1 } } or { x = pos.x, y = pos.y - 1 },
        surface = surface, alignment = "center", vertical_alignment = "middle",
        players = counting,
      })
    end
  end
  -- the shadow is part of the falling rod and always shows
  -- (a falling asteroid draws its own, the rock's shape, once it can be seen: asteroid_fall below)
  if not a.asteroid then
    r.shadow = rendering.draw_sprite({
      sprite = "iosys-shadow-blob", target = pos, surface = surface, render_layer = "ground-patch-higher2",
      x_scale = a.outer_radius / 2, y_scale = a.outer_radius / 2 * 0.6, tint = { 0.05, 0.05, 0.05, 0.05 },
    })
  end
  strike.renders = r
end

-- A warning before there is a strike (the catalyst flowing into an asteroid, scripts/slinger.lua): its
-- numbers kept up as a strike's are, and all of it taken away.
function FX.warning_tick(s, tick)
  local r, digits = s.renders, s.counting
  if not r or digits == false then return end
  local left = s.impact_tick - tick
  if type(digits) ~= "table" then digits = ALL_DIGITS end
  for i = 1, #digits do
    local d = digits[i]
    if left % COUNTDOWN_EVERY[d] == 0 then
      local o = r[TEXT_KEYS[d]]
      if o and o.valid then o.text = U.countdown_text(left, d) end
    end
  end
end
function FX.warning_clear(s)
  for _, o in pairs(s.renders or {}) do if o.valid then o.destroy() end end
  s.renders = nil
end

local FALL = 18 -- ticks of visible fall at the end of the flight

-- Fall whoosh: every rod plays its own, ending as it lands. Rods of one area strike that land
-- at the same moment (one row) play it once.
-- (an accelerated rod's is faster, as its visible fall)
local function whistle_ticks(a) return a.accel and S.ACCEL.whistle or S.ROD_WHISTLE end

local function start_whistle(s, tick)
  local a = S.strike_ammo(s)
  if s.mode and s.mode ~= "single" and s.order_id then
    storage.whistle_rows = storage.whistle_rows or {}
    local key = s.order_id .. ":" .. s.impact_tick
    if storage.whistle_rows[key] then return end
    storage.whistle_rows[key] = s.impact_tick + 60
  end
  local surface = game.surfaces[s.surface_index]
  if surface then
    FX.play_for_viewers(surface, s.position, a.sound_fall, nil, "whoosh")
  end
end

-- Falling rod: the sprite is 3.6 tiles tall (3 tiles at 1.2x), so its lower (leading) end is 1.8 tiles
-- below its centre. The re-entry streak (24 tiles tall, brightest at the bottom) trails above that end.
local ROD_TIP = 1.8
local STREAK_DY = ROD_TIP - 12

-- An asteroid of the Asteroid Slinger falling (S.SLINGER; user, 2026-12-06, redone 2026-12-10:
-- tools/asteroid_hot_front.py gif metallic big 15 split thruster): seen for its last visible ticks, coming
-- down at fall_speed from higher up the bigger it is, angle degrees from straight down from the upper
-- left, everything of it turned as much. It shows small and see-through and grows evenly to its own size
-- and solid, then only comes down, never turning (its look unturned). Behind it its fire, its own up to
-- the seam and its size's tail past it; over it its hot front and the glow under it; its shadow (the
-- rock's shape) coming in at a slant, large and faint high up; dark smoke along its fire, under it;
-- orange light on it and on the ground, a pale one under it. Its sound once as it shows. Positions every
-- tick, sizes and colours every third tick (they change slowly).
local PIC = require("prototypes.asteroid_fall_pictures")
local looks_data
-- (the look it was held in, unturned: its key in PIC.looks, and which of the asteroid's looks that is)
local function fall_look(s, size)
  if not looks_data then
    local m = prototypes.mod_data and prototypes.mod_data[S.SLINGER_LOOKS]
    looks_data = m and m.data or {}
  end
  local l = looks_data[s.asteroid]
  local key = l and s.look and l[s.look]
  key = key and key:match("^(.-)@")
  local idx
  if key then
    for i, v in ipairs(l) do if v == key .. "@0" then idx = i break end end
  end
  if key and PIC.looks[key] then return key, idx, true end
  -- (another mod's asteroid: a metallic one's fire, and no hot front on a rock of another shape)
  return "metallic-" .. size .. "-01", nil, false
end

local function asteroid_fall(s, r, a, left)
  local SL = S.SLINGER
  local size = a.asteroid
  local vis = SL.visible[size] or SL.visible.big
  if left > vis or left < 0 then return end
  local surface = game.surfaces[s.surface_index]
  if not surface then return end
  local at = s.position
  local h = left * SL.fall_speed
  local p = 1 - left / vis                        -- 0 when it shows .. 1 at the touch
  local alpha = math.min(1, p / SL.solid)
  local k = SL.grow + (1 - SL.grow) * alpha       -- (its own size: the pictures are drawn at it)
  local heat = SL.heat + (1 - SL.heat) * p
  local ang = math.rad(SL.angle)
  local cs, sn = math.cos(ang), math.sin(ang)
  -- (an offset of its straight-down pictures, turned with them: up goes up and to the left)
  local function turn(dx, dy) return dx * cs + dy * sn, -dx * sn + dy * cs end
  local rock = { x = at.x - h * sn / cs, y = at.y - h }
  local function off(d)
    local x, y = turn(d[4] * k, d[5] * k)
    return { x = rock.x + x, y = rock.y + y }
  end
  local key = s.fall_key
  local look = key and PIC.looks[key]
  local tail = PIC.tails[size] or PIC.tails.big
  local rw = 0.62 * (SL.picture[size] or 304) / 32 * (SL.rock_scale[size] or 0.5) * k   -- the rock's width, tiles
  local lw = rw * (SL.light_scale[size] or 3)                                -- (its lights' as when drawn larger)
  local fx_, fy_ = turn(0, rw * 0.45)
  local front_at = { x = rock.x + fx_, y = rock.y + fy_ }
  local shadow = { x = at.x + h * SL.slant[1], y = at.y + h * SL.slant[2] }
  local ori = 1 - SL.angle / 360
  local fresh = not (r.rock and r.rock.valid)
  if fresh then
    local own
    key, s.fall_look, own = fall_look(s, size)
    s.fall_key = key
    look = PIC.looks[key]
    local sprite = S.HELD_SPRITE .. tostring(s.asteroid) .. (s.fall_look and ("-" .. s.fall_look) or (s.look and ("-" .. s.look) or ""))
    if not helpers.is_valid_sprite_path(sprite) then sprite = S.HELD_SPRITE .. tostring(s.asteroid) end
    if not helpers.is_valid_sprite_path(sprite) then sprite = "entity/medium-metallic-asteroid" end
    -- (made in this order: drawn in it -- shadow, fire under the rock, its hot front over it)
    r.rock_shadow = rendering.draw_sprite({ sprite = sprite, target = shadow, surface = surface,
      render_layer = "ground-patch-higher2", orientation = ori })
    r.ground_light = rendering.draw_light({ sprite = "utility/light_medium", target = at, surface = surface })
    r.tail = rendering.draw_animation({ animation = S.ASTEROID_FALL .. "tail-" .. size, target = off(tail),
      surface = surface, render_layer = "air-object", orientation = ori })
    if look then
      r.front = rendering.draw_sprite({ sprite = S.ASTEROID_FALL .. "front-" .. key, target = off(look.front),
        surface = surface, render_layer = "air-object", orientation = ori })
    end
    r.rock = rendering.draw_sprite({ sprite = sprite, target = rock, surface = surface, render_layer = "air-object",
      orientation = ori })
    if look and own then
      r.hot = rendering.draw_sprite({ sprite = S.ASTEROID_FALL .. "hot-" .. key, target = off(look.hot),
        surface = surface, render_layer = "air-object", orientation = ori })
    end
    r.rock_light = rendering.draw_light({ sprite = "utility/light_medium", target = rock, surface = surface,
      color = { 1, 0.47, 0.16 } })
    r.front_light = rendering.draw_light({ sprite = "utility/light_medium", target = front_at, surface = surface,
      color = { 1, 0.85, 0.5 } })
    -- its sound, once (it rises as it comes down: as long as it is seen)
    if not s.fall_sounded then
      s.fall_sounded = true
      FX.play_for_viewers(surface, at, SL.sound_fall .. size)
    end
  else
    r.rock.target = rock
    if r.rock_shadow.valid then r.rock_shadow.target = shadow end
    if r.tail and r.tail.valid then r.tail.target = off(tail) end
    if r.front and r.front.valid then r.front.target = off(look.front) end
    if r.hot and r.hot.valid then r.hot.target = off(look.hot) end
    if r.rock_light.valid then r.rock_light.target = rock end
    if r.front_light.valid then r.front_light.target = front_at end
  end
  if fresh or left % 3 == 0 then
    local c = alpha
    r.rock.x_scale, r.rock.y_scale = k, k
    r.rock.color = { c, c, c, c }
    if r.rock_shadow.valid then
      local hh = left / vis                       -- (1 high up .. 0 at the touch)
      local sk = k * (1 + SL.shadow_spread * hh)
      local sa = (0.3 + 0.45 * p * p) * (1 - SL.shadow_fade * hh)
      r.rock_shadow.x_scale, r.rock_shadow.y_scale = sk, sk
      r.rock_shadow.color = { 0, 0, 0, sa }
    end
    -- (the fire's own part wavers a little, slowly; added light: colour times strength)
    local flick = 0.93 + 0.04 * math.sin(left * 0.14) + 0.03 * math.sin(left * 0.38)
    if r.tail and r.tail.valid then
      r.tail.x_scale, r.tail.y_scale = k, k
      r.tail.color = { alpha, alpha, alpha, alpha }
    end
    if r.front and r.front.valid then
      local f = alpha * alpha * 0.9 * flick
      r.front.x_scale, r.front.y_scale = k, k
      r.front.color = { f, f, f, f }
    end
    if r.hot and r.hot.valid then
      local f = heat * alpha
      r.hot.x_scale, r.hot.y_scale = k, k
      r.hot.color = { f, f, f, f }
    end
    if r.rock_light.valid then
      r.rock_light.scale = lw * 0.25
      r.rock_light.intensity = alpha * heat * 0.9
    end
    if r.ground_light.valid then
      r.ground_light.scale = lw * 0.2 * (0.5 + 0.5 * p)
      r.ground_light.intensity = 0.1 + 0.8 * p * p
      r.ground_light.color = { 1, 0.55, 0.2 }
    end
    if r.front_light.valid then
      r.front_light.scale = lw * 0.12
      r.front_light.intensity = alpha * heat
    end
  end
  -- smoke along its fire, from just behind the rock to the tail's end, as solid as the rock is now
  local lv = math.floor(alpha * SL.smoke_levels + 0.5)
  if lv >= 1 and left % SL.smoke_every == 0 then
    local seam = PIC.seams[size] or PIC.seams.big
    for _ = 1, SL.smoke_puffs do
      local back = (seam.R * 0.5 + math.random() * (seam.R * 0.5 + seam.tail)) * k
      local x, y = turn(0, -back)
      surface.create_trivial_smoke({ name = S.ASTEROID_SMOKE .. size .. "-" .. lv, position = {
        x = rock.x + x + (math.random() - 0.5) * 0.6 * seam.W * k,
        y = rock.y + y + (math.random() - 0.5) * 0.6 * seam.W * k } })
    end
  end
end

local function update_strike(s, tick)
  local r = s.renders
  if not r then return end
  local a = S.strike_ammo(s)
  local fall = a.accel and S.ACCEL.fall_ticks or FALL
  local flight = s.impact_tick - s.fire_tick
  local t = tick - s.fire_tick
  local p = math.min(1, t / flight)
  local left = s.impact_tick - tick
  -- the shadow shrinks slowly: every sixth tick is enough (in the last ticks too: it hardly changes then)
  if t % 6 == 0 and r.shadow and r.shadow.valid then
    local scale = (a.outer_radius * (1 - p) + (a.core_radius + 0.5) * p) / 2
    local alpha = 0.05 + 0.75 * p * p
    r.shadow.x_scale = scale
    r.shadow.y_scale = scale * 0.6
    r.shadow.color = { alpha * 0.05, alpha * 0.05, alpha * 0.05, alpha }
  end
  -- countdown numbers, each as often as its decimal places need (on the ticks its shown value changes)
  local digits = s.counting
  if digits ~= false then
    if type(digits) ~= "table" then digits = ALL_DIGITS end
    for i = 1, #digits do
      local d = digits[i]
      if left % COUNTDOWN_EVERY[d] == 0 then
        local o = r[TEXT_KEYS[d]]
        if o and o.valid then o.text = U.countdown_text(left, d) end
      end
    end
  end
  -- the whistle of the falling rod ends as it lands
  if a.sound_fall and not s.whistled and left <= whistle_ticks(a) then
    s.whistled = true
    start_whistle(s, tick)
  end
  if a.asteroid then
    asteroid_fall(s, r, a, left)
  elseif left <= fall and left >= 0 then
    local surface = game.surfaces[s.surface_index]
    local h = 45 * left / fall
    -- (a rod that follows an enemy falls where that enemy was last seen)
    local at = s.follow and s.follow.last or s.position
    local pos = { x = at.x, y = at.y - h - 1.2 }
    if not (r.rod and r.rod.valid) then
      r.rod = rendering.draw_sprite({ sprite = a.fall_sprite, target = pos, surface = surface, render_layer = "air-object", x_scale = 1.2, y_scale = 1.2 })
      r.streak = rendering.draw_sprite({ sprite = "iosys-reentry-streak", target = { x = pos.x, y = pos.y + STREAK_DY }, surface = surface, render_layer = "air-object", x_scale = 2.5, y_scale = 6, tint = a.streak_tint })
      -- (an accelerated rod: a larger light in its lightning's colour, flickering -- below)
      r.glow = rendering.draw_light({ sprite = "utility/light_medium", target = { x = pos.x, y = pos.y + ROD_TIP }, surface = surface,
        scale = a.accel and 2 or 0.8, intensity = a.accel and 1 or 0.4, color = a.glow_color or { 1, 0.6, 0.3 } })
    else
      r.rod.target = pos
      if r.glow.valid then
        r.glow.target = { x = pos.x, y = pos.y + ROD_TIP }
        if a.accel then r.glow.intensity = (left % 2 == 0) and 1 or 0.45 end
      end
    end
    if r.streak and r.streak.valid then r.streak.target = { x = pos.x, y = pos.y + STREAK_DY } end
  end
end

function FX.clear_strike(s)
  if s.renders then for _, obj in pairs(s.renders) do kill(obj) end end
  s.renders = nil
end

-- Plays a sound for every player looking at this surface near the position, in remote view too.
-- Not positional: the volume falls off with the distance from what the player is looking at.
-- Impact rod sound choice of a player (setting "iosys-rod-sound"): "new" or "legacy", each with the
-- fall whoosh or "-no-whoosh" (the whoosh had its own setting before 2.0.0).
-- who: nil = everyone; "new" / "legacy" = players with that kind of impact sound; "whoosh" = players
-- who hear the fall whoosh.
local function hears(p, who)
  if not who then return true end
  local mode = U.player_setting(p, "iosys-rod-sound", "new")
  if who == "whoosh" then return mode == "new" or mode == "legacy" end
  if who == "new" then return mode == "new" or mode == "new-no-whoosh" end
  if who == "legacy" then return mode == "legacy" or mode == "legacy-no-whoosh" end
  return true
end

function FX.play_for_viewers(surface, position, path, volume, who)
  if not (surface and helpers.is_valid_sound_path(path)) then return end
  local range = S.THUNDER.sound_range
  for _, p in pairs(game.connected_players) do
    if p.surface == surface and hears(p, who) then
      local dx, dy = p.position.x - position.x, p.position.y - position.y
      local d = math.sqrt(dx * dx + dy * dy)
      if d <= range then
        local v = (volume or 1) * (1 - 0.8 * d / range)
        p.play_sound({ path = path, volume_modifier = v })
      end
    end
  end
end

-- Explosions scattered over the area after an impact, more of them near the middle,
-- going off from the inside out.
-- Orange flash where a rod lands: a glowing sprite added on top of the ground, so it shows by day
-- and with night vision too, and a light for the dark. Three layers that end one after another,
-- so it flares up and fades.
local FLASH_LAYERS = { { ttl = 6, size = 1, bright = 0.55 }, { ttl = 12, size = 0.75, bright = 0.45 }, { ttl = 21, size = 0.5, bright = 0.4 } }
local LIGHT_SPRITE_TILES = 9 -- "utility/light_medium" is about this many tiles across at scale 1
-- color (optional): { r, g, b } instead of the orange (an accelerated rod's white blue, FX.ACCEL_FLASH).
FX.ACCEL_FLASH = { 0.75, 0.88, 1 }
function FX.impact_flash(surface, position, radius, color)
  local scale = radius * 2 / LIGHT_SPRITE_TILES
  local cr, cg, cb = 1, 0.55, 0.2
  if color then cr, cg, cb = color[1], color[2], color[3] end
  for _, l in pairs(FLASH_LAYERS) do
    local b = l.bright
    -- alpha 0 with the colour kept: drawn additively
    rendering.draw_sprite({
      sprite = "utility/light_medium", target = position, surface = surface,
      x_scale = scale * l.size, y_scale = scale * l.size, tint = { cr * b, cg * b, cb * b, 0 },
      render_layer = "air-object", time_to_live = l.ttl,
    })
    rendering.draw_light({
      sprite = "utility/light_medium", target = position, surface = surface,
      scale = scale * l.size, intensity = 1, color = color or { 1, 0.6, 0.25 }, time_to_live = l.ttl,
    })
  end
end

local SCATTER_NAMES = { "iosys-quiet-big-explosion", "iosys-quiet-medium-explosion" }
function FX.scatter_explosions(surface, position, radius, scatter)
  storage.fx_queue = storage.fx_queue or {}
  local names = scatter.names or SCATTER_NAMES
  for _ = 1, scatter.count do
    local u = math.random()
    local r = radius * 0.9 * u ^ 1.6
    local ang = math.random() * 2 * math.pi
    storage.fx_queue[#storage.fx_queue + 1] = {
      tick = game.tick + 2 + math.floor(scatter.spread * r / radius) + math.random(0, 6),
      surface_index = surface.index,
      position = { x = position.x + r * math.cos(ang), y = position.y + r * math.sin(ang) },
      -- scatter.clean: the copies without stone particles (impact effect optimization on)
      name = names[math.random(1, #names)] .. (scatter.clean and "-clean" or ""),
    }
  end
end

function FX.cleanup_flash_rows(tick)
  storage.flash_rows, storage.flash_lights = nil, nil -- 1.3.0 test builds
  for _, name in pairs({ "whistle_rows" }) do
    local rows = storage[name]
    if rows then
      for k, until_tick in pairs(rows) do
        if tick > until_tick then rows[k] = nil end
      end
    end
  end
  storage.whistles = nil -- 1.3.0 test builds
end

-- A sound played later at a position (rod echoes).
function FX.queue_sound(surface, position, path, tick, who)
  storage.sound_queue = storage.sound_queue or {}
  storage.sound_queue[#storage.sound_queue + 1] = { tick = tick, surface_index = surface.index, position = position, path = path, who = who }
end

local function run_sound_queue(tick)
  local q = storage.sound_queue
  if not (q and q[1]) then return end
  U.keep_if(storage.sound_queue, function(e)
    if tick >= e.tick then
      local surface = game.surfaces[e.surface_index]
      if surface then FX.play_for_viewers(surface, e.position, e.path, nil, e.who) end
    else
      return true
    end
    return false
  end)
end

------------------------------------------------------------------------------------------------
-- Thunderstrike: core flash and ground warning
------------------------------------------------------------------------------------------------
-- Sound for players watching this platform through the targeting HUD camera (and not standing there).
-- Overlapping shots within a few ticks play once.
function FX.camera_sound(surface, paths)
  if not (surface and storage.players) then return end
  for _, p in pairs(game.connected_players) do
    local st = storage.players[p.index]
    if st and st.cam_surface == surface.index and not st.cam_closed and p.surface ~= surface
      and p.gui.screen.iosys_hud and (game.tick - (st.cam_sound_tick or -100)) >= 12 then
      st.cam_sound_tick = game.tick
      for _, path in pairs(paths) do
        p.play_sound({ path = path, volume_modifier = 0.4 })
      end
    end
  end
end

-- A core's discharge heard through the HUD camera (the arcs' own sound is heard only on the
-- platform): the core's crackle when it starts, the lightning attractor's charge when it ends. Each
-- at most once in 12 ticks for each player, counted apart (key) so a short discharge has both.
local function camera_once(surface, path, key)
  if not storage.players then return end
  for _, p in pairs(game.connected_players) do
    local st = storage.players[p.index]
    if st and st.cam_surface == surface.index and not st.cam_closed and p.surface ~= surface
      and p.gui.screen.iosys_hud and (game.tick - (st[key] or -100)) >= 12 then
      st[key] = game.tick
      p.play_sound({ path = path, volume_modifier = 0.4 })
    end
  end
end

-- quiet: without its sound for the HUD camera (played with something else: scripts/kinetic.lua).
-- sound: instead of the discharge (an accelerated rod's: the lightning attractor taking a bolt).
local function core_flash(entity, kind, quiet, sound)
  local color = U.thunder_color(nil, kind)
  rendering.draw_light({
    sprite = "utility/light_medium", target = entity, surface = entity.surface,
    scale = 12, intensity = 1, color = color, time_to_live = 30,
  })
  -- the core itself glows in the bolt colour
  rendering.draw_animation({
    animation = "iosys-core-glow", target = entity, surface = entity.surface,
    time_to_live = 30, tint = color, render_layer = "higher-object-above",
    animation_offset = game.tick % 80,
  })
  sound = sound or "iosys-core-discharge"
  FX.play_for_viewers(entity.surface, entity.position, sound)
  if not quiet then FX.camera_sound(entity.surface, { sound }) end
end

------------------------------------------------------------------------------------------------
-- Impact rod induced acceleration (S.ACCEL): the cores' discharge, and the electricity along the
-- shockwave of the rod. The strands are the thunderstrike's bounce beams (blue, or the red sprite's).
------------------------------------------------------------------------------------------------
-- thick: the accelerated rod's own strands (twice as thick, drawn over its dust).
local function strand(surface, from, to, kind, ticks, thick)
  local red = kind == "red"
  surface.create_entity({
    name = thick and (red and S.ACCEL_BEAM_RED or S.ACCEL_BEAM) or (red and S.CHAIN_BEAM_RED or S.CHAIN_BEAM), position = from,
    source_position = from, target_position = to, duration = ticks,
  })
end

-- An accelerated rod fired: the lightning attractor taking a bolt (user, 2026-12-05), on the cores'
-- platforms, through the HUD camera and where it will land (scripts/kinetic.lua).
FX.ACCEL_FIRE_SOUND = "iosys-core-discharge-end"

-- Whether someone is looking at this spot (in remote view too), as near as a sound is heard.
local function seen(surface, position)
  local range = S.THUNDER.sound_range
  for _, p in pairs(game.connected_players) do
    if p.surface == surface then
      local dx, dy = p.position.x - position.x, p.position.y - position.y
      if dx * dx + dy * dy <= range * range then return true end
    end
  end
  return false
end

-- What is left of an accelerated rod's field over its crater on land (S.ACCEL.residual; a: its
-- S.accel_ammo numbers): a glow in its colour, layers of light that end one after another so it cools,
-- and short strands here and there for a while, fewer and shorter as it goes (put in the effect queue
-- now, drawn when their tick comes). Nothing if no one is near to see it.
function FX.accel_residual(surface, pos, a)
  local x, Rs = a.accel, S.ACCEL.residual
  if not (x and seen(surface, pos)) then return end
  local area = a.core_radius * Rs.area
  local scale = area * 2 * 2 / LIGHT_SPRITE_TILES
  local c, G = x.glow_color, Rs.glow
  local b, ttl = G.bright, Rs.delay + G.ticks
  storage.fx_glows = storage.fx_glows or {}
  storage.fx_glows[#storage.fx_glows + 1] = {
    start = game.tick + Rs.delay, color = c,
    sprite = rendering.draw_sprite({
      sprite = "utility/light_medium", target = pos, surface = surface,
      x_scale = scale, y_scale = scale, tint = { c[1] * b, c[2] * b, c[3] * b, 0 },
      render_layer = "air-object", time_to_live = ttl,
    }),
    light = rendering.draw_light({
      sprite = "utility/light_medium", target = pos, surface = surface,
      scale = scale, intensity = b * 3, color = c, time_to_live = ttl,
    }),
  }
  storage.fx_queue = storage.fx_queue or {}
  local q, start = storage.fx_queue, game.tick + Rs.delay
  local secs, t = Rs.ticks / 60, 0
  local lo, hi = Rs.long[1] * a.core_radius / 20, Rs.long[2] * a.core_radius / 20
  while true do
    local left = 1 - t / secs
    local rate = Rs.rate * left ^ 1.5 + Rs.rate_end
    t = t - math.log(1 - math.random()) / rate -- (when the next comes, as random as rain)
    if t >= secs then break end
    local r = area * math.sqrt(math.random())
    local ang, dir = math.random() * 2 * math.pi, math.random() * 2 * math.pi
    local long = (lo + (hi - lo) * math.random()) * (1 - 0.4 * t / secs)
    local from = { x = pos.x + r * math.cos(ang), y = pos.y + r * math.sin(ang) }
    q[#q + 1] = {
      tick = start + math.floor(t * 60), surface_index = surface.index, kind = x.kind,
      from = from, to = { x = from.x + long * math.cos(dir), y = from.y + long * math.sin(dir) },
    }
  end
end

-- A core gave its field to a rod: it flashes (with its discharge sound) and short strands leap from it.
local DISCHARGE_STRANDS = 5
function FX.accel_discharge(c, kind, quiet)
  local entity = c.entity
  if not (entity and entity.valid) then return end
  core_flash(entity, kind, quiet, FX.ACCEL_FIRE_SOUND)
  local p = entity.position
  for i = 1, DISCHARGE_STRANDS do
    local ang = (i + math.random()) * 2 * math.pi / DISCHARGE_STRANDS
    local r = S.THUNDER.core_half + 2 + math.random() * 3
    strand(entity.surface, { x = p.x, y = p.y }, { x = p.x + r * math.cos(ang), y = p.y + r * math.sin(ang) }, kind, 20)
  end
end

-- The shockwave of an accelerated rod goes by a ring (radius: its middle; x: the rod's S.ACCEL.rods
-- entry; list: what it hits there, as U.area_damage kept it): short strands from the wave to enemies
-- there, up to x.arcs of them spread evenly round the ring, and as many sparks along the dust.
function FX.accel_wave(surface, pos, radius, x, list, force)
  local A = S.ACCEL
  local found = {}
  for _, e in ipairs(list or {}) do
    local ent = e.e or e.entity
    local alive = ent and ent.valid and (e.unit == nil or (e.unit.valid and (e.unit.health or 1) > 0))
    if alive and ent.force and force.is_enemy(ent.force) then
      local p = ent.position
      found[#found + 1] = { x = p.x, y = p.y, a = math.atan2(p.y - pos.y, p.x - pos.x) }
    end
  end
  -- (evenly: sorted round the ring, every so many of them)
  table.sort(found, function(p, q) return p.a < q.a end)
  local n = math.min(x.arcs, #found)
  for i = 1, n do
    local t = found[math.floor((i - 1) * #found / n) + 1]
    local dx, dy = t.x - pos.x, t.y - pos.y
    local d = math.sqrt(dx * dx + dy * dy)
    local back = d > 0 and math.min(A.arc, d) / d or 0
    strand(surface, { x = t.x - dx * back, y = t.y - dy * back }, { x = t.x, y = t.y }, x.kind, A.arc_ticks, true)
  end
  -- sparks: short strands along the ring
  for i = 1, x.arcs do
    local ang = (i + math.random()) * 2 * math.pi / x.arcs
    local half = (1 + 2 * math.random()) / radius -- (2 to 6 tiles long)
    strand(surface, { x = pos.x + radius * math.cos(ang - half), y = pos.y + radius * math.sin(ang - half) },
      { x = pos.x + radius * math.cos(ang + half), y = pos.y + radius * math.sin(ang + half) }, x.kind, A.arc_ticks, true)
  end
  return n > 0 -- (whether it went by enemies: the rod's crackle, played by the caller once a rod)
end

-- The linked coils light up ring by ring from the outside in, each ring clockwise from twelve
-- o'clock, then the core flashes. More coils go faster. A sweep that is still running is not restarted.
local SWEEP_TIME = 45
local RING_GAP = 3 -- tiles; coils farther apart than this from the next one in are a new ring
-- The core's linked coils in sweep order ({ e, a, d, ring }), and the ticks between two of them.
local function sweep_order(c)
  local entity = c.entity
  local list = {}
  for _, coil in pairs((R.linked_coils(c))) do
    local dx, dy = coil.position.x - entity.position.x, coil.position.y - entity.position.y
    local ang = math.atan2(dx, -dy)
    if ang < 0 then ang = ang + 2 * math.pi end
    list[#list + 1] = { e = coil, a = ang, d = math.sqrt(dx * dx + dy * dy) }
  end
  if #list == 0 then return list, 0 end
  -- rings: sorted by distance, a gap of more than RING_GAP starts the next ring in
  table.sort(list, function(p, q) return p.d > q.d end)
  local ring = 1
  for i, item in pairs(list) do
    if i > 1 and list[i - 1].d - item.d > RING_GAP then ring = ring + 1 end
    item.ring = ring
  end
  table.sort(list, function(p, q)
    if p.ring ~= q.ring then return p.ring < q.ring end
    return p.a < q.a
  end)
  return list, math.min(3, SWEEP_TIME / #list)
end

function FX.core_discharge(c, kind)
  local entity = c.entity
  if not (entity and entity.valid) then return end
  local tick = game.tick
  if c.sweep_until and tick < c.sweep_until then return end
  local list, step = sweep_order(c)
  camera_once(entity.surface, "iosys-core-discharge", "cam_start_tick")
  if #list == 0 then
    core_flash(entity, kind, true)
    camera_once(entity.surface, "iosys-core-discharge-end", "cam_end_tick")
    return
  end
  storage.fx_sweep = storage.fx_sweep or {}
  local color = U.thunder_color(nil, kind)
  -- (each coil is reached by an arc from the one before it, across rings too, and the core by one
  -- from the last coil)
  for i, item in pairs(list) do
    storage.fx_sweep[#storage.fx_sweep + 1] = { tick = tick + math.floor((i - 1) * step), entity = item.e, color = color,
      arc = list[i - 1] and list[i - 1].e, kind = kind }
  end
  local done = tick + math.floor(#list * step) + 2
  storage.fx_sweep[#storage.fx_sweep + 1] = { tick = done, entity = entity, core = true, kind = kind, arc = list[#list].e }
  c.sweep_until = done
end

-- A coil linked to a core when it was built: one arc (the thunderstrike's bounce) from it to the core.
function FX.coil_linked(coil, c)
  local core = c.entity
  if not (coil.valid and core and core.valid) then return end
  strand(coil.surface, coil.position, core.position, nil, S.THUNDER.chain_beam_ticks)
end

-- A core built where coils were: an arc from it to each coil it took, in the order of its discharge.
function FX.core_linked(c)
  local entity = c.entity
  if not (entity and entity.valid) then return end
  local list, step = sweep_order(c)
  storage.fx_sweep = storage.fx_sweep or {}
  local tick = game.tick
  for i, item in pairs(list) do
    storage.fx_sweep[#storage.fx_sweep + 1] = { tick = tick + math.floor((i - 1) * step), entity = item.e, arc_from = entity }
  end
end

local function run_sweeps(tick)
  if not (storage.fx_sweep and storage.fx_sweep[1]) then return end
  U.keep_if(storage.fx_sweep, function(s)
    if tick >= s.tick then
      if s.entity.valid then
        if s.arc and s.arc.valid then
          strand(s.entity.surface, s.arc.position, s.entity.position, s.kind, S.THUNDER.chain_beam_ticks)
        end
        if s.arc_from then
          if s.arc_from.valid then
            strand(s.entity.surface, s.arc_from.position, s.entity.position, nil, S.THUNDER.chain_beam_ticks)
          end
        elseif s.core then
          core_flash(s.entity, s.kind, true)
          camera_once(s.entity.surface, "iosys-core-discharge-end", "cam_end_tick")
        else
          -- drawn twice for a stronger glow, plus a coloured light
          for _ = 1, 2 do
            rendering.draw_animation({
              animation = "iosys-coil-glow", target = s.entity, surface = s.entity.surface,
              time_to_live = 18, tint = s.color, render_layer = "higher-object-above",
              animation_offset = tick % 80,
            })
          end
          rendering.draw_light({
            sprite = "utility/light_medium", target = s.entity, surface = s.entity.surface,
            scale = 3, intensity = 0.9, color = s.color, time_to_live = 18,
          })
        end
      end
    else
      return true
    end
    return false
  end)
end

-- Area salvo: nearby strikes are grouped (chained within GROUP_GAP tiles, at most GROUP_MAX tiles
-- across) and each group gets one large light that slowly brightens and dims until its last bolt lands.
local GROUP_GAP, GROUP_MAX = 15, 60

function FX.salvo_lights(surface, bolts)
  if not (surface and bolts[1]) then return end
  local groups = {}
  for _, b in pairs(bolts) do
    local p = b.position
    local home
    for _, g in pairs(groups) do
      if math.abs(p.x - g.cx) <= GROUP_MAX / 2 and math.abs(p.y - g.cy) <= GROUP_MAX / 2 then
        for _, q in pairs(g.pts) do
          local dx, dy = p.x - q.x, p.y - q.y
          if dx * dx + dy * dy <= GROUP_GAP * GROUP_GAP then home = g; break end
        end
      end
      if home then break end
    end
    if not home then
      home = { pts = {}, sx = 0, sy = 0, cx = p.x, cy = p.y, last = 0, kind = b.color }
      groups[#groups + 1] = home
    end
    home.pts[#home.pts + 1] = p
    home.sx, home.sy = home.sx + p.x, home.sy + p.y
    home.cx, home.cy = home.sx / #home.pts, home.sy / #home.pts
    if b.impact_tick > home.last then home.last = b.impact_tick end
  end
  storage.fx_pulse = storage.fx_pulse or {}
  for _, g in pairs(groups) do
    local r = 0
    for _, q in pairs(g.pts) do
      local dx, dy = q.x - g.cx, q.y - g.cy
      local d = math.sqrt(dx * dx + dy * dy)
      if d > r then r = d end
    end
    r = r + S.THUNDER.bolt_radius
    local light = rendering.draw_light({
      sprite = "utility/light_medium", target = { x = g.cx, y = g.cy }, surface = surface,
      scale = math.max(2, r / 4), intensity = 0.35, color = U.thunder_color(nil, g.kind),
      time_to_live = math.max(1, g.last - game.tick + 10),
    })
    storage.fx_pulse[#storage.fx_pulse + 1] = { obj = light, start = game.tick }
  end
end

function FX.bolt_warning(bolt, surface, force)
  local ttl = math.max(1, bolt.impact_tick - game.tick)
  -- (a bolt that follows an enemy: its marks sit on that enemy, and it counts as a single shot)
  local fe = bolt.follow and bolt.follow.entity
  local followed = fe ~= nil and fe.valid
  local at = followed and fe or bolt.position
  local mode = bolt.follow and "single" or bolt.mode
  bolt.counting = false -- (its countdown numbers, by their decimal places: see ALL_DIGITS)
  -- the blinking light always shows (only visible in the dark)
  -- small and dim, each one blinking at its own pace so an area salvo sparkles instead of glowing as one block
  -- single shots get a small blinking light; area salvos get one soft light per group (FX.salvo_lights)
  if mode == "single" then
    rendering.draw_light({
      sprite = "utility/light_small", target = at, surface = surface,
      scale = 1, intensity = 0.55, color = U.thunder_color(nil, bolt.color), time_to_live = ttl, blink_interval = 6,
    })
  end
  -- the ground circle follows the per-player warning setting
  local viewers = FX.warning_players(force, mode, "thunder")
  if #viewers == 0 then return end
  -- (a shot a player aimed: a broken ring in place of the circles, on the ground and on the map)
  local aimed = mode == "single" and bolt.aimed and not followed
  if aimed then
    local radius = bolt.radius or S.THUNDER.bolt_radius
    RT.bolt({}, RT.base(surface, viewers, false, ttl), bolt.position, radius, U.thunder_color(0.85, bolt.color), false)
    RT.bolt({}, RT.base(surface, viewers, true, ttl), bolt.position, radius, U.thunder_color(0.9, bolt.color), true)
  else
  rendering.draw_circle({
    color = U.thunder_color(mode == "single" and 0.85 or 0.25, bolt.color), radius = bolt.radius or S.THUNDER.bolt_radius,
    width = bolt.follow and 3 or 2, filled = false,
    target = at, surface = surface, draw_on_ground = true, time_to_live = ttl, players = viewers,
  })
  end
  -- on the zoomed-out map: the ring for single shots; for the shots of an area a filled spot where
  -- each will land (their only mark there)
  local c = U.thunder_color(nil, bolt.color)
  if mode ~= "single" then
    rendering.draw_circle({
      color = { c[1] * 0.6, c[2] * 0.6, c[3] * 0.6, 0.4 },
      radius = math.max(MAP_SPOT_MIN, (bolt.radius or S.THUNDER.bolt_radius) / 2), filled = true,
      target = at, surface = surface, time_to_live = ttl, players = viewers, render_mode = "chart",
    })
  end
  if mode == "single" and not aimed then
    rendering.draw_circle({
      color = U.thunder_color(0.9, bolt.color), radius = bolt.radius or S.THUNDER.bolt_radius, width = 3, filled = false,
      target = at, surface = surface, time_to_live = ttl, players = viewers, render_mode = "chart",
    })
  end
  for d, counting in pairs(countdown_groups(countdown_players(viewers, "thunder"))) do
    bolt.counting = bolt.counting or {}
    bolt.counting[#bolt.counting + 1] = d
    bolt[WARN_KEYS[d]] = rendering.draw_text({
      text = U.countdown_text(ttl, d), color = U.thunder_color(1, bolt.color), scale = 2.2,
      target = followed and { entity = fe, offset = { 0, -0.6 } } or { x = bolt.position.x, y = bolt.position.y - 0.6 }, surface = surface,
      alignment = "center", vertical_alignment = "middle", time_to_live = ttl, players = counting,
    })
  end
end

-- Countdown numbers of incoming thunderstrikes.
local function update_bolt_texts(tick)
  if not storage.bolts then return end
  for _, b in pairs(storage.bolts) do
    local digits = b.counting
    if digits ~= false then
      if type(digits) ~= "table" then digits = ALL_DIGITS end
      local left = b.impact_tick - tick
      for i = 1, #digits do
        local d = digits[i]
        if left % COUNTDOWN_EVERY[d] == 0 then
          local t = b[WARN_KEYS[d]]
          if t and t.valid then t.text = U.countdown_text(left, d) end
        end
      end
    end
  end
end

------------------------------------------------------------------------------------------------
-- Per tick
------------------------------------------------------------------------------------------------
------------------------------------------------------------------------------------------------
-- Inductor charging sounds, heard close by: the coils around a charging core (like accumulators)
-- and the core when it is full. (The core's own hum is its working sound: the game plays it.)
------------------------------------------------------------------------------------------------
local CHARGE_SOUND_EVERY = 90   -- ticks between the charging sounds of one core's coils
local HEAR = 24                 -- tiles

local function play_near(surface, position, path, volume)
  for _, p in pairs(game.connected_players) do
    if p.surface == surface and U.distance(p.position, position) <= HEAR then
      p.play_sound({ path = path, position = position, volume_modifier = volume or 1 })
    end
  end
end

function FX.core_charged(c)
  local e = c.entity
  if e and e.valid then play_near(e.surface, e.position, "iosys-core-charged") end
end

function FX.charging_sounds()
  local now = game.tick
  for _, c in pairs(storage.cores or {}) do
    local e = c.entity
    if e and e.valid and (c.last_charge_tick or -1e9) >= now - 30 and now - (c.charge_sound_tick or -1e9) >= CHARGE_SOUND_EVERY then
      -- only when someone is close enough to hear it
      local near = {}
      for _, p in pairs(game.connected_players) do
        if p.surface == e.surface and U.distance(p.position, e.position) <= HEAR then near[#near + 1] = p end
      end
      if near[1] then
        c.charge_sound_tick = now
        -- the few coils nearest each listener hum
        for _, p in pairs(near) do
          local coils = e.surface.find_entities_filtered({ name = S.COIL, position = p.position, radius = HEAR })
          table.sort(coils, function(a, b) return U.distance(a.position, p.position) < U.distance(b.position, p.position) end)
          for i = 1, math.min(4, #coils) do
            p.play_sound({ path = "iosys-coil-charging", position = coils[i].position, volume_modifier = 0.5 })
          end
        end
      end
    end
  end
end

-- The glows left over accelerated rods' craters (FX.accel_residual), dimmed every few ticks as they cool.
local function cool_glows(tick)
  local G = S.ACCEL.residual.glow
  if tick % G.every ~= 0 then return end
  U.keep_if(storage.fx_glows, function(g)
    local s, l = g.sprite, g.light
    if not ((s and s.valid) or (l and l.valid)) then return false end
    local t = tick - g.start
    if t <= 0 then return true end
    local k = 1 - t / G.ticks
    if k <= 0 then
      if s and s.valid then s.destroy() end
      if l and l.valid then l.destroy() end
      return false
    end
    local b, c = G.bright * k ^ G.curve, g.color
    if s and s.valid then s.color = { c[1] * b, c[2] * b, c[3] * b, 0 } end
    if l and l.valid then l.intensity = b * 3 end
    return true
  end)
end
FX.cool_glows = cool_glows

function FX.tick(tick)
  run_sweeps(tick)
  if storage.fx_glows and storage.fx_glows[1] then cool_glows(tick) end
  run_sound_queue(tick)
  update_bolt_texts(tick)
  -- salvo lights slowly brighten and dim (about one second per cycle)
  if storage.fx_pulse and storage.fx_pulse[1] then
    U.keep_if(storage.fx_pulse, function(p)
      if p.obj and p.obj.valid then
        p.obj.intensity = 0.2 + 0.25 * (0.5 + 0.5 * math.sin((tick - p.start) * 2 * math.pi / 60))
        return true
      end
      return false
    end)
  end
  -- hatch rods shrinking and fading into the shaft
  if storage.fx[1] then
    U.keep_if(storage.fx, function(f)
      local p = (tick - f.start) / f.duration
      if p >= 1 then
        kill(f.rod)
      else
        if f.rod and f.rod.valid then
          local s = 1 - 0.8 * p
          f.rod.x_scale = s
          f.rod.y_scale = s
          local a = 1 - p
          f.rod.color = { a, a, a, a }
        end
        return true
      end
      return false
    end)
  end
  for _, s in pairs(storage.strikes) do update_strike(s, tick) end
  if storage.fx_queue and storage.fx_queue[1] then
    U.keep_if(storage.fx_queue, function(q)
      if tick >= q.tick then
        local surface = game.surfaces[q.surface_index]
        -- (a strand of an accelerated rod's field left over its crater, FX.accel_residual; else an explosion)
        if surface and q.from then
          strand(surface, q.from, q.to, q.kind, S.ACCEL.residual.strand_ticks, true)
        elseif surface then
          surface.create_entity({ name = q.name, position = q.position })
        end
      else
        return true
      end
      return false
    end)
  end
end

return FX
