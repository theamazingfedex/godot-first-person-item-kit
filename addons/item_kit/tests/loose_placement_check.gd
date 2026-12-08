extends SceneTree
## Loose placement (issue #32), headless, with real physics and an ItemCarrier
## on a CharacterBody3D player driven through the viewport's input
## (root.push_input). Around the player: open floor ahead, a wall to the
## right, a ceiling slab behind, a fixed crate (a shelf) to the left.
## - Per definition: a crate whose placement_state is LOOSE, placed on the
##   floor (F, aim, click), shows the set-down prompt, ends LOOSE at exactly
##   the ghost's transform, not moving, not pinned; it settles where it was
##   put, and E picks it up (removal mode never on).
## - Project default: item_kit/placement/world_state = "LOOSE" does the same
##   for an INHERIT crate; a FIXED definition still fixes (the definition
##   wins); a LOOSE definition is loose with the default FIXED setting.
## - Wall and ceiling: a LOOSE sign on the wall and a LOOSE lamp on the
##   ceiling are pinned (frozen) where placed and stay there for 3 physics
##   seconds, also when a thrown crate hits the sign; E picks each up
##   directly. Carried again, it's an ordinary loose item: dropped, it falls.
## - Stacking: a LOOSE crate placed on the fixed shelf is its own LOOSE body
##   resting on it (not attached); E picks it up and the shelf stays.
## - API: placement_state_for(), places_loose() (false with a host),
##   loose_spot_pins(), set_pinned() (save loads; no effect on a fixed
##   item), pinned kept by move_to_space() and by a group rebuild, cleared by
##   drop(); host placement unchanged (the host takes a LOOSE item).
## Negative controls: an INHERIT crate with the default setting is FIXED
## (StaticBody3D, the old prompt, E leaves it); a FIXED-placement crate on the
## shelf attaches as before; placing on a loose item and on a pinned one is
## refused; a loose floor crate isn't pinned; the sign, unpinned, falls.
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/loose_placement_check.gd

const State = ItemInstance.State
const PS = ItemDefinition.PlacementState
const SETTING := "item_kit/placement/world_state"
const FLOOR_POINT := Vector3(0, 0, -1.8)
const WALL_POINT := Vector3(2.0, 1.6, 0)
const CEILING_POINT := Vector3(0, 2.8, 1.5)
const SHELF_TOP := Vector3(-1.5, 0.5, 0)
const STAY_FRAMES := 180 # 3 s at 60 steps/s

var bad := 0
var _kit: ItemKit
var _carrier: ItemCarrier
var _camera: Camera3D
var _player: CharacterBody3D
var _loose_crate: ItemDefinition
var _inherit_crate: ItemDefinition
var _fixed_crate: ItemDefinition
var _sign: ItemDefinition
var _lamp: ItemDefinition
var _shelf: ItemInstance
var _item: ItemInstance
var _other: ItemInstance
var _ghost_t: Transform3D
var _spot_t: Transform3D
var _placed := []
var _steps: Array[Callable] = []
var _step := 0
var _wait := 0


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _initialize() -> void:
	_steps = [_setup, _start,
		# Per definition, on the floor.
		_aim_floor_loose_def, _place_and_check_floor, _floor_settled, _floor_picked_up,
		# Project default.
		_aim_floor_project, _place_project, _project_settled, _project_picked_up,
		# FIXED default unchanged; FIXED definition wins over the setting.
		_aim_fixed_default, _place_fixed_default, _fixed_def_wins,
		# Wall.
		_aim_wall, _place_wall, _bump_sign, _wall_stayed, _wall_dropped,
		# Ceiling.
		_aim_ceiling, _place_ceiling, _ceiling_stayed, _ceiling_picked_up,
		# Stacking on the fixed shelf.
		_aim_shelf, _place_shelf, _shelf_settled, _shelf_picked_up, _aim_shelf_fixed, _place_shelf_fixed,
		# Refusals, API.
		_aim_on_loose, _on_loose_refused, _api, _group_rebuild, _finish]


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
	_kit.item_placed.connect(func(i: ItemInstance) -> void: _placed.append(i))
	_shelf = _kit.spawn(_fixed_crate, Transform3D(Basis.IDENTITY, Vector3(-1.5, 0, 0)), null, true)
	_wait = 10


