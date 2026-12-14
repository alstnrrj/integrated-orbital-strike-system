-- Asteroid Slinger: the liquid each planet's reservoir is made of (scripts/reservoir.lua), read in
-- data-final-fixes once every mod has added its planets. Returns a function giving
-- { [planet] = { deep = { tile, ... }, mid = { ... }, edge = { ... } } } (nil: none anywhere).
--
-- A planet's liquids: the tiles of its map generation that are water tiles (water_tile collision
-- layer) with a fluid to pump -- not those without (the empty space of the shattered planet, the
-- edge of the Maraxsis trench), nor Aquilo's brash ice. The five planets of the game are given
-- their own bands (docs/asteroid-slinger.md, 7-3); the others use their liquids everywhere.
-- A planet with none gets no reservoir, only the impact.

-- tiles that look like a liquid here but are not one to fill a crater with
local NOT = { ["brash-ice"] = true }

-- The game's planets: deep, mid, edge ("auto": the planet's own liquids, less the deep one).
local OWN = {
  nauvis = { deep = { "deepwater" }, mid = { "water" }, edge = { "water-shallow" } },
  vulcanus = { deep = { "lava-hot" }, mid = { "lava" }, edge = { "lava" } },
  fulgora = { deep = { "oil-ocean-deep" }, mid = { "oil-ocean-shallow" }, edge = { "oil-ocean-shallow" } },
  aquilo = { deep = { "ammoniacal-ocean-2" }, mid = { "ammoniacal-ocean" }, edge = { "ammoniacal-ocean" } },
  gleba = { deep = { "gleba-deep-lake" }, mid = "auto", edge = "auto" },
}

local function liquids(planet)
  local m = planet.map_gen_settings
  local t = m and m.autoplace_settings and m.autoplace_settings.tile
  local out = {}
  for name in pairs(t and t.settings or {}) do
    local tile = data.raw.tile[name]
    local layers = tile and tile.collision_mask and tile.collision_mask.layers
    if tile and tile.fluid and layers and layers.water_tile and not NOT[name] then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

local function exist(list)
  for _, n in ipairs(list) do if not data.raw.tile[n] then return false end end
  return true
end

return function()
  local out = {}
  for name, planet in pairs(data.raw.planet or {}) do
    local own = liquids(planet)
    local fixed = OWN[name]
    local entry
    if fixed and exist(fixed.deep) then
      local rest = {}
      for _, n in ipairs(own) do if n ~= fixed.deep[1] then rest[#rest + 1] = n end end
      local function band(b)
        if b == "auto" then return rest[1] and rest or fixed.deep end
        return exist(b) and b or fixed.deep
      end
      entry = { deep = fixed.deep, mid = band(fixed.mid), edge = band(fixed.edge) }
    elseif own[1] then
      entry = { deep = own, mid = own, edge = own }
    end
    -- (a planet of water has solid ground: a dry crater there, its floor of ours, unless a lake -- its
    -- deep water, on Nauvis its water too -- reaches into it; other liquids rise from under the ground)
    if entry then
      local deep = data.raw.tile[entry.deep[1]]
      entry.dry = deep and deep.fluid == "water" or nil
      entry.lake = name == "nauvis" and data.raw.tile["water"] and { "deepwater", "water" } or entry.deep
    end
    out[name] = entry
  end
  return next(out) and out or nil
end
