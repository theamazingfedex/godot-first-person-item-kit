extends SceneTree
## Bound-key prompts (#25): the carrier's prompts show the current binding of
## each action for the device the player used last.
## - Keyboard/mouse, the default bindings: every prompt is byte-identical to
##   the English before #25 ("Click", "E", "F", "hold click"...).
## - The same prompts on an Xbox pad (A/B/X/Y, LB/RB...), a PlayStation pad
##   (Cross/Circle/Square/Triangle, L1/R1...) and an unknown pad (generic
##   names); French (the test language) on keyboard and on a PlayStation pad.
## - Placeholders: {verb}, {action} (a game's own), {hold:...}, capitals;
##   ItemKitSettings.binding_label() on kit and host actions, wheel, right
##   click, Ctrl+key, a keycode-only key, triggers and sticks per family.
## - Rebinding: a new key or pad button shows at once, in labels and in the
##   prompt the carrier's own per-step work writes (prompt_changed fires).
## - Last-used device: note_event() and the tracker node (input pushed
##   through the viewport); pad family from names, SDL GUIDs and joy info;
##   pad_family_override.
## - Glyphs: none by default; the table (with a generic fallback) and the
##   provider hook; prompt text unchanged with glyphs set.
## Negative controls: a stick barely moved and a mouse twitch don't switch
## the device; Nintendo / unknown pads are generic; an unknown placeholder or
## action stays as written ({nope}, binding_label of a missing action is
## ""); an action with nothing bound says so; a pad player whose action has
## only a key sees the key; with no glyphs binding_glyph() is null.
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/bindings_check.gd

const FR_FILE := "res://addons/item_kit/tests/i18n/item_kit_test.fr.csv"

