-- Strike orders: planning targets, the per-planet queue, firing and cancelling.
-- What differs between weapons comes from their definitions (scripts/weapons.lua).
local S = require("shared")
local U = require("scripts.util")
local W = require("scripts.weapons")
-- loaded for the parts of the weapon definitions they add
require("scripts.kinetic")
require("scripts.thunder")

local O = {}

function O.init()
  storage.queues = storage.queues or {}
  storage.next_order_id = storage.next_order_id or 1
  storage.tags = storage.tags or {}
end

local function queue_of(force_index, planet)
  storage.queues[force_index] = storage.queues[force_index] or {}
  storage.queues[force_index][planet] = storage.queues[force_index][planet] or {}
  return storage.queues[force_index][planet]
end

function O.orders(force_index, planet)
  local q = storage.queues[force_index]
  return (q and q[planet]) or {}
end

------------------------------------------------------------------------------------------------
-- Weapon parameters
------------------------------------------------------------------------------------------------
function O.spacing(weapon, ammo, density)
  local t = W.get(weapon).params(ammo)
  return (t.spacings and t.spacings[density or "normal"]) or t.spacing
end

-- Same small offset for the same spot every time, so the preview matches the strike.
local function jitter(x, y, k)
  local v = math.sin(x * 12.9898 + y * 78.233 + k * 37.719) * 43758.5453
  return (v - math.floor(v)) * 2 - 1
end

function O.radius(weapon, ammo)
  return W.get(weapon).radius(ammo)
end

function O.ready_count(force, planet, weapon, ammo, quality)
  return W.get(weapon).ready_count(force, planet, ammo, quality)
end

------------------------------------------------------------------------------------------------
-- Area planning
------------------------------------------------------------------------------------------------
-- The area with its centre and size; max_side (optional) cuts it down to at most that many tiles a
-- side around its centre (orders from other mods through the remote interface).
local function clamp_area(area, max_side)
  local lt, rb = area.left_top, area.right_bottom
  local w, h = rb.x - lt.x, rb.y - lt.y
  local cx, cy = (lt.x + rb.x) / 2, (lt.y + rb.y) / 2
  if max_side then w, h = math.min(w, max_side), math.min(h, max_side) end
  return { left_top = { x = cx - w / 2, y = cy - h / 2 }, right_bottom = { x = cx + w / 2, y = cy + h / 2 } }, cx, cy, w, h
end

function O.clamp_area(area, max_side) return (clamp_area(area, max_side)) end

-- Entity searches of the preview are kept while the player drags: a search covers the area plus a
-- margin (a quarter of its size, at least 32 tiles), and is used again while the area stays inside
-- it (for up to 2 seconds).
local SCAN_MARGIN = 32
local SCAN_TTL = 120
local function scan(cache, key, surface, area, fn)
  local lt, rb = area.left_top, area.right_bottom
  if not cache then return fn(area) end
  local c = cache[key]
  if c and c.surface == surface.index and game.tick - c.tick < SCAN_TTL
    and lt.x >= c.lt.x and lt.y >= c.lt.y and rb.x <= c.rb.x and rb.y <= c.rb.y then
    return c.data
  end
  local mx = math.max(SCAN_MARGIN, (rb.x - lt.x) / 4)
  local my = math.max(SCAN_MARGIN, (rb.y - lt.y) / 4)
  local big = {
    left_top = { x = lt.x - mx, y = lt.y - my },
    right_bottom = { x = rb.x + mx, y = rb.y + my },
  }
  local data = fn(big)
  cache[key] = { surface = surface.index, tick = game.tick, lt = big.left_top, rb = big.right_bottom, data = data }
  return data
end

