class_name ItemKitBindings
extends RefCounted
## Bound-key prompts: what key or button an action is bound to, as text for
## a prompt (or a glyph texture), for the device the player used last.
##
## - Read from the CURRENT InputMap every time, so rebinding (or a project's
##   own bindings) shows at once.
## - Last-used device: keyboard/mouse or a joypad, whichever sent input last
##   (a key, a mouse button or move, a pad button or a stick/trigger past
##   half way). An action with no binding on that device shows its binding
##   on the other one; with none at all, ITEM_KIT_INPUT_UNBOUND.
## - Pads: the family (xbox, playstation, generic) comes from the pad's
##   vendor id (Input.get_joy_info(), else the SDL GUID), then its name
##   (Input.get_joy_name()); pad_family_override forces one (a game's
##   "button prompts" option).
## - Every label is a key in the language file, so it localizes:
##   ITEM_KIT_INPUT_XBOX_<control> / ITEM_KIT_INPUT_PLAYSTATION_<control>,
##   falling back to the generic ITEM_KIT_INPUT_PAD_<control>;
##   ITEM_KIT_INPUT_MOUSE_<button>; ITEM_KIT_INPUT_KEY_<KEY NAME> for named
##   keys (letters and digits show as the key). Keyboard keys bound by
##   physical position show the key at that position in the player's
##   layout (DisplayServer.keyboard_get_label_from_physical()), so AZERTY
##   shows A where QWERTY shows Q.
## - Held form: ITEM_KIT_INPUT_HOLD ("hold {button}"), or a language's own
##   `<label key>_HOLD` for one button (French "maintenir le clic").
## - Glyphs: binding_glyph() returns a texture from glyph_provider or the
##   glyphs table, for games with button art; text stays the default.
##
## The last-used device is one for the whole game, not per local
## (split-screen) player.

enum Device { KEYBOARD_MOUSE, JOYPAD }

const FAMILY_KEYBOARD := &"keyboard"
const FAMILY_XBOX := &"xbox"
const FAMILY_PLAYSTATION := &"playstation"
const FAMILY_GENERIC := &"generic"

const KEY_PREFIX := "ITEM_KIT_INPUT_KEY_"
const MOUSE_PREFIX := "ITEM_KIT_INPUT_MOUSE_"
const PAD_PREFIX := "ITEM_KIT_INPUT_PAD_"
## Pad family → the prefix of its own labels (missing ones: PAD_PREFIX).
const FAMILY_PREFIXES := {
	&"xbox": "ITEM_KIT_INPUT_XBOX_",
	&"playstation": "ITEM_KIT_INPUT_PLAYSTATION_",
}
const HOLD_KEY := "ITEM_KIT_INPUT_HOLD"
const UNBOUND_KEY := "ITEM_KIT_INPUT_UNBOUND"
const MOUSE_BUTTON_KEY := "ITEM_KIT_INPUT_MOUSE_BUTTON"
const PAD_BUTTON_KEY := "ITEM_KIT_INPUT_PAD_BUTTON"
const PAD_AXIS_KEY := "ITEM_KIT_INPUT_PAD_AXIS"

## Vendor ids (USB) of the pad families.
const VENDOR_MICROSOFT := 0x045e
const VENDOR_SONY := 0x054c