# --- Per definition, floor ------------------------------------------------------

func _aim_floor_loose_def() -> void:
	expect(ProjectSettings.get_setting(SETTING, "FIXED") == "FIXED", "the setting starts at its default")
	_hold_new(_loose_crate)
	_aim(FLOOR_POINT)


func _place_and_check_floor() -> void:
	expect(_carrier.placing and not _carrier.placement_spot().is_empty() and _carrier.placement_spot().valid,
		"a valid floor spot for the LOOSE crate")
	expect(_carrier.prompt == "Click to set the crate down   |   R: turn   |   G: grid",
		"the set-down prompt: '%s'" % _carrier.prompt)
	_click_place()
	_expect_set_down(_item, "LOOSE definition on the floor", false)
	_wait = 40


func _floor_settled() -> void:
	expect(_item.body.global_position.distance_to(_spot_t.origin) < 0.02,
		"it settled where it was put (%.3f m off)" % _item.body.global_position.distance_to(_spot_t.origin))
	expect(not (_item.body as RigidBody3D).freeze, "a loose floor item isn't frozen")
	_pick_up_with_e(_item, "the floor crate")


func _floor_picked_up() -> void:
	_put_away()


# --- Project default ------------------------------------------------------------

func _aim_floor_project() -> void:
	ProjectSettings.set_setting(SETTING, "LOOSE")
	_hold_new(_inherit_crate)
	_aim(FLOOR_POINT)


func _place_project() -> void:
	expect(_kit.placement_state_for(_item) == State.LOOSE, "INHERIT + setting LOOSE resolves LOOSE")
	expect(_carrier.prompt.begins_with("Click to set the crate down"), "set-down prompt from the setting")
	_click_place()
	_expect_set_down(_item, "INHERIT with the project default LOOSE", false)
	_wait = 40


func _project_settled() -> void:
	expect(_item.body.global_position.distance_to(_spot_t.origin) < 0.02, "the project-default crate settled in place")
	_pick_up_with_e(_item, "the project-default crate")


func _project_picked_up() -> void:
	_put_away()
	ProjectSettings.set_setting(SETTING, null)


# --- FIXED default unchanged ----------------------------------------------------

func _aim_fixed_default() -> void:
	_hold_new(_inherit_crate)
	_aim(FLOOR_POINT)


func _place_fixed_default() -> void:
	expect(_kit.placement_state_for(_item) == State.FIXED, "negative control: INHERIT + default setting is FIXED")
	expect(_carrier.prompt == "Click to place the crate   |   R: turn   |   G: grid",
		"negative control: the old place prompt: '%s'" % _carrier.prompt)
	_click_place()
	expect(_item.state == State.FIXED and _item.body is StaticBody3D and not _item.pinned,
		"negative control: placed FIXED as before")
	_look_at_body(_item)
	_press("interact")
	expect(_carrier.held == null and _item.state == State.FIXED, "negative control: E leaves the fixed crate")
	_kit.remove(_item)


func _fixed_def_wins() -> void:
	ProjectSettings.set_setting(SETTING, "LOOSE")
	var fixed := ItemInstance.new(_fixed_crate)
	var loose := ItemInstance.new(_loose_crate)
	var inherit := ItemInstance.new(_inherit_crate)
	expect(_kit.placement_state_for(fixed) == State.FIXED, "a FIXED definition wins over the setting LOOSE")
	expect(_kit.placement_state_for(inherit) == State.LOOSE, "INHERIT follows the setting LOOSE")
	ProjectSettings.set_setting(SETTING, "fixed")
	expect(_kit.placement_state_for(inherit) == State.FIXED, "setting 'fixed' is FIXED")
	ProjectSettings.set_setting(SETTING, "nonsense")
	expect(_kit.placement_state_for(inherit) == State.FIXED, "negative control: an unknown setting is FIXED")
	ProjectSettings.set_setting(SETTING, " loose ")
	expect(_kit.placement_state_for(inherit) == State.LOOSE, "the setting is read case- and space-insensitively")
	ProjectSettings.set_setting(SETTING, null)
	expect(_kit.placement_state_for(loose) == State.LOOSE, "a LOOSE definition with the default setting is LOOSE")


