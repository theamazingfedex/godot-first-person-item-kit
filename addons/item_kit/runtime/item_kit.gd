class_name ItemKit
extends Node3D
## Runs every item in a scene tree: makes them, picks them up, drops,
## throws and places them, and works out where they may be placed.
##
## There's one per scene tree. Put it in your main scene if you like (at the
## origin, unrotated); otherwise ItemKit.of(any_node) makes one under the
## current scene the first time something asks for it. Bodies of items in
## the root space (the scene's own World3D) are its children.
##
## Items placed on fixed items are attached to them, and a group moves as one
## (see ItemInstance): picking up an attached item detaches it with what's on
## it; dropping or throwing a group throws all of it as one body.
##
## Extending it, all optional:
## - add_rule(callable): a placement rule, `func(ctx: Dictionary) -> String`
##   returning why a spot is refused ("" for fine); ctx has item, spot,
##   space, hit.
##
## Every reason (the kit's, a rule's, a host's) is a translation key or plain
## text, or `[key, {placeholder = value}]` (that form needs the rule to
## return a Variant). The kit shows it through ItemKitText.text() (the
## project's translations, then the kit's language file), so `spot.reason`
## is the text shown and `spot.reason_key` / `spot.reason_args` what it came
## from (see ItemKitText).
## - add_passage(passage): an opening rays and drops go through (see
##   ItemPassage). The Impossible Portals bridge adds one for its portals.
## - add_placement_host(host): a body (a vehicle) that takes items placed on
##   it instead of the kit fixing them in the world, so they ride it (see
##   add_placement_host()).
## - the signals, e.g. loose_body_built to add something to every loose
##   item's body (the portals bridge adds a Traveler).
## - a subclass, for a game whose items do more (gd-playground's
##   ItemManager): the group helpers (members(), root_of(), group_bounds(),
##   build_group_visual(), new_group_rigid_body(), held_visual()...) are the
##   kit's own building blocks.

const _PlacementMath = preload("res://addons/item_kit/geometry/placement_math.gd")
const State = ItemInstance.State

## An item was made.
signal item_spawned(item: ItemInstance)
## An item was taken into a hand.
signal item_picked_up(item: ItemInstance, hand: Node3D)
## An item was let go of, gently or thrown (see item_thrown).
signal item_dropped(item: ItemInstance)
## An item was thrown, with this velocity (in its space's coordinates).
signal item_thrown(item: ItemInstance, velocity: Vector3)
## An item was fixed in place (on its own, or attached to another).
signal item_placed(item: ItemInstance)
## A loose group's body was made (it is rebuilt on every state change).
signal loose_body_built(item: ItemInstance, body: RigidBody3D)
## An item moved to another space (a passage handed it across).
signal item_changed_space(item: ItemInstance, from: ItemSpace, to: ItemSpace)
## An item was removed from the game.
signal item_removed(item: ItemInstance)
## An item was mounted (see mount()): the kit built no nodes for it.
signal item_mounted(item: ItemInstance)

## The group every ItemKit is in.
const GROUP := &"item_kit"
## Held groups bigger than this across (m) are drawn shrunk to fit the hand.
const HELD_MAX_SIZE := 0.8
## Held groups wider than this (radius, m) are drawn farther out, so their
## near side is no closer than a small item's.
const HELD_CLEAR_RADIUS := 0.27
## The meta on bodies and shapes naming the item (group member) they are.
const ITEM_META := &"item"
# The meta on visuals the kit moves with their bodies (separate spaces).
const _FOLLOW_META := &"item_kit_follow"
# A surface whose normal's up part is above this is floor-like (the floor
# test of placement_math.surface_ok()).
const _FLOOR_LIKE := 0.7

## The scene's own physics space.
var root_space: ItemSpace
## Every item in the game (attached ones too).
var items: Array[ItemInstance] = []
## Openings rays and drops go through.
var passages: Array[ItemPassage] = []
## Placement rules (see the class description).
var rules: Array[Callable] = []

# Per group root (by instance id): {center, radius} of the whole group,
# relative to the root.
var _group_info := {}
var _rid_providers: Array[Callable] = []
var _space_state_providers: Array[Callable] = []
var _frame_providers: Array[Callable] = []
var _placement_hosts: Array[Object] = []
# Placement ghosts, one per owner (see show_ghost()), by the owner's
# instance id (0: the ownerless one): [owner, ghost node].
var _kit_ghosts := {}


func _init() -> void:
	name = "ItemKit"
	root_space = ItemSpace.new(&"world", self)


func _enter_tree() -> void:
	add_to_group(GROUP)


func _ready() -> void:
	_pending.erase(self)
	ItemPortalsBridge.attach(self)


## The ItemKit of `node`'s scene tree, made under the current scene (added
## when the tree is next free to take it) if there's none.
static func of(node: Node) -> ItemKit:
	var tree := node.get_tree()
	var found := tree.get_first_node_in_group(GROUP)
	if found != null:
		return found as ItemKit
	for kit in _pending:
		if is_instance_valid(kit) and kit.get_meta(&"tree") == tree:
			return kit
	var kit := ItemKit.new()
	kit.set_meta(&"tree", tree)
	_pending.append(kit)
	var parent: Node = tree.current_scene if tree.current_scene != null else tree.root
	parent.add_child.call_deferred(kit)
	return kit

static var _pending: Array[ItemKit] = []


## Adds a placement rule.
func add_rule(rule: Callable) -> void:
	rules.append(rule)


## Adds a passage.
func add_passage(passage: ItemPassage) -> void:
	if passage not in passages:
		passages.append(passage)


## Removes a passage.
func remove_passage(passage: ItemPassage) -> void:
	passages.erase(passage)


## Adds a placement host: something that takes items placed on it (a moving
## vehicle, a cart, a roof rack) instead of the kit fixing them in the world.
## Placement mode works on it as anywhere else (ghost, turn, distance, grid,
## cancel); a spot on it (see spot_for()) names it as `spot.host`, and
## place() hands the item to it. A host is the body itself (a Node3D whose
## shapes, or its descendants' shapes, are hit) or any object with
## `placement_body() -> Node3D` naming that body. It answers:
## - `accepts_placement(item: ItemInstance, hit: Dictionary) -> String`
##   (optional): "" to accept, else why not (a translation key or plain
##   text, or `[key, args]`; shown as the prompt, with a red ghost). Runs after the kit's own checks and the rules (add_rule()).
## - `place_item(item: ItemInstance, spot: Dictionary) -> bool`: takes the
##   item, typically `kit.mount(item, space, self)` and nodes of its own at
##   `spot.local_transform` under its body; true if it did. False leaves the
##   item where it was (in the hand).
## Removal (ItemCarrier's removal mode, take_off()): for a MOUNTED item it
## owns (ItemInstance.host), a host may also answer, both optional:
## - `can_remove(item: ItemInstance) -> String`: "" to let it come off, else
##   why not (a translation key or plain text, or `[key, args]`; shown as
##   the prompt; "Take the light off the rack first").
##   Asked about the item aimed at (a member of a mounted group is asked
##   about through its group's root's host). Without it: always allowed.
## - `remove_item(item: ItemInstance) -> bool`: let go of it (free the nodes
##   built for it); true if it did. The kit then takes it into the hand
##   (pick_up(), so item_picked_up fires). False leaves it mounted. Without
##   it, the kit just takes it (free your nodes on item_picked_up).
## For the gaze to find a mounted item, tag the collision nodes built for it
## with tag_item_nodes(); a hit on them also hands placement to its host.
## Snapping (optional): a host with fixed attachment points answers
## - `snap_spot(item: ItemInstance, hit: Dictionary) -> Dictionary`: a whole
##   spot to snap the item to (see snap_spot_for()), or {} for none. Asked
##   before the surface spot is worked out; mount_point_spot() does it for
##   ItemMountPoints. ItemMountHost is a ready-made host that does all this.
func add_placement_host(host: Object) -> void:
	if host != null and host not in _placement_hosts:
		_placement_hosts.append(host)


## Removes a placement host. Items it already took stay where they are.
func remove_placement_host(host: Object) -> void:
	_placement_hosts.erase(host)


## The registered placement hosts.
func placement_hosts() -> Array[Object]:
	return _placement_hosts.duplicate()


## The body a placement host stands for: `host.placement_body()` if it has
## one, else the host itself (null if it isn't a Node3D).
func placement_host_body(host: Object) -> Node3D:
	if host == null or not is_instance_valid(host):
		return null
	if host.has_method(&"placement_body"):
		return host.call(&"placement_body") as Node3D
	return host as Node3D


## The placement host a hit is on, or null: on a mounted item (nodes tagged
## with tag_item_nodes()) whose owner (ItemInstance.host) is a registered
## host, that host; else the registered host whose body is the hit collider
## or one of its ancestors (the nearest wins). Override to resolve hosts
## another way.
func placement_host_for(hit: Dictionary) -> Object:
	if _placement_hosts.is_empty() or hit.is_empty():
		return null
	var under := item_from_hit(hit)
	if under != null:
		var group := root_of(under)
		if group.state == State.MOUNTED and group.host != null and is_instance_valid(group.host) \
				and group.host in _placement_hosts:
			return group.host
	var collider: Object = hit.get("collider")
	if collider == null and hit.has("collider_id"):
		collider = instance_from_id(hit.collider_id)
	var n := collider as Node
	while n != null:
		for host in _placement_hosts:
			if is_instance_valid(host) and placement_host_body(host) == n:
				return host
		n = n.get_parent()
	return null


