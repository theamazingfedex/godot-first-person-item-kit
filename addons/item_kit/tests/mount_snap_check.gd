extends SceneTree
## Mount points and snapping in the placement flow (issue #22), headless,
## with real physics and an ItemCarrier driven by its input actions. A
## "truck" (a RigidBody3D, no gravity, rolled 20°) moves and turns all
## along; an ItemMountHost on it has two hubs (ItemMountPoints on the bed
## that take items tagged wheel*, prefix match) and a roof mount up in the
## air (no collision anywhere near it, takes anything).
## - No mount host yet: a wheel aimed at a hub gets the plain surface spot
##   (no snap) and snap_spot_for() answers {}.
## - The host registers itself when it enters the tree (and unregisters when
##   it leaves). In placement mode near a hub, the wheel's ghost snaps onto
##   it (spot.snap = the hub, spot.host = the host, local_transform = the hub
##   in the truck's frame, a good ghost, "Click to mount" prompt); a click
##   places it through the host: MOUNTED, ItemInstance.host = the host, the
##   hub occupied, drawn under the hub, so it rides the moving truck, with a
##   body the gaze finds (item_from_hit names it).
## - The occupied hub gives the next wheel a red ghost with the reason; a
##   crate at the free hub gets a red ghost ("doesn't go here"); a click
##   places nothing.
## - The roof mount: the placement ray hits nothing (no spot without
##   snapping), yet the crate snaps onto it and mounts there.
## - A project rule refuses a snapped spot; the setting
##   item_kit/placement/snap_enabled off, and the carrier's snap_enabled off,
##   each give the surface spot again (the host refuses it: "Put it on a mount
##   point").
## - Removal mode: holding primary on the mounted wheel takes it back into
##   the hand (host's can_remove / remove_item): the hub is free again, its
##   nodes gone; the wheel snaps and mounts on it again.
## - ItemMountHost.mount_item() from code; tag rules of ItemMountPoint
##   (exact, prefix, rejected).
## Negative controls: every refusal leaves the item in the hand; no snap
## without a host, with snapping off, or once the host left the tree.
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/mount_snap_check.gd

const State = ItemInstance.State
const ROLL := deg_to_rad(20.0)
const HOLD_FRAMES := 50 # > 0.75 s at 60 steps/s

var bad := 0
var _kit: ItemKit
var _carrier: ItemCarrier
var _player: Node3D
var _camera: Camera3D
var _truck: RigidBody3D
var _ground: StaticBody3D
var _host: ItemMountHost
var _hub: ItemMountPoint
var _hub2: ItemMountPoint
var _roof: ItemMountPoint
var _wheel_def: ItemDefinition
var _crate_def: ItemDefinition
var _wheel: ItemInstance
var _wheel2: ItemInstance
var _crate: ItemInstance
var _placed := []
var _rule_says_no := false
var _aim: Node3D
var _aim_offset := Vector3(0, 1.5, 1.0)
var _world_at_place: Vector3
var _steps: Array[Callable] = []
var _step := 0
var _wait := 0


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _initialize() -> void:
	_steps = [_setup, _start, _no_host, _add_host, _snapped, _placed_wheel, _rides, _occupied, _incompatible,
		_roof_aim, _roof_snapped, _rule, _setting_off, _carrier_off, _removal_start, _removal_hold,
		_removed, _remount, _api, _host_leaves, _finish]


func _physics_process(_delta: float) -> bool:
	_follow_aim()
	if _wait > 0:
		_wait -= 1
		return false
	if _step >= _steps.size():
		return true
	var step := _steps[_step]
	_step += 1
	var w: Variant = step.call()
	_wait = int(w) if w is int else 2
	return _step >= _steps.size() and _wait == 0


# Keeps the camera on the aimed-at point at a fixed world offset, as the
# truck moves.
func _follow_aim() -> void:
	if _aim == null or not is_instance_valid(_truck):
		return
	# Points not in the tree yet (the host isn't on the truck): where they will be.
	var target := _aim.global_position if _aim.is_inside_tree() else _truck.global_transform * _aim.position
	_camera.global_position = target + _aim_offset
	_camera.look_at(target, Vector3.UP if absf(_aim_offset.normalized().y) < 0.99 else Vector3.FORWARD)


