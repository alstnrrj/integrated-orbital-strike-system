-- Startup: which weapons exist, and what changes their prototypes (changing them needs a restart).
-- Map: the game rules that can change during a game. Per player: how this player is warned and told about strikes.
data:extend({
  {
    type = "bool-setting",
    name = "iosys-friendly-fire",
    setting_type = "runtime-global",
    default_value = true,
    order = "a",
  },
  -- fire where the rods and bolts land and the beams pass (one for all the weapons since 2.0.0;
  -- before each had its own: "iosys-impact-fire", "iosys-thunder-fire", "iosys-chelios-fire")
  {
    type = "bool-setting",
    name = "iosys-strike-fire",
    setting_type = "runtime-global",
    default_value = true,
    order = "a-b",
  },
  {
    -- the researches finished by a condition become science pack researches (prototypes/technologies.lua)
    type = "bool-setting",
    name = "iosys-trigger-research-packs",
    setting_type = "startup",
    default_value = false,
    order = "a-e",
  },
  {
    type = "bool-setting",
    name = "iosys-enable-kinetic",
    setting_type = "startup",
    default_value = true,
    order = "b-a",
  },
  {
    type = "string-setting",
    name = "iosys-impact-screen-flash",
    setting_type = "startup",
    default_value = "weak",
    allowed_values = { "none", "weak", "normal" },
    order = "b-c",
  },
  {
    -- no crater (nor reservoir) within S.SLINGER.crater.spawn tiles of where players start (scripts/reservoir.lua)
    type = "bool-setting",
    name = "iosys-crater-spawn-guard",
    setting_type = "runtime-global",
    default_value = true,
    order = "b-e",
  },
  {
    type = "bool-setting",
    name = "iosys-impact-clear-corpses",
    setting_type = "runtime-global",
    default_value = true,
    order = "b-d",
  },
  {
    type = "string-setting",
    name = "iosys-impact-effect-optimization",
    setting_type = "runtime-global",
    default_value = "balanced",
    allowed_values = { "none", "balanced", "performance" },
    order = "b-e",
  },
  {
    type = "bool-setting",
    name = "iosys-enable-thunder",
    setting_type = "startup",
    default_value = true,
    order = "c-a",
  },
  {
    type = "bool-setting",
    name = "iosys-thunder-ash-trees",
    setting_type = "runtime-global",
    default_value = true,
    order = "c-c2",
  },
  {
    type = "bool-setting",
    name = "iosys-enable-chelios",
    setting_type = "startup",
    default_value = true,
    order = "cz",
  },
  -- the planets a second sun is never raised over (their names, by commas)
  {
    type = "string-setting",
    name = "iosys-second-sun-excluded",
    setting_type = "runtime-global",
    default_value = "",
    allow_blank = true,
    auto_trim = true,
    order = "cz-c",
  },
  -- the plants a second sun's plant growth leaves out (their names, by commas): other mods' things made
  -- as plants that are not grown by light (sums worked out, fish fed under the sea)
  {
    type = "string-setting",
    name = "iosys-second-sun-plants-excluded",
    setting_type = "runtime-global",
    default_value = "processing-grid-process-equation, processing-grid-process-dna, maraxsis-fishing-plant, maraxsis-ooozma-bait",
    allow_blank = true,
    auto_trim = true,
    order = "cz-d",
  },
  -- turned on before the mod is removed: undoes what would stay without it in the save loaded next
  -- (scripts/uninstall.lua; a startup setting, so it is turned on in the main menu before loading)
  {
    type = "bool-setting",
    name = "iosys-uninstall-prepare",
    setting_type = "startup",
    default_value = false,
    order = "zz",
  },
  {
    type = "bool-setting",
    name = "iosys-enable-gazer",
    setting_type = "startup",
    default_value = true,
    order = "d-a",
  },
  {
    type = "bool-setting",
    name = "iosys-enable-slinger",
    setting_type = "startup",
    default_value = true,
    order = "e-a",
  },
  {
    -- the eggs of a predictor's construction: normal quality, or the predictor's
    type = "bool-setting",
    name = "iosys-predictor-egg-quality",
    setting_type = "startup",
    default_value = false,
    order = "d-b",
  },
  -- (since 2.0.0's rebuild: decimal places of the rods' and bolts' countdown numbers)
  {
    type = "string-setting",
    name = "iosys-countdown-digits",
    setting_type = "runtime-per-user",
    default_value = "0",
    allowed_values = { "0", "1", "2", "3" },
    order = "a-b-z",
  },
  {
    type = "int-setting",
    name = "iosys-max-targets",
    setting_type = "runtime-per-user",
    default_value = 1000,
    minimum_value = 0,
    maximum_value = 10000,
    order = "a-c",
  },
  {
    type = "string-setting",
    name = "iosys-strike-warning-kinetic",
    setting_type = "runtime-per-user",
    default_value = "all",
    allowed_values = { "single", "all", "none" },
    order = "b-a",
  },
  {
    type = "string-setting",
    name = "iosys-strike-warning-thunder",
    setting_type = "runtime-per-user",
    default_value = "single",
    allowed_values = { "single", "all", "none" },
    order = "c-a",
  },
  {
    type = "bool-setting",
    name = "iosys-countdown-kinetic",
    setting_type = "runtime-per-user",
    default_value = true,
    order = "b-b",
  },
  {
    type = "string-setting",
    name = "iosys-strike-warning-chelios",
    setting_type = "runtime-per-user",
    default_value = "all",
    allowed_values = { "all", "none" },
    order = "cz-a",
  },
  -- the second sun's halos over its platform (scripts/sun.lua): none, half as bright, or full
  {
    type = "string-setting",
    name = "iosys-second-sun-light",
    setting_type = "runtime-per-user",
    default_value = "weak",
    allowed_values = { "none", "weak", "normal" },
    order = "cz-b",
  },
  {
    type = "bool-setting",
    name = "iosys-countdown-thunder",
    setting_type = "runtime-per-user",
    default_value = false,
    order = "c-b",
  },
  {
    type = "string-setting",
    name = "iosys-rod-sound",
    setting_type = "runtime-per-user",
    -- (with the fall whoosh or without it; the whoosh had its own setting before 2.0.0, "iosys-rod-whoosh")
    default_value = "new",
    allowed_values = { "new", "new-no-whoosh", "legacy", "legacy-no-whoosh" },
    order = "b-c",
  },
  -- (a choice since 2.0.0; before it was the on/off setting "iosys-chat-incoming")
  {
    type = "string-setting",
    name = "iosys-chat-incoming-from",
    setting_type = "runtime-per-user",
    default_value = "others",
    allowed_values = { "all", "mine", "others", "none" },
    order = "a-a",
  },
  -- (off by default since the status window and the map show the automatic strikes; a new name,
  -- so that it is off for those who had the old one, "iosys-chat-auto", on by its default)
  {
    type = "bool-setting",
    name = "iosys-chat-automatic",
    setting_type = "runtime-per-user",
    default_value = false,
    order = "a-b",
  },
  {
    type = "bool-setting",
    name = "iosys-chat-report",
    setting_type = "runtime-per-user",
    default_value = true,
    order = "a-a-b",
  },
})
