extends SceneTree
## Stacking (#34) through Impossible Portals' portals, headless, with real
## physics and an ItemCarrier on a CharacterBody3D player driven through the
## viewport's input (root.push_input). Pairs of portals A -> B, each in its
## own place (30 m apart along z), every A at x = 0 facing +Z, every B 50 m
## along x: P0, P4-P7 straight (B turned half a turn: the map is a
## translation; P7 one-way), P1 B unturned (the map turns half a turn about up), P2 B
## turned a quarter (a quarter-turn map), P3 B turned half and leaning
## forward 0.3 rad (a tilted exit).
## - S1 (P0): a tyre aimed through A at a fixed tyre past B snaps centred on
##   top of it there, lined up with it (the same spot a direct ray gives;
##   `through` is A's map; the ghost there), R turns it a quarter about the
##   column, a click attaches it. (P2) A LOOSE-placement tyre onto a fixed
##   tyre through the portal is set down as its own loose body that settles
##   on top. (P4) A FIXED-placement tyre onto a loose rack: its own loose body.
## - S2 (P0): a third tyre aimed at the bottom tyre's side climbs to the top;
##   a neat column of three; (P4) a loose column of three built through the
##   portal settles where put.
## - S3 (P0): through the portal, a non-stackable crate is placed where the
##   ray hits (carrier), and items whose stack_tags don't match (odd, plate,
##   wheel rack) don't snap; the carrier's snap toggle off: no stack; A with
##   no destination: the ray doesn't reach the tyres.
## - S4: a fixed tyre 3 cm from B's plane (P1), a fixed tyre and a loose rack
##   straddling B's plane (P5), and targets past a half-turned (P1),
##   quarter-turned (P2) and tilted (P3) exit: centred, lined up with the
##   target (not the portal), R about the target's axis, ghost at the spot.
##   (The carrier keeps its last R turn from one placement to the next, so
##   expected spots include it.)
## - S4P (P7, one-way: B leads nowhere): a loose rack straddling A's plane,
##   aimed at from B's side at the part sticking out of B (its proxy, in the
##   world for a one-way portal): the ray hits it where aimed and the tyre
##   snaps centred on the rack (on A's side); and aimed at its part in front
##   of A directly. The same exit-side aim through a two-way pair is a known
##   issue (#38: that proxy is in the pair's portal physics space, which world
##   rays don't see), so it isn't checked here.
## - S5: E through the portal takes the top of a loose column (P4), the rest
##   stay; a loose stacked tyre pushed off its rack into A (P4) and one pushed
##   off a pedestal falling into A (P6) come out of B as ordinary loose items
##   (Traveler, LOOSE, the kit's records right) while the loose column next to
##   B stays put; negative control: pushed beside A, it stays this side.
## - S6 (P0): E through the portal doesn't take a fixed tyre (removal hint);
##   removal mode + primary hold takes the column's top off through the
##   portal; negative control: removal mode on a loose rack through the
##   portal (P4) starts no hold ("isn't on anything").
## Without Impossible Portals in the project, it only says so and passes.
##   EXTRA_ADDONS=<gothrough-godot>/addons/impossible_portals GODOT=<godot 4.8> \
##     CHECKS=stack_portal_check tools/item_kit_check.sh

const State = ItemInstance.State
const PS = ItemDefinition.PlacementState
const PM = preload("res://addons/item_kit/geometry/placement_math.gd")
const TYRE_H := 0.2
const ZSTEP := 30.0
const SETTLE_FRAMES := 90
const STAND := Vector3(0, 0, 1.2)

var bad := 0
var _fails := {}
var _kit: ItemKit
var _carrier: ItemCarrier
var _camera: Camera3D
var _player: CharacterBody3D
var _tyre: ItemDefinition # FIXED placement, stacks tyres (by id)
var _tyre_set: ItemDefinition # id "tyre", LOOSE placement
var _wheel_rack: ItemDefinition # stacks anything tagged wheel
var _plate: ItemDefinition # stackable, empty stack_tags
var _odd: ItemDefinition # stackable, tag odd
var _crate: ItemDefinition # not stackable
var _a: Array = []
var _b: Array = []
var _item: ItemInstance
var _spot_t: Transform3D
var _steps: Array[Callable] = []
var _step := 0
var _wait := 0
var _frame := 0
var _api := false
# P0 column
var _column: Array[ItemInstance] = []
# Rotated exits: base per pair
var _base := {}
var _near_plane: ItemInstance
# P4 loose column
var _loose: Array[ItemInstance] = []
var _loose_t: Array[Transform3D] = []
# P5 straddlers
var _straddle_loose: ItemInstance
var _straddle_fixed: ItemInstance
var _straddle_top: ItemInstance
var _straddle_top_t: Transform3D
# Pushes
var _push_top: ItemInstance
var _push_base: ItemInstance
var _beside_top: ItemInstance
var _fall_top: ItemInstance
var _mix_base: ItemInstance


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		var tag := what.get_slice(" ", 0)
		_fails[tag] = int(_fails.get(tag, 0)) + 1
		print("FAIL ", what)


