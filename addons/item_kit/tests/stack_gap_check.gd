extends SceneTree
## Taking an item out of the middle of a stack (issue #40), headless, with
## real physics and an ItemCarrier on a CharacterBody3D player driven
## through the viewport's input (root.push_input), plus direct kit calls.
## - Fixed column of four tyres (the third turned): removal mode (F, hold
##   primary) on the second takes only it into the hand; the third and
##   fourth settle down by one tyre, attached to the first, centred, in
##   order, turns kept: three neatly stacked, no gap (the ray finds the top
##   where it now is). Taking the top off is unchanged; taking the bottom
##   (the group root) off leaves the next one as a fixed group in its place.
## - Mixed heights: a tall drum taken out of a tyre column moves what's above
##   down by the drum's height, not a tyre's.
## - A dropped (loose) group with attached members closes its gap too.
## - Opt-in: a crate whose definition has close_gap_on_removal leaves the
##   crate resting on its top on the crate below; a sign hung on its side
##   still comes off with it.
## - Loose stacks (physics only), once per pick-up path (#39: E with
##   pick_up_with interact, a click with primary, a click with both): the
##   pick-up on the middle of a loose column takes
##   only that tyre; the kit doesn't move the one above (same body, same
##   place that frame), which then drops into the gap under gravity, still
##   its own loose body.
## - Hosts: an ItemMountHost's mounted column: taking out the middle closes
##   the gap (the host draws the group again), taking the bottom hands the
##   point to the next one. A host of its own that calls close_stack_gap()
##   in remove_item() gets the same; one that doesn't keeps the old rule (the
##   kit closes no gap for a mounted group). closed_gap_transform() maths.
## Negative controls: E with pick_up_with primary and a primary click on a
## fixed stack member take nothing; a non-stackable crate in the middle comes off with
## the one on it (no opt-in); a stackable tyre placed off-centre isn't a
## stack member; a tyre the lower one's stack_tags don't take isn't either;
## a host's can_remove() refusal and remove_item() false change nothing;
## close_stack_gap() on a held item or one with nothing stacked does nothing;
## take_off() refuses a loose stack member; old definitions load with
## close_gap_on_removal off.
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/stack_gap_check.gd

const State = ItemInstance.State
const PS = ItemDefinition.PlacementState
const PM = preload("res://addons/item_kit/geometry/placement_math.gd")
const COLUMN_POINT := Vector3(0, 0, -1.8)
const LOOSE_POINT := Vector3(1.2, 0, -1.6)
const TYRE_H := 0.2
const DRUM_H := 0.35
const CRATE_H := 0.4

var bad := 0
var _kit: ItemKit
var _carrier: ItemCarrier
var _camera: Camera3D
var _player: CharacterBody3D
var _tyre: ItemDefinition # stacks tyres and drums
var _drum: ItemDefinition # tall, stacks tyres
var _odd: ItemDefinition # stackable, tyres don't take it
var _crate: ItemDefinition # not stackable
var _slide_crate: ItemDefinition # not stackable, close_gap_on_removal
var _sign: ItemDefinition # wall item
var _rack: ItemDefinition # loose base, takes tyres
var _column: Array[ItemInstance] = []
var _base_t: Transform3D
var _removed: Array = []
var _steps: Array[Callable] = []
var _step := 0
var _wait := 0


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _initialize() -> void:
	_steps = [_setup, _start, _data, _build_column, _aim_second, _hold_second, _column_closed,
		_top_unchanged, _root_removal, _mixed_heights, _loose_group, _non_stack, _opt_in,
		_loose_setup, _loose_take_middle, _loose_settle,
		_host_setup, _host_stack, _host_middle, _host_bottom, _own_hosts, _negatives, _finish]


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
	_carrier.item_removed_by_hand.connect(func(item: ItemInstance) -> void: _removed.append(item))
	_wait = 4