func _start() -> Variant:
	_kit = _carrier.kit
	expect(_kit != null and _kit.is_inside_tree(), "an ItemKit was made")
	_kit.item_placed.connect(func(i: ItemInstance) -> void: _placed.append(i))
	_kit.add_rule(func(_ctx: Dictionary) -> String: return "rule says no" if _rule_says_no else "")
	_wheel = _kit.spawn(_wheel_def, Transform3D(Basis.IDENTITY, Vector3(8, -4, 8)))
	_wheel2 = _kit.spawn(_wheel_def, Transform3D(Basis.IDENTITY, Vector3(9, -4, 8)))
	_crate = _kit.spawn(_crate_def, Transform3D(Basis.IDENTITY, Vector3(10, -4, 8)))
	_carrier.take(_wheel)
	_carrier.set_placing(true)
	_aim = _hub
	return 3


func _no_host() -> Variant:
	var spot := _carrier.placement_spot()
	expect(not spot.is_empty() and spot.get("snap") == null and spot.get("host") == null,
		"no mount host: the plain surface spot, no snap")
	expect(spot.valid and _carrier.prompt.begins_with("Click to place"), "no host: unchanged prompt (%s)" % _carrier.prompt)
	expect(_kit.snap_spot_for(_wheel, _hit_now()).is_empty(), "negative control: no host, no snap")
	_truck.add_child(_host)
	return 3


func _add_host() -> Variant:
	expect(_kit.placement_hosts() == [_host], "the mount host registered itself")
	expect(_host.placement_body() == _truck and _host.mount_points() == ([_hub, _hub2, _roof] as Array[ItemMountPoint]),
		"its body is its parent, its points those under it")
	return 1


func _snapped() -> Variant:
	var spot := _carrier.placement_spot()
	expect(not spot.is_empty() and spot.get("snap") == _hub and spot.get("host") == _host,
		"the wheel snaps onto the hub (snap %s)" % spot.get("snap"))
	expect(spot.valid and spot.reason == "", "a valid snap (%s)" % spot.get("reason"))
	var lt: Transform3D = spot.get("local_transform", Transform3D())
	expect(lt.is_equal_approx(_truck.global_transform.affine_inverse() * _hub.snap_transform()),
		"local_transform is the hub in the truck's frame")
	expect(spot.hit.has("collider") and spot.hit.collider == _truck and spot.hit.has("ray_from"),
		"the spot keeps the hit (with ray_from)")
	expect(_carrier.prompt == "Click to mount the wheel here", "the mount prompt (%s)" % _carrier.prompt)
	var ghost := _kit.owned_ghost(_player)
	expect(ghost != null and ghost.get_meta(&"item_kit_ghost")[1] == true, "a good ghost")
	expect(ghost != null and ghost.get_parent() == _truck, "the ghost rides the host body")
	expect(ghost != null and ghost.global_transform.is_equal_approx(_hub.snap_transform()),
		"the snapped ghost (ItemMountHost: the default ghost) is locked on the hub of the moving truck")
	# Worked out now, on the moving truck: exactly on the hub.
	var now := _kit.spot_for(_wheel, _hit_now(), -_camera.global_basis.z, _camera.global_basis.y)
	expect(now.get("snap") == _hub and (now.transform as Transform3D).is_equal_approx(_hub.snap_transform()),
		"the snapped spot is the hub's transform on the moving truck")
	_action("primary")
	expect(_wheel.state == State.MOUNTED and _wheel.host == _host, "a click mounts it through the host")
	expect(_carrier.held == null and not _carrier.placing, "the hand lets go")
	expect(_placed == [_wheel], "item_placed fired")
	expect(_hub.occupant == _wheel and _hub.is_occupied(), "the hub is occupied")
	expect(_host.mounted_items() == ([_wheel] as Array[ItemInstance]), "the host lists it")
	_world_at_place = _hub.global_position
	return 2


func _placed_wheel() -> Variant:
	expect(_kit.owned_ghost(_player) == null, "no ghost left")
	var visual := _hub.get_child(0) as Node3D if _hub.get_child_count() > 0 else null
	expect(_hub.get_child_count() == 2 and visual != null, "visual and body built under the hub")
	return 40


func _rides() -> Variant:
	expect(_hub.global_position.distance_to(_world_at_place) > 0.2,
		"the truck moved the hub (%s m)" % _hub.global_position.distance_to(_world_at_place))
	var visual := _hub.get_child(0) as Node3D
	expect(visual.global_transform.is_equal_approx(_hub.snap_transform()), "the wheel rides the moving truck")
	var hit := _hit_now()
	expect(_kit.item_from_hit(hit) == _wheel, "the gaze finds the mounted wheel on the moving truck")
	expect(_kit.placement_host_for(hit) == _host, "a hit on it names its host")
	_carrier.take(_wheel2)
	_carrier.set_placing(true)
	return 3


