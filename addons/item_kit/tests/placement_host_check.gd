extends SceneTree
## Placement hosts (ItemKit.add_placement_host()), headless, with real
## physics and an ItemCarrier driven by its input actions. A "truck" (a
## RigidBody3D, no gravity) is rolled 20° and moves and turns all along.
## - No host registered: placement on the truck is unchanged (a valid spot,
##   no host, the space's frame) and placing fixes the item in the world,
##   where it's left behind as the truck moves on.
## - With a host for the truck: spot_for() names it (spot.host, spot.hit,
##   spot.local_transform in the truck's frame); a rule refuses first (the
##   host isn't asked), then the host's accepts_placement() refuses (prompt
##   and red ghost); a host whose place_item() returns false leaves the item
##   in the hand, still placing; R turns, the wheel moves the spot, G snaps
##   to a grid that follows the truck's axes; a click hands the item to the
##   host, which mounts it (ItemInstance.host) and draws it at
##   local_transform under the truck, so it rides the truck.
## - In a space whose body_parent (a "deck") is moved and turned, a host body
##   inside it: a hit from ItemSpace.cast() (space coordinates) gives a spot
##   whose local_transform maps through the deck and the host body to where
##   the spot really is, and the host draws the item there.
## - placement_host_for() walks up to the nearest registered body;
##   mount()/spawn_mounted() keep their host, cleared when the item leaves
##   MOUNTED; after remove_placement_host() spots have no host again.
## Negative controls: without a host the placed item doesn't move with the
## truck; refusals make invalid spots and nothing is placed; a refused
## hand-over loses nothing; hits off the truck have no host.
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/placement_host_check.gd

const State = ItemInstance.State
const ROLL := deg_to_rad(20.0)

