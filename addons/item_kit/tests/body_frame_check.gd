extends SceneTree
## Placement in a moving or tilted body's frame, headless, with real physics.
## A "car" (a frozen RigidBody3D) is moved to (20, 3, -5) and rolled 25°
## about its length; it has a bump sticking out of its right side.
## - In the root space (the car is a body in the world): a wall item aimed at
##   the car's side by a real ray is valid once the hit gives the car's frame
##   (`hit.frame`, or a frame provider), stands upright on the car (its +Y the
##   car's up, +Z out of the side) and is refused at the bump; the grid
##   follows the car's axes. Hits on the floor keep the world's frame.
## - In a space whose body_parent is the car (car coordinates): fits() and
##   spot_for() check where the car really is, so a spot by a decoy box at the
##   same coordinates in the world is valid and the bump refuses its spot;
##   place() puts the item on the car. ItemSpace.cast() there takes car
##   coordinates and returns the hit's position and normal in them (ItemRay
##   and spot_for() use it as it comes, with no second mapping).
## Negative controls: without a frame the rolled side is refused as "not a
## wall"; a provider that answers null leaves the floor's frame alone; the
## floor item's spot is unchanged by a provider; the root space (at the
## origin) does see the decoy at those coordinates, by fits() and by a ray.
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/body_frame_check.gd

const ROLL := deg_to_rad(25.0)

var bad := 0
var _frame := 0
var _kit: ItemKit
var _car: RigidBody3D
var _floor: StaticBody3D
var _hand: Node3D
var _crate: ItemDefinition
var _sign: ItemDefinition


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _physics_process(_delta: float) -> bool:
	_frame += 1
	match _frame:
		1:
			_setup()
		10:
			_check_root_space()
			_check_car_space()
			_finish()
			return true
	return false