func _occupied() -> Variant:
	var spot := _carrier.placement_spot()
	expect(spot.get("snap") == _hub and not spot.valid and spot.reason == "The wheel is already here",
		"the occupied hub refuses (%s)" % spot.get("reason"))
	expect(_carrier.prompt == "The wheel is already here", "its reason is the prompt")
	var ghost := _kit.owned_ghost(_player)
	expect(ghost != null and ghost.get_meta(&"item_kit_ghost")[1] == false, "a red ghost")
	_action("primary")
	expect(_carrier.held == _wheel2 and _wheel2.state == State.HELD, "negative control: nothing placed")
	_stash()
	_carrier.take(_crate)
	_carrier.set_placing(true)
	_aim = _hub2
	return 3


func _incompatible() -> Variant:
	var spot := _carrier.placement_spot()
	expect(spot.get("snap") == _hub2 and not spot.valid and spot.reason == "The crate doesn't go here",
		"a crate at a wheel hub: refused (%s)" % spot.get("reason"))
	var ghost := _kit.owned_ghost(_player)
	expect(ghost != null and ghost.get_meta(&"item_kit_ghost")[1] == false, "a red ghost")
	_action("primary")
	expect(_carrier.held == _crate and _hub2.occupant == null, "negative control: nothing placed")
	_aim = _roof
	_aim_offset = Vector3(0, -0.4, 1.5)
	return 3


func _roof_aim() -> Variant:
	var e := _camera.global_transform
	var hit := ItemRay.cast(_kit, _kit.root_space, e.origin, e.origin - e.basis.z * _carrier.place_distance)
	expect(hit.is_empty(), "negative control: the ray at the roof mount hits nothing")
	var spot := _carrier.placement_spot()
	expect(spot.get("snap") == _roof and spot.valid, "yet the crate snaps onto the empty roof mount (%s)"
		% spot.get("reason"))
	return 1


func _roof_snapped() -> Variant:
	_action("primary")
	expect(_crate.state == State.MOUNTED and _crate.host == _host and _roof.occupant == _crate,
		"the crate is mounted on the roof")
	_carrier.take(_wheel2)
	_carrier.set_placing(true)
	_aim = _hub2
	_aim_offset = Vector3(0, 1.5, 1.0)
	_rule_says_no = true
	return 3


func _rule() -> Variant:
	var spot := _carrier.placement_spot()
	expect(spot.get("snap") == _hub2 and not spot.valid and spot.reason == "rule says no",
		"a rule refuses a snapped spot (%s)" % spot.get("reason"))
	_rule_says_no = false
	ProjectSettings.set_setting("item_kit/placement/snap_enabled", false)
	return 3


func _setting_off() -> Variant:
	var spot := _carrier.placement_spot()
	expect(spot.get("snap") == null and spot.get("host") == _host and spot.reason == "Put it on a mount point",
		"snapping off by setting: the surface spot, refused by the host (%s)" % spot.get("reason"))
	ProjectSettings.set_setting("item_kit/placement/snap_enabled", true)
	_carrier.snap_enabled = false
	return 3


func _carrier_off() -> Variant:
	var spot := _carrier.placement_spot()
	expect(spot.get("snap") == null and not spot.valid, "snapping off on the carrier: no snap")
	_action("primary")
	expect(_carrier.held == _wheel2, "negative control: nothing placed")
	_carrier.snap_enabled = true
	_stash()
	_aim = _hub
	return 3


func _removal_start() -> Variant:
	_carrier.set_removing(true)
	expect(_carrier.removing, "removal mode on")
	expect(_kit.removal_refusal(_wheel) == "", "the host lets the wheel come off")
	_press("primary", true)
	return 1


func _removal_hold() -> Variant:
	expect(_carrier.removal_target() == _wheel, "holding on the mounted wheel")
	return HOLD_FRAMES


func _removed() -> Variant:
	_press("primary", false)
	expect(_carrier.held == _wheel and _wheel.state == State.HELD and _wheel.host == null,
		"removal took the wheel into the hand")
	expect(_hub.occupant == null and not _hub.is_occupied(), "the hub is free again")
	expect(_wheel not in _host.mounted_items(), "the host let go of it")
	_carrier.set_placing(true)
	return 3


