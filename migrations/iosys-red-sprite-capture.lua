-- Red sprite capture (2.1.0) came in before thunderstorm induction: a force that has thunderstorm
-- induction already gets it as well.
for _, force in pairs(game.forces) do
  local storm = force.technologies["iosys-thunderstorm-induction"]
  local capture = force.technologies["iosys-red-sprite-capture"]
  if storm and capture and storm.researched and not capture.researched then capture.researched = true end
end
