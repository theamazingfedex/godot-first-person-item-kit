extends SceneTree
## Item Kit's data layer with nothing from any game: ItemCatalog searches the
## folders in item_kit/catalog/roots (sub-folders too), the first of two
## items with one id wins (by path), definitions without a model are
## skipped, ".remap" names (an exported game) are read as the resource,
## register()/unregister() and id_override, registered items kept across
## reload() (and winning over a file of the same id found later); tags (has_tag, has_any_tag,
## ItemInstance.has_tag; old .tres files load with none); ItemMarkers come
## back from marker(); the default visual builder strips bodies and
## collision but keeps meshes, tints the bad ghost, and a project's
## builder_script replaces it.
## Negative controls: with only the second folder the duplicate comes from
## there; the raw model does have bodies (so stripping is really tested); a
## second register() of one id is refused; an unregister()ed or clear()ed
## registered item doesn't come back on reload(), while an unregistered found
## item does (reload really rescans); missing, wrong-case and empty tag
## queries are false.
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/data_check.gd

const DIR := "user://item_kit_data_check"

var bad := 0


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _initialize() -> void:
	_clean(DIR)
	DirAccess.make_dir_recursive_absolute(DIR + "/a")
	DirAccess.make_dir_recursive_absolute(DIR + "/b/sub")
	var model := _model()
	_save_def(DIR + "/a/crate.tres", "crate A", model)
	_save_def(DIR + "/b/sub/crate.tres", "crate B", model)
	_save_def(DIR + "/b/cone.tres", "cone", model)
	_save_def(DIR + "/b/empty.tres", "no model", null)
	var named := _save_def(DIR + "/b/file_name.tres", "named", model, &"chosen_id")

	# Roots from the setting, several folders.
	ProjectSettings.set_setting("item_kit/catalog/roots", PackedStringArray([DIR + "/a", DIR + "/b"]))
	ItemCatalog.reload()
	expect(ItemCatalog.get_item("crate") != null and ItemCatalog.get_item("crate").display_name == "crate A",
		"the first crate by path wins")
	expect(ItemCatalog.get_item("cone") != null, "found in the second folder")
	expect(ItemCatalog.get_item("empty") == null, "an item without a model is skipped")
	expect(ItemCatalog.get_item("chosen_id") != null and ItemCatalog.get_item("file_name") == null, "id_override names it")
	expect(ItemCatalog.all().size() == 3, "three items (%d)" % ItemCatalog.all().size())
	# Negative control: only the second folder.
	ProjectSettings.set_setting("item_kit/catalog/roots", PackedStringArray([DIR + "/b"]))
	ItemCatalog.reload()
	expect(ItemCatalog.get_item("crate").display_name == "crate B", "negative control: with only b, b's crate")

	# Exported games list "x.tres.remap".
	var f := FileAccess.open(DIR + "/b/ghost.tres.remap", FileAccess.WRITE)
	f.store_string("[remap]\n")
	f.close()
	var found: Array[String] = []
	ItemCatalog._find_resources(DIR + "/b", found)
	expect(found.has(DIR + "/b/ghost.tres"), ".remap read as the resource")
	DirAccess.remove_absolute(DIR + "/b/ghost.tres.remap")  # not a real resource: keep it out of later scans

	# Made in code.
	var code := ItemDefinition.new()
	code.display_name = "made in code"
	code.id_override = &"made_in_code"
	code.scene = model
	expect(ItemCatalog.register(code), "register a definition made in code")
	expect(ItemCatalog.get_item("made_in_code") == code, "found after register")
	expect(not ItemCatalog.register(code), "negative control: the same id twice is refused")
	ItemCatalog.reload()
	expect(ItemCatalog.get_item("made_in_code") == code, "a registered item is still there after reload()")
	expect(ItemCatalog.all().count(code) == 1, "and listed once in all() (%d)" % ItemCatalog.all().count(code))
	ItemCatalog.reload()
	expect(ItemCatalog.all().count(code) == 1, "still once after a second reload()")
	expect(ItemCatalog.unregister("made_in_code") and ItemCatalog.get_item("made_in_code") == null, "unregister")
	ItemCatalog.reload()
	expect(ItemCatalog.get_item("made_in_code") == null, "negative control: unregistered, it stays gone after reload()")
	# Negative control: a found item unregistered comes back, so reload() really rescans.
	expect(ItemCatalog.unregister("cone") and ItemCatalog.get_item("cone") == null, "unregister a found item")
	ItemCatalog.reload()
	expect(ItemCatalog.get_item("cone") != null, "negative control: a found item comes back on reload()")
	# A file with a registered item's id appearing later: the registered one wins.
	expect(ItemCatalog.register(code), "register again")
	_save_def(DIR + "/b/made_in_code.tres", "made_in_code file", model)
	ItemCatalog.reload()
	expect(ItemCatalog.get_item("made_in_code") == code, "the registered item wins over a file found later")
	expect(ItemCatalog.all().filter(func(d: ItemDefinition) -> bool: return d.id == "made_in_code").size() == 1,
		"only one item with that id in all()")
	DirAccess.remove_absolute(DIR + "/b/made_in_code.tres")
	# clear() forgets registered items too.
	ItemCatalog.clear()
	expect(ItemCatalog.get_item("made_in_code") == null, "negative control: clear() forgets registered items")
	expect(ItemCatalog.get_item("cone") != null, "found items come back after clear()")

	# Tags.
	_check_tags(model)

	# Markers.
	var def: ItemDefinition = ItemCatalog.get_item("cone")
	var handle := def.marker(&"handle")
	expect(not handle.is_empty() and (handle.xform as Transform3D).origin.is_equal_approx(Vector3(0, 0.5, 0.25)),
		"a marker's place")
	expect(def.has_marker(&"handle") and not def.has_marker(&"seat"), "has_marker")
	expect(def.radius() > 0.4 and def.collision_shapes().size() == 1, "shapes read from the model")

	# Default visuals.
	var raw := def.model().instantiate()
	expect(_count(raw, "CollisionObject3D") == 1, "negative control: the raw model has a body")
	raw.free()
	var v := def.build_visual()
	expect(_count(v, "CollisionObject3D") == 0 and _count(v, "CollisionShape3D") == 0, "no bodies or shapes in a visual")
	expect(_count(v, "MeshInstance3D") == 2, "both meshes kept (the one under the body too)")
	v.free()
	var ghost := def.build_visual(ItemVisualsDefault.GHOST_BAD)
	var mesh := _first(ghost, "MeshInstance3D") as MeshInstance3D
	expect(mesh.material_override is StandardMaterial3D
		and (mesh.material_override as StandardMaterial3D).albedo_color.r > 0.9, "the bad ghost is red")
	ghost.free()
	# A project's own builder.
	var builder := GDScript.new()
	builder.source_code = "extends RefCounted\nstatic func build(def, look) -> Node3D:\n\tvar n := Node3D.new()\n\tn.name = \"Custom\"\n\treturn n\n"
	builder.reload()
	ResourceSaver.save(builder, DIR + "/builder.gd")
	ProjectSettings.set_setting("item_kit/visuals/builder_script", DIR + "/builder.gd")
	var custom := def.build_visual()
	expect(custom.name == &"Custom", "the project's builder is used")
	custom.free()
	ProjectSettings.set_setting("item_kit/visuals/builder_script", null)
	ItemVisualsDefault.clear_cache()

	ItemCatalog.clear()
	ProjectSettings.set_setting("item_kit/catalog/roots", null)
	_clean(DIR)
	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	quit(1 if bad > 0 else 0)


