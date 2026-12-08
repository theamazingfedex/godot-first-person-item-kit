extends SceneTree
## Localization (#24): every text the kit shows comes from its language file
## (addons/item_kit/i18n/item_kit.en.csv) through Godot's translation system.
## - No user-facing literals in code: every .gd (and .tscn `text`) under
##   addons/item_kit outside tests/ is scanned for string literals that look
##   like text for players (two words, or a %-format with a word), outside
##   warnings/errors/prints/asserts; the rest are named in ALLOWED. Every
##   ITEM_KIT_ key the code uses is in the language file and every key in
##   the file is used.
## - English unchanged: representative prompts (carrier: drop/throw, place,
##   mount, pick up, removal hint, removal mode, removal pick up/take) and
##   reasons (spot_for: each surface, on loose, mounted with no host, in the
##   way; removal_refusal(); ItemMountPoint.refusal(); mount_point_spot();
##   ItemMountHost.accepts_placement(); surface names; describe()) are
##   byte-identical to the texts before #24.
## - A second language: tests/i18n/item_kit_test.fr.csv (every kit key) added
##   with ItemKitText.add_language_file() and the locale set to fr translates
##   every key and every sample above (bound-key placeholders, #25, resolved
##   on both sides; see bindings_check). A project's own translations
##   (tests/i18n/project_test.csv, in the main domain) translate a key a
##   host returns from accepts_placement(), an [key, args] rule reason, an
##   [key, args] can_remove() and snap_spot() reason, and an item display
##   name that's a key; `reason_key` / `reason_args` hold what they came
##   from. A project translation of a kit key wins over the kit's.
## Negative controls: the scanner flags a planted literal (and not the same
## text in push_warning, nor an allowed one) and a key missing from the
## file; with the locale fr but before the fr file is added (and with a
## locale nobody has) the output is English; a plain-text reason and an
## unknown key pass through unchanged; the kit's keys aren't in the main
## domain (the kit edits no project translations); with the project
## override removed the kit's French comes back.
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/i18n_check.gd

const KIT_DIR := "res://addons/item_kit"
const FR_FILE := "res://addons/item_kit/tests/i18n/item_kit_test.fr.csv"
const PROJECT_FILE := "res://addons/item_kit/tests/i18n/project_test.csv"
## Calls whose string arguments are for developers, not players.
const DEBUG_CALLS := ["push_warning", "push_error", "print", "printerr", "prints", "printt", "print_rich",
	"print_verbose", "print_debug", "printraw", "assert"]
## Literals the scanner would flag that aren't shown to players: file (under
## addons/item_kit) → texts.
const ALLOWED := {
	"data/item_generator.gd": ["Shape%d"],  # a node name
}

## A placement host that refuses with a key from the project's translations.
class KeyHost extends StaticBody3D:
	func accepts_placement(_item: ItemInstance, _hit: Dictionary) -> String:
		return "TEST_HOST_REASON"


## A removal host that refuses with [key, args].
class RackHost extends RefCounted:
	func can_remove(item: ItemInstance) -> Variant:
		return ["TEST_REMOVE_FIRST", {item = item}]


## A snapping host whose one point refuses with [key, args].
class SnapHost extends Node3D:
	func snap_spot(item: ItemInstance, hit: Dictionary) -> Dictionary:
		if (hit.get("position", Vector3.ZERO) as Vector3).distance_to(Vector3(40, 0, 40)) > 1.0:
			return {}
		return {transform = Transform3D(Basis.IDENTITY, Vector3(40, 0, 40)),
			reason = ["TEST_SNAP_REFUSED", {item = item.definition, point = "hub"}]}


## A host that snaps with ItemKit.mount_point_spot() and then may change
## the answer's reason ("keep"; "refuse": a key of its own; "accept": no
## reason and valid; "clear": no reason, `valid` left as the point said).
class EditingHost extends StaticBody3D:
	var kit: ItemKit
	var mode := "keep"

	func snap_spot(item: ItemInstance, hit: Dictionary) -> Dictionary:
		var points := get_children().filter(func(n: Node) -> bool: return n is ItemMountPoint)
		var s := kit.mount_point_spot(item, hit, points, self)
		if not s.is_empty() and mode == "refuse":
			s.reason = "TEST_HOST_REASON"
		elif not s.is_empty() and mode == "accept":
			s.reason = ""
			s.valid = true
		elif not s.is_empty() and mode == "clear":
			s.reason = ""
		return s


## A trait that describes itself with a fixed text.
class WordTrait extends ItemTrait:
	var word := ""

	func describe(_values: Dictionary) -> String:
		return word


