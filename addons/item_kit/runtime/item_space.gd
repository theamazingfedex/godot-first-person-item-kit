class_name ItemSpace
extends RefCounted
## A physics space items can be in. Most projects have one, the kit's root
## space: the scene's own World3D, in global coordinates. Portals of
## Impossible Portals connect places inside that one space, so they need no
## ItemSpace of their own.
##
## A project that simulates part of its level in a separate World3D (a room
## bigger on the inside, simulated in its own physics world) makes an
## ItemSpace for it, and an ItemPassage for each opening between it and
## another space.

## A name for it ("world", "room").
var id: StringName
## Where item bodies go: a node in this space's World3D, whose own
## coordinates are this space's coordinates.
var body_parent: Node3D
## Where item visuals go in the drawn scene: a node whose coordinates are
## this space's coordinates. The same node as body_parent when this space is
## the drawn world itself.
var visual_parent: Node3D
## Physics layer bits in this space (see the item_kit/physics/* settings).
var static_mask: int
var item_layer: int
var interact_mask: int


func _init(p_id: StringName, p_body_parent: Node3D, p_visual_parent: Node3D = null) -> void:
	id = p_id
	body_parent = p_body_parent
	visual_parent = p_visual_parent if p_visual_parent != null else p_body_parent
	static_mask = ItemKitSettings.value("physics/static_mask")
	item_layer = ItemKitSettings.value("physics/item_layer")
	interact_mask = ItemKitSettings.value("physics/interact_mask")


## The space's physics, for queries (null while it isn't in a world yet).
func space_state() -> PhysicsDirectSpaceState3D:
	if not is_instance_valid(body_parent) or not body_parent.is_inside_tree():
		return null
	return body_parent.get_world_3d().direct_space_state


## The first thing between two points in this space (its coordinates), as
## a physics hit dictionary with `space` set; {} for nothing. `mask` -1 uses
## interact_mask. `areas` true lets the ray hit Area3Ds too (bodies only by
## default). Override for a space whose rays should also find things kept in
## another physics world (keep this signature, `areas` included).
func cast(from: Vector3, to: Vector3, exclude: Array[RID] = [], mask := -1, areas := false) -> Dictionary:
	var state := space_state()
	if from.is_equal_approx(to) or state == null:
		return {}
	var query := PhysicsRayQueryParameters3D.create(from, to, interact_mask if mask < 0 else mask)
	query.exclude = exclude
	query.collide_with_areas = areas
	var hit := state.intersect_ray(query)
	if not hit.is_empty():
		hit.space = self
	return hit


## Whether item visuals can simply be children of their bodies (the space is
## the drawn world).
func visuals_on_bodies() -> bool:
	return visual_parent == body_parent


## Where this space's coordinates are in the drawn world (identity for the
## root space; a moving room's transform for a room). Override for a space
## that moves.
func frame() -> Transform3D:
	return Transform3D.IDENTITY


## How fast the space's frame moves at a point of the drawn world (zero for
## a still space). Override for a space that moves.
func frame_point_velocity(_global_point: Vector3) -> Vector3:
	return Vector3.ZERO
