extends RefCounted
## The pure maths of placing items: which surfaces they go on, how they're
## turned against a surface, and grid snapping. Nothing here touches nodes
## or physics, so it's all testable on its own (see docs/tests).

const Attach = ItemDefinition.Attach


## Whether an item may go against a surface with normal `n` (in the frame
## of whatever it's placed in, whose up is +Y).
static func surface_ok(def: ItemDefinition, n: Vector3) -> bool:
	match def.attach:
		Attach.FLOOR:
			return n.y > 0.7 or (def.also_on_walls and absf(n.y) < 0.3)
		Attach.CEILING:
			return n.y < -0.7
	return absf(n.y) < 0.3


## "the floor", "a wall" or "the ceiling": where an item goes, for prompts
## (translated: ItemKitText, keys ITEM_KIT_SURFACE_<surface_key()>).
static func surface_name(def: ItemDefinition) -> String:
	return ItemKitText.text("ITEM_KIT_SURFACE_" + surface_key(def))


## Where an item goes, as the end of a translation key: "FLOOR",
## "FLOOR_OR_WALL", "WALL" or "CEILING".
static func surface_key(def: ItemDefinition) -> String:
	match def.attach:
		Attach.FLOOR:
			return "FLOOR_OR_WALL" if def.also_on_walls else "FLOOR"
		Attach.CEILING:
			return "CEILING"
	return "WALL"


## Whether a FLOOR item that may also go on walls (also_on_walls) is turned
## so it's hanging on one: its base faces sideways.
static func on_wall(def: ItemDefinition, basis: Basis) -> bool:
	return def.also_on_walls and def.attach == Attach.FLOOR and absf(basis.y.normalized().y) < 0.3


## The grid direction along a surface with normal `n` nearest to `forward`
## (or to `up_hint` when looking straight at the surface): one of the
## coordinate axes, as it runs across the surface. Passed to
## placement_basis() as `forward`, it lines the item up with the grid.
static func grid_forward(n: Vector3, forward: Vector3, up_hint: Vector3) -> Vector3:
	var along := forward - n * forward.dot(n)
	if along.length_squared() < 0.0025:
		along = up_hint - n * up_hint.dot(n)
	along = along.normalized()
	var best := along
	var best_dot := -INF
	for axis in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.FORWARD, Vector3.BACK]:
		var a: Vector3 = axis - n * axis.dot(n)
		if a.length_squared() < 0.01: # the axis the surface faces along
			continue
		a = a.normalized()
		if a.dot(along) > best_dot:
			best_dot = a.dot(along)
			best = a
	return best


## The item's orientation against a surface with normal `n`. It turns to
## face away from the viewer looking along `forward`, plus `extra_turn`
## (R + mouse) about the surface normal. A wall item stands upright, with
## only `extra_turn` turning it.
static func placement_basis(def: ItemDefinition, n: Vector3, forward: Vector3, up_hint: Vector3, extra_turn: float) -> Basis:
	var along := forward - n * forward.dot(n)
	if along.length_squared() < 0.0025: # looking straight at the surface
		along = up_hint - n * up_hint.dot(n)
	along = along.normalized()
	match def.attach:
		Attach.FLOOR:
			if def.also_on_walls and absf(n.y) < 0.3:
				# Flat against the wall by its base, its front up the wall.
				var up_wall := Vector3.UP - n * n.dot(Vector3.UP)
				if up_wall.length_squared() < 0.0025:
					up_wall = along
				return Basis.looking_at(up_wall.normalized(), n) * Basis(Vector3.UP, extra_turn)
			return Basis.looking_at(along, n) * Basis(Vector3.UP, extra_turn)
		Attach.CEILING:
			return Basis.looking_at(along, -n) * Basis(Vector3.UP, extra_turn)
	# WALL: +Z out of the wall, +Y as near to up as the wall allows.
	var y := Vector3.UP - n * n.dot(Vector3.UP)
	if y.length_squared() < 0.0025:
		y = along
	y = y.normalized()
	return Basis(y.cross(n), y, n) * Basis(Vector3.BACK, extra_turn)


