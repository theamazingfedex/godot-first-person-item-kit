extends RefCounted
## Reads what the kit needs to know about an item's shape from its scene
## (see ItemDefinition): collision shapes, slightly smaller copies for
## overlap tests, corners, radius, and its ItemMarkers.

const QUERY_SHRINK := 0.02
const CONVEX_QUERY_SCALE := 0.92


static func read(def: ItemDefinition) -> Dictionary:
	var root: Node = def.model().instantiate() if def.model() != null else Node3D.new()
	var shapes := []
	_collect_shapes(root, root, shapes)
	if shapes.is_empty():
		var box := _mesh_bounds(root)
		if box.size != Vector3.ZERO:
			var auto := BoxShape3D.new()
			auto.size = box.size
			shapes.append([auto, Transform3D(Basis.IDENTITY, box.get_center())])
		elif def.model() != null:
			push_warning("Item %s has no collision and no meshes" % def.id)
	var query := []
	var corners := PackedVector3Array()
	for entry in shapes:
		query.append([query_shape(entry[0]), entry[1]])
		corners.append_array(shape_corners(entry[0], entry[1]))
	var radius := 0.0
	for c in corners:
		radius = maxf(radius, c.length())
	var out := {shapes = shapes, query_shapes = query, corners = corners, radius = radius, markers = {}}
	_collect_markers(root, root, out)
	root.free()
	return out


## A slightly smaller copy of a shape, for overlap tests.
static func query_shape(shape: Shape3D) -> Shape3D:
	if shape is BoxShape3D:
		var box := shape as BoxShape3D
		var shrunk := BoxShape3D.new()
		shrunk.size = (box.size - Vector3.ONE * QUERY_SHRINK).max(box.size * 0.5)
		return shrunk
	if shape is ConvexPolygonShape3D:
		var pts := (shape as ConvexPolygonShape3D).points
		var lo := Vector3.INF
		var hi := -Vector3.INF
		for p in pts:
			lo = lo.min(p)
			hi = hi.max(p)
		var center := (lo + hi) * 0.5
		var scaled := PackedVector3Array()
		for p in pts:
			scaled.append(center + (p - center) * CONVEX_QUERY_SCALE)
		var convex := ConvexPolygonShape3D.new()
		convex.points = scaled
		return convex
	if shape is SphereShape3D:
		var sphere := SphereShape3D.new()
		sphere.radius = maxf((shape as SphereShape3D).radius - QUERY_SHRINK * 0.5, (shape as SphereShape3D).radius * 0.5)
		return sphere
	if shape is CylinderShape3D or shape is CapsuleShape3D:
		var copy: Shape3D = shape.duplicate()
		copy.radius = maxf(copy.radius - QUERY_SHRINK * 0.5, copy.radius * 0.5)
		copy.height = maxf(copy.height - QUERY_SHRINK, copy.height * 0.5)
		return copy
	return shape


## A shape's corners (box corners, convex points, or its bounding box's
## corners), placed by `xform`.
static func shape_corners(shape: Shape3D, xform: Transform3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	if shape is ConvexPolygonShape3D:
		for p in (shape as ConvexPolygonShape3D).points:
			out.append(xform * p)
		return out
	var half: Vector3
	var center := Vector3.ZERO
	if shape is BoxShape3D:
		half = (shape as BoxShape3D).size * 0.5
	else:
		var aabb := shape.get_debug_mesh().get_aabb()
		half = aabb.size * 0.5
		center = aabb.get_center()
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				out.append(xform * (center + Vector3(sx * half.x, sy * half.y, sz * half.z)))
	return out


static func _collect_shapes(n: Node, root: Node, out: Array) -> void:
	if n is CollisionShape3D and (n as CollisionShape3D).shape != null and not (n as CollisionShape3D).disabled:
		out.append([(n as CollisionShape3D).shape, relative(n as Node3D, root)])
	for child in n.get_children():
		_collect_shapes(child, root, out)


static func _collect_markers(n: Node, root: Node, out: Dictionary) -> void:
	if n is ItemMarker:
		var m := n as ItemMarker
		var data := m.marker_data()
		data.xform = relative(m, root)
		out.markers[m.marker_kind()] = data
	for child in n.get_children():
		_collect_markers(child, root, out)


static func _mesh_bounds(root: Node) -> AABB:
	var box := AABB()
	var first := true
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var b := relative(n as Node3D, root) * (n as MeshInstance3D).mesh.get_aabb()
			box = b if first else box.merge(b)
			first = false
		stack.append_array(n.get_children())
	return box


## A node's transform relative to an ancestor (works outside the scene tree).
static func relative(n: Node3D, root: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != root:
		if cur is Node3D:
			t = (cur as Node3D).transform * t
		cur = cur.get_parent()
	return t
