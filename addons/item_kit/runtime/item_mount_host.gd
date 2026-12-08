class_name ItemMountHost
extends Node3D
## A ready-made placement host (see ItemKit.add_placement_host()) that takes
## items at its ItemMountPoints. Put it on a body (a vehicle's RigidBody3D,
## at the body's origin) and put ItemMountPoints under it: in placement
## mode, an item brought near a point snaps onto it (a red ghost with the
## reason if the point is taken or doesn't take that item), and a click
## mounts it there (ItemKit.mount(), ItemInstance.host = this host), drawn
## under the point so it rides the body. Removal mode takes it back off and
## frees the point.
##
## It registers itself with the kit when it enters the tree and unregisters
## when it leaves. Each mounted item gets its visual and a StaticBody3D
## (item layer, no collision with the body it's on) under its point, so the
## gaze finds it. For other needs write a host of your own (or extend this
## one); ItemKit.mount_point_spot() is the snapping it uses.

## The body it stands for (whose hits are its own). Empty: its parent.
@export var body: Node3D
## Also take items placed on the body away from any mount point (at the
## spot, riding the body). Off: those are refused.
@export var free_placement := false

## The kit it's registered with (found when it enters the tree; set it first
## to use another).
var kit: ItemKit

# Mounted group root -> {point, local, nodes, count}: where it is, its nodes,
# and how many members it had when they were built.
var _mounted := {}


func _enter_tree() -> void:
	if not is_instance_valid(kit):
		kit = ItemKit.of(self)
	kit.add_placement_host(self)
	for s: StringName in [&"item_removed", &"item_mounted", &"item_placed", &"item_dropped"]:
		if not kit.is_connected(s, _on_item_event):
			kit.connect(s, _on_item_event)
	if not kit.item_picked_up.is_connected(_on_item_picked_up):
		kit.item_picked_up.connect(_on_item_picked_up)


func _exit_tree() -> void:
	if is_instance_valid(kit):
		kit.remove_placement_host(self)


## The body it stands for: `body`, else its parent.
func placement_body() -> Node3D:
	return body if is_instance_valid(body) else get_parent() as Node3D


## Its mount points: every ItemMountPoint under it.
func mount_points() -> Array[ItemMountPoint]:
	var found: Array[ItemMountPoint] = []
	_find_points(self, found)
	return found


## The items mounted on it (group roots).
func mounted_items() -> Array[ItemInstance]:
	var list: Array[ItemInstance] = []
	for item: ItemInstance in _mounted:
		list.append(item)
	return list


## Placement host: snaps to the mount point nearest the line of sight
## (ItemKit.mount_point_spot()). A stackable item aimed at a stackable item
## mounted here that takes it snaps on top of it instead
## (ItemKit.stack_spot(): spare tyres on a spare tyre), unless that spot is
## refused and a point takes the item.
func snap_spot(item: ItemInstance, hit: Dictionary) -> Dictionary:
	if not is_instance_valid(kit):
		return {}
	var stacked := kit.stack_spot(item, hit)
	if stacked.get("host") != self:
		stacked = {}
	if stacked.get("valid", false):
		return stacked
	var pointed := kit.mount_point_spot(item, hit, mount_points(), self)
	if pointed.get("valid", false) or stacked.is_empty():
		return pointed
	return stacked


## Placement host: a spot on the body away from the mount points is refused
## unless free_placement (a translation key: "Put it on a mount point").
func accepts_placement(_item: ItemInstance, _hit: Dictionary) -> String:
	return "" if free_placement else "ITEM_KIT_REASON_USE_MOUNT_POINT"


## Placement host: mounts the item at the spot's point (or, with
## free_placement, where the spot is on the body). False if the point
## isn't one of its own or won't take it.
## A stack spot (`spot.stack`, from ItemKit.stack_spot()) on an item mounted
## here attaches the item to it: it becomes a member of that mounted group
## (drawn with it; taken out of the middle, what's stacked on the lower one
## stays and settles into its place, as with fixed stacks in the world: see
## remove_item()).
func place_item(item: ItemInstance, spot: Dictionary) -> bool:
	var on: Variant = spot.get("stack")
	if on is ItemInstance:
		return _stack_on(item, on, spot)
	var snap: Variant = spot.get("snap")
	var point: ItemMountPoint = snap if snap is ItemMountPoint else null
	if point == null and not (free_placement and spot.has("local_transform")):
		return false
	if point != null and (point not in mount_points() or not point.refusal(item).is_empty()):
		return false
	kit.mount(item, spot.get("space"), self)
	_build(item, point, spot.get("local_transform", Transform3D.IDENTITY))
	return true


## Mounts `item` on `point` (one of its own) from code (a vehicle that
## starts with its wheels on), from wherever it is. `space` is the space
## the body is in (default the kit's root space). True if it did.
func mount_item(item: ItemInstance, point: ItemMountPoint, space: ItemSpace = null) -> bool:
	if item == null or point == null or point not in mount_points() or not point.refusal(item).is_empty():
		return false
	kit.mount(item, space, self)
	_build(item, point, Transform3D.IDENTITY)
	return true