## Adds a source of the RIDs that stand for a body in queries:
## `func(body: CollisionObject3D) -> Array[RID]`, [] for no opinion. The
## portals bridge adds one (a body straddling a portal also has a stand-in
## and proxies).
func add_rid_provider(provider: Callable) -> void:
	_rid_providers.append(provider)


## Adds a source of the physics space a body is simulated in now:
## `func(body: CollisionObject3D) -> PhysicsDirectSpaceState3D`, null for no
## opinion. The portals bridge adds one (a portal physics space while a body
## straddles a portal).
func add_space_state_provider(provider: Callable) -> void:
	_space_state_providers.append(provider)


## Every RID that stands for `body` in physics queries, for an `exclude`
## list: the body's own, and whatever stands for it elsewhere (a portal's
## copies of it). Build it for each query; don't keep it.
func body_rids(body: CollisionObject3D) -> Array[RID]:
	if body == null or not is_instance_valid(body):
		return []
	for provider in _rid_providers:
		var rids: Array[RID] = provider.call(body)
		if not rids.is_empty():
			return rids
	var own: Array[RID] = [body.get_rid()]
	return own


## The physics space `body` is simulated in now, for queries about its
## surroundings: its world's, or another one a bridge knows of (a portal
## physics space while it straddles a portal).
func body_space_state(body: CollisionObject3D) -> PhysicsDirectSpaceState3D:
	if body == null or not is_instance_valid(body) or not body.is_inside_tree():
		return null
	for provider in _space_state_providers:
		var state: PhysicsDirectSpaceState3D = provider.call(body)
		if state != null:
			return state
	return body.get_world_3d().direct_space_state


# --- Making and removing -----------------------------------------------------------

## Makes an item of a kind (an ItemDefinition, or an id in ItemCatalog) at
## `t`, loose or fixed, in `space` (default: the root space). Null if there's
## no such kind.
func spawn(kind: Variant, t: Transform3D, space: ItemSpace = null, fixed := false) -> ItemInstance:
	var def := _definition(kind)
	if def == null:
		push_warning("ItemKit: no item kind %s" % str(kind))
		return null
	var item := ItemInstance.new(def)
	items.append(item)
	_kit_build(item, State.FIXED if fixed else State.LOOSE, space if space != null else root_space, t)
	item_spawned.emit(item)
	return item


## Makes an item of a kind straight into a hand.
func spawn_held(kind: Variant, hand: Node3D) -> ItemInstance:
	var def := _definition(kind)
	if def == null:
		return null
	var item := ItemInstance.new(def)
	items.append(item)
	item_spawned.emit(item)
	pick_up(item, hand)
	return item


## Makes an item of a kind straight into MOUNTED in `space` (default: the
## root space), with these per-copy values (see ItemDefinition.variant()),
## without building a body first: for parts placed in an editor and for save
## loads. The game builds its nodes. `host` (optional) is who owns it, kept
## in ItemInstance.host. Null if there's no such kind.
func spawn_mounted(kind: Variant, space: ItemSpace = null, values := {}, host: Object = null) -> ItemInstance:
	var def := _definition(kind)
	if def == null:
		push_warning("ItemKit: no item kind %s" % str(kind))
		return null
	var item := ItemInstance.new(def.variant(values) if not values.is_empty() else def)
	items.append(item)
	_set_group_state(item, State.MOUNTED, space if space != null else root_space)
	item.host = host
	item_spawned.emit(item)
	item_mounted.emit(item)
	return item


## Takes an item and what's on it out of the game.
func remove(item: ItemInstance) -> void:
	if item.parent != null:
		detach(item)
	else:
		_kit_clear(item)
	for entry in members(item):
		items.erase(entry[0])
		(entry[0] as ItemInstance).host = null
	item_removed.emit(item)


# --- Verbs -------------------------------------------------------------------------

## Takes an item, and what's on it, into a hand (a Node3D the visual goes
## under, moving with the carrier). If it was on something, it's detached.
func pick_up(item: ItemInstance, hand: Node3D) -> void:
	if item.parent != null:
		detach(item)
	else:
		_kit_clear(item)
	_set_group_state(item, State.HELD, null)
	item.carrier = hand
	item.visual = held_visual(item, ItemVisualsDefault.HELD)
	hand.add_child(item.visual)
	item_picked_up.emit(item, hand)


## Lets go of a group at `t` in `space` (default: the root space), moving at
## `velocity` (in that space's coordinates).
func drop(item: ItemInstance, t: Transform3D, velocity := Vector3.ZERO, space: ItemSpace = null,
		spin := Vector3.ZERO) -> void:
	item.pinned = false
	_kit_build(item, State.LOOSE, space if space != null else root_space, t, velocity, spin)
	item_dropped.emit(item)


## Throws a group: lets go of it at `t` in `space` moving at `velocity`.
func throw(item: ItemInstance, t: Transform3D, velocity: Vector3, space: ItemSpace = null,
		spin := Vector3.ZERO) -> void:
	drop(item, t, velocity, space, spin)
	item_thrown.emit(item, velocity)


## Fixes a group in place at a spot from spot_for() (it must be valid): on its
## own, or attached to the fixed item the spot is on. On a placement host
## (`spot.host`), the host's place_item(item, spot) takes it instead; if it
## refuses, the item is left as it was (in the hand) and item_placed doesn't
## fire.
## Items that place loose (places_loose(): the definition's placement_state,
## or the project setting item_kit/placement/world_state) are set down
## instead: a LOOSE body at the spot, not moving, never attached (on a fixed
## item it rests on it as its own body). On a wall or a ceiling
## (loose_spot_pins()) it's pinned there (ItemInstance.pinned): frozen
## until it's picked up.
func place(item: ItemInstance, spot: Dictionary) -> void:
	var host: Object = spot.get("host")
	if host != null:
		if is_instance_valid(host) and host.has_method(&"place_item") and host.call(&"place_item", item, spot):
			item_placed.emit(item)
		return
	if places_loose(item, spot):
		item.pinned = loose_spot_pins(item, spot)
		_kit_build(item, State.LOOSE, spot.get("space", root_space), spot.transform)
		item_placed.emit(item)
		return
	var on: ItemInstance = spot.get("parent")
	if on != null:
		attach(item, on, spot.transform)
	else:
		_kit_build(item, State.FIXED, spot.space, spot.transform)
	item_placed.emit(item)


## What placing `item` (a group: its root's definition decides) in the world
## leaves it as, State.LOOSE or State.FIXED: its definition's
## placement_state, or for INHERIT the project setting
## item_kit/placement/world_state ("LOOSE"; anything else is FIXED).
## Override to decide per item at run time.
func placement_state_for(item: ItemInstance) -> State:
	var def := root_of(item).definition
	if def != null:
		match def.placement_state:
			ItemDefinition.PlacementState.LOOSE:
				return State.LOOSE
			ItemDefinition.PlacementState.FIXED:
				return State.FIXED
	var setting := str(ItemKitSettings.value("placement/world_state")).strip_edges().to_upper()
	return State.LOOSE if setting == "LOOSE" else State.FIXED


## Whether place() sets `item` down loose at `spot` rather than fixing it:
## the spot has no placement host (a host always decides itself) and
## placement_state_for(item) is LOOSE. The carrier's prompt asks this too.
## Stacked on a loose item (stack_spot()), it's always set down loose (as its
## own body on top), whatever its placement_state.
func places_loose(item: ItemInstance, spot: Dictionary) -> bool:
	if spot.get("host") != null:
		return false
	var on: Variant = spot.get("stack")
	if on is ItemInstance and root_of(on).state == State.LOOSE:
		return true
	return placement_state_for(item) == State.LOOSE


## Whether an item set down loose at `spot` is pinned there (see
## ItemInstance.pinned) rather than left to settle: true unless the spot's
## surface is floor-like (its normal, in surface_frame() of the spot's hit,
## points up as a floor's does), so an item set on a wall or a ceiling stays
## where it was put. Override to choose otherwise.
func loose_spot_pins(_item: ItemInstance, spot: Dictionary) -> bool:
	var n: Vector3 = spot.get("normal", Vector3.UP)
	var hit: Dictionary = spot.get("hit", {})
	var frame := surface_frame(hit) if not hit.is_empty() else Basis.IDENTITY
	return (frame.inverse() * n).normalized().y <= _FLOOR_LIKE


## Pins a LOOSE group where it is (its body frozen; E still picks it up) or
## lets it go (`on` false: it falls or settles). For save loads: spawn it,
## then pin it. No effect on an item that isn't a LOOSE root.
func set_pinned(item: ItemInstance, on: bool) -> void:
	if item == null or item.parent != null or item.state != State.LOOSE:
		return
	item.pinned = on
	if item.body is RigidBody3D:
		_kit_pin_body(item.body as RigidBody3D, on)


