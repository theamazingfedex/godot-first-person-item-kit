extends SceneTree
## Item Kit's settings: every setting reads its default when the project has
## none, and the project's value when it has one; ensure_input_actions() adds
## each missing verb action with its default binding, and leaves an action the
## project already has (with its own binding) exactly as it is.
## Negative control: before ensure_input_actions() the default actions are
## absent (so the check can tell "added" from "already there").
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/settings_check.gd

var bad := 0


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _initialize() -> void:
	# Defaults.
	for key: String in ItemKitSettings.DEFAULTS:
		if not ProjectSettings.has_setting(ItemKitSettings.PREFIX + key):
			expect(ItemKitSettings.value(key) == ItemKitSettings.DEFAULTS[key], "default of " + key)
	expect(ItemKitSettings.action("interact") == &"item_kit_interact", "default action name")

	# A project's own value wins.
	ProjectSettings.set_setting("item_kit/catalog/roots", PackedStringArray(["res://content/things"]))
	expect(ItemKitSettings.value("catalog/roots") == PackedStringArray(["res://content/things"]), "project value read")
	ProjectSettings.set_setting("item_kit/catalog/roots", null)
	expect(ItemKitSettings.value("catalog/roots") == PackedStringArray(["res://items"]), "cleared value falls back")

	# The project renames one verb and binds it itself.
	ProjectSettings.set_setting("item_kit/input/interact", "use")
	InputMap.add_action(&"use")
	var own := InputEventKey.new()
	own.physical_keycode = KEY_K
	InputMap.action_add_event(&"use", own)

	# Negative control: nothing is there before ensuring.
	expect(not InputMap.has_action(&"item_kit_primary"), "negative control: primary absent before ensure")

	var added := ItemKitSettings.ensure_input_actions()
	expect(not added.has("use"), "the project's own action isn't re-added")
	var events := InputMap.action_get_events(&"use")
	expect(events.size() == 1 and (events[0] as InputEventKey).physical_keycode == KEY_K, "the project's binding is kept")
	expect(not InputMap.has_action(&"item_kit_interact"), "a renamed verb doesn't add the default name")
	expect(added.size() == ItemKitSettings.DEFAULT_BINDINGS.size() - 1, "every other verb added (%d)" % added.size())
	var primary := InputMap.action_get_events(&"item_kit_primary")
	expect(primary.size() == 1 and primary[0] is InputEventMouseButton
		and (primary[0] as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT, "primary is the left button")
	var place := InputMap.action_get_events(&"item_kit_place_mode")
	expect(place.size() == 1 and (place[0] as InputEventKey).physical_keycode == KEY_F, "place mode is F")
	var remove := InputMap.action_get_events(&"item_kit_remove_mode")
	expect(remove.size() == 1 and (remove[0] as InputEventKey).physical_keycode == KEY_F, "removal mode is F")
	expect(is_equal_approx(ItemKitSettings.value("interaction/removal_hold_time"), 0.75), "removal hold time 0.75 s")
	# Ensuring twice adds nothing.
	expect(ItemKitSettings.ensure_input_actions().is_empty(), "second ensure adds nothing")
	ProjectSettings.set_setting("item_kit/input/interact", null)

	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	quit(1 if bad > 0 else 0)
