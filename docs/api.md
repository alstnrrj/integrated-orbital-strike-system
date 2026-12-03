# Orbital Integrated Strike System: API for other mods

The mod raises custom events and has a small remote interface, so other mods can react to strikes,
order one with the force's weapons, or bring one down of their own.
Interface name: `integrated-orbital-strike-system`.

No other mod uses this yet, so it may still change. If you build on it, please say so in the mod
portal discussion, and it will be kept stable from then on.

| Weapon | Name here | Events | Can be ordered | Can be spawned |
|---|---|---|---|---|
| K.O.M.E.T. impact rods | `"kinetic"` | fired, impact | yes | yes |
| Induced thunderstrikes and red sprites | `"thunder"` | fired, impact | yes | yes |
| C.H.E.L.I.O.S. beams | | started, stopped | no | no |

## Events

Get the event ids in `on_init` and `on_load`, like any other mod's event ids:

```lua
local function hook()
  local iface = remote.interfaces["integrated-orbital-strike-system"]
  if not (iface and iface.get_event_ids) then return end
  local ids = remote.call("integrated-orbital-strike-system", "get_event_ids")
  script.on_event(ids.on_strike_fired, function(e)
    -- e.weapon, e.surface_index, e.position, e.impact_tick, ...
  end)
end
script.on_init(hook)
script.on_load(hook)
```

| Event | When |
|---|---|
| `on_strike_ordered` | An order of rods or thunderstrikes is made: by a player, by an automatic strike, or through `order_strike`. |
| `on_strike_fired` | One shot leaves its building (or is spawned). |
| `on_strike_impact` | That shot lands. |
| `on_beam_started` | The beams of a C.H.E.L.I.O.S. order fire for the first time. |
| `on_beam_stopped` | That order is over. |

### `on_strike_ordered`

| Field | |
|---|---|
| `order_id` | Number of the order. |
| `force_index` | The force that ordered it. |
| `planet` | Name of the planet struck. |
| `surface_index` | The planet's surface. |
| `weapon` | `"kinetic"` or `"thunder"`. |
| `ammo` | Kinetic: the rod's item name (`"iosys-carbon-steel-impact-rod"`, `"iosys-tungsten-impact-rod"`). Thunder: `"blue"` (thunderstrike) or `"red"` (red sprite). |
| `quality` | Kinetic: the rod quality asked for, or `nil` for any. Thunder: `nil`. |
| `targets` | Array of `{ x, y }`: where each shot is to land. Read it, do not change it. |
| `player_index` | The player who ordered it, or `nil`. |
| `mode` | `"single"` (one point), `"enemy"` (an area, enemies only) or `"full"` (an area, everything). |

### `on_strike_fired` and `on_strike_impact`

| Field | |
|---|---|
| `weapon` | `"kinetic"` or `"thunder"`. |
| `ammo` | As above: the rod's item name, or `"blue"` / `"red"`. |
| `quality` | Kinetic: the name of the quality of the rod fired. Thunder: `nil`. |
| `surface_index` | The surface struck. |
| `position` | `{ x, y }`: where it lands. |
| `force_index` | The force that fired. |
| `impact_tick` | The tick it lands (a rod falls for about ten seconds, a thunderstrike comes after three). |
| `order_id` | The order it belongs to. `nil` for a spawned strike. |
| `blocked` | Thunder, on impact: `true` when a lightning rod or collector caught the strike. |
| `scripted` | `true` for a strike another mod spawned (`spawn_strike`), otherwise `nil`. |

The mod's damage has no cause entity, so enemies do not retaliate against it on their own. A mod
that wants them to react can use `on_strike_fired` or `on_strike_impact`.

### `on_beam_started` and `on_beam_stopped`

A beam is not one shot: it comes down, moves and goes on hitting until its order is over. One
order is told of once each way, whatever number of beams it has side by side:

- `on_beam_started` when its beams first deal damage (after the aim circle has brightened).
- `on_beam_stopped` when the order is over. An area order that rests (while its player holds a beam
  of their own, or the photon cannons are taken by other orders) is not over: nothing is raised
  until it really ends. An order that never fired raises neither event.

| Field | |
|---|---|
| `beam_id` | Number of the order: the same in both events and in `get_beams`. |
| `force_index` | The force that fires. |
| `surface_index`, `planet` | The surface struck and its planet's name. |
| `mode` | `"hold"` (a player holding the beam down), `"sweep"` (an area swept once) or `"hunt"` (the enemies in an area hunted). |
| `auto` | `true` when the automatic strikes fire it (always a hunt). |
| `player_index` | The player whose order it is. `nil` for the automatic strikes. |
| `position` | `{ x, y }`: the middle of its beams: where they came down, and in `on_beam_stopped` where they were last. |
| `area` | `{ left_top = { x, y }, right_bottom = { x, y } }` of a player's sweep or hunt. `nil` for a hold and for the automatic strikes. |