var bad := 0
var _frame := 0
var _kit: ItemKit
var _carrier: ItemCarrier
var _camera: Camera3D
var _truck: RigidBody3D
var _ground: StaticBody3D
var _deck: Node3D
var _deck_host_body: StaticBody3D
var _crate: ItemDefinition
var _item: ItemInstance
var _host: _Host
var _rule_says_no := false
var _placed := []
var _fixed_at: Transform3D
var _truck_at: Transform3D
var _basis_before_turn: Basis
var _world_at_place: Transform3D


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
			_kit = _carrier.kit
			expect(_kit != null and _kit.is_inside_tree(), "an ItemKit was made")
			_kit.item_placed.connect(func(i: ItemInstance) -> void: _placed.append(i))
			_kit.add_rule(func(_ctx: Dictionary) -> String: return "rule says no" if _rule_says_no else "")
			_item = _kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(5, 0.5, 5)))
			_carrier.take(_item)
			_carrier.set_placing(true)
		6:
			# No host registered: unchanged.
			var spot := _carrier.placement_spot()
			expect(not spot.is_empty() and spot.valid, "a valid spot on the truck (%s)" % spot.get("reason"))
			expect(spot.get("host") == null and not spot.has("local_transform"), "no host, no local transform")
			expect(spot.hit.collider == _truck, "the spot keeps its hit")
			expect(_kit.surface_frame(spot.hit) == Basis.IDENTITY, "no host: the space's own frame")
			expect(_carrier.place_held(), "placed")
			expect(_item.state == State.FIXED and _item.body is StaticBody3D and _item.host == null,
				"no host: fixed in the world, as before")
			expect(_placed == [_item], "item_placed fired")
			_fixed_at = _item.body.global_transform
			_truck_at = _truck.global_transform
		20:
			expect(_item.body.global_transform.is_equal_approx(_fixed_at)
				and _truck.global_position.distance_to(_truck_at.origin) > 0.05,
				"negative control: without a host the item is left behind by the moving truck")
			_carrier.take(_item)
			_host = _Host.new(_kit, _truck)
			_kit.add_placement_host(_host)
			_kit.add_placement_host(_host)
			expect(_kit.placement_hosts() == [_host], "a host is added once")
			_rule_says_no = true
			_carrier.set_placing(true)
		23:
			var spot := _carrier.placement_spot()
			expect(not spot.is_empty() and spot.get("host") == _host, "the spot names the host")
			expect(not spot.valid and spot.reason == "rule says no", "a rule refuses (%s)" % spot.get("reason"))
			expect(_host.asked == 0, "rules run first: the host wasn't asked")
			_rule_says_no = false
			_host.refuse = "Not on this truck"
		26:
			var spot := _carrier.placement_spot()
			expect(not spot.valid and spot.reason == "Not on this truck", "the host refuses (%s)" % spot.reason)
			expect(_host.asked > 0, "the host was asked")
			expect(_carrier.prompt == "Not on this truck", "its reason is the prompt (%s)" % _carrier.prompt)
			expect(_kit.ghost() != null and _kit.ghost().get_meta(&"item_kit_ghost")[1] == false, "a red ghost")
			expect(not _carrier.place_held() and _carrier.held == _item, "negative control: nothing placed")
			_host.refuse = ""
			_host.take = false
		29:
			var spot := _carrier.placement_spot()
			expect(spot.valid and spot.host == _host, "the host accepts (%s)" % spot.reason)
			expect(_kit.ghost() != null and _kit.ghost().get_meta(&"item_kit_ghost")[1] == true, "a good ghost")
			# The carrier's spot is a physics tick old (the truck has moved on): check
			# the mapping on one worked out now.
			var now := _spot_now()
			expect(now.host == _host and (_truck.global_transform * (now.local_transform as Transform3D))
				.is_equal_approx(now.transform), "local_transform is the spot in the truck's frame")
			var up: Vector3 = (spot.transform as Transform3D).basis.y
			expect(up.dot(_truck.global_basis.y) > 0.999, "it stands on the tilted truck (%s)" % up)
			expect(_kit.surface_frame(spot.hit).is_equal_approx(_truck.global_basis.orthonormalized()),
				"the frame is the truck's")
			expect(not _carrier.place_held(), "a host that won't take it: place_held() is false")
			expect(_carrier.held == _item and _item.state == State.HELD and _item.visual.get_parent() == _carrier.hand,
				"negative control: a refused hand-over leaves the item in the hand")
			expect(_carrier.placing and _placed.size() == 1 and _host.placed.is_empty(),
				"still placing; nothing placed")
			_host.take = true
			_basis_before_turn = (spot.transform as Transform3D).basis
			_action("place_rotate")
			_action("place_closer")
		31:
			var b: Basis = _carrier.placement_spot().transform.basis
			expect(absf(b.x.dot(_basis_before_turn.x)) < 0.1, "R turns it a quarter")
			expect(is_equal_approx(_carrier.place_distance, 2.25), "the wheel moves the spot")
			_action("place_grid")
		33:
			var spot := _carrier.placement_spot()
			expect(spot.valid and _carrier.grid_size() == 0.25, "G snaps to a grid (%s)" % spot.reason)
			var p := _truck.global_basis.orthonormalized().inverse() * (_spot_now().transform.origin as Vector3)
			expect(_on_line(p.x) and _on_line(p.z), "the grid follows the truck's axes (%s)" % p)
			_action("primary")
			expect(_item.state == State.MOUNTED and _item.host == _host, "a click hands it to the host: MOUNTED")
			expect(_carrier.held == null and not _carrier.placing and _kit.ghost() == null, "the hand lets go")
			expect(_placed.size() == 2 and _placed[1] == _item and _host.placed.size() == 1, "item_placed fired")
			var node: Node3D = _item.data.get("host_node")
			var lt: Transform3D = _host.placed[0].local_transform
			expect(node != null and node.get_parent() == _truck and node.transform.is_equal_approx(lt),
				"the host draws it at local_transform under the truck")
			_world_at_place = _truck.global_transform * lt
		80:
			var node: Node3D = _item.data.get("host_node")
			var lt: Transform3D = _host.placed[0].local_transform
			expect(node.global_transform.is_equal_approx(_truck.global_transform * lt), "it rides the truck")
			expect(node.global_position.distance_to(_world_at_place.origin) > 0.2,
				"the truck moved it (%s m)" % node.global_position.distance_to(_world_at_place.origin))
			_check_moved_space()
			_check_api()
			_finish()
			return true
	return false