func _remount() -> Variant:
	expect(_hub.get_children().all(func(n: Node) -> bool: return n.is_queued_for_deletion()) \
		or _hub.get_child_count() == 0, "its nodes are gone")
	var spot := _carrier.placement_spot()
	expect(spot.get("snap") == _hub and spot.valid, "the free hub takes the wheel again (%s)" % spot.get("reason"))
	_action("primary")
	expect(_wheel.state == State.MOUNTED and _hub.occupant == _wheel, "mounted again")
	return 2


func _api() -> Variant:
	# A refused snap doesn't take over a valid surface spot: aiming at the
	# ground past the truck, the line of sight passing a hub that refuses.
	var crate := ItemInstance.new(_crate_def)
	for case in [[_wheel2, _hub, "occupied"], [crate, _hub2, "wrong tag"]]:
		var item: ItemInstance = case[0]
		var hub: ItemMountPoint = case[1]
		var ground_hit := {position = Vector3(20, -4.5, 20), normal = Vector3.UP, collider = _ground,
			space = _kit.root_space, ray_from = hub.global_position + Vector3(0, 0.1, 0)}
		var refused := _kit.snap_spot_for(item, ground_hit)
		expect(refused.get("snap") == hub and not refused.valid, "the hub refuses (%s): %s" % [case[2], refused.get("reason")])
		var spot := _kit.spot_for(item, ground_hit, Vector3.FORWARD, Vector3.UP)
		expect(spot.valid and spot.get("snap") == null, "%s hub near the line of sight: the ground spot wins (%s)"
			% [case[2], spot.get("reason")])
	# A point behind a surface that isn't the host's (a wall between) isn't
	# snapped to; on the host's own body it is.
	var up := _truck.global_basis.y
	var wall_hit := {position = _hub2.global_position + up * 0.1, normal = up, collider = _ground,
		space = _kit.root_space, ray_from = _hub2.global_position + up * 1.1}
	expect(_kit.snap_spot_for(_wheel2, wall_hit).get("snap") != _hub2, "a hub behind a wall doesn't capture the ghost")
	wall_hit.collider = _truck
	expect(_kit.snap_spot_for(_wheel2, wall_hit).get("snap") == _hub2,
		"negative control: the same hub just under the host's own surface snaps")
	_check_ghost_visual()
	# Aimed at the truck itself, the refused snap still explains why.
	var truck_hit := {position = _hub2.global_position + _truck.global_basis.y * 0.001, normal = _truck.global_basis.y,
		collider = _truck, space = _kit.root_space, ray_from = _hub2.global_position + _truck.global_basis.y}
	var on_truck := _kit.spot_for(crate, truck_hit, Vector3.FORWARD, Vector3.UP)
	expect(on_truck.get("snap") == _hub2 and on_truck.reason == "The crate doesn't go here",
		"negative control: on the host's body the refused snap is shown (%s)" % on_truck.get("reason"))
	# mount_item() from code.
	var w := _kit.spawn_mounted(_wheel_def)
	expect(not _host.mount_item(w, _hub), "negative control: mount_item() on a taken hub refuses")
	expect(_host.mount_item(w, _hub2) and w.host == _host and _hub2.occupant == w, "mount_item() mounts it")
	var stray := ItemMountPoint.new()
	expect(not _host.mount_item(_wheel2, stray), "negative control: not its point")
	stray.free()
	# Tag rules.
	var p := ItemMountPoint.new()
	p.accepted_tags = [&"wheel"]
	var probe := ItemInstance.new(_wheel_def)
	expect(p.refusal(probe) != "", "exact match: wheel_small isn't wheel")
	p.tag_match = ItemMountPoint.TagMatch.PREFIX
	expect(p.refusal(probe) == "", "prefix match: wheel takes wheel_small")
	p.rejected_tags = [&"wheel_s"]
	expect(p.refusal(probe) == "The wheel doesn't go here", "a rejected prefix refuses")
	p.accepted_tags = []
	p.rejected_tags = []
	expect(p.refusal(ItemInstance.new(_crate_def)) == "", "no tags: takes anything")
	p.free()
	# Kit-level: no snap for a hit with snap_off.
	var hit := _hit_now()
	expect(not _kit.snap_spot_for(_wheel2, hit).is_empty(), "a hit near a hub snaps")
	hit.snap_off = true
	expect(_kit.snap_spot_for(_wheel2, hit).is_empty(), "negative control: snap_off")
	return 1