const ENGLISH := {
	prompt_drop = "Click to drop, hold to throw the crate   |   F: place it",
	prompt_place = "Click to place the crate   |   R: turn   |   G: grid",
	prompt_set_down = "Click to set the crate down   |   R: turn   |   G: grid",
	prompt_mount = "Click to mount the crate here",
	prompt_stack = "Click to stack the crate on the crate   |   R: turn",
	prompt_stack_set_down = "Click to set the crate down on the crate   |   R: turn",
	prompt_pick_up = "E: pick up the crate",
	prompt_removal_hint = "F, then hold click: take the crate off",
	prompt_removal_mode = "Removal mode: hold click on something to take it off   |   F: done",
	prompt_removal_pick_up = "E: pick up the crate   |   F: leave removal mode",
	prompt_removal_take = "Hold click to take the crate off   |   F: done",
	prompt_pick_up_primary = "Click to pick up the crate",
	prompt_pick_up_either = "Click or E to pick up the crate",
	prompt_removal_loose = "F: leave removal mode, then click to pick up the crate",
	prompt_pick_up_setting = "Click to pick up the crate",
	reason_floor = "It goes on the floor",
	reason_floor_or_wall = "It goes on the floor or a wall",
	reason_wall = "It goes on a wall",
	reason_ceiling = "It goes on the ceiling",
	reason_on_loose = "Place it on something that isn't loose",
	reason_no_host = "Nothing here takes it",
	reason_blocked = "Something is in the way",
	removal_nothing = "Nothing to take off",
	removal_in_hand = "It's in a hand",
	removal_loose = "It isn't on anything",
	mount_nothing = "Nothing to put here",
	mount_taken = "The crate is already here",
	mount_wrong = "The crate doesn't go here",
	mount_spot_taken = "The crate is already here",
	host_mount_point = "Put it on a mount point",
	surface_floor = "the floor",
	surface_floor_or_wall = "the floor or a wall",
	surface_wall = "a wall",
	surface_ceiling = "the ceiling",
	describe = "12 V; 250 Ah",
}

const FRENCH := {
	prompt_drop = "Clic : lâcher, maintenir : lancer crate   |   F : le poser",
	prompt_place = "Clic : poser crate   |   R : tourner   |   G : grille",
	prompt_set_down = "Clic : déposer crate   |   R : tourner   |   G : grille",
	prompt_mount = "Clic : monter crate ici",
	prompt_stack = "Clic : empiler crate sur crate   |   R : tourner",
	prompt_stack_set_down = "Clic : déposer crate sur crate   |   R : tourner",
	prompt_pick_up = "E : ramasser crate",
	prompt_removal_hint = "F, puis maintenir le clic : retirer crate",
	prompt_removal_mode = "Mode retrait : maintenir le clic sur un objet pour le retirer   |   F : terminé",
	prompt_removal_pick_up = "E : ramasser crate   |   F : quitter le mode retrait",
	prompt_removal_take = "Maintenir le clic pour retirer crate   |   F : terminé",
	prompt_pick_up_primary = "Clic : ramasser crate",
	prompt_pick_up_either = "Clic ou E : ramasser crate",
	prompt_removal_loose = "F : quitter le mode retrait, puis clic : ramasser crate",
	prompt_pick_up_setting = "Clic : ramasser crate",
	reason_floor = "Ça va au sol",
	reason_floor_or_wall = "Ça va au sol ou au mur",
	reason_wall = "Ça va au mur",
	reason_ceiling = "Ça va au plafond",
	reason_on_loose = "Posez-le sur quelque chose de fixe",
	reason_no_host = "Rien ici ne le prend",
	reason_blocked = "Quelque chose gêne",
	removal_nothing = "Rien à retirer",
	removal_in_hand = "C'est dans une main",
	removal_loose = "Ce n'est posé sur rien",
	mount_nothing = "Rien à mettre ici",
	mount_taken = "crate est déjà ici",
	mount_wrong = "crate ne va pas ici",
	mount_spot_taken = "crate est déjà ici",
	host_mount_point = "Mettez-le sur un point de montage",
	surface_floor = "le sol",
	surface_floor_or_wall = "le sol ou un mur",
	surface_wall = "un mur",
	surface_ceiling = "le plafond",
	describe = "12 V ; 250 Ah",
}