func _initialize() -> void:
	_steps = [_setup, _start,
		# S1 / S2 on P0: fixed column through the portal.
		_aim_second, _place_second, _aim_third, _turn_third, _place_third, _column_checks,
		# S3 negatives through P0.
		_neg_crate_aim, _neg_crate_check, _neg_snap_off_aim, _neg_no_destination, _neg_no_destination_check,
		# S6 removal through P0.
		_rem_look, _rem_e, _rem_mode, _rem_press, _rem_release,
		# S4 rotated / tilted exits and near the plane.
		func() -> void: _rot_spawn(1), func() -> void: _rot_aim(1), func() -> void: _rot_check(1),
		func() -> void: _rot_place(1),
		func() -> void: _rot_spawn(2), func() -> void: _rot_aim(2), func() -> void: _rot_check(2),
		func() -> void: _rot_place(2),
		func() -> void: _rot_spawn(3), func() -> void: _rot_aim(3), func() -> void: _rot_check(3),
		func() -> void: _rot_place(3),
		_near_aim, _near_place,
		# S1 LOOSE placement onto a fixed tyre through P2.
		_mix_aim, _mix_place, _mix_settled,
		# S4 straddlers on P5.
		_straddle_spawn, _straddle_fixed_aim, _straddle_fixed_place, _straddle_loose_aim, _straddle_loose_place,
		_straddle_settled,
		# S4P a rack straddling one-way A7, aimed at the part sticking out of B7.
		_protrude_spawn, _protrude_control_aim, _protrude_control, _protrude_check,
		# S1/S2/S5 loose column through P4.
		_loose_spawn, _loose_aim_second, _loose_place_second, _loose_aim_third, _loose_place_third,
		_loose_settled, _loose_e_take, _loose_after_take, _rem_loose_mode, _rem_loose_press, _rem_loose_release,
		# S5 pushed / falling.
		_push_spawn, _push_go, _push_check, _finish]


func _physics_process(_delta: float) -> bool:
	_frame += 1
	if _frame == 1 and not ItemPortalsBridge.available():
		print("Impossible Portals isn't in this project: nothing to check")
		print("RESULT: PASS")
		quit(0)
		return true
	if _wait > 0:
		_wait -= 1
		return false
	if _step >= _steps.size():
		return true
	_wait = 2
	_steps[_step].call()
	_step += 1
	return _step >= _steps.size()


# --- Setup ---------------------------------------------------------------------------

func _setup() -> void:
	var ground := StaticBody3D.new()
	_add_box(ground, Vector3.ZERO, Vector3(140, 1, ZSTEP * 8 + 40))
	ground.position = Vector3(25, -0.5, ZSTEP * 3.5)
	root.add_child(ground)
	var portal_script: Script = load("res://addons/impossible_portals/portal.gd")
	var exits: Array[Basis] = [
		Basis(Vector3.UP, PI), # P0 straight
		Basis.IDENTITY, # P1 half-turn map
		Basis(Vector3.UP, PI * 0.5), # P2 quarter-turn map
		Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, 0.3), # P3 tilted exit
		Basis(Vector3.UP, PI), # P4 loose column, push
		Basis(Vector3.UP, PI), # P5 straddlers
		Basis(Vector3.UP, PI), # P6 falling
		Basis(Vector3.UP, PI), # P7 straddling the entrance (one-way)
	]
	for k in exits.size():
		var a: Node3D = portal_script.new()
		a.set(&"size", Vector3(2, 2.5, 0.5))
		a.position = Vector3(0, 0, ZSTEP * k)
		root.add_child(a)
		var b: Node3D = portal_script.new()
		b.set(&"size", Vector3(2, 2.5, 0.5))
		b.transform = Transform3D(exits[k], Vector3(50, 0, ZSTEP * k))
		root.add_child(b)
		a.set(&"destination", b)
		# P7 is one-way, so the part of a body sticking out of B is proxied in
		# the world, where rays see it (through a two-way pair they don't: #38).
		if k != 7:
			b.set(&"destination", a)
		_a.append(a)
		_b.append(b)
	_api = (_a[0] as Object).has_method(&"intersect_segment")
	print("Impossible Portals %s" % ("with the #85-#88 API" if _api else "without the #85-#88 API (fallbacks)"))
	# P6: a pedestal in front of A.
	var pedestal := StaticBody3D.new()
	_add_box(pedestal, Vector3.ZERO, Vector3(0.8, 0.8, 0.8))
	pedestal.position = _near(6, Vector3(0, 0.4, 1.0))
	root.add_child(pedestal)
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
	# Through a portal the ray is longer than across a room.
	_carrier.place_distance = 4.0
	_carrier.reach = 4.0
	_carrier.removal_hold_time = 0.1
	_player.add_child(_carrier)
	_player.position = _near(0, STAND)
	root.add_child(_player)
	_tyre = _cylinder_def("tyre", 0.3, TYRE_H, PS.FIXED, [&"wheel"], [&"tyre"])
	_tyre_set = _cylinder_def("tyre", 0.3, TYRE_H, PS.LOOSE, [&"wheel"], [&"tyre"])
	_wheel_rack = _cylinder_def("wheel rack", 0.3, TYRE_H, PS.FIXED, [&"rack"], [&"wheel"])
	_plate = _cylinder_def("plate", 0.3, 0.05, PS.FIXED, [&"wheel"], [])
	_odd = _cylinder_def("odd", 0.3, TYRE_H, PS.FIXED, [&"odd"], [&"odd"])
	_crate = _cylinder_def("crate", 0.25, 0.5, PS.FIXED, [], [&"tyre"], false)


func _start() -> void:
	_kit = _carrier.kit
	expect(_kit != null and _kit.is_inside_tree(), "S0 an ItemKit was made")
	expect(_kit.passages.size() == 1 and _kit.passages[0] is ItemPortalPassage, "S0 the bridge added its passage")
	var base := _kit.spawn(_tyre, Transform3D(Basis(Vector3.UP, deg_to_rad(30)), _far(0, Vector3(0, 0, 1.6))), null, true)
	_column = [base]
	_wait = 10