## Mounts a group on a moving part of something in `space` (default: the
## root space), taking it from a hand, from what it was attached to, or from
## the world. It stays in `items`, but the kit frees its body and visual and
## builds none: the game owns its nodes (and keeps what it needs in `data`).
## The carrier holding it lets go of it. pick_up() / ItemCarrier.take() take
## it back. `host` (optional) is who owns it now (a placement host), kept in
## ItemInstance.host until it leaves MOUNTED.
func mount(item: ItemInstance, space: ItemSpace = null, host: Object = null) -> void:
	var holder := _kit_carrier_holding(item)
	if item.parent != null:
		detach(item)
	else:
		_kit_clear(item)
	forget_group(item)
	_set_group_state(item, State.MOUNTED, space if space != null else root_space)
	item.host = host
	if holder != null:
		holder.held = null
		holder.set_placing(false)
	item_mounted.emit(item)


## Why `item` can't be taken off what it's on into a hand (removal mode), or
## "" if it can, as the text to show (translated, see ItemKitText; the key
## is in removal_reason()). Only items that aren't loose come off this way:
## FIXED and ATTACHED ones always can; a MOUNTED one (or a member of a
## mounted group) asks its group's owner (ItemInstance.host),
## `can_remove(item)` if the host has it: a String (a translation key or
## plain text, "" = it may) or `[key, {placeholder = value}]`. Loose and
## held items get a reason.
func removal_refusal(item: ItemInstance) -> String:
	return removal_reason(item).reason


## removal_refusal() with the untranslated key: `{reason, reason_key,
## reason_args}` (see ItemKitText.reason()), all empty if it may come off.
func removal_reason(item: ItemInstance) -> Dictionary:
	if item == null:
		return ItemKitText.reason("ITEM_KIT_REASON_NOTHING_TO_TAKE_OFF")
	var group := root_of(item)
	if item.state == State.HELD or group.state == State.HELD:
		return ItemKitText.reason("ITEM_KIT_REASON_IN_A_HAND")
	if item.state == State.LOOSE:
		return ItemKitText.reason("ITEM_KIT_REASON_NOT_ON_ANYTHING")
	if group.state == State.MOUNTED and group.host != null and is_instance_valid(group.host) \
			and group.host.has_method(&"can_remove"):
		return ItemKitText.reason(group.host.call(&"can_remove", item))
	return ItemKitText.reason("")


## Takes an item that isn't loose (and what's on it) off what it's on, into
## `hand`, if removal_refusal() allows it. FIXED and ATTACHED items come off
## through pick_up() (detached, the group they came from rebuilt). A MOUNTED
## one is first handed back by its owner, `host.remove_item(item) -> bool`
## if it has it (false: it stays mounted), then picked up. True if the item
## is now in `hand`.
## Out of the middle of a stack (#40): items stacked on it
## (is_stack_member()) stay, settling down into its place (close_stack_gap()),
## so only it, and what's on it that isn't stacked, comes off. Its
## definition's close_gap_on_removal leaves anything resting on its top
## face too. For a MOUNTED group the host decides: the kit closes no gap
## there (a host calls close_stack_gap() from remove_item(), as
## ItemMountHost does).
func take_off(item: ItemInstance, hand: Node3D) -> bool:
	if item == null or hand == null or not removal_refusal(item).is_empty():
		return false
	var group := root_of(item)
	if group.state == State.MOUNTED and group.host != null and is_instance_valid(group.host) \
			and group.host.has_method(&"remove_item"):
		if not group.host.call(&"remove_item", item):
			return false
	if item not in items:
		return false
	if not (item.state == State.HELD and item.carrier == hand):
		if root_of(item).state != State.MOUNTED:
			close_stack_gap(item)
		pick_up(item, hand)
	return item.state == State.HELD and item.carrier == hand


## Whether `item` is stacked on the item it's attached to: both stackable,
## that one's stack_tags take it, its stack axis lined up with the lower
## one's, and its bottom face's middle on the lower one's top face's middle
## (where stack_spot() puts it, any turn about the axis). An item placed
## off-centre, or not stackable, is just resting there.
static func is_stack_member(item: ItemInstance) -> bool:
	if item == null or item.parent == null:
		return false
	var lower := item.parent.definition
	var upper := item.definition
	if lower == null or upper == null or not lower.takes_on_stack(upper):
		return false
	var rel := item.rel
	if (rel.basis * upper.stack_direction()).normalized().dot(lower.stack_direction()) < _STACK_ALIGNED:
		return false
	var want := _PlacementMath.stack_face(lower, true) - rel.basis * _PlacementMath.stack_face(upper, false)
	return rel.origin.distance_to(want) <= _STACK_SLACK


## The items attached to `item` that stay behind when it's taken out of a
## stack (take_off(), close_stack_gap()): those stacked on it
## (is_stack_member()), plus, if its definition's close_gap_on_removal is
## on, any resting on its top face (their origin, the middle of the face
## they rest by, within 2 cm of it along its stack axis). The rest come off
## with it. Override to choose otherwise.
func stack_gap_items(item: ItemInstance) -> Array[ItemInstance]:
	var out: Array[ItemInstance] = []
	if item == null or item.definition == null:
		return out
	var def := item.definition
	var a := def.stack_direction()
	var top := _PlacementMath.stack_face(def, true).dot(a)
	for c: ItemInstance in item.children:
		if is_stack_member(c) or (def.close_gap_on_removal and absf(c.rel.origin.dot(a) - top) <= _STACK_PROBE):
			out.append(c)
	return out


## Where something at `above_t` ends up once an item of kind `removed` at
## `removed_t` (both in the same coordinates) is pulled out from under it:
## moved down along the removed item's stack axis by its height there (its
## top face's middle to its bottom face's middle), so what was on the
## removed item's top face is on the face it rested by. The gap-closing
## maths of close_stack_gap(), for a host keeping its own stacks.
static func closed_gap_transform(removed: ItemDefinition, removed_t: Transform3D, above_t: Transform3D) -> Transform3D:
	if removed == null:
		return above_t
	var drop := _PlacementMath.stack_face(removed, false) - _PlacementMath.stack_face(removed, true)
	return removed_t * Transform3D(Basis.IDENTITY, drop) * removed_t.affine_inverse() * above_t


## Takes `item` out from under what stays (stack_gap_items()), leaving it
## where it is with the rest: those items (with what's on them) move down
## into its place (closed_gap_transform()), in order and centred, and are
## attached to what it was attached to; the group is rebuilt. For a group
## root, each becomes a group of its own in the root's state and space
## there; under a MOUNTED root, a MOUNTED root with the same host and no
## nodes (the host draws it; work out where with closed_gap_transform()
## from stack_gap_items() first). Nothing for a held item. Returns the items
## that moved. take_off() calls it; a host calls it from remove_item().
func close_stack_gap(item: ItemInstance) -> Array[ItemInstance]:
	var moved := stack_gap_items(item)
	if moved.is_empty():
		return moved
	var root := root_of(item)
	if item.state == State.HELD or root.state == State.HELD:
		moved.clear()
		return moved
	var root_t := _kit_root_transform(root)
	for c in moved:
		item.children.erase(c)
	if item.parent != null:
		for c in moved:
			c.rel = closed_gap_transform(item.definition, item.rel, item.rel * c.rel)
			c.parent = item.parent
			item.parent.children.append(c)
		_kit_rebuild(root, root_t)
		return moved
	var lin := Vector3.ZERO
	var ang := Vector3.ZERO
	if root.body is RigidBody3D:
		lin = (root.body as RigidBody3D).linear_velocity
		ang = (root.body as RigidBody3D).angular_velocity
	for c in moved:
		var t := closed_gap_transform(item.definition, root_t, root_t * c.rel)
		c.parent = null
		c.rel = Transform3D.IDENTITY
		if root.state == State.MOUNTED:
			forget_group(c)
			_set_group_state(c, State.MOUNTED, root.space)
			c.host = root.host
		else:
			_kit_build(c, root.state, root.space, t, lin, ang)
	_kit_rebuild(root, root_t)
	return moved


## Moves a loose or fixed group to another space (a passage handing it
## across), keeping its state, at `t` with `velocity` there.
func move_to_space(item: ItemInstance, space: ItemSpace, t: Transform3D, velocity := Vector3.ZERO,
		spin := Vector3.ZERO) -> void:
	var from := item.space
	_kit_build(item, item.state, space, t, velocity, spin)
	item_changed_space.emit(item, from, space)


## Attaches `item` (and what's on it) to `parent` at `t`, a transform in the
## parent's space, and rebuilds the parent's group with it.
func attach(item: ItemInstance, parent: ItemInstance, t: Transform3D) -> void:
	var root := root_of(parent)
	var root_t := _kit_root_transform(root)
	_kit_clear(item)
	item.parent = parent
	parent.children.append(item)
	item.rel = (root_t * chain_of(parent)).affine_inverse() * t
	_kit_rebuild(root, root_t)


## Takes an item (and what's on it) off what it's attached to, and rebuilds
## the group it came from without it. The item is left without nodes.
func detach(item: ItemInstance) -> void:
	var root := root_of(item)
	var root_t := _kit_root_transform(root)
	item.parent.children.erase(item)
	item.parent = null
	item.rel = Transform3D.IDENTITY
	_kit_rebuild(root, root_t)


