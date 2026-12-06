class_name ItemCarrier
extends Node
## Lets the body it's a child of (a CharacterBody3D player, typically) pick
## up, carry, drop, throw and place items. Add it to the player and set
## `eye` to the camera; that's all. Verbs (action names from the
## item_kit/input/* settings; missing actions are added with these keys):
## - interact (E): pick up what you look at; drop what you carry.
## - primary (left mouse): a click drops what you carry where it's shown
##   (with the camera's swing, so a flick tosses it); holding charges a
##   throw, let go to throw. In placement mode, places it.
## - place_mode (F): placement mode on/off while carrying.
##   place_rotate (R) turns it a quarter, place_further / place_closer
##   (wheel) move the spot, place_grid (G) cycles the snap grid,
##   place_cancel (right mouse) leaves placement mode.
##
## In multiplayer, only the peer with multiplayer authority over the carrier
## reacts: input and per-step work are skipped elsewhere, so a remote player's
## carrier ignores this machine's keys (set its authority to the owning peer,
## e.g. `carrier.set_multiplayer_authority(peer_id)`). Offline every node is
## its own authority, so single-player needs nothing. Verbs called directly
## (take, release...) aren't guarded: replicating them is the game's job.
##
## A project with more than one physics space (see ItemSpace) overrides
## carrier_space() and eye_transform(); with Impossible Portals nothing needs
## overriding.

const PlacementMath = preload("res://addons/item_kit/geometry/placement_math.gd")

## Says what the carrier can do now ("Click to drop the crate"), for a HUD.
signal prompt_changed(text: String)

## The camera (or any Node3D) the carrier looks from; -Z is ahead.
@export var eye: Node3D
## How far away items can be picked up (m).
@export var reach := 3.0
## How far the placement spot can be (m), its range, and each wheel notch.
@export var place_distance := 2.5
@export var place_distance_min := 0.75
@export var place_distance_max := 6.0
@export var place_distance_step := 0.25
## Snap grid sizes place_grid cycles through (0 is off).
@export var grid_sizes: Array[float] = [0.0, 0.25, 0.5, 1.0]
## A charged throw's speed at full charge, and how long full charge takes.
@export var throw_speed := 10.0
@export var throw_charge_time := 0.8
## Holding primary longer than this charges a throw instead of dropping.
@export var throw_hold_time := 0.25
## How much of the camera's swing a released item takes on (0: none), and
## the most it can add (m/s).
@export var swing_strength := 1.0
@export var swing_limit := 8.0

## What it carries, or null.
var held: ItemInstance
## The hand node held items hang from (made under `eye`).
var hand: Node3D
var kit: ItemKit
var placing := false
var prompt := "":
	set(value):
		if value != prompt:
			prompt = value
			prompt_changed.emit(value)

var _hold_distance := 0.0
var _primary_down := false
var _primary_time := 0.0
var _turn := 0.0
var _grid_index := 0
var _spot := {}
var _swing := Vector3.ZERO
var _last_forward := Vector3.ZERO


func _ready() -> void:
	ItemKitSettings.ensure_input_actions()
	kit = ItemKit.of(self)
	if eye != null:
		hand = Node3D.new()
		hand.name = "ItemHand"
		hand.position = ItemCarryMath.HAND_POSITION
		eye.add_child(hand)


## The space the carrier is in (override when there are several).
func carrier_space() -> ItemSpace:
	return kit.root_space


## Where the eye is, in carrier_space()'s coordinates.
func eye_transform() -> Transform3D:
	return eye.global_transform


## The bodies the carrier's rays ignore: its own, and whatever stands for it
## (ItemKit.body_rids(): a portal's copies of it while it straddles one).
func exclude() -> Array[RID]:
	var body := get_parent() as CollisionObject3D
	if body == null:
		return []
	if kit != null:
		return kit.body_rids(body)
	var own: Array[RID] = [body.get_rid()]
	return own


## The carrier's velocity, in carrier_space()'s coordinates.
func carrier_velocity() -> Vector3:
	var body := get_parent()
	if body is CharacterBody3D:
		return (body as CharacterBody3D).velocity
	if body is RigidBody3D:
		return (body as RigidBody3D).linear_velocity
	return Vector3.ZERO


