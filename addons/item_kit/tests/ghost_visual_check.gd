extends SceneTree
## A placement host's own ghost (ghost_visual(item, spot), #23), headless,
## with real physics. A "rack" (a StaticBody3D rolled 20°) is a placement
## host; the kit is a subclass that counts show_owned_ghost() calls.
## - No hook: show_spot_ghost() is show_owned_ghost() (it calls it, so an
##   override still sees it): the item's own model, on the host's body.
## - A host returning a node: the ghost is that node (under the kit's
##   container, at the spot), tinted GHOST / GHOST_BAD, inert (bodies and
##   areas stripped, joints gone, CSG not colliding, processing off; a ray
##   through it hits nothing), owned and freed by the kit.
## - Cached per [item, valid, space, host, snap]: the hook is asked again only
##   when one changes; a missing snap is null.
## - Owned ghost rules hold: host body > owner > visual_parent.
## - A null answer, a node that has a parent, or a non-Node3D: the default.
## - show_owned_ghost() with a hooked host uses the hook too (minimal spot).
## - The carrier shows the host's ghost through show_spot_ghost().
## Negative controls: a plain host and a null-answering host give the item's
## own model; the same node outside the kit is hit by the ray; an unchanged
## key doesn't ask the hook again; old-signature overrides compile.
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/ghost_visual_check.gd

const ROLL := deg_to_rad(20.0)
# The layer the host's node collides on (nothing else is there).
const FORM_LAYER := 1 << 9

var bad := 0
var _frame := 0
var _kit: _CountingKit
var _rack: StaticBody3D
var _rack2: StaticBody3D
var _crate: ItemDefinition
var _a: ItemInstance
var _rider: Node3D
var _hook: _HookHost
var _hook2: _HookHost
var _plain: _PlainHost
var _null_hook: _NullHost
var _spot: Dictionary
var _spot2: Dictionary
var _control: Node3D
var _inert_at: Transform3D
var _player: Node3D
var _carrier: ItemCarrier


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
			_a = _kit.spawn_held(_crate, _rider)
			_hook = _HookHost.new(_rack)
			_hook2 = _HookHost.new(_rack2)
			_plain = _PlainHost.new(_rack)
			_null_hook = _NullHost.new(_rack)
			_spot = _spot_on(_rack, _hook)
			_spot2 = _spot_on(_rack2, _hook2)
			expect(_spot.get("host") == _hook and _spot2.get("host") == _hook2, "spots on the racks name their hosts")
			_check_no_hook()
			_check_hook()
			_check_cache()
			_check_rules()
			_check_fallbacks()
			_check_old_signatures()
			# Left up a few physics steps, for the ray.
			_kit.show_spot_ghost(_rider, _a, _spot)
		6:
			_check_inert_ray()
			_start_carrier()
		9:
			_check_carrier()
			_finish()
			return true
	return false


func _spot_on(body: Node3D, host: Object) -> Dictionary:
	for h in _kit.placement_hosts():
		_kit.remove_placement_host(h)
	_kit.add_placement_host(host)
	var at := body.global_transform * Vector3(0.4, 0, 0.6)
	var up := body.global_basis.y
	var hit := ItemRay.cast(_kit, _kit.root_space, at + up * 2.0, at - up)
	var spot := _kit.spot_for(_a, hit, Vector3.FORWARD, Vector3.UP)
	_kit.remove_placement_host(host)
	return spot


func _with_host(spot: Dictionary, host: Object) -> Dictionary:
	var s := spot.duplicate()
	s.host = host
	return s


func _form(ghost: Node) -> Node:
	return ghost.find_child("AttachedForm", true, false) if ghost != null else null


func _is_default(ghost: Node) -> bool:
	return ghost != null and _form(ghost) == null and ghost.get_child_count() > 0 \
		and ghost.get_child(0).has_meta("member")


