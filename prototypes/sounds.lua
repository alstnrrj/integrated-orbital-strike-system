-- The designator HUD's toggle buttons (scripts/targeting.lua): a sound for turning each on and off,
-- played to the player who clicked. All are the game's own sounds.
local function sound(name, filename, volume)
  return { type = "sound", name = name, category = "gui-effect", filename = filename, volume = volume or 0.7 }
end

data:extend({
  -- the induced acceleration: the tesla turret's sounds, the other way round (on: its deactivation)
  sound("iosys-accel-on", "__space-age__/sound/entity/tesla-turret/tesla-turret-deactivate.ogg"),
  sound("iosys-accel-off", "__space-age__/sound/entity/tesla-turret/tesla-turret-activate.ogg"),
  -- the camera opened and closed: the night vision's
  sound("iosys-camera-open", "__core__/sound/nightvision-on.ogg"),
  sound("iosys-camera-close", "__core__/sound/nightvision-off.ogg"),
  -- a huge asteroid's first click, waiting for the second: the game's red confirm button (user, 2026-12-15)
  sound("iosys-confirm-wait", "__core__/sound/gui-red-confirm.ogg"),
  -- ore cracking: stone mined by hand
  sound("iosys-crack-on", "__core__/sound/axe-mining-stone-1.ogg"),
  sound("iosys-crack-off", "__core__/sound/axe-mining-stone-3.ogg"),
  -- beam evaporation: the laser turret's
  sound("iosys-evaporate-on", "__base__/sound/fight/laser-turret-activate-1.ogg"),
  sound("iosys-evaporate-off", "__base__/sound/fight/laser-turret-deactivate-1.ogg"),
})

-- Those buttons make their own sound instead of the usual click (a silent left click; the frame
-- action button's look otherwise).
data.raw["gui-style"]["default"]["iosys_quiet_frame_action_button"] = {
  type = "button_style",
  parent = "frame_action_button",
  left_click_sound = "__core__/sound/silence-1sec.ogg",
}
-- (for a picture in colours: the game turns those of a white one round while it is on, green into purple)
data.raw["gui-style"]["default"]["iosys_quiet_colour_action_button"] = {
  type = "button_style",
  parent = "iosys_quiet_frame_action_button",
  invert_colors_of_picture_when_hovered_or_toggled = false,
  invert_colors_of_picture_when_disabled = false,
}