# --- Placement ---------------------------------------------------------------------

## Where `item` would go against the surface of a hit from ItemRay.cast():
## {transform, normal, space, through, parent, host, hit, valid, reason,
## reason_key, reason_args} (plus local_transform on a host). `reason` is
## the text shown ("" when valid), `reason_key` the key (or plain text) it
## came from and `reason_args` its values (see ItemKitText.reason()). `forward` and
## `up_hint` are the viewer's, in the coordinates the ray started in (the
## hit's `through` maps them across passages); `turn` turns it about the
## surface's normal; `grid` > 0 snaps it to a grid of that size from
## `grid_origin` (in the hit's space). On a fixed item, `parent` is that item
## (placing attaches to it, unless the item places loose: places_loose()). Otherwise, on a placement host's body (see
## add_placement_host()), `host` is that host and `local_transform` the
## spot in its body's frame (`transform` stays in the space's coordinates);
## the host's accepts_placement() runs after the rules. `hit` is the hit
## given (a host may look at its collider and shape). Which way is up, for
## the surface test and the item's orientation, comes from
## surface_frame(hit): the space's +Y unless the hit, a frame provider or a
## placement host gives a body's frame (a tilted vehicle).
## Snapping comes first: if a placement host snaps the item to one of its
## points (snap_spot_for()) and the snap is valid, that spot is returned
## instead (with `snap` set; turn and grid don't apply to it). A refused
## snap (a taken point, an item it doesn't take) is returned only when the
## surface spot is refused too (aiming at the host's body or the point's
## occupant), so it explains why; a valid surface spot near a mount (the
## floor past a vehicle) wins over it.
## Stacking (#34) comes next: a stackable item aimed at a placed (FIXED,
## ATTACHED or LOOSE, not pinned) stackable item that takes it snaps
## centred on top (stack_spot(), `turn` about the stack axis; grid ignored);
## a refused stack spot (in the way, a rule) is returned only when the
## surface spot is refused too. Items mounted on a host stack through the
## host's snap_spot() instead.
func spot_for(item: ItemInstance, hit: Dictionary, forward: Vector3, up_hint: Vector3, turn := 0.0,
		grid := 0.0, grid_origin := Vector3.ZERO) -> Dictionary:
	if turn != 0.0 and not hit.has("turn"):
		hit = hit.merged({turn = turn})
	var snapped := snap_spot_for(item, hit)
	if not snapped.is_empty() and snapped.valid:
		return snapped
	var stacked := _kit_world_stack(item, hit, turn)
	if not stacked.is_empty() and stacked.valid:
		return stacked
	var def := item.definition
	var space: ItemSpace = hit.get("space", root_space)
	var through: Transform3D = hit.get("through", Transform3D.IDENTITY)
	var n: Vector3 = (hit.normal as Vector3).normalized()
	var fwd := (through.basis * forward).normalized()
	var up := (through.basis * up_hint).normalized()
	# The surface test, the item's orientation and the grid are worked out in
	# the frame of what's hit (its +Y is up), then mapped back to the space.
	var frame := surface_frame(hit)
	var to_frame := frame.inverse()
	var n_f := (to_frame * n).normalized()
	var basis_f := _PlacementMath.placement_basis(def, n_f, to_frame * fwd, to_frame * up, turn)
	var pos: Vector3 = hit.position
	if grid > 0.0:
		pos = frame * _PlacementMath.snap_position(def, basis_f, to_frame * pos, n_f, to_frame * grid_origin, grid)
	var spot := {transform = Transform3D(frame * basis_f, pos), normal = n, space = space, through = through,
		parent = null, host = null, hit = hit, valid = false, reason = "", reason_key = "", reason_args = {}}
	var under := item_from_hit(hit)
	if under != null and root_of(under).state == State.FIXED:
		spot.parent = under
	else:
		var host := placement_host_for(hit)
		var host_body := placement_host_body(host)
		if host_body != null:
			spot.host = host
			var to_world := space.space_to_world() * (spot.transform as Transform3D)
			spot.local_transform = host_body.global_transform.affine_inverse() * to_world
	if not _PlacementMath.surface_ok(def, n_f):
		_kit_set_reason(spot, "ITEM_KIT_REASON_SURFACE_" + _PlacementMath.surface_key(def))
	elif under != null and root_of(under).state == State.LOOSE:
		_kit_set_reason(spot, "ITEM_KIT_REASON_ON_LOOSE")
	elif under != null and root_of(under).state == State.MOUNTED and spot.host == null:
		# Fixed in the world, it would be left behind by what the item rides.
		_kit_set_reason(spot, "ITEM_KIT_REASON_NO_HOST")
	elif not fits(item, space, spot.transform):
		_kit_set_reason(spot, "ITEM_KIT_REASON_BLOCKED")
	else:
		var ctx := {item = item, spot = spot, space = space, hit = hit}
		for rule in rules:
			if _kit_set_reason(spot, rule.call(ctx)):
				break
		if spot.reason_key.is_empty() and spot.host != null and spot.host.has_method(&"accepts_placement"):
			_kit_set_reason(spot, spot.host.call(&"accepts_placement", item, hit))
	spot.valid = spot.reason_key.is_empty()
	if not spot.valid and not snapped.is_empty():
		return snapped
	if not spot.valid and not stacked.is_empty():
		return stacked
	return spot


## The spot `item` (a held stackable group: its root's definition counts)
## snaps to stacked on the stackable item a hit is on (see
## ItemDefinition.stackable, stack_tags), or {} for no stack. A host's
## snap_spot() may return it as is (a vehicle carrying spare tyres): for an
## item mounted on a host, `host` is that host (its ItemInstance.host).
## The stack is followed up to its top first (aiming at any item in a
## column stacks on the topmost), through stackable items resting on each
## other's top face. {} when: the item isn't stackable; the hit isn't on an
## item; the top item isn't stackable or its stack_tags don't take the item;
## it's held, pinned (see ItemInstance.pinned: nothing stacks on an item
## pinned to a wall or a ceiling), or mounted without a host; or the result
## would be set down loose (on a loose item, or an item that places loose)
## with the stack axis not pointing up (it would slide off).
## The spot: {transform (centred on top: ItemDefinition.stack_axis lined up
## with the lower item's, turned like it plus `hit.turn` (radians, about
## the stack axis; default 0)), normal (the stack axis), space, through,
## parent (the item below if its group is FIXED: place() attaches to it,
## unless the item places loose), host, hit, snap and stack (the item
## below), local_transform (on a host), valid, reason, reason_key,
## reason_args}. Refused only when something is in the way (fits()); the
## rules (add_rule()) aren't run here (spot_for() and snap_spot_for() run
## them).
## The lower item's place comes from the collider hit (the kit's body, or
## a host's node tagged with tag_item_nodes(), whose origin is the tagged
## item's).
func stack_spot(item: ItemInstance, hit: Dictionary) -> Dictionary:
	if item == null or hit.is_empty():
		return {}
	var held := root_of(item)
	var def := held.definition
	if def == null or not def.stackable:
		return {}
	var on := item_from_hit(hit)
	if on == null:
		return {}
	var space: ItemSpace = hit.get("space", root_space)
	var on_t: Variant = _kit_member_transform(on, _kit_hit_collider(hit), space)
	if on_t == null:
		return {}
	for i in _STACK_MAX_CLIMB:
		var above := _kit_item_above(on, on_t, space, held)
		if above.is_empty():
			break
		on = above[0]
		on_t = above[1]
	var group := root_of(on)
	if group == held or group.state == State.HELD or group.pinned or on.definition == null \
			or not on.definition.takes_on_stack(def):
		return {}
	var host: Object = null
	if group.state == State.MOUNTED:
		host = group.host
		if host == null or not is_instance_valid(host):
			return {}
	var t := _PlacementMath.stack_transform(on.definition, on_t, def, float(hit.get("turn", 0.0)))
	var axis := ((on_t as Transform3D).basis * on.definition.stack_direction()).normalized()
	if host == null and (group.state == State.LOOSE or placement_state_for(held) == State.LOOSE) \
			and (surface_frame(hit).inverse() * axis).normalized().y <= _FLOOR_LIKE:
		return {}
	var spot := {transform = t, normal = axis, space = space, through = hit.get("through", Transform3D.IDENTITY),
		parent = on if group.state == State.FIXED else null, host = host, hit = hit, snap = on, stack = on,
		valid = false, reason = "", reason_key = "", reason_args = {}}
	var body := placement_host_body(host)
	if body != null and body.is_inside_tree():
		spot.local_transform = body.global_transform.affine_inverse() * space.space_to_world() * t
	if not fits(held, space, t):
		_kit_set_reason(spot, "ITEM_KIT_REASON_BLOCKED")
	spot.valid = spot.reason_key.is_empty()
	return spot