func _check_no_hook() -> void:
	var calls := _kit.owned_calls
	_kit.show_spot_ghost(_rider, _a, _with_host(_spot, _plain))
	var g := _kit.owned_ghost(_rider)
	expect(_kit.owned_calls == calls + 1, "no hook: show_spot_ghost() goes through show_owned_ghost()")
	expect(_is_default(g), "no hook: the item's own model")
	expect(g != null and g.get_parent() == _rack and g.transform.is_equal_approx(_spot.local_transform),
		"no hook: on the host's body at spot.local_transform, as before")
	expect(g != null and g.get_meta(&"item_kit_ghost") == [_a, true, _kit.root_space],
		"no hook: the cache key is as before")
	_kit.show_spot_ghost(_rider, _a, _with_host(_spot, null))
	expect(_kit.owned_ghost(_rider) == g and g.get_parent() == _rider,
		"no host: the same node, moved to the owner (host changes don't rebuild without a hook)")
	_kit.hide_ghost()


func _check_hook() -> void:
	var calls := _kit.owned_calls
	_kit.show_spot_ghost(_rider, _a, _spot)
	var g := _kit.owned_ghost(_rider)
	var form := _form(g)
	expect(_kit.owned_calls == calls, "a hooked host is drawn by the kit itself")
	expect(_hook.calls == 1 and _hook.last_item == _a and _hook.last_spot.get("hit") != null,
		"the hook is asked once, with the item and the whole spot")
	expect(form != null and not _is_default(g), "the ghost is the host's node")
	expect(g != null and g.name == "PlacementGhost" and g.get_parent() == _rack
		and g.transform.is_equal_approx(_spot.local_transform), "on the host's body at spot.local_transform")
	expect(form != null and (form as Node3D).global_transform.is_equal_approx(_spot.transform * _HookHost.OFFSET),
		"the node keeps its own transform in the item's frame at the spot")
	_expect_tint(g, ItemVisualsDefault.GHOST_COLOR, "valid")
	_expect_inert(g)
	_inert_at = (form as Node3D).global_transform
	# The same node outside the kit collides (the ray's negative control).
	_control = _HookHost.make_form()
	root.add_child(_control)
	_control.global_transform = Transform3D(Basis.IDENTITY, Vector3(30, 0, 0))
	_kit.hide_owned_ghost(_rider)
	expect(g.is_queued_for_deletion(), "the kit frees the host's ghost")


func _expect_tint(g: Node, color: Color, what: String) -> void:
	var n := 0
	var ok := true
	for m in g.find_children("*", "GeometryInstance3D", true, false):
		var gi := m as GeometryInstance3D
		n += 1
		var mat := gi.material_override as StandardMaterial3D
		ok = ok and mat != null and mat.albedo_color == color \
			and gi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	expect(n >= 2 and ok, "every mesh in the host's ghost has the %s ghost material, no shadow (%d)" % [what, n])


func _expect_inert(g: Node) -> void:
	var collides := g.find_children("*", "CollisionObject3D", true, false).size() \
		+ g.find_children("*", "CollisionShape3D", true, false).size() \
		+ g.find_children("*", "Joint3D", true, false).size()
	expect(collides == 0, "no bodies, areas, shapes or joints left in it")
	var csg := g.find_child("Csg", true, false) as CSGShape3D
	expect(csg != null and not csg.use_collision, "its CSG doesn't collide")
	expect(g.process_mode == Node.PROCESS_MODE_DISABLED and not g.can_process(), "its processing is off")
	var form := _form(g)
	expect(form != null and form.get_meta("ticks", 0) == 0, "its script doesn't run")


func _check_inert_ray() -> void:
	var state := _rack.get_world_3d().direct_space_state
	# Through the ghost's body, area and CSG (shown since frame 3), on their
	# own layer only.
	expect(_form(_kit.owned_ghost(_rider)) != null, "the host's ghost is still up")
	var q := PhysicsRayQueryParameters3D.create(_inert_at * Vector3(0, 2, 0), _inert_at * Vector3(0, -2, 0), FORM_LAYER)
	q.collide_with_areas = true
	expect(state.intersect_ray(q).is_empty(), "a ray through the host's ghost hits nothing")
	var at := _control.global_transform
	var qc := PhysicsRayQueryParameters3D.create(at * Vector3(0, 2, 0), at * Vector3(0, -2, 0), FORM_LAYER)
	qc.collide_with_areas = true
	expect(not state.intersect_ray(qc).is_empty(), "negative control: the same node outside the kit is hit")
	expect(_control.get_meta("ticks", 0) > 0, "negative control: its script runs outside the kit")
	_control.queue_free()
	_kit.hide_ghost()