## Mouse buttons → control names (labels: MOUSE_PREFIX + name).
const MOUSE_BUTTONS := {
	MOUSE_BUTTON_LEFT: "LEFT", MOUSE_BUTTON_RIGHT: "RIGHT", MOUSE_BUTTON_MIDDLE: "MIDDLE",
	MOUSE_BUTTON_WHEEL_UP: "WHEEL_UP", MOUSE_BUTTON_WHEEL_DOWN: "WHEEL_DOWN",
	MOUSE_BUTTON_WHEEL_LEFT: "WHEEL_LEFT", MOUSE_BUTTON_WHEEL_RIGHT: "WHEEL_RIGHT",
	MOUSE_BUTTON_XBUTTON1: "XBUTTON1", MOUSE_BUTTON_XBUTTON2: "XBUTTON2",
}
## Pad buttons → control names (Godot's JoyButton names; A is the bottom
## face button whatever is printed on it).
const JOY_BUTTONS := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_BACK: "BACK", JOY_BUTTON_GUIDE: "GUIDE", JOY_BUTTON_START: "START",
	JOY_BUTTON_LEFT_STICK: "LEFT_STICK", JOY_BUTTON_RIGHT_STICK: "RIGHT_STICK",
	JOY_BUTTON_LEFT_SHOULDER: "LEFT_SHOULDER", JOY_BUTTON_RIGHT_SHOULDER: "RIGHT_SHOULDER",
	JOY_BUTTON_DPAD_UP: "DPAD_UP", JOY_BUTTON_DPAD_DOWN: "DPAD_DOWN",
	JOY_BUTTON_DPAD_LEFT: "DPAD_LEFT", JOY_BUTTON_DPAD_RIGHT: "DPAD_RIGHT",
	JOY_BUTTON_MISC1: "MISC1", JOY_BUTTON_PADDLE1: "PADDLE1", JOY_BUTTON_PADDLE2: "PADDLE2",
	JOY_BUTTON_PADDLE3: "PADDLE3", JOY_BUTTON_PADDLE4: "PADDLE4", JOY_BUTTON_TOUCHPAD: "TOUCHPAD",
}
## Pad axes → [control name for the negative side, for the positive side].
const JOY_AXES := {
	JOY_AXIS_LEFT_X: ["LEFT_STICK_LEFT", "LEFT_STICK_RIGHT"],
	JOY_AXIS_LEFT_Y: ["LEFT_STICK_UP", "LEFT_STICK_DOWN"],
	JOY_AXIS_RIGHT_X: ["RIGHT_STICK_LEFT", "RIGHT_STICK_RIGHT"],
	JOY_AXIS_RIGHT_Y: ["RIGHT_STICK_UP", "RIGHT_STICK_DOWN"],
	JOY_AXIS_TRIGGER_LEFT: ["TRIGGER_LEFT", "TRIGGER_LEFT"],
	JOY_AXIS_TRIGGER_RIGHT: ["TRIGGER_RIGHT", "TRIGGER_RIGHT"],
}
## A stick or trigger counts as the player using the pad past this.
const AXIS_USE := 0.5
## A mouse move counts as using the mouse past this many pixels.
const MOUSE_MOVE_USE := 2.0

## The device the player used last.
static var last_device := Device.KEYBOARD_MOUSE
## The joypad (device id) the player used last.
static var last_joypad := 0
## Forces every pad's family (FAMILY_XBOX, FAMILY_PLAYSTATION,
## FAMILY_GENERIC): e.g. a game's "button prompts" option. Empty: detected.
static var pad_family_override: StringName = &""
## Glyph textures: family (FAMILY_KEYBOARD for keys and mouse, or a pad
## family) → {control → Texture2D}; controls as control_id(). A pad family
## missing a control falls back to FAMILY_GENERIC's.
static var glyphs := {}
## Optional glyph hook, asked before the table:
## `func(family: StringName, control: StringName, event: InputEvent) -> Texture2D`
## (null: no opinion).
static var glyph_provider := Callable()

static var _tracker: Node
static var _placeholder: RegEx


## Notes which device sent `event` (the tracker calls this for every input
## event; a game feeding input another way may call it too).
static func note_event(event: InputEvent) -> void:
	if event is InputEventJoypadButton:
		_use_joypad(event.device)
	elif event is InputEventJoypadMotion:
		if absf((event as InputEventJoypadMotion).axis_value) >= AXIS_USE:
			_use_joypad(event.device)
	elif event is InputEventKey or event is InputEventMouseButton:
		last_device = Device.KEYBOARD_MOUSE
	elif event is InputEventMouseMotion:
		if (event as InputEventMouseMotion).relative.length() >= MOUSE_MOVE_USE:
			last_device = Device.KEYBOARD_MOUSE


## Starts following the last-used device: adds a small node under the
## scene tree's root that sees every input event (once; again if it was
## freed). Labels call it themselves; nothing happens in the editor.
static func track() -> void:
	if is_instance_valid(_tracker) or Engine.is_editor_hint():
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	_tracker = InputTracker.new()
	_tracker.name = "ItemKitInputTracker"
	tree.root.add_child.call_deferred(_tracker)


## The family of a pad (`device`; -1: the one used last): the override, if
## set, else detect_family() of what the pad reports.
static func pad_family(device := -1) -> StringName:
	if not pad_family_override.is_empty():
		return pad_family_override
	var id := last_joypad if device < 0 else device
	return detect_family(Input.get_joy_name(id), Input.get_joy_guid(id), Input.get_joy_info(id))


