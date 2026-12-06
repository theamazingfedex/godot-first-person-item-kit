extends SceneTree
## ItemKit in a clean project, headless, with real physics:
## - a loose item falls and rests on the floor; a ray finds it (item_from_hit);
## - pick up (no body, visual under the hand), place (a fixed body where the
##   spot said), throw (the body starts at the thrown velocity; item_thrown
##   and loose_body_built fire);
## - placement spots: valid on the floor, refused overlapping a fixed item,
##   on a loose item, on the wrong surface, and by a project rule;
## - groups: placing on a fixed item attaches to it (one body, both items'
##   shapes, ray hits name the member); picking up the attached item detaches
##   it (the base is rebuilt alone); picking up the base carries the group,
##   and throwing it throws one body with both masses;
## - a second ItemSpace in its own World3D: bodies go in its world, visuals
##   follow them in the drawn scene, move_to_space hands an item across;
## - ItemRay through a test passage (a plane mapped 100 m along x): the rest of
##   the ray is cast on the far side, with `through` and `distance`; trace()
##   ends on the far side when nothing is hit; with `areas` it hits an Area3D
##   on the far side (negative control: the default ray goes past it, and so
##   does ItemSpace.cast() on its own).
## Negative controls: without the passage the ray stops at the near wall; a
## surface 1 cm past the opening (within HIT_SLACK) stops the ray, one 5 cm
## past doesn't; the same spot away from the fixed item is valid; a rule
## that refuses only far spots leaves near ones valid.
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/runtime_check.gd

## An opening on the plane x = 5, 2 m square around (5, 1, z), leading to the
## same place 100 m along +x, in the same space.
class PlanePassage extends ItemPassage:
	var z := 0.0
	var space: ItemSpace

	func _init(p_space: ItemSpace, p_z: float) -> void:
		space = p_space
		z = p_z

	func crossing(s: ItemSpace, from: Vector3, to: Vector3, max_t: float, _entered: Dictionary) -> Dictionary:
		if s != space or (from.x < 5.0) == (to.x < 5.0) or from.x >= 5.0:
			return {}
		var t := (5.0 - from.x) / (to.x - from.x)
		var at := from.lerp(to, t)
		if t <= 0.0 or t > max_t or absf(at.y - 1.0) > 1.0 or absf(at.z - z) > 1.0:
			return {}
		return {t = t, space = space, through = Transform3D(Basis.IDENTITY, Vector3(100, 0, 0))}


var bad := 0
var _frame := 0
var _kit: ItemKit
var _crate: ItemDefinition
var _a: ItemInstance
var _b: ItemInstance
var _d: ItemInstance
var _hand: Node3D
var _thrown := []
var _built := 0
var _room: ItemSpace
var _room_item: ItemInstance
var _room_viewport: SubViewport
var _changed := []


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _physics_process(_delta: float) -> bool:
	_frame += 1
	match _frame:
		1:
			_setup()
		90:
			_check_rest_and_verbs()
		91:
			_check_groups()
		93:
			_check_throw_and_space()
		95:
			_check_rays()
			_finish()
			return true
	return false


func _setup() -> void:
	_box_body(Vector3(0, -0.5, 0), Vector3(200, 1, 200))  # floor
	_box_body(Vector3(7.05, 1, 20), Vector3(0.1, 4, 4))  # near wall (face at x = 7)
	_box_body(Vector3(108.05, 1, 20), Vector3(0.1, 4, 4))  # far wall (face at x = 108)
	_box_body(Vector3(5.06, 1, 30), Vector3(0.1, 4, 4))  # blocker, face 1 cm past the opening
	_box_body(Vector3(5.10, 1, 40), Vector3(0.1, 4, 4))  # blocker, face 5 cm past the opening
	_box_body(Vector3(108.05, 1, 40), Vector3(0.1, 4, 4))  # far wall behind it
	_kit = ItemKit.new()
	root.add_child(_kit)
	_kit.loose_body_built.connect(func(_i: ItemInstance, _b2: RigidBody3D) -> void: _built += 1)
	_kit.item_thrown.connect(func(i: ItemInstance, v: Vector3) -> void: _thrown.append([i, v]))
	_kit.item_changed_space.connect(func(i: ItemInstance, f: ItemSpace, t: ItemSpace) -> void: _changed.append([i, f, t]))
	_crate = _box_item(Vector3(0.5, 0.5, 0.5))
	_a = _kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(0, 2, 0)))
	_b = _kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(3, 0, 0)), null, true)
	_hand = Node3D.new()
	_hand.position = Vector3(0, 1.5, 0)
	root.add_child(_hand)
	# A room in its own World3D, drawn under a node in the main scene.
	_room_viewport = SubViewport.new()
	_room_viewport.own_world_3d = true
	_room_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(_room_viewport)
	var room_root := Node3D.new()
	_room_viewport.add_child(room_root)
	var room_visuals := Node3D.new()
	root.add_child(room_visuals)
	_room = ItemSpace.new(&"room", room_root, room_visuals)
	var room_floor := StaticBody3D.new()
	var rf := CollisionShape3D.new()
	var rb := BoxShape3D.new()
	rb.size = Vector3(10, 1, 10)
	rf.shape = rb
	room_floor.add_child(rf)
	room_floor.position.y = -0.5
	room_root.add_child(room_floor)
	_room_item = _kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)), _room)


