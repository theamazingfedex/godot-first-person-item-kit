extends SceneTree
## Removal mode (issue #16), headless, with real physics and an ItemCarrier
## on a CharacterBody3D player driven through the viewport's input
## (root.push_input), next to a game node that listens for primary itself.
## In view: a loose crate, a fixed crate with a crate attached on top, a
## fixed crate with a stack of two attached on it, and a crate MOUNTED by a
## host that built (and tagged, ItemKit.tag_item_nodes()) its own body.
## - Removal mode off: E picks up only the loose crate (a fixed, attached or
##   mounted one stays); holding primary with an empty hand removes nothing;
##   the game sees primary; F while carrying is placement mode, not removal;
##   E while carrying drops.
## - F with an empty hand turns removal mode on (removal_mode_changed). Primary
##   is the carrier's then: the game sees none of it. Holding on the attached
##   crate shows progress; letting go early cancels it; looking away cancels
##   it (and looking back doesn't resume it). Held for removal_hold_time: the
##   fixed crate comes off with the crate on it; the middle of the stack comes
##   off with the one on it, the base stays fixed; each time
##   item_removed_by_hand fires and removal mode turns off.
## - The mounted crate: the host's can_remove() reason is the prompt and the
##   hold makes no progress; a host whose remove_item() returns false keeps
##   it (still in removal mode); then the host lets go and it's in the hand.
## - Placement ghosts: none in removal mode or after a removal; a ghost
##   left by an item freed from the hand while placing goes when F turns
##   removal mode on.
## - place_cancel leaves removal mode; E on a loose item in removal mode picks
##   it up and leaves removal mode; a carrier owned by another peer ignores F.
## - API: tag_item_nodes() makes item_from_hit() name a mounted item; a spot
##   on it goes to its host (placement_host_for() via ItemInstance.host);
##   take_off() on a member of a mounted group builds no kit nodes for it.
## Negative controls: each refusal or cancel leaves the item where it was;
## without the tag the hit names no item; without the host registered the
## spot on the mounted crate is refused; the game does see primary with
## removal mode off.
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/removal_check.gd

const State = ItemInstance.State
const HOLD_FRAMES := 50 # > 0.75 s at 60 steps/s

var bad := 0
var _kit: ItemKit
var _carrier: ItemCarrier
var _camera: Camera3D
var _player: CharacterBody3D
var _listener: _Listener
var _crate: ItemDefinition
var _host: _Host
var _loose: ItemInstance
var _base_a: ItemInstance
var _top_a: ItemInstance
var _base_b: ItemInstance
var _mid_b: ItemInstance
var _top_b: ItemInstance
var _mounted: ItemInstance
var _modes := []
var _removed := []
var _progress_max := 0.0
var _progress_mid := 0.0
var _steps: Array[Callable] = []
var _step := 0
var _wait := 0


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _initialize() -> void:
	_steps = [_setup, _start, _off_checks, _off_hold_done, _f_while_holding, _removal_on, _hold_mid,
		_release_early, _press_again, _look_away, _look_back, _released, _remove_fixed, _removed_fixed,
		_remove_attached, _removed_attached, _mounted_refused, _mounted_refused_done, _mounted_kept,
		_mounted_kept_done, _mounted_taken, _cancel_and_e, _e_done, _ghost_shown, _ghost_orphaned, _authority, _authority_back, _api, _finish]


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
	_carrier.removal_mode_changed.connect(func(on: bool) -> void: _modes.append(on))
	_carrier.item_removed_by_hand.connect(func(i: ItemInstance) -> void: _removed.append(i))
	_carrier.removal_progress_changed.connect(func(p: float) -> void: _progress_max = maxf(_progress_max, p))
	_loose = _kit.spawn(_crate, _at(-1.4, 0.0))
	_base_a = _kit.spawn(_crate, _at(-0.5, 0.0), null, true)
	_top_a = _kit.spawn(_crate, _at(-0.5, 0.5))
	_kit.attach(_top_a, _base_a, _at(-0.5, 0.5))
	_base_b = _kit.spawn(_crate, _at(0.5, 0.0), null, true)
	_mid_b = _kit.spawn(_crate, _at(0.5, 0.5))
	_kit.attach(_mid_b, _base_b, _at(0.5, 0.5))
	_top_b = _kit.spawn(_crate, _at(0.5, 1.0))
	_kit.attach(_top_b, _mid_b, _at(0.5, 1.0))
	_host = _Host.new(_kit)
	root.add_child(_host.rack)
	_kit.add_placement_host(_host)
	_mounted = _kit.spawn_mounted(_crate, null, {}, _host)
	_host.build(_mounted, _at(1.4, 0.0), true)
	_wait = 20


