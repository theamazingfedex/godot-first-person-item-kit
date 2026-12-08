# Godot First-Person Item Kit

**Item Kit** (`addons/item_kit/`) is a GDScript addon for items defined in data files that a player picks up, carries, **throws** and **places**,
in one or more physics spaces, and through portals when
[Impossible Portals](https://github.com/theamazingfedex/gothrough-godot) is in the project.

- Items are `ItemDefinition` resources (`.tres`): a name, a model scene, mass, which surfaces they go on,
  traits, plain `tags` (`&"wheel"`, `&"roof_rack"`) other add-ons can match without knowing the kit, and an optional
  procedural generator. The catalog finds them by folder; nothing is registered in code.
- One node on your player (`ItemCarrier`) gives pick up, drop, throw (hold to charge), placement with a
  preview, turning, a snap grid and placement rules (placed items are fixed in place, or set down loose, per item or
  project-wide), **stacking** (stackable items snap centred onto each other: tyres, crates, plates), and a removal
  mode for taking fixed, attached and mounted items off what they're on.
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
- [API](#api) ([Loose placement](#loose-placement), [Stacking](#stacking))
- [Localization](#localization)
- [Impossible Portals](#impossible-portals)
- [License](#license)
- [Tests](#tests)

## Repository layout

| Path | What |
|---|---|
| `addons/item_kit/` | The addon: copy this folder into your project |
| `addons/item_kit/i18n/` | The language file (`item_kit.en.csv`) holding every text the kit shows, and `ItemKitText` (see [Localization](#localization)) |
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

Gamepad column: Xbox / PlayStation names. The kit adds the gamepad button together with the key when it adds an action
(turn that off with `item_kit/input/joypad_defaults` = false); an action your project defines keeps only your bindings.

| Action setting | Default | Gamepad | Does |
|---|---|---|---|
| `item_kit/input/interact` | E | X / Square | Pick up the **loose** item you look at (a loose group comes whole); drop what you carry (by default: see `pick_up_with` below) |
| `item_kit/input/primary` | Left mouse | RB / R1 | Click: drop where it's shown (a flick of the view tosses it). Hold, then let go: throw, charged. In placement mode: place. With `pick_up_with` `primary` or `both`, a click with an empty hand picks up |
| `item_kit/input/place_mode` | F | Y / Triangle | Placement mode on/off while carrying. Near a vehicle's mount point (`ItemMountHost`) the ghost snaps onto it |
| `item_kit/input/place_rotate` | R | LB / L1 | Quarter turn |
| `item_kit/input/place_further` / `place_closer` | Wheel | D-pad up / down | Move the spot |
| `item_kit/input/place_grid` | G | D-pad right | Cycle the snap grid (off, 0.25, 0.5, 1 m) |
| `item_kit/input/place_cancel` | Right mouse | B / Circle | Leave placement mode (and removal mode) |
| `item_kit/input/remove_mode` | F | Y / Triangle | Removal mode on/off, with an empty hand (with an item held F is `place_mode`). While it's on, hold left mouse on a fixed, attached or mounted item for `removal_hold_time` (0.75 s) to take it off into the hand |

> **Behaviour change (removal mode, #16):** E with an empty hand picks up **loose** items only. Fixed (placed),
> attached (placed on a fixed item) and mounted items no longer come off with E: they come off only in removal mode
> (F, then hold left mouse). E while carrying still drops.

**Removal mode.** F with an empty hand turns it on and off (`carrier.removing`, signal `removal_mode_changed(on)`).
While it's on, holding left mouse on an item that isn't loose for `item_kit/interaction/removal_hold_time` seconds
(default 0.75; per carrier, `removal_hold_time`) takes it off into the hand with what's on it: a fixed item or an
attached one through the kit's own detach and pick-up, a mounted one through its owner (below). Out of the middle of a
stack, items stacked on it stay and settle into its place ([Taking items out of a stack](#taking-items-out-of-a-stack)). Letting go early or
looking away cancels; `carrier.removal_progress` (0..1, signal `removal_progress_changed`) is there for a HUD. A
refusal's reason is the prompt, and the hold makes no progress. On success `item_removed_by_hand(item)` fires.
Defaults: removal mode **turns off once the hand is full** (after a removal, or E picking up a loose item), and right
mouse (`place_cancel`) also leaves it. While it's on, the carrier **consumes left mouse** (press and release): its own
click does nothing and your game's `_unhandled_input` doesn't see it, so click interactions are off until removal mode
is. A carrier that isn't the multiplayer authority ignores all of this, like its other input. In code:
`carrier.set_removing(on)`, `carrier.take_off(item)` (at once, no hold), `kit.removal_refusal(item)`,
`kit.take_off(item, hand)`.

Each setting holds an action **name**: point it at your own action to rebind.

**Picking up with left mouse.** `item_kit/interaction/pick_up_with` (per carrier: `pick_up_with`, default `inherit` =
the setting) chooses the verb that picks up:

- `interact` (default, unchanged): E picks up a loose item and drops what you carry; left mouse with an empty hand
  does nothing.
- `primary`: a **click with an empty hand** picks up the loose item (or loose group) you look at. With an item held,
  left mouse keeps its meaning (click drops, hold throws, in placement mode click places). **E does nothing in the
  carrier**: it neither picks up nor drops and is left unhandled, free for your game (sitting, doors...). Prompts say
  "Click to pick up the crate".
- `both`: either picks up ("Click or E to pick up the crate"); E still drops.

The click that picks an item up is used up by it: its press and release are handled by the carrier (your game's
`_unhandled_input` doesn't see them), and holding it neither throws nor drops on release; the next click does. A click
that picks nothing up (nothing loose in view) is left to your game. Removal mode is unchanged: while it's on, left
mouse belongs to the removal hold and an empty-hand click doesn't pick up (in `primary` mode the prompt says to leave
removal mode first; in `both`, E still picks up). `carrier.pick_up_action()` returns the action that picks up for
that carrier (`primary` for `primary` and `both`) and `carrier.pick_up_mode()` the mode in use, so a host can bind its
own actions consistently. The prompts are their own language-file keys, so the default English is unchanged:
`ITEM_KIT_PROMPT_PICK_UP_PRIMARY` (`{Primary} to pick up the {item}`), `ITEM_KIT_PROMPT_PICK_UP_EITHER`
(`{Primary} or {interact} to pick up the {item}`) and, in removal mode, `ITEM_KIT_PROMPT_REMOVAL_LOOSE`
(`{Remove_mode}: leave removal mode, then {primary} to pick up the {item}`).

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
| `item_kit/interaction/removal_hold_time` | `0.75` | Seconds left mouse is held, in removal mode, to take an item off |
| `item_kit/interaction/pick_up_with` | `"interact"` | Which verb picks up a loose item: `"interact"` (E, which also drops), `"primary"` (an empty-hand click; E is left to the game) or `"both"` (see [Controls](#controls-default-actions-added-at-run-time-only-if-your-input-map-lacks-them)); per carrier: `pick_up_with` |
| `item_kit/placement/snap_enabled` | `true` | Placement snaps to placement hosts' mount points (each `ItemCarrier` can also turn it off: `snap_enabled`) |
| `item_kit/placement/world_state` | `"FIXED"` | What placing an item in the world leaves it as, for definitions whose `placement_state` is `INHERIT`: `"FIXED"` or `"LOOSE"` (see [Loose placement](#loose-placement)) |

## API

| Class | What it is |
|---|---|
| `ItemDefinition` (Resource) | A kind of item: `display_name`, `category`, `scene` or `generator`, `attach` (FLOOR/WALL/CEILING), `mass`, `traits`, `tags`, `also_on_walls`, `id_override`, `placement_state`, `stackable`, `stack_axis`, `stack_tags`, `close_gap_on_removal`. `id`, `takes_on_stack(other)`, `stack_direction()`, `has_tag(tag)`, `has_any_tag(tags)`, `collision_shapes()`, `corners()`, `radius()`, `marker(kind)`, `build_visual(look)`, `variant(values)`, `roll_values(seed)` |
| `ItemCategory`, `ItemTrait`, `ItemGenerator` (Resources) | Grouping; the base of your traits (values per copy, `describe()`); the base of procedural models |
| `ItemCatalog` (static) | `get_item(id)`, `all()`, `in_category()`, `categories()`, `register(def)`, `unregister(id)`, `reload()`, `clear()`. Items added with `register()` are kept across `reload()` (and win over a file of the same id found later) until `unregister()` or `clear()` |
| `ItemMarker` (Marker3D) | Marks a place in an item's scene (`kind`); read back with `ItemDefinition.marker(kind)` |
| `ItemKit` (Node3D) | `spawn`, `spawn_held`, `spawn_mounted`, `pick_up`, `drop`, **`throw`**, `place`, `mount`, `take_off`, `removal_refusal`, `placement_state_for`, `places_loose`, `loose_spot_pins`, `set_pinned`, `spot_for`, `snap_spot_for`, `stack_spot`, `is_stack_member` (static), `stack_gap_items`, `close_stack_gap`, `closed_gap_transform` (static), `mount_point_spot`, `snapping_enabled`, `hit_world_position`, `fits`, `surface_frame`, `show_ghost`, `hide_ghost`, `ghost`, `show_owned_ghost`, `show_spot_ghost`, `hide_owned_ghost`, `owned_ghost`, `item_from_hit`, `tag_item_nodes` (static), `items_in`, `move_to_space`, `removal_reason`, `add_rule`, `add_passage`, `add_frame_provider`, `add_placement_host`, `remove_placement_host`, `placement_host_for`; signals `item_spawned`, `item_picked_up`, `item_dropped`, `item_thrown`, `item_placed`, `loose_body_built`, `item_changed_space`, `item_removed`, `item_mounted` |
| `ItemMountPoint` (Marker3D) | A fixed spot a placement host takes items at: `accepted_tags`, `rejected_tags`, `tag_match` (EXACT/PREFIX), `snap_radius`, `occupant`; `refusal(item)` (shown text), `refusal_reason(item)` (its key), `is_occupied()`, `snap_transform()` |
| `ItemMountHost` (Node3D) | A ready-made placement host for a body's `ItemMountPoint`s: registers itself, snaps, mounts, takes items back off. `body`, `free_placement`, `mount_points()`, `mounted_items()`, `mount_item(item, point)`; stackable items stack on stackable items mounted on it (`ItemKit.stack_spot()`), and taking one out of the middle closes the gap (`ItemKit.close_stack_gap()`); override `can_remove()` to refuse removal |
| `ItemInstance` | One item: `definition`, `state` (LOOSE/FIXED/HELD/ATTACHED/MOUNTED), `space`, `body`, `visual`, `host` (who owns it while MOUNTED, or null), `pinned` (a LOOSE item held still where it was set down on a wall or ceiling), `data` (yours, kept across rebuilds), `has_tag(tag)` (its definition's; false without one) |
| `ItemCarrier` (Node) | The player's hands: `eye`, `reach`, throw and placement tuning; `held`, `take()`, `release()`, `drop_spot()`, `place_held()`, `pick_up_aimed()` (loose items only), `aimed_item()`, `gaze(distance, areas = false)` (`areas` true also hits `Area3D`s, such as a host's interaction areas, through portals and passages too); `snap_enabled` (mount-point snapping on this carrier); `pick_up_with`, `pick_up_mode()`, `pick_up_action()` (which verb picks up); removal mode: `removing`, `set_removing()`, `removal_progress`, `removal_hold_time`, `take_off(item)`; signals `prompt_changed`, `removal_mode_changed`, `removal_progress_changed`, `item_removed_by_hand`. Input and per-step work only on its multiplayer authority. Override `carrier_space()`, `eye_transform()`, `can_use_hands()`, `ghost_owner()` when needed |
| `ItemRay` (static) | `cast`/`trace`/`trace_through` through passages; each takes `areas := false` (last) to hit `Area3D`s as well as bodies |
| `ItemSpace` | A physics space items can be in. You need one only for a level part simulated in its own `World3D`. `cast(from, to, exclude, mask, areas)` takes and returns the space's own coordinates (mapped through `body_parent`'s global transform; `space_to_world()` / `hit_in_space(hit, xf)` do it). Overriding `cast()`? Keep that signature and honour `areas` (`collide_with_areas`) |
| `ItemPassage` | An opening rays and drops go through (`crossing`, `extra_hit`, `step`). Impossible Portals' portals are one (`ItemPortalPassage`) |
| `ItemKitText` (static) | Every shown text by key through Godot's translations (see [Localization](#localization)): `text(key, args)`, `reason(value)`, `item_name(item)`, `add_language_file(path)`, `remove_language_file(path)`, `read_language_file(path)`, `domain()` |
| `ItemCarryMath`, `PlacementMath` (static) | The pure maths: hold point, keeping drops clear of the body, swing and throw velocity, tap vs hold; surfaces, orientation, grid snapping |

**Mounted items.** `kit.mount(item, space, host = null)` fixes an item to a moving part of something your game owns (a vehicle's
door, a cart): it takes it from the hand (the carrier lets go), from what it was attached to, or from the world, frees
the kit's body and visual, and keeps it in `kit.items` as `MOUNTED` in `space` (default: the root space). The kit builds
**no** nodes for a mounted item: build your own (on `item_mounted`) and keep your state in `item.data`.
`kit.spawn_mounted(kind, space, values, host = null)` makes one straight into `MOUNTED` with no body first
(editor-placed parts, save loads; emits `item_spawned` then `item_mounted`). The optional `host` (who owns it, e.g. a
placement host, below) is kept in `item.host` and cleared when the item leaves `MOUNTED`. `carrier.take(item)` /
`kit.pick_up(item, hand)` take it back into the hand; free your own nodes for it then (on `item_picked_up`). For the
player to see and take off a mounted item (removal mode), tag the collision nodes you build for it:
`ItemKit.tag_item_nodes(node, item)` (the node and everything under it; never tag a body of your own, or every hit on
it names the item), so `kit.item_from_hit()` returns it. A spot aimed at a tagged mounted item goes to its owner if
that's a registered placement host, and is refused ("Nothing here takes it") otherwise, rather than fixing the item in
the world where the moving thing would leave it behind. A mounted item with no `host` comes off as any item does.

**Placement rules.** `kit.add_rule(func(ctx) -> String: ...)`: return why `ctx.spot` is refused, or `""`. `ctx` has
`item`, `spot` (`transform`, `normal`, `space`), `space` and `hit`. Built in: the item's surface kind, not on a loose
item, no overlap. The reason may be a translation key or plain text, or (from a rule returning `Variant`)
`[key, {placeholder = value}]`; see [Localization](#localization).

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

# Optional: "" accepts, anything else refuses (shown as the prompt, with a red ghost). A translation key or plain
# text; a method returning Variant may also give [key, {placeholder = value}] (see Localization).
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
no host registered nothing changes.

**Mount points and snapping.** A host with fixed attachment points (a vehicle's wheel hubs, a roof mount) can make
the ghost **snap** onto them. The kit ships a ready-made one: put an `ItemMountHost` on the body (a child of the
vehicle's `RigidBody3D`, at its origin) and `ItemMountPoint`s under it. Nothing else is needed: it registers itself
with the kit when it enters the tree (and unregisters when it leaves).

```
Truck (RigidBody3D)
└── ItemMountHost
    ├── FrontLeftHub (ItemMountPoint)   accepted_tags = [&"wheel"], tag_match = PREFIX
    ├── FrontRightHub (ItemMountPoint)  accepted_tags = [&"wheel"], tag_match = PREFIX
    └── RoofMount (ItemMountPoint)      rejected_tags = [&"wheel"]
```

In placement mode, an item brought near a point (within its `snap_radius` of the line of sight, so an empty point with
nothing to hit still snaps, or of the hit; never through a surface that isn't the host's, such as a wall between)
snaps onto it: the item's origin on the point, with the point's axes (+Y
out of a floor mount, +Z out of a wall mount). A click mounts it there through the host (`kit.mount()`, `item.host`
= the host), drawn under the point with a body of its own the gaze finds, so it rides the vehicle; removal mode takes
it back off and frees the point. A point that's taken, or whose tags don't fit the item (`ItemDefinition.tags`: none of
`rejected_tags`, one of `accepted_tags` unless that's empty; `EXACT` or `PREFIX` matching), gives a red ghost with the
reason. A spot on the body away from the points is refused ("Put it on a mount point") unless the host's
`free_placement` is on. `mount_item(item, point)` mounts from code (a vehicle that starts with its wheels on).
`ItemMountHost` shows the default ghost (the item's own model, locked on the point as the vehicle moves); a subclass may
add `ghost_visual(item, spot)` for a ghost per point (`spot.snap`), rebuilt whenever the snap target changes.

A host of your own snaps with one more optional method; `kit.mount_point_spot()` is the default logic, to reuse:

```gdscript
# Optional: a whole spot to snap the item to, or {} for none. Asked before the surface spot is worked out.
func snap_spot(item: ItemInstance, hit: Dictionary) -> Dictionary:
	return kit.mount_point_spot(item, hit, my_points, self)
	# or your own: {transform (in hit.space), local_transform (in your body's frame), reason, snap = your point id}
```

`spot_for()` asks every host with `snap_spot()` first (`snap_spot_for(item, hit)`: a valid answer beats a refused one,
then the nearest); a valid answer is returned as the spot, with `spot.snap` set (missing keys filled in), and
`place_held()` hands it to the host's `place_item()` as usual. A refused answer (a taken point, a wrong item) shows only
when the surface spot is refused too (aiming at the host's body or the point's occupant); aiming at the floor past a
vehicle, a valid surface spot wins over a nearby point that refuses the item. Project rules still run on a snapped spot; the overlap test and
`accepts_placement()` don't (the host chose the point). Turn and grid don't apply. The carrier stays the only one that
shows its ghost. Snapping is off with `item_kit/placement/snap_enabled` false, `carrier.snap_enabled = false`, or a
hit with `snap_off = true`; with no host answering, placement is unchanged.

**Removal from hosts.** For a mounted item a host owns (`item.host`), removal mode asks the host, through two optional
methods next to the placement ones:

```gdscript
# Optional: "" lets it come off, anything else refuses (shown as the prompt). A key, plain text or [key, args].
func can_remove(item: ItemInstance) -> String:
	return "Take the light off the roof rack first" if has_light_on_rack() else ""

# Optional: let go of it (free your nodes for it); true if you did. The kit then takes it into the hand
# (kit.pick_up(), so item_picked_up fires). False leaves it mounted.
func remove_item(item: ItemInstance) -> bool:
	(item.data.node as Node).queue_free()
	return true
```

A host without `can_remove()` always lets its items come off; without `remove_item()` the kit just takes them (free
your nodes on `item_picked_up`). For a member of a mounted group, the group root's host is asked about the member.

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
shown one. `ItemCarrier` shows its ghost with `kit.show_spot_ghost(ghost_owner(), item, spot)` (the owned ghost, with
the spot's host; `ghost_owner()` defaults to the body it's a child of; override to use the eye or a node of your own)
and hides it with `hide_owned_ghost()`; if `ghost_owner()` returns null it calls `show_ghost()` / `hide_ghost()` as
before.

**A host's own ghost.** Where an item looks different once attached (a vehicle part whose attached form isn't its loose
model), the host can draw the preview with one more optional method:

```gdscript
# Optional: the node to preview this item at this spot as, or null for the item's own model.
func ghost_visual(item: ItemInstance, spot: Dictionary) -> Node3D:
	return attached_form_of(item).instantiate() # a new node, no parent: the kit owns it
```

`kit.show_spot_ghost(ghost_owner, item, spot)` (what the carrier calls) uses it when `spot.host` has it. The node is
placed at the spot (its own transform is kept, in the item's frame), hangs where any owned ghost would (host body >
owner > world, above), and the kit makes it inert (bodies and areas become plain `Node3D`s, collision shapes and joints
go, CSG stops colliding, processing is off: nothing in it takes rays or touches the scene), tints it with the ghost
materials (`ItemVisualsDefault.GHOST` where the spot is valid, `GHOST_BAD` where not) and frees it when it's hidden or
rebuilt. It's cached: the hook is asked again only when the item, `spot.valid`, the space, the host or `spot.snap`
(null if the spot has none) change. Null, a node that already has a parent, or no method: the item's own model, as
before. `show_owned_ghost(..., host)` uses the hook too, with a spot holding only `transform`, `valid`, `space` and
`host`. With no hook, `show_spot_ghost()` just calls `show_owned_ghost()`.

**Overriding the ghost in a subclass:** an `ItemKit` subclass that overrides `show_ghost()` or `hide_ghost()` does
**not** see the carriers' owned ghosts unless it also overrides `show_owned_ghost()` / `hide_owned_ghost()` (or its
carriers return null from `ghost_owner()`, which routes them back through `show_ghost()`). An override of
`show_owned_ghost()` sees every carrier ghost except those a host draws with `ghost_visual()` (override
`show_spot_ghost()` for those). The old signatures are unchanged, so such overrides still compile.

### Loose placement

Placement mode fixes an item in place by default: a static body that only removal mode takes back. An item can be
**set down loose** instead, as a normal loose body that E picks up again (vehicle parts, spare wheels, crates):

- per item, `ItemDefinition.placement_state`: `INHERIT` (default), `LOOSE` or `FIXED`;
- project-wide, `item_kit/placement/world_state`: `"FIXED"` (default, so nothing changes) or `"LOOSE"`, used by
  `INHERIT` items. The definition wins unless it's `INHERIT`. `kit.placement_state_for(item)` resolves it (override it
  to decide at run time).

It applies only where no placement host takes the item: on a host (`place_item`, `ItemMountHost`, snapping) the host
decides, as before. A loose-placed item:

- is built `LOOSE` at exactly the shown spot (the ghost's transform) with no velocity, so it settles from there;
  `item_placed` fires;
- on a **fixed item** (a shelf), rests on it as its own body, not attached (a fixed-placement item still attaches);
  placing on a loose item stays refused;
- on a **wall or a ceiling** (any surface that isn't floor-like, `kit.loose_spot_pins(item, spot)`), is **pinned**:
  still `LOOSE` (E picks it up, no removal mode), but its body is frozen in place (`item.pinned`), so it doesn't fall
  and a bump doesn't move it. Picked up, it's an ordinary loose item again: dropped or thrown, it falls.
  `kit.set_pinned(item, on)` pins or lets go of a loose item from code; the kit keeps `pinned` across its own rebuilds
  (a member taken off, `move_to_space()`), and a game that saves items should save it and call `set_pinned()` after
  spawning on load.

The prompt while aiming such a placement is `ITEM_KIT_PROMPT_SET_DOWN` (English: `{Primary} to set the {item} down`,
then the turn and grid hints, as in `ITEM_KIT_PROMPT_PLACE`, which fixed placement keeps unchanged).
`kit.places_loose(item, spot)` says which applies.

### Stacking

Stackable items snap **centred on top of each other** in placement mode, so tyres, crates and plates make neat
columns instead of landing wherever the ray hits. On `ItemDefinition`:

- `stackable` (default `false`): the item may be stacked, and may take others on top (with `stack_tags`);
- `stack_axis` (default `Vector3.UP`, in the item's own axes): the way a stack on it grows;
- `stack_tags: Array[StringName]`: what may be stacked **on** this item. An entry matches a held stackable item whose
  **id** is the entry or that has the entry among its **`tags`**. **Empty = nothing stacks on it.** For a stack of
  the same kind, list the item's own id (`stack_tags = [&"tyre"]` in `tyre.tres`); for a rack that takes any wheel,
  list the tag (`[&"wheel"]`). `def.takes_on_stack(other)` answers it.

Old `.tres` files load unchanged (not stackable). While a stackable item is held in placement mode and the gaze hits
a placed stackable item that takes it (`FIXED`, attached, or `LOOSE`), the ghost snaps **centred on top**, along that
item's stack axis: the top face's middle plus the held item's extent along the axis, its own stack axis lined up with
the lower item's and turned like it. Aiming at any item of a column stacks on the column's top (the kit follows
stackable items resting on each other's top face). **R** turns it a quarter about the stack axis; the grid doesn't
apply. The prompt is `ITEM_KIT_PROMPT_STACK` ("Click to stack the tyre on the tyre   |   R: turn") or, when it will be
set down loose, `ITEM_KIT_PROMPT_STACK_SET_DOWN` ("Click to set the tyre down on the tyre   |   R: turn").

A held item that isn't stackable, or that the target's `stack_tags` don't take, **just doesn't snap** (no red ghost):
normal placement applies. A stack spot that's blocked (something in the way on top) or vetoed by an `add_rule()` rule
is shown red with its reason only when the plain surface spot is refused too; a valid surface spot wins otherwise.
Stacking follows the snap switches (`item_kit/placement/snap_enabled`, `ItemCarrier.snap_enabled`).

What a click does:

| Target | Held item places FIXED | Held item places LOOSE (#32) |
|---|---|---|
| `FIXED` / attached stackable item | attached to it: a member of its fixed group (removal mode takes it off) | set down loose on top as its own body |
| `LOOSE` stackable item | set down loose on top as its own body (placing on loose items is otherwise refused) | the same |
| pinned item (on a wall or ceiling) | no stack: refused as on any loose item | the same |
| item mounted on a placement host | the host decides (`snap_spot()` / `place_item()`; `ItemMountHost` attaches it to the mounted group) | the same |

A loose stack is physical: each item is a separate loose body built at exactly the spot with no velocity, so it settles
where it was put, E takes the top one off, and a tall stack can be knocked over. A stack set down loose needs the stack
axis to point up (an item lying on its side takes no loose stack: it would slide off); fixed stacks attach along any axis.
Nothing stacks on a pinned item (it's held up only by a frozen body).

**Hosts.** `kit.stack_spot(item, hit) -> Dictionary` is the whole stacking spot (or `{}` for no stack) for any hit on
a stackable item, including one mounted on a host (whose spot's `host` is that host, with `local_transform` in its
body's frame); `hit.turn` (radians; the carrier sets it from R) turns it. A host's `snap_spot()` may return it as is:

```gdscript
func snap_spot(item: ItemInstance, hit: Dictionary) -> Dictionary:
	var stacked := kit.stack_spot(item, hit)
	if not stacked.is_empty() and stacked.host == self:
		return stacked # spot.stack is the item below; place_item() gets this spot
	return kit.mount_point_spot(item, hit, my_points, self)
```

`ItemMountHost` does this (spare tyres on a vehicle's spare tyre) and, in `place_item()`, attaches the item to the
mounted group it's stacked on; everything else about it is unchanged, and items that aren't stackable see no
difference. The lower item's place comes from the node hit (the kit's body, or a host's node tagged with
`tag_item_nodes()`, whose origin is the tagged item's). The spot holds `stack` and `snap` (the item below), `normal`
(the stack axis), and `parent` (the item below when it's fixed in the world).

#### Taking items out of a stack

**Fixed (attached) stacks.** Removal mode (or `kit.take_off(item, hand)`) on an item in the middle of a fixed stack
takes **only that item**: the items stacked on it stay, move down along its stack axis by its height (its top face's
middle to its bottom face's middle) and are attached to what it was on, centred, in order and turned as they were. In
a column of four, taking out the second leaves three neatly stacked with no gap. Taking the top off is unchanged.
Taking the bottom off (the group's root) leaves the one stacked on it as a fixed group of its own in its place.

A **stack member** (`ItemKit.is_stack_member(item)`) is a stackable item attached to one whose `stack_tags` take it,
its stack axis lined up with the lower one's and its bottom face's middle on the lower one's top face's middle (where
stacking puts it, any turn). Anything else attached on top (a non-stackable item, an item off-centre) is just resting
there and **comes off with the item under it, as before**, unless that item's definition sets
**`close_gap_on_removal = true`** (default `false`; old `.tres` files load unchanged): then items resting on its top
face (their origin, the middle of the face they rest by, within 2 cm of it) stay and settle too, while things hung on
its sides still come with it. `kit.stack_gap_items(item)` lists what would stay; override it to decide otherwise.

**Loose stacks: physics only.** Loose stacked items are separate loose bodies, so E (or any pick-up) on one in the
middle takes only that item (E, or a click with `pick_up_with` primary/both), and the kit does **nothing** to the items above: no re-basing, no bookkeeping. They drop
into the gap under gravity and may topple. (The kit wakes sleeping loose bodies touching a body it takes away, so they
don't hang in the air.)

**Hosts.** For a group mounted on a placement host the host decides, as for any removal (`can_remove()`,
`remove_item()`); the kit closes no gap there itself. `kit.close_stack_gap(item) -> Array[ItemInstance]` is the same
gap closing for a host to call from `remove_item()` (it returns the items that moved; under a mounted root they become
mounted roots of their own with the same host, for the host to draw), and the static
`ItemKit.closed_gap_transform(removed_def, removed_t, above_t)` is the maths alone, for a host keeping its own
stacks: where something at `above_t` ends up once the item at `removed_t` is pulled out from under it.
`ItemMountHost` uses them: out of the middle of a mounted stack the rest settles, and the bottom item hands its mount
point to the one stacked on it (if that's the only one and the point takes it; otherwise the whole stack comes off).

No new text: the removal prompts are unchanged.

## Localization

Every text the kit shows (the carrier's prompts, the reasons a spot or a removal is refused, surface names, item
names) is looked up by key, with `{placeholders}`, through Godot's translation system. The kit's English is in one
language file, `addons/item_kit/i18n/item_kit.en.csv`, in Godot's CSV translation format:

```csv
keys,en
ITEM_KIT_PROMPT_PLACE,Click to place the {item}   |   R: turn   |   G: grid
ITEM_KIT_REASON_BLOCKED,Something is in the way
ITEM_KIT_REASON_MOUNT_TAKEN,The {item} is already here
```

Nothing to set up: the kit reads that file itself the first time it shows a text and registers it in its own
translation domain (`ItemKitText.DOMAIN`, `item_kit`), so it needs no `project.godot` change and no editor import (the
file's `.import` says `importer="keep"`, so exports ship it as is). English output is what it was before.

**Translating.** Add your language the usual Godot way: copy the keys from `item_kit.en.csv` into your own translation
(a CSV with a `fr` column, a `.po` file...) and add it under Project Settings > Localization > Translations. Your
project's translations are always asked first, so they also **override** any kit text, in any language, English
included (translate `ITEM_KIT_REASON_BLOCKED` to your own wording). Keys you don't translate fall back to the kit's
English. Alternatively, `ItemKitText.add_language_file("res://my_i18n/item_kit.fr.csv")` reads a CSV in the same
format into the kit's own domain at run time (give it a `.import` with `importer="keep"` so it isn't imported and is
exported as is); a `*.csv` placed in `addons/item_kit/i18n/` is read automatically.

**Bound keys in prompts.** Prompt texts name actions with placeholders instead of keys:

```csv
ITEM_KIT_PROMPT_DROP_OR_THROW,"{Primary} to drop, hold to throw the {item}   |   {Place_mode}: place it"
ITEM_KIT_PROMPT_REMOVAL_TAKE,{Hold:primary} to take the {item} off   |   {Remove_mode}: done
```

A placeholder that names a kit verb (`{interact}`, `{primary}`, `{place_mode}`, `{place_rotate}`, `{place_further}`,
`{place_closer}`, `{place_grid}`, `{place_cancel}`, `{remove_mode}`) or any InputMap action (`{jump}`) is filled, every
time the text is shown, with that action's binding in the **current** InputMap (so rebinding shows at once) for the
device the player used **last**: keyboard/mouse or gamepad. `{hold:primary}` is the held form ("hold click"); a capital
first letter (`{Primary}`, `{Hold:primary}`) capitalizes the label for a sentence start. With the default bindings on
keyboard and mouse the English is exactly what it was ("Click to drop...", "E: pick up the crate", "F, then hold
click: take the crate off"); on an Xbox pad it reads "RB to drop...", "X: pick up the crate"; on a PlayStation pad "R1
to drop...", "Square: pick up the crate"; an unknown pad (Nintendo, generic USB) gets position names ("left button",
"right bumper").

- **Pad family**: from the pad's vendor id (`Input.get_joy_info()`, else the SDL GUID: Microsoft → Xbox, Sony →
  PlayStation), else its name (`Input.get_joy_name()`: "Xbox", "XInput", "DualSense", "PS4"...), else generic.
  `ItemKitBindings.pad_family_override = ItemKitBindings.FAMILY_PLAYSTATION` forces one (a "button prompts" option).
- **Keyboard** keys bound by physical position show the key at that position in the player's layout
  (`DisplayServer.keyboard_get_label_from_physical()`: AZERTY shows A where QWERTY shows Q).
- **Labels are keys** in the language file, so they translate like any text: `ITEM_KIT_INPUT_XBOX_*`,
  `ITEM_KIT_INPUT_PLAYSTATION_*`, the generic `ITEM_KIT_INPUT_PAD_*` (what a family doesn't name), `ITEM_KIT_INPUT_MOUSE_*`,
  `ITEM_KIT_INPUT_KEY_*` (named keys: Space, Enter...; letters show as the key), `ITEM_KIT_INPUT_HOLD` ("hold {button}")
  and `ITEM_KIT_INPUT_UNBOUND`. A language may give one button its own held form with `<label key>_HOLD` (French:
  `ITEM_KIT_INPUT_MOUSE_LEFT_HOLD,maintenir le clic`).
- An action with no binding on the device in use shows its binding on the other one.

**Your own prompts** use the same helper, so they match the kit's:

```gdscript
label.text = "%s: enter the vehicle" % ItemKitSettings.binding_label(&"vehicle_enter")  # "E", "A", "Cross"...
ItemKitSettings.binding_label(&"item_kit_primary", true)  # "hold click" / "hold RB"
ItemKitText.text("MY_GAME_ENTER_PROMPT")  # "{Vehicle_enter}: enter the vehicle" in your translation
```

**Glyphs.** For button art instead of text, give textures per family (`keyboard`, `xbox`, `playstation`, `generic`)
and control (`ItemKitBindings.control_id()`: "E", "MOUSE_LEFT", "A", "RIGHT_SHOULDER", "TRIGGER_RIGHT",
"LEFT_STICK_UP"...), or a hook, and read them with `ItemKitSettings.binding_glyph(action)` (null: show the text). Prompt
texts and `prompt_changed(text)` stay text.

```gdscript
ItemKitBindings.glyphs = {&"xbox": {&"A": preload("res://ui/xbox_a.png")}}
ItemKitBindings.glyph_provider = func(family: StringName, control: StringName, event: InputEvent) -> Texture2D:
	return my_glyph_atlas.get_glyph(family, control)  # null: use the table / text
```

Limits: the last-used device is one for the whole game, not per local split-screen player. A stick or trigger counts
as gamepad use past half way, a mouse move past 2 px. Labels follow the pad used last, so with an Xbox and a
PlayStation pad both in play the prompts name the last one's buttons.

**Item names** (`ItemDefinition.display_name`) go through the same lookup, so a name can be a key (`ITEM_CRATE`) or
plain text ("crate", shown as is unless something translates it).

**Reasons from your code.** Rules (`add_rule()`), placement hosts (`accepts_placement()`, the `reason` of a
`snap_spot()` answer) and removal hosts (`can_remove()`) return either a String (a translation key, or plain text,
shown as is) or `[key, {placeholder = value}]` for one with values (a rule or method declared to return `Variant`). A
value that's an `ItemDefinition` or `ItemInstance` becomes the item's translated name:

```gdscript
func can_remove(item: ItemInstance) -> Variant:
	return ["MY_GAME_TAKE_OFF_FIRST", {item = item, what = tr("MY_GAME_ROOF_RACK")}]
```

An override of a method the kit declares `-> String` (in an `ItemMountHost` subclass: `can_remove()`,
`accepts_placement()`) must keep that return type, so it returns a key; for one with values, return
`ItemKitText.text(key, args)` (already translated text passes through unchanged).

Spots keep both forms: `spot.reason` is the text shown (translated), so code comparing it with English still works,
and `spot.reason_key` / `spot.reason_args` are what it came from (the key, or the plain text as given; `""` and `{}`
when valid). `kit.removal_refusal(item)` is the shown text, `kit.removal_reason(item)` the
`{reason, reason_key, reason_args}`. `ItemMountPoint.refusal(item)` is shown text, `refusal_reason(item)` the key form
(override that one to keep spots' `reason_key`). In your own HUD use `ItemKitText.text(key, args)` for kit keys, and
make your `ItemTrait.describe()` texts translatable yourself (`tr()`). Warnings and errors in the output log stay in
English.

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
| `settings_check` | Defaults, project values, input actions added only when missing (with their pad buttons, or not with `joypad_defaults` off) |
| `data_check` | Catalog roots, duplicates, `.remap`, `register` (kept across `reload`), `id_override`, markers, default and custom visual builders |
| `placement_math_check` | Surfaces, orientation, grid direction, snapping |
| `carry_math_check` | Hold point, clear of body, swing and throw, tap vs hold |
| `runtime_check` | Spawn, pick up, drop, throw, place; spots and rules; a second `World3D` space; rays through a passage |
| `placement_host_check` | Placement hosts on a moving, tilted `RigidBody3D` through the carrier's controls: no host unchanged (and left behind), rules then host refusals, a refused hand-over kept in the hand, turn/wheel/grid, the item riding the body; a host body inside a moved, turned space (`ItemSpace.cast()` hits); `mount`/`spawn_mounted` host |
| `mount_snap_check` | Mount points on a moving, rolled `RigidBody3D` through the carrier's controls: no host no snap; `ItemMountHost` registers itself; the ghost snaps to a hub and a click mounts through the host (rides the truck, found by the gaze); an occupied hub and a wrong item give red ghosts with the reason; an empty roof mount the ray doesn't hit still snaps; a rule refuses a snap; the setting and the carrier toggle turn snapping off; removal mode takes the item back and frees the point; `mount_item()`, tag matching; unregistered when it leaves the tree |
| `loose_placement_check` | Loose placement through the carrier's controls: a `LOOSE` definition and the `LOOSE` project default set an item down loose at the ghost's transform on the floor (E picks it up); a wall sign and a ceiling lamp stay pinned for 3 s (a thrown crate too) and E picks them up, dropped they fall; on a fixed shelf a separate loose body; `FIXED` default and `FIXED` definitions unchanged; placing on loose and pinned items refused; `set_pinned()`, kept across `move_to_space()` and group rebuilds, cleared by `drop()`; a host still takes a `LOOSE` item |
| `carrier_check` | A `CharacterBody3D` adopting `ItemCarrier`, driven by input events (E leaves a fixed item where it is); with a multiplayer peer, a carrier owned by another peer ignores input and per-step work |
| `removal_check` | Removal mode through the viewport's input: off, E takes loose items only and the game sees left mouse; on, the game doesn't; hold progress, early release and looking away cancel; fixed (with what's on it), attached and host-mounted items come off; a host's refusal is the prompt; `remove_item()` false keeps it; right mouse and a full hand leave the mode; another peer's carrier ignores F; `tag_item_nodes()`, spots on mounted items, a mounted group's member |
| `pick_up_with_check` | Picking up with left mouse (#39) through the viewport's input, next to a game node listening for E and left mouse: by default E picks up and a click doesn't; with `primary` (the setting) and `both` (the carrier's override) an empty-hand click picks up (the game sees neither its press nor its release, and holding it neither drops nor throws), then a click drops, a hold throws, a placement click places, a click on a loose group's member takes the group; prompts show the click; `primary`: E does nothing and the game sees it; `both`: E picks up and drops; removal mode keeps left mouse (an empty-hand click on a loose crate doesn't pick up; a hold still takes a fixed one off); the override beats the setting; another peer's carrier ignores the click. Negative controls: clicks on a fixed crate or at nothing pick nothing up and reach the game; an unknown value is `interact` |
| `stack_check` | Stacking (#34) through the carrier's controls: a second tyre aimed off-centre at a fixed, turned tyre snaps centred and lined up (stack prompt, ghost there) and attaches; a third aimed at the bottom climbs to the top; R turns it about the column; onto a loose item set down loose as separate bodies that settle still where put, E takes the top one; a LOOSE-placement tyre on a fixed one is its own loose body; an `ItemMountHost`'s mounted tyre takes an attached stack, and a host of its own returns `stack_spot()` from `snap_spot()` (turned by `hit.turn`). Negative controls: non-stackable held item or target, non-matching and empty `stack_tags`, snap toggle off, pinned target, a loose item on its side, blocked spot, rule vetoes, a mounted crate |
| `stack_gap_check` | Taking items out of a stack (#40): removal mode on the second of a fixed column of four takes only it, the rest settle centred with no gap (turns kept, the ray finds the new top); the top comes off as before; the bottom leaves the next as a fixed group; a tall drum's height; a loose group's member; `close_gap_on_removal` (what rests on top settles, a sign on the side comes along); a loose column: E, a primary click (`pick_up_with` primary) and a click with `both` each take only the middle, the kit leaves the top alone and it drops into the gap; an `ItemMountHost` column (middle closes, bottom hands the point on); hosts of their own with and without `close_stack_gap()`; `closed_gap_transform()`. Negative controls: E with `pick_up_with` primary, a primary click on a fixed member, non-stackable crates, an off-centre tyre, a tyre the `stack_tags` don't take, a point that won't take the next item, `can_remove()` / `remove_item()` refusals, held items, a sleeping tyre not touching stays asleep, loose `take_off()` refused |
| `i18n_check` | No user-facing string literals in the addon's code (a scan with an allowlist), every key used is in the language file and every key in it is used; representative prompts and reasons byte-identical to the English before localization; a test French file translates every kit key and every sample; project translations translate a host's key, `[key, args]` reasons from a rule, `can_remove()` and `snap_spot()`, and an item name that's a key, and override a kit key; the CSV is kept, not imported |
| `bindings_check` | Bound-key prompts: every carrier prompt on keyboard (byte-identical English), Xbox, PlayStation and an unknown pad, and in French; placeholders of kit verbs and a game's own actions, held forms, capitals; labels for wheel, right click, Ctrl+key, a keycode-only key, triggers, sticks, unnamed buttons; rebinding (and the carrier's own prompt following it); the last-used device from events and the tracker node; pad families from names, GUIDs and vendor ids, and the override; glyph table, generic fallback and hook |
| `portal_bridge_check` | Bridge off without Impossible Portals; with it, rays and a thrown item through portals, mirrors, two-sided backs; the opening test against the fallback; one graphics refresh per pick-up and release; a straddling carrier not hitting itself; queries following the physics space (new API, or the fallbacks with older copies) |
| `stack_portal_check` | Stacking (#34) through Impossible Portals (skipped without it), with the carrier's controls: aimed through a portal, a tyre snaps centred on a fixed tyre past the exit (the same spot as a direct aim, the ghost there), R turns it about the column, a click attaches it; a column of three climbs and stays neat; onto a loose rack, or a LOOSE-placement tyre onto a fixed one, its own loose body that settles; targets next to and straddling the exit plane, past half-turned, quarter-turned and tilted exits (lined up with the target, not the portal); a rack straddling a one-way entrance aimed at from the exit side (through a two-way pair that aim misses: #38); E and removal mode take the top through the portal; loose stacked tyres pushed or falling into a portal come out as ordinary loose items while a loose column by the exit stays put. Negative controls: a non-stackable crate, non-matching and empty `stack_tags`, snap toggle off, a portal without a destination, E on a fixed tyre, removal on a loose one, a push beside the portal |
| `demo_check` | The demo scene |

Each check has negative controls (inputs it must reject).