## Removal: anything may come off. Override to refuse ("Take the light off
## the rack first").
func can_remove(_item: ItemInstance) -> String:
	return ""


## Removal: lets go of the item (frees what was built for it and its point).
## A member of a mounted group comes off alone: the rest is drawn again.
## Out of the middle of a stack, what's stacked on it stays and settles into
## its place (ItemKit.close_stack_gap()). The bottom of a stack on a point
## hands the point to the one stacked on it, if that's the only one and the
## point takes it (with free_placement, each one left stays where it
## settles); otherwise the whole stack comes off with it.
func remove_item(item: ItemInstance) -> bool:
	var root := ItemKit.root_of(item)
	if not _mounted.has(root):
		return true
	if item == root:
		var entry: Dictionary = _mounted[root]
		var point: ItemMountPoint = entry.point as ItemMountPoint if is_instance_valid(entry.point) else null
		var local: Transform3D = entry.local
		var left := kit.stack_gap_items(root)
		var places := {}
		for c in left:
			places[c] = ItemKit.closed_gap_transform(root.definition, local, local * c.rel)
		_release(root) # frees the point first: its refusal() would name the root
		var keeps := not left.is_empty() and (point != null and left.size() == 1 and point.refusal(left[0]).is_empty()
			or point == null and free_placement)
		if keeps:
			for c in kit.close_stack_gap(root):
				_build(c, point, places[c])
	else:
		# Rebuilt without it once the kit has taken it (_sync()).
		_free_nodes(_mounted[root])
		_mounted[root].count = -1
		kit.close_stack_gap(item)
	return true


# Attaches `item` to `on` (in a group mounted here) at the stack spot; the
# group is drawn again by _sync() once item_placed fires.
func _stack_on(item: ItemInstance, on: ItemInstance, spot: Dictionary) -> bool:
	var root := ItemKit.root_of(on)
	if item == null or root == ItemKit.root_of(item) or not _mounted.has(root) or root.host != self \
			or root.state != ItemInstance.State.MOUNTED or not on.definition.takes_on_stack(item.definition):
		return false
	var nodes: Array = _mounted[root].nodes
	var solid: Node3D = nodes[1] if nodes.size() > 1 and is_instance_valid(nodes[1]) else null
	if solid == null or not solid.is_inside_tree():
		return false
	var space: ItemSpace = spot.get("space") if spot.get("space") != null else kit.root_space
	var to_root := solid.global_transform.affine_inverse() * space.space_to_world() * (spot.transform as Transform3D)
	kit.attach(item, on, to_root)
	return true


func _find_points(node: Node, found: Array[ItemMountPoint]) -> void:
	for child in node.get_children():
		if child is ItemMountPoint:
			found.append(child)
		_find_points(child, found)


# Draws a mounted group (and gives it a body for the gaze) at its point, or
# at `local` in the body's frame.
func _build(root: ItemInstance, point: ItemMountPoint, local: Transform3D) -> void:
	_release(root)
	var on := placement_body()
	var parent: Node3D = point if point != null else on
	var xf := local
	if point != null:
		xf = point.global_transform.affine_inverse() * point.snap_transform()
	var visual := ItemKit.build_group_visual(root, ItemVisualsDefault.NORMAL)
	visual.transform = xf
	parent.add_child(visual)
	var solid := StaticBody3D.new()
	solid.name = "Mounted"
	var space: ItemSpace = root.space if root.space != null else kit.root_space
	solid.collision_layer = space.item_layer
	solid.collision_mask = 0
	ItemKit.add_group_shapes(solid, root)
	solid.set_meta(ItemKit.ITEM_META, root)
	solid.transform = xf
	if on is PhysicsBody3D:
		solid.add_collision_exception_with(on)
	parent.add_child(solid)
	visual.reset_physics_interpolation()
	solid.reset_physics_interpolation()
	if point != null:
		point.occupant = root
	_mounted[root] = {point = point, local = local, nodes = [visual, solid], count = ItemKit.members(root).size()}


func _release(root: ItemInstance) -> void:
	if not _mounted.has(root):
		return
	var entry: Dictionary = _mounted[root]
	_free_nodes(entry)
	var point: Variant = entry.point
	if is_instance_valid(point) and (point as ItemMountPoint).occupant == root:
		(point as ItemMountPoint).occupant = null
	_mounted.erase(root)


func _free_nodes(entry: Dictionary) -> void:
	for n in entry.nodes:
		if is_instance_valid(n):
			(n as Node).queue_free()
	entry.nodes = []


# Keeps its nodes in step with the kit: items that left (picked up, removed,
# mounted elsewhere) are let go; a group that lost a member is drawn again.
func _sync() -> void:
	for root: ItemInstance in _mounted.keys():
		if root.state != ItemInstance.State.MOUNTED or root.host != self or root not in kit.items:
			_release(root)
		elif _mounted[root].count != ItemKit.members(root).size():
			var entry: Dictionary = _mounted[root]
			var point: Variant = entry.point
			_build(root, point as ItemMountPoint if is_instance_valid(point) else null, entry.local)


func _on_item_event(_item: ItemInstance) -> void:
	_sync()


func _on_item_picked_up(_item: ItemInstance, _hand: Node3D) -> void:
	_sync()