func _check_cache() -> void:
	_hook.calls = 0
	_kit.show_spot_ghost(_rider, _a, _spot)
	var g := _kit.owned_ghost(_rider)
	_kit.show_spot_ghost(_rider, _a, _spot)
	expect(_kit.owned_ghost(_rider) == g and _hook.calls == 1, "same key: the node is kept, the hook not asked again")
	var s := _spot.duplicate()
	s.snap = null
	_kit.show_spot_ghost(_rider, _a, s)
	expect(_kit.owned_ghost(_rider) == g and _hook.calls == 1, "a missing snap is null")
	# valid changes: rebuilt, GHOST_BAD.
	s = _spot.duplicate()
	s.valid = false
	_kit.show_spot_ghost(_rider, _a, s)
	var bad_ghost := _kit.owned_ghost(_rider)
	expect(bad_ghost != g and g.is_queued_for_deletion() and _hook.calls == 2 and _hook.last_spot.valid == false,
		"valid changes: the hook is asked again")
	_expect_tint(bad_ghost, ItemVisualsDefault.GHOST_BAD_COLOR, "invalid")
	# snap changes (a mount point, #22): rebuilt.
	var mount := Node3D.new()
	s = _spot.duplicate()
	s.snap = mount
	_kit.show_spot_ghost(_rider, _a, s)
	var snapped := _kit.owned_ghost(_rider)
	expect(snapped != bad_ghost and _hook.calls == 3 and _hook.last_spot.snap == mount, "snap changes: rebuilt")
	_kit.show_spot_ghost(_rider, _a, s)
	expect(_kit.owned_ghost(_rider) == snapped and _hook.calls == 3, "same snap: kept")
	s = s.duplicate()
	s.snap = {point = &"roof"}
	_kit.show_spot_ghost(_rider, _a, s)
	var by_dict := _kit.owned_ghost(_rider)
	expect(by_dict != snapped and _hook.calls == 4, "another snap: rebuilt")
	s = s.duplicate()
	s.snap = {point = &"roof"}
	_kit.show_spot_ghost(_rider, _a, s)
	expect(_kit.owned_ghost(_rider) == by_dict and _hook.calls == 4, "an equal snap: kept")
	mount.free()
	# host changes: rebuilt, on the other host's body.
	_kit.show_spot_ghost(_rider, _a, _spot2)
	var other := _kit.owned_ghost(_rider)
	expect(other != by_dict and _hook2.calls == 1 and other.get_parent() == _rack2 and _form(other) != null,
		"host changes: rebuilt by the new host, on its body")
	# The item changes: rebuilt.
	var b := _kit.spawn_held(_crate, _rider)
	_kit.show_spot_ghost(_rider, b, _spot2)
	expect(_kit.owned_ghost(_rider) != other and _hook2.calls == 2 and _hook2.last_item == b, "item changes: rebuilt")
	_kit.remove(b)
	_kit.hide_ghost()


func _check_rules() -> void:
	# Host body > owner > world, with a host's own ghost.
	var body_parent := Node3D.new()
	body_parent.position = Vector3(40, 0, 0)
	root.add_child(body_parent)
	var visual_parent := Node3D.new()
	visual_parent.transform = Transform3D(Basis(Vector3.UP, 0.5), Vector3(-30, 2, 5))
	root.add_child(visual_parent)
	var host_body := StaticBody3D.new()
	body_parent.add_child(host_body)
	var space := ItemSpace.new(&"apart", body_parent, visual_parent)
	var host := _HookHost.new(host_body)
	var t := Transform3D(Basis.IDENTITY, Vector3(0.3, 0, 0.2))
	var spot := {transform = t, valid = true, space = space, host = host}
	_kit.show_spot_ghost(_rider, _a, spot)
	var g := _kit.owned_ghost(_rider)
	expect(g != null and _form(g) != null and g.get_parent() == _rider
		and g.global_transform.is_equal_approx(visual_parent.global_transform * t),
		"a host body that isn't drawn: the host's ghost goes to the owner")
	_kit.show_spot_ghost(null, _a, spot)
	var w := _kit.owned_ghost(null)
	expect(w != null and _form(w) != null and w.get_parent() == visual_parent and w.transform.is_equal_approx(t),
		"no owner either: in visual_parent")
	_kit.show_spot_ghost(null, _a, _spot)
	expect(_kit.owned_ghost(null).get_parent() == _rack and _form(_kit.owned_ghost(null)) != null,
		"ownerless, host drawn: on the host's body")
	_kit.hide_ghost()
	body_parent.queue_free()
	visual_parent.queue_free()


