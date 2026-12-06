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
--   held = { [surface index] = { { position, size, asteroid, force, render }, ... } },
--   settings = { [unit_number] = { on, min } },  (nil: on, from medium; see "Settings")
--   tests = { [unit_number] = { entity, asteroid, held } },  (test grapplers; see "Test buildings")
--   looks = { [unit_number] = { dir, lamp, state, lower = { render, ... } } },  (see "Its look")
-- }
-- (held: also texts, its Alt-mode lines over it)
local S = require("shared")
local U = require("scripts.util")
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
  local mid = C.wall + C.reach / 2
  -- (by quality level; one not listed takes the nearest below, as the game's other numbers here)
  local level, best = quality_level or 0, 0
  for l in pairs(C.reach_level) do if l <= level and l > best then best = l end end
  local half = C.reach / 2 * C.reach_level[best]
  local cx, cy = position.x + f[1] * mid, position.y + f[2] * mid
  return { cx - half, cy - half, cx + half, cy + half }
end

local function overlap(a, b) return a[1] < b[3] and b[1] < a[3] and a[2] < b[4] and b[2] < a[4] end

-- The docks the grapplers make. list: { { entity, box, dir }, ... }. empty_at(x, y): whether the
-- position is over empty space (nil: not asked). max_size: the largest size a dock may hold (nil: any;
-- the huge ones need their research). Returns { { center, size, side, members }, ... }.
-- (Pure, for the tests.)
function SL.find_docks(list, empty_at, max_size)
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
  local docks = {}
  for _, g in pairs(groups) do
    if #g >= C.need.medium.grapplers then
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
          for _, m in ipairs(g) do if overlap(m.box, shared) then members[#members + 1] = m.entity end end
          local size
          for _, s in ipairs(C.sizes) do
            local need = C.need[s]
            if side >= need.side and #members >= need.grapplers then size = s end
            if s == max_size then break end
          end
          if size and (not empty_at or empty_at(center.x, center.y)) then
            docks[#docks + 1] = { center = center, size = size, side = side, members = members, box = shared }
          end
        end
      end
    end
  end
  table.sort(docks, function(a, b) return a.center.y < b.center.y or (a.center.y == b.center.y and a.center.x < b.center.x) end)
  return docks
end

local function size_rank(size)
  for i, s in ipairs(C.sizes) do if s == size then return i end end
  return 0
end

local function kill(obj) if obj and obj.valid then obj.destroy() end end

-- The shared square of each dock drawn on the platform, with the largest size it holds (draft: so it
-- can be seen whether the grapplers make one).
local function mark_dock(surface, dock)
  dock.marks = {
    rendering.draw_rectangle({
      color = { 0.15, 0.45, 0.2, 0.25 }, width = 2, filled = false,
      left_top = { dock.box[1], dock.box[2] }, right_bottom = { dock.box[3], dock.box[4] },
      surface = surface, draw_on_ground = true,
    }),
    rendering.draw_text({
      text = { "iosys-gui.slinger-dock", { "iosys-gui.slinger-size-" .. dock.size }, #dock.members },
      color = { 0.6, 0.9, 0.6, 0.8 }, scale = 1.2, alignment = "center", vertical_alignment = "middle",
      target = { x = dock.center.x, y = dock.box[2] + 0.8 }, surface = surface,
    }),
  }
end

-- The largest size the force's docks hold: the huge ones once researched.
function SL.max_size(force)
  if force and U.researched(force, S.TECH_SLINGER_HUGE) then return "huge" end
  return "big"
end

local function forget_marks(dock) for _, m in pairs(dock.marks or {}) do kill(m) end end

local function drop_held(h)
  kill(h.render)
  for _, t in pairs(h.texts or {}) do kill(t) end
  h.texts = nil
end

local share -- (below, "Settings": every grappler of a dock given its first built's setting)
local test_docks -- (below, "Test buildings": the docks the test grapplers of a surface make)

-- The docks of a surface worked out again (a grappler built or removed; gone: one being removed).
-- Asteroids held stay where a dock still holds their size there; the others float away.
function SL.refresh(surface, gone)
  local st = storage.slinger
  local si = surface.index
  for _, dock in pairs(st.docks[si] or {}) do forget_marks(dock) end
  local list = {}
  for unit, e in pairs(st.grapplers) do
    if not e.valid then st.grapplers[unit] = nil
    elseif e.surface == surface and e ~= gone then
      list[#list + 1] = { entity = e, dir = e.direction, box = SL.reach_box(e.position, e.direction, e.quality.level) }
    end
  end
  local platform = surface.platform
  local docks = SL.find_docks(list, function(x, y)
    local t = surface.get_tile(math.floor(x), math.floor(y))
    return t and t.valid and t.collides_with("empty_space")
  end, SL.max_size(platform and platform.force))
  st.docks[si] = docks[1] and docks or nil
  for _, dock in ipairs(docks) do mark_dock(surface, dock); share(dock) end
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
      drop_held(h)
      local force = game.forces[h.force]
      if force then force.print({ "iosys-msg.slinger-lost", "[entity=" .. h.asteroid .. "]", { "iosys-gui.slinger-size-" .. h.size } }) end
    end
  end
  st.held[si] = keep[1] and keep or nil
  -- the test grapplers: each a dock by itself, after the others
  for _, dock in ipairs(test_docks(surface, gone)) do docks[#docks + 1] = dock end
  st.docks[si] = docks[1] and docks or nil
  SL.paint(si)
  if SL.on_changed then SL.on_changed(si) end
end

function SL.built(entity)
  if not (entity and entity.valid and S.is_grappler(entity.name)) then return end
  local st = storage.slinger
  if entity.name == S.INF_GRAPPLER then
    st.tests[entity.unit_number] = { entity = entity }
  else
    st.grapplers[entity.unit_number] = entity
  end
  SL.refresh(entity.surface)
end

function SL.removed(entity)
  if not (entity and entity.valid and S.is_grappler(entity.name)) then return end
  local st = storage.slinger
  if entity.name == S.INF_GRAPPLER then
    local t = st.tests[entity.unit_number]
    if t and t.held then drop_held(t.held) end
    st.tests[entity.unit_number] = nil
  else
    st.grapplers[entity.unit_number] = nil
    if st.settings then st.settings[entity.unit_number] = nil end
  end
  SL.forget_look(entity.unit_number)
  SL.refresh(entity.surface, entity)
end

-- Every grappler of the game found again (the mod added to a save, or a new version).
function SL.rescan()
  local st = storage.slinger
  st.grapplers = {}
  local tests = {}
  for _, surface in pairs(game.surfaces) do
    if surface.platform then
      for _, e in pairs(surface.find_entities_filtered({ name = S.GRAPPLER })) do st.grapplers[e.unit_number] = e end
      if prototypes.entity[S.INF_GRAPPLER] then
        for _, e in pairs(surface.find_entities_filtered({ name = S.INF_GRAPPLER })) do
          local old = st.tests[e.unit_number]
          tests[e.unit_number] = { entity = e, asteroid = old and old.asteroid, held = old and old.held }
        end
      end
    end
  end
  for unit, t in pairs(st.tests) do if not tests[unit] and t.held then drop_held(t.held) end end
  st.tests = tests
  for si in pairs(st.docks) do if not game.surfaces[si] then st.docks[si] = nil end end
  for si in pairs(st.held) do if not game.surfaces[si] then st.held[si] = nil end end
  for unit in pairs(st.settings or {}) do if not st.grapplers[unit] then st.settings[unit] = nil end end
  for _, surface in pairs(game.surfaces) do
    if surface.platform then SL.refresh(surface) end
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
end

------------------------------------------------------------------------------------------------
-- Settings (step 4): catching on or off and the smallest size caught, the same in every grappler
-- of a dock (scripts/slinger_gui.lua, copied and in blueprints by scripts/paste.lua). Kept by
-- grappler (storage.slinger.settings[unit], nil: the default); a dock takes its first built's
-- (the lowest unit number), so one built into a dock takes the dock's.
------------------------------------------------------------------------------------------------
local DEFAULT = { on = true, min = "medium" }

-- A setting given (from a window, a copy or a blueprint) made sound: { on, min }.
function SL.sound(s)
  s = type(s) == "table" and s or {}
  local min = DEFAULT.min
  for _, size in ipairs(C.sizes) do if s.min == size then min = size end end
  return { on = s.on ~= false, min = min }
end

function SL.setting(unit)
  local st = storage.slinger
  return SL.sound(st and st.settings and st.settings[unit])
end

local function put(unit, s)
  local st = storage.slinger
  st.settings = st.settings or {}
  st.settings[unit] = (s.on and s.min == DEFAULT.min) and nil or { on = s.on, min = s.min }
end

-- The dock a grappler is in, or nil.
function SL.dock_of(entity)
  local st = storage.slinger
  for _, dock in ipairs(st and st.docks[entity.surface_index] or {}) do
    for _, e in ipairs(dock.members) do if e == entity then return dock end end
  end
  return nil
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

-- Whether a dock catches now: switched on, and none of its grapplers stopped by its wires (the
-- game's enable condition).
function SL.catching(dock)
  local STOPPED = defines.entity_status.disabled_by_control_behavior
  if not SL.dock_setting(dock).on then return false end
  for _, e in ipairs(dock.members) do
    if e.valid and e.status == STOPPED then return false end
  end
  return true
end

-- Whether a dock holding up to size rank `can`, set to catch from `min` up, catches this size.
-- (Pure, for the tests.)
function SL.catches(size, can, min)
  local r = size_rank(size)
  return r > 0 and r <= can and r >= size_rank(min)
end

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

-- The game's spawn rate of each asteroid (that a dock holds) where the platform is: { [name] = p }.
local function rates_at(platform)
  local out = {}
  local loc = platform.space_location
  if loc then
    for _, d in pairs(loc.asteroid_spawn_definitions or {}) do
      if d.type == "entity" and size_of(d.asteroid) then out[d.asteroid] = (out[d.asteroid] or 0) + (d.probability or 0) end
    end
    return out
  end
  local c, dist = platform.space_connection, platform.distance
  if c and dist then
    for _, d in pairs(c.asteroid_spawn_definitions or {}) do
      if d.type == "entity" and size_of(d.asteroid) then
        out[d.asteroid] = (out[d.asteroid] or 0) + SL.point_rate(d.spawn_points, dist)
      end
    end
  end
  return out
end

local function powered(dock)
  for _, e in ipairs(dock.members) do
    if not (e.valid and e.energy > 0) then return false end
  end
  return true
end

-- An asteroid caught: held in the middle of the dock (only drawn).
local function hold(surface, dock, name, force)
  local h = { position = { x = dock.center.x, y = dock.center.y }, size = size_of(name), asteroid = name, force = force.index }
  h.render = rendering.draw_sprite({
    sprite = S.HELD_SPRITE .. name, target = h.position, surface = surface, render_layer = "object",
    orientation = math.random(),
  })
  dock.held = h
  local st = storage.slinger
  st.held[surface.index] = st.held[surface.index] or {}
  table.insert(st.held[surface.index], h)
  local name_of = surface.platform and surface.platform.name or surface.name
  force.print({ "iosys-msg.slinger-caught", "[entity=" .. name .. "]", { "iosys-gui.slinger-size-" .. h.size }, name_of })
  SL.paint(surface.index)
  if SL.on_changed then SL.on_changed(surface.index) end
end

------------------------------------------------------------------------------------------------
-- Its look (5단계 1-4): the status lamp of each grappler in its dock's state (the collector's colours,
-- S.SLINGER.look.lamp): holding an asteroid, ready to catch (power, switched on, no wire stopping it)
-- or not; the collector's two lower parts (prototypes/slinger.lua); and over each asteroid held, two
-- lines in Alt mode: ready, and which asteroid. Drawn again only when something changed: a grappler
-- built, removed or turned, a setting, an asteroid caught or dropped, and every roll (power, wires).
------------------------------------------------------------------------------------------------
local DIR_NAME = {
  [defines.direction.north] = "north", [defines.direction.east] = "east",
  [defines.direction.south] = "south", [defines.direction.west] = "west",
}

local function lamp_state(dock)
  if not dock then return "off" end
  if dock.held then return "holding" end
  if not dock.test and powered(dock) and SL.catching(dock) then return "ready" end
  return "off"
end

function SL.forget_look(unit)
  local st = storage.slinger
  local look = st and st.looks and st.looks[unit]
  if not look then return end
  kill(look.lamp)
  for _, r in pairs(look.lower or {}) do kill(r) end
  st.looks[unit] = nil
end

local function paint_one(e, state)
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
    look = { dir = dir, state = state, lower = {} }
    look.lamp = rendering.draw_sprite({
      sprite = S.GRAPPLER_LAMP .. dir, target = e, surface = e.surface, tint = color,
      render_layer = "higher-object-under",
    })
    if dir ~= "north" then
      look.lower[1] = rendering.draw_sprite({ sprite = S.GRAPPLER_LOWER .. "bottom-" .. dir, target = e,
        surface = e.surface, render_layer = "under-tiles" })
      look.lower[2] = rendering.draw_sprite({ sprite = S.GRAPPLER_LOWER .. "middle-" .. dir, target = e,
        surface = e.surface, render_layer = "lower-object" })
    end
    st.looks[e.unit_number] = look
  elseif look.state ~= state then
    look.lamp.color = color
    look.state = state
  end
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
  local of = {}
  for _, dock in ipairs(st.docks[si] or {}) do
    for _, e in ipairs(dock.members) do if e.valid then of[e.unit_number] = dock end end
    if dock.held then held_texts(surface, dock.held) end
  end
  for unit, e in pairs(st.grapplers) do
    if e.valid and e.surface_index == si then paint_one(e, lamp_state(of[unit])) end
  end
  for unit, t in pairs(st.tests) do
    local e = t.entity
    if e and e.valid and e.surface_index == si then paint_one(e, lamp_state(of[unit])) end
  end
end

-- Every S.SLINGER.roll_ticks: each empty dock with power, catching, rolls for an asteroid of the
-- sizes it holds and is set to catch.
function SL.tick()
  local st = storage.slinger
  if not (st and next(st.docks)) then return end
  for si, docks in pairs(st.docks) do
    local surface = game.surfaces[si]
    local platform = surface and surface.platform
    if platform and platform.valid then
      local rates
      for _, dock in ipairs(docks) do
        if not dock.held and not dock.test and powered(dock) and SL.catching(dock) then
          rates = rates or rates_at(platform)
          local total, can, min = 0, size_rank(dock.size), SL.dock_setting(dock).min
          for name, p in pairs(rates) do
            if SL.catches(size_of(name), can, min) then total = total + p end
          end
          local chance = math.min(C.max_chance, total * C.chance_mult)
          if total > 0 and math.random() < chance then
            local pick = math.random() * total
            for name, p in pairs(rates) do
              if SL.catches(size_of(name), can, min) then
                pick = pick - p
                if pick <= 0 then hold(surface, dock, name, platform.force); break end
              end
            end
          end
        end
      end
      SL.paint(si)
    end
  end
end

------------------------------------------------------------------------------------------------
-- Test buildings (map editor only; S.SLINGER_TEST)
-- The test grappler is a dock by itself (over the middle of its reach), always holding the asteroid
-- chosen in its window: the weapon drops it and leaves it held. Asked for the asteroids nothing
-- rolls: it needs no power and takes no settings. A suitable asteroid (S.SUITABLE) placed in the map
-- editor near a dock is caught there and then (the dock empty and holding its size; no roll, power or
-- settings asked).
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

-- What a test grappler holds: its choice, or the default, or the first there is (a mod gone).
function SL.test_asteroid(unit)
  local st = storage.slinger
  local t = st and st.tests[unit]
  local name = t and t.asteroid
  if name and size_of(name) then return name end
  if size_of(S.SLINGER_TEST.asteroid) then return S.SLINGER_TEST.asteroid end
  return SL.test_choices()[1]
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
      local name = SL.test_asteroid(unit)
      if name then
        local h = t.held
        if not (h and h.asteroid == name and h.render and h.render.valid
          and h.position.x == center.x and h.position.y == center.y) then
          if h then drop_held(h) end
          h = { position = center, size = size_of(name), asteroid = name, force = e.force.index, test = true }
          h.render = rendering.draw_sprite({
            sprite = S.HELD_SPRITE .. name, target = center, surface = surface, render_layer = "object",
            orientation = math.random(),
          })
          t.held = h
        end
        out[#out + 1] = { center = center, size = h.size, side = 0, members = { e }, box = box, held = h, test = true }
      end
    end
  end
  return out
end

-- A test grappler's asteroid chosen (its window, a copy or a blueprint).
function SL.set_test(entity, asteroid)
  if not (entity and entity.valid and entity.name == S.INF_GRAPPLER) then return end
  local t = storage.slinger.tests[entity.unit_number]
  if not t then return end
  if type(asteroid) == "string" and size_of(asteroid) then t.asteroid = asteroid end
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

-- A suitable asteroid placed: caught by the nearest dock that can, or taken away with a word why.
function SL.test_asteroid_placed(entity, player)
  if not (entity and entity.valid) then return end
  local name = entity.name:sub(#S.SUITABLE + 1)
  local surface, position = entity.surface, entity.position
  entity.destroy()
  local size = size_of(name)
  local platform = surface.platform
  local dock = size and platform and SL.test_dock(storage.slinger.docks[surface.index], position, size)
  if dock then
    hold(surface, dock, name, platform.force)
  else
    local msg = { "iosys-msg.slinger-test-no-dock", "[entity=" .. name .. "]" }
    if player then player.print(msg) elseif platform then platform.force.print(msg) end
  end
end

------------------------------------------------------------------------------------------------
-- The weapon (scripts/weapons.lua: kind "direct")
------------------------------------------------------------------------------------------------
-- The asteroids of a size held over a planet by the force: { { surface index, held, dock }, ... }.
local function held_over(force, planet, size)
  local out = {}
  local st = storage.slinger
  if not st then return out end
  for si, docks in pairs(st.docks) do
    local surface = game.surfaces[si]
    if surface and surface.platform and surface.platform.force == force and U.orbit_planet(surface) == planet then
      for _, dock in ipairs(docks) do
        local h = dock.held
        if h and (not size or h.size == size) then out[#out + 1] = { si = si, held = h, dock = dock } end
      end
    end
  end
  -- (the test grapplers' last: a real dock's asteroid is dropped first)
  local real, test = {}, {}
  for _, o in ipairs(out) do if o.dock.test then test[#test + 1] = o else real[#real + 1] = o end end
  for _, o in ipairs(test) do real[#real + 1] = o end
  return real
end
SL.held_over = held_over

local SD = require("scripts.weapons").get("slinger")

-- Choosing the size: the huge ones only once researched.
function SD.cycle_shot(st, force, dir, cycle)
  local n = (SL.max_size(force) == "huge") and #S.SLINGER_ORDER or #S.SLINGER_ORDER - 1
  st.slinger_size = cycle(math.min(st.slinger_size or 1, n), n, dir)
end

-- Whether the size chosen can be dropped over the planet now: nil, or what to tell the player.
function SD.can_fire(player, planet, shot)
  local a = S.AMMO[shot]
  if not a then return { "iosys-msg.slinger-none", "?" } end
  if not held_over(player.force, planet, a.asteroid)[1] then return { "iosys-msg.slinger-none", SD.size_name(shot) } end
  return nil
end

function SD.ready_count(force, planet, shot)
  local a = S.AMMO[shot]
  local list = held_over(force, planet, a and a.asteroid)
  -- (a test grappler holds it again as soon as it is dropped: endless)
  if list[1] and list[#list].dock.test then return S.INF_SHOTS end
  return #list
end

-- The HUD camera: the docks over the planet, ready when they hold the size chosen.
function SD.camera_key(st) return SD.shot(st) end
function SD.camera_add(force, planet, st, add)
  local size = S.AMMO[SD.shot(st)].asteroid
  local storage_sl = storage.slinger
  for si, docks in pairs(storage_sl and storage_sl.docks or {}) do
    local surface = game.surfaces[si]
    if surface and surface.platform and surface.platform.force == force and U.orbit_planet(surface) == planet then
      for _, dock in ipairs(docks) do
        local ready = dock.held ~= nil and dock.held.size == size
        for _, e in ipairs(dock.members) do
          if e.valid then add(e, ready, ready and 1 or 0) end
        end
      end
    end
  end
end

-- A player's single shot: the asteroid of the size chosen, from one of the docks over the planet,
-- falls where they clicked. Returns nil, or what to tell the player.
function SD.on_point(player, surface, planet, target, shot)
  local a = S.AMMO[shot]
  if not a then return nil end
  local list = held_over(player.force, planet, a.asteroid)
  if not list[1] then return { "iosys-msg.slinger-none", SD.size_name(shot) } end
  local pick = list[1]
  local h = pick.held
  -- (a test grappler's stays: it holds it again at once)
  if not pick.dock.test then
    pick.dock.held = nil
    local st = storage.slinger
    local mine = st.held[pick.si] or {}
    for i = #mine, 1, -1 do if mine[i] == h then table.remove(mine, i) end end
    if not mine[1] then st.held[pick.si] = nil end
    drop_held(h)
    SL.paint(pick.si)
  end
  local strike = {
    kind = "kinetic",
    weapon = "slinger",
    ammo = shot,
    ammo_mult = 1,
    quality = "normal",
    asteroid = h.asteroid,
    surface_index = surface.index,
    position = { x = target.x, y = target.y },
    force_index = player.force.index,
    player_index = player.index,
    from_surface = pick.si,
    aimed = true,
    mode = "single",
    fire_tick = game.tick,
    impact_tick = game.tick + C.flight,
  }
  -- (a reservoir to come: its ground made by the time it lands, scripts/reservoir.lua)
  if a.reservoir then
    surface.request_to_generate_chunks(target, math.ceil((C.reservoir.radius + C.reservoir.rough) / 32) + 1)
  end
  FX.kinetic_incoming(strike, surface, player.force)
  D.add("strikes", strike)
  return nil
end

------------------------------------------------------------------------------------------------
-- The rocks left where it lands
------------------------------------------------------------------------------------------------
-- (read once a session: reading the mod data copies all of it each time)
local rock_chunks
local function chunk_of(asteroid)
  if rock_chunks == nil then
    local m = prototypes.mod_data and prototypes.mod_data[S.MOD_DATA]
    rock_chunks = m and m.data and m.data.slinger_rocks or false
  end
  return rock_chunks and asteroid and rock_chunks[asteroid] or nil
end

-- The rocks of a layout (S.SLINGER.rocks.layouts): { { dx, dy, kind }, ... }, kind huge, big or sand.
-- random(m, n) as math.random.
function SL.rock_spots(layout, random)
  random = random or math.random
  local out = {}
  if layout.middle then out[1] = { 0, 0, "huge" } end
  local n = random(layout.min, layout.max)
  local turn = random() * 2 * math.pi
  for i = 1, n do
    -- (spread round: each its own share of the circle, a little off)
    local t = turn + (i - 1 + 0.6 * random()) / n * 2 * math.pi
    local d = layout.from + (layout.to - layout.from) * random()
    local kind = layout.huge_only and "huge" or (random() < 0.5 and "big" or "sand")
    out[#out + 1] = { d * math.cos(t), d * math.sin(t), kind }
  end
  return out
end

-- Rocks of the asteroid's material round pos, by the layout's name; spots taken (buildings, cliffs,
-- water) are tried again a little elsewhere, then left out. Returns how many were left.
function SL.leave_rocks(surface, pos, asteroid, layout_name)
  local chunk = chunk_of(asteroid)
  local layout = C.rocks.layouts[layout_name]
  if not (chunk and layout and surface and surface.valid) then return 0 end
  local left = 0
  for _, s in ipairs(SL.rock_spots(layout)) do
    local name = S.ASTEROID_ROCK .. s[3] .. "-" .. chunk
    if prototypes.entity[name] then
      local x, y = pos.x + s[1], pos.y + s[2]
      for try = 1, C.rocks.tries do
        if surface.can_place_entity({ name = name, position = { x, y } }) then
          if surface.create_entity({ name = name, position = { x, y }, force = "neutral" }) then left = left + 1 end
          break
        end
        x, y = x + math.random() * 4 - 2, y + math.random() * 4 - 2
      end
    end
  end
  return left
end

return SL
