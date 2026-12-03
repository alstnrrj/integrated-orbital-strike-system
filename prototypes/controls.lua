local S = require("shared")
local G = "__integrated-orbital-strike-system__/graphics/"

data:extend({
  {
    type = "shortcut",
    name = S.SHORTCUT,
    order = "e[iosys-designator]",
    action = "lua",
    associated_control_input = "iosys-give-designator",
    technology_to_unlock = S.TECH_BASE,
    unavailable_until_unlocked = true,
    icon = G .. "shortcut/designator-x56.png",
    icon_size = 56,
    small_icon = G .. "shortcut/designator-x24.png",
    small_icon_size = 24,
  },
  {
    type = "shortcut",
    name = S.SHORTCUT_STATUS,
    order = "e[iosys-status]",
    action = "lua",
    associated_control_input = "iosys-toggle-gui",
    technology_to_unlock = S.TECH_BASE,
    unavailable_until_unlocked = true,
    icon = G .. "shortcut/status-x56.png",
    icon_size = 56,
    small_icon = G .. "shortcut/status-x24.png",
    small_icon_size = 24,
  },
  { type = "custom-input", name = "iosys-give-designator", key_sequence = "CONTROL + O", consuming = "game-only" },
  { type = "custom-input", name = "iosys-toggle-gui", key_sequence = "CONTROL + SHIFT + O", consuming = "game-only" },
  { type = "custom-input", name = "iosys-weapon-next", key_sequence = "CONTROL + mouse-wheel-up", consuming = "none" },
  { type = "custom-input", name = "iosys-weapon-previous", key_sequence = "CONTROL + mouse-wheel-down", consuming = "none" },
  { type = "custom-input", name = "iosys-ammo-next", key_sequence = "CONTROL + SHIFT + mouse-wheel-down", consuming = "none" },
  { type = "custom-input", name = "iosys-ammo-previous", key_sequence = "CONTROL + SHIFT + mouse-wheel-up", consuming = "none" },
  { type = "custom-input", name = "iosys-density-up", key_sequence = "CONTROL + ALT + mouse-wheel-up", consuming = "none" },
  { type = "custom-input", name = "iosys-density-down", key_sequence = "CONTROL + ALT + mouse-wheel-down", consuming = "none" },
  -- The game's own "select" control (the left button with a selection tool), as it goes down: the
  -- preview of the single shot shows at once (the game only tells of a selection once it changes).
  -- Tied to that control, so it has no key of its own to set.
  { type = "custom-input", name = "iosys-point-preview", key_sequence = "", linked_game_control = "select-for-blueprint", consuming = "none" },})