func _check_rest_and_verbs() -> void:
	var y := _a.body.global_position.y
	expect(_a.state == ItemInstance.State.LOOSE and _a.body is RigidBody3D, "spawned loose")
	expect(absf(y) < 0.05, "rests on the floor (y %.3f)" % y)
	var down := ItemRay.cast(_kit, _kit.root_space, Vector3(0, 3, 0), Vector3(0, -1, 0))
	expect(_kit.item_from_hit(down) == _a, "a ray finds the loose item")
	var at_b := ItemRay.cast(_kit, _kit.root_space, Vector3(3, 3, 0), Vector3(3, -1, 0))
	expect(_kit.item_from_hit(at_b) == _b and _b.body is StaticBody3D, "a ray finds the fixed item")

	# The room's item is in the room's world, drawn in the main scene.
	expect(_room_item.body.get_world_3d() == _room.body_parent.get_world_3d()
		and _room_item.body.get_world_3d() != root.get_world_3d(), "room item in the room's own world")
	expect(absf(_room_item.body.position.y) < 0.05, "room item rests on the room's floor")
	expect(_room_item.visual.get_parent() != _room_item.body
		and _room_item.visual.position.is_equal_approx(_room_item.body.position), "its visual follows it")
	expect(_kit.items_in(_room) == [_room_item], "items_in(room)")

	_kit.pick_up(_a, _hand)
	expect(_a.state == ItemInstance.State.HELD and _a.body == null and _a.visual.get_parent() == _hand, "picked up")

	# Spots.
	var floor_hit := ItemRay.cast(_kit, _kit.root_space, Vector3(-3, 3, 0), Vector3(-3, -1, 0))
	var floor_id: int = floor_hit.collider_id
	var spot := _kit.spot_for(_a, floor_hit, Vector3.FORWARD, Vector3.UP)
	expect(spot.valid and (spot.transform.origin as Vector3).is_equal_approx(Vector3(-3, 0, 0)), "valid on the floor")
	var clash := _kit.spot_for(_a, {position = Vector3(3.2, 0, 0), normal = Vector3.UP, collider_id = floor_id},
		Vector3.FORWARD, Vector3.UP)
	expect(not clash.valid and clash.reason == "Something is in the way", "refused overlapping the fixed item")
	var clear := _kit.spot_for(_a, {position = Vector3(8, 0, 0), normal = Vector3.UP, collider_id = floor_id},
		Vector3.FORWARD, Vector3.UP)
	expect(clear.valid, "negative control: away from it, valid")
	var wall := _kit.spot_for(_a, {position = Vector3(8, 1, 0), normal = Vector3.RIGHT, collider_id = floor_id},
		Vector3.FORWARD, Vector3.UP)
	expect(not wall.valid and wall.reason.begins_with("It goes on"), "a floor item refused on a wall")
	var c := _kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(-6, 0, 6)))
	var on_loose := _kit.spot_for(_a, {position = Vector3(-6, 0.5, 6), normal = Vector3.UP,
		collider_id = c.body.get_instance_id()}, Vector3.FORWARD, Vector3.UP)
	expect(not on_loose.valid and on_loose.reason.contains("loose"), "refused on a loose item")
	_kit.add_rule(func(ctx: Dictionary) -> String:
		return "too far" if (ctx.spot.transform.origin as Vector3).x < -7.0 else "")
	var far := _kit.spot_for(_a, {position = Vector3(-9, 0, 0), normal = Vector3.UP, collider_id = floor_id},
		Vector3.FORWARD, Vector3.UP)
	expect(not far.valid and far.reason == "too far", "a project rule refuses")
	expect(_kit.spot_for(_a, floor_hit, Vector3.FORWARD, Vector3.UP).valid, "negative control: the rule passes near spots")
	_kit.show_ghost(_a, spot.transform, spot.valid)
	expect(_kit.ghost() != null and _kit.ghost().get_parent() == _kit, "the ghost shows in the space")
	_kit.hide_ghost()
	_kit.place(_a, spot)
	expect(_a.state == ItemInstance.State.FIXED and _a.body is StaticBody3D
		and _a.body.position.is_equal_approx(Vector3(-3, 0, 0)), "placed where the spot said")

	_d = _kit.spawn_held(_crate, _hand)
	_kit.throw(_d, Transform3D(Basis.IDENTITY, Vector3(0, 3, -10)), Vector3(5, 0, 0))
	_kit.move_to_space(_room_item, _kit.root_space, Transform3D(Basis.IDENTITY, Vector3(-10, 1, -10)))


