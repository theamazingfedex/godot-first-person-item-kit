# Godot First-Person Item Kit

**Item Kit** (`addons/item_kit/`) is a GDScript addon for items defined in data files that a player picks up, carries, **throws** and **places**,
in one or more physics spaces, and through portals when
[Impossible Portals](https://github.com/theamazingfedex/gothrough-godot) is in the project.

- Items are `ItemDefinition` resources (`.tres`): a name, a model scene, mass, which surfaces they go on,
  traits, plain `tags` (`&"wheel"`, `&"roof_rack"`) other add-ons can match without knowing the kit, and an optional
  procedural generator. The catalog finds them by folder; nothing is registered in code.
- One node on your player (`ItemCarrier`) gives pick up, drop, throw (hold to charge) and placement with a
  preview, turning, a snap grid and placement rules.
- With Impossible Portals: loose items are travelers (they fall and fly through portals), and gazes, drops,
  throws and the placement preview go through portals, mirrors included.

Tested on Godot 4.7.2 (core) and 4.8-beta3 (core alone, and with Impossible Portals at gothrough-godot `3680d18`,
which has the opening test, graphics refresh, query exclusion and physics-space signal, and at the older `8f0ad32`,
which hasn't: the bridge falls back for each). Jolt Physics. The core needs no other addon, and runs with no errors or warnings without it.

Item Kit started in [gd-playground](https://github.com/theamazingfedex/gd-playground), whose van, items and player
run on it.

## Contents

- [Repository layout](#repository-layout)
- [Quick start](#quick-start)
- [Settings](#settings)
- [API](#api)
- [Impossible Portals](#impossible-portals)
- [License](#license)
- [Tests](#tests)

## Repository layout

| Path | What |
|---|---|
| `addons/item_kit/` | The addon: copy this folder into your project |
| `addons/item_kit/demo/` | A demo scene: a floor, a wall, three items and a first-person player (`demo.tscn`) |
| `addons/item_kit/tests/` | Headless checks (see [Tests](#tests)) |
| `tools/item_kit_check.sh` | Runs the checks in an empty temporary project |
| `project.godot` | This repository is a Godot project: open it and press F5 to play the demo |
| `LICENSE.md` | MIT |

## Quick start

1. Copy `addons/item_kit/` into your project (keep a copy of `LICENSE.md` with it, as the MIT License asks). Optionally enable **Item Kit** in *Project Settings → Plugins*:
   that only shows its settings in the editor; every setting has a default.
2. Make items: in the FileSystem dock, right-click a folder under `res://items/` → *New Resource* →
   `ItemDefinition`. Give it a display name and a scene: a model whose origin is the middle of the face that
   goes against a surface (a floor item's base), with meshes and `CollisionShape3D`s under any body.
   Use another folder by setting `item_kit/catalog/roots`.
3. On your `CharacterBody3D` player, add an **`ItemCarrier`** node and set its `eye` to your `Camera3D`.
4. Put items in the level: `ItemKit.of(self).spawn("crate", transform)` (by id, or pass the
   `ItemDefinition`). An `ItemKit` node is made under the current scene the first time something asks for
   it; you may also place one yourself (at the origin).
5. Portals (optional, Godot 4.8+): copy `addons/impossible_portals/` in too. Nothing else to do.

```text
Player (CharacterBody3D)
├── CollisionShape3D
├── Camera3D
│   └── PortalRenderer          (Impossible Portals, optional)
├── Traveler                    (Impossible Portals, optional; crossing_point = Camera3D)
└── ItemCarrier                 eye = Camera3D
```

`addons/item_kit/demo/demo.tscn` is a complete example (with Impossible Portals present it adds a portal pair).

### Controls (default actions, added at run time only if your input map lacks them)

| Action setting | Default | Does |
|---|---|---|
| `item_kit/input/interact` | E | Pick up what you look at; drop what you carry |
| `item_kit/input/primary` | Left mouse | Click: drop where it's shown (a flick of the view tosses it). Hold, then let go: throw, charged. In placement mode: place |
| `item_kit/input/place_mode` | F | Placement mode on/off while carrying |
| `item_kit/input/place_rotate` | R | Quarter turn |
| `item_kit/input/place_further` / `place_closer` | Wheel | Move the spot |
| `item_kit/input/place_grid` | G | Cycle the snap grid (off, 0.25, 0.5, 1 m) |
| `item_kit/input/place_cancel` | Right mouse | Leave placement mode |

Each setting holds an action **name**: point it at your own action to rebind.

**Multiplayer.** Only the peer with multiplayer authority over an `ItemCarrier` reacts to input and runs its
per-step work (aim prompt, placement ghost, throw charge), so remote players' carriers ignore your keys. Give each
player's carrier to its owning peer (`carrier.set_multiplayer_authority(peer_id)`, or set it on the player node
before the carrier is added). Offline every node is its own authority: single-player needs nothing. The verbs
(`take()`, `release()`, `place_held()`...) aren't guarded; replicating their effects is up to your game.

## Settings

| Setting | Default | Meaning |
|---|---|---|
| `item_kit/catalog/roots` | `["res://items"]` | Folders searched (with sub-folders) for `ItemDefinition`s |
| `item_kit/visuals/builder_script` | `""` | A script with `static func build(def, look) -> Node3D` that draws items; empty draws the model as authored (bodies removed; ghosts tinted) |
| `item_kit/physics/static_mask` | `1` | Layer bits of level geometry |
| `item_kit/physics/item_layer` | `4` | Layer bits item bodies are on |
| `item_kit/physics/interact_mask` | `5` | What gaze rays hit |
| `item_kit/bridges/impossible_portals` | `true` | Hook up to Impossible Portals when it's present |
| `item_kit/input/*` | `item_kit_*` | Action names (above) |

## API

| Class | What it is |
|---|---|
| `ItemDefinition` (Resource) | A kind of item: `display_name`, `category`, `scene` or `generator`, `attach` (FLOOR/WALL/CEILING), `mass`, `traits`, `tags`, `also_on_walls`, `id_override`. `id`, `has_tag(tag)`, `has_any_tag(tags)`, `collision_shapes()`, `corners()`, `radius()`, `marker(kind)`, `build_visual(look)`, `variant(values)`, `roll_values(seed)` |
| `ItemCategory`, `ItemTrait`, `ItemGenerator` (Resources) | Grouping; the base of your traits (values per copy, `describe()`); the base of procedural models |
| `ItemCatalog` (static) | `get_item(id)`, `all()`, `in_category()`, `categories()`, `register(def)`, `unregister(id)`, `reload()`, `clear()`. Items added with `register()` are kept across `reload()` (and win over a file of the same id found later) until `unregister()` or `clear()` |
| `ItemMarker` (Marker3D) | Marks a place in an item's scene (`kind`); read back with `ItemDefinition.marker(kind)` |
| `ItemKit` (Node3D) | `spawn`, `spawn_held`, `spawn_mounted`, `pick_up`, `drop`, **`throw`**, `place`, `mount`, `spot_for`, `fits`, `surface_frame`, `show_ghost`, `hide_ghost`, `ghost`, `show_owned_ghost`, `hide_owned_ghost`, `owned_ghost`, `item_from_hit`, `items_in`, `move_to_space`, `add_rule`, `add_passage`, `add_frame_provider`, `add_placement_host`, `remove_placement_host`, `placement_host_for`; signals `item_spawned`, `item_picked_up`, `item_dropped`, `item_thrown`, `item_placed`, `loose_body_built`, `item_changed_space`, `item_removed`, `item_mounted` |
| `ItemInstance` | One item: `definition`, `state` (LOOSE/FIXED/HELD/ATTACHED/MOUNTED), `space`, `body`, `visual`, `host` (who owns it while MOUNTED, or null), `data` (yours, kept across rebuilds), `has_tag(tag)` (its definition's; false without one) |
| `ItemCarrier` (Node) | The player's hands: `eye`, `reach`, throw and placement tuning; `held`, `take()`, `release()`, `drop_spot()`, `place_held()`, `gaze(distance, areas = false)` (`areas` true also hits `Area3D`s, such as a host's interaction areas, through portals and passages too); signal `prompt_changed`. Input and per-step work only on its multiplayer authority. Override `carrier_space()`, `eye_transform()`, `can_use_hands()`, `ghost_owner()` when needed |
| `ItemRay` (static) | `cast`/`trace`/`trace_through` through passages; each takes `areas := false` (last) to hit `Area3D`s as well as bodies |
| `ItemSpace` | A physics space items can be in. You need one only for a level part simulated in its own `World3D`. `cast(from, to, exclude, mask, areas)` takes and returns the space's own coordinates (mapped through `body_parent`'s global transform; `space_to_world()` / `hit_in_space(hit, xf)` do it). Overriding `cast()`? Keep that signature and honour `areas` (`collide_with_areas`) |
| `ItemPassage` | An opening rays and drops go through (`crossing`, `extra_hit`, `step`). Impossible Portals' portals are one (`ItemPortalPassage`) |
| `ItemCarryMath`, `PlacementMath` (static) | The pure maths: hold point, keeping drops clear of the body, swing and throw velocity, tap vs hold; surfaces, orientation, grid snapping |

**Mounted items.** `kit.mount(item, space, host = null)` fixes an item to a moving part of something your game owns (a vehicle's
door, a cart): it takes it from the hand (the carrier lets go), from what it was attached to, or from the world, frees
the kit's body and visual, and keeps it in `kit.items` as `MOUNTED` in `space` (default: the root space). The kit builds
**no** nodes for a mounted item: build your own (on `item_mounted`) and keep your state in `item.data`.
`kit.spawn_mounted(kind, space, values, host = null)` makes one straight into `MOUNTED` with no body first
(editor-placed parts, save loads; emits `item_spawned` then `item_mounted`). The optional `host` (who owns it, e.g. a
placement host, below) is kept in `item.host` and cleared when the item leaves `MOUNTED`. `carrier.take(item)` /
`kit.pick_up(item, hand)` take it back into the hand; free your own nodes for it then (on `item_picked_up`).

**Placement rules.** `kit.add_rule(func(ctx) -> String: ...)`: return why `ctx.spot` is refused, or `""`. `ctx` has
`item`, `spot` (`transform`, `normal`, `space`), `space` and `hit`. Built in: the item's surface kind, not on a loose
item, no overlap.

**Several physics spaces.** For a room simulated in its own `World3D` (a SubViewport with `own_world_3d`): make an
`ItemSpace(id, body_parent_in_that_world, visual_parent_in_the_drawn_scene)`, spawn into it, and write an
`ItemPassage` for the opening: `crossing()` for rays and drops, `step()` to hand loose items across
(`kit.move_to_space()`).

**Moving or tilted bodies (vehicles).** `spot_for()` decides which way is up from `kit.surface_frame(hit)`: the hit's
space's own axes (+Y up) unless the hit has a `frame` (a `Basis`) or a frame provider answers for it. A vehicle rolled
25° would otherwise have its walls refused as "not a wall"; give its basis and the surface test, the item's orientation
and the grid all follow the vehicle:

```gdscript
kit.add_frame_provider(func(hit: Dictionary) -> Variant:
	if hit.get("collider") == vehicle and hit.get("space", kit.root_space) == kit.root_space:
		return vehicle.global_basis
	return null) # no opinion: the space's frame
```

An `ItemSpace` whose `body_parent` is the vehicle body works in the vehicle's own coordinates: `fits()` maps them
through `body_parent.global_transform`, so the overlap test happens where the vehicle really is, and `place()` puts
items on it. `ItemSpace.cast()` does the same for rays: `from` / `to` are vehicle coordinates, the ray is cast where
the vehicle really is, and the hit's `position` / `normal` come back in vehicle coordinates, ready for `spot_for()`
(an `ItemRay` or `carrier.gaze()` in that space works the same way). Its axes are already the vehicle's, so it needs
no frame. (The root space is the kit at the origin,
unrotated, so nothing changes there.)

**Placement hosts (placing onto moving bodies).** `place()` fixes an item in the world, so on a moving vehicle it would
be left behind. Register the vehicle as a placement host and it takes the items placed on it instead, with the kit's own
placement mode unchanged (ghost, R turn, wheel distance, G grid, cancel):

```gdscript
kit.add_placement_host(host) # remove_placement_host(host) to stop

# The host: the body itself (a Node3D), or any object naming it with placement_body().
func placement_body() -> Node3D:
	return vehicle_body

# Optional: "" accepts, anything else refuses (shown as the prompt, with a red ghost).
func accepts_placement(item: ItemInstance, hit: Dictionary) -> String:
	return "" if item.definition.mass < 50.0 else "Too heavy for the rack"

# Take the item; false leaves it in the hand.
func place_item(item: ItemInstance, spot: Dictionary) -> bool:
	kit.mount(item, spot.space, self)
	var node := ItemKit.build_group_visual(item, ItemVisualsDefault.NORMAL) # plus shapes, if it should collide
	node.transform = spot.local_transform # in vehicle_body's frame
	vehicle_body.add_child(node)
	item.data.node = node
	return true
```

`spot_for()` finds the host from the hit's collider, walking up the tree to the nearest registered host body (override
`placement_host_for(hit)` to resolve hosts another way), and records `spot.host`, `spot.local_transform` (the spot in
the host body's frame) and `spot.hit` (the hit, with its collider and shape, so a host can find a sub-host such as a
roof rack whose shapes are merged into the vehicle body). Rules (`add_rule`) run first, then the host's
`accepts_placement()`. Unless the hit or a frame provider gives a frame, the host body's basis is the frame, so the
surface test and the grid follow a tilted vehicle. A spot on a fixed item still attaches to that item (no host). With
no host registered nothing changes. Hosts may later also answer `can_remove(item) -> String` and
`remove_item(item) -> bool` for items they own (`item.host`); the kit doesn't ask yet.

**The placement ghost.** `kit.show_ghost(item, t, valid, space = null)` / `kit.hide_ghost()` / `kit.ghost()` work as
they always did: one ownerless preview at `t` in the space's `visual_parent`. Each carrier shows its own with
`kit.show_owned_ghost(ghost_owner, item, t, valid, space = null, host = null)`, so two carriers (split screen) each
show theirs. An owned ghost hangs from, in this order:

1. the body of placement host `host` (pass `spot.host`), at `t` in that body's frame (`spot.local_transform`), so it
   stays locked to the aimed spot on a moving, turning vehicle even when the player stands beside it. Only when that
   body is drawn where the space's items are (`space.visuals_on_bodies()`, same `World3D`);
2. else `ghost_owner`, at `t` in the owner's frame (worked out on every call), so it moves with the player placing it;
3. else the space's `visual_parent` (as `show_ghost()`).

Its physics interpolation is reset on every call, reparenting included, so it never streaks.
`kit.hide_owned_ghost(ghost_owner)` / `kit.owned_ghost(ghost_owner)` hide / return one owner's ghost (null: the ownerless
one). `hide_ghost()` hides **every** ghost, owned ones too; `ghost()` is the ownerless ghost, else the most recently
shown one. `ItemCarrier` uses the owned variants with `ghost_owner()` (default: the body it's a child of; override to
use the eye or a node of your own) and its spot's host; if `ghost_owner()` returns null it calls `show_ghost()` /
`hide_ghost()` as before.

**Overriding the ghost in a subclass:** an `ItemKit` subclass that overrides `show_ghost()` or `hide_ghost()` does
**not** see the carriers' owned ghosts unless it also overrides `show_owned_ghost()` / `hide_owned_ghost()` (or its
carriers return null from `ghost_owner()`, which routes them back through `show_ghost()`). The old signatures are
unchanged, so such overrides still compile.

## Impossible Portals

`ItemPortalsBridge` runs when an `ItemKit` is ready, if `Portal` and `Traveler` are in the project's global class
list from `addons/impossible_portals`. It never names their classes in code, so Item Kit parses without them.

- Loose item bodies get a `Traveler` whose `graphics` is the item's visual. For items sliced cleanly at the plane,
  use Impossible Portals' traveler shader in your item scenes (it has no automatic material conversion); otherwise
  they cross correctly and poke through the plane while straddling.
- **Rays** (gaze, drop, throw, placement preview) go through portals with each portal's `intersect_segment(from, to,
  true)` (the drawn opening, so a gaze stops at the frame you see), continued with `transform_through()`; mirrors
  front only; nothing through inactive portals or impassable mirrors.
- **Query exclusion:** `ItemKit.body_rids(body)` is the body's `Traveler.query_rids()` (the body, its world stand-in
  and its proxies), built fresh for each query. `ItemCarrier.exclude()` and the placement overlap test use it, so a
  carrier or item straddling a portal never hits itself.
- **Physics space:** `ItemKit.body_space_state(body)` is the body's `Traveler.current_direct_space_state()` (a portal
  physics space while it straddles), fetched again after `physics_space_changed`.
- **Held items:** a carrier whose hand is under its `Traveler`'s `graphics` has it `refresh_graphics()` once when it
  picks something up and once when it lets go (drop, throw, place), with the held visual taken out of the hand
  first, so the held item is sliced and cloned with the carrier.
- Ray hits on a straddling body's stand-ins and proxies name the body itself, so `item_from_hit()` works mid-crossing.
- **Older copies of Impossible Portals** (without those members) still work: the bridge checks `has_method` /
  `has_signal` and falls back to its own opening test, the body's own RID, the world's space, and re-assigning
  `graphics`.

Known limit: a drop through a **moving** portal maps the velocity by the portal pair's rotation only (not the portals'
own velocity).

## License

Item Kit is released under the MIT License, see [LICENSE.md](LICENSE.md).

## Tests

`tools/item_kit_check.sh` copies `addons/item_kit/` into an empty temporary project and runs every
`addons/item_kit/tests/*_check.gd` headless, each capped at 60 s. Run it from the repository root with bash (Git Bash
on Windows) and a Godot console binary:

```bash
GODOT=/path/to/godot tools/item_kit_check.sh
CHECKS="runtime_check carrier_check" GODOT=/path/to/godot tools/item_kit_check.sh
# With Impossible Portals (Godot 4.8+): point EXTRA_ADDONS at its addons/impossible_portals folder.
EXTRA_ADDONS=/path/to/gothrough-godot/addons/impossible_portals GODOT=/path/to/godot4.8 tools/item_kit_check.sh
```

Without `EXTRA_ADDONS` the run is the permanent guard that Item Kit works with no portals addon: it also fails on any
error or warning mentioning portals or travelers.

| Check | Covers |
|---|---|
| `settings_check` | Defaults, project values, input actions added only when missing |
| `data_check` | Catalog roots, duplicates, `.remap`, `register` (kept across `reload`), `id_override`, markers, default and custom visual builders |
| `placement_math_check` | Surfaces, orientation, grid direction, snapping |
| `carry_math_check` | Hold point, clear of body, swing and throw, tap vs hold |
| `runtime_check` | Spawn, pick up, drop, throw, place; spots and rules; a second `World3D` space; rays through a passage |
| `placement_host_check` | Placement hosts on a moving, tilted `RigidBody3D` through the carrier's controls: no host unchanged (and left behind), rules then host refusals, a refused hand-over kept in the hand, turn/wheel/grid, the item riding the body; a host body inside a moved, turned space (`ItemSpace.cast()` hits); `mount`/`spawn_mounted` host |
| `carrier_check` | A `CharacterBody3D` adopting `ItemCarrier`, driven by input events; with a multiplayer peer, a carrier owned by another peer ignores input and per-step work |
| `portal_bridge_check` | Bridge off without Impossible Portals; with it, rays and a thrown item through portals, mirrors, two-sided backs; the opening test against the fallback; one graphics refresh per pick-up and release; a straddling carrier not hitting itself; queries following the physics space (new API, or the fallbacks with older copies) |
| `demo_check` | The demo scene |

Each check has negative controls (inputs it must reject).