-- Positions of the force's enemies in the area.
local function enemy_positions(surface, force, area)
  local out = {}
  for _, e in pairs(surface.find_entities_filtered({ area = area, type = S.HOSTILE_TYPES })) do
    if e.valid and force.is_enemy(e.force) then out[#out + 1] = e.position end
  end
  return out
end

-- Whether a target would hit one of our own entities (one with health, whose position is within r).
-- Each chunk is first asked once whether any of our entities are near it at all (kept while the
-- player drags), so targets far from our buildings cost almost nothing however large the base is;
-- only targets near our entities look closer.
local function own_checker(surface, force, r, cache)
  local chunks
  if cache then
    local c = cache.own_chunks
    if not (c and c.surface == surface.index and c.r == r and game.tick - c.tick < SCAN_TTL) then
      c = { surface = surface.index, r = r, tick = game.tick, has = {} }
      cache.own_chunks = c
    end
    chunks = c.has
  else
    chunks = {}
  end
  return function(t)
    local cx, cy = math.floor(t.x / 32), math.floor(t.y / 32)
    local k = cx .. ":" .. cy
    local has = chunks[k]
    if has == nil then
      has = surface.count_entities_filtered({
        area = { { cx * 32 - r, cy * 32 - r }, { cx * 32 + 32 + r, cy * 32 + 32 + r } },
        force = force, limit = 1,
      }) > 0
      chunks[k] = has
    end
    if not has then return false end
    for _, e in pairs(surface.find_entities_filtered({ position = t, radius = r, force = force })) do
      -- (the gazer's hidden radar on each chunk it lights is ours, but nothing to spare)
      if e.valid and e.is_entity_with_health and e.name ~= S.GAZER_MARKER and U.distance(e.position, t) <= r then return true end
    end
    return false
  end
end

-- The same check for other modules: a function that says whether a position is within r of one
-- of the force's own entities.
function O.own_checker(surface, force, r) return own_checker(surface, force, r) end

-- Number of grid cells an area order would have (before leaving any out).
function O.cell_count(area, weapon, ammo, density)
  local spacing = O.spacing(weapon, ammo, density)
  local _, _, _, w, h = clamp_area(area)
  return math.max(1, math.ceil(w / spacing)) * math.max(1, math.ceil(h / spacing))
end

-- Most grid cells one area order may have (a map setting could turn the limit off before 2.0.0).
function O.max_cells()
  return S.MAX_GRID_CELLS
end

-- The grid cells of an area order that has too many of them, and the most it may have.
function O.too_large(area, weapon, ammo, density)
  local limit = O.max_cells()
  if not limit then return nil end
  local cells = O.cell_count(area, weapon, ammo, density)
  if cells > limit then return cells, limit end
  return nil
end

-- mode: "enemy" (enemies only, where the force sees now) or "full".
-- In enemy-only strikes, own buildings are left out (after the target analysis research).
-- opts.exact: no jitter, targets keep their grid cell (.i, .j) and opts.grid gets the cell size (preview);
-- opts.cache: keep entity searches between preview updates.
-- opts.seen: chunks counted as seen ({ [cx * 1048576 + cy] = true }: just lit by L.U.M.E.N., G.light_strike).
-- Returns targets, skipped_own, skipped_void, hidden (cells left out because they are not seen now).
function O.plan(force, surface, area, weapon, ammo, mode, density, opts)
  opts = opts or {}
  local spacing = O.spacing(weapon, ammo, density)
  local radius = O.radius(weapon, ammo)
  local a, cx, cy, w, h = clamp_area(area, opts.max_side)
  local nx, ny = math.max(1, math.ceil(w / spacing)), math.max(1, math.ceil(h / spacing))
  local cw, ch = w / nx, h / ny
  local lt = a.left_top

  -- enemies binned into cells
  local bins = {}
  if mode == "enemy" then
    local rb = a.right_bottom
    for _, p in pairs(scan(opts.cache, "enemy", surface, a, function(big) return enemy_positions(surface, force, big) end)) do
      if p.x >= lt.x and p.y >= lt.y and p.x <= rb.x and p.y <= rb.y then
        local i = math.min(nx - 1, math.max(0, math.floor((p.x - lt.x) / cw)))
        local j = math.min(ny - 1, math.max(0, math.floor((p.y - lt.y) / ch)))
        bins[i * ny + j] = true
      end
    end
  end

  -- What each chunk is, asked once per chunk.
  --   whole-area strikes: "void" (not generated yet: left out) or "land" (struck)
  --   enemy-only strikes: "seen" (the force sees it now: the cells with enemies are struck) or
  --   "hidden" (not seen now: left out, the force does not know where enemies are)
  local chunk_kind = {}
  local function kind_of(c)
    local cx, cy = math.floor(c.x / 32), math.floor(c.y / 32)
    local k = cx * 1048576 + cy -- chunk coordinates stay well within ±2^19
    local v = chunk_kind[k]
    if not v then
      local chunk = { x = cx, y = cy }
      if mode == "enemy" then
        v = ((opts.seen and opts.seen[k]) or (surface.is_chunk_generated(chunk) and force.is_chunk_visible(surface, chunk))) and "seen" or "hidden"
      else
        v = surface.is_chunk_generated(chunk) and "land" or "void"
      end
      chunk_kind[k] = v
    end
    return v
  end

  -- own buildings are left out only in enemy-only strikes (after the Orbital target analysis research)
  local own = (mode == "enemy" and U.researched(force, S.TECH_AREA)) and own_checker(surface, force, radius, opts.cache) or function() return false end
  local targets, skipped_own, skipped_void, hidden = {}, 0, 0, 0
  for i = 0, nx - 1 do
    for j = 0, ny - 1 do
      local c = { x = lt.x + (i + 0.5) * cw, y = lt.y + (j + 0.5) * ch }
      local kind = kind_of(c)
      local t
      if kind == "void" then
        skipped_void = skipped_void + 1
      elseif kind == "hidden" then
        hidden = hidden + 1
      elseif kind == "seen" then
        -- the centre of every cell that holds an enemy
        if bins[i * ny + j] then t = c end
      else
        t = c
      end
      if t then
        -- shift each point a little so area strikes do not land on a perfect grid
        if not opts.exact then
          local jx, jy = math.floor(c.x * 4 + 0.5), math.floor(c.y * 4 + 0.5)
          local J = W.get(weapon).jitter or 0.15
          t = { x = t.x + jitter(jx, jy, 1) * J * cw, y = t.y + jitter(jx, jy, 2) * J * ch }
        end
        t.i, t.j = i, j
        if own(t) then skipped_own = skipped_own + 1 else targets[#targets + 1] = t end
      end
    end
  end
  -- The order the weapon fires them in (the preview, opts.exact, keeps a fixed order so its circles
  -- stay put between updates)
  W.get(weapon).order_targets(targets, opts, w, h, ny)
  if opts.exact then
    -- the preview keeps the grid cell of each target, to draw the outline faster (U.edge_segments)
    for _, t in pairs(targets) do t.k = nil end
    opts.grid = { cw = cw, ch = ch }
  else
    for _, t in pairs(targets) do t.i, t.j, t.k = nil, nil, nil end
  end
  return targets, skipped_own, skipped_void, hidden
end

------------------------------------------------------------------------------------------------
-- Alerts and map tags
------------------------------------------------------------------------------------------------
local function alert(order)
  if order.quiet then return end -- (the gazer's automatic strikes: a shot every moment)
  local def = W.get(order.weapon)
  local surface = game.surfaces[order.surface_index]
  local force = game.forces[order.force_index]
  if not (surface and force) then return end
  local pos = order.center
  for _, p in pairs(force.players) do
    -- each player chooses whose orders to hear of: everyone's, their own, the others', or none
    local from = U.player_setting(p, "iosys-chat-incoming-from", "others")
    local mine = order.player_index == p.index
    local wanted = from == "all" or (from == "mine" and mine) or (from == "others" and not mine)
    if p.connected and p.surface == surface and wanted then
      p.print({ "iosys-msg.incoming", def.alert_name(order), U.gps(pos, surface) }, { skip = defines.print_skip.never })
    end
  end
  local ok, tag = pcall(force.add_chart_tag, surface, {
    position = pos,
    text = "",
    icon = def.tag_icon(order),
  })
  if ok and tag then storage.tags[order.id] = { tag = tag, until_tick = game.tick + 600 } end
end

local function extend_tag(order_id, tick)
  local t = storage.tags[order_id]
  if t then t.until_tick = math.max(t.until_tick, tick + 60) end
end

function O.cleanup_tags()
  local now = game.tick
  for id, t in pairs(storage.tags) do
    if now > t.until_tick then
      if t.tag and t.tag.valid then t.tag.destroy() end
      storage.tags[id] = nil
    end
  end
end

------------------------------------------------------------------------------------------------
-- Firing
------------------------------------------------------------------------------------------------
-- Whether what a target was meant for is gone. Only targets that name it (target.want, from the
-- integrated strike: { entities } or { su (a demolisher) }) can be; the others never are.
function O.gone(target)
  local w = target.want
  if not w then return false end
  if w.su then return not (w.su.valid and (w.su.health or 1) > 0) end
  for _, e in ipairs(w.entities or {}) do
    if e.valid then return false end
  end
  return true
end

-- Fires as many of the order's remaining targets as possible right now.
-- (pass, wake_key: from the queue -- O.process_all -- so that the orders of one pass share what the
-- weapon counted; an order given just now has none)
function O.process(order, pass, wake_key)
  local def = W.get(order.weapon)
  local fired = 0
  local remaining = #order.targets - order.next + 1
  -- what the weapon counts once per pass (bombarders and their ammo), then keeps up to date shot by shot
  local ctx = def.context and def.context(order, pass, wake_key) or nil
  while order.next <= #order.targets do
    local target = order.targets[order.next]
    if target.want and O.gone(target) then
      -- (what it was meant for died while it waited: the shot is not fired)
      table.remove(order.targets, order.next)
      order.dropped = (order.dropped or 0) + 1
      remaining = remaining - 1
    else
      local ok, reason = def.fire(order, target, fired + 1, remaining, ctx)
      if not ok then
        order.status = reason
        break
      end
      if order.fired == 0 then alert(order) end
      order.fired = order.fired + 1
      order.next = order.next + 1
      fired = fired + 1
      extend_tag(order.id, game.tick + def.tag_ticks)
    end
  end
  if order.next > #order.targets then order.status = "done" end
  if fired > 0 and O.on_fired then O.on_fired(order) end
  if fired > 0 and def.after_salvo then def.after_salvo(order) end
  return fired
end

-- Whether the player who gave the order has paused their orders (queue tab). Orders without a
-- player (other mods) are never paused.
function O.paused(order)
  local pi = order.player_index
  local st = pi and storage.players and storage.players[pi]
  return st and st.queue_paused or false
end

function O.process_all()
  storage.queue_wake = storage.queue_wake or {}
  local tick = game.tick
  for force_index, planets in pairs(storage.queues) do
    local force = game.forces[force_index]
    if not force then storage.queues[force_index] = nil end -- (merged into another)
    for planet, orders in pairs(force and planets or {}) do
      local keep = {}
      -- weapons that look whether anything could fire before their orders are processed (once per
      -- planet and weapon; nil: not looked yet)
      local asleep = {}
      -- what the orders of this pass share (each weapon's context), and the key of what sleeps here
      local pass, wake_key = {}, force_index .. ":" .. planet
      for _, order in pairs(orders) do
        local def = W.get(order.weapon)
        if not game.surfaces[order.surface_index] then
          order.status = "done" -- (its planet's surface was deleted)
        elseif O.paused(order) then
          order.status = "paused"
        elseif def.asleep and force then
          if asleep[order.weapon] == nil then asleep[order.weapon] = def.asleep(force, planet, wake_key) end
          -- (asleep: no weapon could fire; order_asleep: none with what this order fires)
          if not asleep[order.weapon] then
            local sleeps, why
            if def.order_asleep then sleeps, why = def.order_asleep(order, wake_key, tick) end
            if not sleeps then
              O.process(order, pass, wake_key)
            elseif why then
              order.status = why
            end
          end
        else
          O.process(order, pass, wake_key)
        end
        if order.status ~= "done" then keep[#keep + 1] = order end
      end
      planets[planet] = keep
    end
  end
end

-- Whether orders that cannot all fire at once wait in the queue: after the strike queue research,
-- unless the player who gives the order turned it off.
function O.queue_allowed(force, player)
  if not U.researched(force, S.TECH_QUEUE) then return false end
  local st = player and storage.players and storage.players[player.index]
  return not (st and st.queue_off)
end

-- Cancels the orders a player gave that are still waiting (when they stop using the queue).
function O.cancel_player(force_index, player_index)
  for planet, orders in pairs(storage.queues[force_index] or {}) do
    local keep = {}
    for _, order in pairs(orders) do
      if order.player_index ~= player_index then keep[#keep + 1] = order end
    end
    storage.queues[force_index][planet] = keep
  end
end

-- Creates an order and fires what it can at once. Returns the order and the number fired.
-- Without the queue, the targets that could not fire are dropped (order.cancelled counts them).
-- no_queue: this order never waits, whatever the research and the player's choice (automatic strikes).
-- quiet: no chat alert and no map tag for it.
function O.create(force, player, surface, planet, weapon, ammo, quality, targets, mode, no_queue, quiet)
  local queue = queue_of(force.index, planet)
  local may_wait = not no_queue and O.queue_allowed(force, player)
  if #queue >= S.MAX_QUEUE and may_wait then
    if player then player.create_local_flying_text({ text = { "iosys-msg.queue-full", S.MAX_QUEUE }, create_at_cursor = true }) end
    return nil, 0, "queue-full"
  end
  if #targets == 0 then return nil, 0, "no-targets" end
  local def = W.get(weapon)
  if def.prepare_targets then def.prepare_targets(targets, mode, ammo) end
  local cx, cy, n = 0, 0, #targets
  for _, t in pairs(targets) do cx, cy = cx + t.x, cy + t.y end
  local order = {
    id = storage.next_order_id,
    force_index = force.index,
    planet = planet,
    surface_index = surface.index,
    player_index = player and player.index or nil,
    weapon = weapon,
    targets = targets,
    center = { x = cx / n, y = cy / n },
    next = 1,
    fired = 0,
    mode = mode,
    quiet = quiet or nil,
    created = game.tick,
    -- the platform shown in the player's targeting HUD camera fires first
    pref_surface = player and storage.players and storage.players[player.index] and storage.players[player.index].cam_surface or nil,
  }
  -- the weapon's own fields (the rod and its quality, the bolt kind)
  def.init_order(order, player, force, ammo, quality)
  storage.next_order_id = storage.next_order_id + 1
  local fired = 0
  -- (what it fires has nothing ready, as the queue found within the last second: it waits with the
  -- others for the same reason, the weapons are not looked at again)
  local sleeps, why
  if may_wait and def.order_asleep then sleeps, why = def.order_asleep(order, force.index .. ":" .. planet, game.tick) end
  if O.paused(order) and may_wait then
    -- the player paused their orders: everything waits in the queue, even with weapons ready
    order.status = "paused"
  elseif sleeps and why then
    order.status = why
  else
    fired = O.process(order)
  end
  if order.status ~= "done" then
    if may_wait then
      table.insert(queue, order)
    else
      order.cancelled = #order.targets - order.next + 1
    end
  end
  if O.on_ordered then O.on_ordered(order) end
  return order, fired
end

------------------------------------------------------------------------------------------------
-- Rough impact times for the queue: the weapons are walked through the queue in order, each
-- target taking the weapon that can fire it soonest (each weapon's eta_state / eta_next).
-- Returns { [order id] = { ticks to impact or false, ... } } (false: nothing can fire it with what
-- is there now).
------------------------------------------------------------------------------------------------
function O.estimate(force, planet)
  local now = game.tick
  local out = {}
  local states = {} -- per weapon, made when first needed
  for _, order in pairs(O.orders(force.index, planet)) do
    -- paused orders take no weapon (they get no times; the queue tab shows them as paused)
    if O.paused(order) then goto continue end
    local def = W.get(order.weapon)
    local list = {}
    for i = order.next, #order.targets do
      local state = states[order.weapon]
      if not state then state = def.eta_state(force, planet, now); states[order.weapon] = state end
      list[#list + 1] = def.eta_next(state, order, now)
    end
    out[order.id] = list
    ::continue::
  end
  return out
end

------------------------------------------------------------------------------------------------
-- Cancelling (only targets that have not been fired yet)
------------------------------------------------------------------------------------------------
function O.cancel(force, planet, area)
  local lt, rb = area.left_top, area.right_bottom
  local point = (rb.x - lt.x) < 1 and (rb.y - lt.y) < 1
  local px, py = (lt.x + rb.x) / 2, (lt.y + rb.y) / 2
  local removed = 0
  local orders = O.orders(force.index, planet)
  local keep = {}
  for _, order in pairs(orders) do
    local left = {}
    for i = order.next, #order.targets do
      local t = order.targets[i]
      local hit
      if point then hit = (t.x - px) ^ 2 + (t.y - py) ^ 2 <= 16
      else hit = t.x >= lt.x and t.x <= rb.x and t.y >= lt.y and t.y <= rb.y end
      if hit then removed = removed + 1 else left[#left + 1] = t end
    end
    local new_targets = {}
    for i = 1, order.next - 1 do new_targets[#new_targets + 1] = order.targets[i] end
    for _, t in pairs(left) do new_targets[#new_targets + 1] = t end
    order.targets = new_targets
    if order.next <= #order.targets then keep[#keep + 1] = order end
  end
  if storage.queues[force.index] then storage.queues[force.index][planet] = keep end
  return removed
end

function O.cancel_order(force_index, planet, id)
  local orders = O.orders(force_index, planet)
  for i, order in pairs(orders) do
    if order.id == id then table.remove(orders, i); return true end
  end
  return false
end

function O.cancel_planet(force_index, planet)
  if storage.queues[force_index] then storage.queues[force_index][planet] = {} end
end

return O