# --- Wall -----------------------------------------------------------------------

func _aim_wall() -> void:
	_hold_new(_sign)
	_aim(WALL_POINT)


func _place_wall() -> void:
	expect(_carrier.placement_spot().get("valid", false), "a valid wall spot for the LOOSE sign")
	expect(_carrier.prompt.begins_with("Click to set the sign down"), "set-down prompt on the wall: '%s'" % _carrier.prompt)
	_click_place()
	_expect_set_down(_item, "LOOSE sign on the wall", true)
	# A crate thrown at the sign.
	_other = _kit.spawn(_loose_crate, Transform3D(Basis.IDENTITY, Vector3(1.0, 1.35, 0)))
	_kit.throw(_other, Transform3D(Basis.IDENTITY, Vector3(1.0, 1.35, 0)), Vector3(8, 0, 0))
	_wait = 20


func _bump_sign() -> void:
	expect(_other.body.global_position.x < 1.75 and (_other.body as RigidBody3D).linear_velocity.x < 7.0,
		"the thrown crate hit the sign and didn't go through (x %.2f)" % _other.body.global_position.x)
	_wait = STAY_FRAMES


func _wall_stayed() -> void:
	_expect_stayed(_item, "the wall sign")
	_kit.remove(_other)
	_pick_up_with_e(_item, "the pinned wall sign")
	expect(not _item.pinned, "picked up, it's no longer pinned")


func _wall_dropped() -> void:
	# Negative control: carried again, it's an ordinary loose item.
	_camera.look_at(_camera.global_position + Vector3(1, 0, 0))
	_press("interact")
	expect(_carrier.held == null and _item.state == State.LOOSE and not _item.pinned
		and not (_item.body as RigidBody3D).freeze, "dropped, it's loose and not pinned")
	_spot_t = _item.body.global_transform
	_wait = 40
	_steps.insert(_step + 1, _wall_fell)


func _wall_fell() -> void:
	expect(_item.body.global_position.y < _spot_t.origin.y - 0.3,
		"negative control: unpinned, the sign falls (%.2f -> %.2f)" % [_spot_t.origin.y, _item.body.global_position.y])
	_kit.remove(_item)


# --- Ceiling --------------------------------------------------------------------

func _aim_ceiling() -> void:
	_hold_new(_lamp)
	_aim(CEILING_POINT)


func _place_ceiling() -> void:
	expect(_carrier.placement_spot().get("valid", false), "a valid ceiling spot for the LOOSE lamp")
	_click_place()
	_expect_set_down(_item, "LOOSE lamp on the ceiling", true)
	_wait = STAY_FRAMES


func _ceiling_stayed() -> void:
	_expect_stayed(_item, "the ceiling lamp")
	_pick_up_with_e(_item, "the pinned ceiling lamp")


func _ceiling_picked_up() -> void:
	_put_away()


# --- Stacking -------------------------------------------------------------------

func _aim_shelf() -> void:
	_hold_new(_loose_crate)
	_aim(SHELF_TOP)


func _place_shelf() -> void:
	var spot := _carrier.placement_spot()
	expect(spot.get("valid", false) and spot.get("parent") == _shelf, "a valid spot on the fixed shelf (parent set)")
	_click_place()
	_expect_set_down(_item, "LOOSE crate on the fixed shelf", false)
	expect(_item.parent == null and _shelf.children.is_empty() and _item.body != _shelf.body,
		"not attached: its own body, the shelf has no children")
	_wait = 40


func _shelf_settled() -> void:
	expect(_item.body.global_position.distance_to(_spot_t.origin) < 0.02, "it rests on the shelf")
	expect(_shelf.state == State.FIXED, "the shelf stays fixed")
	_pick_up_with_e(_item, "the crate on the shelf")
	expect(_shelf.state == State.FIXED and is_instance_valid(_shelf.body), "the shelf is untouched by the pick-up")


func _shelf_picked_up() -> void:
	_put_away()


func _aim_shelf_fixed() -> void:
	_hold_new(_fixed_crate)
	_aim(SHELF_TOP)


