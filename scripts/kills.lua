-- Kill records: enemies killed by orbital strikes, per ammo kind.
--   storage.kills[force_index] = {
--     planets   = { [planet name]           = { [kind] = n } },  -- where the enemy died (kept forever)
--     platforms = { [platform surface index] = { [kind] = n } },  -- where the weapon was (until the platform is gone)
--   }
-- Kinds: the two rods by item name, and the thunderstrikes as "blue" and "red". The records are
-- kept apart from the buildings, so removing a weapon does not lower them. A bombarder also adds
-- to its own kill count (shown by the game), and a core keeps its own in its record.
local S = require("shared")

local KL = {}

-- All kinds in the order shown, and the weapon each belongs to (from shared.lua's weapon list).
KL.KINDS = {}
KL.WEAPON = {}
for _, weapon in ipairs(S.WEAPONS) do
  for _, kind in ipairs(S.WEAPON_INFO[weapon].kill_kinds or {}) do -- (a weapon without kills has none)
    KL.KINDS[#KL.KINDS + 1] = kind
    KL.WEAPON[kind] = weapon
  end
end

local function force_record(force_index)
  storage.kills = storage.kills or {}
  local r = storage.kills[force_index]
  if not r then
    r = { planets = {}, platforms = {} }
    storage.kills[force_index] = r
  end
  return r
end

local function bump(t, key, kind, n)
  local per = t[key]
  if not per then per = {}; t[key] = per end
  per[kind] = (per[kind] or 0) + n
end

-- n kills of a kind by force_index: the enemy died on planet (name), the weapon was on the platform
-- whose surface index is platform_si. Either may be nil.
function KL.add(force_index, kind, planet, platform_si, n)
  if not (n and n > 0) then return end
  local r = force_record(force_index)
  if planet then bump(r.planets, planet, kind, n) end
  if platform_si then bump(r.platforms, platform_si, kind, n) end
end

function KL.planet(force_index, planet)
  local r = storage.kills and storage.kills[force_index]
  return r and r.planets[planet] or nil
end

function KL.platform(force_index, surface_index)
  local r = storage.kills and storage.kills[force_index]
  return r and r.platforms[surface_index] or nil
end

function KL.all(force_index)
  local r = storage.kills and storage.kills[force_index]
  return r or { planets = {}, platforms = {} }
end

-- Totals by weapon ("kinetic", "thunder") for one record.
function KL.by_weapon(per)
  local out = {}
  for _, weapon in ipairs(S.WEAPONS) do out[weapon] = 0 end
  for kind, n in pairs(per or {}) do
    local w = KL.WEAPON[kind]
    if w and out[w] then out[w] = out[w] + n end
  end
  return out
end

-- A platform's record goes with its surface.
function KL.forget_surface(surface_index)
  for _, r in pairs(storage.kills or {}) do r.platforms[surface_index] = nil end
end

-- Records of platforms whose surface is gone (deleted while the mod was not loaded, ...).
function KL.cleanup()
  for _, r in pairs(storage.kills or {}) do
    for si in pairs(r.platforms) do
      if not game.surfaces[si] then r.platforms[si] = nil end
    end
  end
end

return KL
