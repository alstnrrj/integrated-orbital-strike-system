local S = require("shared")
local sounds = require("__base__.prototypes.entity.sounds")
local SND = "__integrated-orbital-strike-system__/sound/"
local G = "__integrated-orbital-strike-system__/graphics/"


------------------------------------------------------------------------------------------------
-- Sprites used by the script
------------------------------------------------------------------------------------------------
local function sprite(name, file, w, h, extra)
  local s = { type = "sprite", name = name, filename = G .. file, width = w, height = h, scale = 0.5, flags = { "group=effect-texture" } }
  for k, v in pairs(extra or {}) do s[k] = v end
  return s
end

data:extend({
  sprite("iosys-tungsten-rod-fall", "effects/tungsten-rod-fall.png", 84, 192),
  sprite("iosys-carbon-steel-rod-fall", "effects/carbon-steel-rod-fall.png", 84, 192),
  -- accelerated rods (S.ACCEL): the same rods with lightning wrapped round them, on a wider canvas
  sprite("iosys-tungsten-rod-fall-accel", "effects/tungsten-rod-fall-accel.png", 136, 224),
  sprite("iosys-carbon-steel-rod-fall-accel", "effects/carbon-steel-rod-fall-accel.png", 136, 224),
  sprite("iosys-shadow-blob", "effects/shadow-blob.png", 256, 256),
  sprite("iosys-reentry-streak", "effects/reentry-streak.png", 32, 256, { blend_mode = "additive" }),
  { type = "sprite", name = "iosys-gui-button", filename = G .. "icons/designator.png", width = 64, height = 64, flags = { "gui-icon" } },
  -- thunderstrike kind icons for the targeting HUD
  { type = "sprite", name = "iosys-bolt-blue", filename = G .. "signal/stored-bolts.png", width = 64, height = 64, mipmap_count = 4, flags = { "gui-icon" } },
  { type = "sprite", name = "iosys-bolt-red", filename = G .. "signal/stored-bolts-red.png", width = 64, height = 64, mipmap_count = 4, flags = { "gui-icon" } },
  -- the game's dark "collapse" arrow turned to point right: the dark "expand" arrow of the queue
  {
    type = "sprite", name = "iosys-expand-dark", filename = G .. "gui/expand-dark.png", priority = "extra-high-no-scale",
    size = 32, scale = 0.5, mipmap_count = 2, flags = { "gui-icon" },
  },
  -- impact rod sounds, played by the script for every player watching. Carbon steel uses the same
  -- sounds at 75% volume.
  { type = "sound", name = "iosys-rod-fall-tungsten", filename = SND .. "rod-whoosh.ogg", volume = 0.6, category = "game-effect" },
  { type = "sound", name = "iosys-rod-fall-carbon-steel", filename = SND .. "rod-whoosh.ogg", volume = 0.45, category = "game-effect" },
  -- an accelerated rod's: half as fast again, as its visible fall (S.ACCEL.whistle)
  { type = "sound", name = "iosys-rod-fall-tungsten-accel", filename = SND .. "rod-whoosh.ogg", volume = 1.0, speed = 1.5, category = "game-effect" },
  { type = "sound", name = "iosys-rod-fall-carbon-steel-accel", filename = SND .. "rod-whoosh.ogg", volume = 0.8, speed = 1.5, category = "game-effect" },
  { type = "sound", name = "iosys-rod-water-tungsten", filename = SND .. "rod-water.ogg", volume = 1.0, category = "game-effect" },
  { type = "sound", name = "iosys-rod-water-carbon-steel", filename = SND .. "rod-water.ogg", volume = 0.75, category = "game-effect" },
  { type = "sound", name = "iosys-rod-impact-tungsten", filename = SND .. "rod-impact.ogg", volume = 1.0, category = "game-effect" },
  { type = "sound", name = "iosys-rod-impact-carbon-steel", filename = SND .. "rod-impact.ogg", volume = 0.75, category = "game-effect" },
  -- an accelerated rod's: its blast with a louder tail (tools/field-acceleration/impact_sound_sample.py --mod),
  -- and the railgun turret's shot under it, lower (S.ACCEL.rods sound_rail; user, 2026-12-05: sample 12-2,
  -- then louder after hearing it in the game: 13-3)
  { type = "sound", name = "iosys-rod-impact-tungsten-accel", filename = SND .. "rod-impact-accel.ogg", volume = 1.0, category = "game-effect" },
  { type = "sound", name = "iosys-rod-impact-carbon-steel-accel", filename = SND .. "rod-impact-accel.ogg", volume = 0.75, category = "game-effect" },
  { type = "sound", name = "iosys-rod-rail-tungsten", filename = "__space-age__/sound/entity/railgun-turret/railgun-turret-gunshot-1.ogg",
    volume = 0.5, speed = 0.7, category = "game-effect" },
  { type = "sound", name = "iosys-rod-rail-carbon-steel", filename = "__space-age__/sound/entity/railgun-turret/railgun-turret-gunshot-1.ogg",
    volume = 0.375, speed = 0.7, category = "game-effect" },
  { type = "sound", name = "iosys-rod-echo-tungsten", filename = SND .. "rod-echo.ogg", volume = 1.0, category = "game-effect" },
  { type = "sound", name = "iosys-rod-echo-carbon-steel", filename = SND .. "rod-echo.ogg", volume = 0.75, category = "game-effect" },
  -- 1.2.0 impact sounds (setting "iosys-rod-sound": legacy)
  (function()
    local s = table.deepcopy(sounds.nuclear_explosion(0.7)); s.type = "sound"; s.name = "iosys-rod-legacy-tungsten"; return s
  end)(),
  (function()
    local s = table.deepcopy(sounds.nuclear_explosion(0.4)); s.type = "sound"; s.name = "iosys-rod-legacy-carbon-steel"; return s
  end)(),
  (function()
    local s = table.deepcopy(sounds.nuclear_explosion_aftershock(0.3)); s.type = "sound"; s.name = "iosys-rod-legacy-aftershock"; return s
  end)(),
  (function()
    local s = table.deepcopy(sounds.nuclear_explosion_aftershock(0.1)); s.type = "sound"; s.name = "iosys-impact-aftershock-sound"; return s
  end)(),
  {
    type = "sound",
    name = "iosys-bombarder-launch",
    filename = "__base__/sound/fight/artillery-shoots-1.ogg",
    volume = 0.8,
    speed = 0.8,
  },
  {
    type = "sound",
    name = "iosys-hatch-release",
    filename = "__base__/sound/fight/artillery-rotation-stop.ogg",
    volume = 0.9,
  },
})