var bad := 0
var _frame := 0
var _kit: ItemKit
var _carrier: ItemCarrier
var _floor: StaticBody3D
var _crate: ItemDefinition
var _lamp: ItemDefinition
var _wall_sign: ItemDefinition
var _shelf: ItemDefinition
var _light: ItemDefinition
var _held: ItemInstance
var _held_shelf: ItemInstance
var _held_sign: ItemInstance
var _held_light: ItemInstance
var _loose: ItemInstance
var _fixed: ItemInstance
var _mounted: ItemInstance
var _occupant: ItemInstance
var _mounted_body: StaticBody3D
var _taken_point: ItemMountPoint
var _wheel_point: ItemMountPoint
var _mount_host: ItemMountHost
var _key_host: KeyHost
var _project: Array[Translation] = []


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _physics_process(_delta: float) -> bool:
	_frame += 1
	match _frame:
		1:
			_check_sources()
			_setup()
		10:
			_check_english()
			_check_french()
			_check_project_keys()
			_finish()
			return true
	return false


# --- Sources -----------------------------------------------------------------

func _check_sources() -> void:
	var flagged := []
	var used := {}
	for path in _files(KIT_DIR):
		var rel := path.trim_prefix(KIT_DIR + "/")
		if rel.begins_with("tests/"):
			continue
		var source := FileAccess.get_file_as_string(path)
		if path.ends_with(".tscn"):
			for m in RegEx.create_from_string("(?m)^text = \"(.+)\"$").search_all(source):
				flagged.append("%s: text = %s" % [rel, m.get_string(1)])
			continue
		for lit: Dictionary in literals_of(source):
			if lit.text.begins_with("ITEM_KIT_"):
				used[lit.text] = true
			if not lit.debug and looks_user_facing(lit.text, lit.pct) \
					and not (ALLOWED.get(rel, []) as Array).has(lit.text):
				flagged.append("%s:%d: \"%s\"" % [rel, lit.line, lit.text])
	expect(flagged.is_empty(), "no user-facing literals outside the language file: %s" % "\n  ".join(flagged))

	# The kit reads its CSV itself: it's kept as is (no import into a
	# .translation), so nothing depends on the editor's import step.
	var import_cfg := ConfigFile.new()
	expect(import_cfg.load(ItemKitText.ENGLISH_FILE + ".import") == OK
		and import_cfg.get_value("remap", "importer", "") == "keep"
		and not FileAccess.file_exists(ItemKitText.ENGLISH_FILE.get_basename() + ".translation")
		and not FileAccess.file_exists("res://addons/item_kit/i18n/item_kit.en.en.translation"),
		"the language file is kept as is, not imported")

	var keys := _english_keys()
	expect(keys.size() >= 27, "the language file has the kit's keys (%d)" % keys.size())
	var missing := used.keys().filter(func(k: String) -> bool: return not k.ends_with("_") and not keys.has(k))
	expect(missing.is_empty(), "every key the code uses is in the language file (missing %s)" % [missing])
	# Keys made from a prefix in code ("ITEM_KIT_SURFACE_" + surface_key()).
	var prefixes := used.keys().filter(func(k: String) -> bool: return k.ends_with("_"))
	var unused := keys.filter(func(k: String) -> bool:
		return not used.has(k) and not prefixes.any(func(p: String) -> bool: return k.begins_with(p)))
	expect(unused.is_empty(), "every key in the language file is used (unused %s)" % [unused])

	# Negative controls for the scanner.
	var planted := "func f() -> void:\n\tpush_warning(\"Item Kit: a warning for developers\")\n" \
		+ "\tvar n := \"Shape%d\" % 3\n\tprompt = \"Click to fly the %s\" % what\n" \
		+ "\tvar k := &\"a string name\"\n\t# \"a comment\"\n\tassert(ok, \"an assert message\")\n"
	var hits := []
	for lit: Dictionary in literals_of(planted):
		if not lit.debug and looks_user_facing(lit.text, lit.pct) and not lit.text == "Shape%d":
			hits.append(lit.text)
	expect(hits == ["Click to fly the %s"],
		"negative control: a planted prompt is flagged, warnings/asserts/comments/StringNames aren't (%s)" % [hits])
	var shape_lit: Array = literals_of(planted).filter(func(l: Dictionary) -> bool: return l.text == "Shape%d")
	expect(shape_lit.size() == 1 and looks_user_facing("Shape%d", shape_lit[0].pct),
		"negative control: without ALLOWED, the node name would be flagged")
	expect(not keys.has("ITEM_KIT_NOT_A_KEY"), "negative control: a made-up key isn't in the file")