## A pad's family from its name, SDL GUID and joy info: the vendor id
## (info `vendor_id`, else bytes 4-5 of the GUID) Microsoft → xbox, Sony →
## playstation; else the name; else generic.
static func detect_family(joy_name: String, guid := "", info := {}) -> StringName:
	var vendor := int(info.get("vendor_id", 0))
	if vendor == 0 and guid.length() >= 12:
		var hex := guid.substr(10, 2) + guid.substr(8, 2)
		if hex.is_valid_hex_number():
			vendor = hex.hex_to_int()
	if vendor == VENDOR_MICROSOFT:
		return FAMILY_XBOX
	if vendor == VENDOR_SONY:
		return FAMILY_PLAYSTATION
	var n := joy_name.to_lower()
	for word in ["xbox", "xinput", "x-box", "microsoft"]:
		if n.contains(word):
			return FAMILY_XBOX
	for word in ["playstation", "dualshock", "dualsense", "sony", "ps3", "ps4", "ps5"]:
		if n.contains(word):
			return FAMILY_PLAYSTATION
	return FAMILY_GENERIC


## The event of `action` shown for the last-used device (an action name, or
## a kit verb such as "interact"): its first binding on that device, else
## its first on the other; null if it has none (or there's no such action).
static func binding_event(action: StringName) -> InputEvent:
	var name := _action_name(action)
	if name.is_empty() or not InputMap.has_action(name):
		return null
	var other: InputEvent = null
	for e: InputEvent in InputMap.action_get_events(name):
		if not (_is_pad(e) or e is InputEventKey or e is InputEventMouseButton):
			continue
		if _is_pad(e) == (last_device == Device.JOYPAD):
			return e
		if other == null:
			other = e
	return other


## What to press for `action` (an action name, or a kit verb), as shown to
## the player: "E", "click", "RB", "Cross"...; `hold`: its held form ("hold
## click"). ITEM_KIT_INPUT_UNBOUND's text when nothing is bound; "" when
## there's no such action.
static func binding_label(action: StringName, hold := false) -> String:
	track()
	var name := _action_name(action)
	if name.is_empty() or not InputMap.has_action(name):
		return ""
	var event := binding_event(name)
	if event == null:
		return ItemKitText.lookup(UNBOUND_KEY)
	var label := _label(event)
	if not hold:
		return label.text
	var own := ItemKitText.lookup(label.key + "_HOLD") if not label.key.is_empty() else ""
	if not own.is_empty() and own != label.key + "_HOLD":
		return own
	return ItemKitText.lookup(HOLD_KEY).format({button = label.text})


## The label of one input event (see binding_label()), for the pad family
## it would be shown for.
static func event_label(event: InputEvent) -> String:
	return _label(event).text if event != null else ""


## A glyph for `action`'s binding on the last-used device, or null (show
## the text): glyph_provider's answer if it gives a Texture2D, else the
## glyphs table.
static func binding_glyph(action: StringName) -> Texture2D:
	var event := binding_event(action)
	if event == null:
		return null
	var family := event_family(event)
	var control := control_id(event)
	if glyph_provider.is_valid():
		var t: Variant = glyph_provider.call(family, control, event)
		if t is Texture2D:
			return t
	var table: Dictionary = glyphs.get(family, {})
	if table.has(control):
		return table[control] as Texture2D
	if family != FAMILY_KEYBOARD:
		return (glyphs.get(FAMILY_GENERIC, {}) as Dictionary).get(control) as Texture2D
	return null


## The family an event's label is for: FAMILY_KEYBOARD for keys and mouse
## buttons, else the pad's (pad_family() of the last-used pad).
static func event_family(event: InputEvent) -> StringName:
	return pad_family() if _is_pad(event) else FAMILY_KEYBOARD


## A stable name of the control an event is: the key as Godot names it
## ("E", "Space", "Ctrl+E"; layout-aware), MOUSE_LEFT..., or a pad's
## "A", "RIGHT_SHOULDER", "TRIGGER_RIGHT", "LEFT_STICK_UP"...
static func control_id(event: InputEvent) -> StringName:
	if event is InputEventKey:
		var k := _key_of(event)
		return StringName(OS.get_keycode_string(k | (event as InputEventKey).get_modifiers_mask())) \
			if k != KEY_NONE else &""
	if event is InputEventMouseButton:
		return StringName("MOUSE_" + str(MOUSE_BUTTONS.get((event as InputEventMouseButton).button_index, "")))
	if event is InputEventJoypadButton:
		return StringName(JOY_BUTTONS.get((event as InputEventJoypadButton).button_index, ""))
	if event is InputEventJoypadMotion:
		return StringName(_axis_name(event))
	return &""


