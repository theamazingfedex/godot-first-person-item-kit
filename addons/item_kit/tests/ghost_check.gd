extends SceneTree
## Placement ghost parenting (ItemKit.show_owned_ghost()), headless, with real
## physics. A "truck" (a RigidBody3D, no gravity) is rolled 20° and moves and
## turns all along.
## - No owner, no host: the ghost hangs from the space's visual_parent at
##   `t`, as before.
## - With an owner: it hangs from the owner at `t` in the owner's frame, and
##   moves with the owner between updates; in a space whose visuals are drawn
##   apart from its bodies (visual_parent moved), it's where visual_parent
##   puts `t`.
## - With a placement host (the spot's host): it hangs from the host's body at
##   spot.local_transform and stays locked to the spot while the truck moves
##   and turns, owner or not; reparenting keeps one node.
## - Two carriers (two players) each show their own ghost: one locked to the
##   truck they aim at (their spot's host), one under its player on the
##   ground; one leaving placement mode leaves the other's ghost alone.
## - show_ghost()/ghost()/hide_ghost() keep their signatures (a subclass
##   overriding them with those still compiles): hide_ghost() hides every
##   ghost, owned ones too; ghost() is the ownerless one, else the most
##   recently shown; a carrier whose ghost_owner() is null uses show_ghost().
## Negative controls: an ownerless ghost at the same spot is left behind by
## the truck and doesn't follow the owner; a host in a space whose visuals
## aren't on its bodies isn't used (falls through to the owner, then to
## visual_parent); hiding one owner's ghost keeps the others.
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/ghost_check.gd

const ROLL := deg_to_rad(20.0)

var bad := 0
var _frame := 0
var _kit: ItemKit
var _truck: RigidBody3D
var _ground: StaticBody3D
var _crate: ItemDefinition
var _a: ItemInstance
var _b: ItemInstance
var _rider: Node3D
var _host: _Host
var _player_a: Node3D
var _player_b: Node3D
var _carrier_a: ItemCarrier
var _carrier_b: ItemCarrier
var _spot: Dictionary
var _host_ghost: Node3D
var _plain_ghost: Node3D
var _truck_at: Transform3D


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _physics_process(_delta: float) -> bool:
	_frame += 1
	match _frame:
		1:
			_setup()
		3:
			_kit = _carrier_a.kit
			expect(_kit != null and _kit.is_inside_tree(), "an ItemKit was made")
			_a = _kit.spawn_held(_crate, _rider)
			_b = _kit.spawn_held(_crate, _rider)
			_check_default_and_owner()
			_check_apart_space()
			_start_host()
		25:
			_check_host_locked()
			# Two players: A aims at the truck, B at the ground.
			_kit.hide_ghost()
			expect(_kit.ghost() == null, "hide_ghost() with no owner hides them all")
			_carrier_a.take(_a)
			_carrier_b.take(_b)
			_carrier_a.set_placing(true)
			_carrier_b.set_placing(true)
		28:
			_check_two_carriers()
		31:
			var ga := _kit.owned_ghost(_player_a)
			var spot := _carrier_a.placement_spot()
			expect(ga != null and ga.get_parent() == _truck and not spot.is_empty()
				and ga.transform.is_equal_approx(spot.local_transform),
				"A's ghost follows its spot on the moving truck")
			expect(ga.global_transform.is_equal_approx(_truck.global_transform * (spot.local_transform as Transform3D)),
				"A's ghost is where the spot is on the truck")
			_carrier_a.set_placing(false)
			expect(_kit.owned_ghost(_player_a) == null and _kit.ghost() == null, "the last ghost goes")
			_carrier_b.free()
			_carrier_b = _NoOwnerCarrier.new()
			_carrier_b.eye = _player_b.get_child(0)
			_player_b.add_child(_carrier_b)
		34:
			_carrier_b.take(_b)
			_carrier_b.set_placing(true)
		37:
			var g := _kit.ghost()
			expect(g != null and g.get_parent() == _kit and _kit.owned_ghost(null) == g,
				"ghost_owner() null: the carrier shows the ownerless ghost, in the space")
			expect(_kit.owned_ghost(_player_b) == null, "negative control: no ghost owned by its body")
			_carrier_b.set_placing(false)
			expect(_kit.ghost() == null, "and hides it")
			_finish()
			return true
	return false