------------------------------------------------------------------------------------------------
-- Shockwave rings (copies of the atomic bomb shockwave, cut down to the rod's radius)
------------------------------------------------------------------------------------------------
-- Copies of the game's explosions without their sound or glow, so a rod impact makes a dust burst
-- and not a flash (the rod sounds are played by the script).
local SD = require("prototypes.shock_dust")
local strip_glow = SD.strip_glow

-- Takes the debris particles out of an explosion's created effect (they cost a lot of frame time
-- when hundreds of rods land at once, and hardly show under the dust). Effects left empty are removed.
local function strip_particles(e)
  local ce = e.created_effect
  if not ce then return end
  local actions = ce.type and { ce } or ce
  local kept_actions = {}
  for _, action in pairs(actions) do
    local d = action.action_delivery
    local deliveries = d and (d.type and { d } or d) or {}
    local kept_deliveries = {}
    for _, del in pairs(deliveries) do
      local te = del.target_effects
      if te then
        local list = te.type and { te } or te
        local kept = {}
        for _, eff in pairs(list) do
          if eff.type ~= "create-particle" then kept[#kept + 1] = eff end
        end
        del.target_effects = kept[1] and kept or nil
      end
      if del.target_effects or del.source_effects then kept_deliveries[#kept_deliveries + 1] = del end
    end
    if kept_deliveries[1] then
      action.action_delivery = kept_deliveries
      kept_actions[#kept_actions + 1] = action
    end
  end
  e.created_effect = kept_actions[1] and kept_actions or nil
end

-- clean: without debris particles (used when the impact effect optimization is on)
local function quiet_explosion(name, clean)
  local e = table.deepcopy(data.raw.explosion[name])
  e.name = "iosys-quiet-" .. name .. (clean and "-clean" or "")
  e.sound = nil
  e.light = nil
  e.smoke = nil
  strip_glow(e.animations, {})
  if clean then strip_particles(e) end
  return e
end
for _, n in pairs({ "big-explosion", "medium-explosion" }) do
  data:extend({ quiet_explosion(n), quiet_explosion(n, true) })
end

-- The shockwave dust (the atomic bomb's shockwave ring, as dust): prototypes/shock_dust.lua. On land it is
-- made there for each planet (from data-final-fixes.lua); here the rods landing in a liquid use it.
local dust, shockwave, shock_effect = SD.dust, SD.shockwave, SD.shock_effect

local function particles(name, count, speed)
  return {
    type = "create-particle",
    repeat_count = count,
    particle_name = name,
    offset_deviation = { { -1.5, -1.5 }, { 1.5, 1.5 } },
    initial_height = 0.5,
    initial_height_deviation = 0.5,
    initial_vertical_speed = 0.12 * speed,
    initial_vertical_speed_deviation = 0.08,
    speed_from_center = 0.12 * speed,
    speed_from_center_deviation = 0.08,
    only_when_visible = true,
  }
end

------------------------------------------------------------------------------------------------
-- Impact effect entities: the script creates one where a rod lands. Damage is dealt by the script.
------------------------------------------------------------------------------------------------
local empty_anim = { filename = "__core__/graphics/empty.png", width = 1, height = 1, frame_count = 1 }

-- A bigger copy of the nuclear scorchmark, so the tungsten crater is one round mark.
local function scale_graphics(t, f, seen)
  if type(t) ~= "table" or seen[t] then return end
  seen[t] = true
  if t.filename or t.filenames or t.stripes then t.scale = (t.scale or 1) * f end
  for k, v in pairs(t) do
    if type(v) == "table" and k ~= "flags" then scale_graphics(v, f, seen) end
  end
end

local CRATER = "iosys-tungsten-crater"
local CRATER_SMALL = "iosys-carbon-steel-crater" -- half the tungsten crater
local function crater(name, scale)
  local c = table.deepcopy(data.raw.corpse["huge-scorchmark"])
  c.name = name
  c.hidden = true
  scale_graphics(c, scale, {})
  if c.selection_box then c.selection_box = nil end
  -- under the ore, and one layer under the C.H.E.L.I.O.S. beam's burns ("ground-layer-5"): the darker
  -- middle (ground_patch_higher, whose layer cannot be chosen) is put on top of the rest instead
  local gp, gph = c.ground_patch, c.ground_patch_higher
  if gp and gp.layers and gph and gph.layers then
    for _, l in ipairs(gph.layers) do gp.layers[#gp.layers + 1] = l end
    c.ground_patch_higher = nil
  end
  c.ground_patch_render_layer = "ground-layer-4"
  c.final_render_layer = "ground-layer-4"
  data:extend({ c })
end
crater(CRATER, S.AMMO["iosys-tungsten-impact-rod"].crater_scale)
crater(CRATER_SMALL, S.AMMO["iosys-carbon-steel-impact-rod"].crater_scale)
-- an accelerated tungsten rod's, twice as large (an accelerated carbon steel rod's is tungsten's)
local CRATER_ACCEL = "iosys-tungsten-crater-accel"
crater(CRATER_ACCEL, S.accel_ammo("iosys-tungsten-impact-rod").crater_scale)

-- Where a rod lands: the cannon shell's spark burst (the orange flash is drawn by the script), the
-- artillery shell's blast with its glow, and more spark bursts scattered around like an explosive
-- shell's. Their sounds and smoke are left out (the rod has its own sound); bigger for tungsten.
local function copy_explosion(name, from, scale, clean)
  local e = table.deepcopy(data.raw.explosion[from])
  e.name = name
  e.sound = nil
  e.smoke = nil
  e.smoke_count = nil
  e.hidden = true
  if scale ~= 1 then scale_graphics(e.animations, scale, {}) end
  if clean then strip_particles(e) end
  data:extend({ e })
  return name
end
-- [big][clean]: clean ones leave out the artillery blast's stone particles
local CENTER = {
  [true] = {
    [false] = {
      copy_explosion("iosys-rod-cannon-flash-big", "explosion", 1),
      copy_explosion("iosys-rod-artillery-blast-big", "big-artillery-explosion", 0.7),
    },
  },
  [false] = {
    [false] = {
      copy_explosion("iosys-rod-cannon-flash", "explosion", 1),
      copy_explosion("iosys-rod-artillery-blast", "big-artillery-explosion", 0.7),
    },
  },
}
CENTER[true][true] = { CENTER[true][false][1], copy_explosion("iosys-rod-artillery-blast-big-clean", "big-artillery-explosion", 0.7, true) }
CENTER[false][true] = { CENTER[false][false][1], copy_explosion("iosys-rod-artillery-blast-clean", "big-artillery-explosion", 0.7, true) }
local SPARKS = {
  [true] = { name = copy_explosion("iosys-rod-cannon-sparks-big", "explosion", 1.3), count = 16,
    radius = S.AMMO["iosys-tungsten-impact-rod"].sparks_radius },
  [false] = { name = copy_explosion("iosys-rod-cannon-sparks", "explosion", 1), count = 12,
    radius = S.AMMO["iosys-carbon-steel-impact-rod"].sparks_radius },
}

-- variant (see kinetic.lua):
--   nil:    the full version (impact effect optimization off)
--   "opt":  the full version without the artillery blast's stone particles (optimization on)
--   "lite": the lighter version for the inside of large area strikes, with optimization on: a third
--           of the dust, half the sparks and no stone particles.
-- The shockwave dust is not in these: the script makes it beside them, in the planet's colour
-- (S.shock_name; prototypes/shock_dust.lua).
-- extra (optional; accelerated rods): { crater = its crater, sparks = { name, count, radius } }
local function impact(base, a, big, variant, extra)
  local name = base .. (variant and ("-" .. variant) or "")
  local lite = variant == "lite"
  local part = lite and 0.5 or 1
  local effects = {}
  local function add(e) if e then effects[#effects + 1] = e end end
  for _, n in pairs(CENTER[big][variant ~= nil]) do add({ type = "create-entity", entity_name = n }) end
  local sp = extra and extra.sparks or SPARKS[big]
  add({
    type = "create-entity", entity_name = sp.name, repeat_count = math.max(1, math.floor(sp.count * part)),
    offset_deviation = { { -sp.radius, -sp.radius }, { sp.radius, sp.radius } },
  })
  -- cliffs are broken by the script, once the cliff explosives research is done
  if extra and extra.crater == false then -- (an asteroid: its crater is made by the script, scripts/crater.lua)
  elseif extra and extra.crater then
    add({ type = "create-entity", entity_name = extra.crater, check_buildability = true })
  elseif big then
    -- the scattered explosions after the impact are made by the script (kinetic.lua)
    add({ type = "create-entity", entity_name = CRATER, check_buildability = true })
  else
    add({ type = "create-entity", entity_name = CRATER_SMALL, check_buildability = true })
  end
  -- A short whitening of the screen for players nearby, weak by default (startup setting).
  local sf = settings.startup["iosys-impact-screen-flash"]
  local flash = S.SCREEN_FLASH[sf and sf.value or "weak"]
  if flash and extra and extra.screen then
    -- (a falling asteroid's: the atomic bomb's whitening, S.SLINGER.screen_flash)
    local f = extra.screen
    local k = (sf and sf.value == "normal") and 1 or S.SLINGER.screen_flash_weak
    add({
      type = "camera-effect", duration = f.ticks, ease_in_duration = 5, ease_out_duration = f.ticks, delay = 0,
      strength = f.strength * k, full_strength_max_distance = f.full, max_distance = f.max,
    })
  elseif flash then
    local f = big and flash.big or flash.small
    add({
      type = "camera-effect",
      duration = f.ticks,
      ease_in_duration = 2,
      ease_out_duration = f.ticks - 2,
      delay = 0,
      strength = f.strength,
      full_strength_max_distance = big and 40 or 15,
      max_distance = big and 150 or 60,
    })
  end
  -- Sounds are played by the script, so players watching in remote view hear them too.
  add({ type = "invoke-tile-trigger", repeat_count = 1 })
  add({ type = "destroy-decoratives", include_soft_decoratives = true, include_decals = true, invoke_decorative_trigger = true, radius = a.core_radius + 2 })
  if big then
    add({
      type = "create-decorative", decorative = "nuclear-ground-patch",
      -- (the game allows less than 24 tiles: an asteroid's larger blast keeps the ring just inside that)
      spawn_min_radius = math.min(a.core_radius + 3, 22.5), spawn_max_radius = math.min(a.core_radius + 4, 23.5),
      spawn_min = 6, spawn_max = 9, apply_projection = true, spread_evenly = true,
    })
  end
  if not lite then
    add(particles("big-rock-stone-particle-medium", big and 60 or 24, big and 2 or 1))
    add(particles("big-rock-stone-particle-small", big and 120 or 50, big and 2 or 1))
    add(particles("big-rock-stone-particle-tiny", big and 160 or 60, big and 2 or 1))
  end
  return {
    type = "explosion",
    name = name,
    hidden = true,
    flags = { "not-on-map" },
    animations = empty_anim,
    created_effect = { type = "direct", action_delivery = { type = "instant", target_effects = effects } },
  }
end

data:extend({
  impact("iosys-impact-tungsten", S.AMMO["iosys-tungsten-impact-rod"], true),
  impact("iosys-impact-carbon-steel", S.AMMO["iosys-carbon-steel-impact-rod"], false),
})
for _, variant in pairs({ "opt", "lite" }) do
  data:extend({
    impact("iosys-impact-tungsten", S.AMMO["iosys-tungsten-impact-rod"], true, variant),
    impact("iosys-impact-carbon-steel", S.AMMO["iosys-carbon-steel-impact-rod"], false, variant),
  })
end
-- Accelerated rods (S.ACCEL): one at a time, so the full version only. Carbon steel's is as large as a
-- tungsten rod's (the same radii); tungsten's has a crater of its own and sparks over twice the radius.
do
  local at, ac = S.accel_ammo("iosys-tungsten-impact-rod"), S.accel_ammo("iosys-carbon-steel-impact-rod")
  data:extend({
    impact(at.effect, at, true, nil, { crater = CRATER_ACCEL,
      sparks = { name = SPARKS[true].name, count = SPARKS[true].count * 2, radius = at.sparks_radius } }),
    impact(ac.effect, ac, true, nil, { crater = CRATER,
      sparks = { name = SPARKS[true].name, count = SPARKS[true].count, radius = ac.sparks_radius } }),
  })
end

-- The Asteroid Slinger's asteroids (S.SLINGER_SHOTS, 5단계 7): the tungsten rod's impact made as
-- large as their blast (its crater: scripts/crater.lua), and the atomic bomb's screen whitening. One at a
-- time, so the full version only. The pieces of the rock flying out: S.ASTEROID_PIECE .. material,
-- the game's asteroid chunk pictures as stone particles (the script makes them, kinetic.lua).
do
  for _, shot in ipairs(S.SLINGER_ORDER) do
    local a = S.AMMO[shot]
    data:extend({ impact(a.effect, a, true, nil, { crater = false, screen = S.SLINGER.screen_flash[a.asteroid],
      sparks = { name = SPARKS[true].name, count = math.floor(SPARKS[true].count * a.core_radius / 10), radius = a.sparks_radius } }) })
  end
  local stone = data.raw["optimized-particle"] and data.raw["optimized-particle"]["big-rock-stone-particle-big"]
  if stone then
    for material, files in pairs(S.SLINGER.piece_files) do
      local pics, shadows = {}, {}
      for _, i in ipairs(files) do
        local f = string.format("__space-age__/graphics/entity/asteroid/%s/chunk/asteroid-%s-chunk-colour-%02d.png", material, material, i)
        pics[#pics + 1] = { filename = f, width = 50, height = 50, scale = 1.5 }
        shadows[#shadows + 1] = { filename = f, width = 50, height = 50, scale = 1.5, draw_as_shadow = true, shift = { 0.15, 0.1 } }
      end
      local p = table.deepcopy(stone)
      p.name = S.ASTEROID_PIECE .. material
      p.pictures = pics
      p.shadows = shadows
      p.life_time = 300
      data:extend({ p })
    end
  end
end

------------------------------------------------------------------------------------------------
-- A rod landing in a liquid: no blast, but a mist in the liquid's colour, a big puff where it
-- lands and the shockwave ring with a third of the land's dust (a sixth in the lite version).
-- Animations only, no particles. Names: <a.splash>-<liquid>[-lite] (liquid: U.liquid_kind).
------------------------------------------------------------------------------------------------
local SPLASH_COLORS = {                         -- premultiplied, see-through
  water = { 0.32, 0.4, 0.42, 0.42 },            -- white-cyan spray
  lava = { 0.42, 0.17, 0.06, 0.42 },            -- red-orange steam
  oil = { 0.07, 0.055, 0.045, 0.5 },            -- black-brown spray
  ammonia = { 0.34, 0.38, 0.26, 0.4 },          -- pale yellow-green spray
}
for liquid, color in pairs(SPLASH_COLORS) do
  local ring = dust("iosys-splash-dust-" .. liquid, color)
  local puff = dust("iosys-splash-puff-" .. liquid, color)
  scale_graphics(data.raw.explosion[puff].animations, 2, {})
  -- (and both rods accelerated: S.accel_ammo, with their own names and twice the radius)
  for _, a in pairs({ S.AMMO["iosys-tungsten-impact-rod"], S.AMMO["iosys-carbon-steel-impact-rod"],
    S.accel_ammo("iosys-tungsten-impact-rod"), S.accel_ammo("iosys-carbon-steel-impact-rod") }) do
    local big = a.big == true or a.accel ~= nil
    local shock = a.splash .. "-" .. liquid .. "-shockwave"
    data:extend({ shockwave(shock, a, ring) })
    for _, lite in pairs({ false, true }) do
      data:extend({ {
        type = "explosion",
        name = a.splash .. "-" .. liquid .. (lite and "-lite" or ""),
        hidden = true,
        flags = { "not-on-map" },
        animations = empty_anim,
        created_effect = { type = "direct", action_delivery = { type = "instant", target_effects = {
          { type = "create-entity", entity_name = puff, repeat_count = big and 3 or 2,
            offset_deviation = { { -1, -1 }, { 1, 1 } } },
          shock_effect(shock, math.floor(a.shock_dust / (lite and 6 or 3)), a.shock_speed),
        } } },
      } })
    end
  end
end

------------------------------------------------------------------------------------------------
-- Impact fire (only created when the "impact fire" setting is on)
------------------------------------------------------------------------------------------------
-- Fire in three rings: dense and long-lasting in the middle, sparse and short at the edge.
-- The flames never spread.
-- quiet_from: rings from this number outward make no ignite sound (every flame plays one when it
-- appears, so a big accelerated impact would play over a hundred at once).
-- They make no pollution (nor does any fire of the mod's): the little a flame makes, all taken in by the
-- nests of its chunk, lets the server's chunk sleep while a game that joins wakes it: a desync.
local function impact_fire(name, flame_base, radius, scale, quiet_from)
  local base = data.raw.fire["fire-flame"]
  local tiers = {
    { radius = radius * 0.35, count = math.ceil(8 * scale), life = 900 },
    { radius = radius * 0.7, count = math.ceil(8 * scale), life = 540 },
    { radius = radius, count = math.ceil(6 * scale), life = 240 },
  }
  local list, effects = {}, {}
  for i, t in pairs(tiers) do
    local flame = table.deepcopy(base)
    flame.name = flame_base .. "-" .. i
    flame.hidden = true
    flame.maximum_lifetime = t.life
    flame.initial_lifetime = t.life
    flame.maximum_spread_count = 0
    flame.emissions_per_second = nil
    flame.spread_delay = 1000000
    flame.spawn_entity = nil
    if quiet_from and i >= quiet_from and flame.working_sound then
      flame.working_sound.activate_sound = nil
    end
    list[#list + 1] = flame
    effects[#effects + 1] = {
      type = "nested-result",
      action = {
        type = "area",
        show_in_tooltip = false,
        target_entities = false,
        trigger_from_target = true,
        repeat_count = t.count,
        radius = t.radius,
        action_delivery = {
          type = "instant",
          target_effects = { { type = "create-fire", entity_name = flame.name, initial_ground_flame_count = 1 } },
        },
      },
    }
  end
  list[#list + 1] = {
    type = "explosion",
    name = name,
    hidden = true,
    flags = { "not-on-map" },
    animations = empty_anim,
    created_effect = { type = "direct", action_delivery = { type = "instant", target_effects = effects } },
  }
  return list
end

local t, c = S.AMMO["iosys-tungsten-impact-rod"], S.AMMO["iosys-carbon-steel-impact-rod"]
data:extend(impact_fire(t.fire_effect, "iosys-impact-flame-tungsten", t.fire_radius, 2))
data:extend(impact_fire(c.fire_effect, "iosys-impact-flame-carbon-steel", c.fire_radius, 0.8))
-- (accelerated: twice the radius, so more flames)
local ta, ca = S.accel_ammo("iosys-tungsten-impact-rod"), S.accel_ammo("iosys-carbon-steel-impact-rod")
data:extend(impact_fire(ta.fire_effect, "iosys-impact-flame-tungsten-accel", ta.fire_radius, 6, 2))
data:extend(impact_fire(ca.fire_effect, "iosys-impact-flame-carbon-steel-accel", ca.fire_radius, 2))
-- (the Asteroid Slinger's carbonic asteroids: fire out to 1.5 x their core, fire_flames flames; the
-- rings past the first quiet, as the accelerated tungsten rod's)
for size, name in pairs(S.SLINGER_SHOTS) do
  local v = S.SLINGER_VARIANTS[name].carbonic
  data:extend(impact_fire(v.fire_effect, "iosys-impact-flame-slinger-" .. size, v.fire_radius, v.fire_flames / 22, 2))
end

------------------------------------------------------------------------------------------------
-- Thunderstrike bolt: a copy of Fulgora's lightning without its own damage or energy.
-- The script deals the damage and decides whether a lightning rod takes the bolt.
------------------------------------------------------------------------------------------------
local base_lightning = data.raw.lightning["lightning"]
do
  local bolt = table.deepcopy(base_lightning)
  bolt.name = S.BOLT
  bolt.hidden = true
  bolt.damage = { amount = 0, type = "electric" }
  bolt.energy = "1J"
  bolt.attractor_hit_effect = nil
  bolt.factoriopedia_simulation = nil
  bolt.source_variance = { 0, 0 }
  -- Longer and thicker than Fulgora's lightning, so it seems to come from off screen.
  bolt.source_offset = { 0, -S.THUNDER.source_height }
  local gs = bolt.graphics_set
  if gs then
    gs.bolt_half_width = (gs.bolt_half_width or 0.04) * 2
    gs.min_ground_streamer_distance = 3
    gs.max_ground_streamer_distance = 6
    for _, e in pairs(gs.explosion or {}) do
      if type(e) == "table" then
        e.scale = (e.scale or 1) * 1.5
        for _, l in pairs(e.layers or {}) do l.scale = (l.scale or 1) * 1.5 end
      end
    end
  end
  -- The sound is played by the script (heard in remote view too).
  -- (another mod may have taken the sound off the lightning, or written it as a plain list: the game's own then)
  local thunder = table.deepcopy(base_lightning.sound)
  if type(thunder) == "table" and thunder[1] and not thunder.variations then thunder = { variations = thunder } end
  if type(thunder) ~= "table" or not (thunder.filename or thunder.variations) then
    thunder = { variations = {} }
    for i = 1, 5 do
      thunder.variations[i] = { filename = "__space-age__/sound/explosions/lightning-effect-" .. i .. ".ogg", volume = 0.5 }
    end
  end
  bolt.sound = nil
  -- Induced lightning (thunderstorm induction): the planet's own lightning (its damage, energy and
  -- the rods taking it) in the red sprite's colours below. Shown in Factoriopedia.
  local storm = table.deepcopy(base_lightning)
  storm.name = S.STORM_BOLT
  storm.hidden = nil
  storm.icon = nil
  storm.icons = { { icon = G .. "icons/induced-lightning.png", icon_size = 64 } }
  storm.factoriopedia_simulation = nil -- (the game's shows its blue lightning)
  storm.order = (base_lightning.order or "") .. "-z"
  -- Red sprite variant: white core, red and crimson glow; the ground hit and streamers are painted red.
  local red = table.deepcopy(bolt)
  red.name = S.BOLT_RED
  local rgs = red.graphics_set
  if rgs then
    rgs.shader_configuration = {
      { color = { 0.90, 0.95, 1.00, 1.0 }, distortion = 0.20, thickness = 0.20, power = 0.25 },
      { color = { 1.00, 0.45, 0.40, 1.0 }, distortion = 0.40, thickness = 1.00, power = 0.25 },
      { color = { 1.00, 0.18, 0.15, 1.0 }, distortion = 0.55, thickness = 1.00, power = 0.25 },
      { color = { 1.00, 0.06, 0.06, 0.8 }, distortion = 0.70, thickness = 0.75, power = 0.25 },
      { color = { 0.80, 0.00, 0.04, 0.5 }, distortion = 1.00, thickness = 0.50, power = 0.10 },
      { color = { 0.50, 0.00, 0.02, 0.0 }, distortion = 20.00, thickness = 0.50, power = 0.01 },
    }
    local function tint_cloud(t)
      if type(t) ~= "table" then return end
      if t.filename or t.filenames or t.stripes then t.tint = { 0.85, 0.15, 0.15, 0.5 } end
      for _, l in pairs(t.layers or {}) do tint_cloud(l) end
    end
    tint_cloud(rgs.cloud_background)
    -- ground flash and streamers: painted red over the blue art
    local function paint(t, seen)
      if type(t) ~= "table" or seen[t] then return end
      seen[t] = true
      if t.filename or t.filenames or t.stripes then
        t.tint = { 1, 0.12, 0.12, 1 }
        t.tint_as_overlay = true
      end
      for k, v in pairs(t) do
        if type(v) == "table" and k ~= "tint" then paint(v, seen) end
      end
    end
    paint(rgs.explosion, {})
    paint(rgs.ground_streamers, {})
    local sgs = storm.graphics_set
    if sgs then
      sgs.shader_configuration = table.deepcopy(rgs.shader_configuration)
      tint_cloud(sgs.cloud_background)
      paint(sgs.explosion, {})
      paint(sgs.ground_streamers, {})
    end
  end
  data:extend({ bolt, red, storm })
  -- shorter copies; the lightning lands source_offset below where it is created
  for _, h in pairs(S.THUNDER.bolt_heights) do
    for _, src in pairs({ bolt, red }) do
      local b = table.deepcopy(src)
      b.name = src.name .. "-" .. h
      b.source_offset = { 0, -h }
      data:extend({ b })
    end
  end
  thunder.type = "sound"
  thunder.name = "iosys-thunder-sound"
  data:extend({ thunder })
end

------------------------------------------------------------------------------------------------
-- Red charge animations: the game's lightning rod and collector charge animations, red
-- (graphics/entity/red-charge-*.png, tools/red_lightning_graphics.py). Drawn by script over a rod that
-- takes a red sprite (scripts/thunder.lua); rods of other mods have none.
------------------------------------------------------------------------------------------------
for _, name in pairs({ "lightning-rod", "lightning-collector" }) do
  local a = data.raw["lightning-attractor"] and data.raw["lightning-attractor"][name]
  local charge = a and a.chargable_graphics and a.chargable_graphics.charge_animation
  local layers = charge and (charge.layers or { charge })
  local ours = {}
  for _, l in pairs(layers or {}) do
    -- (only the game's own charge picture is swapped for the red one; one another mod changed: none)
    if l.filename == "__space-age__/graphics/entity/" .. name .. "/" .. name .. "-charge.png" then
      local c = table.deepcopy(l)
      c.filename = G .. "entity/red-charge-" .. name .. ".png"
      ours[#ours + 1] = c
    end
  end
  if ours[1] then
    data:extend({ { type = "animation", name = S.RED_CHARGE .. name, layers = ours } })
  end
end

------------------------------------------------------------------------------------------------
-- Thunderstrike chain beams: copies of the tesla beam without their own damage.
-- The script deals the chain damage. The red one goes with the red sprite bolts.
------------------------------------------------------------------------------------------------
local function recolor(t, tint, seen)
  if type(t) ~= "table" or seen[t] then return end
  seen[t] = true
  if t.filename or t.filenames or t.stripes then
    t.tint = tint
    t.tint_as_overlay = true
  end
  for k, v in pairs(t) do
    if type(v) == "table" and k ~= "tint" then recolor(v, tint, seen) end
  end
end

local tesla_beam = data.raw.beam["chain-tesla-turret-beam-bounce"]
do
  local function chain_beam(name, tint)
    local b = table.deepcopy(tesla_beam)
    b.name = name
    b.hidden = true
    b.action = nil
    b.action_triggered_automatically = false
    if tint and b.graphics_set then recolor(b.graphics_set, tint, {}) end
    return b
  end
  -- The strands of an accelerated rod's shockwave (S.ACCEL): the same, its pictures arc_scale times
  -- as large and drawn over the wave's dust.
  local function rescale(t, k, seen)
    if seen[t] then return end
    seen[t] = true
    if t.filename or t.filenames then t.scale = (t.scale or 1) * k end
    for _, v in pairs(t) do
      if type(v) == "table" then rescale(v, k, seen) end
    end
  end
  local function accel_beam(name, tint)
    local b = chain_beam(name, tint)
    -- (no sound of its own: a rod's shockwave makes a hundred of them in half a second, and the tesla
    -- crackle of each on top of the blast was cut off by the game -- the script plays one, K.wave)
    b.working_sound = nil
    local g = b.graphics_set
    if g then
      rescale(g, S.ACCEL.arc_scale, {})
      g.desired_segment_length = (g.desired_segment_length or 1) * S.ACCEL.arc_scale
      if g.beam then g.beam.render_layer = "air-object" end
    end
    return b
  end
  data:extend({
    chain_beam(S.CHAIN_BEAM),
    chain_beam(S.CHAIN_BEAM_RED, { 1, 0.1, 0.1, 1 }),
    accel_beam(S.ACCEL_BEAM),
    accel_beam(S.ACCEL_BEAM_RED, { 1, 0.1, 0.1, 1 }),
  })
end

------------------------------------------------------------------------------------------------
-- Thunderstrike impact fire: one small flame, three lifetimes picked at random by the script
-- (setting "iosys-strike-fire").
------------------------------------------------------------------------------------------------
local base_flame = data.raw.fire["fire-flame"]
-- What a C.H.E.L.I.O.S. beam leaves behind (scripts/beam_look.lua): the game's flame, without pollution,
-- and the same of the game's fire on trees, for when it spreads to them (and from tree to tree).
do
  local flame = table.deepcopy(base_flame)
  flame.name = S.BEAM_FLAME
  flame.localised_name = base_flame.localised_name or { "entity-name.fire-flame" }
  flame.hidden = true
  flame.emissions_per_second = nil
  local on_tree = table.deepcopy(data.raw.fire["fire-flame-on-tree"])
  if on_tree then
    on_tree.name = S.BEAM_TREE_FLAME
    on_tree.hidden = true
    on_tree.emissions_per_second = nil
    on_tree.spawn_entity = S.BEAM_TREE_FLAME
    data:extend({ on_tree })
  end
  flame.spawn_entity = on_tree and S.BEAM_TREE_FLAME or nil
  data:extend({ flame })
end
do
  for i, life in pairs(S.THUNDER.fire_lifetimes) do
    local flame = table.deepcopy(base_flame)
    flame.name = "iosys-impact-flame-thunder-" .. i
    flame.hidden = true
    flame.maximum_lifetime = life
    flame.initial_lifetime = life
    flame.maximum_spread_count = 0
    flame.emissions_per_second = nil
    flame.spread_delay = 1000000
    flame.spawn_entity = nil
    data:extend({
      flame,
      {
        type = "explosion",
        name = S.THUNDER_FIRE .. "-" .. i,
        hidden = true,
        flags = { "not-on-map" },
        animations = empty_anim,
        created_effect = {
          type = "direct",
          action_delivery = {
            type = "instant",
            target_effects = { { type = "create-fire", entity_name = flame.name, initial_ground_flame_count = 1 } },
          },
        },
      },
    })
  end
end

------------------------------------------------------------------------------------------------
-- Core discharge on the platform: short tesla crackle
------------------------------------------------------------------------------------------------
do
  local variations = {}
  for i = 1, 6 do
    variations[i] = { filename = "__space-age__/sound/entity/tesla-turret/tesla-turret-beam-deflection-" .. i .. ".ogg", volume = 0.6 }
  end
  data:extend({ { type = "sound", name = "iosys-core-discharge", variations = variations, category = "game-effect" } })
  -- the end of a core's discharge heard through the HUD camera (its start: the discharge above; the
  -- arcs' own sound is heard only on the platform): the lightning attractor taking a bolt
  local ends = {}
  for i = 1, 5 do
    ends[i] = { filename = "__space-age__/sound/entity/lightning-attractor/lightning-attractor-charge-" .. i .. ".ogg", volume = 0.8 }
  end
  data:extend({ { type = "sound", name = "iosys-core-discharge-end", variations = ends, category = "game-effect" } })
  -- thunderstorm induction turned on by its button (turned off: the discharge above)
  data:extend({ {
    type = "sound", name = "iosys-storm-on", category = "gui-effect",
    filename = "__space-age__/sound/explosions/lightning-effect-1.ogg", volume = 0.6,
  } })
end

------------------------------------------------------------------------------------------------
-- Inductor charging sounds, played by the script: the base game's accumulator files near the coils
-- of a charging core, and the tesla turret powering down when the core is full. (The core's own hum
-- is its working sound, the tesla turret's: prototypes/entities.lua.)
------------------------------------------------------------------------------------------------
do
  local function files(prefix, n, volume, speed)
    local v = {}
    for i = 1, n do v[i] = { filename = string.format(prefix, i), volume = volume, speed = speed } end
    return v
  end
  data:extend({
    {
      type = "sound", name = "iosys-coil-charging", category = "game-effect",
      variations = files("__base__/sound/accumulator-working-%02d.ogg", 5, 0.45, 1.2),
    },
    {
      type = "sound", name = "iosys-core-charged", category = "game-effect",
      filename = "__space-age__/sound/entity/tesla-turret/tesla-turret-deactivate.ogg", volume = 0.8,
    },
  })
end

------------------------------------------------------------------------------------------------
-- The Asteroid Slinger's falling asteroid (scripts/fx.lua, S.SLINGER; 2026-12-10): pictures drawn
-- additively over and behind the rock -- its hot front, its own fire up to the seam, the tail of its
-- size past it (prototypes/asteroid_fall_pictures.lua, tools/asteroid_hot_front.py mod) -- the dark
-- smoke along it (the thruster's, at smoke_levels strengths for each size: as solid as the rock is when
-- made, the size of its fire), and its sounds.
------------------------------------------------------------------------------------------------
do
  local SL = S.SLINGER
  local P = require("prototypes.asteroid_fall_pictures")
  local list = {}
  local function picture(name, t, scale)
    list[#list + 1] = { type = "sprite", name = name, filename = t[1], width = t[2], height = t[3],
      scale = scale, blend_mode = "additive", flags = { "group=effect-texture" } }
  end
  for key, l in pairs(P.looks) do
    picture(S.ASTEROID_FALL .. "hot-" .. key, l.hot, 1)
    picture(S.ASTEROID_FALL .. "front-" .. key, l.front, 1)
  end
  for size, t in pairs(P.tails) do
    local files = {}
    for f = 1, t[6] do files[f] = t[1] .. f .. ".png" end
    list[#list + 1] = { type = "animation", name = S.ASTEROID_FALL .. "tail-" .. size, filenames = files,
      lines_per_file = 1, line_length = 1, width = t[2], height = t[3], frame_count = t[6], scale = 2,
      animation_speed = SL.tail_speed, blend_mode = "additive", flags = { "group=effect-texture" } }
  end
  local c = SL.smoke_color
  for size, seam in pairs(P.seams) do
    for lv = 1, SL.smoke_levels do
      local a = lv / SL.smoke_levels
      local k = SL.grow + (1 - SL.grow) * a                   -- (its size when that solid)
      local start = seam.W * k / 0.7 / (253 / 64)             -- (a puff seen about 0.7 of its picture)
      local al = c[4] * a
      list[#list + 1] = {
        type = "trivial-smoke", name = S.ASTEROID_SMOKE .. size .. "-" .. lv,
        animation = { filename = "__space-age__/graphics/entity/thruster/thruster-smoke.png", width = 253, height = 210,
          scale = 0.5, line_length = 8, frame_count = 60, animation_speed = 0.25, priority = "high", flags = { "smoke" } },
        color = { c[1] * al, c[2] * al, c[3] * al, al },
        start_scale = start, end_scale = start * SL.smoke_grow,
        duration = SL.smoke_life, fade_in_duration = 10, fade_away_duration = math.floor(SL.smoke_life * 0.68),
        spread_duration = SL.smoke_life, render_layer = "smoke", affected_by_wind = false,
        movement_slow_down_factor = 0, show_when_smoke_off = true,
      }
    end
    list[#list + 1] = { type = "sound", name = SL.sound_fall .. size, filename = SND .. "asteroid-fall-" .. size .. ".ogg",
      volume = 1.0, category = "game-effect" }
  end
  list[#list + 1] = { type = "sound", name = SL.sound_impact, filename = "__base__/sound/fight/nuclear-explosion-1.ogg",
    speed = 0.8, volume = 1.0, category = "game-effect" }
  data:extend(list)
end