# How many items up a stack stack_spot() follows at most.
const _STACK_MAX_CLIMB := 64
# How far past an item's top face stack_spot() looks for the next one (m).
const _STACK_PROBE := 0.02
# How far a stacked item's bottom face's middle may be off the lower one's
# top face's middle and still count as stacked (is_stack_member(), m).
const _STACK_SLACK := 0.01
# How lined up (dot) stack axes must be to count as stacked.
const _STACK_ALIGNED := 0.999
# How far around a freed body _kit_wake_around() wakes loose bodies (m).
const _WAKE_MARGIN := 0.03
const _BOUNDS_META := &"item_kit_bounds"


# The stack spot spot_for() offers in the world (not on a host's item): {}
# with snapping off, else stack_spot() turned by `turn`, rules run on it.
func _kit_world_stack(item: ItemInstance, hit: Dictionary, turn: float) -> Dictionary:
	if hit.get("snap_off", false) or not snapping_enabled():
		return {}
	var under := item_from_hit(hit)
	if under == null or root_of(under).state not in [State.FIXED, State.LOOSE]:
		return {}
	var spot := stack_spot(item, hit.merged({turn = turn}, true))
	if spot.is_empty() or spot.host != null:
		return {}
	spot.hit = hit
	if spot.valid:
		var ctx := {item = item, spot = spot, space = spot.space, hit = hit}
		for rule in rules:
			if _kit_set_reason(spot, rule.call(ctx)):
				break
		spot.valid = spot.reason_key.is_empty()
	return spot


func _kit_hit_collider(hit: Dictionary) -> Object:
	var collider: Object = hit.get("collider")
	if collider == null and hit.has("collider_id"):
		collider = instance_from_id(hit.collider_id)
	return collider if is_instance_valid(collider) else null


# Where group member `m` is, in `space`'s coordinates, from the node a ray
# or query found it by (its group's body, or a host's node tagged with
# tag_item_nodes(), whose origin is the tagged item's). Null if unknown.
func _kit_member_transform(m: ItemInstance, collider: Object, space: ItemSpace) -> Variant:
	var group := root_of(m)
	if is_instance_valid(group.body) and (collider == null or collider == group.body) \
			and group.state in [State.LOOSE, State.FIXED]:
		return group.body.transform * chain_of(m)
	var node := collider as Node3D
	if node == null or not node.is_inside_tree():
		return null
	var rel := chain_of(m)
	var tagged: Variant = node.get_meta(ITEM_META) if node.has_meta(ITEM_META) else null
	if tagged is ItemInstance and root_of(tagged) == group:
		rel = chain_of(tagged).affine_inverse() * rel
	return space.space_to_world().affine_inverse() * node.global_transform * rel


# The stackable item resting on `on`'s top face (found just past the face's
# middle), as [member, transform in space coordinates], or [].
func _kit_item_above(on: ItemInstance, on_t: Transform3D, space: ItemSpace, held: ItemInstance) -> Array:
	var state := space.space_state()
	if state == null or on.definition == null:
		return []
	var axis := (on_t.basis * on.definition.stack_direction()).normalized()
	var q := PhysicsPointQueryParameters3D.new()
	q.position = space.space_to_world() * (on_t * _PlacementMath.stack_face(on.definition, true) + axis * _STACK_PROBE)
	q.collision_mask = space.item_layer
	for r in state.intersect_point(q, 8):
		var m := item_from_hit(r)
		if m == null or m == on or root_of(m) == held or m.definition == null or not m.definition.stackable:
			continue
		var mt: Variant = _kit_member_transform(m, r.get("collider"), space)
		if mt != null:
			return [m, mt]
	return []


## Whether placement snaps to placement hosts' points (snap_spot_for()): the
## item_kit/placement/snap_enabled setting (on by default). Override to
## switch it at run time.
func snapping_enabled() -> bool:
	return bool(ItemKitSettings.value("placement/snap_enabled"))


## The spot a placement host snaps `item` to near `hit` (any ray hit, or a
## probe {position, space, through} where a ray ended on nothing), or {} for
## none. Every registered host with `snap_spot(item, hit) -> Dictionary` is
## asked; a valid answer beats a refused one, then the one nearest the hit
## wins. An answer is a whole spot: `transform` (in the hit's space),
## `local_transform` (in the host body's frame), `reason` ("" = fine; else
## why not, shown with a red ghost: a translation key or plain text, or
## `[key, args]`; it becomes the shown `reason` plus `reason_key` and
## `reason_args`) and `snap` (which point: an ItemMountPoint, an id...);
## missing keys are filled in (`host` = the host, `hit`, `space`,
## `through`, `normal`, `parent` null), and `valid` is `reason` empty. The rules (add_rule()) then run on a valid one; the
## overlap test (fits()) and accepts_placement() don't (the host chose the
## point). {} when snapping is off (snapping_enabled()) or the hit has
## `snap_off = true` (a carrier with snapping off).
## `hit.ray_from` (optional, in the hit's space coordinates) is where the
## ray started, so a host can snap to a point near the line of sight rather
## than only near where it hit (an empty mount point has nothing to hit).
func snap_spot_for(item: ItemInstance, hit: Dictionary) -> Dictionary:
	if item == null or hit.is_empty() or not hit.has("position") or _placement_hosts.is_empty() \
			or hit.get("snap_off", false) or not snapping_enabled():
		return {}
	var at := hit_world_position(hit)
	var best := {}
	var best_distance := INF
	for host in _placement_hosts.duplicate():
		if not is_instance_valid(host) or not host.has_method(&"snap_spot"):
			continue
		var answer: Variant = host.call(&"snap_spot", item, hit)
		if not answer is Dictionary or (answer as Dictionary).is_empty() or not answer.has("transform"):
			continue
		var spot: Dictionary = (answer as Dictionary).duplicate()
		var space: ItemSpace = spot.get("space", hit.get("space", root_space))
		var t: Transform3D = spot.transform
		spot.space = space
		spot.host = spot.get("host", host)
		spot.hit = spot.get("hit", hit)
		spot.through = spot.get("through", hit.get("through", Transform3D.IDENTITY))
		spot.normal = spot.get("normal", t.basis.y.normalized())
		spot.parent = null
		spot.snap = spot.get("snap")
		# A spot from mount_point_spot() comes with its reason already shown
		# and keyed: kept only while the key still gives the text shown (a
		# host may have changed `reason` since). Any other answer's reason is
		# a key, text or [key, args].
		if not (spot.has("reason_key") and spot.get("reason") is String
				and ItemKitText.text([spot.reason_key, spot.get("reason_args", {})]) == spot.reason):
			_kit_set_reason(spot, spot.get("reason", ""))
		spot.valid = spot.reason_key.is_empty() and spot.get("valid", true)
		if not spot.has("local_transform"):
			var body := placement_host_body(spot.host)
			if body != null and body.is_inside_tree():
				spot.local_transform = body.global_transform.affine_inverse() * space.space_to_world() * t
		var d := (space.space_to_world() * t.origin).distance_to(at)
		if best.is_empty() or (spot.valid and not best.valid) or (spot.valid == best.valid and d < best_distance):
			best = spot
			best_distance = d
	if best.is_empty() or not best.valid:
		return best
	var ctx := {item = item, spot = best, space = best.space, hit = hit}
	for rule in rules:
		if _kit_set_reason(best, rule.call(ctx)):
			best.valid = false
			break
	return best


# Puts a reason (a key or plain text, [key, args], or none) on a spot as
# `reason` (shown, translated), `reason_key` and `reason_args`. True if it
# is a refusal (the key isn't empty).
static func _kit_set_reason(spot: Dictionary, value: Variant) -> bool:
	var r := ItemKitText.reason(value)
	spot.reason = r.reason
	spot.reason_key = r.reason_key
	spot.reason_args = r.reason_args
	return not r.reason_key.is_empty()


