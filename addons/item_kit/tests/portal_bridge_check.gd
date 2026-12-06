extends SceneTree
## The Impossible Portals bridge.
## Without addons/impossible_portals in the project: the bridge stays off (no
## passage, loose bodies without a Traveler).
## With it (Godot 4.8+), using a pair of portals A (at the origin, facing +Z)
## and B (50 m along x, turned to face -Z), a mirror C and real physics:
## - a ray into A's opening carries on out of B and hits the wall in front of
##   B, with `through` and `distance` (E20's drop maps the same way);
## - loose items get a Traveler and a thrown one comes out of B;
## - one-sided A seen from behind passes nothing; two-sided it does;
## - a ray into the mirror comes back reflected (an improper map);
## - a ray with `areas` goes through A and hits an Area3D in front of B
##   (negative control: the default ray goes past it to the wall);
## - the bridge setting off leaves a new kit without the passage.
## With Impossible Portals' #85-#88 API (and its fallbacks with older copies):
## - the opening test (Portal.intersect_segment, exact) gives what the
##   replicated test gives, on 600 random segments; with the margin a segment
##   3 cm outside the drawn opening would cross (negative control: exact is
##   what's used);
## - a carrier whose hand is under its Traveler's graphics has it collect its
##   graphics again exactly once per pick-up and once per release (a throw is
##   one release, so is a mount), the held visual out of the hand first; negative control: a
##   hand outside the graphics never does;
## - a carrier straddling one-way portal D (to E, which leads nowhere, so its
##   proxy is in the world) doesn't hit itself: its gaze excludes its body,
##   stand-in and proxies (Traveler.query_rids) and reaches the wall in front
##   of E; negative control: excluding only its body's RID, the gaze hits its
##   own proxy at E; gaze(areas = true) goes through D and hits an Area3D
##   in front of E (negative control: the default gaze above, past it, hits
##   the wall);
## - a thrown item's ItemKit.body_space_state() is the portal physics space
##   while it straddles, matching Traveler.current_direct_space_state() at
##   every physics_space_changed, and the world's again after; negative
##   control: before the crossing it's the world's.
## Negative controls: a ray beside A's opening, or into A while it has no
## destination, or into an impassable mirror, stops on this side; the same
## throw beside the portal stays on this side.
##   EXTRA_ADDONS=<gothrough-godot>/addons/impossible_portals GODOT=<godot 4.8> tools/item_kit_check.sh

var bad := 0
var _frame := 0
var _kit: ItemKit
var _a: Node3D
var _b: Node3D
var _c: Node3D
var _crate: ItemDefinition
var _through_item: ItemInstance
var _beside_item: ItemInstance
var _api := false
var _carrier_body: CharacterBody3D
var _carrier: ItemCarrier
var _space_events := []
var _space_traveler: Node
var _wall_e: StaticBody3D
var _area_e: Area3D


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _physics_process(_delta: float) -> bool:
	_frame += 1
	if not ItemPortalsBridge.available():
		return _without_portals()
	match _frame:
		1:
			_setup()
		4:
			_check_rays()
			_check_opening_test()
			_check_refresh()
			_throw()
		5:
			_watch_space()
		14:
			_check_straddling_carrier()
		70:
			_check_space_events()
			_check_items()
			_finish()
			return true
	return false


func _without_portals() -> bool:
	if _frame == 1:
		_kit = ItemKit.new()
		root.add_child(_kit)
		_crate = _box_item()
		_box_body(Vector3(0, -0.5, 0), Vector3(20, 1, 20))
	elif _frame == 3:
		expect(_kit.passages.is_empty(), "no portals: no passage")
		var item := _kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)))
		expect(_traveler_of(item) == null, "no portals: no Traveler on loose bodies")
		expect(_kit.body_rids(item.body) == [item.body.get_rid()], "no portals: a body stands for itself in queries")
		expect(_kit.body_space_state(item.body) == item.body.get_world_3d().direct_space_state,
			"no portals: a body's space is its world's")
		print("Impossible Portals isn't in this project: checked that the bridge stays off")
		_finish()
		return true
	return false