# --- Data / maths ---------------------------------------------------------------------

func _data() -> void:
	expect(not ItemDefinition.new().close_gap_on_removal, "close_gap_on_removal off by default")
	for file in ["ball", "crate", "sign"]:
		var path := "res://addons/item_kit/demo/items/%s.tres" % file
		var old := load(path) as ItemDefinition
		expect(old != null and not old.close_gap_on_removal, "%s.tres loads unchanged, close_gap_on_removal off" % file)
	var removed_t := Transform3D(Basis(Vector3.RIGHT, 0.3), Vector3(1, 2, 3))
	var above_t := removed_t * Transform3D(Basis(Vector3.UP, 0.5), Vector3(0, TYRE_H, 0))
	var closed := ItemKit.closed_gap_transform(_tyre, removed_t, above_t)
	expect(closed.origin.is_equal_approx(removed_t.origin) and closed.basis.is_equal_approx(above_t.basis),
		"closed_gap_transform(): what was on top takes the removed item's place, turn kept")
	expect(ItemKit.closed_gap_transform(_drum, Transform3D.IDENTITY, Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)))
		.origin.is_equal_approx(Vector3(0, 1 - DRUM_H, 0)), "closed_gap_transform(): down by the removed item's height")
	expect(ItemKit.closed_gap_transform(null, removed_t, above_t) == above_t, "negative control: no definition, no move")


# --- Fixed column of four ---------------------------------------------------------------

func _build_column() -> void:
	_base_t = Transform3D(Basis(Vector3.UP, deg_to_rad(30)), COLUMN_POINT)
	_column = _fixed_column(_base_t, [_tyre, _tyre, _tyre, _tyre], [0.0, 0.0, PI * 0.5, 0.0])
	_wait = 3


func _aim_second() -> void:
	expect(ItemKit.members(_column[0]).size() == 4, "a fixed column of four")
	for i in range(1, 4):
		expect(ItemKit.is_stack_member(_column[i]), "column member %d is a stack member" % i)
	expect(not ItemKit.is_stack_member(_column[0]), "the root isn't (nothing below)")
	expect(_same(_kit.stack_gap_items(_column[1]), [_column[2]]), "the second has the third stacked on it")
	_carrier.removal_hold_time = 0.05
	_camera.look_at(_kit.transform_of(_column[1]) * Vector3(0, TYRE_H * 0.5, 0.3))
	# Negative control (#39): picking up with primary takes loose items only.
	_carrier.pick_up_with = "primary"
	_press("primary")
	expect(_carrier.held == null and ItemKit.members(_column[0]).size() == 4,
		"negative control: a primary click (pick_up_with primary) doesn't take a fixed stack member")
	# Removal mode still owns primary with pick-up on primary too.
	_carrier.pick_up_with = "both"
	_press_f()
	expect(_carrier.removing, "removal mode on")


func _hold_second() -> void:
	expect(_carrier.removal_target() == _column[1] or _carrier.aimed_item() == _column[1],
		"looking at the second tyre (%s)" % _carrier.aimed_item())
	_primary(true)
	_wait = 12
	_steps.insert(_step + 1, func() -> void: _primary(false))