# Removal mode off: existing verbs, except E takes loose items only.
func _off_checks() -> void:
	expect(not _carrier.removing, "removal mode starts off")
	_look_at_item(_top_a)
	expect(_carrier.aimed_item() == _top_a, "looking at the attached crate")
	_press("interact")
	expect(_carrier.held == null and _top_a.state == State.ATTACHED, "E leaves an attached item on")
	_look_at_item(_base_a, 0.15)
	expect(_carrier.aimed_item() == _base_a, "looking at the fixed crate")
	_press("interact")
	expect(_carrier.held == null and _base_a.state == State.FIXED, "E leaves a fixed item in place")
	_look_at_item(_mounted)
	expect(_carrier.aimed_item() == _mounted, "the gaze finds the mounted crate by its tagged body")
	_press("interact")
	expect(_carrier.held == null and _mounted.state == State.MOUNTED, "E leaves a mounted item mounted")
	_look_at_item(_top_a)
	_listener.seen.clear()
	_down("primary")
	expect(_listener.seen == [true], "negative control: with removal mode off the game sees primary")
	_wait = HOLD_FRAMES


func _off_hold_done() -> void:
	_up("primary")
	expect(_top_a.state == State.ATTACHED and _carrier.held == null and _removed.is_empty(),
		"removal mode off: holding primary removes nothing")
	expect(_carrier.prompt.begins_with("F, then hold click"), "the prompt points to removal mode (%s)" % _carrier.prompt)
	_look_at_item(_loose)
	_press("interact")
	expect(_carrier.held == _loose, "E picks up a loose item")
	_press_f()
	expect(_carrier.placing and not _carrier.removing and _modes.is_empty(), "F while carrying is placement mode")


func _f_while_holding() -> void:
	_press_f()
	expect(not _carrier.placing, "F again leaves placement mode")
	_camera.look_at(Vector3(0, 1.0, 4.0))
	_press("interact")
	expect(_carrier.held == null and _loose.state == State.LOOSE, "E while carrying drops")
	_look_at_item(_top_a)


func _removal_on() -> void:
	_press_f()
	expect(_carrier.removing and _modes == [true], "F with an empty hand: removal mode on")
	expect(not _carrier.placing and _kit.ghost() == null, "no ghost in removal mode")
	_listener.seen.clear()
	_down("primary")
	expect(_listener.seen.is_empty(), "removal mode: the game doesn't see primary")
	expect(_carrier.removal_target() == _top_a, "the hold starts on the attached crate")
	_wait = 20


func _hold_mid() -> void:
	_progress_mid = _carrier.removal_progress
	expect(_progress_mid > 0.1 and _progress_mid < 0.9, "progress shows mid-hold (%.2f)" % _progress_mid)
	expect(_carrier.prompt.begins_with("Hold click to take the crate off"), "removal prompt (%s)" % _carrier.prompt)
	_up("primary")
	expect(_listener.seen.is_empty(), "removal mode: the game doesn't see the release either")


func _release_early() -> void:
	expect(_carrier.removal_progress == 0.0 and _carrier.removal_target() == null, "letting go early cancels")
	expect(_top_a.state == State.ATTACHED and _carrier.held == null and _carrier.removing,
		"negative control: cancelled, it stays on; still in removal mode")
	_down("primary")
	_wait = 10


func _press_again() -> void:
	expect(_carrier.removal_progress > 0.0, "a new press starts again")
	_camera.look_at(Vector3(-3, 0.0, 0.5))