## Snaps a placement position to the grid, along the two axes the surface
## doesn't face (the axis it faces along is left alone). On each, the item's
## footprint (turned by `basis`) takes up a whole number of grid squares,
## `grid` metres wide and counted from `origin`, and is centred in them. So
## an item no bigger than a square sits in the middle of one, an item that
## fills an odd number of squares is centred on a square's middle, and one
## that fills an even number is centred on a line, with its edges on lines
## when it's a whole number of squares (so it can sit flush with a wall).
static func snap_position(def: ItemDefinition, basis: Basis, p: Vector3, n: Vector3, origin: Vector3, grid: float) -> Vector3:
	var across := n.abs().max_axis_index()
	var corners := def.corners()
	for a in 3:
		if a == across:
			continue
		var low := INF
		var high := -INF
		for c in corners:
			var v: float = (basis * c)[a]
			low = minf(low, v)
			high = maxf(high, v)
		var block := maxf(ceilf((high - low) / grid - 1e-4), 1.0) * grid
		var mid := (low + high) * 0.5
		# The block's low edge goes on the nearest line; the footprint's middle
		# goes in the block's middle.
		var block_low := origin[a] + roundf((p[a] + mid - block * 0.5 - origin[a]) / grid) * grid
		p[a] = block_low + block * 0.5 - mid
	return p


## Snaps a placement position like snap_position(), but for an item turned
## by `basis` whose grid spot is chosen by its outline turned by
## `snap_basis` (e.g. lined up with the grid, before a free turn). The item
## spins about the middle of its outline, so that middle stays on the spot
## chosen for `snap_basis` whatever `basis` is: while it's turned freely its
## position doesn't hop between square middles and lines as its turned
## outline grows and shrinks. With the same basis for both it's exactly
## snap_position().
static func snap_position_turned(def: ItemDefinition, snap_basis: Basis, basis: Basis, p: Vector3, n: Vector3,
		origin: Vector3, grid: float) -> Vector3:
	var s := snap_position(def, snap_basis, p, n, origin, grid)
	if snap_basis.is_equal_approx(basis):
		return s
	var low := Vector3.INF
	var high := -Vector3.INF
	for c in def.corners():
		low = low.min(c)
		high = high.max(c)
	var middle := (low + high) * 0.5 # the outline's middle, item-local
	var shift := snap_basis * middle - basis * middle
	return s + shift - n * shift.dot(n) # along the surface only


## The middle of an item's face at the end of its stack axis
## (ItemDefinition.stack_direction()), item-local: `top` true is the face a
## stack on it rests on, false the face it rests by. Across the axis it's
## the middle of its outline (its corners' box).
static func stack_face(def: ItemDefinition, top: bool) -> Vector3:
	var axis := def.stack_direction()
	var corners := def.corners()
	if corners.is_empty():
		return Vector3.ZERO
	var low := Vector3.INF
	var high := -Vector3.INF
	var along := -INF if top else INF
	for c in corners:
		low = low.min(c)
		high = high.max(c)
		along = maxf(along, c.dot(axis)) if top else minf(along, c.dot(axis))
	var middle := (low + high) * 0.5
	return middle - axis * middle.dot(axis) + axis * along


## Where an item of kind `upper` goes stacked on an item of kind `lower` at
## `lower_t`: its stack axis lined up with the lower one's, turned like the
## lower one (plus `turn` about the stack axis), its bottom face's middle
## on the lower's top face's middle (so its middle is half its extent along
## the axis above that face).
static func stack_transform(lower: ItemDefinition, lower_t: Transform3D, upper: ItemDefinition,
		turn := 0.0) -> Transform3D:
	var a := lower.stack_direction()
	var b := upper.stack_direction()
	var align := Basis(Quaternion(b, a)) if not b.is_equal_approx(a) else Basis.IDENTITY
	var basis := lower_t.basis.orthonormalized() * Basis(a, turn) * align
	var top := lower_t * stack_face(lower, true)
	return Transform3D(basis, top - basis * stack_face(upper, false))


## A wall item's orientation on a wall whose surface faces `normal`.
static func wall_basis(normal: Vector3) -> Basis:
	return Basis(Vector3.UP.cross(normal), Vector3.UP, normal)