## The node this carrier's placement ghost belongs to and moves with
## (ItemKit.show_owned_ghost()): the body the carrier is a child of, so the
## ghost keeps up with a player riding what they place onto, and each carrier
## (split screen) has its own ghost. Override to follow another node (the
## eye, a dedicated node). Null: the carrier uses ItemKit.show_ghost() /
## hide_ghost() as before (one ownerless ghost in the space, no host body).
func ghost_owner() -> Node3D:
	return get_parent() as Node3D


## Whether the hands are free to use (override: false while driving...).
func can_use_hands() -> bool:
	return true


## What the eye looks at within `distance`, through passages. `areas` true
## also hits Area3Ds (a host's interaction areas); the kit's own verbs look
## at bodies only.
func gaze(distance: float, areas := false) -> Dictionary:
	var e := eye_transform()
	return ItemRay.cast(kit, carrier_space(), e.origin, e.origin - e.basis.z * distance, exclude(), -1, areas)


# --- Verbs ---------------------------------------------------------------------------

## Picks up what the eye looks at, if it's an item within reach. True if it
## did.
func pick_up_aimed() -> bool:
	if held != null or not can_use_hands():
		return false
	var item := kit.item_from_hit(gaze(reach))
	if item == null or item.state == ItemInstance.State.HELD:
		return false
	take(item)
	return true


## Takes an item into the hand.
func take(item: ItemInstance) -> void:
	held = item
	_hold_distance = 0.0
	kit.pick_up(item, hand)


## Lets go of what's carried where it's shown, with the carrier's velocity,
## the camera's swing and `extra` (along the view), across any passage the
## spot is beyond. Returns the item, or null if nothing is carried.
func release(extra_speed := 0.0, thrown := false) -> ItemInstance:
	if held == null:
		return null
	var spot := drop_spot(extra_speed)
	var item := held
	held = null
	set_placing(false)
	if thrown:
		kit.throw(item, spot.transform, spot.velocity, spot.space)
	else:
		kit.drop(item, spot.transform, spot.velocity, spot.space)
	return item


## Where what's carried would be let go: {space, transform, velocity}. It's
## where it's shown, kept clear of the body and in front of anything on the
## way, upright, and on the far side of a passage if the line from the eye
## to it goes through one.
func drop_spot(extra_speed := 0.0) -> Dictionary:
	var e := eye_transform()
	var forward := -e.basis.z
	var flat := Vector3(forward.x, 0.0, forward.z)
	var basis := Basis.looking_at(flat.normalized() if flat.length() > 0.01 else Vector3.FORWARD, Vector3.UP)
	var radius := held.definition.radius()
	var pos := e * ItemCarryMath.hold_point(_hold_distance)
	pos = ItemCarryMath.clear_of_body(pos, e.origin, basis, radius * 0.7)
	var to := pos - e.origin
	var trace := ItemRay.trace(kit, carrier_space(), e.origin, pos + to.normalized() * 0.3, exclude())
	var through: Transform3D = trace.through
	var end_space: ItemSpace = trace.space
	var point: Vector3 = through * pos
	if not (trace.hit as Dictionary).is_empty():
		point = (trace.hit.position as Vector3) - (through.basis * to.normalized()) * maxf(radius, 0.3)
	var velocity := carrier_velocity() + forward * extra_speed \
		+ ItemCarryMath.throw_velocity(_swing, swing_strength, swing_limit)
	return {space = end_space, transform = Transform3D(through.basis * basis, point),
		velocity = through.basis * velocity}


## Turns placement mode on or off (only while carrying).
func set_placing(on: bool) -> void:
	placing = on and held != null
	_spot = {}
	if not placing and kit != null:
		_carrier_hide_ghost()


## The spot placement mode shows now ({} for none).
func placement_spot() -> Dictionary:
	return _spot


## Places what's carried at the shown spot, if it's valid. On a placement
## host (see ItemKit.add_placement_host()) the host takes it; if the host
## refuses, it stays in the hand (still placing) and this returns false.
func place_held() -> bool:
	if held == null or _spot.is_empty() or not _spot.valid:
		return false
	var item := held
	held = null
	kit.place(item, _spot)
	if item.state == ItemInstance.State.HELD and item.carrier == hand and is_instance_valid(item.visual):
		held = item
		return false
	set_placing(false)
	return true


## The snap grid in use (0: none).
func grid_size() -> float:
	return grid_sizes[_grid_index] if not grid_sizes.is_empty() else 0.0


