-- Orbital weapons status window: the weapons (by planet, then platform and building), L.U.M.E.N.,
-- the automatic strikes and the strike queue.
local flib_gui = require("__flib__.gui")
local mod_gui = require("mod-gui")
local S = require("shared")
local U = require("scripts.util")
local W = require("scripts.weapons")
-- the inductor core's own info panel (GUI.update_core_info) and coil ranges
local R = require("scripts.registry")
local T = require("scripts.thunder")
local K = require("scripts.kinetic")
local O = require("scripts.orders")
local TG = require("scripts.targeting")
local KL = require("scripts.kills")
local PR = require("scripts.gazer_predict")
local G = require("scripts.gazer")
local Z = require("scripts.gazer_zones")
local A = require("scripts.gazer_auto")
local CH = require("scripts.chelios")
local SU = require("scripts.sun")
local BM = require("scripts.beam")
local BA = require("scripts.beam_auto")
local SL = require("scripts.slinger")

local GUI = {}
local handlers = {}

local MOVING = "\0moving"

local function planet_caption(planet)
  if planet == MOVING then return { "iosys-gui.moving" } end
  local p = game.planets[planet]
  return { "", "[planet=" .. planet .. "] ", p and p.prototype.localised_name or planet }
end

local function seconds(ticks) return math.ceil(ticks / 60) end

------------------------------------------------------------------------------------------------
-- Data gathering
------------------------------------------------------------------------------------------------
local function rod_counts_into(totals, list)
  for _, item in pairs(list) do
    if S.AMMO[item.name] then
      totals[item.name] = totals[item.name] or {}
      totals[item.name][item.quality] = (totals[item.name][item.quality] or 0) + item.count
    end
  end
end

-- What one refresh of the window reads more than once -- a bombarder's rods, a condenser's info --
-- read once: kept until the next gather (the start of every refresh of the weapons tab).
-- What the buildings' own round keeps is used while it is fresh instead of asking the game again
-- (scripts/circuit.lua, update_bombarder): a dropper's state (looked at every half second) and its
-- rods (once a second while a weapons tab is open).
local STATUS_FRESH, RODS_FRESH = 40, 100 -- ticks
local gather_tick = 0
local memo_rods, memo_info = {}, {}
local function rods_of(b)
  local list = memo_rods[b]
  if not list then
    local seen = b.rods_seen
    if seen and gather_tick - (b.rods_tick or -1000) <= RODS_FRESH then list = seen else list = K.rod_list(b) end
    memo_rods[b] = list
  end
  return list
end
local function info_of(rec)
  local i = memo_info[rec]
  if not i then i = CH.info(rec); memo_info[rec] = i end
  return i
end

-- Rods in a platform's hub (counted when the player's setting is on).
local function hub_contents(surface)
  local platform = surface and surface.platform
  local hub = platform and platform.hub
  if not (hub and hub.valid) then return {} end
  local inv = hub.get_inventory(defines.inventory.hub_main)
  return inv and inv.get_contents() or {}
end