func _check_fallbacks() -> void:
	_kit.show_spot_ghost(_rider, _a, _with_host(_spot, _null_hook))
	var g := _kit.owned_ghost(_rider)
	expect(_null_hook.calls == 1 and _is_default(g) and g.get_parent() == _rack,
		"a host answering null: the item's own model, on its body")
	_kit.hide_ghost()
	var parented := _ParentedHost.new(_rack)
	_kit.show_spot_ghost(_rider, _a, _with_host(_spot, parented))
	expect(_is_default(_kit.owned_ghost(_rider)) and is_instance_valid(parented.node)
		and parented.node.get_parent() == _rack, "a node that has a parent: left alone, the default ghost")
	_kit.hide_ghost()
	parented.node.queue_free()
	# show_owned_ghost() asks a hooked host too.
	_hook.calls = 0
	_kit.show_owned_ghost(_rider, _a, _spot.transform, true, _spot.space, _hook)
	g = _kit.owned_ghost(_rider)
	expect(_form(g) != null and _hook.calls == 1 and _hook.last_spot.host == _hook
		and _hook.last_spot.transform == _spot.transform and not _hook.last_spot.has("hit"),
		"show_owned_ghost() with a hooked host: its ghost, with a minimal spot")
	_kit.show_owned_ghost(_rider, _a, _spot.transform, true, _spot.space, null)
	expect(_is_default(_kit.owned_ghost(_rider)), "negative control: without the host, the default")
	_kit.hide_ghost()


func _check_old_signatures() -> void:
	var script := GDScript.new()
	script.source_code = "\n".join([
		"extends ItemKit",
		"func show_ghost(item: ItemInstance, t: Transform3D, valid: bool, space: ItemSpace = null) -> void:",
		"\tsuper(item, t, valid, space)",
		"func show_owned_ghost(ghost_owner: Node3D, item: ItemInstance, t: Transform3D, valid: bool,",
		"\t\tspace: ItemSpace = null, host: Object = null) -> void:",
		"\tsuper(ghost_owner, item, t, valid, space, host)",
		"func hide_ghost() -> void:",
		"\tsuper()",
		""])
	expect(script.reload() == OK, "a subclass overriding the old ghost methods still compiles")


func _start_carrier() -> void:
	_kit.add_placement_host(_hook)
	_hook.calls = 0
	_carrier.take(_a)
	_carrier.set_placing(true)


func _check_carrier() -> void:
	var spot := _carrier.placement_spot()
	var g := _kit.owned_ghost(_player)
	expect(spot.get("host") == _hook, "the carrier aims at the hooked rack")
	expect(g != null and _form(g) != null and g.get_parent() == _rack and _hook.calls == 1
		and _hook.last_spot.get("hit") != null, "the carrier shows the host's ghost, asked once with its spot")
	expect(g != null and g.transform.is_equal_approx(spot.get("local_transform", Transform3D())),
		"... at the spot on the rack")
	# The same aim at a plain host: the item's own model.
	_kit.remove_placement_host(_hook)
	_kit.add_placement_host(_plain)
	var calls := _kit.owned_calls
	_carrier.set_placing(false)
	_carrier.set_placing(true)
	_carrier._update_spot()
	var p := _kit.owned_ghost(_player)
	expect(_carrier.placement_spot().get("host") == _plain and _is_default(p) and p.get_parent() == _rack,
		"negative control: a plain host's rack shows the item's own model")
	expect(_kit.owned_calls > calls, "... through show_owned_ghost() (an override still sees it)")
	_carrier.set_placing(false)
	expect(_kit.ghost() == null, "leaving placement mode hides it")


func _finish() -> void:
	ItemVisualsDefault.clear_cache()
	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	for n in root.get_children():
		n.queue_free()
	quit(1 if bad > 0 else 0)