# --- S1 / S2: fixed column through P0 ------------------------------------------------

func _aim_second() -> void:
	_stand(0)
	_hold_new(_tyre)
	_aim_far(0, _column[0].body.global_position + Vector3(0.12, TYRE_H, 0.08))


func _place_second() -> void:
	var base := _column[0]
	var spot := _carrier.placement_spot()
	expect(spot.get("stack") == base and spot.get("valid", false),
		"S1 through the portal, the second tyre snaps onto the first (%s, %s)" % [spot.get("stack"), spot.get("reason")])
	var want := Transform3D(base.body.global_basis, base.body.global_position + Vector3(0, TYRE_H, 0))
	expect((spot.get("transform", Transform3D()) as Transform3D).is_equal_approx(want),
		"S1 centred on top past B, lined up with the lower tyre (%s)" % spot.get("transform"))
	expect((spot.get("through", Transform3D()) as Transform3D).is_equal_approx(_map(0)), "S1 the spot's through is A's map")
	expect(spot.get("parent") == base and spot.get("host") == null, "S1 parent is the fixed tyre")
	expect(_carrier.prompt == "Click to stack the tyre on the tyre   |   R: turn", "S1 the stack prompt: '%s'" % _carrier.prompt)
	_click_place("S1")
	expect(_item.state == State.ATTACHED and _item.parent == base, "S1 the second tyre attached to the first past B")
	expect(_kit.transform_of(_item).is_equal_approx(want), "S1 it is where the ghost was")
	_column.append(_item)


func _aim_third() -> void:
	_hold_new(_tyre)
	# The bottom tyre's side facing B (the viewer's side).
	_aim_far(0, _far(0, Vector3(0, 0.1, 1.6 - 0.3)))


func _turn_third() -> void:
	var spot := _carrier.placement_spot()
	expect(spot.get("stack") == _column[1] and spot.get("valid", false),
		"S2 aimed through the portal at the bottom tyre, the third climbs onto the top one (%s)" % spot.get("stack"))
	_spot_t = spot.get("transform", Transform3D())
	_press("place_rotate")


func _place_third() -> void:
	var spot := _carrier.placement_spot()
	var t: Transform3D = spot.get("transform", Transform3D())
	expect(t.origin.is_equal_approx(_spot_t.origin), "S1 R keeps it centred on the column past B")
	expect(t.basis.is_equal_approx(_spot_t.basis * Basis(Vector3.UP, PI * 0.5)), "S1 R turns it a quarter about the column")
	_click_place("S1")
	expect(_item.state == State.ATTACHED and _item.parent == _column[1], "S2 the third tyre attached to the second")
	_column.append(_item)


func _column_checks() -> void:
	var b := _column[0].body.global_transform
	for i in _column.size():
		var t := _kit.transform_of(_column[i])
		expect(t.origin.is_equal_approx(b.origin + Vector3(0, TYRE_H * i, 0)),
			"S2 column member %d straight above the base (%s)" % [i, t.origin])
	expect(_kit.transform_of(_column[2]).basis.is_equal_approx(b.basis * Basis(Vector3.UP, PI * 0.5)),
		"S2 the top one stays turned")
	expect(ItemKit.members(_column[0]).size() == 3, "S2 one fixed group of three")


# --- S3: negatives through P0 ---------------------------------------------------------

func _neg_crate_aim() -> void:
	_hold_new(_crate)
	_aim_far(0, _kit.transform_of(_column[2]).origin + Vector3(0.1, TYRE_H, 0.05))


func _neg_crate_check() -> void:
	var top := _column[2]
	var spot := _carrier.placement_spot()
	var e := _carrier.eye_transform()
	var hit := ItemRay.cast(_kit, _kit.root_space, e.origin, e.origin - e.basis.z * 4.0, _carrier.exclude())
	expect(_kit.item_from_hit(hit) == top and (hit.through as Transform3D).is_equal_approx(_map(0)),
		"S3 the gaze reaches the top tyre through the portal")
	expect(not spot.has("stack") and spot.get("valid", false) and spot.get("parent") == top
		and (spot.transform as Transform3D).origin.is_equal_approx(hit.position),
		"S3 negative control: a non-stackable crate is placed where the ray hits past B, not centred")
	expect(_carrier.prompt.begins_with("Click to place the crate"), "S3 the plain place prompt: '%s'" % _carrier.prompt)
	_put_away()
	var tyre := ItemInstance.new(_tyre)
	for def in [_odd, _wheel_rack, _plate]:
		var other := ItemInstance.new(def)
		var s := _kit.spot_for(other, hit, Vector3.FORWARD, Vector3.UP)
		expect(not s.has("stack") and _kit.stack_spot(other, hit).is_empty(),
			"S3 negative control: a %s doesn't snap onto a tyre through the portal" % def.display_name)
	var off := hit.merged({snap_off = true})
	expect(not _kit.spot_for(tyre, off, Vector3.FORWARD, Vector3.UP).has("stack"),
		"S3 negative control: snap toggle off, no stack through the portal")
	expect(_kit.spot_for(tyre, hit, Vector3.FORWARD, Vector3.UP).get("stack") == top, "S3 control: a tyre does snap")


func _neg_snap_off_aim() -> void:
	# The carrier with its own snap toggle off, aiming through the portal.
	_hold_new(_tyre)
	_carrier.snap_enabled = false
	_aim_far(0, _kit.transform_of(_column[2]).origin + Vector3(0.1, TYRE_H, 0.05))