func _setup() -> void:
	_box_body(Vector3(0, -0.5, 0), Vector3(300, 1, 300))  # floor
	_box_body(Vector3(0, 1, -2.05), Vector3(6, 4, 0.1))  # behind A (face at z = -2)
	_box_body(Vector3(50, 1, -4.05), Vector3(6, 4, 0.1))  # in front of B (face at z = -4)
	var portal_script: Script = load("res://addons/impossible_portals/portal.gd")
	_a = portal_script.new()
	_a.set(&"size", Vector3(2, 2, 0.5))
	root.add_child(_a)
	_b = portal_script.new()
	_b.set(&"size", Vector3(2, 2, 0.5))
	_b.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(50, 0, 0))
	root.add_child(_b)
	_a.set(&"destination", _b)
	_b.set(&"destination", _a)
	_c = portal_script.new()
	_c.set(&"size", Vector3(2, 2, 0.5))
	_c.position = Vector3(-30, 0, 0)
	root.add_child(_c)
	_c.set(&"destination", _c)
	_kit = ItemKit.new()
	root.add_child(_kit)
	_crate = _box_item()
	_api = _a.has_method(&"intersect_segment")
	print("Impossible Portals %s" % ("with the #85-#88 API" if _api else "without the #85-#88 API (fallbacks)"))
	# A one-way portal D -> E (E leads nowhere), and a carrier half through D:
	# its camera (the crossing point) still in front, its body behind the plane.
	_box_body(Vector3(0, 1, 37.95), Vector3(6, 4, 0.1))  # behind D (face at z = 38)
	_wall_e = _box_body(Vector3(50, 1, 35.95), Vector3(6, 4, 0.1))  # in front of E (face at z = 36)
	var d: Node3D = portal_script.new()
	d.set(&"size", Vector3(2, 2, 0.5))
	d.position = Vector3(0, 0, 40)
	root.add_child(d)
	var e: Node3D = portal_script.new()
	e.set(&"size", Vector3(2, 2, 0.5))
	e.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(50, 0, 40))
	root.add_child(e)
	d.set(&"destination", e)
	_area_e = _area(Vector3(50, 1.6, 38), Vector3(4, 2, 0.2))  # between E and its wall (face at z = 38.1)
	_carrier_body = CharacterBody3D.new()
	_carrier_body.position = Vector3(0.3, 0, 39.8)
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	shape.shape = cap
	shape.position.y = 0.9
	_carrier_body.add_child(shape)
	var graphics := Node3D.new()
	graphics.name = "Graphics"
	_carrier_body.add_child(graphics)
	var camera := Camera3D.new()
	camera.name = "Camera3D"
	camera.position = Vector3(0, 1.6, 0.3)
	graphics.add_child(camera)
	var traveler: Node = load("res://addons/impossible_portals/traveler.gd").new()
	traveler.set(&"graphics", graphics)
	traveler.set(&"crossing_point", camera)
	_carrier_body.add_child(traveler)
	_carrier = ItemCarrier.new()
	_carrier.eye = camera
	_carrier_body.add_child(_carrier)
	root.add_child(_carrier_body)


func _check_opening_test() -> void:
	seed(85)
	var same := 0
	var crossed := 0
	for i in 600:
		var portal: Node3D = [_a, _b, _c][i % 3]
		var local_from := Vector3(randf_range(-1.6, 1.6), randf_range(-0.6, 2.6), randf_range(-2, 2))
		var local_to := Vector3(randf_range(-1.6, 1.6), randf_range(-0.6, 2.6), randf_range(-2, 2))
		var from := portal.global_transform * local_from
		var to := portal.global_transform * local_to
		ItemPortalPassage.use_opening_test = true
		var t1 := ItemPortalPassage.opening_t(portal, from, to)
		ItemPortalPassage.use_opening_test = false
		var t2 := ItemPortalPassage.opening_t(portal, from, to)
		if (t1 < 0.0 and t2 < 0.0) or absf(t1 - t2) < 1e-4:
			same += 1
		if t1 >= 0.0:
			crossed += 1
	ItemPortalPassage.use_opening_test = true
	expect(same >= 597 and crossed > 50, "the opening test agrees with the fallback (%d/600 same, %d cross)" % [same, crossed])
	if _api:
		var edge_from := _a.global_transform * Vector3(1.03, 1, 1)
		var edge_to := _a.global_transform * Vector3(1.03, 1, -1)
		expect(not (_a.call(&"intersect_segment", edge_from, edge_to) as Dictionary).is_empty()
			and ItemPortalPassage.opening_t(_a, edge_from, edge_to) < 0.0,
			"negative control: 3 cm outside the opening crosses only with the margin, and the exact test is used")