## The default snapping for a host with ItemMountPoints (ItemMountHost uses
## it; a host of your own can call it from its snap_spot()): the spot on
## the point among `points` nearest the hit within the point's snap_radius
## (nearest the line of sight from `hit.ray_from` to the hit, when the hit
## has it; on the host's own body a little past the hit too), preferring a
## point that takes the item. A point behind a surface that isn't the
## host's (a wall between) isn't snapped to. The item's origin goes
## on the point with the point's axes (+Y out of a floor mount, +Z out of a
## wall mount). `snap` is the point; `reason` its refusal (ItemMountPoint.
## refusal(): taken, or a tag that doesn't match). {} if no point is near,
## or the host's body isn't in the hit's world.
func mount_point_spot(item: ItemInstance, hit: Dictionary, points: Array, host: Object) -> Dictionary:
	var body := placement_host_body(host)
	if item == null or body == null or not body.is_inside_tree() or hit.is_empty() or not hit.has("position"):
		return {}
	var space: ItemSpace = hit.get("space", root_space)
	if not is_instance_valid(space.body_parent) or not space.body_parent.is_inside_tree() \
			or space.body_parent.get_world_3d() != body.get_world_3d():
		return {}
	var to_world := space.space_to_world()
	var at := to_world * (hit.position as Vector3)
	var from: Vector3 = to_world * (hit.ray_from as Vector3) if hit.has("ray_from") else at
	var dir := (at - from).normalized()
	# Looking at what's on a point is looking at the point.
	var under := item_from_hit(hit)
	var under_root: ItemInstance = root_of(under) if under != null else null
	# Whether the hit is on the host (its body, or an item it holds). Off
	# the host, a point behind the surface hit (through a wall or floor)
	# can't be snapped to.
	var on_host := under_root != null and under_root.host == host
	var collider: Object = hit.get("collider")
	if collider == null and hit.has("collider_id"):
		collider = instance_from_id(hit.collider_id)
	var n := collider as Node
	while n != null and not on_host:
		on_host = n == body
		n = n.get_parent()
	var facing := Vector3.ZERO
	if not on_host and hit.has("normal"):
		facing = (to_world.basis * (hit.normal as Vector3)).normalized()
	var best: ItemMountPoint = null
	var best_ok := false
	var best_distance := INF
	for p in points:
		var point := p as ItemMountPoint
		if point == null or not point.is_inside_tree():
			continue
		var where := point.global_position
		if (where - at).dot(facing) < -0.02:
			continue
		# On the host, the line of sight counts a little past the hit (a
		# point just under the host's surface).
		var end: Vector3 = at + dir * point.snap_radius if on_host else at
		var d := Geometry3D.get_closest_point_to_segment(where, from, end).distance_to(where)
		if under_root != null and point.occupant == under_root:
			d = 0.0
		if d > point.snap_radius:
			continue
		var ok := point.refusal(item).is_empty()
		if best == null or (ok and not best_ok) or (ok == best_ok and d < best_distance):
			best = point
			best_ok = ok
			best_distance = d
	if best == null:
		return {}
	var world := best.snap_transform()
	var t := to_world.affine_inverse() * world
	var normal := t.basis.y
	if item.definition.attach == ItemDefinition.Attach.WALL:
		normal = t.basis.z
	elif item.definition.attach == ItemDefinition.Attach.CEILING:
		normal = -t.basis.y
	var spot := {transform = t, local_transform = body.global_transform.affine_inverse() * world,
		normal = normal.normalized(), space = space, through = hit.get("through", Transform3D.IDENTITY),
		parent = null, host = host, hit = hit, snap = best}
	# The point's refusal() is what's shown; its key comes from
	# refusal_reason() when that gives the same text (a subclass may
	# override refusal() alone: then the text is the key).
	var shown := best.refusal(item)
	var keyed: Variant = best.refusal_reason(item)
	_kit_set_reason(spot, keyed if ItemKitText.text(keyed) == shown else shown)
	spot.reason = shown
	spot.valid = shown.is_empty()
	return spot


## Where a hit is in its world: its `position` (in its space's coordinates,
## `hit.space`, default the root space) mapped by space_to_world().
func hit_world_position(hit: Dictionary) -> Vector3:
	var space: ItemSpace = hit.get("space", root_space)
	return space.space_to_world() * (hit.get("position", Vector3.ZERO) as Vector3)


## The frame placement on `hit` is worked out in, as a rotation in the hit's
## space coordinates whose +Y is "up" for the surface test and the item's
## orientation (and whose axes the grid follows): `hit.frame` (a Basis) when
## the hit has one, else the first answer of a frame provider, else the
## basis of the placement host's body the hit is on (not on a fixed item),
## else the identity (the space's own axes, whose +Y is up). A moving or
## tilted body (a vehicle) gives its own basis, so walls stay walls when it
## rolls.
func surface_frame(hit: Dictionary) -> Basis:
	var frame: Variant = hit.get("frame")
	if not frame is Basis:
		for provider in _frame_providers:
			frame = provider.call(hit)
			if frame is Basis:
				break
	if not frame is Basis and not _placement_hosts.is_empty():
		var under := item_from_hit(hit)
		if under == null or root_of(under).state != State.FIXED:
			var body := placement_host_body(placement_host_for(hit))
			if body != null:
				var space: ItemSpace = hit.get("space", root_space)
				frame = space.space_to_world().basis.inverse() * body.global_basis
	if not frame is Basis:
		return Basis.IDENTITY
	return (frame as Basis).orthonormalized()


## Adds a source of the frame placement on a hit is worked out in (see
## surface_frame()): `func(hit: Dictionary) -> Variant`, a Basis in the hit's
## space coordinates (`hit.space`, default the root space), or null for no
## opinion. E.g. a vehicle's add-on returns the vehicle body's global basis
## for hits on it in the root space (in a space whose body_parent is the
## vehicle, the space's own axes are already the vehicle's).
func add_frame_provider(provider: Callable) -> void:
	_frame_providers.append(provider)


## Whether a group at `t` in `space` would overlap level geometry or another
## item (itself excluded). `t` is in the space's coordinates (its
## body_parent's), wherever that node is in its world.
func fits(item: ItemInstance, space: ItemSpace, t: Transform3D) -> bool:
	var state := space.space_state()
	if state == null:
		return false
	var exclude := body_rids(item.body)
	var world := space.body_parent.global_transform * t
	for entry in members(item):
		for shape in (entry[0] as ItemInstance).definition.query_shapes():
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = shape[0]
			q.transform = world * (entry[1] as Transform3D) * (shape[1] as Transform3D)
			q.collision_mask = space.static_mask | space.item_layer
			q.exclude = exclude
			for result in state.intersect_shape(q, 8):
				# A body standing for this group (a portal's copy of it) isn't in the way.
				var other := item_of_body(result.collider)
				if other == null or root_of(other) != item:
					return false
	return true


# The meta on a placement ghost: the [item, valid, space] it was built for
# (+ [host, snap] when the host has ghost_visual()).
const _KIT_GHOST_META := &"item_kit_ghost"


## Shows the placement preview of a group at `t` in `space`, tinted by
## whether the spot is valid. This is the ownerless ghost, in the space's
## visual_parent (as always); a carrier shows its own with
## show_owned_ghost() (see there: a subclass overriding show_ghost() or
## hide_ghost() doesn't see those unless it also overrides the owned
## variants).
func show_ghost(item: ItemInstance, t: Transform3D, valid: bool, space: ItemSpace = null) -> void:
	show_owned_ghost(null, item, t, valid, space)


## Hides every placement preview the kit shows: the ownerless one and every
## owner's (show_owned_ghost()).
func hide_ghost() -> void:
	for id in _kit_ghosts.keys():
		_kit_free_ghost(id)


## The preview node now shown, or null: the ownerless one if it's shown,
## else the most recently shown owner's.
func ghost() -> Node3D:
	_kit_prune_ghosts()
	if _kit_ghosts.has(0):
		return (_kit_ghosts[0] as Array)[1]
	var last: Node3D = null
	for id in _kit_ghosts:
		last = (_kit_ghosts[id] as Array)[1]
	return last


## Shows `ghost_owner`'s placement preview of a group at `t` in `space`,
## tinted by whether the spot is valid. Each owner (an ItemCarrier's body, see
## ItemCarrier.ghost_owner()) has a ghost of its own, so several carriers
## (split screen) each show theirs; null is the ownerless ghost of
## show_ghost(). The ghost hangs from, in this order:
## - the body of placement host `host` (the spot's `spot.host`), at `t` in
##   that body's frame (spot.local_transform), so it stays locked to a moving
##   body even when the player doesn't move with it; only when that body is
##   drawn where the space's items are (space.visuals_on_bodies(), same
##   World3D);
## - else `ghost_owner`, at `t` in the owner's frame (worked out on every
##   call), so it moves with the player who places it;
## - else the space's visual_parent, at `t` (as show_ghost()).
## Its physics interpolation is reset on every call (and so whenever it's
## reparented), so it never streaks.
## A host with ghost_visual() draws the ghost itself (see show_spot_ghost());
## called here, its `spot` holds only transform, valid, space and host.
func show_owned_ghost(ghost_owner: Node3D, item: ItemInstance, t: Transform3D, valid: bool,
		space: ItemSpace = null, host: Object = null) -> void:
	_kit_show_ghost(ghost_owner, item, t, valid, space, host, {})


## Shows `ghost_owner`'s placement preview (null: the ownerless one) of a
## group at a spot from spot_for(), where show_owned_ghost() would put it
## (host body > owner > visual_parent), with the spot's host. The way
## ItemCarrier shows its ghost.
## If the spot's host has the optional method
## `ghost_visual(item: ItemInstance, spot: Dictionary) -> Node3D`, the ghost
## is the node it returns (say, the item in its attached form), placed at the
## spot: its own transform is kept, in the item's frame. Return a new node
## that has no parent; the kit owns and frees it. The kit makes it inert
## (ItemVisualsDefault.make_inert(): nothing in it collides, takes rays or
## simulates, and its processing is off) and tints it with the ghost
## materials (GHOST where valid, GHOST_BAD where not), like every ghost. Null
## (or no method): the item's own model, as always. The hook is asked again
## only when the item, `spot.valid`, the space, the host or `spot.snap`
## (null if missing) change; otherwise the node is kept and moved.
## With no hook on the host this is exactly show_owned_ghost() (which it
## calls, so a subclass overriding that still sees every ghost).
func show_spot_ghost(ghost_owner: Node3D, item: ItemInstance, spot: Dictionary) -> void:
	var host: Object = spot.get("host")
	var space: ItemSpace = spot.get("space")
	if not _kit_has_ghost_visual(host):
		show_owned_ghost(ghost_owner, item, spot.transform, spot.valid, space, host)
		return
	_kit_show_ghost(ghost_owner, item, spot.transform, spot.valid, space, host, spot)