## String literals in GDScript `source`: [{text, line, debug (inside a
## DEBUG_CALLS call), pct (followed by the % operator)}]. Comments,
## StringNames (&"") and NodePaths (^"") are skipped.
static func literals_of(source: String) -> Array:
	var out := []
	var calls: Array[String] = []
	var ident := ""
	var line := 1
	var i := 0
	var n := source.length()
	while i < n:
		var c := source[i]
		if c == "\n":
			line += 1
			i += 1
		elif c == "#":
			while i < n and source[i] != "\n":
				i += 1
		elif c == "\"" or c == "'":
			var prefix := source[i - 1] if i > 0 else ""
			var quote := c.repeat(3) if source.substr(i, 3) == c.repeat(3) else c
			var start_line := line
			i += quote.length()
			var text := ""
			while i < n and source.substr(i, quote.length()) != quote:
				if source[i] == "\\" and i + 1 < n:
					text += source.substr(i, 2)
					i += 2
					continue
				if source[i] == "\n":
					line += 1
				text += source[i]
				i += 1
			i += quote.length()
			var j := i
			while j < n and (source[j] == " " or source[j] == "\t"):
				j += 1
			if prefix != "&" and prefix != "^":
				out.append({text = text, line = start_line, debug = calls.any(func(f: String) -> bool:
					return f in DEBUG_CALLS), pct = j < n and source[j] == "%"})
			ident = ""
		elif c == "(" or c == "[" or c == "{":
			calls.append(ident if c == "(" else "")
			ident = ""
			i += 1
		elif c == ")" or c == "]" or c == "}":
			if not calls.is_empty():
				calls.pop_back()
			ident = ""
			i += 1
		elif c == "_" or (c >= "a" and c <= "z") or (c >= "A" and c <= "Z"):
			var word := ""
			while i < n and (source[i] == "_" or source[i].is_valid_identifier() or source[i].is_valid_int()):
				word += source[i]
				i += 1
			ident = word
		else:
			if c != " " and c != "\t":
				ident = ""
			i += 1
	return out


## Whether a literal reads like text for players: two words, or a word in a
## %-format string.
static func looks_user_facing(text: String, pct: bool) -> bool:
	if RegEx.create_from_string("[A-Za-z]+[,.:;!?']*\\s+[A-Za-z]+").search(text) != null:
		return true
	return pct and RegEx.create_from_string("[A-Za-z]{2,}").search(text) != null


func _files(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd") or f.ends_with(".tscn"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_files(dir.path_join(d)))
	return out


func _english_keys() -> Array:
	var ts := ItemKitText.read_language_file(ItemKitText.ENGLISH_FILE)
	if ts.size() != 1 or ts[0].locale != "en":
		return []
	return Array(ts[0].get_message_list()).map(func(k: StringName) -> String: return String(k))


# --- Scene ------------------------------------------------------------------

func _setup() -> void:
	_floor = _box_body(Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	_kit = ItemKit.new()
	root.add_child(_kit)
	_crate = _box_item("crate", Vector3(0.5, 0.5, 0.5))
	_crate.tags = [&"crate"]
	_lamp = _box_item("TEST_ITEM_LAMP", Vector3(0.3, 0.3, 0.3))
	_wall_sign = _box_item("sign", Vector3(0.5, 0.5, 0.1))
	_wall_sign.attach = ItemDefinition.Attach.WALL
	_shelf = _box_item("shelf", Vector3(0.5, 0.1, 0.3))
	_shelf.also_on_walls = true
	_light = _box_item("light", Vector3(0.3, 0.1, 0.3))
	_light.attach = ItemDefinition.Attach.CEILING
	var player := CharacterBody3D.new()
	player.position = Vector3(0, 0, 10)
	var eye := Camera3D.new()
	eye.position.y = 1.6
	player.add_child(eye)
	_carrier = ItemCarrier.new()
	_carrier.eye = eye
	player.add_child(_carrier)
	root.add_child(player)
	# Its per-step work would rewrite the prompt; the check sets the state
	# and asks for the prompt itself.
	_carrier.process_mode = Node.PROCESS_MODE_DISABLED
	_held = _kit.spawn_held(_crate, _carrier.hand)
	_held_shelf = _kit.spawn_held(_shelf, _carrier.hand)
	_held_sign = _kit.spawn_held(_wall_sign, _carrier.hand)
	_held_light = _kit.spawn_held(_light, _carrier.hand)
	_loose = _kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(-6, 0, 6)))
	_fixed = _kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(3, 0, 0)), null, true)
	# A mounted item with no host, its nodes tagged so a hit names it.
	_mounted = _kit.spawn_mounted(_crate)
	_mounted_body = _box_body(Vector3(-20, 0.25, 0), Vector3(1, 0.5, 1))
	ItemKit.tag_item_nodes(_mounted_body, _mounted)
	# A host with two points far from everything else: one taken, one for
	# wheels only.
	var truck := _box_body(Vector3(20, 0.5, 20), Vector3(2, 1, 2))
	_mount_host = ItemMountHost.new()
	truck.add_child(_mount_host)
	_taken_point = ItemMountPoint.new()
	_taken_point.position = Vector3(0, 0.5, 0)
	_mount_host.add_child(_taken_point)
	_occupant = _kit.spawn_mounted(_crate)
	_taken_point.occupant = _occupant
	_wheel_point = ItemMountPoint.new()
	_wheel_point.accepted_tags = [&"wheel"]
	_wheel_point.position = Vector3(0.8, 0.5, 0)
	_mount_host.add_child(_wheel_point)
	_key_host = KeyHost.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2, 1, 2)
	shape.shape = box
	_key_host.add_child(shape)
	_key_host.position = Vector3(-20, 0.5, 20)
	root.add_child(_key_host)
	_kit.add_placement_host(_key_host)