func _check_groups() -> void:
	var top := ItemRay.cast(_kit, _kit.root_space, Vector3(3, 3, 0), Vector3(3, -1, 0))
	var e := _kit.spawn_held(_crate, _hand)
	var spot := _kit.spot_for(e, top, Vector3.FORWARD, Vector3.UP)
	expect(spot.valid and spot.parent == _b, "a spot on a fixed item attaches to it")
	_kit.place(e, spot)
	expect(e.state == ItemInstance.State.ATTACHED and e.parent == _b and _b.children == [e], "placed: attached")
	expect(ItemKit._shape_count(_b.body) == 2 and _b.body.get_child_count() >= 3, "one body with both items' shapes")
	var hit_e := {collider = _b.body, shape = 1, position = Vector3.ZERO}
	expect(_kit.item_from_hit(hit_e) == e and _kit.item_from_hit({collider = _b.body, shape = 0}) == _b,
		"a hit names the member")
	_kit.pick_up(e, _hand)
	expect(e.parent == null and _b.children.is_empty() and e.state == ItemInstance.State.HELD, "picking it up detaches it")
	expect(ItemKit._shape_count(_b.body) == 1, "negative control: the base alone has one shape")
	_kit.place(e, _kit.spot_for(e, {collider = _b.body, shape = 0, position = Vector3(3, 0.5, 0), normal = Vector3.UP,
		space = _kit.root_space}, Vector3.FORWARD, Vector3.UP))
	expect(e.parent == _b, "placed on it again")
	_kit.pick_up(_b, _hand)
	expect(_b.state == ItemInstance.State.HELD and e.state == ItemInstance.State.ATTACHED
		and _b.visual.get_child(0).get_child_count() == 2, "the base carries what's on it")
	_kit.throw(_b, Transform3D(Basis.IDENTITY, Vector3(10, 2, 10)), Vector3(0, 0, 3))
	expect(_b.body is RigidBody3D and is_equal_approx((_b.body as RigidBody3D).mass, 10.0)
		and ItemKit._shape_count(_b.body) == 2, "thrown as one body with both masses")


func _check_throw_and_space() -> void:
	var v := (_d.body as RigidBody3D).linear_velocity
	expect(absf(v.x - 5.0) < 0.2, "thrown at its velocity (%s)" % v)
	expect(_thrown.size() == 2 and _thrown[0][0] == _d and _thrown[1][0] == _b, "item_thrown, for each throw")
	expect(_built >= 5, "loose_body_built for every loose body (%d)" % _built)
	expect(_changed.size() == 1 and _changed[0][1] == _room and _changed[0][2] == _kit.root_space, "item_changed_space")
	expect(_room_item.body.get_world_3d() == root.get_world_3d() and _room_item.visual.get_parent() == _room_item.body,
		"moved into the root space")