func _check_moved_space() -> void:
	var space := ItemSpace.new(&"deck", _deck)
	var host := _Host.new(_kit, _deck_host_body)
	_kit.add_placement_host(host)
	var hand := Node3D.new()
	root.add_child(hand)
	var item := _kit.spawn_held(_crate, hand)
	# Straight down onto the host body's top, in deck coordinates.
	var top := _deck_host_body.transform * Vector3(0.2, 0, 0.1)
	var up := _deck_host_body.transform.basis.y
	var hit := space.cast(top + up * 1.5, top - up * 0.5)
	expect(not hit.is_empty() and hit.collider == _deck_host_body, "space.cast() hits the host body in the deck")
	if hit.is_empty():
		return
	expect((hit.position as Vector3).distance_to(top) < 0.01, "the hit is in deck coordinates")
	var spot := _kit.spot_for(item, hit, Vector3.FORWARD, Vector3.UP)
	expect(spot.valid and spot.host == host, "a valid spot naming the deck's host (%s)" % spot.reason)
	var world := _deck.global_transform * (spot.transform as Transform3D)
	var lt: Transform3D = spot.local_transform
	expect((_deck_host_body.global_transform * lt).is_equal_approx(world),
		"local_transform maps through the deck to where the spot really is")
	expect(lt.origin.distance_to(Vector3(0.2, 0, 0.1)) < 0.01, "on the host body's top (%s)" % lt.origin)
	expect((world.basis.y as Vector3).dot(_deck_host_body.global_basis.y) > 0.999, "standing on the host body")
	expect(not (_deck_host_body.global_transform.affine_inverse() * (spot.transform as Transform3D))
		.is_equal_approx(lt), "negative control: space coordinates taken as world ones would be wrong")
	_kit.place(item, spot)
	var node: Node3D = item.data.get("host_node")
	expect(item.state == State.MOUNTED and item.host == host and item.space == space, "the host took it")
	expect(node != null and node.global_transform.is_equal_approx(world), "drawn where the spot was")
	_kit.remove_placement_host(host)


func _check_api() -> void:
	# Walking up: a part of the truck finds the truck's host; the nearest
	# registered body wins.
	var rack := Node3D.new()
	_truck.add_child(rack)
	var part := Node3D.new()
	rack.add_child(part)
	expect(_kit.placement_host_for({collider = part}) == _host, "a hit on a part finds the truck's host")
	expect(_kit.placement_host_for({collider_id = part.get_instance_id()}) == _host, "by collider_id too")
	_kit.add_placement_host(rack)
	expect(_kit.placement_host_for({collider = part}) == rack, "the nearest host wins (a Node3D host)")
	_kit.remove_placement_host(rack)
	expect(_kit.placement_host_for({collider = _ground}) == null, "negative control: the ground has no host")
	# mount() / spawn_mounted() keep a host until the item leaves MOUNTED.
	var m := _kit.spawn_mounted(_crate, null, {}, _host)
	expect(m.state == State.MOUNTED and m.host == _host, "spawn_mounted(host) records it")
	expect(_kit.spawn_mounted(_crate).host == null, "spawn_mounted() without one: none")
	_carrier.take(m)
	expect(m.state == State.HELD and m.host == null, "leaving MOUNTED clears the host")
	_kit.mount(m, null, _host)
	expect(m.host == _host, "mount(host) records it")
	_kit.mount(m)
	expect(m.state == State.MOUNTED and m.host == null, "mount() without one: none")
	# Removed host: spots on the truck have no host again.
	_kit.remove_placement_host(_host)
	expect(_kit.placement_hosts().is_empty(), "the host is removed")
	var at := _truck.global_transform * Vector3(0, 0, 1)
	var hit := ItemRay.cast(_kit, _kit.root_space, at + _truck.global_basis.y * 2.0, at - _truck.global_basis.y)
	var spot := _kit.spot_for(m, hit, Vector3.FORWARD, Vector3.UP)
	expect(hit.collider == _truck and spot.host == null and not spot.has("local_transform"),
		"negative control: no host after remove_placement_host()")