## Every sample text, in the current locale, from the kit's own code paths.
func _samples() -> Dictionary:
	var s := {}
	_carrier.held = _held
	_carrier.placing = false
	_carrier._update_prompt()
	s.prompt_drop = _carrier.prompt
	_carrier.placing = true
	_carrier._spot = {}
	_carrier._update_prompt()
	s.prompt_place = _carrier.prompt
	# Loose placement (#32): the project default set to LOOSE.
	ProjectSettings.set_setting("item_kit/placement/world_state", "LOOSE")
	_carrier._update_prompt()
	s.prompt_set_down = _carrier.prompt
	ProjectSettings.set_setting("item_kit/placement/world_state", null)
	_carrier._spot = {valid = true, snap = _taken_point}
	_carrier._update_prompt()
	s.prompt_mount = _carrier.prompt
	# Stacking (#34): onto a fixed item, and onto a loose one (set down).
	_carrier._spot = {valid = true, stack = _fixed, snap = _fixed}
	_carrier._update_prompt()
	s.prompt_stack = _carrier.prompt
	_carrier._spot = {valid = true, stack = _loose, snap = _loose}
	_carrier._update_prompt()
	s.prompt_stack_set_down = _carrier.prompt
	_carrier.placing = false
	_carrier._spot = {}
	_carrier.held = null
	_carrier.removing = false
	s.prompt_pick_up = _carrier._empty_hand_prompt(_loose)
	s.prompt_removal_hint = _carrier._empty_hand_prompt(_fixed)
	_carrier.removing = true
	s.prompt_removal_mode = _carrier._empty_hand_prompt(null)
	s.prompt_removal_pick_up = _carrier._empty_hand_prompt(_loose)
	s.prompt_removal_take = _carrier._empty_hand_prompt(_fixed)
	_carrier.removing = false
	# Picking up with primary (#39): the carrier's override, then the setting.
	_carrier.pick_up_with = "primary"
	s.prompt_pick_up_primary = _carrier._empty_hand_prompt(_loose)
	_carrier.removing = true
	s.prompt_removal_loose = _carrier._empty_hand_prompt(_loose)
	_carrier.removing = false
	_carrier.pick_up_with = "both"
	s.prompt_pick_up_either = _carrier._empty_hand_prompt(_loose)
	_carrier.pick_up_with = "inherit"
	ProjectSettings.set_setting("item_kit/interaction/pick_up_with", "primary")
	s.prompt_pick_up_setting = _carrier._empty_hand_prompt(_loose)
	ProjectSettings.set_setting("item_kit/interaction/pick_up_with", null)

	var floor_id := _floor.get_instance_id()
	var on_floor := {position = Vector3(-3, 0, 0), normal = Vector3.UP, collider_id = floor_id}
	var on_wall := {position = Vector3(8, 1, 0), normal = Vector3.RIGHT, collider_id = floor_id}
	var on_ceiling := {position = Vector3(8, 3, 0), normal = Vector3.DOWN, collider_id = floor_id}
	s.reason_floor = _spot(_held, on_wall).reason
	s.reason_floor_or_wall = _spot(_held_shelf, on_ceiling).reason
	s.reason_wall = _spot(_held_sign, on_floor).reason
	s.reason_ceiling = _spot(_held_light, on_floor).reason
	s.reason_on_loose = _spot(_held, {position = Vector3(-6, 0.5, 6), normal = Vector3.UP,
		collider_id = _loose.body.get_instance_id()}).reason
	s.reason_no_host = _spot(_held, {position = Vector3(-20, 0.5, 0), normal = Vector3.UP,
		collider_id = _mounted_body.get_instance_id()}).reason
	s.reason_blocked = _spot(_held, {position = Vector3(3.2, 0, 0), normal = Vector3.UP, collider_id = floor_id}).reason
	s.removal_nothing = _kit.removal_refusal(null)
	s.removal_in_hand = _kit.removal_refusal(_held)
	s.removal_loose = _kit.removal_refusal(_loose)
	s.mount_nothing = _taken_point.refusal(null)
	s.mount_taken = _taken_point.refusal(_held)
	s.mount_wrong = _wheel_point.refusal(_held)
	var mspot := _kit.mount_point_spot(_held, {position = _taken_point.global_position, space = _kit.root_space},
		[_taken_point], _mount_host)
	s.mount_spot_taken = mspot.get("reason", "<no spot>")
	s.mount_spot_key = mspot.get("reason_key", "")
	s.host_mount_point = ItemKitText.text(_mount_host.accepts_placement(_held, {}))
	s.surface_floor = ItemKit._PlacementMath.surface_name(_crate)
	s.surface_floor_or_wall = ItemKit._PlacementMath.surface_name(_shelf)
	s.surface_wall = ItemKit._PlacementMath.surface_name(_wall_sign)
	s.surface_ceiling = ItemKit._PlacementMath.surface_name(_light)
	var volts := WordTrait.new()
	volts.word = "12 V"
	var amps := WordTrait.new()
	amps.word = "250 Ah"
	var described := _crate.duplicate() as ItemDefinition
	described.traits = [volts, amps]
	s.describe = described.describe()
	return s