func _check_default_and_owner() -> void:
	# No owner, no host: as before.
	var t0 := Transform3D(Basis(Vector3.UP, 0.3), Vector3(4, 0, 4))
	_kit.show_ghost(_a, t0, true)
	var g0 := _kit.ghost()
	expect(g0 != null and g0.get_parent() == _kit and g0.transform.is_equal_approx(t0),
		"no owner: the ghost is in the space's visual_parent at t")
	_kit.show_ghost(_a, t0, true)
	expect(_kit.ghost() == g0, "an update keeps the node")
	# An owner: under it, at t in its frame, and it moves with it.
	var t1 := Transform3D(Basis(Vector3.RIGHT, 0.2), Vector3(1, 0, -2))
	_kit.show_owned_ghost(_rider, _a, t1, true, null)
	var g1 := _kit.owned_ghost(_rider)
	expect(g1 != null and g1 != g0 and g1.get_parent() == _rider, "with an owner: a ghost of its own, under it")
	expect(g1 != null and g1.global_transform.is_equal_approx(t1), "where t is")
	expect(_kit.ghost() == g0 and is_instance_valid(g0), "the ownerless ghost is still there")
	var before := _rider.global_transform
	_rider.global_transform = Transform3D(Basis(Vector3.UP, 0.8), Vector3(3, 1, 2)) * before
	var moved := _rider.global_transform * before.affine_inverse()
	expect(g1.global_transform.is_equal_approx(moved * t1), "it moves with its owner")
	expect(g0.global_transform.is_equal_approx(t0), "negative control: the ownerless ghost stays")
	expect(_kit.owned_ghost(null) == g0, "owned_ghost(null) is the ownerless one")
	# Hiding one owner's ghost keeps the other.
	_kit.hide_owned_ghost(_rider)
	expect(_kit.owned_ghost(_rider) == null and _kit.ghost() == g0, "hide_owned_ghost(owner) hides only that one")
	# ghost() with no ownerless ghost: the most recently shown.
	_kit.hide_owned_ghost(null)
	expect(_kit.ghost() == null and g0.is_queued_for_deletion(),
		"hide_owned_ghost(null) hides the ownerless one")
	var other := Node3D.new()
	root.add_child(other)
	_kit.show_owned_ghost(_rider, _a, t1, true)
	_kit.show_owned_ghost(other, _a, t1, false)
	expect(_kit.ghost() == _kit.owned_ghost(other), "ghost(): the most recently shown")
	_kit.show_owned_ghost(_rider, _a, t1, true)
	expect(_kit.ghost() == _kit.owned_ghost(_rider), "... updates count as shown")
	_kit.hide_ghost()
	expect(_kit.ghost() == null and _kit.owned_ghost(_rider) == null and _kit.owned_ghost(other) == null,
		"hide_ghost() hides the owned ghosts too")
	other.queue_free()
	_check_old_signatures()


func _check_old_signatures() -> void:
	var script := GDScript.new()
	script.source_code = "\n".join([
		"extends ItemKit",
		"func show_ghost(item: ItemInstance, t: Transform3D, valid: bool, space: ItemSpace = null) -> void:",
		"\tsuper(item, t, valid, space)",
		"func hide_ghost() -> void:",
		"\tsuper()",
		"func ghost() -> Node3D:",
		"\treturn super()",
		""])
	expect(script.reload() == OK, "a subclass overriding the old show_ghost/hide_ghost/ghost still compiles")