func _column_closed() -> void:
	var c := _column
	expect(_carrier.held == c[1] and c[1].state == State.HELD and c[1].carrier == _carrier.hand,
		"the second tyre is in the hand")
	expect(_removed == [c[1]], "item_removed_by_hand fired for it")
	expect(c[1].children.is_empty() and ItemKit.members(c[1]).size() == 1, "only it came off")
	expect(c[0].state == State.FIXED and ItemKit.members(c[0]).size() == 3, "a fixed group of three is left")
	expect(c[2].parent == c[0] and c[3].parent == c[2] and c[2].state == State.ATTACHED,
		"the third re-attached to the first, the fourth still on the third")
	var b := c[0].body.global_transform
	expect(_kit.transform_of(c[2]).origin.is_equal_approx(b.origin + Vector3(0, TYRE_H, 0))
		and _kit.transform_of(c[3]).origin.is_equal_approx(b.origin + Vector3(0, TYRE_H * 2, 0)),
		"moved down by one tyre, centred: no gap (%s, %s)" % [_kit.transform_of(c[2]).origin, _kit.transform_of(c[3]).origin])
	expect(_kit.transform_of(c[2]).basis.is_equal_approx(b.basis * Basis(Vector3.UP, PI * 0.5))
		and _kit.transform_of(c[3]).basis.is_equal_approx(b.basis * Basis(Vector3.UP, PI * 0.5)), "turns kept")
	expect(ItemKit.is_stack_member(c[2]) and ItemKit.is_stack_member(c[3]), "still stack members")
	var top := _ray_down(b.origin + Vector3(0.05, 0, 0))
	expect(_kit.item_from_hit(top) == c[3] and absf((top.position as Vector3).y - (b.origin.y + TYRE_H * 3)) < 0.01,
		"the ray finds the top where it is now (y %.3f)" % (top.position as Vector3).y)
	_put_away()
	_carrier.pick_up_with = "inherit"
	_column = [c[0], c[2], c[3]]


func _top_unchanged() -> void:
	var top := _column[2]
	var below_t := _kit.transform_of(_column[1])
	expect(_kit.stack_gap_items(top).is_empty(), "nothing stacked on the top one")
	expect(_carrier.take_off(top) and _carrier.held == top and ItemKit.members(_column[0]).size() == 2,
		"taking the top off: as before")
	expect(_kit.transform_of(_column[1]).is_equal_approx(below_t), "the rest didn't move")
	_put_away()


func _root_removal() -> void:
	var base := _column[0]
	var second := _column[1]
	var b := base.body.global_transform
	expect(_carrier.take_off(base) and _carrier.held == base and base.children.is_empty(),
		"taking the bottom off takes only it")
	expect(second.parent == null and second.state == State.FIXED and is_instance_valid(second.body)
		and second.body.global_transform.origin.is_equal_approx(b.origin)
		and second.body.global_transform.basis.is_equal_approx(b.basis * Basis(Vector3.UP, PI * 0.5)),
		"the next one is a fixed group of its own in its place")
	_put_away()
	_kit.remove(second)


func _mixed_heights() -> void:
	var t := Transform3D(Basis.IDENTITY, Vector3(-1.2, 0, -1.8))
	var col := _fixed_column(t, [_tyre, _drum, _tyre, _tyre], [0.0, 0.0, 0.0, 0.0])
	expect(_kit.take_off(col[1], _carrier.hand), "the drum comes out")
	expect(_kit.transform_of(col[2]).origin.is_equal_approx(t.origin + Vector3(0, TYRE_H, 0))
		and _kit.transform_of(col[3]).origin.is_equal_approx(t.origin + Vector3(0, TYRE_H * 2, 0)),
		"what was above moved down by the drum's height")
	_kit.remove(col[1])
	_kit.remove(col[0])


func _loose_group() -> void:
	var t := Transform3D(Basis.IDENTITY, Vector3(-2.5, 0, -2.5))
	var col := _fixed_column(t, [_tyre, _tyre, _tyre], [0.0, 0.0, 0.0])
	_kit.pick_up(col[0], _carrier.hand)
	_kit.drop(col[0], t)
	expect(col[0].state == State.LOOSE and col[1].state == State.ATTACHED, "a loose group of three")
	expect(_kit.take_off(col[1], _carrier.hand) and col[2].parent == col[0]
		and ItemKit.chain_of(col[2]).origin.is_equal_approx(Vector3(0, TYRE_H, 0)),
		"the middle of a loose group comes out, the top settles into its place in the group")
	_kit.remove(col[1])
	_kit.remove(col[0])


# --- Non-stack attachments and the opt-in --------------------------------------------

