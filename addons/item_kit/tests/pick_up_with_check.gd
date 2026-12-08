extends SceneTree
## Picking up with primary (#39): the setting item_kit/interaction/pick_up_with
## and ItemCarrier.pick_up_with, driven by input pushed through the viewport
## (root.push_input) next to a game node that listens for interact and
## primary itself.
## - Default ("interact"): pick_up_mode()/pick_up_action() say interact, the
##   prompt is "E: pick up the crate", E picks up and drops.
## - "primary" (from the project setting) and "both" (from the carrier's
##   override), each: pick_up_action() is primary; the prompt shows the click
##   ("Click to pick up the crate" / "Click or E to pick up the crate"); an
##   empty-hand click picks up the LOOSE crate looked at, and its press and
##   release are the carrier's (the game sees neither); holding that press
##   past the throw hold time and letting go neither drops nor throws; then a
##   click drops it (not thrown), a hold throws it (item_thrown), and in
##   placement mode a click places it (fixed) without its release doing
##   anything more; a click on a member of a loose group takes the group.
##   "primary": E neither picks up nor drops, and the game sees E. "both": E
##   picks up and drops too.
## - Removal mode is unchanged: an empty-hand click on a loose crate doesn't
##   pick it up (the prompt says to leave removal mode, or E in "both"), and
##   holding primary on a fixed crate takes it off.
## - The carrier's override beats the setting; "inherit" uses the setting.
## - Multiplayer authority: a carrier another peer owns ignores the click.
## Negative controls: in the default mode a click on a loose crate picks
## nothing up and the game sees it; an empty-hand click on a fixed crate or
## at nothing picks nothing up and the game sees it; an unknown value counts
## as "interact"; given back its authority, the carrier picks up again.
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/pick_up_with_check.gd

const SETTING := "item_kit/interaction/pick_up_with"
const State = ItemInstance.State

var bad := 0
var _kit: ItemKit
var _player: CharacterBody3D
var _camera: Camera3D
var _carrier: ItemCarrier
var _listener: _Listener
var _crate: ItemDefinition
var _loose: ItemInstance
var _fixed: ItemInstance
var _base: ItemInstance
var _top: ItemInstance
var _thrown := []

var _loose_home := Transform3D(Basis.IDENTITY, Vector3(-0.9, 0, -1.7))
var _fixed_home := Transform3D(Basis.IDENTITY, Vector3(0.9, 0, -1.7))
var _group_home := Transform3D(Basis.IDENTITY, Vector3(0, 0, -2.3))


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _initialize() -> void:
	_run()


func _run() -> void:
	await physics_frame
	_setup()
	await _frames(3)
	_kit = _carrier.kit
	expect(_kit != null and _kit.is_inside_tree(), "an ItemKit was made")
	_kit.item_thrown.connect(func(i: ItemInstance, v: Vector3) -> void: _thrown.append([i, v]))
	_loose = _kit.spawn(_crate, _loose_home)
	_fixed = _kit.spawn(_crate, _fixed_home, null, true)
	_base = _kit.spawn(_crate, _group_home, null, true)
	_top = _kit.spawn(_crate, _group_home.translated(Vector3(0, 0.5, 0)))
	_kit.attach(_top, _base, _group_home.translated(Vector3(0, 0.5, 0)))
	_kit.drop(_base, _group_home)
	await _frames(20)

	await _check_default()
	ProjectSettings.set_setting(SETTING, "primary")
	await _check_mode("primary")
	ProjectSettings.set_setting(SETTING, null)
	_carrier.pick_up_with = "both"
	await _check_mode("both")
	await _check_override()
	await _check_authority()

	_carrier.pick_up_with = "inherit"
	ProjectSettings.set_setting(SETTING, null)
	ItemVisualsDefault.clear_cache()
	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	for n in root.get_children():
		n.queue_free()
	quit(1 if bad > 0 else 0)


# Default: E, as before #39.
func _check_default() -> void:
	expect(_carrier.pick_up_mode() == "interact", "default mode is interact (%s)" % _carrier.pick_up_mode())
	expect(_carrier.pick_up_action() == ItemKitSettings.action("interact"),
		"default pick_up_action() is interact (%s)" % _carrier.pick_up_action())
	await _aim(_loose)
	expect(_carrier.prompt == "E: pick up the crate", "default prompt: '%s'" % _carrier.prompt)
	_listener.seen.clear()
	_press("primary")
	expect(_carrier.held == null and _loose.state == State.LOOSE,
		"negative control: by default an empty-hand click picks nothing up")
	expect(_listener.saw("primary") == [true, false], "negative control: by default the game sees that click (%s)"
		% [_listener.seen])
	_press("interact")
	expect(_carrier.held == _loose, "by default E picks up")
	_press("interact")
	expect(_carrier.held == null and _loose.state == State.LOOSE, "by default E drops")
	await _home_all()