# tags, has_tag(), has_any_tag(), ItemInstance.has_tag(); a .tres written
# before tags existed loads with none; tags survive a save and load.
func _check_tags(model: PackedScene) -> void:
	var old_path := DIR + "/old_format.tres"
	var f := FileAccess.open(old_path, FileAccess.WRITE)
	f.store_string("[gd_resource type=\"Resource\" script_class=\"ItemDefinition\" format=3]\n\n"
		+ "[ext_resource type=\"Script\" path=\"res://addons/item_kit/data/item_definition.gd\" id=\"1\"]\n\n"
		+ "[resource]\nscript = ExtResource(\"1\")\ndisplay_name = \"old\"\nmass = 3.0\n")
	f.close()
	var old := ResourceLoader.load(old_path, "", ResourceLoader.CACHE_MODE_IGNORE) as ItemDefinition
	expect(old != null and old.display_name == "old" and old.mass == 3.0, "a .tres without tags loads")
	expect(old != null and old.tags.is_empty() and not old.has_tag(&"wheel"), "a .tres without tags has none")

	var wheel := ItemDefinition.new()
	wheel.scene = model
	wheel.tags = [&"wheel", &"rubber"]
	ResourceSaver.save(wheel, DIR + "/wheel.tres")
	var loaded := ResourceLoader.load(DIR + "/wheel.tres", "", ResourceLoader.CACHE_MODE_IGNORE) as ItemDefinition
	expect(loaded != null and loaded.tags == [&"wheel", &"rubber"], "tags survive save and load")

	expect(wheel.has_tag(&"wheel") and wheel.has_tag(&"rubber"), "has_tag")
	expect(not wheel.has_tag(&"roof_rack"), "negative control: has_tag of a missing tag")
	expect(not wheel.has_tag(&"Wheel"), "negative control: tags are case-sensitive")
	expect(wheel.has_any_tag([&"roof_rack", &"wheel"] as Array[StringName]), "has_any_tag with one match")
	expect(not wheel.has_any_tag([&"roof_rack", &"seat"] as Array[StringName]), "negative control: has_any_tag, no match")
	expect(not wheel.has_any_tag([] as Array[StringName]), "negative control: has_any_tag of nothing")

	expect(ItemInstance.new(wheel).has_tag(&"wheel"), "ItemInstance.has_tag asks its definition")
	expect(not ItemInstance.new(wheel).has_tag(&"seat"), "negative control: ItemInstance.has_tag of a missing tag")
	expect(not ItemInstance.new().has_tag(&"wheel"), "ItemInstance.has_tag without a definition is false")


