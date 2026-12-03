-- The marks of a shot a player aimed with the designator: its preview while the button is held
-- (scripts/targeting.lua) and its warning once it is fired (scripts/fx.lua), a shape of its own for
-- each weapon (user, 2026-12-03):
--   K.O.M.E.T.: a crosshair -- ticks on its ring, an edge round its core, a cross in the middle.
--   Thunderstrike: a broken ring -- four arcs with a tick each, a dot in the middle.
--   An accelerated rod: a dashed ring beyond its area, where only its electricity goes.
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
