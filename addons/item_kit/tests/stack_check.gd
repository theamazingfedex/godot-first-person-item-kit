extends SceneTree
## Stackable items (issue #34), headless, with real physics and an ItemCarrier
## on a CharacterBody3D player driven through the viewport's input
## (root.push_input), plus direct spot_for() / snap_spot_for() calls.
## - Data: stackable / stack_axis / stack_tags defaults (old .tres load
##   unchanged); takes_on_stack() by id and by tag; empty stack_tags take
##   nothing; the pure stack geometry (stack_face(), stack_transform(), also
##   across different stack axes).
## - Fixed stack (carrier): a second tyre aimed anywhere on a fixed, turned
##   tyre snaps centred on top, lined up with it (the stack prompt, the
##   ghost there), and attaches; a third aimed at the bottom tyre's side
##   climbs to the top; R turns it a quarter about the column; a neat column
##   of three.
## - Loose stack (carrier): onto a loose tyre the held tyre (FIXED placement)
##   is set down loose on top as its own body (not attached; the set-down
##   stack prompt); a third climbs; all three settle where put (still, not
##   pinned); E takes the top one off, the rest stay.
## - #32 interplay: a LOOSE-placement tyre onto a FIXED tyre is set down
##   loose on top as its own body.
## - Host path: an ItemMountHost's mounted tyre takes a stacked tyre
##   (snap_spot() returns stack_spot()): spot.host is the host, the tyre
##   attaches to the mounted group, a third climbs; a host of its own
##   (RefCounted, nodes tagged with tag_item_nodes()) returning
##   kit.stack_spot() from snap_spot(), turned by hit.turn.
## Negative controls: a non-stackable held item, a non-stackable target,
## stack_tags not matching (an id list doesn't take another id; empty takes
## nothing), the carrier's snap toggle, a pinned target, a loose tyre lying
## on its side (its axis isn't up: no loose stack, while a fixed one on its
## side still takes an attached stack), something in the way (refused,
## shown only when the surface spot is refused too), an add_rule veto, a
## mounted crate on the host is unchanged (no stack, mount refusal).
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/stack_check.gd

const State = ItemInstance.State
const PS = ItemDefinition.PlacementState
const PM = preload("res://addons/item_kit/geometry/placement_math.gd")
const FLOOR_POINT := Vector3(0, 0, -1.8)
const LOOSE_POINT := Vector3(1.0, 0, -1.6)
const MIX_POINT := Vector3(-1.0, 0, -1.6)
const TYRE_H := 0.2
const SETTLE_FRAMES := 90

var bad := 0
var _kit: ItemKit
var _carrier: ItemCarrier
var _camera: Camera3D
var _player: CharacterBody3D
var _tyre: ItemDefinition # FIXED placement, stacks tyres (by id)
var _tyre_set: ItemDefinition # id "tyre", LOOSE placement
var _wheel_rack: ItemDefinition # stacks anything tagged wheel (by tag)
var _plate: ItemDefinition # stackable, empty stack_tags
var _odd: ItemDefinition # stackable, tag odd: tyres don't take it
var _crate: ItemDefinition # not stackable
var _column: Array[ItemInstance] = []
var _loose: Array[ItemInstance] = []
var _loose_t: Array[Transform3D] = []
var _item: ItemInstance
var _spot_t: Transform3D
var _steps: Array[Callable] = []
var _step := 0
var _wait := 0


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _initialize() -> void:
	_steps = [_setup, _start, _data,
		# Fixed column.
		_aim_second, _place_second, _aim_third, _turn_third, _place_third, _column_checks,
		# Negative controls on the column.
		_negatives,
		# Loose stack.
		_loose_base, _aim_loose_second, _place_loose_second, _aim_loose_third, _place_loose_third,
		_loose_settled, _loose_top_taken,
		# LOOSE-placement onto a FIXED tyre.
		_aim_mix, _place_mix, _mix_settled,
		# Pinned / lying on its side / in the way / rules.
		_odd_targets, _odd_targets_check,
		# Hosts.
		_host_setup, _host_checks, _host_third, _host_negatives, _own_host, _finish]


func _physics_process(_delta: float) -> bool:
	if _wait > 0:
		_wait -= 1
		return false
	if _step >= _steps.size():
		return true
	_wait = 2
	_steps[_step].call()
	_step += 1
	return _step >= _steps.size()