func _non_stack() -> void:
	# Non-stackable crates (negative control: today's rule).
	var t := Transform3D(Basis.IDENTITY, Vector3(2.5, 0, -3))
	var base := _kit.spawn(_crate, t, null, true)
	var mid := _attach_new(_crate, base, t * Transform3D(Basis.IDENTITY, Vector3(0, CRATE_H, 0)))
	var top := _attach_new(_crate, mid, t * Transform3D(Basis.IDENTITY, Vector3(0, CRATE_H * 2, 0)))
	expect(not ItemKit.is_stack_member(top) and _kit.stack_gap_items(mid).is_empty(),
		"negative control: a crate on a crate isn't stacked")
	expect(_kit.take_off(mid, _carrier.hand) and top.parent == mid and top.state == State.ATTACHED
		and base.children.is_empty(), "negative control: a crate out of the middle comes off with the one on it")
	_kit.remove(mid)
	_kit.remove(base)
	# A stackable tyre off-centre on a tyre: just resting there.
	var tt := Transform3D(Basis.IDENTITY, Vector3(3.5, 0, -3))
	var lower := _kit.spawn(_tyre, tt, null, true)
	var middle := _attach_new(_tyre, lower, tt * Transform3D(Basis.IDENTITY, Vector3(0, TYRE_H, 0)))
	var off := _attach_new(_tyre, middle, tt * Transform3D(Basis.IDENTITY, Vector3(0.08, TYRE_H * 2, 0)))
	expect(ItemKit.is_stack_member(middle) and not ItemKit.is_stack_member(off),
		"negative control: an off-centre tyre isn't a stack member")
	# A stackable item the tyre's stack_tags don't take.
	var odd := _attach_new(_odd, middle, tt * Transform3D(Basis.IDENTITY, Vector3(0, TYRE_H * 2, 0)))
	expect(not ItemKit.is_stack_member(odd), "negative control: one the stack_tags don't take isn't a stack member")
	expect(_kit.take_off(middle, _carrier.hand) and off.parent == middle and odd.parent == middle,
		"so both come off with the tyre under them")
	_kit.remove(middle)
	_kit.remove(lower)


func _opt_in() -> void:
	var t := Transform3D(Basis(Vector3.UP, 0.4), Vector3(2.5, 0, 2))
	var base := _kit.spawn(_crate, t, null, true)
	var mid := _attach_new(_slide_crate, base, t * Transform3D(Basis.IDENTITY, Vector3(0, CRATE_H, 0)))
	var top_t := t * Transform3D(Basis(Vector3.UP, 0.2), Vector3(0.05, CRATE_H * 2, -0.04))
	var top := _attach_new(_crate, mid, top_t)
	# A sign on the opted-in crate's side (its origin isn't on the top face).
	var sign_t := t * Transform3D(Basis.IDENTITY, Vector3(0, CRATE_H * 1.5, 0.25))
	var hung := _attach_new(_sign, mid, sign_t)
	expect(_same(_kit.stack_gap_items(mid), [top]), "opted in: what rests on its top stays, the sign doesn't")
	expect(_kit.take_off(mid, _carrier.hand), "the opted-in crate comes out")
	expect(top.parent == base and hung.parent == mid, "the crate on it settles onto the one below; the sign comes along")
	var want := top_t.translated(-(t.basis * Vector3(0, CRATE_H, 0)))
	expect(_kit.transform_of(top).is_equal_approx(want), "down by its height, where it was across (%s)" % _kit.transform_of(top).origin)
	_kit.remove(mid)
	_kit.remove(base)


# --- Loose stack (physics only) --------------------------------------------------------

var _loose: Array[ItemInstance] = []
var _loose_top_t: Transform3D
var _loose_top_body: Node
var _far: ItemInstance
# Each loose round: [pick_up_with, the action that picks up].
const LOOSE_ROUNDS := [["interact", "interact"], ["primary", "primary"], ["both", "primary"]]
var _round := 0


