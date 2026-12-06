extends SceneTree
## ItemCarrier on a plain CharacterBody3D player with a camera, the way a new
## project adopts it (one node, `eye` set), with no ItemKit placed by hand
## (ItemKit.of() makes one). Driven by input events:
## - its default input actions exist once it's ready;
## - gaze(areas = true) hits an Area3D in view (a host's interaction area);
## - interact picks up the item looked at (it goes into the hand);
## - a click of primary drops it where it's shown, without a throw's speed;
## - holding primary for a second and letting go throws it along the view,
##   charged (item_thrown fires);
## - place_mode shows a valid ghost on the floor, and primary places it there
##   as a fixed item; E then leaves that fixed item where it is (E picks up
##   loose items only; fixed ones come off in removal mode);
## - all of the above ran offline (every node its own authority: single-player
##   is unchanged); then, with a multiplayer peer (ENet server, or the offline
##   peer if it can't bind), a carrier whose authority is another peer ignores
##   input (interact picks nothing up) and skips its per-step work (no prompt);
##   given back to the local peer, the same input picks the item up.
## Negative controls: the clicked drop is much slower along the view than the
## throw; before place_mode no ghost is shown; interact with nothing in view
## picks nothing up; the default gaze goes past the Area3D (and interact
## doesn't pick it); the local-authority carrier does pick up and prompt, so
## the remote one's silence isn't just nothing in view.
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/carrier_check.gd

var bad := 0
var _frame := 0
var _player: CharacterBody3D
var _camera: Camera3D
var _carrier: ItemCarrier
var _crate: ItemDefinition
var _item: ItemInstance
var _thrown := []
var _press_frame := -1
var _peer: ENetMultiplayerPeer
var _area: Area3D


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _physics_process(_delta: float) -> bool:
	_frame += 1
	if _frame == 1:
		_setup()
	elif _frame == 3:
		var kit := _carrier.kit
		expect(kit != null and kit.is_inside_tree(), "an ItemKit was made")
		expect(InputMap.has_action(&"item_kit_interact") and InputMap.has_action(&"item_kit_primary"),
			"default input actions exist")
		_item = kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(0, 0, -1.9)))
		kit.item_thrown.connect(func(i: ItemInstance, v: Vector3) -> void: _thrown.append([i, v]))
	elif _frame == 30:
		_look(0.0)  # level: nothing in reach but an Area3D
		var area_hit := _carrier.gaze(5.0, true)
		expect(not area_hit.is_empty() and area_hit.collider == _area, "gaze(areas = true) hits the Area3D")
		expect(_carrier.gaze(5.0).is_empty(), "negative control: the default gaze goes past the Area3D")
		_action("interact", true)
		expect(_carrier.held == null, "negative control: nothing in view, nothing picked up")
		_area.queue_free()
		_look(-40.0)  # then down at the crate, well before the click (no flick)
	elif _frame == 62:
		_action("interact", true)
		expect(_carrier.held == _item and _item.visual.get_parent() == _carrier.hand, "picked up into the hand")
		_action("primary", true)
	elif _frame == 65:
		_action("primary", false)  # a click
		expect(_carrier.held == null and _item.state == ItemInstance.State.LOOSE, "a click drops it")
		var v := (_item.body as RigidBody3D).linear_velocity
		expect(v.dot(_forward()) < 1.0 and _thrown.is_empty(), "negative control: a dropped item isn't thrown")
		var shown := _camera.global_transform * ItemCarryMath.hold_point(0.0)
		expect(_item.body.global_position.distance_to(shown) < 1.0, "dropped where it was shown")
		_carrier.take(_item)
		_action("primary", true)
	elif _frame == 126:
		_action("primary", false)  # held for a second
	elif _frame == 128:
		expect(_thrown.size() == 1 and _thrown[0][0] == _item, "holding and letting go throws")
		var v: Vector3 = _thrown[0][1] if not _thrown.is_empty() else Vector3.ZERO
		expect(v.dot(_forward()) > 5.0, "a charged throw goes along the view (%.2f m/s)" % v.dot(_forward()))
		_carrier.take(_item)
		expect(_carrier.kit.ghost() == null, "negative control: no ghost before placement mode")
		_action("place_mode", true)
	elif _frame == 131:
		var spot := _carrier.placement_spot()
		expect(_carrier.placing and not spot.is_empty() and spot.valid, "a valid spot on the floor")
		expect(_carrier.kit.ghost() != null and not _item.visual.visible, "the ghost shows, the held one hides")
		_action("primary", true)
		expect(_item.state == ItemInstance.State.FIXED and _item.body.position.distance_to(spot.transform.origin) < 1e-4,
			"placed at the spot")
		expect(_carrier.kit.ghost() == null and _carrier.held == null, "the ghost goes")
		# E picks up loose items only (a fixed one comes off in removal mode).
		_action("interact", true)
		expect(_carrier.held == null and _item.state == ItemInstance.State.FIXED, "E leaves a fixed item where it is")
		_carrier.kit.drop(_item, _item.body.transform)
	elif _frame == 133:
		expect(_carrier.is_multiplayer_authority(), "offline, the carrier is its own authority")
		_peer = ENetMultiplayerPeer.new()
		if _peer.create_server(_free_port(), 2) == OK:
			get_multiplayer().multiplayer_peer = _peer
		else:
			print("note: no ENet server could bind; using the offline peer")
			_peer = null
		_carrier.set_multiplayer_authority(get_multiplayer().get_unique_id() + 1)
		expect(not _carrier.is_multiplayer_authority(), "authority is another peer")
		_carrier.prompt = ""
		_action("interact", true)
		_action("interact", false)
		expect(_carrier.held == null and _item.state == ItemInstance.State.LOOSE,
			"a carrier owned by another peer ignores interact")
	elif _frame == 140:
		expect(_carrier.prompt == "", "a carrier owned by another peer skips its per-step work")
		_carrier.set_multiplayer_authority(get_multiplayer().get_unique_id())
	elif _frame == 143:
		expect(_carrier.prompt.begins_with("E: pick up"),
			"negative control: given back to the local peer it prompts ('%s')" % _carrier.prompt)
		_action("interact", true)
		expect(_carrier.held == _item, "negative control: given back to the local peer, interact picks up")
	elif _frame == 145:
		if _peer != null:
			_peer.close()
		get_multiplayer().multiplayer_peer = OfflineMultiplayerPeer.new()
		ItemVisualsDefault.clear_cache()
		print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
		for n in root.get_children():
			n.queue_free()
		quit(1 if bad > 0 else 0)
		return true
	return false