func _start() -> void:
	_kit = _carrier.kit
	expect(_kit != null and _kit.is_inside_tree(), "an ItemKit was made")
	var base := _kit.spawn(_tyre, Transform3D(Basis(Vector3.UP, deg_to_rad(30)), FLOOR_POINT), null, true)
	_column = [base]
	_wait = 10


# --- Data ---------------------------------------------------------------------------

func _data() -> void:
	var fresh := ItemDefinition.new()
	expect(not fresh.stackable and fresh.stack_axis == Vector3.UP and fresh.stack_tags.is_empty(),
		"stackable off, stack_axis up, stack_tags empty by default")
	for file in ["ball", "crate", "sign"]:
		var path := "res://addons/item_kit/demo/items/%s.tres" % file
		var old := load(path) as ItemDefinition
		expect(old != null and not old.stackable and not FileAccess.get_file_as_string(path).contains("stack"),
			"%s.tres (saved before #34) loads unchanged, not stackable" % file)
	expect(_tyre.takes_on_stack(_tyre), "a tyre takes a tyre (its own id in stack_tags)")
	expect(_tyre.takes_on_stack(_tyre_set), "a tyre takes another definition with the id tyre")
	expect(not _tyre.takes_on_stack(_wheel_rack), "negative control: an id list doesn't take another id")
	expect(_wheel_rack.takes_on_stack(_tyre), "a wheel rack takes a tyre by its tag")
	expect(not _plate.takes_on_stack(_tyre) and not _plate.takes_on_stack(_plate),
		"negative control: empty stack_tags take nothing")
	expect(not _tyre.takes_on_stack(_odd), "negative control: tags that don't match")
	expect(not _tyre.takes_on_stack(_crate) and not _crate.takes_on_stack(_tyre),
		"negative control: a non-stackable item neither stacks nor takes a stack")
	var zero := ItemDefinition.new()
	zero.stack_axis = Vector3.ZERO
	expect(zero.stack_direction() == Vector3.UP, "a zero stack_axis means up")
	# Pure geometry.
	expect(PM.stack_face(_tyre, true).is_equal_approx(Vector3(0, TYRE_H, 0))
		and PM.stack_face(_tyre, false).is_equal_approx(Vector3.ZERO), "a tyre's top and bottom faces")
	var lower_t := Transform3D(Basis(Vector3.UP, 0.4), Vector3(1, 2, 3))
	var t := PM.stack_transform(_tyre, lower_t, _tyre, PI * 0.5)
	expect(t.origin.is_equal_approx(Vector3(1, 2 + TYRE_H, 3))
		and t.basis.is_equal_approx(Basis(Vector3.UP, 0.4 + PI * 0.5)), "stack_transform(): on top, turned")
	# A tyre modelled lying (stack axis +Z, from z 0 to 0.3) on an upright one.
	var lying := _cylinder_def("lying", 0.3, 0.3, PS.FIXED, [&"lying"], [], Vector3.BACK)
	var lt := PM.stack_transform(_tyre, lower_t, lying)
	expect((lt.basis * Vector3.BACK).is_equal_approx(lower_t.basis * Vector3.UP),
		"different axes: the upper's stack axis is lined up with the lower's")
	expect((lt * PM.stack_face(lying, false)).is_equal_approx(lower_t * PM.stack_face(_tyre, true)),
		"different axes: bottom face middle on the top face middle")


# --- Fixed column -------------------------------------------------------------------

func _aim_second() -> void:
	_hold_new(_tyre)
	# Off the middle of the base's top: the snap centres it anyway.
	_camera.look_at(FLOOR_POINT + Vector3(0.12, TYRE_H, 0.08))


func _place_second() -> void:
	var base := _column[0]
	var spot := _carrier.placement_spot()
	expect(spot.get("stack") == base and spot.get("valid", false), "the second tyre snaps onto the first")
	var want := Transform3D(base.body.global_basis, base.body.global_position + Vector3(0, TYRE_H, 0))
	expect((spot.get("transform", Transform3D()) as Transform3D).is_equal_approx(want),
		"centred on top, lined up with the lower tyre (%s)" % spot.get("transform"))
	expect(spot.get("parent") == base and spot.get("host") == null, "parent is the fixed tyre")
	expect(_carrier.prompt == "Click to stack the tyre on the tyre   |   R: turn", "the stack prompt: '%s'" % _carrier.prompt)
	_click_place()
	expect(_item.state == State.ATTACHED and _item.parent == base, "the second tyre attached to the first")
	expect(_kit.transform_of(_item).is_equal_approx(want), "it is where the ghost was")
	_column.append(_item)