func _setup() -> void:
	_floor = _box_body(root, Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	# A decoy where the car-space spot (1, 0.75, 0) would be if car coordinates
	# were taken as world ones.
	_box_body(root, Vector3(1.1, 0.75, 0), Vector3(0.4, 0.6, 0.6))
	_car = RigidBody3D.new()
	_car.freeze = true
	_car.transform = Transform3D(Basis(Vector3.BACK, ROLL), Vector3(20, 3, -5))
	root.add_child(_car)
	_add_box(_car, Vector3(0, 0.75, 0), Vector3(2, 1.5, 4)) # hull: right side at local x = 1
	_add_box(_car, Vector3(1.2, 0.75, 1.5), Vector3(0.4, 0.4, 0.4)) # bump on that side
	_kit = ItemKit.new()
	root.add_child(_kit)
	_hand = Node3D.new()
	root.add_child(_hand)
	_crate = _box_item(&"crate", Vector3(0.5, 0.5, 0.5), ItemDefinition.Attach.FLOOR)
	_sign = _box_item(&"sign", Vector3(0.4, 0.4, 0.1), ItemDefinition.Attach.WALL)


## A world point on the car's right side at car-local (1, y, z), by a ray from
## 2 m out.
func _side_hit(y: float, z: float) -> Dictionary:
	var at := _car.global_transform * Vector3(1, y, z)
	var out := _car.global_basis.x
	return ItemRay.cast(_kit, _kit.root_space, at + out * 2.0, at - out * 0.5)


func _check_root_space() -> void:
	var sign := _kit.spawn_held(_sign, _hand)
	var crate := _kit.spawn_held(_crate, _hand)
	var car_basis := _car.global_basis
	var fwd := Vector3.FORWARD
	var hit := _side_hit(0.75, 0.0)
	expect(not hit.is_empty() and hit.collider == _car, "a ray hits the car's side")
	expect(absf((hit.normal as Vector3).y - sin(ROLL)) < 0.01, "its normal is tilted 25° (%s)" % hit.normal)

	var plain := _kit.spot_for(sign, hit, fwd, Vector3.UP)
	expect(not plain.valid and plain.reason.begins_with("It goes on"),
		"negative control: without the car's frame the rolled side isn't a wall (%s)" % plain.reason)

	var framed_hit := hit.duplicate()
	framed_hit.frame = car_basis
	var spot := _kit.spot_for(sign, framed_hit, fwd, Vector3.UP)
	var b: Basis = spot.transform.basis
	expect(spot.valid, "in the car's frame the side is a wall (%s)" % spot.reason)
	expect(b.y.is_equal_approx(car_basis.y) and b.z.is_equal_approx(car_basis.x),
		"the sign stands upright on the car, facing out of its side (%s)" % b)
	expect((spot.transform.origin as Vector3).is_equal_approx(hit.position), "at the hit")

	# On the hull's side right behind the bump (a ray there would hit the
	# bump's own face, a fine spot).
	var bump_hit := {position = _car.global_transform * Vector3(1, 0.75, 1.5), normal = car_basis.x, collider = _car,
		frame = car_basis}
	var bump := _kit.spot_for(sign, bump_hit, fwd, Vector3.UP)
	expect(not bump.valid and bump.reason == "Something is in the way", "refused at the bump (%s)" % bump.reason)

	# The grid follows the car's axes: car-local (1, 0.8, 0.13) snaps to the
	# middle of the 0.5 m square (1, 0.75, 0.25) counted from the car's origin.
	var off_hit := _side_hit(0.8, 0.13)
	off_hit.frame = car_basis
	var snapped := _kit.spot_for(sign, off_hit, fwd, Vector3.UP, 0.0, 0.5, _car.global_position)
	var local := _car.global_transform.affine_inverse() * (snapped.transform.origin as Vector3)
	expect(snapped.valid and local.is_equal_approx(Vector3(1, 0.75, 0.25)), "snapped on the car's grid (%s)" % local)

	# The floor, before any provider: the plain world frame.
	var floor_hit := ItemRay.cast(_kit, _kit.root_space, Vector3(-3, 3, 0), Vector3(-3, -1, 0))
	var floor_before := _kit.spot_for(crate, floor_hit, fwd, Vector3.UP)
	expect(floor_before.valid, "a crate on the floor")

	# A provider answers for the car only, and only for hits in world
	# coordinates (in the car's own space its axes are already the car's).
	_kit.add_frame_provider(func(h: Dictionary) -> Variant:
		if h.get("collider") == _car and h.get("space", _kit.root_space) == _kit.root_space:
			return _car.global_basis
		return null)
	var provided := _kit.spot_for(sign, hit, fwd, Vector3.UP)
	expect(provided.valid and (provided.transform as Transform3D).is_equal_approx(spot.transform),
		"a frame provider gives the car's frame")
	expect(_kit.surface_frame(floor_hit) == Basis.IDENTITY, "negative control: null from the provider, the world frame")
	var floor_after := _kit.spot_for(crate, floor_hit, fwd, Vector3.UP)
	expect(floor_after.valid and floor_after.transform == floor_before.transform,
		"the floor spot is unchanged by the provider")
	var sign_on_floor := _kit.spot_for(sign, floor_hit, fwd, Vector3.UP)
	expect(not sign_on_floor.valid and sign_on_floor.reason.begins_with("It goes on"), "a sign still isn't for the floor")
	# A hit's own frame wins over providers.
	var own := floor_hit.duplicate()
	own.frame = Basis(Vector3.BACK, PI * 0.5) # the floor taken as a wall
	expect(_kit.spot_for(sign, own, fwd, Vector3.UP).reason != sign_on_floor.reason, "hit.frame comes first")
	_kit.remove(sign)
	_kit.remove(crate)


func _check_car_space() -> void:
	var car_space := ItemSpace.new(&"car", _car)
	var sign := _kit.spawn_held(_sign, _hand)
	var at := Transform3D(Basis(Vector3.UP.cross(Vector3.RIGHT), Vector3.UP, Vector3.RIGHT), Vector3(1, 0.75, 0))
	expect(not _kit.fits(sign, _kit.root_space, at), "negative control: at the origin those coordinates hit the decoy")
	expect(_kit.fits(sign, car_space, at), "in the car's space, the same coordinates are clear")
	var hit := {position = Vector3(1, 0.75, 0), normal = Vector3.RIGHT, collider = _car, space = car_space}
	var spot := _kit.spot_for(sign, hit, Vector3.FORWARD, Vector3.UP)
	expect(spot.valid and spot.space == car_space, "valid on the car's side, in car coordinates (%s)" % spot.reason)
	var bump := _kit.spot_for(sign, {position = Vector3(1, 0.75, 1.5), normal = Vector3.RIGHT, collider = _car,
		space = car_space}, Vector3.FORWARD, Vector3.UP)
	expect(not bump.valid and bump.reason == "Something is in the way", "refused at the bump (%s)" % bump.reason)
	_kit.place(sign, spot)
	expect(sign.state == ItemInstance.State.FIXED and sign.body.get_parent() == _car
		and sign.body.global_position.is_equal_approx(_car.global_transform * Vector3(1, 0.75, 0)),
		"placed on the car where the spot said")
	var other := _kit.spawn_held(_sign, _hand)
	expect(not _kit.fits(other, car_space, spot.transform), "the placed sign is in the way of another")
	_kit.remove(other)
	_check_car_space_rays(car_space)


## ItemSpace.cast() in the car's space: endpoints in car coordinates are cast
## where the car really is, and hits come back in car coordinates.
func _check_car_space_rays(car_space: ItemSpace) -> void:
	# Beside the sign placed at (1, 0.75, 0), level with the decoy.
	var from := Vector3(3, 0.75, -0.25)
	var to := Vector3(0.5, 0.75, -0.25)
	# Negative control: the same endpoints taken as world coordinates (what
	# cast() did before mapping) hit the decoy box by the origin.
	var unmapped := _kit.root_space.cast(from, to)
	expect(not unmapped.is_empty() and unmapped.collider != _car,
		"negative control: unmapped, those endpoints hit the decoy (%s)" % unmapped.get("collider"))
	var hit := car_space.cast(from, to)
	expect(not hit.is_empty() and hit.collider == _car and hit.space == car_space,
		"a ray in the car's space hits the car (%s)" % hit.get("collider"))
	if hit.is_empty():
		return
	expect((hit.position as Vector3).is_equal_approx(Vector3(1, 0.75, -0.25)),
		"the hit position is in car coordinates (%s)" % hit.position)
	expect((hit.normal as Vector3).is_equal_approx(Vector3.RIGHT), "the hit normal is in car coordinates (%s)" % hit.normal)
	# The bump, sticking out of the side at car-local z = 1.5 (its face at x = 1.4).
	var bump_hit := car_space.cast(Vector3(3, 0.75, 1.5), Vector3(0.5, 0.75, 1.5))
	expect(not bump_hit.is_empty() and (bump_hit.position as Vector3).is_equal_approx(Vector3(1.4, 0.75, 1.5)),
		"the bump is hit at its face in car coordinates (%s)" % bump_hit.get("position"))
	# A ray that would hit the car if it were mapped twice (or not at all)
	# misses: past the car's front, nothing.
	expect(car_space.cast(Vector3(3, 0.75, 4), Vector3(-3, 0.75, 4)).is_empty(), "a ray past the car's front misses")
	# Excludes and areas still apply to the mapped query.
	var car_rid: Array[RID] = [_car.get_rid()]
	var excluded := car_space.cast(from, to, car_rid)
	expect(excluded.is_empty() or excluded.collider != _car, "the car excluded, the ray doesn't hit it")
	# ItemRay and spot_for() take the hit as it comes (no second mapping): the
	# spot sits on the car where the ray hit it.
	# (Clear of the placed sign.)
	var ray_hit := ItemRay.cast(_kit, car_space, Vector3(3, 0.75, -1), Vector3(0.5, 0.75, -1))
	expect(ray_hit.get("collider") == _car and (ray_hit.get("position", Vector3.ZERO) as Vector3).is_equal_approx(
		Vector3(1, 0.75, -1)) and is_equal_approx(float(ray_hit.get("distance", 0.0)), 2.0),
		"ItemRay through the car's space hits the car's side in car coordinates (%s)" % ray_hit.get("position"))
	if ray_hit.is_empty():
		return
	var sign := _kit.spawn_held(_sign, _hand)
	var spot := _kit.spot_for(sign, ray_hit, Vector3.FORWARD, Vector3.UP)
	expect(spot.valid and (spot.transform.origin as Vector3).is_equal_approx(Vector3(1, 0.75, -1))
		and (spot.transform.basis.z as Vector3).is_equal_approx(Vector3.RIGHT),
		"spot_for on a car-space ray hit: on the car's side, facing out (%s, %s)" % [spot.reason, spot.transform])
	_kit.remove(sign)
	# The root space (the kit at the origin) is untouched by the mapping.
	expect(_kit.root_space.space_to_world() == Transform3D.IDENTITY, "the root space maps by identity")


func _finish() -> void:
	ItemVisualsDefault.clear_cache()
	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	for n in root.get_children():
		n.queue_free()
	quit(1 if bad > 0 else 0)


func _box_body(parent: Node, center: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = center
	parent.add_child(body)
	_add_box(body, Vector3.ZERO, size)
	return body


func _add_box(body: Node3D, center: Vector3, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = center
	body.add_child(shape)


## A box item whose origin is on the face that goes against its surface.
func _box_item(id: StringName, size: Vector3, attach: ItemDefinition.Attach) -> ItemDefinition:
	var offset := Vector3(0, size.y * 0.5, 0) if attach == ItemDefinition.Attach.FLOOR else Vector3(0, 0, size.z * 0.5)
	var model := Node3D.new()
	var body := StaticBody3D.new()
	model.add_child(body)
	body.owner = model
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = offset
	body.add_child(shape)
	shape.owner = model
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mesh.mesh = bm
	mesh.position = offset
	model.add_child(mesh)
	mesh.owner = model
	var packed := PackedScene.new()
	packed.pack(model)
	model.free()
	var def := ItemDefinition.new()
	def.display_name = String(id)
	def.id_override = id
	def.attach = attach
	def.mass = 2.0
	def.scene = packed
	return def