func _check_apart_space() -> void:
	# A space whose items are drawn apart from their bodies: visual_parent
	# elsewhere (as for a SubViewport world), with a host body in it.
	var body_parent := Node3D.new()
	body_parent.position = Vector3(40, 0, 0)
	root.add_child(body_parent)
	var visual_parent := Node3D.new()
	visual_parent.transform = Transform3D(Basis(Vector3.UP, 0.5), Vector3(-30, 2, 5))
	root.add_child(visual_parent)
	var host_body := StaticBody3D.new()
	_add_box(host_body, Vector3(0, -0.2, 0), Vector3(2, 0.4, 2))
	body_parent.add_child(host_body)
	var space := ItemSpace.new(&"apart", body_parent, visual_parent)
	var host := _Host.new(host_body)
	_kit.add_placement_host(host)
	var t := Transform3D(Basis.IDENTITY, Vector3(0.3, 0, 0.2))
	_kit.show_owned_ghost(_rider, _a, t, true, space, host)
	var g := _kit.owned_ghost(_rider)
	expect(g != null and g.get_parent() == _rider,
		"negative control: a host whose body isn't drawn is passed over for the owner")
	expect(g != null and g.global_transform.is_equal_approx(visual_parent.global_transform * t),
		"the owner's ghost is where visual_parent puts t")
	_kit.show_owned_ghost(null, _a, t, true, space, host)
	expect(_kit.ghost().get_parent() == visual_parent and _kit.ghost().transform.is_equal_approx(t),
		"no owner either: in visual_parent, as before")
	_kit.hide_ghost()
	_kit.remove_placement_host(host)


func _start_host() -> void:
	_host = _Host.new(_truck)
	_kit.add_placement_host(_host)
	var at := _truck.global_transform * Vector3(0.4, 0, 0.6)
	var up := _truck.global_basis.y
	var hit := ItemRay.cast(_kit, _kit.root_space, at + up * 2.0, at - up)
	_spot = _kit.spot_for(_a, hit, Vector3.FORWARD, Vector3.UP)
	expect(_spot.get("host") == _host, "a spot on the truck names its host")
	if _spot.get("host") != _host:
		return
	# Through the owner path first, then onto the host: one node, reparented.
	_kit.show_owned_ghost(_rider, _a, _spot.transform, true, _spot.space)
	var g := _kit.owned_ghost(_rider)
	_kit.show_owned_ghost(_rider, _a, _spot.transform, true, _spot.space, _spot.host)
	_host_ghost = _kit.owned_ghost(_rider)
	expect(_host_ghost == g and _host_ghost.get_parent() == _truck, "with a host: reparented under its body")
	expect(_host_ghost.transform.is_equal_approx(_spot.local_transform), "at spot.local_transform")
	expect(_host_ghost.global_transform.is_equal_approx(_spot.transform), "where the spot is")
	# Without host or owner, the same spot: the ownerless ghost, in the world.
	_kit.show_ghost(_b, _spot.transform, true)
	_plain_ghost = _kit.ghost()
	expect(_plain_ghost != null and _plain_ghost.get_parent() == _kit, "the ownerless ghost is in the world")
	_truck_at = _truck.global_transform


func _check_host_locked() -> void:
	if _host_ghost == null:
		expect(false, "no host ghost to check")
		return
	var lt: Transform3D = _spot.local_transform
	var travelled := _truck.global_position.distance_to(_truck_at.origin)
	var turned := _truck.global_basis.x.angle_to(_truck_at.basis.x)
	expect(travelled > 0.05 and turned > 0.05, "the truck moved and turned (%s m, %s rad)" % [travelled, turned])
	expect(is_instance_valid(_host_ghost) and _host_ghost.get_parent() == _truck
		and _host_ghost.global_transform.is_equal_approx(_truck.global_transform * lt),
		"the host's ghost stays locked to the aimed spot on the moving truck")
	expect(_plain_ghost.global_transform.is_equal_approx(_spot.transform),
		"negative control: the ownerless ghost is left behind")
	expect(not _plain_ghost.global_transform.is_equal_approx(_truck.global_transform * lt),
		"negative control: ... so it's off the spot")


