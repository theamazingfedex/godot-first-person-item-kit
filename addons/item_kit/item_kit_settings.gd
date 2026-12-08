@tool
class_name ItemKitSettings
extends RefCounted
## Item Kit's project settings, each with a default, so a project only sets
## what it wants to change (Project Settings > item_kit/..., visible once the
## plugin is enabled). Read them with ItemKitSettings.value("catalog/roots").
##
## Input: each verb has an action name setting. ensure_input_actions() adds
## an action with a default binding only when the project's input map has no
## action of that name, and only in the running game's InputMap: the
## project's own bindings always win, and project.godot is never written.
## Prompts show the bound keys and buttons: binding_label().

const PREFIX := "item_kit/"

## Every setting and its default.
static var DEFAULTS := {
	# Folders searched (with sub-folders) for ItemDefinition resources.
	"catalog/roots": PackedStringArray(["res://items"]),
	# A script with `static func build(def: ItemDefinition, look) -> Node3D`
	# that builds an item's visual. Empty: the plain default (the model with
	# its own materials, bodies removed).
	"visuals/builder_script": "",
	# Physics layer bits (values, not layer numbers): what static level
	# geometry is on, what item bodies are on, and what gaze rays hit.
	"physics/static_mask": 1,
	"physics/item_layer": 4,
	"physics/interact_mask": 5,
	# Hook up to Impossible Portals (addons/impossible_portals) when the
	# project has it.
	"bridges/impossible_portals": true,
	# How long primary is held on an item, in removal mode, to take it off (s).
	"interaction/removal_hold_time": 0.75,
	# Which verb picks up a loose item: "interact" (E; it also drops),
	# "primary" (a click with an empty hand; E is left to the game) or "both"
	# (either picks up; E still drops). Each ItemCarrier can override it.
	"interaction/pick_up_with": "interact",
	# Placement snaps items to placement hosts' points (ItemMountPoint) when
	# the ghost comes near one. Each ItemCarrier can also turn it off.
	"placement/snap_enabled": true,
	# What placing an item in the world (not on a placement host) leaves it
	# as, for items whose definition says INHERIT: "FIXED" (fixed in place,
	# taken back with removal mode) or "LOOSE" (set down as a loose body).
	"placement/world_state": "FIXED",
	# Action names of the verbs.
	"input/interact": "item_kit_interact",
	"input/primary": "item_kit_primary",
	"input/place_mode": "item_kit_place_mode",
	"input/place_rotate": "item_kit_place_rotate",
	"input/place_further": "item_kit_place_further",
	"input/place_closer": "item_kit_place_closer",
	"input/place_grid": "item_kit_place_grid",
	"input/place_cancel": "item_kit_place_cancel",
	"input/remove_mode": "item_kit_remove_mode",
	# Actions the kit adds also get a gamepad button (DEFAULT_JOYPAD_BINDINGS).
	"input/joypad_defaults": true,
}

## Default bindings of the default actions: a Key, or a MouseButton (as
## {mouse = MOUSE_BUTTON_...}).
const DEFAULT_BINDINGS := {
	"input/interact": KEY_E,
	"input/primary": {mouse = MOUSE_BUTTON_LEFT},
	"input/place_mode": KEY_F,
	"input/place_rotate": KEY_R,
	"input/place_further": {mouse = MOUSE_BUTTON_WHEEL_UP},
	"input/place_closer": {mouse = MOUSE_BUTTON_WHEEL_DOWN},
	"input/place_grid": KEY_G,
	"input/place_cancel": {mouse = MOUSE_BUTTON_RIGHT},
	# F too: removal mode is only with an empty hand, placement mode only
	# while carrying.
	"input/remove_mode": KEY_F,
}