There is no event while a beam moves. Ask `get_beams` when you need to know where the beams are.

## Remote interface

### `get_event_ids()`
Returns `{ on_strike_ordered = id, on_strike_fired = id, on_strike_impact = id, on_beam_started = id, on_beam_stopped = id }`.

### `order_strike(params)`
Orders a strike as if the force had aimed it. It needs the force's own weapons, ready and in orbit
of that planet: nothing is fired for free. With the strike queue researched, shots that cannot fire
now wait in the queue; otherwise they are dropped. Returns the order id, or `nil` and a reason.

```lua
local id, err = remote.call("integrated-orbital-strike-system", "order_strike", {
  force = "player",              -- a LuaForce or its name
  surface = "nauvis",            -- a LuaSurface, its name or index; must be a planet's surface
  position = { x = 120, y = -40 }, -- one shot here ...
  -- area = { { 100, -60 }, { 140, -20 } }, -- ... or a grid of shots over an area
  weapon = "kinetic",            -- "kinetic" (default) or "thunder"
  ammo = "iosys-tungsten-impact-rod", -- kinetic: a rod's item name (default: the carbon steel rod); thunder: "blue" or "red"
  quality = "normal",            -- kinetic only, optional: nil takes any quality
  mode = "enemy",                -- with an area: "enemy" (default) or "full"
})
```

- An area is cut down to the mod's largest side for one order.
- Reasons it returns `nil`: `"invalid force or surface"`, `"not a planet surface"`, `"unknown weapon"`,
  `"unknown ammo"`, `"position or area required"`, `"not generated"`, `"queue-full"`, `"no-targets"`.
- A position where the map's ground has not been generated yet is refused (`"not generated"`); an
  area leaves such targets out. Generate the chunks yourself first if you need to strike there.
- A red sprite (`ammo = "red"`) falls back to a normal thunderstrike when the force has not researched it.

### `spawn_strike(params)`
Brings one strike down with none of the force's buildings, ammo or power: a strike of your mod's
own (a scenario's bombardment, an item that calls one in, an enemy's weapon). It warns, falls and
lands like any other, and raises `on_strike_fired` and `on_strike_impact` with `scripted = true`.
Returns the tick it lands, or `nil` and a reason.

```lua
local impact_tick, err = remote.call("integrated-orbital-strike-system", "spawn_strike", {
  force = "player",              -- a LuaForce or its name: whose strike it is (who it hurts)
  surface = "nauvis",            -- a LuaSurface, its name or index; must be a planet's surface
  position = { x = 120, y = -40 },
  weapon = "kinetic",            -- "kinetic" (default) or "thunder"
  ammo = "iosys-tungsten-impact-rod", -- kinetic: a rod's item name (default: the carbon steel rod); thunder: "blue" (default) or "red"
  damage_multiplier = 1,         -- optional, 0 or more
})
```

| | Damage at `damage_multiplier = 1` |
|---|---|
| Carbon steel rod | A rod of normal quality: 7,500 physical + 5,000 impact in its core, 300 around it. |
| Tungsten rod | A rod of normal quality: 30,000 physical + 20,000 impact in its core, 1,000 around it. |
| `"blue"` | A thunderstrike of a core with no coils: 300 electric. |
| `"red"` | A red sprite: 450 electric, a wider strike. |

- Only the damage is multiplied: the radius, the fall and the effects stay those of the rod or bolt.
- The force's damage research for that weapon counts on top, as for its own strikes (a force with
  none has no bonus). A thunderstrike also chains to nearby enemies when the force has that research.
- Research is not asked for: a red sprite comes down whether the force has researched it or not.
- A spawned strike is left off the mod's kill records and gives no achievements or research.
- Reasons it returns `nil`: `"params required"`, `"invalid force or surface"`, `"not a planet surface"`,
  `"position required"`, `"invalid damage_multiplier"`, `"not generated"` (the map's ground there has
  not been generated yet: generate the chunks first), `"unknown ammo"`, `"unknown weapon"` (also when
  that weapon is turned off in the startup settings).

### `get_status(force, planet)`
`force`: a LuaForce or its name; `planet`: the planet's name. Returns

```lua
{ kinetic_ready = n, thunder_ready = n, queued = n }
```

the impact rod shots and thunderstrikes ready to fire over that planet now, and the shots still
waiting in the force's orders there. `nil` for an unknown force.

### `get_beams(force, planet)`
The C.H.E.L.I.O.S. orders of the force over that planet that have begun (`on_beam_started`) and are
not over, by `beam_id`. `nil` for an unknown force, an empty array when there are none. Each has
the fields of `on_beam_started`, and:

| Field | |
|---|---|
| `resting` | `true` while an area order that has fired waits to go on (see `on_beam_stopped`). It has no beams then. |
| `beams` | Array of `{ position = { x, y }, radius = n }`: each beam of the order now. |
