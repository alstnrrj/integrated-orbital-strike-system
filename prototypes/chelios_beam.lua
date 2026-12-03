-- The C.H.E.L.I.O.S. beam's look and sounds (drawn by scripts/beam_look.lua). Pictures made by
-- tools/beam_texture.py (graphics/entity/chelios-beam/), tried in the test mod
-- tools/repro/a-iosys-repro-beam. The sounds are the game's own but the blast (sound/chelios-beam-impact.ogg:
-- the atomic bomb's first 1.2 s, cut; credits.txt).
local S = require("shared")
local B = "__integrated-orbital-strike-system__/graphics/entity/chelios-beam/beam-"
local P = S.BEAM_LOOK -- name prefix

local function anim(name, file, w, h, scale, speed)
  return { type = "animation", name = P .. name, filename = B .. file .. ".png", width = w, height = h,
    frame_count = 24, line_length = 8, scale = scale, animation_speed = speed or 0.25, draw_as_glow = true }
end
local function sprite(name, file, w, h, extra)
  local s = { type = "sprite", name = P .. name, filename = B .. file .. ".png", width = w, height = h, scale = 0.5 }
  for k, v in pairs(extra or {}) do s[k] = v end
  return s
end

local list = {}
-- the column's edges in pieces of 8 strips (56 x 512 at scale 0.5, drawn edge to edge; tools/beam_texture.py):
-- long, long-bot (the lowest, its flames dying away), long-f (fading at its top), long-bot-f, long-fade (the top)
for _, side in ipairs({ "left", "right" }) do
  for _, j in ipairs({ "long", "long-bot", "long-f", "long-bot-f", "long-fade" }) do
    list[#list + 1] = anim(side .. "-" .. j, side .. "-" .. j, 56, 512, 0.5)
  end
end
-- For each width the game fires (c = 1..5: 10 .. 50 tiles): the middle, its heat across from white to the
-- edges' bands (64 x 64: 1 x 1 tile), stretched; its long pieces fading at the top (64 x 512, as the edges'); and the cap rounding
-- off the column's bottom (the wider drawn 2 and 3 times as finely)
for c, fine in ipairs({ 1, 1, 2, 2, 3 }) do
  list[#list + 1] = sprite("mid-" .. c, "mid-" .. c, 64, 64, { draw_as_glow = true })
  for _, j in ipairs({ "long-f", "long-fade" }) do
    list[#list + 1] = sprite("mid-" .. c .. "-" .. j, "mid-" .. c .. "-" .. j, 64, 512, { draw_as_glow = true })
  end
  list[#list + 1] = anim("cap-" .. c, "cap-" .. c, 208 * fine, 86 * fine, 0.5 / fine)
end
-- the white currents running down inside it (16 x 256: 1/4 x 4 tiles; three of them), and their pieces
-- fading at the top (5 each)
for v = 1, 3 do
  list[#list + 1] = anim("current-" .. v, "current-" .. v, 16, 256, 0.5)
  for j = 1, 5 do
    list[#list + 1] = anim("current-" .. v .. "-fade-" .. j, "current-" .. v .. "-fade-" .. j, 16, 256, 0.5)
  end
end
-- its foot: left and right halves, a 2 px middle stretched under a wide beam
list[#list + 1] = anim("foot-left", "foot-left", 128, 256, 0.25)
list[#list + 1] = anim("foot-right", "foot-right", 128, 256, 0.25)
list[#list + 1] = anim("foot-mid", "foot-mid", 4, 256, 0.25)
-- the ring running out on the ground as it comes down
list[#list + 1] = sprite("ring", "ring", 256, 256, { draw_as_glow = true })
-- marks it leaves (white blots, tinted by the script): as they are, and a glowing copy for the hot start
for n = 1, 4 do
  list[#list + 1] = sprite("burn-" .. n, "burn-" .. n, 128, 128)
  list[#list + 1] = sprite("burnglow-" .. n, "burn-" .. n, 128, 128, { blend_mode = "additive", draw_as_glow = true })
end

local AUDIBLE = 10 -- how far its sounds carry (times the usual; a rocket's take-off is 6)
-- Sounds, heard far around it (audible distance AUDIBLE): a charge
-- while it aims, a blast where it comes down, a whoosh every 2 s (its pulse), a dying
-- engine as it closes. Its hum: two hidden beams following it (their working sound).
local SA = "__space-age__/sound/entity/"
local function three(path, volume)
  local v = {}
  for i = 1, 3 do v[i] = { filename = path .. i .. ".ogg", volume = volume } end
  return v
end
list[#list + 1] = { type = "sound", name = P .. "charge", category = "game-effect", audible_distance_modifier = AUDIBLE,
  variations = three(SA .. "lightning-attractor/lightning-attractor-charge-", 0.7) }
list[#list + 1] = { type = "sound", name = P .. "impact", category = "game-effect", audible_distance_modifier = AUDIBLE,
  filename = "__integrated-orbital-strike-system__/sound/chelios-beam-impact.ogg", volume = 0.9 }
list[#list + 1] = { type = "sound", name = P .. "impact-whoosh", category = "game-effect", audible_distance_modifier = AUDIBLE,
  filename = SA .. "platform-thruster/thruster-engine-activate-1.ogg", volume = 0.9 }
list[#list + 1] = { type = "sound", name = P .. "pulse", category = "game-effect", audible_distance_modifier = AUDIBLE,
  variations = three(SA .. "foundry/foundry-fire-whoosh-", 0.6) }
list[#list + 1] = { type = "sound", name = P .. "close", category = "game-effect", audible_distance_modifier = AUDIBLE,
  filename = SA .. "platform-thruster/thruster-engine-deactivate-1.ogg", volume = 0.9 }
-- the hum's hidden beams (the kind the laser turret shoots, nothing drawn): their sound goes where they are moved
local HUM = {
  laser = { filename = "__base__/sound/fight/laser-beam.ogg", volume = 0.75, speed = 0.6, audible_distance_modifier = AUDIBLE },
  roar = { filename = SA .. "platform-thruster/thruster-burner.ogg", volume = 0.55, audible_distance_modifier = AUDIBLE },
}
for name, snd in pairs(HUM) do
  list[#list + 1] = {
    type = "beam", name = P .. "hum-" .. name, hidden = true, flags = { "not-on-map" },
    width = 0.5, damage_interval = 600, graphics_set = { beam = {} },
    working_sound = { sound = snd, fade_in_ticks = 8, max_sounds_per_prototype = 3, use_doppler_shift = false },
  }
end
data:extend(list)

-- A wider beam sounds bigger: each sound in 3 sizes, <name> (width 10), <name>-2 (20) and <name>-3 (30 to
-- 50): louder, lower (played slower) and heard further
local TIER = { [2] = { vol = 1.2, speed = 0.9, dist = 1.15 }, [3] = { vol = 1.4, speed = 0.8, dist = 1.3 } }
local function scaled(snd, t)
  snd.volume = (snd.volume or 1) * t.vol
  snd.speed = (snd.speed or 1) * t.speed
end
for i, t in pairs(TIER) do
  for _, n in ipairs({ "charge", "impact", "impact-whoosh", "pulse", "close" }) do
    local c = table.deepcopy(data.raw.sound[P .. n])
    c.name = P .. n .. "-" .. i
    c.audible_distance_modifier = c.audible_distance_modifier * t.dist
    if c.variations then for _, v in ipairs(c.variations) do scaled(v, t) end else scaled(c, t) end
    data:extend({ c })
  end
  for n in pairs(HUM) do
    local c = table.deepcopy(data.raw.beam[P .. "hum-" .. n])
    c.name = P .. "hum-" .. n .. "-" .. i
    local snd = c.working_sound.sound
    scaled(snd, t)
    snd.audible_distance_modifier = snd.audible_distance_modifier * t.dist
    data:extend({ c })
  end
end

-- What all of the beam's pictures are fastened to: moved once a tick with the beam (seen nowhere,
-- touching nothing)
data:extend({ {
  type = "simple-entity-with-owner", name = S.BEAM_ANCHOR, hidden = true,
  flags = { "not-on-map", "placeable-off-grid", "not-blueprintable", "not-deconstructable", "not-flammable", "not-repairable" },
  collision_mask = { layers = {} }, selectable_in_game = false,
  max_health = 1, create_ghost_on_death = false,
  picture = { filename = "__core__/graphics/empty.png", size = 1 },
} })