func _neg_no_destination() -> void:
	var spot := _carrier.placement_spot()
	expect(not spot.has("stack"), "S3 negative control: the carrier's snap toggle off, no stack through the portal")
	_carrier.snap_enabled = true
	_a[0].set(&"destination", null)


func _neg_no_destination_check() -> void:
	var spot := _carrier.placement_spot()
	expect(not spot.has("stack") and (spot.get("through", Transform3D()) as Transform3D).is_equal_approx(Transform3D.IDENTITY),
		"S3 negative control: A without a destination, the tyres past B aren't reached")
	_a[0].set(&"destination", _b[0])
	_put_away()


# --- S6: removal through P0 -------------------------------------------------------------

func _rem_look() -> void:
	_aim_far(0, _kit.transform_of(_column[2]).origin + Vector3(-0.05, TYRE_H * 0.5, 0) - (_b[0] as Node3D).global_basis.z * 0.3)


func _rem_e() -> void:
	var top := _column[2]
	expect(_carrier.aimed_item() == top, "S6 looking at the column's top through the portal (%s)" % _carrier.aimed_item())
	expect(_carrier._empty_hand_prompt(top).contains("tyre") and not _carrier._empty_hand_prompt(top).begins_with("E: pick up"),
		"S6 the removal hint, not E to pick up: '%s'" % _carrier._empty_hand_prompt(top))
	_press("interact")


func _rem_mode() -> void:
	expect(_carrier.held == null and _column[2].state == State.ATTACHED,
		"S6 negative control: E doesn't take a fixed tyre through the portal")
	_press_f()
	expect(_carrier.removing, "S6 removal mode on")


func _rem_press() -> void:
	_action("primary", true)
	_wait = 15


func _rem_release() -> void:
	_action("primary", false)
	var top := _column[2]
	expect(_carrier.held == top and top.state == State.HELD and ItemKit.members(_column[0]).size() == 2,
		"S6 removal mode takes the column's top off through the portal (state %d)" % top.state)
	expect(not _carrier.removing, "S6 removal mode off with a full hand")
	_put_away()
	_column.resize(2)


# --- S4: rotated and tilted exits -------------------------------------------------------

func _rot_spawn(k: int) -> void:
	var pos := _far_flat(k, Vector3(0.3, 0, 1.5))
	_base[k] = _kit.spawn(_tyre, Transform3D(Basis(Vector3.UP, 0.5 + 0.3 * k), pos), null, true)
	_wait = 4


func _rot_aim(k: int) -> void:
	_stand(k)
	_hold_new(_tyre)
	var base: ItemInstance = _base[k]
	_aim_far(k, base.body.global_position + Vector3(-0.1, TYRE_H, 0.06))


func _rot_check(k: int) -> void:
	var base: ItemInstance = _base[k]
	var spot := _carrier.placement_spot()
	var bt := base.body.global_transform
	# The carrier keeps its last R turn from one placement to the next.
	var turn: float = _carrier._turn
	var want := PM.stack_transform(_tyre, bt, _tyre, turn)
	var direct := _kit.spot_for(ItemInstance.new(_tyre), _ray_down(bt.origin + Vector3(0.05, 0, 0)), Vector3.FORWARD, Vector3.UP, turn)
	expect(spot.get("stack") == base and spot.get("valid", false),
		"S4 P%d: through the turned exit, the tyre snaps onto the fixed tyre (%s, '%s')" % [k, spot.get("stack"), spot.get("reason")])
	expect((spot.get("through", Transform3D()) as Transform3D).is_equal_approx(_map(k)), "S4 P%d: through is A's map" % k)
	expect((spot.get("transform", Transform3D()) as Transform3D).is_equal_approx(want),
		"S4 P%d: centred on top, lined up with the tyre, not the portal (%s vs %s)" % [k, spot.get("transform"), want])
	expect((direct.get("transform", Transform3D()) as Transform3D).is_equal_approx(want),
		"S4 P%d: control: the direct ray gives the same spot" % k)
	_spot_t = spot.get("transform", Transform3D())
	_press("place_rotate")


func _rot_place(k: int) -> void:
	var base: ItemInstance = _base[k]
	var spot := _carrier.placement_spot()
	var want := PM.stack_transform(_tyre, base.body.global_transform, _tyre, _carrier._turn)
	expect((spot.get("transform", Transform3D()) as Transform3D).basis.is_equal_approx(_spot_t.basis * Basis(Vector3.UP, PI * 0.5)),
		"S4 P%d: R turned it a quarter from the last spot" % k)
	expect((spot.get("transform", Transform3D()) as Transform3D).is_equal_approx(want)
		and (want.basis * Vector3.UP).is_equal_approx(Vector3.UP),
		"S4 P%d: R turns it about the tyre's (world-up) axis, not the portal's" % k)
	_click_place("S4")
	expect(_item.state == State.ATTACHED and _item.parent == base and _kit.transform_of(_item).is_equal_approx(want),
		"S4 P%d: attached where the ghost was" % k)


func _near_aim() -> void:
	# P1: a fixed tyre whose rim is 3 cm from B's plane.
	_near_plane = _kit.spawn(_tyre, Transform3D(Basis.IDENTITY, _far(1, Vector3(-0.55, 0, 0.33))), null, true)
	_stand(1)
	_hold_new(_tyre)
	_wait = 4
	_steps.insert(_step + 1, func() -> void: _aim_far(1, _far(1, Vector3(-0.5, TYRE_H, 0.3))))