func _check_two_carriers() -> void:
	var ga := _kit.owned_ghost(_player_a)
	var gb := _kit.owned_ghost(_player_b)
	expect(ga != null and gb != null and ga != gb, "two carriers: two ghosts")
	var sa := _carrier_a.placement_spot()
	expect(sa.get("host") == _host and ga != null and ga.get_parent() == _truck,
		"A aims at the truck: its ghost is on the truck")
	var sb := _carrier_b.placement_spot()
	expect(not sb.is_empty() and sb.get("host") == null and gb != null and gb.get_parent() == _player_b,
		"B aims at the ground: its ghost is under B")
	expect(gb != null and gb.global_transform.is_equal_approx(sb.transform), "B's ghost is where its spot is")
	expect(not _a.visual.visible and not _b.visual.visible, "both held items hide")
	_carrier_b.set_placing(false)
	expect(_kit.owned_ghost(_player_b) == null, "B leaves placement mode: its ghost goes")
	expect(_kit.owned_ghost(_player_a) == ga and is_instance_valid(ga) and not ga.is_queued_for_deletion(),
		"negative control: A's ghost stays")
	_carrier_b.release()


func _finish() -> void:
	ItemVisualsDefault.clear_cache()
	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	for n in root.get_children():
		n.queue_free()
	quit(1 if bad > 0 else 0)


func _setup() -> void:
	_ground = StaticBody3D.new()
	_add_box(_ground, Vector3.ZERO, Vector3(80, 1, 80))
	_ground.position.y = -5.0
	root.add_child(_ground)
	# The truck's bed: its top face passes through the body's origin.
	_truck = RigidBody3D.new()
	_truck.gravity_scale = 0.0
	_truck.can_sleep = false
	_truck.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	_truck.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	_truck.transform = Transform3D(Basis(Vector3.BACK, ROLL), Vector3(0, 0, -1.2))
	_add_box(_truck, Vector3(0, -0.2, 0), Vector3(6, 0.4, 6))
	root.add_child(_truck)
	_truck.linear_velocity = Vector3(0.5, 0, 0)
	_truck.angular_velocity = Vector3(0, 0.4, 0)
	_rider = Node3D.new()
	_rider.transform = Transform3D(Basis(Vector3.UP, 1.0), Vector3(2, 0.5, 3))
	root.add_child(_rider)
	# Player A looks down at the truck's bed; player B at the ground.
	_player_a = Node3D.new()
	_carrier_a = _add_carrier(_player_a)
	root.add_child(_player_a)
	_player_b = Node3D.new()
	_player_b.position = Vector3(20, -4.5, 0)
	_carrier_b = _add_carrier(_player_b)
	root.add_child(_player_b)
	_crate = ItemDefinition.new()
	_crate.display_name = "crate"
	_crate.id_override = &"crate"
	var model := Node3D.new()
	var body := StaticBody3D.new()
	model.add_child(body)
	body.owner = model
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.5, 0.5, 0.5)
	shape.shape = box
	shape.position.y = 0.25
	body.add_child(shape)
	shape.owner = model
	var packed := PackedScene.new()
	packed.pack(model)
	model.free()
	_crate.scene = packed


func _add_carrier(player: Node3D) -> ItemCarrier:
	var camera := Camera3D.new()
	camera.position.y = 1.6
	camera.rotation.x = deg_to_rad(-55.0)
	player.add_child(camera)
	var carrier := ItemCarrier.new()
	carrier.eye = camera
	player.add_child(carrier)
	return carrier


func _add_box(body: Node3D, at: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.position = at
	body.add_child(cs)


# A carrier whose ghost has no owner (the old way).
class _NoOwnerCarrier extends ItemCarrier:
	func ghost_owner() -> Node3D:
		return null


# A host that takes nothing (the ghost is all this check looks at).
class _Host extends RefCounted:
	var body: Node3D

	func _init(p_body: Node3D) -> void:
		body = p_body

	func placement_body() -> Node3D:
		return body

	func place_item(_item: ItemInstance, _spot: Dictionary) -> bool:
		return false
