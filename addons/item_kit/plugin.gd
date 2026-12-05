@tool
extends EditorPlugin
## Enabling the plugin only shows Item Kit's project settings in the editor
## (with their defaults). Nothing needs it at run time: every setting has a
## default, and missing input actions are added when an ItemCarrier starts.

const Settings = preload("res://addons/item_kit/item_kit_settings.gd")


func _enter_tree() -> void:
	Settings.register_in_editor()
