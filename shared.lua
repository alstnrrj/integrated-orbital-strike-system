-- Values shared by the data stage and the control stage.
--
-- Names in the code and what the player sees (the internal names stay as they are, so saves and
-- blueprints keep working when a shown name changes):
--   kinetic   = the orbital kinetic weapons (research "Orbital kinetic weapons")
--   bombarder = the K.O.M.E.T. building (Kinetic Orbital Mass-Entry Terminal)
--   thunder   = the orbital electromagnetic weapons (research "Orbital electromagnetic weapons")
--   core/coil = the thunderstrike inductor core and its resonant induction coils
local S = {}

S.PREFIX = "iosys-"
S.UNINSTALL = "iosys-uninstall-prepare" -- the startup setting turned on before the mod is removed (scripts/uninstall.lua)

S.BOMBARDER = "iosys-orbital-kinetic-bombarder"
S.BOMBARDER_SIGNAL = "iosys-bombarder-signal"
S.CORE = "iosys-thunderstrike-inductor-core"
S.CORE_PORT = "iosys-core-signal-port"
S.COIL = "iosys-resonant-induction-coil"
-- Test buildings for the map editor only (no item, recipe or research)
-- One test bombarder: its rod and the rod's quality are chosen in its window (click it). The value
-- is the rod a new one starts with. (There used to be one building per rod; a migration turns the
-- tungsten one into this one, which keeps the rod it had.)
S.INF_BOMBARDERS = {
  ["iosys-infinite-bombarder-carbon-steel"] = "iosys-carbon-steel-impact-rod",
}
-- What a new test bombarder / test core works with, changed in its window.
S.BOMBARDER_TEST = {
  quality = "normal", -- quality of its rods
  shots = 0,          -- rods it can drop at once (0 = any number)
  cooldown = 0,       -- seconds before it can drop again
}
S.CORE_TEST = {
  bolts = 0,    -- bolts it holds (0 = endless)
  coils = 0,    -- coils it counts as having (0 = as many as a core of its quality can have)
  recharge = 0, -- seconds after its last bolt until it is full again
}
S.INF_CORE = "iosys-infinite-inductor-core"
S.INF_SHOTS = 100000 -- what the test buildings count as holding (shown as "∞")
function S.count_text(n) return n >= S.INF_SHOTS and "∞" or tostring(n) end
function S.is_bombarder(name) return name == S.BOMBARDER or S.INF_BOMBARDERS[name] ~= nil end
function S.is_core(name) return name == S.CORE or name == S.INF_CORE end
-- The test gazer needs no radars or power; what it does is set in its own window (click it).
S.INF_GAZER = "iosys-infinite-planet-gazer"
S.GAZER_TEST = {
  cap = 100,        -- most gaze power
  infinite = true,  -- the gaze power never goes down
  recover = 1,      -- gaze power back per second (when it does go down)
  seconds = 20,     -- how long its exploration coverage lasts
  predictor = false, -- works as a L.U.M.E.N. predictor too (predicted strikes on its planet)
}
-- (the predictor is a gazer that does more; its construction site is not one: S.PREDICTOR_SITE)
function S.is_gazer(name) return name == S.GAZER or name == S.INF_GAZER or name == S.PREDICTOR end
S.DESIGNATOR = "iosys-orbital-targeting-designator"
S.SHORTCUT = "iosys-give-designator"
S.SHORTCUT_STATUS = "iosys-toggle-status"
S.BOLT = "iosys-thunderstrike-bolt"
S.BOLT_RED = "iosys-thunderstrike-bolt-red"   -- red sprite colour variant, same heights
S.CHAIN_BEAM = "iosys-thunder-chain-beam"
S.CHAIN_BEAM_RED = "iosys-thunder-chain-beam-red"
-- (the strands of an accelerated rod's shockwave: those twice as thick, drawn over its dust -- S.ACCEL)
S.ACCEL_BEAM = "iosys-accel-arc"
S.ACCEL_BEAM_RED = "iosys-accel-arc-red"
S.THUNDER_FIRE = "iosys-impact-fire-thunder"
S.BEAM_FLAME = "iosys-beam-flame"
S.BEAM_TREE_FLAME = "iosys-beam-flame-on-tree"      -- what it spreads to trees
S.THUNDER_DISPLAY = "iosys-orbital-thunderstrike"  -- display-only ammo item for the bonus window
S.RED_DISPLAY = "iosys-orbital-red-sprite"         -- the same for red sprites
S.NO_TARGET = "iosys-no-target"   -- trigger target type no entity has; keeps the bombarder from aiming on its own

S.TECH_BASE = "iosys-orbital-weapons"
S.TECH_KINETIC = "iosys-orbital-kinetic-bombarder"
S.TECH_TUNGSTEN = "iosys-tungsten-impact-rod"
S.TECH_THUNDER = "iosys-orbital-thunderstrike-inductor"
S.TECH_AREA = "iosys-orbital-target-analysis"
S.TECH_CARPET = "iosys-impact-rod-carpet-strike"
S.TECH_CHAIN = "iosys-orbital-thunderstrike-chain"
S.TECH_DEMOLISHER = "iosys-demolisher-armor-analysis"
S.TECH_QUEUE = "iosys-orbital-strike-queue"
S.TECH_EXPERIMENT = "iosys-lightning-experiment"
S.TECH_RED = "iosys-red-sprite"
-- Red sprite capture (2.1): completes when lightning rods have taken our red sprites S.CAPTURE_COUNT times.
-- Each one taken counts as one hidden item made (S.RED_CAUGHT), like the ice of the lightning experiment.
S.TECH_CAPTURE = "iosys-red-sprite-capture"
S.RED_CAUGHT = "iosys-red-sprite-caught"
S.CAPTURE_COUNT = 5
-- The red charge animation drawn over a rod that takes a red sprite: this prefix and the rod's name.
S.RED_CHARGE = "iosys-red-charge-"
-- Thunderstorm induction (2.1, scripts/storm.lua): cores in a lightning planet's orbit call down its
-- lightning by day as well, up to a strength set on each core (percent of the planet's midnight).
S.TECH_STORM = "iosys-thunderstorm-induction"
S.STORM_BOLT = "iosys-induced-lightning"  -- the planet's lightning in red sprite colours
S.SIGNAL_STORM = "iosys-thunderstorm"     -- circuit signal: the core's share in percent (on the wires chosen)
S.STORM = {
  base_share = 10,      -- the most a normal core adds (percent of midnight's lightning)
  share_per_level = 3,  -- ... and each quality level more (legendary, level 5: 25)
  test_share = 100,     -- the test core's (it pays nothing)
  step = 1,             -- the slider's step
  startup = 2e9,        -- J of the core's charge it takes to start
  per_percent = 10e6,   -- W of the core's charge each percent it adds takes (what it actually adds now)
  fx_every = 300,       -- ticks between the coils' red glow while it adds
}
-- The most a core adds by its quality level (percent of midnight; its tooltip and the script).
function S.storm_max(level)
  return math.min(100, S.STORM.base_share + S.STORM.share_per_level * (level or 0))
end
S.TECH_GAZER = "iosys-orbital-planet-surveillance"
S.TECH_AUTO = "iosys-orbital-auto-strike"
-- Predicted strikes at moving enemies. "Broadening perspectives" (shown name; the internal name is
-- older) completes once the force released fish (Z with raw fish over water or other liquid)
-- FISH_RELEASES times on planets other than Nauvis (any, other mods' too): each release counts as
-- one hidden item made (FISH_RELEASED), like the ice of the lightning experiment (scripts/fish.lua).
S.TECH_MOVEMENT = "iosys-enemy-movement-prediction"
S.TECH_PREDICT = "iosys-orbital-predictive-strike"
S.FISH_RELEASED = "iosys-alien-fish-released"
S.FISH_RELEASES = 5
S.FISH_RADIUS = 20 -- tiles around the player where a released fish is looked for

-- Tips and tricks pages (prototypes/tips.lua) and their category
S.TIPS = {
  category = "iosys",
  system = "iosys-tips-system", designator = "iosys-tips-designator",
  kinetic = "iosys-tips-kinetic", thunder = "iosys-tips-thunder",
  gazer = "iosys-tips-gazer", explore = "iosys-tips-explore", watch = "iosys-tips-watch",
  auto = "iosys-tips-auto", predict = "iosys-tips-predict",
  chelios = "iosys-tips-chelios",
  status = "iosys-tips-status", chelios_leaf = "iosys-tips-chelios-leaf", chelios_beam = "iosys-tips-chelios-beam",
  chelios_build = "iosys-tips-chelios-build", chelios_overclock = "iosys-tips-chelios-overclock",
  crater = "iosys-tips-crater", slinger = "iosys-tips-slinger", melt = "iosys-tips-melt",
}

-- Automatic strikes of the gazer (scripts/gazer_auto.lua): like the vanilla artillery, it fires
-- at enemy nests and worms where the force keeps the ground in sight.
S.GAZER_AUTO = {
  -- what it fires at by itself: enemies that stay where they are (nests, and turrets of every kind:
  -- "turret" is the worms'; the others are for enemy forces that build their own)
  types = { "unit-spawner", "turret", "ammo-turret", "electric-turret", "fluid-turret", "artillery-turret" },
  interval = 6,         -- ticks between passes
  per_pass = 1,         -- shots fired in one pass at most (one after the other, not all at once)
  volley_ticks = 1,     -- the one-off strike of an area: how often its lines are looked at (each fires at the pace
                        -- of the automatic strikes at the same kind of enemy: interval, GAZER_PREDICT.fire_ticks,
                        -- or GAZER_PREDICT.salvo_ticks at a demolisher with a predictor at work)
  far_ticks = 600,      -- a chunk a radar scanned far away is looked at within these ticks, or dropped
  far_max = 200,        -- most such chunks kept waiting for a planet
  -- The static enemies in sight are kept on a roll (as the vanilla artillery keeps its targets):
  -- a chunk is looked at once when it comes into sight, a nest the enemy builds is added as the
  -- game tells of it, and firing takes the next one off the roll. Looking over everything again
  -- is only the safety net for what came without being told of (other mods).
  look_per_tick = 40,   -- chunks that came into sight looked at in one tick at most
  roll_tries = 30,      -- entries of the roll looked through in one pass for the next target
  chunks_per_pass = 1,  -- the safety net: chunks looked at again in one pass at least ...
  sweep = 1800,         -- ... and as many more as it takes to see everything in sight within these ticks
  rebuild = 600,        -- ticks after which the list of chunks in sight is made again (radars built or gone)
  mark_ticks = 1200,    -- a target fired at is left alone this long (the rod falls for 10 s at most)
  own_margin = 8,       -- tiles kept between a blast and our own entities
  demolisher_shots = 20, -- shots of one integrated strike at a demolisher when what a shot does to it is not known
                         -- (otherwise as many as its health takes, with no limit)
  static_shots = 5,     -- shots of one integrated strike at one nest or worm at most
  kill_margin = 1.05,   -- the integrated strike counts its shots against this much of the health (it heals meanwhile)
}

-- Predicted strikes (scripts/gazer_predict.lua, research: orbital predictive strike): automatic
-- strikes at moving enemies and at demolishers, aimed at where they will be when the shot lands.
-- A predictor has to work in that planet's orbit. (The numbers are a first guess, to be tuned in play.)
S.GAZER_PREDICT = {
  safe_ticks = 30,      -- ticks between two looks for our own buildings near the enemy a shot in flight follows (its safe place)
  interval = 30,        -- ticks between the passes that look for enemies not followed yet
  sweep = 120,          -- what is looked through for new enemies is gone through within these ticks: the chunks
                        -- around the nests on the roll of static enemies (all in sight where there is no roll)
                        -- (the bands the game makes are told of at once: on_unit_group_created)
  sweep_all = 3600,     -- ... and with a roll, everything in sight within these ticks (the safety net)
  near_keep = 3600,     -- a chunk whose last nest died is still looked through that often for this long (what lived there)
  lost = 300,           -- a band not seen for this long is forgotten
  fire_ticks = 9,       -- every band followed gets one shot this often (and the demolishers are looked at)
  salvo_ticks = 3,      -- a demolisher gets all the shots it takes in one go, this many ticks apart ...
  wave_shots = 10,      -- ... in waves of this many shots (each wave from its head to its tail) ...
  wave_pause = 15,      -- ... with this many ticks more between two waves (what it heals then is counted)
  follow_light_ticks = 180, -- (an earlier version: a chunk lit for a shot's enemy without gaze power; only cleared now)
  -- What the automatic strikes were at lately (chase_recent ticks since its last shot) and that left
  -- where they look is struck on while L.U.M.E.N. can light it (a gaze power a chunk): a demolisher
  -- with no limit, moving enemies for chase_ticks out there at the most. (The beam's hunt too.)
  chase_recent = 900,
  chase_ticks = 900,
  max_shots = 8,        -- shots in flight at one band at most
  worm_max_shots = 100, -- shots of the automatic strikes at one demolisher in one go at most (one that takes
                        -- more is left alone; the integrated strike has no such limit)
  worm_list_ticks = 600, -- the demolishers of the surface are asked for again this often (those the game did not tell of)
  repeat_max = 3,       -- shots in flight that follow the same enemy at most (one shot may not kill it)
  band_cell = 16,       -- enemies on their own found in the same square of this many tiles are one band
  ring_ticks = 3,       -- the large ring on a band closes in this often
  ring_spread_max = 30, -- the ring is never wider around a band than this many tiles
  ring_idle = 60,       -- the ring leaves a band no shot was fired at for this long
  static_ticks = 30,    -- the static enemies around a band (whose shot it waits for) are looked up this often
  alert_ticks = 120,    -- a predictor without power is told of this often
  spark_ticks = 6,      -- a ready predictor sends up a glowing dot this often
}

-- Orbital planet gazer (2.0.0): lights up the map of the planet below. Every gazer in an orbit adds
-- the gaze power of its own platform's radars (see S.gazer_platform_power); one gaze power is one
-- chunk it can keep in sight.
S.GAZER = "iosys-orbital-planet-gazer"
S.GAZER_MARKER = "iosys-gazer-marker"  -- hidden radar that gives sight of one chunk
S.GAZER_POWER = "iosys-gazer-power"    -- hidden consumer: the gazer's power draw
-- L.U.M.E.N. predictor: what an observatory is upgraded to, in its place (research: orbital
-- predictive strike). It does all an observatory does, as one two quality levels higher, and the
-- predicted strikes need it. The upgrade is a construction site (an assembler whose recipe the
-- script sets and locks) that takes the materials in two steps (scripts/predictor.lua); a built
-- predictor is raised one quality level the same way.
S.PREDICTOR = "iosys-lumen-predictor"
S.PREDICTOR_POWER = "iosys-predictor-power"   -- hidden consumer: the predictor's power draw
S.PREDICTOR_SITE = "iosys-lumen-predictor-site"
S.PREDICTOR_RAISE_SITE = "iosys-lumen-predictor-raise-site" -- the same work, raising a predictor's quality
function S.is_predictor_site(name) return name == S.PREDICTOR_SITE or name == S.PREDICTOR_RAISE_SITE end
S.PREDICTOR_SPARK = "iosys-predictor-spark"   -- a glowing dot rising from the antenna (while predicted strikes are ready)
S.PREDICTOR_CFG = {
  levels = 2,               -- it works as an observatory this many quality levels higher
  usage = 3e6,              -- W it draws all the time, whatever its quality
  site_usage = 1e6,         -- W the construction site draws while it works
  category = "iosys-predictor-site",
  done = "iosys-predictor-step-done", -- hidden item a step's recipe makes: the script takes it as "step finished"
  -- the two steps: recipe name, crafting time, ingredients
  steps = {
    { recipe = "iosys-predictor-brain", seconds = 60, ingredients = { { "speed-module-3", 10 } } },
    { recipe = "iosys-predictor-training", seconds = 30, ingredients = { { "biter-egg", 20 }, { "pentapod-egg", 20 } } },
  },
  -- raising a built predictor's quality: the same two steps at half the cost
  raise_steps = {
    { recipe = "iosys-predictor-brain-raise", seconds = 30, ingredients = { { "speed-module-3", 5 } } },
    { recipe = "iosys-predictor-training-raise", seconds = 15, ingredients = { { "biter-egg", 10 }, { "pentapod-egg", 10 } } },
  },
}
-- Icons of the gazer's two modes in texts (the game's own sprites: a magnifier, a white arrow
-- going round). Both asked of the game with tools/repro/iosys-repro-sprites: a path that does not
-- exist shows as its own text.
S.GAZER_MODE_ICON = { explore = "[img=utility/search]", watch = "[img=utility/reset_white]" }
-- The colour each choice of a weapon is named in (the rods, the bolt kinds, the gazer's modes)
S.SHOT_COLOR = {
  -- the rods: after their icons (a neutral grey, a grey with some violet), made lighter to read
  ["iosys-carbon-steel-impact-rod"] = "205,205,205", ["iosys-tungsten-impact-rod"] = "195,175,230",
  blue = "120,175,255", red = "255,95,85",
  explore = "115,215,255", watch = "95,255,145",
}
-- A caption in the colour of that choice.
function S.shot_text(shot, caption)
  local c = S.SHOT_COLOR[shot]
  if not c then return caption end
  return { "", "[color=" .. c .. "]", caption, "[/color]" }
end
S.GAZER_CFG = {
  half = 2.5,               -- half size in tiles (5x5)
  usage = 1e6,              -- W it draws all the time (it takes no modules)
  effectivity = 1.5,        -- like the vanilla beacon's distribution effectivity ...
  effectivity_per_level = 0.2, -- ... and its rise with quality (1.5 / 1.7 / 1.9 / 2.1 / 2.5)
  base = 10,                -- gaze power of one vanilla radar at effectivity 1
  recover = 1,              -- gaze power a gazer gets back per second ...
  recover_per_level = 0.2,  -- ... plus this for each quality level of it (1 / 1.2 / 1.4 / 1.6 / 2)
  flash_seconds = 20,       -- exploration coverage lasts this long for each gazer in the orbit ...
  flash_seconds_per_level = 2, -- ... plus this for each quality level of it (20 / 22 / 24 / 26 / 30)
  flash_max_seconds = 120,  -- ... up to this
  flash_min = 3,            -- a click or a drag lights at least this many chunks each way
  radar_radius = 3,         -- a vanilla radar's live sight radius in chunks: counts as 1
  interval = 10,            -- ticks between passes over the lit chunks
  generate_per_pass = 8,    -- chunks not made yet asked for per pass, nearest to the centre first
}

-- What a platform's radars add together (their live sight radii in chunks): each adds radius / 3
-- (a vanilla radar 1), and like beacons the total is divided by the square root of how many there are.
function S.gazer_power(radii)
  local n, sum = 0, 0
  for _, r in ipairs(radii) do
    n = n + 1
    sum = sum + r / S.GAZER_CFG.radar_radius
  end
  if n == 0 then return 0 end
  return sum / math.sqrt(n)
end

function S.gazer_effectivity(level)
  return S.GAZER_CFG.effectivity + S.GAZER_CFG.effectivity_per_level * (level or 0)
end

-- Gaze power of one platform: the vanilla beacon formula (effectivity x sum / sqrt(n)), times 10.
-- The graph in the gazer's tooltip shows the same curve (10% there is 1 gaze power).
-- Only the best radars count, as many as give the most: a weak radar next to strong ones would
-- lower the total (it adds little and still divides), so it is left out instead.
-- Returns the gaze power and how many radars (the best ones) give it.
function S.gazer_platform_power(radii, level)
  local sorted = {}
  for i, r in ipairs(radii) do sorted[i] = r end
  table.sort(sorted, function(a, b) return a > b end)
  local k = S.GAZER_CFG.base * S.gazer_effectivity(level) / S.GAZER_CFG.radar_radius
  local best, count, sum = 0, 0, 0
  for n, r in ipairs(sorted) do
    sum = sum + r
    local p = k * sum / math.sqrt(n)
    if p > best then best, count = p, n end
  end
  return best, count
end

-- How many of the radars (best first) it takes to give this much gaze power.
function S.gazer_radars_for(radii, level, power)
  if power <= 0 then return 0 end
  local sorted = {}
  for i, r in ipairs(radii) do sorted[i] = r end
  table.sort(sorted, function(a, b) return a > b end)
  local k = S.GAZER_CFG.base * S.gazer_effectivity(level) / S.GAZER_CFG.radar_radius
  local sum = 0
  for n, r in ipairs(sorted) do
    sum = sum + r
    if k * sum / math.sqrt(n) >= power - 1e-6 then return n end
  end
  return #sorted
end

-- Gaze power a gazer gets back per second.
function S.gazer_recover(level)
  return S.GAZER_CFG.recover + S.GAZER_CFG.recover_per_level * (level or 0)
end

-- Ticks one gazer adds to a brief lighting.
function S.gazer_flash_ticks(level)
  return (S.GAZER_CFG.flash_seconds + S.GAZER_CFG.flash_seconds_per_level * (level or 0)) * 60
end
-- Achievement names (prototypes/achievements.lua, scripts/achievements.lua)
S.ACHIEVEMENTS = {
  water = "iosys-primal-instinct",           -- a K.O.M.E.T. rod lands in water (or any liquid)
  comet = "iosys-artificial-comet",          -- a tungsten rod kills a big demolisher
  carpet = "iosys-carpet-bombing",           -- one rod area strike fires 50 rods
  self = "iosys-self-strike",                -- a player's own order hits their character (shown as Shot Yourself in the Foot)
  thunder_kill = "iosys-divine-punishment",  -- a thunderstrike kills an enemy
  resonance = "iosys-perfect-resonance",     -- legendary core with all its coils legendary
  zapper = "iosys-bug-zapper",               -- thunderstrikes kill 30 pentapods within 10 seconds (shown as Arachnophobia)
  first_light = "iosys-first-light",         -- a player lights chunks or paints a zone with L.U.M.E.N. for the first time
  fish = "iosys-fish-in-the-loop",           -- the first automatic strike fires (the fish aboard L.U.M.E.N. decides)
  precrime = "iosys-precrime",               -- a predicted strike (one that follows its enemy) kills a moving enemy or a demolisher
  panopticon = "iosys-panopticon",           -- the continuous coverage zones that are on hold S.PANOPTICON_CHUNKS chunks over one planet
  three_body = "iosys-three-body-problem",   -- a third sun is up over one planet (two second suns)
  never_sets = "iosys-sun-never-sets",       -- a second sun stays up over one planet for one whole day of it
  lava = "iosys-even-lava-melts",            -- a big demolisher killed by C.H.E.L.I.O.S. beams alone (no other damage ever got through)
  empire = "iosys-sun-never-sets-empire",    -- a second sun of the force is up over every planet at once (SU.empire_planets)
}
S.PANOPTICON_CHUNKS = 555
S.EXPERIMENT_ICE = 200   -- ice thrown into space by inserters to finish the lightning experiment
-- Hidden item counted as "made" (production statistics) for each ice thrown into space: the
-- experiment's research trigger crafts it, so the research window shows the progress.
S.ICE_THROWN = "iosys-ice-thrown"
-- Ore evaporation experiment (C.H.E.L.I.O.S., scripts/evaporate.lua): completes when beams fired by
-- hand have stood on resources for S.EVAPORATE_SECONDS seconds in all; each second counts as one
-- hidden item made (S.ORE_HEATED), like the ice.
S.TECH_EVAPORATE = "iosys-ore-evaporation-experiment"
S.ORE_HEATED = "iosys-ore-heated"
S.EVAPORATE_SECONDS = 10
-- Asteroid melting (C.H.E.L.I.O.S. with the asteroid siege cannon, scripts/melt.lua): completes when beams
-- have stood on an asteroid left in the ground for S.MELT_SECONDS seconds, counted the same way.
S.TECH_MELT = "iosys-asteroid-melting"
S.ASTEROID_HEATED = "iosys-asteroid-heated"
S.MELT_SECONDS = 10
-- Second sun (C.H.E.L.I.O.S., scripts/sun.lua): a condenser in a planet's orbit spreads its photons
-- over the planet's night side; while one is up the planet is always day (LuaSurface.always_day).
S.TECH_SUN = "iosys-second-sun"
-- Afraid of the dark (C.H.E.L.I.O.S., scripts/dark.lua): someone of the force was out in the dark
-- of night on a freezing planet without night vision equipment in their armor; it leads to the second sun.
-- A night seen before its prerequisite is kept and completes it when that is done.
S.TECH_DARK = "iosys-afraid-of-the-dark"
S.DARK_PLANET = "aquilo" -- (the picture of its condition)
-- Startup setting: the researches finished by a condition become science pack researches
-- (prototypes/technologies.lua, S.TRIGGER_AS_PACKS); the scripts then stop counting their conditions.
S.SETTING_TRIGGER_PACKS = "iosys-trigger-research-packs"
S.SIGNAL_SUN = "iosys-second-sun"            -- circuit signal: above 0 turns it on (on the wires chosen)
S.SIGNAL_PLANT = "iosys-plant-growth"        -- circuit signal: the plant growth's strength, 0-100 (on the wires chosen)
S.SETTING_SUN_EXCLUDED = "iosys-second-sun-excluded" -- map setting: planets it is never raised over
S.SETTING_SUN_PLANTS_EXCLUDED = "iosys-second-sun-plants-excluded" -- map setting: plants its plant growth leaves out
S.SETTING_SUN_LIGHT = "iosys-second-sun-light"      -- player setting: the halos over a platform (none / weak / normal)
S.SUN = {
  photons = 50,            -- photons a second a planet takes at midnight (none by day; the suns over it share them)
  ignite = 1000,           -- photons a condenser's sun takes to come up
  plant_cost = 0.1,        -- photons a second for each percent of plant growth
  plant_default = 50,      -- the plant growth's strength at first (percent)
  plant_step = 10,         -- its slider's step
  plant_max = 100,         -- the most (each condenser's; the planet's adds them up)
  plant_every = 600,       -- ticks between a plant's being brought on (the list spread over them)
  flash_ticks = 40,        -- the white flash when it comes up (fading from flash_alpha)
  flash_alpha = 0.8,
  dark_ticks = 50,         -- the short darkening when it goes down
  dark_alpha = 0.55,
  glow_speed = 2,          -- times as fast the condenser's light turns while its sun is up
  -- its light over the platform while it is up: two halos (diameters in tiles, tints), breathing
  halo_inner = 15, halo_inner_tint = { 1, 0.97, 0.88 },
  halo_outer = 80, halo_outer_tint = { 0.55, 0.34, 0.14 },
  halo_breath_ticks = 240, -- one breath
  halo_breath_size = 0.12, -- the halos grow and shrink by this much ...
  halo_breath_light = 0.15, -- ... and brighten and dim by this much
  halo_every = 6,          -- ticks between the halos' changes
  platform_tint = 0.08,    -- the white over a platform's screen while a sun of it is up
  -- (other mods' prototypes in these mods are not reported)
  vanilla = { core = true, base = true, ["space-age"] = true, quality = true, ["elevated-rails"] = true },
}

S.AMMO_CATEGORY_KINETIC = "iosys-kinetic-rod"
S.AMMO_CATEGORY_THUNDER = "iosys-thunderstrike"
-- The photon cannon's (no flamethrower research bonus). The whole beam takes the laser weapons damage
-- research through it, as a cannon shell's explosion takes its shell's research.
S.AMMO_CATEGORY_PHOTONS = "iosys-photons"
S.PHOTONS_DISPLAY = "iosys-chelios-photons"    -- display-only ammo item for the bonus window
S.BEAM_LOOK = "iosys-beam-"                    -- name prefix of the beam's pictures and sounds
S.BEAM_ANCHOR = "iosys-beam-anchor"            -- hidden thing the beam's pictures are fastened to

-- Kinetic bombarder
S.KINETIC = {
  cooldown = 90 * 60,       -- ticks, divided by the building's quality multiplier
  flight = 10 * 60,         -- ticks from firing to impact at the longest (a bombarder of normal quality)
  -- seconds from firing to impact by the bombarder's quality level (a level not here takes the
  -- nearest below; above the highest, that one)
  flight_seconds = { [0] = 10, [1] = 9, [2] = 8, [3] = 7, [5] = 5 },
  carpet_step = 6,          -- ticks between rows of a carpet strike
  energy_per_shot = 500e3,  -- J
  power_buffer = 500e3,     -- J
  power_input = 50e3,       -- W (the game raises it with quality)
  -- The shockwave carries the area damage: outside the core it hits in this many rings, each as the
  -- wave goes by (of what was there when the rod landed). The wave's dust goes at the atomic bomb's
  -- (shock_speed tiles a tick) times the rod's shock_speed.
  shock_rings = 4,
  shock_speed = 0.5 * 0.65,
}

-- The shockwave dust of a rod (its S.AMMO effect) on land: its own explosion, made by the script where
-- the rod lands, in the colour of the planet's ground (prototypes/shock_dust.lua). planet nil: the
-- default (Nauvis's sand), also where a planet has none. lite: a third of the dust.
function S.shock_name(effect, lite, planet)
  return effect .. (lite and "-shock-lite" or "-shock") .. (planet and ("-on-" .. planet) or "")
end

-- What a rod (a = its entry in S.AMMO below) does at distance d from where it lands, before
-- quality and research: the core damage and the area damage in its core; outside the core the
-- area damage, falling to a quarter at the edge; nothing beyond. One place for the impact itself
-- and for everything that asks what a rod will kill (automatic and predicted strikes).
-- (All kinds of damage together, before any resistance; for what it does to something see S.rod_parts.)
function S.rod_damage(a, d)
  if d <= a.core_radius then return a.core_damage + (a.core_impact or 0) + a.edge_damage end
  if d > a.outer_radius then return 0 end
  local t = (d - a.core_radius) / (a.outer_radius - a.core_radius)
  return a.edge_damage * (1 - 0.75 * t)
end

-- The same as its parts, one for each kind of damage: { type, amount, pierce, pierce_flat }.
-- In the core the core damage (core_type, physical), its second part (core_impact, of impact_type,
-- impact) and the area damage (edge_type, physical), the same kinds added together; outside it the
-- area damage. pierce is the share of a target's percentage resistance the rod goes through,
-- pierce_flat the share of its flat reduction (scripts/util.lua: U.through). mult: quality and
-- research. (The Asteroid Slinger's shots have their own kinds: S.SLINGER_VARIANTS.)
-- no_edge: without the area damage (an asteroid left in the ground: only the core breaks it).
function S.rod_parts(a, d, mult, no_edge)
  mult = mult or 1
  if d > a.outer_radius then return {} end
  local edge_type = a.edge_type or "physical"
  if d <= a.core_radius then
    local parts, at = {}, {}
    local function add(type, amount)
      if amount <= 0 then return end
      local i = at[type]
      if i then parts[i].amount = parts[i].amount + amount * mult; return end
      parts[#parts + 1] = { type = type, amount = amount * mult, pierce = a.pierce, pierce_flat = a.pierce_flat }
      at[type] = #parts
    end
    add(a.core_type or "physical", a.core_damage)
    add(a.impact_type or "impact", a.core_impact or 0)
    if not no_edge then add(edge_type, a.edge_damage) end
    return parts
  end
  if no_edge then return {} end
  local t = (d - a.core_radius) / (a.outer_radius - a.core_radius)
  return { { type = edge_type, amount = a.edge_damage * (1 - 0.75 * t) * mult, pierce = a.pierce, pierce_flat = a.pierce_flat } }
end

-- The research bonus a rod takes (the physical projectile damage research): none for the Asteroid
-- Slinger's (no_bonus; user, 2026-12-07).
function S.rod_bonus(a, force)
  if a and a.no_bonus then return 1 end
  return 1 + force.get_ammo_damage_modifier(S.AMMO_CATEGORY_KINETIC)
end

-- Fall whoosh of a rod: played so that it ends as the rod lands.
S.ROD_WHISTLE = 29                -- ticks, length of the whoosh at normal speed

-- Impact rods. The numbers here also build the item tooltips.
S.AMMO = {
  ["iosys-tungsten-impact-rod"] = {
    core_radius = 10, outer_radius = 20,
    crack_ticks = 10 * 3600, -- how long the ore under its core stays cracked (S.CHELIOS.crack_mult)
    -- in the core: physical and impact damage; the area damage (edge_damage) is physical
    core_damage = 30000, core_impact = 20000, edge_damage = 1000,
    -- the share of a target's resistance it goes through: of the percentage, and of the flat reduction
    pierce = 0.5, pierce_flat = 1,
    spacing = 21,
    spacings = { low = 28, normal = 21, high = 11 },  -- strike density (Ctrl + Alt + Wheel)
    fire_radius = 10,
    -- extra explosions scattered over the area after the impact, in ticks
    scatter = { count = 12, spread = 56 },
    shock_speed = 2,   -- times the atomic bomb's shockwave (S.KINETIC.shock_speed)
    shock_dust = 312,  -- dust puffs of its shockwave ring
    crater_scale = 3.75, sparks_radius = 7.5,
    break_rocks = true,
    effect = "iosys-impact-tungsten", fire_effect = "iosys-impact-fire-tungsten",
    sound_fall = "iosys-rod-fall-tungsten", sound_impact = "iosys-rod-impact-tungsten",
    sound_echo = { "iosys-rod-echo-tungsten", "iosys-impact-aftershock-sound" }, big = true,
    sound_water = "iosys-rod-water-tungsten",
    splash = "iosys-splash-tungsten",  -- landing in a liquid: <splash>-<liquid>[-lite] (prototypes/effects.lua)
    sound_legacy = { "iosys-rod-legacy-tungsten", "iosys-rod-legacy-aftershock" },  -- 1.2.0 sounds
    fall_sprite = "iosys-tungsten-rod-fall",
    streak_tint = { 0.8, 0.55, 1, 1 },  -- purple re-entry streak so it reads as tungsten
    flash_radius = 20, -- tiles lit by the orange flash where it lands
    glow_color = { 0.85, 0.5, 1 },
    order = 2,
  },
  ["iosys-carbon-steel-impact-rod"] = {
    core_radius = 5, outer_radius = 10,
    crack_ticks = 5 * 3600,
    core_damage = 7500, core_impact = 5000, edge_damage = 300,
    pierce = 0.25, pierce_flat = 0.5,
    spacing = 11,
    spacings = { low = 15, normal = 11, high = 6 },
    fire_radius = 5,
    -- a few smaller explosions only (the big ones would look wider than the blast)
    scatter = { count = 5, spread = 31, names = { "iosys-quiet-medium-explosion" } },
    shock_speed = 1,   -- half tungsten's: both waves take as long to reach their radius (user, 2026-12-02)
    shock_dust = 219,
    crater_scale = 1.875, sparks_radius = 5,
    break_rocks = true,
    cooldown_mult = 0.5,     -- shorter wait after firing one
    effect = "iosys-impact-carbon-steel", fire_effect = "iosys-impact-fire-carbon-steel",
    sound_fall = "iosys-rod-fall-carbon-steel", sound_impact = "iosys-rod-impact-carbon-steel",
    sound_echo = { "iosys-rod-echo-carbon-steel" },
    sound_water = "iosys-rod-water-carbon-steel",
    splash = "iosys-splash-carbon-steel",
    sound_legacy = { "iosys-rod-legacy-carbon-steel" },
    fall_sprite = "iosys-carbon-steel-rod-fall",
    flash_radius = 15, -- tiles lit by the orange flash where it lands
    order = 1,
  },
}
-- Screen flash of a rod landing (startup setting "iosys-impact-screen-flash"): camera effect
-- strength and length in ticks, for tungsten (big) and carbon steel.
S.SCREEN_FLASH = {
  weak = { big = { strength = 0.5, ticks = 18 }, small = { strength = 0.2, ticks = 12 } },
  normal = { big = { strength = 1.5, ticks = 30 }, small = { strength = 0.5, ticks = 18 } },
}

S.AMMO_ORDER = { "iosys-carbon-steel-impact-rod", "iosys-tungsten-impact-rod" }

------------------------------------------------------------------------------------------------
-- Asteroid Slinger (2.3.0, draft: docs/todo.md "소행성 투하"). Asteroid grapplers built round a dock
-- (a U cut into the platform's edge) hold an asteroid between them; the designator drops it on the
-- planet below like a rod, as one single shot. scripts/slinger.lua.
------------------------------------------------------------------------------------------------
S.GRAPPLER = "iosys-asteroid-grappler"
S.GRAPPLER_RECIPE = "iosys-asteroid-grappler-hold"   -- its fixed hidden recipe (keeps it working)
S.GRAPPLER_CATEGORY = "iosys-asteroid-grappler"
S.GRAPPLER_MASS = "iosys-held-asteroid-mass-"     -- + the asteroid's name: the foundation again, heavier by that asteroid
S.FOUNDATION = "space-platform-foundation"        -- the only tile swapped for those
S.TECH_SLINGER = "iosys-asteroid-slinger"
-- The tritium catalyst's research (2026-12-15; till then "iosys-asteroid-slinger-huge", the huge ones' own:
-- they need no research now). Its item and recipe: S.CATALYST. Till the crater is made (docs/todo.md), a
-- huge one leaves its reservoir once this is researched.
S.TECH_CATALYST = "iosys-tritium-catalyst"
S.CATALYST = "iosys-tritium-catalyst"
-- (the hidden box over each grappler the catalyst is charged into, by inserter: scripts/slinger.lua)
S.CATALYST_BOX = "iosys-grappler-catalyst-box"
-- The crater an asteroid leaves on ground (user, 2026-12-30; scripts/crater.lua): its pictures (+ size, and
-- "-heat"), the earth under each tile (mod-data, prototypes/crater.lua) and the map setting that keeps the
-- catalyst's reservoirs away from where players start.
S.CRATER_PICTURE = "iosys-impact-crater-"
S.CRATER_SOIL = "iosys-crater-soil"
S.CRATER_SPAWN_GUARD = "iosys-crater-spawn-guard"
-- The floors of the dry craters dug until 2026-12-30: only for test saves, turned back into ground as they
-- are loaded (scripts/reservoir.lua RS.restore_dry). To be dropped with the next build.
S.CRATER_FLOOR = { nauvis = "iosys-crater-floor-nauvis", gleba = "iosys-crater-floor-gleba", default = "iosys-crater-floor",
  ["nauvis-warm"] = "iosys-crater-floor-nauvis-warm", ["nauvis-hot"] = "iosys-crater-floor-nauvis-hot" }
S.CRATER_FLOOR_SOURCE = { nauvis = "volcanic-cracks", gleba = "pit-rock", default = "volcanic-jagged-ground",
  ["nauvis-warm"] = "volcanic-cracks-warm", ["nauvis-hot"] = "volcanic-cracks-hot" }
local CRATER_FLOORS = {}
for _, n in pairs(S.CRATER_FLOOR) do CRATER_FLOORS[n] = true end
function S.is_crater_floor(name) return CRATER_FLOORS[name] == true end
S.HELD_SPRITE = "iosys-held-asteroid-"               -- + asteroid name: its picture (data-final-fixes)
-- The asteroid's looks (2026-12-07): mod-data, asteroid name -> { key of prototypes/slinger_shapes.lua, ... }, its
-- baked round pictures S.HELD_SPRITE .. name .. "-" .. i (prototypes/slinger_sprites.lua).
S.SLINGER_LOOKS = "iosys-slinger-looks"
-- (which asteroids each one breaks into, of those a dock may hold: prototypes/slinger_sprites.lua)
S.SLINGER_PIECES = "iosys-slinger-pieces"
-- (how many of each: asteroid name -> { piece name -> count }, for a dock's expected wait)
S.SLINGER_PIECE_COUNTS = "iosys-slinger-piece-counts"
-- The test grapplers, for the map editor only (2026-12-06): a dock by itself, always holding the
-- asteroid chosen in its window (fired, it holds it again at once). scripts/slinger.lua "Test buildings";
-- The remote interface's slinger_catch has a dock catch one as from a roll (for tests).
S.INF_GRAPPLER = "iosys-infinite-asteroid-grappler"
S.SLINGER_TEST = {
  asteroid = "medium-metallic-asteroid", -- what a new test grappler holds (another of its size, or any, if gone)
  catch_distance = 16,                   -- (SL.test_dock: an empty dock this near a position)
}
function S.is_grappler(name) return name == S.GRAPPLER or name == S.INF_GRAPPLER end
S.SLINGER = {
  -- Sizes it can hold, smallest first: the collision radius of the asteroid below `radius` (vanilla
  -- and the other mods' alike: medium 1, big 2, huge 4.5). The huge ones need their own research
  -- (S.TECH_CATALYST) and leave a reservoir where they land (scripts/reservoir.lua).
  sizes = { "medium", "big", "huge" },
  radius = { medium = 1.5, big = 3.25, huge = 6 },
  -- What a dock needs for each: the holding force of the grapplers reaching into it added up, and the
  -- side of the square all their reaches share (the asteroid and room for the arms)
  -- (huge: 16 tiles, which no grappler below epic quality reaches round a dock that wide)
  -- Holding force (user, 2026-12-09, in place of a count of grapplers -- 3 / 5 / 7): each grappler's by
  -- its quality level (hold_level; one not listed takes the nearest below). Whole numbers, so that
  -- a huge one takes 7 epic or 5 legendary grapplers (never 3 or 4), a big one 7 normal .. 3 epic.
  need = { medium = { force = 6, side = 6 }, big = { force = 14, side = 10 }, huge = { force = 35, side = 16 } },
  hold_level = { [0] = 2, [1] = 3, [2] = 4, [3] = 5, [5] = 7 },
  min_grapplers = 3,            -- a dock is this many grapplers or more
  min_directions = 3,           -- a dock is grapplers facing in at least this many directions
  -- Each grappler reaches over a square in front of it, set against its front edge (wall): reach
  -- tiles a side by quality level (a level not listed takes the nearest below). Nothing behind its
  -- front edge, so a dock is never over the platform (user, 2026-12-07: whole tiles, 10/12/14/16/20).
  wall = 2,                     -- (its front edge: 4 x 4 tiles)
  gap = 1,                      -- tiles from its front edge to its reach (user, 2026-12-07: a dock keeps off the grapplers)
  reach = 10,                   -- (normal quality; the square the game draws while placing one)
  reach_level = { [0] = 10, [1] = 12, [2] = 14, [3] = 16, [5] = 20 },
  reach_color = { 0.05, 0.12, 0.3, 0.3 },  -- its square drawn over empty space (scripts/slinger.lua)
  -- An empty dock rolls for an asteroid every roll_ticks (user, 2026-12-10): the chance is how many of
  -- the asteroids it takes really come to the platform in that time -- as the game makes them
  -- (SpacePlatform::trySpawnAsteroid, Rseding91's gist; docs/reference.md): the rate the space map's graph
  -- shows there (its route's, and its two ends' own fading along it), times the map's spawning rate, times
  -- (W + H [+ W x speed x 10 moving; x 0.1 stopped on a route]) / 1024 of the platform's box and the
  -- game's margin round it (spawn_margin) -- times take (1 in 200), at most max_chance.
  -- The platform's box is not told: its tiles from its weight (tiles and the hub only weigh; less what
  -- the held asteroids add), taken as shape times as long as wide (platforms are built narrow).
  roll_ticks = 10 * 60,
  take = 0.005,
  max_chance = 0.5,
  shape = 3,
  spawn_margin = { 96, 120 },  -- (wide, long: the game's asteroid_spawning_offset, -48..48 and -72..48)
  spawn_base = 1024,
  speed_mult = 10,
  -- Stopped: on a route slower than stop_speed, a tenth come (stop_mult); at a planet no fewer than its
  -- own rate, but none of the speed's. (No chance of the mod's own on top of that any more.)
  stop_speed = 0.2,
  stop_mult = 0.1,
  -- What a held asteroid weighs (user, 2026-12-09; the game's weight, 1000 a ton: a foundation tile is
  -- 200, the hub 40000). Only tiles and the hub add to a platform's weight, so the foundation tile
  -- under one of the dock's grapplers is swapped for a heavier copy while it is held
  -- (S.GRAPPLER_MASS; scripts/slinger.lua SL.weigh; tools/heavytile_probe.ps1).
  mass = { medium = 50e3, big = 250e3, huge = 1000e3 },
  -- An asteroid of its own weight, by its name (user, 2026-12-10: by what it is made of, about as the
  -- real densities -- iron 7.9, promethium 7.3, graphite 2.2, ice and limestone 0.9 .. 2.7: 1.7, 1.5,
  -- 0.45 and 0.35 times its size's, in round numbers; no two alike). Another mod's: its size's above.
  -- Each asteroid a dock may hold has its own heavier tile, named after it.
  mass_of = {
    ["medium-metallic-asteroid"] = 85e3, ["medium-promethium-asteroid"] = 75e3,
    ["medium-carbonic-asteroid"] = 22e3, ["medium-oxide-asteroid"] = 18e3,
    ["big-metallic-asteroid"] = 425e3, ["big-promethium-asteroid"] = 375e3,
    ["big-carbonic-asteroid"] = 110e3, ["big-oxide-asteroid"] = 90e3,
    ["huge-metallic-asteroid"] = 1700e3, ["huge-promethium-asteroid"] = 1500e3,
    ["huge-carbonic-asteroid"] = 450e3, ["huge-oxide-asteroid"] = 350e3,
  },
  -- A broken piece (an asteroid made by another breaking, user 2026-12-07): each empty dock it may come
  -- to has a chance of it (1 in 80 -- wherever the platform is, stopped or not: the game sends few to
  -- break there as it is; user, 2026-12-10), if it is above the dock's mouth, no more than catch.far
  -- ahead of the platform's front row, and
  -- min_ticks from it or more; the nearest takes it. (Rolled before the docks are looked at, by how
  -- many are empty: scripts/slinger.lua SL.on_piece.)
  piece = { chance = 0.0125, min_ticks = 2 * 60 },
  power = 300e3,                -- W, each grappler
  flight = 30 * 60,             -- ticks from firing to impact, every size (user, 2026-12-14: 20 s before;
                                -- gone from the dock, in the designator's camera, well before it shows in the sky)
  -- Its fall on the planet (scripts/fx.lua; user, 2026-12-06, tools/grappler_fall_gif.py; redone
  -- 2026-12-10, tools/asteroid_hot_front.py gif ... split thruster): seen only for its last visible
  -- ticks, all falling at the same speed (the bigger seen from higher up), at its own size, not turning.
  -- It comes in angle degrees from straight down, from the upper left (its pictures, made straight down,
  -- all turned as much). It shows at grow of its size, see-through, and grows evenly to full size and
  -- solid over the first solid part of that, then stays that size. Over it its hot front and the glow
  -- under it (heat: from half to full as it comes down); behind it its fire, two pictures meeting at a
  -- seam the same for every look of a size: its own up to it, and past it a tail (tail_speed frames a
  -- tick) for each size (prototypes/asteroid_fall_pictures.lua). Its shadow, the rock's shape, lies slant
  -- (x, y) tiles a tile of height away, larger and fainter the higher it is (shadow_spread, shadow_fade).
  -- Its lights are as large as when it was drawn light_scale times its size (picture: the game's
  -- metallic asteroids', px, drawn at rock_scale as the game draws each size). Smoke: every smoke_every ticks, smoke_puffs puffs anywhere
  -- along its fire, dark (smoke_color, its alpha times how solid the rock is then: smoke_levels kinds),
  -- living smoke_life ticks and swelling smoke_grow times, under the fire.
  visible = { medium = 8 * 60, big = 11 * 60, huge = 16 * 60 },
  fall_speed = 1.5 / 60,        -- tiles of height a tick
  angle = 15,
  grow = 0.3,
  solid = 0.6,
  heat = 0.5,
  slant = { 0.8, 0.45 },
  shadow_spread = 0.6,
  shadow_fade = 0.4,
  light_scale = { medium = 3, big = 5, huge = 7 },
  picture = { medium = 230, big = 304, huge = 512 },
  rock_scale = { medium = 0.5, big = 0.6, huge = 0.75 },
  tail_speed = 0.2,
  smoke_every = 10,
  smoke_puffs = 2,
  smoke_life = 150,
  smoke_grow = 2.2,
  smoke_levels = 5,
  smoke_color = { 0.16, 0.15, 0.14, 0.5 },
  -- its sounds (tools/asteroid_fall_sound.py): the rocket launch's, lower and muffled, rising as it comes
  -- down (sound/asteroid-fall-<size>.ogg, as long as it is seen); as it lands
  -- (tools/asteroid_impact_sound.py; user, 2026-12-31) sound/asteroid-impact-<size>.ogg: the atomic bomb's,
  -- a heavy blow and the ground breaking, lower for larger ones
  sound_fall = "iosys-asteroid-fall-sound-",
  sound_impact = "iosys-asteroid-impact-",
  -- Where it lands (5단계 7): the whole screen whitened, as the atomic bomb's (big as the bomb's:
  -- strength 6, 1 s, full within 200 tiles, seen within 800), at the "impact screen flash" setting's
  -- strength ("normal": as here, "weak": weak times it, "none": none); and pieces of the rock flying
  -- out every way (S.ASTEROID_PIECE .. material, made by the script: count, their speed along the
  -- ground and upward in tiles a tick, scaled by the blast's size).
  screen_flash = {
    medium = { strength = 3, ticks = 45, full = 100, max = 400 },
    big = { strength = 6, ticks = 60, full = 200, max = 800 },
    huge = { strength = 8, ticks = 80, full = 300, max = 1000 },
  },
  screen_flash_weak = 0.25,
  pieces = { medium = 30, big = 50, huge = 80 },
  -- (forward of them, user 2026-12-10: thrown the way it was going, in a quarter turn round it, faster)
  pieces_forward = 2 / 3,
  piece_forward_speed = 1.3,
  piece_speed = { 0.08, 0.3 },
  piece_up = { 0.08, 0.2 },
  piece_files = { metallic = { 1, 2, 3, 4, 5, 6, 7, 8 }, carbonic = { 1, 2, 3, 4, 5, 6, 9 },
                  oxide = { 1, 2, 3, 4, 5, 6 }, promethium = { 1, 2, 3, 4, 5, 6 } },
  -- The reservoir a huge one leaves (scripts/reservoir.lua): a ragged circle of the planet's liquid
  -- (radius, +- rough), its edge shallower (edge, then mid tiles in), filled from the outside in over
  -- fill ticks, starting delay ticks after the impact. Second click: within confirm_ticks and
  -- confirm_distance tiles of the first.
  -- (big: a big one's, a quarter the area)
  reservoir = { radius = 50, rough = 3, edge = 2, mid = 6, delay = 60, fill = 6 * 60,
    big = { radius = 25, rough = 1.5, edge = 2, mid = 4, delay = 60, fill = 3 * 60 },
    -- (a medium one's, 2026-12-15: as wide as an atomic bomb's lava on Vulcanus)
    medium = { radius = 12, rough = 0.75, edge = 1.5, mid = 3, delay = 60, fill = 90 } },
  -- The planet of ice over a sea (user, 2026-12-30): any asteroid breaks the ice there into a reservoir, with
  -- no catalyst, and sinks, as it does in the sea. The catalyst goes only into one of kind there: its
  -- broken ice covers the sea, as wide as a reservoir, with ice to stand on, filled from the middle out in fill ticks.
  ice = { planet = "aquilo", kind = "oxide", tiles = { "ice-rough", "ice-rough", "ice-smooth" },
    fill = { medium = 15, big = 30, huge = 60 } },
  -- The crater on ground (scripts/crater.lua; its pictures: tools/impact_crater_export.py): its rim's radius
  -- in tiles, the pictures' pixels a tile and sizes, their own earth (0 .. 255) and how many times brighter
  -- they are than it. stay: ticks it lies on after its asteroid is gone, the last fade of them fading.
  -- heat: the light just after the fall, cooling over ticks. spawn: no reservoir within that many tiles
  -- of where a force of players starts (the map setting S.CRATER_SPAWN_GUARD).
  -- up: the picture lies this much of its rim's radius above the spot, so its floor -- seen from the south,
  -- drawn below -- is round the asteroid (tools/impact_crater_art.py cool).
  crater = { spawn = 32, up = 0.133,
    rim = { medium = 11, big = 22.5, huge = 31.5 },
    px = { medium = 32, big = 16, huge = 16 },
    picture = { medium = { 1456, 1244 }, big = { 1522, 1340 }, huge = { 2160, 1782 } },
    earth = { 88, 69, 50 }, bright = 1.7,
    stay = 10 * 3600, fade = 30 * 60, fade_every = 15,
    heat = { up = 0.07, ticks = 3600, every = 10, curve = 1.5, px = 8,
      picture = { medium = { 120, 96 }, big = { 246, 218 }, huge = { 322, 280 } },
      ground = { 1, 1, 1 },
      -- the asteroid's own light, slower (user, 2026-12-31): a picture for each look (graphics/entity/
      -- asteroid-heat, S.HELD_SPRITE .. look .. "-heat"), covering that much of its cold colours; one with
      -- none (another mod's): its own picture again in plain
      rock = { ticks = { medium = 5400, big = 7200, huge = 10800 }, curve = 1.2, cover = 0.5, plain = { 1, 0.46, 0.14 } } },
  },
  confirm_ticks = 5 * 60,
  confirm_distance = 5,
  -- The asteroid left in the ground where it lands (user, 2026-12-10 .. 11; prototypes/slinger_left.lua,
  -- scripts/slinger.lua SL.leave): the asteroid itself, as it looked falling, on its impact mark, in
  -- place of the rocks left before. Mined for what its chunk is crushed into (the crushing recipe
  -- giving the most kinds: the game's advanced one), as many chunks' worth as chunks (min, max: each
  -- thing drawn by itself, as the game's rocks); slowly by hand (mining_time: it is mostly shot away or
  -- taken apart by robots). health: the core of a rod or an asteroid breaks it, nothing of ours else
  -- (S.is_left: spared by their area damage and the C.H.E.L.I.O.S. beam; bolts spare every rock).
  -- A carbonic one takes pollution and spores away as a tree does (absorb: a minute for each ton of it,
  -- ten trees' worth; S.SLINGER.mass_of).
  left = {
    chunks = { medium = { 12, 18 }, big = { 24, 36 }, huge = { 80, 120 } },
    mining_time = { medium = 10, big = 30, huge = 90 },
    health = { medium = 2000, big = 6000, huge = 20000 },
    absorb = 0.6,
    stone = 10,                 -- (an asteroid with no chunk: this much stone for each)
    -- (its body: the tiles within this of where it lands say what it landed on -- U.ground_under)
    body = { medium = 1, big = 2, huge = 4.5 },
  },
  -- Melted by the C.H.E.L.I.O.S. beam into an ore patch (scripts/melt.lua; user, 2026-12-30): the photons it
  -- takes, the patch's width in tiles, its weight (S.SLINGER.mass_of) for each piece of ore, and the ore by
  -- what it is made of (one for each asteroid, with its chance; any other: other). Its picture shrinks by
  -- shrink and flattens by sink on the way.
  melt = {
    photons = { medium = 250, big = 1000, huge = 4000 },
    width = { medium = 9, big = 18, huge = 25 },
    per = 2,
    ores = { metallic = { { "iron-ore", 0.7 }, { "copper-ore", 0.3 } }, carbonic = { { "coal", 1 } }, oxide = { { "calcite", 1 } } },
    other = "stone",
    shrink = 0.55, sink = 0.25,
  },
  -- The grappler's look (5단계 1, tools/grappler_export.py): the collector's pictures in body grey, its
  -- plates (graphics/entity/grappler) in plate blue, the tungsten cover over them. Its status lamp
  -- (drawn by scripts/slinger.lua, the collector's lamp colours): ready to catch, holding, can't catch.
  look = {
    body = { 0.527, 0.527, 0.561 },
    plate = { 0.36, 0.4, 0.6 },
    lamp = { ready = { 0, 1, 0 }, holding = { 1, 0.5, 0 }, off = { 0.7, 0, 0 } },
  },
  -- its works (16 pictures) moving while its dock catches or lets go: pictures a tick
  work_speed = 0.5,
  -- Its arm (5단계 2, tools/grappler_arm_preview.py): the collector's hand, its top and links in tungsten
  -- colour, straight from root (tiles in front of its middle, under the body) to the hand; resting
  -- just out of its front (rest), holding on the asteroid's edge (its radius by size, + grip). Links
  -- every step tiles (the collector's 0.35, 4/3 larger), each its turn of the collector's gradient.
  arm = {
    color = { 0.66, 0.62, 0.72 },
    root = 1.6, rest = 2.4, grip = 0.15, step = 0.35 * 4 / 3,
    -- sort: how far (tiles) the arm's pictures are drawn from their targets, to order them among the
    -- asteroids on one layer (scripts/slinger.lua draw_arm; prototypes/slinger.lua their shifted pictures)
    sort = 16,
    radius = { medium = 1.6, big = 2.1, huge = 3.5 },
    gradient = { { 215, 212, 212 }, { 229, 227, 229 }, { 235, 235, 235 }, { 240, 240, 243 }, { 229, 245, 245 },
      { 253, 248, 253 }, { 201, 198, 203 }, { 204, 201, 202 }, { 216, 212, 218 }, { 223, 223, 224 }, { 227, 212, 235 },
      { 245, 245, 245 }, { 202, 197, 195 }, { 245, 245, 245 }, { 216, 223, 231 }, { 255, 245, 255 }, { 224, 219, 221 },
      { 224, 222, 249 }, { 219, 216, 224 }, { 231, 226, 238 }, { 223, 223, 224 }, { 255, 255, 255 } },
  },
  -- Catching (5단계 3, tools/grappler_catch_gif.py), ticks and tiles. The asteroid comes from the top of
  -- the screen, not turning (spin 0 since 2026-12-07: its picture has the light baked in), from far tiles
  -- ahead of the platform's front row (not of the dock's mouth: 2026-12-10), where the game's own
  -- asteroids come from (utility constant
  -- asteroid_spawning_offset's 72 ahead), fading in over its first fade_far tiles (asteroid_fading_range),
  -- at the speed the game's own come at there (user, 2026-12-07): speed a tick (their standard_speed, 1
  -- tile a second) and platform_k x the platform's speed ^ platform_pow, as it is when it comes (measured
  -- in the game, tools/slinger_probe.ps1 step 5: speed 1, 2, 4 -> 0.034, 0.054, 0.080 tiles a tick more).
  -- It comes on a slant (user, 2026-12-07): from up to spread tiles to either side, to where it is caught.
  -- (spread every far tiles it comes, at most spread_max: from further ahead of the front row, user 2026-12-10)
  -- A dock open at the top: caught side / 2 + contact tiles above the middle, up to as far to either side
  -- as leaves room tiles between its arm radius and the walls. Else along the top wall (its x toward
  -- an open side by side_x of the side), under the floor to rise_to tiles past the top edge of the dock's
  -- square, caught there. It is drawn under the floor tiles all the while, held too (user, 2026-12-07):
  -- seen over space, hidden where it passes under the platform's floor. The arms shoot out over reach, close over close, reel it
  -- in to the middle over pull (not overshooting the middle when it came fast); it stops turning over
  -- spin_stop.
  -- Its marks while it comes (user, 2026-12-07, tools/grappler_tow_preview.py 3): four corners round it
  -- (S.GRAPPLER_MARK: the square round its picture, from its outline, and mark_pad tiles; its corners are
  -- mark_seen of the mark picture, the rest room for the glow) and a dotted line (dash, gap tiles; width
  -- px) from the dock's middle, where it is to be held, to the corners, in mark_color, fading in with it,
  -- out over mark_fade from the grab (tools/grappler_tow_size_preview.py).
  -- tilt: each one tilted at random by up to this much either way (turns) when it comes, kept until it
  -- is let go (user, 2026-12-07: its light, baked in, stays about right; 4 quarter turns are baked)
  catch = { speed = 1 / 60, platform_k = 0.035, platform_pow = 0.6, far = 72, fade_far = 16, contact = 1, spin = 0,
    tilt = 20 / 360, sway = 40 * 60, -- (swaying within its tilt as it comes, a swing there and back in sway ticks;
    -- 8 s was too fast: user, 2026-12-07)
    reach = 48, close = 16, pull = 150, spin_stop = 48, spread = 8, spread_max = 32, room = 0.5,
    mark_color = { 0.43, 1, 0.59 }, mark_pad = 0.3, mark_seen = 1 - 2 * 12 / 128, mark_fade = 15,
    -- (user, 2026-12-07: at 60%, in the colour of its kind; another mod's kind in mark_color;
    -- tools/grappler_tow_size_preview.py colors)
    mark_alpha = 0.6,
    mark_kind = { metallic = { 1, 0.6, 0.4 }, carbonic = { 0.85, 0.85, 0.9 }, oxide = { 0.35, 0.85, 1 },
      promethium = { 1, 0.45, 0.75 } },
    dash = 0.35, gap = 0.35, width = 4,
    -- its sounds: the arms shooting out as they start, the grab as the hands have closed, the arms
    -- coming back retract_sound ticks after that
    retract_sound = 10,
    -- One not caught (its dock gone or too small, or no longer catching it before its arms shoot
    -- out; user, 2026-12-07): it goes on down the screen from where it is, from its speed faster and
    -- faster (as one coming at speed would go loose_far tiles over loose_ticks), fading over the last
    -- loose_fade; under the floor tiles. check: every this many ticks one coming in looks whether its
    -- dock still catches it.
    loose_ticks = 300, loose_far = 40, loose_fade = 60, check = 15,
    rise_to = 2, side_x = 0.45,
    -- The harpoons (user, 2026-12-07, tools/grappler_catch_gif.py harpoon + HARPOON_CURL=1): when it is fire
    -- tiles above the dock's middle (at once when it starts nearer) the arms come out over arm ticks to
    -- their hands' places, curling toward it, and shoot; the harpoons fly fly ticks; then it is reeled
    -- in: over ramp ticks up to fast times its speed, slowing over ramp again to its own speed as it
    -- is caught (less fast where there is less room; none at all -- straight in as before -- where
    -- there is no room). A hand's place: hand of the way from the dock's middle to where it is caught
    -- (hand_back for a grappler facing that way), spread of the grappler's place across that way to
    -- the side, gap tiles or more between hands, inset tiles inside the dock's square. The arm: a
    -- curve out of its front by up to curl tiles (half its length at most), bending to its hand.
    -- The line: two stretched pictures (wide dark, thin light; tiles wide), its tip a picture.
    -- Its sounds (user, 2026-12-07; for now): the shot as the harpoons leave, the hit as they land, the
    -- reel's piece (sound/harpoon-reel.ogg, 0.52 s) again every reel_every ticks until it is caught.
    harpoon = { fire = 32, arm = 60, fly = 30, ramp = 60, fast = 3, hand = 0.7, hand_back = 0.45, spread = 0.5,
      gap = 1.8, inset = 0.3, curl = 2.5, reel_every = 31,
      -- By its size (user, 2026-12-09): the larger reeled in less fast (fast_size, else fast), to its own
      -- reel's piece -- the same one made longer and a little lower (x 1.15, x 1.3: sound/harpoon-reel-big.ogg
      -- 0.60 s, -huge.ogg 0.68 s) -- again every that many ticks (reel_size: { sound, ticks }, else "reel"
      -- every reel_every).
      fast_size = { medium = 3, big = 2, huge = 1.5 },
      reel_size = { big = { "reel-big", 36 }, huge = { "reel-huge", 41 } },
      -- fan: how far round the asteroid's edge (turns) a harpoon lands from the point toward its hand,
      -- toward where that hand will hold it (the lines met in one point from afar; user, 2026-12-07)
      fan = 70 / 360,
      -- sink: how far (tiles) inside the asteroid's edge it lands (half its reach there at most): the tip
      -- stood off it, in the air where its outline is hollow (user, 2026-12-07)
      -- (0.1 since the tip is drawn under the asteroid: its front half hidden in it, its back half seen.)
      -- tail: how far (tiles) behind the tip's middle its line ends (its shaft's end; not over the rock)
      -- (-0.15, outside it, since the user's video 16-08-18: at 0.1 the tip was all under the rock -- its picture
      -- reaches some 0.2 tiles past the outline's nearer way -- with its line's end right at the edge.)
      -- (0.05 again since the harpoons have their own finer outline, 256 ways, and the outlines are no
      -- longer cut off toward the pictures' corners: the tip's middle at the rock's own edge.)
      sink = 0.05, tail = 0.3,
      -- wave: the line while it flies, in parts pieces: a ripple height tiles high (less on a line
      -- shorter than full tiles), waves of them along it, running out runs times, dying as it lands
      wave = { parts = 8, height = 0.35, full = 6, waves = 1.5, runs = 3, lap = 0.05 },
      -- (all but black, thinner; user, 2026-12-07: the lighter one of the same day was too white)
      line = { { width = 0.13, color = { 22 / 255, 23 / 255, 28 / 255 } }, { width = 0.045, color = { 72 / 255, 74 / 255, 84 / 255 } } } } },
  -- Letting go (5단계 5, tools/grappler_drop_gif.py): the hands open over open; then it sinks over sink,
  -- faster and faster, to small of its size and dark of its brightness, fading over its last part
  -- (from fade), not turning (spin: turns a second, a second; 0 since 2026-12-14 -- its light is baked
  -- in, and it turns neither as it is caught nor as it falls); the arms fold back from retract[1] to
  -- retract[2] after it goes. (sink: 180 until 2026-12-14, the user: smaller more slowly.) Heard: the
  -- grab as the hands open, the arms' as they start back -- there, and by who fired it from elsewhere.
  -- The catalyst (user, 2026-12-15): what one asteroid takes of what its dock is charged with, and how
  -- long it flows into it before it is let go (ticks). Charged by the dock (the same day: as the
  -- condensers' overgrown cheliophyll) -- whatever grappler's box it is put in (a box holds one stack:
  -- 10), the script takes it out and counts it for the dock, up to cap by the dock's size; then the
  -- boxes are shut. A medium one too (the same day): a small crater, no cliffs.
  catalyst = { need = { medium = 1, big = 2, huge = 10 }, flow = { medium = 120, big = 180, huge = 300 }, box = 10,
    cap = { medium = 5, big = 10, huge = 30 },
    color = { 0.35, 1, 0.3 }, dot_ticks = 40 },
  drop = { open = 15, sink = 480, small = 0.3, dark = 0.35, fade = 0.55, spin = 0,
    retract = { 24, 84 } }, -- (the arms coming back: the collector's sound as they start, user 2026-12-07)
}
-- A game without the quality mod (user, 2026-12-15): the one grappler there is reaches 16 tiles and
-- holds with 4 -- a huge asteroid's dock is 16 tiles wide, which a normal one's 10 never made
-- (medium 3 grapplers, big 4, huge 9). With the quality mod: as above.
do
  local active = mods or (script and script.active_mods)
  if active and not active["quality"] then
    S.SLINGER.reach = 16
    S.SLINGER.reach_level[0] = 16
    S.SLINGER.hold_level[0] = 4
  end
end
S.GRAPPLER_LAMP = "iosys-grappler-lamp-"          -- + direction name
S.GRAPPLER_LOWER = "iosys-grappler-"              -- + "bottom-" / "middle-" + direction name (not north)
S.GRAPPLER_COIL = "iosys-grappler-coil-"          -- + direction name: its coil's light in blue (one of a dock)
S.GRAPPLER_WORK = "iosys-grappler-work-"          -- + direction name: its works moving (catching, letting go)
S.GRAPPLER_SOUND = "iosys-grappler-sound-"        -- + "extend" / "grab" / "retract" (catching), "fire" / "hit" / "reel" ("reel-big", "reel-huge") (harpoons)
S.GRAPPLER_MARK = "iosys-grappler-mark"           -- the four corners round one coming in (a sprite)
S.GRAPPLER_ROPE = "iosys-grappler-rope"           -- a harpoon's line: a white tile-sized square, stretched and tinted
S.GRAPPLER_TIP = "iosys-grappler-harpoon-tip"     -- a harpoon's tip, pointing north; .. "-d" "-u" "-l" "-r": drawn arm.sort tiles that way from its target
S.GRAPPLER_ARM = "iosys-grappler-arm-"            -- + "hand" / "hand-top" (32 ways x 5 frames) / "link" (64 ways);
                                                  -- shifted by arm.sort: "hand-" / "hand-top-" + d u l r, "link-u"
S.ASTEROID_PIECE = "iosys-asteroid-piece-"         -- + material: a piece of the rock flying out where it lands
S.ASTEROID_FALL = "iosys-asteroid-fall-"          -- + "hot-" / "front-" .. look key, "tail-" .. size: the falling asteroid's pictures
S.ASTEROID_SMOKE = "iosys-asteroid-smoke-"        -- + size .. "-" .. strength: the smoke along its fire
S.ASTEROID_LEFT = "iosys-asteroid-left-"          -- + asteroid name: the asteroid left in the ground (S.SLINGER.left)
-- Whether an entity name is an asteroid left in the ground .
function S.is_left(name) return name:sub(1, #S.ASTEROID_LEFT) == S.ASTEROID_LEFT end
S.ASTEROID_MELT = S.ASTEROID_LEFT .. "melting-"   -- + asteroid name: the same, partly melted (no picture: scripts/melt.lua)
-- (the asteroid one left in the ground was)
function S.left_asteroid(name)
  if name:sub(1, #S.ASTEROID_MELT) == S.ASTEROID_MELT then return name:sub(#S.ASTEROID_MELT + 1) end
  return name:sub(#S.ASTEROID_LEFT + 1)
end
-- The shots: the size held, dropped. Their impact is the tungsten rod's for now (its effects and
-- sounds), wider and harder: medium x1.5, big x3 of its damage (user, 2026-12-06). Cliffs are left.
S.SLINGER_SHOTS = { medium = "iosys-slinger-medium", big = "iosys-slinger-large", huge = "iosys-slinger-huge" }
S.SLINGER_PIERCE = { medium = 0.5, big = 0.75, huge = 1 } -- (of a percentage resistance; user, 2026-12-07)
S.SLINGER_ORDER = { S.SLINGER_SHOTS.medium, S.SLINGER_SHOTS.big, S.SLINGER_SHOTS.huge }
do
  local t = S.AMMO["iosys-tungsten-impact-rod"]
  -- (damage: the core's impact, its explosion, the area's explosion. User, 2026-12-09: wide and even, not
  -- deep -- the rods are the deep ones; the medium one weaker than the tungsten rod, 30000 + 20000 / 1000)
  local function shot(size, core, outer, damage, flash)
    local a = {}
    for k, v in pairs(t) do a[k] = v end
    a.core_radius, a.outer_radius = core, outer
    a.core_damage, a.core_impact, a.edge_damage = damage[1], damage[2], damage[3]
    a.crack_ticks, a.spacing, a.spacings, a.fall_sprite, a.sound_legacy = nil, nil, nil, nil, nil
    a.fire_radius = core
    a.flash_radius = flash
    a.scatter = { count = 20, spread = 70 }
    a.streak_tint = { 1, 0.6, 0.3, 1 }
    a.glow_color = { 1, 0.55, 0.25 }
    a.sound_fall = nil            -- (no rod whoosh: it falls slowly, in fire -- its own, scripts/fx.lua)
    a.sound_impact = S.SLINGER.sound_impact .. size -- (2026-12-10: its own, for everyone, without the rod's echo)
    a.sound_echo = nil
    a.asteroid = size
    -- 5단계 7 (user, 2026-12-06): the tungsten rod's impact made as large as its blast (core / the rod's
    -- core) -- sparks, shockwave dust and its speed -- with its own effect (prototypes/effects.lua,
    -- shock_dust.lua; never the lighter version: it comes one at a time)
    local k = core / t.core_radius
    a.crater_scale, a.sparks_radius = nil, t.sparks_radius * k -- (its crater: S.SLINGER.crater)
    a.shock_speed, a.shock_dust = t.shock_speed * k, math.floor(t.shock_dust * k + 0.5)
    a.effect = "iosys-impact-slinger-" .. size
    return a
  end
  S.AMMO[S.SLINGER_SHOTS.medium] = shot("medium", 12, 24, { 6000, 4000, 3000 }, 30)
  S.AMMO[S.SLINGER_SHOTS.big] = shot("big", 25, 50, { 30000, 20000, 6000 }, 40)
  S.AMMO[S.SLINGER_SHOTS.huge] = shot("huge", 35, 70, { 120000, 80000, 12000 }, 50)
  S.AMMO[S.SLINGER_SHOTS.huge].reservoir = true
  -- Their damage (user, 2026-12-07, all for now): impact and explosion, not physical -- the core's
  -- large part impact, its small part and the area damage explosion; no research bonus; what they
  -- pierce of a percentage resistance by size (all of the flat).
  for size, name in pairs(S.SLINGER_SHOTS) do
    local a = S.AMMO[name]
    a.core_type, a.impact_type, a.edge_type = "impact", "explosion", "explosion"
    a.no_bonus = true
    a.pierce, a.pierce_flat = S.SLINGER_PIERCE[size], 1
  end
end
-- Each kind of asteroid its own (user, 2026-12-07; strike.variant, S.strike_ammo): carbonic -- the
-- core's small part fire, and fire out to 1.5 x its core (S.SLINGER_FIRE: flames by size). And each
-- as hard as it is heavy (user, 2026-12-10): its damage -- the core's two parts and the area's --
-- times its weight over its size's (S.SLINGER.mass_of / mass: metallic x1.7, promethium x1.5 as
-- before, carbonic x0.44 .. 0.45, oxide x0.35 .. 0.36); its radii, what it pierces and the rest by
-- its size as before. Other mods' kinds: the shot itself.
S.SLINGER_KINDS = { "metallic", "promethium", "carbonic", "oxide" }
S.SLINGER_VARIANTS = {}
do
  local fire_count = { medium = 80, big = 120, huge = 150 }
  for size, name in pairs(S.SLINGER_SHOTS) do
    local a = S.AMMO[name]
    local function copy()
      local c = {}
      for k, v in pairs(a) do c[k] = v end
      return c
    end
    local carbonic = copy()
    carbonic.impact_type = "fire"
    carbonic.fire_radius = math.floor(a.core_radius * 1.5)
    carbonic.fire_effect = "iosys-impact-fire-slinger-carbonic-" .. size
    carbonic.fire_flames = fire_count[size]
    local kinds = { carbonic = carbonic }
    for _, kind in ipairs(S.SLINGER_KINDS) do
      local own = S.SLINGER.mass_of[size .. "-" .. kind .. "-asteroid"]
      if own then
        local v = kinds[kind] or copy()
        local k = own / S.SLINGER.mass[size]
        v.core_damage, v.core_impact, v.edge_damage = a.core_damage * k, a.core_impact * k, a.edge_damage * k
        kinds[kind] = v
      end
    end
    S.SLINGER_VARIANTS[name] = kinds
  end
end
-- What an asteroid held weighs: its own (S.SLINGER.mass_of), or its size's.
function S.asteroid_mass(name, size) return S.SLINGER.mass_of[name] or S.SLINGER.mass[size] end
-- The size of an asteroid (by its collision radius), or nil when it is too small or too large.
function S.asteroid_size(radius)
  if not radius or radius < 0.75 then return nil end
  for _, size in ipairs(S.SLINGER.sizes) do
    if radius < S.SLINGER.radius[size] then return size end
  end
  return nil
end

------------------------------------------------------------------------------------------------
-- Impact rod induced acceleration (2.2.0; docs/field-acceleration.md): the induction field of the
-- thunderstrike inductor cores in the same orbit accelerates one rod a player drops with a single
-- shot of the designator (its button on the HUD; off again once it has fired). It takes a fixed
-- charge out of those cores, the fullest first, and is not fired without it. The rod falls in half
-- the time and does twice the damage over twice the radius, pierces half as much again, and
-- electricity runs out along its shockwave. Carbon steel goes with the thunderstrike, tungsten with
-- the red sprite (and needs its research).
--   iosys-fall-trajectory-anomaly: completes when thunderstrikes have landed ANOMALY_COUNT times
--     where a rod still falling will land; each counts as one hidden item made (S.ROD_DEFLECTED).
--   iosys-impact-rod-induced-acceleration: the science pack research that unlocks it.
------------------------------------------------------------------------------------------------
S.TECH_ANOMALY = "iosys-fall-trajectory-anomaly"
S.TECH_ACCEL = "iosys-impact-rod-induced-acceleration"
S.ROD_DEFLECTED = "iosys-rod-fall-deflected"
S.ANOMALY_COUNT = 3
S.ANOMALY_MARGIN = 0.5 -- tiles: where the rod lands counts as a spot this far around its point
S.ACCEL = {
  flight = 0.5,       -- times the fall
  damage = 2,         -- times the damage (core, impact and area)
  radius = 2,         -- times the radii (core and area), and with them the crater, fire, flash and shockwave
  pierce = 1.5,       -- times what it pierces (of the percentage and of the flat reduction; all of it at the most)
  fall_ticks = 12,    -- ticks of visible fall (18 for a rod not accelerated: half as fast again)
  whistle = 19,       -- ticks its faster whoosh lasts (S.ROD_WHISTLE / 1.5)
  band = 1.2,         -- the shockwave's dust goes on to this many times the radius: electric damage only out there
  arc = 6,            -- tiles a strand from the wave to an enemy is long
  arc_ticks = 24,     -- ticks a strand shows
  arc_scale = 2,      -- times as thick as the thunderstrike's bounce (prototypes/effects.lua)
  wave_volume = 0.3,  -- the crackle of its shockwave, once a rod (its blast and echo are at full volume)
  crack_mult = 8,     -- the beams take this many times as much on the ore it cracked (S.CHELIOS.crack_mult otherwise)
  crack_time = 2,     -- times as long as the rod's crack_ticks
  dust = 1.5,         -- times as dense a shockwave ring (its dust is radius x dust times the rod's; user, 2026-12-05)
  -- What is left of the field over the crater on land, a while after it lands (FX.accel_residual; user,
  -- 2026-12-05: sample 3, tools/field-acceleration/residual_sample.py): a glow in its colour that cools,
  -- and short strands here and there, fewer and shorter as it goes. Only near someone who sees it.
  residual = {
    delay = 18,       -- ticks after it lands (the flash first)
    ticks = 180,      -- how long
    area = 1.5,       -- the strands within this much of its core radius, the glow as wide again (0.6 first; user: wider)
    rate = 48,        -- strands a second at first, falling (as the sample) to (4 times the sample's: as dense over
    rate_end = 2,     -- at the end                                             the wider ground)
    long = { 3, 7 },  -- tiles a strand is long for the tungsten rod (its core radius 20), a smaller rod's as much smaller
    strand_ticks = 12,
    -- the glow: one light, dimmed every so many ticks as the sample's (1 - t)^curve (3 layers that ended one
    -- after another went out in steps; 12 fainter ones showed rings, too faint for the screen's colours to
    -- fade smoothly; user, 2026-12-05). Full for its delay, then cooling for its ticks; 0.6 times as bright.
    glow = { bright = 0.28, curve = 1.6, ticks = 198, every = 3 },
  },
  rods = {
    ["iosys-tungsten-impact-rod"] = {
      item = "iosys-accelerated-tungsten-impact-rod", -- display-only ammo item (tooltip, bonus window, the HUD's icon)
      energy = 8e9,   -- J taken out of the cores
      kind = "red",   -- the lightning it goes with (its colour, and the red sprite's piercing of electric resistance)
      tech = "iosys-red-sprite", -- (S.TECH_RED) needed for it
      -- electric damage: in the core at once; in the area with the shockwave, falling to a quarter at
      -- the edge as the physical damage; in the band beyond it, where only the dust goes
      electric = { core = 10000, edge = 1000, band = 1000 },
      arcs = 10,      -- strands drawn each time the wave goes by a ring (the damage is dealt to everything)
      sound_rail = "iosys-rod-rail-tungsten", -- heard with its blast (prototypes/effects.lua)
      streak_tint = { 1, 0.3, 0.35, 1 }, glow_color = { 1, 0.25, 0.3 },
    },
    ["iosys-carbon-steel-impact-rod"] = {
      item = "iosys-accelerated-carbon-steel-impact-rod",
      energy = 4e9,
      kind = "blue",
      electric = { core = 2500, edge = 300, band = 500 },
      arcs = 5,
      sound_rail = "iosys-rod-rail-carbon-steel",
      streak_tint = { 0.45, 0.7, 1, 1 }, glow_color = { 0.35, 0.65, 1 },
    },
  },
}

-- A rod's numbers when it is accelerated: its S.AMMO entry with the radii, damage and piercing
-- raised and its own effects (their names end in "-accel"), made once. accel: its S.ACCEL.rods entry.
local accel_cache = {}
function S.accel_ammo(name)
  local c = accel_cache[name]
  if c then return c end
  local a, x, A = S.AMMO[name], S.ACCEL.rods[name], S.ACCEL
  if not (a and x) then return nil end
  c = {}
  for k, v in pairs(a) do c[k] = v end
  c.accel = x
  c.core_radius, c.outer_radius = a.core_radius * A.radius, a.outer_radius * A.radius
  c.band_radius = c.outer_radius * A.band
  c.core_damage, c.core_impact, c.edge_damage = a.core_damage * A.damage, (a.core_impact or 0) * A.damage, a.edge_damage * A.damage
  c.pierce, c.pierce_flat = math.min(1, a.pierce * A.pierce), math.min(1, a.pierce_flat * A.pierce)
  c.fire_radius = a.fire_radius * A.radius
  c.crater_scale, c.sparks_radius = a.crater_scale * A.radius, a.sparks_radius * A.radius
  c.flash_radius = (a.flash_radius or 8) * A.radius
  -- (the wave takes as long to reach twice the radius; on twice the ring twice the dust, and A.dust times that)
  c.shock_speed, c.shock_dust = a.shock_speed * A.radius, math.floor(a.shock_dust * A.radius * A.dust + 0.5)
  c.scatter = { count = a.scatter.count * 2, spread = a.scatter.spread, names = a.scatter.names }
  c.effect, c.fire_effect, c.splash = a.effect .. "-accel", a.fire_effect .. "-accel", a.splash .. "-accel"
  c.fall_sprite, c.sound_fall = a.fall_sprite .. "-accel", a.sound_fall .. "-accel"
  c.sound_impact, c.sound_rail = a.sound_impact .. "-accel", x.sound_rail
  c.streak_tint, c.glow_color = x.streak_tint, x.glow_color
  accel_cache[name] = c
  return c
end

-- The numbers of a rod on its way down (a strike, or a ring of its shockwave): accelerated or not.
-- (an asteroid of the Asteroid Slinger: its kind's, s.variant)
function S.strike_ammo(s)
  if s.variant then
    local v = S.SLINGER_VARIANTS[s.ammo]
    v = v and v[s.variant]
    if v then return v end
  end
  return s.accel and S.accel_ammo(s.ammo) or S.AMMO[s.ammo]
end

-- The electric part of an accelerated rod's hit at distance d from where it lands (a = S.accel_ammo;
-- nil where there is none), see S.rod_parts. mult: the rod's quality and the electric weapons research.
function S.accel_electric(a, d, mult)
  local e = a.accel.electric
  local amount
  if d <= a.core_radius then amount = e.core
  elseif d <= a.outer_radius then
    amount = e.edge * (1 - 0.75 * (d - a.core_radius) / (a.outer_radius - a.core_radius))
  elseif d <= a.band_radius then amount = e.band
  else return nil end
  return { type = "electric", amount = amount * (mult or 1), pierce = a.accel.kind == "red" and S.RED.pierce or nil }
end

-- Thunderstrike inductor
S.THUNDER = {
  -- Coils link to the core inside a square around it, counted in tiles from the core's edge
  -- (like a beacon). A coil links when its whole body is inside the square and it keeps at
  -- least min_gap tiles from the core.
  core_half = 3, coil_half = 2,                      -- half sizes in tiles (core 6x6, coil 4x4)
  base_range = 10, range_per_quality_level = 2,      -- 10, 12, 14, 16, ... legendary (level 5) = 20
  min_gap = 1,
  -- most coils per quality level: 12, 17, 22, 26, ... legendary (level 5) = 36
  base_coils = 12, coils_per_quality_level = 4.8,    -- rounded to the nearest whole coil
  -- bolts each coil adds, by the coil's quality level (normal core with normal coils: 36,
  -- legendary core with legendary coils: 180)
  base_bolts = 0, coil_bolts = { [0] = 3, 3, 4, 4, [5] = 5 },
  base_damage = 300, damage_per_coil = 10,
  -- J per bolt: the core's base plus what each coil adds, by the coil's quality level
  -- (normal core with normal coils: 120 MJ, one bolt every 2.5 s at 48 MW)
  base_energy = 75e6, coil_energy = { [0] = 3.75e6, 3.5e6, 3.25e6, 3e6, [5] = 2.5e6 },
  base_rate = 30e6, rate_per_coil = 1.5e6,            -- W; each coil's rate is multiplied by its own quality multiplier
  bolt_radius = 5,
  spacing = 6,
  spacings = { low = 8, normal = 6, high = 4 },
  strike_delay = 180,    -- ticks from firing to the first bolt
  salvo_spread = 300,    -- longest time an area salvo is spread over, in ticks
  salvo_step = 5,        -- ticks between bolts in a salvo, until salvo_spread is reached
  source_height = 60,     -- longest start height of a bolt (it is created this far north of the target)
  min_source_height = 3,  -- shortest start height
  -- The game does not draw a bolt whose start point (the cloud) is too far outside the screen.
  -- 25 tiles above the top edge was tested to always show, so the cloud is kept within that.
  view_margin = 25,
  -- One bolt prototype per start height ("iosys-thunderstrike-bolt-<h>"); the script picks the
  -- highest one that will still be drawn. The plain S.BOLT is the tallest.
  bolt_heights = { 3, 5, 8, 12, 16, 20, 25, 30, 40, 50, 60 },
  sound_range = 160,     -- tiles from the viewed position within which strike sounds are heard
  charge_interval = 10,  -- ticks between updates of a core's charging numbers (the charge itself moves every tick)
  -- W, the most a normal core charges with; a core of a quality, this times its quality multiplier
  -- (legendary 187.5 MW). Each quality covers its most coils, all legendary (normal 75 MW, legendary
  -- core with 36 legendary coils 165 MW). The core's input limit is that of the best quality for every
  -- core (prototypes/entities.lua: the game does not multiply a turret's input by its quality).
  max_input = 75e6,
  -- Bounce to nearby enemies after a bolt lands (after its research), like a tesla turret:
  -- up to chain_targets enemies, each bounce may fork in two (chance by core quality level).
  chain_targets = 6,
  chain_range = 8,        -- tiles per bounce
  chain_first = 0.5,      -- first bounce deals this part of the bolt damage
  chain_falloff = 0.5,    -- each later bounce deals this part of the one before
  chain_fork = { [0] = 0.05, 0.10, 0.15, 0.20, 0.25, 0.30 },  -- by quality level (tesla turret)
  ash_burning = 0.3,      -- Nauvis trees hit by a bolt turn into ashland trees; this part of them burning
  chain_beam_ticks = 20,
  -- Impact fire (setting "iosys-strike-fire")
  fire_lifetimes = { 240, 540, 900 },  -- ticks; one picked at random
  fire_chance = 0.5,      -- area salvos; single shots always burn
  fire_scatter = 3,       -- tiles from the impact point
}

-- Red sprite (after its research): stronger and wider, more bounces, twice the power per bolt.
-- pierce: the share of a target's percentage resistance to electric damage it goes through, also
-- of one that takes none at all (Rampant's nests and worms by its default setting) -- 19.89 %:
-- red sprites were first photographed in 1989.
S.RED = { damage = 1.5, radius = 1.5, energy = 2, chain_targets = 10, chain_range = 12, pierce = 0.1989 }

-- The parts of a bolt's hit (see U.through): electric, a red sprite's with its piercing.
function S.bolt_parts(amount, red)
  return { { type = "electric", amount = amount, pierce = red and S.RED.pierce or nil } }
end
-- A thunderstrike taken by a lightning collector gives this part of a Fulgora lightning bolt's
-- energy (times the collector's efficiency).
S.TAKEN_ENERGY = { blue = 0.25, red = 0.5 }

-- Bounce fork chance for a core quality level.
function S.fork_chance(level)
  local t = S.THUNDER.chain_fork
  level = math.max(0, math.floor(level or 0))
  return t[math.min(level, #t)]
end

-- Coil link range (tiles from the core's edge) and most coils, by quality level.
function S.coil_range(level)
  return S.THUNDER.base_range + S.THUNDER.range_per_quality_level * (level or 0)
end

function S.max_coils(level)
  return math.floor(S.THUNDER.base_coils + S.THUNDER.coils_per_quality_level * (level or 0) + 0.5)
end

-- A value from a table by quality level; a level not in the table (other mods' qualities) takes the
-- nearest level below it, and levels above the table take its highest entry.
local function by_level(t, level)
  level = math.max(0, math.floor(level or 0))
  for l = level, 0, -1 do
    if t[l] then return t[l] end
  end
  return t[0]
end
-- The fall of a rod from a bombarder of this quality level, in ticks (S.KINETIC.flight_seconds).
function S.rod_flight(level) return by_level(S.KINETIC.flight_seconds, level) * 60 end
-- Bolts a coil of this quality level adds to its core.
function S.coil_bolts(level) return by_level(S.THUNDER.coil_bolts, level) end
-- Energy per bolt (J) a coil of this quality level adds to its core.
function S.coil_energy(level) return by_level(S.THUNDER.coil_energy, level) end
-- Photon cannons a platform may have with a condenser of this quality level.
function S.max_cannons(level) return by_level(S.CHELIOS.max_cannons, level) end

------------------------------------------------------------------------------------------------
-- C.H.E.L.I.O.S. (orbital photonic weapons; docs/sunlight-plan.md). Step 1: test buildings.
--   condenser = the photon condenser: an assembling machine whose fixed recipe turns gathered light
--     (a hidden fluid the script puts in a box with no pipe) and water into superfluid photons; its
--     photon box is its store, open both ways to pipes. A living light-harvesting complex inside
--     needs water: without it the complex dries and dies (its activity goes down to 0).
--   cannon = the photon cannon: a fluid turret (the flamethrower turret's kind) that never aims by
--     itself; photons come in by pipe, the script takes out what a beam uses. A fluid turret has no
--     power of its own: a hidden consumer on it draws the beam's power.
------------------------------------------------------------------------------------------------
S.CONDENSER = "iosys-chelios-photon-condenser"
S.INF_CONDENSER = "iosys-infinite-photon-condenser" -- test: always full, no water or power, never dies
S.CANNON = "iosys-chelios-photon-cannon"
S.CANNON_GLOW = "iosys-chelios-cannon-glow" -- its light (an animation the script draws)
S.CANNON_BODY = "iosys-chelios-cannon-body" -- its moving body (drawn by the script while it has power)
S.CANNON_COVER = "iosys-chelios-cannon-cover" -- its south cover, drawn by the script over that body
S.CONDENSER_HUM = "iosys-condenser-hum"     -- hidden beam: the condenser's fusion sound while condensing
S.CONDENSER_GROW = "iosys-condenser-grow"   -- hidden beam: the biochamber's sound while its cheliophyll recovers and it condenses
S.CONDENSER_REACTOR = "iosys-condenser-reactor" -- hidden beam: the condenser's reactor sound while it lives
S.CANNON_POWER = "iosys-chelios-cannon-power" -- hidden consumer on a cannon: its power draw
S.PHOTONS = "iosys-superfluid-photons"
S.LIGHT = "iosys-gathered-light"          -- hidden fluid: light the artificial leaves gathered
S.CONDENSE_RECIPE = "iosys-photon-condensing"
S.SIGNAL_ACTIVITY = "iosys-complex-activity" -- circuit signal: the complex's activity, 0-100
function S.is_condenser(name) return name == S.CONDENSER or name == S.INF_CONDENSER end
-- Step 5 (real production): research, cheliophyll, and the condenser's body.
S.TECH_CHELIOS = "iosys-orbital-photonic-weapons"
S.INERT_CHELIOPHYLL = "iosys-inert-cheliophyll" -- stabilized cheliophyll: made in a biochamber; woken by lightning
S.CHELIOPHYLL = "iosys-cheliophyll"            -- unstable cheliophyll (spoils): the body burns it as its fuel
S.INERT_RECIPE = "iosys-inert-cheliophyll"     -- cheliophyll extraction: now and then one stabilized
S.INERT_CHANCE = 0.05
S.CULTIVATION_RECIPE = "iosys-inert-cheliophyll-cultivation" -- one stabilized grows into many
-- Cheliophyll overgrowth (2.2.0): overgrown cheliophyll (made on Gleba only, spoils fast) fed to a
-- working condenser raises its cheliophyll's activity past 100 % (S.CHELIOS.over_*), which drinks far
-- more water. It goes in by inserter, through a hidden box laid over the condenser (the feeder).
S.TECH_OVERGROWTH = "iosys-cheliophyll-overgrowth"
S.OVERGROWN = "iosys-overgrown-cheliophyll"    -- the item, and its recipe
S.FEEDER = "iosys-condenser-feeder"            -- hidden container over the condenser: takes the overgrown cheliophyll
-- The body: the condenser with all its machinery but no cheliophyll, and its construction site (an assembler with
-- a fixed recipe that takes the cheliophyll and water). A dead condenser becomes one again; a mined
-- condenser's item spoils into one. The replacing site: a condenser whose body is being swapped for
-- one of the next quality (scripts/condenser_site.lua).
S.BODY = "iosys-chelios-photon-condenser-body"
S.BODY_REPLACE = "iosys-chelios-photon-condenser-replacing"
function S.is_condenser_site(name) return name == S.BODY or name == S.BODY_REPLACE end
S.BODY_CFG = {
  category = "iosys-condenser-site",
  done = "iosys-condenser-step-done", -- hidden item the site's recipe makes: the script takes it as "done"
  implant = "iosys-cheliophyll-implantation", -- the body's fixed recipe
  implant_seconds = 60,
  implant_cheliophyll = 10000, -- burned as the body's fuel (any quality: quality adds no fuel value)
  implant_water = 1000,
  pass_box = 1000,       -- the boxes of a body or a replacing site that only let water or photons by (to linked condensers)
  -- the body draws this much less than burning all of it in implant_seconds would take, so what it
  -- holds ahead for the next tick does not leave it one short at the end
  implant_margin = 1.005,
  fuel_category = "iosys-cheliophyll", -- only the body burns it
  fuel_value = 600e3,      -- J in one unstable cheliophyll (the body draws implant_cheliophyll of them in implant_seconds)
  fuel_slots = 10,         -- room for all of it at once
  replace = "iosys-condenser-body-replacement", -- the replacing site's recipe (set by the script)
  replace_seconds = 30,
  usage = 1e6,             -- W the replacing site draws while it works
  spoil_ticks = 30 * 3600, -- a mined condenser's item (into a body of its quality)
  cheliophyll_spoil_ticks = 15 * 3600, -- unstable cheliophyll (into spoilage)
  -- overgrown cheliophyll: one is worth 100 unstable ones as the body's fuel (100 of them make a condenser)
  overgrown_spoil_ticks = 10 * 3600,
  overgrown_fuel_value = 60e6,
}
-- Lightning wakes stabilized cheliophyll in chests near where it strikes, bound with carbon fiber in
-- the same chest (scripts/condenser_site.lua).
S.WAKE = {
  effect_id = "iosys-lightning-wake", -- script effect added to every lightning's strike
  radius = 3,              -- tiles from where it strikes
  amount = 1000,           -- stabilized cheliophyll woken in each chest at the most ...
  spread = 0.1,            -- ... give or take this part (at random)
  -- what binds them, used in this order (any quality, lowest first), and how many one binds
  binders = { { name = "carbon", per = 20 }, { name = "carbon-fiber", per = 100 } },
  -- an accumulator destroyed wakes them too, within radius of its sides: by the charge it held (a full
  -- normal one, 5 MJ, as many as a lightning)
  per_joule = 1000 / 5e6,
}
S.CHELIOS = {
  storage = 10000,         -- photons the condenser holds (its photon box)
  max_rate = 100,          -- photons per second the cannons of a platform may use at most (normal condenser)
  usage = 5e6,             -- W the condenser draws all the time (keeping the photons in)
  outage_loss = 0.01,      -- part of the condenser's photons scattered per second without power
  tank_loss = 0.01,        -- part of a storage tank's photons scattered per second
  idle_water = 0.1,        -- water per second the complex takes while nothing is made
  -- (large: the script takes the water of an overgrown complex out of it once a second, up to 3240)
  water_box = 4000,
  dry_seconds = 600,       -- seconds without water until the complex dies (and as long to recover)
  -- Overgrowth: each overgrown cheliophyll fed to the condenser adds over_step to its activity (below
  -- 100 % as well), up to over_max. Its water goes by the activity to the power of over_water (all of
  -- it: at 300 % 81 times that at 100 %), for the photons it can make (S.condense_cap); what the recipe
  -- does not take, the script does. When the script gets less than that, what is above 100 % goes down
  -- by 100 % in over_dry_seconds (down to 100 %, where it is as before).
  over_max = 3,
  over_step = 0.01,
  over_water = 4,
  over_dry_seconds = 60,
  over_grace = 120,        -- ticks after a condenser is recorded (built, its body replaced) before that begins
  -- A cannon's power does not go by its photons (the thunderstrike inductor is the weapon that runs
  -- on power): a little all the time, twice that while it fires; without any stored it does not fire.
  cannon_standby = 100e3,  -- W a cannon draws all the time
  cannon_firing = 200e3,   -- W while a beam takes photons from it
  cannon_buffer = 5,       -- seconds of that a cannon stores
  cannon_input = 400e3,    -- W a cannon charges with at the most
  -- Beam strength a cannon makes of one photon, by its quality level (a beam takes fewer photons
  -- from better cannons; its strength and damage stay those its condenser gives).
  cannon_efficiency = { [0] = 1, [1] = 1.1, [2] = 1.2, [3] = 1.3, [5] = 1.5 },
  cannon_box = 100,        -- photons in a cannon's pipe box, and as many in its turret buffer
  -- A box with no pipe holds 4 times its recipe amount whatever volume is given.
  -- (20 a craft: a legendary condenser over Vulcanus at 300 % activity makes 900 a second)
  condense_batch = 20,     -- light per craft (and photons made)
  condense_water = 2,      -- water per craft (a tenth of a photon's worth)
  condense_ticks = 1,      -- one craft: up to 1200 photons per second (S.condense_cap)
  max_cannons = { [0] = 3, [1] = 3, [2] = 4, [3] = 4, [5] = 5 }, -- by the condenser's quality level
  -- Linked condensers (scripts/link.lua): each living condenser exactly beside another adds this part
  -- of its own beam strength for each such neighbour; a platform may have as many cannons as its
  -- beam's strength takes (cannon_rate each), and no fewer than max_cannons of its condensers together.
  link_bonus = 0.25,
  condenser_half = 3.5,
  cannon_half = 2.5,
  interval = 60,           -- ticks between condenser updates
  -- Artificial leaves: solar panels joined to the condenser side by side (an edge touching it or a
  -- leaf joined to it; corners do not join) send it light instead of power, through the platform (no
  -- pipe), all of them. The condenser condenses the light of leaves of this much power at the most
  -- (MW, as panels on the ground; times its quality's multiplier, quality_mult).
  leaf_cap = 10,
  -- Panels whose leaves count as this many times their power (the cap stays): a bonus line in their tooltip.
  leaf_bonus = { ["bio-solar-panel"] = 2 }, -- Apia's living panel
  survey_delay = 30,       -- ticks after a panel is built or removed before the leaves are looked at again
  gather_ticks = 4,        -- light is put in the condenser's light box this often (it holds 80)
  swaps_per_tick = 8,      -- panels turned into leaves (or back) each tick
  -- Photons a second = the leaves' power in that orbit (MW) x efficiency x activity; efficiency =
  -- the orbit's sunlight / Nauvis's when it is stronger, else 1.
  fx_sight = 90,           -- effects are made only within this many tiles of what a player looks at
  sparkle_every = 3,       -- s: each leaf twinkles in sunlight about once in this time
  sparkles_max = 200,      -- twinkles a second at most for one condenser's leaves
  intake_every = 6,        -- ticks between the lights drawn into a condensing condenser (about 9 a second)
  intake_life = 32,        -- ticks such a light takes from the floor around it into it
  -- The condenser's store (storage) and its beam's strength (max_rate) by its quality level. Its
  -- photon box is as large as the largest store (photon_box); the script keeps it at its own.
  quality_mult = { [0] = 1, [1] = 1.3, [2] = 1.6, [3] = 1.9, [5] = 2.5 },
  photon_box = 25000,
  -- The beam (scripts/beam.lua): held down with the designator's left button, it comes down where
  -- the cursor is and follows it.
  beam_prepare = 45,       -- ticks from the press until it comes down (the aim circle brightens)
  beam_speed = 12,         -- tiles a second it follows the cursor at the most
  beam_pulse = 10,         -- ticks between its hits (the damage of those ticks at once)
  beam_width = 10,         -- tiles of a beam's width for each cannon put into it (its damage radius is half)
  beam_squash = 0.5,       -- what it hits is an oval as wide as it and this much as tall (north to south), as
                           -- its foot looks from the game's angle (scripts/beam_look.lua draws it so)
  -- A player puts as many cannons into one beam as they choose (the density keys; up to all there
  -- are). Up to beam_wide_max of them make it wider; a beam takes as many times the photons as it is
  -- wide in cannons (and its condenser gives that many times its strength), its damage staying that
  -- of the cannons in it.
  beam_merge_first = 1,    -- cannons in one beam until the player chooses
  beam_wide_max = 5,       -- cannons a beam grows wider with
  beam_wide_cost = 1,      -- photons more for each cannon it is wider by, in times those of its cannons
                           -- (1: as many times as it is wide)
  beam_max_ticks = 3600,   -- longest it fires at once (a safety: it stops when the photons run out)
  -- Right drag (sweep: the beams comb the area once) and shift + right drag (hunt: the enemies in it
  -- then); both go on by themselves as orders of the player (scripts/beam.lua).
  task_max_ticks = 18000,  -- longest a sweep or a hunt fires
  task_max_side = 512,     -- tiles a side of the area at the most
  hunt_seconds = 3,        -- a hunt puts as many cannons on an enemy as kill it in this time
  hunt_jump = 30,          -- tiles to its next enemy beyond which a hunt's beam goes out and comes down
                           -- there (nearer, it goes there lit)
  hunt_every = 60,         -- ticks between looking again at who hunts whom (after a kill, or when two
                           -- beams come near enough for their columns to overlap)
  beam_column = 120,       -- tiles a beam's column stands above its foot (scripts/beam_look.lua HEIGHT)
  beam_reanchor = 100,     -- tiles from where the drag began before it begins again at the cursor
                           -- (the game pays for the drag's whole rectangle every tick, for each mod)
  beam_light_every = 30,   -- ticks between lighting the chunks around the beam (L.U.M.E.N.) or
                           -- charting its own ground (without it)
  photon_damage = 30,      -- damage of one photon (laser)
  -- A demolisher is hit by the part of its body under the beam: each of its segments in the beam's
  -- oval takes this share of the hit (1 / body_full of its segments: 42 for the game's), so a wider
  -- beam that covers more of it does more, the whole hit once body_full of it is under the beam
  -- (U.area_damage counts them, BM.worm_cover for the hunts' sums).
  body_full = 0.2,
  -- Part of a resistance to laser the beam goes through: 7.40 % at first (SOL 740), and
  -- more the longer the beam stays on the same enemy -- what it is heated for, in seconds, squared:
  -- pierce = beam_pierce x (1 + (seconds / heat_double) ^ 2), up to all of it (100 %, after about
  -- 10.6 s: heat_max, worked out below). Out of the beam an enemy cools heat_cool times as fast as
  -- it heats. So a beam kills a demolisher only when its photons' damage is more than that heals
  -- (a second: 2400 small, 7800 medium, 24000 big; a normal condenser's beam does 3000, of which a
  -- demolisher takes the part of its body under it).
  beam_pierce = 0.074,
  heat_double = 3,         -- seconds under the beam after which twice as much is pierced
  heat_cool = 5,           -- seconds of heat lost for each second out of the beam
  stall_seconds = 5,       -- seconds a demolisher all pierced keeps its health under a player's enemy
                           -- selection strike before the player is told it heals faster (scripts/beam.lua)
  -- A cannon turns up to this many photons a second into its beam (by a normal cannon's count: a
  -- better one takes fewer for the same, cannon_efficiency); a platform's beam is as strong as its
  -- cannons make it, up to its condenser's strength (max_rate by its quality).
  cannon_rate = 50,
  -- Evaporation (scripts/evaporate.lua): a beam fired by hand takes away the amount of the resources
  -- under it by the photons it takes (its strength times its width in cannons: a wider beam loses nothing).
  evap_ore = 250,          -- amount a photon takes from solid resources in all when the beam's oval is
                           -- full of them (spread over the oval: a field of 1M = 4000 photons)
  evap_fluid = 30,         -- amount a photon takes from each resource giving a fluid (an oil well of
                           -- 100 % = 300000 = 10000 photons)
  -- Cracked ore: a rod a player dropped with the ore cracking on (the designator HUD; after the
  -- evaporation research) cracks the ore under its core deep down for a while (crack_ticks of the
  -- rod, S.AMMO), and the beams of its force evaporate it crack_mult times as fast there.
  crack_mult = 4,
  -- the edge of the cracks (seen while holding the designator): a dark line crack_line pixels wide with
  -- a light edge crack_edge pixels wide on each side
  crack_color = { 0, 0, 0, 0.85 },
  crack_edge_color = { 0.6, 0.6, 0.6, 0.6 },
  crack_line = 5,
  crack_edge = 1,
  evap_speed = 3,          -- tiles a second a sweep goes over resources (to and fro until they are gone)
  evap_look_every = 60,    -- ticks between looking at what is left of them
  -- L.U.M.E.N.'s automatic strikes with the beam (scripts/beam_auto.lua): a hunt no player ordered,
  -- of the enemies the automatic strikes know of, looked at again every second.
  auto_targets = 30,       -- enemies it holds at a time at the most
  auto_tries = 60,         -- entries of the roll of static enemies looked through for more, each second
  -- Photons it leaves: it rests below this part of what the condensers over the planet hold
  -- (chosen for each planet), and goes on when that much and auto_resume more is there again.
  auto_reserve = 0.1,      -- until something is chosen (the same as the rods and bolts: S.AUTO_RESERVE)
  auto_reserve_step = 5,   -- the slider's step, in percent (0..100)
  auto_resume = 0.1,
  auto_backoff = 600,      -- ticks it waits after its beams went out for want of power or photons in the cannons
  -- A demolisher is hunted only when the photons there are (less those left) take it all the way:
  -- what that takes is worked out second by second with all the cannons in one beam on it.
  auto_worm_seconds = 60,  -- one that takes longer is left alone
  auto_mark = 120,         -- ticks an enemy a hunt's beam is on stays marked for the other weapons' automatic
                           -- strikes to leave alone (marked again every second while the beam is on it)
}

-- By the condenser's quality level: photons it holds, and photons a second its beam may use.
function S.condenser_storage(level) return S.CHELIOS.storage * by_level(S.CHELIOS.quality_mult, level) end
function S.condenser_rate(level) return S.CHELIOS.max_rate * by_level(S.CHELIOS.quality_mult, level) end
-- Photons a second the condenser's machine makes at the most (its recipe's amount, once a craft).
function S.condense_cap() return S.CHELIOS.condense_batch * 60 / S.CHELIOS.condense_ticks end
-- Water a second of a condenser whose light makes `rate` photons a second (with its activity in it) at
-- this activity: the little it drinks all the time and a tenth of a photon's worth, both as at 100 %
-- up to there, and by the activity to the power of over_water above it (of what it can make at the most).
-- making: whether it condenses now (not full, light coming in).
function S.condenser_water(rate, activity, making)
  local C = S.CHELIOS
  local per_photon = C.condense_water / C.condense_batch
  local made = making and math.min(rate or 0, S.condense_cap()) or 0
  if activity <= 1 then return C.idle_water + made * per_photon end
  return C.idle_water * activity ^ C.over_water + made * per_photon * activity ^ (C.over_water - 1)
end
-- By the cannon's quality level: beam strength it makes of one photon.
function S.cannon_efficiency(level) return by_level(S.CHELIOS.cannon_efficiency, level) end

-- The parts of one beam hit of n photons (see U.through): one, laser, piercing, with the
-- research bonus (the force's ammo damage modifier of S.AMMO_CATEGORY_PHOTONS: the laser research).
-- pierce (optional): what is pierced of an enemy heated by the beam (S.beam_pierce); else that of
-- one not heated yet.
function S.beam_parts(n, bonus, pierce)
  local C = S.CHELIOS
  local d = n * C.photon_damage * (1 + (bonus or 0))
  pierce = pierce or C.beam_pierce
  return { { type = "laser", amount = d, pierce = pierce } }
end

-- The seconds of heat at which all of a resistance is pierced (no more heat is kept than that).
S.CHELIOS.heat_max = S.CHELIOS.heat_double * math.sqrt(1 / S.CHELIOS.beam_pierce - 1)

-- What the beam pierces of an enemy it has heated for some seconds (all of it at the most).
function S.beam_pierce(seconds)
  local C = S.CHELIOS
  seconds = seconds or 0
  if seconds >= C.heat_max then return 1 end
  local t = math.max(0, seconds) / C.heat_double
  return math.min(1, C.beam_pierce * (1 + t * t))
end
S.LEAF_PREFIX = "iosys-artificial-leaf-" -- + the panel's name: its leaf twin (data-final-fixes)
S.LEAF_BURST = "iosys-leaf-burst"         -- particles: the complex spreading over a new leaf
S.LEAF_WITHER = "iosys-leaf-wither"       -- particles: the dried complex falling off
S.LEAF_SPARKLE = "iosys-leaf-sparkle"     -- particle: sunlight twinkling on a leaf
S.LEAF_SPARKLE_OVER = "iosys-leaf-sparkle-over" -- particle: an overgrown complex's orange twinkle among them
S.CONDENSER_INTAKE = "iosys-condenser-intake" -- particle: sunlight drawn into the condenser
S.LEAF_MARK = "iosys-leaf-mark"           -- sprite: the leaf over an artificial leaf in alt mode
function S.is_leaf(name) return name:sub(1, #S.LEAF_PREFIX) == S.LEAF_PREFIX end
function S.leaf_panel(name) return name:sub(#S.LEAF_PREFIX + 1) end
-- By the condenser's quality level: the leaves' power it condenses at the most (MW, as panels on the ground).
function S.leaf_cap(level) return S.CHELIOS.leaf_cap * by_level(S.CHELIOS.quality_mult, level) end
S.LEAF_PIPETTE = "iosys-leaf-pipette"     -- custom input tied to the game's pipette (Q on a leaf takes its panel)

-- (the Asteroid Slinger before L.U.M.E.N., user 2026-12-15; the designator keeps the chosen weapon by
-- its name -- by its place in the list below till then: S.WEAPONS_BEFORE, for a save of that time)
S.WEAPONS = { "kinetic", "thunder", "chelios", "slinger", "gazer" }
S.WEAPONS_BEFORE = { "kinetic", "thunder", "chelios", "gazer", "slinger" }

S.MAX_QUEUE = 40          -- orders per force and planet
S.QUEUE_INTERVAL = 15     -- ticks
S.MAX_AREA = 512          -- largest side of an area order from other mods (remote interface), in tiles
S.MAX_GRID_CELLS = 10000  -- most grid cells of a player's area order
S.MAX_TARGETS = 1000      -- default of the per-player "iosys-max-targets" setting (0 = no limit)
-- Impact rod effect optimization (map setting): lighter effects for the rods inside area strikes of at
-- least `area` targets, and for rods landing after `crowd` within a second nearby (0 = never).
S.EFFECT_OPTIMIZATION = {
  none = { area = 0, crowd = 0 },
  balanced = { area = 50, crowd = 30 },
  performance = { area = 20, crowd = 15 },
}
function S.effect_optimization(value) return S.EFFECT_OPTIMIZATION[value or "balanced"] or S.EFFECT_OPTIMIZATION.balanced end
S.MAX_PREVIEW = 2000      -- most circles the area strike preview draws
-- Large drags (scripts/targeting.lua): the game pays every tick for the drag's whole rectangle, so
-- past big_side the mod keeps the corner and begins the drag again at the cursor whenever it grows
-- past keep_side (drawing the whole edge itself); the left button begins again past point_side.
-- wait_ticks: none begun again while one sent has not shown (multiplayer latency), this long at the
-- most; sent_ticks: how long a spot sent is remembered (a drag from it after the button is let go is
-- one begun again too late).
S.DRAG = { big_side = 300, keep_side = 4, point_side = 100, wait_ticks = 60, sent_ticks = 120 }
S.DENSITIES = { "low", "normal", "high" }
S.THUNDER_KINDS = { "blue", "red" } -- picked like ammo; same strength for now
S.JITTER = { kinetic = 0.10, thunder = 0.15 } -- area strike points are moved up to this part of the spacing

-- Lightning attractor ranges, gathered in data-final-fixes for the control stage.
S.MOD_DATA = "iosys-attractor-ranges"

-- Enemies looked for by the enemy-only and integrated strikes and the beam's hunts: also the
-- turrets of an enemy force that builds its own (Castra's), not only the worms ("turret").
S.HOSTILE_TYPES = { "unit", "unit-spawner", "turret", "spider-unit", "segmented-unit", "segment",
  "ammo-turret", "electric-turret", "fluid-turret", "artillery-turret" }

-- What the player sees of each weapon (S.WEAPONS keeps their order), in one place: its icon (the
-- building it fires from), its name and the kill record kinds that belong to it.
-- The ammo the automatic strikes leave of each weapon, until the force chooses (and the settings
-- view's default button): a part of the rods, the bolts and the photons.
S.AUTO_RESERVE = 0.1

S.WEAPON_INFO = {
  kinetic = {
    building = S.BOMBARDER,
    name = { "iosys-gui.weapon-kinetic" },
    color = "255,160,60",
    kill_kinds = S.AMMO_ORDER,
  },
  thunder = {
    building = S.CORE,
    name = { "iosys-gui.weapon-thunder" },
    hud_name = { "iosys-gui.hud-weapon-thunder" },
    color = "100,180,255",
    kill_kinds = { "blue", "red" },
  },
  chelios = {
    building = S.CONDENSER,
    name = { "iosys-gui.weapon-chelios" },
    color = "255,200,90",
    kill_kinds = { "chelios" },
  },
  gazer = {
    building = S.GAZER,
    name = { "iosys-gui.weapon-gazer" },
    color = "120,220,255",
  },
  slinger = {
    building = S.GRAPPLER,
    name = { "iosys-gui.weapon-slinger" },
    hud_name = { "iosys-gui.hud-weapon-slinger" },
    color = "190,150,255",
    kill_kinds = S.SLINGER_ORDER,
  },
}

-- "[img=item/<building>]" for a weapon.
function S.weapon_icon(weapon)
  return "[img=item/" .. S.WEAPON_INFO[weapon].building .. "]"
end

-- The weapon's name in the designator's window: its short name where it has one, in its own colour
-- (the colour of its name in the locale: user, 2026-12-15).
function S.weapon_hud_name(weapon)
  local info = S.WEAPON_INFO[weapon]
  return { "", "[color=" .. info.color .. "]", info.hud_name or info.name, "[/color]" }
end

-- The weapon's name, as a localised string.
function S.weapon_name(weapon)
  return S.WEAPON_INFO[weapon].name
end

------------------------------------------------------------------------------------------------
-- Factoriopedia shows in red what a force has not unlocked, and the game unlocks only what a
-- research's recipes make. What no recipe makes is unlocked by control.lua: the test buildings from
-- the start (research nil), the rest with the research it belongs to (locked again when that is
-- reversed). An ammo item unlocks its ammo category with it. { research, { { type, name }, ... } }
-- Anything new that no recipe makes goes here (tests/unlock_test.lua checks the items and fluids).
------------------------------------------------------------------------------------------------
S.UNLOCKS = {
  { nil, {
    { "item", S.INF_CORE }, { "entity", S.INF_CORE }, { "item", S.INF_GAZER }, { "entity", S.INF_GAZER },
    { "item", S.INF_CONDENSER }, { "entity", S.INF_CONDENSER },
    { "item", S.INF_GRAPPLER }, { "entity", S.INF_GRAPPLER },
  } },
  { S.TECH_BASE, { { "item", S.DESIGNATOR } } },
  { S.TECH_THUNDER, { { "item", S.THUNDER_DISPLAY } } },
  { S.TECH_RED, { { "item", S.RED_DISPLAY } } },
  { S.TECH_STORM, { { "entity", S.STORM_BOLT } } }, -- (the induced storm lightning, in the lightning collector's list)
  { S.TECH_PREDICT, {
    { "item", S.PREDICTOR }, { "entity", S.PREDICTOR }, { "entity", S.PREDICTOR_SITE }, { "entity", S.PREDICTOR_RAISE_SITE },
  } },
  { S.TECH_CHELIOS, {
    { "item", S.PHOTONS_DISPLAY }, { "item", S.CHELIOPHYLL }, { "fluid", S.PHOTONS },
    { "item", S.CONDENSER }, { "entity", S.CONDENSER }, { "entity", S.BODY_REPLACE },
  } },
  { S.TECH_ACCEL, {} }, -- (the accelerated rods' display items, below)
}
for name in pairs(S.INF_BOMBARDERS) do
  local test = S.UNLOCKS[1][2]
  test[#test + 1] = { "item", name }
  test[#test + 1] = { "entity", name }
end
for _, rod in pairs(S.ACCEL.rods) do
  local accel = S.UNLOCKS[#S.UNLOCKS][2]
  accel[#accel + 1] = { "item", rod.item }
end

return S