func _loose_setup() -> void:
	var rack := _kit.spawn(_rack, Transform3D(Basis.IDENTITY, LOOSE_POINT))
	var t1 := PM.stack_transform(_rack, rack.body.transform, _tyre)
	var t2 := PM.stack_transform(_tyre, t1, _tyre)
	_loose = [rack, _kit.spawn(_tyre, t1), _kit.spawn(_tyre, t2)]
	_far = _kit.spawn(_tyre, Transform3D(Basis.IDENTITY, LOOSE_POINT + Vector3(0.9, 0, 0)))
	_wait = 90


func _loose_take_middle() -> void:
	var mid := _loose[1]
	var top := _loose[2]
	expect(top.state == State.LOOSE and top.parent == null and mid.children.is_empty(), "loose members are separate bodies")
	expect(not _kit.take_off(mid, _carrier.hand) and mid.state == State.LOOSE,
		"negative control: take_off() refuses a loose stack member")
	expect((top.body as RigidBody3D).sleeping and (_far.body as RigidBody3D).sleeping,
		"the loose tyres rest asleep (the top one needs waking to fall)")
	_loose_top_t = top.body.global_transform
	_loose_top_body = top.body
	# Its near face, half way up (aiming at its middle the ray would clip the top one).
	var mid_at := _kit.transform_of(mid).origin + Vector3(0, TYRE_H * 0.5, 0)
	var toward := _camera.global_position - mid_at
	toward.y = 0.0
	_camera.look_at(mid_at + toward.normalized() * 0.28)
	expect(_carrier.aimed_item() == mid, "looking at the loose middle tyre (%s; at %s, %s, %s)" % [_carrier.aimed_item(),
		_kit.transform_of(_loose[0]).origin, _kit.transform_of(mid).origin, _kit.transform_of(top).origin])
	var mode: String = LOOSE_ROUNDS[_round][0]
	var verb: String = LOOSE_ROUNDS[_round][1]
	_carrier.pick_up_with = mode
	if mode == "primary":
		_press("interact")
		expect(_carrier.held == null and mid.state == State.LOOSE,
			"negative control: with pick_up_with primary, E doesn't pick up")
	_press(verb)
	expect(_carrier.held == mid and mid.state == State.HELD and ItemKit.members(mid).size() == 1,
		"%s (pick_up_with %s) takes only the middle tyre" % [verb, mode])
	expect(top.state == State.LOOSE and top.body == _loose_top_body
		and top.body.global_transform.is_equal_approx(_loose_top_t),
		"the kit leaves the top one alone: same body, same place")
	_wait = 90


func _loose_settle() -> void:
	var top := _loose[2]
	var rack := _loose[0]
	expect(top.state == State.LOOSE and top.parent == null and top.body == _loose_top_body,
		"the top one is still its own loose body")
	var y := (top.body as Node3D).global_position.y
	expect(y < _loose_top_t.origin.y - TYRE_H * 0.5, "round %d: it dropped into the gap under gravity (y %.3f)" % [_round, y])
	expect(rack.state == State.LOOSE and rack.children.is_empty(), "the rack is untouched")
	expect((_far.body as RigidBody3D).sleeping and _far.body.global_position.distance_to(LOOSE_POINT + Vector3(0.9, 0, 0)) < 0.01,
		"negative control: a sleeping tyre not touching it isn't woken")
	_put_away()
	for item in [_loose[0], _loose[2], _far]:
		_kit.remove(item)
	_carrier.pick_up_with = "inherit"
	_round += 1
	if _round < LOOSE_ROUNDS.size():
		_steps.insert(_step + 1, _loose_setup)
		_steps.insert(_step + 2, _loose_take_middle)
		_steps.insert(_step + 3, _loose_settle)


# --- Hosts ------------------------------------------------------------------------------