func _kit_has_ghost_visual(host: Object) -> bool:
	return host != null and is_instance_valid(host) and host.has_method(&"ghost_visual")


# The cache key part for a value that may be an object (freed later): its id.
static func _kit_key_part(v: Variant) -> Variant:
	if v is Object:
		return (v as Object).get_instance_id() if is_instance_valid(v) else 0
	return v


func _kit_show_ghost(ghost_owner: Node3D, item: ItemInstance, t: Transform3D, valid: bool,
		space: ItemSpace, host: Object, spot: Dictionary) -> void:
	space = space if space != null else root_space
	if not is_instance_valid(ghost_owner):
		ghost_owner = null
	var parent := space.visual_parent
	var local := t
	var host_body: Node3D = placement_host_body(host) if host != null else null
	if host_body != null and host_body.is_inside_tree() and space.visuals_on_bodies() \
			and space.body_parent.is_inside_tree() and host_body.get_world_3d() == space.body_parent.get_world_3d():
		parent = host_body
		local = host_body.global_transform.affine_inverse() * space.space_to_world() * t
	elif ghost_owner != null and ghost_owner.is_inside_tree() and parent.is_inside_tree():
		parent = ghost_owner
		local = ghost_owner.global_transform.affine_inverse() * space.visual_parent.global_transform * t
	_kit_prune_ghosts()
	var id := ghost_owner.get_instance_id() if ghost_owner != null else 0
	var ghost_node: Node3D = (_kit_ghosts[id] as Array)[1] if _kit_ghosts.has(id) else null
	var hooked := _kit_has_ghost_visual(host)
	var key := [item, valid, space]
	if hooked:
		key.append_array([_kit_key_part(host), _kit_key_part(spot.get("snap"))])
	if ghost_node == null or ghost_node.get_meta(_KIT_GHOST_META) != key:
		_kit_free_ghost(id)
		var look: StringName = ItemVisualsDefault.GHOST if valid else ItemVisualsDefault.GHOST_BAD
		ghost_node = null
		if hooked:
			if spot.is_empty():
				spot = {transform = t, valid = valid, space = space, host = host}
			ghost_node = _kit_host_ghost(host, item, spot, look)
		if ghost_node == null:
			ghost_node = build_group_visual(item, look)
		ghost_node.name = "PlacementGhost"
		ghost_node.set_meta(_KIT_GHOST_META, key)
		parent.add_child(ghost_node)
	elif ghost_node.get_parent() != parent:
		ghost_node.reparent(parent, false)
	# Last in the dictionary: the most recently shown (ghost()).
	_kit_ghosts.erase(id)
	_kit_ghosts[id] = [ghost_owner, ghost_node]
	ghost_node.transform = local
	ghost_node.reset_physics_interpolation()


# The ghost a host draws (ghost_visual()), inert and tinted, under a plain
# container; null when it gives none (or one it can't hand over).
func _kit_host_ghost(host: Object, item: ItemInstance, spot: Dictionary, look: StringName) -> Node3D:
	var v: Variant = host.call(&"ghost_visual", item, spot)
	if v == null or not is_instance_valid(v) or not (v is Node):
		return null
	var node: Node = v
	if node.get_parent() != null:
		push_warning("ItemKit: ghost_visual() gave a node that already has a parent; showing the item's own model instead.")
		return null
	if not (node is Node3D):
		push_warning("ItemKit: ghost_visual() gave a node that isn't a Node3D; showing the item's own model instead.")
		node.free()
		return null
	var container := Node3D.new()
	container.add_child(node)
	ItemVisualsDefault.make_inert(container)
	ItemVisualsDefault.apply_look(container, look)
	container.process_mode = Node.PROCESS_MODE_DISABLED
	return container


## Hides `ghost_owner`'s placement preview (null: the ownerless one), leaving
## the others.
func hide_owned_ghost(ghost_owner: Node3D) -> void:
	if ghost_owner == null:
		_kit_free_ghost(0)
	elif is_instance_valid(ghost_owner):
		_kit_free_ghost(ghost_owner.get_instance_id())
	_kit_prune_ghosts()


## The preview node `ghost_owner` shows now (null: the ownerless one), or null.
func owned_ghost(ghost_owner: Node3D) -> Node3D:
	_kit_prune_ghosts()
	var id := 0
	if ghost_owner != null:
		id = ghost_owner.get_instance_id() if is_instance_valid(ghost_owner) else -1
	return (_kit_ghosts[id] as Array)[1] if _kit_ghosts.has(id) else null


func _kit_free_ghost(id: int) -> void:
	if not _kit_ghosts.has(id):
		return
	var ghost_node: Variant = (_kit_ghosts[id] as Array)[1]
	if is_instance_valid(ghost_node):
		(ghost_node as Node).queue_free()
	_kit_ghosts.erase(id)


# Drops ghosts that are gone (freed with a host body or an owner) and those
# of freed owners.
func _kit_prune_ghosts() -> void:
	for id in _kit_ghosts.keys():
		var entry: Array = _kit_ghosts[id]
		if not is_instance_valid(entry[1]) or (id != 0 and not is_instance_valid(entry[0])) \
				or (entry[1] as Node).is_queued_for_deletion():
			_kit_free_ghost(id)


# --- Lookups -----------------------------------------------------------------------

## The item a ray hit (from any physics space), if any: the group member
## whose shape was hit (or its group's root, for a body standing for it).
func item_from_hit(hit: Dictionary) -> ItemInstance:
	if hit.is_empty():
		return null
	var collider: Object = hit.get("collider")
	if collider == null and hit.has("collider_id"):
		collider = instance_from_id(hit.collider_id)
	if collider is CollisionObject3D and hit.has("shape") and int(hit.shape) < _shape_count(collider):
		var owner_id: int = collider.shape_find_owner(hit.shape)
		var owner: Object = collider.shape_owner_get_owner(owner_id)
		if owner != null and owner.has_meta(ITEM_META):
			return owner.get_meta(ITEM_META)
	if collider != null and collider.has_meta(ITEM_META):
		return collider.get_meta(ITEM_META)
	return null


## Tags nodes a host built for an item (a MOUNTED one: the kit builds none)
## so that ray hits on them name it (item_from_hit()): `node` and everything
## under it (a body of its own, or CollisionShape3Ds added to the host's
## body). Tag only the nodes built for the item, never a body of the host's
## own (every hit on it would name the item).
static func tag_item_nodes(node: Node, item: ItemInstance) -> void:
	if node == null:
		return
	node.set_meta(ITEM_META, item)
	for child in node.get_children():
		tag_item_nodes(child, item)


## The item (group root) a body belongs to, or null.
func item_of_body(body: Object) -> ItemInstance:
	if body != null and is_instance_valid(body) and body.has_meta(ITEM_META):
		return body.get_meta(ITEM_META)
	return null


## Where an item is, in its space's coordinates (a held item's visual's
## global transform).
func transform_of(item: ItemInstance) -> Transform3D:
	var root := root_of(item)
	if root.state == State.HELD:
		return (root.visual.global_transform if is_instance_valid(root.visual) else Transform3D.IDENTITY) \
			* chain_of(item)
	return (root.body.transform if is_instance_valid(root.body) else Transform3D.IDENTITY) * chain_of(item)


## Every item in a space (attached ones too).
func items_in(space: ItemSpace) -> Array[ItemInstance]:
	var out: Array[ItemInstance] = []
	for item in items:
		if item.state != State.HELD and item.space == space:
			out.append(item)
	return out


# --- Groups (building blocks, also for subclasses) -------------------------------

## A group's members, root first: [[item, transform relative to the root], ...].
static func members(root: ItemInstance) -> Array:
	var out := [[root, Transform3D.IDENTITY]]
	var i := 0
	while i < out.size():
		var entry: Array = out[i]
		for child: ItemInstance in entry[0].children:
			out.append([child, entry[1] * child.rel])
		i += 1
	return out


## The root of an item's group.
static func root_of(item: ItemInstance) -> ItemInstance:
	var r := item
	while r.parent != null:
		r = r.parent
	return r


## An item's transform relative to its group's root.
static func chain_of(item: ItemInstance) -> Transform3D:
	var t := Transform3D.IDENTITY
	var m := item
	while m.parent != null:
		t = m.rel * t
		m = m.parent
	return t


## A group's middle and how far it reaches from its root: {center, radius}
## (remembered until forget_group()).
func group_info(root: ItemInstance) -> Dictionary:
	var id := root.get_instance_id()
	if not _group_info.has(id):
		var corners := PackedVector3Array()
		for entry in members(root):
			for c in (entry[0] as ItemInstance).definition.corners():
				corners.append(entry[1] * c)
		var center := Vector3.ZERO
		for c in corners:
			center += c
		center /= maxf(corners.size(), 1)
		var radius := 0.0
		for c in corners:
			radius = maxf(radius, c.length())
		_group_info[id] = {center = center, radius = radius}
	return _group_info[id]


## Forgets a group's remembered middle and reach (its members changed).
func forget_group(root: ItemInstance) -> void:
	_group_info.erase(root.get_instance_id())