func _setup() -> void:
	var ground := StaticBody3D.new()
	var gs := CollisionShape3D.new()
	var gb := BoxShape3D.new()
	gb.size = Vector3(50, 1, 50)
	gs.shape = gb
	ground.add_child(gs)
	ground.position.y = -0.5
	root.add_child(ground)
	_player = CharacterBody3D.new()
	var ps := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	ps.shape = cap
	ps.position.y = 0.9
	_player.add_child(ps)
	_camera = Camera3D.new()
	_camera.position.y = 1.6
	_player.add_child(_camera)
	_carrier = ItemCarrier.new()
	_carrier.eye = _camera
	_player.add_child(_carrier)
	root.add_child(_player)
	_area = Area3D.new()
	var area_shape := CollisionShape3D.new()
	var area_box := BoxShape3D.new()
	area_box.size = Vector3(0.4, 0.4, 0.4)
	area_shape.shape = area_box
	_area.add_child(area_shape)
	_area.position = Vector3(0, 1.6, -2.5)
	root.add_child(_area)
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


func _free_port() -> int:
	return 30000 + randi() % 20000


func _look(pitch_degrees: float) -> void:
	_camera.rotation = Vector3(deg_to_rad(pitch_degrees), 0, 0)


func _forward() -> Vector3:
	return -_camera.global_transform.basis.z


func _action(verb: String, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = ItemKitSettings.action(verb)
	ev.pressed = pressed
	_carrier._unhandled_input(ev)