func _aim_third() -> void:
	_hold_new(_tyre)
	# The bottom tyre's side: the stack is followed to its top.
	_camera.look_at(FLOOR_POINT + Vector3(0, 0.1, 0.3))


func _turn_third() -> void:
	var spot := _carrier.placement_spot()
	expect(spot.get("stack") == _column[1] and spot.get("valid", false),
		"aimed at the bottom tyre, the third snaps onto the top one (%s)" % spot.get("stack"))
	_spot_t = spot.get("transform", Transform3D())
	_press("place_rotate")


func _place_third() -> void:
	var spot := _carrier.placement_spot()
	var t: Transform3D = spot.get("transform", Transform3D())
	expect(t.origin.is_equal_approx(_spot_t.origin), "R keeps it centred on the column")
	expect(t.basis.is_equal_approx(_spot_t.basis * Basis(Vector3.UP, PI * 0.5)),
		"R turns it a quarter about the column")
	var ghost := _kit.owned_ghost(_carrier.ghost_owner())
	expect(ghost != null and ghost.global_position.distance_to(t.origin) < 0.001
		and ghost.global_basis.is_equal_approx(t.basis), "the ghost shows the turned stack spot")
	_click_place()
	expect(_item.state == State.ATTACHED and _item.parent == _column[1], "the third tyre attached to the second")
	_column.append(_item)


func _column_checks() -> void:
	var base := _column[0]
	var b := base.body.global_transform
	for i in _column.size():
		var t := _kit.transform_of(_column[i])
		expect(t.origin.is_equal_approx(b.origin + Vector3(0, TYRE_H * i, 0)),
			"column member %d straight above the base (%s)" % [i, t.origin])
	expect(_kit.transform_of(_column[2]).basis.is_equal_approx(b.basis * Basis(Vector3.UP, PI * 0.5)),
		"the top one stays turned")
	expect(ItemKit.members(base).size() == 3, "one fixed group of three")


func _negatives() -> void:
	var top := _column[2]
	var hit := _ray_down(_kit.transform_of(top).origin + Vector3(0.1, 0, 0.05))
	expect(_kit.item_from_hit(hit) == top, "the probe ray hits the top tyre")
	var crate := ItemInstance.new(_crate)
	var spot := _kit.spot_for(crate, hit, Vector3.FORWARD, Vector3.UP)
	expect(not spot.has("stack") and spot.valid and spot.parent == top
		and (spot.transform as Transform3D).origin.is_equal_approx(hit.position),
		"negative control: a non-stackable crate is placed where the ray hits, not centred")
	for def in [_odd, _wheel_rack, _plate]:
		var other := ItemInstance.new(def)
		spot = _kit.spot_for(other, hit, Vector3.FORWARD, Vector3.UP)
		expect(not spot.has("stack") and _kit.stack_spot(other, hit).is_empty(),
			"negative control: a %s doesn't snap onto a tyre (stack_tags don't take it)" % def.display_name)
	var tyre := ItemInstance.new(_tyre)
	var off := hit.merged({snap_off = true})
	expect(not _kit.spot_for(tyre, off, Vector3.FORWARD, Vector3.UP).has("stack"),
		"negative control: with the carrier's snap toggle off, no stack")
	expect(_kit.spot_for(tyre, hit, Vector3.FORWARD, Vector3.UP).get("stack") == top, "control: it does snap otherwise")
	# A rule veto: a rule refusing stacks only leaves the plain surface spot.
	var no_stacks := func(ctx: Dictionary) -> String:
		return "ITEM_KIT_REASON_BLOCKED" if ctx.spot.has("stack") else ""
	_kit.add_rule(no_stacks)
	spot = _kit.spot_for(tyre, hit, Vector3.FORWARD, Vector3.UP)
	expect(not spot.has("stack") and spot.valid, "a rule refusing stacks: no snap, the surface spot instead")
	_kit.rules.erase(no_stacks)
	# A rule refusing everything: the refused stack spot explains why.
	var nothing := func(_ctx: Dictionary) -> Variant:
		return ["ITEM_KIT_REASON_MOUNT_TAKEN", {item = tyre}]
	_kit.add_rule(nothing)
	spot = _kit.spot_for(tyre, hit, Vector3.FORWARD, Vector3.UP)
	expect(spot.get("stack") == top and not spot.valid and spot.reason == "The tyre is already here",
		"a rule refusing everything: a red stack ghost with the rule's reason ('%s')" % spot.get("reason"))
	_kit.rules.erase(nothing)
	# A non-stackable target: a fixed crate.
	var box := _kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(3, 0, 3)), null, true)
	_wait = 3
	_steps.insert(_step + 1, func() -> void:
		var on_box := _ray_down(Vector3(3, 0, 3))
		expect(_kit.item_from_hit(on_box) == box and _kit.stack_spot(tyre, on_box).is_empty()
			and not _kit.spot_for(tyre, on_box, Vector3.FORWARD, Vector3.UP).has("stack"),
			"negative control: a non-stackable target takes no stack")
		_kit.remove(box))