# A mount host with a ghost_visual() of its own (#23): the ghost goes
# through it and is rebuilt when the snap target changes.
func _check_ghost_visual() -> void:
	var gh := _GhostHost.new()
	var owner := Node3D.new()
	root.add_child(owner)
	var spot := {transform = Transform3D.IDENTITY, valid = true, space = _kit.root_space, host = gh, snap = _hub}
	_kit.show_spot_ghost(owner, _wheel2, spot)
	var first := _kit.owned_ghost(owner)
	expect(gh.calls == [_hub], "ghost_visual() drew the snapped ghost (%s)" % [gh.calls])
	_kit.show_spot_ghost(owner, _wheel2, spot)
	expect(gh.calls.size() == 1 and _kit.owned_ghost(owner) == first, "negative control: same snap, no rebuild")
	spot.snap = _hub2
	_kit.show_spot_ghost(owner, _wheel2, spot)
	expect(gh.calls == [_hub, _hub2] and _kit.owned_ghost(owner) != first, "another snap target: rebuilt")
	_kit.hide_owned_ghost(owner)
	owner.queue_free()
	gh.free()


func _host_leaves() -> Variant:
	_truck.remove_child(_host)
	expect(_kit.placement_hosts().is_empty(), "the host unregistered when it left the tree")
	expect(_kit.snap_spot_for(_wheel2, _hit_now()).is_empty(), "negative control: no snap once it left")
	_truck.add_child(_host)
	expect(_kit.placement_hosts() == [_host], "registered again when it came back")
	return 1


func _finish() -> Variant:
	ItemVisualsDefault.clear_cache()
	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	_aim = null
	for n in root.get_children():
		n.queue_free()
	quit(1 if bad > 0 else 0)
	return 1000


# The ray the carrier's placement would cast now, with ray_from.
func _hit_now() -> Dictionary:
	var e := _camera.global_transform
	var hit := ItemRay.cast(_kit, _kit.root_space, e.origin, e.origin - e.basis.z * _carrier.place_distance)
	if not hit.is_empty():
		hit.ray_from = e.origin
	return hit


# Lets go of what's held, far from the truck.
func _stash() -> void:
	var item := _carrier.held
	_carrier.set_placing(false)
	_carrier.held = null
	_kit.drop(item, Transform3D(Basis.IDENTITY, Vector3(12, -4, 12)))


func _action(verb: String) -> void:
	_press(verb, true)
	_press(verb, false)


func _press(verb: String, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = ItemKitSettings.action(verb)
	ev.pressed = pressed
	_carrier._unhandled_input(ev)


func _setup() -> Variant:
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
	# The mount host and its points (added to the truck later).
	_host = ItemMountHost.new()
	_hub = _point(Vector3(1.5, 0, 1.0), [&"wheel"])
	_hub2 = _point(Vector3(-1.5, 0, 1.0), [&"wheel"])
	_roof = _point(Vector3(0, 1.6, -1.5), [])
	_roof.snap_radius = 0.3
	# The player: a plain node with a camera.
	_player = Node3D.new()
	_camera = Camera3D.new()
	_player.add_child(_camera)
	_carrier = ItemCarrier.new()
	_carrier.eye = _camera
	_player.add_child(_carrier)
	root.add_child(_player)
	_wheel_def = _def("wheel", [&"wheel_small"])
	_crate_def = _def("crate", [&"crate"])
	return 2


func _point(at: Vector3, tags: Array[StringName]) -> ItemMountPoint:
	var p := ItemMountPoint.new()
	p.position = at
	p.accepted_tags = tags
	p.tag_match = ItemMountPoint.TagMatch.PREFIX
	p.snap_radius = 0.4
	_host.add_child(p)
	return p


func _def(display: String, tags: Array[StringName]) -> ItemDefinition:
	var def := ItemDefinition.new()
	def.display_name = display
	def.id_override = StringName(display)
	def.tags = tags
	def.mass = 5.0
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
	def.scene = packed
	return def


func _add_box(body: Node3D, at: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.position = at
	body.add_child(cs)


class _GhostHost extends ItemMountHost:
	var calls := []

	func ghost_visual(_item: ItemInstance, spot: Dictionary) -> Node3D:
		calls.append(spot.get("snap"))
		return Node3D.new()