const KEYBOARD := {
	drop = "Click to drop, hold to throw the crate   |   F: place it",
	place = "Click to place the crate   |   R: turn   |   G: grid",
	set_down = "Click to set the crate down   |   R: turn   |   G: grid",
	mount = "Click to mount the crate here",
	pick_up = "E: pick up the crate",
	removal_hint = "F, then hold click: take the crate off",
	removal_mode = "Removal mode: hold click on something to take it off   |   F: done",
	removal_pick_up = "E: pick up the crate   |   F: leave removal mode",
	removal_take = "Hold click to take the crate off   |   F: done",
	pick_up_primary = "Click to pick up the crate",
	pick_up_either = "Click or E to pick up the crate",
	removal_loose = "F: leave removal mode, then click to pick up the crate",
}
const XBOX := {
	drop = "RB to drop, hold to throw the crate   |   Y: place it",
	place = "RB to place the crate   |   LB: turn   |   D-pad right: grid",
	set_down = "RB to set the crate down   |   LB: turn   |   D-pad right: grid",
	mount = "RB to mount the crate here",
	pick_up = "X: pick up the crate",
	removal_hint = "Y, then hold RB: take the crate off",
	removal_mode = "Removal mode: hold RB on something to take it off   |   Y: done",
	removal_pick_up = "X: pick up the crate   |   Y: leave removal mode",
	removal_take = "Hold RB to take the crate off   |   Y: done",
	pick_up_primary = "RB to pick up the crate",
	pick_up_either = "RB or X to pick up the crate",
	removal_loose = "Y: leave removal mode, then RB to pick up the crate",
}
const PLAYSTATION := {
	drop = "R1 to drop, hold to throw the crate   |   Triangle: place it",
	place = "R1 to place the crate   |   L1: turn   |   D-pad right: grid",
	set_down = "R1 to set the crate down   |   L1: turn   |   D-pad right: grid",
	mount = "R1 to mount the crate here",
	pick_up = "Square: pick up the crate",
	removal_hint = "Triangle, then hold R1: take the crate off",
	removal_mode = "Removal mode: hold R1 on something to take it off   |   Triangle: done",
	removal_pick_up = "Square: pick up the crate   |   Triangle: leave removal mode",
	removal_take = "Hold R1 to take the crate off   |   Triangle: done",
	pick_up_primary = "R1 to pick up the crate",
	pick_up_either = "R1 or Square to pick up the crate",
	removal_loose = "Triangle: leave removal mode, then R1 to pick up the crate",
}
const GENERIC := {
	drop = "Right bumper to drop, hold to throw the crate   |   Top button: place it",
	place = "Right bumper to place the crate   |   Left bumper: turn   |   D-pad right: grid",
	set_down = "Right bumper to set the crate down   |   Left bumper: turn   |   D-pad right: grid",
	mount = "Right bumper to mount the crate here",
	pick_up = "Left button: pick up the crate",
	removal_hint = "Top button, then hold right bumper: take the crate off",
	removal_mode = "Removal mode: hold right bumper on something to take it off   |   Top button: done",
	removal_pick_up = "Left button: pick up the crate   |   Top button: leave removal mode",
	removal_take = "Hold right bumper to take the crate off   |   Top button: done",
	pick_up_primary = "Right bumper to pick up the crate",
	pick_up_either = "Right bumper or left button to pick up the crate",
	removal_loose = "Top button: leave removal mode, then right bumper to pick up the crate",
}
const FRENCH_KEYBOARD := {
	drop = "Clic : lâcher, maintenir : lancer crate   |   F : le poser",
	place = "Clic : poser crate   |   R : tourner   |   G : grille",
	set_down = "Clic : déposer crate   |   R : tourner   |   G : grille",
	pick_up = "E : ramasser crate",
	removal_hint = "F, puis maintenir le clic : retirer crate",
	removal_mode = "Mode retrait : maintenir le clic sur un objet pour le retirer   |   F : terminé",
	removal_take = "Maintenir le clic pour retirer crate   |   F : terminé",
	pick_up_primary = "Clic : ramasser crate",
	pick_up_either = "Clic ou E : ramasser crate",
	removal_loose = "F : quitter le mode retrait, puis clic : ramasser crate",
}
const FRENCH_PLAYSTATION := {
	drop = "R1 : lâcher, maintenir : lancer crate   |   Triangle : le poser",
	place = "R1 : poser crate   |   L1 : tourner   |   Croix droite : grille",
	set_down = "R1 : déposer crate   |   L1 : tourner   |   Croix droite : grille",
	pick_up = "Carré : ramasser crate",
	removal_hint = "Triangle, puis maintenir R1 : retirer crate",
	removal_take = "Maintenir R1 pour retirer crate   |   Triangle : terminé",
	pick_up_primary = "R1 : ramasser crate",
	pick_up_either = "R1 ou Carré : ramasser crate",
}

var bad := 0
var _frame := 0
var _kit: ItemKit
var _carrier: ItemCarrier
var _crate: ItemDefinition
var _held: ItemInstance
var _loose: ItemInstance
var _fixed: ItemInstance
var _point: ItemMountPoint
var _changes: Array[String] = []


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _physics_process(_delta: float) -> bool:
	_frame += 1
	match _frame:
		1:
			_setup()
		4:
			_check_families()
			_check_prompts()
			_check_labels()
			_check_rebinding()
			_check_french()
			_check_glyphs()
			_check_device_notes()
			# The tracker node sees input pushed through the viewport.
			_reset()
			var pad := InputEventJoypadButton.new()
			pad.device = 3
			pad.button_index = JOY_BUTTON_A
			pad.pressed = true
			root.push_input(pad)
		6:
			expect(root.get_node_or_null("ItemKitInputTracker") != null, "the tracker node is in the tree")
			expect(ItemKitBindings.last_device == ItemKitBindings.Device.JOYPAD and ItemKitBindings.last_joypad == 3,
				"a pad button pushed through the viewport makes the pad the last-used device")
			var key := InputEventKey.new()
			key.physical_keycode = KEY_W
			key.pressed = true
			root.push_input(key)
		8:
			expect(ItemKitBindings.last_device == ItemKitBindings.Device.KEYBOARD_MOUSE,
				"a key pushed through the viewport switches back to the keyboard")
			_start_carrier_rebind()
		12:
			_check_carrier_rebind()
			_finish()
			return true
	return false