# --- Loose stack --------------------------------------------------------------------

func _loose_base() -> void:
	var base := _kit.spawn(_wheel_rack, Transform3D(Basis(Vector3.UP, 0.3), LOOSE_POINT))
	_loose = [base]
	_wait = 40


func _aim_loose_second() -> void:
	var base := _loose[0]
	expect((base.body as RigidBody3D).linear_velocity.length() < 0.01, "the loose base rests")
	_loose_t = [base.body.global_transform]
	_hold_new(_tyre)
	_camera.look_at(base.body.global_position + Vector3(-0.1, TYRE_H, 0.05))


func _place_loose_second() -> void:
	var base := _loose[0]
	var spot := _carrier.placement_spot()
	expect(spot.get("stack") == base and spot.get("valid", false), "a tyre snaps onto the loose wheel rack (by tag)")
	expect(spot.get("parent") == null and _kit.places_loose(_item, spot),
		"onto a loose item it's set down loose, though its placement is FIXED")
	expect(_carrier.prompt == "Click to set the tyre down on the wheel rack   |   R: turn",
		"the set-down stack prompt: '%s'" % _carrier.prompt)
	_click_place()
	_expect_loose_on(_item, base, "the second loose tyre")


func _aim_loose_third() -> void:
	_hold_new(_tyre)
	_camera.look_at(_loose[0].body.global_position + Vector3(0, 0.1, 0.3))


func _place_loose_third() -> void:
	var spot := _carrier.placement_spot()
	expect(spot.get("stack") == _loose[1] and spot.get("valid", false),
		"aimed at the loose base, the third climbs to the loose tyre on it (%s)" % spot.get("stack"))
	_click_place()
	_expect_loose_on(_item, _loose[1], "the third loose tyre")
	_wait = SETTLE_FRAMES


func _loose_settled() -> void:
	for i in _loose.size():
		var rb := _loose[i].body as RigidBody3D
		var off := rb.global_position.distance_to(_loose_t[i].origin)
		expect(off < 0.02 and rb.linear_velocity.length() < 0.02 and rb.angular_velocity.length() < 0.05,
			"loose stack member %d settled where put (%.4f m off, v %.4f)" % [i, off, rb.linear_velocity.length()])
		expect(not _loose[i].pinned and not rb.freeze, "loose stack member %d isn't pinned" % i)
	var top := _loose[2]
	_look_at_body(top)
	expect(_carrier.aimed_item() == top, "looking at the top of the loose stack")
	expect(_carrier._empty_hand_prompt(top) == "E: pick up the tyre", "E picks it up ('%s')" % _carrier._empty_hand_prompt(top))
	_press("interact")
	expect(_carrier.held == top and top.state == State.HELD, "E takes the top one off")
	_wait = 20


func _loose_top_taken() -> void:
	for i in 2:
		var item := _loose[i]
		expect(item.state == State.LOOSE and item.body.global_position.distance_to(_loose_t[i].origin) < 0.02,
			"loose stack member %d stays after the top one is taken" % i)
	_put_away()


# --- LOOSE placement onto a FIXED tyre (#32) -----------------------------------------