func _look_away() -> void:
	expect(_carrier.removal_progress == 0.0 and _carrier.removal_target() == null, "looking away cancels")
	_look_at_item(_top_a)
	_wait = HOLD_FRAMES


func _look_back() -> void:
	expect(_top_a.state == State.ATTACHED and _carrier.removal_progress == 0.0,
		"negative control: looking back doesn't resume a cancelled hold")
	_up("primary")


func _released() -> void:
	_look_at_item(_base_a, 0.15)
	_progress_max = 0.0
	_down("primary")
	_wait = HOLD_FRAMES


func _remove_fixed() -> void:
	expect(_carrier.held == _base_a and _base_a.state == State.HELD and _base_a.carrier == _carrier.hand,
		"held long enough, the fixed crate comes off into the hand")
	expect(_top_a.state == State.ATTACHED and _top_a.parent == _base_a, "with the crate on it")
	expect(_removed == [_base_a], "item_removed_by_hand fired")
	expect(not _carrier.removing and _modes == [true, false], "removal mode turned off (the hand is full)")
	expect(_progress_max > 0.99 and _carrier.removal_progress == 0.0, "progress reached 1, then reset")
	expect(not _carrier.placing and _kit.ghost() == null, "taking an item off shows no placement ghost")
	_listener.seen.clear()
	_up("primary")
	expect(_listener.seen.is_empty(), "the release of the removing press is the carrier's too")
	_put_away()


func _removed_fixed() -> void:
	_press_f()
	_look_at_item(_mid_b)
	expect(_carrier.aimed_item() == _mid_b, "looking at the middle of the stack")
	_down("primary")
	_wait = HOLD_FRAMES


func _remove_attached() -> void:
	expect(_carrier.held == _mid_b and _mid_b.state == State.HELD, "the attached crate comes off into the hand")
	expect(_top_b.parent == _mid_b and _top_b.state == State.ATTACHED, "with the crate on it")
	expect(_base_b.state == State.FIXED and _base_b.children.is_empty() and is_instance_valid(_base_b.body),
		"its base stays fixed, rebuilt without it")
	expect(_removed == [_base_a, _mid_b] and not _carrier.removing, "signal; removal mode off")
	_up("primary")
	_put_away()


func _removed_attached() -> void:
	_host.refuse = "Take the light off the roof rack first"
	_press_f()
	_look_at_item(_mounted)


func _mounted_refused() -> void:
	expect(_carrier.prompt == "Take the light off the roof rack first", "a refusal is the prompt (%s)" % _carrier.prompt)
	_progress_max = 0.0
	_down("primary")
	_wait = HOLD_FRAMES


func _mounted_refused_done() -> void:
	expect(_mounted.state == State.MOUNTED and _carrier.held == null and _progress_max == 0.0,
		"negative control: refused, it stays mounted and the hold makes no progress")
	expect(_carrier.removing, "still in removal mode")
	_up("primary")
	_host.refuse = ""
	_host.take = false


func _mounted_kept() -> void:
	_down("primary")
	_wait = HOLD_FRAMES


func _mounted_kept_done() -> void:
	expect(_host.asked_remove > 0 and _mounted.state == State.MOUNTED and _mounted.host == _host
		and _carrier.held == null, "negative control: remove_item() false keeps it mounted")
	expect(_carrier.removing and _carrier.removal_progress == 0.0, "still in removal mode, progress reset")
	_up("primary")
	_host.take = true
	_down("primary")
	_wait = HOLD_FRAMES


func _mounted_taken() -> void:
	var node: Variant = _host.nodes.get(_mounted)
	expect(_carrier.held == _mounted and _mounted.state == State.HELD and _mounted.carrier == _carrier.hand,
		"the host lets go: the mounted crate is in the hand")
	expect(_host.removed == [_mounted] and _mounted.host == null, "the host was asked; it no longer owns it")
	expect(not is_instance_valid(node) or (node as Node).is_queued_for_deletion(), "the host's nodes go")
	expect(_removed.back() == _mounted and not _carrier.removing, "signal; removal mode off")
	_up("primary")
	_put_away()