func _setup() -> void:
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position.y = -0.5
	root.add_child(floor_body)
	_kit = ItemKit.new()
	root.add_child(_kit)
	_crate = _box_item("crate", Vector3(0.5, 0.5, 0.5))
	var player := CharacterBody3D.new()
	player.position = Vector3(0, 0, 10)
	var eye := Camera3D.new()
	eye.position.y = 1.6
	player.add_child(eye)
	_carrier = ItemCarrier.new()
	_carrier.eye = eye
	player.add_child(_carrier)
	root.add_child(player)
	# The check sets the state and asks for prompts itself (until the
	# per-step rebind check).
	_carrier.process_mode = Node.PROCESS_MODE_DISABLED
	_held = _kit.spawn_held(_crate, _carrier.hand)
	_loose = _kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(-6, 0, 6)))
	_fixed = _kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(3, 0, 0)), null, true)
	_point = ItemMountPoint.new()
	root.add_child(_point)


func _reset() -> void:
	ItemKitBindings.last_device = ItemKitBindings.Device.KEYBOARD_MOUSE
	ItemKitBindings.last_joypad = 0
	ItemKitBindings.pad_family_override = &""
	ItemKitBindings.glyphs = {}
	ItemKitBindings.glyph_provider = Callable()


# Uses a pad (device 0: none is connected, so its family is detected as
# generic unless `family` overrides it).
func _use_pad(family: StringName) -> void:
	_reset()
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	pad.pressed = true
	ItemKitBindings.note_event(pad)
	ItemKitBindings.pad_family_override = family


## Every prompt, from the carrier's own code paths.
func _prompts() -> Dictionary:
	var s := {}
	_carrier.held = _held
	_carrier.placing = false
	_carrier._update_prompt()
	s.drop = _carrier.prompt
	_carrier.placing = true
	_carrier._spot = {}
	_carrier._update_prompt()
	s.place = _carrier.prompt
	ProjectSettings.set_setting("item_kit/placement/world_state", "LOOSE")
	_carrier._update_prompt()
	s.set_down = _carrier.prompt
	ProjectSettings.set_setting("item_kit/placement/world_state", null)
	_carrier._spot = {valid = true, snap = _point}
	_carrier._update_prompt()
	s.mount = _carrier.prompt
	_carrier.placing = false
	_carrier._spot = {}
	_carrier.held = null
	_carrier.removing = false
	s.pick_up = _carrier._empty_hand_prompt(_loose)
	s.removal_hint = _carrier._empty_hand_prompt(_fixed)
	_carrier.removing = true
	s.removal_mode = _carrier._empty_hand_prompt(null)
	s.removal_pick_up = _carrier._empty_hand_prompt(_loose)
	s.removal_take = _carrier._empty_hand_prompt(_fixed)
	_carrier.removing = false
	# Picking up with primary (#39).
	_carrier.pick_up_with = "primary"
	s.pick_up_primary = _carrier._empty_hand_prompt(_loose)
	_carrier.removing = true
	s.removal_loose = _carrier._empty_hand_prompt(_loose)
	_carrier.removing = false
	_carrier.pick_up_with = "both"
	s.pick_up_either = _carrier._empty_hand_prompt(_loose)
	_carrier.pick_up_with = "inherit"
	return s


func _compare(got: Dictionary, want: Dictionary, label: String) -> void:
	for k in want:
		expect(got.get(k) == want[k], "%s %s: '%s' (want '%s')" % [label, k, got.get(k), want[k]])


# --- Pad families --------------------------------------------------------------