func _check_refresh() -> void:
	ItemPortalsBridge.refresh_count = 0
	var hand := Node3D.new()
	_carrier.eye.add_child(hand)
	var item := _kit.spawn_held(_crate, hand)
	expect(ItemPortalsBridge.refresh_count == 1, "refreshed once on pick-up (%d)" % ItemPortalsBridge.refresh_count)
	_kit.throw(item, Transform3D(Basis.IDENTITY, Vector3(-20, 1, -20)), Vector3(0, 0, 1))
	expect(ItemPortalsBridge.refresh_count == 2 and hand.get_child_count() == 0,
		"once more on a throw, with the held visual out of the hand (%d)" % ItemPortalsBridge.refresh_count)
	_kit.pick_up(item, hand)
	var floor_hit := {position = Vector3(-20, 0, -20), normal = Vector3.UP, space = _kit.root_space}
	_kit.place(item, _kit.spot_for(item, floor_hit, Vector3.FORWARD, Vector3.UP))
	expect(ItemPortalsBridge.refresh_count == 4, "and once each on picking up and placing (%d)" % ItemPortalsBridge.refresh_count)
	_kit.pick_up(item, hand)
	_kit.mount(item)
	expect(ItemPortalsBridge.refresh_count == 6 and hand.get_child_count() == 0,
		"and once each on picking up and mounting (%d)" % ItemPortalsBridge.refresh_count)
	var other_hand := Node3D.new()
	_carrier_body.add_child(other_hand)
	var other := _kit.spawn_held(_crate, other_hand)
	_kit.drop(other, Transform3D(Basis.IDENTITY, Vector3(-22, 1, -20)))
	expect(ItemPortalsBridge.refresh_count == 6, "negative control: a hand outside the graphics doesn't refresh")


func _watch_space() -> void:
	_space_traveler = _traveler_of(_through_item)
	var world_state := _through_item.body.get_world_3d().direct_space_state
	expect(_kit.body_space_state(_through_item.body) == world_state, "negative control: before crossing, the world's space")
	if _space_traveler.has_signal(&"physics_space_changed"):
		_space_traveler.connect(&"physics_space_changed", func(space: RID) -> void:
			var state := _kit.body_space_state(_through_item.body)
			_space_events.append([space, state == _space_traveler.call(&"current_direct_space_state"),
				state != world_state]))


func _check_straddling_carrier() -> void:
	var camera := _carrier.eye
	var eye := camera.global_position
	var rids := _kit.body_rids(_carrier_body)
	var gazed := _carrier.gaze(10.0)
	var own_only: Array[RID] = [_carrier_body.get_rid()]
	var control := ItemRay.cast(_kit, _kit.root_space, eye, eye - camera.global_basis.z * 10.0, own_only)
	if _api:
		expect(rids.size() >= 2 and rids[0] == _carrier_body.get_rid(), "the carrier's query RIDs (%d)" % rids.size())
		expect(not gazed.is_empty() and gazed.collider == _wall_e,
			"a straddling carrier's gaze doesn't hit itself, it reaches the wall past E (%s)" % str(gazed.get("collider")))
		expect(not control.is_empty() and control.collider == _carrier_body,
			"negative control: excluding only its body, it hits its own proxy")
		var gazed_area := _carrier.gaze(10.0, true)
		expect(not gazed_area.is_empty() and gazed_area.collider == _area_e
			and absf((gazed_area.position as Vector3).z - 38.1) < 0.02
			and not (gazed_area.through as Transform3D).is_equal_approx(Transform3D.IDENTITY),
			"gaze(areas = true) goes through D to the Area3D in front of E (%s)" % str(gazed_area.get("collider")))
	else:
		expect(rids == own_only, "older Impossible Portals: the body's own RID")


func _check_space_events() -> void:
	var world_state := _through_item.body.get_world_3d().direct_space_state
	if _space_traveler.has_signal(&"physics_space_changed"):
		var all_match := _space_events.all(func(e: Array) -> bool: return e[1])
		var any_portal := _space_events.any(func(e: Array) -> bool: return e[2])
		expect(_space_events.size() >= 2 and all_match and any_portal,
			"queries switch space at each physics_space_changed (%d events)" % _space_events.size())
	expect(_kit.body_space_state(_through_item.body) == world_state, "after the crossing, the world's space again")