func _cancel_and_e() -> void:
	_press_f()
	expect(_carrier.removing, "removal mode on")
	_press("place_cancel")
	expect(not _carrier.removing and _modes.back() == false, "place_cancel leaves removal mode")
	_press_f()
	_look_at_item(_loose)
	expect(_carrier.aimed_item() == _loose, "looking at the loose crate")
	_press("interact")


func _e_done() -> void:
	expect(_carrier.held == _loose and not _carrier.removing, "E in removal mode picks up a loose item; mode off")
	_look_at_item(_base_b, 0.15)
	_press_f()


# Placement ghosts and removal mode: a ghost shown for an item that then goes
# from the hand without it letting go must not outlive the switch to removal.
func _ghost_shown() -> void:
	expect(_carrier.placing and _kit.owned_ghost(_player) != null,
		"negative control: placing shows the carrier's owned ghost")
	_kit.remove(_loose) # freed from outside: the hand never let go


func _ghost_orphaned() -> void:
	expect(_carrier.held == null, "the carrier notices its item went")
	_press_f()
	expect(_carrier.removing and not _carrier.placing, "F then turns removal mode on and placement off")
	expect(_kit.owned_ghost(_player) == null and _kit.ghost() == null, "no stale ghost in removal mode")
	_press_f()


func _authority() -> void:
	_carrier.set_multiplayer_authority(get_multiplayer().get_unique_id() + 1)
	_press_f()
	expect(not _carrier.removing, "a carrier owned by another peer ignores F")
	_carrier.set_multiplayer_authority(get_multiplayer().get_unique_id())


func _authority_back() -> void:
	_press_f()
	expect(_carrier.removing, "negative control: given back, F turns removal mode on")
	_press_f()
	expect(not _carrier.removing, "F again turns it off")


func _api() -> void:
	var hand := Node3D.new()
	root.add_child(hand)
	# Tagging: a host-built body names its item only once tagged.
	var m := _kit.spawn_mounted(_crate, null, {}, _host)
	var body := _host.build(m, _at(2.5, 0.0, -3.0), false)
	var from := body.global_position + Vector3(0, 2, 0)
	var hit := ItemRay.cast(_kit, _kit.root_space, from, body.global_position)
	expect(not hit.is_empty() and hit.collider == body, "a ray hits the host-built body")
	expect(_kit.item_from_hit(hit) == null, "negative control: untagged, the hit names no item")
	ItemKit.tag_item_nodes(body, m)
	expect(_kit.item_from_hit(hit) == m, "tag_item_nodes(): the hit names the mounted item")
	# Placement on it goes to its host (its body isn't under the host's).
	var held := _kit.spawn_held(_crate, hand)
	var spot := _kit.spot_for(held, hit, Vector3.FORWARD, Vector3.UP)
	expect(spot.host == _host and spot.parent == null and spot.valid, "a spot on a mounted item goes to its host (%s)"
		% spot.reason)
	_kit.remove_placement_host(_host)
	spot = _kit.spot_for(held, hit, Vector3.FORWARD, Vector3.UP)
	expect(spot.host == null and not spot.valid, "negative control: its host not registered, refused (%s)" % spot.reason)
	expect(_kit.placement_host_for(hit) == null, "no host for it")
	# The kit's own answers.
	expect(not _kit.removal_refusal(held).is_empty(), "a held item doesn't come off")
	var free := _kit.spawn(_crate, _at(-3, 0))
	expect(not _kit.removal_refusal(free).is_empty() and not _kit.take_off(free, hand),
		"negative control: a loose item isn't taken off")
	# A member of a mounted group comes off; the group stays without kit nodes.
	var base := _kit.spawn(_crate, _at(-3, 0, 3), null, true)
	var top := _kit.spawn(_crate, _at(-3, 0.5, 3))
	_kit.attach(top, base, _at(-3, 0.5, 3))
	var plain_host := RefCounted.new()
	_kit.mount(base, null, plain_host)
	expect(_kit.removal_refusal(top) == "", "a host without can_remove() lets it come off")
	expect(_kit.take_off(top, hand) and top.state == State.HELD and top.carrier == hand, "the member comes off")
	expect(base.state == State.MOUNTED and base.host == plain_host and base.body == null and base.visual == null
		and base.children.is_empty(), "its mounted group keeps its host and gets no kit nodes")
	# A mounted item with no host: the kit takes it.
	var lone := _kit.spawn_mounted(_crate)
	var hand2 := Node3D.new()
	root.add_child(hand2)
	expect(_kit.take_off(lone, hand2) and lone.state == State.HELD, "a hostless mounted item comes off")