func _check_families() -> void:
	var cases := [
		["Xbox Series X Controller", "", {}, ItemKitBindings.FAMILY_XBOX],
		["XInput Gamepad", "", {}, ItemKitBindings.FAMILY_XBOX],
		["", "030000005e0400008e02000000007200", {}, ItemKitBindings.FAMILY_XBOX],
		["PS5 Controller", "", {}, ItemKitBindings.FAMILY_PLAYSTATION],
		["DualSense Wireless Controller", "", {}, ItemKitBindings.FAMILY_PLAYSTATION],
		["PS4 Controller", "", {}, ItemKitBindings.FAMILY_PLAYSTATION],
		["Wireless Controller", "030000004c050000cc09000000006800", {}, ItemKitBindings.FAMILY_PLAYSTATION],
		["", "", {vendor_id = 0x054c}, ItemKitBindings.FAMILY_PLAYSTATION],
		["Some Pad", "", {vendor_id = 0x045e}, ItemKitBindings.FAMILY_XBOX],
		# Negative controls: other pads are generic.
		["Nintendo Switch Pro Controller", "030000007e0500000920000000000000", {}, ItemKitBindings.FAMILY_GENERIC],
		["Logitech Dual Action", "030000006d04000016c2000000000000", {}, ItemKitBindings.FAMILY_GENERIC],
		["", "", {}, ItemKitBindings.FAMILY_GENERIC],
		["", "zz", {}, ItemKitBindings.FAMILY_GENERIC],
	]
	for c: Array in cases:
		var got := ItemKitBindings.detect_family(c[0], c[1], c[2])
		expect(got == c[3], "family of '%s' %s %s: %s (want %s)" % [c[0], c[1], c[2], got, c[3]])
	_reset()
	expect(ItemKitBindings.pad_family() == ItemKitBindings.FAMILY_GENERIC,
		"negative control: an unconnected pad reports nothing, so it's generic")
	ItemKitBindings.pad_family_override = ItemKitBindings.FAMILY_PLAYSTATION
	expect(ItemKitBindings.pad_family() == ItemKitBindings.FAMILY_PLAYSTATION, "the override wins")
	_reset()


# --- Prompts per device ----------------------------------------------------------

func _check_prompts() -> void:
	TranslationServer.set_locale("en")
	_reset()
	_compare(_prompts(), KEYBOARD, "keyboard (byte-identical to before #25):")
	_use_pad(ItemKitBindings.FAMILY_XBOX)
	_compare(_prompts(), XBOX, "Xbox:")
	_use_pad(ItemKitBindings.FAMILY_PLAYSTATION)
	_compare(_prompts(), PLAYSTATION, "PlayStation:")
	_use_pad(&"")
	_compare(_prompts(), GENERIC, "unknown pad:")
	_reset()
	_compare(_prompts(), KEYBOARD, "back on the keyboard:")


# --- Labels and placeholders -----------------------------------------------------