func _spot(item: ItemInstance, hit: Dictionary) -> Dictionary:
	return _kit.spot_for(item, hit, Vector3.FORWARD, Vector3.UP)


func _compare(got: Dictionary, want: Dictionary, label: String) -> void:
	for k in want:
		expect(got.get(k) == want[k], "%s %s: '%s' (want '%s')" % [label, k, got.get(k), want[k]])


# --- English, French --------------------------------------------------------

func _check_english() -> void:
	TranslationServer.set_locale("en")
	var en := _samples()
	_compare(en, ENGLISH, "English")
	expect(en.mount_spot_key == "ITEM_KIT_REASON_MOUNT_TAKEN", "a mount point spot keeps its key (%s)" % en.mount_spot_key)
	var blocked := _spot(_held, {position = Vector3(3.2, 0, 0), normal = Vector3.UP,
		collider_id = _floor.get_instance_id()})
	expect(blocked.reason_key == "ITEM_KIT_REASON_BLOCKED" and blocked.reason_args.is_empty(),
		"spot.reason_key is the untranslated key (%s)" % blocked.reason_key)
	var ok := _spot(_held, {position = Vector3(-3, 0, 0), normal = Vector3.UP, collider_id = _floor.get_instance_id()})
	expect(ok.valid and ok.reason == "" and ok.reason_key == "", "a valid spot has no reason or key")
	expect(_kit.removal_reason(_loose).reason_key == "ITEM_KIT_REASON_NOT_ON_ANYTHING", "removal_reason() gives the key")
	expect(String(TranslationServer.translate("ITEM_KIT_REASON_BLOCKED")) == "ITEM_KIT_REASON_BLOCKED",
		"negative control: the kit's keys aren't in the project's (main) translations")
	# Same locale, nothing added: a locale with no translation shows English.
	TranslationServer.set_locale("fr")
	_compare(_samples(), ENGLISH, "negative control: fr before the fr file is added, still English:")
	TranslationServer.set_locale("en")