## A group's size and the middle of its base, in the root's space, as it
## would stand upright: {size, base}.
static func group_bounds(root: ItemInstance) -> Dictionary:
	var low := Vector3.INF
	var high := -Vector3.INF
	for entry in members(root):
		var to_root: Transform3D = entry[1]
		for corner in (entry[0] as ItemInstance).definition.corners():
			var c := to_root * corner
			low = low.min(c)
			high = high.max(c)
	return {size = high - low, base = Vector3((low.x + high.x) * 0.5, low.y, (low.z + high.z) * 0.5)}


## One rigid body for a whole group: every member's shapes, their total mass.
static func new_group_rigid_body(root: ItemInstance) -> RigidBody3D:
	var rb := RigidBody3D.new()
	rb.name = root.definition.display_name.to_pascal_case()
	var mass := 0.0
	for entry in members(root):
		mass += (entry[0] as ItemInstance).definition.mass
	rb.mass = mass
	rb.continuous_cd = true
	add_group_shapes(rb, root)
	rb.set_meta(ITEM_META, root)
	return rb


## Every member's collision shapes, each tagged with its member so a ray hit
## says which item in the group was hit.
static func add_group_shapes(body: CollisionObject3D, root: ItemInstance) -> void:
	for entry in members(root):
		for shape in (entry[0] as ItemInstance).definition.collision_shapes():
			var cs := CollisionShape3D.new()
			cs.shape = shape[0]
			cs.transform = entry[1] * shape[1]
			cs.set_meta(ITEM_META, entry[0])
			body.add_child(cs)


## Every member's visual for a look, in place relative to the root.
static func build_group_visual(root: ItemInstance, look: Variant) -> Node3D:
	var container := Node3D.new()
	container.name = "Visual"
	for entry in members(root):
		var member: ItemInstance = entry[0]
		var v := member.definition.build_visual(look)
		v.transform = entry[1]
		v.set_meta("member", member)
		container.add_child(v)
	return container


## A group drawn in a hand (no collision): it stands on the hand by the
## middle of its base. A group bigger than HELD_MAX_SIZE across is shrunk to
## fit, and one wider than HELD_CLEAR_RADIUS sits farther out, so it doesn't
## fill the view. It's turned a little toward the viewer, unless
## `aims_ahead` (a flashlight).
static func held_visual(root: ItemInstance, look: Variant, aims_ahead := false) -> Node3D:
	var group := build_group_visual(root, look)
	var bounds := group_bounds(root)
	var size: Vector3 = bounds.size
	var s := minf(1.0, HELD_MAX_SIZE / maxf(size[size.max_axis_index()], 0.001))
	var base: Vector3 = bounds.base
	group.position = -base
	var radius := Vector2(size.x, size.z).length() * 0.5 * s
	var v := Node3D.new()
	v.name = "Held"
	v.rotation = Vector3.ZERO if aims_ahead else Vector3(0.15, 0.6, 0.0)
	v.scale = Vector3.ONE * s
	v.position = Vector3(0.0, 0.0, -maxf(radius - HELD_CLEAR_RADIUS, 0.0))
	v.add_child(group)
	return v


# --- Internals ---------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	for p in passages.duplicate():
		p.step(self, delta)


func _process(_delta: float) -> void:
	# Visuals the kit put apart from their bodies (a separate physics space)
	# follow them.
	for item in items:
		if item.state == State.LOOSE and is_instance_valid(item.body) and is_instance_valid(item.visual) \
				and item.visual.has_meta(_FOLLOW_META):
			item.visual.transform = item.body.transform


func _definition(kind: Variant) -> ItemDefinition:
	if kind is ItemDefinition:
		return kind
	return ItemCatalog.get_item(str(kind))


static func _shape_count(body: CollisionObject3D) -> int:
	var n := 0
	for owner_id in body.get_shape_owners():
		n += body.shape_owner_get_shape_count(owner_id)
	return n


# Sets a root's state and space, and its members' (ATTACHED, same space).
func _set_group_state(root: ItemInstance, state: State, space: ItemSpace) -> void:
	for entry in members(root):
		var m: ItemInstance = entry[0]
		m.state = State.ATTACHED if m != root else state
		m.space = space
		if m.state != State.MOUNTED:
			m.host = null
		if m.state != State.LOOSE:
			m.pinned = false
	root.carrier = null


# The ItemCarrier holding a held item, if any: found near its hand (the hand
# is under the carrier's eye, a sibling or child of the carrier's body).
func _kit_carrier_holding(item: ItemInstance) -> ItemCarrier:
	if item.state != State.HELD or item.carrier == null or not is_instance_valid(item.carrier):
		return null
	var n: Node = item.carrier
	while n != null:
		if n is ItemCarrier and (n as ItemCarrier).held == item:
			return n
		for child in n.get_children():
			if child is ItemCarrier and (child as ItemCarrier).held == item:
				return child
		n = n.get_parent()
	return null


# A root's transform in its space.
func _kit_root_transform(root: ItemInstance) -> Transform3D:
	return root.body.transform if is_instance_valid(root.body) else Transform3D.IDENTITY


# Rebuilds a group where it is, keeping its state and motion.
func _kit_rebuild(root: ItemInstance, root_t: Transform3D) -> void:
	if root.state == State.MOUNTED:
		# The game owns a mounted group's nodes: the kit builds none.
		forget_group(root)
		_set_group_state(root, State.MOUNTED, root.space)
		return
	var lin := Vector3.ZERO
	var ang := Vector3.ZERO
	if root.body is RigidBody3D:
		lin = (root.body as RigidBody3D).linear_velocity
		ang = (root.body as RigidBody3D).angular_velocity
	_kit_build(root, root.state, root.space, root_t, lin, ang)


func _kit_build(root: ItemInstance, state: State, space: ItemSpace, t: Transform3D, velocity := Vector3.ZERO,
		spin := Vector3.ZERO) -> void:
	_kit_clear(root)
	forget_group(root)
	_set_group_state(root, state, space)
	var body: CollisionObject3D
	if state == State.LOOSE:
		var rigid := new_group_rigid_body(root)
		rigid.linear_velocity = velocity
		rigid.angular_velocity = spin
		if root.pinned:
			_kit_pin_body(rigid, true)
		body = rigid
	else:
		body = StaticBody3D.new()
		body.name = root.definition.display_name.to_pascal_case() if not root.definition.display_name.is_empty() else "Item"
		add_group_shapes(body, root)
		body.set_meta(ITEM_META, root)
	body.collision_layer = space.item_layer
	body.collision_mask = space.static_mask | space.item_layer if state == State.LOOSE else 0
	body.transform = t
	body.set_meta(_BOUNDS_META, _kit_group_box(root))
	root.body = body
	space.body_parent.add_child(body)
	root.visual = build_group_visual(root, ItemVisualsDefault.NORMAL)
	if space.visuals_on_bodies():
		body.add_child(root.visual)
	else:
		root.visual.set_meta(_FOLLOW_META, true)
		space.visual_parent.add_child(root.visual)
		root.visual.transform = t
	body.reset_physics_interpolation()
	if state == State.LOOSE:
		loose_body_built.emit(root, body as RigidBody3D)


# Freezes a loose body where it is (static: bumps don't move it), or lets
# it go.
static func _kit_pin_body(body: RigidBody3D, on: bool) -> void:
	body.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	body.freeze = on
	if on:
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO


func _kit_clear(root: ItemInstance) -> void:
	if root.body != null and is_instance_valid(root.body):
		_kit_wake_around(root.body)
		root.body.queue_free()
	if root.visual != null and is_instance_valid(root.visual) and root.visual.get_parent() != root.body:
		root.visual.queue_free()
	root.body = null
	root.visual = null


# A group's box (its members' corners), in the root's frame.
static func _kit_group_box(root: ItemInstance) -> AABB:
	var box := AABB()
	var first := true
	for entry in members(root):
		for c in (entry[0] as ItemInstance).definition.corners():
			var p: Vector3 = entry[1] * c
			box = AABB(p, Vector3.ZERO) if first else box.expand(p)
			first = false
	return box


# Wakes the sleeping loose bodies touching a body the kit is about to free
# (#40): one resting on it would otherwise hang in the air (Jolt doesn't
# wake bodies when what they rest on goes). Its box (from _kit_build), grown
# by _WAKE_MARGIN, against the item layer.
func _kit_wake_around(body: CollisionObject3D) -> void:
	if not body.has_meta(_BOUNDS_META) or not body.is_inside_tree():
		return
	var state := body_space_state(body)
	if state == null:
		return
	var box: AABB = (body.get_meta(_BOUNDS_META) as AABB).grow(_WAKE_MARGIN)
	var shape := BoxShape3D.new()
	shape.size = box.size
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = body.global_transform * Transform3D(Basis.IDENTITY, box.get_center())
	q.collision_mask = body.collision_layer
	q.exclude = body_rids(body)
	for r in state.intersect_shape(q, 32):
		var other: Object = r.get("collider")
		if other is RigidBody3D and other != body and not (other as RigidBody3D).freeze:
			(other as RigidBody3D).sleeping = false