func _check_labels() -> void:
	_reset()
	var want := {
		item_kit_interact = "E", item_kit_primary = "click", item_kit_place_further = "wheel up",
		item_kit_place_closer = "wheel down", item_kit_place_cancel = "right click", item_kit_place_grid = "G",
	}
	for action: StringName in want:
		expect(ItemKitSettings.binding_label(action) == want[action],
			"keyboard label of %s: '%s'" % [action, ItemKitSettings.binding_label(action)])
	expect(ItemKitSettings.binding_label(&"interact") == "E", "a kit verb works as the action")
	expect(ItemKitSettings.binding_label(&"item_kit_primary", true) == "hold click", "held form")
	expect(ItemKitSettings.binding_label(&"no_such_action") == "", "negative control: a missing action has no label")

	# A game's own actions.
	InputMap.add_action(&"jump")
	var space := InputEventKey.new()
	space.physical_keycode = KEY_SPACE
	InputMap.action_add_event(&"jump", space)
	var fire := InputEventJoypadMotion.new()
	fire.axis = JOY_AXIS_TRIGGER_RIGHT
	fire.axis_value = 1.0
	InputMap.add_action(&"fire")
	InputMap.action_add_event(&"fire", fire)
	var look := InputEventJoypadMotion.new()
	look.axis = JOY_AXIS_LEFT_Y
	look.axis_value = -1.0
	InputMap.add_action(&"look_up")
	InputMap.action_add_event(&"look_up", look)
	var odd := InputEventJoypadButton.new()
	odd.button_index = 40 as JoyButton
	InputMap.add_action(&"odd")
	InputMap.action_add_event(&"odd", odd)
	var save := InputEventKey.new()
	save.physical_keycode = KEY_S
	save.ctrl_pressed = true
	InputMap.add_action(&"save")
	InputMap.action_add_event(&"save", save)
	var logical := InputEventKey.new()
	logical.keycode = KEY_T
	InputMap.add_action(&"talk")
	InputMap.action_add_event(&"talk", logical)
	InputMap.add_action(&"nothing_bound")

	expect(ItemKitSettings.binding_label(&"jump") == "Space" and ItemKitSettings.binding_label(&"jump", true) == "hold Space",
		"a game's action: '%s'" % ItemKitSettings.binding_label(&"jump"))
	expect(ItemKitSettings.binding_label(&"save") == "Ctrl+S", "with a modifier: '%s'" % ItemKitSettings.binding_label(&"save"))
	expect(ItemKitSettings.binding_label(&"talk") == "T", "a keycode-only key: '%s'" % ItemKitSettings.binding_label(&"talk"))
	expect(ItemKitSettings.binding_label(&"nothing_bound") == "unbound", "negative control: nothing bound says so")
	expect(ItemKitBindings.resolve("{Jump} to jump, {hold:jump} to fly, {jump}") == "Space to jump, hold Space to fly, Space",
		"placeholders of a game's action: '%s'" % ItemKitBindings.resolve("{Jump} to jump, {hold:jump} to fly, {jump}"))
	expect(ItemKitBindings.resolve("{nope}, {item}, {hold:nope}, {}") == "{nope}, {item}, {hold:nope}, {}",
		"negative control: unknown placeholders stay as written")
	expect(ItemKitText.text("{Interact} or {jump}") == "E or Space", "text() resolves plain text too")
	expect(ItemKitText.text("{interact}", {interact = "the args"}) == "the args", "an arg of the same name wins")
	# A pad player: the game's key-only action shows the key; pad labels per family.
	_use_pad(ItemKitBindings.FAMILY_XBOX)
	expect(ItemKitSettings.binding_label(&"jump") == "Space", "negative control: no pad binding, the key shows")
	expect(ItemKitSettings.binding_label(&"fire") == "RT" and ItemKitSettings.binding_label(&"fire", true) == "hold RT",
		"Xbox trigger: '%s'" % ItemKitSettings.binding_label(&"fire"))
	expect(ItemKitSettings.binding_label(&"look_up") == "left stick up", "stick direction (generic name)")
	expect(ItemKitSettings.binding_label(&"odd") == "button 40", "an unnamed button: '%s'" % ItemKitSettings.binding_label(&"odd"))
	_use_pad(ItemKitBindings.FAMILY_PLAYSTATION)
	expect(ItemKitSettings.binding_label(&"fire") == "R2", "PlayStation trigger: '%s'" % ItemKitSettings.binding_label(&"fire"))
	_use_pad(&"")
	expect(ItemKitSettings.binding_label(&"fire") == "right trigger", "generic trigger")
	# Keyboard player: the pad-only action shows its pad button.
	_reset()
	expect(ItemKitSettings.binding_label(&"fire") == "right trigger",
		"a pad-only action on the keyboard shows the pad button: '%s'" % ItemKitSettings.binding_label(&"fire"))
	for a: StringName in [&"jump", &"fire", &"look_up", &"odd", &"save", &"talk", &"nothing_bound"]:
		InputMap.erase_action(a)


