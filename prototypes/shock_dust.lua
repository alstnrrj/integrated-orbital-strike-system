-- The impact rods' shockwave dust (the atomic bomb's shockwave ring, as dust) and its colour by planet.
-- dust, shockwave and shock_effect are used by prototypes/effects.lua for the rods landing in a liquid;
-- build() makes the dust on land, from data-final-fixes.lua so that every planet is there by then.
local S = require("shared")
local M = {}

-- Copies of the game's explosions without their glow, so a rod impact makes a dust burst and not a flash.
function M.strip_glow(t, seen)
  if type(t) ~= "table" or seen[t] then return end
  seen[t] = true
  t.draw_as_glow = nil
  t.draw_as_light = nil
  for _, v in pairs(t) do M.strip_glow(v, seen) end
end

-- The shockwave ring is the atomic bomb's, but as dust instead of a white blast (color: premultiplied).
function M.dust(name, color)
  local d = table.deepcopy(data.raw.explosion["atomic-nuke-shockwave"])
  d.name = name
  d.light = nil
  local function tint(t, seen)
    if type(t) ~= "table" or seen[t] then return end
    seen[t] = true
    if t.filename or t.filenames or t.stripes then t.tint = color end
    for k, v in pairs(t) do if type(v) == "table" and k ~= "tint" then tint(v, seen) end end
  end
  tint(d.animations, {})
  M.strip_glow(d.animations, {})
  data:extend({ d })
  return name
end