func _check_rays() -> void:
	var space := _kit.root_space
	var plain := ItemRay.cast(_kit, space, Vector3(0, 1, 20), Vector3(10, 1, 20))
	expect(not plain.is_empty() and absf(plain.position.x - 7.0) < 0.01, "negative control: no passage, the near wall")
	_kit.add_passage(PlanePassage.new(space, 20))
	_kit.add_passage(PlanePassage.new(space, 30))
	_kit.add_passage(PlanePassage.new(space, 40))
	_kit.add_passage(PlanePassage.new(space, 50))
	var through := ItemRay.cast(_kit, space, Vector3(0, 1, 20), Vector3(10, 1, 20))
	expect(not through.is_empty() and absf(through.position.x - 108.0) < 0.01, "through the passage to the far wall")
	expect(not through.is_empty() and (through.through as Transform3D).origin.is_equal_approx(Vector3(100, 0, 0))
		and absf(float(through.distance) - 8.0) < 0.02, "with through and distance")
	var slack := ItemRay.cast(_kit, space, Vector3(0, 1, 30), Vector3(10, 1, 30))
	expect(not slack.is_empty() and absf(slack.position.x - 5.01) < 0.005, "a surface 1 cm past stops it")
	var past := ItemRay.cast(_kit, space, Vector3(0, 1, 40), Vector3(10, 1, 40))
	expect(not past.is_empty() and absf(past.position.x - 108.0) < 0.01, "negative control: 5 cm past doesn't")
	var aside := ItemRay.cast(_kit, space, Vector3(0, 4, 20), Vector3(10, 4, 20))
	expect(aside.is_empty(), "beside the opening it doesn't go through")
	var trace := ItemRay.trace(_kit, space, Vector3(0, 1, 50), Vector3(10, 1, 50))
	expect((trace.hit as Dictionary).is_empty() and (trace.end as Vector3).is_equal_approx(Vector3(110, 1, 50))
		and (trace.through as Transform3D).origin.is_equal_approx(Vector3(100, 0, 0)), "trace ends on the far side")
	# An Area3D on the far side of the z = 50 opening: only rays with `areas` see it.
	var area := Area3D.new()
	var area_shape := CollisionShape3D.new()
	var area_box := BoxShape3D.new()
	area_box.size = Vector3(0.2, 2, 2)
	area_shape.shape = area_box
	area.add_child(area_shape)
	area.position = Vector3(108, 1, 50)
	root.add_child(area)
	var default_ray := ItemRay.trace(_kit, space, Vector3(0, 1, 50), Vector3(10, 1, 50))
	expect((default_ray.hit as Dictionary).is_empty(), "negative control: by default the ray goes past an Area3D")
	var area_ray := ItemRay.trace(_kit, space, Vector3(0, 1, 50), Vector3(10, 1, 50), [], -1, true)
	var area_hit: Dictionary = area_ray.hit
	expect(not area_hit.is_empty() and area_hit.collider == area and absf(area_hit.position.x - 107.9) < 0.01
		and (area_hit.through as Transform3D).origin.is_equal_approx(Vector3(100, 0, 0)),
		"with areas, through the passage to the Area3D (%s)" % str(area_hit.get("position")))
	var plain_area := space.cast(Vector3(105, 1, 50), Vector3(110, 1, 50))
	var plain_area_on := space.cast(Vector3(105, 1, 50), Vector3(110, 1, 50), [], -1, true)
	expect(plain_area.is_empty() and not plain_area_on.is_empty() and plain_area_on.collider == area,
		"ItemSpace.cast() sees areas only when asked")
	area.queue_free()


func _finish() -> void:
	ItemVisualsDefault.clear_cache()
	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	for n in root.get_children():
		n.queue_free()
	quit(1 if bad > 0 else 0)


func _box_body(center: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = center
	root.add_child(body)
	return body


func _box_item(size: Vector3) -> ItemDefinition:
	var model := Node3D.new()
	var body := StaticBody3D.new()
	model.add_child(body)
	body.owner = model
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position.y = size.y * 0.5
	body.add_child(shape)
	shape.owner = model
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mesh.mesh = bm
	mesh.position.y = size.y * 0.5
	model.add_child(mesh)
	mesh.owner = model
	var packed := PackedScene.new()
	packed.pack(model)
	model.free()
	var def := ItemDefinition.new()
	def.display_name = "crate"
	def.id_override = &"crate"
	def.mass = 5.0
	def.scene = packed
	return def