var _truck: StaticBody3D
var _host: ItemMountHost
var _point: ItemMountPoint
var _mcol: Array[ItemInstance] = []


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
	_truck.add_child(_host)
	root.add_child(_truck)
	var base := _kit.spawn(_tyre, Transform3D(Basis.IDENTITY, Vector3(0, -30, 0)))
	_mcol = [base]
	_wait = 3
	_steps.insert(_step + 1, func() -> void: expect(_host.mount_item(base, _point), "the host mounts a tyre"))


func _host_stack() -> void:
	var held := _kit.spawn_held(_tyre, _carrier.hand)
	var spot := _kit.spot_for(held, _ray_down(_point.global_position + Vector3(0.05, 0, 0)), Vector3.FORWARD, Vector3.UP)
	expect(spot.get("host") == _host and spot.get("stack") == _mcol[-1] and spot.get("valid", false),
		"mounted stack spot %d" % _mcol.size())
	_kit.place(held, spot)
	_mcol.append(held)
	if _mcol.size() < 4:
		_steps.insert(_step + 1, _host_stack)
	else:
		expect(ItemKit.members(_mcol[0]).size() == 4, "a mounted column of four")


func _host_middle() -> void:
	var c := _mcol
	expect(_kit.take_off(c[1], _carrier.hand) and c[1].state == State.HELD and c[1].children.is_empty(),
		"the host's second tyre comes out alone")
	expect(c[2].parent == c[0] and c[3].parent == c[2] and ItemKit.members(c[0]).size() == 3,
		"the rest stay mounted, re-attached")
	expect(ItemKit.chain_of(c[2]).origin.is_equal_approx(Vector3(0, TYRE_H, 0))
		and ItemKit.chain_of(c[3]).origin.is_equal_approx(Vector3(0, TYRE_H * 2, 0)), "no gap")
	_steps.insert(_step + 1, func() -> void:
		var top := _ray_down(_point.global_position + Vector3(0.05, 0, 0))
		var want_y := (_point.global_transform * Vector3(0, TYRE_H * 3, 0)).y
		expect(_kit.item_from_hit(top) == c[3] and absf((top.position as Vector3).y - want_y) < 0.01,
			"the host drew it again: the ray finds the top at three tyres (%.3f vs %.3f)" % [(top.position as Vector3).y, want_y]))
	_kit.remove(c[1])
	_mcol = [c[0], c[2], c[3]]


func _host_bottom() -> void:
	var c := _mcol
	expect(_kit.take_off(c[0], _carrier.hand) and c[0].state == State.HELD and c[0].children.is_empty(),
		"the bottom tyre comes off the point alone")
	expect(c[1].parent == null and c[1].state == State.MOUNTED and c[1].host == _host and _point.occupant == c[1]
		and c[1] in _host.mounted_items() and c[2].parent == c[1], "the next one takes the point, the top still on it")
	_kit.remove(c[0])
	_wait = 3
	_steps.insert(_step + 1, func() -> void:
		var top := _ray_down(_point.global_position + Vector3(0.05, 0, 0))
		var want_y := (_point.global_transform * Vector3(0, TYRE_H * 2, 0)).y
		expect(_kit.item_from_hit(top) == c[2] and absf((top.position as Vector3).y - want_y) < 0.01,
			"drawn on the point: two tyres high")
		_kit.remove(c[1])
		# Negative control: a point that won't take the next one (a drum on a
		# wheel point) keeps the old rule.
		var tyre := _kit.spawn(_tyre, Transform3D(Basis.IDENTITY, Vector3(0, -30, 0)))
		expect(_host.mount_item(tyre, _point), "a tyre on the free point")
		_mcol = [tyre])
	_steps.insert(_step + 2, func() -> void:
		var drum := _kit.spawn_held(_drum, _carrier.hand)
		var spot := _kit.spot_for(drum, _ray_down(_point.global_position + Vector3(0.05, 0, 0)), Vector3.FORWARD, Vector3.UP)
		expect(spot.get("stack") == _mcol[0] and spot.get("valid", false), "a drum stacks on the mounted tyre")
		_kit.place(drum, spot)
		expect(_kit.take_off(_mcol[0], _carrier.hand) and drum.parent == _mcol[0] and _point.occupant == null,
			"negative control: the point doesn't take the drum, so it comes off with the tyre")
		_kit.remove(_mcol[0]))