func _aim_mix() -> void:
	_column.append(_kit.spawn(_tyre, Transform3D(Basis.IDENTITY, MIX_POINT), null, true))
	_hold_new(_tyre_set)
	_wait = 4
	_steps.insert(_step + 1, func() -> void: _camera.look_at(MIX_POINT + Vector3(0, TYRE_H, 0)))


func _place_mix() -> void:
	var fixed: ItemInstance = _column[-1]
	var spot := _carrier.placement_spot()
	expect(spot.get("stack") == fixed and spot.get("parent") == fixed and _kit.places_loose(_item, spot),
		"a LOOSE-placement tyre onto a fixed one: parent set, but it places loose")
	expect(_carrier.prompt == "Click to set the tyre down on the tyre   |   R: turn", "its prompt: '%s'" % _carrier.prompt)
	_click_place()
	expect(_item.state == State.LOOSE and _item.parent == null and fixed.children.is_empty(),
		"set down loose on top as its own body, not attached")
	expect(_item.body.global_transform.is_equal_approx(_spot_t), "at the stack spot")
	_wait = 40


func _mix_settled() -> void:
	expect(_item.body.global_position.distance_to(_spot_t.origin) < 0.02, "it rests on the fixed tyre")
	_kit.remove(_item)


# --- Pinned, on its side, in the way --------------------------------------------------

var _pinned: ItemInstance
var _side_loose: ItemInstance
var _side_fixed: ItemInstance
var _blocked_base: ItemInstance


func _odd_targets() -> void:
	_pinned = _kit.spawn(_tyre, Transform3D(Basis.IDENTITY, Vector3(-3, 0, 3)))
	_kit.set_pinned(_pinned, true)
	var side := Basis(Vector3.RIGHT, PI * 0.5) # axis along -Z... lying on its side
	_side_loose = _kit.spawn(_tyre, Transform3D(side, Vector3(-3, 0.3, -3)))
	(_side_loose.body as RigidBody3D).freeze = true
	_side_fixed = _kit.spawn(_tyre, Transform3D(side, Vector3(3, 0.3, -3)), null, true)
	_blocked_base = _kit.spawn(_tyre, Transform3D(Basis.IDENTITY, Vector3(5, 0, 0)), null, true)
	_kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(5, TYRE_H, 0)), null, true)
	_wait = 3


func _odd_targets_check() -> void:
	var tyre := ItemInstance.new(_tyre)
	var on_pinned := _ray_down(Vector3(-3, 0, 3))
	var spot := _kit.spot_for(tyre, on_pinned, Vector3.FORWARD, Vector3.UP)
	expect(_kit.item_from_hit(on_pinned) == _pinned and not spot.has("stack") and spot.reason_key == "ITEM_KIT_REASON_ON_LOOSE",
		"negative control: nothing stacks on a pinned item (refused as on any loose item)")
	var on_side := _ray_side(Vector3(-3, 0.3, -3))
	expect(_kit.item_from_hit(on_side) == _side_loose and _kit.stack_spot(tyre, on_side).is_empty(),
		"negative control: a loose tyre on its side (axis not up) takes no loose stack")
	var on_side_fixed := _ray_side(Vector3(3, 0.3, -3))
	spot = _kit.spot_for(tyre, on_side_fixed, Vector3.FORWARD, Vector3.UP)
	var want := PM.stack_transform(_tyre, _side_fixed.body.global_transform, _tyre)
	expect(spot.get("stack") == _side_fixed and spot.valid and (spot.transform as Transform3D).is_equal_approx(want),
		"a fixed tyre on its side still takes an attached stack along its axis")
	var tyre_set := ItemInstance.new(_tyre_set)
	expect(_kit.stack_spot(tyre_set, on_side_fixed).is_empty(),
		"negative control: a LOOSE-placement tyre isn't stacked sideways (it would fall off)")
	# Something in the way on top: refused; shown only when the surface spot
	# is refused too (aiming at the base's side).
	var side_hit := _ray_side(Vector3(5, 0.1, 0))
	spot = _kit.spot_for(tyre, side_hit, Vector3.FORWARD, Vector3.UP)
	expect(spot.get("stack") == _blocked_base and not spot.valid and spot.reason_key == "ITEM_KIT_REASON_BLOCKED",
		"a crate on top is in the way: a refused stack spot (%s)" % spot.get("reason_key"))
	_kit.remove(_pinned)
	_kit.remove(_side_loose)
	_kit.remove(_side_fixed)