# "primary" or "both": everything a click does, from an empty hand and held.
func _check_mode(mode: String) -> void:
	var label := "[%s] " % mode
	expect(_carrier.pick_up_mode() == mode, label + "pick_up_mode() (%s)" % _carrier.pick_up_mode())
	expect(_carrier.pick_up_action() == ItemKitSettings.action("primary"),
		label + "pick_up_action() is primary (%s)" % _carrier.pick_up_action())
	await _aim(_loose)
	var want_prompt := "Click to pick up the crate" if mode == "primary" else "Click or E to pick up the crate"
	expect(_carrier.prompt == want_prompt, label + "prompt: '%s'" % _carrier.prompt)

	# E.
	_listener.seen.clear()
	_press("interact")
	if mode == "primary":
		expect(_carrier.held == null and _loose.state == State.LOOSE, label + "E picks nothing up")
		expect(_listener.saw("interact") == [true, false], label + "the game sees E (%s)" % [_listener.seen])
	else:
		expect(_carrier.held == _loose, label + "E picks up")
		_press("interact")
		expect(_carrier.held == null and _loose.state == State.LOOSE, label + "E drops")
		await _home_all()
		await _aim(_loose)

	# The press that picks up, held long: no drop, no throw.
	_listener.seen.clear()
	_down("primary")
	expect(_carrier.held == _loose and _loose.state == State.HELD, label + "an empty-hand click picks up")
	expect(_listener.saw("primary").is_empty(), label + "the game doesn't see the picking press (%s)" % [_listener.seen])
	await _frames(40)  # past throw_hold_time
	_up("primary")
	expect(_carrier.held == _loose and _loose.state == State.HELD and _thrown.is_empty(),
		label + "letting go of the picking press neither drops nor throws")
	expect(_listener.saw("primary").is_empty(), label + "the game doesn't see its release (%s)" % [_listener.seen])

	# Held: E in "primary" mode doesn't drop.
	if mode == "primary":
		_listener.seen.clear()
		_press("interact")
		expect(_carrier.held == _loose, label + "E doesn't drop")
		expect(_listener.saw("interact") == [true, false], label + "the game sees E while holding (%s)" % [_listener.seen])

	# Held: a click drops.
	_down("primary")
	await _frames(2)
	_up("primary")
	expect(_carrier.held == null and _loose.state == State.LOOSE and _thrown.is_empty(),
		label + "a held click drops (not thrown)")

	# Held: a hold throws.
	await _home_all()
	await _aim(_loose)
	_press("primary")
	expect(_carrier.held == _loose, label + "picked up again")
	_down("primary")
	await _frames(60)
	_up("primary")
	expect(_thrown.size() == 1 and _thrown[0][0] == _loose and _carrier.held == null, label + "a held hold throws")
	_thrown.clear()

	# Placement mode: a click places.
	await _home_all()
	await _aim(_loose)
	_press("primary")
	expect(_carrier.held == _loose, label + "picked up for placing")
	_camera.rotation = Vector3(deg_to_rad(-50.0), 0, 0)  # clear floor ahead, in range
	_press("place_mode")
	await _frames(3)
	var spot := _carrier.placement_spot()
	expect(_carrier.placing and not spot.is_empty() and spot.valid, label + "a valid spot to place on")
	_down("primary")
	expect(_loose.state == State.FIXED and _carrier.held == null, label + "a placement click places")
	_up("primary")
	expect(_loose.state == State.FIXED and _carrier.held == null and _thrown.is_empty(),
		label + "the placing click's release does nothing more")

	# Negative: an empty-hand click on the fixed crate, or at nothing.
	await _aim(_loose)
	_listener.seen.clear()
	_press("primary")
	expect(_carrier.held == null and _loose.state == State.FIXED,
		label + "negative control: a click doesn't pick up a fixed crate")
	expect(_listener.saw("primary") == [true, false], label + "the game sees that click (%s)" % [_listener.seen])
	_camera.rotation = Vector3(deg_to_rad(60.0), 0, 0)
	await _frames(2)
	_listener.seen.clear()
	_press("primary")
	expect(_carrier.held == null, label + "negative control: a click at nothing picks nothing up")
	expect(_listener.saw("primary") == [true, false], label + "the game sees a click at nothing (%s)" % [_listener.seen])

	# A loose group comes whole.
	await _home_all()
	await _aim(_top)
	expect(_carrier.aimed_item() == _top, label + "looking at the group's top crate")
	_press("primary")
	expect(_carrier.held == _base and _base.state == State.HELD and _top.state == State.ATTACHED,
		label + "a click on a loose group's member takes the group")

	# Removal mode: primary is removal's.
	await _home_all()
	_press("remove_mode")
	expect(_carrier.removing, label + "removal mode on")
	await _aim(_loose)
	var want_removal := "F: leave removal mode, then click to pick up the crate" if mode == "primary" \
		else "E: pick up the crate   |   F: leave removal mode"
	expect(_carrier.prompt == want_removal, label + "removal prompt on a loose crate: '%s'" % _carrier.prompt)
	_press("primary")
	expect(_carrier.held == null and _loose.state == State.LOOSE and _carrier.removing,
		label + "in removal mode a click doesn't pick up a loose crate")
	await _aim(_fixed)
	_down("primary")
	await _frames(60)
	_up("primary")
	expect(_carrier.held == _fixed and not _carrier.removing, label + "a removal hold still takes a fixed crate off")
	_carrier.held = null
	_kit.remove(_fixed)
	_fixed = _kit.spawn(_crate, _fixed_home, null, true)
	await _home_all()


