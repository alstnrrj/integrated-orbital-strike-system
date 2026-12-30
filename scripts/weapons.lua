-- Weapon definitions: what the shared code (orders and the queue, the designator, the status window,
-- the effects) asks of each weapon, one table per weapon, so the shared code has no
-- "if weapon == ..." branches. A new weapon adds its table here.
--
-- This file holds the parts that need nothing but the numbers in shared.lua (so tests can load it
-- alone); the weapon's own script adds the parts that look at its buildings while the game runs
-- (see the end of scripts/kinetic.lua and scripts/thunder.lua).
--
-- Fields of a definition:
--   name, kind ("strike": fires through orders and the queue; "support": no strikes; "beam": held
--     down with the left button, scripts/beam.lua)
--   tech: research that unlocks it in the designator; area_tech / area_msg: research needed for
--     area orders, and the message when it is missing
--   jitter: part of the spacing area strike points are moved by; warning_default: default of the
--     player's impact warning setting
--   shot(st): what the player's designator state fires (a rod item name, a bolt kind)
--   cycle_shot(st, force, dir, cycle): picks the next shot (Ctrl + Shift + wheel)
--   fix_state(st, force) (optional): puts back a shot that may not be used (looked at every HUD update)
--   valid_shot(shot) (optional): whether a shot from another mod (remote interface) exists
--   params(shot): table with spacing / spacings (area grid); radius(shot): blast radius;
--   core_radius(shot, radius): filled centre of the preview
--   order_targets(targets, opts, w, h, ny): the order the targets of an area order are fired in
--   init_order(order, player, force, shot, quality): fields of a new order
--   prepare_targets(targets, mode, shot) (optional): marks on targets before firing
--   alert_name(order), tag_icon(order), tag_ticks: chat alert and map tag
--   mark_style(order): radius, filled centre radius (or nil) and colour of its map marks
--   hud(st, ready, tail, player): the designator HUD lines and tooltip (line 2 is replaced off a planet)
--   auto_shots(force) (optional): what automatic and integrated strikes may fire, { shot, caption } each
--   hits_moving (optional): true when it lands fast enough for moving enemies (integrated strike,
--     predicted strikes); hits_demolisher (optional): true when it may be chosen against demolishers
--   land_ticks(shot): ticks from firing to landing
--   kill_radius(shot): how far from where it lands it does its full damage (automatic strikes put
--     the enemies that fit within it under one shot)
--   damage_type: what its damage is (for the resistances of what a predicted strike fires at)
--   preview_colors(kind): preview colours when ready
--   reasons: status keys shown after "ready/total" in the status window
--   gui_group_init(g), gui_planet_line(g, ui), gui_platform_sum(acc, ui), queue_icon(order)
-- Added by the weapon's script (need the game running):
--   ready_count, fire, context, after_salvo, asleep, eta_state, eta_next, records, status,
--   gui_collect, gui_building_status, gui_building_detail, gui_building_tip, gui_platform_add,
--   camera_add, camera_extra, camera_key, camera_others (other platforms firing with the one shown), shot_damage (the damage of one shot, for predicted strikes),
--   damage_at(force, planet, shot, d) (what one shot does at distance d from where it lands),
--   parts_at(force, planet, shot, d) (the same as parts, one for each kind of damage, with piercing)
local S = require("shared")
local U = require("scripts.util")

local W = { defs = {} }

function W.get(weapon) return W.defs[weapon] end

-- What one shot of a weapon does to a prototype at distance d from where it lands, after the
-- resistance: by the parts of its damage when the weapon gives them (parts_at: several kinds of
-- damage, with piercing), else by its one kind (damage_type, damage_at). mult (optional): the
-- quality of the shot. own: a segmented unit, whose resistance the mod works out itself.
-- (On a segmented unit a weapon may do more than its hit: extra_on_segmented, the bounces of a
-- bolt along its body.)
function W.through(def, force, planet, shot, d, proto, mult, own)
  local extra = (own and def.extra_on_segmented) and def.extra_on_segmented(force, planet, shot, proto) * (mult or 1) or 0
  if def.parts_at then return U.through(proto, def.parts_at(force, planet, shot, d), mult, not own) + extra end
  local amount = (def.damage_at and def.damage_at(force, planet, shot, d) or 0) * (mult or 1)
  return U.damage_after(proto, def.damage_type, amount) + extra
end

