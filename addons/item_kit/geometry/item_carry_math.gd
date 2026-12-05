class_name ItemCarryMath
extends RefCounted
## The pure maths of carrying and throwing: where a carried item is held,
## pushing it farther or nearer, keeping a drop clear of the carrier's body,
## how fast a throw goes from how fast the view turns, and telling a tap of a
## key from a hold. No nodes or physics, so it's testable on its own.

## How far each scroll notch pushes a carried item, and how far it can go
## beyond the hand (m).
const HOLD_STEP := 0.25
const HOLD_FURTHER_MAX := 2.0
## Where the hand is, in the eye's space (x right, y up, -z ahead).
const HAND_POSITION := Vector3(0.3, -0.5, -0.7)
## A dropped item's edge stays at least this far from the middle of the
## carrier's body, sideways (a 0.35 m wide capsule plus a little).
const DROP_BODY_CLEARANCE := 0.4
## How far ahead of the eye a throw's swing is measured (m).
const THROW_ARM := 1.2
## A key let go within this many milliseconds, with the view turned less
## than this many radians, is a tap.
const TAP_MAX_MS := 250
const TAP_MAX_TURN := 0.05


## Where a carried item ends up after `notches` scroll steps from `distance`
## (m beyond the hand).
static func stepped_hold_distance(distance: float, notches: int, step := HOLD_STEP,
		max_distance := HOLD_FURTHER_MAX) -> float:
	return clampf(distance + notches * step, 0.0, max_distance)


## The point a carried item is drawn at, in the eye's space: `distance`
## straight ahead of the hand, along the view (-Z).
static func hold_point(distance: float, hand := HAND_POSITION) -> Vector3:
	return hand + Vector3(0.0, 0.0, -distance)


## Moves a drop point `pos` (its base's middle) straight ahead along the
## carrier's facing (`basis`, upright) until something `half_width` across
## standing there is `clearance` clear of the middle of the body below `eye`.
static func clear_of_body(pos: Vector3, eye: Vector3, basis: Basis, half_width: float,
		clearance := DROP_BODY_CLEARANCE) -> Vector3:
	var up := basis.y
	var ahead := -basis.z
	var offset := pos - eye
	var along := (offset - up * offset.dot(up)).dot(ahead)
	var need := half_width + clearance
	return pos + ahead * (need - along) if along < need else pos


## How fast a point `arm` ahead of the eye moves while the gaze turns from
## `from` to `to` (unit vectors) in `delta` seconds.
static func swing_velocity(from: Vector3, to: Vector3, delta: float, arm := THROW_ARM) -> Vector3:
	return (to - from) / delta * arm


## What a throw adds to a released item's velocity: the swing times
## `strength`, no faster than `limit`.
static func throw_velocity(swing: Vector3, strength: float, limit: float) -> Vector3:
	return (swing * strength).limit_length(limit)


## Whether a key held `held_ms` milliseconds, while the view turned by
## `turned` radians, is a tap rather than a hold.
static func is_tap(held_ms: int, turned: float, max_ms := TAP_MAX_MS, max_turn := TAP_MAX_TURN) -> bool:
	return held_ms < max_ms and absf(turned) < max_turn