## Fills every binding placeholder in `text` (see ItemKitText): `{verb}`,
## `{action}`, `{hold:verb}`; a capital first letter capitalizes the label.
## Names that aren't a kit verb or an InputMap action stay as they are.
static func resolve(text: String) -> String:
	if not text.contains("{"):
		return text
	if _placeholder == null:
		_placeholder = RegEx.create_from_string("\\{(?:([Hh]old):)?([^{}:\\s]+)\\}")
	var out := ""
	var at := 0
	for m in _placeholder.search_all(text):
		var hold_word := m.get_string(1)
		var name := m.get_string(2)
		var action := _action_name(name)
		var capital := false
		if action.is_empty():
			var lowered := name.substr(0, 1).to_lower() + name.substr(1)
			action = _action_name(lowered)
			capital = not action.is_empty() and lowered != name
		if action.is_empty():
			continue
		if not hold_word.is_empty():
			capital = hold_word == "Hold"
		var label := binding_label(action, not hold_word.is_empty())
		if capital:
			label = label.substr(0, 1).to_upper() + label.substr(1)
		out += text.substr(at, m.get_start() - at) + label
		at = m.get_end()
	return out + text.substr(at)


# A kit verb's action name, or `name` itself if it's an action; "" if
# neither.
static func _action_name(name: StringName) -> StringName:
	if ItemKitSettings.DEFAULT_BINDINGS.has("input/" + String(name)):
		return ItemKitSettings.action(name)
	return name if InputMap.has_action(name) else &""


static func _is_pad(event: InputEvent) -> bool:
	return event is InputEventJoypadButton or event is InputEventJoypadMotion


static func _use_joypad(device: int) -> void:
	last_device = Device.JOYPAD
	last_joypad = maxi(device, 0)


# {text, key}: the label and the language key it came from ("" if none).
static func _label(event: InputEvent) -> Dictionary:
	if event is InputEventKey:
		var k := _key_of(event)
		if k == KEY_NONE:
			return {text = "", key = ""}
		var name := OS.get_keycode_string(k)
		var key := KEY_PREFIX + name.to_upper().replace(" ", "_")
		var shown := _translated(key, name)
		var mods := OS.get_keycode_string(k | (event as InputEventKey).get_modifiers_mask()).trim_suffix(name)
		return {text = mods + shown, key = key if mods.is_empty() else ""}
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var mods := OS.get_keycode_string(mb.get_modifiers_mask())
		var mouse_key: String = MOUSE_PREFIX + str(MOUSE_BUTTONS.get(mb.button_index, ""))
		if not MOUSE_BUTTONS.has(mb.button_index):
			return {text = mods + ItemKitText.lookup(MOUSE_BUTTON_KEY).format({n = mb.button_index}), key = ""}
		return {text = mods + ItemKitText.lookup(mouse_key), key = mouse_key if mods.is_empty() else ""}
	if event is InputEventJoypadButton:
		var button := (event as InputEventJoypadButton).button_index
		if not JOY_BUTTONS.has(button):
			return {text = ItemKitText.lookup(PAD_BUTTON_KEY).format({n = button}), key = ""}
		return _pad_label(JOY_BUTTONS[button])
	if event is InputEventJoypadMotion:
		var axis_name := _axis_name(event)
		if axis_name.is_empty():
			return {text = ItemKitText.lookup(PAD_AXIS_KEY).format({n = (event as InputEventJoypadMotion).axis}), key = ""}
		return _pad_label(axis_name)
	return {text = event.as_text(), key = ""}


# A pad control's label in the last-used pad's family, else the generic one.
static func _pad_label(control: String) -> Dictionary:
	var prefix: String = FAMILY_PREFIXES.get(pad_family(), "")
	if not prefix.is_empty():
		var own := ItemKitText.lookup(prefix + control)
		if own != prefix + control:
			return {text = own, key = prefix + control}
	return {text = ItemKitText.lookup(PAD_PREFIX + control), key = PAD_PREFIX + control}


static func _axis_name(event: InputEventJoypadMotion) -> String:
	var sides: Array = JOY_AXES.get(event.axis, [])
	if sides.is_empty():
		return ""
	return sides[1] if event.axis_value >= 0.0 else sides[0]


# The key a keyboard event shows: a physical key as the player's layout
# labels it; else its keycode, else its key label.
static func _key_of(event: InputEventKey) -> Key:
	if event.physical_keycode != KEY_NONE:
		if DisplayServer.get_name() != "headless":
			var shown := DisplayServer.keyboard_get_label_from_physical(event.physical_keycode)
			if shown != KEY_NONE:
				return shown
		return event.physical_keycode
	if event.keycode != KEY_NONE:
		return event.keycode
	return event.key_label


# The language file's text for `key`, or `fallback` if it has none.
static func _translated(key: String, fallback: String) -> String:
	var s := ItemKitText.lookup(key)
	return fallback if s == key else s


## Sees every input event first (before the GUI), even while paused, and
## tells ItemKitBindings which device it came from.
class InputTracker extends Node:
	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS

	func _input(event: InputEvent) -> void:
		ItemKitBindings.note_event(event)
