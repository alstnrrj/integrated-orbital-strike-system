-- The marks of a shot a player aimed with the designator: its preview while the button is held
-- (scripts/targeting.lua) and its warning once it is fired (scripts/fx.lua), a shape of its own for
-- each weapon (user, 2026-12-03):
--   K.O.M.E.T.: a crosshair -- ticks on its ring, an edge round its core, a cross in the middle.
--   Thunderstrike: a broken ring -- four arcs with a tick each, a dot in the middle.
--   An accelerated rod: a dashed ring beyond its area, where only its electricity goes.
--   The Asteroid Slinger (user, 2026-12-15): its ring in eight pieces, a plain circle round its core
--   with four ticks across it on the diagonals, a small rock in it in the colour of its kind.
-- Drawn once, never updated: the shots of an area, the automatic and the predicted strikes keep
-- their plain circles (many at once).
-- base: what every mark is drawn with (surface, players, time_to_live; on the ground or on the map).
-- chart: on the zoomed-out map, where a tile is a few pixels (arcs are that much thicker).
local RT = {}

local function with(base, t)
  for k, v in pairs(base) do
    if t[k] == nil then t[k] = v end
  end
  return t
end

-- Fields for marks on the ground (render mode "game") or on the map ("chart").
function RT.base(surface, players, chart, time_to_live)
  return { surface = surface, players = players, time_to_live = time_to_live,
    draw_on_ground = not chart or nil, render_mode = chart and "chart" or "game" }
end

-- How thick an arc is, in tiles (a line's width is in pixels, an arc's is not).
local function thick(radius, chart, part)
  if chart then return math.max(0.4, radius * 0.06) * (part or 1) end
  return 0.14 * (part or 1)
end

-- A line from r0 to r1 tiles out of c, toward (ux, uy).
local function ray(list, base, c, ux, uy, r0, r1, color, width)
  list[#list + 1] = rendering.draw_line(with(base, {
    color = color, width = width,
    from = { x = c.x + ux * r0, y = c.y + uy * r0 }, to = { x = c.x + ux * r1, y = c.y + uy * r1 },
  }))
end

local DIRS = { { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 } }

-- How long the ticks are for a circle of this radius, in tiles.
function RT.tick(radius) return math.max(0.6, math.min(2.5, radius * 0.12)) end

-- K.O.M.E.T.: what goes with its ring and its filled core (drawn by the caller) -- ticks across the
-- ring, a thin edge round the core, a cross with an open middle.
-- color: the ring's; inner: the core's edge and the cross (the rod's own, also when accelerated).
function RT.rod(list, base, c, radius, core, color, inner, chart)
  local width = chart and 3 or 4
  local t = RT.tick(radius)
  for _, d in ipairs(DIRS) do
    ray(list, base, c, d[1], d[2], radius - t, radius + t * 0.4, color, width)
    ray(list, base, c, d[1], d[2], t * 0.25, t * 0.8, inner, chart and 2 or 3)
  end
  list[#list + 1] = rendering.draw_circle(with(base, {
    color = inner, radius = core, width = chart and 1 or 2, filled = false, target = { x = c.x, y = c.y },
  }))
  return list
end

-- Thunderstrike: in place of its ring -- four arcs (open on the diagonals), a tick in on each, a dot.
local ARC = math.rad(64)
function RT.bolt(list, base, c, radius, color, chart)
  local w = thick(radius, chart)
  local t = RT.tick(radius)
  for i, d in ipairs(DIRS) do
    list[#list + 1] = rendering.draw_arc(with(base, {
      color = color, min_radius = radius - w / 2, max_radius = radius + w / 2,
      start_angle = (i - 1) * math.pi / 2 - ARC / 2, angle = ARC, target = { x = c.x, y = c.y },
    }))
    ray(list, base, c, d[1], d[2], radius - t, radius, color, chart and 2 or 3)
  end
  list[#list + 1] = rendering.draw_circle(with(base, {
    color = color, radius = chart and math.max(0.4, radius * 0.06) or 0.2, filled = true, target = { x = c.x, y = c.y },
  }))
  return list
end