func _near_place() -> void:
	var spot := _carrier.placement_spot()
	var want := PM.stack_transform(_tyre, _near_plane.body.global_transform, _tyre, 0.0)
	expect(spot.get("stack") == _near_plane and spot.get("valid", false)
		and (spot.get("transform", Transform3D()) as Transform3D).is_equal_approx(want),
		"S4 a fixed tyre 3 cm from B's plane: centred on it through the portal (%s, '%s')" % [spot.get("stack"), spot.get("reason")])
	_click_place("S4")
	expect(_item.parent == _near_plane and _kit.transform_of(_item).is_equal_approx(want), "S4 attached next to the plane")


# --- S1: LOOSE placement onto a fixed tyre (P2) -------------------------------------------

func _mix_aim() -> void:
	_mix_base = _kit.spawn(_tyre, Transform3D(Basis.IDENTITY, _far(2, Vector3(0.5, 0, 1.5))), null, true)
	_stand(2)
	_hold_new(_tyre_set)
	_wait = 4
	_steps.insert(_step + 1, func() -> void: _aim_far(2, _mix_base.body.global_position + Vector3(0, TYRE_H, 0)))


func _mix_place() -> void:
	var spot := _carrier.placement_spot()
	expect(spot.get("stack") == _mix_base and spot.get("parent") == _mix_base and _kit.places_loose(_item, spot),
		"S1 a LOOSE-placement tyre onto a fixed one through the quarter-turned portal: places loose (%s)" % spot.get("stack"))
	expect(_carrier.prompt == "Click to set the tyre down on the tyre   |   R: turn", "S1 set-down prompt: '%s'" % _carrier.prompt)
	_click_place("S1")
	expect(_item.state == State.LOOSE and _item.parent == null and _mix_base.children.is_empty(),
		"S1 set down loose on top as its own body")
	expect(_item.body.global_transform.is_equal_approx(_spot_t), "S1 at the stack spot")
	_wait = 60


func _mix_settled() -> void:
	expect(_item.body.global_position.distance_to(_spot_t.origin) < 0.02,
		"S1 the loose tyre settles on the fixed one past B (%.4f m off)" % _item.body.global_position.distance_to(_spot_t.origin))


# --- S4: straddlers on P5 -----------------------------------------------------------------

func _straddle_spawn() -> void:
	var bb: Basis = (_b[5] as Node3D).global_basis
	# Loose rack: origin 12 cm in front of B, 18 cm of it behind the plane.
	_straddle_loose = _kit.spawn(_wheel_rack, Transform3D(bb, _far(5, Vector3(0.4, 0, 0.12))))
	# Fixed tyre: origin 5 cm in front of B.
	_straddle_fixed = _kit.spawn(_tyre, Transform3D(bb, _far(5, Vector3(-0.4, 0, 0.05))), null, true)
	_wait = 40


func _straddle_fixed_aim() -> void:
	var tr := _traveler_of(_straddle_loose)
	var p := _straddle_loose.body.global_position
	print("  P5 loose rack after 40 frames at %s (B-local z %.3f), traveler %s, in a portal space: %s" % [
		p, ((_b[5] as Node3D).global_transform.affine_inverse() * p).z, tr != null,
		tr.call(&"is_in_portal_physics_space") if tr != null and tr.has_method(&"is_in_portal_physics_space") else "n/a"])
	expect(p.distance_to(_far(5, Vector3(0.4, 0, 0.12))) < 0.03, "S4 the loose rack rests straddling B's plane (%s)" % p)
	_stand(5)
	_hold_new(_tyre)
	_aim_far(5, _far(5, Vector3(-0.4, TYRE_H, 0.15)))


func _straddle_fixed_place() -> void:
	var spot := _carrier.placement_spot()
	var want := PM.stack_transform(_tyre, _straddle_fixed.body.global_transform, _tyre, 0.0)
	expect(spot.get("stack") == _straddle_fixed and spot.get("valid", false)
		and (spot.get("transform", Transform3D()) as Transform3D).is_equal_approx(want),
		"S4 a fixed tyre straddling B's plane: centred on it through the portal (%s, '%s', %s)" % [
			spot.get("stack"), spot.get("reason"), spot.get("transform")])
	_click_place("S4")
	expect(_item.parent == _straddle_fixed and _kit.transform_of(_item).is_equal_approx(want), "S4 attached on the straddler")


func _straddle_loose_aim() -> void:
	_hold_new(_tyre)
	_aim_far(5, _straddle_loose.body.global_position + Vector3(0, TYRE_H, 0) + (_b[5] as Node3D).global_basis.z * 0.05)


func _straddle_loose_place() -> void:
	var spot := _carrier.placement_spot()
	var want := PM.stack_transform(_wheel_rack, _straddle_loose.body.global_transform, _tyre, 0.0)
	expect(spot.get("stack") == _straddle_loose and spot.get("valid", false),
		"S4 a loose rack straddling B's plane takes a stack through the portal (%s, '%s', hit %s)" % [
			spot.get("stack"), spot.get("reason"), _kit.item_from_hit(spot.get("hit", {}))])
	expect((spot.get("transform", Transform3D()) as Transform3D).is_equal_approx(want),
		"S4 centred on the straddling rack (%s vs %s)" % [spot.get("transform"), want])
	if not spot.get("valid", false):
		_put_away()
		return
	_click_place("S4")
	_straddle_top = _item
	_straddle_top_t = _spot_t
	expect(_item.state == State.LOOSE and _item.body is RigidBody3D, "S4 its own loose body on the straddler")
	_wait = SETTLE_FRAMES