func _place_shelf_fixed() -> void:
	_click_place()
	expect(_item.state == State.ATTACHED and _item.parent == _shelf,
		"negative control: a FIXED-placement crate on the shelf attaches as before")
	_kit.remove(_item)


# --- Refusals -------------------------------------------------------------------

func _aim_on_loose() -> void:
	_other = _kit.spawn(_loose_crate, Transform3D(Basis.IDENTITY, FLOOR_POINT))
	_hold_new(_loose_crate)
	_wait = 30
	_steps.insert(_step + 1, func() -> void: _aim(FLOOR_POINT + Vector3(0, 0.5, 0)))


func _on_loose_refused() -> void:
	var spot := _carrier.placement_spot()
	expect(not spot.get("valid", true) and spot.get("reason_key") == "ITEM_KIT_REASON_ON_LOOSE",
		"placing on a loose item is refused (%s)" % spot.get("reason_key"))
	_press("primary")
	expect(_carrier.held == _item and _item.state == State.HELD, "refused: still in the hand")
	# On a pinned item: refused the same way.
	_kit.set_pinned(_other, true)
	var hit := {position = FLOOR_POINT + Vector3(0, 0.5, 0), normal = Vector3.UP,
		collider_id = _other.body.get_instance_id()}
	var on_pinned := _kit.spot_for(_item, hit, Vector3.FORWARD, Vector3.UP)
	expect(not on_pinned.valid and on_pinned.reason_key == "ITEM_KIT_REASON_ON_LOOSE", "placing on a pinned item is refused")
	_carrier.set_placing(false)
	_put_away()
	_kit.remove(_other)


# --- API ------------------------------------------------------------------------

func _api() -> void:
	var item := _kit.spawn(_sign, Transform3D(Basis.IDENTITY, Vector3(-3, 2, -3)))
	# set_pinned(): a save load pins a spawned loose item.
	_kit.set_pinned(item, true)
	expect(item.pinned and (item.body as RigidBody3D).freeze, "set_pinned(true) freezes a loose item")
	var at := item.body.global_transform
	_kit.move_to_space(item, _kit.root_space, at)
	expect(item.pinned and (item.body as RigidBody3D).freeze, "move_to_space() keeps it pinned")
	_kit.set_pinned(item, false)
	expect(not item.pinned and not (item.body as RigidBody3D).freeze, "set_pinned(false) lets it go")
	_kit.set_pinned(item, true)
	_kit.drop(item, at)
	expect(not item.pinned and not (item.body as RigidBody3D).freeze, "drop() unpins")
	_kit.remove(item)
	var fixed := _kit.spawn(_fixed_crate, Transform3D(Basis.IDENTITY, Vector3(-3, 0, 3)), null, true)
	_kit.set_pinned(fixed, true)
	expect(not fixed.pinned and fixed.body is StaticBody3D, "negative control: set_pinned() ignores a fixed item")
	_kit.remove(fixed)

	# loose_spot_pins(): by the surface's normal (in its frame).
	var held := ItemInstance.new(_loose_crate)
	expect(not _kit.loose_spot_pins(held, {normal = Vector3.UP}), "floor normal: not pinned")
	expect(_kit.loose_spot_pins(held, {normal = Vector3.LEFT}), "wall normal: pinned")
	expect(_kit.loose_spot_pins(held, {normal = Vector3.DOWN}), "ceiling normal: pinned")
	var tilted := Basis(Vector3.FORWARD, PI * 0.5)
	expect(not _kit.loose_spot_pins(held, {normal = tilted * Vector3.UP, hit = {frame = tilted}}),
		"a floor in a rolled frame is floor-like")

	# A placement host decides itself: a LOOSE item is handed over as before.
	var host := _Host.new(_kit)
	root.add_child(host.platform)
	_kit.add_placement_host(host)
	var item2 := _kit.spawn_held(_loose_crate, _carrier.hand)
	var hit := {position = Vector3(5, 0.1, 5), normal = Vector3.UP, collider_id = host.platform.get_instance_id()}
	var spot := _kit.spot_for(item2, hit, Vector3.FORWARD, Vector3.UP)
	expect(spot.host == host and not _kit.places_loose(item2, spot), "with a host, places_loose() is false")
	_kit.place(item2, spot)
	expect(host.placed == [item2] and item2.state == State.MOUNTED, "the host took the LOOSE item (state %d)" % item2.state)
	_kit.remove_placement_host(host)
	_kit.remove(item2)


