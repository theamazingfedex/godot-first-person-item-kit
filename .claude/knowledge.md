# Item Kit: critical knowledge

Condensed reference for working on `addons/item_kit/` (GDScript, Godot 4). The README is the user guide; this file is
what you need to change the addon without breaking it.

## What it is

Items defined as `.tres` resources that a first-person player picks up, carries, **throws** and **places**, in one or
more physics spaces, and through portals when Impossible Portals (IP, `addons/impossible_portals`, gothrough-godot) is
installed. The core never depends on IP. Core is tested on Godot 4.7.2 and 4.8-beta3; the IP bridge needs 4.8+. Jolt
Physics, physics interpolation on. MIT (`LICENSE.md` at the repo root).

## Layout

| Path | Contents |
|---|---|
| `item_kit_settings.gd` | `ItemKitSettings`: every setting with a default; `value(key)`, `action(verb)`, `ensure_input_actions()`, `binding_label(action, hold := false)`, `binding_glyph(action)` |
| `plugin.gd/.cfg` | Editor plugin; only shows the settings. Nothing needs it at run time |
| `data/` | `ItemDefinition`, `ItemCategory`, `ItemTrait` (base), `ItemGenerator` (abstract base), `ItemCatalog` (static), `ItemMarker`, `ItemVisualsDefault` |
| `geometry/` | `ItemGeometry` (shapes, corners, markers from a model), `placement_math.gd` (no class_name; preload it), `ItemCarryMath` |
| `runtime/` | `ItemKit` (manager node), `ItemInstance`, `ItemSpace`, `ItemPassage`, `ItemRay`, `ItemMountPoint`, `ItemMountHost` |
| `interaction/` | `ItemCarrier` (the player's hands node) |
| `i18n/` | `item_kit.en.csv` (every shown text, by key; `.import` = `keep`), `ItemKitText` (static lookup), `ItemKitBindings` (bound-key labels, last-used device) |
| `bridges/impossible_portals/` | `ItemPortalsBridge`, `ItemPortalPassage` |
| `demo/` | `demo.tscn` (main scene of this repo), three items |
| `tests/` | `*_check.gd`, run by `tools/item_kit_check.sh` in an empty temp project |

## Data

- **`ItemDefinition`** (Resource): `display_name`, `category`, `scene` *or* `generator`, `attach` (FLOOR/WALL/CEILING),
  `mass`, `room_only`, `unique_per_vehicle`, `spawnable`, `traits: Array[ItemTrait]`, `tags: Array[StringName]`,
  `also_on_walls`, `id_override`, `placement_state` (#32: `PlacementState` INHERIT (default)/LOOSE/FIXED; see Loose
  placement below; default omitted from `.tres`, so old files load as INHERIT), `stackable` (false), `stack_axis`
  (`Vector3.UP`, item-local; `stack_direction()` normalizes, zero → UP), `stack_tags: Array[StringName]` (#34: what
  may stack ON it; an entry matches the held def's `id` or one of its `tags`; **empty = nothing**; same-kind stacks
  list their own id). `takes_on_stack(other)` = both stackable and a match. `close_gap_on_removal` (#40, false). Defaults omitted from `.tres`.
  `tags`: flat, case-sensitive labels for other add-ons to match items by without depending on trait scripts
  (godot-modular-vehicles mount points read them duck-typed); `has_tag(tag)`, `has_any_tag(tags)` (false for an empty
  list); `ItemInstance.has_tag(tag)` delegates (false with no definition). Default empty, so old `.tres` load unchanged.
  `id` = `id_override` or the file name. Model rules: origin = middle of the face that goes against a surface (FLOOR:
  base, -Y down; WALL: back, +Z out; CEILING: top, +Y up); collision = `CollisionShape3D`s under any body (none → box
  around meshes). Cached geometry: `collision_shapes()`, `query_shapes()` (shrunk 2 cm for overlap tests),
  `corners()`, `radius()`, `marker(kind)` / `has_marker(kind)`. Per-copy values: `roll_values(seed)`,
  `default_values()`, `variant(values)` (cached copy sharing the base id), `describe()`. `get_trait(Script)`,
  `has_trait()`. `build_visual(look)` delegates to the builder script. Call `reset_cache()` after editing a model live.
- **`ItemCatalog`** (static): scans `item_kit/catalog/roots` recursively (`.tres`/`.res`, `.remap` stripped for
  exports). Duplicate id → warning, first path alphabetically wins; no scene and no generator → skipped.
  `get_item(id)`, `all()`, `in_category()`, `categories()`, `register(def)` / `unregister(id)` (code-made defs need
  `id_override`), `reload()`, `clear()`. Registered defs live in `item_catalog_registered.gd` (static `defs`), are
  re-added after every scan (winning, with a warning, over a file of the same id) and survive `reload()`;
  `unregister()` and `clear()` drop them. An unregistered *found* item comes back on reload.
- **`ItemTrait`**: `add_values(values, rng)` (rng null = defaults), `value_fields()`, `describe(values)`, static
  `roll(rng, default, bounds)`. Projects subclass it; the addon ships only the base.
- **`ItemGenerator`** (`@abstract`): `build(def, values) -> Node3D`; `build_scene()` packs it; `rng_for(values)` is
  deterministic per seed + resource + script path; `add_mesh()` / `add_shape()` helpers.
- **`ItemMarker`** (Marker3D, `@tool`): `kind` or override `marker_kind()` / `marker_data()`; read back with
  `def.marker(kind)` → data + `xform`.
- **Visual builder:** `item_kit/visuals/builder_script` names a script with `static func build(def, look) -> Node3D`;
  empty = `ItemVisualsDefault` (model as authored, bodies replaced by plain `Node3D`s via `replace_by`, shapes
  removed; looks `NORMAL`, `HELD` (no shadow), `GHOST`, `GHOST_BAD` (unshaded translucent override)). `look` is a
  `Variant`: the kit passes StringNames, a host may pass its own enum ints.

## Runtime model

- **`ItemInstance`** (RefCounted): `definition`, `has_tag(tag)`, `state` (`LOOSE` RigidBody3D, `FIXED`
  StaticBody3D, `HELD` visual under a hand, `ATTACHED` member of another group, `MOUNTED` host-defined), `space`, `body`, `visual`, `carrier`
  (hand), `host` (owner while MOUNTED: given to `mount`/`spawn_mounted`; `_set_group_state` clears it for any
  non-MOUNTED state, `remove()` clears it), `data` (host state kept across rebuilds), `pinned` (#32, see Loose placement), groups: `parent`, `rel`, `children`. **Nodes are rebuilt on every
  state change: keep the ItemInstance, never the nodes.**
- **Groups:** an item placed on a FIXED item attaches to it. The root owns one body (every member's shapes, each shape
  tagged with meta `item` = its member; total mass) and one visual. Picking up a member detaches it (with what's on it)
  and rebuilds the base; picking up the root carries all; dropping/throwing a group makes one rigid body.
- **`ItemKit`** (Node3D, group `item_kit`; one per tree). `ItemKit.of(node)` finds it or creates one under the current
  scene **deferred** (spawned bodies wait in it until it enters the tree; queries return nothing until then). Its
  `root_space` is the scene's World3D with bodies as the kit's children (put the kit at the origin, unrotated).
  - Verbs: `spawn(kind, t, space=null, fixed=false)`, `spawn_held(kind, hand)`,
    `spawn_mounted(kind, space=null, values={}, host=null)`, `pick_up(item, hand)`, `mount(item, space=null, host=null)`,
    `drop(item, t, velocity, space, spin)`, `throw(...)` (= drop + `item_thrown`), `place(item, spot)` (attaches if
    `spot.parent`; hands to `spot.host` if set), `attach`, `detach`, `remove`, `move_to_space(item, space, t, velocity, spin)`.
  - Loose placement (#32): `place()` with no `spot.host` and `places_loose(item, spot)` (= no host and
    `placement_state_for(item) == LOOSE`: the root's `definition.placement_state`, INHERIT → setting
    `placement/world_state`, `"LOOSE"` case/space-insensitive, anything else FIXED) sets `item.pinned =
    loose_spot_pins(item, spot)` and `_kit_build(LOOSE, spot.space, spot.transform)` (velocity 0), ignoring
    `spot.parent` (on a FIXED shelf: its own body, not attached), emits `item_placed`. `loose_spot_pins`: spot normal
    in `surface_frame(spot.hit)` has y <= 0.7 (`_FLOOR_LIKE`, surface_ok's floor test) → wall/ceiling → pinned.
    **Pinned** = still LOOSE (E's loose-only rule, removal says "isn't on anything") but `_kit_build` freezes the
    RigidBody3D (`_kit_pin_body`: `FREEZE_MODE_STATIC`, velocities zeroed). `_set_group_state` clears `pinned` for
    any member not LOOSE (pick_up/mount/attach/place FIXED); `drop()`/`throw()` clear it; `_kit_rebuild` and
    `move_to_space` keep it. `set_pinned(item, on)` (LOOSE roots only; freezes the existing body) for save loads; the
    kit has no save system. Spots on a pinned item are refused as on any LOOSE item; it's on the item layer, so
    `fits()` counts it. IP's Traveler is still added (`loose_body_built`) and skips frozen bodies itself.
    Carrier prompt: `ITEM_KIT_PROMPT_SET_DOWN` when `kit.places_loose(held, _spot)` (after the invalid and snap
    cases). Host placement, snapping and the ghost are unchanged.
  - Stacking (#34): `stack_spot(item, hit) -> Dictionary` ({} = no stack). Held root's def must be stackable; target
    = `item_from_hit(hit)`, its transform from the collider (`_kit_member_transform`: the kit's own body → `body.transform
    * chain_of`; else collider global (meta-tagged item's origin) mapped by `space_to_world()⁻¹`). **Climbs**
    (`_kit_item_above`, ≤ `_STACK_MAX_CLIMB` 64): `intersect_point` 2 cm (`_STACK_PROBE`) past the top face's middle on
    the item layer; a stackable item there (not the held group) becomes the target (a non-stackable one stops the climb
    → the spot is BLOCKED by `fits()`). {} if the top target is in the held group, HELD, **pinned**, MOUNTED without
    a host, doesn't `takes_on_stack(held def)`, or the result would be loose (no host and target LOOSE or
    `placement_state_for(held)` LOOSE) with the axis not floor-like in `surface_frame(hit)` (y ≤ `_FLOOR_LIKE`).
    Transform = `PlacementMath.stack_transform(lower_def, lower_t, upper_def, hit.turn)`: basis = lower basis ·
    Basis(a, turn) · Quaternion(b→a); origin puts the upper's bottom-face middle (`stack_face(def, false)`) on the
    lower's top-face middle (`stack_face(def, true)`; across the axis = middle of the corners' box). Spot keys:
    `normal` = world axis, `parent` = target if its group is FIXED, `host` = group.host if MOUNTED (else null),
    `snap` = `stack` = target, `local_transform` on a host; reason only BLOCKED (`fits`), **no rules** (callers run
    them). `spot_for`: hit gets `turn` (merged when turn ≠ 0 and missing); snap_spot_for first, then
    `_kit_world_stack` (snap switches off → {}; target root FIXED/LOOSE only; rules run; host must be null): valid →
    returned; refused → returned only if the surface spot is refused too (after a refused host snap).
    `places_loose()` is also true for `spot.stack` whose root is LOOSE (no host): loose targets always get a separate
    loose body; FIXED target + FIXED placement → `attach`; FIXED target + LOOSE placement → own loose body (#32).
    Loose stack spots never pin (axis floor-like). The carrier sets `hit.turn = _turn`; prompt (after invalid, before
    snap/mount): `ITEM_KIT_PROMPT_STACK_SET_DOWN` if `places_loose` else `ITEM_KIT_PROMPT_STACK`, args `{item, target}`.
  - MOUNTED: `mount()` detaches/clears the group (frees body + visual), sets `MOUNTED` + `space` (members ATTACHED),
    keeps it in `items`, and makes the `ItemCarrier` holding it (found by walking up from the hand,
    `_kit_carrier_holding`) drop `held` and `set_placing(false)`. **The kit builds no nodes for MOUNTED** (the host
    does). `spawn_mounted` never builds a body (values → `def.variant(values)`). Both emit `item_mounted`
    (`spawn_mounted` emits `item_spawned` first). `pick_up`/`take` from MOUNTED work as from any state. The portals
    bridge treats `item_mounted` as a release from the hand.
  - Placement: `spot_for(item, hit, forward, up_hint, turn, grid, grid_origin)` → `{transform, normal, space,
    through, parent, valid, reason}`. Reasons in order: wrong surface; on a LOOSE item; overlap (`fits()`: query shapes
    vs `static_mask | item_layer`, excluding `body_rids()` and any hit whose meta names this group); then project rules
    (`add_rule(func(ctx) -> String)`, ctx `{item, spot, space, hit}`, first non-empty wins). Up comes from
    `surface_frame(hit)`: `hit.frame` (Basis), else `add_frame_provider(func(hit) -> Variant)` (Basis in the hit's
    space coordinates, null = no opinion), else identity; `spot_for` maps normal/forward/up/pos/grid_origin into that
    frame for `surface_ok`, `placement_basis`, `snap_position`, then back (identity = old results exactly). `fits(item,
    space, t)`: `t` is space-local, queried at `space.body_parent.global_transform * t` (identity for the root space).
    `ItemSpace.cast()` maps the same way (below), so its hits feed `spot_for` as they come; a hit's `frame` and
    provider answers are in those space coordinates too.
  - Placement hosts (#15): `add_placement_host(host)` / `remove_placement_host` / `placement_hosts()`. A host is a
    Node3D body or an object with `placement_body() -> Node3D` (`placement_host_body(host)`). `placement_host_for(hit)`
    (overridable) walks up from the collider (`collider` or `collider_id`) to the nearest registered body. In
    `spot_for`, only when the spot has no `parent` (a FIXED item wins): `spot.host`, `spot.local_transform` =
    `host_body.global_transform⁻¹ * space.space_to_world() * spot.transform` (right in any space: cast hits come back in space coordinates); every spot also has `host`
    (null) and `hit`. Reasons: ... rules, then `host.accepts_placement(item, hit)` (optional method; non-String = ok).
    `surface_frame` falls back to the host body's basis (in hit-space coordinates) after `hit.frame` and providers.
    `place()` with `spot.host`: `host.place_item(item, spot)`; true → `item_placed`; false → nothing changes.
    `ItemCarrier.place_held()` decides success by the item's state (still HELD in its hand → `held` restored, still
    placing, returns false). `placement_host_for` first checks the hit item: a MOUNTED group whose `host` is a
    registered host → that host (a mounted item's own body needn't be under the host body). A spot on a MOUNTED item
    with no host is refused "Nothing here takes it" (fixing it in the world would leave it behind).
  - Snapping (#22): optional host hook `snap_spot(item, hit) -> Dictionary` (a whole spot or {}).
    `snap_spot_for(item, hit)` asks every registered host that has it (valid beats refused, then nearest to
    `hit_world_position(hit)`), fills missing keys (`host`, `hit`, `space`, `through`, `normal` = basis.y, `parent`
    null, `snap`, `local_transform` from the host body), `valid` = `reason` empty, then runs the rules on a valid one
    (not `fits()`, not `accepts_placement()`). `spot_for()` calls it **first** and returns a **valid** answer as is
    (turn/grid ignored); a refused answer is returned only if the surface spot is invalid too (else a refused point
    near the line of sight would block placing on the floor past a vehicle; review on #27). Off when `snapping_enabled()` (setting `placement/snap_enabled`) is false, the hit has `snap_off = true`
    (carrier toggle), no hosts, or the hit has no `position`. `hit.ray_from` (hit-space coordinates, optional): the
    ray's start, so snapping can test the line of sight. `mount_point_spot(item, hit, points, host)` = default logic:
    per `ItemMountPoint` in the hit's World3D, distance from the point to the segment `ray_from → hit + dir *
    snap_radius` (extension only when the hit is on the host: its body or an item it holds; just the hit without
    `ray_from`; off the host a point behind the hit surface, dot with the hit normal < -2 cm, is skipped), 0 if the hit names the point's occupant (an occupant hides its
    point); within `snap_radius`; a point that takes the item beats one that refuses, then nearest; transform =
    `point.snap_transform()` (orthonormalized) mapped into the hit's space; `snap` = the point; `reason` =
    `point.refusal(item)`. The carrier stays the only writer of its ghost; sibling #23 keys the ghost cache by
    `spot.get("snap")`.
  - **`ItemMountPoint`** (Marker3D): `accepted_tags` (empty = any), `rejected_tags`, `tag_match` EXACT/PREFIX (item
    tag `begins_with` the wanted one), `snap_radius` 0.5, `occupant` (host-maintained); `is_occupied()` (occupant
    still MOUNTED), `refusal(item)` ("The X is already here" / "The X doesn't go here"; shown text of
    `refusal_reason(item)`, `[ITEM_KIT_REASON_MOUNT_TAKEN|WRONG_ITEM, {item = def}]`), `matches_any`,
    `snap_transform()`.
  - **`ItemMountHost`** (Node3D on the body): `_enter_tree` finds the kit (`ItemKit.of`), `add_placement_host(self)`,
    connects kit signals (picked_up/removed/mounted/placed/dropped → `_sync`); `_exit_tree` unregisters.
    `placement_body()` = `body` export or parent; `mount_points()` = ItemMountPoints under the host node;
    `snap_spot` → `kit.stack_spot` if valid and its `host == self` (a stackable item on a stackable item it holds),
    else `kit.mount_point_spot` (a refused own stack spot only if the point spot isn't valid); `place_item` with
    `spot.stack` (`_stack_on`): target's root must be in `_mounted` with host self and take the item → `kit.attach(item,
    on, solid⁻¹ · world spot)` (MOUNTED root transform = identity in `attach`, so rel-to-root), `_sync` redraws on
    `item_placed`. Non-stackable items: unchanged; `accepts_placement` refuses (key `ITEM_KIT_REASON_USE_MOUNT_POINT`) unless
    `free_placement`; `place_item` needs `spot.snap` = one of its points that takes the item (or free_placement),
    `kit.mount(item, spot.space, self)`, then builds under the point a visual + a StaticBody3D (item layer, mask 0,
    exception with the body, shapes tagged by `add_group_shapes`) and sets `occupant`. `mount_item(item, point,
    space)` from code. No `ghost_visual` of its own (default ghost, locked on the host body); a subclass adding one
    gets #23's snap-keyed rebuilds. `can_remove` "" ; `remove_item` frees nodes + point (a member: nodes freed, group rebuilt by
    `_sync` once the kit took it). `_sync` lets go of items no longer MOUNTED with host = self / not in `kit.items`.
  - Removal (#16): `removal_refusal(item) -> String` ("" = may come off; LOOSE/HELD get a reason; a MOUNTED group
    asks `root.host.can_remove(item)` if the method exists, about the aimed member). `take_off(item, hand) -> bool`:
    MOUNTED → `root.host.remove_item(item)` if it exists (false → stays), then `pick_up()` (FIXED/ATTACHED: the
    normal detach + pick-up with what's on it). Both host methods optional (no method = allowed / kit just takes it).
    **Stack gap (#40):** for a non-MOUNTED group `take_off` calls `close_stack_gap(item)` before `pick_up`; MOUNTED →
    never automatic (the host decides; `ItemMountHost.remove_item` calls it). `is_stack_member(item)` (static): parent's
    def `takes_on_stack(item def)`, axes dot ≥ `_STACK_ALIGNED` 0.999, `rel.origin` within `_STACK_SLACK` 1 cm of
    `stack_face(lower, top) - rel.basis * stack_face(upper, bottom)` (geometric, no stored flag: survives saves/hosts).
    `stack_gap_items(item)` (overridable) = stack members on it + (def `close_gap_on_removal`) children whose
    `rel.origin` along its axis is within `_STACK_PROBE` of its top face. `closed_gap_transform(def, removed_t,
    above_t)` (static) = `removed_t * T(stack_face(bottom) - stack_face(top)) * removed_t⁻¹ * above_t`.
    `close_stack_gap`: attached item → children re-parented to its parent, `rel = item.rel * shift * c.rel`, one
    `_kit_rebuild`; root → each becomes its own group (FIXED/LOOSE built at the shifted transform with the root's
    velocity; MOUNTED: state + host set, no nodes, host draws); HELD → nothing. `ItemMountHost.remove_item(root)`:
    `_release` first (else `point.refusal` names the root as occupant), then if exactly one item stays and the point
    takes it (or free_placement: all) `close_stack_gap` + `_build` it at the point. Loose stacks: no bookkeeping (user
    decision); `_kit_clear` calls `_kit_wake_around(body)` (box from body meta `item_kit_bounds`, set in `_kit_build`,
    grown `_WAKE_MARGIN` 3 cm, item layer) because **Jolt doesn't wake sleeping bodies when what they rest on is freed**:
    without it a loose tyre above a taken one hangs in the air.
    `_kit_rebuild` of a MOUNTED root (detaching a member) builds no nodes, keeps `host`. Static
    `tag_item_nodes(node, item)` sets meta `item` on node + all descendants so `item_from_hit` finds host-built
    nodes; never tag the host's own body.
  - Placement ghosts (#14): `show_ghost(item, t, valid, space = null)`, `hide_ghost()`, `ghost()` keep main's
    **exact signatures** (adding even optional params makes old-signature overrides in subclasses a parse error on
    4.8); owned variants `show_owned_ghost(ghost_owner, item, t, valid, space = null, host = null)`,
    `hide_owned_ghost(ghost_owner)`, `owned_ghost(ghost_owner)`; `show_ghost()` = `show_owned_ghost(null, ...)`.
    Storage `_kit_ghosts` (owner instance id → `[owner, node]`, 0 = ownerless; re-inserted on every show so the last
    entry is the most recent; node meta `item_kit_ghost` = `[item, valid, space]`, rebuilt when that changes, else
    `reparent(parent, false)`). Parent order: `placement_host_body(host)` at `host_body.global_transform⁻¹ *
    space.space_to_world() * t` (= spot.local_transform) only if in tree, `space.visuals_on_bodies()` and same
    World3D as `body_parent`; else the owner at `owner.global_transform⁻¹ * visual_parent.global_transform * t`; else
    `visual_parent` at `t`. `reset_physics_interpolation()` on every call. `hide_ghost()` frees **all** (owned too);
    `ghost()` = ownerless else most recent; `hide_owned_ghost(null)` / `owned_ghost(null)` = the ownerless one.
    Freed owners' ghosts are pruned. `ItemCarrier.ghost_owner()` (overridable, default `get_parent() as Node3D`):
    non-null → owned variants with `spot.host`; null → `show_ghost()`/`hide_ghost()` (no host parenting). The carrier
    hides its own ghost on `_exit_tree` too (one on a host body would outlive it). A subclass overriding
    `show_ghost()`/`hide_ghost()` doesn't see owned ghosts unless it overrides the owned variants too.
  - Host ghosts (#23): optional host method `ghost_visual(item, spot) -> Node3D`. `show_spot_ghost(ghost_owner,
    item, spot)` (new method, not a param: rule above) is what the carrier calls when `ghost_owner()` is non-null;
    with no hook on `spot.host` it just calls `show_owned_ghost(...)` (so overrides of that still see it), else
    `_kit_show_ghost(..., spot)`. `show_owned_ghost()` also asks a hooked host, with a minimal spot `{transform,
    valid, space, host}`. Both share `_kit_show_ghost` (same parent rules). Key: `[item, valid, space]` with no hook
    (unchanged), `+ [host id, snap]` with one (`_kit_key_part`: Objects → instance id; `spot.snap` from #22, missing =
    null); the hook is called only on a rebuild. `_kit_host_ghost`: the node must be a parentless `Node3D` (has a
    parent → warning, default; non-Node3D → warning, freed, default; null → default); wrapped in a plain container
    (so a body at its top gets stripped), `ItemVisualsDefault.make_inert()` (`_strip` + joints freed, CSG
    `use_collision` off, GridMap/SoftBody layers 0, ray/shape casts off), `apply_look()` (the GHOST/GHOST_BAD tint
    `build()` uses), container `process_mode` DISABLED. Default ghosts are built exactly as before.
  - Lookups: `item_from_hit(hit)` (shape meta → member, else body meta; accepts `collider` or `collider_id`, guards
    the shape index), `item_of_body`, `transform_of`, `items_in(space)`.
  - Group building blocks (public, used by hosts that subclass): static `members(root)` →
    `[[item, rel_to_root], ...]`, `root_of`, `chain_of`, `group_bounds`, `new_group_rigid_body`, `add_group_shapes`,
    `build_group_visual(root, look)`, `held_visual(root, look, aims_ahead)` (shrinks groups over `HELD_MAX_SIZE`
    0.8 m, pushes wide ones out past `HELD_CLEAR_RADIUS` 0.27 m); `group_info(root)` (cached `{center, radius}`) /
    `forget_group(root)`.
  - Query hooks: `add_rid_provider(func(body) -> Array[RID])`, `add_space_state_provider(func(body) ->
    PhysicsDirectSpaceState3D)`; `body_rids(body)` (provider or `[body.get_rid()]`; **build per query, never cache**),
    `body_space_state(body)` (provider or the world's).
  - Signals: `item_spawned`, `item_picked_up(item, hand)`, `item_dropped`, `item_thrown(item, velocity)`,
    `item_placed`, `loose_body_built(item, body)`, `item_changed_space(item, from, to)`, `item_removed`,
    `item_mounted`.
  - Internals are `_kit_`-prefixed (`_kit_build`, `_kit_clear`, `_kit_rebuild`, `_kit_root_transform`) and the
    placement maths const is `_PlacementMath`, so subclasses can keep their own private names. `_process` moves only
    visuals the kit itself parked apart from their bodies (meta `item_kit_follow`).
- **`ItemSpace`** (RefCounted): only needed for a level part simulated in its **own World3D** (SubViewport with
  `own_world_3d`; note its `world_3d` property stays null, compare `get_world_3d()` of nodes instead). Fields
  `id`, `body_parent` (in that world; its coordinates are the space's), `visual_parent` (in the drawn scene),
  `static_mask`, `item_layer`, `interact_mask`. Overridable: `cast(from, to, exclude, mask, areas := false)` (a
  space whose rays also see things kept elsewhere; `areas` sets `collide_with_areas`; an override must keep this
  exact 5-argument signature). `cast()` takes space coordinates, queries the world at `space_to_world() * from/to`
  (`body_parent.global_transform`; identity outside the tree) and returns `position` (affine inverse) and `normal`
  (basis transposed, normalized) in space coordinates via `hit_in_space(hit, xf)`; an exactly identity transform
  (the root space, the kit at the origin) leaves the hit untouched. Callers (`ItemRay`, `ItemCarrier`, `spot_for`,
  passages) never map hits themselves. An override that builds its own query should use those two helpers, and one
  that calls `super.cast()` must not map again. Also overridable: `frame()`, `frame_point_velocity()`.
  `space_state()` returns null outside the tree.
- **`ItemPassage`** (the one portal/opening interface): `crossing(space, from, to, max_t, entered)` →
  `{t, space, through}` (0 < t ≤ max_t; `through` maps this side's coordinates to the far side's; **ignore the opening
  in `entered`**, the crossing that brought the ray here, so float error can't re-cross it); `extra_hit(kit, space,
  from, to, own)` → a hit nearer than `own` along this stretch, with `hop_distance` and, if in another space, `space`
  and `through_from_hop`; `step(kit, delta)` per physics tick (hand loose items across separate worlds with
  `move_to_space`). Register with `kit.add_passage()`.
- **`ItemRay`** (static): `cast(kit, space, from, to, exclude, mask, areas)`, `trace(...)` → `{hit, space, through,
  end}`, `trace_through(passages, ..., kit, areas)` (no kit needed; `areas` after `kit` so old positional calls
  work), `cast_in(space, ..., areas)`. `areas` (default false: bodies only) goes to every stretch's
  `ItemSpace.cast()`; `ItemPassage.extra_hit()` isn't told about it. Per hop: cast in the space; the nearest passage
  crossing counts only if before the hit minus `HIT_SLACK` (2 cm: a surface just past an opening still blocks);
  the far side is cast from the exact crossing point; extra hits are gathered on every stretch; the nearest hit
  along the whole ray wins; `MAX_HOPS` 4. Hits carry `space`, `through`, `distance`.
- **`ItemCarrier`** (Node, child of a CharacterBody3D or RigidBody3D): set `eye`; `ghost_owner()` (see ghosts). `_ready` adds missing input actions
  and finds the kit; makes `hand` under `eye` at `ItemCarryMath.HAND_POSITION`. Verbs: `gaze(distance, areas :=
  false)` (`areas`: also hit `Area3D`s, through passages too; the kit's own verbs never pass it),
  `pick_up_aimed()` (**LOOSE only**: takes `root_of(item)` if LOOSE; since #16 E no longer takes FIXED/ATTACHED/
  MOUNTED), `aimed_item()`, `take(item)` (turns removal mode off), `take_off(item)` (kit.take_off into `hand`,
  sets `held`, removal off, `item_removed_by_hand`), `set_removing(on)` (only with empty, usable hands),
  `removal_hold_seconds()` (`removal_hold_time` export, <0 = setting), `removal_target()`, `release(extra_speed, thrown)`, `drop_spot()` (hold point, kept clear of the
  body, pulled in front of obstacles, mapped across passages, velocity = carrier + swing throw), `set_placing()`,
  `placement_spot()`, `place_held()`, `charged_speed()`, `snap_enabled` export (per-carrier snap toggle).
  `_update_spot` uses `ItemRay.trace` (same hit as `cast`), adds `ray_from` (= `trace.through * eye`) and, toggle
  off, `snap_off` to the hit; on a miss it asks `kit.snap_spot_for(held, {position = trace.end, space, through,
  ray_from})` (an empty mount in mid-air), else no spot as before. Snapped valid prompt: "Click to mount the X here". Input: interact (E) pick up LOOSE / drop; primary (LMB) click = drop,
  hold > `throw_hold_time` then release = charged throw; **pick-up verb (#39)**: `pick_up_with` export
  (`@export_enum` String "inherit"/""/"interact"/"primary"/"both") else setting `interaction/pick_up_with`;
  `pick_up_mode()` normalizes (strip, lower, unknown → "interact"); `pick_up_action()` = primary action for
  primary/both, else interact. In `_unhandled_input`: mode "primary" skips the interact branch entirely (E neither
  picks up nor drops, never `set_input_as_handled`); in the primary-press branch, after placing / held, an empty hand
  with mode ≠ interact calls `pick_up_aimed()`; on success `_pick_up_press = true`, `_primary_down = false`, event
  handled. While `_pick_up_press`, non-press primary events (its release, key echo) are consumed first in the chain and
  the release clears it; any new primary press clears it first (a lost release can't eat a click). A click that picks
  nothing up stays unhandled (the game's doors). Removal branch sits before the pick-up branch, so removal mode keeps
  primary. Prompts: `_pick_up_prompt_key()` → `ITEM_KIT_PROMPT_PICK_UP` / `_PICK_UP_PRIMARY` / `_PICK_UP_EITHER`;
  removal mode on a loose item: `_REMOVAL_PICK_UP` (E), or `_REMOVAL_LOOSE` in "primary" mode. Kept in the
  carrier's input/prompt layer only (no kit change); place_mode (F); place_rotate (R, quarter turn);
  place_further/closer (wheel); place_grid (G); place_cancel (RMB, also leaves removal mode). remove_mode (F too:
  checked first with `held == null`, so F while holding stays place_mode): removal mode `removing`; while on (or while
  the press that started a hold is down, `_removal_press`) primary press/release go to the removal hold and are
  consumed (`set_input_as_handled`); per step `_removal_aimed` (one gaze, shared with the prompt) must stay the
  target or the hold cancels; `removal_progress` (setter emits `removal_progress_changed`); at the hold time
  `take_off()`. Removal turns off when the hand fills (also a per-step guard). Signals `removal_mode_changed`,
  `item_removed_by_hand`. Override for hosts: `carrier_space()`,
  `eye_transform()` (in carrier_space coordinates), `exclude()` (default `kit.body_rids(body)`),
  `carrier_velocity()`, `can_use_hands()`. `_unhandled_input` and `_physics_process` return early unless
  `is_multiplayer_authority()` (offline every node is its own authority, so single-player is unchanged; a game gives
  each carrier to its owning peer with `set_multiplayer_authority`); the verbs themselves aren't guarded. A host with its own controls overrides `_ready`, `_unhandled_input`,
  `_physics_process` to no-ops and sets `kit` itself.
- **Pure maths:** `ItemCarryMath` (hold distance/point, `clear_of_body`, `swing_velocity`, `throw_velocity`, `is_tap`;
  constants are defaulted parameters); `placement_math.gd` (`surface_ok`, `surface_name`, `placement_basis`,
  `grid_forward`, `snap_position` (footprint centred in whole squares), `snap_position_turned`, `wall_basis`).

## Localization (#24)

- **Every user-facing text is a key** in `i18n/item_kit.en.csv` (Godot's CSV translation format, `keys,en`,
  `{placeholders}`): carrier prompts `ITEM_KIT_PROMPT_*`, reasons `ITEM_KIT_REASON_*`, surface names
  `ITEM_KIT_SURFACE_*`, `ITEM_KIT_DESCRIBE_SEPARATOR` ("; " in `describe()`). Code calls
  `ItemKitText.text(key, args)`; never write a shown sentence in code (`i18n_check` scans every `.gd`/`.tscn` outside
  `tests/` for two-word or %-format literals outside `push_warning`/`push_error`/`print*`/`assert`; non-player texts
  go in its `ALLOWED`; it also fails on a used key missing from the file or a file key nobody uses; a key built from a
  prefix, `"ITEM_KIT_SURFACE_" + surface_key(def)`, counts its prefix literal as the use). Warnings/errors stay
  English literals.
- **Lookup** (`ItemKitText.text`): (1) `TranslationServer.translate(key)` (the project's main domain; any answer
  other than the key wins, so projects override kit keys); (2) the kit's own TranslationDomain `item_kit`
  (`get_or_add_domain`), which follows the server locale and falls back to the `en` fallback locale; (3) the parsed
  English `Translation` directly (any fallback setting); (4) the key itself (plain text passes through). Then
  `format(args)`; arg values that are `ItemDefinition`/`ItemInstance` become `item_name()` (= `text(display_name)`).
  Pseudolocalization on the main domain is respected.
- **Loading:** lazily on first `text()`: every `*.csv` in `LANGUAGE_DIR` parsed with `FileAccess.get_csv_line()` into
  one `Translation` per locale column (`_`/`?` columns skipped) and added to the `item_kit` domain. **Why not the
  editor's CSV import:** it needs the import step, writes `.translation` files (gitignored), and the raw CSV isn't
  exported; a `.import` with `importer="keep"` keeps the CSV a raw file that ships in exports (an exported `.pck` run
  was checked by hand) and works headless with no import. The English `Translation` is stored as domain meta
  `item_kit_english`, so a recompiled `ItemKitText` (statics reset) doesn't add it twice.
  `add_language_file(path)` / `remove_language_file(path)` for extra CSVs (tests use them); added translations are
  remembered per path in domain meta `item_kit_added`, and removal takes out only those.
- **Reasons** may be a String (key or plain text) or `[key, {args}]` (rules, `accepts_placement`, `snap_spot`
  answers' `reason`, `can_remove`). `ItemKitText.reason(v)` → `{reason (shown), reason_key, reason_args}`; non-String
  non-Array = no reason (old "non-String = ok"). `ItemKit._kit_set_reason(spot, v)` writes all three; `valid` =
  `reason_key` empty. Every spot from `spot_for` has `reason_key = ""`, `reason_args = {}`. `snap_spot_for` keeps an
  answer's reason as is only when it has `reason_key`, a String `reason`, and `text([reason_key, reason_args]) ==
  reason` (a `mount_point_spot` result the host didn't edit), else normalizes `reason` (a host may set its own key or
  clear it; review on #28). `valid` still also needs the answer's own `valid` (as before #24). `removal_refusal()` (unchanged signature) = `removal_reason(item).reason`; the kit and carrier still
  call `removal_refusal()` so overrides of it keep working.
- **Kept signatures (4.8 override rule):** `removal_refusal -> String`, `ItemMountPoint.refusal -> String` (now
  `ItemKitText.text(refusal_reason(item))`; new `refusal_reason -> Variant`; `mount_point_spot` keys the spot from
  `refusal_reason` only if its text equals `refusal()`, so a subclass overriding `refusal()` alone still shows its
  text), `PlacementMath.surface_name -> String` (translated; new `surface_key`), `ItemMountHost.accepts_placement ->
  String` (returns the key `ITEM_KIT_REASON_USE_MOUNT_POINT`). Overrides of `-> String` methods can't return
  `[key, args]`: return a key or `ItemKitText.text(key, args)`.

## Bound-key prompts (#25)

- **Templates** in the CSV name actions, not keys: `{Primary} to drop, hold to throw the {item}   |   {Place_mode}:
  place it`. `ItemKitText.text()` = `lookup(key)` (the raw lookup, new public) → `format(args)` →
  `ItemKitBindings.resolve()`: each `{name}` / `{hold:name}` left whose name is a kit verb (in
  `ItemKitSettings.DEFAULT_BINDINGS`, mapped through `action(verb)`) or an InputMap action becomes
  `binding_label(action, hold)`; unknown names stay as written; an arg of the same name wins (format runs first). A
  capital first letter (`{Primary}`, `{Hold:primary}`; the name lowered to find the verb) capitalizes the label. With
  the default bindings on keyboard/mouse the English is byte-identical to before (`i18n_check` ENGLISH unchanged;
  mouse left = "click", capitalized "Click"). Label lookups use `ItemKitText.lookup()` (no resolve: no recursion).
- **`ItemKitBindings`** (static): `last_device` (`Device.KEYBOARD_MOUSE`/`JOYPAD`), `last_joypad`, set by
  `note_event(event)` (pad button; stick/trigger ≥ `AXIS_USE` 0.5; key; mouse button; mouse move ≥ 2 px). `track()`
  adds `ItemKitInputTracker` (inner `InputTracker`, `_input`, PROCESS_MODE_ALWAYS) under the root **deferred**, once
  (again if freed; never in the editor); `binding_label()` and the carrier's `_ready` call it. `binding_event(action)`:
  first event of the last-used kind in the current InputMap, else the first of the other kind, else null.
  `binding_label(action, hold)`: "" for no such action, `ITEM_KIT_INPUT_UNBOUND` for no binding; hold = the language's
  `<label key>_HOLD` if it has one, else `ITEM_KIT_INPUT_HOLD` "hold {button}". Labels: keys → layout label of the
  physical keycode (`DisplayServer.keyboard_get_label_from_physical`, **skipped on the headless display server**, which
  errors "Not supported") else keycode else key_label; `OS.get_keycode_string()`; `ITEM_KIT_INPUT_KEY_<NAME>` if the
  file has it (Space, Enter...); modifiers prefixed ("Ctrl+S", not translated). Mouse `ITEM_KIT_INPUT_MOUSE_<button>`.
  Pads `ITEM_KIT_INPUT_<XBOX|PLAYSTATION>_<control>` else `ITEM_KIT_INPUT_PAD_<control>` (controls = JoyButton names,
  axes `TRIGGER_LEFT/RIGHT`, `LEFT_STICK_UP`...). `pad_family()`: `pad_family_override`, else `detect_family(name,
  guid, info)`: vendor id (`info.vendor_id`, else GUID chars 8-11 little-endian) 0x045e → xbox, 0x054c → playstation,
  else name words, else generic. Glyphs: `binding_glyph(action)` = `glyph_provider.call(family, control, event)` if a
  Texture2D, else `glyphs[family][control]`, pads falling back to `glyphs.generic`; `control_id(event)`.
- The i18n scanner counts the prefix literals (`ITEM_KIT_INPUT_KEY_`, `_MOUSE_`, `_PAD_`, `_XBOX_`, `_PLAYSTATION_`) as
  uses of every label key. Its every-key French loop resolves placeholders on both sides and accepts a label the same
  in both files (Xbox "A").
- Default pad buttons (`DEFAULT_JOYPAD_BINDINGS`, setting `input/joypad_defaults` true): added with the key only when
  the kit adds the action, `device = -1`. **Buttons only**: a trigger's `InputEventJoypadMotion` reports
  `is_action_pressed` on every motion event (no echo), so the carrier's press/hold logic would restart; a project
  binding a trigger to primary hits that.
- Limits: one last-used device for the whole game (not per split-screen player); family from the last-used pad.

## Settings (`item_kit/...`, all defaulted; read with `ItemKitSettings.value()`)

`catalog/roots` `["res://items"]` · `visuals/builder_script` `""` · `physics/static_mask` 1 · `physics/item_layer` 4 ·
`physics/interact_mask` 5 · `bridges/impossible_portals` true · `input/{interact, primary, place_mode, place_rotate,
place_further, place_closer, place_grid, place_cancel, remove_mode}` = action **names** (`item_kit_*`; remove_mode
also F) · `input/joypad_defaults` true (added actions also get their pad button) · `interaction/removal_hold_time`
0.75 · `interaction/pick_up_with` `"interact"` (String, enum hint `interact,primary,both`) · `placement/snap_enabled` true · `placement/world_state` `"FIXED"` (String, editor enum hint `FIXED,LOOSE`). Missing actions are added
to the running `InputMap` only, never to `project.godot`; a project's own action of that name always wins.
`DEFAULTS` is a `static var` (a `PackedStringArray(...)` isn't a constant expression).

## Impossible Portals bridge

- `ItemPortalsBridge.attach(kit)` runs from `ItemKit._ready` when `available()`: setting on and both `Traveler` and
  `Portal` found **in the global class list under `impossible_portals`**. **Never name `Portal`, `PortalRegistry` or
  `Traveler` as types** (the addon must parse without IP): use the `portals` group, the body's child Traveler
  (`traveler_of(body)`, by script), `call`/`get`, and guard newer members with `has_method`/`has_signal`.
- Loose bodies get a `Traveler` (meta `item_kit_traveler`, graphics = item visual) via `loose_body_built`, only in
  spaces whose visuals sit on bodies.
- Rays: `ItemPortalPassage.opening_t()` = `Portal.intersect_segment(from, to, true)` (exact drawn opening) when
  present, else the replicated `segment_crossing()` (front z>0→≤0; back only if two-sided and not a mirror; within
  |x| ≤ w/2, 0 ≤ y ≤ h). Skips inactive portals, impassable mirrors and the portal just exited
  (`entered.exit`). `through_map()` builds an affine map (a reflection for mirrors) from `transform_through()`.
- `body_rids` ← `Traveler.query_rids()` (body, stand-in, proxies). `body_space_state` ←
  `current_direct_space_state()`, cached per traveler and dropped on `physics_space_changed` (the bridge connects
  first, once per traveler, so later listeners get the new space) and on `tree_exiting` (no entries for freed
  travelers).
- Held items: on `item_picked_up` (hand under the carrier Traveler's graphics) and on release (`item_dropped`,
  `item_placed`, `item_removed`, `item_mounted`): remove the old held visual from the hand **first** (a `queue_free`d node would still
  be collected), then `refresh_graphics()` (fallback: set graphics null then back). Exactly once per pick-up/release;
  `refresh_count` is a test hook.
- Facts: IP stand-ins and proxies name the body as their collider, so `item_from_hit` works mid-crossing. Through a
  two-way pair the proxy lives in the pair's portal physics space (world rays can't hit it); through a one-way portal
  it's in the world. Known limit: drops through a **moving** portal map velocity by rotation only.

## Gotchas found the hard way

- `var x := <Variant expression>` is a parse error ("cannot infer"): type it (`var x: bool = ...`).
- A typed param like `portal: Node3D` makes access to script members a parse error: keep IP objects untyped/`Object`.
- Inner classes in a reference cycle confuse the type checker: put such classes in their own files, untype back-refs.
- A subclass may not redeclare **any** member of its parent (private vars, consts like `PlacementMath`, enums
  like `State`) or override with a different signature/return type: rename, or match the kit's signature exactly.
- Godot 4 calls only the most derived `_ready`/`_process`/...: call `super()` when the parent's work is needed.
- Nodes aren't in the tree during a `SceneTree` script's `_initialize`; do scene work in `_physics_process` frames.
- Don't write `"\u0000"` in sources (Godot warns about NUL characters on import).
- `SomeClass.reload()` on a script class with a static `reload()` runs **`Script.reload()`**, not the static func:
  it recompiles the script and resets all its static vars (that's what `ItemCatalog.reload()` really does). Keep
  state that must survive in another script's static var (see `item_catalog_registered.gd`).
- Re-parenting owned nodes warns about owners: use `Node.replace_by()`.

## Tests

`tools/item_kit_check.sh` copies only `addons/item_kit` (+ `EXTRA_ADDONS`) into an empty project (Jolt, interpolation
on), imports, and runs every `addons/item_kit/tests/*_check.gd` headless with a 60 s cap. A check extends
`SceneTree`, prints `RESULT: PASS` / `RESULT: FAIL (n problems)` and exits non-zero on failure; any `SCRIPT ERROR`
fails it. **Every check has negative controls** (an input it must reject). Without `EXTRA_ADDONS` the run also fails
on any error/warning mentioning portals or travelers (the guard that IP stays optional). Run the bridge check against
both a current IP and an older one (fallbacks). Checks: `settings`, `data`, `placement_math`, `carry_math`,
`runtime` (verbs, spots, rules, groups, a second World3D, rays through a test passage), `body_frame` (spots and
`fits()` and `ItemSpace.cast()` on a translated, 25°-rolled RigidBody3D, in the root space and in a space on the
body), `carrier` (input-driven;
ignores input and per-step work when another peer has authority, under an ENet server peer),
`mount` (mount/spawn_mounted, take back, carrier lets go, groups), `placement_host` (hosts on a moving, rolled
RigidBody3D via carrier input: no host unchanged and left behind, rule then host refusal, refused hand-over kept,
R/wheel/G, rides the body, host recorded/cleared), `ghost` (no owner/host unchanged, owner follows, host-locked on
a moving rolled body, host not drawn falls through, two carriers two ghosts, hide one keeps the other,
hide_ghost() hides owned ones, ghost() most recent, null ghost_owner() falls back, old-signature overrides compile),
`ghost_visual` (host ghosts: no hook goes through `show_owned_ghost`, custom node tinted/inert (a ray on its layer
misses it; the same node outside the kit is hit), cache per item/valid/host/snap, host > owner > world, null/parented
answers fall back, carrier uses it),
`mount_snap` (#22: ItemMountHost on a moving rolled RigidBody3D via carrier input: no host no snap, self-registers,
snap + click mounts and rides, gaze finds it, occupied / wrong-tag red ghosts with reasons, empty roof mount the ray
misses still snaps, rule refuses a snap, setting + carrier toggle off, removal frees the point and it remounts,
`mount_item`, tag matching, unregisters on exit, a refused snap near the line of sight loses to a valid
ground spot),
`i18n` (literal scan + key coverage with planted-literal controls; English byte-identical samples of every prompt
and reason path; `tests/i18n/item_kit_test.fr.csv` via `add_language_file` + locale fr translates every key and
sample; `tests/i18n/project_test.csv` in the main domain: host key, `[key, args]` from rule/can_remove/snap_spot,
display name as key; project override of a kit key wins; fr before the file / locale de stay English; the CSV is
`keep`, not imported),
`removal` (removal mode via `root.push_input`, F sent as a real key since place_mode/remove_mode share it; a game
listener node added before the player checks primary is consumed; fixed/attached/host-mounted, refusals,
cancels, authority, `tag_item_nodes`, mounted-group member), `bindings` (#25: every carrier prompt on keyboard
(byte-identical), Xbox, PlayStation, unknown pad (`pad_family_override`; no real pad headless) and French; labels of
kit/game actions, wheel, right click, Ctrl+key, keycode-only, trigger/stick/unnamed button; rebinding, also through
the carrier's own `_physics_process` + `prompt_changed`; device from `note_event` and from `root.push_input` via the
tracker; families from names/GUIDs/vendor ids; glyphs), `loose_placement` (#32, carrier input: per-definition and
project-default LOOSE floor placement at the ghost's transform then E; wall/ceiling pinned 3 s incl. a thrown crate, E,
dropped falls; LOOSE on a fixed shelf = own body; FIXED default/definition unchanged; on loose/pinned refused;
`set_pinned`, kept by `move_to_space`/group rebuild, cleared by `drop`; host still takes a LOOSE item),
`pick_up_with_check` (#39, coroutine with `await physics_frame`, input via `root.push_input` + a `_Listener` for
interact/primary: default E vs click; "primary" (setting) and "both" (override) full click cycle, pick-up press and
release consumed, held release past throw_hold_time no drop/throw, drop/throw/place, loose group, removal mode keeps
primary, override vs setting, unknown → interact, authority; aim at clear floor before place_mode: the 2.5 m
placement ray must reach the floor),
`stack_check` (#34: carrier fixed column of 3 off-centre aim, climb from the bottom, R turn, ghost at spot; loose stack
on a loose rack (tag match) settles 90 frames, E takes the top; LOOSE-placement on FIXED = own body; ItemMountHost
mounted tyre stack (attach, climb, take_off top); RefCounted host returning `stack_spot()` turned by `hit.turn`;
negatives: non-stackable held/target, id-list vs other id, empty tags, snap_off, pinned, loose on its side (fixed on
its side still stacks), blocked, rule vetoes, mounted crate), `portal_bridge`, `stack_gap_check` (#40: fixed column of 4 via removal-mode input, top/bottom/mixed heights/loose group, opt-in vs
non-stack, loose column middle via E / primary click (`pick_up_with` primary, both) + falls into the gap (woken), ItemMountHost middle/bottom, own hosts with/without
`close_stack_gap`, negatives), `stack_portal_check` (#34 through IP,
passes doing nothing without IP: pairs A at x 0 → B at x 50, 30 m apart, B straight/half-/quarter-turned/tilted;
carrier aims via `camera.look_at(through_map(A)⁻¹ * far point)`, `place_distance`/`reach` 4; fixed column of 3 + R,
loose column of 3 settles, LOOSE-placement onto FIXED, targets 3 cm from / straddling the exit plane, a rack
straddling a **one-way** entrance (P7) aimed at from the exit side (the proxy is in the world, hit where aimed;
through a two-way pair it's in the portal space, world rays miss it and `ItemPortalPassage` has no `extra_hit()`:
#38, deliberately not checked), E/removal through the
portal, loose stacked tyres pushed/falling through A come out of B; the carrier keeps `_turn` across placements, so
expected spots include it; never spawn bodies into the player's capsule, it flings them), `demo`.

## Host integration pattern (gd-playground)

A game with a richer model subclasses instead of replacing: its item class extends `ItemInstance` (game enum
renamed to avoid clashing with `State`, kit `state`/`space` kept in sync), its manager extends `ItemKit` (overrides
every verb that would otherwise call `_kit_build`, keeps its own spaces/looks/mounts, emits the kit's signals), its
hands extend `ItemCarrier` (interface answered from the player, generic input off). Openings between separate worlds
are `ItemPassage`s; `ItemSpace.cast()` overrides reproduce the game's own masks and extra queries.
