class_name ItemPassage
extends RefCounted
## An opening that rays, drops, throws and the placement preview go through:
## a portal of Impossible Portals (see bridges/impossible_portals), or a
## project's own opening between two ItemSpaces. Register one with
## ItemKit.add_passage(). This base class is a passage that nothing goes
## through; override what applies.


## Where the segment `from` -> `to` (in `space`'s coordinates) goes through
## this passage, if it does at a fraction `t` with 0 < t <= `max_t` of the
## way: {t, space (the ItemSpace on the far side), through (a Transform3D
## mapping this side's coordinates to the far side's)}, plus anything the
## passage wants to see again in `entered`; else {}. `entered` is the
## crossing that brought the ray to `from` ({} at the start): ignore the
## opening the ray has just come out of (it starts on it).
func crossing(_space: ItemSpace, _from: Vector3, _to: Vector3, _max_t: float, _entered: Dictionary) -> Dictionary:
	return {}


## A hit along `from` -> `to` (one stretch of a ray, in `space`'s
## coordinates) that a plain ray in `space` misses: something from another
## space poking through this passage's opening. `own` is the stretch's own
## hit ({} if none before its end). Return the hit nearer than `own`, with
## `hop_distance` (from `from`), and if it's in another space, `space` and
## `through_from_hop` (the map from `space`'s coordinates to its space's);
## else {}.
func extra_hit(_kit: ItemKit, _space: ItemSpace, _from: Vector3, _to: Vector3, _own: Dictionary) -> Dictionary:
	return {}


## Runs every physics tick: a passage between two separate physics spaces
## hands loose items across here. Portals that teleport bodies themselves
## (Impossible Portals' travelers) do nothing.
func step(_kit: ItemKit, _delta: float) -> void:
	pass
