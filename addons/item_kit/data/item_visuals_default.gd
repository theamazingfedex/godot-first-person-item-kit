class_name ItemVisualsDefault
extends RefCounted
## Builds an item's visual when the project has no builder of its own: the
## item's model as authored, with its bodies and collision shapes taken out
## (their meshes and other children kept in place), so it can be drawn
## anywhere without colliding.
##
## A project replaces this by pointing the setting
## item_kit/visuals/builder_script at a script with
## `static func build(def: ItemDefinition, look) -> Node3D`; `look` is
## whatever the project passes to ItemDefinition.build_visual(). The kit
## itself passes the looks below.

## The looks the kit asks for.
const NORMAL := &"normal"
const HELD := &"held"
## The placement preview where the item may go, and where it may not.
const GHOST := &"ghost"
const GHOST_BAD := &"ghost_bad"

const GHOST_COLOR := Color(0.6, 0.9, 1.0, 0.35)
const GHOST_BAD_COLOR := Color(1.0, 0.25, 0.2, 0.45)

static var _builder: Script
static var _builder_path := ""
static var _builder_set := false
static var _ghost_materials := {}


## The script whose static build() makes items' visuals: the project's
## (item_kit/visuals/builder_script), else this one.
static func builder() -> Script:
	var path: String = ItemKitSettings.value("visuals/builder_script")
	if not _builder_set or path != _builder_path:
		_builder_set = true
		_builder_path = path
		_builder = load(path) if not path.is_empty() else load("res://addons/item_kit/data/item_visuals_default.gd")
	return _builder


## The item drawn in a look (NORMAL, HELD, GHOST, GHOST_BAD; anything else
## is NORMAL).
static func build(def: ItemDefinition, look: Variant = NORMAL) -> Node3D:
	var root: Node3D = def.model().instantiate() if def.model() != null else Node3D.new()
	root.name = def.display_name.to_pascal_case() if not def.display_name.is_empty() else "Item"
	root.transform = Transform3D.IDENTITY
	_strip(root)
	apply_look(root, look)
	return root


## Draws everything under `root` (and `root`) in a look: GHOST / GHOST_BAD
## get the translucent unshaded preview material and no shadow, HELD no
## shadow, anything else is left as it is. The kit uses it on a placement
## host's own ghost (ItemKit.show_spot_ghost()) so every preview is tinted
## alike.
static func apply_look(root: Node, look: Variant) -> void:
	var kind := str(look)
	if kind == String(GHOST) or kind == String(GHOST_BAD):
		var m := _ghost_material(GHOST_BAD_COLOR if kind == String(GHOST_BAD) else GHOST_COLOR)
		for g in _geometry(root):
			g.material_override = m
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif kind == String(HELD):
		for g in _geometry(root):
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Makes everything under `root` inert, so a node made for something else (a
## placement host's attached form, see ItemKit.show_spot_ghost()) can be
## drawn as a preview that nothing collides with: bodies and areas become
## plain Node3Ds (their children kept in place), collision shapes and joints
## go, CSG shapes stop colliding, grid maps and soft bodies collide with
## nothing, ray and shape casts stop. `root` itself is left as it is: put a
## body that is the top node under a plain Node3D first.
static func make_inert(root: Node) -> void:
	_strip(root)
	var all: Array[Node] = []
	var stack: Array[Node] = root.get_children()
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		all.append(n)
		stack.append_array(n.get_children())
	var joints: Array[Node] = []
	for n in all:
		if n is Joint3D:
			joints.append(n)
		elif n is CSGShape3D:
			(n as CSGShape3D).use_collision = false
		elif n is GridMap:
			(n as GridMap).collision_layer = 0
			(n as GridMap).collision_mask = 0
		elif n is SoftBody3D:
			(n as SoftBody3D).collision_layer = 0
			(n as SoftBody3D).collision_mask = 0
		elif n is RayCast3D:
			(n as RayCast3D).enabled = false
		elif n is ShapeCast3D:
			(n as ShapeCast3D).enabled = false
	# Last: a joint's children go with it.
	for j in joints:
		if is_instance_valid(j) and j.get_parent() != null:
			j.get_parent().remove_child(j)
			j.free()


## Forgets the cached builder and materials (tests; after changing settings).
static func clear_cache() -> void:
	_builder = null
	_builder_set = false
	_ghost_materials.clear()


# Takes bodies and collision shapes out, keeping everything else where it was.
static func _strip(n: Node) -> void:
	for child in n.get_children():
		_strip(child)
		if child is CollisionShape3D or child is CollisionPolygon3D:
			n.remove_child(child)
			child.free()
		elif child is CollisionObject3D:
			var keep := Node3D.new()
			keep.transform = (child as Node3D).transform
			child.replace_by(keep)
			keep.name = child.name
			child.free()


static func _geometry(root: Node) -> Array[GeometryInstance3D]:
	var out: Array[GeometryInstance3D] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is GeometryInstance3D:
			out.append(n)
		stack.append_array(n.get_children())
	return out


static func _ghost_material(color: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = _ghost_materials.get(color)
	if m == null:
		m = StandardMaterial3D.new()
		m.albedo_color = color
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ghost_materials[color] = m
	return m
