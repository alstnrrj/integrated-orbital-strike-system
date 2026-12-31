-- The crater an asteroid of the siege cannon leaves where it lands on ground (user, 2026-12-30): one
-- picture of our own by size (tools/impact_crater_export.py), drawn over the floor and under the ore, in
-- the colour of the earth under the tiles round it. Nothing of the ground itself is changed.
-- Just fallen, the earth and the asteroid glow; the earth cools within a minute, the asteroid slower (an
-- icy one does not glow).
-- It lies there as long as the asteroid does; that gone (or none left): S.SLINGER.crater.stay ticks
-- more, fading over the last of them.
--
-- storage.impact_craters = { [id] = { si, x, y, size, sprite, tint = { r, g, b }, entity = the asteroid left,
--   heat, rock = the glows (of the earth, of the asteroid), hot = whether rock is its own light picture,
--   up = how far above the spot the picture lies (CR.up), start, rock_start = tick each was hottest,
--   gone = tick its asteroid was gone, at = the tick to look at it next (nil: nothing to do) } }
-- storage.impact_crater_at: the soonest of those (nil: none) -- nothing else is done till then.
local S = require("shared")
local U = require("scripts.util")

local CT = {}
local CR = S.SLINGER.crater

function CT.init()
  storage.impact_craters = storage.impact_craters or {}
  storage.next_impact_crater = storage.next_impact_crater or 0
end

local function look_at(c, tick)
  c.at = tick
  local soonest = storage.impact_crater_at
  if not soonest or tick < soonest then storage.impact_crater_at = tick end
end

------------------------------------------------------------------------------------------------
-- The colour of its earth
------------------------------------------------------------------------------------------------
-- (read once a session: the same in every game of the same mods, so keeping it outside storage is safe)
local soils
local function soil_of(name)
  if not soils then
    local m = prototypes.mod_data and prototypes.mod_data[S.CRATER_SOIL]
    soils = m and m.data or {}
  end
  return soils[name]
end

-- (pure, for the tests) The tint over the picture for an earth 0 .. 255: the picture is CR.bright times
-- its own earth, and a tint only darkens; one brighter than that keeps its hue.
function CT.tint_of(earth)
  local own, t, most = CR.earth, {}, 1
  for i = 1, 3 do
    t[i] = earth[i] / (own[i] * CR.bright)
    if t[i] > most then most = t[i] end
  end
  return { t[1] / most, t[2] / most, t[3] / most }
end

-- The mean earth of the tiles round pos (its middle, eight half way out and eight at the rim): the ground
-- under a laid floor; no liquid. None: the picture's own.
function CT.earth_at(surface, pos, size)
  local r, g, b, n = 0, 0, 0, 0
  local rim = CR.rim[size]
  local function add(x, y)
    if not U.generated(surface, { x = x, y = y }) then return end
    local tile = surface.get_tile(math.floor(x), math.floor(y))
    if not tile.valid or U.tile_kind(tile) ~= "land" then return end
    local c = soil_of(tile.double_hidden_tile or tile.hidden_tile or tile.name) or soil_of(tile.name)
    if c then r, g, b, n = r + c[1], g + c[2], b + c[3], n + 1 end
  end
  add(pos.x, pos.y)
  for i = 0, 7 do
    local a = i * math.pi / 4
    add(pos.x + math.cos(a) * rim / 2, pos.y + math.sin(a) * rim / 2)
    add(pos.x + math.cos(a + 0.4) * rim, pos.y + math.sin(a + 0.4) * rim)
  end
  if n == 0 then return CR.earth end
  return { r / n, g / n, b / n }
end

------------------------------------------------------------------------------------------------
-- Making one, and taking it away
------------------------------------------------------------------------------------------------
local function kill(o) if o and o.valid then o.destroy() end end

function CT.remove(id)
  local c = storage.impact_craters[id]
  if not c then return end
  kill(c.sprite); kill(c.heat); kill(c.rock)
  storage.impact_craters[id] = nil
end