func _straddle_settled() -> void:
	if _straddle_top == null:
		expect(false, "S4 nothing was stacked on the straddling rack")
		return
	var off := _straddle_top.body.global_position.distance_to(_straddle_top_t.origin)
	var rb := _straddle_top.body as RigidBody3D
	expect(off < 0.02 and rb.linear_velocity.length() < 0.02,
		"S4 the tyre on the straddling rack settles where put (%.4f m off, v %.4f)" % [off, rb.linear_velocity.length()])
	var base_off := _straddle_loose.body.global_position.distance_to(_far(5, Vector3(0.4, 0, 0.12)))
	expect(base_off < 0.03, "S4 the straddling rack stays (%.4f m off)" % base_off)


# --- S4P: straddling the entrance, seen sticking out of the exit (P7) ------------------------

var _protruder: ItemInstance


func _protrude_spawn() -> void:
	# A loose rack 12 cm in front of A7, 18 cm of it behind A7's plane: that
	# part shows (and is proxied, in the world: A7 is one-way) in front of B7.
	_protruder = _kit.spawn(_wheel_rack, Transform3D((_a[7] as Node3D).global_basis, _near(7, Vector3(0.4, 0, 0.12))))
	_wait = 40


func _protrude_control_aim() -> void:
	var tr := _traveler_of(_protruder)
	print("  P7 rack at %s, in a portal space: %s" % [_protruder.body.global_position,
		tr.call(&"is_in_portal_physics_space") if tr != null and tr.has_method(&"is_in_portal_physics_space") else "n/a"])
	expect(_protruder.body.global_position.distance_to(_near(7, Vector3(0.4, 0, 0.12))) < 0.03,
		"S4P the rack rests straddling A7's plane (%s)" % _protruder.body.global_position)
	_stand(7)
	_hold_new(_tyre)
	_camera.look_at(_near(7, Vector3(0.4, TYRE_H, 0.25)))


func _protrude_control() -> void:
	var spot := _carrier.placement_spot()
	var want := PM.stack_transform(_wheel_rack, _protruder.body.global_transform, _tyre, _carrier._turn)
	expect(spot.get("stack") == _protruder and spot.get("valid", false)
		and (spot.get("transform", Transform3D()) as Transform3D).is_equal_approx(want),
		"S4P control: aimed at its part in front of A7 (no portal), it stacks (%s, '%s')" % [spot.get("stack"), spot.get("reason")])
	# Now from B7's front, at the part sticking out of B7.
	_player.position = _far(7, STAND)
	_camera.look_at(_far(7, Vector3(-0.4, TYRE_H, 0.08)))


func _protrude_check() -> void:
	# One-way A7 only: through a two-way pair this aim misses the proxy (#38).
	var spot := _carrier.placement_spot()
	var e := _carrier.eye_transform()
	var aimed := _far(7, Vector3(-0.4, TYRE_H, 0.08))
	var hit := ItemRay.cast(_kit, _kit.root_space, e.origin, e.origin - e.basis.z * 4.0, _carrier.exclude())
	expect(_kit.item_from_hit(hit) == _protruder and (hit.position as Vector3).distance_to(aimed) < 0.01,
		"S4P from B7's side the ray hits the part of the rack sticking out of B7, where aimed (%s)" % hit.get("position"))
	var want := PM.stack_transform(_wheel_rack, _protruder.body.global_transform, _tyre, _carrier._turn)
	expect(spot.get("stack") == _protruder and spot.get("valid", false)
		and (spot.get("transform", Transform3D()) as Transform3D).is_equal_approx(want),
		"S4P aimed at the part sticking out of B7, the tyre snaps centred onto the rack (%s, '%s')" % [
			spot.get("stack"), spot.get("reason")])
	_put_away()
	_kit.remove(_protruder)


# --- S1 / S2 / S5: loose column through P4 ------------------------------------------------

func _loose_spawn() -> void:
	var base := _kit.spawn(_wheel_rack, Transform3D(Basis(Vector3.UP, 0.3), _far(4, Vector3(0.5, 0, 1.3))))
	_loose = [base]
	_loose_t = []
	_wait = 40


func _loose_aim_second() -> void:
	var base := _loose[0]
	expect((base.body as RigidBody3D).linear_velocity.length() < 0.01, "S5 the loose rack rests past B")
	_loose_t = [base.body.global_transform]
	_stand(4)
	_hold_new(_tyre)
	_aim_far(4, base.body.global_position + Vector3(-0.1, TYRE_H, 0.05))


func _loose_place_second() -> void:
	var base := _loose[0]
	var spot := _carrier.placement_spot()
	expect(spot.get("stack") == base and spot.get("valid", false), "S1 through the portal, a tyre snaps onto the loose rack")
	expect(spot.get("parent") == null and _kit.places_loose(_item, spot), "S1 onto a loose item it's set down loose")
	expect(_carrier.prompt == "Click to set the tyre down on the wheel rack   |   R: turn",
		"S1 the set-down stack prompt: '%s'" % _carrier.prompt)
	_click_place("S1")
	_expect_loose_on(_item, base, "S1 the second loose tyre")


func _loose_aim_third() -> void:
	_hold_new(_tyre)
	_aim_far(4, _loose[0].body.global_position + Vector3(0, 0.1, 0) - (_b[4] as Node3D).global_basis.z * 0.3)


