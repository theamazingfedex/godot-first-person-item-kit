class_name ItemDefinition
extends Resource
## One kind of movable item: what it's called, what it looks like, how it's
## placed and how heavy it is. Make one in the FileSystem dock (right-click
## a folder under one of the catalog's folders, New Resource, ItemDefinition),
## set its scene and fields in the Inspector and save it: ItemCatalog finds
## every ItemDefinition under the folders in the project setting
## item_kit/catalog/roots (default res://items) by itself.
## Its id is its file name ("crate_large.tres" is "crate_large"), or
## `id_override` when set (for definitions made in code).
##
## The scene is the item's model, made like any Godot scene:
## - Its origin is the middle of the face that goes against a surface:
##   FLOOR items stand on their base (-Y down), WALL items hang by their
##   back (-Z against the wall, +Z out), CEILING items by their top (+Y up).
## - Meshes (MeshInstance3D, or an imported model) with ordinary materials.
##   How they're drawn is up to the visual builder (the project setting
##   item_kit/visuals/builder_script; by default as they are).
## - Collision: CollisionShape3D nodes under a StaticBody3D (any body works;
##   only the shapes are used). With none, a box around the meshes is used.
## - Optional: ItemMarker nodes (or a game's subclasses of it) marking places
##   that mean something to the game; see marker().
##
## Instead of a scene, an item can have a `generator` (an ItemGenerator)
## that builds its model from numbers, so the world can place many
## different-looking copies of it. What an item is (food, a drink, fuel, a
## wheel...) is its `traits` list; an item can have several. The settings
## that differ between copies (how full, how worn, how charged, and a seed
## for the generator's looks) are a copy's "values": roll_values() makes
## them, and variant() gives the definition for a copy with them. The
## definition itself stands for a copy with the default values.

## Which kind of surface the item goes on, and so which of its faces goes
## against it.
enum Attach { FLOOR, WALL, CEILING }

## What placement mode leaves the item as, when it's placed in the world
## (not on a placement host): INHERIT uses the project setting
## item_kit/placement/world_state (FIXED unless the project changes it);
## LOOSE sets it down as a loose body E picks up again; FIXED fixes it in
## place (taken back with removal mode).
enum PlacementState { INHERIT, LOOSE, FIXED }

## What the game calls it ("crate", "traffic cone"). Shown through the
## translations (ItemKitText.item_name()), so it may be a key ("ITEM_CRATE").
@export var display_name := ""
## Its type: random ItemSpawners and the F3 spawn menu group items by it.
@export var category: ItemCategory
## The item's model, collision and markers (see above).
@export var scene: PackedScene:
	set(value):
		scene = value
		reset_cache()
## Which surfaces it goes on.
@export var attach: Attach = Attach.FLOOR
## What placing it in the world leaves it as (see PlacementState): INHERIT
## follows the project setting item_kit/placement/world_state. Placing on a
## placement host (a vehicle's mount) is up to the host either way.
@export var placement_state: PlacementState = PlacementState.INHERIT
## Mass in kg when it's a loose physics object.
@export_range(0.1, 2000.0, 0.1, "or_greater") var mass := 10.0
## May only be in the game's restricted space (in gd-playground, inside the
## van): it can't be dropped or placed elsewhere.
@export var room_only := false
## At most one at a time: spawning won't make another while one exists.
@export var unique_per_vehicle := false
## Offered by the F3 spawn menu and picked by random ItemSpawners.
@export var spawnable := true
## What the item is, each with its settings (any ItemTrait subclass the
## project defines). Add several for an item that's more than one thing
## (soup is food and drink).
@export var traits: Array[ItemTrait] = []
## Plain labels other code can match the item by without knowing the kit's
## trait scripts (a vehicle's wheel hub accepts &"wheel"). Flat and
## case-sensitive: no hierarchy, no wildcards. See has_tag().
@export var tags: Array[StringName] = []
## Builds the item's model from its values, in place of `scene` (see
## ItemGenerator). Leave empty to use the scene.
@export var generator: ItemGenerator:
	set(value):
		generator = value
		reset_cache()
## FLOOR items only: may also go flat against a wall, by the face that goes
## against the floor (a wheel hung on a wall).
@export var also_on_walls := false
## The id, for a definition that has no file (made in code); empty uses the
## file name.
@export var id_override: StringName = &""
## May be stacked: snapped centred on top of a placed stackable item that
## takes it (see stack_tags), and (with stack_tags) take others on top. Off:
## it never snaps onto a stack, and nothing stacks on it.
@export var stackable := false
## The way a stack on it grows, in the item's own axes (default up, +Y).
## A stacked item's own stack_axis is lined up with the one below's.
@export var stack_axis := Vector3.UP
## What may be stacked ON this item: an entry matches a held stackable item
## whose id is the entry or that has the entry as one of its tags. Empty:
## nothing stacks on it. For a stack of the same kind, list its own id.
@export var stack_tags: Array[StringName] = []
## Taken off from the middle (removal mode, ItemKit.take_off()), it also
## leaves behind items resting on its top face that aren't stacked on it:
## they settle down along its stack_axis onto what it was on, closing the
## gap. Off (default): those come off with it. Items stacked on it (see
## ItemKit.is_stack_member()) always stay and settle.
@export var close_gap_on_removal := false

## A copy's values (see above). Empty on the definition itself, which uses
## default_values().
var values := {}

var _geometry := {}
var _base: ItemDefinition
var _variants := {}
var _model: PackedScene