# --- Hosts --------------------------------------------------------------------------

var _truck: StaticBody3D
var _host: ItemMountHost
var _point: ItemMountPoint
var _mounted: ItemInstance
var _mounted_crate: ItemInstance
var _held2: ItemInstance


func _host_setup() -> void:
	_truck = StaticBody3D.new()
	_truck.position = Vector3(-6, 0.5, 6)
	_truck.rotation = Vector3(0, 0.5, 0)
	_add_box(_truck, Vector3(0, -0.1, 0), Vector3(3, 0.2, 3))
	_host = ItemMountHost.new()
	_point = ItemMountPoint.new()
	_point.accepted_tags = [&"wheel"]
	_point.position = Vector3(0.5, 0, 0)
	_host.add_child(_point)
	var crate_point := ItemMountPoint.new()
	crate_point.position = Vector3(-0.8, 0, 0)
	_host.add_child(crate_point)
	_truck.add_child(_host)
	root.add_child(_truck)
	_mounted = _kit.spawn(_tyre, Transform3D(Basis.IDENTITY, Vector3(0, -30, 0)))
	_mounted_crate = _kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(2, -30, 0)))
	_wait = 3
	_steps.insert(_step + 1, func() -> void:
		expect(_host.mount_item(_mounted, _point), "the host mounts a tyre on its point")
		expect(_host.mount_item(_mounted_crate, crate_point), "and a crate on another"))


func _host_checks() -> void:
	var at := _point.global_position
	var hit := _ray_down(at + Vector3(0.08, 0, -0.05))
	expect(_kit.item_from_hit(hit) == _mounted, "the ray hits the mounted tyre")
	var held := _kit.spawn_held(_tyre, _carrier.hand)
	var spot := _kit.spot_for(held, hit, Vector3.FORWARD, Vector3.UP)
	var want := Transform3D(_point.global_basis, at + _point.global_basis.y * TYRE_H)
	expect(spot.get("host") == _host and spot.get("stack") == _mounted and spot.get("valid", false),
		"on the host's mounted tyre: a valid stack spot for the host (%s)" % spot.get("reason"))
	expect((spot.get("transform", Transform3D()) as Transform3D).is_equal_approx(want), "centred on the mounted tyre")
	expect((spot.get("local_transform", Transform3D()) as Transform3D).is_equal_approx(
		_truck.global_transform.affine_inverse() * want), "local_transform in the truck's frame")
	_kit.place(held, spot)
	expect(held.state == State.ATTACHED and held.parent == _mounted and _mounted.state == State.MOUNTED
		and _mounted.host == _host, "the host attached it to the mounted tyre (state %d)" % held.state)
	_held2 = held


func _host_third() -> void:
	var at := _point.global_position
	var held := _held2
	# A third climbs the mounted stack (the host drew the group again).
	var third := _kit.spawn_held(_tyre, _carrier.hand)
	var spot := _kit.spot_for(third, _ray_side(at + Vector3(0, 0.1, 0), _truck.global_basis.z), Vector3.FORWARD, Vector3.UP)
	expect(spot.get("stack") == held and spot.get("valid", false) and spot.get("host") == _host,
		"the third climbs the mounted stack (%s)" % spot.get("stack"))
	expect((spot.get("transform", Transform3D()) as Transform3D).origin.is_equal_approx(at + _point.global_basis.y * TYRE_H * 2),
		"two up on the mounted column")
	_kit.place(third, spot)
	expect(third.parent == held and ItemKit.members(_mounted).size() == 3, "a mounted column of three")
	expect(_kit.take_off(third, _carrier.hand) and third.state == State.HELD and ItemKit.members(_mounted).size() == 2,
		"the top one comes off the mounted column")
	_kit.remove(third)


func _host_negatives() -> void:
	var at := _point.global_position
	# Negative control: a crate (not stackable) aimed at the mounted tyre gets
	# the mount point's answer as before.
	var crate := _kit.spawn_held(_crate, _carrier.hand)
	var h := _ray_down(at)
	var s := _kit.spot_for(crate, h, Vector3.FORWARD, Vector3.UP)
	expect(not s.has("stack") and not s.get("valid", true) and s.get("host") == _host,
		"negative control: a crate on the mounted tyre doesn't stack (%s)" % s.get("reason_key"))
	var tyre := ItemInstance.new(_tyre)
	var on_crate := _ray_down(_truck.global_transform * Vector3(-0.8, 0, 0))
	var s2 := _kit.snap_spot_for(tyre, on_crate)
	expect(_kit.item_from_hit(on_crate) == _mounted_crate and not s2.has("stack"),
		"negative control: a mounted crate takes no stack")
	_kit.remove(crate)