func _group_rebuild() -> void:
	# A pinned group keeps pinned when a member comes off and it's rebuilt.
	var base := _kit.spawn(_loose_crate, Transform3D(Basis.IDENTITY, Vector3(3, 0, -3)))
	var top := _kit.spawn(_loose_crate, Transform3D(Basis.IDENTITY, Vector3(3, 0.5, -3)))
	_kit.attach(top, base, Transform3D(Basis.IDENTITY, Vector3(3, 0.5, -3)))
	_kit.set_pinned(base, true)
	expect(not top.pinned and base.pinned, "only the root is pinned")
	_kit.pick_up(top, _carrier.hand)
	expect(base.pinned and base.state == State.LOOSE and (base.body as RigidBody3D).freeze,
		"the rebuilt base is still pinned")
	expect(top.state == State.HELD and not top.pinned, "the member in the hand isn't")
	_kit.remove(top)
	_kit.remove(base)


func _finish() -> void:
	ProjectSettings.set_setting(SETTING, null)
	ItemVisualsDefault.clear_cache()
	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	for n in root.get_children():
		n.queue_free()
	quit(1 if bad > 0 else 0)


# --- Helpers ------------------------------------------------------------------------

# Puts a new item of `def` in the hand and turns placement mode on.
func _hold_new(def: ItemDefinition) -> void:
	_item = _kit.spawn(def, Transform3D(Basis.IDENTITY, Vector3(0, -20, 0)))
	_carrier.take(_item)
	_press_f()
	expect(_carrier.placing, "placement mode on for the %s" % def.display_name)


# Looks at a point; placement mode's spot follows on the next steps.
func _aim(point: Vector3) -> void:
	_camera.look_at(point)


# Records the ghost's and the spot's transforms, then clicks.
func _click_place() -> void:
	var ghost := _kit.owned_ghost(_carrier.ghost_owner())
	expect(ghost != null and ghost.visible, "a ghost is shown")
	_ghost_t = ghost.global_transform if ghost != null else Transform3D()
	_spot_t = _carrier.placement_spot().get("transform", Transform3D())
	_placed.clear()
	_press("primary")


# Just placed loose: LOOSE body at the ghost's spot, still, pinned or not.
func _expect_set_down(item: ItemInstance, what: String, pinned: bool) -> void:
	expect(_carrier.held == null and not _carrier.placing, "%s: the hand let go" % what)
	expect(_placed == [item], "%s: item_placed fired" % what)
	expect(item.state == State.LOOSE and item.body is RigidBody3D and item.parent == null,
		"%s: LOOSE rigid body (state %d)" % [what, item.state])
	if not item.body is RigidBody3D:
		return
	var rb := item.body as RigidBody3D
	expect(rb.global_transform.is_equal_approx(_spot_t), "%s: at the spot's transform" % what)
	expect(rb.global_transform.origin.distance_to(_ghost_t.origin) < 0.001
		and rb.global_basis.is_equal_approx(_ghost_t.basis.orthonormalized()), "%s: where the ghost was" % what)
	expect(rb.linear_velocity == Vector3.ZERO and rb.angular_velocity == Vector3.ZERO, "%s: not moving" % what)
	expect(item.pinned == pinned and rb.freeze == pinned, "%s: pinned %s (pinned %s, freeze %s)"
		% [what, pinned, item.pinned, rb.freeze])
	expect(not _carrier.removing, "%s: removal mode never on" % what)


func _expect_stayed(item: ItemInstance, what: String) -> void:
	var moved := item.body.global_position.distance_to(_spot_t.origin)
	expect(item.state == State.LOOSE and item.pinned and moved < 0.001,
		"%s stayed where it was placed for 3 s (%.4f m off)" % [what, moved])