func _check_rays() -> void:
	var space := _kit.root_space
	expect(_kit.passages.size() == 1 and _kit.passages[0] is ItemPortalPassage, "the bridge added its passage")
	var hit := ItemRay.cast(_kit, space, Vector3(0, 1, 5), Vector3(0, 1, -10))
	expect(not hit.is_empty() and (hit.position as Vector3).distance_to(Vector3(50, 1, -4)) < 0.02,
		"through A, out of B, to the wall in front of B (%s)" % str(hit.get("position")))
	expect(not hit.is_empty() and absf(float(hit.distance) - 9.0) < 0.02, "distance through the portal")
	var map := ItemPortalPassage.through_map(_a)
	expect(not hit.is_empty() and (hit.through as Transform3D).is_equal_approx(map), "through is A's map")
	var area_b := _area(Vector3(50, 1, -3), Vector3(4, 2, 0.2))  # in front of B's wall (face at z = -2.9)
	var past_area := ItemRay.cast(_kit, space, Vector3(0, 1, 5), Vector3(0, 1, -10))
	expect(not past_area.is_empty() and past_area.collider != area_b and absf(past_area.position.z + 4.0) < 0.02,
		"negative control: by default the ray goes past an Area3D beyond B")
	var area_hit := ItemRay.cast(_kit, space, Vector3(0, 1, 5), Vector3(0, 1, -10), [], -1, true)
	expect(not area_hit.is_empty() and area_hit.collider == area_b and absf(area_hit.position.z + 2.9) < 0.02
		and (area_hit.through as Transform3D).is_equal_approx(map),
		"with areas, through A to the Area3D in front of B (%s)" % str(area_hit.get("position")))
	area_b.free()
	var beside := ItemRay.cast(_kit, space, Vector3(2.5, 1, 5), Vector3(2.5, 1, -10))
	expect(not beside.is_empty() and absf(beside.position.z + 2.0) < 0.02, "negative control: beside A, the wall behind it")
	_a.set(&"destination", null)
	var inactive := ItemRay.cast(_kit, space, Vector3(0, 1, 5), Vector3(0, 1, -10))
	expect(not inactive.is_empty() and absf(inactive.position.z + 2.0) < 0.02, "negative control: inactive A passes nothing")
	_a.set(&"destination", _b)
	var back := ItemRay.trace(_kit, space, Vector3(0, 1, -1), Vector3(0, 1, 5))
	expect((back.through as Transform3D).is_equal_approx(Transform3D.IDENTITY), "one-sided A from behind passes nothing")
	_a.set(&"backface_enabled", true)
	_b.set(&"backface_enabled", true)
	var back2 := ItemRay.trace(_kit, space, Vector3(0, 1, -1), Vector3(0, 1, 5))
	expect(not (back2.through as Transform3D).is_equal_approx(Transform3D.IDENTITY), "two-sided A from behind goes through")
	_a.set(&"backface_enabled", false)
	_b.set(&"backface_enabled", false)
	var mirror := ItemRay.trace(_kit, space, Vector3(-30, 1, 5), Vector3(-30, 1, -5))
	expect((mirror.end as Vector3).distance_to(Vector3(-30, 1, 5)) < 0.01
		and (mirror.through as Transform3D).basis.determinant() < 0.0, "a mirror reflects the ray")
	_c.set(&"impassable", true)
	var solid := ItemRay.trace(_kit, space, Vector3(-30, 1, 5), Vector3(-30, 1, -5))
	expect((solid.through as Transform3D).is_equal_approx(Transform3D.IDENTITY), "negative control: impassable mirror")
	_c.set(&"impassable", false)
	# The setting off: a new kit gets no passage.
	ProjectSettings.set_setting("item_kit/bridges/impossible_portals", false)
	var off := ItemKit.new()
	root.add_child(off)
	expect(off.passages.is_empty(), "bridge setting off: no passage")
	off.queue_free()
	ProjectSettings.set_setting("item_kit/bridges/impossible_portals", null)


func _throw() -> void:
	_through_item = _kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(0, 1, 3)))
	_kit.throw(_through_item, Transform3D(Basis.IDENTITY, Vector3(0, 1, 3)), Vector3(0, 2, -8))
	_beside_item = _kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(8, 1, 3)))
	_kit.throw(_beside_item, Transform3D(Basis.IDENTITY, Vector3(8, 1, 3)), Vector3(0, 2, -8))


func _check_items() -> void:
	expect(_traveler_of(_through_item) != null, "a loose item has a Traveler")
	var p := _through_item.body.global_position
	expect(p.x > 45.0, "the thrown item came out of B (%s)" % p)
	var q := _beside_item.body.global_position
	expect(q.x < 10.0, "negative control: thrown beside the portal it stays (%s)" % q)


func _finish() -> void:
	ItemVisualsDefault.clear_cache()
	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	for n in root.get_children():
		n.queue_free()
	quit(1 if bad > 0 else 0)


func _traveler_of(item: ItemInstance) -> Node:
	for child in item.body.get_children():
		if child.has_meta(ItemPortalsBridge.TRAVELER_META):
			return child
	return null


func _area(center: Vector3, size: Vector3) -> Area3D:
	var area := Area3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	area.add_child(shape)
	area.position = center
	root.add_child(area)
	return area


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


func _box_item() -> ItemDefinition:
	var model := Node3D.new()
	var body := StaticBody3D.new()
	model.add_child(body)
	body.owner = model
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.4, 0.4, 0.4)
	shape.shape = box
	shape.position.y = 0.2
	body.add_child(shape)
	shape.owner = model
	var packed := PackedScene.new()
	packed.pack(model)
	model.free()
	var def := ItemDefinition.new()
	def.display_name = "crate"
	def.id_override = &"crate"
	def.mass = 4.0
	def.scene = packed
	return def
