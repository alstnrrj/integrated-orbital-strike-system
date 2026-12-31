-- C.H.E.L.I.O.S.: linked photon condensers.
--
-- Condensers, their bodies and replacing sites that stand exactly side by side (a whole side against a
-- whole side) are linked. A link works as one: one record keeps its leaves, its cheliophyll's
-- activity, its second sun and settings, its beam strength and its cannons (scripts/chelios.lua,
-- scripts/sun.lua); each condenser only does what the game does for each machine (its boxes, its
-- power). Each living condenser beside another living one of its link adds C.link_bonus to its own
-- beam strength (the neighbour bonus), and the link's leaves gather as much more light. From the second on, one can only be built against another (ghosts count as
-- neighbours, so a blueprint can be built in any order). When a platform's condensers fall apart
-- (one mined or destroyed between them), only the part with the most living condensers goes on (the
-- older one when equal); the others stop until they are joined again.
--
-- storage.links[id] = {
--   id, surface (index), born (tick), running (the part of its platform that works),
--   members = { [unit number] = "condenser" | "site" }, count,
--   live = { unit number ... } (its living condensers: not the test one, not a body), replacing (sites
--     where a body is being swapped: they keep the link's leaves),
--   activity (its cheliophyll's, one for all), cap (photons a second of its beam at the most),
--   floor (cannons by its condensers' qualities), leaf_cap (MW its condensers condense at the most),
--   cx, cy (its middle), span (tiles across its longer side),
--   leaves, leaf_at, leaf_power, chain (its leaves: scripts/chelios.lua),
-- }
-- storage.link_on[surface index] = the id of the running link there.
-- storage.link_dirty[surface index] = true: its links are worked out again (L.flush).
-- Each condenser record and each site has .link (the id); a condenser also .share (its part of the
-- link's light), .neighbours (living condensers beside it) and .stopped (true in a stopped link).
local S = require("shared")

local L = {}
local C = S.CHELIOS
local SIZE = C.condenser_half * 2
-- what a link's condensers share (the second sun's switches; set on one, copied to all)
L.SETTINGS = { "sun_switch", "sun_wires", "plant_on", "plant_boost", "plant_wires" }

function L.init()
  storage.links = storage.links or {}
  storage.link_on = storage.link_on or {}
  storage.link_dirty = storage.link_dirty or {}
  storage.link_seq = storage.link_seq or 0
end

function L.of(rec) return rec and rec.link and storage.links and storage.links[rec.link] or nil end

-- The running link of a platform (surface index), or nil.
function L.running(index)
  local id = storage.link_on and storage.link_on[index]
  return id and storage.links[id] or nil
end

function L.mark(index)
  if not index then return end
  storage.link_dirty = storage.link_dirty or {}
  storage.link_dirty[index] = true
end

local function key(x, y) return x .. "," .. y end
local SIDES = { { SIZE, 0 }, { -SIZE, 0 }, { 0, SIZE }, { 0, -SIZE } }

local function copy(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do t[k] = x end
  return t
end

-- The condensers and sites of a platform: { unit, kind, rec, e, x, y } each, and by place.
local function members_on(index)
  local list, at = {}, {}
  local function add(unit, kind, rec)
    local e = rec.entity
    if e and e.valid and e.surface.index == index then
      local p = e.position
      local m = { unit = unit, kind = kind, rec = rec, e = e, x = p.x, y = p.y }
      list[#list + 1] = m
      at[key(p.x, p.y)] = m
    end
  end
  for unit, rec in pairs(storage.condensers or {}) do add(unit, "condenser", rec) end
  for unit, site in pairs(storage.condenser_sites or {}) do add(unit, "site", site) end
  table.sort(list, function(a, b) return a.unit < b.unit end)
  return list, at
end

local function is_live(m) return m.kind == "condenser" and not m.rec.infinite and not m.rec.dead end

-- May this condenser (or body, or site) stand here? Alone on its platform, or exactly against
-- another one or the ghost of one.
function L.can_attach(entity)
  local surface = entity.surface
  local list, at = members_on(surface.index)
  local others = false
  for _, m in ipairs(list) do
    if m.e ~= entity then others = true; break end
  end
  if not others then return true end
  local p = entity.position
  for _, d in ipairs(SIDES) do
    local m = at[key(p.x + d[1], p.y + d[2])]
    if m and m.e ~= entity then return true end
  end
  local names = {}
  for _, n in ipairs({ S.CONDENSER, S.INF_CONDENSER, S.BODY }) do
    if prototypes.entity[n] then names[#names + 1] = n end
  end
  local ghosts = surface.find_entities_filtered({
    ghost_name = names, area = { { p.x - SIZE - 0.5, p.y - SIZE - 0.5 }, { p.x + SIZE + 0.5, p.y + SIZE + 0.5 } },
  })
  for _, g in pairs(ghosts) do
    local q = g.position
    local dx, dy = math.abs(q.x - p.x), math.abs(q.y - p.y)
    if (math.abs(dx - SIZE) < 0.01 and dy < 0.01) or (math.abs(dy - SIZE) < 0.01 and dx < 0.01) then return true end
  end
  return false
end

-- The links of one platform worked out again from where its condensers and sites stand.
-- Returns the links there now and those that are gone.
local function rebuild(index)
  local list, at = members_on(index)
  local links = storage.links
  -- the parts that stand together
  local comps, seen = {}, {}
  for _, m in ipairs(list) do
    if not seen[m] then
      local comp = { members = {}, live = 0, replacing = 0 }
      local todo, n = { m }, 1
      seen[m] = true
      while n > 0 do
        local a = todo[n]
        todo[n] = nil
        n = n - 1
        comp.members[#comp.members + 1] = a
        if is_live(a) then comp.live = comp.live + 1 end
        if a.kind == "site" and a.rec.kind == "replace" then comp.replacing = comp.replacing + 1 end
        for _, d in ipairs(SIDES) do
          local b = at[key(a.x + d[1], a.y + d[2])]
          if b and not seen[b] then
            seen[b] = true
            n = n + 1
            todo[n] = b
          end
        end
      end
      -- the link most of it was before (a running one first, then by its living condensers, then the older)
      local tally = {}
      for _, a in ipairs(comp.members) do
        local old = a.rec.link and links[a.rec.link]
        if old and old.surface == index then
          tally[old.id] = (tally[old.id] or 0) + (is_live(a) and 1 or 0.001)
        end
      end
      local best
      for id, n2 in pairs(tally) do
        local old = links[id]
        local better = not best
        if best then
          local b = links[best]
          if (old.running == true) ~= (b.running == true) then better = old.running == true
          elseif n2 ~= tally[best] then better = n2 > tally[best]
          elseif old.born ~= b.born then better = old.born < b.born
          else better = id < best end
        end
        if better then best = id end
      end
      comp.from = best
      comp.born = best and links[best].born or game.tick
      comp.first = comp.members[1].unit
      comps[#comps + 1] = comp
    end
  end
  -- the one that runs first: the most living condensers (a body being swapped counts), then the older
  table.sort(comps, function(a, b)
    local na, nb = a.live + a.replacing, b.live + b.replacing
    if na ~= nb then return na > nb end
    if a.born ~= b.born then return a.born < b.born end
    return a.first < b.first
  end)
  local was = {}
  for id, link in pairs(links) do
    if link.surface == index then was[id] = link end
  end
  local now, taken = {}, {}
  for i, comp in ipairs(comps) do
    local link = comp.from and not taken[comp.from] and links[comp.from] or nil
    if not link then
      storage.link_seq = (storage.link_seq or 0) + 1
      link = { id = storage.link_seq, surface = index, born = comp.born, leaves = {}, leaf_at = {}, leaf_power = 0 }
      links[link.id] = link
    end
    taken[link.id] = true
    was[link.id] = nil
    -- what its condensers are set to: those of the link it was (comp.from), else its first living one's
    -- (one just finished, in no link worked out yet (no .share), has none of its own to give: only when
    -- there is no other)
    local source, rank
    for _, a in ipairs(comp.members) do
      if is_live(a) then
        local r = (a.rec.share and 2 or 0) + (a.rec.link == comp.from and 1 or 0)
        if not source or r > rank then source, rank = a.rec, r end
      end
    end
    local members, live, replacing = {}, {}, 0
    local sum, n, floor, leaf_cap = 0, 0, 0, 0
    local x0, y0, x1, y1
    for _, a in ipairs(comp.members) do
      members[a.unit] = a.kind
      x0, y0 = math.min(x0 or a.x, a.x), math.min(y0 or a.y, a.y)
      x1, y1 = math.max(x1 or a.x, a.x), math.max(y1 or a.y, a.y)
      if is_live(a) then
        live[#live + 1] = a.unit
        sum, n = sum + (a.rec.activity or 1), n + 1
        local level = a.e.quality.level
        floor = floor + S.max_cannons(level)
        leaf_cap = leaf_cap + S.leaf_cap(level)
      elseif a.kind == "site" and a.rec.kind == "replace" then
        replacing = replacing + 1
      end
    end
    link.members, link.count, link.live, link.replacing = members, #comp.members, live, replacing
    link.running = i == 1
    -- one activity: the mean of its condensers' (a part that fell off keeps what it had)
    if n > 0 then link.activity = sum / n end
    link.activity = link.activity or 1
    link.floor, link.leaf_cap = floor, leaf_cap
    link.cx, link.cy = (x0 + x1) / 2, (y0 + y1) / 2
    link.span = math.max(x1 - x0, y1 - y0) + SIZE
    local cap, base = 0, 0
    for _, a in ipairs(comp.members) do
      local rec = a.rec
      rec.link = link.id
      if is_live(a) then
        local near = 0
        for _, d in ipairs(SIDES) do
          local b = at[key(a.x + d[1], a.y + d[2])]
          if b and is_live(b) then near = near + 1 end
        end
        local level = a.e.quality.level
        rec.neighbours = near
        rec.share = leaf_cap > 0 and S.leaf_cap(level) / leaf_cap or 0
        rec.stopped = not link.running or nil
        rec.activity = link.activity
        base = base + S.condenser_rate(level)
        cap = cap + S.condenser_rate(level) * (1 + C.link_bonus * near)
        if source and rec ~= source then
          for _, k in ipairs(L.SETTINGS) do rec[k] = copy(source[k]) end
        end
      elseif a.kind == "condenser" then
        rec.stopped, rec.neighbours = nil, nil
        -- (a test condenser alone: its own strength and cannons, as before)
        if n == 0 then
          local level = a.e.quality.level
          cap = math.max(cap, S.condenser_rate(level))
          link.floor = math.max(link.floor, S.max_cannons(level))
        end
      end
    end
    link.cap, link.base = cap, base
    -- the neighbour bonus: what standing together adds to the beam's strength, and as much to the
    -- light its leaves gather (scripts/chelios.lua CH.leaf_light)
    link.bonus = base > 0 and cap / base - 1 or 0
    link.stale = true -- (its second sun's halo is drawn again where its middle is now)
    now[#now + 1] = link
  end
  storage.link_on[index] = now[1] and now[1].id or nil
  local gone = {}
  for id, link in pairs(was) do
    links[id] = nil
    gone[#gone + 1] = link
  end
  return now, gone
end

-- The platforms marked: worked out again. on_change(link) for each link there, on_gone(link) for
-- each that is no more (scripts/chelios.lua: their leaves).
function L.flush()
  local dirty = storage.link_dirty
  if not (dirty and next(dirty)) then return end
  storage.link_dirty = {}
  local changed, lost = {}, {}
  for index in pairs(dirty) do
    local now, gone = rebuild(index)
    for _, link in ipairs(now) do changed[#changed + 1] = link end
    for _, link in ipairs(gone) do lost[#lost + 1] = link end
  end
  for _, link in ipairs(lost) do if L.on_gone then L.on_gone(link) end end
  for _, link in ipairs(changed) do if L.on_change then L.on_change(link) end end
end

-- Every platform with a condenser or a site: worked out again (configuration change, an older save).
function L.rescan()
  L.init()
  for _, rec in pairs(storage.condensers or {}) do
    if rec.entity.valid then L.mark(rec.entity.surface.index) end
  end
  for _, site in pairs(storage.condenser_sites or {}) do
    if site.entity.valid then L.mark(site.entity.surface.index) end
  end
  for _, link in pairs(storage.links) do L.mark(link.surface) end
  L.flush()
end

-- Photons a second the platform's beam may use at the most (a normal condenser's without one).
function L.cap(index)
  local link = L.running(index)
  if link and link.cap > 0 then return link.cap end
  return S.condenser_rate(0)
end

-- Cannons the platform may have: as many as its beam's strength takes (C.cannon_rate each), and no
-- fewer than its condensers' qualities give together; a normal condenser's number without one.
function L.cannon_limit(index)
  local link = L.running(index)
  if not (link and link.cap > 0) then return S.max_cannons(0) end
  return math.max(math.ceil(link.cap / C.cannon_rate - 1e-9), link.floor)
end

-- Cannons the neighbour bonus adds to that (what the limit would be with the beam's strength without it).
function L.cannon_bonus(index)
  local link = L.running(index)
  if not (link and link.cap > 0 and (link.base or 0) > 0) then return 0 end
  local without = math.max(math.ceil(link.base / C.cannon_rate - 1e-9), link.floor)
  return math.max(0, L.cannon_limit(index) - without)
end

-- The living condensers' records of a link (those still there).
function L.recs(link)
  local list = {}
  for _, unit in ipairs(link.live or {}) do
    local rec = storage.condensers[unit]
    if rec and rec.entity.valid and not rec.dead and rec.link == link.id then list[#list + 1] = rec end
  end
  return list
end

-- The entities of a link (condensers, bodies, sites).
function L.entities(link)
  local list = {}
  for unit, kind in pairs(link.members or {}) do
    local rec = kind == "site" and storage.condenser_sites and storage.condenser_sites[unit] or storage.condensers[unit]
    if rec and rec.entity.valid then list[#list + 1] = rec.entity end
  end
  return list
end

-- One condenser's settings to the others of its link (set beside its window, or pasted).
function L.share_settings(rec)
  local link = L.of(rec)
  if not link or rec.infinite then return end
  for _, other in ipairs(L.recs(link)) do
    if other ~= rec then
      for _, k in ipairs(L.SETTINGS) do other[k] = copy(rec[k]) end
    end
  end
end

return L