# Hosts of their own: one calling close_stack_gap(), one not.
func _own_hosts() -> void:
	for closes in [true, false]:
		var host := _GateHost.new(_kit, closes)
		var col := _mounted_column(host, 3)
		expect(_kit.take_off(col[1], _carrier.hand) and host.removed == [col[1]], "host %s: remove_item() asked" % closes)
		if closes:
			expect(col[2].parent == col[0] and ItemKit.chain_of(col[2]).origin.is_equal_approx(Vector3(0, TYRE_H, 0))
				and _same(host.moved, [col[2]]), "a host calling close_stack_gap(): the gap closes")
		else:
			expect(col[2].parent == col[1] and ItemKit.members(col[0]).size() == 1,
				"negative control: a host not calling it keeps the old rule (no gap closing for mounted groups)")
		_kit.remove(col[1])
		_kit.remove(col[0])
	# Refusals change nothing.
	var refusing := _GateHost.new(_kit, true)
	refusing.refuse = true
	var col2 := _mounted_column(refusing, 3)
	expect(not _kit.take_off(col2[1], _carrier.hand) and col2[2].parent == col2[1] and col2[1].parent == col2[0],
		"negative control: can_remove() refusing changes nothing")
	refusing.refuse = false
	refusing.keep = true
	expect(not _kit.take_off(col2[1], _carrier.hand) and col2[2].parent == col2[1] and col2[1].state == State.ATTACHED,
		"negative control: remove_item() false changes nothing")
	_kit.remove(col2[0])


func _negatives() -> void:
	var held := _kit.spawn_held(_tyre, _carrier.hand)
	var on := ItemInstance.new(_tyre)
	held.children.append(on)
	on.parent = held
	on.rel = PM.stack_transform(_tyre, Transform3D.IDENTITY, _tyre)
	expect(ItemKit.is_stack_member(on) and _kit.close_stack_gap(held).is_empty() and on.parent == held,
		"negative control: close_stack_gap() does nothing to a held item")
	held.children.clear()
	on.parent = null
	_kit.remove(held)
	var lone := _kit.spawn(_tyre, Transform3D(Basis.IDENTITY, Vector3(4, 0, 4)), null, true)
	expect(_kit.close_stack_gap(lone).is_empty() and lone.state == State.FIXED, "negative control: nothing stacked, nothing moves")
	expect(_kit.close_stack_gap(null).is_empty() and not ItemKit.is_stack_member(null), "null is safe")
	_kit.remove(lone)


func _finish() -> void:
	expect(_round == LOOSE_ROUNDS.size(), "every loose pick-up path ran (%d)" % _round)
	ItemVisualsDefault.clear_cache()
	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	for n in root.get_children():
		n.queue_free()
	quit(1 if bad > 0 else 0)


# --- Helpers ------------------------------------------------------------------------------

# A fixed column at `t`: each next item stacked on the one before (turned).
func _fixed_column(t: Transform3D, defs: Array, turns: Array) -> Array[ItemInstance]:
	var col: Array[ItemInstance] = [_kit.spawn(defs[0], t, null, true)]
	for i in range(1, defs.size()):
		var below := col[-1]
		var st := PM.stack_transform(below.definition, _kit.transform_of(below), defs[i], turns[i])
		col.append(_attach_new(defs[i], below, st))
	return col


