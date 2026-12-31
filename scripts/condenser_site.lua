-- C.H.E.L.I.O.S. step 5 (real production): cheliophyll and the condenser's body.
--
-- Inert cheliophyll (made in a biochamber) wakes when lightning strikes near the chest it lies in.
-- The body is the condenser without cheliophyll and its construction site: an assembler whose fixed
-- recipe takes cheliophyll and water; when that is done the body becomes the condenser. A condenser
-- whose cheliophyll dies becomes its body again. A mined condenser's item spoils into a body: it is
-- given as far spoiled as the cheliophyll's activity has fallen, and a condenser built from it starts
-- with what is left. The button beside the condenser's window swaps its body for one of the next
-- quality (the replacing site): the photons, the activity, the second sun's switches and the
-- leaves are kept through the work, and the old body goes to the hub.
-- Bodies and sites stand in the links of the condensers (scripts/link.lua): from the second on they
-- are built exactly against another, and a link's leaves stay while a body in it is being swapped.
--
-- storage.condenser_sites[unit number] = { entity, kind = "implant" or "replace", link (its link's id),
-- and for a replacing site: from_quality, target, direction, photons, activity, settings (CS.SETTINGS) }
local flib_gui = require("__flib__.gui")
local S = require("shared")
local U = require("scripts.util")
local SITE = require("scripts.site")
local CH = require("scripts.chelios")
local L = require("scripts.link")

local CS = {}
local SC = S.BODY_CFG
local W = S.WAKE
local handlers = {}
local MIN_ACTIVITY = 0.01 -- a condenser built from an item that has all but spoiled (it does not die at once)

function CS.init()
  storage.condenser_sites = storage.condenser_sites or {}
end

local function give(surface, position, force, stacks) SITE.give(surface, position, force, stacks, SC.done) end

------------------------------------------------------------------------------------------------
-- Lightning wakes inert cheliophyll
------------------------------------------------------------------------------------------------
-- What binds them in the chest (carbon, carbon fiber: W.binders), in the order they are used, each
-- lowest quality first: { { name, quality, count, per } }, and how many they bind in all.
local function binders_in(contents)
  local list, total = {}, 0
  for order, b in ipairs(W.binders) do
    for _, it in pairs(contents) do
      if it.name == b.name then
        local q = it.quality or "normal"
        local proto = prototypes.quality[q]
        list[#list + 1] = { name = b.name, quality = q, count = it.count, per = b.per, order = order, level = proto and proto.level or 0 }
        total = total + it.count * b.per
      end
    end
  end
  table.sort(list, function(a, b)
    if a.order ~= b.order then return a.order < b.order end
    return a.level < b.level
  end)
  return list, total
end

-- Uses up what bound n of them (the last one may bind fewer than it could).
local function use_binders(inv, list, n)
  for _, b in ipairs(list) do
    if n <= 0 then return end
    local took = inv.remove({ name = b.name, count = math.min(b.count, math.ceil(n / b.per)), quality = b.quality })
    n = n - took * b.per
  end
end

-- In one chest: up to W.amount (give or take W.spread) stabilized cheliophyll become unstable, each
-- keeping its quality, as far as the carbon and carbon fiber there bind them (used up).
-- Returns how many.
function CS.wake(inv, budget)
  local contents = inv.get_contents()
  local binders, can_bind = binders_in(contents)
  budget = math.min(budget, can_bind)
  local woken = 0
  for _, it in pairs(contents) do
    if budget <= 0 then break end
    if it.name == S.INERT_CHELIOPHYLL then
      local q = it.quality or "normal"
      local took = inv.remove({ name = S.INERT_CHELIOPHYLL, count = math.min(it.count, budget), quality = q })
      if took > 0 then
        local put = inv.insert({ name = S.CHELIOPHYLL, count = took, quality = q })
        if put < took then inv.insert({ name = S.INERT_CHELIOPHYLL, count = took - put, quality = q }) end
        woken = woken + put
        budget = budget - put
      end
    end
  end
  if woken > 0 then use_binders(inv, binders, woken) end
  return woken
end

function CS.wake_budget(amount)
  return math.floor((amount or W.amount) * (1 + (math.random() * 2 - 1) * W.spread) + 0.5)
end

local CHESTS = { "container", "logistic-container" }

-- An arc like the thunderstrike's bounces (a tesla beam that deals nothing) from where the charge came
-- to a chest whose cheliophyll it woke; red for a red sprite.
local function arc(surface, from, chest, red)
  local name = red and S.CHAIN_BEAM_RED or S.CHAIN_BEAM
  if not (from and prototypes.entity[name]) then return end
  local to = chest.position
  surface.create_entity({
    name = name, position = from, source_position = from, target_position = { x = to.x, y = to.y },
    duration = S.THUNDER.chain_beam_ticks,
  })
end

-- The chests found: each wakes up to the amount (give or take W.spread). from (optional): where the
-- charge came from, for the arc to each chest that woke some.
local function wake_found(surface, find, amount, from, red)
  for _, c in pairs(surface.find_entities_filtered(find)) do
    local inv = c.get_inventory(defines.inventory.chest)
    if inv and CS.wake(inv, CS.wake_budget(amount)) > 0 then arc(surface, from, c, red) end
  end
end

-- The chests within W.radius tiles of a building's sides. from: see wake_found (nil: the building).
local function wake_around(entity, amount, from, red)
  local bb = entity.bounding_box
  local r = W.radius - 0.1 -- (a chest that many tiles away only touches it)
  wake_found(entity.surface, { type = CHESTS,
    area = { { bb.left_top.x - r, bb.left_top.y - r }, { bb.right_bottom.x + r, bb.right_bottom.y + r } } }, amount,
    from or entity.position, red)
end

-- A thunderstrike of the inductor has struck (from scripts/thunder.lua, which knows where it lands and
-- the rod that took it; the game tells of such a bolt only at the rod's tip, some tiles north of it).
-- Taken by a rod (it deals no damage then): the chests within W.radius tiles of the rod's sides, as
-- with any lightning. On the ground: the chests up to W.radius tiles outside its blast (radius), so one
-- standing clear of the blast wakes unharmed.
-- (the arcs to the chests that woke start where it landed: the rod's tip, or the ground; red: a red sprite)
function CS.bolt_struck(surface, pos, radius, rod, red)
  if rod and rod.valid then wake_around(rod, W.amount, pos, red); return end
  wake_found(surface, { type = CHESTS, position = pos, radius = (radius or 0) + W.radius }, W.amount, pos, red)
end

-- on_script_trigger_effect: a planet's lightning (other mods' too) taken by a lightning rod.
function CS.on_trigger(ev)
  if ev.effect_id ~= W.effect_id then return end
  local pos = ev.target_position
  if not pos and ev.target_entity and ev.target_entity.valid then pos = ev.target_entity.position end
  local surface = pos and game.surfaces[ev.surface_index]
  if not surface then return end
  -- a lightning rod (or collector) struck: within W.radius tiles of its sides (the place the game gives
  -- is not its middle)
  local rod = ev.target_entity
  if not (rod and rod.valid and rod.type == "lightning-attractor") then
    -- (in case the game gives only the place: a rod right there)
    rod = surface.find_entities_filtered({ type = "lightning-attractor", position = pos, radius = 1.5, limit = 1 })[1]
  end
  if rod then wake_around(rod, W.amount, pos); return end
  wake_found(surface, { type = CHESTS, position = pos, radius = W.radius }, W.amount, pos)
end

-- An accumulator destroyed (on_entity_died): the charge it held, all at once.
function CS.accumulator_died(entity)
  local amount = (entity.energy or 0) * W.per_joule
  if amount < 1 then return end
  wake_around(entity, amount)
end

------------------------------------------------------------------------------------------------
-- Records
------------------------------------------------------------------------------------------------
-- A site's record kept (link: the link it was part of as a condenser, so that link goes on as it is).
local function keep(site, link)
  site.link = link
  site.si = site.entity.surface.index
  storage.condenser_sites[site.entity.unit_number] = site
  L.mark(site.si)
  return site
end

-- A site on the map without a record: a body, or a replacing site (to the quality its recipe has).
function CS.on_found(entity)
  local site = { entity = entity, kind = entity.name == S.BODY and "implant" or "replace" }
  if site.kind == "replace" then
    local recipe, q = entity.get_recipe()
    local nxt = entity.quality.next
    site.from_quality = entity.quality.name
    site.target = (recipe and q and q.name) or (nxt and nxt.name) or entity.quality.name
    site.direction = entity.direction
    site.photons, site.activity = 0, 1
    if not recipe then
      entity.set_recipe(SC.replace, site.target)
      entity.recipe_locked = true
    end
  end
  keep(site)
  L.flush()
  return site
end

-- How far the condenser item used to build it had spoiled (0 when none was used: a script, the editor).
local function spoil_of(ev)
  if not ev then return 0 end
  local ok, v = pcall(function()
    local inv = ev.consumed_items
    if inv and inv.valid then
      for i = 1, #inv do
        local st = inv[i]
        if st.valid_for_read and st.name == S.CONDENSER then return st.spoil_percent end
      end
    end
    local st = ev.stack
    if st and st.valid_for_read and st.name == S.CONDENSER then return st.spoil_percent end
  end)
  return ok and tonumber(v) or 0
end

local function set_spoil(stack, spoil)
  pcall(function() stack.spoil_percent = math.max(0, math.min(0.999, spoil)) end)
end

-- Gives a condenser back as an item as far spoiled as it was (when it may not stand there).
local function give_back(entity, player, spoil)
  local tmp = game.create_inventory(1)
  local surface, position, force = entity.surface, entity.position, entity.force
  entity.mine({ inventory = tmp, force = true, raise_destroyed = false, ignore_minable = true })
  local st = tmp[1]
  if st.valid_for_read then
    set_spoil(st, spoil)
    local put = 0
    if player then
      put = player.insert(st)
    else
      local inv = SITE.hub_inventory(surface)
      put = inv and inv.insert(st) or 0
    end
    if put < st.count then
      st.count = st.count - put
      surface.spill_item_stack({ position = position, stack = st, force = force })
    end
  end
  tmp.destroy()
end

local function refuse(entity, player, back)
  local msg = { "iosys-msg.condenser-attach" }
  if player then player.create_local_flying_text({ text = msg, create_at_cursor = true }) else entity.force.print(msg) end
  back(entity, player)
end

-- Built (registry.lua; ev: the build event, for the item used).
function CS.on_built(entity, player, return_item, ev)
  local name = entity.name
  if S.is_condenser_site(name) then
    if storage.condenser_sites[entity.unit_number] then return end
    -- (from the second on: exactly against another one, a condenser or the ghost of one)
    if not L.can_attach(entity) then refuse(entity, player, return_item); return end
    CS.on_found(entity)
  elseif name == S.CONDENSER then
    local spoil = spoil_of(ev)
    local back = function(e, p) give_back(e, p, spoil) end
    CH.on_built(entity, player, back, math.max(MIN_ACTIVITY, 1 - spoil))
  else
    CH.on_built(entity, player, return_item)
  end
end

local function forget_site(unit)
  local site = storage.condenser_sites[unit]
  storage.condenser_sites[unit] = nil
  -- (its link is worked out again: the leaves it kept turn back if nothing else holds them)
  if site then
    local link = L.of(site)
    L.mark(site.si or link and link.surface)
  end
end

-- Removed (registry.lua; buffer: what the one who mined it gets, nil when it died).
function CS.on_removed(entity, buffer)
  local unit = entity.unit_number
  local name = entity.name
  if S.is_condenser_site(name) then
    local site = storage.condenser_sites[unit]
    if buffer then
      local done = false
      for i = 1, #buffer do
        local st = buffer[i]
        if st.valid_for_read then
          if st.name == SC.done then
            done = true
            st.clear()
          elseif st.name == S.CONDENSER and site and site.activity then set_spoil(st, 1 - math.min(1, site.activity)) end
        end
      end
      -- (the swap just finished, only not made the condenser yet: CS.tick. The new body comes back)
      if done and site and site.kind == "replace" then
        local st = { name = S.BODY, count = 1, quality = site.target }
        if buffer.insert(st) < 1 then
          entity.surface.spill_item_stack({ position = entity.position, force = entity.force, stack = st })
        end
      end
    end
    forget_site(unit)
  else
    if name == S.CONDENSER and buffer then
      local rec = storage.condensers[unit]
      if rec then
        for i = 1, #buffer do
          local st = buffer[i]
          -- (an overgrown one: fresh, what is above 100 % is lost)
          if st.valid_for_read and st.name == S.CONDENSER then set_spoil(st, 1 - math.min(1, rec.activity)) end
        end
      end
    end
    CH.on_removed(entity)
  end
end

-- What a site left in its input and its fuel slots goes to the hub (a body, cheliophyll not burned).
local function empty_input(e)
  local list = {}
  for _, id in ipairs({ defines.inventory.crafter_input, defines.inventory.fuel }) do
    local inv = e.get_inventory(id)
    for _, it in pairs(inv and inv.get_contents() or {}) do
      list[#list + 1] = { name = it.name, count = it.count, quality = it.quality }
    end
    if inv then inv.clear() end
  end
  give(e.surface, e.position, e.force, list)
end

-- The circuit wires a player put on a condenser and what its circuit panel sets, kept while its body is
-- swapped (another building stands there meanwhile, one that takes no wires). A wire to another
-- condenser also keeps where that stands: its body may be swapped at the same time.
local WIRES = { defines.wire_connector_id.circuit_red, defines.wire_connector_id.circuit_green }
local CIRCUIT = { "input_networks", "output_networks", "circuit_enable_disable", "circuit_condition",
  "connect_to_logistic_network", "logistic_condition",
  "circuit_set_recipe", "circuit_read_contents", "include_in_crafting", "circuit_read_ingredients", "read_fuel",
  "circuit_read_recipe_finished", "circuit_recipe_finished_signal", "circuit_read_working", "circuit_working_signal" }
local function save_circuit(e, site)
  local wires = {}
  for _, id in ipairs(WIRES) do
    local c = e.get_wire_connector(id, false)
    for _, w in pairs(c and c.connections or {}) do
      local to = w.target
      if w.origin == defines.wire_origin.player and to and to.valid and to.owner.valid then
        local p = to.owner.position
        wires[#wires + 1] = { id = id, to = to.owner, to_id = to.wire_connector_id,
          at = to.owner.name == S.CONDENSER and { x = p.x, y = p.y } or nil }
      end
    end
  end
  site.wires = wires[1] and wires or nil
  local cb = e.get_control_behavior()
  if cb then
    site.circuit = {}
    for _, k in ipairs(CIRCUIT) do
      local ok, v = pcall(function() return cb[k] end)
      if ok then site.circuit[k] = v end
    end
  end
end
local function load_circuit(e, site)
  for _, w in ipairs(site.wires or {}) do
    local to = w.to
    if not (to and to.valid) then
      to = nil
      if w.at then
        to = e.surface.find_entities_filtered({ name = S.CONDENSER, position = w.at, limit = 1 })[1]
        if not to then
          -- (still being swapped itself: it puts the wire back when it is done)
          for _, other in pairs(storage.condenser_sites) do
            local o = other.entity
            if other.kind == "replace" and o.valid and o.surface == e.surface and o.position.x == w.at.x and o.position.y == w.at.y then
              other.wires = other.wires or {}
              table.insert(other.wires, { id = w.to_id, to = e, to_id = w.id, at = { x = e.position.x, y = e.position.y } })
            end
          end
        end
      end
    end
    if to and to ~= e then
      local a, b = e.get_wire_connector(w.id, true), to.get_wire_connector(w.to_id, true)
      if a and b then a.connect_to(b, false, defines.wire_origin.player) end
    end
  end
  if site.circuit then
    local cb = e.get_or_create_control_behavior()
    for _, k in ipairs(CIRCUIT) do
      if site.circuit[k] ~= nil then pcall(function() cb[k] = site.circuit[k] end) end
    end
  end
end

-- The condenser again after a replacing site, with what it kept. (Its link's activity becomes the
-- mean of its condensers' with it; with others in its link it takes their second sun's switches.)
local function restore(built, site)
  local rec = CH.record_condenser(built, math.max(MIN_ACTIVITY, site.activity or 1), site.link)
  if not built.valid then return nil end
  if (site.photons or 0) > 0 then
    built.insert_fluid({ name = S.PHOTONS, amount = math.min(site.photons, CH.capacity(rec)) })
  end
  local link = L.of(rec)
  local alone = not link or #(link.live or {}) <= 1
  for _, k in ipairs(CS.SETTINGS) do
    if alone or k == "activity_wires" then rec[k] = site[k] end
  end
  if alone and site.sun_circuit then rec.sun_wires = { red = true, green = true } end -- (a site from before)
  load_circuit(built, site)
  CH.wire_activity(rec)
  CH.update_one(rec, 0)
  return rec
end

-- The cheliophyll died: the condenser becomes its body (chelios.lua CH.die; the photons are gone
-- and the leaves turn back).
function CS.become_body(rec)
  local e = rec.entity
  if not e.valid or rec.infinite then return end
  local surface, position, force = e.surface, e.position, e.force
  local viewers = SITE.viewers(e)
  local link = rec.link
  CH.on_removed(e)
  local body = SITE.replace(e, S.BODY, e.quality.name, e.direction)
  if not body then return end
  -- (it stays in its link: the others still stand together through it)
  keep({ entity = body, kind = "implant" }, link)
  for _, player in pairs(viewers) do player.opened = body end
  force.print({ "iosys-msg.condenser-died", U.gps(position, surface) })
end

------------------------------------------------------------------------------------------------
-- Replacing the body
------------------------------------------------------------------------------------------------
-- What the condenser's side panel set, kept through a replacing site.
CS.SETTINGS = { "sun_switch", "sun_wires", "plant_on", "plant_boost", "plant_wires", "activity_wires" }

function CS.researched(force) return U.researched(force, S.TECH_CHELIOS) end

-- The quality a condenser's body can be swapped for (a quality prototype), or nil.
function CS.next_quality(entity)
  local nxt = entity.quality.next
  if nxt and entity.force.is_quality_unlocked(nxt) then return nxt end
  return nil
end

-- Starts swapping the body. Returns the site, or nil and why not.
function CS.start(rec)
  local e = rec.entity
  if not (e.valid and e.name == S.CONDENSER and not rec.dead) then return nil end
  if not CS.researched(e.force) then return nil, { "iosys-msg.body-not-researched" } end
  local nxt = CS.next_quality(e)
  if not nxt then return nil, { "iosys-msg.body-max-quality" } end
  local site = {
    kind = "replace", from_quality = e.quality.name, target = nxt.name, direction = e.direction,
    photons = e.get_fluid_count(S.PHOTONS), activity = rec.activity,
  }
  for _, k in ipairs(CS.SETTINGS) do site[k] = rec[k] end
  if rec.sun_circuit then site.sun_wires = { red = true, green = true } end
  save_circuit(e, site)
  local link = rec.link
  CH.on_removed(e)
  -- (as it stood: its water and photon connections stay where the linked ones beside it meet them)
  local built = SITE.replace(e, S.BODY_REPLACE, site.from_quality, site.direction)
  if not built then return nil end
  site.entity = built
  -- (in its link, which keeps its leaves while the body is swapped)
  keep(site, link)
  L.flush()
  built.set_recipe(SC.replace, site.target)
  built.recipe_locked = true
  return site
end

-- Cancels it: the condenser as it was, the body put in goes to the hub. Not when the hub has no
-- room for it (returns nil and why).
function CS.cancel(site)
  local e = site.entity
  if not e.valid then return nil end
  local inv = SITE.hub_inventory(e.surface)
  local input = e.get_inventory(defines.inventory.crafter_input)
  local expect = {}
  for _, it in pairs(input and input.get_contents() or {}) do
    expect[#expect + 1] = { name = it.name, count = it.count, quality = it.quality }
  end
  if e.is_crafting() and e.crafting_progress > 0 then
    expect[#expect + 1] = { name = S.BODY, count = 1, quality = site.target }
  end
  -- (the swap just finished, only not made the condenser yet: CS.tick. The new body comes back too)
  local done = SITE.step_done(e) and { name = S.BODY, count = 1, quality = site.target } or nil
  expect[#expect + 1] = done
  if inv and not SITE.fits(inv, expect) then return nil, { "iosys-msg.body-hub-full" } end
  empty_input(e)
  give(e.surface, e.position, e.force, e.set_recipe(nil) or {})
  give(e.surface, e.position, e.force, { done })
  storage.condenser_sites[e.unit_number] = nil
  L.mark(site.si)
  local built = SITE.replace(e, S.CONDENSER, site.from_quality, site.direction)
  if built then return restore(built, site) end
  return nil
end

-- A finished site becomes the condenser.
local function finish(unit, site)
  local e = site.entity
  local surface, position, force = e.surface, e.position, e.force
  local viewers = SITE.viewers(e)
  if site.kind == "replace" then give(surface, position, force, e.set_recipe(nil) or {}) end
  empty_input(e)
  storage.condenser_sites[unit] = nil
  L.mark(site.si)
  local quality = site.kind == "replace" and site.target or e.quality.name
  local direction = site.kind == "replace" and site.direction or e.direction
  local built = SITE.replace(e, S.CONDENSER, quality, direction)
  if not built then return end
  local rec
  if site.kind == "replace" then
    rec = restore(built, site)
    -- the old body, of the quality the condenser had
    give(surface, position, force, { { name = S.BODY, count = 1, quality = site.from_quality } })
    force.print({ "iosys-msg.body-replaced", U.gps(position, surface) })
  else
    rec = CH.record_condenser(built, 1, site.link)
    force.print({ "iosys-msg.condenser-built", U.gps(position, surface) })
  end
  if rec and built.valid then
    for _, player in pairs(viewers) do player.opened = built end
  end
end

-- Its status line: its own words while it works ("working" in the game's), the game's otherwise
-- (no water, no cheliophyll, ...). Written when that changes.
local WORKING = { implant = "iosys-gui.body-implanting", replace = "iosys-gui.body-replacing" }
local function show_status(site)
  local e = site.entity
  local working = e.status == defines.entity_status.working
  if site.working == working then return end
  site.working = working
  e.custom_status = working and { diode = defines.entity_status_diode.green, label = { WORKING[site.kind] } } or nil
end

-- Every half second (control.lua).
function CS.tick()
  for unit, site in pairs(storage.condenser_sites) do
    if not site.entity.valid then
      forget_site(unit)
    elseif SITE.step_done(site.entity) then
      finish(unit, site)
    else
      show_status(site)
    end
  end
end

function CS.cleanup()
  for unit, site in pairs(storage.condenser_sites) do
    if not site.entity.valid then forget_site(unit) end
  end
end

-- Records again from the map (configuration change).
function CS.rescan()
  CS.cleanup()
  if not prototypes.entity[S.BODY] then return end
  for _, surface in pairs(game.surfaces) do
    if surface.platform then
      for _, e in pairs(surface.find_entities_filtered({ name = { S.BODY, S.BODY_REPLACE } })) do
        if not storage.condenser_sites[e.unit_number] then CS.on_found(e) end
      end
    end
  end
  L.rescan()
end

------------------------------------------------------------------------------------------------
-- The panel beside the window of a condenser (the swap) or of a replacing site (cancel)
------------------------------------------------------------------------------------------------
local PANEL = "iosys_body_panel"

local function close_panel(player)
  local frame = player.gui.relative[PANEL]
  if frame then frame.destroy() end
end

function CS.open_panel(player, entity)
  close_panel(player)
  if not (entity and entity.valid) then return end
  local name, unit = entity.name, entity.unit_number
  local target, button
  if name == S.BODY_REPLACE then
    local site = storage.condenser_sites[unit]
    if not site then return end
    target = site.target
    button = { caption = { "iosys-gui.body-cancel" }, tooltip = { "iosys-gui.body-cancel-tip" }, handler = handlers.body_cancel }
  elseif name == S.CONDENSER then
    local rec = storage.condensers[unit]
    if not (rec and not rec.dead and CS.researched(entity.force)) then return end
    local nxt = CS.next_quality(entity)
    if not nxt then return end -- (the highest quality there is: nothing to swap)
    target = nxt.name
    button = { caption = { "iosys-gui.body-replace", nxt.localised_name }, handler = handlers.body_start }
  else
    return
  end
  local frame = player.gui.relative.add({
    type = "frame", name = PANEL, direction = "vertical", caption = { "iosys-gui.body-title" },
    anchor = { gui = defines.relative_gui_type.assembling_machine_gui, position = defines.relative_gui_position.right, name = name },
  })
  local box = frame.add({ type = "frame", style = "inside_shallow_frame_with_padding", direction = "vertical" })
  box.add({ type = "label", caption = { "iosys-gui.body-needs", "[item=" .. S.BODY .. ",quality=" .. target .. "] × 1" } })
  if name == S.CONDENSER then
    local note = box.add({ type = "label", caption = { "iosys-gui.body-stops" } })
    note.style.single_line = false
    note.style.maximal_width = 320
  end
  flib_gui.add(frame, {
    type = "button", name = "iosys_body_button", caption = button.caption, tooltip = button.tooltip,
    tags = { unit = unit },
    handler = { [defines.events.on_gui_click] = button.handler },
  })
end

local function fly(player, text)
  player.create_local_flying_text({ text = text, create_at_cursor = true })
end

handlers.body_start = function(e)
  local player = game.get_player(e.player_index)
  local rec = storage.condensers[e.element.tags.unit]
  if not (player and rec and rec.entity.valid and rec.entity.force == player.force) then return end
  local site, err = CS.start(rec)
  if site then
    player.opened = site.entity
  elseif err then
    fly(player, err)
  end
end

handlers.body_cancel = function(e)
  local player = game.get_player(e.player_index)
  local site = storage.condenser_sites[e.element.tags.unit]
  if not (player and site and site.entity.valid and site.entity.force == player.force) then return end
  local rec, err = CS.cancel(site)
  if rec then
    player.opened = rec.entity
  elseif err then
    fly(player, err)
  end
end

flib_gui.add_handlers(handlers, nil, "iosys_body")

return CS
