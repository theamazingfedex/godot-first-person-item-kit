extends SceneTree
## The demo scene (addons/item_kit/demo/demo.tscn), headless: it loads, its
## three items come to rest on the floor, its player's ItemCarrier picks up
## the crate it looks at, the sign (a wall item) is refused on the floor but
## goes on the wall; with Impossible Portals in the project, the demo adds its
## two portals and the loose items are travelers.
## Negative control: looking away from the items picks nothing up.
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/demo_check.gd

var bad := 0
var _frame := 0
var _demo: Node3D
var _carrier: ItemCarrier


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _physics_process(_delta: float) -> bool:
	_frame += 1
	if _frame == 1:
		_demo = (load("res://addons/item_kit/demo/demo.tscn") as PackedScene).instantiate()
		root.add_child(_demo)
		_carrier = _demo.get_node(^"Player/ItemCarrier")
	elif _frame == 60:
		var kit: ItemKit = _demo.kit
		expect(kit.items.size() == 3, "three items")
		for item in kit.items:
			var speed := (item.body as RigidBody3D).linear_velocity.length()
			expect(item.state == ItemInstance.State.LOOSE and speed < 0.05 and item.body.global_position.y < 0.3,
				"%s rests on the floor (y %.3f, %.3f m/s)" % [item.id(), item.body.global_position.y, speed])
		if ItemPortalsBridge.available():
			expect(_demo.portals.size() == 2, "the portals were added")
			for item in kit.items:
				var travels := false
				for child in item.body.get_children():
					travels = travels or child.has_meta(ItemPortalsBridge.TRAVELER_META)
				expect(travels, "%s is a traveler" % item.id())
		# Look away: nothing.
		var camera := _demo.get_node(^"Player/Camera3D") as Camera3D
		camera.look_at(Vector3(0, 1.6, 10))
		expect(not _carrier.pick_up_aimed(), "negative control: looking away picks nothing up")
		# Look at the crate.
		var crate: ItemInstance = kit.items.filter(func(i: ItemInstance) -> bool: return i.id() == "crate")[0]
		var player := _demo.get_node(^"Player") as CharacterBody3D
		player.global_position = crate.body.global_position + Vector3(0, 0, 1.5)
		camera.look_at(crate.body.global_position + Vector3(0, 0.3, 0))
		expect(_carrier.pick_up_aimed() and _carrier.held == crate, "the carrier picks up the crate it looks at")
		var sign: ItemInstance = kit.items.filter(func(i: ItemInstance) -> bool: return i.id() == "sign")[0]
		var floor_hit := ItemRay.cast(kit, kit.root_space, Vector3(3, 2, 0), Vector3(3, -1, 0))
		expect(not kit.spot_for(sign, floor_hit, Vector3.FORWARD, Vector3.UP).valid, "the sign is refused on the floor")
		var wall_hit := ItemRay.cast(kit, kit.root_space, Vector3(1, 1.5, -3), Vector3(1, 1.5, -8))
		expect(kit.spot_for(sign, wall_hit, Vector3.FORWARD, Vector3.UP).valid, "and goes on the wall")
	elif _frame == 62:
		ItemVisualsDefault.clear_cache()
		print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
		_demo.queue_free()
		quit(1 if bad > 0 else 0)
		return true
	return false