-- a: the rod's S.AMMO entry (its outer_radius and shock_speed); dust_name: the coloured dust it copies.
function M.shockwave(name, a, dust_name)
  local p = table.deepcopy(data.raw.projectile["atomic-bomb-wave-spawns-nuke-shockwave-explosion"])
  p.name = name
  p.hidden = true
  -- round, as the rod's radius on the ground (the atomic bomb's goes 0.707 as far up and down: an oval
  -- reaching out sideways far past the warning circle: user, 2026-12-02)
  p.speed_modifier = { 1, 1 }
  -- (its explosion effect, however another mod has written the trigger: one table or a list of them
  -- at each step; not found: made anew as the game's own)
  local function first(t) if type(t) ~= "table" then return nil end if t.type then return t end return t[1] end
  local act = first(p.action)
  local del = act and first(act.action_delivery)
  local eff = del and first(del.target_effects)
  if not (eff and eff.type == "create-explosion") then
    eff = { type = "create-explosion", inherit_movement_distance_from_projectile = true, cycle_while_moving = true }
    p.action = { { type = "direct", action_delivery = { type = "instant", target_effects = { eff } } } }
  end
  -- The dust moves at the wave's speed all its life: its movement distance's ticks, then its
  -- fade_out_duration and about 2 more (measured: tools/repro/iosys-repro-shockwave). The atomic
  -- bomb's took tungsten's middles 29 tiles out, carbon steel's 19; fitted 3 tiles inside the radius it
  -- was gone too soon to be seen. Between them (user, 2026-12-02): its middles gone at the radius,
  -- fading its last third, each puff a little sooner or later (not all gone at once), at 0.3 of its
  -- size at first, whole in 6 ticks. Its own copy for this rod. That one went out too sharply (user,
  -- 2026-12-02): now its middles go on to 1.2 of the radius, fading the last half (nearly clear by the
  -- radius); it shrinks only as long as before (a third of the radius's ticks), so the ring stays as thick.
  local speed = S.KINETIC.shock_speed * a.shock_speed
  local reach = a.outer_radius * 1.2
  local life = reach / speed
  local fade = math.max(4, math.floor(life / 2 + 0.5))
  local d = table.deepcopy(data.raw.explosion[dust_name])
  d.name = name .. "-dust"
  d.fade_out_duration = fade
  d.scale_out_duration = math.max(4, math.floor(a.outer_radius / speed / 3 + 0.5))
  d.scale_in_duration = 6
  d.scale_initial = 0.3
  data:extend({ d })
  eff.max_movement_distance = math.max(1, reach - speed * (fade + 2))
  eff.max_movement_distance_deviation = 1.5
  eff.entity_name = d.name
  return p
end

-- (speed: times the atomic bomb's shockwave, the rod's shock_speed; S.KINETIC.shock_speed)
function M.shock_effect(projectile, count, speed)
  return {
    type = "nested-result",
    action = {
      type = "area",
      show_in_tooltip = false,
      target_entities = false,
      trigger_from_target = true,
      repeat_count = count,
      radius = 0.5,
      action_delivery = {
        type = "projectile",
        projectile = projectile,
        starting_speed = S.KINETIC.shock_speed * speed,
        starting_speed_deviation = 0.075 * speed,
      },
    },
  }
end

------------------------------------------------------------------------------------------------
-- Colours (premultiplied, see-through). Chosen on samples (tools/make_dust_colors.py, user 2026-12-02):
-- the ground's colour, a little lighter, its plants turned to soil. Nauvis keeps the sand dust it had.
------------------------------------------------------------------------------------------------
M.DEFAULT = { 0.35, 0.3, 0.24, 0.35 }
M.PLANETS = {
  vulcanus = { 0.174, 0.185, 0.243, 0.5 }, -- grey ash
  gleba = { 0.219, 0.223, 0.266, 0.5 },    -- dull grey-brown (its ground is of many colours)
  fulgora = { 0.305, 0.19, 0.211, 0.5 },   -- rust
  aquilo = { 0.475, 0.535, 0.73, 0.5 },    -- snow
  -- other mods' planets, from their screenshots (the dark ones lighter, so the wave shows)
  apia = { 0.373, 0.308, 0.21, 0.5 },
  carnova = { 0.351, 0.216, 0.246, 0.5 },
  moshine = { 0.388, 0.299, 0.241, 0.5 },
  vesta = { 0.268, 0.269, 0.356, 0.5 },
  carna = { 0.502, 0.563, 0.768, 0.5 },    -- snow, as Aquilo's
  muluna = { 0.34, 0.376, 0.501, 0.5 },
  panglia = { 0.307, 0.338, 0.449, 0.5 },
}

-- Any other planet: worked out while loading from the map colours of its ground tiles, the way the
-- samples were made: their average brought to one brightness, plants turned to soil, the colour made
-- stronger and a little lighter, and the shockwave sprite's own yellow taken out.
local ALPHA, BRIGHT, LIGHTEN, SATURATE, MAP_LEVEL = 0.5, 1.3, 0.15, 1.8, 0.4
local SPRITE_FIX = { 0.859, 0.9558, 1.2825 } -- (the sprite's brightness / its colour) ^ 0.8, by channel

local function clamp(x) return math.max(0, math.min(1, x)) end

-- a map colour as 0..1 numbers ({ r, g, b } or { 1, 2, 3 }, 0..1 or 0..255), or nil
function M.colour(c)
  if type(c) ~= "table" then return nil end
  local r, g, b = c.r or c[1], c.g or c[2], c.b or c[3]
  if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return nil end
  if r > 1 or g > 1 or b > 1 then r, g, b = r / 255, g / 255, b / 255 end
  return { clamp(r), clamp(g), clamp(b) }
end

local function to_hsv(r, g, b)
  local mx, mn = math.max(r, g, b), math.min(r, g, b)
  local v, d = mx, mx - mn
  if mx == 0 or d == 0 then return 0, 0, v end
  local s, h = d / mx
  if mx == r then h = ((g - b) / d) % 6 elseif mx == g then h = (b - r) / d + 2 else h = (r - g) / d + 4 end
  return h / 6, s, v
end

local function to_rgb(h, s, v)
  local i = math.floor(h * 6)
  local f = h * 6 - i
  local p, q, t = v * (1 - s), v * (1 - s * f), v * (1 - s * (1 - f))
  i = i % 6
  if i == 0 then return v, t, p elseif i == 1 then return q, v, p elseif i == 2 then return p, v, t
  elseif i == 3 then return p, q, v elseif i == 4 then return t, p, v end
  return v, p, q
end

-- the dust colour of a ground of this average map colour (0..1)
function M.tint_of_map(c)
  local mean = (c[1] + c[2] + c[3]) / 3
  if mean < 0.01 then return nil end
  local k = MAP_LEVEL / mean
  local r, g, b = clamp(c[1] * k), clamp(c[2] * k), clamp(c[3] * k)
  local h, s, v = to_hsv(r, g, b)
  if h * 360 > 48 and h * 360 < 200 then -- plants: soil
    r, g, b = to_rgb(32 / 360, s * 0.7, v * 0.85)
  end
  local grey = (r + g + b) / 3
  local t = {}
  for i, x in ipairs({ r, g, b }) do
    x = clamp(grey + (x - grey) * SATURATE)
    x = x + (1 - x) * LIGHTEN
    t[i] = math.floor(clamp(ALPHA * x * SPRITE_FIX[i] * BRIGHT) * 1000 + 0.5) / 1000
  end
  return { t[1], t[2], t[3], ALPHA }
end

-- A planet's ground: the tiles its map generator places, liquids left out. nil if it has none that
-- can be read (then the default dust).
function M.auto_tint(planet)
  local mg = type(planet) == "table" and planet.map_gen_settings
  local ap = type(mg) == "table" and mg.autoplace_settings
  local tl = type(ap) == "table" and ap.tile
  local set = type(tl) == "table" and tl.settings
  if type(set) ~= "table" then return nil end
  local tiles = data.raw.tile or {}
  local sum, n = { 0, 0, 0 }, 0
  for name in pairs(set) do
    local t = type(name) == "string" and tiles[name]
    local c = type(t) == "table" and not t.fluid and M.colour(t.map_color)
    if c then
      for i = 1, 3 do sum[i] = sum[i] + c[i] end
      n = n + 1
    end
  end
  if n == 0 then return nil end
  return M.tint_of_map({ sum[1] / n, sum[2] / n, sum[3] / n })
end

-- The dust of each planet for both rods: its ring of shockwave projectiles, the dust they carry, and
-- the explosion the script makes where a rod lands (S.shock_name), full and lite (a third of the dust).
-- Planets without a colour of their own (Nauvis, places that are not planets) take the default.
function M.build()
  local rods = {}
  for _, ammo in ipairs({ "iosys-tungsten-impact-rod", "iosys-carbon-steel-impact-rod" }) do
    local a = S.AMMO[ammo]
    if a and data.raw.explosion[a.effect] then rods[#rods + 1] = a end
    -- (the same rod accelerated, S.ACCEL: twice the radius and the speed; never the lite one)
    local x = S.accel_ammo(ammo)
    if x and data.raw.explosion[x.effect] then rods[#rods + 1] = x end
  end
  -- (the Asteroid Slinger's asteroids: as large as their blast; never the lite one)
  for _, shot in ipairs(S.SLINGER_ORDER or {}) do
    local a = S.AMMO[shot]
    if a and data.raw.explosion[a.effect] then rods[#rods + 1] = a end
  end
  if not rods[1] then return end
  local function make(planet, color)
    local base = M.dust("iosys-rod-shockwave-dust" .. (planet and ("-on-" .. planet) or ""), color)
    for _, a in ipairs(rods) do
      local shock = a.effect .. "-shockwave" .. (planet and ("-on-" .. planet) or "")
      data:extend({ M.shockwave(shock, a, base) })
      for _, lite in ipairs((a.accel or a.asteroid) and { false } or { false, true }) do
        data:extend({ {
          type = "explosion",
          name = S.shock_name(a.effect, lite, planet),
          hidden = true,
          flags = { "not-on-map" },
          animations = { filename = "__core__/graphics/empty.png", width = 1, height = 1, frame_count = 1 },
          created_effect = { type = "direct", action_delivery = { type = "instant", target_effects = {
            M.shock_effect(shock, math.floor(a.shock_dust / (lite and 3 or 1)), a.shock_speed),
          } } },
        } })
      end
    end
  end
  make(nil, M.DEFAULT)
  local names = {}
  for name in pairs(data.raw.planet or {}) do
    if type(name) == "string" and name ~= "nauvis" then names[#names + 1] = name end
  end
  table.sort(names)
  for _, name in ipairs(names) do
    local color = M.PLANETS[name]
    if not color then
      -- (another mod's planet written in a way not foreseen: the default dust rather than an error)
      local ok, t = pcall(M.auto_tint, data.raw.planet[name])
      color = ok and t or nil
    end
    if color then make(name, color) end
  end
end

return M