-- The strike weapons in the game, in the order of S.WEAPONS.
function W.strike_weapons()
  local list = {}
  for _, weapon in ipairs(S.WEAPONS) do
    local d = W.defs[weapon]
    if d and d.kind == "strike" then list[#list + 1] = weapon end
  end
  return list
end

-- The tooltip of the HUD for a strike weapon: what is chosen, then what the designator does with
-- this weapon -- only what the force has researched. switch: the locale key of the line about
-- changing what it fires (nil while there is nothing to change to).
local function strike_tip(def, force, chosen, switch)
  local tip = { "", chosen, "\n", { "iosys-gui.hud-tip-point" } }
  local function line(key) tip[#tip + 1] = "\n"; tip[#tip + 1] = { key } end
  local area = not def.area_tech or U.researched(force, def.area_tech)
  if area then line("iosys-gui.hud-tip-area") end
  if area and U.researched(force, S.TECH_AREA) then line("iosys-gui.hud-tip-enemy") end
  if switch then line(switch) end
  if area then line("iosys-gui.hud-tip-density") end
  return tip
end

------------------------------------------------------------------------------------------------
-- Orbital kinetic weapons: K.O.M.E.T.
------------------------------------------------------------------------------------------------
local KD = {
  name = "kinetic", kind = "strike",
  tech = S.TECH_KINETIC, area_tech = S.TECH_CARPET, area_msg = "iosys-msg.carpet-not-researched",
  jitter = S.JITTER.kinetic, warning_default = "all",
  reasons = { "cooldown", "no-ammo", "no-power", "disabled", "moving" },
  tag_ticks = S.KINETIC.flight + 120,
  -- a rod falls for seconds: too slow for a group on the march, but a demolisher is long
  hits_demolisher = true, damage_type = "physical",
}
W.defs.kinetic = KD
-- (the fall of a normal bombarder's rod; one of higher quality lands sooner)
function KD.land_ticks() return S.rod_flight(0) end -- (at the longest: a bombarder of normal quality)
function KD.kill_radius(shot) return S.AMMO[shot].core_radius end

function KD.shot(st) return S.AMMO_ORDER[st.ammo] or S.AMMO_ORDER[1] end
function KD.cycle_shot(st, force, dir, cycle) st.ammo = cycle(st.ammo, #S.AMMO_ORDER, dir) end
function KD.valid_shot(shot) return S.AMMO[shot] ~= nil end
function KD.params(shot) return S.AMMO[shot] end
function KD.radius(shot) return S.AMMO[shot].outer_radius end
function KD.core_radius(shot) return S.AMMO[shot].core_radius end

-- Carpet strike: the rods come down row by row along the long side of the area (corner to corner
-- when it is nearly square), in a random direction. Rows with no target are skipped.
function KD.order_targets(targets, opts, w, h, ny)
  local key
  if w >= h * 1.3 then key = function(t) return t.i end
  elseif h >= w * 1.3 then key = function(t) return t.j end
  elseif opts.exact or math.random() < 0.5 then key = function(t) return t.i + t.j end
  else key = function(t) return t.i + (ny - 1 - t.j) end end
  local sign = (opts.exact or math.random() < 0.5) and 1 or -1
  for _, t in pairs(targets) do t.k = key(t) * sign end
  table.sort(targets, function(p, q) return p.k < q.k end)
  local rank, last = -1, nil
  for _, t in pairs(targets) do
    if t.k ~= last then rank, last = rank + 1, t.k end
    t.delay = rank * S.KINETIC.carpet_step
  end
end

function KD.init_order(order, player, force, shot, quality)
  order.ammo = shot
  order.quality = quality
  -- (the ore cracking, as the player has it now: the designator HUD; automatic strikes have no player)
  local st = player and storage.players and storage.players[player.index]
  order.crack = (st and st.crack) or nil
end

-- What the gazer's automatic strikes may fire with this weapon: { shot, caption } each.
function KD.auto_shots(force)
  if not U.researched(force, S.TECH_KINETIC) then return {} end
  local list = {}
  for i, ammo in ipairs(S.AMMO_ORDER) do
    if i == 1 or U.researched(force, S.TECH_TUNGSTEN) then
      list[#list + 1] = { shot = ammo, caption = { "", "[img=item/" .. ammo .. "] ", { "iosys-gui.rod-short-" .. ammo } } }
    end
  end
  return list
end

-- Large rod area strikes: the rods inside (wholly covered by the others) land with lighter effects;
-- the edge keeps the full ones (map setting "iosys-impact-effect-optimization").
function KD.prepare_targets(targets, mode, shot)
  if mode == "single" then return end
  local threshold = S.effect_optimization(U.setting("iosys-impact-effect-optimization")).area
  if threshold > 0 and #targets >= threshold then
    for i in pairs(U.inside_circles(targets, #targets, S.AMMO[shot].outer_radius)) do targets[i].lite = true end
  end
end

function KD.alert_name(order) return { "item-name." .. order.ammo } end
function KD.tag_icon(order) return { type = "item", name = order.ammo } end

function KD.mark_style(order)
  local a = S.AMMO[order.ammo]
  return a.outer_radius, a.core_radius, { 0.9, 0.12, 0.08, 0.9 }
end

function KD.hud(st, ready, tail, player)
  local ammo = KD.shot(st)
  local force = player and player.force
  local tip = { "item-name." .. ammo }
  if force then
    tip = strike_tip(KD, force, tip, U.researched(force, S.TECH_TUNGSTEN) and "iosys-gui.hud-tip-ammo" or nil)
  end
  -- the induced acceleration turned on (S.ACCEL; KD.accel_on and KD.accel_text: scripts/kinetic.lua):
  -- the accelerated rod's icon, and on the second line the cores' charge against what it takes
  -- ("(kept on)" after it when a right click keeps it on)
  local accel = force and KD.accel_on and KD.accel_on(st, force)
  local icon = accel and S.ACCEL.rods[ammo].item or ammo
  local second = { "", { "iosys-gui.hud-kinetic-2", S.count_text(ready) }, tail }
  if accel then
    second = { "", { "iosys-gui.hud-kinetic-2", S.count_text(ready) }, " · ",
      KD.accel_text(force, U.surface_planet(player.surface), ammo),
      st.accel_keep and { "", " ", { "iosys-gui.hud-accel-keep" } } or "", tail }
  end
  return { "", S.weapon_icon("kinetic"), " ", S.weapon_hud_name("kinetic"), "  [item=" .. icon .. "] ", S.shot_text(ammo, { "iosys-gui.rod-short-" .. ammo }) },
    second,
    tip
end

function KD.preview_colors()
  return { 1, 0.22, 0.12, 0.95 }, { 1, 0.25, 0.15, 0.2 }, { 0.35, 0.03, 0.02, 0.3 }
end

function KD.gui_group_init(g) g.ammo = {} end
function KD.gui_planet_line(g, ui) return ui.ammo_line(g.ammo) end
-- [bombarder] ready/total, then the rods by kind
function KD.gui_platform_sum(acc)
  local parts = { S.weapon_icon("kinetic") .. " " .. acc.ready .. "/" .. acc.count }
  for _, name in pairs(S.AMMO_ORDER) do
    if (acc.rods[name] or 0) > 0 then parts[#parts + 1] = "  [item=" .. name .. "] " .. S.count_text(acc.rods[name]) end
  end
  return parts
end
function KD.queue_icon(order) return "[item=" .. order.ammo .. "]", { "item-name." .. order.ammo } end

------------------------------------------------------------------------------------------------
-- Orbital electromagnetic weapons: thunderstrike inductor
------------------------------------------------------------------------------------------------
local TD = {
  name = "thunder", kind = "strike",
  tech = S.TECH_THUNDER,
  jitter = S.JITTER.thunder, warning_default = "single",
  reasons = { "stalled", "charging", "no-coils", "disabled", "moving" },
  tag_ticks = S.THUNDER.strike_delay + S.THUNDER.salvo_spread,
}
W.defs.thunder = TD

-- The bolt kind picked like ammo (blue / red sprite).
function TD.shot(st) return S.THUNDER_KINDS[st.thunder_kind] or "blue" end
function TD.cycle_shot(st, force, dir, cycle)
  st.thunder_kind = cycle(st.thunder_kind, #S.THUNDER_KINDS, dir)
  -- red sprites only after their research
  if S.THUNDER_KINDS[st.thunder_kind] == "red" and not U.researched(force, S.TECH_RED) then st.thunder_kind = 1 end
end
-- red sprites need their research (older saves may have picked red before it existed)
function TD.fix_state(st, force)
  if st.thunder_kind ~= 1 and not U.researched(force, S.TECH_RED) then st.thunder_kind = 1 end
end
function TD.params() return S.THUNDER end
function TD.radius(shot) return S.THUNDER.bolt_radius * (shot == "red" and S.RED.radius or 1) end
function TD.core_radius(shot, radius) return radius * 0.4 end

-- The preview keeps the grid order (its circles stay put between updates); the real order lands in
-- random order over the area.
function TD.order_targets(targets, opts)
  if opts.exact then return end
  for i = #targets, 2, -1 do
    local j = math.random(1, i)
    targets[i], targets[j] = targets[j], targets[i]
  end
end

-- The bolt kind is the one the order names ("blue" / "red": the gazer's automatic strikes have no
-- player), else the one the player picked in the designator (blue unless red is researched).
function TD.init_order(order, player, force, shot)
  local st = player and storage.players and storage.players[player.index]
  if shot == "blue" or shot == "red" then
    order.color = shot
  else
    order.color = S.THUNDER_KINDS[st and st.thunder_kind or 1] or "blue"
  end
  if order.color == "red" and not U.researched(force, S.TECH_RED) then order.color = "blue" end
end

-- What the gazer's automatic strikes may fire with this weapon: { shot, caption } each.
function TD.auto_shots(force)
  if not U.researched(force, S.TECH_THUNDER) then return {} end
  local list = {}
  for _, kind in ipairs(S.THUNDER_KINDS) do
    if kind ~= "red" or U.researched(force, S.TECH_RED) then
      list[#list + 1] = { shot = kind, caption = { "", "[img=iosys-bolt-" .. kind .. "] ", { "iosys-gui.thunder-kind-" .. kind } } }
    end
  end
  return list
end
TD.hits_moving = true -- a bolt lands at once (a rod falls for seconds)
TD.hits_demolisher = true
TD.damage_type = "electric"
function TD.land_ticks() return S.THUNDER.strike_delay end
function TD.kill_radius(shot) return TD.radius(shot) end

function TD.alert_name() return S.weapon_name("thunder") end
function TD.tag_icon() return { type = "virtual", name = "iosys-signal-stored-bolts" } end

function TD.mark_style(order)
  return TD.radius(order.color), nil, U.thunder_color(0.9, order.color)
end

function TD.hud(st, ready, tail, player)
  local kind = TD.shot(st)
  local force = player and player.force
  local tip = { "iosys-gui.thunder-kind-" .. kind }
  if force then
    tip = strike_tip(TD, force, tip, U.researched(force, S.TECH_RED) and "iosys-gui.hud-tip-kind" or nil)
  end
  return { "", S.weapon_icon("thunder"), " ", S.weapon_hud_name("thunder"), "  [img=iosys-bolt-" .. kind .. "] ", S.shot_text(kind, { "iosys-gui.shot-" .. kind }) },
    { "", { "iosys-gui.hud-thunder-2", S.count_text(ready) }, tail },
    tip
end

function TD.preview_colors(kind)
  local c = U.thunder_color(nil, kind)
  return { c[1], c[2], c[3], 0.95 }, { c[1], c[2], c[3], 0.2 }, { c[1] * 0.3, c[2] * 0.3, c[3] * 0.3, 0.3 }
end

function TD.gui_group_init(g) g.bolts, g.bolts_red = 0, 0 end
function TD.gui_planet_line(g, ui) return ui.bolts_line(g.bolts, g.bolts_red) end
-- [core] ready/total, then the bolts
function TD.gui_platform_sum(acc, ui)
  return { S.weapon_icon("thunder") .. " " .. acc.ready .. "/" .. acc.count .. "  " .. ui.bolts_line(acc.bolts, acc.bolts_red) }
end
function TD.queue_icon(order)
  local kind = order.color or "blue"
  return "[img=iosys-bolt-" .. kind .. "]", { "iosys-gui.thunder-kind-" .. kind }
end

------------------------------------------------------------------------------------------------
-- Orbital photonic weapons: C.H.E.L.I.O.S. (kind "beam": held down, not fired through orders and
-- the queue). Its HUD, ready count and camera are added by scripts/beam.lua. Until its own research
-- (step 5) it comes with the orbital weapons research.
------------------------------------------------------------------------------------------------
local CHD = {
  name = "chelios", kind = "beam",
  tech = S.TECH_BASE,
  damage_type = "laser",
}
W.defs.chelios = CHD
function CHD.shot() return "beam" end
function CHD.cycle_shot() end -- (one kind of beam)
-- L.U.M.E.N.'s automatic strikes (scripts/beam_auto.lua): its beams follow what they hunt, so moving
-- enemies too, and demolishers (heated long enough, they let more through than they heal).
-- In those strikes and in the integrated strike it can be chosen only with the predictive strike
-- research and a predictor of the force at work (needs_predictor: scripts/gazer_auto.lua, A.options).
CHD.hits_moving = true
CHD.hits_demolisher = true
CHD.needs_predictor = true
function CHD.auto_shots(force)
  if not U.researched(force, CHD.tech) then return {} end
  -- (in the lists of the automatic strikes beside the rods and bolts: the photon cannons, with the
  -- photons they fire)
  return { { shot = "beam", caption = { "", "[fluid=" .. S.PHOTONS .. "] ", { "iosys-gui.auto-photon-cannon" } } } }
end
function CHD.alert_name() return S.weapon_name("chelios") end

------------------------------------------------------------------------------------------------
-- Orbital planet gazer (support: lights up the map, no strikes). Its designator actions, HUD and
-- preview are added by scripts/gazer.lua (on_point, on_area, preview_info, hud, ready_count,
-- camera_add, camera_key).
------------------------------------------------------------------------------------------------
local GD = {
  name = "gazer", kind = "support",
  tech = S.TECH_GAZER,
}
W.defs.gazer = GD

-- Its "shot" is its mode: "explore" (exploration coverage: lights an area for a while) or "watch"
-- (continuous coverage: paints zones that stay in sight, scripts/gazer_zones.lua).
S.GAZER_MODES = { "explore", "watch" }
function GD.shot(st) return S.GAZER_MODES[st.gazer_mode or 1] or "explore" end
function GD.cycle_shot(st, force, dir, cycle) st.gazer_mode = cycle(st.gazer_mode or 1, #S.GAZER_MODES, dir) end

------------------------------------------------------------------------------------------------
-- Asteroid Slinger (kind "direct": one single shot where the player clicks, never an area or
-- automatic strikes; through an order only when none is held and it waits in the queue). Its "shot" is the size of asteroid it drops. What looks at
-- its docks (ready_count, on_point, camera_add) is added by scripts/slinger.lua.
------------------------------------------------------------------------------------------------
local SD = {
  name = "slinger", kind = "direct",
  tech = S.TECH_SLINGER,
  warning_default = "all",
  damage_type = "physical",
  hits_demolisher = false,
  tag_ticks = S.SLINGER.flight + 120,
}
W.defs.slinger = SD
-- (the asteroid each size shows while none is held: the game's metallic one)
SD.ICON = {
  [S.SLINGER_SHOTS.medium] = "[entity=medium-metallic-asteroid]", [S.SLINGER_SHOTS.big] = "[entity=big-metallic-asteroid]",
  [S.SLINGER_SHOTS.huge] = "[entity=huge-metallic-asteroid]",
}
function SD.shot(st) return S.SLINGER_ORDER[st.slinger_size or 1] or S.SLINGER_ORDER[1] end
-- (SD.cycle_shot, SD.can_fire: scripts/slinger.lua -- the huge ones only once researched)
function SD.valid_shot(shot) return S.AMMO[shot] ~= nil and S.AMMO[shot].asteroid ~= nil end
function SD.params(shot) return S.AMMO[shot] end
function SD.radius(shot) return S.AMMO[shot].outer_radius end
function SD.core_radius(shot) return S.AMMO[shot].core_radius end
function SD.land_ticks() return S.SLINGER.flight end
function SD.kill_radius(shot) return S.AMMO[shot].core_radius end
function SD.alert_name() return S.weapon_name("slinger") end
function SD.size_name(shot) return { "iosys-gui.slinger-size-" .. S.AMMO[shot].asteroid } end

function SD.preview_colors()
  return { 1, 0.55, 0.15, 0.95 }, { 1, 0.5, 0.15, 0.2 }, { 0.35, 0.15, 0.02, 0.3 }
end
-- (waiting in the queue, 2026-12-15: init_order, fire, asleep, queue_icon, tag_icon in scripts/slinger.lua)
function SD.mark_style(order)
  local a = S.AMMO[order.ammo]
  return a.outer_radius, a.core_radius, { 1, 0.55, 0.15, 0.9 }
end
-- (no time is told for what it waits for: catching an asteroid is chance)
SD.no_eta = true
function SD.eta_state() return {} end
function SD.eta_next() return false end

-- (SD.chosen, scripts/slinger.lua: the asteroid that would fall now as an icon, and the kind chosen)
function SD.hud(st, ready, tail, player)
  local shot = SD.shot(st)
  local icon, kind = SD.ICON[shot], { "iosys-gui.slinger-kind-any" }
  if SD.chosen and player then icon, kind = SD.chosen(st, player, shot) end
  return { "", S.weapon_icon("slinger"), " ", S.weapon_hud_name("slinger"), "  ", icon, " ", SD.size_name(shot), " · ", kind },
    { "iosys-gui.hud-slinger-2", S.count_text(ready) },
    { "", SD.size_name(shot), " · ", kind, "\n", { "iosys-gui.hud-tip-point" }, "\n", { "iosys-gui.hud-tip-slinger-size" },
      "\n", { "iosys-gui.hud-tip-slinger-kind" }, "\n",
      { "iosys-gui.hud-tip-slinger", tostring(SD.land_seconds and player and SD.land_seconds(st, player.force, player.surface.planet and player.surface.planet.name) or 30) } }
end

return W
