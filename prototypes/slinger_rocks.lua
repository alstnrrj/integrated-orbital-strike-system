-- Asteroid Slinger: the rocks an asteroid leaves where it lands (scripts/slinger.lua SL.leave_rocks).
-- Read in data-final-fixes once every mod has added its asteroids. For each material (the chunk an
-- asteroid breaks into at last), three of the game's rocks are copied (S.SLINGER.rocks.kinds): their
-- pictures as they are (no picture of our own), tinted by the material (the game's four; the other
-- mods' are left untinted), mined for what the chunk is crushed into (or the chunk itself; stone if
-- there is no chunk). Returns { [asteroid name] = chunk name or "none" } for the mod data.
local S = require("shared")
local R = S.SLINGER.rocks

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

-- What a chunk is crushed into: the items of the crushing recipes that take only it, less chunks.
local function crushed(item, chunks)
  local out, seen = {}, {}
  for _, r in pairs(data.raw.recipe) do
    local crushing = r.category == "crushing" or has(r.categories, "crushing")
    local ing = r.ingredients
    if crushing and ing and #ing == 1 and ing[1].name == item then
      for _, res in ipairs(r.results or {}) do
        local n = res.name
        if n and res.type ~= "fluid" and not chunks[n] and not seen[n] and data.raw.item[n] then
          seen[n] = true
          out[#out + 1] = n
        end
      end
    end
  end
  table.sort(out)
  return out
end

return function()
  -- every asteroid a dock holds, and its chunk
  local of, chunks = {}, {}
  for name, a in pairs(data.raw.asteroid or {}) do
    if S.asteroid_size(radius_of(a.collision_box)) then
      local c = chunk_of(name)
      of[name] = c or "none"
      if c then chunks[c] = true end
    end
  end
  if not next(of) then return nil end
  local items = {}
  for c in pairs(chunks) do local i = chunk_item(c); if i then items[i] = true end end
  local done, list = {}, {}
  for _, c in pairs(of) do
    if not done[c] then
      done[c] = true
      local item = c ~= "none" and chunk_item(c) or nil
      local gives = item and crushed(item, items) or {}
      local own = not gives[1] -- (nothing crushed from it: the chunk itself, or stone)
      if own then gives = { item or "stone" } end
      local tint = R.tint[c]
      local name_of = tint and { "iosys-asteroid-rock." .. c } or
        (item and { "iosys-asteroid-rock.other", { "item-name." .. item } } or { "iosys-asteroid-rock.none" })
      for kind, k in pairs(R.kinds) do
        local base = data.raw["simple-entity"][k.from]
        if base then
          local e = table.deepcopy(base)
          e.name = S.ASTEROID_ROCK .. kind .. "-" .. c
          e.localised_name = name_of
          e.localised_description = nil
          e.autoplace = nil
          e.hidden_in_factoriopedia = true
          e.factoriopedia_alternative = k.from
          local amount = (own and item) and k.chunks or k.amount
          local results = {}
          for _, n in ipairs(gives) do results[#results + 1] = { type = "item", name = n, amount = amount } end
          e.minable = e.minable or { mining_time = 2 }
          e.minable.result = nil
          e.minable.count = nil
          e.minable.results = results
          if tint then
            local t = { r = tint[1] / 255, g = tint[2] / 255, b = tint[3] / 255, a = 1 }
            for _, p in ipairs(e.pictures or {}) do
              if p.layers then
                for _, l in ipairs(p.layers) do if not l.draw_as_shadow then l.tint = t end end
              else
                p.tint = t
              end
            end
          end
          list[#list + 1] = e
        end
      end
    end
  end
  if list[1] then data:extend(list) end
  return of
end