func _loose_place_third() -> void:
	var spot := _carrier.placement_spot()
	expect(spot.get("stack") == _loose[1] and spot.get("valid", false),
		"S2 through the portal, aimed at the loose rack's side, the third climbs (%s)" % spot.get("stack"))
	_click_place("S2")
	_expect_loose_on(_item, _loose[1], "S2 the third loose tyre")
	_wait = SETTLE_FRAMES


func _loose_settled() -> void:
	for i in _loose.size():
		var rb := _loose[i].body as RigidBody3D
		var off := rb.global_position.distance_to(_loose_t[i].origin)
		expect(off < 0.02 and rb.linear_velocity.length() < 0.02 and rb.angular_velocity.length() < 0.05,
			"S2 loose column member %d past B settled where put (%.4f m off)" % [i, off])
		expect(_traveler_of(_loose[i]) != null, "S5 loose column member %d has a Traveler" % i)
	_aim_far(4, _kit.transform_of(_loose[2]) * Vector3(0, TYRE_H * 0.5, 0) - (_b[4] as Node3D).global_basis.z * 0.25)


func _loose_e_take() -> void:
	var top := _loose[2]
	expect(_carrier.aimed_item() == top, "S5 looking at the top of the loose column through the portal (%s)" % _carrier.aimed_item())
	expect(_carrier._empty_hand_prompt(top) == "E: pick up the tyre", "S5 E picks it up ('%s')" % _carrier._empty_hand_prompt(top))
	_press("interact")
	expect(_carrier.held == top and top.state == State.HELD, "S5 E through the portal takes the top one off")
	_wait = 20


func _loose_after_take() -> void:
	for i in 2:
		var item := _loose[i]
		expect(item.state == State.LOOSE and item.body.global_position.distance_to(_loose_t[i].origin) < 0.02,
			"S5 loose column member %d stays after the top one is taken" % i)
	_put_away()
	_loose.resize(2)
	_loose_t.resize(2)


func _rem_loose_mode() -> void:
	_press_f()
	expect(_carrier.removing, "S6 removal mode on (P4)")
	_aim_far(4, _kit.transform_of(_loose[1]) * Vector3(0, TYRE_H * 0.5, 0) - (_b[4] as Node3D).global_basis.z * 0.25)


func _rem_loose_press() -> void:
	expect(_carrier.aimed_item() == _loose[1], "S6 looking at the loose tyre through the portal")
	expect(_kit.removal_reason(_loose[1]).reason_key == "ITEM_KIT_REASON_NOT_ON_ANYTHING", "S6 a loose tyre isn't on anything")
	_action("primary", true)
	_wait = 8


func _rem_loose_release() -> void:
	expect(_carrier.removal_target() == null and _carrier.held == null and _loose[1].state == State.LOOSE,
		"S6 negative control: removal mode starts no hold on a loose tyre through the portal")
	_action("primary", false)
	_press("place_cancel")
	# Out of the way of the stacks spawned next (the capsule would overlap them).
	_player.position = Vector3(-30, 0, -15)


# --- S5: pushed and falling through a portal -----------------------------------------------

func _push_spawn() -> void:
	var ab: Basis = (_a[4] as Node3D).global_basis
	_push_base = _kit.spawn(_wheel_rack, Transform3D(ab, _near(4, Vector3(0.6, 0, 1.0))))
	_push_top = _kit.spawn(_tyre, Transform3D(ab, _near(4, Vector3(0.6, TYRE_H, 1.0))))
	_kit.spawn(_wheel_rack, Transform3D(ab, _near(4, Vector3(4.0, 0, 1.0))))
	_beside_top = _kit.spawn(_tyre, Transform3D(ab, _near(4, Vector3(4.0, TYRE_H, 1.0))))
	var ab6: Basis = (_a[6] as Node3D).global_basis
	_kit.spawn(_wheel_rack, Transform3D(ab6, _near(6, Vector3(0, 0.8, 1.0))))
	_fall_top = _kit.spawn(_tyre, Transform3D(ab6, _near(6, Vector3(0, 0.8 + TYRE_H, 1.0))))
	_wait = 40


func _push_go() -> void:
	for it in [_push_top, _beside_top]:
		var t := it as ItemInstance
		expect(t.state == State.LOOSE and t.body.global_position.y > TYRE_H - 0.02, "S5 a loose tyre rests on its rack before the push")
		(t.body as RigidBody3D).linear_velocity = (_a[4] as Node3D).global_basis * Vector3(0, 0, -7)
	expect(_fall_top.body.global_position.y > 0.95, "S5 the tyre rests on the rack on the pedestal")
	(_fall_top.body as RigidBody3D).linear_velocity = (_a[6] as Node3D).global_basis * Vector3(0, 0, -4)
	_wait = 150


