-- L.U.M.E.N. predictor: an observatory is upgraded in its place (research: orbital predictive strike).
--
-- The button in the observatory's window turns it into a construction site: an assembler whose
-- recipe the script sets and locks. It takes the materials in two steps (S.PREDICTOR_CFG.steps):
-- speed modules 3 in the quality the predictor will have, then the eggs (normal quality, or
-- that quality too with the startup setting "iosys-predictor-egg-quality"). When the second step
-- is done the site becomes the predictor. A built predictor is raised one quality level the same
-- way, at half the cost (S.PREDICTOR_CFG.raise_steps). While a site stands there is no observatory
-- on that platform: its radars wait. The gaze power it had is kept through the work (site.gaze).
-- Cancelling (the button in the site's window) or mining the site gives back what it was and the
-- materials: to the platform's hub when cancelled, to the one who mines it otherwise.
--
-- storage.sites[unit number] = { entity, from_name, from_quality, target (quality name), stage, gaze }
-- (Asked of the game with tools/repro/iosys-repro-site: changing the recipe or mining the site
-- gives back the ingredients of a craft in progress; a finished step leaves its marker item in the
-- output, and the next craft would start at once, so the sites are looked at every half second.)
local flib_gui = require("__flib__.gui")
local S = require("shared")
local U = require("scripts.util")
local R = require("scripts.registry")
local G = require("scripts.gazer")
local SITE = require("scripts.site")

local P = {}
local C = S.PREDICTOR_CFG
local handlers = {}

local function egg_quality(target)
  local s = settings.startup["iosys-predictor-egg-quality"]
  return (s and s.value) and target or "normal"
end

-- The quality a step's materials are asked in.
function P.step_quality(site)
  return site.stage == 1 and site.target or egg_quality(site.target)
end

-- The steps of a site: building a predictor, or raising one's quality (half the cost).
local function steps_of(site)
  return site.from_name == S.PREDICTOR and C.raise_steps or C.steps
end
P.steps_of = steps_of

-- What a step takes, as stacks: { name, count, quality }.
local function step_stacks(site, stage)
  local q = stage == 1 and site.target or egg_quality(site.target)
  local list = {}
  for _, ing in ipairs(steps_of(site)[stage].ingredients) do
    list[#list + 1] = { name = ing[1], count = ing[2], quality = q }
  end
  return list
end

local hub_inventory = SITE.hub_inventory
local function give(surface, position, force, stacks) SITE.give(surface, position, force, stacks, C.done) end

-- Sets the recipe of the site's step. Returns what the game took out of the site for it.
local function set_step(site)
  local e = site.entity
  local back = e.set_recipe(steps_of(site)[site.stage].recipe, P.step_quality(site))
  e.recipe_locked = true
  return back or {}
end

-- A gazer record for a building made from a site, with the gaze power the site kept (the gazer's
-- update keeps it within what the new building holds).
local function record(built, site)
  local g = R.gazer_record(built)
  if g and site.gaze then g.gaze = site.gaze end
  return g
end

local replace = SITE.replace

local function forget_caches()
  R.forget_orbits()
  G.forget()
end

-- Whether the force may upgrade: the research is done.
function P.researched(force) return U.researched(force, S.TECH_PREDICT) end

-- The quality a built predictor can be raised to (a quality prototype), or nil.
function P.next_quality(entity)
  local nxt = entity.quality.next
  if nxt and entity.force.is_quality_unlocked(nxt) then return nxt end
  return nil
end

-- Starts the construction: an observatory becomes a site for a predictor of its quality, a
-- predictor a site for one of the next quality. Returns the site, or nil and why not.
function P.start(g)
  local e = g.entity
  if not (e.valid and not g.infinite) then return nil end
  if not P.researched(e.force) then return nil, { "iosys-msg.predictor-not-researched" } end
  local from_name, from_quality = e.name, e.quality.name
  local target = from_quality
  if from_name == S.PREDICTOR then
    local nxt = P.next_quality(e)
    if not nxt then return nil, { "iosys-msg.predictor-max-quality" } end
    target = nxt.name
  end
  local surface, force = e.surface, e.force
  local gaze = g.gaze
  R.drop_gazer(e.unit_number)
  local built = replace(e, from_name == S.PREDICTOR and S.PREDICTOR_RAISE_SITE or S.PREDICTOR_SITE, target)
  if not built then return nil end
  local site = { entity = built, from_name = from_name, from_quality = from_quality, target = target, stage = 1, gaze = gaze }
  storage.sites[built.unit_number] = site
  set_step(site)
  G.hold_radars(surface, force)
  forget_caches()
  return site
end

-- Everything the site has taken so far, to give back: the finished steps' materials. (What lies
-- in it now, and a craft in progress, the game gives back itself. done: the step it is at is finished
-- too, only not moved on yet: P.tick.)
local function consumed(site, done)
  local list = {}
  for stage = 1, done and site.stage or site.stage - 1 do
    for _, st in ipairs(step_stacks(site, stage)) do list[#list + 1] = st end
  end
  return list
end

local fits = SITE.fits

-- Cancels the construction: the building is what it was again, the materials go to the hub.
-- Not when the hub has no room for them (returns nil and why).
function P.cancel(site)
  local e = site.entity
  if not e.valid then return nil end
  local surface, position, force = e.surface, e.position, e.force
  local inv = hub_inventory(surface)
  local input = e.get_inventory(defines.inventory.crafter_input)
  -- what will come back: the finished steps, what lies in it, and the craft in progress
  local done = SITE.step_done(e)
  local expect = consumed(site, done)
  for _, it in pairs(input and input.get_contents() or {}) do
    expect[#expect + 1] = { name = it.name, count = it.count, quality = it.quality }
  end
  if e.is_crafting() and e.crafting_progress > 0 then
    for _, st in ipairs(step_stacks(site, site.stage)) do expect[#expect + 1] = st end
  end
  if inv and not fits(inv, expect) then return nil, { "iosys-msg.predictor-hub-full" } end
  -- what lies in it goes over as it is (the eggs keep their age)
  if inv and input then
    for i = 1, #input do
      local stack = input[i]
      if stack.valid_for_read then
        local put = inv.insert(stack)
        if put >= stack.count then stack.clear() else stack.count = stack.count - put end
      end
    end
  end
  local back = e.set_recipe(nil) or {}
  give(surface, position, force, back)
  give(surface, position, force, consumed(site, done))
  storage.sites[e.unit_number] = nil
  local built = replace(e, site.from_name, site.from_quality)
  forget_caches()
  if built then return record(built, site) end
  return nil
end

-- The site was mined (buffer: what the miner gets; the game has put in what lay in the site and a
-- craft in progress) or died (no buffer: nothing comes back).
function P.on_removed(entity, buffer)
  local site = storage.sites[entity.unit_number]
  if not (site and buffer) then return end
  local done = false
  for i = 1, #buffer do
    local stack = buffer[i]
    if stack.valid_for_read and stack.name == C.done then
      done = true
      stack.clear()
    end
  end
  local stacks = consumed(site, done)
  stacks[#stacks + 1] = { name = site.from_name, count = 1, quality = site.from_quality }
  for _, st in ipairs(stacks) do
    local put = buffer.insert(st)
    if put < st.count then
      entity.surface.spill_item_stack({
        position = entity.position, force = entity.force,
        stack = { name = st.name, count = st.count - put, quality = st.quality },
      })
    end
  end
end

local previous_quality = SITE.previous_quality

-- A site on the map without a record (the registry is made again): taken as an observatory's, or
-- as a predictor's one level below when it is a raising site or its recipe is one of raising the quality.
function P.on_found(entity)
  local site = { entity = entity, from_name = S.GAZER, from_quality = entity.quality.name, target = entity.quality.name, stage = 1 }
  local recipe = entity.get_recipe()
  local name = recipe and recipe.name
  local below = previous_quality(entity.quality.name)
  if below and (entity.name == S.PREDICTOR_RAISE_SITE or name == C.raise_steps[1].recipe or name == C.raise_steps[2].recipe) then
    site.from_name, site.from_quality = S.PREDICTOR, below
  end
  if name and name == steps_of(site)[2].recipe then site.stage = 2 end
  storage.sites[entity.unit_number] = site
  if not recipe then set_step(site) end
end

local step_done = SITE.step_done

-- Every half second (from control.lua): a finished step moves the site on, the last one makes
-- the predictor; and the platform's radars wait.
function P.tick()
  for unit, site in pairs(storage.sites) do
    local e = site.entity
    if not e.valid then
      storage.sites[unit] = nil
    else
      local surface, position, force = e.surface, e.position, e.force
      if step_done(e) then
        local viewers = {}
        for _, player in pairs(force.players) do
          if player.opened == e then viewers[#viewers + 1] = player end
        end
        if site.stage < #steps_of(site) then
          site.stage = site.stage + 1
          give(surface, position, force, set_step(site))
          e.get_output_inventory().clear()
          for _, player in pairs(viewers) do P.open_panel(player, e) end
        else
          give(surface, position, force, e.set_recipe(nil) or {})
          storage.sites[unit] = nil
          local built = replace(e, S.PREDICTOR, site.target)
          forget_caches()
          if built then
            record(built, site)
            for _, player in pairs(viewers) do player.opened = built end
            force.print({ "iosys-msg.predictor-built", U.gps(position, surface) })
          end
        end
      else
        G.hold_radars(surface, force)
      end
    end
  end
end

------------------------------------------------------------------------------------------------
-- The panel beside the window of an observatory, a predictor or a site
------------------------------------------------------------------------------------------------
local PANEL = "iosys_predictor_panel"

local function close_panel(player)
  local frame = player.gui.relative[PANEL]
  if frame then frame.destroy() end
end

-- "[item] × 100" for each thing a step takes
local function step_text(site, stage)
  local text = { "" }
  for i, st in ipairs(step_stacks(site, stage)) do
    if i > 1 then text[#text + 1] = "  " end
    text[#text + 1] = "[item=" .. st.name .. ",quality=" .. st.quality .. "] × " .. st.count
  end
  return text
end

-- Opens the panel for the entity whose window the player has open (from on_gui_opened). It is
-- tied to that kind of window and that entity name, so it only shows while such a window is open.
function P.open_panel(player, entity)
  close_panel(player)
  if not (entity and entity.valid) then return end
  local name, unit = entity.name, entity.unit_number
  local site = storage.sites[unit]
  local is_site = S.is_predictor_site(name)
  if is_site then
    if not site then return end
  else
    if not (storage.gazers[unit] and P.researched(entity.force)) then return end
    -- a predictor of the highest quality there is: nothing more to do with it, so no panel
    if name == S.PREDICTOR and not P.next_quality(entity) then return end
  end
  local frame = player.gui.relative.add({
    type = "frame", name = PANEL, direction = "vertical",
    caption = { "entity-name." .. S.PREDICTOR },
    anchor = {
      gui = is_site and defines.relative_gui_type.assembling_machine_gui or defines.relative_gui_type.beacon_gui,
      position = defines.relative_gui_position.right,
      name = name,
    },
  })
  local box = frame.add({ type = "frame", style = "inside_shallow_frame_with_padding", direction = "vertical" })
  -- the steps: what each takes (the one being worked on in bold)
  local plan = site
  local button
  if not is_site then
    local target = entity.quality.name
    if name == S.PREDICTOR then
      local nxt = P.next_quality(entity)
      target = nxt and nxt.name or nil
    end
    plan = target and { target = target, stage = 0, from_name = name } or nil
    if name == S.PREDICTOR then
      button = plan and { caption = { "iosys-gui.predictor-raise", prototypes.quality[target].localised_name }, handler = handlers.predictor_start }
    else
      button = { caption = { "iosys-gui.predictor-upgrade" }, handler = handlers.predictor_start }
    end
  else
    button = { caption = { "iosys-gui.predictor-cancel" }, tooltip = { "iosys-gui.predictor-cancel-tip" }, handler = handlers.predictor_cancel }
  end
  if plan then
    for stage, step in ipairs(steps_of(plan)) do
      local line = { "iosys-gui.predictor-step", stage, { "recipe-name." .. step.recipe }, step_text(plan, stage) }
      local l = box.add({ type = "label", caption = line })
      if plan.stage == stage then l.style.font = "default-bold" end
      if plan.stage > stage then l.style.font_color = { 0.6, 0.6, 0.6 } end
    end
    if not is_site then
      local note = box.add({ type = "label", caption = { "iosys-gui.predictor-stops" } })
      note.style.single_line = false
      note.style.maximal_width = 320
    end
  end
  if button then
    flib_gui.add(frame, {
      type = "button", name = "iosys_predictor_button", caption = button.caption, tooltip = button.tooltip,
      tags = { unit = unit },
      handler = { [defines.events.on_gui_click] = button.handler },
    })
  end
end

local function fly(player, text)
  player.create_local_flying_text({ text = text, create_at_cursor = true })
end

handlers.predictor_start = function(e)
  local player = game.get_player(e.player_index)
  local g = storage.gazers[e.element.tags.unit]
  if not (player and g and g.entity.valid and g.entity.force == player.force) then return end
  local site, err = P.start(g)
  if site then
    player.opened = site.entity
  elseif err then
    fly(player, err)
  end
end

handlers.predictor_cancel = function(e)
  local player = game.get_player(e.player_index)
  local site = storage.sites[e.element.tags.unit]
  if not (player and site and site.entity.valid and site.entity.force == player.force) then return end
  local g, err = P.cancel(site)
  if g then
    player.opened = g.entity
  elseif err then
    fly(player, err)
  end
end

flib_gui.add_handlers(handlers, nil, "iosys_predictor")

return P
