class_name ItemPortalPassage
extends ItemPassage
## Every portal of Impossible Portals, as one ItemPassage: a ray that goes
## into a portal's opening (its front; its back too when it's two-sided)
## carries on from its destination, mapped by the portal's own
## transform_through(), so gazes, drops, throws and the placement preview go
## through portals, mirrors included. Inactive portals (no destination,
## hidden) and impassable mirrors pass nothing.
##
## The opening test is the portal's own Portal.intersect_segment() (exact:
## the drawn opening, so a gaze stops at the frame you see), when the
## portal has it; with older copies of Impossible Portals, segment_crossing()
## replicates it. Otherwise it uses only the portals' public members (the
## `portals` group, is_active(), is_impassable(), is_mirror(), size,
## backface_enabled, transform_through()), so nothing here names Impossible
## Portals' classes.

## Use Portal.intersect_segment() where portals have it (tests turn it off
## to compare with the fallback).
static var use_opening_test := true

## The kit whose root space the portals are in.
var kit: ItemKit


func _init(p_kit: ItemKit) -> void:
	kit = p_kit


func crossing(space: ItemSpace, from: Vector3, to: Vector3, max_t: float, entered: Dictionary) -> Dictionary:
	if space != kit.root_space or not kit.is_inside_tree():
		return {}
	var best := {}
	var came_out_of: Object = entered.get("exit")
	for portal in kit.get_tree().get_nodes_in_group(&"portals"):
		if not portal.call(&"is_active") or portal.call(&"is_impassable") or portal == came_out_of:
			continue
		var t := opening_t(portal, from, to)
		if t > 0.0 and t <= max_t and (best.is_empty() or t < float(best.t)):
			best = {t = t, space = space, through = through_map(portal), exit = portal.get(&"destination")}
	return best


## Where along `from` -> `to` (0..1) the segment enters `portal`'s drawn
## opening, by the portal's own opening test when it has one; -1 if it
## doesn't.
static func opening_t(portal: Object, from: Vector3, to: Vector3) -> float:
	if use_opening_test and portal.has_method(&"intersect_segment"):
		var hit: Dictionary = portal.call(&"intersect_segment", from, to, true)
		return float(hit.t) if not hit.is_empty() else -1.0
	return segment_crossing(portal, from, to)


## The opening test of older Impossible Portals copies (without
## Portal.intersect_segment()): where along `from` -> `to` (0..1) the segment
## enters `portal`'s opening, front to back, or back to front through a
## two-sided portal; -1 if it doesn't.
static func segment_crossing(portal: Object, from: Vector3, to: Vector3) -> float:
	var frame: Transform3D = (portal as Node3D).global_transform.orthonormalized()
	var inv := frame.affine_inverse()
	var a := inv * from
	var b := inv * to
	var front_to_back := a.z > 0.0 and b.z <= 0.0
	var back_to_front: bool = a.z < 0.0 and b.z >= 0.0 and bool(portal.get(&"backface_enabled")) and not portal.call(&"is_mirror")
	if not (front_to_back or back_to_front):
		return -1.0
	var t := a.z / (a.z - b.z)
	var p := a.lerp(b, t)
	var size: Vector3 = portal.get(&"size")
	if absf(p.x) > size.x * 0.5 or p.y < 0.0 or p.y > size.y:
		return -1.0
	return t


## The map of points through `portal` (a reflection for a mirror), from its
## transform_through().
static func through_map(portal: Object) -> Transform3D:
	var o: Vector3 = portal.call(&"transform_through", Transform3D(Basis.IDENTITY, Vector3.ZERO)).origin
	var x: Vector3 = portal.call(&"transform_through", Transform3D(Basis.IDENTITY, Vector3.RIGHT)).origin - o
	var y: Vector3 = portal.call(&"transform_through", Transform3D(Basis.IDENTITY, Vector3.UP)).origin - o
	var z: Vector3 = portal.call(&"transform_through", Transform3D(Basis.IDENTITY, Vector3.BACK)).origin - o
	return Transform3D(Basis(x, y, z), o)