# A host of its own: a RefCounted whose items are drawn by it and tagged
# with tag_item_nodes(); its snap_spot() returns kit.stack_spot().
func _own_host() -> void:
	var host := _OwnHost.new(_kit)
	root.add_child(host.body)
	_kit.add_placement_host(host)
	var base := _kit.spawn(_tyre, Transform3D(Basis.IDENTITY, Vector3(0, -30, 4)))
	_kit.mount(base, null, host)
	host.build(base, Transform3D(Basis(Vector3.UP, 0.7), Vector3(0, 0.1, 0)))
	_wait = 3
	_steps.insert(_step + 1, func() -> void:
		var node_t: Transform3D = host.nodes[base].global_transform
		var hit := _ray_down(node_t.origin + Vector3(0.05, 0, 0))
		hit.turn = PI * 0.5
		var tyre := _kit.spawn_held(_tyre, _carrier.hand)
		var spot := _kit.snap_spot_for(tyre, hit)
		var want := Transform3D(node_t.basis * Basis(Vector3.UP, PI * 0.5), node_t.origin + Vector3(0, TYRE_H, 0))
		expect(spot.get("host") == host and spot.get("stack") == base and spot.get("valid", false),
			"a host's snap_spot() returning stack_spot(): a valid host spot")
		expect((spot.get("transform", Transform3D()) as Transform3D).is_equal_approx(want),
			"centred on its mounted tyre, turned by hit.turn")
		expect(_kit.spot_for(tyre, hit, Vector3.FORWARD, Vector3.UP).get("stack") == base, "spot_for() returns it first")
		_kit.place(tyre, spot)
		expect(host.placed == [tyre] and tyre.state == State.MOUNTED and tyre.host == host, "the host took it")
		var crate := ItemInstance.new(_crate)
		expect(_kit.snap_spot_for(crate, hit).is_empty(), "negative control: no stack spot for a crate")
		_kit.remove_placement_host(host))


func _finish() -> void:
	ItemVisualsDefault.clear_cache()
	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	for n in root.get_children():
		n.queue_free()
	quit(1 if bad > 0 else 0)


# --- Helpers ------------------------------------------------------------------------

func _hold_new(def: ItemDefinition) -> void:
	_item = _kit.spawn(def, Transform3D(Basis.IDENTITY, Vector3(0, -20, 0)))
	_carrier.take(_item)
	_press_f()
	expect(_carrier.placing, "placement mode on for the %s" % def.display_name)


func _click_place() -> void:
	var ghost := _kit.owned_ghost(_carrier.ghost_owner())
	_spot_t = _carrier.placement_spot().get("transform", Transform3D())
	expect(ghost != null and ghost.global_position.distance_to(_spot_t.origin) < 0.001
		and ghost.global_basis.is_equal_approx(_spot_t.basis), "the ghost is at the spot")
	_press("primary")
	expect(_carrier.held == null and not _carrier.placing, "the hand let go")


# Just set down loose on `below`: its own LOOSE body at the spot, still.
func _expect_loose_on(item: ItemInstance, below: ItemInstance, what: String) -> void:
	expect(item.state == State.LOOSE and item.parent == null and below.children.is_empty()
		and item.body is RigidBody3D and item.body != below.body, "%s: its own loose body, not attached" % what)
	if item.body is RigidBody3D:
		var rb := item.body as RigidBody3D
		expect(rb.global_transform.is_equal_approx(_spot_t) and rb.linear_velocity == Vector3.ZERO
			and rb.angular_velocity == Vector3.ZERO and not item.pinned and not rb.freeze,
			"%s: at the spot, not moving, not pinned" % what)
		var b := below.body.global_transform
		expect(Vector2(rb.global_position.x, rb.global_position.z).distance_to(Vector2(b.origin.x, b.origin.z)) < 0.005,
			"%s: centred over the one below" % what)
	_loose.append(item)
	_loose_t.append(_spot_t)


