-- What the construction sites share (the L.U.M.E.N. predictor's, scripts/predictor.lua, and the
-- C.H.E.L.I.O.S. condenser's, scripts/condenser_site.lua): an assembler whose recipe makes a hidden
-- "done" item, the building it stands for put in its place, and things given back to the hub.
local SITE = {}

function SITE.hub_inventory(surface)
  local platform = surface.platform
  local hub = platform and platform.hub
  return hub and hub.valid and hub.get_inventory(defines.inventory.hub_main) or nil
end

-- Puts stacks into the platform's hub; what does not fit falls next to the building. Stacks named
-- skip (a site's "done" item) are left out.
function SITE.give(surface, position, force, stacks, skip)
  local inv = SITE.hub_inventory(surface)
  for _, st in pairs(stacks) do
    if st.name ~= skip and st.count > 0 then
      local stack = { name = st.name, count = st.count, quality = st.quality }
      local put = inv and inv.insert(stack) or 0
      if put < stack.count then
        stack.count = stack.count - put
        surface.spill_item_stack({ position = position, stack = stack, force = force })
      end
    end
  end
end

-- The entity in the same place as another one (which is gone after this), with its share of health.
-- direction (optional): which way the new one faces.
function SITE.replace(entity, name, quality, direction)
  local surface, position, force = entity.surface, entity.position, entity.force
  local ratio = entity.get_health_ratio()
  entity.destroy()
  local new = surface.create_entity({
    name = name, position = position, force = force, quality = quality, direction = direction,
    create_build_effect_smoke = false,
  })
  if new and ratio < 1 then new.health = new.max_health * ratio end
  return new
end

-- Whether the hub has room for the stacks (each kind in empty slots: on the safe side).
function SITE.fits(inv, stacks)
  local slots = 0
  for _, st in pairs(stacks) do
    slots = slots + math.ceil(st.count / prototypes.item[st.name].stack_size)
  end
  if slots == 0 then return true end
  if #stacks == 1 and inv.get_insertable_count(stacks[1]) >= stacks[1].count then return true end
  return inv.count_empty_stacks() >= slots
end

-- (the done item has the quality of the recipe, and a count by name only sees the normal ones: so
-- whether anything is in the output, which holds nothing else)
function SITE.step_done(e)
  local out = e.get_output_inventory()
  return out ~= nil and not out.is_empty()
end

-- The quality one level below (the one whose next is it), or nil.
function SITE.previous_quality(name)
  for _, q in pairs(prototypes.quality) do
    if q.next and q.next.name == name then return q.name end
  end
  return nil
end

-- The players who have this entity's window open.
function SITE.viewers(e)
  local list = {}
  for _, player in pairs(e.force.players) do
    if player.opened == e then list[#list + 1] = player end
  end
  return list
end

return SITE