func _finish() -> void:
	ItemVisualsDefault.clear_cache()
	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	for n in root.get_children():
		n.queue_free()
	quit(1 if bad > 0 else 0)


# The spot the carrier would show, worked out now (its turn and grid).
func _spot_now() -> Dictionary:
	var e := _camera.global_transform
	var hit := ItemRay.cast(_kit, _kit.root_space, e.origin, e.origin - e.basis.z * _carrier.place_distance)
	return _kit.spot_for(_item, hit, -e.basis.z, e.basis.y, _carrier._turn, _carrier.grid_size())


# On a 0.25 m grid's line or square middle (where snapping centres items).
func _on_line(v: float) -> bool:
	return absf(fposmod(v + 0.0625, 0.125) - 0.0625) < 0.002


func _action(verb: String) -> void:
	var ev := InputEventAction.new()
	ev.action = ItemKitSettings.action(verb)
	ev.pressed = true
	_carrier._unhandled_input(ev)
	ev = InputEventAction.new()
	ev.action = ItemKitSettings.action(verb)
	ev.pressed = false
	_carrier._unhandled_input(ev)


func _setup() -> void:
	_ground = StaticBody3D.new()
	_add_box(_ground, Vector3.ZERO, Vector3(50, 1, 50))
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
	# A deck: a space's body_parent, moved and turned, with a host body in it.
	_deck = Node3D.new()
	_deck.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(35.0)) * Basis(Vector3.BACK, deg_to_rad(15.0)),
		Vector3(30, 2, 12))
	root.add_child(_deck)
	_deck_host_body = StaticBody3D.new()
	_deck_host_body.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(10.0)), Vector3(1, 0.5, -2))
	_add_box(_deck_host_body, Vector3(0, -0.2, 0), Vector3(3, 0.4, 3))
	_deck.add_child(_deck_host_body)
	# The player: a plain node (no body) with a camera looking down at the bed.
	var player := Node3D.new()
	_camera = Camera3D.new()
	_camera.position.y = 1.6
	_camera.rotation.x = deg_to_rad(-55.0)
	player.add_child(_camera)
	_carrier = ItemCarrier.new()
	_carrier.eye = _camera
	player.add_child(_carrier)
	root.add_child(player)
	_crate = ItemDefinition.new()
	_crate.display_name = "crate"
	_crate.id_override = &"crate"
	_crate.mass = 5.0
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


func _add_box(body: Node3D, at: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.position = at
	body.add_child(cs)


# A host that isn't a node: it names the truck as its body, mounts what it
# takes and draws it under the truck.
class _Host extends RefCounted:
	var kit: ItemKit
	var body: Node3D
	var refuse := ""
	var take := true
	var asked := 0
	var placed := []

	func _init(p_kit: ItemKit, p_body: Node3D) -> void:
		kit = p_kit
		body = p_body

	func placement_body() -> Node3D:
		return body

	func accepts_placement(_item: ItemInstance, _hit: Dictionary) -> String:
		asked += 1
		return refuse

	func place_item(item: ItemInstance, spot: Dictionary) -> bool:
		if not take:
			return false
		kit.mount(item, spot.space, self)
		var node := ItemKit.build_group_visual(item, ItemVisualsDefault.NORMAL)
		node.transform = spot.local_transform
		body.add_child(node)
		item.data.host_node = node
		placed.append(spot)
		return true