func _push_check() -> void:
	for pair in [[_push_top, 4, "pushed off its rack"], [_fall_top, 6, "falling off the pedestal"]]:
		var item: ItemInstance = pair[0]
		var k: int = pair[1]
		var p := item.body.global_position if is_instance_valid(item.body) else Vector3.INF
		var local := (_b[k] as Node3D).global_transform.affine_inverse() * p
		expect(p.x > 45.0 and local.z > 0.2 and p.y < 0.35,
			"S5 the tyre %s went through A and came out of B, on the floor there (%s, B-local %s)" % [pair[2], p, local])
		var alive := is_instance_valid(item.body)
		expect(alive and item.state == State.LOOSE and not item.pinned and item.parent == null and item.body is RigidBody3D
			and item in _kit.items and item.space == _kit.root_space,
			"S5 it is an ordinary loose item after the crossing (%s)" % pair[2])
		expect(alive and _traveler_of(item) != null, "S5 it still has its Traveler (%s)" % pair[2])
		expect(alive and _kit.transform_of(item).is_equal_approx(item.body.global_transform),
			"S5 transform_of() follows its body (%s)" % pair[2])
	expect(_body_pos(_push_base).x < 5.0, "S5 the rack it was on stays this side")
	expect(_body_pos(_beside_top).x < 10.0,
		"S5 negative control: pushed beside A, it stays this side (%s)" % _body_pos(_beside_top))
	for i in _loose.size():
		var off := _body_pos(_loose[i]).distance_to(_loose_t[i].origin)
		expect(off < 0.02, "S5 the loose column next to B stays put while the tyre comes out (member %d, %.4f m off)" % [i, off])


func _finish() -> void:
	ItemVisualsDefault.clear_cache()
	for s in ["S1", "S2", "S3", "S4", "S4P", "S5", "S6"]:
		print("SCENARIO %s: %s" % [s, "PASS" if int(_fails.get(s, 0)) == 0 else "FAIL (%d)" % _fails[s]])
	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	for n in root.get_children():
		n.queue_free()
	quit(1 if bad > 0 else 0)


# --- Helpers ----------------------------------------------------------------------------

func _map(k: int) -> Transform3D:
	return ItemPortalPassage.through_map(_a[k])


func _near(k: int, local: Vector3) -> Vector3:
	return (_a[k] as Node3D).global_transform * local


func _far(k: int, local: Vector3) -> Vector3:
	return (_b[k] as Node3D).global_transform * local


# A point on the floor past B: `local.x` across, `local.z` out from B's
# bottom edge, `local.y` up, along B's facing flattened (for a tilted B).
func _far_flat(k: int, local: Vector3) -> Vector3:
	var b := (_b[k] as Node3D).global_transform
	var fwd := Vector3(b.basis.z.x, 0, b.basis.z.z).normalized()
	var side := Vector3.UP.cross(fwd).normalized()
	return b.origin + side * -local.x + fwd * local.z + Vector3.UP * local.y


func _stand(k: int) -> void:
	_player.position = _near(k, STAND)


# Points the camera, through A, at `p` past B.
func _aim_far(k: int, p: Vector3) -> void:
	_camera.look_at(_map(k).affine_inverse() * p)


func _hold_new(def: ItemDefinition) -> void:
	_item = _kit.spawn(def, Transform3D(Basis.IDENTITY, Vector3(-30, -20, -15)))
	_carrier.take(_item)
	_press_f()
	expect(_carrier.placing, "S0 placement mode on for the %s" % def.display_name)


func _click_place(tag: String) -> void:
	var ghost := _kit.owned_ghost(_carrier.ghost_owner())
	_spot_t = _carrier.placement_spot().get("transform", Transform3D())
	expect(ghost != null and ghost.global_position.distance_to(_spot_t.origin) < 0.001
		and ghost.global_basis.is_equal_approx(_spot_t.basis), "%s the ghost is at the spot past B" % tag)
	_press("primary")
	expect(_carrier.held == null and not _carrier.placing, "%s the hand let go" % tag)


func _expect_loose_on(item: ItemInstance, below: ItemInstance, what: String) -> void:
	expect(item.state == State.LOOSE and item.parent == null and below.children.is_empty()
		and item.body is RigidBody3D and item.body != below.body, "%s: its own loose body, not attached" % what)
	if item.body is RigidBody3D:
		var rb := item.body as RigidBody3D
		expect(rb.global_transform.is_equal_approx(_spot_t) and not item.pinned and not rb.freeze,
			"%s: at the spot, not pinned" % what)
		var b := below.body.global_transform
		expect(Vector2(rb.global_position.x, rb.global_position.z).distance_to(Vector2(b.origin.x, b.origin.z)) < 0.005,
			"%s: centred over the one below" % what)
	_loose.append(item)
	_loose_t.append(_spot_t)


# Where an item's body is, or INF if it has none (so a check fails cleanly).
func _body_pos(item: ItemInstance) -> Vector3:
	return item.body.global_position if item != null and is_instance_valid(item.body) else Vector3.INF


func _traveler_of(item: ItemInstance) -> Node:
	if item == null or not is_instance_valid(item.body):
		return null
	for child in item.body.get_children():
		if child.has_meta(ItemPortalsBridge.TRAVELER_META):
			return child
	return null


func _ray_down(at: Vector3) -> Dictionary:
	return _kit.root_space.cast(at + Vector3(0, 3, 0), at - Vector3(0, 1, 0), [], 0xFFFFFFFF)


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
	_action(verb, true)
	_action(verb, false)


func _action(verb: String, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = ItemKitSettings.action(verb)
	ev.pressed = pressed
	root.push_input(ev)


func _cylinder_def(display_name: String, radius: float, height: float, state: ItemDefinition.PlacementState,
		tags: Array[StringName], stack_tags: Array[StringName], stackable := true) -> ItemDefinition:
	var def := ItemDefinition.new()
	def.display_name = display_name
	def.id_override = StringName(display_name.replace(" ", "_"))
	def.placement_state = state
	def.mass = 5.0
	def.tags = tags
	def.stackable = stackable
	def.stack_tags = stack_tags
	var model := Node3D.new()
	var body := StaticBody3D.new()
	model.add_child(body)
	body.owner = model
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = height
	shape.shape = cyl
	shape.position.y = height * 0.5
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
