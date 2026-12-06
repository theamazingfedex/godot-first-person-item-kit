class_name ItemRay
extends RefCounted
## Rays that go on through passages (portals and openings between spaces):
## what a carrier looks at, where a drop or throw lands, where the
## placement preview goes.
##
## A ray is cast in its space (ItemSpace.cast()). If it goes through a
## passage before hitting anything (by more than HIT_SLACK: a surface just
## past the opening, such as a shut door, still stops it), the rest of it is
## cast on the far side from the crossing point, mapped there, and so on for
## up to MAX_HOPS passages. Along each stretch, passages may offer extra hits
## (bodies poking through an opening from the other side); the nearest hit
## along the whole ray wins.

## A hit up to this far past a passage's opening still stops the ray (m).
const HIT_SLACK := 0.02
## The most passages a ray goes through.
const MAX_HOPS := 4


## The first thing between `from` and `to` (in `space`'s coordinates),
## through the kit's passages: the physics hit dictionary plus `space`
## (where it is; position and normal are in its coordinates), `through` (the
## Transform3D from the start's coordinates to its space's) and `distance`
## (along the ray, through passages). {} for nothing. `areas` true lets
## every stretch hit Area3Ds too (bodies only by default).
static func cast(kit: ItemKit, space: ItemSpace, from: Vector3, to: Vector3, exclude: Array[RID] = [],
		mask := -1, areas := false) -> Dictionary:
	return trace(kit, space, from, to, exclude, mask, areas).hit


## As cast(), and where the ray ends: {hit, space, through, end}, with
## `space`, `through` and `end` (in that space's coordinates) for the hit
## when there is one, else for the end of the ray.
static func trace(kit: ItemKit, space: ItemSpace, from: Vector3, to: Vector3, exclude: Array[RID] = [],
		mask := -1, areas := false) -> Dictionary:
	var passages: Array[ItemPassage] = kit.passages if kit != null else []
	return trace_through(passages, space, from, to, exclude, mask, kit, areas)


## As trace(), through a given list of passages (no ItemKit needed).
## `areas` comes after `kit` so older positional calls still work.
static func trace_through(passages: Array[ItemPassage], space: ItemSpace, from: Vector3, to: Vector3,
		exclude: Array[RID] = [], mask := -1, kit: ItemKit = null, areas := false) -> Dictionary:
	var through := Transform3D.IDENTITY
	var a := from
	var b := to
	var here := space
	var travelled := 0.0
	var entered := {}
	var best := {}
	var best_distance := INF
	for hop in MAX_HOPS + 1:
		var length := a.distance_to(b)
		var hit := here.cast(a, b, exclude, mask, areas)
		var hit_distance := INF if hit.is_empty() else a.distance_to(hit.position)
		# The nearest opening this stretch goes through before its hit.
		var crossing := {}
		if hop < MAX_HOPS and length > 0.0:
			var max_t := (hit_distance - HIT_SLACK) / length if not hit.is_empty() else 1.0
			for p in passages:
				var c := p.crossing(here, a, b, max_t, entered)
				if not c.is_empty() and (crossing.is_empty() or float(c.t) < float(crossing.t)):
					crossing = c
		var end := b if crossing.is_empty() else a.lerp(b, float(crossing.t))
		# This stretch's own hit counts only if it's before the opening.
		var own := hit if crossing.is_empty() else {}
		if not own.is_empty() and travelled + hit_distance < best_distance:
			own.space = own.get("space", here)
			own.through = through
			own.distance = travelled + hit_distance
			best = own
			best_distance = own.distance
		# Things poking through openings along this stretch.
		for p in passages:
			var extra := p.extra_hit(kit, here, a, end, own)
			if extra.is_empty():
				continue
			var d := travelled + float(extra.get("hop_distance", a.distance_to(extra.position)))
			if d < best_distance:
				extra.through = (extra.get("through_from_hop", Transform3D.IDENTITY) as Transform3D) * through
				extra.space = extra.get("space", here)
				extra.distance = d
				best = extra
				best_distance = d
		if crossing.is_empty():
			if not best.is_empty():
				return {hit = best, space = best.space, through = best.through, end = best.position}
			return {hit = {}, space = here, through = through, end = b}
		travelled += a.distance_to(end)
		if travelled >= best_distance:
			break
		var map: Transform3D = crossing.through
		through = map * through
		a = map * end
		b = map * b
		here = crossing.space
		entered = crossing
	if not best.is_empty():
		return {hit = best, space = best.space, through = best.through, end = best.position}
	return {hit = {}, space = here, through = through, end = b}


## The first thing between two points in one space only, with `space` set;
## {} for nothing (see ItemSpace.cast()).
static func cast_in(space: ItemSpace, from: Vector3, to: Vector3, exclude: Array[RID] = [], mask := -1,
		areas := false) -> Dictionary:
	return space.cast(from, to, exclude, mask, areas)
