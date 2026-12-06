class_name ItemPortalsBridge
extends RefCounted
## Connects Item Kit to Impossible Portals (addons/impossible_portals,
## Godot 4.8+) when the project has it; does nothing otherwise. Every ItemKit
## calls attach() when it's ready (the setting
## item_kit/bridges/impossible_portals turns this off).
##
## With it:
## - every loose item's body gets a Traveler (graphics: the item's visual),
##   so items fall, slide and are thrown through portals, keeping their
##   motion, as Impossible Portals moves travelers;
## - rays, drops, throws and the placement preview go through portals
##   (ItemPortalPassage, using Portal.intersect_segment());
## - queries exclude everything that stands for a body
##   (Traveler.query_rids(): the body, its world stand-in, its proxies), so a
##   carrier straddling a portal doesn't hit itself (ItemKit.body_rids());
## - ItemKit.body_space_state() is the physics space a traveler's body is
##   simulated in (Traveler.current_direct_space_state()), fetched again after
##   Traveler.physics_space_changed;
## - when a carrier whose hand is under its Traveler's graphics picks
##   something up or lets go of it, the traveler collects its graphics again
##   (Traveler.refresh_graphics()), so the held item is sliced and cloned
##   with the carrier.
##
## Impossible Portals' classes are found by name in the project's global
## class list and never named in code, and every newer member is checked for
## (has_method / has_signal) with a fallback, so this runs with older copies
## of Impossible Portals and parses in projects without it.

const TRAVELER_CLASS := &"Traveler"
const PORTAL_CLASS := &"Portal"
## The meta set on the Traveler the bridge adds to a loose item's body.
const TRAVELER_META := &"item_kit_traveler"
const _SPACE_HOOK_META := &"item_kit_space_hook"

## How many times the bridge has had a traveler collect its graphics again
## (for tests).
static var refresh_count := 0

static var _checked := false
static var _traveler_script: Script
# Held items (by instance id): [traveler, held visual], for the release.
static var _held := {}
# Travelers (by instance id): their current direct space state, until
# physics_space_changed.
static var _space_states := {}


## Whether Impossible Portals is in the project (and the bridge is on).
static func available() -> bool:
	if not bool(ItemKitSettings.value("bridges/impossible_portals")):
		return false
	return traveler_script() != null


## Impossible Portals' Traveler script, or null.
static func traveler_script() -> Script:
	if not _checked:
		_checked = true
		var paths := {}
		for entry in ProjectSettings.get_global_class_list():
			paths[entry["class"]] = entry["path"]
		var traveler: String = paths.get(TRAVELER_CLASS, "")
		var portal: String = paths.get(PORTAL_CLASS, "")
		if traveler.contains("impossible_portals") and portal.contains("impossible_portals"):
			_traveler_script = load(traveler)
	return _traveler_script


## Hooks a kit up to the portals, if Impossible Portals is there. True if it
## did.
static func attach(kit: ItemKit) -> bool:
	if not available():
		return false
	kit.add_passage(ItemPortalPassage.new(kit))
	kit.add_rid_provider(query_rids_of)
	kit.add_space_state_provider(space_state_of)
	kit.loose_body_built.connect(_on_loose_body_built)
	kit.item_picked_up.connect(_on_picked_up)
	kit.item_dropped.connect(_on_released)
	kit.item_placed.connect(_on_released)
	kit.item_removed.connect(_on_released)
	kit.item_mounted.connect(_on_released)
	return true


## Forgets what was found (tests).
static func reset() -> void:
	_checked = false
	_traveler_script = null
	_held.clear()
	_space_states.clear()
	refresh_count = 0


## The Traveler that is a child of `body`, or null.
static func traveler_of(body: Node) -> Node:
	if body == null or traveler_script() == null:
		return null
	for child in body.get_children():
		if child.get_script() == traveler_script():
			return child
	return null


## Everything that stands for `body` in queries, from its Traveler
## (query_rids(), built fresh); [] when it has none, or an Impossible Portals
## without query_rids() (the kit then uses the body's own RID).
static func query_rids_of(body: CollisionObject3D) -> Array[RID]:
	var traveler := traveler_of(body)
	if traveler == null or not traveler.has_method(&"query_rids"):
		return []
	var rids: Array[RID] = traveler.call(&"query_rids")
	return rids


## The physics space `body` is simulated in now (a portal physics space
## while it straddles a portal), from its Traveler; null when it has none or
## Impossible Portals is too old (the kit then uses the world's).
static func space_state_of(body: CollisionObject3D) -> PhysicsDirectSpaceState3D:
	var traveler := traveler_of(body)
	if traveler == null or not traveler.has_method(&"current_direct_space_state") \
			or not traveler.has_signal(&"physics_space_changed"):
		return null
	var id := traveler.get_instance_id()
	if not traveler.has_meta(_SPACE_HOOK_META):
		# Connected once, when first asked: the bridge forgets the space before
		# any later listener of the signal asks again.
		traveler.set_meta(_SPACE_HOOK_META, true)
		traveler.connect(&"physics_space_changed", func(_space: RID) -> void: _space_states.erase(id))
		# A freed traveler's entry goes with it.
		traveler.tree_exiting.connect(func() -> void: _space_states.erase(id))
	if not _space_states.has(id):
		_space_states[id] = traveler.call(&"current_direct_space_state")
	return _space_states[id]


static func _on_loose_body_built(item: ItemInstance, body: RigidBody3D) -> void:
	if not item.space.visuals_on_bodies():
		return  # a body in a separate physics world can't meet the portals
	var traveler: Node = traveler_script().new()
	traveler.name = "Traveler"
	traveler.set_meta(TRAVELER_META, true)
	traveler.set("graphics", item.visual)
	body.add_child(traveler)


# A carrier's own Traveler collected its graphics before the item was in the
# hand: have it collect them again (once on pick-up, once on release).
static func _on_picked_up(item: ItemInstance, hand: Node3D) -> void:
	var traveler := _carrier_traveler(hand)
	if traveler == null:
		return
	_held[item.get_instance_id()] = [traveler, item.visual]
	_refresh(traveler)


static func _on_released(item: ItemInstance) -> void:
	var entry: Array = _held.get(item.get_instance_id(), [])
	if entry.is_empty():
		return
	_held.erase(item.get_instance_id())
	var traveler: Node = entry[0]
	var visual: Node = entry[1]
	if not is_instance_valid(traveler):
		return
	# The held visual is freed at the end of the frame; take it out of the
	# graphics now, so the traveler doesn't collect it again.
	if is_instance_valid(visual) and visual.get_parent() != null:
		visual.get_parent().remove_child(visual)
	_refresh(traveler)


# The Traveler of the body `hand` is in, if the hand is under its graphics.
static func _carrier_traveler(hand: Node3D) -> Node:
	var n: Node = hand
	while n != null:
		if n is PhysicsBody3D:
			var traveler := traveler_of(n)
			if traveler == null:
				return null
			var graphics: Node3D = traveler.get("graphics")
			if graphics != null and (graphics == hand or graphics.is_ancestor_of(hand)):
				return traveler
			return null
		n = n.get_parent()
	return null


static func _refresh(traveler: Node) -> void:
	refresh_count += 1
	if traveler.has_method(&"refresh_graphics"):
		traveler.call(&"refresh_graphics")
	else:
		# Older Impossible Portals: assigning another node, then the same one
		# again, collects the graphics anew.
		var graphics: Node3D = traveler.get("graphics")
		traveler.set("graphics", null)
		traveler.set("graphics", graphics)