func _finish() -> void:
	ItemVisualsDefault.clear_cache()
	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	for n in root.get_children():
		n.queue_free()
	quit(1 if bad > 0 else 0)


# --- Helpers ------------------------------------------------------------------------

func _at(x: float, y: float, z := -1.6) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(x, y, z))


# Looks at an item's middle (its body's, or the host's node for it).
func _look_at_item(item: ItemInstance, up := 0.25) -> void:
	var t: Transform3D
	if item.state == State.MOUNTED:
		t = (_host.nodes[item] as Node3D).global_transform
	else:
		var group := ItemKit.root_of(item)
		t = group.body.global_transform * ItemKit.chain_of(item)
	_camera.look_at(t * Vector3(0, up, 0))


# Lets go of what's held without dropping it in the way.
func _put_away() -> void:
	var item := _carrier.held
	_carrier.held = null
	_kit.remove(item)


# F as the keyboard sends it: one key, two actions (place_mode, remove_mode).
func _press_f() -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_F
		ev.keycode = KEY_F
		ev.pressed = pressed
		root.push_input(ev)


func _press(verb: String) -> void:
	_down(verb)
	_up(verb)


func _down(verb: String) -> void:
	_send(verb, true)


func _up(verb: String) -> void:
	_send(verb, false)


func _send(verb: String, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = ItemKitSettings.action(verb)
	ev.pressed = pressed
	root.push_input(ev)


func _setup() -> void:
	# The game's own listener first: later nodes get unhandled input first.
	_listener = _Listener.new()
	root.add_child(_listener)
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


static func _add_box(body: Node3D, at: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.position = at
	body.add_child(cs)


# A game node handling primary itself (a click interaction).
class _Listener extends Node:
	var seen := []

	func _unhandled_input(event: InputEvent) -> void:
		if event.is_action(ItemKitSettings.action("primary")):
			seen.append(event.is_pressed())


# A host (not a node) whose body is a rack far off; it builds each mounted
# item a static body of its own (not under the rack), and answers removal.
class _Host extends RefCounted:
	var kit: ItemKit
	var rack: StaticBody3D
	var refuse := ""
	var take := true
	var asked_remove := 0
	var removed := []
	var nodes := {}

	func _init(p_kit: ItemKit) -> void:
		kit = p_kit
		rack = StaticBody3D.new()
		rack.position = Vector3(0, 0, -12)
		_add_rack_box()

	func _add_rack_box() -> void:
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(2, 0.2, 2)
		cs.shape = b
		rack.add_child(cs)

	func placement_body() -> Node3D:
		return rack

	# Builds the item's body (with its shapes and visual) at `t`.
	func build(item: ItemInstance, t: Transform3D, tag: bool) -> StaticBody3D:
		var body := StaticBody3D.new()
		body.transform = t
		ItemKit.add_group_shapes(body, item)
		body.add_child(ItemKit.build_group_visual(item, ItemVisualsDefault.NORMAL))
		for child in body.get_children():
			if child is CollisionShape3D:
				child.remove_meta(ItemKit.ITEM_META)
		rack.get_parent().add_child(body)
		if tag:
			ItemKit.tag_item_nodes(body, item)
		nodes[item] = body
		return body

	func can_remove(_item: ItemInstance) -> String:
		return refuse

	func remove_item(item: ItemInstance) -> bool:
		asked_remove += 1
		if not take:
			return false
		removed.append(item)
		(nodes[item] as Node).queue_free()
		return true