func _attach_new(def: ItemDefinition, on: ItemInstance, t: Transform3D) -> ItemInstance:
	var item := _kit.spawn(def, Transform3D(Basis.IDENTITY, Vector3(0, -40, 0)))
	_kit.attach(item, on, t)
	return item


# A column mounted on a host of its own (no nodes: the kit's data only).
func _mounted_column(host: Object, n: int) -> Array[ItemInstance]:
	var col: Array[ItemInstance] = [_kit.spawn(_tyre, Transform3D(Basis.IDENTITY, Vector3(0, -50, 0)))]
	_kit.mount(col[0], null, host)
	for i in range(1, n):
		var item := _kit.spawn(_tyre, Transform3D(Basis.IDENTITY, Vector3(0, -50, 2)))
		_kit.attach(item, col[-1], PM.stack_transform(_tyre, ItemKit.chain_of(col[-1]), _tyre))
		col.append(item)
	return col


func _same(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if a[i] != b[i]:
			return false
	return true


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


func _primary(pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = ItemKitSettings.action("primary")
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
	_tyre = _cylinder_def("tyre", 0.3, TYRE_H, [&"wheel"], [&"tyre", &"drum"])
	_drum = _cylinder_def("drum", 0.3, DRUM_H, [&"drum"], [&"tyre"])
	_odd = _cylinder_def("odd", 0.3, TYRE_H, [&"odd"], [&"odd"])
	_rack = _cylinder_def("rack", 0.3, TYRE_H, [&"rack"], [&"wheel"])
	_crate = _box_def("crate", Vector3(0.5, CRATE_H, 0.5), ItemDefinition.Attach.FLOOR)
	_slide_crate = _box_def("tray crate", Vector3(0.5, CRATE_H, 0.5), ItemDefinition.Attach.FLOOR)
	_slide_crate.close_gap_on_removal = true
	_sign = _box_def("sign", Vector3(0.3, 0.2, 0.02), ItemDefinition.Attach.WALL)


func _cylinder_def(display_name: String, radius: float, height: float, tags: Array[StringName],
		stack_tags: Array[StringName]) -> ItemDefinition:
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = height
	var def := _def(display_name, cyl, Vector3(0, height * 0.5, 0))
	def.tags = tags
	def.stackable = true
	def.stack_tags = stack_tags
	return def


func _box_def(display_name: String, size: Vector3, attach: ItemDefinition.Attach) -> ItemDefinition:
	var box := BoxShape3D.new()
	box.size = size
	# FLOOR: base at the origin; WALL: back at the origin, +Z out.
	var at := Vector3(0, size.y * 0.5, 0) if attach == ItemDefinition.Attach.FLOOR else Vector3(0, 0, size.z * 0.5)
	var def := _def(display_name, box, at)
	def.attach = attach
	return def


func _def(display_name: String, shape: Shape3D, at: Vector3) -> ItemDefinition:
	var def := ItemDefinition.new()
	def.display_name = display_name
	def.id_override = StringName(display_name.replace(" ", "_"))
	def.placement_state = PS.FIXED
	def.mass = 5.0
	var model := Node3D.new()
	var body := StaticBody3D.new()
	model.add_child(body)
	body.owner = model
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = at
	body.add_child(cs)
	cs.owner = model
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


# A host of its own (RefCounted, no nodes): remove_item() calls
# close_stack_gap() when `closes`.
class _GateHost extends RefCounted:
	var kit: ItemKit
	var closes := true
	var refuse := false
	var keep := false
	var removed := []
	var moved := []

	func _init(p_kit: ItemKit, p_closes: bool) -> void:
		kit = p_kit
		closes = p_closes

	func can_remove(_item: ItemInstance) -> String:
		return "ITEM_KIT_REASON_IN_A_HAND" if refuse else ""

	func remove_item(item: ItemInstance) -> bool:
		if keep:
			return false
		removed.append(item)
		if closes:
			moved = kit.close_stack_gap(item)
		return true