# --- Rebinding ----------------------------------------------------------------------

func _check_rebinding() -> void:
	var action := ItemKitSettings.action("interact")
	var saved := InputMap.action_get_events(action)
	InputMap.action_erase_events(action)
	var q := InputEventKey.new()
	q.physical_keycode = KEY_Q
	InputMap.action_add_event(action, q)
	_reset()
	expect(_prompts().pick_up == "Q: pick up the crate", "rebound to Q: '%s'" % _prompts().pick_up)
	_use_pad(ItemKitBindings.FAMILY_XBOX)
	expect(_prompts().pick_up == "Q: pick up the crate", "negative control: no pad button left, a pad player sees Q")
	var a := InputEventJoypadButton.new()
	a.button_index = JOY_BUTTON_A
	InputMap.action_add_event(action, a)
	expect(_prompts().pick_up == "A: pick up the crate", "a pad button added: '%s'" % _prompts().pick_up)
	ItemKitBindings.pad_family_override = ItemKitBindings.FAMILY_PLAYSTATION
	expect(_prompts().pick_up == "Cross: pick up the crate", "PlayStation: '%s'" % _prompts().pick_up)
	InputMap.action_erase_events(action)
	expect(_prompts().pick_up == "Unbound: pick up the crate", "nothing bound (capitalized): '%s'" % _prompts().pick_up)
	for e in saved:
		InputMap.action_add_event(action, e)
	_reset()
	expect(_prompts().pick_up == KEYBOARD.pick_up, "the old binding back")


# --- French ---------------------------------------------------------------------------

func _check_french() -> void:
	expect(ItemKitText.add_language_file(FR_FILE), "the fr test file adds a locale")
	TranslationServer.set_locale("fr")
	_reset()
	_compare(_prompts(), FRENCH_KEYBOARD, "French keyboard:")
	expect(ItemKitSettings.binding_label(&"item_kit_place_cancel") == "clic droit", "a French mouse label")
	_use_pad(ItemKitBindings.FAMILY_PLAYSTATION)
	_compare(_prompts(), FRENCH_PLAYSTATION, "French PlayStation:")
	_use_pad(&"")
	expect(_prompts().pick_up == "Bouton de gauche : ramasser crate", "French generic pad: '%s'" % _prompts().pick_up)
	_reset()
	TranslationServer.set_locale("en")
	ItemKitText.remove_language_file(FR_FILE)
	_compare(_prompts(), KEYBOARD, "the fr file removed, English again:")


# --- Glyphs -----------------------------------------------------------------------------

func _check_glyphs() -> void:
	var rb := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
	var shoulder := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
	var hooked := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
	var e_key := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
	_use_pad(ItemKitBindings.FAMILY_XBOX)
	expect(ItemKitSettings.binding_glyph(&"item_kit_primary") == null, "negative control: no glyphs, null")
	ItemKitBindings.glyphs = {
		&"xbox": {&"RIGHT_SHOULDER": rb},
		&"generic": {&"RIGHT_SHOULDER": shoulder},
		&"keyboard": {&"E": e_key},
	}
	expect(ItemKitSettings.binding_glyph(&"item_kit_primary") == rb, "the Xbox table's glyph")
	expect(_prompts().drop == XBOX.drop, "the prompt text is unchanged with glyphs set")
	ItemKitBindings.pad_family_override = ItemKitBindings.FAMILY_PLAYSTATION
	expect(ItemKitSettings.binding_glyph(&"item_kit_primary") == shoulder, "a family missing a control falls back to generic")
	ItemKitBindings.glyph_provider = func(family: StringName, control: StringName, _event: InputEvent) -> Texture2D:
		return hooked if family == ItemKitBindings.FAMILY_PLAYSTATION and control == &"RIGHT_SHOULDER" else null
	expect(ItemKitSettings.binding_glyph(&"item_kit_primary") == hooked, "the provider wins")
	expect(ItemKitSettings.binding_glyph(&"item_kit_place_rotate") == null, "the provider's null falls to the table (none)")
	ItemKitBindings.last_device = ItemKitBindings.Device.KEYBOARD_MOUSE
	expect(ItemKitSettings.binding_glyph(&"item_kit_interact") == e_key, "a keyboard glyph")
	expect(ItemKitSettings.binding_glyph(&"item_kit_primary") == null, "negative control: no glyph for the mouse button")
	var trig := InputEventJoypadMotion.new()
	trig.axis = JOY_AXIS_TRIGGER_RIGHT
	trig.axis_value = 1.0
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	expect(ItemKitBindings.control_id(trig) == &"TRIGGER_RIGHT" and ItemKitBindings.control_id(click) == &"MOUSE_LEFT",
		"control ids")
	_reset()


