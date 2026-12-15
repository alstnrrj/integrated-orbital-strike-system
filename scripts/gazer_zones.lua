-- Continuous coverage of the orbital planet gazer: chunks painted with the designator stay in
-- sight for as long as they are painted (the vanilla radar's word for its near, lasting sight).
--
-- A painted chunk takes one gaze power when it is painted and holds it until it is erased: the
-- gazers of the orbit keep that much less for exploring (storage.gazer_held, read by
-- scripts/gazer.lua). Chunks that touch along a side form a zone; painting next to a zone joins
-- it, erasing through one splits it. When the gazers can hold less than the zones need, the
-- newest zones are switched off whole, and on again when there is room. A zone can also be paused
-- (status window): it keeps its chunks, name and number, holds no gaze power and is off until it
-- is resumed.
-- Each chunk of a zone that is on has the gazer's hidden radar on it (S.GAZER_MARKER).
local S = require("shared")
local R = require("scripts.registry")
local G = require("scripts.gazer")
local AC = require("scripts.achievements")

local Z = {}
local C = S.GAZER_CFG
local key = G.chunk_key
local GIVE_UP = 3600 -- ticks: chunks still not made by then get no marker (they stay painted)

function Z.init()
  storage.gazer_zones = storage.gazer_zones or {}
  storage.gazer_held = storage.gazer_held or {}
end

-- The painted chunks of a force on a surface:
-- { force_index, surface_index, planet, chunks = { [key] = { x, y, zone, tick, marker, asked } },
--   zones = { [id] = { id, number, name, count, off, paused, label = { x, y }, center = { x, y } } },
--   pending = { [key] = true } (chunks that still need their marker), next_zone, count, version }
function Z.get(force, surface)
  return storage.gazer_zones[force.index .. ":" .. surface.index]
end

local function get_or_new(force, surface, planet)
  local k = force.index .. ":" .. surface.index
  local rec = storage.gazer_zones[k]
  if not rec then
    rec = {
      force_index = force.index, surface_index = surface.index, planet = planet,
      chunks = {}, zones = {}, pending = {}, next_zone = 1, count = 0, version = 0,
    }
    storage.gazer_zones[k] = rec
  end
  return rec
end

-- What a zone is called: its own name, or "Zone 3".
function Z.name(zone)
  return zone.name or { "iosys-gui.zone-default", zone.number }
end

------------------------------------------------------------------------------------------------
-- Zones: the groups of chunks that touch
------------------------------------------------------------------------------------------------
-- Works the zones out again after chunks were added or removed. A zone keeps its record (name,
-- number) as long as some of its chunks are left: when zones join, the oldest stays; when one is
-- split, its largest piece stays that zone and the other pieces become new ones.
local function recompute(rec)
  local chunks = rec.chunks
  local comp_of, comps = {}, {}
  for ck, c in pairs(chunks) do
    if not comp_of[ck] then
      local comp = { cks = {}, n = 0, old = {}, min = ck, x1 = c.x, y1 = c.y, x2 = c.x, y2 = c.y }
      comps[#comps + 1] = comp
      comp_of[ck] = comp
      local stack = { c }
      while #stack > 0 do
        local cur = stack[#stack]
        stack[#stack] = nil
        local k = key(cur.x, cur.y)
        comp.n = comp.n + 1
        comp.cks[comp.n] = k
        if k < comp.min then comp.min = k end
        if cur.x < comp.x1 then comp.x1 = cur.x end
        if cur.x > comp.x2 then comp.x2 = cur.x end
        if cur.y < comp.y1 then comp.y1 = cur.y end
        if cur.y > comp.y2 then comp.y2 = cur.y end
        if cur.zone then comp.old[cur.zone] = (comp.old[cur.zone] or 0) + 1 end
        for i = 1, 4 do
          local nx = cur.x + (i == 1 and 1 or i == 2 and -1 or 0)
          local ny = cur.y + (i == 3 and 1 or i == 4 and -1 or 0)
          local nk = key(nx, ny)
          local nc = chunks[nk]
          if nc and not comp_of[nk] then
            comp_of[nk] = comp
            stack[#stack + 1] = nc
          end
        end
      end
    end
  end
  -- the same order whatever order the chunks came in
  table.sort(comps, function(a, b) return a.min < b.min end)
  -- each old zone goes with its largest piece (ties: the first piece)
  local claim = {}
  for _, comp in ipairs(comps) do
    for id, n in pairs(comp.old) do
      local cur = claim[id]
      if rec.zones[id] and (not cur or n > cur.n) then claim[id] = { comp = comp, n = n } end
    end
  end
  -- a piece keeps the oldest of the zones that go with it
  local taken = {}
  for id, cl in pairs(claim) do
    local have = taken[cl.comp]
    if not have or id < have then taken[cl.comp] = id end
  end
  local zones = {}
  for _, comp in ipairs(comps) do
    local zone = taken[comp] and rec.zones[taken[comp]]
    if not zone then
      zone = { id = rec.next_zone, number = rec.next_zone }
      rec.next_zone = rec.next_zone + 1
    end
    zone.count = comp.n
    zone.center = { x = (comp.x1 + comp.x2 + 1) * 16, y = (comp.y1 + comp.y2 + 1) * 16 }
    -- the label sits on its top row, at the leftmost chunk of that row
    local lx
    for i = 1, comp.n do
      local c = chunks[comp.cks[i]]
      c.zone = zone.id
      if c.y == comp.y1 and (not lx or c.x < lx) then lx = c.x end
    end
    zone.label = { x = lx * 32, y = comp.y1 * 32 }
    zones[zone.id] = zone
  end
  rec.zones = zones
  rec.version = rec.version + 1
end

local function drop_marker(c)
  if c.marker and c.marker.valid then c.marker.destroy() end
  c.marker = nil
end

-- Switches the newest zones off until the rest fits in what the gazers can hold (and the others
-- on), and writes down what the zones that are on hold. Paused zones are off and hold nothing.
local function enforce(rec, cap)
  local list = {}
  local total = 0
  for _, zone in pairs(rec.zones) do
    list[#list + 1] = zone
    if not zone.paused then total = total + zone.count end
  end
  table.sort(list, function(a, b) return a.id > b.id end) -- newest first
  local changed = {}
  for _, zone in ipairs(list) do
    local off = zone.paused or total > cap + 1e-6
    if off and not zone.paused then total = total - zone.count end
    if (zone.off or false) ~= off then
      zone.off = off or nil
      changed[zone.id] = true
    end
  end
  if next(changed) then
    for ck, c in pairs(rec.chunks) do
      if changed[c.zone] then
        if rec.zones[c.zone].off then
          drop_marker(c)
          rec.pending[ck] = nil
        else
          c.tick = game.tick
          c.asked = nil
          rec.pending[ck] = true
        end
      end
    end
    rec.version = rec.version + 1
  end
  storage.gazer_held[rec.force_index .. ":" .. rec.planet] = total
  AC.zones_held(rec.force_index, total)
  G.forget()
end

-- Gives the chunks that wait for it their marker: at once where the ground exists, and a few
-- chunks at a time where it has to be made first.
local function place_pending(rec, tick)
  if not next(rec.pending) then return end
  local surface = game.surfaces[rec.surface_index]
  local force = game.forces[rec.force_index]
  if not (surface and force) then return end
  local asked = 0
  for ck in pairs(rec.pending) do
    local c = rec.chunks[ck]
    if not c or rec.zones[c.zone].off or (c.marker and c.marker.valid) then
      rec.pending[ck] = nil
    elseif surface.is_chunk_generated(c) then
      c.marker = G.place_marker(surface, force, c)
      rec.pending[ck] = nil
    elseif tick - (c.tick or tick) > GIVE_UP then
      rec.pending[ck] = nil -- never made (outside the map's edge, for one)
    elseif not c.asked and asked < C.generate_per_pass then
      surface.request_to_generate_chunks({ c.x * 32 + 16, c.y * 32 + 16 }, 0)
      c.asked = true
      asked = asked + 1
    end
  end
end

-- After chunks were added or removed.
local function changed(rec)
  local force = game.forces[rec.force_index]
  recompute(rec)
  enforce(rec, force and G.capacity(force, rec.planet) or 0)
  place_pending(rec, game.tick)
end

------------------------------------------------------------------------------------------------
-- Painting and erasing
------------------------------------------------------------------------------------------------
-- States of a chunk in a paint or erase plan's grid (index (y - y1) * w + (x - x1) + 1).
Z.PAINT, Z.HAVE, Z.SHORT, Z.ERASE = 1, 2, 3, 4

-- What painting the box would do: { box, w, total, new (chunks it paints), have (chunks painted
-- already), grid }, and a message when it paints nothing. It paints all of it or nothing: the
-- gaze power has to be there for every new chunk.
function Z.paint_plan(force, surface, planet, box)
  local x1, y1, x2, y2 = box.x1, box.y1, box.x2, box.y2
  local w = x2 - x1 + 1
  local plan = { box = box, w = w, total = w * (y2 - y1 + 1), new = 0, have = 0, grid = {} }
  local s, reason = G.system(force, planet)
  if not s then return plan, { "iosys-msg.gazer-" .. reason } end
  local rec = Z.get(force, surface)
  local chunks = rec and rec.chunks
  -- far more than the gaze power could ever paint (a huge drag): no need to look at each chunk;
  -- the number is the least it would take
  local least = plan.total - (rec and rec.count or 0)
  if least > s.free then
    plan.new = least
    return plan, { "iosys-msg.zone-no-free", least, s.free }
  end
  local grid = plan.grid
  local have = 0
  for y = y1, y2 do
    local row = (y - y1) * w - x1 + 1
    for x = x1, x2 do
      if chunks and chunks[key(x, y)] then
        grid[row + x] = Z.HAVE
        have = have + 1
      else
        grid[row + x] = Z.PAINT
      end
    end
  end
  plan.have = have
  plan.new = plan.total - have
  if plan.new == 0 then return plan, { "iosys-msg.zone-all-painted" } end
  if plan.new > s.free then
    for i = 1, plan.total do if grid[i] == Z.PAINT then grid[i] = Z.SHORT end end
    return plan, { "iosys-msg.zone-no-free", plan.new, s.free }
  end
  return plan
end

-- Paints the box. Returns how many chunks were painted and the zone they are in, or nil and why not.
function Z.paint(force, surface, planet, box)
  local plan, err = Z.paint_plan(force, surface, planet, box)
  if err then return nil, err end
  local rec = get_or_new(force, surface, planet)
  local grid, w = plan.grid, plan.w
  local tick = game.tick
  local first
  for y = box.y1, box.y2 do
    for x = box.x1, box.x2 do
      if grid[(y - box.y1) * w + (x - box.x1) + 1] == Z.PAINT then
        local ck = key(x, y)
        rec.chunks[ck] = { x = x, y = y, tick = tick }
        rec.pending[ck] = true
        first = first or ck
      end
    end
  end
  rec.count = rec.count + plan.new
  G.spend(force, planet, plan.new)
  changed(rec)
  return plan.new, rec.zones[rec.chunks[first].zone]
end

-- What erasing the box would do: { box, w, total, erase (chunks it erases), grid (Z.ERASE on them) }.
function Z.erase_plan(force, surface, box)
  local x1, y1, x2, y2 = box.x1, box.y1, box.x2, box.y2
  local w = x2 - x1 + 1
  local plan = { box = box, w = w, total = w * (y2 - y1 + 1), erase = 0, grid = {} }
  local rec = Z.get(force, surface)
  if not rec or rec.count == 0 then return plan end
  local chunks, grid = rec.chunks, plan.grid
  if rec.count < plan.total then
    for _, c in pairs(chunks) do
      if c.x >= x1 and c.x <= x2 and c.y >= y1 and c.y <= y2 then
        grid[(c.y - y1) * w + (c.x - x1) + 1] = Z.ERASE
        plan.erase = plan.erase + 1
      end
    end
  else
    for y = y1, y2 do
      local row = (y - y1) * w - x1 + 1
      for x = x1, x2 do
        if chunks[key(x, y)] then
          grid[row + x] = Z.ERASE
          plan.erase = plan.erase + 1
        end
      end
    end
  end
  return plan
end

local function remove_chunk(rec, ck)
  local c = rec.chunks[ck]
  if not c then return false end
  drop_marker(c)
  rec.chunks[ck] = nil
  rec.pending[ck] = nil
  rec.count = rec.count - 1
  return true
end

-- Erases the painted chunks of the box. Returns how many there were.
function Z.erase(force, surface, box)
  local rec = Z.get(force, surface)
  if not rec then return 0 end
  local plan = Z.erase_plan(force, surface, box)
  if plan.erase == 0 then return 0 end
  local grid, w = plan.grid, plan.w
  for y = box.y1, box.y2 do
    for x = box.x1, box.x2 do
      if grid[(y - box.y1) * w + (x - box.x1) + 1] then remove_chunk(rec, key(x, y)) end
    end
  end
  changed(rec)
  return plan.erase
end

-- Erases a whole zone. Returns how many chunks it had.
function Z.remove_zone(force, surface, id)
  local rec = Z.get(force, surface)
  if not (rec and rec.zones[id]) then return 0 end
  local gone = {}
  for ck, c in pairs(rec.chunks) do
    if c.zone == id then gone[#gone + 1] = ck end
  end
  for _, ck in ipairs(gone) do remove_chunk(rec, ck) end
  changed(rec)
  return #gone
end

-- Pauses a zone or resumes it. A zone is not resumed when the gazers cannot hold it too (a newer
-- zone would be switched off for it): returns false and why. Returns true when it is as asked.
function Z.set_paused(force, surface, id, paused)
  local rec = Z.get(force, surface)
  local zone = rec and rec.zones[id]
  if not zone then return false end
  if (zone.paused or false) == (paused or false) then return true end
  local cap = G.capacity(force, rec.planet)
  if not paused then
    local held = 0
    for _, z in pairs(rec.zones) do
      if not z.paused and not z.off then held = held + z.count end
    end
    if held + zone.count > cap + 1e-6 then return false, { "iosys-msg.zone-resume-short", zone.count, math.max(0, math.floor(cap - held + 1e-6)) } end
  end
  zone.paused = paused or nil
  rec.version = rec.version + 1
  enforce(rec, cap)
  place_pending(rec, game.tick)
  return true
end

-- Names a zone (an empty name puts its number back).
function Z.rename(force, surface, id, name)
  local rec = Z.get(force, surface)
  local zone = rec and rec.zones[id]
  if not zone then return end
  name = name and name:match("^%s*(.-)%s*$") or ""
  zone.name = name ~= "" and name or nil
  rec.version = rec.version + 1
end

------------------------------------------------------------------------------------------------
-- Ticks
------------------------------------------------------------------------------------------------
-- Every half second: zones on or off by what the gazers can hold now.
function Z.update()
  for k, rec in pairs(storage.gazer_zones) do
    local force, surface = game.forces[rec.force_index], game.surfaces[rec.surface_index]
    if not (force and surface) then
      storage.gazer_held[rec.force_index .. ":" .. rec.planet] = nil
      storage.gazer_zones[k] = nil
    elseif rec.count == 0 then
      storage.gazer_held[rec.force_index .. ":" .. rec.planet] = nil
      if not next(rec.zones) then storage.gazer_zones[k] = nil end
    else
      enforce(rec, G.capacity(force, rec.planet))
    end
  end
end

-- Every few ticks: markers for the chunks that wait for one.
function Z.tick(tick)
  for _, rec in pairs(storage.gazer_zones) do place_pending(rec, tick) end
end

------------------------------------------------------------------------------------------------
-- Outlines and names on the map, for a player who paints zones or looks at their list
------------------------------------------------------------------------------------------------
local ON_COLOR = { 0.35, 1, 0.55, 0.9 }
local OFF_COLOR = { 0.6, 0.6, 0.6, 0.7 }

local function clear_view(st)
  for _, obj in ipairs(st.zone_draw or {}) do
    if obj.valid then obj.destroy() end
  end
  st.zone_draw = nil
end

-- The outline of a zone as lines: runs of chunk sides that have no painted chunk on the other
-- side. Returns a list of { x1, y1, x2, y2 } in chunks.
local function outline(rec, id)
  local chunks = rec.chunks
  local hor, ver = {}, {} -- hor[y][x]: the side from (x, y) to (x + 1, y); ver[x][y] likewise
  local function mark(lines, line, at)
    local l = lines[line]
    if not l then l = {}; lines[line] = l end
    l[#l + 1] = at
  end
  for _, c in pairs(chunks) do
    if c.zone == id then
      local x, y = c.x, c.y
      if not chunks[key(x, y - 1)] then mark(hor, y, x) end
      if not chunks[key(x, y + 1)] then mark(hor, y + 1, x) end
      if not chunks[key(x - 1, y)] then mark(ver, x, y) end
      if not chunks[key(x + 1, y)] then mark(ver, x + 1, y) end
    end
  end
  local out = {}
  local function runs(lines, horizontal)
    for line, list in pairs(lines) do
      table.sort(list)
      local from, to = list[1], list[1] + 1
      for i = 2, #list + 1 do
        local at = list[i]
        if at ~= to then
          if horizontal then out[#out + 1] = { from, line, to, line } else out[#out + 1] = { line, from, line, to } end
          if at then from = at end
        end
        if at then to = at + 1 end
      end
    end
  end
  runs(hor, true)
  runs(ver, false)
  return out
end

-- Shows the zones of the surface the player looks at (want), or takes them away. Drawn again only
-- when the zones changed (rec.version) or the player looks elsewhere.
function Z.sync_view(player, want)
  local st = storage.players and storage.players[player.index]
  if not st then return end
  local surface = player.surface
  local rec = want and Z.get(player.force, surface) or nil
  if rec and rec.count == 0 then rec = nil end
  local sig = rec and (surface.index .. ":" .. rec.version) or nil
  if st.zone_sig == sig then return end
  clear_view(st)
  st.zone_sig = sig
  if not rec then return end
  local draw = {}
  for id, zone in pairs(rec.zones) do
    local color = zone.off and OFF_COLOR or ON_COLOR
    for _, l in ipairs(outline(rec, id)) do
      for _, rm in ipairs({ "game", "chart" }) do
        draw[#draw + 1] = rendering.draw_line({
          color = color, width = rm == "chart" and 2 or 4,
          from = { x = l[1] * 32, y = l[2] * 32 }, to = { x = l[3] * 32, y = l[4] * 32 },
          surface = surface, players = { player }, draw_on_ground = rm == "game" or nil, render_mode = rm,
        })
      end
    end
    local text = { zone.paused and "iosys-gui.zone-label-paused" or zone.off and "iosys-gui.zone-label-off" or "iosys-gui.zone-label", Z.name(zone), zone.count }
    for _, rm in ipairs({ "game", "chart" }) do
      draw[#draw + 1] = rendering.draw_text({
        text = text, color = color, scale = 1.4, scale_with_zoom = true,
        target = { x = zone.label.x + 1, y = zone.label.y + 0.5 },
        surface = surface, players = { player }, alignment = "left", vertical_alignment = "top", render_mode = rm,
      })
    end
  end
  st.zone_draw = draw
end

------------------------------------------------------------------------------------------------
-- The designator in its "continuous coverage" mode (Ctrl + Shift + wheel on the gazer): left click
-- paints 3 x 3 chunks, a right drag paints the area (3 at least each way), shift + right drag
-- erases what it covers. The other mode ("exploration coverage") stays as scripts/gazer.lua has it.
------------------------------------------------------------------------------------------------
local W = require("scripts.weapons")
local U = require("scripts.util")
local GD = W.get("gazer")
local explore = {
  on_point = GD.on_point, on_area = GD.on_area,
  preview_key = GD.preview_key, preview_size = GD.preview_size, preview_info = GD.preview_info,
}

local function fly(player, text)
  player.create_local_flying_text({ text = text, create_at_cursor = true })
end

-- The sound of painting (the scan's) or erasing (the same, lower), heard like the scan's: G.scan_sound.
local ERASE_SOUND = "iosys-gazer-erase"
local function zone_sound(player, surface, box, path)
  local center = { x = (box.x1 + box.x2 + 1) * 16, y = (box.y1 + box.y2 + 1) * 16 }
  G.scan_sound(player.force, surface, center, player, path)
end

local function paint(player, surface, planet, box)
  local n, zone = Z.paint(player.force, surface, planet, box)
  if not n then
    fly(player, zone) -- (the message why not)
  else
    zone_sound(player, surface, box)
    AC.gazed(player)
    if U.player_setting(player, "iosys-chat-report", true) then
      player.print({ "iosys-msg.zone-painted", n, Z.name(zone), zone.count }, { skip = defines.print_skip.never })
    end
  end
  Z.sync_view(player, true)
end

-- The chunks an erasing drag covers: as drawn, nothing added.
local function erase_box(area)
  return (G.area_box(area))
end

function GD.on_point(player, surface, planet, pos, shot)
  if shot ~= "watch" then return explore.on_point(player, surface, planet, pos) end
  paint(player, surface, planet, (G.order_box({ left_top = pos, right_bottom = pos })))
end

function GD.on_area(player, surface, planet, area, mode, shot)
  if shot ~= "watch" then
    if mode == "full" then explore.on_area(player, surface, planet, area) end
    return
  end
  if mode == "full" then
    paint(player, surface, planet, (G.order_box(area)))
  else
    local box = erase_box(area)
    local n = Z.erase(player.force, surface, box)
    if n == 0 then
      fly(player, { "iosys-msg.zone-nothing-to-erase" })
    else
      zone_sound(player, surface, box, ERASE_SOUND)
      if U.player_setting(player, "iosys-chat-report", true) then
        player.print({ "iosys-msg.zone-erased", n }, { skip = defines.print_skip.never })
      end
    end
    Z.sync_view(player, true)
  end
end

local function box_key(box) return box.x1 .. "," .. box.y1 .. "," .. box.x2 .. "," .. box.y2 end

-- When the preview has to be drawn again; nil when this drag does nothing.
function GD.preview_key(area, mode, shot)
  if shot ~= "watch" then return mode == "full" and ("explore:" .. explore.preview_key(area)) or nil end
  if mode == "full" then return "paint:" .. box_key((G.order_box(area))) end
  return "erase:" .. box_key(erase_box(area))
end

function GD.preview_size(area, mode, shot)
  if shot == "watch" and mode ~= "full" then
    local box = erase_box(area)
    return (box.x2 - box.x1 + 1) * (box.y2 - box.y1 + 1)
  end
  return explore.preview_size(area)
end

local PAINT_NAME = { [Z.PAINT] = "paint", [Z.HAVE] = "have", [Z.SHORT] = "short", [Z.ERASE] = "erase" }

function GD.preview_info(force, surface, planet, area, mode, shot)
  if shot ~= "watch" then return explore.preview_info(force, surface, planet, area) end
  if mode == "full" then
    local box = G.order_box(area)
    local plan, err = Z.paint_plan(force, surface, planet, box)
    local rows = plan.grid[1] and G.grid_rects(box, plan.w, plan.grid, PAINT_NAME) or {}
    if err then return G.box_rect(box), rows, err, false end
    -- (all of it or nothing: the chunks it marks and the most gaze power they hold, one a chunk)
    local text = plan.have > 0 and { "iosys-gui.preview-zone-have", plan.new, plan.new, plan.have }
      or { "iosys-gui.preview-zone", plan.new, plan.new }
    return G.box_rect(box), rows, text, true
  end
  local box = erase_box(area)
  local plan = Z.erase_plan(force, surface, box)
  local rows = G.grid_rects(box, plan.w, plan.grid, PAINT_NAME)
  if plan.erase == 0 then return G.box_rect(box), rows, { "iosys-msg.zone-nothing-to-erase" }, false end
  return G.box_rect(box), rows, { "iosys-gui.preview-zone-erase", plan.erase }, true
end

-- HUD: the mode on the first line; gaze power to use and the most left for exploring on the
-- second, and in the zone mode what the zones hold.
function GD.hud(st, ready, tail, player)
  local shot = GD.shot(st)
  local planet = U.surface_planet(player.surface)
  local l1 = { "", S.weapon_icon("gazer"), " ", S.weapon_hud_name("gazer"), "  ", S.GAZER_MODE_ICON[shot], " ",
    S.shot_text(shot, { "iosys-gui.gazer-mode-" .. shot }) }
  local s, reason = nil, "no-gazer"
  if planet then s, reason = G.system(player.force, planet) end
  local l2
  if not s then
    l2 = { "iosys-msg.gazer-" .. reason }
  elseif shot == "watch" then
    l2 = { "iosys-gui.hud-gazer-watch", S.count_text(s.free), S.count_text(s.total), S.count_text(s.held) }
  else
    l2 = { "iosys-gui.hud-gazer-2", S.count_text(s.free), S.count_text(s.total) }
  end
  local tip = { "", { shot == "watch" and "iosys-gui.hud-gazer-tip-watch" or "iosys-gui.hud-gazer-tip" } }
  -- the one-off strike of an area (scripts/gazer_auto.lua), once it is researched
  if shot ~= "watch" and U.researched(player.force, S.TECH_AUTO) then
    tip[#tip + 1] = "\n"
    tip[#tip + 1] = { "iosys-gui.hud-gazer-tip-strike" }
  end
  return l1, l2, { "", tip, "\n", { "iosys-gui.hud-gazer-mode-tip" } }
end

return Z
