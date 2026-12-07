class_name ItemKitText
extends RefCounted
## Every text the kit shows (prompts, reasons a spot is refused, item names)
## goes through here, looked up by key in Godot's translation system. The
## kit's own texts are in one language file, `item_kit.en.csv` next to this
## script (Godot's CSV translation format: a `keys` column, then one column
## per locale; `{name}` placeholders are filled in by text()).
##
## Lookup order, for text(key):
## 1. the project's own translations (TranslationServer, the main domain:
##    Project Settings > Localization, or TranslationServer.add_translation),
##    so a project overrides any key by translating it;
## 2. the kit's language files, registered at run time in their own
##    translation domain (DOMAIN), so the kit never needs project.godot
##    edits or an editor import step;
## 3. the English text in item_kit.en.csv (whatever the fallback locale);
## 4. the key itself: a plain sentence a host or rule returns is shown as is.
##
## Bound keys: after `{name}` placeholders are filled from the args, any
## left that name a kit verb (`{interact}`, `{primary}`, `{place_mode}`...)
## or an InputMap action (`{jump}`) show that action's binding for the
## device the player used last, and `{hold:primary}` its held form ("hold
## click"); a capital first letter (`{Primary}`, `{Hold:primary}`)
## capitalizes the label, for a sentence start. See ItemKitBindings.
##
## Reasons (rules, placement hosts' accepts_placement() and snap_spot(),
## removal hosts' can_remove()) are a key or plain text (String), or
## `[key, {placeholder = value}]` for one with values; see reason().

## The translation domain the kit's own language files are registered in.
const DOMAIN := &"item_kit"
## Where the kit's language files are: every `*.csv` here is read.
const LANGUAGE_DIR := "res://addons/item_kit/i18n"
const ENGLISH_FILE := "res://addons/item_kit/i18n/item_kit.en.csv"

static var _loaded := false
static var _english: Translation


## The text for `key` in the current locale (see the lookup order above),
## with `{name}` placeholders filled from `args`. A value that's an
## ItemDefinition or ItemInstance becomes the item's translated name
## (item_name()). An Array key is a reason (`[key, args]`, see reason()).
static func text(key: Variant, args: Dictionary = {}) -> String:
	if key is Array:
		return reason(key).reason
	if key == null:
		return ""
	var k := str(key)
	if k.is_empty():
		return ""
	var s := lookup(k)
	if not args.is_empty():
		s = s.format(_format_args(args))
	return ItemKitBindings.resolve(s)


## The text for `key` in the current locale (the lookup order above), as
## is: no placeholders filled. The key itself when nothing has it.
static func lookup(key: String) -> String:
	if key.is_empty():
		return ""
	_ensure_loaded()
	var s := String(TranslationServer.translate(key))
	var pseudo := TranslationServer.pseudolocalization_enabled
	if s == key or (pseudo and s == String(TranslationServer.pseudolocalize(key))):
		s = String(domain().translate(key))
		if s == key and _english != null:
			var english := String(_english.get_message(key))
			if not english.is_empty():
				s = english
		if pseudo and s != key:
			s = String(TranslationServer.pseudolocalize(s))
	return s


## A reason (a String key or plain text, `[key, args]`, or anything else:
## no reason) as `{reason, reason_key, reason_args}`: `reason` the text to
## show (text()), `reason_key` the untranslated key (or the plain text as
## given), `reason_args` the values. All empty for no reason.
static func reason(value: Variant) -> Dictionary:
	var key := ""
	var args := {}
	if value is String or value is StringName:
		key = String(value)
	elif value is Array and not (value as Array).is_empty():
		var a: Array = value
		key = str(a[0]) if a[0] != null else ""
		if a.size() > 1 and a[1] is Dictionary:
			args = a[1]
	if key.is_empty():
		return {reason = "", reason_key = "", reason_args = {}}
	return {reason = text(key, args), reason_key = key, reason_args = args}


## The item's name as shown: its definition's display_name through text()
## (so a display_name can be a translation key). Takes an ItemDefinition or
## an ItemInstance; "" for null.
static func item_name(item: Variant) -> String:
	var def: ItemDefinition = null
	if item is ItemInstance:
		def = (item as ItemInstance).definition
	elif item is ItemDefinition:
		def = item
	if def == null:
		return ""
	return text(def.display_name)


## The kit's translation domain (made, and the language files read, on
## first use).
static func domain() -> TranslationDomain:
	return TranslationServer.get_or_add_domain(DOMAIN)


## Reads a language file in Godot's CSV translation format (first row
## `keys,<locale>,<locale>...`; columns starting with `_` or `?` are
## skipped) into one Translation per locale, without the editor's import
## step. Ship such a file with a `.import` file saying `importer="keep"`
## so an export includes it as is.
static func read_language_file(path: String) -> Array[Translation]:
	var out: Array[Translation] = []
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("Item Kit: can't read the language file %s" % path)
		return out
	var header := f.get_csv_line()
	var columns := {}
	for i in range(1, header.size()):
		var locale := header[i].strip_edges()
		if locale.is_empty() or locale.begins_with("_") or locale.begins_with("?"):
			continue
		var t := Translation.new()
		t.locale = locale
		columns[i] = t
		out.append(t)
	while not f.eof_reached():
		var row := f.get_csv_line()
		if row.is_empty() or row[0].strip_edges().is_empty():
			continue
		var key := row[0].strip_edges()
		for i: int in columns:
			if i < row.size() and not row[i].is_empty():
				(columns[i] as Translation).add_message(key, row[i])
	return out


## Adds a language file (see read_language_file()) to the kit's domain, so
## its locales translate the kit's keys. The project's own translations
## still win. True if it held at least one locale.
static func add_language_file(path: String) -> bool:
	_ensure_loaded()
	var ts := read_language_file(path)
	var d := domain()
	var added: Dictionary = d.get_meta(&"item_kit_added", {})
	for t in ts:
		d.add_translation(t)
		if not added.has(path):
			added[path] = []
		(added[path] as Array).append(t)
	d.set_meta(&"item_kit_added", added)
	return not ts.is_empty()


## Removes exactly the translations add_language_file(`path`) added (every
## time it was called with that path); other files' translations of the
## same locales, and the kit's own, stay. For tests and language switchers.
static func remove_language_file(path: String) -> void:
	var d := domain()
	var added: Dictionary = d.get_meta(&"item_kit_added", {})
	for t: Translation in added.get(path, []):
		d.remove_translation(t)
	added.erase(path)
	d.set_meta(&"item_kit_added", added)


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var d := domain()
	# A recompiled script loses its static vars, but the domain keeps what
	# it was given: take the English back from it rather than adding twice.
	if d.has_meta(&"item_kit_english"):
		_english = d.get_meta(&"item_kit_english")
		return
	var files := PackedStringArray()
	for file in DirAccess.get_files_at(LANGUAGE_DIR):
		file = file.trim_suffix(".remap")
		if file.get_extension() == "csv" and not files.has(file):
			files.append(file)
	files.sort()
	for file in files:
		var path := LANGUAGE_DIR.path_join(file)
		for t in read_language_file(path):
			d.add_translation(t)
			if path == ENGLISH_FILE and t.locale == "en":
				_english = t
	if _english == null:
		push_warning("Item Kit: no English in %s; texts show as keys" % ENGLISH_FILE)
	else:
		d.set_meta(&"item_kit_english", _english)


static func _format_args(args: Dictionary) -> Dictionary:
	var out := {}
	for k in args:
		var v: Variant = args[k]
		out[k] = item_name(v) if v is ItemDefinition or v is ItemInstance else v
	return out
