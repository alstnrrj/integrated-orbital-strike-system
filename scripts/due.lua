-- Rods and thunderstrikes on their way down, and the rings of the rods' shockwaves, filed by the
-- tick they land on (go by on), so each tick only looks at the ones landing then.
-- storage.strikes / storage.bolts / storage.waves: { [id] = record }; storage.due[kind]: { [tick] = { id, ... } }.
local D = {}
local KINDS = { "strikes", "bolts", "waves", "crack_ends" }

function D.init()
  storage.strikes = storage.strikes or {}
  storage.bolts = storage.bolts or {}
  storage.waves = storage.waves or {}
  storage.due = storage.due or { strikes = {}, bolts = {} }
  storage.due.waves = storage.due.waves or {}
  storage.crack_ends = storage.crack_ends or {}
  storage.due.crack_ends = storage.due.crack_ends or {}
  storage.next_due_id = storage.next_due_id or 0
end

-- Files a record to land on its impact_tick (or the next tick, if that has passed).
function D.add(kind, record)
  storage.next_due_id = storage.next_due_id + 1
  local id = storage.next_due_id
  record.due_id = id
  -- (a kind new since the save was made, before on_configuration_changed has run)
  storage[kind] = storage[kind] or {}
  storage.due[kind] = storage.due[kind] or {}
  storage[kind][id] = record
  local t = math.max(record.impact_tick, game.tick + 1)
  local buckets = storage.due[kind]
  local list = buckets[t]
  if not list then list = {}; buckets[t] = list end
  list[#list + 1] = id
end

-- Takes out the records landing on this tick, in the order they were filed. The tick's list is
-- removed first, so whatever is filed while they land (by this mod or others) goes elsewhere.
function D.take(kind, tick)
  local buckets = storage.due[kind]
  if not buckets then return nil end
  local ids = buckets[tick]
  if storage.due_sweep then
    -- after loading an older save: anything that should already have landed lands now
    for t, list in pairs(buckets) do
      if t < tick then
        ids = ids or {}
        for _, id in pairs(list) do ids[#ids + 1] = id end
        buckets[t] = nil
      end
    end
  end
  if not ids then return nil end
  buckets[tick] = nil
  local records = storage[kind]
  local out = {}
  for _, id in ipairs(ids) do
    local r = records[id]
    if r then
      records[id] = nil
      out[#out + 1] = r
    end
  end
  return out
end

-- Older saves kept plain lists: file them again (from on_configuration_changed).
function D.migrate()
  if storage.due_version == 1 then return end
  local old = {}
  for _, kind in pairs(KINDS) do old[kind] = storage[kind] or {} end
  storage.strikes, storage.bolts, storage.waves, storage.crack_ends, storage.due = {}, {}, {}, {}, nil
  D.init()
  for _, kind in pairs(KINDS) do
    for _, r in pairs(old[kind]) do D.add(kind, r) end
  end
  storage.due_version = 1
end

-- Whether anything is still on its way down.
function D.any(kind) return next(storage[kind]) ~= nil end

return D
