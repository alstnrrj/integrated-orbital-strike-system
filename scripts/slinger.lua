-- Asteroid Slinger (2.3.0, draft; docs/asteroid-slinger.md): asteroid grapplers round a dock hold an
-- asteroid, and the designator drops it on the planet below like an impact rod.
--
-- Docks: each grappler reaches over a square in front of it (S.SLINGER: from its front edge, larger
-- with quality; the game draws the same square when it is built or selected). Grapplers whose squares
-- overlap make a group; in a group, the squares of those facing the same way are put together (their
-- bounding box), and where those of every direction meet is the dock: its middle is where the asteroid
-- is held, its smaller side and the grapplers decide the largest size it holds (S.SLINGER.need).
-- At least three directions (a U cut into the platform's edge), and its middle over empty space.
-- Worked out again only when a grappler is built or removed.
--
-- Asteroids: an empty dock whose grapplers all have power rolls every S.SLINGER.roll_ticks for one,
-- by the game's own spawn rate of the sizes it holds where the platform is (times chance_mult). It is
-- only drawn (it takes no room and nothing hits it) until it is dropped.
--
-- storage.slinger = {
--   grapplers = { [unit_number] = entity },
--   docks = { [surface index] = { { center, size, side, members = { entity, ... }, held, marks }, ... } },
--   held = { [surface index] = { { position, size, asteroid, look, force, render }, ... } },
--   catches = { [surface index] = { { center, asteroid, look, size, force, start, x0, y0, yc, ta, o0, render, dock,
--     forced, lost, lx, ly, lo, la, lv, under,   (lost: let loose, going away from lx, ly at lv; SL.let_loose)
--     tf, th, k, ramp, hold, hands = { [unit_number] = { x, y } }, ropes = { [unit_number] = { line, line, tip } } }, ... } },
--     (its harpoons, SL.plan_catch: the arms come out at tf, the harpoons hit at th, reeled in k times as fast)
--   drops = { [surface index] = { { position, asteroid, look, size, start, o0, render, dock }, ... } },
--     (look: which of its round pictures, S.SLINGER_LOOKS; nil: its only one)
--     (being caught and being let go: drawn moving every tick, SL.animate; 5단계 3, 5)
--   settings = { [unit_number] = { sizes, kinds } },  (nil: every size and kind; see "Settings")
--   tests = { [unit_number] = { entity, asteroid, held } },  (test grapplers; see "Test buildings")
--   looks = { [unit_number] = { dir, lamp, state, lower = { render, ... }, work } },  (see "Its look")
-- }
-- (held: also texts, its Alt-mode lines over it)
local S = require("shared")
local U = require("scripts.util")
local CRT = require("scripts.crater")
local D = require("scripts.due")
local FX = require("scripts.fx")

local SL = {}
local C = S.SLINGER

function SL.on() return prototypes.entity[S.GRAPPLER] ~= nil end

function SL.init()
  storage.slinger = storage.slinger or {}
  local st = storage.slinger
  st.grapplers = st.grapplers or {}
  st.docks = st.docks or {}
  st.held = st.held or {}
  st.settings = st.settings or {}
  st.tests = st.tests or {}
  st.looks = st.looks or {}
  st.catches = st.catches or {}
  st.drops = st.drops or {}
  st.left = st.left or {}
  st.boxes = st.boxes or {}
  st.infusions = st.infusions or {}
  st.drifting = nil -- (2.3.0 tests: real suitable asteroids drifting in, gone 2026-12-07)
end

------------------------------------------------------------------------------------------------
-- Docks
------------------------------------------------------------------------------------------------
-- The way a grappler faces: the unit vector out of its front (north is up, as the collector's).
local FORWARD = {
  [defines.direction.north] = { 0, -1 }, [defines.direction.east] = { 1, 0 },
  [defines.direction.south] = { 0, 1 }, [defines.direction.west] = { -1, 0 },
}

-- The square a grappler reaches over: { x1, y1, x2, y2 }.
function SL.reach_box(position, direction, quality_level)
  local f = FORWARD[direction] or FORWARD[defines.direction.north]
  -- (by quality level; one not listed takes the nearest below, as the game's other numbers here)
  local level, best = quality_level or 0, 0
  for l in pairs(C.reach_level) do if l <= level and l > best then best = l end end
  local half = C.reach_level[best] / 2
  local mid = C.wall + C.gap + half
  local cx, cy = position.x + f[1] * mid, position.y + f[2] * mid
  return { cx - half, cy - half, cx + half, cy + half }
end

-- A grappler's holding force by its quality level (one not listed takes the nearest below).
function SL.hold_force(quality_level)
  local level, best = quality_level or 0, 0
  for l in pairs(C.hold_level) do if l <= level and l > best then best = l end end
  return C.hold_level[best]
end

local function overlap(a, b) return a[1] < b[3] and b[1] < a[3] and a[2] < b[4] and b[2] < a[4] end

-- The docks the grapplers make. list: { { entity, box, dir, force }, ... } (force: its holding force;
-- nil: a normal one's). A dock holds the largest size its square is wide enough for and its grapplers'
-- holding force added up is enough for (dock.force); dock.lack = { size, by }: the next size its square
-- is wide enough for, and the force it is short of. has_floor(box): whether any of the
-- platform's floor is inside the shared square (nil: not asked). max_size: the largest size a dock may
-- hold (nil: any; the huge ones need their research). Returns { { center, size, side, members, box }, ... },
-- and those with floor inside, made no dock (user, 2026-12-07: the dock's space all empty), the same way.
-- (Pure, for the tests.)
function SL.find_docks(list, has_floor, max_size)
  -- groups of overlapping squares
  local n = #list
  local parent = {}
  for i = 1, n do parent[i] = i end
  local function root(i)
    while parent[i] ~= i do parent[i] = parent[parent[i]]; i = parent[i] end
    return i
  end
  for i = 1, n do
    for j = i + 1, n do
      if overlap(list[i].box, list[j].box) then parent[root(i)] = root(j) end
    end
  end
  local groups = {}
  for i = 1, n do
    local r = root(i)
    groups[r] = groups[r] or {}
    table.insert(groups[r], list[i])
  end
  local docks, blocked = {}, {}
  for _, g in pairs(groups) do
    if #g >= C.min_grapplers then
      -- the bounding box of each direction's squares, then where they all meet
      local by_dir, dirs = {}, 0
      for _, m in ipairs(g) do
        local b = by_dir[m.dir]
        if not b then b = { m.box[1], m.box[2], m.box[3], m.box[4] }; by_dir[m.dir] = b; dirs = dirs + 1
        else
          b[1], b[2] = math.min(b[1], m.box[1]), math.min(b[2], m.box[2])
          b[3], b[4] = math.max(b[3], m.box[3]), math.max(b[4], m.box[4])
        end
      end
      if dirs >= C.min_directions then
        local x1, y1, x2, y2 = -math.huge, -math.huge, math.huge, math.huge
        for _, b in pairs(by_dir) do
          x1, y1 = math.max(x1, b[1]), math.max(y1, b[2])
          x2, y2 = math.min(x2, b[3]), math.min(y2, b[4])
        end
        if x2 > x1 and y2 > y1 then
          local side = math.min(x2 - x1, y2 - y1)
          local center = { x = (x1 + x2) / 2, y = (y1 + y2) / 2 }
          -- the grapplers reaching into it
          local members = {}
          local shared = { x1, y1, x2, y2 }
          local force = 0
          for _, m in ipairs(g) do
            if overlap(m.box, shared) then
              members[#members + 1] = m.entity
              force = force + (m.force or C.hold_level[0])
            end
          end
          local size, lack
          for _, s in ipairs(C.sizes) do
            local need = C.need[s]
            if side >= need.side and #members >= C.min_grapplers then
              if force >= need.force then size, lack = s, nil
              elseif not lack then lack = { size = s, by = need.force - force } end
            end
            if s == max_size then break end
          end
          if size then
            local dock = { center = center, size = size, side = side, members = members, box = shared, force = force, lack = lack }
            if has_floor and has_floor(shared) then
              blocked[#blocked + 1] = dock
            else
              docks[#docks + 1] = dock
            end
          end
        end
      end
    end
  end
  local function order(a, b) return a.center.y < b.center.y or (a.center.y == b.center.y and a.center.x < b.center.x) end
  table.sort(docks, order)
  table.sort(blocked, order)
  return docks, blocked
end

-- Whether any tile of a surface's floor is inside a square { x1, y1, x2, y2 } (its tiles' middles
-- inside; the first one found ends it).
function SL.floor_in(surface, b)
  for x = math.floor(b[1]) + 0.5, b[3], 1 do
    if x > b[1] and x < b[3] then
      for y = math.floor(b[2]) + 0.5, b[4], 1 do
        if y > b[2] and y < b[4] then
          local t = surface.get_tile(math.floor(x), math.floor(y))
          if t and t.valid and not t.collides_with("empty_space") then return true end
        end
      end
    end
  end
  return false
end

local function size_rank(size)
  for i, s in ipairs(C.sizes) do if s == size then return i end end
  return 0
end

-- (a rope's table holds its way, a string, beside its pictures: not those)
local function kill(obj)
  local t = type(obj)
  if (t == "table" or t == "userdata") and obj.valid then obj.destroy() end
end
-- Every asteroid of a dock, coming, held, let go or drifting away, on the lowest layer, never changed
-- (user, 2026-12-07): under the platform's floor, its sides and edge, the grapplers' hands and arms
-- (on "background-transitions" it went over the edge's pieces lower down the screen; moved over the
-- floor at the grab, a big one came up over it).
-- Everything of a catch is drawn on the lowest layer: under the platform's floor and under its edge
-- (the next layer up, "background-transitions", is the edge's own: an asteroid there was drawn over it;
-- user's video, 2026-12-07). Within a layer the game orders pictures by their targets, lower on the
-- screen over higher -- not by when they were made, not by bring_to_front / move_to_back (seen in the
-- game, tools/repro/zz-iosys-shot-layers) -- so the arm's pictures are drawn SORT tiles from their
-- targets (shifted pictures, prototypes/slinger.lua): the hand (the collector's "head": both its claws)
-- from a target above, always under the asteroids; its links and the hand's top (its middle rod) from
-- targets below, always over them. The harpoons' lines and the asteroids themselves: by where they are.
local ROCK_LAYER = "zero"
local LOW_LAYER = ROCK_LAYER
local SORT = S.SLINGER.arm.sort
-- The hand's frame on an asteroid (user, 2026-12-07): a little open, not shut -- its claws, under the
-- asteroid, reach out past its edge that way (shut they are all but hidden).
local GRIP = 2
local function inside(p, b) return p.x >= b[1] and p.x <= b[3] and p.y >= b[2] and p.y <= b[4] end

-- A dock's line: the largest size it holds, its shared square's width x height and its grapplers.
local function size_text(n) return string.format("%g", math.floor(n * 10 + 0.5) / 10) end
function SL.dock_caption(dock)
  local b = dock.box
  return { "iosys-gui.slinger-dock", { "iosys-gui.slinger-size-" .. dock.size }, #dock.members,
    size_text(b[3] - b[1]), size_text(b[4] - b[2]), dock.force or 0 }
end
-- Its line in a grappler's panel (user, 2026-12-09): the size and the square; its holding force has a
-- line of its own, with the force the largest size its square is wide enough for needs (SL.dock_need:
-- the size it holds, or the next one its force is short of).
function SL.dock_short_caption(dock)
  local b = dock.box
  return { "iosys-gui.slinger-dock-short", { "iosys-gui.slinger-size-" .. dock.size }, size_text(b[3] - b[1]), size_text(b[4] - b[2]) }
end
function SL.dock_need(dock)
  local need = C.need[(dock.lack and dock.lack.size) or dock.size]
  return need and need.force or 0
end
-- The line over the dock itself: no grapplers counted (user, 2026-12-07; the windows keep them).
function SL.dock_mark_caption(dock)
  local b = dock.box
  return { "iosys-gui.slinger-dock-mark", { "iosys-gui.slinger-size-" .. dock.size }, size_text(b[3] - b[1]), size_text(b[4] - b[2]) }
end

-- The shared square of each dock drawn on the platform, with the largest size it holds (draft: so it
-- can be seen whether the grapplers make one). floor: one made no dock by the floor inside it, in red
-- (always seen); the others only in Alt mode (user, 2026-12-07). player: drawn for that player only,
-- seen always (a grappler of it pointed at with Alt mode off; SL.reach_view).
local function dock_marks(surface, dock, floor, player)
  local alt = not floor and not player
  return {
    rendering.draw_rectangle({
      color = floor and { 0.5, 0.1, 0.08, 0.4 } or { 0.15, 0.45, 0.2, 0.25 }, width = 2, filled = false,
      left_top = { dock.box[1], dock.box[2] }, right_bottom = { dock.box[3], dock.box[4] },
      surface = surface, draw_on_ground = true, only_in_alt_mode = alt, players = player and { player } or nil,
    }),
    rendering.draw_text({
      text = floor and { "iosys-gui.slinger-dock-floor" } or SL.dock_mark_caption(dock),
      color = floor and { 1, 0.4, 0.3, 0.9 } or { 0.6, 0.9, 0.6, 0.8 }, scale = 1.2, alignment = "center", vertical_alignment = "middle",
      target = { x = dock.center.x, y = dock.box[2] + 0.8 }, surface = surface,
      only_in_alt_mode = alt, players = player and { player } or nil,
    }),
  }
end
local function mark_dock(surface, dock, floor) dock.marks = dock_marks(surface, dock, floor) end

-- The largest size the force's docks hold: the huge ones too, with no research (user, 2026-12-15).
function SL.max_size() return "huge" end

local function forget_marks(dock) for _, m in pairs(dock.marks or {}) do kill(m) end end

local function drop_held(h)
  kill(h.render)
  for _, t in pairs(h.texts or {}) do kill(t) end
  h.texts = nil
end

-- One held lost with no dock to let it go (its dock gone or too small now; user, 2026-12-09: not gone
-- there and then): drifting off down the screen as one thrown away (show_drop's drift) -- at once, no
-- hands to open and no arms' sound; of no dock (free), so the docks there are not kept busy.
local function drift_away(si, h, tick)
  for _, t in pairs(h.texts or {}) do kill(t) end
  h.texts = nil
  local r = h.render
  if not (r and r.valid) then return end
  local st = storage.slinger
  st.drops[si] = st.drops[si] or {}
  table.insert(st.drops[si], { position = h.position, asteroid = h.asteroid, look = h.look, size = h.size,
    start = tick - C.drop.open, render = r, o0 = r.orientation or 0, drift = true, free = true, sounded = true })
end
SL.drift_away = drift_away

-- The weight of the asteroids held (user, 2026-12-09): only tiles and the hub add to a platform's weight
-- (tools/heavytile_probe.ps1), so for each dock holding one the foundation tile under the middle of its
-- first grapplers is the heavier copy of that asteroid (S.GRAPPLER_MASS .. its name; placed by and
-- mined into the foundation's item, a blueprint takes it as the foundation). Set right whenever what is
-- held changes; st.mass[si][key] = { x, y, name, mass }. Another mod's floor there: no weight. The test
-- grapplers': none.
local MASS_TILES
local function mass_tiles()
  if not MASS_TILES then
    MASS_TILES = {}
    local n = #S.GRAPPLER_MASS
    for name in pairs(prototypes.tile) do
      if name:sub(1, n) == S.GRAPPLER_MASS then MASS_TILES[name] = true end
    end
  end
  return MASS_TILES
end
function SL.weigh(si)
  local st = storage.slinger
  local surface = game.surfaces[si]
  st.mass = st.mass or {}
  local was = st.mass[si] or {}
  if not (surface and surface.valid) then st.mass[si] = nil; return end
  local want = {}
  for _, dock in ipairs(st.docks[si] or {}) do
    local h = dock.held
    local mass = h and not dock.test and S.asteroid_mass(h.asteroid, h.size)
    if mass and prototypes.tile[S.GRAPPLER_MASS .. h.asteroid] then
      for _, e in ipairs(dock.members) do
        if e.valid then
          local x, y = math.floor(e.position.x), math.floor(e.position.y)
          local key = x .. "," .. y
          if not want[key] then
            want[key] = { x = x, y = y, name = S.GRAPPLER_MASS .. h.asteroid, mass = mass }
            break
          end
        end
      end
    end
  end
  local tiles, now = {}, {}
  for key, m in pairs(was) do
    local w = want[key]
    if not w then
      local t = surface.get_tile(m.x, m.y)
      if t.valid and t.name == m.name then tiles[#tiles + 1] = { name = S.FOUNDATION, position = { m.x, m.y } } end
    elseif w.name == m.name then
      now[key] = w -- (its weight as it is now: one changed since it was put there)
    end
  end
  for key, w in pairs(want) do
    if not now[key] then
      local t = surface.get_tile(w.x, w.y)
      -- (the foundation, or the heavier copy of another size that was there)
      if t.valid and (t.name == S.FOUNDATION or (was[key] and t.name == was[key].name)) then
        tiles[#tiles + 1] = { name = w.name, position = { w.x, w.y } }
        now[key] = w
      end
    end
  end
  if tiles[1] then surface.set_tiles(tiles, false, false, false, false) end
  st.mass[si] = next(now) and now or nil
end
-- Heavy tiles nothing remembers (a version before, a dock lost unseen): the foundation again.
function SL.sweep_mass(surface)
  local st = storage.slinger
  local mine = st.mass and st.mass[surface.index] or {}
  local names = {}
  for name in pairs(mass_tiles()) do if prototypes.tile[name] then names[#names + 1] = name end end
  if not names[1] then return end
  local tiles = {}
  for _, t in pairs(surface.find_tiles_filtered({ name = names })) do
    local m = mine[t.position.x .. "," .. t.position.y]
    if not (m and m.name == t.name) then tiles[#tiles + 1] = { name = S.FOUNDATION, position = t.position } end
  end
  if tiles[1] then surface.set_tiles(tiles, false, false, false, false) end
end

local share -- (below, "Settings": every grappler of a dock given its first built's setting)
local test_docks -- (below, "Test buildings": the docks the test grapplers of a surface make)

-- The docks of a surface worked out again (a grappler built or removed; gone: one being removed).
-- Asteroids held stay where a dock still holds their size there; the others float away.
function SL.refresh(surface, gone)
  local st = storage.slinger
  local si = surface.index
  -- (what the docks were charged with: to the docks that stand there after, below)
  local charged = {}
  for _, dock in pairs(st.docks[si] or {}) do
    forget_marks(dock)
    if not dock.test and (dock.charge or 0) > 0 then charged[#charged + 1] = { center = dock.center, n = dock.charge } end
  end
  st.blocked = st.blocked or {}
  for _, dock in pairs(st.blocked[si] or {}) do forget_marks(dock) end
  local list = {}
  for unit, e in pairs(st.grapplers) do
    if not e.valid then st.grapplers[unit] = nil
    elseif e.surface == surface and e ~= gone then
      list[#list + 1] = { entity = e, dir = e.direction, box = SL.reach_box(e.position, e.direction, e.quality.level),
        force = SL.hold_force(e.quality.level) }
    end
  end
  local platform = surface.platform
  local docks, blocked = SL.find_docks(list, function(b) return SL.floor_in(surface, b) end,
    SL.max_size(platform and platform.force))
  st.docks[si] = docks[1] and docks or nil
  st.blocked[si] = blocked[1] and blocked or nil
  for _, dock in ipairs(docks) do mark_dock(surface, dock); share(dock) end
  for _, dock in ipairs(blocked) do mark_dock(surface, dock, true) end
  -- the catalyst charged: to the dock its old dock's middle is in now (what is past its cap, and
  -- that of a dock that is no more, is lost); every box open again till the next look (SL.charge_tick)
  for _, old in ipairs(charged) do
    for _, dock in ipairs(docks) do
      if inside(old.center, dock.box) then
        dock.charge = math.min(S.SLINGER.catalyst.cap[dock.size] or 0, (dock.charge or 0) + old.n)
        break
      end
    end
  end
  SL.open_boxes(si)
  -- the asteroids held: to the dock they are in, if it holds their size
  local keep = {}
  for _, h in ipairs(st.held[si] or {}) do
    local home
    for _, dock in ipairs(docks) do
      local b = dock.box
      if not dock.held and h.position.x >= b[1] and h.position.x <= b[3] and h.position.y >= b[2] and h.position.y <= b[4]
        and size_rank(dock.size) >= size_rank(h.size) then
        home = dock
        break
      end
    end
    if home then
      home.held = h
      keep[#keep + 1] = h
    else
      drift_away(si, h, game.tick)
      local force = game.forces[h.force]
      if force then force.print({ "iosys-msg.slinger-lost", "[entity=" .. h.asteroid .. "]", { "iosys-gui.slinger-size-" .. h.size } }) end
    end
  end
  st.held[si] = keep[1] and keep or nil
  -- the asteroids being caught: to the dock they are coming to (its middle now), else they fade away;
  -- those being let go: to the dock they were in, for its arms
  for _, c in ipairs(st.catches[si] or {}) do
    c.dock = nil
    if not c.lost then
      for _, dock in ipairs(docks) do
        if not dock.held and not dock.catch and inside(c.center, dock.box) and size_rank(dock.size) >= size_rank(c.size) then
          dock.catch, c.dock = c, dock
          c.center = { x = dock.center.x, y = dock.center.y }
          break
        end
      end
      if not c.dock then SL.let_loose(c, game.tick) end
    end
  end
  for _, d in ipairs(st.drops[si] or {}) do
    d.dock = nil
    for _, dock in ipairs(docks) do
      if not d.free and not dock.drop and inside(d.position, dock.box) then dock.drop, d.dock = d, dock; break end
    end
  end
  -- the test grapplers: each a dock by itself, after the others
  for _, dock in ipairs(test_docks(surface, gone)) do docks[#docks + 1] = dock end
  st.docks[si] = docks[1] and docks or nil
  SL.weigh(si)
  SL.paint(si)
  SL.reach_redraw(si)
  if SL.on_changed then SL.on_changed(si) end
end

------------------------------------------------------------------------------------------------
-- The catalyst charged (user, 2026-12-15): a hidden box over each grappler (S.CATALYST_BOX; a test
-- grappler has none: it is never short), filled by inserter. storage.slinger.boxes = { [unit] = box }.
-- A dock's grapplers' boxes are emptied into the dock's own count (dock.charge, up to CT.cap of its
-- size: SL.eat -- every second, SL.charge_tick, and whenever it is asked for), whichever of them it was
-- put in; at its cap the boxes are shut (their bar; storage.slinger.shut = { [unit] = true }), so the
-- inserters stop. A grappler of no dock keeps what is put in it till it is of one.
------------------------------------------------------------------------------------------------
local CT = C.catalyst
local function box_of(e)
  local st = storage.slinger
  st.boxes = st.boxes or {}
  local box = st.boxes[e.unit_number]
  if box and box.valid then return box end
  if not prototypes.entity[S.CATALYST_BOX] then return nil end
  box = e.surface.create_entity({ name = S.CATALYST_BOX, position = e.position, force = e.force, create_build_effect_smoke = false })
  if not box then return nil end
  box.destructible = false
  local inv = box.get_inventory(defines.inventory.chest)
  -- (of any quality; a game that does not take the comparator: the plain name)
  if inv and not pcall(function() inv.set_filter(1, { name = S.CATALYST, quality = "normal", comparator = ">=" }) end) then
    pcall(function() inv.set_filter(1, S.CATALYST) end)
  end
  st.boxes[e.unit_number] = box
  return box
end
SL.box_of = box_of
local function stack_of(e)
  local box = e.valid and storage.slinger.boxes and storage.slinger.boxes[e.unit_number]
  local inv = box and box.valid and box.get_inventory(defines.inventory.chest)
  local stack = inv and inv[1]
  return stack and stack.valid_for_read and stack or nil
end
-- How much a grappler holds, and its dock (a test dock: never short).
function SL.catalyst_in(e)
  local stack = stack_of(e)
  return stack and stack.count or 0
end
function SL.catalyst_cap(dock) return CT.cap[dock.size] or 0 end
-- A dock's boxes emptied into its count, and shut or opened as it is full or not.
function SL.eat(dock)
  if dock.test then return end
  local st = storage.slinger
  local cap, n = SL.catalyst_cap(dock), dock.charge or 0
  for _, e in ipairs(dock.members) do
    if n >= cap then break end
    local stack = stack_of(e)
    if stack then
      local k = math.min(cap - n, stack.count)
      stack.count = stack.count - k
      n = n + k
    end
  end
  dock.charge = n > 0 and n or nil
  local full = n >= cap
  st.shut = st.shut or {}
  for _, e in ipairs(dock.members) do
    local unit = e.valid and e.unit_number
    if unit and (st.shut[unit] == true) ~= full then
      local box = st.boxes and st.boxes[unit]
      local inv = box and box.valid and box.get_inventory(defines.inventory.chest)
      if inv then
        if full then inv.set_bar(1) else inv.set_bar() end
        st.shut[unit] = full or nil
      end
    end
  end
end
-- (every box of a surface open again: its docks were worked out anew)
function SL.open_boxes(si)
  local st = storage.slinger
  for unit in pairs(st.shut or {}) do
    local box = st.boxes and st.boxes[unit]
    if not (box and box.valid) then
      st.shut[unit] = nil
    elseif box.surface_index == si then
      local inv = box.get_inventory(defines.inventory.chest)
      if inv then inv.set_bar() end
      st.shut[unit] = nil
    end
  end
end
-- Every second (control.lua): the docks' boxes looked into.
function SL.charge_tick()
  local st = storage.slinger
  if not (st and st.boxes and next(st.boxes) and next(st.docks)) then return end
  for _, docks in pairs(st.docks) do
    for _, dock in ipairs(docks) do SL.eat(dock) end
  end
end
function SL.catalyst_of(dock)
  if dock.test then return math.huge end
  SL.eat(dock)
  return dock.charge or 0
end
-- n taken from what a dock is charged with. Returns whether all of it was there.
function SL.take_catalyst(dock, n)
  if dock.test then return true end
  if SL.catalyst_of(dock) < n then return false end
  dock.charge = dock.charge - n
  if dock.charge <= 0 then dock.charge = nil end
  SL.eat(dock)
  return true
end
-- A grappler gone: what its box held into what mined it (buffer), else lost with it.
local function drop_box(entity, buffer)
  local st = storage.slinger
  local box = st.boxes and st.boxes[entity.unit_number]
  if not box then return end
  st.boxes[entity.unit_number] = nil
  if st.shut then st.shut[entity.unit_number] = nil end
  if not box.valid then return end
  local inv = box.get_inventory(defines.inventory.chest)
  local stack = inv and inv[1]
  if buffer and stack and stack.valid_for_read then buffer.insert(stack) end
  box.destroy()
end

function SL.built(entity)
  if not (entity and entity.valid and S.is_grappler(entity.name)) then return end
  local st = storage.slinger
  if entity.name == S.INF_GRAPPLER then
    st.tests[entity.unit_number] = { entity = entity }
  else
    st.grapplers[entity.unit_number] = entity
    box_of(entity)
  end
  SL.refresh(entity.surface)
end

function SL.removed(entity, buffer)
  if not (entity and entity.valid and S.is_grappler(entity.name)) then return end
  local st = storage.slinger
  if entity.name == S.INF_GRAPPLER then
    local t = st.tests[entity.unit_number]
    if t and t.held then drop_held(t.held) end
    st.tests[entity.unit_number] = nil
  else
    drop_box(entity, buffer)
    st.grapplers[entity.unit_number] = nil
    if st.settings then st.settings[entity.unit_number] = nil end
  end
  SL.forget_look(entity.unit_number)
  if entity.name == S.INF_GRAPPLER then SL.refresh(entity.surface, entity); return end
  -- (its dock looked at a moment later, SL.tiles_tick: a grappler upgraded is taken away and built again
  -- in one tick, and the dock keeps its asteroid and its catalyst)
  st.tiles_dirty = st.tiles_dirty or {}
  st.tiles_dirty[entity.surface.index] = true
end

-- Every grappler of the game found again (the mod added to a save, or a new version).
function SL.rescan()
  local st = storage.slinger
  st.grapplers = {}
  local tests = {}
  for _, surface in pairs(game.surfaces) do
    if surface.platform then
      for _, e in pairs(surface.find_entities_filtered({ name = S.GRAPPLER })) do
        st.grapplers[e.unit_number] = e
        box_of(e) -- (its catalyst box: one built before there were any)
        -- (its hidden recipe once ended every minute: the count and the bar set back; 2026-12-07)
        e.products_finished = 0
        e.crafting_progress = 0
      end
      if prototypes.entity[S.INF_GRAPPLER] then
        for _, e in pairs(surface.find_entities_filtered({ name = S.INF_GRAPPLER })) do
          local old = st.tests[e.unit_number]
          tests[e.unit_number] = { entity = e, asteroid = old and old.asteroid, asteroids = old and old.asteroids,
            held = old and old.held }
        end
      end
    end
  end
  for unit, t in pairs(st.tests) do if not tests[unit] and t.held then drop_held(t.held) end end
  st.tests = tests
  for si in pairs(st.docks) do if not game.surfaces[si] then st.docks[si] = nil end end
  for si in pairs(st.blocked or {}) do if not game.surfaces[si] then st.blocked[si] = nil end end
  for si in pairs(st.held) do if not game.surfaces[si] then st.held[si] = nil end end
  for si in pairs(st.catches or {}) do if not game.surfaces[si] then st.catches[si] = nil end end
  for si in pairs(st.drops or {}) do if not game.surfaces[si] then st.drops[si] = nil end end
  -- (one being caught whose asteroid is no more: its mod was taken out)
  for _, list in pairs(st.catches or {}) do
    for i = #list, 1, -1 do
      local c = list[i]
      if not SL.size_of(c.asteroid) then
        SL.forget_catch(c)
        table.remove(list, i)
      end
    end
  end
  for unit in pairs(st.settings or {}) do if not st.grapplers[unit] then st.settings[unit] = nil end end
  for unit, box in pairs(st.boxes or {}) do
    if not st.grapplers[unit] then
      if box.valid then box.destroy() end
      st.boxes[unit] = nil
    end
  end
  for si in pairs(st.mass or {}) do if not game.surfaces[si] then st.mass[si] = nil end end
  for si in pairs(st.box or {}) do if not game.surfaces[si] then st.box[si] = nil end end
  for _, surface in pairs(game.surfaces) do
    if surface.platform then SL.refresh(surface); SL.sweep_mass(surface) end
  end
end

-- The huge ones researched (or taken back): the force's docks worked out again.
function SL.on_research(force)
  for _, surface in pairs(game.surfaces) do
    local platform = surface.platform
    if platform and platform.valid and platform.force == force and storage.slinger then SL.refresh(surface) end
  end
end

function SL.forget_surface(si)
  local st = storage.slinger
  if not st then return end
  st.docks[si], st.held[si] = nil, nil
  if st.blocked then st.blocked[si] = nil end
  if st.catches then st.catches[si] = nil end
  if st.drops then st.drops[si] = nil end
  if st.mass then st.mass[si] = nil end
  if st.box then st.box[si] = nil end
  -- (the catalyst boxes that went with it)
  for unit, box in pairs(st.boxes or {}) do if not box.valid then st.boxes[unit] = nil end end
end

------------------------------------------------------------------------------------------------
-- Settings (step 4; 2026-12-07): the sizes caught (any of them) and the kinds (SL.kind_of; none
-- chosen: every kind), the same in every grappler of a dock (scripts/slinger_gui.lua, copied and in
-- blueprints by scripts/paste.lua). Stopping it is the game's enable condition (its wires). Kept by
-- grappler (storage.slinger.settings[unit], nil: the default); a dock takes its first built's (the
-- lowest unit number), so one built into a dock takes the dock's.
-- (Before: { on, min }: on is gone, min -- the smallest size caught -- read as the sizes from it up.)
------------------------------------------------------------------------------------------------
-- The kind of an asteroid: its name without its size ("big-metallic-asteroid": "metallic"; one not
-- named so, every mod's: its whole name). Asked once each.
local kind_cache = {}
local SIZE_WORDS = { "small-", "medium-", "big-", "huge-" }
local function kind_of(name)
  local v = kind_cache[name]
  if not v then
    v = name
    for _, w in ipairs(SIZE_WORDS) do
      if name:sub(1, #w) == w then v = name:sub(#w + 1):gsub("%-asteroid$", ""); break end
    end
    kind_cache[name] = v
  end
  return v
end
SL.kind_of = kind_of
-- Its kind's own damage (S.SLINGER_VARIANTS), or nil: the shot's own.
function SL.variant_of(name)
  local k = kind_of(name)
  return S.SLINGER_VARIANTS[S.SLINGER_SHOTS.medium][k] and k or nil
end

-- A setting given (from a window, a copy, a blueprint or an older version) made sound:
-- { sizes = { [size] = true/false }, kinds = { kind, ... } }. (A kind given as its chunk, as the
-- first 2.3.0 builds kept them: "metallic-asteroid-chunk" is "metallic".)
function SL.sound(s)
  s = type(s) == "table" and s or {}
  local sizes = {}
  local from
  for i, size in ipairs(C.sizes) do if s.min == size then from = i end end
  for i, size in ipairs(C.sizes) do
    if type(s.sizes) == "table" then sizes[size] = s.sizes[size] == true
    else sizes[size] = i >= (from or 1) end
  end
  local kinds, seen = {}, {}
  local known = SL.kind_rep and prototypes and prototypes.get_entity_filtered and SL.kind_rep
  for _, k in ipairs(type(s.kinds) == "table" and s.kinds or {}) do
    if type(k) == "string" then k = k:gsub("%-asteroid%-chunk$", "") end
    if type(k) == "string" and not seen[k] and (not known or known(k)) then
      seen[k] = true
      kinds[#kinds + 1] = k
    end
  end
  return { sizes = sizes, kinds = kinds }
end

local function is_default(s)
  for _, size in ipairs(C.sizes) do if not s.sizes[size] then return false end end
  return not s.kinds[1]
end

function SL.setting(unit)
  local st = storage.slinger
  return SL.sound(st and st.settings and st.settings[unit])
end

local function put(unit, s)
  local st = storage.slinger
  st.settings = st.settings or {}
  st.settings[unit] = not is_default(s) and SL.sound(s) or nil
end

-- The dock a grappler is in, or nil.
function SL.dock_of(entity)
  local st = storage.slinger
  for _, dock in ipairs(st and st.docks[entity.surface_index] or {}) do
    for _, e in ipairs(dock.members) do if e.valid and e == entity then return dock end end
  end
  return nil
end

-- Whether a grappler would make a dock but for the floor inside it.
function SL.floor_blocked(entity)
  local st = storage.slinger
  for _, dock in ipairs(st and st.blocked and st.blocked[entity.surface_index] or {}) do
    for _, e in ipairs(dock.members) do if e.valid and e == entity then return true end end
  end
  return false
end

------------------------------------------------------------------------------------------------
-- The platform's box (user, 2026-12-10): its floor's front, back and side rows, kept per platform in
-- st.box[si] = { l, t, r, b } (tiles l..r-1 across, t..b-1 down; t its front row, where the game's
-- asteroids come from 72 tiles ahead of). Floor laid: the box grown by those tiles. Taken up (or by
-- another mod): it is looked at again when next asked. Asteroids break floor with no event, so when
-- asked, at most once a roll (S.SLINGER.roll_ticks), its four edge rows are counted and moved in past
-- any left empty. Found first by the platform's chunks (once; a new dock, an old save).
------------------------------------------------------------------------------------------------
local NOT_FLOOR = { "empty-space", "out-of-map" }
local function floor_in(surface, l, t, r, b)
  return surface.count_tiles_filtered({ area = { { l, t }, { r, b } }, name = NOT_FLOOR, invert = true })
end
local function find_box(surface)
  local cl, ct, cr, cb
  for c in surface.get_chunks() do
    local x, y = c.x * 32, c.y * 32
    if floor_in(surface, x, y, x + 32, y + 32) > 0 then
      if not cl then cl, ct, cr, cb = c.x, c.y, c.x, c.y
      else cl, ct, cr, cb = math.min(cl, c.x), math.min(ct, c.y), math.max(cr, c.x), math.max(cb, c.y) end
    end
  end
  if not cl then return nil end
  return { l = cl * 32, t = ct * 32, r = (cr + 1) * 32, b = (cb + 1) * 32 }
end
-- Its edge rows moved in past those with no floor (a row or two, mostly).
local function shrink_box(surface, x)
  while x.t < x.b - 1 and floor_in(surface, x.l, x.t, x.r, x.t + 1) == 0 do x.t = x.t + 1 end
  while x.b > x.t + 1 and floor_in(surface, x.l, x.b - 1, x.r, x.b) == 0 do x.b = x.b - 1 end
  while x.l < x.r - 1 and floor_in(surface, x.l, x.t, x.l + 1, x.b) == 0 do x.l = x.l + 1 end
  while x.r > x.l + 1 and floor_in(surface, x.r - 1, x.t, x.r, x.b) == 0 do x.r = x.r - 1 end
end
SL.find_box, SL.shrink_box = find_box, shrink_box

-- The platform's box (as above), or nil (not a platform, no floor).
function SL.box(surface)
  local st = storage.slinger
  if not (st and surface and surface.valid and surface.platform) then return nil end
  st.box = st.box or {}
  local si = surface.index
  local x = st.box[si]
  local tick = game.tick
  if not x then
    x = find_box(surface)
    if not x then return nil end
    st.box[si] = x
    x.dirty = true -- (its chunks' edges: moved in to its rows now)
  end
  if x.dirty or tick - (x.checked or -C.roll_ticks) >= C.roll_ticks then
    shrink_box(surface, x)
    x.dirty, x.checked = nil, tick
  end
  return x
end

-- The box told of floor laid (grown by it) or taken up (looked at again): tiles as the events give
-- them ({ position } or { name, position }); laid: the event lays floor (else each by its name).
local function box_tiles(si, tiles, laid)
  local st = storage.slinger
  local x = st.box and st.box[si]
  if not x then return end
  for _, t in ipairs(tiles or {}) do
    local name, p = t.name, t.position
    local floor = laid
    if name ~= nil then floor = name ~= NOT_FLOOR[1] and name ~= NOT_FLOOR[2] end
    if floor and p then
      local px, py = math.floor(p.x), math.floor(p.y)
      x.l, x.t = math.min(x.l, px), math.min(x.t, py)
      x.r, x.b = math.max(x.r, px + 1), math.max(x.b, py + 1)
    else
      x.dirty = true
    end
  end
  if not tiles then x.dirty = true end
end
SL.box_tiles = box_tiles

-- Floor built or taken up on a platform with grapplers: its docks worked out again, once a tick
-- (SL.tick; many tiles are laid at once). tiles, laid: as box_tiles.
function SL.tiles_changed(surface, tiles, laid)
  local st = storage.slinger
  if not (st and surface and surface.valid and surface.platform) then return end
  local si = surface.index
  if not (st.docks[si] or (st.blocked and st.blocked[si])) then
    local any = false
    for _, e in pairs(st.grapplers) do if e.valid and e.surface_index == si then any = true; break end end
    if not any then
      if st.box then st.box[si] = nil end -- (not kept up where no dock asks: found again when one does)
      return
    end
  end
  box_tiles(si, tiles, laid)
  st.tiles_dirty = st.tiles_dirty or {}
  st.tiles_dirty[si] = true
end

-- Each tick: the platforms whose floor changed (SL.tiles_changed), their docks worked out again.
function SL.tiles_tick()
  local st = storage.slinger
  local dirty = st and st.tiles_dirty
  if not dirty then return end
  st.tiles_dirty = nil
  for si in pairs(dirty) do
    local surface = game.surfaces[si]
    if surface and surface.valid then SL.refresh(surface) end
  end
end

-- The first built of a dock's grapplers (its setting the dock's).
local function first_of(dock)
  local best
  for _, e in ipairs(dock.members) do
    if e.valid and (not best or e.unit_number < best.unit_number) then best = e end
  end
  return best
end

function SL.dock_setting(dock)
  local first = first_of(dock)
  return first and SL.setting(first.unit_number) or SL.sound(nil)
end

-- Every grappler of a dock given its first built's setting.
share = function(dock)
  local s = SL.dock_setting(dock)
  for _, e in ipairs(dock.members) do if e.valid then put(e.unit_number, s) end end
end

-- A grappler's setting changed: its whole dock's, or its own if it is in none.
function SL.set(entity, s)
  if not (entity and entity.valid and entity.unit_number) then return end
  s = SL.sound(s)
  local dock = SL.dock_of(entity)
  if dock then
    for _, e in ipairs(dock.members) do if e.valid then put(e.unit_number, s) end end
  else
    put(entity.unit_number, s)
  end
  SL.paint(entity.surface_index)
  if SL.on_changed then SL.on_changed(entity.surface_index) end
end

-- Whether a dock catches now: none of its grapplers stopped by its wires (the game's enable
-- condition).
function SL.catching(dock)
  local STOPPED = defines.entity_status.disabled_by_control_behavior
  for _, e in ipairs(dock.members) do
    if e.valid and e.status == STOPPED then return false end
  end
  return true
end

-- Whether a dock holding up to size rank `can`, set to `s` (SL.sound), catches an asteroid of this
-- size and kind (SL.kind_of). (Pure, for the tests.)
function SL.catches(size, can, s, kind)
  local r = size_rank(size)
  if not (r > 0 and r <= can and s.sizes[size]) then return false end
  if not s.kinds[1] then return true end
  for _, k in ipairs(s.kinds) do if k == kind then return true end end
  return false
end
SL.size_rank = size_rank

------------------------------------------------------------------------------------------------
-- Asteroids coming by
------------------------------------------------------------------------------------------------
-- The size of each asteroid prototype (nil: none a dock holds), asked once.
local size_cache = {}
local function size_of(name)
  local v = size_cache[name]
  if v == nil then
    local p = prototypes.entity[name]
    local box = p and p.collision_box
    local r = box and math.max(math.abs(box.left_top.x), math.abs(box.left_top.y), math.abs(box.right_bottom.x), math.abs(box.right_bottom.y))
    v = (p and p.type == "asteroid" and helpers.is_valid_sprite_path(S.HELD_SPRITE .. name) and S.asteroid_size(r)) or false
    size_cache[name] = v
  end
  return v or nil
end
SL.size_of = size_of

-- The kinds a grappler can be set to catch: those of the asteroids a dock holds (every mod's), each
-- shown as its smallest one (its representative, in the window's slots), in the game's order. Asked once.
local kind_list, kind_reps
local function kinds_known()
  if kind_list then return end
  kind_list, kind_reps = {}, {}
  local protos = prototypes.get_entity_filtered({ { filter = "type", type = "asteroid" } })
  for name in pairs(protos) do
    local size = size_of(name)
    if size then
      local k = kind_of(name)
      local rep = kind_reps[k]
      if not rep then kind_list[#kind_list + 1] = k end
      if not rep or size_rank(size) < size_rank(size_of(rep)) or (size == size_of(rep) and name < rep) then
        kind_reps[k] = name
      end
    end
  end
  table.sort(kind_list, function(a, b)
    local oa, ob = protos[kind_reps[a]].order or "", protos[kind_reps[b]].order or ""
    if oa ~= ob then return oa < ob end
    return a < b
  end)
end
function SL.kind_choices() kinds_known(); return kind_list end
-- The asteroid a kind is shown as (nil: no such kind).
function SL.kind_rep(k) kinds_known(); return kind_reps[k] end

-- An asteroid's looks (2026-12-07): its round pictures with the light baked in, if it has any
-- (S.SLINGER_LOOKS: keys of prototypes/slinger_shapes.lua), and the outline of each, for the arms.
local SHAPES = require("prototypes.slinger_shapes")
local OUTLINE = {}
-- (each baked at 4 quarter turns, "<key>@<turns>": its outline turned as far, clockwise)
local function turned(e, q)
  local n, out = #e, {}
  local shift = q * n / 4
  for i = 1, n do out[i] = e[(i - 1 - shift) % n + 1] end
  return out
end
SL.turned = turned
-- (FINE: the same of its finer outline, for the harpoons; user, 2026-12-07)
local FINE = {}
for _, v in pairs(SHAPES) do
  OUTLINE[v.key] = v.edges
  FINE[v.key] = v.fine or v.edges
  for q = 0, 3 do
    OUTLINE[v.key .. "@" .. q] = turned(v.edges, q)
    FINE[v.key .. "@" .. q] = turned(v.fine or v.edges, q)
  end
end
local looks_cache
local function looks_of(name)
  if not looks_cache then
    local m = prototypes.mod_data and prototypes.mod_data[S.SLINGER_LOOKS]
    looks_cache = m and m.data or {}
  end
  return looks_cache[name]
end
-- One of its looks picked for a catch (nil: it has only its one picture).
function SL.pick_look(name)
  local l = looks_of(name)
  return l and l[1] and math.random(#l) or nil
end
-- Its tilt for a catch (turns, either way up to S.SLINGER.catch.tilt), kept until let go.
function SL.pick_tilt()
  local t = C.catch.tilt or 0
  return (math.random() * 2 - 1) * t % 1
end
-- The picture of an asteroid in a look.
function SL.look_sprite(name, look)
  return S.HELD_SPRITE .. name .. (look and ("-" .. look) or "")
end
local look_sprite = SL.look_sprite
-- Its outline in a look: the distance to its edge for each of 64 ways (nil: a circle).
local function outline(name, look)
  local l = look and looks_of(name)
  return l and l[look] and OUTLINE[l[look]] or nil
end
SL.outline = outline
-- Its finer outline in a look, for its harpoons (nil: a circle).
local function fine_outline(name, look)
  local l = look and looks_of(name)
  return l and l[look] and FINE[l[look]] or nil
end
SL.fine_outline = fine_outline

-- The probability at distance d along a connection's spawn points (in between: by a straight line;
-- before the first or past the last: that one's).
function SL.point_rate(points, d)
  local list = {}
  for _, p in pairs(points or {}) do list[#list + 1] = p end
  if not list[1] then return 0 end
  table.sort(list, function(a, b) return a.distance < b.distance end)
  if d <= list[1].distance then return list[1].probability or 0 end
  for i = 2, #list do
    local a, b = list[i - 1], list[i]
    if d <= b.distance then
      local t = (b.distance > a.distance) and (d - a.distance) / (b.distance - a.distance) or 0
      return (a.probability or 0) * (1 - t) + (b.probability or 0) * t
    end
  end
  return list[#list].probability or 0
end

-- Whether a platform is stopped: at a planet, or on a route slower than C.stop_speed (user, 2026-12-10).
local function stopped(platform)
  return platform.space_location ~= nil or (platform.speed or 0) < C.stop_speed
end
SL.stopped = stopped

-- The game's spawn rate of each asteroid (that a dock holds) where the platform is, as the space map's
-- graph shows it: { [name] = p } a tick, for a platform of the game's base size standing there
-- (SL.arrive_mult for this one). On a route (user, 2026-12-10): its own, and its two ends' fading along
-- it -- each planet's own all the way to where its asteroid_spawn_influence of the route ends.
local function add_place(out, loc, share)
  if not (loc and share > 0) then return end
  for _, d in pairs(loc.asteroid_spawn_definitions or {}) do
    if d.type == "entity" and size_of(d.asteroid) then
      out[d.asteroid] = (out[d.asteroid] or 0) + (d.probability or 0) * share
    end
  end
end
local function rates_at(platform)
  local out = {}
  local loc = platform.space_location
  if loc then
    add_place(out, loc, 1)
    return out
  end
  local c, dist = platform.space_connection, platform.distance
  if c and dist then
    for _, d in pairs(c.asteroid_spawn_definitions or {}) do
      if d.type == "entity" and size_of(d.asteroid) then
        out[d.asteroid] = (out[d.asteroid] or 0) + SL.point_rate(d.spawn_points, dist)
      end
    end
    for _, e in ipairs({ { c.from, dist }, { c.to, 1 - dist } }) do
      local reach = e[1] and e[1].asteroid_spawn_influence or 0
      if reach > 0 and e[2] < reach then add_place(out, e[1], 1 - e[2] / reach) end
    end
  end
  return out
end

-- About how many tiles a platform has: only its tiles and hub weigh (and what the held asteroids add,
-- SL.weigh), so its weight less those over a tile's.
local TILE_WEIGHT, HUB_WEIGHT
function SL.tiles_of(platform)
  if not TILE_WEIGHT then
    local t = prototypes.tile and prototypes.tile["space-platform-foundation"]
    local h = prototypes.entity and prototypes.entity["space-platform-hub"]
    TILE_WEIGHT = t and t.weight and t.weight > 0 and t.weight or 200
    HUB_WEIGHT = h and h.weight or 40000
  end
  local weight = (platform.weight or 0) - HUB_WEIGHT
  local st = storage.slinger
  local surface = platform.surface
  for _, m in pairs(st and st.mass and surface and surface.valid and st.mass[surface.index] or {}) do
    weight = weight - (m.mass or 0)
  end
  return math.max(0, weight / TILE_WEIGHT)
end

-- How many of the graph's asteroids really come to this platform (times rates_at): by its box and its
-- speed, as the game makes them (S.SLINGER's notes), and the map's spawning rate.
function SL.arrive_mult(platform)
  local x = platform.surface and SL.box(platform.surface)
  local w, h
  if x then -- (its real box, user 2026-12-10)
    w, h = (x.r - x.l) + C.spawn_margin[1], (x.b - x.t) + C.spawn_margin[2]
  else
    local side = math.sqrt(SL.tiles_of(platform) / C.shape)
    w, h = side + C.spawn_margin[1], side * C.shape + C.spawn_margin[2]
  end
  local v = math.abs(platform.speed or 0)
  local g = w + h
  if v >= C.stop_speed then g = g + w * v * C.speed_mult
  elseif not platform.space_location then g = g * C.stop_mult end
  local ms = game.map_settings and game.map_settings.asteroids
  return g / C.spawn_base * (ms and ms.spawning_rate or 1)
end

SL.rates_at = rates_at

local function powered(dock)
  for _, e in ipairs(dock.members) do
    if not (e.valid and e.energy > 0) then return false end
  end
  return true
end

-- An asteroid caught: held in the middle of the dock (only drawn). render: its picture while it was being
-- caught (5단계 3), kept; else (the test buildings, the probe) drawn now.
local function hold(surface, dock, name, force, render, look)
  if not (render and render.valid) then look = look or SL.pick_look(name) end
  local h = { position = { x = dock.center.x, y = dock.center.y }, size = size_of(name), asteroid = name, look = look, force = force.index }
  if render and render.valid then
    h.o = render.orientation -- (its tilt kept, for the arms)
    render.target = h.position
    render.render_layer = ROCK_LAYER
    render.color = { 1, 1, 1, 1 }
    render.x_scale, render.y_scale = 1, 1
    h.render = render
  else
    h.o = SL.pick_tilt()
    h.render = rendering.draw_sprite({
      sprite = look_sprite(name, look), target = h.position, surface = surface, render_layer = ROCK_LAYER,
      orientation = h.o,
    })
  end
  dock.held = h
  local st = storage.slinger
  st.held[surface.index] = st.held[surface.index] or {}
  table.insert(st.held[surface.index], h)
  SL.weigh(surface.index)
  local name_of = surface.platform and surface.platform.name or surface.name
  force.print({ "iosys-msg.slinger-caught", "[entity=" .. name .. "]", { "iosys-gui.slinger-size-" .. h.size }, name_of })
  SL.paint(surface.index)
  if SL.on_changed then SL.on_changed(surface.index) end
end

------------------------------------------------------------------------------------------------
-- Its look (5단계 1-4): the status lamp of each grappler in its dock's state (the collector's colours,
-- S.SLINGER.look.lamp): holding an asteroid, ready to catch (power, no wire stopping it)
-- or not; the collector's two lower parts (prototypes/slinger.lua); and over each asteroid held, two
-- lines in Alt mode: ready, and which asteroid. Drawn again only when something changed: a grappler
-- built, removed or turned, a setting, an asteroid caught or dropped, and every roll (power, wires).
------------------------------------------------------------------------------------------------
local DIR_NAME = {
  [defines.direction.north] = "north", [defines.direction.east] = "east",
  [defines.direction.south] = "south", [defines.direction.west] = "west",
}

local A, CA, DR = C.arm, C.catch, C.drop
local H = CA.harpoon

local function lamp_state(dock, tick)
  if not dock then return "off" end
  if dock.held then return "holding" end
  local c, d = dock.catch, dock.drop
  if c and not c.lost and tick - c.start >= c.ta then return "holding" end
  if d and tick - d.start < DR.open + DR.retract[2] then return "holding" end
  if not dock.test and powered(dock) and SL.catching(dock) then return "ready" end
  return "off"
end

-- Whether a dock is set to catch any size it holds.
local function any_size(dock)
  local s, can = SL.dock_setting(dock), size_rank(dock.size)
  for i, size in ipairs(C.sizes) do if i <= can and s.sizes[size] then return true end end
  return false
end

-- A grappler's state, for its panel and the game's own window (user, 2026-12-07): its key and colour
-- (green, orange, red). Green: waiting, an asteroid coming; orange: holding one, letting one go; red:
-- off (no power, no size set, a dock's wires) or no dock.
local STATE_COLOR = { ready = "green", coming = "green", holding = "orange", letting = "orange",
  ["no-power"] = "red", ["no-size"] = "red", wires = "red", ["no-dock"] = "red" }
SL.STATE_COLOR = STATE_COLOR
function SL.state_of(dock, tick)
  if not dock then return "no-dock", "red" end
  local function out(k) return k, STATE_COLOR[k] end
  local c, d = dock.catch, dock.drop
  if dock.held then return out("holding") end
  if d and tick - d.start < DR.open + DR.retract[2] then return out("letting") end
  if c and not c.lost and tick - c.start >= c.ta then return out("holding") end
  if dock.test then return out("ready") end
  if not powered(dock) then return out("no-power") end
  if not SL.catching(dock) then return out("wires") end
  if not any_size(dock) then return out("no-size") end
  if c and not c.lost then return out("coming") end
  return out("ready")
end

-- Its line in the game's own window (custom_status), set when it changes. Stopped by its own wires: the
-- game's own line.
local DIODE = { green = "green", orange = "yellow", red = "red" }
local function set_status(e, look, dock, tick)
  local key, color = SL.state_of(dock, tick)
  local own = key == "wires" and e.status == defines.entity_status.disabled_by_control_behavior
  local mark = own and "own" or key
  if look.status == mark then return end
  look.status = mark
  local diodes = defines.entity_status_diode
  e.custom_status = not own and diodes and {
    diode = diodes[DIODE[color]], label = { "iosys-gui.grappler-state-" .. key },
  } or nil
end

local function ease(s)
  if s <= 0 then return 0 elseif s >= 1 then return 1 end
  return s * s * (3 - 2 * s)
end

-- How fast the game's own asteroids come at a platform now (tiles a tick): their own speed and the
-- platform's (S.SLINGER.catch).
function SL.incoming_speed(platform)
  local v = platform and platform.valid and platform.speed or 0
  return CA.speed + CA.platform_k * math.abs(v) ^ CA.platform_pow
end
-- (as one let loose speeds up: as from the game's own speed, loose_far tiles over loose_ticks)
local LOOSE_ACCEL = 2 * (CA.loose_far - CA.speed * CA.loose_ticks) / (CA.loose_ticks * CA.loose_ticks)

-- Where an asteroid being caught is at a tick: x, y, orientation. Coming in
-- (straight down the screen at its speed c.v), then reeled in to the middle (from its speed, at most
-- as fast as reaches the middle without passing it, then settling), its turning stopping.
-- Its angle as it comes (turns): swaying slowly either way within its tilt (S.SLINGER.catch.sway ticks
-- a swing there and back), at c.o0 when caught (t = c.ta) for the arms to take it there (user, 2026-12-07).
-- With harpoons: at c.o0 as they hit (c.th) and still from then on, held by their lines (user,
-- 2026-12-07: the lines' ends were read at c.o0 while its picture swayed, up to a tile off it).
function SL.sway(c, t)
  local T, P = CA.tilt or 0, CA.sway
  local o0 = c.o0 > 0.5 and c.o0 - 1 or c.o0
  if T <= 0 or not P then return o0 end
  local stop = c.th or c.ta
  if c.th and t >= stop then return o0 end
  local a = math.asin(math.max(-1, math.min(1, o0 / T)))
  if c.sway_back then a = math.pi - a end
  return T * math.sin(a + 2 * math.pi * (t - stop) / P)
end
local sway = SL.sway

-- The harpoons' timetable of one coming in (S.SLINGER.catch.harpoon; pure): c.tf the arms come out
-- (it is fire tiles above the middle, or at once), c.th the harpoons hit (arm + fly later), then reeled
-- in -- over c.ramp ticks up to c.k times its speed, c.hold at that, c.ramp down to its own again --
-- caught at c.ta. Less fast where there is less way left; with no room for it (too near, too fast):
-- none of those (c.tf nil), straight in at its speed as before.
function SL.plan_catch(c)
  local v = c.v or CA.speed
  c.ta = (c.yc - c.y0) / v
  c.tf, c.th, c.k, c.ramp, c.hold = nil, nil, nil, nil, nil
  local tf = math.max(0, (c.center.y - H.fire - c.y0) / v)
  local th = tf + H.arm + H.fly
  local left = c.yc - (c.y0 + v * th)
  if left < v * (CA.reach + 1) then return end
  local k = math.min(H.fast_size[c.size] or H.fast, left / (H.ramp * v) - 1)
  local ramp, hold
  if k <= 1 then
    k, ramp, hold = 1, 0, left / v
  else
    ramp, hold = H.ramp, math.max(0, (left - H.ramp * v * (1 + k)) / (k * v))
  end
  c.tf, c.th, c.k, c.ramp, c.hold = tf, th, k, ramp, hold
  c.ta = th + 2 * ramp + hold
end

-- How far one being reeled in has come, u ticks after its harpoons hit.
local function reeled(c, u)
  local v, k, r, h = c.v or CA.speed, c.k, c.ramp, c.hold
  if r <= 0 then return v * u end
  if u <= r then return v * u + (k - 1) * v * u * u / (2 * r) end
  local d = v * r * (1 + k) / 2
  if u <= r + h then return d + k * v * (u - r) end
  local w = math.min(u - r - h, r)
  return d + k * v * h + k * v * w - (k - 1) * v * w * w / (2 * r)
end

-- When its arms start to move: as its harpoons are shot, else (none) as they shoot out to grab it.
local function arms_at(c) return c.tf or math.max(0, c.ta - CA.reach) end

function SL.catch_at(c, tick)
  local v = c.v or CA.speed
  if c.lost then
    -- let loose: on down the screen from where it was (as fast as it was), faster and faster
    local u = tick - c.lost
    return c.lx, c.ly + (c.lv or v) * u + LOOSE_ACCEL * u * u / 2, c.lo, 1
  end
  local t = tick - c.start
  local x, y, o
  if t <= c.ta then
    -- (on a slant from where it came from, c.xs, to where it is caught: as far across as down)
    local xs = c.xs or c.x0
    local d = v * t
    if c.th and t > c.th then d = v * c.th + reeled(c, t - c.th) end
    x, y = xs + (c.x0 - xs) * d / (c.th and (c.yc - c.y0) or v * c.ta), c.y0 + d
    o = sway(c, t) + CA.spin * t
  else
    local s = math.min(1, (t - c.ta) / CA.pull)
    local h00, h10, h01 = 2 * s ^ 3 - 3 * s ^ 2 + 1, s ^ 3 - 2 * s ^ 2 + s, -2 * s ^ 3 + 3 * s ^ 2
    -- (a cubic Hermite curve does not pass its end while its start slope is at most 3 times the way)
    local m = math.min(CA.pull * v, 3 * math.abs(c.center.y - c.yc))
    y = h00 * c.yc + h10 * m + h01 * c.center.y
    x = c.x0 + (c.center.x - c.x0) * ease(s)
    local tau = math.min(t - c.ta, CA.spin_stop)
    o = c.o0 + CA.spin * c.ta + CA.spin * tau - CA.spin * tau * tau / (2 * CA.spin_stop)
  end
  return x, y, o
end
local catch_at = SL.catch_at

-- (pure, for the tests) How far an outline (n ways, 1 north, clockwise) reaches toward (dx, dy).
-- o: the picture's orientation (turns, clockwise): its outline turned as far.
-- near: the nearer of the two ways it lies between instead of the line joining them (not used since
-- the harpoons have their finer outline, 2026-12-07; kept for a table too coarse for what reads it).
function SL.outline_at(e, dx, dy, o, near)
  local n = #e
  local a = ((math.atan2(dx, -dy) / (2 * math.pi) - (o or 0)) * n) % n
  local i = math.floor(a)
  local f = a - i
  if near then return math.min(e[i % n + 1], e[(i + 1) % n + 1]) end
  return e[i % n + 1] * (1 - f) + e[(i + 1) % n + 1] * f
end

-- The point of an asteroid's edge (at x, y) toward an arm's root: on its outline in its look (it does
-- not turn while held or caught), else on a circle of its size.
-- sink: a harpoon's point instead, that far inside its edge.
local function edge(rx, ry, x, y, size, shape, o, sink)
  local dx, dy = rx - x, ry - y
  local l = math.sqrt(dx * dx + dy * dy)
  if l < 1e-6 then return x, y end
  local r = shape and SL.outline_at(shape, dx / l, dy / l, o) or A.radius[size] or A.radius.big
  -- (a harpoon: sink inside it, half its reach there at most; a hand: grip outside it)
  if sink then r = math.max(r - sink, r / 2) else r = r + A.grip end
  return x + dx / l * r, y + dy / l * r
end

-- (pure) Which shifted picture ("d" "u" "l" "r": drawn arm.sort tiles that way from its target) reaches
-- furthest down the screen turned by turn, the opposite one, and where it is then drawn from its target
-- (wx, wy; wy >= arm.sort * 0.7): its target at the place seen less that is far above (under the
-- asteroids), the opposite one's at the place seen plus that far below (over them).
function SL.sort_way(turn)
  local an = turn * 2 * math.pi
  local co, si = math.cos(an), math.sin(an)
  if math.abs(co) >= math.abs(si) then
    if co >= 0 then return "d", "u", -SORT * si, SORT * co end
    return "u", "d", SORT * si, -SORT * co
  elseif si >= 0 then return "r", "l", SORT * co, SORT * si end
  return "l", "r", -SORT * co, -SORT * si
end

-- A grappler's arm now: its root, its hand and the hand's frame (0 closed, GRIP holding, 4 open); and
-- the way its hand points (turns) where that is not the way from its root (aiming its harpoon).
-- At rest just out of its front; on the asteroid held; shooting out to one being caught and reeling it
-- in; opening and folding back from one let go.
function SL.arm_pose(e, dock, tick)
  local f = FORWARD[e.direction] or FORWARD[defines.direction.north]
  local p = e.position
  local rx, ry = p.x + f[1] * A.root, p.y + f[2] * A.root
  local ix, iy = p.x + f[1] * A.rest, p.y + f[2] * A.rest
  if not dock then return rx, ry, ix, iy, 0 end
  local h, c, d = dock.held, dock.catch, dock.drop
  if h then
    local hx, hy = edge(rx, ry, h.position.x, h.position.y, h.size, outline(h.asteroid, h.look), h.o)
    return rx, ry, hx, hy, GRIP
  elseif c and not c.lost then
    local t = tick - c.start
    local spot = c.tf and c.hands and c.hands[e.unit_number]
    if spot and t < c.ta then
      -- its harpoon: out (curling, SL.arm_curve) to its hand's place as it is shot, open, the hand toward
      -- the asteroid; then from there to its edge
      if t < c.tf then return rx, ry, ix, iy, 0 end
      local hx, hy
      local tr = c.ta - CA.reach
      if t < tr then
        local s = ease((t - c.tf) / H.arm)
        hx, hy = ix + (spot.x - ix) * s, iy + (spot.y - iy) * s
      else
        local s = ease((t - tr) / CA.reach)
        local ex, ey = edge(rx, ry, c.x0, c.yc, c.size, outline(c.asteroid, c.look), c.o0)
        hx, hy = spot.x + (ex - spot.x) * s, spot.y + (ey - spot.y) * s
      end
      local x, y = catch_at(c, tick)
      return rx, ry, hx, hy, 4, (math.atan2(x - hx, -(y - hy)) / (2 * math.pi)) % 1
    end
    if t < c.ta then
      local s = ease((t - (c.ta - CA.reach)) / CA.reach)
      local ex, ey = edge(rx, ry, c.x0, c.yc, c.size, outline(c.asteroid, c.look), c.o0)
      return rx, ry, ix + (ex - ix) * s, iy + (ey - iy) * s, s > 0 and 4 or 0
    end
    local x, y = catch_at(c, tick)
    local hx, hy = edge(rx, ry, x, y, c.size, outline(c.asteroid, c.look), c.o0)
    return rx, ry, hx, hy, math.max(GRIP, 4 - math.floor((t - c.ta) * 3 / CA.close))
  elseif d then
    local t = tick - d.start
    local ex, ey = edge(rx, ry, d.position.x, d.position.y, d.size, outline(d.asteroid, d.look), d.o0)
    if t < DR.open then return rx, ry, ex, ey, math.min(4, GRIP + math.floor(t / DR.open * (4 - GRIP))) end
    local back = ease((t - DR.open - DR.retract[1]) / (DR.retract[2] - DR.retract[1]))
    return rx, ry, ex + (ix - ex) * back, ey + (iy - ey) * back, back < 1 and 4 or 0
  end
  return rx, ry, ix, iy, 0
end

-- The nearest of n ways to (dx, dy): 0 north, clockwise.
local function way(dx, dy, n)
  return math.floor(math.atan2(dx, -dy) / (2 * math.pi) * n + 0.5) % n
end
SL.way = way

local function link_tint(i)
  local g, c = A.gradient[(i - 1) % #A.gradient + 1], A.color
  return { c[1] * g[1] / 255, c[2] * g[2] / 255, c[3] * g[3] / 255 }
end

local function kill_arm(arm)
  if not arm then return end
  kill(arm.hand)
  kill(arm.top)
  for _, l in pairs(arm.links or {}) do kill(l) end
end

-- The arm drawn as it is now (moved only when it moved): all of it under the platform's floor -- its
-- hand under the asteroids, its links and the hand's top over them (by their targets, see ROCK_LAYER).
-- Its links lie on a curve (user, 2026-12-07): out of its front by up to curl tiles (half its length at
-- most), bending to its hand -- straight when the hand is straight ahead. SL.arm_curve (pure): the
-- places and ways (of 64) of its links, as many as its length has steps.
local CURVE_N = 12
local curve_x, curve_y, curve_l = {}, {}, {}
function SL.arm_curve(rx, ry, hx, hy, fx, fy)
  local dx, dy = hx - rx, hy - ry
  local cl = math.min(H.curl, math.sqrt(dx * dx + dy * dy) / 2)
  local cx, cy = rx + fx * cl, ry + fy * cl
  local total = 0
  for j = 0, CURVE_N do
    local u = j / CURVE_N
    local a, b, c2 = (1 - u) * (1 - u), 2 * (1 - u) * u, u * u
    local x, y = a * rx + b * cx + c2 * hx, a * ry + b * cy + c2 * hy
    if j > 0 then
      local sx, sy = x - curve_x[j - 1], y - curve_y[j - 1]
      total = total + math.sqrt(sx * sx + sy * sy)
    end
    curve_x[j], curve_y[j], curve_l[j] = x, y, total
  end
  local n = math.max(1, math.floor(total / A.step))
  local out = {}
  local j = 1
  for i = 1, n do
    local want = (i - 1) / n * total
    while j < CURVE_N and curve_l[j] < want do j = j + 1 end
    local l0, l1 = curve_l[j - 1], curve_l[j]
    local f = l1 > l0 and (want - l0) / (l1 - l0) or 0
    local sx, sy = curve_x[j] - curve_x[j - 1], curve_y[j] - curve_y[j - 1]
    out[i] = { x = curve_x[j - 1] + sx * f, y = curve_y[j - 1] + sy * f, way = math.floor(math.atan2(sx, -sy) / (2 * math.pi) * 64 + 0.5) % 64 }
  end
  return out
end


-- Its lower parts (the bottom hanging under the platform's edge, the arm's mouth): the collector's are
-- drawn over the platform's sides and under its floor's edge reaching out past the tiles, a place no
-- layer a script draws on has ("zero" and "background-transitions" are under the sides, "under-tiles"
-- over that edge; user's pictures, 2026-12-07). By its direction (user): facing south, over the sides;
-- east and west under them for now.
-- The arm's links are drawn on that layer too (user, 2026-12-09: on the lowest one they were under the
-- mouth, the arm coming out from under its lip): over the bottom and the mouth as the collector's --
-- their targets are SORT tiles below them, the lower parts' the grappler. The hand and its top stay on
-- the lowest layer with the asteroids (the claws under them, the top over them by their targets).
local function lower_layer(dir) return dir == "south" and "under-tiles" or "background-transitions" end

local function draw_arm(look, e, dock, tick)
  local rx, ry, hx, hy, frame, aim = SL.arm_pose(e, dock, tick)
  -- (the hand's way told in 256ths: one aiming, still, is not drawn again each tick)
  aim = aim and math.floor(aim * 256 + 0.5) / 256
  local arm = look.arm
  -- (one drawn before another way: drawn anew)
  if arm and arm.low ~= 4 then kill_arm(arm); arm = nil; look.arm = nil end
  if arm and arm.hand and arm.hand.valid and look.hx == hx and look.hy == hy and look.frame == frame and look.aim == aim then return end
  local dx, dy = hx - rx, hy - ry
  -- (the collector's hand of way 0, its claws up, turned on the screen to point the way the arm
  -- does: its other ways stand the claws up whatever way the arm comes from; user, 2026-12-07)
  local hw = frame
  local turn = aim or (math.atan2(dx, -dy) / (2 * math.pi)) % 1
  -- the hand's shifted picture that reaches furthest down the screen as it is turned (its target above
  -- by wy: under the asteroids), its top's the opposite one (its target below: over them)
  local low, high, wx, wy = SL.sort_way(turn)
  local under, over = { x = hx - wx, y = hy - wy }, { x = hx + wx, y = hy + wy }
  if not (arm and arm.hand and arm.hand.valid and arm.top and arm.top.valid) then
    kill_arm(arm)
    arm = { links = {}, low = 4 }
    arm.hand = rendering.draw_animation({ animation = S.GRAPPLER_ARM .. "hand-" .. low, target = under, surface = e.surface,
      render_layer = ROCK_LAYER, tint = A.color, animation_speed = 0, animation_offset = 0 })
    arm.top = rendering.draw_animation({ animation = S.GRAPPLER_ARM .. "hand-top-" .. high, target = over, surface = e.surface,
      render_layer = ROCK_LAYER, tint = A.color, animation_speed = 0, animation_offset = 0 })
    arm.way = low
    look.arm = arm
  elseif arm.way ~= low then
    arm.hand.animation, arm.top.animation = S.GRAPPLER_ARM .. "hand-" .. low, S.GRAPPLER_ARM .. "hand-top-" .. high
    arm.way = low
  end
  arm.at = { x = hx, y = hy } -- (where the hand is seen)
  arm.hand.target, arm.hand.animation_offset, arm.hand.orientation = under, hw, turn
  arm.top.target, arm.top.animation_offset, arm.top.orientation = over, hw, turn
  local f = FORWARD[e.direction] or FORWARD[defines.direction.north]
  local places = SL.arm_curve(rx, ry, hx, hy, f[1], f[2])
  local n = #places
  local links = arm.links
  local link_layer = lower_layer(DIR_NAME[e.direction] or "north")
  for i = 1, n do
    local pos = places[i]
    local lw = pos.way
    pos.way = nil
    pos.y = pos.y + SORT -- (its picture SORT up from its target: over the asteroids)
    local l = links[i]
    if l and l.valid then
      l.target, l.animation_offset = pos, lw
    else
      links[i] = rendering.draw_animation({
        animation = S.GRAPPLER_ARM .. "link-u", target = pos, surface = e.surface, render_layer = link_layer,
        tint = link_tint(i), animation_speed = 0, animation_offset = lw,
      })
    end
  end
  for i = #links, n + 1, -1 do kill(links[i]); links[i] = nil end
  look.hx, look.hy, look.frame, look.aim = hx, hy, frame, aim
end

function SL.forget_look(unit)
  local st = storage.slinger
  local look = st and st.looks and st.looks[unit]
  if not look then return end
  kill(look.lamp)
  kill(look.coil)
  kill(look.work)
  for _, r in pairs(look.lower or {}) do kill(r) end
  kill_arm(look.arm)
  st.looks[unit] = nil
end

local function paint_one(e, state, dock, tick)
  local st = storage.slinger
  st.looks = st.looks or {}
  local look = st.looks[e.unit_number]
  local dir = DIR_NAME[e.direction] or "north"
  if look and (look.dir ~= dir or not (look.lamp and look.lamp.valid)) then
    SL.forget_look(e.unit_number)
    look = nil
  end
  local color = C.look.lamp[state]
  if not look then
    local layer = lower_layer(dir)
    look = { dir = dir, state = state, lower = {}, low = layer }
    look.lamp = rendering.draw_sprite({
      sprite = S.GRAPPLER_LAMP .. dir, target = e, surface = e.surface, tint = color,
      render_layer = "higher-object-under",
    })
    if dir ~= "north" then
      look.lower[1] = rendering.draw_sprite({ sprite = S.GRAPPLER_LOWER .. "bottom-" .. dir, target = e,
        surface = e.surface, render_layer = layer })
      -- (the arm's socket with it, over the bottom: as the collector's, hidden where it reaches under the
      -- platform's floor; user, 2026-12-07)
      look.lower[2] = rendering.draw_sprite({ sprite = S.GRAPPLER_LOWER .. "middle-" .. dir, target = e,
        surface = e.surface, render_layer = layer })
    end
    st.looks[e.unit_number] = look
  elseif look.low ~= lower_layer(dir) then
    -- (one drawn before: its lower parts put on its direction's layer now, once)
    local layer = lower_layer(dir)
    for _, r in pairs(look.lower or {}) do if r.valid then r.render_layer = layer end end
    look.low, look.socket = layer, nil
  end
  if look.state ~= state then
    look.lamp.color = color
    look.state = state
  end
  -- its coil's light: the cover's own orange-red, blue while it is of a dock (user, 2026-12-09) -- the
  -- coil alone in blue laid over it, only when that changes
  if dock and not (look.coil and look.coil.valid) then
    look.coil = rendering.draw_sprite({ sprite = S.GRAPPLER_COIL .. dir, target = e, surface = e.surface,
      render_layer = "higher-object-above" })
  elseif not dock and look.coil then
    kill(look.coil)
    look.coil = nil
  end
  set_status(e, look, dock, tick)
  -- its works moving while its dock catches, or lets go until its arms are back (2026-12-07, user):
  -- over its still body, under its lamp
  local c, d = dock and dock.catch, dock and dock.drop
  local busy = (c and not c.lost and tick - c.start >= arms_at(c)) or (d and tick - d.start < DR.open + DR.retract[2])
  if busy and not (look.work and look.work.valid) then
    look.work = rendering.draw_animation({ animation = S.GRAPPLER_WORK .. dir, target = e, surface = e.surface,
      render_layer = "higher-object-under", animation_speed = C.work_speed })
    if look.lamp.bring_to_front then look.lamp.bring_to_front() end
  elseif not busy and look.work then
    kill(look.work)
    look.work = nil
  end
  draw_arm(look, e, dock, tick)
end

-- An asteroid held: its two Alt-mode lines over it (once).
local function held_texts(surface, h)
  if h.texts and h.texts[1] and h.texts[1].valid then return end
  local p = prototypes.entity[h.asteroid]
  local top = h.position.y - (C.radius[h.size] or 1.5)
  local function line(text, dy)
    return rendering.draw_text({
      text = text, surface = surface, target = { x = h.position.x, y = top + dy },
      color = { 1, 0.902, 0.753 }, scale = 1.1, alignment = "center", vertical_alignment = "middle",
      only_in_alt_mode = true, use_rich_text = true,
    })
  end
  h.texts = {
    line({ "", "[img=utility/status_working] ", { "iosys-gui.state-ready" } }, -1.0),
    line({ "", "[entity=" .. h.asteroid .. "] ", p and p.localised_name or h.asteroid }, -0.4),
  }
end

-- Every grappler of a surface (and the asteroids held there) as it is now.
function SL.paint(si)
  local st = storage.slinger
  local surface = st and game.surfaces[si]
  if not surface then return end
  local tick = game.tick
  local of = {}
  for _, dock in ipairs(st.docks[si] or {}) do
    for _, e in ipairs(dock.members) do if e.valid then of[e.unit_number] = dock end end
    local h = dock.held
    if h then
      held_texts(surface, h)
      -- (one held before: on the lowest layer now, as every asteroid of a dock)
      if h.render and h.render.valid and h.render.render_layer ~= ROCK_LAYER then h.render.render_layer = ROCK_LAYER end
    end
  end
  for unit, e in pairs(st.grapplers) do
    if e.valid and e.surface_index == si then paint_one(e, lamp_state(of[unit], tick), of[unit], tick) end
  end
  for unit, t in pairs(st.tests) do
    local e = t.entity
    if e and e.valid and e.surface_index == si then paint_one(e, lamp_state(of[unit], tick), of[unit], tick) end
  end
end

-- Every second: each dock's state as it is now (no event says when a grappler's power or its dock's
-- wires change; user 2026-12-07 "1초"), its grapplers repainted only where their lamp or line differs.
function SL.watch(tick)
  local st = storage.slinger
  if not (st and st.docks) then return end
  local looks = st.looks or {}
  for _, docks in pairs(st.docks) do
    for _, dock in ipairs(docks) do
      -- (one holding looks the same whatever its power and wires: set when it took it; user, 2026-12-10)
      if not dock.held then
        local state = lamp_state(dock, tick)
        local key = SL.state_of(dock, tick)
        for _, e in ipairs(dock.members) do
          if e.valid then
            local look = looks[e.unit_number]
            local own = key == "wires" and e.status == defines.entity_status.disabled_by_control_behavior
            if not look or look.state ~= state or look.status ~= (own and "own" or key) then
              paint_one(e, state, dock, tick)
            end
          end
        end
      end
    end
  end
end

------------------------------------------------------------------------------------------------
-- Catching and letting go (5단계 3, 5): drawn moving every tick while any is (SL.animate), only those.
------------------------------------------------------------------------------------------------
-- Which sides of a dock are open (no grapplers in that wall): top, left, right. (Facing south: the top
-- wall; east: the left; west: the right.)
local function open_sides(dock)
  local walls = {}
  for _, e in ipairs(dock.members) do if e.valid then walls[e.direction] = true end end
  return not walls[defines.direction.south], not walls[defines.direction.east], not walls[defines.direction.west]
end

-- How far one coming in has faded in at y (its first fade_far tiles).
local function faded_in(c, y) return c.bright and 1 or math.max(0, math.min(1, (y - c.y0) / CA.fade_far)) end

-- Its marks while it comes (the corners round it, the dotted line from its dock's middle): where it is,
-- as bright as a (and gone once faded out after the grab).
local function forget_marks_of(c)
  kill(c.corners); kill(c.line)
  c.corners, c.line = nil, nil
end
SL.forget_marks = forget_marks_of
-- Everything drawn of a catch gone (its dock's grapplers' arms come back by themselves).
function SL.forget_catch(c)
  SL.forget_ropes(c)
  forget_marks_of(c)
  kill(c.render)
  if c.dock and c.dock.catch == c then c.dock.catch = nil end
end
local function show_marks(c, x, y, a, out)
  if out and a <= 0 then return forget_marks_of(c) end
  local m = CA.mark_kind[c.mark_kind] or CA.mark_color
  a = a * CA.mark_alpha
  local color = { m[1] * a, m[2] * a, m[3] * a, a }
  if c.corners and c.corners.valid then
    c.corners.target = { x = x, y = y }
    c.corners.color = color
  end
  if c.line and c.line.valid then
    -- (from the middle to the edge of the corners' square toward it: none once that is past the middle)
    local half = c.half or A.radius.big
    local dx, dy = c.mx - x, c.my - y
    local l = math.max(math.abs(dx), math.abs(dy))
    if l > half then
      c.line.to = { x = x + dx * half / l, y = y + dy * half / l }
      c.line.color = color
    else
      c.line.color = { 0, 0, 0, 0 }
    end
  end
end

-- Its harpoons' lines while it comes (user, 2026-12-07): from each hand to its edge toward that hand,
-- flying out over fly ticks once the arm is out; under the floor tiles as the asteroid (seen over
-- space, hidden under the platform's floor); gone as it is caught (the harpoons are in it, under the
-- hands) or let loose. Each a wide dark and a thin light stretched square and the tip's picture,
-- behind the asteroid. They land spread round its edge (SL.harpoon_way) and fly rippling
-- (SL.rope_wave), straight once landed (user, 2026-12-07). One is gone for good (c.reeled) once the asteroid's edge has come to its hand
-- (reeled all the way in: the edge toward a hand under the asteroid is behind it, the line would
-- stand out of its other side; user's video, 2026-12-07).
local function forget_ropes(c)
  for _, r in pairs(c.ropes or {}) do for _, o in pairs(r) do kill(o) end end
  c.ropes = nil
end
SL.forget_ropes = forget_ropes
-- (pure, for the tests) Where a harpoon lands, as the way from the asteroid (dx, dy: to its hand now;
-- gx, gy: to where that hand will hold it): toward the hand, turned toward the hold by fan at most.
function SL.harpoon_way(dx, dy, gx, gy)
  local d = (math.atan2(gx, -gy) - math.atan2(dx, -dy)) / (2 * math.pi)
  d = (d + 0.5) % 1 - 0.5
  if d > H.fan then d = H.fan elseif d < -H.fan then d = -H.fan end
  local an = d * 2 * math.pi
  local co, si = math.cos(an), math.sin(an)
  return dx * co - dy * si, dx * si + dy * co
end

-- (pure, for the tests) How far to the side (tiles) a flying line stands at s of its length (0 its
-- hand, 1 its tip), f of its flight done, len tiles long now: a ripple running out, dying as it lands.
function SL.rope_wave(s, f, len)
  local W = H.wave
  return W.height * math.min(1, len / W.full) * math.sin(math.pi * s)
    * math.sin(2 * math.pi * (W.waves * s - W.runs * f)) * (1 - f)
end

local function show_ropes(c, tick, x, y, o)
  o = o or c.o0
  local t = tick - c.start
  local dock = c.dock
  if c.lost or not (c.tf and c.hands and dock) or t >= c.ta then
    if c.ropes then forget_ropes(c) end
    return
  end
  local f = (t - c.tf - H.arm) / H.fly
  if f < 0 then return end
  if f > 1 then f = 1 end
  local surface = c.render.surface
  local shape = outline(c.asteroid, c.look)
  local fine = fine_outline(c.asteroid, c.look)
  local ropes = c.ropes or {}
  c.ropes = ropes
  local seen = {}
  local lines = #H.line
  -- (in the air: parts pieces a line, r[i + lines * (k - 1)] its kth; landed: one, the others gone)
  local parts = f < 1 and H.wave.parts or 1
  for _, e in ipairs(dock.members) do
    local unit = e.valid and e.unit_number
    if unit and c.hands[unit] and not (c.reeled and c.reeled[unit]) then
      local rx, ry, hx, hy = SL.arm_pose(e, dock, tick)
      local ex, ey = edge(hx, hy, x, y, c.size, shape, o)
      local cx, cy, qx, qy = hx - x, hy - y, ex - x, ey - y
      if f >= 1 and cx * cx + cy * cy <= qx * qx + qy * qy then
        c.reeled = c.reeled or {}
        c.reeled[unit] = true
      else
      seen[unit] = true
      local wx, wy = SL.harpoon_way(cx, cy, rx - c.x0, ry - c.yc)
      -- (on its finer outline: the hands' 64 ways put it up to 0.2 tiles off the rock's own edge)
      ex, ey = edge(x + wx, y + wy, x, y, c.size, fine, o, H.sink)
      local tx, ty = hx + (ex - hx) * f, hy + (ey - hy) * f
      local dx, dy = tx - hx, ty - hy
      local len = math.sqrt(dx * dx + dy * dy)
      local turn = (math.atan2(dx, -dy) / (2 * math.pi)) % 1
      -- (its tip under the asteroid whatever way it points: its front hidden in the rock; r.at: where it is seen)
      local way, _, sx, sy = SL.sort_way(turn)
      local under = { x = tx - sx, y = ty - sy }
      local r = ropes[unit]
      if not (r and r.tip and r.tip.valid) then
        r = { tip = rendering.draw_sprite({ sprite = S.GRAPPLER_TIP .. "-" .. way, target = under, surface = surface,
          render_layer = LOW_LAYER, orientation = turn }), way = way }
        ropes[unit] = r
      end
      if r.way ~= way then r.tip.sprite, r.way = S.GRAPPLER_TIP .. "-" .. way, way end
      r.tip.target, r.tip.orientation, r.at = under, turn, { x = tx, y = ty }
      local nx, ny = 0, 0
      if len > 1e-6 then
        nx, ny = -dy / len, dx / len
        -- (the line: to its tip's tail, not over the rock)
        local k = math.max(0, len - H.tail) / len
        tx, ty, dx, dy, len = hx + dx * k, hy + dy * k, dx * k, dy * k, len * k
      end
      local ax, ay = hx, hy
      for k = 1, parts do
        local bx, by = tx, ty
        if k < parts then
          local s = k / parts
          local side = SL.rope_wave(s, f, len)
          bx, by = hx + dx * s + nx * side, hy + dy * s + ny * side
        end
        local px, py = bx - ax, by - ay
        local l = math.sqrt(px * px + py * py)
        local o = parts > 1 and l > 1e-6 and (math.atan2(px, -py) / (2 * math.pi)) % 1 or turn
        local mid = { x = (ax + bx) / 2, y = (ay + by) / 2 }
        if parts > 1 and l > 1e-6 then l = l + H.wave.lap end
        for i, line in ipairs(H.line) do
          local key = i + lines * (k - 1)
          local obj = r[key]
          if obj and obj.valid then
            obj.target, obj.y_scale, obj.orientation = mid, l, o
          else
            r[key] = rendering.draw_sprite({ sprite = S.GRAPPLER_ROPE, target = mid, surface = surface, render_layer = LOW_LAYER,
              tint = line.color, x_scale = line.width, y_scale = l, orientation = o })
          end
        end
        ax, ay = bx, by
      end
      for key = lines * parts + 1, #r do
        kill(r[key])
        r[key] = nil
      end
      end
    end
  end
  -- (a grappler gone meanwhile: its line with it)
  for unit, r in pairs(ropes) do
    if not seen[unit] then
      for _, o in pairs(r) do kill(o) end
      ropes[unit] = nil
    end
  end
end

-- The asteroid being caught drawn where it is now: fading in, under the floor tiles until caught (seen
-- over space, hidden under the platform's floor), coming up at its dock (dim and smaller at first), its
-- marks round it until it is caught; let loose: on from where it was, under the floor tiles, fading out
-- at the end.
local function show_catch(c, tick)
  local r = c.render
  if not (r and r.valid) then return end
  local x, y, o = catch_at(c, tick)
  r.target = { x = x, y = y }
  r.orientation = o % 1
  -- (its lines' ends on its outline as its picture is turned now)
  if c.tf or c.ropes then show_ropes(c, tick, x, y, o) end
  local t = tick - c.start
  local a
  if c.lost then
    a = c.la * math.max(0, math.min(1, (CA.loose_ticks - (tick - c.lost)) / CA.loose_fade))
  else
    a = faded_in(c, y)
    -- (gone once its harpoons hit -- user, 2026-12-09; one caught without them: from the grab)
    local tm = c.th or c.ta
    if t < tm then show_marks(c, x, y, a) else show_marks(c, x, y, a * (1 - (t - tm) / CA.mark_fade), true) end
  end
  r.color = { a, a, a, a }
  -- (one drawn before on another layer: put on its own, once)
  if r.render_layer ~= ROCK_LAYER then r.render_layer = ROCK_LAYER end
end

-- (pure, for the tests) The half side of the square round an outline (n ways, 1 north, clockwise).
function SL.square_of(e)
  local n, h = #e, 0
  for i, r in ipairs(e) do
    local an = (i - 1) / n * 2 * math.pi
    h = math.max(h, r * math.max(math.abs(math.sin(an)), math.abs(math.cos(an))))
  end
  return h
end

-- An asteroid being caught let loose (its dock gone or too small, or no longer catching it): it goes on
-- from where it is now (SL.catch_at), as bright as it is, its marks gone.
function SL.let_loose(c, tick)
  if c.lost then return end
  local x, y, o = catch_at(c, tick)
  c.lx, c.ly, c.lo = x, y, o
  -- (one being reeled in: as fast as it was coming then)
  if c.th and tick - c.start > c.th and tick - c.start <= c.ta then
    local _, yb = catch_at(c, tick - 1)
    c.lv = y - yb
  end
  forget_ropes(c)
  c.la = faded_in(c, y)
  forget_marks_of(c)
  c.lost = tick
  local dock = c.dock
  if dock and dock.catch == c then dock.catch = nil end
  c.dock = nil
end

-- Whether a dock would still catch this asteroid now (power, wires, its sizes and kinds).
local function still_wanted(dock, c)
  return powered(dock) and SL.catching(dock)
    and SL.catches(c.size, size_rank(dock.size), SL.dock_setting(dock), kind_of(c.asteroid))
end

-- An asteroid coming to an empty dock: from far above its mouth at the speed the game's own come at,
-- straight in if the dock is open at the top, else along its top wall (toward an open side), under the
-- floor there and up out of it. Its marks with it.
-- Where a dock takes an asteroid of a size: x0, yc (anywhere across its mouth when open at the top).
local function catch_point(dock, size)
  local cx, cy = dock.center.x, dock.center.y
  local top_open, left_open, right_open = open_sides(dock)
  if top_open then
    local room = math.max(0, dock.side / 2 - (A.radius[size] or A.radius.big) - CA.room)
    return cx + (math.random() * 2 - 1) * room, cy - (dock.side / 2 + CA.contact)
  end
  return cx + (left_open and -1 or right_open and 1 or 0) * dock.side * CA.side_x, dock.box[2] + CA.rise_to
end

-- Where each grappler of a dock holds its hand to shoot its harpoon (S.SLINGER.catch.harpoon; user,
-- 2026-12-07): toward where the asteroid is caught (x0, yc) -- hand of the way there from the dock's
-- middle (hand_back for a grappler facing that way: the back wall's) --, to the side by spread of its
-- own place across that way, gap or more apart in the order they stand, inside the dock's square.
function SL.hand_spots(dock, x0, yc)
  local cx, cy = dock.center.x, dock.center.y
  local dx, dy = x0 - cx, yc - cy
  local l = math.sqrt(dx * dx + dy * dy)
  local out = {}
  if l < 1e-6 then return out end
  local ux, uy = dx / l, dy / l
  local rows = { {}, {} }
  for _, e in ipairs(dock.members) do
    if e.valid then
      local f = FORWARD[e.direction] or FORWARD[defines.direction.north]
      local back = f[1] * ux + f[2] * uy > 0.7
      local p = e.position
      local row = rows[back and 2 or 1]
      row[#row + 1] = { unit = e.unit_number, k = back and H.hand_back or H.hand,
        side = ((p.x - cx) * -uy + (p.y - cy) * ux) * H.spread }
    end
  end
  local b = dock.box
  for _, row in ipairs(rows) do
    table.sort(row, function(p, q) if p.side ~= q.side then return p.side < q.side end return p.unit < q.unit end)
    local was, now = 0, 0
    for i, h in ipairs(row) do
      was = was + h.side
      if i > 1 and h.side < row[i - 1].side + H.gap then h.side = row[i - 1].side + H.gap end
      now = now + h.side
    end
    local shift = row[1] and (was - now) / #row or 0
    for _, h in ipairs(row) do
      local side = h.side + shift
      local x, y = cx + dx * h.k - uy * side, cy + dy * h.k + ux * side
      if b then
        x = math.max(b[1] + H.inset, math.min(b[3] - H.inset, x))
        y = math.max(b[2] + H.inset, math.min(b[4] - H.inset, y))
      end
      out[h.unit] = { x = x, y = y }
    end
  end
  return out
end

-- from: a broken piece's { x, y, x0, yc } -- coming from where it broke (straight, as bright as it was),
-- not from far above.
-- How far to either side one may start from, coming dist tiles down (user, 2026-12-10): spread every
-- catch.far tiles, as slanted from further ahead as from a dock at the front row; at most spread_max.
function SL.spread_of(dist)
  return math.min(CA.spread_max or CA.spread, CA.spread * math.max(1, (dist or CA.far) / CA.far))
end

local function start_catch(surface, dock, name, force, tick, forced, from, far)
  local cx, cy = dock.center.x, dock.center.y
  local c = { center = { x = cx, y = cy }, asteroid = name, look = SL.pick_look(name), size = size_of(name),
    force = force.index, start = tick, o0 = SL.pick_tilt(), dock = dock, forced = forced, -- (not turning: its light is in its picture; tilted a little)
    sway_back = math.random() < 0.5, -- (which way it sways as it comes: SL.sway)
    mark_kind = kind_of(name), -- (its marks' colour, S.SLINGER.catch.mark_kind)
    v = SL.incoming_speed(surface.platform) }
  if from then
    c.x0, c.yc, c.xs, c.y0, c.bright = from.x0, from.yc, from.x, from.y, true
  else
    c.x0, c.yc = catch_point(dock, c.size)
    -- from catch.far ahead of the platform's front row, as the game's own (user, 2026-12-10); far:
    -- asked by the test command, from the dock's mouth
    local front = not far and SL.box(surface)
    c.y0 = (front and math.min(front.t, dock.box[2]) or dock.box[2]) - (far or CA.far)
    c.xs = c.x0 + (math.random() * 2 - 1) * SL.spread_of(c.yc - c.y0)
  end
  c.mx, c.my = cx, cy
  SL.plan_catch(c)
  if c.tf then c.hands = SL.hand_spots(dock, c.x0, c.yc) end
  c.render = rendering.draw_sprite({
    sprite = look_sprite(name, c.look), target = { x = c.xs, y = c.y0 }, surface = surface,
    render_layer = ROCK_LAYER, tint = { 0, 0, 0, 0 },
  })
  -- (the square round its picture; one with no outline: round its arm radius, as the game's pictures run)
  local shape = outline(name, c.look)
  c.half = (shape and SL.square_of(shape) or (A.radius[c.size] or A.radius.big) * 1.3) + CA.mark_pad
  local side = 2 * c.half / CA.mark_seen
  c.corners = rendering.draw_sprite({
    sprite = S.GRAPPLER_MARK, target = { x = c.xs, y = c.y0 }, surface = surface, render_layer = "air-object",
    x_scale = side / 2, y_scale = side / 2, tint = { 0, 0, 0, 0 },
  })
  c.line = rendering.draw_line({
    from = { x = c.mx, y = c.my }, to = { x = c.xs, y = c.y0 }, surface = surface, render_layer = "air-object",
    color = { 0, 0, 0, 0 }, width = CA.width, dash_length = CA.dash, gap_length = CA.gap,
    only_in_alt_mode = true, -- (user, 2026-12-10: long now it comes from ahead of the front row; its corners always)
  })
  show_catch(c, tick, surface)
  dock.catch = c
  local st = storage.slinger
  st.catches[surface.index] = st.catches[surface.index] or {}
  table.insert(st.catches[surface.index], c)
  SL.paint(surface.index)
end
SL.start_catch = start_catch

-- The asteroid let go drawn where it is now: still while the hands open, then sinking (smaller,
-- darker, faster and faster), fading at the end, starting to turn.
local DRIFT_ACCEL = 2 * CA.loose_far / (CA.loose_ticks * CA.loose_ticks)
local function show_drop(d, tick)
  local r = d.render
  local t = tick - d.start
  if not (r and r.valid) or t < DR.open then return end
  if d.drift then
    -- thrown away: drifting off down the screen as one let loose, faster and faster, under the floor;
    -- fading at the end (user, 2026-12-07)
    local u = t - DR.open
    r.target = { x = d.position.x, y = d.position.y + DRIFT_ACCEL * u * u / 2 }
    local a = math.max(0, math.min(1, (CA.loose_ticks - u) / CA.loose_fade))
    r.color = { a, a, a, a }
    if r.render_layer ~= ROCK_LAYER then r.render_layer = ROCK_LAYER end
    return
  end
  local u = math.min(1, (t - DR.open) / DR.sink)
  local fall = u * u
  local k = 1 - (1 - DR.small) * fall
  local b = 1 - (1 - DR.dark) * fall
  local a = u < DR.fade and 1 or math.max(0, 1 - (u - DR.fade) / (1 - DR.fade))
  r.x_scale, r.y_scale = k, k
  r.color = { b * a, b * a, b * a, a }
  local sec = (t - DR.open) / 60
  r.orientation = (d.o0 + DR.spin * sec * sec / 2) % 1
end

-- An asteroid held let go (fired): its lines gone, it sinks away, the arms fold back. drift: thrown away
-- (it drifts off instead).
-- A grappler's sound for the player who fired from elsewhere (the designator's camera shows the dock
-- but carries no sound; one looking at that platform hears it there).
local function hear(by, si, name)
  local p = by and game.get_player(by)
  if p and p.connected and p.surface_index ~= si then p.play_sound({ path = S.GRAPPLER_SOUND .. name }) end
end
SL.hear = hear

-- (by: the player who fired it, to hear it)
local function start_drop(si, dock, h, tick, drift, by)
  for _, t in pairs(h.texts or {}) do kill(t) end
  h.texts = nil
  local r = h.render
  local d = { position = h.position, asteroid = h.asteroid, look = h.look, size = h.size, start = tick, render = r,
    o0 = r and r.valid and r.orientation or 0, dock = dock, drift = drift or nil, by = by }
  -- (the hands opening: the grab's sound; user, 2026-12-14)
  if game.surfaces[si] then game.surfaces[si].play_sound({ path = S.GRAPPLER_SOUND .. "grab", position = h.position }) end
  hear(by, si, "grab")
  dock.drop = d
  local st = storage.slinger
  st.drops[si] = st.drops[si] or {}
  table.insert(st.drops[si], d)
end
SL.start_drop = start_drop

-- The asteroid a grappler's dock holds thrown away (the button in its panel; user, 2026-12-07): let
-- go as when fired, nothing falling on the planet. Returns whether there was one.
function SL.discard(entity)
  if not (entity and entity.valid) then return false end
  local dock = SL.dock_of(entity)
  local h = dock and dock.held
  if not h or dock.test or dock.drop then return false end
  local st = storage.slinger
  local si = entity.surface_index
  dock.held = nil
  local mine = st.held[si] or {}
  for i = #mine, 1, -1 do if mine[i] == h then table.remove(mine, i) end end
  if not mine[1] then st.held[si] = nil end
  start_drop(si, dock, h, game.tick, true)
  SL.weigh(si)
  SL.paint(si)
  if SL.on_changed then SL.on_changed(si) end
  return true
end

function SL.animating()
  local st = storage.slinger
  return st ~= nil and (next(st.catches or {}) ~= nil or next(st.drops or {}) ~= nil or (st.infusions or {})[1] ~= nil)
end

-- The sounds of a catch, each once as it comes (S.SLINGER.catch): its arms shooting out, the grab,
-- its arms coming back.
-- With harpoons (c.tf) between the first two: the shot as they leave, the hit as they land; and from
-- the hit until it is caught the reel's short piece, again every reel_every ticks (a sound played
-- cannot be stopped: its last piece may run up to that long past the catch).
local CATCH_SOUNDS = { "extend", "grab", "retract" }
local HARPOON_SOUNDS = { "extend", "fire", "hit", "grab", "retract" }
local function sound_at(c, name)
  if name == "extend" then return arms_at(c) end
  if name == "fire" then return c.tf + H.arm end
  if name == "hit" then return c.th end
  if name == "grab" then return c.ta + CA.close end
  return c.ta + CA.close + CA.retract_sound
end
local function catch_sounds(surface, c, tick)
  local t = tick - c.start
  if c.tf then
    local at = c.reel or c.th
    if t >= at and t < c.ta then
      -- (its size's piece, as long: user, 2026-12-09)
      local own = H.reel_size[c.size]
      c.reel = at + (own and own[2] or H.reel_every)
      surface.play_sound({ path = S.GRAPPLER_SOUND .. (own and own[1] or "reel"), position = c.center })
    end
  end
  local names = c.tf and HARPOON_SOUNDS or CATCH_SOUNDS
  local n = c.sounds or 0
  if n >= #names then return end
  if t < sound_at(c, names[n + 1]) then return end
  c.sounds = n + 1
  surface.play_sound({ path = S.GRAPPLER_SOUND .. names[n + 1], position = c.center })
end
SL.catch_sounds = catch_sounds

-- Every tick while any asteroid is being caught or let go: those, and the arms and lamps of their docks.
function SL.animate(tick)
  local st = storage.slinger
  local moving = {}
  if st.infusions and st.infusions[1] then SL.infuse_tick(tick) end
  for si, list in pairs(st.catches) do
    local surface = game.surfaces[si]
    for i = #list, 1, -1 do
      local c = list[i]
      -- (no longer caught by its dock before its harpoons are shot (none: before its arms shoot out):
      -- let loose; once shot it is caught to the end; a test catch's always)
      local dock = c.dock
      if not c.lost and not c.forced and dock and (tick - c.start) % CA.check == 0
        and tick - c.start < arms_at(c) and not still_wanted(dock, c) then
        SL.let_loose(c, tick)
        if surface then SL.paint(si) end
      end
      show_catch(c, tick, surface)
      if surface and not c.lost then catch_sounds(surface, c, tick) end
      if not surface or (c.lost and tick - c.lost >= CA.loose_ticks) then
        kill(c.render)
        forget_marks_of(c)
        table.remove(list, i)
      elseif not c.lost and tick - c.start >= c.ta + CA.pull then
        table.remove(list, i)
        forget_marks_of(c)
        local dock = c.dock
        if dock then dock.catch = nil end
        local force = game.forces[c.force]
        if dock and force and not dock.held then
          hold(surface, dock, c.asteroid, force, c.render, c.look)
        else
          -- (no dock to hold it after all: drifting off, not gone there and then)
          local x, y = catch_at(c, tick)
          drift_away(si, { position = { x = x, y = y }, asteroid = c.asteroid, look = c.look, size = c.size, render = c.render }, tick)
        end
      elseif c.dock and tick - c.start >= arms_at(c) then
        -- (its arms move only from when its harpoons are shot: still while it comes from afar)
        moving[#moving + 1] = c.dock
      end
    end
    if not list[1] then st.catches[si] = nil end
  end
  for si, list in pairs(st.drops) do
    for i = #list, 1, -1 do
      local d = list[i]
      show_drop(d, tick)
      -- (its arms' sound as they start back, once)
      if not d.sounded and tick - d.start >= DR.retract[1] and game.surfaces[si] then
        d.sounded = true
        game.surfaces[si].play_sound({ path = S.GRAPPLER_SOUND .. "retract", position = d.position })
        hear(d.by, si, "retract")
      end
      local dock = d.dock
      -- (one drifting off: its dock free once its arms are back)
      if d.drift and dock and tick - d.start >= DR.open + DR.retract[2] then
        if dock.drop == d then dock.drop = nil end
        d.dock, d.free, dock = nil, true, nil
        if game.surfaces[si] then SL.paint(si) end
      end
      local last = d.drift and CA.loose_ticks or DR.sink
      if tick - d.start >= DR.open + math.max(last, DR.retract[2]) or not game.surfaces[si] then
        kill(d.render)
        table.remove(list, i)
        if dock and dock.drop == d then dock.drop = nil end
        if game.surfaces[si] then SL.paint(si) end
      elseif dock then
        moving[#moving + 1] = dock
      end
    end
    if not list[1] then st.drops[si] = nil end
  end
  for _, dock in ipairs(moving) do
    local state = lamp_state(dock, tick)
    for _, e in ipairs(dock.members) do if e.valid then paint_one(e, state, dock, tick) end end
  end
end

-- Every S.SLINGER.roll_ticks: each empty dock with power, catching, rolls for an asteroid of the
-- sizes it holds and is set to catch, of the kinds it is set to.
-- A broken piece (S.SLINGER.piece, user 2026-12-07): the empty docks it may come to (on, powered,
-- set to take it, their mouth below it, no more than catch.far ahead of the platform's front row,
-- piece.min_ticks away or more) roll for it,
-- nearest first; the first to win takes it -- the piece is gone, its picture comes from there.
local PIECE_CHANCE = C.piece.chance
SL.PIECE_CHANCE = PIECE_CHANCE
function SL.on_piece(e)
  if not (e and e.valid) then return end
  local st = storage.slinger
  local docks = st and st.docks and st.docks[e.surface_index]
  if not (docks and docks[1]) then return end
  -- Rolled first (user, 2026-12-10): most pieces are not taken, so nothing of the game is asked for
  -- them. Each dock it may come to has PIECE_CHANCE of it -- 1 - (1 - p)^k for k such docks. One roll
  -- stands for that: over the chance were every empty dock such a one, no dock is looked at; under it,
  -- they are, and it is taken if the roll is under the chance of those it may really come to.
  local empty = 0
  for _, dock in ipairs(docks) do
    if not (dock.held or dock.catch or dock.drop or dock.test) and dock.box then empty = empty + 1 end
  end
  if empty == 0 then return end
  local roll = math.random()
  if roll >= 1 - (1 - PIECE_CHANCE) ^ empty then return end
  local name = e.name
  local size = size_of(name)
  local surface = e.surface
  local platform = surface.platform
  if not (size and platform and platform.valid) then return end
  local v = SL.incoming_speed(platform)
  local x, y = e.position.x, e.position.y
  local kind = kind_of(name)
  local front = SL.box(surface) -- (from catch.far ahead of its front row on, user 2026-12-10)
  local near, count = nil, 0
  for _, dock in ipairs(docks) do
    if not (dock.held or dock.catch or dock.drop or dock.test) and dock.box then
      -- (where it is first, then what the game must be asked)
      local x0, yc = catch_point(dock, size)
      local dy = yc - y
      if dy > 0 and y >= (front and math.min(front.t, yc) or yc) - CA.far and math.abs(x0 - x) <= CA.far and dy / v >= C.piece.min_ticks
        and powered(dock) and SL.catching(dock) and SL.catches(size, size_rank(dock.size), SL.dock_setting(dock), kind) then
        count = count + 1
        if not near or dy < near.dy then near = { dock = dock, dy = dy, x0 = x0, yc = yc } end
      end
    end
  end
  if not near or roll >= 1 - (1 - PIECE_CHANCE) ^ count then return end
  e.destroy()
  start_catch(surface, near.dock, name, platform.force, game.tick, nil, { x = x, y = y, x0 = near.x0, yc = near.yc })
  return near.dock
end

-- What each asteroid breaks into (of those a dock may hold), asked once.
local pieces_cache
local function pieces_of(name)
  if pieces_cache == nil then
    local m = prototypes.mod_data and prototypes.mod_data[S.SLINGER_PIECES]
    pieces_cache = m and m.data or false
  end
  return pieces_cache and pieces_cache[name]
end
-- How many of each asteroid one breaking makes in the end (its pieces, and theirs): { [name] = n }.
local counts_cache
local function piece_counts(name)
  if counts_cache == nil then
    local m = prototypes.mod_data and prototypes.mod_data[S.SLINGER_PIECE_COUNTS]
    counts_cache = m and m.data or false
  end
  return counts_cache and counts_cache[name]
end
local function add_pieces(out, name, times, depth)
  if depth > 4 then return end
  for child, n in pairs(piece_counts(name) or {}) do
    out[child] = (out[child] or 0) + times * n
    add_pieces(out, child, times * n, depth + 1)
  end
end
-- About how long an empty dock waits for an asteroid where its platform is now (user, 2026-12-09), in
-- ticks; nil: none comes. Its rolls (as SL.tick) and the broken pieces (as SL.on_piece: every asteroid
-- the game makes there taken to break, each piece of a kind it takes at a piece's chance -- those broken
-- behind its mouth or far from it are not, so it is a little short). Asked only by its panel.
function SL.wait_ticks(dock)
  local one = dock and dock.members and dock.members[1]
  local platform = one and one.valid and one.surface.platform
  if not (platform and platform.valid) then return nil end
  local can, s = size_rank(dock.size), SL.dock_setting(dock)
  local total, pieces = 0, 0
  local mult = SL.arrive_mult(platform)
  for name, p in pairs(rates_at(platform)) do
    if p > 0 then
      if SL.catches(size_of(name), can, s, kind_of(name)) then total = total + p end
      local made = {}
      add_pieces(made, name, 1, 1)
      for child, n in pairs(made) do
        local size = size_of(child)
        if size and SL.catches(size, can, s, kind_of(child)) then pieces = pieces + p * n end
      end
    end
  end
  -- (every one that comes taken to break, right for a dock to take its pieces: the turrets' work)
  local rate = math.min(C.max_chance, total * mult * C.roll_ticks * C.take) / C.roll_ticks + pieces * mult * PIECE_CHANCE
  if rate <= 0 then return nil end
  return 1 / rate, stopped(platform)
end

-- Whether none of the asteroids a dock is set to take can come where its platform is now (its panel's
-- red line, user 2026-12-07): the game's there, and what they break into (and theirs).
function SL.none_here(dock)
  local one = dock and dock.members and dock.members[1]
  local platform = one and one.valid and one.surface.platform
  if not (platform and platform.valid) then return false end
  local list, seen = {}, {}
  for name, p in pairs(rates_at(platform)) do
    if p > 0 then seen[name] = true; list[#list + 1] = name end
  end
  local i = 1
  while list[i] do
    for _, child in ipairs(pieces_of(list[i]) or {}) do
      if not seen[child] then seen[child] = true; list[#list + 1] = child end
    end
    i = i + 1
  end
  local can, s = size_rank(dock.size), SL.dock_setting(dock)
  for _, name in ipairs(list) do
    local size = size_of(name)
    if size and SL.catches(size, can, s, kind_of(name)) then return false end
  end
  return true
end

function SL.tick()
  local st = storage.slinger
  if not (st and next(st.docks)) then return end
  for si, docks in pairs(st.docks) do
    local surface = game.surfaces[si]
    local platform = surface and surface.platform
    if platform and platform.valid then
      local rates, mult
      for _, dock in ipairs(docks) do
        if not dock.held and not dock.catch and not dock.drop and not dock.test and powered(dock) and SL.catching(dock) then
          rates = rates or rates_at(platform)
          mult = mult or SL.arrive_mult(platform)
          local total, can, s = 0, size_rank(dock.size), SL.dock_setting(dock)
          for name, p in pairs(rates) do
            if SL.catches(size_of(name), can, s, kind_of(name)) then total = total + p end
          end
          -- (of those that come in this time, C.take; user, 2026-12-10)
          local chance = math.min(C.max_chance, total * mult * C.roll_ticks * C.take)
          if total > 0 and math.random() < chance then
            local pick = math.random() * total
            for name, p in pairs(rates) do
              if SL.catches(size_of(name), can, s, kind_of(name)) then
                pick = pick - p
                if pick <= 0 then start_catch(surface, dock, name, platform.force, game.tick); break end
              end
            end
          end
        end
      end
      -- (the looks: set where a catch starts -- start_catch -- not gone over here; user, 2026-12-10)
    end
  end
end

------------------------------------------------------------------------------------------------
-- Test buildings (map editor only; S.SLINGER_TEST)
-- The test grappler is a dock by itself (over the middle of its reach), always holding the asteroid
-- chosen in its window: the weapon drops it and leaves it held. Asked for the asteroids nothing
-- rolls: it needs no power and takes no settings. SL.test_catch: the dock of a grappler catches one
-- there and then, as from a roll (no roll, power or settings asked).
------------------------------------------------------------------------------------------------
-- The asteroids a test grappler can hold, smallest size first: { name, ... } (asked once a session).
local test_list
function SL.test_choices()
  if test_list then return test_list end
  test_list = {}
  for name, p in pairs(prototypes.entity) do
    if p.type == "asteroid" and size_of(name) then test_list[#test_list + 1] = name end
  end
  table.sort(test_list, function(a, b)
    local ra, rb = size_rank(size_of(a)), size_rank(size_of(b))
    if ra ~= rb then return ra < rb end
    return a < b
  end)
  return test_list
end

-- What a test grappler holds: its choices, as many as wanted, in the order they were chosen (user,
-- 2026-12-14; none: it holds nothing). One never set (or from an older version, t.asteroid): its one
-- choice, or the default, or the first there is (a mod gone).
function SL.test_asteroids(unit)
  local st = storage.slinger
  local t = st and st.tests[unit]
  local out = {}
  if t and t.asteroids then
    for _, name in ipairs(t.asteroids) do
      if size_of(name) then out[#out + 1] = name end
    end
    return out
  end
  local name = t and t.asteroid
  if not (name and size_of(name)) then
    name = size_of(S.SLINGER_TEST.asteroid) and S.SLINGER_TEST.asteroid or SL.test_choices()[1]
  end
  out[1] = name
  return out
end
-- The one it shows (its dock has one place): the last chosen, or nil.
function SL.test_asteroid(unit)
  local list = SL.test_asteroids(unit)
  return list[#list]
end

-- The docks of the test grapplers on a surface (gone: one being removed), each holding its asteroid
-- (drawn again only when it changed).
test_docks = function(surface, gone)
  local st = storage.slinger
  local out = {}
  for unit, t in pairs(st.tests) do
    local e = t.entity
    if not (e and e.valid) then
      if t.held then drop_held(t.held) end
      st.tests[unit] = nil
    elseif e.surface == surface and e ~= gone then
      local box = SL.reach_box(e.position, e.direction, 0)
      local center = { x = (box[1] + box[3]) / 2, y = (box[2] + box[4]) / 2 }
      local list = SL.test_asteroids(unit)
      local name = list[#list]
      if not name then
        if t.held then drop_held(t.held); t.held = nil end
        out[#out + 1] = { center = center, size = "medium", side = 0, members = { e }, box = box, test = true, list = list }
      else
        local h = t.held
        if not (h and h.asteroid == name and h.render and h.render.valid
          and h.position.x == center.x and h.position.y == center.y) then
          if h then drop_held(h) end
          local look = SL.pick_look(name)
          h = { position = center, size = size_of(name), asteroid = name, look = look, force = e.force.index, test = true,
            o = SL.pick_tilt() }
          h.render = rendering.draw_sprite({
            sprite = look_sprite(name, look), target = center, surface = surface, render_layer = ROCK_LAYER,
            orientation = h.o,
          })
          t.held = h
        end
        out[#out + 1] = { center = center, size = h.size, side = 0, members = { e }, box = box, held = h, test = true, list = list }
      end
    end
  end
  return out
end

-- (pure, for the tests) A test grappler's choices with one switched: taken out when it is among them,
-- else added last.
function SL.test_toggle(list, asteroid)
  local out, had = {}, false
  for _, name in ipairs(list or {}) do
    if name == asteroid then had = true else out[#out + 1] = name end
  end
  if not had then out[#out + 1] = asteroid end
  return out
end

-- A test grappler's asteroids chosen: one switched on or off (its window), or all of them set (a
-- copy or a blueprint: a list).
function SL.set_test(entity, asteroid)
  if not (entity and entity.valid and entity.name == S.INF_GRAPPLER) then return end
  local t = storage.slinger.tests[entity.unit_number]
  if not t then return end
  if type(asteroid) == "table" then
    local list, seen = {}, {}
    for _, name in ipairs(asteroid) do
      if type(name) == "string" and size_of(name) and not seen[name] then seen[name] = true; list[#list + 1] = name end
    end
    t.asteroids, t.asteroid = list, nil
  elseif type(asteroid) == "string" and size_of(asteroid) then
    t.asteroids, t.asteroid = SL.test_toggle(SL.test_asteroids(entity.unit_number), asteroid), nil
  end
  SL.refresh(entity.surface)
end

-- How far a position is from a dock's square (0 inside it).
local function box_distance(b, p)
  local dx = math.max(b[1] - p.x, 0, p.x - b[3])
  local dy = math.max(b[2] - p.y, 0, p.y - b[4])
  return math.sqrt(dx * dx + dy * dy)
end

-- (pure, for the tests) The nearest dock within reach that is empty and holds this size, or nil.
function SL.test_dock(docks, position, size)
  local best, best_d
  for _, dock in ipairs(docks or {}) do
    if not dock.test and not dock.held and size_rank(dock.size) >= size_rank(size) then
      local d = box_distance(dock.box, position)
      if d <= S.SLINGER_TEST.catch_distance and (not best_d or d < best_d) then best, best_d = dock, d end
    end
  end
  return best
end

-- (pure, for the tests) The asteroid a test catch asks for: "big-metallic" (or with
-- "-asteroid") among choices; none given: the dock's own size, metallic if there is one, else the
-- first of that size. nil: no such asteroid.
-- (user, 2026-12-10) "big-metallic" or the full name: that one, whatever the dock is set to. A size
-- alone ("big"): one of that size of a kind the dock is set to (s: SL.sound; any of them, none set:
-- any kind). None: the largest size it is set to and holds, so. A number after it (or alone): how far
-- above the dock it comes from, tiles (CATCH_FAR). Returns its name and that distance (nil: as ever),
-- or nil and why ("unknown", "no-size").
local CATCH_FAR = { 5, 200 }
function SL.catch_name(param, dock_size, choices, size, s, kind)
  local p = (param or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  local far
  local head, tail = p:match("^(.-)%s*([%d%.]+)$")
  if tail and tonumber(tail) and (head == "" or p:find("%s")) then
    far = math.max(CATCH_FAR[1], math.min(CATCH_FAR[2], tonumber(tail)))
    p = head
  end
  s = s or SL.sound(nil)
  local want
  if p == "" then
    for _, z in ipairs(C.sizes) do
      if s.sizes[z] and size_rank(z) <= size_rank(dock_size) then want = z end
    end
    if not want then return nil, "no-size" end
  else
    for _, z in ipairs(C.sizes) do if p == z then want = z end end
  end
  if want then
    local list = {}
    for _, n in ipairs(choices) do
      if size(n) == want then
        local ok = not s.kinds[1]
        for _, k in ipairs(s.kinds) do if kind and kind(n) == k then ok = true end end
        if ok then list[#list + 1] = n end
      end
    end
    if not list[1] then return nil, "unknown" end
    return list[math.random(#list)], far
  end
  if not p:find("%-asteroid$") then p = p .. "-asteroid" end
  for _, n in ipairs(choices) do if n == p then return n, far end end
  return nil, "unknown"
end

-- A test catch (the remote interface's slinger_catch, scripts/remote.lua; no command of the mod's own:
-- user, 2026-12-09 -- the test commands are another mod's, tools/testmod): the dock of a grappler
-- catches one there and then, as from a roll (start_catch: in from above, or up from under the floor).
-- Returns the asteroid's name; or nil and why: "no-grappler", "no-dock", "unknown", "too-big", "busy".
function SL.test_catch(e, param)
  if not (e and e.valid and S.is_grappler(e.name)) then return nil, "no-grappler" end
  local surface = e.surface
  local st = storage.slinger
  local dock
  for _, d in ipairs(st.docks[surface.index] or {}) do
    for _, m in ipairs(d.members) do if m.valid and m.unit_number == e.unit_number then dock = d end end
  end
  if not (dock and surface.platform) then return nil, "no-dock" end
  local name, far = SL.catch_name(param, dock.size, SL.test_choices(), size_of, SL.dock_setting(dock), kind_of)
  if not name then return nil, far end
  if size_rank(size_of(name)) > size_rank(dock.size) then return nil, "too-big" end
  if dock.test or dock.held or dock.catch or dock.drop then return nil, "busy" end
  start_catch(surface, dock, name, surface.platform.force, game.tick, true, nil, far) -- (settings not asked)
  return name, far or CA.far
end

------------------------------------------------------------------------------------------------
-- The weapon (scripts/weapons.lua: kind "direct")
------------------------------------------------------------------------------------------------
-- The asteroids of a size held over a planet by the force: { { surface index, held, dock }, ... }.
-- An asteroid's place among the others: as the game lists them (the Factoriopedia; user, 2026-12-15),
-- then by name.
local function order_key(name)
  local p = prototypes and prototypes.entity[name]
  return (p and p.order or "") .. " " .. name
end
SL.order_key = order_key

-- (kind: only those of that kind, SL.kind_of; a test grappler: every one of its choices. In the
-- order they fall when any will do: as the game lists them, the test grapplers' last.)
local function held_over(force, planet, size, kind)
  local out = {}
  local st = storage.slinger
  if not st then return out end
  for si, docks in pairs(st.docks) do
    local surface = game.surfaces[si]
    if surface and surface.platform and surface.platform.force == force and U.orbit_planet(surface) == planet then
      for _, dock in ipairs(docks) do
        local h = dock.held
        if dock.test then
          for _, name in ipairs(dock.list or {}) do
            if (not size or size_of(name) == size) and (not kind or kind_of(name) == kind) then
              -- (the one it shows as it is drawn; another: as it will look, picked when it falls)
              local hh = (h and h.asteroid == name) and h or { asteroid = name, size = size_of(name), test = true }
              out[#out + 1] = { si = si, held = hh, dock = dock }
            end
          end
        -- (one the catalyst is flowing into is as good as gone: SL.infuse)
        elseif h and not h.infusing and (not size or h.size == size) and (not kind or kind_of(h.asteroid) == kind) then
          out[#out + 1] = { si = si, held = h, dock = dock }
        end
      end
    end
  end
  -- (the test grapplers' last: a real dock's asteroid is dropped first)
  local real, test = {}, {}
  for i, o in ipairs(out) do
    o.i, o.key = i, order_key(o.held.asteroid)
    if o.dock.test then test[#test + 1] = o else real[#real + 1] = o end
  end
  local function by_order(a, b)
    if a.key ~= b.key then return a.key < b.key end
    return a.i < b.i
  end
  table.sort(real, by_order)
  table.sort(test, by_order)
  for _, o in ipairs(test) do real[#real + 1] = o end
  return real
end
SL.held_over = held_over

local SD = require("scripts.weapons").get("slinger")

-- Choosing the size (user, 2026-12-14: it stops at the ends -- going round read as no order at all;
-- wheel up is larger): the huge ones only once researched.
function SD.cycle_shot(st, force, dir)
  local n = (SL.max_size(force) == "huge") and #S.SLINGER_ORDER or #S.SLINGER_ORDER - 1
  st.slinger_size = math.max(1, math.min(n, math.min(st.slinger_size or 1, n) - dir))
end

-- Choosing the kind (user, 2026-12-14; Ctrl + Alt + wheel, the density's): any, then the kinds held
-- over the planet in the size chosen, always in the order the game lists them (order_key; 2026-12-15);
-- it stops at the ends. st.slinger_kind: SL.kind_of of the asteroids dropped, nil: any.
-- (Only the kinds held, also where the player's orders may wait in the queue -- the user, 2026-12-15:
-- so what waits there is always for any kind.)
-- (the kinds named in the locale, iosys-gui.slinger-kind-*; another: its asteroid's own name)
local KIND_NAMED = { metallic = true, carbonic = true, oxide = true, promethium = true }
-- (pure, for the tests; key: order_key) The kinds of these asteroids, each once, in order.
function SL.kinds_in(names, key)
  key = key or order_key
  local sorted = {}
  for i, name in ipairs(names) do sorted[i] = name end
  table.sort(sorted, function(a, b) return key(a) < key(b) end)
  local seen, out = {}, {}
  for _, name in ipairs(sorted) do
    local k = kind_of(name)
    if not seen[k] then seen[k] = true; out[#out + 1] = k end
  end
  return out
end
-- (pure, for the tests) The kind a step from the one chosen (nil: any, before the first of them).
function SL.kind_step(kinds, chosen, step)
  local at = 0
  for i, k in ipairs(kinds) do if k == chosen then at = i end end
  at = math.max(0, math.min(#kinds, at + step))
  return kinds[at]
end
-- The asteroid of a size and kind there is, or nil.
local function name_of(size, kind)
  for _, name in ipairs(SL.test_choices()) do
    if size_of(name) == size and kind_of(name) == kind then return name end
  end
  return nil
end
local function kinds_over(force, planet, size)
  local names = {}
  for _, o in ipairs(held_over(force, planet, size)) do names[#names + 1] = o.held.asteroid end
  return SL.kinds_in(names)
end
-- The kind chosen: back to any once none of it is held in the size chosen (its last one dropped, the
-- size changed).
local function chosen_kind(st, force, planet, size)
  local k = st.slinger_kind
  if not k then return nil end
  if not planet then return k end
  if held_over(force, planet, size, k)[1] then return k end
  st.slinger_kind = nil
  return nil
end
local function shot_size(shot) return S.AMMO[shot] and S.AMMO[shot].asteroid end
-- On the planet of ice the catalyst goes only into the oxide ones (S.SLINGER.ice; user, 2026-12-30): with it,
-- "any" there means any of those.
local function wants_catalyst(st, force, size, planet)
  if not (st and st.slinger_catalyst and CT.need[size] ~= nil and U.researched(force, S.TECH_CATALYST)) then return false end
  local k = st.slinger_kind
  return not (planet == C.ice.planet and k and k ~= C.ice.kind)
end
local function falls(planet, kind, catalyst)
  return kind or (catalyst and planet == C.ice.planet and C.ice.kind) or nil
end

function SD.cycle_kind(st, player, dir)
  local planet = U.surface_planet(player.surface)
  if not planet then return end
  local size = shot_size(SD.shot(st))
  -- (any at the bottom, wheel up: on to the kinds -- user, 2026-12-15)
  st.slinger_kind = SL.kind_step(kinds_over(player.force, planet, size), chosen_kind(st, player.force, planet, size), dir)
end

-- What the HUD shows: the asteroid that would fall now as an icon (none held: the size's own), and
-- the kind chosen by name.
function SD.chosen(st, player, shot)
  local planet = U.surface_planet(player.surface)
  local size = shot_size(shot)
  local k = chosen_kind(st, player.force, planet, size)
  local nxt = planet and held_over(player.force, planet, size, falls(planet, k, wants_catalyst(st, player.force, size, planet)))[1]
  -- (none held: the kind waited for, or the size's own)
  local name = nxt and nxt.held.asteroid or (k and name_of(size, k))
  local icon = name and ("[entity=" .. name .. "]") or SD.ICON[shot]
  return icon, SL.kind_text(k, name)
end
-- The asteroid that would fall now, by name (nil: none held and no kind chosen) -- its mark's colour.
function SD.next_name(st, player, shot)
  local planet = U.surface_planet(player.surface)
  local size = shot_size(shot)
  local k = chosen_kind(st, player.force, planet, size)
  local nxt = planet and held_over(player.force, planet, size, falls(planet, k, wants_catalyst(st, player.force, size, planet)))[1]
  return nxt and nxt.held.asteroid or (k and name_of(size, k)) or nil
end
-- A kind by name (nil: any).
function SL.kind_text(k, name)
  if not k then return { "iosys-gui.slinger-kind-any" } end
  if KIND_NAMED[k] then return { "iosys-gui.slinger-kind-" .. k } end
  return name and { "entity-name." .. name } or k
end

-- Whether the size chosen can be dropped over the planet now: nil, or what to tell the player.
-- The catalyst put in (user, 2026-12-15): the designator's button (st.slinger_catalyst, kept with the
-- player), once researched, for the big and the huge ones.
-- (planet: where the player is; not usable for another kind than oxide on the planet of ice)
function SD.catalyst_state(st, force, planet)
  local shown = U.researched(force, S.TECH_CATALYST)
  local size = shot_size(SD.shot(st))
  local usable = shown and CT.need[size] ~= nil
  if usable and planet == C.ice.planet then
    local k = chosen_kind(st, force, planet, size)
    usable = k == nil or k == C.ice.kind
  end
  return shown, usable, st.slinger_catalyst == true
end
-- (how long till it lands: the flow first when the catalyst is put in)
function SD.land_seconds(st, force, planet)
  local size = shot_size(SD.shot(st))
  local flow = wants_catalyst(st, force, size, planet) and CT.flow[size] or 0
  return math.floor((C.flight + flow) / 60 + 0.5)
end
-- Those of held_over that may fall: with the catalyst, only of docks that hold enough of it. Second:
-- what to tell when there were some but none that may (no oxide one on the planet of ice; not enough catalyst).
local function picks(force, planet, size, kind, catalyst)
  local list = held_over(force, planet, size, falls(planet, kind, catalyst))
  if catalyst and not list[1] and planet == C.ice.planet and held_over(force, planet, size, kind)[1] then
    return list, "slinger-ice-oxide"
  end
  if not catalyst then return list, false end
  local out = {}
  for _, o in ipairs(list) do
    if SL.catalyst_of(o.dock) >= CT.need[size] then out[#out + 1] = o end
  end
  return out, list[1] ~= nil and out[1] == nil and "slinger-no-catalyst"
end

function SD.can_fire(player, planet, shot, st)
  local a = S.AMMO[shot]
  if not a then return { "iosys-msg.slinger-none", "?" } end
  local k = st and chosen_kind(st, player.force, planet, a.asteroid)
  local list, short = picks(player.force, planet, a.asteroid, k, wants_catalyst(st, player.force, a.asteroid, planet))
  if short then return { "iosys-msg." .. short } end
  if not list[1] then return { "iosys-msg.slinger-none", SD.size_name(shot) } end
  return nil
end
-- (asked for twice: one the catalyst is put in -- its reservoir; on the planet of ice one that breaks the
-- ice, not one that makes some)
function SD.twice(st, player, shot, surface, target)
  local a = S.AMMO[shot]
  if not a then return false end
  local planet = U.surface_planet(surface or player.surface)
  local catalyst = wants_catalyst(st, player.force, a.asteroid, planet)
  if planet == C.ice.planet then
    return not catalyst and target ~= nil and U.ground_under(surface, target, C.left.body[a.asteroid] or 1) == "land"
  end
  return catalyst
end
-- (the circle shown then: the reservoir's)
function SD.confirm_radius(st)
  local size = shot_size(SD.shot(st))
  return (C.reservoir[size] or C.reservoir).radius
end

local function count_of(list)
  -- (a test grappler holds it again as soon as it is dropped: endless)
  if list[1] and list[#list].dock.test then return S.INF_SHOTS end
  return #list
end
function SD.ready_count(force, planet, shot)
  local a = S.AMMO[shot]
  return count_of(held_over(force, planet, a and a.asteroid))
end
-- (the designator's count: of the kind chosen)
function SD.ready_for(st, force, planet, player)
  local size = shot_size(SD.shot(st))
  return count_of(held_over(force, planet, size, chosen_kind(st, force, planet, size)))
end

-- The HUD camera: the docks over the planet, ready when they hold the size (and kind) chosen.
function SD.camera_key(st) return SD.shot(st) .. ":" .. tostring(st.slinger_kind) end
function SD.camera_add(force, planet, st, add)
  local size = S.AMMO[SD.shot(st)].asteroid
  local kind = st.slinger_kind
  local function fits(name) return size_of(name) == size and (not kind or kind_of(name) == kind) end
  local storage_sl = storage.slinger
  for si, docks in pairs(storage_sl and storage_sl.docks or {}) do
    local surface = game.surfaces[si]
    if surface and surface.platform and surface.platform.force == force and U.orbit_planet(surface) == planet then
      for _, dock in ipairs(docks) do
        local ready = false
        if dock.test then
          for _, name in ipairs(dock.list or {}) do ready = ready or fits(name) end
        else
          ready = dock.held ~= nil and fits(dock.held.asteroid)
        end
        for _, e in ipairs(dock.members) do
          if e.valid then add(e, ready, ready and 1 or 0) end
        end
      end
    end
  end
end

-- A player's single shot: the asteroid of the size chosen, from one of the docks over the planet,
-- falls where they clicked. Returns nil, or what to tell the player.
-- (st: the designator's state, for the kind chosen; on success also what to tell the player)
function SD.on_point(player, surface, planet, target, shot, st)
  local a = S.AMMO[shot]
  if not a then return nil end
  local catalyst = wants_catalyst(st, player.force, a.asteroid, planet)
  local list, short = picks(player.force, planet, a.asteroid, st and chosen_kind(st, player.force, planet, a.asteroid), catalyst)
  if short then return { "iosys-msg." .. short } end
  if not list[1] then return { "iosys-msg.slinger-none", SD.size_name(shot) } end
  if catalyst then return nil, SL.infuse(list[1], player.force, player.index, surface, target, shot) end
  return nil, SL.let_fall(list[1], player.force, player.index, surface, target, shot)
end

------------------------------------------------------------------------------------------------
-- The catalyst flowing into one held before it is let go (user, 2026-12-15): taken from its dock's
-- boxes at once, it flows CT.flow ticks -- lights running along the arms into it, a glow growing on it --
-- and then it falls as any other, its strike marked (strike.catalyst). Till then it stays held, but
-- is no one's to fire (h.infusing). Its dock without power, or it no longer held (its dock gone, thrown
-- away): the firing ends there, the catalyst lost.
-- storage.slinger.infusions = { { si, h, start, finish, force, by, surface_index, target, shot, dots, glow } }
------------------------------------------------------------------------------------------------
local function dock_holding(si, h)
  for _, dock in ipairs(storage.slinger.docks[si] or {}) do
    if dock.held == h then return dock end
  end
  return nil
end
local function tinted(a) return { CT.color[1] * a, CT.color[2] * a, CT.color[3] * a, a } end

function SL.infuse(pick, force, by, surface, target, shot)
  local a = S.AMMO[shot]
  local h, dock = pick.held, pick.dock
  local size = a.asteroid
  SL.take_catalyst(dock, CT.need[size])
  local flow = CT.flow[size]
  local seconds = tostring(math.floor((C.flight + flow) / 60 + 0.5))
  local told = { "iosys-msg.slinger-fired", "[entity=" .. h.asteroid .. "]", { "entity-name." .. h.asteroid }, seconds }
  -- (a test grappler holds nothing to flow into: it falls after the same wait)
  local rec = { si = pick.si, h = h, start = game.tick, finish = game.tick + flow, force = force.index, by = by,
    surface_index = surface.index, target = { x = target.x, y = target.y }, shot = shot, test = dock.test and pick or nil }
  if not dock.test then
    h.infusing = true
    local platform = game.surfaces[pick.si]
    if platform and h.position then
      rec.dots = {}
      for _, e in ipairs(dock.members) do
        if e.valid then
          rec.dots[#rec.dots + 1] = { from = { x = e.position.x, y = e.position.y }, render = rendering.draw_sprite({
            sprite = "utility/light_small", surface = platform, target = e.position, tint = tinted(0.9),
            x_scale = 0.5, y_scale = 0.5, render_layer = "light-effect" }) }
        end
      end
      local k = (C.picture[h.size] or 304) / 32 * (C.rock_scale[h.size] or 0.5) / 4
      rec.glow = rendering.draw_sprite({ sprite = "utility/light_medium", surface = platform, target = h.position,
        tint = tinted(0), x_scale = k, y_scale = k, render_layer = "light-effect" })
    end
  end
  -- its warning from now on, not only once it is let go (user, 2026-12-15): the marks and the numbers
  -- of the strike to come, which takes them over (SL.let_fall)
  rec.warn = { kind = "kinetic", weapon = "slinger", ammo = shot, variant = SL.variant_of(h.asteroid), asteroid = h.asteroid,
    position = { x = target.x, y = target.y }, aimed = true, mode = "single", impact_tick = game.tick + flow + C.flight }
  FX.kinetic_incoming(rec.warn, surface, force)
  local st = storage.slinger
  st.infusions = st.infusions or {}
  table.insert(st.infusions, rec)
  return told
end

function SL.infuse_tick(tick)
  local st = storage.slinger
  local list = st.infusions
  for i = #list, 1, -1 do
    local rec = list[i]
    local h = rec.h
    local dock = rec.test and rec.test.dock or dock_holding(rec.si, h)
    local force = game.forces[rec.force]
    local surface = game.surfaces[rec.surface_index]
    local alive = force and surface and dock and (rec.test or powered(dock))
    if not alive or tick >= rec.finish then
      for _, d in ipairs(rec.dots or {}) do kill(d.render) end
      kill(rec.glow)
      table.remove(list, i)
      h.infusing = nil
      if alive then
        SL.let_fall(rec.test or { si = rec.si, held = h, dock = dock }, force, rec.by, surface, rec.target, rec.shot, true, rec.warn)
      else
        if rec.warn then FX.warning_clear(rec.warn) end
        local p = rec.by and game.get_player(rec.by)
        local msg = { "iosys-msg.slinger-infuse-lost", "[entity=" .. h.asteroid .. "]", { "entity-name." .. h.asteroid } }
        if p and p.connected then p.print(msg, { skip = defines.print_skip.never }) elseif force then force.print(msg) end
      end
    else
      if rec.warn then FX.warning_tick(rec.warn, tick) end
      -- (the lights run from each grappler to it, again and again; the glow on it grows)
      local u = ((tick - rec.start) % CT.dot_ticks) / CT.dot_ticks
      for _, d in ipairs(rec.dots or {}) do
        if d.render and d.render.valid then
          d.render.target = { x = d.from.x + (h.position.x - d.from.x) * u, y = d.from.y + (h.position.y - d.from.y) * u }
        end
      end
      if rec.glow and rec.glow.valid then rec.glow.color = tinted(0.7 * (tick - rec.start) / (rec.finish - rec.start)) end
    end
  end
end

-- One of held_over's let go to fall at target (by: the player who fired it or whose order it was, or
-- nil). Returns what to tell them.
-- (warn: the warning drawn while the catalyst flowed in, kept as the strike's own)
function SL.let_fall(pick, force, by, surface, target, shot, catalyst, warn)
  local a = S.AMMO[shot]
  local h = pick.held
  -- (a test grappler's stays: it holds it again at once)
  if not pick.dock.test then
    pick.dock.held = nil
    local st = storage.slinger
    local mine = st.held[pick.si] or {}
    for i = #mine, 1, -1 do if mine[i] == h then table.remove(mine, i) end end
    if not mine[1] then st.held[pick.si] = nil end
    start_drop(pick.si, pick.dock, h, game.tick, nil, by)
    SL.weigh(pick.si)
    SL.paint(pick.si)
  else
    -- (a test grappler lets nothing go: its arms' sound there and then)
    hear(by, pick.si, "retract")
  end
  local strike = {
    kind = "kinetic",
    weapon = "slinger",
    ammo = shot,
    ammo_mult = 1,
    quality = "normal",
    asteroid = h.asteroid,
    variant = SL.variant_of(h.asteroid), -- (its kind's damage: S.SLINGER_VARIANTS)
    look = h.look or SL.pick_look(h.asteroid),
    surface_index = surface.index,
    position = { x = target.x, y = target.y },
    force_index = force.index,
    player_index = by,
    from_surface = pick.si,
    aimed = true,
    mode = "single",
    fire_tick = game.tick,
    impact_tick = game.tick + C.flight,
    catalyst = catalyst or nil, -- (the catalyst was put in: SL.infuse)
  }
  -- (a reservoir to come: its ground made by the time it lands, scripts/reservoir.lua)
  if catalyst or U.surface_planet(surface) == C.ice.planet then
    local cfg = C.reservoir[a.asteroid] or C.reservoir
    surface.request_to_generate_chunks(target, math.ceil((cfg.radius + cfg.rough) / 32) + 1)
  end
  if warn and warn.renders then
    strike.renders, strike.counting = warn.renders, warn.counting
    warn.renders = nil
  else
    FX.kinetic_incoming(strike, surface, force)
  end
  D.add("strikes", strike)
  return { "iosys-msg.slinger-fired", "[entity=" .. h.asteroid .. "]", { "entity-name." .. h.asteroid },
    tostring(math.floor(C.flight / 60 + 0.5)) }
end

------------------------------------------------------------------------------------------------
-- Waiting in the queue (user, 2026-12-15): a single shot with none held of the size (and kind)
-- chosen becomes an order of one target (scripts/targeting.lua), where the player's orders may wait.
-- It falls once a dock over the planet holds one that fits -- the order given first takes it. A
-- huge one is not looked at again (confirmed when it was ordered). No time is told: catching is chance.
------------------------------------------------------------------------------------------------
function SD.init_order(order, player, force, shot)
  order.ammo = shot
  local st = player and storage.players and storage.players[player.index]
  local size = shot_size(shot)
  -- (the kind chosen is one held, which falls at once: what waits is for any kind -- nil -- but for
  -- one let go in that very moment; kept for an order from elsewhere naming a kind)
  order.kind = st and chosen_kind(st, force, order.planet, size) or nil
  -- (what it shows in the queue: the asteroid waited for, any: none)
  order.asteroid = order.kind and name_of(size, order.kind) or nil
  -- (with the catalyst, as the designator's button was when it was ordered)
  order.catalyst = wants_catalyst(st, force, size, order.planet) or nil
end

-- (nothing held over the planet: none of its orders is looked at)
function SD.asleep(force, planet) return held_over(force, planet)[1] == nil end

function SD.fire(order, target)
  local force = game.forces[order.force_index]
  local surface = game.surfaces[order.surface_index]
  local a = S.AMMO[order.ammo]
  if not (force and surface and a) then return false, "no-asteroid" end
  local list, short = picks(force, order.planet, a.asteroid, order.kind, order.catalyst)
  if short then return false, short == "slinger-no-catalyst" and "no-catalyst" or "no-oxide" end
  local pick = list[1]
  if not pick then return false, "no-asteroid" end
  order.fell = pick.held.asteroid
  local msg
  if order.catalyst then
    msg = SL.infuse(pick, force, order.player_index, surface, target, order.ammo)
  else
    msg = SL.let_fall(pick, force, order.player_index, surface, target, order.ammo)
  end
  -- (told as when it is fired at once, to who ordered it)
  local p = order.player_index and game.get_player(order.player_index)
  if p and p.connected and U.player_setting(p, "iosys-chat-report", true) then
    p.print(msg, { skip = defines.print_skip.never })
  end
  return true
end

function SD.tag_icon(order)
  return { type = "entity", name = order.fell or order.asteroid or "medium-metallic-asteroid" }
end

function SD.queue_icon(order)
  local name = order.asteroid
  return name and ("[entity=" .. name .. "]") or SD.ICON[order.ammo] or "",
    { "", SD.size_name(order.ammo), " · ", SL.kind_text(order.kind, name),
      order.catalyst and { "", " · ", { "iosys-gui.slinger-catalyst-tag" } } or "" }
end

------------------------------------------------------------------------------------------------
-- The asteroid left in the ground where it lands (S.SLINGER.left, prototypes/slinger_left.lua)
------------------------------------------------------------------------------------------------
-- storage.slinger.left = { [registration number of the asteroid left] = { crater = the id of the crater it
--   lies in (scripts/crater.lua) or nil } }
-- Nothing runs while it lies there: the game tells when it is gone (mined, broken, drowned).

-- The strike's asteroid left at pos, looking as it fell; in a crater made for it too (crater).
-- Not left where something is in its way (water under a small one, one left before and not broken).
-- Returns it, or nil. (forced: over a liquid, where nothing can be placed)
function SL.leave(surface, pos, strike, forced, crater)
  local name = strike and strike.asteroid
  if not (name and surface and surface.valid and storage.slinger) then return nil end
  local proto = S.ASTEROID_LEFT .. name
  local e
  if prototypes.entity[proto] and (forced or surface.can_place_entity({ name = proto, position = pos })) then
    e = surface.create_entity({ name = proto, position = pos, force = "neutral" })
  end
  local rec = {}
  if e then pcall(function() e.graphics_variation = strike.look or 1 end) end -- (another mod's: its one picture)
  if crater then rec.crater = CRT.make(surface, pos, size_of(name), e, strike) end
  if not e then return nil end
  local st = storage.slinger
  st.left = st.left or {}
  st.left[script.register_on_object_destroyed(e)] = rec
  return e
end

-- One left on solid ground, in its crater (scripts/reservoir.lua: nothing to fill there).
function SL.leave_crater(surface, pos, strike) return SL.leave(surface, pos, strike, false, true) end

-- Asteroids left before they had craters of our own (saves made till 2026-12-30): one each, cold.
function SL.missing_craters()
  CRT.settle()
  local st = storage.slinger
  if not st then return end
  local names = {}
  for name in pairs(prototypes.get_entity_filtered({ { filter = "type", type = "simple-entity" } })) do
    if S.is_left(name) then names[#names + 1] = name end
  end
  if not names[1] then return end
  st.left = st.left or {}
  for _, surface in pairs(game.surfaces) do
    for _, e in pairs(surface.find_entities_filtered({ type = "simple-entity", name = names })) do
      local n = script.register_on_object_destroyed(e) -- (the same number as before)
      local rec = st.left[n] or {}
      st.left[n] = rec
      rec.mark, rec.under = nil, nil
      if not rec.crater and not U.is_liquid(surface, e.position) then
        rec.crater = CRT.make(surface, e.position, size_of(S.left_asteroid(e.name)), e)
      end
    end
  end
end

-- Whether an asteroid left lies within r tiles of pos (in the ground or under a liquid).
local function left_near(surface, pos, r)
  for _, e in pairs(surface.find_entities_filtered({ type = "simple-entity", position = pos, radius = r })) do
    if e.valid and S.is_left(e.name) then return true end
  end
  return false
end

-- The asteroid of a strike left where it landed, by the ground under its body (strike.ground, read as
-- it landed: scripts/kinetic.lua; user, 2026-12-15): on land as it stands in its crater; all of it over
-- deep liquid, none -- it sinks out of reach; over liquid with shallows in it, or its middle over a
-- liquid, standing in the ground with no crater. None where another lies already.
function SL.leave_strike(strike)
  local surface = game.surfaces[strike.surface_index]
  if not (surface and surface.valid) then return nil end
  local pos, ground = strike.position, strike.ground or "land"
  local r = S.SLINGER.left.body[size_of(strike.asteroid)] or 1
  if ground == "land" and not U.is_liquid(surface, pos) then return SL.leave(surface, pos, strike, false, true) end
  if ground == "deep" or left_near(surface, pos, r) then return nil end
  return SL.leave(surface, pos, strike, true)
end

-- An asteroid left is gone (on_object_destroyed): its crater goes in its time.
function SL.left_gone(registration)
  local st = storage.slinger
  local rec = st and st.left and st.left[registration]
  if not rec then return end
  st.left[registration] = nil
  if rec.crater then CRT.asteroid_gone(rec.crater) end
end

------------------------------------------------------------------------------------------------
-- Reach drawn (user, 2026-12-07): the squares of the grapplers, by quality and over empty space
-- only (as the game's asteroid collector), to that player alone. Holding a grappler (or its ghost):
-- those of every grappler on the surface; pointing at one: its own. Drawn again only when what is
-- held or pointed at changes, or the surface's grapplers do (SL.refresh). The game draws only the
-- normal quality square under the cursor while placing one (prototypes/slinger.lua).
-- storage.slinger.reach_views = { [player index] = { si, key, renders = { render, ... } } }
------------------------------------------------------------------------------------------------
-- (pure, for the tests) The empty tiles of a set as rectangles: rows of runs, a run going on down
-- while the next row has the same one. tiles: { [x] = { [y] = true } } -> { { x1, y1, x2, y2 }, ... }
-- (x2, y2 the tiles past the end)
function SL.tile_rects(tiles)
  local rows, ys = {}, {}
  for x, col in pairs(tiles) do
    for y in pairs(col) do
      if not rows[y] then rows[y] = {}; ys[#ys + 1] = y end
      rows[y][#rows[y] + 1] = x
    end
  end
  table.sort(ys)
  local out, open = {}, {}
  local last_y
  for _, y in ipairs(ys) do
    local xs = rows[y]
    table.sort(xs)
    local runs = {}
    local i = 1
    while i <= #xs do
      local j = i
      while xs[j + 1] == xs[j] + 1 do j = j + 1 end
      runs[xs[i] .. ":" .. (xs[j] + 1)] = { xs[i], xs[j] + 1 }
      i = j + 1
    end
    local next_open = {}
    for k, r in pairs(runs) do
      local o = open[k]
      if o and last_y == y - 1 then o[4] = y + 1; next_open[k] = o
      else
        o = { r[1], y, r[2], y + 1 }; out[#out + 1] = o; next_open[k] = o
      end
    end
    open, last_y = next_open, y
  end
  return out
end

local function forget_view(view)
  for _, r in ipairs(view.renders or {}) do if r.valid then r.destroy() end end
end

-- Whether the player holds a grappler (an item that places one, or its ghost).
local function holds_grappler(player)
  local stack = player.cursor_stack
  if stack and stack.valid_for_read then
    local place = stack.prototype.place_result
    return place ~= nil and S.is_grappler(place.name)
  end
  local ghost = player.cursor_ghost
  if ghost and ghost.name then
    local item = ghost.name
    if type(item) == "string" then item = prototypes.item[item] end
    local place = item and item.place_result
    return place ~= nil and S.is_grappler(place.name)
  end
  return false
end

-- The grapplers whose reach the player should see now, and a key naming them (nil: none).
local function wanted(player)
  local st = storage.slinger
  local surface = player.surface
  if not (surface and surface.platform) then return nil end
  local list = {}
  if holds_grappler(player) then
    for _, e in pairs(st.grapplers) do if e.valid and e.surface == surface then list[#list + 1] = e end end
    for _, t in pairs(st.tests) do if t.entity and t.entity.valid and t.entity.surface == surface then list[#list + 1] = t.entity end end
  else
    local e = player.selected
    if e and e.valid and S.is_grappler(e.name) then list[1] = e end
  end
  if not list[1] then return nil end
  local units = {}
  for i, e in ipairs(list) do units[i] = e.unit_number end
  table.sort(units)
  return list, surface.index .. "/" .. table.concat(units, ",")
end

local function draw_view(player, list)
  local surface = player.surface
  -- (the tiles under the grapplers left out: their front rows stand out over space)
  local tiles, under = {}, {}
  local function cover(e)
    if not (e and e.valid and e.surface == surface) then return end
    local bb = e.bounding_box
    for x = math.floor(bb.left_top.x), math.ceil(bb.right_bottom.x) - 1 do
      under[x] = under[x] or {}
      for y = math.floor(bb.left_top.y), math.ceil(bb.right_bottom.y) - 1 do under[x][y] = true end
    end
  end
  local st = storage.slinger
  for _, e in pairs(st.grapplers) do cover(e) end
  for _, t in pairs(st.tests) do cover(t.entity) end
  for _, e in ipairs(list) do
    local b = SL.reach_box(e.position, e.direction, e.name == S.INF_GRAPPLER and 0 or e.quality.level)
    for x = math.floor(b[1] + 0.5), math.floor(b[3] + 0.5) - 1 do
      for y = math.floor(b[2] + 0.5), math.floor(b[4] + 0.5) - 1 do
        if not ((tiles[x] and tiles[x][y]) or (under[x] and under[x][y])) then
          local t = surface.get_tile(x, y)
          if t and t.valid and t.collides_with("empty_space") then
            tiles[x] = tiles[x] or {}
            tiles[x][y] = true
          end
        end
      end
    end
  end
  local renders = {}
  -- one grappler pointed at, Alt mode off: its dock's square for this player (its marks show in Alt mode)
  local one = list[2] == nil and player.selected == list[1] and list[1]
  local dock = one and not player.game_view_settings.show_entity_info and SL.dock_of(one)
  if dock and dock.box and not dock.test then
    for _, m in ipairs(dock_marks(surface, dock, false, player)) do renders[#renders + 1] = m end
  end
  for _, r in ipairs(SL.tile_rects(tiles)) do
    renders[#renders + 1] = rendering.draw_rectangle({
      color = C.reach_color, filled = true, left_top = { r[1], r[2] }, right_bottom = { r[3], r[4] },
      surface = surface, players = { player }, draw_on_ground = true,
    })
  end
  return renders
end

-- What the player holds or points at changed (or their surface): their squares drawn again if
-- they show other grapplers now. force: drawn again even so (the grapplers changed).
function SL.reach_view(player, force)
  local st = storage.slinger
  if not (st and player and player.valid) then return end
  st.reach_views = st.reach_views or {}
  local view = st.reach_views[player.index]
  local list, key = wanted(player)
  if view and view.key == key and not force then return end
  if view then forget_view(view); st.reach_views[player.index] = nil end
  if list then
    st.reach_views[player.index] = { si = player.surface.index, key = key, renders = draw_view(player, list) }
  end
end

-- The grapplers of a surface changed: the squares of those looking at it drawn again.
function SL.reach_redraw(si)
  local st = storage.slinger
  if not (st and st.reach_views) then return end
  for pi, view in pairs(st.reach_views) do
    local player = game.get_player(pi)
    if not (player and player.valid) then forget_view(view); st.reach_views[pi] = nil
    elseif view.si == si then SL.reach_view(player, true) end
  end
end

function SL.forget_player(pi)
  local st = storage.slinger
  local view = st and st.reach_views and st.reach_views[pi]
  if view then forget_view(view); st.reach_views[pi] = nil end
end

return SL
