class_name ItemMountPoint
extends Marker3D
## A fixed spot a placement host takes items at (a wheel hub, a roof mount):
## in placement mode, the ghost of an item brought near it snaps onto it.
## Put it under an ItemMountHost (or a host of your own that calls
## ItemKit.mount_point_spot()). The item's origin goes on the point with
## the point's axes: +Y out of a floor mount, +Z out of a wall mount (see
## ItemDefinition's model rules).
##
## Which items it takes goes by their tags (ItemDefinition.tags): none of
## `rejected_tags`, and one of `accepted_tags` unless that's empty (then
## anything). An occupied point, or an item it doesn't take, shows a red
## ghost with the reason.

enum TagMatch {
	## A tag matches only itself.
	EXACT,
	## A tag matches item tags that start with it ("wheel" takes
	## "wheel_small").
	PREFIX,
}

## Items it takes: one of these tags (empty: any item).
@export var accepted_tags: Array[StringName] = []
## Items it never takes: any of these tags.
@export var rejected_tags: Array[StringName] = []
## How tags are matched.
@export var tag_match := TagMatch.EXACT
## How near the line of sight (or the hit) it must be for an item to snap
## onto it (m).
@export var snap_radius := 0.5

## The item mounted on it, or null (its host keeps this up to date).
var occupant: ItemInstance


## Whether an item is on it (still mounted).
func is_occupied() -> bool:
	return occupant != null and occupant.state == ItemInstance.State.MOUNTED


## Why it won't take `item`, or "" if it will: taken by another item, or
## the item's tags don't fit (see accepted_tags, rejected_tags). Override
## for other rules.
func refusal(item: ItemInstance) -> String:
	if item == null or item.definition == null:
		return "Nothing to put here"
	var what := item.definition.display_name
	if is_occupied() and occupant != item:
		return "The %s is already here" % occupant.definition.display_name
	if matches_any(item, rejected_tags):
		return "The %s doesn't go here" % what
	if not accepted_tags.is_empty() and not matches_any(item, accepted_tags):
		return "The %s doesn't go here" % what
	return ""


## Whether one of the item's tags matches one of `tags` (by tag_match).
func matches_any(item: ItemInstance, tags: Array[StringName]) -> bool:
	if item == null or item.definition == null:
		return false
	for wanted in tags:
		for tag in item.definition.tags:
			if tag == wanted or (tag_match == TagMatch.PREFIX and String(tag).begins_with(String(wanted))):
				return true
	return false


## Where an item on it goes, in global coordinates: the point's position and
## axes (scale left out).
func snap_transform() -> Transform3D:
	return Transform3D(global_basis.orthonormalized(), global_position)
