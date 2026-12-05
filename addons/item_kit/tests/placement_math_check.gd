extends SceneTree
## Item Kit's placement maths with an item made in code: which surfaces an
## item goes on, its orientation against floor, wall and ceiling (proper
## rotations, base against the surface), grid direction, and snapping (a
## 1 m box on a 1 m grid lands with its edges on lines and moves at most half
## a square; a 0.4 m box sits in a square's middle).
## Negative control: a grid shifted by a quarter square must put the edges
## off the lines.
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/placement_math_check.gd

const PlacementMath = preload("res://addons/item_kit/geometry/placement_math.gd")

var bad := 0


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _initialize() -> void:
	seed(11)
	var box1 := _box_item(Vector3(1, 1, 1))
	var small := _box_item(Vector3(0.4, 0.4, 0.4))

	# Surfaces.
	expect(PlacementMath.surface_ok(box1, Vector3.UP), "floor item on the floor")
	expect(not PlacementMath.surface_ok(box1, Vector3.RIGHT), "floor item not on a wall")
	box1.also_on_walls = true
	expect(PlacementMath.surface_ok(box1, Vector3.RIGHT), "also_on_walls allows walls")
	box1.also_on_walls = false
	var lamp := _box_item(Vector3(0.3, 0.2, 0.3))
	lamp.attach = ItemDefinition.Attach.CEILING
	expect(PlacementMath.surface_ok(lamp, Vector3.DOWN) and not PlacementMath.surface_ok(lamp, Vector3.UP), "ceiling item")

	# Orientation: proper rotations with the item's base against the surface.
	for n: Vector3 in [Vector3.UP, Vector3(0.2, 1, 0.1).normalized()]:
		var b := PlacementMath.placement_basis(box1, n, Vector3.FORWARD, Vector3.UP, randf() * TAU)
		expect(is_equal_approx(b.determinant(), 1.0), "proper rotation")
		expect(b.y.is_equal_approx(n), "base against the floor")
	var picture := _box_item(Vector3(0.5, 0.5, 0.05))
	picture.attach = ItemDefinition.Attach.WALL
	var wb := PlacementMath.placement_basis(picture, Vector3.LEFT, Vector3.RIGHT, Vector3.UP, 0.0)
	expect(wb.z.is_equal_approx(Vector3.LEFT) and wb.y.is_equal_approx(Vector3.UP), "wall item upright, +Z out")
	var cb := PlacementMath.placement_basis(lamp, Vector3.DOWN, Vector3.FORWARD, Vector3.UP, 0.0)
	expect(cb.y.is_equal_approx(Vector3.UP), "ceiling item top up")
	expect(PlacementMath.grid_forward(Vector3.UP, Vector3(0.9, 0, -0.2), Vector3.UP).is_equal_approx(Vector3.RIGHT),
		"grid direction is the nearest axis")

	# Snapping.
	var basis := PlacementMath.placement_basis(box1, Vector3.UP, Vector3.FORWARD, Vector3.UP, 0.0)
	var on_lines := 0
	var shifted_on_lines := 0
	for i in 50:
		var p := Vector3(randf_range(-5, 5), 0.0, randf_range(-5, 5))
		var s := PlacementMath.snap_position(box1, basis, p, Vector3.UP, Vector3.ZERO, 1.0)
		expect(absf(s.x - p.x) <= 0.5001 and absf(s.z - p.z) <= 0.5001, "moves at most half a square")
		if _on_line(s.x - 0.5) and _on_line(s.z - 0.5):
			on_lines += 1
		var q := PlacementMath.snap_position(box1, basis, p, Vector3.UP, Vector3(0.25, 0, 0.25), 1.0)
		if _on_line(q.x - 0.5) and _on_line(q.z - 0.5):
			shifted_on_lines += 1
		var m := PlacementMath.snap_position(small, basis, p, Vector3.UP, Vector3.ZERO, 1.0)
		expect(_on_line(m.x - 0.5) and _on_line(m.z - 0.5), "a small item in a square's middle")
	expect(on_lines == 50, "a 1 m box's edges on the lines (%d/50)" % on_lines)
	expect(shifted_on_lines == 0, "negative control: a quarter-square shift is off the lines (%d)" % shifted_on_lines)

	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	quit(1 if bad > 0 else 0)


func _on_line(x: float) -> bool:
	return absf(x - roundf(x)) < 1e-4


# An item of one box, its origin in the middle of its base.
func _box_item(size: Vector3) -> ItemDefinition:
	var root := Node3D.new()
	var body := StaticBody3D.new()
	root.add_child(body)
	body.owner = root
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position.y = size.y * 0.5
	body.add_child(shape)
	shape.owner = root
	var packed := PackedScene.new()
	packed.pack(root)
	root.free()
	var def := ItemDefinition.new()
	def.display_name = "box"
	def.id_override = &"box"
	def.scene = packed
	return def
