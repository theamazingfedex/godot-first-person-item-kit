@tool
class_name ItemMarker
extends Marker3D
## Marks a place in an item's scene that means something to the game: where
## a seat is, where a pane of glass goes, a handle. Add one to the item's
## scene and set its `kind`, or subclass it (override marker_kind() and
## marker_data()). ItemDefinition.marker(kind) then returns its data plus
## `xform`, where it is relative to the item's origin.

## What it marks (used when a subclass doesn't override marker_kind()).
@export var kind: StringName = &""


## What it marks.
func marker_kind() -> StringName:
	return kind


## What else the game should know about it (its `xform` is added for you).
func marker_data() -> Dictionary:
	return {}