func _check_french() -> void:
	expect(ItemKitText.add_language_file(FR_FILE), "the fr test file adds a locale")
	TranslationServer.set_locale("fr")
	var fr := _samples()
	_compare(fr, FRENCH, "French")
	expect(fr.mount_spot_key == "ITEM_KIT_REASON_MOUNT_TAKEN", "the key stays the same in French")
	# Every kit key is translated, not only the samples.
	var fr_ts := ItemKitText.read_language_file(FR_FILE)
	var en_ts := ItemKitText.read_language_file(ItemKitText.ENGLISH_FILE)
	var untranslated := []
	for key: String in _english_keys():
		# Bound keys in a text show the same in both (#25): resolve them
		# like text() does. A label the same in both files (Xbox "A") is
		# translated when the French file has it.
		var fr_raw := String(fr_ts[0].get_message(key))
		var en_raw := String(en_ts[0].get_message(key))
		var want := ItemKitBindings.resolve(fr_raw.format({item = "crate"}))
		var english := ItemKitBindings.resolve(en_raw.format({item = "crate"}))
		var got := ItemKitText.text(key, {item = _crate})
		if fr_raw.is_empty() or got != want or (got == english and fr_raw != en_raw):
			untranslated.append(key)
	expect(untranslated.is_empty(), "every kit key has its French text (%s)" % [untranslated])
	expect(ItemKitText.text("plain text reason") == "plain text reason", "negative control: plain text passes through")
	expect(ItemKitText.text("ITEM_KIT_NOT_A_KEY") == "ITEM_KIT_NOT_A_KEY", "negative control: an unknown key shows as is")
	# remove_language_file() removes only what that file added: a second fr
	# file comes and goes, the first stays.
	var other := "user://item_kit_i18n_check_other.fr.csv"
	var f := FileAccess.open(other, FileAccess.WRITE)
	f.store_string("keys,fr
TEST_OTHER_FILE,autre fichier
")
	f.close()
	expect(ItemKitText.add_language_file(other) and ItemKitText.text("TEST_OTHER_FILE") == "autre fichier",
		"a second fr file adds its key")
	ItemKitText.remove_language_file(other)
	expect(ItemKitText.text("TEST_OTHER_FILE") == "TEST_OTHER_FILE",
		"negative control: removed, its key is gone (%s)" % ItemKitText.text("TEST_OTHER_FILE"))
	_compare(_samples(), FRENCH, "removing another fr file keeps this one's French:")
	DirAccess.remove_absolute(other)
	TranslationServer.set_locale("de")
	_compare(_samples(), ENGLISH, "negative control: a locale nobody has falls back to English:")
	TranslationServer.set_locale("en")
	_compare(_samples(), ENGLISH, "back in English, with the fr file still added:")


func _check_project_keys() -> void:
	# Keys and plain text from hosts and rules, before the project's
	# translations: shown as given.
	var key_hit := {position = Vector3(-20, 1, 20), normal = Vector3.UP, collider_id = _key_host.get_instance_id()}
	var host_spot := _spot(_held, key_hit)
	expect(host_spot.reason == "TEST_HOST_REASON",
		"negative control: without the project's translation the host's key shows as is (%s)" % host_spot.reason)

	_project = ItemKitText.read_language_file(PROJECT_FILE)
	for t in _project:
		TranslationServer.add_translation(t)
	var lamp := _kit.spawn_held(_lamp, _carrier.hand)
	_kit.add_rule(func(ctx: Dictionary) -> Variant:
		return ["TEST_RULE_TOO_FAR", {item = ctx.item, metres = 3}] \
			if (ctx.spot.transform.origin as Vector3).x < -7.0 and (ctx.spot.transform.origin as Vector3).z < 5.0 else "")
	var rack := RackHost.new()
	var racked := _kit.spawn_mounted(_lamp, null, {}, rack)
	var snap_host := SnapHost.new()
	root.add_child(snap_host)
	_kit.add_placement_host(snap_host)
	var far_hit := {position = Vector3(-9, 0, 0), normal = Vector3.UP, collider_id = _floor.get_instance_id()}
	var snap_hit := {position = Vector3(40, 0, 40), space = _kit.root_space}

	for locale: String in ["en", "fr"]:
		TranslationServer.set_locale(locale)
		var en: bool = locale == "en"
		host_spot = _spot(_held, key_hit)
		expect(host_spot.reason == ("Not on this truck" if en else "Pas sur ce camion")
			and host_spot.reason_key == "TEST_HOST_REASON",
			"%s: a host's key is translated (%s, %s)" % [locale, host_spot.reason, host_spot.reason_key])
		var far := _spot(lamp, far_hit)
		expect(far.reason == ("The lamp is 3 m too far" if en else "lampe est trop loin de 3 m")
			and far.reason_key == "TEST_RULE_TOO_FAR" and far.reason_args.get("metres") == 3,
			"%s: an [key, args] rule reason, with the item's name a key (%s)" % [locale, far.reason])
		var why := _kit.removal_refusal(racked)
		expect(why == ("Take the lamp off the rack first" if en else "Retirez d'abord lampe du porte-bagages")
			and _kit.removal_reason(racked).reason_key == "TEST_REMOVE_FIRST",
			"%s: an [key, args] can_remove() reason (%s)" % [locale, why])
		var snapped := _kit.snap_spot_for(_held, snap_hit)
		expect(not snapped.is_empty() and not snapped.valid
			and snapped.reason == ("The crate won't fit the hub" if en else "crate ne rentre pas dans hub")
			and snapped.reason_key == "TEST_SNAP_REFUSED",
			"%s: an [key, args] snap_spot() reason (%s)" % [locale, snapped.get("reason")])
		_carrier.held = lamp
		_carrier.placing = false
		_carrier._update_prompt()
		expect(_carrier.prompt == ("Click to drop, hold to throw the lamp   |   F: place it" if en
			else "Clic : lâcher, maintenir : lancer lampe   |   F : le poser"),
			"%s: a display name that's a key is translated in prompts (%s)" % [locale, _carrier.prompt])
		_carrier.held = null

	_check_edited_mount_spots()

	# A project's translation of a kit key wins over the kit's own.
	TranslationServer.set_locale("fr")
	var override := Translation.new()
	override.locale = "fr"
	override.add_message("ITEM_KIT_REASON_BLOCKED", "Bloqué (projet)")
	TranslationServer.add_translation(override)
	var blocked_hit := {position = Vector3(3.2, 0, 0), normal = Vector3.UP, collider_id = _floor.get_instance_id()}
	var blocked := _spot(_held, blocked_hit)
	expect(blocked.reason == "Bloqué (projet)" and blocked.reason_key == "ITEM_KIT_REASON_BLOCKED",
		"the project's translation of a kit key wins (%s)" % blocked.reason)
	TranslationServer.remove_translation(override)
	blocked = _spot(_held, blocked_hit)
	expect(blocked.reason == "Quelque chose gêne", "negative control: without it, the kit's French (%s)" % blocked.reason)
	TranslationServer.set_locale("en")
	expect(_spot(_held, blocked_hit).reason == "Something is in the way", "and English again")
	_kit.remove_placement_host(snap_host)


# A host editing the reason of a mount_point_spot() answer is honoured
# (review on #28): a refusal it adds refuses, a refusal it clears accepts.
func _check_edited_mount_spots() -> void:
	TranslationServer.set_locale("en")
	var host := EditingHost.new()
	host.kit = _kit
	host.position = Vector3(60, 0.5, 60)
	var free_point := ItemMountPoint.new()
	free_point.position = Vector3(0, 0.5, 0)
	host.add_child(free_point)
	var taken_point := ItemMountPoint.new()
	taken_point.position = Vector3(0, 0.5, 5)
	taken_point.occupant = _occupant
	host.add_child(taken_point)
	root.add_child(host)
	_kit.add_placement_host(host)
	var at_free := {position = Vector3(60, 1, 60), space = _kit.root_space}
	var at_taken := {position = Vector3(60, 1, 65), space = _kit.root_space}

	var s := _kit.snap_spot_for(_held, at_free)
	expect(s.get("snap") == free_point and s.valid and s.reason == "" and s.reason_key == "",
		"negative control: an untouched free point is valid (%s)" % s.get("reason"))
	s = _kit.snap_spot_for(_held, at_taken)
	expect(s.get("snap") == taken_point and not s.valid and s.reason == "The crate is already here"
		and s.reason_key == "ITEM_KIT_REASON_MOUNT_TAKEN",
		"negative control: an untouched taken point keeps its key (%s, %s)" % [s.get("reason"), s.get("reason_key")])
	host.mode = "refuse"
	s = _kit.snap_spot_for(_held, at_free)
	expect(s.get("snap") == free_point and not s.valid and s.reason == "Not on this truck"
		and s.reason_key == "TEST_HOST_REASON",
		"a host's own refusal on a mount_point_spot() answer refuses, translated (%s, %s)"
		% [s.get("reason"), s.get("reason_key")])
	host.mode = "accept"
	s = _kit.snap_spot_for(_held, at_taken)
	expect(s.get("snap") == taken_point and s.valid and s.reason == "" and s.reason_key == "",
		"a host clearing the reason of a taken point (and setting valid) accepts (%s, %s)"
		% [s.get("reason"), s.get("reason_key")])
	host.mode = "clear"
	s = _kit.snap_spot_for(_held, at_taken)
	expect(s.get("snap") == taken_point and not s.valid,
		"negative control: an answer's own valid = false still refuses, as before #24")
	_kit.remove_placement_host(host)


func _finish() -> void:
	for t in _project:
		TranslationServer.remove_translation(t)
	ItemKitText.remove_language_file(FR_FILE)
	TranslationServer.set_locale("fr")
	expect(ItemKitText.text("ITEM_KIT_REASON_BLOCKED") == "Something is in the way",
		"the fr file removed: back to the kit's English")
	TranslationServer.set_locale("en")
	ItemVisualsDefault.clear_cache()
	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	for n in root.get_children():
		n.queue_free()
	quit(1 if bad > 0 else 0)


func _box_body(center: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = center
	root.add_child(body)
	return body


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
