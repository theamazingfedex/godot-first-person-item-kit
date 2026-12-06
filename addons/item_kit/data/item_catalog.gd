class_name ItemCatalog
extends RefCounted
## Every item in the game: each ItemDefinition saved anywhere under the
## folders in the project setting item_kit/catalog/roots (default
## res://items; sub-folders included). Adding an item is saving its
## definition there; nothing has to be registered in code. Definitions made
## in code (with an id_override) can be added with register(); they stay
## across reload() until unregister() or clear().
##
## Ids are file names (or id_override), so they must be unique across the
## folders; a duplicate is reported and the first one found (alphabetically
## by path) wins.

static var _by_id := {}
static var _all: Array[ItemDefinition] = []
static var _loaded := false
## Definitions added with register(), by id, added again after every scan.
## Held in another script: ItemCatalog.reload() resets this one's static vars.
const _Registered := preload("res://addons/item_kit/data/item_catalog_registered.gd")


## The item with this id (its file name), or null.
static func get_item(id: String) -> ItemDefinition:
	_ensure_loaded()
	return _by_id.get(id)


## Every item, sorted by display name.
static func all() -> Array[ItemDefinition]:
	_ensure_loaded()
	return _all


## Every item of a category (null: every item), sorted by display name.
static func in_category(category: ItemCategory) -> Array[ItemDefinition]:
	var out: Array[ItemDefinition] = []
	for def in all():
		if category == null or def.category == category:
			out.append(def)
	return out


## Every category used by an item, sorted by display name.
static func categories() -> Array[ItemCategory]:
	var out: Array[ItemCategory] = []
	for def in all():
		if def.category != null and def.category not in out:
			out.append(def.category)
	out.sort_custom(func(a: ItemCategory, b: ItemCategory) -> bool: return a.display_name < b.display_name)
	return out


## Forgets every item (when the game quits), registered ones too; the found
## ones are found again on next use.
static func clear() -> void:
	for def in _all:
		def.reset_cache()
	_loaded = false
	_by_id.clear()
	_all.clear()
	_Registered.defs.clear()


## Adds a definition made at run time (one with an id_override, or loaded
## from a file outside the folders). False, with a warning, if its id is
## taken or it has no model. It stays across reload() until unregister().
static func register(def: ItemDefinition) -> bool:
	_ensure_loaded()
	if def == null or def.id.is_empty() or _by_id.has(def.id):
		push_warning("Can't register item %s: no id, or the id is taken" % (def.id if def != null else "null"))
		return false
	if def.scene == null and def.generator == null:
		push_warning("Can't register item %s: it has no scene or generator" % def.id)
		return false
	_Registered.defs[def.id] = def
	_by_id[def.id] = def
	_all.append(def)
	_sort()
	return true


## Removes an item by id (registered or found). False if there's none. A
## found one comes back on reload(); a registered one doesn't.
static func unregister(id: String) -> bool:
	_ensure_loaded()
	var def: ItemDefinition = _by_id.get(id)
	if def == null:
		return false
	if _Registered.defs.get(id) == def:
		_Registered.defs.erase(id)
	_by_id.erase(id)
	_all.erase(def)
	return true


## The folders searched, from item_kit/catalog/roots.
static func roots() -> PackedStringArray:
	return PackedStringArray(ItemKitSettings.value("catalog/roots"))


## Looks again (for tools and tests that add items while running). Items
## added with register() are kept.
## Note: called as `ItemCatalog.reload()`, Godot runs Script.reload() on this
## script instead of this function; that resets every static var here, which
## has the same effect (the next use rescans and re-adds registered items).
static func reload() -> void:
	_loaded = false
	_by_id.clear()
	_all.clear()
	_ensure_loaded()


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var paths: Array[String] = []
	for dir in roots():
		_find_resources(dir.trim_suffix("/"), paths)
	paths.sort()
	for path in paths:
		var res := load(path)
		if not (res is ItemDefinition):
			continue
		var def := res as ItemDefinition
		if _by_id.has(def.id):
			push_warning("Two items are called %s (%s and %s); using the first" % [def.id,
				(_by_id[def.id] as ItemDefinition).resource_path, path])
			continue
		if def.scene == null and def.generator == null:
			push_warning("Item %s has no scene or generator; skipped" % path)
			continue
		_by_id[def.id] = def
		_all.append(def)
	# Registered items were accepted when added, so they win over a file found
	# since with the same id.
	for id: String in _Registered.defs:
		var def: ItemDefinition = _Registered.defs[id]
		var found: ItemDefinition = _by_id.get(id)
		if found != null and found != def:
			push_warning("Item %s is registered and also found at %s; using the registered one" % [id,
				found.resource_path])
			_all.erase(found)
		if found != def:
			_by_id[id] = def
			_all.append(def)
	_sort()


static func _sort() -> void:
	_all.sort_custom(func(a: ItemDefinition, b: ItemDefinition) -> bool: return a.display_name < b.display_name)


## Every .tres/.res file under `dir`. In an exported game resources are
## listed with a ".remap" suffix; that's dropped.
static func _find_resources(dir: String, out: Array[String]) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for sub in d.get_directories():
		_find_resources(dir.path_join(sub), out)
	for file in d.get_files():
		file = file.trim_suffix(".remap")
		if file.ends_with(".tres") or file.ends_with(".res"):
			out.append(dir.path_join(file))