# A model: a mesh, and a body with a box shape and a second mesh, and a
# "handle" marker.
func _model() -> PackedScene:
	var root := Node3D.new()
	root.name = "Model"
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.position.y = 0.5
	_add(root, root, mesh)
	var body := StaticBody3D.new()
	_add(root, root, body)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1, 1, 1)
	shape.shape = box
	shape.position.y = 0.5
	_add(root, body, shape)
	var inner := MeshInstance3D.new()
	inner.mesh = BoxMesh.new()
	_add(root, body, inner)
	var marker := ItemMarker.new()
	marker.kind = &"handle"
	marker.position = Vector3(0, 0.5, 0.25)
	_add(root, root, marker)
	var packed := PackedScene.new()
	packed.pack(root)
	root.free()
	return packed


func _add(root: Node, parent: Node, n: Node) -> void:
	parent.add_child(n)
	n.owner = root


func _save_def(path: String, display: String, model: PackedScene, id_override := &"") -> ItemDefinition:
	var def := ItemDefinition.new()
	def.display_name = display
	def.scene = model
	def.id_override = id_override
	ResourceSaver.save(def, path)
	return def


func _count(n: Node, type: String) -> int:
	var c := 1 if n.is_class(type) else 0
	for child in n.get_children():
		c += _count(child, type)
	return c


func _first(n: Node, type: String) -> Node:
	if n.is_class(type):
		return n
	for child in n.get_children():
		var f := _first(child, type)
		if f != null:
			return f
	return null


func _clean(dir: String) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for sub in d.get_directories():
		_clean(dir.path_join(sub))
	for file in d.get_files():
		d.remove(file)
	DirAccess.remove_absolute(dir)
