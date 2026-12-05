@abstract
class_name ItemGenerator
extends Resource
## Builds an item's model from numbers, in place of a hand-made scene, so
## the world can place many different copies of one item (see
## ItemDefinition). It gets the copy's values: its traits' values (how full,
## how worn, how charged...) and a `seed` for the looks that vary freely
## (label colours, small differences in size). The same values always build
## the same model.
##
## What it builds follows the same rules as an item's scene: the origin is
## the middle of the face that goes against a surface, meshes use ordinary
## materials, and collision is CollisionShape3Ds under a StaticBody3D.
##
## Make a generator in the Inspector on an ItemDefinition's `generator`
## field, picking one of the project's kinds (any ItemGenerator subclass).


## Builds the model for a copy with these values. Add meshes with
## add_mesh() and collision with add_shape().
@abstract func build(def: ItemDefinition, values: Dictionary) -> Node3D


## The model for a copy with these values, as a scene.
func build_scene(def: ItemDefinition, values: Dictionary) -> PackedScene:
	var root := build(def, values)
	root.name = def.display_name.to_pascal_case() if not def.display_name.is_empty() else "Item"
	_own(root, root)
	var packed := PackedScene.new()
	packed.pack(root)
	root.free()
	return packed


## A random number generator for a copy's looks, the same for the same seed.
func rng_for(values: Dictionary) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(values.get("seed", 0)), resource_path, get_script().resource_path])
	return rng


## Adds a mesh to the model.
func add_mesh(root: Node3D, node_name: String, mesh: Mesh, mat: Material,
		xform := Transform3D.IDENTITY) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = xform
	root.add_child(mi)
	return mi


## Adds a collision shape to the model.
func add_shape(root: Node3D, shape: Shape3D, xform := Transform3D.IDENTITY) -> CollisionShape3D:
	var body := root.get_node_or_null("Collision") as StaticBody3D
	if body == null:
		body = StaticBody3D.new()
		body.name = "Collision"
		root.add_child(body)
	var cs := CollisionShape3D.new()
	cs.name = "Shape%d" % body.get_child_count()
	cs.shape = shape
	cs.transform = xform
	body.add_child(cs)
	return cs


## A box-shaped collision shape standing on the origin.
func add_box_shape(root: Node3D, size: Vector3, center: Vector3) -> CollisionShape3D:
	var box := BoxShape3D.new()
	box.size = size
	return add_shape(root, box, Transform3D(Basis.IDENTITY, center))


## An upright cylinder collision shape standing on the origin.
func add_cylinder_shape(root: Node3D, radius: float, height: float) -> CollisionShape3D:
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = height
	return add_shape(root, cyl, Transform3D(Basis.IDENTITY, Vector3(0, height * 0.5, 0)))


## An upright cylinder mesh (its middle at its origin).
static func cylinder(radius: float, height: float, sides := 24, top_radius := -1.0) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.bottom_radius = radius
	m.top_radius = radius if top_radius < 0.0 else top_radius
	m.height = height
	m.radial_segments = sides
	m.rings = 1
	return m


## A box mesh (its middle at its origin).
static func box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


## A transform that only moves.
static func at(pos: Vector3) -> Transform3D:
	return Transform3D(Basis.IDENTITY, pos)


## A random scale near 1 (1 ± `jitter`), so copies differ a little in size.
static func jitter_scale(rng: RandomNumberGenerator, jitter: float) -> float:
	return 1.0 + rng.randf_range(-jitter, jitter)


func _own(n: Node, root: Node) -> void:
	for child in n.get_children():
		child.owner = root
		_own(child, root)