func _look_at_body(item: ItemInstance) -> void:
	_camera.look_at(_kit.transform_of(item) * Vector3(0, TYRE_H * 0.5, 0))


func _ray_down(at: Vector3) -> Dictionary:
	var hit := _kit.root_space.cast(at + Vector3(0, 3, 0), at - Vector3(0, 1, 0), [], 0xFFFFFFFF)
	return hit


# A ray at the side of something at `at`, coming from +Z (or along -`from`).
func _ray_side(at: Vector3, from := Vector3.BACK) -> Dictionary:
	return _kit.root_space.cast(at + from * 2.0, at - from * 0.2, [], 0xFFFFFFFF)


func _put_away() -> void:
	var item := _carrier.held
	_carrier.held = null
	_carrier.set_placing(false)
	if item != null:
		_kit.remove(item)


func _press_f() -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_F
		ev.keycode = KEY_F
		ev.pressed = pressed
		root.push_input(ev)


func _press(verb: String) -> void:
	for pressed in [true, false]:
		var ev := InputEventAction.new()
		ev.action = ItemKitSettings.action(verb)
		ev.pressed = pressed
		root.push_input(ev)


func _setup() -> void:
	var ground := StaticBody3D.new()
	_add_box(ground, Vector3.ZERO, Vector3(50, 1, 50))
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
	_tyre = _cylinder_def("tyre", 0.3, TYRE_H, PS.FIXED, [&"wheel"], [&"tyre"])
	_tyre_set = _cylinder_def("tyre", 0.3, TYRE_H, PS.LOOSE, [&"wheel"], [&"tyre"])
	_wheel_rack = _cylinder_def("wheel rack", 0.3, TYRE_H, PS.FIXED, [&"rack"], [&"wheel"])
	_plate = _cylinder_def("plate", 0.3, 0.05, PS.FIXED, [&"wheel"], [])
	_odd = _cylinder_def("odd", 0.3, TYRE_H, PS.FIXED, [&"odd"], [&"odd"])
	_crate = _cylinder_def("crate", 0.25, 0.5, PS.FIXED, [], [&"tyre"], Vector3.UP, false)


func _cylinder_def(display_name: String, radius: float, height: float, state: ItemDefinition.PlacementState,
		tags: Array[StringName], stack_tags: Array[StringName], axis := Vector3.UP, stackable := true) -> ItemDefinition:
	var def := ItemDefinition.new()
	def.display_name = display_name
	def.id_override = StringName(display_name.replace(" ", "_"))
	def.placement_state = state
	def.mass = 5.0
	def.tags = tags
	def.stackable = stackable
	def.stack_tags = stack_tags
	def.stack_axis = axis
	var model := Node3D.new()
	var body := StaticBody3D.new()
	model.add_child(body)
	body.owner = model
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = height
	shape.shape = cyl
	# Its base at the origin, along its stack axis.
	shape.transform = Transform3D(Basis(Quaternion(Vector3.UP, axis.normalized())), axis.normalized() * height * 0.5)
	body.add_child(shape)
	shape.owner = model
	var packed := PackedScene.new()
	packed.pack(model)
	model.free()
	def.scene = packed
	return def


static func _add_box(body: Node3D, at: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.position = at
	body.add_child(cs)


class _OwnHost extends RefCounted:
	var kit: ItemKit
	var body: StaticBody3D
	var nodes := {}
	var placed := []

	func _init(p_kit: ItemKit) -> void:
		kit = p_kit
		body = StaticBody3D.new()
		body.position = Vector3(6, 0, 6)
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(2, 0.2, 2)
		cs.shape = b
		body.add_child(cs)

	func placement_body() -> Node3D:
		return body

	func build(item: ItemInstance, local: Transform3D) -> void:
		var solid := StaticBody3D.new()
		solid.collision_layer = kit.root_space.item_layer
		solid.collision_mask = 0
		ItemKit.add_group_shapes(solid, item)
		ItemKit.tag_item_nodes(solid, item)
		solid.transform = local
		body.add_child(solid)
		nodes[item] = solid

	func snap_spot(item: ItemInstance, hit: Dictionary) -> Dictionary:
		return kit.stack_spot(item, hit)

	func place_item(item: ItemInstance, spot: Dictionary) -> bool:
		placed.append(item)
		kit.mount(item, spot.space, self)
		build(item, spot.local_transform)
		return true