## The item's id: `id_override`, else its file name without the extension
## (a copy's is its definition's).
var id: String:
	get:
		if _base != null:
			return _base.id
		if not id_override.is_empty():
			return String(id_override)
		return resource_path.get_file().get_basename()


## The definition this copy was made from (itself, if it isn't a copy).
func base() -> ItemDefinition:
	return _base if _base != null else self


## Its first trait of a type (a trait's class, such as FoodTrait), or null.
func get_trait(type: Script) -> ItemTrait:
	for t in traits:
		if t != null and is_instance_of(t, type):
			return t
	return null


## Whether it has a trait of a type.
func has_trait(type: Script) -> bool:
	return get_trait(type) != null


## Whether `tags` holds this tag (exactly: case-sensitive).
func has_tag(tag: StringName) -> bool:
	return tags.has(tag)


## Whether `tags` holds at least one of these (false for an empty list).
func has_any_tag(wanted: Array[StringName]) -> bool:
	for tag in wanted:
		if tags.has(tag):
			return true
	return false


## The way a stack on it grows, in its own axes: stack_axis normalized (+Y
## if it's zero).
func stack_direction() -> Vector3:
	return stack_axis.normalized() if stack_axis.length_squared() > 1e-8 else Vector3.UP


## Whether an item of kind `other` may be stacked on this one: both are
## stackable and one of this one's stack_tags is `other`'s id or one of
## its tags (an empty stack_tags takes nothing).
func takes_on_stack(other: ItemDefinition) -> bool:
	if not stackable or other == null or not other.stackable:
		return false
	var other_id := StringName(other.id)
	for entry in stack_tags:
		if entry == other_id or other.has_tag(entry):
			return true
	return false


## The values a player can choose for a new copy, from all its traits (see
## ItemTrait.value_fields()).
func value_fields() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for t in traits:
		if t != null:
			out.append_array(t.value_fields())
	return out


## Its values: this copy's, or the defaults for the definition itself.
func current_values() -> Dictionary:
	return values if not values.is_empty() else default_values()


## The values of a copy as the spawn menu makes it: every trait's defaults,
## and seed 0.
func default_values() -> Dictionary:
	return _make_values(0, null)


## The values of a copy placed in the world, rolled from its traits' ranges:
## the same for the same seed.
func roll_values(rng_seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	return _make_values(rng_seed, rng)


## The definition for a copy with these values (made once per set of
## values, then reused). An item without traits or a generator has no
## copies: it's always this definition.
func variant(p_values: Dictionary) -> ItemDefinition:
	var b := base()
	if b.generator == null and b.traits.is_empty():
		return b
	if p_values.is_empty() or p_values == b.default_values():
		return b
	var key := var_to_str(p_values)
	var v: ItemDefinition = b._variants.get(key)
	if v == null:
		v = b.duplicate() as ItemDefinition
		v._base = b
		v.values = p_values.duplicate()
		b._variants[key] = v
	return v


## What its traits say about this copy, for the HUD ("12 V, 250 Ah (50%)"),
## or "" if nothing. Traits' texts are joined by ITEM_KIT_DESCRIBE_SEPARATOR
## ("; "); a trait's describe() should translate its own text (tr() or
## ItemKitText.text()).
func describe() -> String:
	var vals := current_values()
	var parts: PackedStringArray = []
	for t in traits:
		if t == null:
			continue
		var text := t.describe(vals)
		if not text.is_empty():
			parts.append(text)
	return ItemKitText.text("ITEM_KIT_DESCRIBE_SEPARATOR").join(parts)


## The item's model: its scene, or the one its generator builds for this
## copy's values.
func model() -> PackedScene:
	if generator == null:
		return scene
	if _model == null:
		_model = generator.build_scene(self, current_values())
	return _model


## Every collision shape: [[Shape3D, Transform3D], ...] in item-local space.
func collision_shapes() -> Array:
	return _geom().shapes


## Slightly smaller copies of the collision shapes, for checking whether a
## spot is free: an item resting flush against a surface or a neighbour
## shouldn't count as overlapping it.
func query_shapes() -> Array:
	return _geom().query_shapes


## Every corner of the item's collision, in item-local space.
func corners() -> PackedVector3Array:
	return _geom().corners


## How far the item reaches from its origin.
func radius() -> float:
	return _geom().radius


## An ItemMarker of this kind in its model: the marker's data plus `xform`
## (where it is, relative to the item's origin); {} if it has none.
func marker(kind: StringName) -> Dictionary:
	return _geom().markers.get(kind, {})


## Whether its model has an ItemMarker of this kind.
func has_marker(kind: StringName) -> bool:
	return _geom().markers.has(kind)


## Builds the item's model for a look: whatever the project's visual builder
## (item_kit/visuals/builder_script) makes of it, by default the model as it
## is with its collision removed (see ItemVisualsDefault).
func build_visual(look: Variant = 0) -> Node3D:
	return ItemVisualsDefault.builder().build(self, look)


## Forgets cached shapes, models and copies (after the scene or generator
## is edited while the game runs, and when the game quits).
func reset_cache() -> void:
	_geometry = {}
	_model = null
	_variants = {}


func _make_values(rng_seed: int, rng: RandomNumberGenerator) -> Dictionary:
	var out := {seed = rng_seed}
	for t in traits:
		if t != null:
			t.add_values(out, rng)
	return out


func _geom() -> Dictionary:
	if _geometry.is_empty():
		_geometry = preload("res://addons/item_kit/geometry/item_geometry.gd").read(self)
	return _geometry