-- (premultiplied, as the game's tints are)
local function draw(c, a)
  local t = c.tint
  if c.sprite and c.sprite.valid then c.sprite.color = { t[1] * a, t[2] * a, t[3] * a, a } end
end

-- The light of what is hot, k: 1 just fallen .. 0 cold -- yellow first, red last (added to what is under it).
function CT.heat_color(k, c)
  return { c[1] * k, c[2] * k ^ 1.6, c[3] * k ^ 2.4, 0 }
end

-- Where its picture lies: above the spot, so that the asteroid is seen on the middle of its floor.
local function spot(c) return { x = c.x, y = c.y - CR.rim[c.size] * CR.up } end
-- Where its glow lies: round the asteroid.
local function glow_spot(c) return { x = c.x, y = c.y - CR.rim[c.size] * CR.heat.up } end

-- The light of a hot asteroid drawn as sprite, and whether it is a picture of its own.
function CT.rock_sprite(sprite)
  local hot = sprite .. "-heat"
  if helpers.is_valid_sprite_path(hot) then return hot, true end
  return sprite, false
end

local function show_rock(c, tick)
  local R = CR.heat.rock
  local k = 1 - (tick - (c.rock_start or c.start)) / R.ticks[c.size]
  if k <= 0 then return false end
  if c.hot then
    k = k ^ R.curve
    local color = CT.heat_color(k, CR.heat.ground)
    color[4] = R.cover * k
    c.rock.color = color
  else
    c.rock.color = CT.heat_color(k ^ CR.heat.curve, R.plain)
  end
  return true
end

local function show_ground(c, tick)
  local k = 1 - (tick - c.start) / CR.heat.ticks
  if k <= 0 then return false end
  c.heat.color = CT.heat_color(k ^ CR.heat.curve, CR.heat.ground)
  return true
end

-- Those drawn when the pictures lay elsewhere (test saves).
function CT.settle()
  for _, c in pairs(storage.impact_craters or {}) do
    if c.up ~= CR.up then
      c.up = CR.up
      if c.sprite and c.sprite.valid then c.sprite.target = spot(c) end
      if c.heat and c.heat.valid then c.heat.target = glow_spot(c) end
    end
  end
end

-- A crater of the size at pos. entity: the asteroid left in it (nil: none); strike: how it looked (nil: one
-- cold already). Returns its id.
function CT.make(surface, pos, size, entity, strike)
  if not CR.rim[size] then return nil end
  CT.init()
  -- (one before it on the same spot, its asteroid gone, no larger: under it)
  local rim = CR.rim[size]
  for id, c in pairs(storage.impact_craters) do
    if c.si == surface.index and not (c.entity and c.entity.valid) and CR.rim[c.size] <= rim
      and (c.x - pos.x) ^ 2 + (c.y - pos.y) ^ 2 < (rim * 0.3) ^ 2 then CT.remove(id) end
  end
  local id = storage.next_impact_crater + 1
  storage.next_impact_crater = id
  local tint = CT.tint_of(CT.earth_at(surface, pos, size))
  local k = 32 / CR.px[size]
  local target = spot({ x = pos.x, y = pos.y, size = size })
  local c = {
    si = surface.index, x = pos.x, y = pos.y, size = size, tint = tint, entity = entity, start = game.tick, up = CR.up,
    sprite = rendering.draw_sprite({ sprite = S.CRATER_PICTURE .. size, surface = surface, target = target,
      x_scale = k, y_scale = k, tint = { tint[1], tint[2], tint[3], 1 }, render_layer = "ground-layer-4" }),
  }
  storage.impact_craters[id] = c
  local name = strike and strike.asteroid
  if name and not name:find("oxide", 1, true) then
    local h = 32 / CR.heat.px
    c.heat = rendering.draw_sprite({ sprite = S.CRATER_PICTURE .. size .. "-heat", surface = surface, target = glow_spot(c),
      x_scale = h, y_scale = h, tint = CT.heat_color(1, CR.heat.ground), render_layer = "ground-layer-5", light_mode = "glow" })
    if entity then
      local own = S.HELD_SPRITE .. name .. "-" .. (strike.look or 1)
      if not helpers.is_valid_sprite_path(own) then own = S.HELD_SPRITE .. name end
      if helpers.is_valid_sprite_path(own) then
        local hot
        hot, c.hot = CT.rock_sprite(own)
        c.rock = rendering.draw_sprite({ sprite = hot, surface = surface, target = { x = pos.x, y = pos.y },
          tint = { 0, 0, 0, 0 }, render_layer = "higher-object-under", light_mode = "glow" })
        show_rock(c, game.tick)
      end
    end
    look_at(c, game.tick + CR.heat.every)
  end
  if not entity then c.gone = game.tick; if not c.at then look_at(c, game.tick + CR.stay - CR.fade) end end
  return id
end

-- Hot again (melted by a beam, scripts/melt.lua): as hot as level (0 .. 1) of just fallen, cooling from there.
function CT.reheat(id, level)
  local c = storage.impact_craters and storage.impact_craters[id]
  local surface = c and game.surfaces[c.si]
  if not surface then return end
  local start = game.tick - math.floor((1 - level) * CR.heat.ticks)
  if not (c.heat and c.heat.valid) then
    local h = 32 / CR.heat.px
    c.heat = rendering.draw_sprite({ sprite = S.CRATER_PICTURE .. c.size .. "-heat", surface = surface, target = glow_spot(c),
      x_scale = h, y_scale = h, tint = { 0, 0, 0, 0 }, render_layer = "ground-layer-5", light_mode = "glow" })
    c.start = start
  elseif c.start < start then
    c.start = start
  end
  show_ground(c, game.tick)
  if c.rock and c.rock.valid then
    c.rock_start = math.max(c.rock_start or c.start, game.tick - math.floor((1 - level) * CR.heat.rock.ticks[c.size]))
    show_rock(c, game.tick)
  end
  look_at(c, game.tick + CR.heat.every)
end

-- The asteroid of a crater is gone: it goes too, in its time; at once where the ground is liquid now.
function CT.asteroid_gone(id)
  local c = storage.impact_craters and storage.impact_craters[id]
  if not c then return end
  local surface = game.surfaces[c.si]
  if not surface or U.is_liquid(surface, { x = c.x, y = c.y }) then CT.remove(id) return end
  c.entity, c.gone = nil, game.tick
  kill(c.rock); c.rock = nil
  look_at(c, c.heat and game.tick or game.tick + CR.stay - CR.fade)
end

-- A liquid comes up within r tiles of pos (scripts/reservoir.lua): the craters whose middle is in it go.
function CT.flooded(surface, x, y, r)
  for id, c in pairs(storage.impact_craters or {}) do
    if c.si == surface.index and (c.x - x) ^ 2 + (c.y - y) ^ 2 <= r * r then CT.remove(id) end
  end
end

-- One looked at: cooling, or fading. Sets when next (nothing: it only lies there).
local function step(id, c, tick)
  c.at = nil
  if not (c.sprite and c.sprite.valid) then CT.remove(id) return end -- (its surface gone)
  if c.heat or c.rock then
    if c.heat and not (c.heat.valid and show_ground(c, tick)) then kill(c.heat); c.heat = nil end
    if c.rock and not (c.rock.valid and show_rock(c, tick)) then kill(c.rock); c.rock = nil end
    if c.heat or c.rock then
      look_at(c, tick + CR.heat.every)
      return
    end
  end
  if c.gone then
    local left = c.gone + CR.stay - tick
    if left <= 0 then CT.remove(id) return end
    if left >= CR.fade then look_at(c, c.gone + CR.stay - CR.fade + 1) return end
    draw(c, left / CR.fade)
    look_at(c, tick + CR.fade_every)
  end
end

function CT.tick(tick)
  local at = storage.impact_crater_at
  if not at or tick < at then return end
  storage.impact_crater_at = nil
  for id, c in pairs(storage.impact_craters) do
    if c.at then
      if c.at <= tick then step(id, c, tick) else look_at(c, c.at) end
    end
  end
end

return CT