## Default gamepad buttons of the default actions, added with the keys above
## when the setting input/joypad_defaults is on (Xbox / PlayStation names):
## buttons only, so a press and a release are one event each, as with keys.
const DEFAULT_JOYPAD_BINDINGS := {
	"input/interact": JOY_BUTTON_X,  # X / Square
	"input/primary": JOY_BUTTON_RIGHT_SHOULDER,  # RB / R1
	"input/place_mode": JOY_BUTTON_Y,  # Y / Triangle
	"input/place_rotate": JOY_BUTTON_LEFT_SHOULDER,  # LB / L1
	"input/place_further": JOY_BUTTON_DPAD_UP,
	"input/place_closer": JOY_BUTTON_DPAD_DOWN,
	"input/place_grid": JOY_BUTTON_DPAD_RIGHT,
	"input/place_cancel": JOY_BUTTON_B,  # B / Circle
	# Y too, like F: removal mode with an empty hand, placement while carrying.
	"input/remove_mode": JOY_BUTTON_Y,
}


## A setting's value: the project's, or the default.
static func value(key: String) -> Variant:
	assert(DEFAULTS.has(key), "Unknown item_kit setting " + key)
	return ProjectSettings.get_setting(PREFIX + key, DEFAULTS[key])


## The input action name of a verb ("interact", "primary", "place_mode"...).
static func action(verb: String) -> StringName:
	return StringName(value("input/" + verb))


## Adds every verb's action that the input map lacks, with its default
## binding, to the running InputMap. Returns the names added.
static func ensure_input_actions() -> PackedStringArray:
	var added := PackedStringArray()
	for key: String in DEFAULT_BINDINGS:
		var name := StringName(value(key))
		if InputMap.has_action(name):
			continue
		InputMap.add_action(name)
		InputMap.action_add_event(name, _event_for(DEFAULT_BINDINGS[key]))
		if value("input/joypad_defaults") and DEFAULT_JOYPAD_BINDINGS.has(key):
			var pad := InputEventJoypadButton.new()
			pad.device = -1
			pad.button_index = DEFAULT_JOYPAD_BINDINGS[key]
			InputMap.action_add_event(name, pad)
		added.append(name)
	return added


## What to press for `action` (an InputMap action name, the kit's or the
## game's own, or a kit verb such as "interact"), as the kit's prompts show
## it: the binding in the current InputMap for the device the player used
## last ("E", "click", "RB", "Cross"...), in the current language; `hold`:
## its held form ("hold click"). See ItemKitBindings.
static func binding_label(action: StringName, hold := false) -> String:
	return ItemKitBindings.binding_label(action, hold)


## A glyph texture for `action`'s binding, if the game gave one
## (ItemKitBindings.glyphs or glyph_provider), else null: show the text.
static func binding_glyph(action: StringName) -> Texture2D:
	return ItemKitBindings.binding_glyph(action)


## Shows every setting in the editor's Project Settings, with its default
## (only settings the project doesn't have yet are added).
static func register_in_editor() -> void:
	for key: String in DEFAULTS:
		var full := PREFIX + key
		if not ProjectSettings.has_setting(full):
			ProjectSettings.set_setting(full, DEFAULTS[key])
		ProjectSettings.set_initial_value(full, DEFAULTS[key])
		var info := {name = full, type = typeof(DEFAULTS[key])}
		if key == "visuals/builder_script":
			info.hint = PROPERTY_HINT_FILE
			info.hint_string = "*.gd"
		elif key == "placement/world_state":
			info.hint = PROPERTY_HINT_ENUM
			info.hint_string = "FIXED,LOOSE"
		elif key == "interaction/pick_up_with":
			info.hint = PROPERTY_HINT_ENUM
			info.hint_string = "interact,primary,both"
		elif key.begins_with("physics/"):
			info.hint = PROPERTY_HINT_LAYERS_3D_PHYSICS
		ProjectSettings.add_property_info(info)


static func _event_for(binding: Variant) -> InputEvent:
	if binding is Dictionary:
		var mb := InputEventMouseButton.new()
		mb.button_index = binding.mouse
		return mb
	var key := InputEventKey.new()
	key.physical_keycode = binding
	return key
