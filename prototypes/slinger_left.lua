-- Asteroid Slinger: the asteroid left in the ground where it lands (S.SLINGER.left; scripts/slinger.lua
-- SL.leave). Read in data-final-fixes once every mod has added its asteroids. For every asteroid a
-- dock may hold:
--   S.ASTEROID_LEFT .. name                       a rock (simple-entity) with the asteroid's own pictures
--     -- the ones the dock holds it with (prototypes/slinger_sprites.lua: the baked looks in the same
--     order, so the script's look is its graphics variation; another mod's: its first picture) --
--     mined for what its chunk is crushed into, a carbonic one taking pollution away;
--   and in the liquid of its crater (a lake ran into it):
--   S.ASTEROID_LEFT .. "sunk-" .. name            the same rock standing out of the liquid, its pictures
--     tinted (L.sunk_tint); no landfill or foundation can be laid where it stands (its collision mask:
--     ground tiles), so it is mined from the shore. (Until 2026-12-15 it lay under the liquid -- a
--     corpse's underwater_patch -- which deep water hides altogether: user.)
-- Both are named after the asteroid ("... (fallen)", "... (sunken)") and stand with the game's rocks in
-- the map editor; as wide as their picture (the baked looks' outline, prototypes/slinger_shapes.lua),
-- their body 0.8 of it (user, 2026-12-15: the game asteroid's own box was smaller than the picture).
local S = require("shared")
local SHAPES = require("prototypes.slinger_shapes")
local L = S.SLINGER.left

local function radius_of(box)
  if not box then return nil end
  local lt, rb = box[1] or box.left_top, box[2] or box.right_bottom
  if not (lt and rb) then return nil end
  local x1, y1 = lt[1] or lt.x, lt[2] or lt.y
  local x2, y2 = rb[1] or rb.x, rb[2] or rb.y
  return math.max(math.abs(x1), math.abs(y1), math.abs(x2), math.abs(y2))
end

local function effects(t)
  if not t then return {} end
  if t.type then return { t } end
  return t
end

-- The chunk an asteroid breaks into at last: down its smaller asteroids to the chunk (nil: none).
local function chunk_of(name, seen)
  seen = seen or {}
  if seen[name] then return nil end
  seen[name] = true
  local a = data.raw.asteroid[name]
  if not a then return nil end
  for _, e in ipairs(effects(a.dying_trigger_effect)) do
    if e.type == "create-asteroid-chunk" and e.asteroid_name then return e.asteroid_name end
  end
  for _, e in ipairs(effects(a.dying_trigger_effect)) do
    if e.type == "create-entity" and e.entity_name and data.raw.asteroid[e.entity_name] then
      local c = chunk_of(e.entity_name, seen)
      if c then return c end
    end
  end
  return nil
end

-- The item of a chunk (the chunk's own name, as the game's are).
local function chunk_item(chunk)
  local c = data.raw["asteroid-chunk"] and data.raw["asteroid-chunk"][chunk]
  local m = c and c.minable
  local n = m and (m.result or (m.results and m.results[1] and m.results[1].name))
  if n and data.raw.item[n] then return n end
  if data.raw.item[chunk] then return chunk end
  return nil
end

local function has(list, v)
  for _, x in ipairs(list or {}) do if x == v then return true end end
  return false
end

-- What one chunk is crushed into: { { name, amount }, ... } of the crushing recipe taking only it that
-- gives the most kinds of things (the game's advanced crushing: iron ore 10 and copper ore 4), then
-- the most of them; chunks left out. Empty: no such recipe.
local function crushed(item, chunks)
  local best, best_kinds, best_sum = {}, 0, 0
  local names = {}
  for name in pairs(data.raw.recipe) do names[#names + 1] = name end
  table.sort(names) -- (the same pick whatever order the game holds them in)
  for _, name in ipairs(names) do
    local r = data.raw.recipe[name]
    local crushing = r.category == "crushing" or has(r.categories, "crushing")
    local ing = r.ingredients
    if crushing and ing and #ing == 1 and ing[1].name == item then
      local out, sum = {}, 0
      for _, res in ipairs(r.results or {}) do
        local n = res.name
        local amount = res.amount or ((res.amount_min or 0) + (res.amount_max or 0)) / 2
        if n and res.type ~= "fluid" and not chunks[n] and data.raw.item[n] and amount > 0 then
          out[#out + 1] = { name = n, amount = amount * (res.probability or 1) }
          sum = sum + amount
        end
      end
      if #out > best_kinds or (#out == best_kinds and sum > best_sum) then best, best_kinds, best_sum = out, #out, sum end
    end
  end
  return best
end

-- The pictures a dock holds it with (prototypes/slinger_sprites.lua, the same order): { filename, width,
-- height, scale, tint }.
local function pictures_of(a)
  local v = a.graphics_set and a.graphics_set.variations
  local list = v and (v[1] and v or { v }) or {}
  local out = {}
  local function one(tex, file)
    return { filename = file or tex.filename, size = tex.size, width = tex.width, height = tex.height,
      scale = tex.scale or 0.5, tint = tex.tint }
  end
  for _, var in ipairs(list) do
    local tex = var.color_texture
    local baked = tex and tex.filename and SHAPES[tex.filename]
    if baked then
      for _, file in ipairs(baked.files) do out[#out + 1] = one(tex, file) end
    end
  end
  if not out[1] then
    local tex = list[1] and list[1].color_texture
    if tex and tex.filename then out[1] = one(tex) end
  end
  return out
end

-- How far its pictures reach from the middle, in tiles (the mean of the baked looks' outlines), or nil.
local function reach_of(a)
  local v = a.graphics_set and a.graphics_set.variations
  local list = v and (v[1] and v or { v }) or {}
  local sum, n = 0, 0
  for _, var in ipairs(list) do
    local tex = var.color_texture
    local baked = tex and tex.filename and SHAPES[tex.filename]
    for _, d in ipairs(baked and baked.edges or {}) do sum, n = sum + d, n + 1 end
  end
  return n > 0 and sum / n or nil
end

local function copy(t)
  local c = {}
  for k, v in pairs(t) do c[k] = v end
  return c
end

return function()
  local rock = data.raw["simple-entity"] and data.raw["simple-entity"]["huge-rock"]
  if not rock then return end
  -- every asteroid a dock holds, and its chunk
  local of, chunks = {}, {}
  for name, a in pairs(data.raw.asteroid or {}) do
    local size = S.asteroid_size(radius_of(a.collision_box))
    if size then
      local c = chunk_of(name)
      of[name] = { size = size, chunk = c }
      local item = c and chunk_item(c)
      if item then chunks[item] = true end
    end
  end
  local pollutants = data.raw["airborne-pollutant"] or {}
  local list = {}
  for name, o in pairs(of) do
    local a = data.raw.asteroid[name]
    local pics = pictures_of(a)
    if pics[1] then
      local size = o.size
      local lo, hi = L.chunks[size][1], L.chunks[size][2]
      local item = o.chunk and chunk_item(o.chunk) or nil
      local gives = item and crushed(item, chunks) or {}
      if not gives[1] then gives = { item and { name = item, amount = 1 } or { name = "stone", amount = L.stone } } end
      local results = {}
      for _, g in ipairs(gives) do
        results[#results + 1] = { type = "item", name = g.name,
          amount_min = math.max(1, math.floor(g.amount * lo + 0.5)), amount_max = math.max(1, math.floor(g.amount * hi + 0.5)) }
      end
      local r = radius_of(a.collision_box)
      -- (the picture's own reach; another mod's with no baked look: a little over its box)
      local reach = reach_of(a) or r * 1.15
      local own_name = a.localised_name or { "entity-name." .. name }
      local e = table.deepcopy(rock)
      e.name = S.ASTEROID_LEFT .. name
      e.localised_name = { "iosys-gui.asteroid-left", own_name }
      e.localised_description = nil
      e.subgroup = "grass"
      e.order = "z[iosys]-a[left]-" .. name
      e.icon, e.icons, e.icon_size = a.icon, a.icons, a.icon_size
      e.autoplace = nil
      e.hidden_in_factoriopedia = true
      e.factoriopedia_alternative = nil
      e.flags = { "placeable-neutral", "placeable-off-grid" }
      e.max_health = L.health[size]
      e.minable = { mining_time = L.mining_time[size], results = results,
        mining_particle = rock.minable and rock.minable.mining_particle or nil }
      e.collision_box = { { -reach * 0.8, -reach * 0.8 }, { reach * 0.8, reach * 0.8 } }
      e.selection_box = { { -reach, -reach }, { reach, reach } }
      e.map_generator_bounding_box = nil
      e.picture, e.animations, e.lower_pictures = nil, nil, nil
      e.pictures = {}
      for i, p in ipairs(pics) do
        local shade = copy(p)
        shade.draw_as_shadow = true
        shade.shift = { r * 0.2, r * 0.12 }
        e.pictures[i] = { layers = { shade, p } }
      end
      -- (a carbonic one: what is left of it takes pollution and spores away, as a tree; by its weight)
      local mass = S.SLINGER.mass_of[name]
      if mass and name:find("carbonic", 1, true) then
        local per_second = -(mass / 1000) * L.absorb / 60
        e.emissions_per_second = {}
        for _, kind in ipairs({ "pollution", "spores" }) do
          if pollutants[kind] then e.emissions_per_second[kind] = per_second end
        end
        if not next(e.emissions_per_second) then e.emissions_per_second = nil end
      end
      list[#list + 1] = e
      -- (under the liquid of its crater: a huge one, and a big one with the catalyst)
      if size == "huge" or size == "big" or size == "medium" then
        local sunk = table.deepcopy(e)
        sunk.name = S.ASTEROID_LEFT .. "sunk-" .. name
        sunk.localised_name = { "iosys-gui.asteroid-sunk", own_name }
        sunk.order = "z[iosys]-b[sunk]-" .. name
        -- (in the way of ground tiles laid there -- landfill, foundation -- and of what is built; not of
        -- the liquid it stands in)
        sunk.collision_mask = { layers = { ground_tile = true, object = true } }
        local t = L.sunk_tint
        for i, pic in ipairs(sunk.pictures) do
          local p = pic.layers[2]
          local own = p.tint
          p.tint = { t[1] * (own and (own.r or own[1]) or 1), t[2] * (own and (own.g or own[2]) or 1),
            t[3] * (own and (own.b or own[3]) or 1), own and (own.a or own[4]) or 1 }
        end
        list[#list + 1] = sunk
      end
    end
  end
  if list[1] then data:extend(list) end
end