-- The Asteroid Slinger: all of its mark (no ring or filled core from the caller). color: its lines'
-- (RT.ROCK_LINE, or grey in a preview with nothing ready); rock: the rock's (RT.rock_color); size: the
-- asteroid's (one fixed shape a size: tools/slinger_reticle_preview.py).
RT.ROCK_LINE = { 0.96, 0.33, 0.08, 0.92 }
RT.ROCK = {
  medium = { 1.05, 0.8, 1.1, 0.88, 1.0, 0.76, 1.12, 0.9 },
  big = { 1.0, 0.82, 1.08, 0.9, 1.12, 0.86, 1.02, 0.78, 1.1, 0.92, 1.05, 0.84 },
  huge = { 1.06, 0.9, 1.14, 0.8, 1.0, 0.92, 1.12, 0.74, 1.04, 0.88, 1.16, 0.84, 0.98, 0.78, 1.1, 0.9 },
}
local ROCK_TURN = math.rad(10)
local PIECE_FROM, PIECE = math.rad(7), math.rad(31)
local DIAG = 0.7071
-- The rock's colour: its kind's (the colour of the grappler's marks), the lines' for another mod's
-- kind and for one not known yet (any kind, none held).
function RT.rock_color(S, asteroid)
  if asteroid then
    for kind, c in pairs(S.SLINGER.catch.mark_kind) do
      if asteroid:find(kind, 1, true) then return { c[1], c[2], c[3], 0.94 } end
    end
  end
  return RT.ROCK_LINE
end
function RT.rock(list, base, c, radius, core, color, rock, size, chart)
  local w = thick(radius, chart)
  for k = 0, 7 do
    list[#list + 1] = rendering.draw_arc(with(base, {
      color = color, min_radius = radius - w / 2, max_radius = radius + w / 2,
      start_angle = k * math.pi / 4 + PIECE_FROM, angle = PIECE, target = { x = c.x, y = c.y },
    }))
  end
  list[#list + 1] = rendering.draw_circle(with(base, {
    color = color, radius = core, width = chart and 2 or 3, filled = false, target = { x = c.x, y = c.y },
  }))
  for _, d in ipairs({ { 1, 1 }, { -1, 1 }, { -1, -1 }, { 1, -1 } }) do
    ray(list, base, c, d[1] * DIAG, d[2] * DIAG, core * 0.8, core * 1.25, color, chart and 2 or 3)
  end
  -- the rock: a faint fill (a strip of triangles from its middle, none over another) and its outline
  local shape = RT.ROCK[size] or RT.ROCK.big
  local n, r = #shape, core * 0.6
  local pts = {}
  for i = 1, n do
    local a = (i - 1) * 2 * math.pi / n + ROCK_TURN
    pts[i] = { x = c.x + math.cos(a) * r * shape[i], y = c.y + math.sin(a) * r * shape[i] }
  end
  local mid = { x = c.x, y = c.y }
  local strip = { pts[1], pts[2], mid }
  for i = 3, n do strip[#strip + 1] = pts[i]; strip[#strip + 1] = mid end
  strip[#strip + 1] = pts[1]
  list[#list + 1] = rendering.draw_polygon(with(base, {
    color = { rock[1] * 0.3, rock[2] * 0.3, rock[3] * 0.3, 0.5 }, vertices = strip,
  }))
  for i = 1, n do
    list[#list + 1] = rendering.draw_line(with(base, { color = rock, width = chart and 1 or 2, from = pts[i], to = pts[i % n + 1] }))
  end
  return list
end

-- A dashed ring (an accelerated rod's band): n short arcs, as long as the gaps between them.
RT.DASHES = 16
function RT.dashed(list, base, c, radius, color, chart)
  local w = thick(radius, chart, 0.6)
  local step = 2 * math.pi / RT.DASHES
  for i = 0, RT.DASHES - 1 do
    list[#list + 1] = rendering.draw_arc(with(base, {
      color = color, min_radius = radius - w / 2, max_radius = radius + w / 2,
      start_angle = i * step, angle = step / 2, target = { x = c.x, y = c.y },
    }))
  end
  return list
end

-- The colour of an accelerated rod's ring and of its band (the lightning's blue).
RT.ACCEL_EDGE = { 0.3, 0.65, 1, 0.95 }
RT.ACCEL_BAND = { 0.3, 0.65, 1, 0.7 }

return RT