-- Status counts of each strike weapon by planet (g[weapon] = { [status] = n }), what each weapon
-- adds (rods, bolts: its gui_group_init / gui_collect) and the buildings ({ kind = weapon,
-- rec = its record, status }).
local function gather(force, with_hub)
  memo_rods, memo_info = {}, {}
  local now = game.tick
  gather_tick = now
  local force_index = force.index
  local groups = {}
  local weapons = W.strike_weapons()
  local ui = { with_hub = with_hub, hub_seen = {}, rod_counts_into = rod_counts_into, hub_contents = hub_contents, rod_list = rods_of }
  local function group(planet)
    local g = groups[planet]
    if not g then
      g = { platforms = {}, buildings = {} }
      for _, weapon in ipairs(weapons) do
        g[weapon] = {}
        W.get(weapon).gui_group_init(g)
      end
      groups[planet] = g
    end
    return g
  end
  for _, weapon in ipairs(weapons) do
    local def = W.get(weapon)
    for _, rec in pairs(def.records()) do
      local e = rec.entity
      if e.valid then
        -- (the force and the surface it is on are kept with its record: rec.fi, rec.si)
        local fi = rec.fi
        if not fi then fi = e.force.index; rec.fi = fi end
        if fi == force_index then
          local si = rec.si
          if not si then si = e.surface.index; rec.si = si end
          local g = group(U.orbit_planet_at(si) or MOVING)
          local st = rec.seen_tick and now - rec.seen_tick <= STATUS_FRESH and rec.seen_status or def.status(rec)
          g[weapon][st] = (g[weapon][st] or 0) + 1
          def.gui_collect(g, rec, ui)
          g.buildings[#g.buildings + 1] = { kind = weapon, rec = rec, status = st, si = si }
        end
      end
    end
  end
  -- C.H.E.L.I.O.S. (not fired through orders): its cannons as a weapon (ready: photons in them, or
  -- firing) with the photons over the planet, and its condensers and cannons in the platform lists
  if W.defs.chelios and U.researched(force, W.get("chelios").tech) then
    for _, k in pairs(storage.cannons or {}) do
      local e = k.entity
      if e.valid and e.force == force then
        local si = k.si
        if not si then si = e.surface.index; k.si = si end
        local g = group(U.orbit_planet_at(si) or MOVING)
        local st = k.ready == "firing" and "ready" or (k.ready or "empty")
        g.beam = g.beam or {}
        g.beam[st] = (g.beam[st] or 0) + 1
        g.buildings[#g.buildings + 1] = { kind = "chelios", rec = k, status = st, si = si }
      end
    end
    for _, rec in pairs(storage.condensers or {}) do
      local e = rec.entity
      if e.valid and e.force == force then
        local si = rec.si
        if not si then si = e.surface.index; rec.si = si end
        local g = group(U.orbit_planet_at(si) or MOVING)
        -- (a test condenser's stand-in cannons: always ready)
        local virtual = rec.infinite and rec.test_cannons or nil
        if virtual then
          g.beam = g.beam or {}
          g.beam.ready = (g.beam.ready or 0) + virtual
        end
        g.buildings[#g.buildings + 1] = { kind = "condenser", rec = rec, status = "condenser", virtual = virtual, si = si }
      end
    end
    for planet, g in pairs(groups) do
      if g.beam and planet ~= MOVING then g.beam_photons = math.floor((BM.available(force, planet) or 0) + 0.5) end
    end
  end
  for planet, orders in pairs(storage.queues[force.index] or {}) do
    if #orders > 0 then
      local g = group(planet)
      local n = 0
      for _, o in pairs(orders) do n = n + (#o.targets - o.next + 1) end
      g.queued = n
    end
  end
  return groups
end

-- The planet the player is looking at (directly or in remote view), or the one their platform orbits.
local function viewed_planet(player)
  local surface = player.surface
  return surface and (U.surface_planet(surface) or U.orbit_planet(surface))
end

-- Planet order: the one the player is looking at first, then the game's planet order
-- (Nauvis, Vulcanus, Gleba, Fulgora, Aquilo, ...), and platforms on the move last.
local function planet_order(name)
  local p = game.planets[name]
  return p and p.prototype.order or ""
end
local function sort_planets(list, player)
  local first = player and viewed_planet(player)
  table.sort(list, function(a, b)
    if a == b then return false end
    if a == MOVING then return false end
    if b == MOVING then return true end
    if a == first then return true end
    if b == first then return false end
    local oa, ob = planet_order(a), planet_order(b)
    if oa ~= ob then return oa < ob end
    return a < b
  end)
  return list
end

local function sorted_planets(groups, player)
  local list = {}
  for planet in pairs(groups) do list[#list + 1] = planet end
  return sort_planets(list, player)
end

-- "ready/total", then the reasons the others are not ready ("cooldown 3 · no ammo 1"); the
-- reasons are the weapon's own (its definition's reasons).
local function status_line(counts, reasons)
  local total = 0
  for _, n in pairs(counts) do total = total + n end
  local parts = { "", (counts.ready or 0) .. "/" .. total }
  for _, key in pairs(reasons) do
    if (counts[key] or 0) > 0 then
      parts[#parts + 1] = " · "
      parts[#parts + 1] = { "iosys-gui.count", U.status_text("iosys-status.", key), counts[key] }
    end
  end
  return parts
end

-- Blue bolts, and red sprites once researched (they take twice the charge).
local show_red = false
local function bolts_line(bolts, red, max_blue, max_red)
  -- a test core shows "∞" and no maximum
  if bolts >= S.INF_SHOTS then max_blue, max_red = nil, nil end
  local s = "[img=iosys-bolt-blue] " .. S.count_text(bolts) .. (max_blue and ("/" .. max_blue) or "")
  if show_red and red then s = s .. "  [img=iosys-bolt-red] " .. S.count_text(red) .. (max_red and ("/" .. max_red) or "") end
  return s
end

local function ammo_line(ammo)
  local parts = { "" }
  for _, name in pairs(S.AMMO_ORDER) do
    local per = ammo[name]
    if per then
      local total = 0
      for _, n in pairs(per) do total = total + n end
      if total > 0 then parts[#parts + 1] = (#parts > 1 and "  " or "") .. "[item=" .. name .. "] " .. S.count_text(total) end
    end
  end
  if #parts == 1 then return { "iosys-gui.no-rods" } end
  return parts
end

-- Helpers the weapon definitions use for their lines in the window.
local UI = { ammo_line = ammo_line, bolts_line = bolts_line, seconds = seconds, rod_list = rods_of }

-- "Kills: [bombarder] 1234  [core] 567" (weapons without kills are left out), or nil.
local function kills_line(per)
  local w = KL.by_weapon(per)
  local parts = { "" }
  for _, weapon in ipairs(S.WEAPONS) do -- (every weapon with kills, the beam too)
    if (w[weapon] or 0) > 0 then parts[#parts + 1] = (#parts > 1 and "  " or "") .. S.weapon_icon(weapon) .. " " .. w[weapon] end
  end
  if #parts == 1 then return nil end
  return { "iosys-gui.kills-line", parts }
end

-- A tooltip with the kill line under it, when there are kills.
local function with_kills(tooltip, per)
  local k = kills_line(per)
  if not k then return tooltip end
  return { "", tooltip, "\n", k }
end

local KIND_ICON = {
  ["iosys-carbon-steel-impact-rod"] = "[item=iosys-carbon-steel-impact-rod]",
  ["iosys-tungsten-impact-rod"] = "[item=iosys-tungsten-impact-rod]",
  blue = "[img=iosys-bolt-blue]",
  red = "[img=iosys-bolt-red]",
  chelios = "[item=" .. S.PHOTONS_DISPLAY .. "]", -- (the beam, as the rods and bolts)
  -- (the Asteroid Slinger: the asteroid of each size it dropped)
  [S.SLINGER_SHOTS.medium] = "[entity=medium-metallic-asteroid]",
  [S.SLINGER_SHOTS.big] = "[entity=big-metallic-asteroid]",
  [S.SLINGER_SHOTS.huge] = "[entity=huge-metallic-asteroid]",
}
local function kind_name(kind)
  if kind == "blue" or kind == "red" then return { "iosys-gui.thunder-kind-" .. kind } end
  local a = S.AMMO[kind]
  if a and a.asteroid then return { "iosys-gui.slinger-kill-kind", { "iosys-gui.slinger-size-" .. a.asteroid } } end
  if kind == "chelios" then
    local it = prototypes.item and prototypes.item[S.PHOTONS_DISPLAY]
    return it and it.localised_name or { "item-name." .. S.PHOTONS_DISPLAY }
  end
  return { "item-name." .. kind }
end

------------------------------------------------------------------------------------------------
-- Views (small panel at the top left, like other mods' status panels)
------------------------------------------------------------------------------------------------
local function add(parent, def) return flib_gui.add(parent, def) end

local function label(parent, caption, style)
  local l = parent.add({ type = "label", caption = caption, style = style })
  l.style.single_line = false
  return l
end

-- The name an icon of the window's lines stands for (its tooltip): a weapon's building is the
-- weapon, an item, fluid or bolt itself; nil for others.
local function icon_tip(kind, name)
  if kind == "img" then
    for weapon in pairs(S.WEAPON_INFO) do
      if "[img=" .. name .. "]" == S.weapon_icon(weapon) then return S.weapon_name(weapon) end
    end
    local bolt = name:match("^iosys%-bolt%-(%a+)$")
    if bolt then return { "iosys-gui.thunder-kind-" .. bolt } end
    local item = name:match("^item/(.+)$")
    if item then kind, name = "item", item else return nil end
  end
  local P = prototypes or {}
  local list = kind == "item" and P.item or kind == "fluid" and P.fluid
  local proto = list and list[name]
  if proto then return proto.localised_name end
  return { kind .. "-name." .. name }
end

-- A caption cut at its icons ([item=], [fluid=], [img=]): { text, or { icon = caption, tip = name } }.
local function cut_icons(caption, out)
  if type(caption) == "string" then
    local at = 1
    while true do
      local s, e, kind, name = caption:find("%[(%a+)=([^%]]*)%]", at)
      if not s then break end
      local tip = (kind == "item" or kind == "fluid" or kind == "img") and icon_tip(kind, name)
      if tip then
        if s > at then out[#out + 1] = caption:sub(at, s - 1) end
        out[#out + 1] = { icon = caption:sub(s, e), tip = tip }
        at = e + 1
      else
        out[#out + 1] = caption:sub(at, e)
        at = e + 1
      end
    end
    if at <= #caption then out[#out + 1] = caption:sub(at) end
  elseif type(caption) == "table" and caption[1] == "" then
    for i = 2, #caption do cut_icons(caption[i], out) end
  else
    out[#out + 1] = caption -- (a localised string: kept whole)
  end
  return out
end

-- A line of the window whose icons name what they stand for when the mouse is over them: one label
-- for each icon, and one for the text between them (with the line's tooltip).
local function icon_line(parent, caption, tooltip)
  local flow = parent.add({ type = "flow", direction = "horizontal" })
  flow.style.horizontal_spacing = 0
  flow.style.vertical_align = "center"
  local run = nil
  local function flush()
    if run then flow.add({ type = "label", caption = run, tooltip = tooltip }) end
    run = nil
  end
  for _, p in ipairs(cut_icons(caption, {})) do
    if type(p) == "table" and p.icon then
      flush()
      flow.add({ type = "label", caption = p.icon, tooltip = p.tip })
    else
      if run and #run >= 20 then flush() end -- (a localised string takes 20 parameters)
      run = run or { "" }
      run[#run + 1] = p
    end
  end
  flush()
  return flow
end


local function ready_total(counts)
  local total = 0
  for _, n in pairs(counts) do total = total + n end
  return (counts.ready or 0) .. "/" .. total
end

local function planet_summary(g)
  local parts = { "" }
  for _, weapon in ipairs(W.strike_weapons()) do
    if next(g[weapon]) then
      if #parts > 1 then parts[#parts + 1] = " · " end
      parts[#parts + 1] = S.weapon_icon(weapon) .. " " .. ready_total(g[weapon])
    end
  end
  if g.beam then
    if #parts > 1 then parts[#parts + 1] = " · " end
    parts[#parts + 1] = S.weapon_icon("chelios") .. " " .. ready_total({ ready = g.beam.ready, empty = g.beam.empty, ["no-power"] = g.beam["no-power"] })
  end
  return parts
end

local function second_line(content, caption)
  local l = icon_line(content, caption)
  l.style.left_margin = 24
  return l
end

-- A bordered box: one for each planet (planet and platform views), zone list, automatic strikes.
local function section(content, title)
  local frame = content.add({ type = "frame", style = "bordered_frame", direction = "vertical", caption = title })
  frame.style.horizontally_stretchable = true
  frame.style.top_margin = 2
  return frame
end

-- Folding, the same in every view that lists planets (by planet, by platform, L.U.M.E.N., automatic
-- strikes): the planet the player looks at is open and the others are folded, until the player
-- folds or opens one; looking at another planet puts that back. Kept for each view apart:
-- st.fold[view] = { seen (the planet looked at when it was last set), set = { [planet] = open } }.
local function fold_state(st, view, current)
  st.fold = st.fold or {}
  local fs = st.fold[view]
  if not fs or fs.seen ~= current then
    fs = { seen = current, set = {} }
    st.fold[view] = fs
  end
  return fs
end
local function planet_open(st, view, planet, current)
  local v = fold_state(st, view, current).set[planet]
  if v == nil then return planet == current end
  return v
end

-- The planet's line: the button that folds it and its name as a button (to its remote view, with
-- the designator in hand). Returns the line (to add more to) and whether the planet is open.
local function planet_header(parent, player, view, planet, tooltip)
  local st = TG.state(player)
  local open = planet_open(st, view, planet, viewed_planet(player))
  local header = parent.add({ type = "flow", direction = "horizontal" })
  header.style.vertical_align = "center"
  add(header, {
    type = "sprite-button", sprite = open and "utility/collapse" or "utility/expand", style = "frame_action_button",
    tooltip = { open and "iosys-gui.collapse" or "iosys-gui.expand" },
    tags = { planet = planet, view = view }, handler = { [defines.events.on_gui_click] = handlers.fold_planet },
  })
  add(header, {
    type = "button", caption = planet_caption(planet), style = "list_box_item",
    tooltip = tooltip or { "iosys-gui.planet-tooltip" },
    tags = { planet = planet }, handler = { [defines.events.on_gui_click] = handlers.open_planet },
  })
  return header, open
end

-- What stops a building (shown orange on its platform's line): waiting for its cooldown or charging
-- does not.
local STOPPED = { ["no-ammo"] = true, ["no-power"] = true, stalled = true, ["no-coils"] = true, empty = true, disabled = true }
-- C.H.E.L.I.O.S.'s cannons by the state their status line shows
local CANNON_DOT = { ready = "green", firing = "green", empty = "yellow", ["no-power"] = "red" }

-- (planets in tags and kept states: the platforms on the move as a plain string)
local function planet_key(planet) return planet == MOVING and "~moving" or planet end
local function key_planet(key) return key == "~moving" and MOVING or key end

local function building_status(entry)
  if entry.kind == "chelios" then
    local state = entry.rec.ready or "empty"
    return { "", T.DOT[CANNON_DOT[state] or "yellow"], " ", { "iosys-gui.chelios-cannon-" .. state } }
  elseif entry.kind == "condenser" then
    local i = info_of(entry.rec)
    return { "", i.dot, " ", i.label }
  end
  return W.get(entry.kind).gui_building_status(entry.rec, entry.status, UI)
end

local function building_detail(entry)
  if entry.kind == "chelios" then
    return "[fluid=" .. S.PHOTONS .. "] " .. S.count_text(math.floor(entry.rec.entity.get_fluid_count(S.PHOTONS) + 0.5))
  elseif entry.kind == "condenser" then
    local i = info_of(entry.rec)
    if i.infinite then return "[fluid=" .. S.PHOTONS .. "] ∞" end
    return "[fluid=" .. S.PHOTONS .. "] " .. S.count_text(i.photons) .. "/" .. S.count_text(i.storage)
  end
  return W.get(entry.kind).gui_building_detail(entry.rec, UI)
end

-- C.H.E.L.I.O.S.'s cannons: ready (photons in them, or firing) and what keeps the others.
local function beam_counts(b)
  return { ready = b.ready, empty = b.empty, ["no-power"] = b["no-power"] }
end

-- The buildings of a planet grouped by platform: { [surface index] = { surface, entries, acc (what
-- each strike weapon adds up there), cannons, cannons_ready, stopped } } and their order by name.
local function platforms_of(g, with_hub)
  local plats, order = {}, {}
  for _, entry in pairs(g.buildings) do
    local si = entry.si
    local p = plats[si]
    if not p then
      p = { surface = entry.rec.entity.surface, entries = {}, acc = {}, cannons = 0, cannons_ready = 0, stopped = false }
      plats[si] = p
      order[#order + 1] = si
    end
    p.entries[#p.entries + 1] = entry
    if STOPPED[entry.status] then p.stopped = true end
    if entry.kind == "chelios" then
      p.cannons = p.cannons + 1
      if entry.status == "ready" then p.cannons_ready = p.cannons_ready + 1 end
    elseif entry.kind == "condenser" then
      if entry.virtual then p.cannons, p.cannons_ready = p.cannons + entry.virtual, p.cannons_ready + entry.virtual end
    else
      p.acc[entry.kind] = p.acc[entry.kind] or {}
      W.get(entry.kind).gui_platform_add(p.acc[entry.kind], entry.rec, entry.status,
        { with_hub = with_hub, platform = p, hub_contents = hub_contents, rod_list = rods_of })
    end
  end
  local function name(si) return plats[si].surface.platform and plats[si].surface.platform.name or "" end
  table.sort(order, function(a, b) return name(a) < name(b) end)
  return plats, order
end

local ORANGE = "[color=255,160,60]"

-- Under a planet's weapons: "Platforms N" (folded at first; stopped ones counted in orange), and
-- when it is open a line for each platform (folded: what it has; open: each building).
local function platform_list(box, player, planet, g, with_hub)
  local st = TG.state(player)
  local key = planet_key(planet)
  local open = st.gui_platlist and st.gui_platlist[key] or false
  local plats, order
  local count, stopped = 0, 0
  if open then
    plats, order = platforms_of(g, with_hub)
    count = #order
    for _, si in ipairs(order) do if plats[si].stopped then stopped = stopped + 1 end end
  else
    -- folded (this is drawn every second): only how many there are and how many stopped, without
    -- what each building has
    local seen = {}
    for _, entry in pairs(g.buildings) do
      local was = seen[entry.si]
      if was == nil then count = count + 1; was = false end
      if not was and STOPPED[entry.status] then was = true; stopped = stopped + 1 end
      seen[entry.si] = was
    end
  end
  if count == 0 then return end
  local row = box.add({ type = "flow", direction = "horizontal" })
  row.style.vertical_align = "center"
  row.style.top_margin = 2
  add(row, {
    type = "sprite-button", sprite = open and "utility/collapse" or "utility/expand", style = "frame_action_button",
    tooltip = { open and "iosys-gui.collapse" or "iosys-gui.expand" },
    tags = { planet = key }, handler = { [defines.events.on_gui_click] = handlers.toggle_platlist },
  })
  local caption = { "", { "iosys-gui.platforms-line", count } }
  if stopped > 0 then
    caption[#caption + 1] = "  " .. ORANGE
    caption[#caption + 1] = { "iosys-gui.platforms-stopped", stopped }
    caption[#caption + 1] = "[/color]"
  end
  row.add({ type = "label", caption = caption })
  if not open then return end
  for _, si in ipairs(order) do
    local p = plats[si]
    -- folded unless opened (st.gui_unfolded)
    local folded = not (st.gui_unfolded and st.gui_unfolded[si])
    local header = box.add({ type = "flow", direction = "horizontal" })
    header.style.vertical_align = "center"
    header.style.left_margin = 20
    add(header, {
      type = "sprite-button", sprite = folded and "utility/expand" or "utility/collapse", style = "frame_action_button",
      tooltip = { folded and "iosys-gui.expand" or "iosys-gui.collapse" },
      tags = { surface = si }, handler = { [defines.events.on_gui_click] = handlers.toggle_platform },
    })
    local first_e = p.entries[1].rec.entity
    local name = p.surface.platform and p.surface.platform.name or p.surface.name
    add(header, {
      type = "button", caption = p.stopped and (ORANGE .. name .. "[/color]") or name, style = "list_box_item",
      tooltip = with_kills({ "iosys-gui.platform-tooltip" }, KL.platform(player.force.index, si)),
      tags = { unit = first_e.unit_number },
      handler = { [defines.events.on_gui_click] = handlers.go_building },
    })
    -- each weapon: [building] ready/total, then what it has (rods by kind, bolts)
    local sum = { "" }
    for _, weapon in ipairs(W.strike_weapons()) do
      if p.acc[weapon] then
        if #sum > 1 then sum[#sum + 1] = " · " end
        for _, s in ipairs(W.get(weapon).gui_platform_sum(p.acc[weapon], UI)) do sum[#sum + 1] = s end
      end
    end
    if p.cannons > 0 then
      if #sum > 1 then sum[#sum + 1] = " · " end
      sum[#sum + 1] = S.weapon_icon("chelios") .. " " .. p.cannons_ready .. "/" .. p.cannons
    end
    icon_line(header, sum, { "iosys-gui.platform-sum-tooltip" })
    if not folded then
      local tbl = box.add({ type = "table", column_count = 3 })
      tbl.style.horizontal_spacing = 8
      tbl.style.left_margin = 48
      for _, entry in pairs(p.entries) do
        local e = entry.rec.entity
        local tip = { "", e.localised_name, " (", e.quality.localised_name, ")" }
        local extra = W.defs[entry.kind] and W.get(entry.kind).gui_building_tip and W.get(entry.kind).gui_building_tip(entry.rec)
        if extra then
          tip[#tip + 1] = "\n"
          tip[#tip + 1] = extra
        end
        add(tbl, { type = "label", caption = "[img=entity/" .. e.name .. "][quality=" .. e.quality.name .. "]", tooltip = tip })
        tbl.add({ type = "label", caption = building_status(entry) })
        tbl.add({ type = "label", caption = building_detail(entry) })
      end
    end
  end
end

-- The weapons tab: the kill records' button on top; then each planet (the one looked at open, the
-- others folded): each weapon's ready/total and what it has, then its platforms.
local function view_weapons(content, player, groups)
  if not next(groups) then
    label(content, { "iosys-gui.no-weapons" })
    return
  end
  local with_hub = true -- (the rods in the hubs too; a setting before 2.0.0)
  for _, planet in pairs(sorted_planets(groups, player)) do
    local g = groups[planet]
    local box = section(content)
    local open = true
    if planet == MOVING then
      label(box, { "iosys-gui.moving-header" }, "caption_label")
    else
      local header
      header, open = planet_header(box, player, "planet", planet,
        with_kills({ "iosys-gui.planet-tooltip" }, KL.planet(player.force.index, planet)))
      if g.queued then header.add({ type = "label", caption = { "iosys-gui.queued", g.queued } }) end
      if not open then icon_line(header, planet_summary(g)) end
    end
    if open then
      for _, weapon in ipairs(W.strike_weapons()) do
        if next(g[weapon]) then
          local def = W.get(weapon)
          icon_line(box, { "", S.weapon_icon(weapon), " ", status_line(g[weapon], def.reasons) })
          second_line(box, def.gui_planet_line(g, UI))
        end
      end
      if g.beam then
        icon_line(box, { "", S.weapon_icon("chelios"), " ", status_line(beam_counts(g.beam), { "empty", "no-power" }) })
        if g.beam_photons then second_line(box, "[fluid=" .. S.PHOTONS .. "] " .. S.count_text(g.beam_photons)) end
      end
      platform_list(box, player, planet, g, with_hub)
    end
  end
end

-- Kill records (the weapons tab's button, or a right click on its tab): one row per planet or
-- platform, one column per ammo kind that has any kills, a total column (with several kinds) and a
-- total row (with several rows), in a framed table. Returns whether there was anything to show.
local HEAD = "[font=default-bold][color=255,230,192]"
local HEAD_END = "[/color][/font]"
local function kills_table(content, rows, first_header)
  local kinds = {}
  for _, kind in ipairs(KL.KINDS) do
    for _, r in ipairs(rows) do
      if (r.per[kind] or 0) > 0 then kinds[#kinds + 1] = kind; break end
    end
  end
  if #kinds == 0 then return false end
  local with_total = #kinds > 1
  local box = content.add({ type = "frame", style = "inside_deep_frame", direction = "vertical" })
  box.style.padding = 4
  box.style.top_margin = 4
  local columns = 1 + #kinds + (with_total and 1 or 0)
  local tbl = box.add({
    type = "table", column_count = columns,
    draw_horizontal_lines = true, draw_horizontal_line_after_headers = true,
  })
  tbl.style.horizontal_spacing = 16
  tbl.style.vertical_spacing = 4
  tbl.style.left_padding = 4
  tbl.style.right_padding = 4
  for c = 2, columns do tbl.style.column_alignments[c] = "right" end
  local function cell(caption, tooltip, numeric)
    local l = tbl.add({ type = "label", caption = caption, tooltip = tooltip })
    if numeric then l.style.minimal_width = 36; l.style.horizontal_align = "right" end
  end
  local function bold(n) return "[font=default-bold]" .. n .. "[/font]" end
  local function num(n) return n > 0 and tostring(n) or "-" end
  -- header
  cell({ "", HEAD, first_header, HEAD_END })
  for _, kind in ipairs(kinds) do cell(KIND_ICON[kind], kind_name(kind), true) end
  if with_total then cell({ "", HEAD, { "iosys-gui.kills-total" }, HEAD_END }, nil, true) end
  -- rows
  local sums, grand = {}, 0
  for _, r in ipairs(rows) do
    cell(r.caption)
    local row_total = 0
    for _, kind in ipairs(kinds) do
      local n = r.per[kind] or 0
      row_total = row_total + n
      sums[kind] = (sums[kind] or 0) + n
      cell(num(n), nil, true)
    end
    grand = grand + row_total
    if with_total then cell(bold(row_total), nil, true) end
  end
  -- total row
  if #rows > 1 then
    cell({ "", HEAD, { "iosys-gui.kills-total" }, HEAD_END })
    for _, kind in ipairs(kinds) do cell(bold(num(sums[kind])), nil, true) end
    if with_total then cell(bold(grand), nil, true) end
  end
  return true
end

-- By planet, then by platform; a button back to the weapons.
local function view_kills(content, player)
  local top = content.add({ type = "flow", direction = "horizontal" })
  top.style.vertical_align = "center"
  add(top, {
    type = "button", caption = { "iosys-gui.back-weapons" }, style_mods = { minimal_width = 0, height = 24 },
    handler = { [defines.events.on_gui_click] = handlers.toggle_kills },
  })
  top.add({ type = "label", caption = { "iosys-gui.kills-title" }, style = "caption_label" })
  local all = KL.all(player.force.index)
  local list = {}
  for planet in pairs(all.planets) do list[#list + 1] = planet end
  sort_planets(list, player)
  local rows = {}
  for _, planet in ipairs(list) do rows[#rows + 1] = { caption = planet_caption(planet), per = all.planets[planet] } end
  if not kills_table(content, rows, { "iosys-gui.kills-col-planet" }) then
    label(content, { "iosys-gui.kills-none" })
    return
  end
  rows = {}
  for si, per in pairs(all.platforms) do
    local surface = game.surfaces[si]
    local platform = surface and surface.platform
    if platform then rows[#rows + 1] = { caption = platform.name, per = per } end
  end
  table.sort(rows, function(a, b) return a.caption < b.caption end)
  kills_table(content, rows, { "iosys-gui.kills-col-platform" })
end

local function order_weapon(o)
  return W.get(o.weapon).queue_icon(o)
end

local function eta_text(t)
  if t == false or t == nil then return { "iosys-gui.eta-unknown" } end
  return { "iosys-gui.eta", seconds(t) }
end

local QUEUE_LIST_MAX = 50 -- targets listed when an area order is opened

local function map_button(parent, surface_index, pos)
  add(parent, {
    type = "sprite-button", sprite = "utility/map", style = "mini_button", tooltip = { "iosys-gui.show-location" },
    tags = { surface = surface_index, x = pos.x, y = pos.y }, handler = { [defines.events.on_gui_click] = handlers.go_position },
  })
end

local function view_queue(content, player)
  local force = player.force
  local any = false
  -- each player picks whether their own orders wait in the queue
  local top = TG.state(player)
  local row = content.add({ type = "flow", direction = "horizontal" })
  row.style.vertical_align = "center"
  add(row, {
    type = "checkbox", caption = { "iosys-gui.use-queue" }, tooltip = { "iosys-gui.use-queue-tooltip" },
    state = not top.queue_off, handler = { [defines.events.on_gui_checked_state_changed] = handlers.use_queue },
  })
  local gap = row.add({ type = "empty-widget" })
  gap.style.horizontally_stretchable = true
  -- pause / resume the player's own orders (only while their orders can wait in the queue);
  -- right-aligned like the cancel-all buttons below, and shown pressed while paused
  local paused = top.queue_paused and true or false
  add(row, {
    type = "sprite-button", sprite = paused and "utility/play" or "utility/pause", style = "tool_button",
    toggled = paused, enabled = O.queue_allowed(force, player),
    tooltip = { paused and "iosys-gui.resume-tooltip" or "iosys-gui.pause-tooltip" },
    handler = { [defines.events.on_gui_click] = handlers.toggle_pause },
  })
  -- (whether C.H.E.L.I.O.S.'s beams evaporate resources is picked on the designator HUD now)
  local planets = {}
  for planet in pairs(storage.queues[force.index] or {}) do planets[planet] = true end
  -- C.H.E.L.I.O.S. sweeps and hunts
  for _, list in pairs(storage.beam_tasks or {}) do
    for _, t in ipairs(list) do if t.force == force.index then planets[t.planet] = true end end
  end
  local inbound = {}
  for _, s in pairs(storage.strikes) do
    if s.force_index == force.index then
      local planet = U.surface_planet(game.surfaces[s.surface_index])
      if planet then inbound[planet] = inbound[planet] or {}; table.insert(inbound[planet], s); planets[planet] = true end
    end
  end
  local list = {}
  for planet in pairs(planets) do list[#list + 1] = planet end
  sort_planets(list, player)
  for _, planet in pairs(list) do
    local orders = O.orders(force.index, planet)
    local strikes = inbound[planet] or {}
    local tasks = storage.beam_tasks and BM.tasks(force.index, planet) or {}
    if #orders > 0 or #strikes > 0 or #tasks > 0 then
      any = true
      -- a box for each planet, its line as in the other tabs (folded: what waits, by weapon) with
      -- the cancel-all button at its end
      local box = section(content)
      local header, open = planet_header(box, player, "queue", planet)
      if not open then
        local count = {}
        for _, o in pairs(orders) do count[o.weapon] = (count[o.weapon] or 0) + 1 end
        if #tasks > 0 then count.chelios = (count.chelios or 0) + #tasks end
        for _, st in pairs(strikes) do
          local w = st.weapon or "kinetic"
          count[w] = (count[w] or 0) + 1
        end
        local sum = { "" }
        for _, w in ipairs(S.WEAPONS) do
          if count[w] and S.WEAPON_INFO[w] then
            if #sum > 1 then sum[#sum + 1] = " · " end
            sum[#sum + 1] = S.weapon_icon(w) .. " " .. count[w]
          end
        end
        if #sum > 1 then icon_line(header, sum) end
      end
      local filler = header.add({ type = "empty-widget" })
      filler.style.horizontally_stretchable = true
      if #orders > 0 or #tasks > 0 then
        add(header, {
          type = "sprite-button", sprite = "utility/trash", style = "tool_button_red", tooltip = { "iosys-gui.cancel-all" },
          tags = { planet = planet }, handler = { [defines.events.on_gui_click] = handlers.cancel_planet },
        })
      end
      local tbl = box.add({ type = "table", column_count = 4 })
      tbl.style.horizontal_spacing = 8
      tbl.style.left_margin = 12
      tbl.visible = open
      local st = TG.state(player)
      st.queue_open = st.queue_open or {}
      local etas = open and O.estimate(force, planet) or {} -- (folded: not shown, so not worked out)
      for _, o in pairs(orders) do
        local icon, name = order_weapon(o)
        local left = #o.targets - o.next + 1
        local list = etas[o.id] or {}
        local paused = O.paused(o)
        local open = left > 1 and st.queue_open[o.id]
        tbl.add({ type = "label", caption = icon, tooltip = name })
        tbl.add({ type = "label", caption = { "iosys-gui.remaining", left, #o.targets } })
        -- why it waits, and roughly when the next (and, for several, the last) target lands;
        -- a paused order has no times
        local when
        if paused then
          when = { "iosys-reason.paused" }
        else
          when = { "", U.status_text("iosys-reason.", o.status or "no-weapon") }
          -- (a weapon that tells no time: the Asteroid Slinger, waiting for a catch)
          if not W.get(o.weapon).no_eta then
            when[#when + 1] = " · "
            when[#when + 1] = eta_text(list[1])
            if left > 1 then when[#when + 1] = { "iosys-gui.eta-last", eta_text(list[#list]) } end
          end
        end
        tbl.add({ type = "label", caption = when })
        local flow = tbl.add({ type = "flow", direction = "horizontal" })
        if left > 1 then
          -- dark arrows on the light mini buttons (the game has no dark "expand" arrow: the mod's own)
          add(flow, {
            type = "sprite-button", sprite = open and "utility/collapse_dark" or "iosys-expand-dark", style = "mini_button",
            tooltip = { open and "iosys-gui.collapse" or "iosys-gui.expand" },
            tags = { id = o.id }, handler = { [defines.events.on_gui_click] = handlers.toggle_order },
          })
        end
        map_button(flow, o.surface_index, o.targets[o.next] or o.center)
        -- cancelling is red, like the cancel-all button, and as small as the other buttons of the row
        add(flow, {
          type = "sprite-button", sprite = "utility/close", style = "mini_tool_button_red", tooltip = { "iosys-gui.cancel" },
          tags = { planet = planet, id = o.id }, handler = { [defines.events.on_gui_click] = handlers.cancel_order },
        })
        if open then
          for k = 1, math.min(left, QUEUE_LIST_MAX) do
            local t = o.targets[o.next + k - 1]
            tbl.add({ type = "label", caption = "" })
            tbl.add({ type = "label", caption = { "iosys-gui.target-n", k } })
            tbl.add({ type = "label", caption = paused and { "iosys-reason.paused" } or eta_text(list[k]) })
            local f2 = tbl.add({ type = "flow", direction = "horizontal" })
            map_button(f2, o.surface_index, t)
          end
          if left > QUEUE_LIST_MAX then
            tbl.add({ type = "label", caption = "" })
            tbl.add({ type = "label", caption = { "iosys-gui.more", left - QUEUE_LIST_MAX } })
            tbl.add({ type = "label", caption = "" })
            tbl.add({ type = "label", caption = "" })
          end
        end
      end
      -- C.H.E.L.I.O.S.: a sweep (its time left) or a hunt (enemies left), going on or waiting
      for _, q in ipairs(tasks) do
        local t = q.task
        tbl.add({ type = "label", caption = S.weapon_icon("chelios"), tooltip = S.weapon_name("chelios") })
        if t.kind == "hunt" then
          local left, total = BM.hunt_left(t)
          tbl.add({ type = "label", caption = { t.melt and "iosys-gui.chelios-task-melt" or "iosys-gui.chelios-task-hunt", left, total } })
        elseif t.evap then
          tbl.add({ type = "label", caption = { "iosys-gui.chelios-task-evap", t.evap.left } })
        else
          tbl.add({ type = "label", caption = { "iosys-gui.chelios-task-sweep" } })
        end
        local when
        if not q.first then when = { "iosys-gui.chelios-task-waiting" }
        elseif t.lifted == "paused" then when = { "iosys-reason.paused" }
        elseif t.lifted == "hold" then when = { "iosys-gui.chelios-task-hold" }
        elseif t.kind == "sweep" and t.path and not t.evap then
          when = { "", { "iosys-gui.chelios-task-running" }, " · ", eta_text(BM.task_eta(t)) }
        else
          when = { "iosys-gui.chelios-task-running" }
        end
        tbl.add({ type = "label", caption = when })
        local flow = tbl.add({ type = "flow", direction = "horizontal" })
        local a = t.area
        map_button(flow, t.surface, { x = (a.left_top.x + a.right_bottom.x) / 2, y = (a.left_top.y + a.right_bottom.y) / 2 })
        add(flow, {
          type = "sprite-button", sprite = "utility/close", style = "mini_tool_button_red", tooltip = { "iosys-gui.cancel" },
          tags = { owner = t.player, id = t.id }, handler = { [defines.events.on_gui_click] = handlers.cancel_beam_task },
        })
      end
      for _, s in pairs(strikes) do
        -- (an asteroid falling: no item)
        local rock = s.weapon == "slinger" and s.asteroid and prototypes.entity[s.asteroid]
        if rock then tbl.add({ type = "label", caption = "[entity=" .. rock.name .. "]", tooltip = rock.localised_name })
        else tbl.add({ type = "label", caption = "[item=" .. s.ammo .. "]", tooltip = { "item-name." .. s.ammo } }) end
        tbl.add({ type = "label", caption = "↓" })
        tbl.add({ type = "label", caption = { "iosys-gui.impact-in", seconds(s.impact_tick - game.tick) } })
        local flow = tbl.add({ type = "flow", direction = "horizontal" })
        map_button(flow, s.surface_index, s.position)
      end
    end
  end
  if not any then label(content, { "iosys-gui.queue-empty" }) end
end

------------------------------------------------------------------------------------------------
-- Panel
------------------------------------------------------------------------------------------------
local VIEWS = { "planet", "gazer", "auto", "queue" }

------------------------------------------------------------------------------------------------
-- Gazer tab: each orbit's gazer (stored energy, radars, observation power, time in sight) and the
-- chunks being lit now
------------------------------------------------------------------------------------------------
local function gazer_on(force)
  return prototypes.entity[S.GAZER] ~= nil and U.researched(force, S.TECH_GAZER)
end

-- A section of the gazer tab: a thin border with its title.
local function button_row(parent)
  local row = parent.add({ type = "flow", direction = "horizontal" })
  row.style.vertical_align = "center"
  return row
end

-- The planets the force has weapons over (their strike buildings, C.H.E.L.I.O.S.'s cannons), added
-- to planets: the recon and automatic strike tabs show them without an observatory too.
local function weapon_planets(force, planets)
  local function put(e)
    if e.valid and e.force == force then
      local planet = U.orbit_planet(e.surface)
      if planet then planets[planet] = true end
    end
  end
  for _, weapon in ipairs(W.strike_weapons()) do
    for _, rec in pairs(W.get(weapon).records()) do put(rec.entity) end
  end
  for _, k in pairs(storage.cannons or {}) do put(k.entity) end
  return planets
end

local function view_gazer(content, player)
  local force = player.force
  local st = TG.state(player)
  local planets = {}
  for _, g in pairs(storage.gazers or {}) do
    local e = g.entity
    if e.valid and e.force == force then planets[U.orbit_planet(e.surface) or MOVING] = true end
  end
  for _, rec in pairs(storage.gazer_zones or {}) do
    if rec.force_index == force.index and next(rec.zones) then planets[rec.planet] = true end
  end
  weapon_planets(force, planets)
  local lit_by = {}
  for _, lit in pairs(storage.gazer_lit or {}) do
    if lit.force_index == force.index then
      lit_by[lit.planet] = lit_by[lit.planet] or {}
      table.insert(lit_by[lit.planet], lit)
      planets[lit.planet] = true
    end
  end
  local list = {}
  for planet in pairs(planets) do list[#list + 1] = planet end
  sort_planets(list, player)
  if #list == 0 then label(content, { "iosys-gui.gazer-none" }); return end
  -- whether L.U.M.E.N. lights where the force strikes (one for the whole force: the gaze power is theirs)
  add(content, {
    type = "checkbox", caption = { "iosys-gui.strike-light" }, tooltip = { "iosys-gui.strike-light-tooltip" },
    state = G.light_on(player.force), handler = { [defines.events.on_gui_checked_state_changed] = handlers.beam_light },
  })
  -- (inside a planet's box: a title, and what belongs to it a little to the right)
  local function part(box, title)
    local head = box.add({ type = "label", caption = title, style = "caption_label" })
    -- (room above the titles after the first, which sits right under the planet's line)
    if #box.children > 2 then head.style.top_margin = 8 end
    local flow = box.add({ type = "flow", direction = "vertical" })
    flow.style.left_margin = 12
    flow.style.horizontally_stretchable = true
    return flow
  end
  for _, planet in ipairs(list) do
    -- one box for each planet (as in the other views), with the planet's line on top: a button to
    -- fold it, its name, and when folded what it has in one line
    local pbox = section(content)
    local open = true
    if planet == MOVING then
      label(pbox, { "iosys-gui.moving-header" }, "caption_label")
    else
      local header
      header, open = planet_header(pbox, player, "gazer", planet)
      if not open then
        local s, reason = G.system(force, planet)
        local why = reason == "no-gazer" and { "", "  ", ORANGE, { "iosys-gui.gazer-missing" }, "[/color]" }
          or { "", "  ", { "iosys-msg.gazer-" .. tostring(reason) } }
        header.add({ type = "label", caption = s and { "iosys-gui.gazer-folded", S.count_text(s.free), S.count_text(s.total), S.count_text(s.held) }
          or why })
      end
    end
    if planet ~= MOVING and open then
      -- gaze power: a bar of what is left, the numbers, and each gazer platform
      local s, reason, raw = G.system(force, planet)
      local info = s or raw
      -- (how long an exploration lights its chunks: on the title's line, in a plain font)
      local title = { "", S.weapon_icon("gazer"), " ", { "iosys-gui.gazer-section-power" } }
      if s and info and #info.gazers > 0 then
        title[#title + 1] = "[font=default][color=255,255,255] · "
        title[#title + 1] = { "iosys-gui.gazer-time-line", math.floor(s.ticks / 60) }
        title[#title + 1] = "[/color][/font]"
      end
      local box = part(pbox, title)
      if info and #info.gazers > 0 then
        if s then
          local row = button_row(box)
          local bar = row.add({ type = "progressbar", value = s.total > 0 and math.min(1, s.free / s.total) or 0 })
          bar.style.width = 120
          bar.style.color = { 0.35, 0.8, 1 }
          -- "[left/most] +recovery/s", the first part bold
          local rate = s.recover_inf and "∞" or string.format("%g", math.floor(s.recover * 10 + 0.5) / 10)
          row.add({ type = "label", caption = { "iosys-gui.gazer-power-line", S.count_text(s.free), S.count_text(s.total), rate } })
        else
          label(box, { "", "[color=255,90,70]", { "iosys-msg.gazer-" .. reason }, "[/color]" })
        end
        local tbl = box.add({ type = "table", column_count = 2 })
        tbl.style.horizontal_spacing = 12
        for _, g in ipairs(info.gazers) do
          local e = g.entity
          local icon = "[img=entity/" .. e.name .. "][quality=" .. e.quality.name .. "]"
          local platform = e.surface.platform
          local value
          if g.infinite then value = G.test_text(g)
          elseif g.on then value = { "iosys-gui.gazer-status", math.floor((g.gaze or 0) + 1e-6), math.floor((g.max or g.cap or 0) + 1e-6), g.radars or 0 }
          else value = { "", "[color=255,90,70]", { "iosys-msg.gazer-no-power" }, "[/color]" } end
          -- its platform's name as a button to it (as in the weapons tab)
          local who = tbl.add({ type = "flow", direction = "horizontal" })
          who.style.vertical_align = "center"
          who.add({ type = "label", caption = icon })
          if platform then
            add(who, {
              type = "button", caption = platform.name, style = "list_box_item", tooltip = { "iosys-gui.platform-tooltip" },
              tags = { unit = e.unit_number }, handler = { [defines.events.on_gui_click] = handlers.go_building },
            })
          end
          tbl.add({ type = "label", caption = value })
        end
      else
        label(box, { "", ORANGE, { "iosys-gui.gazer-missing" }, "[/color]" })
      end
      -- (automatic strikes have their own view: right click on this tab, view_auto below)
      -- the zones of continuous coverage: name and size, then its place on the map, a new name,
      -- and taking it away
      local surface = game.planets[planet] and game.planets[planet].surface
      local rec = surface and Z.get(force, surface)
      if rec and next(rec.zones) then
        local held = storage.gazer_held[force.index .. ":" .. planet] or 0
        local zbox = part(pbox, { "", S.GAZER_MODE_ICON.watch, " ", S.shot_text("watch", { "iosys-gui.zones-header", held }) })
        local zones = {}
        for _, zone in pairs(rec.zones) do zones[#zones + 1] = zone end
        table.sort(zones, function(a, b) return a.id < b.id end)
        for _, zone in ipairs(zones) do
          local row = button_row(zbox)
          -- (a paused zone says so with its pause button pressed in, not in words)
          row.add({ type = "label", caption = { (zone.off and not zone.paused) and "iosys-gui.zone-row-off" or "iosys-gui.zone-row", Z.name(zone), zone.count } })
          map_button(row, rec.surface_index, zone.center)
          local tags = { surface = rec.surface_index, zone = zone.id }
          -- pause or resume (the force's: everyone sees the same)
          add(row, {
            type = "sprite-button", sprite = "utility/pause", style = "mini_button", toggled = zone.paused and true or false,
            tooltip = { zone.paused and "iosys-gui.zone-resume" or "iosys-gui.zone-pause" },
            tags = tags, handler = { [defines.events.on_gui_click] = handlers.zone_pause },
          })
          add(row, {
            type = "sprite-button", sprite = "utility/rename_icon", style = "mini_button", tooltip = { "iosys-gui.zone-rename" },
            tags = tags, handler = { [defines.events.on_gui_click] = handlers.zone_rename },
          })
          add(row, {
            type = "sprite-button", sprite = "utility/trash", style = "mini_button", tooltip = { "iosys-gui.zone-remove" },
            tags = tags, handler = { [defines.events.on_gui_click] = handlers.zone_remove },
          })
        end
      end
    end
    -- exploration going on over this planet, as one line: how many orders, their chunks in sight,
    -- chunks still to be made, and the longest time left (the map button goes to the newest)
    local lits = lit_by[planet]
    if lits and open then
      local chunks, pending, longest, newest = 0, 0, 0, lits[1]
      for _, lit in ipairs(lits) do
        local seen, waiting, left = G.lit_state(lit, game.tick)
        chunks, pending, longest = chunks + seen, pending + waiting, math.max(longest, left)
        if lit.id > newest.id then newest = lit end
      end
      local lbox = part(pbox, { "", S.GAZER_MODE_ICON.explore, " ", S.shot_text("explore", { "iosys-gui.gazer-lit-title" }) })
      local row = button_row(lbox)
      local text = pending > 0 and { "iosys-gui.gazer-lit-sum-waiting", #lits, chunks, seconds(longest), pending }
        or { "iosys-gui.gazer-lit-sum", #lits, chunks, seconds(longest) }
      row.add({ type = "label", caption = text })
      map_button(row, newest.surface_index, newest.center)
      add(row, {
        type = "sprite-button", sprite = "utility/trash", style = "mini_button", tooltip = { "iosys-gui.gazer-lit-cancel" },
        tags = { planet = planet }, handler = { [defines.events.on_gui_click] = handlers.lit_cancel },
      })
    end
  end
end

------------------------------------------------------------------------------------------------
-- Automatic strikes tab (after their research): for each planet with a gazer in its orbit or a
-- choice made, the integrated strike and the automatic strikes, a line for each kind of enemy with
-- what fires at it (a drop-down list) and what it is doing. Its settings button shows the ammo the
-- automatic strikes keep (and back). The tab is not built again every second: only the texts that
-- change (tagged dyn) are written again, so an open list stays open; it is built again when what
-- can be chosen changes (st.gui_auto_shape).
------------------------------------------------------------------------------------------------
local WARN = ORANGE

local function auto_planets(force, player)
  local planets = {}
  for _, g in pairs(storage.gazers or {}) do
    local e = g.entity
    local planet = e.valid and e.force == force and U.orbit_planet(e.surface)
    if planet then planets[planet] = true end
  end
  local prefix = force.index .. ":"
  for k in pairs(storage.gazer_auto and storage.gazer_auto.pick or {}) do
    if k:sub(1, #prefix) == prefix then planets[k:sub(#prefix + 1)] = true end
  end
  weapon_planets(force, planets)
  local list = {}
  for planet in pairs(planets) do list[#list + 1] = planet end
  return sort_planets(list, player)
end

-- The drop-down list of a kind: "off", then what may be chosen; the beam chosen while no predictor
-- works is added (and selected) after them, so the line does not read "off" (extra: its index).
local function pick_items(force, planet, which, kind)
  local options = which == "strike" and A.strike_options(force, kind) or A.kind_options(force, kind)
  -- (not "a and b or c": a strike set off would show the automatic strike's choice)
  local choice
  if which == "strike" then choice = (A.strike_choice(force, planet, kind)) else choice = A.choice(force, planet, kind) end
  local items, selected, opts = { { "iosys-gui.auto-off" } }, 1, {}
  for i, o in ipairs(options) do
    items[i + 1] = o.caption
    opts[i] = { weapon = o.weapon, shot = o.shot }
    if choice and choice.weapon == o.weapon and choice.shot == o.shot then selected = i + 1 end
  end
  local extra
  local waiting = A.waits_for_predictor(force, planet, kind, which)
  if waiting and selected == 1 then
    local def = W.get(waiting)
    local shots = def.auto_shots and def.auto_shots(force) or {}
    items[#items + 1] = shots[1] and shots[1].caption or { "", S.weapon_icon(waiting), " ", S.weapon_name(waiting) }
    selected, extra = #items, #items
  end
  return items, selected, extra, opts
end

-- (the settings view's helpers, below with it: the settings view's look counts what they give)
local reserve_weapons, reserve_part

-- What the tab looks like (not what it says): it is built again when this changes.
local function auto_shape(player)
  local force, st = player.force, TG.state(player)
  if st.gui_auto_settings then
    local parts = { "settings", tostring(A.avoids_own(force)) }
    for _, weapon in ipairs(reserve_weapons(force)) do
      parts[#parts + 1] = weapon .. ":" .. math.floor(reserve_part(force, weapon) * 100 + 0.5)
    end
    return table.concat(parts, "|")
  end
  local parts = { "auto", tostring(PR.researched(force)) }
  for _, planet in ipairs(auto_planets(force, player)) do
    local open = planet_open(st, "auto", planet, viewed_planet(player))
    parts[#parts + 1] = planet .. (open and "+" or "-")
    if open then
      for _, which in ipairs({ "strike", "auto" }) do
        for _, kind in ipairs(which == "strike" and A.STRIKE_KINDS or A.kinds(force)) do
          local items, selected, extra = pick_items(force, planet, which, kind)
          parts[#parts + 1] = which .. kind .. #items .. ":" .. selected .. ":" .. tostring(extra)
        end
      end
    end
  end
  return table.concat(parts, "|")
end

-- The texts that change: the planet's line ("h": folded, what is going on; and why nothing could
-- fire) and each kind's line ("strike:kind", "auto:kind").
local AUTO_NOTE_WIDTH = 90 -- (the column of the texts beside the lists: always as wide)
local function auto_texts(force, planet, folded)
  local ground = game.planets[planet] and game.planets[planet].surface
  local doing = A.progress(force, ground)
  local striking = A.strike_progress(force, ground)
  local out = {}
  local _, why = G.system(force, planet)
  local note = why == "no-gazer" and { "iosys-gui.gazer-missing" } or nil
  note = note or (A.ready(force, planet) == 0 and { "iosys-gui.auto-strike-not-ready" } or nil)
  note = note or PR.note(force, planet)
  local h = { "" }
  if folded then
    local places, shots = 0, 0
    for _, p in pairs(doing) do places, shots = places + p.places, shots + p.shots end
    for _, p in pairs(striking) do shots = shots + p.shots end
    if places > 0 then h[#h + 1] = { "iosys-gui.auto-progress", places, shots }
    elseif shots > 0 then h[#h + 1] = { "iosys-gui.strike-progress", shots } end
  end
  if note then h[#h + 1] = { "", "  ", WARN, note, "[/color]" } end
  out.h = h
  -- a line's text beside its list: short (the column keeps its width), what more there is to say
  -- as a ⚠ with the whole of it in the tooltip
  local function put(key, p, note, which, kind)
    local short, tip = { "" }, {}
    if p then
      short[#short + 1] = p.places and { "iosys-gui.auto-progress-short", p.places, p.shots } or { "iosys-gui.strike-progress-short", p.shots }
      tip[#tip + 1] = p.places and { "iosys-gui.auto-progress-tip", p.places, p.shots } or { "iosys-gui.strike-progress-tip", p.shots }
    end
    if note then tip[#tip + 1] = note end
    if A.waits_for_predictor(force, planet, kind, which) then tip[#tip + 1] = { "", "⚠ ", { "iosys-gui.auto-no-predictor" } } end
    if note or #tip > (p and 1 or 0) then short[#short + 1] = { "", " ", WARN, "⚠[/color]" } end
    out[key] = short
    local joined = { "" }
    for i, l in ipairs(tip) do
      if i > 1 then joined[#joined + 1] = "\n" end
      joined[#joined + 1] = l
    end
    out[key .. "#tip"] = #tip > 0 and joined or ""
  end
  for _, kind in ipairs(A.STRIKE_KINDS) do put("strike:" .. kind, striking[kind], nil, "strike", kind) end
  local notes = BA.notes(force, planet) or {}
  notes.demolisher = notes.demolisher or PR.worm_note(force, planet)
  for _, kind in ipairs(A.kinds(force)) do put("auto:" .. kind, doing[kind], notes[kind], "auto", kind) end
  return out
end

-- The weapons the automatic strikes may leave ammo for (those that may be chosen there, in the
-- order of the weapons): the rods, the bolts and the beam's photons.
reserve_weapons = function(force)
  -- (every weapon researched, whether a predictor is at work or not)
  local list = {}
  for _, weapon in ipairs(S.WEAPONS) do
    local def = W.get(weapon)
    if def and def.auto_shots and (def.kept or def.kind == "beam") and next(def.auto_shots(force)) then
      list[#list + 1] = weapon
    end
  end
  return list
end

reserve_part = function(force, weapon)
  if W.get(weapon).kind == "beam" then return BA.reserve(force) end
  return A.reserve(force, weapon)
end

-- Lines joined for a tooltip (a localised string takes 20 parameters at the most, so in parts).
local function joined(lines)
  if #lines == 0 then return nil end
  local out, part = { "" }, nil
  for i, l in ipairs(lines) do
    if not part or #part >= 18 then
      part = { "" }
      out[#out + 1] = part
    end
    if i > 1 then part[#part + 1] = "\n" end
    part[#part + 1] = l
  end
  return out
end

-- What the part left comes to now: over all planets (kept, of total), and a line for each planet
-- that has the weapon.
local function reserve_counts(force, weapon, part, player)
  local def = W.get(weapon)
  local planets = {}
  for name in pairs(game.planets) do planets[#planets + 1] = name end
  sort_planets(planets, player)
  local kept, total, lines = 0, 0, {}
  for _, planet in ipairs(planets) do
    local k, t
    if def.kind == "beam" then
      t = BM.capacity(force, planet) or 0
      k = part * t
    else
      k, t = def.kept(force, planet, part)
    end
    if t > 0 then
      kept, total = kept + k, total + t
      lines[#lines + 1] = { "iosys-gui.auto-reserve-planet", planet_caption(planet), math.floor(k + 0.5), math.floor(t + 0.5) }
    end
  end
  return math.floor(kept + 0.5), math.floor(total + 0.5), lines
end

-- The label beside a weapon's slider: what is left now, over all planets (by planet in its tooltip).
local function reserve_text(el, force, weapon, part, player)
  local kept, total, lines = reserve_counts(force, weapon, part, player)
  local key = W.get(weapon).kind == "beam" and "beam" or weapon
  el.caption = { "iosys-gui.auto-reserve-count-" .. key, kept, total }
  el.tooltip = joined(lines)
end

local function auto_settings_view(content, player)
  local force = player.force
  local top = content.add({ type = "flow", direction = "horizontal" })
  top.style.vertical_align = "center"
  add(top, {
    type = "button", caption = { "iosys-gui.back-auto" }, style_mods = { minimal_width = 0, height = 24 },
    handler = { [defines.events.on_gui_click] = handlers.toggle_auto_settings },
  })
  -- whether the automatic strikes keep clear of our own buildings (one for the whole force)
  add(content, {
    type = "checkbox", caption = { "iosys-gui.auto-avoid-own" }, tooltip = { "iosys-gui.auto-avoid-own-tip" },
    state = A.avoids_own(force), style_mods = { top_margin = 4, bottom_margin = 8 },
    handler = { [defines.events.on_gui_checked_state_changed] = handlers.auto_avoid_own },
  })
  top = content.add({ type = "flow", direction = "horizontal" })
  top.style.vertical_align = "center"
  top.add({ type = "label", caption = { "iosys-gui.auto-reserve-title" }, style = "caption_label" })
  local weapons = reserve_weapons(force)
  if #weapons == 0 then
    label(content, { "iosys-gui.auto-reserve-none" })
    return
  end
  local pad = top.add({ type = "empty-widget" })
  pad.style.horizontally_stretchable = true
  add(top, {
    type = "button", caption = { "iosys-gui.auto-reserve-default" }, style_mods = { minimal_width = 0, height = 24 },
    tooltip = { "iosys-gui.auto-reserve-default-tip", math.floor(S.AUTO_RESERVE * 100 + 0.5) },
    handler = { [defines.events.on_gui_click] = handlers.auto_reserve_default },
  })
  -- the ammo the automatic strikes leave, one slider for each weapon, the same on every planet
  -- (what it comes to under each slider)
  local tbl = content.add({ type = "table", name = "iosys_reserve_table", column_count = 3 })
  tbl.style.horizontal_spacing = 12
  tbl.style.vertical_spacing = 2
  tbl.style.left_margin = 8
  tbl.style.top_margin = 6
  for _, weapon in ipairs(weapons) do
    local beam = W.get(weapon).kind == "beam"
    local tip = { beam and "iosys-gui.auto-reserve-tip" or ("iosys-gui.auto-reserve-tip-" .. weapon) }
    local name = beam and { "iosys-gui.auto-reserve" } or S.weapon_name(weapon)
    tbl.add({ type = "label", caption = { "", S.weapon_icon(weapon), " ", name }, tooltip = tip })
    local part = reserve_part(force, weapon)
    local percent = math.floor(part * 100 + 0.5)
    add(tbl, {
      type = "slider", minimum_value = 0, maximum_value = 100, value = percent,
      value_step = S.CHELIOS.auto_reserve_step, tooltip = tip, tags = { weapon = weapon },
      handler = { [defines.events.on_gui_value_changed] = handlers.auto_reserve },
    })
    local shown = tbl.add({ type = "label", name = "iosys_reserve_pct_" .. weapon, caption = percent .. "%" })
    shown.style.minimal_width = 40
    tbl.add({ type = "empty-widget" })
    local count = tbl.add({ type = "label", name = "iosys_reserve_count_" .. weapon })
    count.style.bottom_margin = 6
    reserve_text(count, force, weapon, part, player)
    tbl.add({ type = "empty-widget" })
  end
end

-- The settings view's counts written again (timed refresh), without building anything.
local function update_reserve(content, player)
  local tbl = content.iosys_reserve_table
  if not (tbl and tbl.valid) then return end
  local force = player.force
  for _, weapon in ipairs(reserve_weapons(force)) do
    local el = tbl["iosys_reserve_count_" .. weapon]
    if el and el.valid then reserve_text(el, force, weapon, reserve_part(force, weapon), player) end
  end
end

local function view_auto(content, player)
  local force = player.force
  local st = TG.state(player)
  if st.gui_auto_settings then auto_settings_view(content, player); return end
  local list = auto_planets(force, player)
  if #list == 0 then label(content, { "iosys-msg.gazer-no-gazer" }); return end
  for _, planet in ipairs(list) do
    local box = section(content)
    local header, open = planet_header(box, player, "auto", planet)
    local texts = auto_texts(force, planet, not open)
    header.add({ type = "label", caption = texts.h, tags = { dyn = "h", planet = planet, folded = not open } })
    if open then
      for _, which in ipairs({ "strike", "auto" }) do
        local tip
        if which == "strike" then
          tip = { "iosys-gui.integrated-strike-tip" }
          if PR.researched(force) then tip = { "", tip, "\n", { "iosys-gui.integrated-predict-tip" } } end
        else
          tip = { "iosys-gui.auto-strike-tip" }
          if PR.researched(force) then tip = { "", tip, "\n", { "iosys-gui.auto-predict-tip" } } end
        end
        local title = box.add({ type = "label", style = "caption_label", tooltip = tip,
          caption = { which == "strike" and "iosys-gui.integrated-strike" or "iosys-gui.auto-strike" } })
        title.style.top_margin = 4
        local tbl = box.add({ type = "table", column_count = 3 })
        tbl.style.horizontal_spacing = 8
        tbl.style.vertical_spacing = 2
        tbl.style.left_margin = 12
        for _, kind in ipairs(which == "strike" and A.STRIKE_KINDS or A.kinds(force)) do
          tbl.add({ type = "label", caption = { "iosys-gui.auto-kind-" .. kind }, tooltip = tip })
          local items, selected, extra, opts = pick_items(force, planet, which, kind)
          add(tbl, {
            type = "drop-down", items = items, selected_index = selected, style_mods = { width = 140 },
            tags = { planet = planet, kind = kind, which = which, extra = extra, opts = opts },
            handler = { [defines.events.on_gui_selection_state_changed] = handlers.auto_pick },
          })
          local key = which .. ":" .. kind
          local l = tbl.add({ type = "label", caption = texts[key], tooltip = texts[key .. "#tip"], tags = { dyn = key, planet = planet } })
          l.style.width = AUTO_NOTE_WIDTH
        end
      end
    end
  end
end

-- Writes the texts again (the tab's elements tagged dyn, and their tooltips), without building anything.
local function update_auto(content, player)
  local force = player.force
  local cache = {}
  local function walk(el)
    for _, child in ipairs(el.children) do
      local tags = child.tags
      if tags and tags.dyn and tags.planet then
        local ck = tags.planet .. (tags.folded and "-" or "+")
        cache[ck] = cache[ck] or auto_texts(force, tags.planet, tags.folded == true)
        local text = cache[ck][tags.dyn]
        if text then child.caption = text end
        local tip = cache[ck][tags.dyn .. "#tip"]
        if tip then child.tooltip = tip end
      end
      walk(child)
    end
  end
  walk(content)
end

-- The window sits in the top-left mod panel (pushed aside by remote view) unless the player
-- pulls it out to move it freely; the reset button puts it back.
local function panel(player)
  return mod_gui.get_frame_flow(player).iosys_status or player.gui.screen.iosys_status
end


------------------------------------------------------------------------------------------------
-- The plan of a tab. The weapons, kill records, recon and queue tabs are not built in the window
-- straight away: their views draw on a plan first (plain tables that take add, style and tags like
-- an element), which is compared with the plan of the last refresh (kept in the player's state, so
-- that every player of a multiplayer game does the same). Nothing changed: the window is left
-- alone. Only texts, icons or states changed: those are written on the elements there are. What is
-- there changed (a line more, another style): only the children of the element it changed under
-- are built again. A button that is being pressed is still there when the mouse is let go, which
-- building the tab again every second took away (the click was lost).
------------------------------------------------------------------------------------------------
-- what is written again on an element as it is (anything else that differs: built again)
local PLAN_PATCH = {
  caption = true, tooltip = true, sprite = true, toggled = true, enabled = true, visible = true,
  state = true, value = true, number = true,
}
-- (those that have a plain "nothing": left out or this, the same. The others cannot be taken away
-- from an element or given to one that had none)
local PLAN_DEFAULT = { caption = "", tooltip = "", toggled = false, enabled = true, visible = true }

-- A node of the plan: def (what the element is added with, and what a view sets on it afterwards,
-- as visible), tags, style (what was set on its style), children; the last three only once used.
local plan_meta
local function plan_node(def)
  local d = {}
  local n = { def = d }
  if def then
    for k, v in pairs(def) do if type(k) == "string" then d[k] = v end end
    local tags = d.tags
    if tags then
      local copy = {}
      for k, v in pairs(tags) do copy[k] = v end
      d.tags, n.tags = nil, copy
    end
  end
  return setmetatable(n, plan_meta)
end
plan_meta = {
  __index = function(t, k)
    if k == "add" then
      return function(def)
        local n = plan_node(def)
        local c = t.children
        c[#c + 1] = n
        return n
      end
    elseif k == "valid" then
      return true
    elseif k == "children" or k == "tags" then
      local v = {}
      rawset(t, k, v)
      return v
    elseif k == "style" then
      local v = {}
      if t.def.type == "table" then v.column_alignments = {} end
      rawset(t, k, v)
      return v
    end
    return nil
  end,
  __newindex = function(t, k, v)
    if k == "tags" or k == "children" or k == "style" then rawset(t, k, v) else t.def[k] = v end
  end,
}

-- (plain tables only in the player's state)
local function plan_strip(n)
  local c = rawget(n, "children")
  setmetatable(n, nil)
  if c then
    for i = 1, #c do plan_strip(c[i]) end
  end
end

local function same(a, b)
  if a == b then return true end
  if type(a) ~= "table" or type(b) ~= "table" then return false end
  local n = 0
  for k, v in pairs(a) do
    if not same(v, b[k]) then return false end
    n = n + 1
  end
  for _ in pairs(b) do n = n - 1 end
  return n == 0
end

-- Whether the element of o can stay for n (the same but for what can be written again); what is
-- to be written again on it is marked on n (_p).
local function plan_node_diff(o, n)
  local od, nd = o.def, n.def
  local props
  for k, v in pairs(nd) do
    local ov = od[k]
    if ov ~= v and not same(ov, v) then
      if not PLAN_PATCH[k] then return false end
      if ov == nil then
        local dv = PLAN_DEFAULT[k]
        if dv == nil then return false end
        if dv ~= v then props = props or {}; props[#props + 1] = k end
      else
        props = props or {}
        props[#props + 1] = k
      end
    end
  end
  for k, ov in pairs(od) do
    if nd[k] == nil then
      local dv = PLAN_DEFAULT[k]
      if dv == nil then return false end
      if dv ~= ov then props = props or {}; props[#props + 1] = k end
    end
  end
  local os, ns = o.style, n.style
  if os ~= ns and not same(os, ns) then return false end
  local ot, nt = o.tags, n.tags
  if ot ~= nt and not same(ot or {}, nt or {}) then
    props = props or {}
    props[#props + 1] = "tags"
  end
  n._p = props
  return true
end

-- Marks under n what is to be done to the elements under o's (o's own can stay): _r its children
-- built again, _s something to do further down. Returns whether there is anything, n's own _p too.
local function plan_diff(o, n)
  local oc, nc = o.children, n.children
  local count = nc and #nc or 0
  if (oc and #oc or 0) ~= count then
    n._r = true
    return true
  end
  for i = 1, count do
    if not plan_node_diff(oc[i], nc[i]) then
      n._r = true
      return true
    end
  end
  local sub = false
  for i = 1, count do
    if plan_diff(oc[i], nc[i]) then sub = true end
  end
  if sub then n._s = true end
  return sub or n._p ~= nil
end

local function plan_build(parent, n)
  local d = n.def
  d.tags = n.tags
  local el = parent.add(d)
  d.tags = nil
  local s = n.style
  if s then
    local style = el.style
    for k, v in pairs(s) do
      if k == "column_alignments" then
        for c, a in pairs(v) do style.column_alignments[c] = a end
      else
        style[k] = v
      end
    end
  end
  local c = n.children
  if c then
    for i = 1, #c do plan_build(el, c[i]) end
  end
end

-- Does what plan_diff marked. False when the window is not what the old plan said (built whole then).
local function plan_apply(el, n)
  if not (el and el.valid) then return false end
  local props = n._p
  if props then
    n._p = nil
    local d = n.def
    for i = 1, #props do
      local k = props[i]
      if k == "tags" then
        el.tags = n.tags or {}
      else
        local v = d[k]
        if v == nil then v = PLAN_DEFAULT[k] end
        el[k] = v
      end
    end
  end
  local c = n.children
  if n._r then
    n._r = nil
    el.clear()
    if c then
      for i = 1, #c do plan_build(el, c[i]) end
    end
  elseif n._s then
    n._s = nil
    local kids = el.children
    for i = 1, #c do
      local child = c[i]
      if child._p or child._r or child._s then
        if not plan_apply(kids[i], child) then return false end
      end
    end
  end
  return true
end

-- Shows a tab: fill draws it on a plan, and the window is brought to it with as little as it takes.
local function plan_show(content, st, view, fill)
  local root = plan_node()
  fill(root)
  plan_strip(root)
  local old = st.gui_tree
  st.gui_tree = { view = view, root = root }
  if old and old.view == view and #content.children == (old.root.children and #old.root.children or 0) then
    if not plan_diff(old.root, root) then return end
    if plan_apply(content, root) then return end
  end
  content.clear()
  local c = root.children
  if c then
    for i = 1, #c do plan_build(content, c[i]) end
  end
end
GUI._plan = { same = same }

function GUI.refresh(player, timed)
  local frame = panel(player)
  if not frame then return end
  if not frame.iosys_tabs then frame.destroy(); return end -- older layout, reopened by the hotkey
  local st = TG.state(player)
  -- (older views: by building / by platform are in the weapons tab now)
  if st.gui_view == "buildings" or st.gui_view == "platforms" then st.gui_view = "planet" end
  st.gui_auto = nil -- (the automatic strikes were the gazer tab's right click)
  -- the queue tab shows up with the strike queue research, the gazer tab with the orbital planet
  -- surveillance research, the automatic strikes tab with theirs
  local has_queue = U.researched(player.force, S.TECH_QUEUE)
  local has_gazer = gazer_on(player.force)
  local has_auto = has_gazer and A.researched(player.force)
  if (st.gui_view == "queue" and not has_queue) or (st.gui_view == "gazer" and not has_gazer)
    or (st.gui_view == "auto" and not has_auto) then
    st.gui_view = "planet"
  end
  if not has_auto then st.gui_auto_settings = nil end
  local view = st.gui_view or "planet"
  for _, b in pairs(frame.iosys_tabs.children) do
    if b.tags and b.tags.view then
      b.toggled = (b.tags.view == view)
      if b.tags.view == "queue" then b.visible = has_queue end
      if b.tags.view == "gazer" then b.visible = has_gazer end
      if b.tags.view == "auto" then
        b.visible = has_auto
        b.tooltip = { "iosys-gui.tab-reserve-tooltip" }
      end
    end
  end
  local content = frame.iosys_content
  -- (a window an earlier build made: its scroll bar came and went)
  if content.vertical_scroll_policy ~= "always" then content.vertical_scroll_policy = "always" end
  show_red = U.researched(player.force, S.TECH_RED)
  if view ~= "auto" then st.gui_auto_shape = nil end
  st.gui_sig, st.gui_sig_tick = nil, nil -- (how the weapons tab was compared before its plan)
  -- (timed or not: the tab is drawn on its plan and the window brought to it, see plan_show)
  if view == "queue" then
    plan_show(content, st, view, function(root) view_queue(root, player) end)
  elseif view == "gazer" then
    plan_show(content, st, view, function(root) view_gazer(root, player) end)
  elseif view == "auto" then
    st.gui_tree = nil
    local shape = auto_shape(player)
    if timed and shape == st.gui_auto_shape then
      if st.gui_auto_settings then update_reserve(content, player) else update_auto(content, player) end
      return
    end
    st.gui_auto_shape = shape
    content.clear()
    view_auto(content, player)
  else
    storage.gui_weapons_tick = game.tick -- (the buildings' round reads the droppers' rods meanwhile: CI.tick)
    local groups = gather(player.force, true)
    plan_show(content, st, view, function(root)
      if st.gui_kills then view_kills(root, player) else view_weapons(root, player, groups) end
    end)
  end
end

function GUI.open(player, view)
  local st = TG.state(player)
  st.gui_view = view
  local flow = mod_gui.get_frame_flow(player)
  local screen = player.gui.screen
  for _, parent in pairs({ flow, screen }) do
    local f = parent.iosys_status
    if f and (not (f.iosys_tabs and f.iosys_tabs.iosys_tab_auto) or (parent == screen) ~= (st.gui_floating == true)) then f.destroy() end -- older layout or moved
  end
  local parent = st.gui_floating and screen or flow
  if not parent.iosys_status then
    st.gui_tree = nil -- (a new window: nothing in it yet)
    local move_sprite = st.gui_floating and "utility/reset" or "utility/expand_dots"
    local elems = flib_gui.add(parent, {
      type = "frame", name = "iosys_status", direction = "vertical", style = mod_gui.frame_style,
      handler = { [defines.events.on_gui_location_changed] = handlers.moved },
      {
        type = "flow", name = "iosys_header", direction = "horizontal",
        style_mods = { vertical_align = "center", horizontal_spacing = 4 },
        { type = "label", name = "iosys_title", style = "caption_label", caption = { "iosys-gui.title" } },
        st.gui_floating
          and { type = "empty-widget", name = "iosys_drag", style = "draggable_space_header", style_mods = { horizontally_stretchable = true, height = 24, minimal_width = 8 } }
          or { type = "empty-widget", style_mods = { horizontally_stretchable = true, minimal_width = 8 } },
        {
          type = "sprite-button", style = "frame_action_button", sprite = move_sprite,
          tooltip = { st.gui_floating and "iosys-gui.dock" or "iosys-gui.undock" },
          handler = { [defines.events.on_gui_click] = handlers.dock_toggle },
        },
        {
          type = "sprite-button", style = "frame_action_button", sprite = "utility/close", tooltip = { "gui.close" },
          handler = { [defines.events.on_gui_click] = handlers.close },
        },
      },
      {
        type = "flow", name = "iosys_tabs", direction = "horizontal", style_mods = { horizontal_spacing = 2, bottom_margin = 4 },
        {
          type = "button", name = "iosys_tab_planet", caption = { "iosys-gui.view-planet" }, tags = { view = "planet" },
          style_mods = { minimal_width = 0, height = 26 }, tooltip = { "iosys-gui.tab-kills-tooltip" },
          handler = { [defines.events.on_gui_click] = handlers.set_view },
        },
        {
          type = "button", name = "iosys_tab_gazer", caption = { "iosys-gui.view-gazer" }, tags = { view = "gazer" },
          style_mods = { minimal_width = 0, height = 26 },
          handler = { [defines.events.on_gui_click] = handlers.set_view },
        },
        {
          type = "button", name = "iosys_tab_auto", caption = { "iosys-gui.view-auto" }, tags = { view = "auto" },
          style_mods = { minimal_width = 0, height = 26 },
          handler = { [defines.events.on_gui_click] = handlers.set_view },
        },
        {
          type = "button", name = "iosys_tab_queue", caption = { "iosys-gui.view-queue" }, tags = { view = "queue" },
          style_mods = { minimal_width = 0, height = 26 },
          handler = { [defines.events.on_gui_click] = handlers.set_view },
        },
      },
      {
        type = "scroll-pane", name = "iosys_content", direction = "vertical", vertical_scroll_policy = "always",
        style_mods = { maximal_height = 320, minimal_width = 240, maximal_width = 400 },
      },
    })
    elems.iosys_status.style.padding = 6
    if st.gui_floating then
      local frame = elems.iosys_status
      frame.iosys_header.iosys_drag.drag_target = frame
      frame.location = st.gui_location or { x = 40, y = 120 }
    end
  end
  -- (the settings windows of the automatic strikes are in their tab now)
  if screen.iosys_auto_settings then screen.iosys_auto_settings.destroy() end
  GUI.refresh(player)
end

function GUI.close(player)
  local frame = panel(player)
  if frame then frame.destroy() end
  TG.state(player).gui_tree = nil
end

-- Every window is built whole at its next refresh (the plans kept may be an older version's).
function GUI.forget_plans()
  for _, st in pairs(storage.players or {}) do
    if type(st) == "table" then st.gui_tree = nil end
  end
end

-- Hotkey / shortcut: open (on the last view) or close. Views are switched with the tabs.
function GUI.toggle(player)
  if panel(player) then GUI.close(player); return end
  GUI.open(player, TG.state(player).gui_view or VIEWS[1])
end

function GUI.refresh_all()
  for _, player in pairs(game.connected_players) do
    if panel(player) then GUI.refresh(player, true) end
  end
end

------------------------------------------------------------------------------------------------
-- Info while the mouse is over the core (or its signal port) or a bombarder
------------------------------------------------------------------------------------------------
local function under_cursor(player)
  local sel = player.selected
  if not (sel and sel.valid) then return nil end
  if S.is_core(sel.name) then return storage.cores[sel.unit_number] end
  if S.is_gazer(sel.name) then return storage.gazers and storage.gazers[sel.unit_number] end
  if S.is_condenser(sel.name) then return storage.condensers and storage.condensers[sel.unit_number] end
  if sel.name == S.CANNON then return storage.cannons and storage.cannons[sel.unit_number] end
  if S.is_grappler(sel.name) and storage.slinger then return { entity = sel } end
  return nil
end

-- The asteroid slinger's panel, a grappler pointed at (user, 2026-12-07): its state, its dock, the
-- asteroid held (or coming), and the sizes and kinds it catches. A test grappler's: its state and asteroid.
local GRAPPLER_DOT = { green = "green", orange = "yellow", red = "red" }
-- The held asteroid's damage (user, 2026-12-07): its core and area damage by kind (the same kinds
-- added together), their radii and what it pierces; no research bonus (S.rod_bonus).
local function held_damage(box, h)
  local shot = S.SLINGER_SHOTS[h.size]
  local a = shot and S.strike_ammo({ ammo = shot, variant = SL.variant_of(h.asteroid) })
  if not a then return end
  local function parts_text(parts)
    local out = { "" }
    for i, part in ipairs(parts) do
      if i > 1 then out[#out + 1] = " + " end
      out[#out + 1] = { "iosys-gui.grappler-info-part", { "damage-type-name." .. part.type }, U.game_number(part.amount) }
    end
    return out
  end
  -- the core's line: only what it adds to the area's (the two add up there, as the rods' tooltips; user, 2026-12-09)
  local core = {}
  for _, part in ipairs(S.rod_parts(a, 0, 1)) do
    local amount = part.amount - (part.type == (a.edge_type or "physical") and a.edge_damage or 0)
    if amount > 0.5 then core[#core + 1] = { type = part.type, amount = amount } end
  end
  label(box, { "iosys-gui.grappler-info-core-damage", parts_text(core), a.core_radius })
  label(box, { "iosys-gui.grappler-info-area-damage", parts_text(S.rod_parts(a, a.core_radius + 1e-6, 1)), a.outer_radius })
  label(box, { "iosys-gui.grappler-info-pierce", math.floor(a.pierce * 100 + 0.5) })
end

-- Two boxes (user, 2026-12-07): the slinger (its state, dock, what it catches) and the asteroid held.
local function fill_grappler(frame, rec)
  local e = rec.entity
  local dock = SL.dock_of(e)
  local key, color = SL.state_of(dock, game.tick)
  local own = section(frame)
  label(own, { "iosys-gui.info-status", { "", T.DOT[GRAPPLER_DOT[color]], " [color=255,230,192]",
    { "iosys-gui.grappler-state-" .. key }, "[/color]" } })
  local test = e.name == S.INF_GRAPPLER
  if not test then
    local where = dock and dock.box and SL.dock_short_caption(dock)
      or { "", "[color=255,110,90]", { SL.floor_blocked(e) and "iosys-gui.grappler-dock-floor" or "iosys-gui.grappler-no-dock" }, "[/color]" }
    label(own, { "iosys-gui.grappler-info-dock", where })
    -- (its holding force and what its square's size needs, on a line of their own: user, 2026-12-09)
    if dock and dock.box then
      label(own, { "iosys-gui.grappler-info-force", dock.force or 0, SL.dock_need(dock), #dock.members })
    end
    -- (the catalyst its dock is charged with, once researched; one of no dock: what is in its own box.
    -- Here rather than in its settings panel: user, 2026-12-15)
    if prototypes.technology[S.TECH_CATALYST] and e.force.technologies[S.TECH_CATALYST].researched then
      local docked = dock and dock.box and not dock.test
      label(own, { "iosys-gui.grappler-info-catalyst", "[item=" .. S.CATALYST .. "]",
        tostring(docked and SL.catalyst_of(dock) or SL.catalyst_in(e)),
        tostring(docked and SL.catalyst_cap(dock) or S.SLINGER.catalyst.box) })
    end
    -- (wide enough for the next size, its grapplers' holding force not: user, 2026-12-09)
    if dock and dock.lack then
      label(own, { "", "[color=255,200,90]", { "iosys-gui.grappler-info-lack", { "iosys-gui.slinger-size-" .. dock.lack.size }, dock.lack.by }, "[/color]" })
    end
    local s = SL.setting(e.unit_number)
    local can = SL.size_rank(dock and dock.size or SL.max_size(e.force))
    local sizes = { "" }
    for i, size in ipairs(S.SLINGER.sizes) do
      if i <= can and s.sizes[size] then
        if sizes[2] then sizes[#sizes + 1] = " · " end
        sizes[#sizes + 1] = { "iosys-gui.slinger-size-" .. size }
      end
    end
    label(own, { "iosys-gui.grappler-info-sizes", sizes[2] and sizes or { "iosys-gui.grappler-info-none" } })
    local kinds = ""
    for _, k in ipairs(s.kinds) do
      local rep = SL.kind_rep(k)
      if rep then kinds = kinds .. "[entity=" .. rep .. "]" end
    end
    label(own, { "iosys-gui.grappler-info-kinds", kinds ~= "" and kinds or { "iosys-gui.grappler-info-all" } })
    -- (only when none of them can come here: user, 2026-12-07)
    if dock and SL.none_here(dock) then
      label(own, { "", "[color=255,110,90]", { "iosys-gui.grappler-info-none-here" }, "[/color]" })
    elseif dock and SL.catching(dock) then
      -- about how long until one comes (its rolls and the broken pieces; user, 2026-12-09) -- told while
      -- it holds one too: how long the next would take (user, 2026-12-10)
      local ticks, orbit = SL.wait_ticks(dock)
      if ticks then
        local minutes = math.floor(ticks / 3600 + 0.5)
        local text = minutes < 1 and { "iosys-gui.grappler-wait-short" }
          or minutes < 60 and { "iosys-gui.grappler-wait-min", minutes }
          or { "iosys-gui.grappler-wait-hour", math.floor(minutes / 60), minutes % 60 }
        if orbit then text = { "iosys-gui.grappler-wait-orbit", text } end
        label(own, { "iosys-gui.grappler-info-wait", text })
      end
    end
  end
  local function named(name)
    local p = prototypes.entity[name]
    return { "", "[entity=" .. name .. "] ", p and p.localised_name or name }
  end
  local h, c = dock and dock.held, dock and dock.catch
  local held = h and named(h.asteroid)
    or c and not c.lost and { "iosys-gui.grappler-info-coming", named(c.asteroid) }
    or { "iosys-gui.grappler-info-none" }
  local box = section(frame)
  label(box, { "iosys-gui.grappler-info-held", held })
  if h then
    local mass = not (dock and dock.test) and S.asteroid_mass(h.asteroid, h.size)
    if mass then label(box, { "iosys-gui.grappler-info-mass", U.spaced_number(mass / 1000) }) end
    held_damage(box, h)
  end
end

-- The photon condenser's panel: its state, its photons, the leaves gathering and the light they
-- get, water, and the platform's cannons.
local function fill_condenser(frame, rec)
  local i = CH.info(rec)
  label(frame, { "iosys-gui.info-status", { "", i.dot, " [color=255,230,192]", i.label, "[/color]" } })
  -- (an overgrown complex, its activity above 100 %: what it raises is written in vermilion)
  local function hot(text) return i.over and { "", "[color=255,110,60]", text, "[/color]" } or text end
  -- "[now/most] +gathered/s" in one line (a test condenser's: never runs out)
  local own_photons = i.infinite and { "iosys-gui.condenser-info-photons", "∞", "∞", "∞" }
    or { "iosys-gui.condenser-info-photons", U.game_number(i.photons), U.game_number(i.storage), hot(string.format("%.1f", i.rate)) }
  local own_condense = { "iosys-gui.condenser-info-condense", hot(U.game_number(i.condense_mw)), U.game_number(i.condense_max) }
  -- "(now/most)/s": what its cannons make of what its link gives a beam at the most
  local beam = i.beam_cap and { "iosys-gui.condenser-info-beam-cap", U.game_number(i.beam_rate), U.game_number(i.beam_cap), U.game_number(i.beam_dps) }
    or { "iosys-gui.condenser-info-beam", U.game_number(i.beam_rate), U.game_number(i.beam_dps) }
  -- its second sun when something stands in its way (while it is up: its own box below)
  local sun = rec.sun and rec.sun.state ~= "up" and SU.state_text(rec)
  -- the rich light bonus only when there is one (x1.00 next to Nauvis's 300% looked wrong)
  local sunlight = i.efficiency > 1.005 and { "iosys-gui.condenser-info-sun-bonus", U.game_number(i.sun), string.format("%.2f", i.efficiency) }
    or { "iosys-gui.condenser-info-sun", U.game_number(i.sun) }
  local leaves = { "iosys-gui.condenser-info-leaves", U.game_number(i.leaf_mw), i.leaves }
  -- (overgrown: the overgrown cheliophyll's icon instead of the activity signal's)
  local activity = { i.over and "iosys-gui.condenser-info-activity-over" or "iosys-gui.condenser-info-activity", hot(tostring(i.activity)) }
  -- the water it needs a second (what to supply), and a red "not enough water" beside it while it gets less
  local water = { "iosys-gui.condenser-info-water", U.game_number(i.water_use) }
  -- (and, while its activity is down, what it needs when fully alive: only when the two numbers read differently)
  if i.water_full and U.game_number(i.water_full) ~= U.game_number(i.water_use) then
    water = { "", water, " ", { "iosys-gui.condenser-info-water-full", U.game_number(i.water_full) } }
  end
  -- (with none at all: the state line's "no water", so the two say the same)
  if i.water_short then
    water = { "", water, "  ", T.DOT.red, " ", { i.dry and "iosys-gui.chelios-state-dry" or "iosys-gui.condenser-info-water-short" } }
  end
  local cannons = { "iosys-gui.condenser-info-cannons", i.cannons, i.cannon_limit }
  if (i.virtual or 0) > 0 then cannons = { "", cannons, " ", { "iosys-gui.condenser-info-virtual", i.virtual } } end
  -- what the platform's cannons have done (the game counts it on each cannon): with the cannons'
  -- line while linked (it is the platform's, not this condenser's), its own box at the end alone
  local kills, dealt = 0, 0
  local surface = rec.entity.surface
  for _, k in pairs(storage.cannons or {}) do
    local c = k.entity
    if c.valid and c.surface == surface then kills, dealt = kills + c.kills, dealt + c.damage_dealt end
  end
  local record = { "iosys-gui.info-kills", kills, U.game_number(dealt) }
  local up = SU.info_lines(rec) -- (what its second sun does, while it is up)
  local function sun_box()
    if not up then return end
    local box = section(frame)
    for _, line in ipairs(up) do label(box, line) end
  end
  if i.linked then
    -- Linked: what is the same for all of them first (making: photons, light, activity; firing: the
    -- beam and the cannons; their second sun), then what is this condenser's own.
    label(frame, { "iosys-gui.condenser-info-link", i.linked })
    -- what standing side by side adds, on average over the link (none: no box)
    if i.link_bonus > 0 then
      local bonus = section(frame)
      label(bonus, { "iosys-gui.condenser-info-neighbour" })
      label(bonus, { "iosys-gui.condenser-info-link-light", i.link_bonus })
      label(bonus, { "iosys-gui.condenser-info-link-bonus", i.link_bonus })
      if i.link_cannons > 0 then label(bonus, { "iosys-gui.condenser-info-link-cannons", i.link_cannons }) end
    end
    local make, fire = section(frame), section(frame)
    label(make, { "iosys-gui.condenser-info-photons", U.game_number(i.link_photons), U.game_number(i.link_storage), hot(string.format("%.1f", i.link_rate)) })
    label(make, { "iosys-gui.condenser-info-condense", hot(U.game_number(i.link_condense)), U.game_number(i.link_most) })
    label(make, leaves)
    label(make, sunlight)
    label(make, activity)
    label(fire, beam)
    if sun then label(fire, { "iosys-gui.condenser-info-second-sun", sun }) end
    label(fire, cannons)
    label(fire, record)
    sun_box()
    label(frame, { "iosys-gui.condenser-info-own" })
    local own = section(frame)
    label(own, own_photons)
    label(own, own_condense)
    label(own, water)
  else
    local store, light, keep = section(frame), section(frame), section(frame)
    label(store, own_photons)
    label(store, beam)
    if sun then label(store, { "iosys-gui.condenser-info-second-sun", sun }) end
    label(light, own_condense)
    label(light, leaves)
    label(light, sunlight)
    label(keep, activity)
    label(keep, water)
    label(keep, cannons)
    sun_box()
    label(section(frame), record)
  end
end

-- The photon cannon's panel: its state (as its status line shows it), its photons, its power and
-- how many photons it turns into one by its quality.
local function fill_cannon(frame, k)
  local e = k.entity
  local state = k.ready or "empty"
  local dot = T.DOT[CANNON_DOT[state] or "yellow"]
  label(frame, { "iosys-gui.info-status", { "", dot, " [color=255,230,192]", { "iosys-gui.chelios-cannon-" .. state }, "[/color]" } })
  -- what it fires (the beam strength it adds, and the photons that takes of it by its quality), then
  -- what it takes in (its photons of what its pipe box holds, its power)
  local C = S.CHELIOS
  local fire, take = section(frame), section(frame)
  local eff = S.cannon_efficiency(e.quality and e.quality.level or 0)
  local use = string.format("%.1f", C.cannon_rate / eff):gsub("%.0$", "")
  label(fire, { "iosys-gui.cannon-info-convert", U.game_number(C.cannon_rate) })
  label(fire, { "iosys-gui.cannon-info-efficiency", math.floor(eff * 100 + 0.5), use })
  label(take, { "iosys-gui.cannon-info-photons", U.game_number(math.floor(e.get_fluid_count(S.PHOTONS) + 0.5)), U.game_number(C.cannon_box) })
  label(take, { "iosys-gui.cannon-info-power", U.game_number(C.cannon_standby / 1e3), U.game_number(C.cannon_firing / 1e3) })
  -- (no record of its own: the condenser's panel has the platform's cannons' together)
end

-- The gazer's panel: its platform's radars, its gaze power (now / most) and how fast it comes
-- back, and the gaze power and exploration time of the whole orbit.
local function fill_gazer(frame, g)
  local e = g.entity
  local planet = U.orbit_planet(e.surface)
  local radars = g.radars or 0
  local dot, text = T.DOT.red, nil
  if not planet then text = { "iosys-gui.state-moving" }
  elseif g.infinite then dot, text = T.DOT.green, { "iosys-gui.state-ready" }
  elseif not g.on then text = { "iosys-msg.gazer-no-power" }
  elseif radars == 0 then text = { "iosys-msg.gazer-no-radar" }
  else dot, text = T.DOT.green, { "iosys-gui.state-ready" } end
  label(frame, { "iosys-gui.info-status", { "", dot, " [color=255,230,192]", text, "[/color]" } })
  -- boxes: this observatory, then the whole orbit
  local box = section(frame)
  if g.infinite then
    -- the test gazer: what its window is set to
    local t = g.test
    label(box, { "iosys-gui.gazer-info-power", t.infinite and "∞" or math.floor((g.gaze or 0) + 1e-6), t.cap,
      t.infinite and "∞" or string.format("%g", t.recover) })
    label(box, { "iosys-gui.gazer-test-hint" })
  else
    local level = G.level(e)
    label(box, { "iosys-gui.gazer-info-radars", radars, g.running or 0 })
    label(box, { "iosys-gui.gazer-info-power", math.floor((g.gaze or 0) + 1e-6), math.floor((g.max or g.cap or 0) + 1e-6),
      string.format("%g", S.gazer_recover(level)) })
    label(box, { "iosys-gui.gazer-info-usage", U.game_number((g.usage or G.usage(g)) / 1e6) })
  end
  if planet then
    local s = G.system(e.force, planet)
    if s then
      local orbit = section(frame)
      label(orbit, { "iosys-gui.gazer-info-orbit", S.count_text(s.free), S.count_text(s.total) })
      label(orbit, { "iosys-gui.gazer-info-time", math.floor(s.ticks / 60) })
    end
  end
end

-- "[bolt] 1.16k electric": the damage with the research bonus in it (the bonus window has the bonus)
local function damage_text(icon, base, bonus)
  return { "iosys-gui.info-damage-value", icon, U.game_number(base * (1 + bonus)), { "damage-type-name.electric" } }
end

local function fill_core(frame, c)
  local C = S.THUNDER
  local st = T.stats(c)
  local force = c.entity.force
  local red = U.researched(force, S.TECH_RED)
  local dot, text = T.state(c)
  label(frame, { "iosys-gui.info-status", { "", dot, " [color=255,230,192]", text, "[/color]" } })
  -- boxes: striking (damage, bolts), charging (charge, rate, coils), thunderstorm induction, the record
  local strike_box, charge_box = section(frame), section(frame)
  -- damage of one bolt (and of one red sprite once researched)
  local bonus = force.get_ammo_damage_modifier(S.AMMO_CATEGORY_THUNDER)
  local dmg = { "", damage_text("[img=iosys-bolt-blue]", st.damage, bonus) }
  if red then
    dmg[#dmg + 1] = "  "
    dmg[#dmg + 1] = damage_text("[img=iosys-bolt-red]", st.damage * S.RED.damage, bonus)
  end
  label(strike_box, { "iosys-gui.info-damage", dmg })
  -- bolts it can call down now
  local function bolts(icon, n, max) return icon .. " " .. (T.endless(c) and "∞" or ("[" .. n .. "/" .. max .. "]")) end
  local most = T.max_bolts(c)
  local b = bolts("[img=iosys-bolt-blue]", T.stored_bolts(c), most)
  if red then b = b .. "  " .. bolts("[img=iosys-bolt-red]", T.stored_bolts(c, "red"), math.floor(most / S.RED.energy)) end
  label(strike_box, { "iosys-gui.info-bolts", b })
  local charge, cap = T.energy(c)
  local now, max, unit = U.energy_pair(charge, cap)
  label(charge_box, { "iosys-gui.info-charge", T.charge_pct(c), now, max, unit })
  -- the core's own rate plus what its coils add, to two decimals ("161.25 MW (30 + 131.25)": a coil
  -- adds 3.75 MW at the most, which three digits would round away)
  local function exact(w) return (string.format("%.2f", w / 1e6):gsub("%.?0+$", "")) end
  label(charge_box, {
    "iosys-gui.info-rate", exact(st.rate),
    "[img=item/" .. S.CORE .. "]", exact(C.base_rate),
    "[img=item/" .. S.COIL .. "]", exact(st.rate - C.base_rate),
  })
  local n, in_range = c.coils or 0, c.coils_in_range or 0
  if in_range ~= n then
    label(charge_box, { "iosys-gui.info-coils-range", n, R.max_coils(c.entity), in_range })
  else
    label(charge_box, { "iosys-gui.info-coils", n, R.max_coils(c.entity) })
  end
  -- thunderstorm induction: what it adds, its power, the orbit's target, the planet's time
  -- (scripts/storm.lua; no box while it is off)
  local storm = GUI.core_storm_lines and GUI.core_storm_lines(c)
  if storm then
    local storm_box = section(frame)
    for _, line in ipairs(storm) do label(storm_box, line) end
  end
  label(section(frame), { "iosys-gui.info-kills", c.kills or 0, U.game_number(c.damage_dealt or 0) })
end

function GUI.update_core_info(player)
  local flow = mod_gui.get_frame_flow(player)
  local frame = flow.iosys_core_info
  local rec = under_cursor(player)
  if not (rec and rec.entity.valid) then
    if frame then frame.destroy() end
    return
  end
  local name = rec.entity.name
  if frame and frame.tags.name ~= name then frame.destroy(); frame = nil end
  if not frame then
    frame = flow.add({
      type = "frame", name = "iosys_core_info", direction = "vertical", style = mod_gui.frame_style,
      caption = { "", "[img=entity/" .. name .. "] ", { name == S.PREDICTOR and "iosys-gui.predictor-info-title"
        or S.is_gazer(name) and "iosys-gui.gazer-info-title" or S.is_condenser(name) and "iosys-gui.condenser-info-title"
        or name == S.CANNON and "iosys-gui.cannon-info-title" or name == S.INF_GRAPPLER and "iosys-gui.grappler-info-test-title"
        or name == S.GRAPPLER and "iosys-gui.grappler-info-title" or "iosys-gui.info-title" } },
      tags = { name = name },
    })
    frame.style.padding = 6
  end
  frame.clear()
  if S.is_gazer(name) then fill_gazer(frame, rec)
  elseif S.is_condenser(name) then fill_condenser(frame, rec)
  elseif name == S.CANNON then fill_cannon(frame, rec)
  elseif S.is_grappler(name) then fill_grappler(frame, rec)
  else fill_core(frame, rec) end
end

------------------------------------------------------------------------------------------------
-- The test gazer's window (opens instead of its module slots): the numbers it works with
------------------------------------------------------------------------------------------------
-- field -> { smallest, largest } it takes
local TEST_FIELDS = { cap = { 0, 100000 }, recover = { 0, 100000 }, seconds = { 1, 3600 } }

function GUI.close_gazer_test(player)
  local frame = player.gui.screen.iosys_gazer_test
  if frame then frame.destroy() end
end

function GUI.open_gazer_test(player, g)
  GUI.close_gazer_test(player)
  if not (g and g.infinite and g.entity.valid) then return end
  local unit = g.entity.unit_number
  local t = g.test
  local frame = flib_gui.add(player.gui.screen, {
    type = "frame", name = "iosys_gazer_test", direction = "vertical",
    caption = { "", "[img=entity/" .. g.entity.name .. "] ", { "entity-name." .. S.INF_GAZER } },
    handler = { [defines.events.on_gui_closed] = handlers.gazer_test_close },
  }).iosys_gazer_test
  frame.auto_center = true
  local tbl = frame.add({ type = "table", column_count = 2 })
  tbl.style.horizontal_spacing = 12
  tbl.style.vertical_spacing = 6
  local function number(field, decimal)
    tbl.add({ type = "label", caption = { "iosys-gui.gazer-test-" .. field } })
    local box = flib_gui.add(tbl, {
      type = "textfield", name = "iosys_test_" .. field, text = string.format("%g", t[field]),
      numeric = true, allow_decimal = decimal, allow_negative = false,
      tags = { unit = unit, field = field },
      handler = { [defines.events.on_gui_text_changed] = handlers.gazer_test_number },
    })["iosys_test_" .. field]
    box.style.width = 90
  end
  number("cap", false)
  tbl.add({ type = "label", caption = { "iosys-gui.gazer-test-infinite" } })
  flib_gui.add(tbl, {
    type = "checkbox", name = "iosys_test_infinite", state = t.infinite and true or false, tags = { unit = unit },
    handler = { [defines.events.on_gui_checked_state_changed] = handlers.gazer_test_infinite },
  })
  number("recover", true)
  number("seconds", false)
  tbl.add({ type = "label", caption = { "iosys-gui.gazer-test-predictor" } })
  flib_gui.add(tbl, {
    type = "checkbox", name = "iosys_test_predictor", state = t.predictor and true or false, tags = { unit = unit },
    handler = { [defines.events.on_gui_checked_state_changed] = handlers.gazer_test_predictor },
  })
  flib_gui.add(frame, {
    type = "button", name = "iosys_test_close", caption = { "gui.close" },
    handler = { [defines.events.on_gui_click] = handlers.gazer_test_close },
  })
  player.opened = frame
end

-- The test gazer an element of the window belongs to.
local function test_gazer_of(element)
  local g = storage.gazers and storage.gazers[element.tags.unit]
  if g and g.infinite and g.entity.valid then return g end
  return nil
end

local function test_changed(g)
  G.forget()
  G.update(g, game.tick)
end

handlers.gazer_test_close = function(e)
  local player = game.get_player(e.player_index)
  if player then GUI.close_gazer_test(player) end
end

handlers.gazer_test_number = function(e)
  local g = test_gazer_of(e.element)
  local field = e.element.tags.field
  local range = TEST_FIELDS[field]
  local v = tonumber(e.element.text)
  if not (g and range and v) then return end -- (an empty box while typing: keep the old value)
  g.test[field] = math.max(range[1], math.min(range[2], v))
  test_changed(g)
end

handlers.gazer_test_infinite = function(e)
  local g = test_gazer_of(e.element)
  if not g then return end
  g.test.infinite = e.element.state
  test_changed(g)
end

-- (what the predicted strikes do with it, and its light, follow within their next pass)
handlers.gazer_test_predictor = function(e)
  local g = test_gazer_of(e.element)
  if not g then return end
  g.test.predictor = e.element.state
  test_changed(g)
end

------------------------------------------------------------------------------------------------
-- The test bombarder's and the test core's windows (open instead of their own): the bombarder's
-- rod and its quality as buttons, and the numbers they work with (R.bombarder_test, R.core_test)
------------------------------------------------------------------------------------------------
local WEAPON_TEST = "iosys_weapon_test"
-- kind -> field -> { smallest, largest, decimals allowed }
local WEAPON_TEST_FIELDS = {
  bombarder = { shots = { 0, 100000, false }, cooldown = { 0, 3600, true } },
  core = { bolts = { 0, 100000, false }, coils = { 0, 1000, false }, recharge = { 0, 3600, true } },
}
local WEAPON_TEST_ORDER = { bombarder = { "shots", "cooldown" }, core = { "bolts", "coils", "recharge" } }

function GUI.close_weapon_test(player)
  local frame = player.gui.screen[WEAPON_TEST]
  if frame then frame.destroy() end
end

-- The test building an element of the window belongs to, and its kind.
local function test_weapon_of(element)
  local kind = element.tags.kind
  local list = kind == "bombarder" and storage.bombarders or storage.cores
  local rec = list and list[element.tags.unit]
  if rec and rec.infinite and rec.entity.valid then return rec, kind end
  return nil
end

-- kind: "bombarder" or "core"
function GUI.open_weapon_test(player, kind, rec)
  GUI.close_weapon_test(player)
  if not (rec and rec.infinite and rec.entity.valid) then return end
  local unit = rec.entity.unit_number
  local t = kind == "bombarder" and R.bombarder_test(rec) or R.core_test(rec)
  local frame = flib_gui.add(player.gui.screen, {
    type = "frame", name = WEAPON_TEST, direction = "vertical",
    caption = { "", "[img=entity/" .. rec.entity.name .. "] ", rec.entity.localised_name },
    handler = { [defines.events.on_gui_closed] = handlers.weapon_test_close },
  })[WEAPON_TEST]
  frame.auto_center = true
  local tbl = frame.add({ type = "table", column_count = 2 })
  tbl.style.horizontal_spacing = 12
  tbl.style.vertical_spacing = 6
  if kind == "bombarder" then
    -- the rod, and the quality of the rod: one button each, the chosen one pressed in
    tbl.add({ type = "label", caption = { "iosys-gui.weapon-test-ammo" } })
    local rods = tbl.add({ type = "flow", direction = "horizontal" })
    for _, ammo in ipairs(S.AMMO_ORDER) do
      flib_gui.add(rods, {
        type = "sprite-button", style = "slot_button", sprite = "item/" .. ammo, tooltip = { "item-name." .. ammo },
        toggled = rec.infinite == ammo, tags = { unit = unit, kind = kind, ammo = ammo },
        handler = { [defines.events.on_gui_click] = handlers.weapon_test_ammo },
      })
    end
    tbl.add({ type = "label", caption = { "iosys-gui.weapon-test-quality" } })
    local row = tbl.add({ type = "flow", direction = "horizontal" })
    local qualities = {}
    for name, q in pairs(prototypes.quality) do
      if not q.hidden then qualities[#qualities + 1] = { name = name, level = q.level, caption = q.localised_name } end
    end
    table.sort(qualities, function(a, b) return a.level < b.level end)
    for _, q in ipairs(qualities) do
      flib_gui.add(row, {
        type = "sprite-button", style = "slot_button", sprite = "quality/" .. q.name, tooltip = q.caption,
        toggled = t.quality == q.name, tags = { unit = unit, kind = kind, quality = q.name },
        handler = { [defines.events.on_gui_click] = handlers.weapon_test_quality },
      })
    end
  end
  for _, field in ipairs(WEAPON_TEST_ORDER[kind]) do
    tbl.add({ type = "label", caption = { "iosys-gui.weapon-test-" .. field } })
    local box = flib_gui.add(tbl, {
      type = "textfield", name = "iosys_wtest_" .. field, text = string.format("%g", t[field]),
      numeric = true, allow_decimal = WEAPON_TEST_FIELDS[kind][field][3], allow_negative = false,
      tags = { unit = unit, kind = kind, field = field },
      handler = { [defines.events.on_gui_text_changed] = handlers.weapon_test_number },
    })["iosys_wtest_" .. field]
    box.style.width = 90
  end
  -- the test core's thunderstorm induction (scripts/storm.lua)
  if kind == "core" and GUI.core_test_storm then GUI.core_test_storm(frame, rec) end
  flib_gui.add(frame, {
    type = "button", name = "iosys_wtest_close", caption = { "gui.close" },
    handler = { [defines.events.on_gui_click] = handlers.weapon_test_close },
  })
  player.opened = frame
end

handlers.weapon_test_close = function(e)
  local player = game.get_player(e.player_index)
  if player then GUI.close_weapon_test(player) end
end

-- Presses in the clicked button of a row and lets the others out.
local function press_only(element)
  for _, child in pairs(element.parent.children) do child.toggled = child == element end
end

handlers.weapon_test_ammo = function(e)
  local b = test_weapon_of(e.element)
  local ammo = e.element.tags.ammo
  if not (b and S.AMMO[ammo]) then return end
  b.infinite = ammo
  R.refill(b)
  press_only(e.element)
end

handlers.weapon_test_quality = function(e)
  local b = test_weapon_of(e.element)
  local quality = e.element.tags.quality
  if not (b and prototypes.quality[quality]) then return end
  R.bombarder_test(b).quality = quality
  R.refill(b)
  press_only(e.element)
end

handlers.weapon_test_number = function(e)
  local rec, kind = test_weapon_of(e.element)
  local field = e.element.tags.field
  local range = rec and WEAPON_TEST_FIELDS[kind][field]
  local v = tonumber(e.element.text)
  if not (range and v) then return end -- (an empty box while typing: keep the old value)
  v = math.max(range[1], math.min(range[2], v))
  if kind == "bombarder" then
    R.bombarder_test(rec)[field] = v
    rec.cooldown_until = 0 -- a wait that was running ends with the old number
  else
    R.core_test(rec)[field] = v
    rec.test_full_at = nil
    R.recount_coils(rec.entity.surface)
    T.charge_tick()
  end
end

------------------------------------------------------------------------------------------------
-- Zones of continuous coverage: the buttons of their list (gazer tab) and the window for a new name
------------------------------------------------------------------------------------------------
-- Whether the player has the gazer or the automatic strikes tab open (the zones are shown on the map then).
function GUI.gazer_tab_open(player)
  local view = panel(player) ~= nil and TG.state(player).gui_view
  return view == "gazer" or view == "auto"
end

-- The zone a button or text box belongs to: the force's record of that surface, and the zone.
local function zone_of(player, element)
  local surface = game.surfaces[element.tags.surface]
  local rec = surface and Z.get(player.force, surface)
  local zone = rec and rec.zones[element.tags.zone]
  return surface, zone
end

local function close_zone_rename(player)
  local frame = player.gui.screen.iosys_zone_rename
  if frame then frame.destroy() end
end

handlers.zone_rename = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local _, zone = zone_of(player, e.element)
  -- (the same button again closes its window)
  local open = player.gui.screen.iosys_zone_rename
  local same = open ~= nil and zone ~= nil and open.tags.zone == zone.id and open.tags.surface == e.element.tags.surface
  close_zone_rename(player)
  if same or not zone then return end
  local tags = { surface = e.element.tags.surface, zone = zone.id }
  local elems = flib_gui.add(player.gui.screen, {
    type = "frame", name = "iosys_zone_rename", direction = "horizontal", caption = { "iosys-gui.zone-rename" }, tags = tags,
    handler = { [defines.events.on_gui_closed] = handlers.zone_rename_close },
    {
      type = "textfield", name = "iosys_zone_name", text = zone.name or "", tags = tags,
      handler = { [defines.events.on_gui_confirmed] = handlers.zone_rename_confirm },
    },
    {
      type = "sprite-button", name = "iosys_zone_name_ok", sprite = "utility/check_mark", style = "item_and_count_select_confirm",
      tags = tags, handler = { [defines.events.on_gui_click] = handlers.zone_rename_confirm },
    },
  })
  elems.iosys_zone_rename.auto_center = true
  elems.iosys_zone_name.style.width = 220
  elems.iosys_zone_name.focus()
  elems.iosys_zone_name.select_all()
  player.opened = elems.iosys_zone_rename
end

handlers.zone_rename_close = function(e)
  local player = game.get_player(e.player_index)
  if player then close_zone_rename(player) end
end

handlers.zone_rename_confirm = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local frame = player.gui.screen.iosys_zone_rename
  local box = frame and frame.iosys_zone_name
  if box then
    local surface, zone = zone_of(player, box)
    if zone then Z.rename(player.force, surface, zone.id, box.text) end
  end
  close_zone_rename(player)
  GUI.refresh(player)
end

-- The window to choose the weapon of the automatic strikes on a planet: a list for each kind of
-- target ("off" first, then every shot of every weapon the force may use). It is a window of its
-- own because the gazer tab is built again every second, which would close an open list.
local function close_auto_settings(player)
  local frame = player.gui.screen.iosys_auto_settings
  if frame then frame.destroy() end
end

-- (the button of a window an older version built: the settings are in the tab now)
handlers.auto_settings = function(e)
  local player = game.get_player(e.player_index)
  if player then close_auto_settings(player) end
end

handlers.auto_settings_close = function(e)
  local player = game.get_player(e.player_index)
  if player then close_auto_settings(player) end
end

handlers.auto_pick = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local tags = e.element.tags
  -- (the beam chosen while no predictor works, shown after the list: picking it again changes nothing)
  if tags.extra and e.element.selected_index == tags.extra then return end
  -- the list is the same as when the window was built, unless a research finished meanwhile
  -- (what each entry was when the list was built: the list may have changed since, as when a
  -- predictor stops and the beam leaves it, and then the same place is another weapon)
  local opts = tags.opts
  if opts then
    local o = opts[e.element.selected_index - 1]
    if tags.which == "strike" then
      A.strike_choose(player.force, tags.planet, tags.kind, o and o.weapon or nil, o and o.shot or nil)
    else
      A.choose(player.force, tags.planet, tags.kind, o and o.weapon or nil, o and o.shot or nil)
    end
  elseif tags.which == "strike" then
    local o = A.strike_options(player.force, tags.kind)[e.element.selected_index - 1]
    A.strike_choose(player.force, tags.planet, tags.kind, o and o.weapon or nil, o and o.shot or nil)
  else
    local o = A.kind_options(player.force, tags.kind)[e.element.selected_index - 1]
    A.choose(player.force, tags.planet, tags.kind, o and o.weapon or nil, o and o.shot or nil)
  end
  -- everyone of the force who has the tab open sees it change
  for _, p in pairs(player.force.connected_players) do GUI.refresh(p) end
end


handlers.auto_reserve = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local percent = math.max(0, math.min(100, math.floor(e.element.slider_value + 0.5)))
  local weapon = e.element.tags.weapon
  local force = player.force
  -- (a slider of an older version: the beam's)
  if not weapon or W.get(weapon).kind == "beam" then
    BA.set_reserve(force, percent / 100)
  else
    A.set_reserve(force, weapon, percent / 100)
  end
  -- (only the numbers beside it: the status window shows the rest at its next refresh, not on every
  -- step of a drag)
  local parent = e.element.parent
  if not (weapon and parent) then return end
  local shown = parent["iosys_reserve_pct_" .. weapon]
  if shown and shown.valid then shown.caption = percent .. "%" end
  local count = parent["iosys_reserve_count_" .. weapon]
  if count and count.valid then reserve_text(count, force, weapon, percent / 100, player) end
  -- (so the timed refresh does not build this window again under the drag)
  TG.state(player).gui_auto_shape = auto_shape(player)
end

handlers.auto_avoid_own = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  A.set_avoids_own(player.force, e.element.state)
  for _, p in pairs(player.force.connected_players) do GUI.refresh(p) end
end

-- Every weapon's ammo kept back to the default (S.AUTO_RESERVE).
handlers.auto_reserve_default = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local force = player.force
  for _, weapon in ipairs(reserve_weapons(force)) do
    if W.get(weapon).kind == "beam" then BA.set_reserve(force, S.AUTO_RESERVE) else A.set_reserve(force, weapon, S.AUTO_RESERVE) end
  end
  for _, p in pairs(force.connected_players) do GUI.refresh(p) end
end

handlers.lit_cancel = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  G.cancel_lit(player.force, e.element.tags.planet)
  for _, p in pairs(player.force.connected_players) do GUI.refresh(p) end
end

handlers.zone_pause = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local surface, zone = zone_of(player, e.element)
  if zone then
    local ok, why = Z.set_paused(player.force, surface, zone.id, not zone.paused)
    if not ok and why then player.create_local_flying_text({ text = why, create_at_cursor = true }) end
  end
  for _, p in pairs(player.force.connected_players) do GUI.refresh(p) end
end

handlers.zone_remove = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local surface, zone = zone_of(player, e.element)
  if zone then Z.remove_zone(player.force, surface, zone.id) end
  GUI.refresh(player)
end

------------------------------------------------------------------------------------------------
-- Coil range squares: every core on the surface while holding a coil, or the core under the mouse.
-- The outer square is the core's range (by its quality); coils inside the inner square do not link.
------------------------------------------------------------------------------------------------
local function holding_coil(player)
  local stack = player.cursor_stack
  if stack and stack.valid_for_read and stack.name == S.COIL then return true end
  local ghost = player.cursor_ghost
  local gname = ghost and (ghost.name and (type(ghost.name) == "string" and ghost.name or ghost.name.name))
  return gname == S.COIL
end

local function draw_core_area(list, e, player)
  local C = S.THUNDER
  local p = e.position
  local function square(half, color, filled, width)
    list[#list + 1] = rendering.draw_rectangle({
      color = color, filled = filled, width = width,
      left_top = { x = p.x - half, y = p.y - half }, right_bottom = { x = p.x + half, y = p.y + half },
      surface = e.surface, players = { player }, draw_on_ground = true,
    })
  end
  local outer = C.core_half + R.coil_range(e)
  local inner = C.core_half + C.min_gap
  -- colours are premultiplied by their alpha
  square(outer, { 0.03, 0.07, 0.11, 0.12 }, true)
  square(outer, { 0.36, 0.6, 0.8, 0.8 }, false, 3)
  square(inner, { 0.18, 0.03, 0.02, 0.3 }, true)
  square(inner, { 0.8, 0.28, 0.16, 0.8 }, false, 2)
end

function GUI.update_coil_ranges(player)
  local st = TG.state(player)
  for _, obj in pairs(st.coil_ranges or {}) do if obj.valid then obj.destroy() end end
  st.coil_ranges = nil
  local list = {}
  local sel = player.selected
  if holding_coil(player) then
    for _, c in pairs(storage.cores) do
      local e = c.entity
      if e.valid and e.surface == player.surface and e.force == player.force then draw_core_area(list, e, player) end
    end
  elseif sel and sel.valid and sel.name == S.CORE then
    draw_core_area(list, sel, player)
  end
  -- what the building under the mouse is linked to: a core's coils, or a coil's core (the game's
  -- light blue box of electric connections, for this player only)
  if sel and sel.valid then
    local linked
    if S.is_core(sel.name) then
      local c = storage.cores[sel.unit_number]
      linked = c and R.linked_coils(c)
    elseif sel.name == S.COIL then
      local c = R.core_of_coil(sel)
      linked = c and { c.entity }
    end
    for _, e in pairs(linked or {}) do
      local box = e.surface.create_entity({
        name = "highlight-box", position = e.position, bounding_box = e.selection_box,
        box_type = "electricity", render_player_index = player.index, blink_interval = 0,
      })
      if box then list[#list + 1] = box end
    end
  end
  st.coil_ranges = list[1] and list or nil
end

function GUI.refresh_core_infos()
  for _, player in pairs(game.connected_players) do
    if mod_gui.get_frame_flow(player).iosys_core_info then GUI.update_core_info(player) end
  end
end

-- Finds a child element by name, a few levels down.
local function find(el, name, depth)
  if depth <= 0 then return nil end
  for _, child in pairs(el.children) do
    if child.name == name then return child end
    local f = find(child, name, depth - 1)
    if f then return f end
  end
  return nil
end

-- True when an element holds nothing but empty frames and flows.
local function empty(el)
  for _, child in pairs(el.children) do
    if not (child.type == "frame" or child.type == "flow") then return false end
    if not empty(child) then return false end
  end
  return true
end

-- The status window opens from its shortcut. This removes the old button from earlier test builds
-- and the empty mod button bar it left behind (other mods' buttons are left alone).
function GUI.update_button(player)
  local old_screen = player.gui.screen.iosys_status
  if old_screen and not old_screen.iosys_tabs then old_screen.destroy() end
  local top = player.gui.top
  local old = find(top, "iosys_toggle", 4)
  if old then old.destroy() end
  for _, child in pairs(top.children) do
    if (child.name or ""):find("^mod_gui") and empty(child) then child.destroy() end
  end
  local show = U.researched(player.force, S.TECH_BASE)
  player.set_shortcut_available(S.SHORTCUT_STATUS, show)
  if not show then GUI.close(player) end
end

------------------------------------------------------------------------------------------------
-- Handlers
------------------------------------------------------------------------------------------------
local function remote_view(player, surface, position)
  U.look_at(player, surface, position)
end

handlers.close = function(e)
  local player = game.get_player(e.player_index)
  if player then GUI.close(player) end
end

handlers.toggle = function(e)
  local player = game.get_player(e.player_index)
  if player then GUI.toggle(player) end
end

handlers.toggle_platform = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local st = TG.state(player)
  st.gui_unfolded = st.gui_unfolded or {}
  local si = e.element.tags.surface
  st.gui_unfolded[si] = not st.gui_unfolded[si] or nil
  GUI.refresh(player)
end

-- Left click: the view. Right click on the weapons tab: its kill records, and back again on the next
-- right click (as its button in the tab).
handlers.set_view = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local view = e.element.tags.view
  local st = TG.state(player)
  local right = e.button == defines.mouse_button_type.right
  if right and view == "planet" then
    st.gui_kills = not (st.gui_kills and st.gui_view == "planet") or nil
  else
    st.gui_kills = nil
  end
  if right and view == "auto" then
    st.gui_auto_settings = not (st.gui_auto_settings and st.gui_view == "auto") or nil
  else
    st.gui_auto_settings = nil
  end
  GUI.open(player, view)
end

handlers.toggle_kills = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local st = TG.state(player)
  st.gui_kills = (not st.gui_kills) or nil
  GUI.refresh(player)
end

handlers.toggle_auto_settings = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local st = TG.state(player)
  st.gui_auto_settings = (not st.gui_auto_settings) or nil
  GUI.refresh(player)
end

-- Opens or folds a planet's list of platforms (kept per player).
handlers.toggle_platlist = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local st = TG.state(player)
  st.gui_platlist = st.gui_platlist or {}
  local key = e.element.tags.planet
  st.gui_platlist[key] = (not st.gui_platlist[key]) or nil
  GUI.refresh(player)
end

-- Folds or opens a planet in the view its button is in.
handlers.fold_planet = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local st = TG.state(player)
  local tags = e.element.tags
  local current = viewed_planet(player)
  fold_state(st, tags.view, current).set[tags.planet] = not planet_open(st, tags.view, tags.planet, current)
  GUI.refresh(player)
end

handlers.open_planet = function(e)
  local player = game.get_player(e.player_index)
  local planet = game.planets[e.element.tags.planet]
  if not (player and planet and planet.surface) then return end
  remote_view(player, planet.surface, player.surface == planet.surface and player.position or { 0, 0 })
  if player.clear_cursor() and player.cursor_stack then player.cursor_stack.set_stack({ name = S.DESIGNATOR }) end
end

handlers.go_building = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local unit = e.element.tags.unit
  local rec = storage.bombarders[unit] or storage.cores[unit] or (storage.cannons and storage.cannons[unit])
    or (storage.condensers and storage.condensers[unit]) or (storage.gazers and storage.gazers[unit])
  if rec and rec.entity.valid then remote_view(player, rec.entity.surface, rec.entity.position) end
end

handlers.go_position = function(e)
  local player = game.get_player(e.player_index)
  local tags = e.element.tags
  local surface = game.surfaces[tags.surface]
  if player and surface then remote_view(player, surface, { tags.x, tags.y }) end
end

handlers.cancel_order = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  O.cancel_order(player.force.index, e.element.tags.planet, e.element.tags.id)
  GUI.refresh(player)
end

-- Pull the window out to move it freely, or put it back in its place.
handlers.dock_toggle = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local st = TG.state(player)
  st.gui_floating = not st.gui_floating or nil
  if not st.gui_floating then st.gui_location = nil end
  GUI.open(player, st.gui_view or VIEWS[1])
end

handlers.moved = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local st = TG.state(player)
  if st.gui_floating and e.element.valid then st.gui_location = e.element.location end
end

handlers.toggle_order = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local st = TG.state(player)
  st.queue_open = st.queue_open or {}
  local id = e.element.tags.id
  st.queue_open[id] = not st.queue_open[id] or nil
  GUI.refresh(player)
end

handlers.use_queue = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local st = TG.state(player)
  st.queue_off = not e.element.state or nil
  if st.queue_off then
    O.cancel_player(player.force.index, player.index)
    BM.cancel_waiting(player.index)
    st.queue_paused = nil -- nothing of theirs waits any more
  end
  GUI.refresh(player)
end

-- (kept for a queue tab an older version built with the checkbox, until it is built again)
handlers.beam_evaporate = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  TG.state(player).evaporate = e.element.state or nil
end

handlers.beam_light = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  G.set_light(player.force, e.element.state)
end

handlers.toggle_pause = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local st = TG.state(player)
  st.queue_paused = not st.queue_paused or nil
  GUI.refresh(player)
end

handlers.cancel_beam_task = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  BM.cancel_task(e.element.tags.owner, e.element.tags.id)
  GUI.refresh(player)
end

handlers.cancel_planet = function(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  O.cancel_planet(player.force.index, e.element.tags.planet)
  BM.cancel_planet(player.force.index, e.element.tags.planet)
  GUI.refresh(player)
end

flib_gui.add_handlers(handlers, nil, "iosys")

return GUI
