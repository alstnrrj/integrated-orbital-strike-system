-- HeroTurrets_Redux (Langmans Fork, HeroTurretsReduxFork) makes ranked copies of every turret
-- ("hero-turret-N-for-<name>") and swaps a turret for one as it kills. The mod's turrets (the
-- K.O.M.E.T. dropper, the thunderstrike inductor core and their test twins) are fired by script, so a
-- swapped one would be lost to it; and the copy of the core does not load (its rank badge layer has
-- 1 frame against the core's 100). So the copies of the mod's buildings are taken out here, after it
-- (info.json: a hidden optional dependency). Without a copy it swaps nothing (it looks the name up).
-- With its "Exact" kill counter it also gives each turret an item with tags as mining result: that
-- is put back too. And the research bonuses it gave the copies (turret-attack) go with them.
local M = {}

local PREFIX = "iosys-"
local function hero_of_ours(name)
  local base = name:match("^hero%-turret%-%d+%-for%-(.+)$")
  return base ~= nil and base:sub(1, #PREFIX) == PREFIX
end

local TURRET_TYPES = { "ammo-turret", "electric-turret", "fluid-turret", "artillery-turret" }

function M.exclude()
  local removed = {}
  for _, protos in pairs(data.raw) do
    local gone = {}
    for name in pairs(protos) do
      if hero_of_ours(name) then gone[#gone + 1] = name end
    end
    for _, name in ipairs(gone) do
      protos[name] = nil
      removed[name] = true
    end
  end

  -- mining results put back to the turret's own item ("Exact" kill counter)
  local tagged = data.raw["item-with-tags"] or {}
  for _, kind in ipairs(TURRET_TYPES) do
    for name, e in pairs(data.raw[kind] or {}) do
      local result = e.minable and e.minable.result
      if name:sub(1, #PREFIX) == PREFIX and type(result) == "string" then
        local plain = result:match("^(.+)%-with%-tags$")
        if plain and data.raw.item and data.raw.item[plain] then
          e.minable.result = plain
          tagged[result] = nil
        end
      end
    end
  end

  -- research bonuses for the copies taken out
  if next(removed) then
    for _, tech in pairs(data.raw.technology or {}) do
      local effects = tech.effects
      if effects then
        for i = #effects, 1, -1 do
          local e = effects[i]
          if e.turret_id and removed[e.turret_id] then table.remove(effects, i) end
        end
        -- (no empty list: the game would not read it)
        if #effects == 0 then tech.effects = nil end
      end
    end
  end
end

return M