func _setup() -> void:
	_kit = _CountingKit.new()
	root.add_child(_kit)
	_rack = _make_rack(Vector3(0, 0, -1.2))
	_rack2 = _make_rack(Vector3(10, 0, -1.2))
	_rider = Node3D.new()
	_rider.transform = Transform3D(Basis(Vector3.UP, 1.0), Vector3(2, 0.5, 3))
	root.add_child(_rider)
	# The player looks down at the first rack.
	_player = Node3D.new()
	var camera := Camera3D.new()
	camera.position.y = 1.6
	camera.rotation.x = deg_to_rad(-55.0)
	_player.add_child(camera)
	_carrier = ItemCarrier.new()
	_carrier.eye = camera
	_player.add_child(_carrier)
	root.add_child(_player)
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
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	model.add_child(mesh)
	mesh.owner = model
	var packed := PackedScene.new()
	packed.pack(model)
	model.free()
	_crate.scene = packed


# Its top face passes through the body's origin.
func _make_rack(at: Vector3) -> StaticBody3D:
	var rack := StaticBody3D.new()
	rack.transform = Transform3D(Basis(Vector3.BACK, ROLL), at)
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(6, 0.4, 6)
	cs.shape = b
	cs.position = Vector3(0, -0.2, 0)
	rack.add_child(cs)
	root.add_child(rack)
	return rack


# Counts show_owned_ghost() calls (an old-style override still sees them).
class _CountingKit extends ItemKit:
	var owned_calls := 0

	func show_owned_ghost(ghost_owner: Node3D, item: ItemInstance, t: Transform3D, valid: bool,
			space: ItemSpace = null, host: Object = null) -> void:
		owned_calls += 1
		super(ghost_owner, item, t, valid, space, host)


# A host with no ghost_visual().
class _PlainHost extends RefCounted:
	var body: Node3D

	func _init(p_body: Node3D) -> void:
		body = p_body

	func placement_body() -> Node3D:
		return body

	func place_item(_item: ItemInstance, _spot: Dictionary) -> bool:
		return false


# A host whose items look different attached: a rigid body with a mesh, an
# area, a joint, a CSG box and a script that ticks.
class _HookHost extends _PlainHost:
	const OFFSET := Transform3D(Basis(Vector3.UP, 0.25), Vector3(0, 0.1, 0))
	var calls := 0
	var last_item: ItemInstance
	var last_spot: Dictionary

	func ghost_visual(item: ItemInstance, spot: Dictionary) -> Node3D:
		calls += 1
		last_item = item
		last_spot = spot
		return make_form()

	static func make_form() -> Node3D:
		var form := RigidBody3D.new()
		form.name = "AttachedForm"
		form.transform = OFFSET
		form.collision_layer = FORM_LAYER
		form.gravity_scale = 0.0
		form.freeze = true
		form.set_script(_Ticker)
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(0.6, 0.6, 0.6)
		cs.shape = b
		form.add_child(cs)
		var mesh := MeshInstance3D.new()
		mesh.mesh = BoxMesh.new()
		form.add_child(mesh)
		var area := Area3D.new()
		area.collision_layer = FORM_LAYER
		var acs := CollisionShape3D.new()
		acs.shape = b
		area.add_child(acs)
		form.add_child(area)
		var joint := PinJoint3D.new()
		joint.add_child(Node3D.new())
		form.add_child(joint)
		var csg := CSGBox3D.new()
		csg.name = "Csg"
		csg.use_collision = true
		csg.collision_layer = FORM_LAYER
		csg.position = Vector3(0, 0.5, 0)
		form.add_child(csg)
		return form


class _Ticker extends RigidBody3D:
	func _physics_process(_delta: float) -> void:
		set_meta("ticks", get_meta("ticks", 0) + 1)


class _NullHost extends _PlainHost:
	var calls := 0

	func ghost_visual(_item: ItemInstance, _spot: Dictionary) -> Node3D:
		calls += 1
		return null


# Gives a node that's already in the scene (not the kit's to take).
class _ParentedHost extends _PlainHost:
	var node: Node3D

	func ghost_visual(_item: ItemInstance, _spot: Dictionary) -> Node3D:
		node = Node3D.new()
		body.add_child(node)
		return node