# --- Input and per-step work ---------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority():
		return
	if eye == null or kit == null or not kit.is_inside_tree():
		return
	if event.is_action_pressed(ItemKitSettings.action("interact")):
		if held != null:
			release()
		else:
			pick_up_aimed()
	elif event.is_action_pressed(ItemKitSettings.action("primary")):
		if placing:
			place_held()
		elif held != null:
			_primary_down = true
			_primary_time = 0.0
	elif event.is_action_released(ItemKitSettings.action("primary")):
		if _primary_down and held != null:
			_primary_down = false
			if _primary_time < throw_hold_time:
				release()
			else:
				release(charged_speed(_primary_time), true)
		_primary_down = false
	elif event.is_action_pressed(ItemKitSettings.action("place_mode")):
		set_placing(not placing)
	elif placing and event.is_action_pressed(ItemKitSettings.action("place_cancel")):
		set_placing(false)
	elif placing and event.is_action_pressed(ItemKitSettings.action("place_rotate")):
		_turn = fposmod(_turn + PI * 0.5, TAU)
	elif placing and event.is_action_pressed(ItemKitSettings.action("place_further")):
		place_distance = clampf(place_distance + place_distance_step, place_distance_min, place_distance_max)
	elif placing and event.is_action_pressed(ItemKitSettings.action("place_closer")):
		place_distance = clampf(place_distance - place_distance_step, place_distance_min, place_distance_max)
	elif placing and event.is_action_pressed(ItemKitSettings.action("place_grid")):
		_grid_index = (_grid_index + 1) % maxi(grid_sizes.size(), 1)


## A charged throw's speed after holding primary for `seconds`.
func charged_speed(seconds: float) -> float:
	return throw_speed * clampf((seconds - throw_hold_time) / maxf(throw_charge_time, 0.001), 0.1, 1.0)


func _physics_process(delta: float) -> void:
	if not is_multiplayer_authority():
		return
	if eye == null or kit == null or not kit.is_inside_tree():
		return
	_track_swing(delta)
	if _primary_down:
		_primary_time += delta
	if held != null and not is_instance_valid(held.visual):
		held = null
	if placing and held != null:
		_update_spot()
	_update_prompt()


func _exit_tree() -> void:
	# A ghost on a placement host's body would outlive the carrier.
	if is_instance_valid(kit) and not kit.is_queued_for_deletion():
		_carrier_hide_ghost()


func _carrier_hide_ghost() -> void:
	var o := ghost_owner()
	if o != null:
		kit.hide_owned_ghost(o)
	else:
		kit.hide_ghost()


func _update_spot() -> void:
	var e := eye_transform()
	var hit := ItemRay.cast(kit, carrier_space(), e.origin, e.origin - e.basis.z * place_distance, exclude())
	if hit.is_empty():
		_spot = {}
		_carrier_hide_ghost()
		return
	_spot = kit.spot_for(held, hit, -e.basis.z, e.basis.y, _turn, grid_size())
	var o := ghost_owner()
	if o != null:
		kit.show_owned_ghost(o, held, _spot.transform, _spot.valid, _spot.space, _spot.get("host"))
	else:
		kit.show_ghost(held, _spot.transform, _spot.valid, _spot.space)
	held.visual.visible = false


func _update_prompt() -> void:
	if held != null and is_instance_valid(held.visual):
		held.visual.visible = not placing or _spot.is_empty()
	if held == null:
		var item := kit.item_from_hit(gaze(reach))
		prompt = "E: pick up the %s" % item.definition.display_name if item != null else ""
	elif placing:
		prompt = (_spot.reason if not _spot.is_empty() and not _spot.valid
			else "Click to place the %s   |   R: turn   |   G: grid" % held.definition.display_name)
	else:
		prompt = "Click to drop, hold to throw the %s   |   F: place it" % held.definition.display_name


func _track_swing(delta: float) -> void:
	var forward := -eye_transform().basis.z
	if _last_forward == Vector3.ZERO or delta <= 0.0:
		_swing = Vector3.ZERO
	else:
		var now := ItemCarryMath.swing_velocity(_last_forward, forward, delta)
		_swing = _swing.lerp(now, clampf(delta / 0.06, 0.0, 1.0))
	_last_forward = forward