# Looks at an item and presses E: it must come into the hand, with no
# removal mode, and the prompt said "E: pick up".
func _pick_up_with_e(item: ItemInstance, what: String) -> void:
	_look_at_body(item)
	expect(_carrier.aimed_item() == item, "looking at %s" % what)
	expect(_carrier._empty_hand_prompt(item) == "E: pick up the %s" % item.definition.display_name,
		"%s: the pick-up prompt ('%s')" % [what, _carrier._empty_hand_prompt(item)])
	_press("interact")
	expect(_carrier.held == item and item.state == State.HELD and not _carrier.removing,
		"E picks up %s directly" % what)


func _look_at_body(item: ItemInstance) -> void:
	var group := ItemKit.root_of(item)
	var t := group.body.global_transform * ItemKit.chain_of(item)
	_camera.look_at(_middle(t, item))


func _middle(t: Transform3D, item: ItemInstance) -> Vector3:
	var c := Vector3.ZERO
	var corners := item.definition.corners()
	for p in corners:
		c += p
	return t * (c / maxf(corners.size(), 1))


# Lets go of what's held without dropping it in the way.
func _put_away() -> void:
	var item := _carrier.held
	_carrier.held = null
	_carrier.set_placing(false)
	if item != null:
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
	var wall := StaticBody3D.new()
	_add_box(wall, Vector3.ZERO, Vector3(0.5, 4, 4))
	wall.position = Vector3(2.25, 2, 0)
	root.add_child(wall)
	var ceiling := StaticBody3D.new()
	_add_box(ceiling, Vector3.ZERO, Vector3(2, 0.2, 2))
	ceiling.position = Vector3(0, 2.9, 1.5)
	root.add_child(ceiling)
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
	var crate_size := Vector3(0.5, 0.5, 0.5)
	_loose_crate = _def("crate", ItemDefinition.Attach.FLOOR, crate_size, Vector3(0, 0.25, 0), PS.LOOSE)
	_inherit_crate = _def("crate", ItemDefinition.Attach.FLOOR, crate_size, Vector3(0, 0.25, 0), PS.INHERIT)
	_fixed_crate = _def("crate", ItemDefinition.Attach.FLOOR, crate_size, Vector3(0, 0.25, 0), PS.FIXED)
	_sign = _def("sign", ItemDefinition.Attach.WALL, Vector3(0.4, 0.4, 0.1), Vector3(0, 0, 0.05), PS.LOOSE)
	_lamp = _def("lamp", ItemDefinition.Attach.CEILING, Vector3(0.3, 0.2, 0.3), Vector3(0, -0.1, 0), PS.LOOSE)
	expect(ItemDefinition.new().placement_state == PS.INHERIT, "placement_state defaults to INHERIT")
	# Definitions saved before #32 (no placement_state in the file) load as
	# INHERIT, so they place FIXED by default.
	for file in ["ball", "crate", "sign"]:
		var path := "res://addons/item_kit/demo/items/%s.tres" % file
		var old := load(path) as ItemDefinition
		expect(old != null and old.placement_state == PS.INHERIT
			and not FileAccess.get_file_as_string(path).contains("placement_state"),
			"%s.tres (saved before #32) loads as INHERIT" % file)


func _def(display_name: String, attach: ItemDefinition.Attach, size: Vector3, at: Vector3,
		state: ItemDefinition.PlacementState) -> ItemDefinition:
	var def := ItemDefinition.new()
	def.display_name = display_name
	def.id_override = StringName("%s_%d" % [display_name, state])
	def.attach = attach
	def.placement_state = state
	def.mass = 5.0
	var model := Node3D.new()
	var body := StaticBody3D.new()
	model.add_child(body)
	body.owner = model
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = at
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


# A placement host (not a node) whose body is a platform far off; it mounts
# what it's given.
class _Host extends RefCounted:
	var kit: ItemKit
	var platform: StaticBody3D
	var placed := []

	func _init(p_kit: ItemKit) -> void:
		kit = p_kit
		platform = StaticBody3D.new()
		platform.position = Vector3(5, 0, 5)
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(2, 0.2, 2)
		cs.shape = b
		platform.add_child(cs)

	func placement_body() -> Node3D:
		return platform

	func place_item(item: ItemInstance, spot: Dictionary) -> bool:
		placed.append(item)
		kit.mount(item, spot.space, self)
		return true