# --- Last-used device ---------------------------------------------------------------------

func _check_device_notes() -> void:
	_reset()
	var small := InputEventJoypadMotion.new()
	small.axis = JOY_AXIS_LEFT_X
	small.axis_value = 0.2
	small.device = 1
	ItemKitBindings.note_event(small)
	expect(ItemKitBindings.last_device == ItemKitBindings.Device.KEYBOARD_MOUSE,
		"negative control: a stick barely moved isn't using the pad")
	small.axis_value = -0.8
	ItemKitBindings.note_event(small)
	expect(ItemKitBindings.last_device == ItemKitBindings.Device.JOYPAD and ItemKitBindings.last_joypad == 1,
		"a stick pushed is")
	var twitch := InputEventMouseMotion.new()
	twitch.relative = Vector2(0.5, 0)
	ItemKitBindings.note_event(twitch)
	expect(ItemKitBindings.last_device == ItemKitBindings.Device.JOYPAD, "negative control: a mouse twitch isn't")
	twitch.relative = Vector2(12, 3)
	ItemKitBindings.note_event(twitch)
	expect(ItemKitBindings.last_device == ItemKitBindings.Device.KEYBOARD_MOUSE, "a mouse move is")
	_reset()


# --- The carrier's own per-step work ----------------------------------------------------

func _start_carrier_rebind() -> void:
	_reset()
	_carrier.held = _held
	_carrier.placing = false
	_carrier.process_mode = Node.PROCESS_MODE_INHERIT
	_carrier.prompt_changed.connect(func(t: String) -> void: _changes.append(t))
	var action := ItemKitSettings.action("place_mode")
	var events := InputMap.action_get_events(action)
	InputMap.action_erase_events(action)
	var t := InputEventKey.new()
	t.physical_keycode = KEY_T
	InputMap.action_add_event(action, t)
	for e in events:
		if e is InputEventJoypadButton:
			InputMap.action_add_event(action, e)


func _check_carrier_rebind() -> void:
	expect(_carrier.prompt == "Click to drop, hold to throw the crate   |   T: place it",
		"the carrier's prompt follows a rebind: '%s'" % _carrier.prompt)
	expect(_changes.has("Click to drop, hold to throw the crate   |   T: place it"), "prompt_changed fired with it")


func _finish() -> void:
	_reset()
	ItemVisualsDefault.clear_cache()
	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	for n in root.get_children():
		n.queue_free()
	quit(1 if bad > 0 else 0)


func _box_item(display_name: String, size: Vector3) -> ItemDefinition:
	var model := Node3D.new()
	var body := StaticBody3D.new()
	model.add_child(body)
	body.owner = model
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position.y = size.y * 0.5
	body.add_child(shape)
	shape.owner = model
	var packed := PackedScene.new()
	packed.pack(model)
	model.free()
	var def := ItemDefinition.new()
	def.display_name = display_name
	def.id_override = StringName(display_name.to_lower())
	def.mass = 5.0
	def.scene = packed
	return def
