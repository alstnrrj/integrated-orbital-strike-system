-- The C.H.E.L.I.O.S. beam's look and sounds (tried in the test mod tools/repro/a-iosys-repro-beam,
-- pictures in prototypes/chelios_beam.lua). As wide as the beam (b.width, its damage radius half of it);
-- what it hits is an oval SQ as tall as wide (S.CHELIOS.beam_squash), as its foot looks.
-- Aiming: that oval with four ticks on its diagonals and a dot, brightening, a thin red line from the sky.
-- Then the column opens: white-hot middle going gold to its edges, gold edges with flames, white currents
-- running down inside, a rounded bottom, a hot foot, a ring running out on the ground, dust; a whoosh
-- every 2 s; it leaves glowing marks that cool to brown burns, burns the grass away, leaves fire (when
-- friendly fire is on). Letting go narrows it out.
-- All its pictures are fastened to one hidden thing (S.BEAM_ANCHOR): moving the beam moves that alone.
--   b.lk = { anchor, objs = { render objects }, sight, ring (lines), ring_r, dot, mring (lines), mdot, line,
--     gp (strips), foot, cap, cur (currents' pieces), gring, light, gmap, gnext, gf, ga, gm,
--     hum, moved, fdist }
--   storage.beam_closing = { look ... } (narrowing out), storage.beam_trails = { mark ... }
local S = require("shared")
local U = require("scripts.util")

local LK = {}
local P = S.BEAM_LOOK
local HEIGHT = 120                     -- tiles of the column above its foot
local G_LINE, G_OPEN = 6, 10           -- ticks of the red line after it comes down, ticks to open wide
local G_WIDE = 15                      -- ticks to grow or narrow to a new width (fast, then slowing)
local K = 4                            -- size of the edge pieces at the default width
local EDGE_PX, BAND_PX = 56, 26.56     -- an edge piece, its part inside the rim
local FOOT_BIG = 1.5                   -- the foot's splash this much wider than beam and flames
local FOOT_CORE_PX, FOOT_VIS_PX = 21, 40
local FOOT_DEF = 6.48                  -- tiles of the default column: the foot's halves fit it
local FOOT_TALL                        -- the foot's height for its width under the narrowest beam (worked out once)
-- The column's pictures (strips, cap, currents): a layer drawn in the order they were made
-- (tried with tools/repro/zz-iosys-shot-beam: so are "selection-box" and "smoke"). In "air-object" and
-- "air-entity-info-icon" the game draws what is lower on the screen over the rest, and two beams side by
-- side had their strips taken in turn, one over the other, cut in bands.
local COLUMN = "light-effect"
local FADE_STRIPS = 10                 -- strips at the top fading out
local LONG = 8                         -- strips in one of the column's pictures
local PULSE_EVERY, FIRST_PULSE = 120, 160 -- its pulse's whoosh: every 2 s, the first 2.7 s after it opens
local SQ = S.CHELIOS.beam_squash        -- the oval's height for its width
local OVAL = 32                         -- lines round an oval
-- the currents inside it: where across the middle (of its half width), fewer in a narrow beam
local CUR_NARROW = { -0.62, -0.2, 0.24, 0.6 }
local CUR_WIDE = { -0.74, -0.46, -0.16, 0.14, 0.44, 0.7 }

function LK.init()
  storage.beam_closing = storage.beam_closing or {}
  storage.beam_trails = storage.beam_trails or {}
end

-- A wider beam has bigger flames too, though less than its width (by the square root, never smaller)
local function grow(col) return math.max(1, math.sqrt(col / FOOT_DEF)) end
local function ke(col) return K * grow(col) end
local function mid(col) return math.max(0, col - 2 * BAND_PX * ke(col) / 64) end
-- the pictures made for its width (1..5: 10 .. 50 tiles, cannons x S.CHELIOS.beam_width)
local function wi(col) return math.max(1, math.min(5, math.floor(col / S.CHELIOS.beam_width + 0.5))) end
-- strips the column has: whole eights (the top strip is always the edges' strip 1), HEIGHT at least
local function strips(k) return 8 * math.ceil(HEIGHT / (8 * k)) end
-- its sounds' size: "" for width 10, "-2" for 20, "-3" wider
function LK.sound(name, col)
  local rho = col / FOOT_DEF
  return P .. name .. (rho < 1.8 and "" or rho < 4 and "-2" or "-3")
end

local function at(lk, dx, dy) return { entity = lk.anchor, offset = { dx, dy } } end
local function keep(lk, o) lk.objs[#lk.objs + 1] = o; return o end
local function grey(a) return { a, a, a, a } end
local function gold(a) return { a, a * 0.85, a * 0.45, a } end

-- Sounds are not played where the force sees only fog of war: the ground under it charted first.
local function hear(b, surface)
  local force = game.forces[b.force]
  if force and not force.is_chunk_visible(surface, { x = math.floor(b.x / 32), y = math.floor(b.y / 32) }) then
    force.chart(surface, { { b.x - 1, b.y - 1 }, { b.x + 1, b.y + 1 } })
  end
end
-- (of several beams fired together only one is heard: b.quiet on the others)
local function play(b, surface, name)
  if b.quiet then return end
  hear(b, surface)
  surface.play_sound({ path = LK.sound(name, b.width), position = { b.x, b.y } })
end

------------------------------------------------------------------------------------------------
-- Aiming
------------------------------------------------------------------------------------------------
-- The ticks run across the oval from 1.6 / 3 to 4.2 / 3 of its radius.
local function sight_place(lk, r)
  for _, q in pairs(lk.sight) do
    if q.o.valid then
      q.o.from = at(lk, q.d[1] * 1.6 / 3 * r, q.d[2] * 1.6 / 3 * r * SQ)
      q.o.to = at(lk, q.d[1] * 4.2 / 3 * r, q.d[2] * 4.2 / 3 * r * SQ)
    end
  end
end

-- An oval r wide (SQ as tall) round the beam in lines (args: those of each line but from and to).
local function oval(lk, r, args)
  local list = {}
  local pts = U.oval_points({ x = 0, y = 0 }, r, r * SQ, OVAL)
  for i = 1, #pts do
    local q, n = pts[i], pts[i % #pts + 1]
    local a = {}
    for k, v in pairs(args) do a[k] = v end
    a.from, a.to = at(lk, q.x, q.y), at(lk, n.x, n.y)
    list[#list + 1] = keep(lk, rendering.draw_line(a))
  end
  return list
end
-- (one object instead of a list: a beam from before the oval, in a save)
local function each_valid(list, f)
  if type(list) == "userdata" then
    if list.valid then f(list) end
    return
  end
  for _, o in pairs(list or {}) do if o.valid then f(o) end end
end

-- The button went down: the sight, the red line and the charge.
function LK.aim(b, surface)
  local anchor = surface.create_entity({ name = S.BEAM_ANCHOR, position = { b.x, b.y }, create_build_effect_smoke = false })
  if not anchor then return end
  anchor.destructible = false
  local lk = { anchor = anchor, objs = {}, sight = {}, moved = 0, fdist = 0 }
  b.lk = lk
  local r, ss = b.radius, b.radius / 3
  local c0 = gold(0.15)
  lk.ring = oval(lk, r, { color = c0, width = 3, surface = surface, draw_on_ground = true, render_mode = "game" })
  lk.ring_r = r
  local h = math.sqrt(0.5)
  for _, d in ipairs({ { h, h }, { -h, h }, { h, -h }, { -h, -h } }) do
    local o = keep(lk, rendering.draw_line({ color = c0, width = 3, from = at(lk, 0, 0), to = at(lk, 0, 0),
      surface = surface, draw_on_ground = true, render_mode = "game" }))
    lk.sight[#lk.sight + 1] = { o = o, d = d }
  end
  sight_place(lk, r)
  lk.dot = keep(lk, rendering.draw_circle({ color = c0, radius = 0.18 * math.sqrt(ss), filled = true, target = at(lk, 0, 0),
    surface = surface, draw_on_ground = true, render_mode = "game" }))
  -- on the map
  lk.mring = oval(lk, r, { color = gold(1), width = 4, surface = surface, render_mode = "chart" })
  lk.mdot = keep(lk, rendering.draw_circle({ color = gold(1), radius = 0.5 * math.sqrt(ss), filled = true, target = at(lk, 0, 0),
    surface = surface, render_mode = "chart" }))
  lk.line = keep(lk, rendering.draw_line({ color = { 0.9 * 0.55, 0.1 * 0.55, 0.1 * 0.55, 0.55 }, width = 3,
    from = at(lk, 0, -HEIGHT), to = at(lk, 0, 0), surface = surface, render_layer = "air-object" }))
  play(b, surface, "charge")
end

-- The sight brightens while it aims (q: 0 to 1).
function LK.aim_tick(b, q)
  local lk = b.lk
  if not lk then return end
  local c = gold(0.15 + 0.75 * q)
  each_valid(lk.ring, function(o) o.color = c end)
  if lk.dot.valid then lk.dot.color = c end
  for _, s in pairs(lk.sight) do if s.o.valid then s.o.color = c end end
end

------------------------------------------------------------------------------------------------
-- The column
------------------------------------------------------------------------------------------------
-- Places its pictures for gf (0.15 to 1 while it opens), ga (how much it shows), gm (the white middle,
-- breathing). full = false: only what the breathing changes.
-- A filled oval r wide (SQ as tall) round the beam: its points in the order a polygon (a strip of
-- triangles) fills it.
local function oval_fill(lk, r)
  local pts = U.oval_points({ x = 0, y = 0 }, r, r * SQ, OVAL)
  local out = { at(lk, pts[1].x, pts[1].y) }
  local i, j = 2, #pts
  while i <= j do
    out[#out + 1] = at(lk, pts[i].x, pts[i].y)
    if j > i then out[#out + 1] = at(lk, pts[j].x, pts[j].y) end
    i, j = i + 1, j - 1
  end
  return out
end

local function layout(lk, col, full)
  local k, f, m, ga = ke(col), lk.gf, lk.gm or mid(col), lk.ga
  -- (across it too every width in whole 1/32 tiles, the edges against the middle with no overlap: the
  -- seams' x come out as exactly the same numbers; a hair of overlap (0.03 tiles) went 0 or 1 pixel as
  -- the beam moved and breathed, a flickering bright line: user, 2026-11-25)
  local half = math.max(1, math.floor(m * f * 16 + 0.5)) / 32   -- half the middle
  local e = math.max(1, math.floor(EDGE_PX * k / 64 * f * 32 + 0.5)) / 32
  local exs = e * 64 / EDGE_PX                      -- the edges' x_scale (an edge piece: 56 px = 0.875 tile)
  local off = half + e / 2
  local mx = 2 * half                               -- the middle: 64 px = 1 tile
  -- (up the column every length in whole 1/32 tiles: the pieces' ends then come out as exactly the same
  -- numbers where they meet, and the screen gives each row of pixels to one of them; with lengths like
  -- k's square root a hair of gap or of overlap flickered as the beam moved: user, 2026-11-24)
  local ky = math.floor(k * 32 + 0.5) / 32
  -- What was written the last time is not written again (a call into the game each, about a hundred
  -- pictures a beam, every tick while it opens, closes or changes its width): the edges' width (lay_exs),
  -- the foot's and the cap's colour (lay_ga); of what only a full layout writes, the heights that go with
  -- the size of the pieces (lay_k) and the colours (lay_fga). column() forgets them all with its new pictures.
  local new_exs = lk.lay_exs ~= exs
  local new_ga = lk.lay_ga ~= ga
  local new_k = full and lk.lay_k ~= k
  local new_fga = full and lk.lay_fga ~= ga
  for _, p in ipairs(lk.gp) do
    -- pieces of LONG strips edge to edge (a seam every LONG strips); the lowest a little taller, down into
    -- the cap: no line between them
    local n = p.n or 1
    local ext = p.i == 0 and math.floor(0.06 * k * 32 + 0.5) / 32 or 0
    local yc = (p.i + n / 2) * ky - ext / 2
    if p.l.valid then p.l.target = at(lk, -off, -yc); if new_exs then p.l.x_scale = exs end end
    if p.r.valid then p.r.target = at(lk, off, -yc); if new_exs then p.r.x_scale = exs end end
    if p.m.valid then p.m.x_scale = mx end
    if new_k or new_fga then
      local tint = grey(ga)
      -- (an edge picture is n strips tall: y_scale 1 is n tiles; the plain middle 1 tile, the fading ones n)
      local ys = ky + ext / n
      if p.l.valid then
        if new_k then p.l.y_scale = ys end
        if new_fga then p.l.color = tint end
      end
      if p.r.valid then
        if new_k then p.r.y_scale = ys end
        if new_fga then p.r.color = tint end
      end
      if p.m.valid then
        if new_k then
          p.m.target = at(lk, 0, -yc)
          p.m.y_scale = p.plain and n * ky + ext or ys
        end
        if new_fga then p.m.color = tint end
      end
    end
  end
  lk.lay_exs = exs
  -- the foot: its white core as wide as the column, its splash a little wider than the beam with its flames
  local c = m * f + 2 * BAND_PX * k / 64 * f
  local whole = FOOT_BIG * (c + 2 * (EDGE_PX - BAND_PX) * k / 64 * f)
  -- (its two halves always meet in the middle, their widths in whole 1/16 tiles: the seam's x comes out
  -- as exactly the same number from both. A middle strip between them under a wide beam, and halves
  -- whose ends missed by a hair, showed as a thin golden line: user, 2026-12-02)
  local mw = 0
  local sc = math.max(1, math.floor(whole * 32 / FOOT_VIS_PX * 16 + 0.5)) / 16
  -- (as tall for its width as under the narrowest beam: under a wide one it would be flatter than the cap
  -- and hidden behind it)
  if not FOOT_TALL then
    local k1 = ke(S.CHELIOS.beam_width)
    local w1 = FOOT_BIG * (S.CHELIOS.beam_width + 2 * (EDGE_PX - BAND_PX) * k1 / 64)
    FOOT_TALL = (w1 - S.CHELIOS.beam_width) * 32 / (FOOT_VIS_PX - FOOT_CORE_PX) / w1
  end
  local ys = math.max(sc, FOOT_TALL * whole)
  -- (the foot tinted the beam's flames' gold, its picture being near white)
  local ft, fc = grey(ga), { ga, ga * 0.84, ga * 0.39, ga }
  local fl, fm, fr = lk.foot[1], lk.foot[2], lk.foot[3]
  if fl.valid then
    fl.target = at(lk, -mw / 2 - sc / 2, 0); fl.x_scale = sc; fl.y_scale = ys
    if new_ga then fl.color = fc end
  end
  if fr.valid then
    fr.target = at(lk, mw / 2 + sc / 2, 0); fr.x_scale = sc; fr.y_scale = ys
    if new_ga then fr.color = fc end
  end
  if fm.valid then
    -- (no longer used: hidden once; made still, as beams in saves have it)
    if not lk.fm_off then fm.visible = false; lk.fm_off = true end
  end
  -- the cap rounding off its bottom (the picture made for its width)
  if lk.cap.valid then
    lk.cap.target = at(lk, 0, 13 / 64 * c / 2); lk.cap.x_scale = c / 2; lk.cap.y_scale = c / 2
    if new_ga then lk.cap.color = ft end
  end
  lk.lay_ga = ga
  if not full then return end
  -- the currents: each the same way across the middle all the way up (they open and close with it)
  local cx = 2 * grow(col) * f
  local new_cx = lk.lay_cx ~= cx
  for _, q in ipairs(lk.cur or {}) do
    if q.o.valid then
      q.o.target = at(lk, q.x * m * f / 2, -(2 * q.p + 1) * k)
      if new_cx then q.o.x_scale = cx end
      if new_k then q.o.y_scale = k / 2 end
      if new_fga then q.o.color = ft end
    end
  end
  lk.lay_cx, lk.lay_k, lk.lay_fga = cx, k, ga
  -- on the map: a white oval as wide as the column, a gold rim, an orange haze
  local gm = lk.gmap
  if not gm.oval then return end                    -- (circles: a beam from before the oval, in a save)
  -- (while it opens, closes or changes its width: every third tick only; as it is there, always)
  if lk.lay_map and not (f == 1 and not lk.wt0) and game.tick % 3 ~= 0 then return end
  lk.lay_map = true
  local function tint(col3, a) return { col3[1] * a, col3[2] * a, col3[3] * a, a } end
  if gm.haze.valid then gm.haze.vertices = oval_fill(lk, c / 2 * 1.35); gm.haze.color = tint({ 1, 0.55, 0.1 }, 0.35 * ga) end
  if gm.disc.valid then gm.disc.vertices = oval_fill(lk, c / 2); gm.disc.color = tint({ 1, 0.97, 0.85 }, ga) end
  local pts = U.oval_points({ x = 0, y = 0 }, c / 2, c / 2 * SQ, OVAL)
  for i, o in ipairs(gm.rim) do
    if o.valid then
      local q, n = pts[i], pts[i % #pts + 1]
      o.from, o.to = at(lk, q.x, q.y), at(lk, n.x, n.y)
      o.color = tint({ 1, 0.7, 0.2 }, ga)
    end
  end
  gm.r = c / 2
end

local function hum_make(b, surface)
  local lk = b.lk
  lk.hum = {}
  if b.quiet then return end
  for _, n in ipairs({ "hum-laser", "hum-roar" }) do
    local h = surface.create_entity({ name = LK.sound(n, b.width), position = { b.x, b.y },
      source_position = { b.x, b.y - 1 }, target_position = { b.x, b.y } })
    if h then lk.hum[#lk.hum + 1] = h end
  end
end

local function anim(lk, surface, name, layer)
  return keep(lk, rendering.draw_animation({ animation = name, target = at(lk, 0, 0), surface = surface,
    render_layer = layer or COLUMN, tint = grey(0) }))
end

-- The column's pictures made for width col: its strips, its cap and its currents (made again, the old
-- ones gone, when the beam is made wider or narrower; lk.wcol: the width they were made for).
local function column(lk, col, surface)
  for _, p in ipairs(lk.gp or {}) do
    for _, o in ipairs({ p.m, p.l, p.r }) do if o.valid then o.destroy() end end
  end
  if lk.cap and lk.cap.valid then lk.cap.destroy() end
  for _, q in ipairs(lk.cur or {}) do if q.o.valid then q.o.destroy() end end
  if lk.gp then
    local objs = {}
    for _, o in ipairs(lk.objs) do if o.valid then objs[#objs + 1] = o end end
    lk.objs = objs
  end
  lk.gp, lk.wcol = {}, col
  lk.lay_exs, lk.lay_ga, lk.lay_k, lk.lay_fga, lk.lay_cx = nil, nil, nil, nil, nil -- (see layout)
  local function anim_(name) return anim(lk, surface, name) end
  local w = wi(col)
  local top = strips(ke(col))
  -- the column in pieces of LONG strips from the ground (top is a whole number of them): the top piece
  -- fades (long-fade), the one below it starts to (long-f: FADE_STRIPS = LONG + 2), the lowest has the bottom
  local last = top / LONG - 1
  for g = 0, last do
    local kind = g == last and "long-fade" or g == last - 1 and "long-f" or "long"
    local edge = g == 0 and kind ~= "long-fade" and (kind == "long-f" and "long-bot-f" or "long-bot") or kind
    local ms = kind == "long" and P .. "mid-" .. w or P .. "mid-" .. w .. "-" .. kind
    local m = keep(lk, rendering.draw_sprite({ sprite = ms, target = at(lk, 0, 0), surface = surface,
      render_layer = COLUMN, tint = grey(0) }))
    lk.gp[#lk.gp + 1] = { i = g * LONG, n = LONG, m = m, plain = kind == "long",
      l = anim_(P .. "left-" .. edge), r = anim_(P .. "right-" .. edge) }
  end
  lk.cap = anim_(P .. "cap-" .. w)
  -- the currents, each in pieces two strips tall (one picture each: a long one the game would leave out
  -- once its middle is off the screen), the top FADE_STRIPS fading; made after the column, over it
  lk.cur = {}
  for ci, x in ipairs(w <= 2 and CUR_NARROW or CUR_WIDE) do
    local v = (ci - 1) % 3 + 1
    local off = math.random(0, 23)
    for pi = 0, top / 2 - 1 do
      local j = pi - (top - FADE_STRIPS) / 2 + 1     -- 1..5 at the top
      local name = P .. "current-" .. v .. (j >= 1 and ("-fade-" .. j) or "")
      local o = keep(lk, rendering.draw_animation({ animation = name, target = at(lk, 0, 0), surface = surface,
        render_layer = COLUMN, tint = grey(0), animation_offset = off }))
      lk.cur[#lk.cur + 1] = { o = o, x = x, p = pi }
    end
  end
end

local function open(b, surface)
  local lk = b.lk
  local col = b.width
  lk.gf, lk.ga = 0.15, 0
  -- the foot a layer below the column (in one layer the game draws what is lower on the screen over the rest)
  lk.foot = { anim(lk, surface, P .. "foot-left", "higher-object-above"), anim(lk, surface, P .. "foot-mid", "higher-object-above"),
    anim(lk, surface, P .. "foot-right", "higher-object-above") }
  column(lk, col, surface)
  lk.gring = keep(lk, rendering.draw_sprite({ sprite = P .. "ring", x_scale = 0.5, y_scale = 0.5, target = at(lk, 0, 0),
    surface = surface, render_layer = "ground-patch-higher2" }))
  lk.light = keep(lk, rendering.draw_light({ sprite = "utility/light_medium", scale = 8 * grow(col), intensity = 1,
    color = { 1, 0.9, 0.6 }, target = at(lk, 0, 0), surface = surface }))
  local function fill()
    return keep(lk, rendering.draw_polygon({ color = grey(0), vertices = oval_fill(lk, 1), surface = surface,
      render_mode = "chart" }))
  end
  lk.gmap = { haze = fill(), disc = fill(), rim = oval(lk, 1, { color = grey(0), width = 3, surface = surface,
    render_mode = "chart" }), oval = true }
  layout(lk, col, true)
  play(b, surface, "impact")
  play(b, surface, "impact-whoosh")
  hum_make(b, surface)
end

-- Its pulse: a whoosh FIRST_PULSE ticks after it opens, then one every PULSE_EVERY ticks (nothing
-- drawn; lk.gnext: the next). (Old saves' lk.gpulse, shock waves once drawn: gone.)
local function pulses(b, t, surface)
  local lk = b.lk
  if lk.gpulse then
    for _, p in pairs(lk.gpulse) do
      for _, o in pairs({ p.l, p.r }) do if o and o.valid then o.destroy() end end
    end
    lk.gpulse, lk.gfirst = nil, nil
  end
  if not lk.gnext then lk.gnext = t + FIRST_PULSE end
  if t >= lk.gnext then
    lk.gnext = t + PULSE_EVERY
    play(b, surface, "pulse")
  end
end

-- Marks: one as wide as the beam every 1.2 tiles moved (or every 1/3 s where it stays): glows gold and
-- goes out in 8 s; under it a brown burn darkens for 1 s, stays to 20 s, gone at 30 s.
local function trail(b, surface)
  local s = 1.2 * b.width / 2 / 0.75 * (0.9 + 0.2 * math.random())   -- 1.2 x the beam (the blot: about 0.75 of its 2-tile picture)
  local n = math.random(1, 4)
  local pos = { x = b.x + (math.random() - 0.5) * 0.6, y = b.y + (math.random() - 0.5) * 0.6 * SQ }
  if U.is_liquid(surface, pos) then return end                 -- no burn on water (a liquid look: later)
  -- (as squashed as the oval it hits: not turned, or the oval would lean)
  local burn = rendering.draw_sprite({ sprite = P .. "burn-" .. n, x_scale = s, y_scale = s * SQ,
    target = pos, surface = surface, render_layer = "ground-layer-5", tint = grey(0) })
  local glow = rendering.draw_sprite({ sprite = P .. "burnglow-" .. n, x_scale = s, y_scale = s * SQ,
    target = pos, surface = surface, render_layer = "ground-layer-5", tint = { 1, 0.75, 0.3, 1 } })
  LK.init()
  storage.beam_trails[#storage.beam_trails + 1] = { burn = burn, glow = glow, t0 = game.tick }
end

local function friendly_fire()
  local s = settings.global["iosys-friendly-fire"]
  return s == nil or s.value ~= false
end
-- (the map setting for the strikes' fire: on unless turned off)
local function beam_fire()
  local s = settings.global["iosys-strike-fire"]
  return s == nil or s.value ~= false
end

-- A beam no one watches does not move its pictures (opening, closing, growing or narrowing, breathing,
-- dust, the ring on the ground): they are placed once as they end up. Watching: a connected player (of
-- any force) whose view is on its surface, not on the map (the column is not drawn there), and near
-- enough to have any of it on the screen -- WATCH_X tiles to either side, WATCH_UP above the view's
-- middle, WATCH_DOWN below it (the column stands HEIGHT tiles tall over its foot); wide enough for the
-- farthest zoom on a large screen. What it does to the world goes on unwatched: damage, marks, fire,
-- sounds, its oval on the map.
local WATCH_X, WATCH_UP, WATCH_DOWN = 320, 200, 330
-- Where the players look, read once a tick for all the beams (not kept in storage: the same on every
-- machine, being read from the game on the tick it is asked for).
local views = { tick = -1, list = {} }
local function views_now(tick)
  if views.tick ~= tick then
    local list = {}
    for _, p in pairs(game.connected_players) do
      if p.render_mode ~= defines.render_mode.chart then
        local pos = p.position
        list[#list + 1] = { s = p.surface_index, x = pos.x, y = pos.y }
      end
    end
    views.tick, views.list = tick, list
  end
  return views.list
end
LK.views = views_now
-- Whether any of those views (list: { s = surface index, x, y } each) has the beam at x, y in it.
function LK.watched(surface_index, x, y, list)
  for i = 1, #list do
    local v = list[i]
    if v.s == surface_index then
      local dx, dy = x - v.x, y - v.y
      if dx >= -WATCH_X and dx <= WATCH_X and dy >= -WATCH_UP and dy <= WATCH_DOWN then return true end
    end
  end
  return false
end

-- Every tick while it fires (t: ticks since it came down).
function LK.tick(b, t, surface)
  local lk = b.lk
  if not lk then return end
  if t == 0 then
    for _, o in ipairs({ lk.dot, lk.mdot }) do if o.valid then o.destroy() end end
    each_valid(lk.ring, function(o) o.destroy() end)
    each_valid(lk.mring, function(o) o.destroy() end)
    for _, q in pairs(lk.sight) do if q.o.valid then q.o.destroy() end end
    lk.sight = {}
  end
  if t < G_LINE then return end                     -- the red line a little longer
  if t == G_LINE then
    if lk.line and lk.line.valid then lk.line.destroy() end
    open(b, surface)
  end
  -- (made wider or narrower: as wide as it has grown or narrowed to, every tick until it is there)
  local col, wide = b.width, false
  if lk.wt0 then
    local q = (game.tick - lk.wt0) / G_WIDE
    if q >= 1 or lk.gf ~= 1 then
      lk.wt0, lk.wfrom = nil, nil
    else
      col, wide = lk.wfrom + (b.width - lk.wfrom) * (1 - (1 - q) ^ 2), true
    end
  end
  lk.shown = col
  local seen = LK.watched(b.surface, b.x, b.y, views_now(game.tick))
  -- open wide (fully there while still thin), then breathe a little (the white middle only)
  if t < G_LINE + G_OPEN then
    local q = (t - G_LINE) / G_OPEN
    lk.gf = 0.15 + 0.85 * q; lk.ga = math.min(1, q / 0.3)
    if seen then layout(lk, col, true) end
  else
    local first = lk.gf ~= 1 or wide or lk.wlast ~= nil
    lk.wlast = wide or nil
    lk.gf, lk.ga = 1, 1
    -- (unwatched: placed only as it is open, and as it has grown or narrowed to its new width)
    if (seen or not wide) and (first or (seen and t % 2 == 0)) then
      lk.gm = mid(col) * (1 + 0.012 * math.sin(t * 2 * math.pi / 40))
      layout(lk, col, first)
      if first and lk.light.valid then lk.light.scale = 8 * grow(col) end
    end
    pulses(b, t, surface)
  end
  -- the ring on the ground runs out to about 26 tiles (by the default width) over 40 ticks, once
  if lk.gring and lk.gring.valid then
    local r = (t - G_LINE) / 40
    if r >= 1 or not seen then lk.gring.destroy(); lk.gring = nil
    else
      local s = (0.6 + 6 * (1 - (1 - r) ^ 2)) * col / FOOT_DEF
      lk.gring.x_scale, lk.gring.y_scale = s, s
      lk.gring.color = grey(1 - r ^ 2)
    end
  end
  -- grey dust rolling out of the foot
  if seen and t % 5 == 0 then
    local m = mid(col)
    for _ = 1, 2 do
      local ang = math.random() * 2 * math.pi
      surface.create_trivial_smoke({ name = "smoke-building",
        position = { b.x + math.cos(ang) * (K * 0.5 + m / 2), b.y + math.sin(ang) * (K * 0.3 + m / 4) } })
    end
  end
  if lk.gf == 1 then
    if lk.moved >= 1.2 or t % 20 == 0 then lk.moved = 0; trail(b, surface) end
    local r = col * 0.3
    -- grass and small decoratives burnt away for good
    if t % 10 == 0 then
      surface.destroy_decoratives({ area = { { b.x - r, b.y - r * SQ }, { b.x + r, b.y + r * SQ } } })
    end
    -- fire left behind (it burns one's own too: only with friendly fire; and its map setting)
    if (lk.fdist >= 1.5 or t % 30 == 0) and friendly_fire() and beam_fire() then
      lk.fdist = 0
      local pos = { x = b.x + (math.random() * 2 - 1) * r, y = b.y + (math.random() * 2 - 1) * r * SQ }
      if not U.is_liquid(surface, pos) then                    -- no fire on water
        surface.create_entity({ name = "fire-flame", force = game.forces[b.force], position = pos })
      end
    end
  end
end

-- A beam that comes down at once, without aiming (a hunt's beam made wider or narrower): its
-- column opens when LK.tick is next called with t = LK.G_LINE.
LK.G_LINE = G_LINE
function LK.drop(b, surface)
  local anchor = surface.create_entity({ name = S.BEAM_ANCHOR, position = { b.x, b.y }, create_build_effect_smoke = false })
  if not anchor then return end
  anchor.destructible = false
  b.lk = { anchor = anchor, objs = {}, sight = {}, moved = 0, fdist = 0 }
end

-- The beam made wider or narrower (b.width and b.radius already the new ones; old: its width before).
-- Aiming: its sight the new size. Open: its column's pictures made for the new width at once, sized as
-- before, growing or narrowing to it over G_WIDE ticks (still opening: it opens to the new width); its
-- hum the new width's.
LK.G_WIDE = G_WIDE
function LK.rewidth(b, old, surface)
  local lk = b.lk
  if not (lk and lk.anchor.valid) or old == b.width then return end
  if not lk.gp then
    if lk.ring_r then
      local r = b.radius
      local pts = U.oval_points({ x = 0, y = 0 }, r, r * SQ, OVAL)
      for _, list in ipairs({ lk.ring, lk.mring }) do
        if type(list) == "table" then
          for i, o in ipairs(list) do
            local q, n = pts[i], pts[i % #pts + 1]
            if o.valid and q then o.from, o.to = at(lk, q.x, q.y), at(lk, n.x, n.y) end
          end
        end
      end
      lk.ring_r = r
      sight_place(lk, r)
    end
    return
  end
  local from = lk.shown or old
  column(lk, b.width, surface)
  if lk.gf == 1 then
    lk.wfrom, lk.wt0, lk.gm = from, game.tick, nil
    layout(lk, from, true)
  else
    layout(lk, b.width, true)
  end
  if lk.hum and lk.hum[1] and LK.sound("hum-laser", old) ~= LK.sound("hum-laser", b.width) then
    for _, h in pairs(lk.hum) do if h.valid then h.destroy() end end
    hum_make(b, surface)
  end
end

-- A quiet beam becomes the one heard (the one heard before went out): its hum from now on.
function LK.voice(b, surface)
  if not b.quiet then return end
  b.quiet = nil
  local lk = b.lk
  if lk and lk.gp and not (lk.hum and lk.hum[1]) and lk.anchor.valid then hum_make(b, surface) end
end

-- The beam moved (by s tiles): its hidden thing and its hum go with it.
function LK.move(b, s)
  local lk = b.lk
  if not lk then return end
  if lk.anchor.valid then lk.anchor.teleport({ b.x, b.y }) end
  lk.moved = lk.moved + s
  lk.fdist = lk.fdist + s
  for _, h in pairs(lk.hum or {}) do
    if h.valid then h.set_beam_source({ b.x, b.y - 1 }); h.set_beam_target({ b.x, b.y }) end
  end
end

local function destroy(lk)
  for _, o in pairs(lk.objs) do if o.valid then o.destroy() end end
  for _, p in pairs(lk.gpulse or {}) do
    for _, o in pairs({ p.l, p.r }) do if o.valid then o.destroy() end end
  end
  for _, h in pairs(lk.hum or {}) do if h.valid then h.destroy() end end
  if lk.anchor.valid then lk.anchor.destroy() end
end

-- The beam stops: an open column narrows out (its close heard), anything else goes at once.
function LK.close(b)
  local lk = b.lk
  if not lk then return end
  b.lk = nil
  local surface = game.surfaces[b.surface]
  if not (lk.gp and surface and lk.anchor.valid) then destroy(lk); return end
  for _, p in pairs(lk.gpulse or {}) do
    for _, o in pairs({ p.l, p.r }) do if o.valid then o.destroy() end end
  end
  lk.gpulse = nil
  lk.closing, lk.col = game.tick, lk.shown or b.width
  lk.cs, lk.cx, lk.cy = b.surface, b.x, b.y -- (where it was: whether anyone watches it narrow out)
  LK.init()
  storage.beam_closing[#storage.beam_closing + 1] = lk
  play(b, surface, "close")
end

-- Every tick: closing columns, and every 6 ticks the marks cooling (both outlive their beams).
function LK.tick_rest(tick)
  local closing = storage.beam_closing
  for i = #closing, 1, -1 do
    local lk = closing[i]
    local c = tick - lk.closing
    -- (unwatched: gone at once; one from an older save, with no place kept: narrows out as before)
    if c < G_OPEN and lk.anchor.valid and (not lk.cs or LK.watched(lk.cs, lk.cx, lk.cy, views_now(tick))) then
      local q = 1 - c / G_OPEN
      lk.gf = 0.15 + 0.85 * q; lk.ga = math.min(1, q / 0.3)
      layout(lk, lk.col, true)
      if lk.light.valid then lk.light.intensity = lk.ga end
    else
      destroy(lk)
      table.remove(closing, i)
    end
  end
  local trails = storage.beam_trails
  if tick % 6 ~= 0 or not trails[1] then return end
  -- (they are kept in the order they were made: only the ends change. The new ones, from the last back:
  -- the glow cooling to 8 s, the burn darkening to 1 s; the old ones, from the first: the burn fading
  -- from 20 s, gone at 30 s, taken off the front all at once. In between their colours stay.)
  for i = #trails, 1, -1 do
    local q = trails[i]
    local a = (tick - q.t0) / 60
    if a >= 8.25 then break end
    if q.glow.valid then
      if a >= 8 then q.glow.destroy()
      else
        local g = 1 - a / 8
        q.glow.color = { g, g * (0.75 - 0.35 * (1 - g)), g * 0.3 * g, g }   -- gold, reddening as it cools
      end
    end
    if a < 1.25 and q.burn.valid then
      local d = math.min(a, 1) * 0.65
      q.burn.color = { 0.16 * d, 0.11 * d, 0.07 * d, d }
    end
  end
  local n, gone = #trails, 0
  for i = 1, n do
    local q = trails[i]
    local a = (tick - q.t0) / 60
    if a < 20 then break end
    if a >= 30 or not q.burn.valid then
      if q.burn.valid then q.burn.destroy() end
      if q.glow.valid then q.glow.destroy() end
      if gone == i - 1 then gone = i end
    else
      local d = (1 - (a - 20) / 10) * 0.65
      q.burn.color = { 0.16 * d, 0.11 * d, 0.07 * d, d }
    end
  end
  if gone > 0 then
    for i = 1, n - gone do trails[i] = trails[i + gone] end
    for i = n - gone + 1, n do trails[i] = nil end
  end
end

function LK.busy()
  return (storage.beam_closing and storage.beam_closing[1] ~= nil) or (storage.beam_trails and storage.beam_trails[1] ~= nil)
end

return LK