# The carrier's override beats the setting; unknown values are "interact".
func _check_override() -> void:
	ProjectSettings.set_setting(SETTING, "primary")
	_carrier.pick_up_with = "interact"
	expect(_carrier.pick_up_mode() == "interact", "the carrier's override beats the setting")
	await _aim(_loose)
	_press("primary")
	expect(_carrier.held == null, "overridden to interact: a click picks nothing up")
	_carrier.pick_up_with = ""
	expect(_carrier.pick_up_mode() == "primary", "an empty override inherits the setting")
	_carrier.pick_up_with = "inherit"
	expect(_carrier.pick_up_mode() == "primary", "inherit inherits the setting")
	ProjectSettings.set_setting(SETTING, " Both ")
	expect(_carrier.pick_up_mode() == "both", "the setting is read case- and space-insensitively")
	ProjectSettings.set_setting(SETTING, "sideways")
	expect(_carrier.pick_up_mode() == "interact", "negative control: an unknown value is interact")
	ProjectSettings.set_setting(SETTING, null)


# Only the peer with authority reacts to the click.
func _check_authority() -> void:
	_carrier.pick_up_with = "primary"
	await _aim(_loose)
	_carrier.set_multiplayer_authority(get_multiplayer().get_unique_id() + 1)
	expect(not _carrier.is_multiplayer_authority(), "authority is another peer")
	_press("primary")
	expect(_carrier.held == null and _loose.state == State.LOOSE, "a carrier owned by another peer ignores the click")
	_carrier.set_multiplayer_authority(get_multiplayer().get_unique_id())
	_press("primary")
	expect(_carrier.held == _loose, "negative control: given its authority back, the click picks up")
	await _home_all()


# Puts every test item back where it started, loose (the fixed one stays).
func _home_all() -> void:
	if _carrier.held != null:
		_carrier.set_placing(false)
		_carrier.held = null
	_kit.drop(_loose, _loose_home)
	_kit.drop(_base, _group_home)
	await _frames(10)


func _aim(item: ItemInstance) -> void:
	var at := _kit.transform_of(item).origin + Vector3(0, 0.25, 0)
	_camera.look_at(at, Vector3.UP)
	await _frames(3)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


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


# A game node handling interact and primary itself (sitting, doors...).
class _Listener extends Node:
	var seen := []

	func saw(verb: String) -> Array:
		var out := []
		for e: Array in seen:
			if e[0] == verb:
				out.append(e[1])
		return out

	func _unhandled_input(event: InputEvent) -> void:
		for verb: String in ["interact", "primary"]:
			if event.is_action(ItemKitSettings.action(verb)):
				seen.append([verb, event.is_pressed()])
