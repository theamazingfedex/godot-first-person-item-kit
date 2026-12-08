class_name ItemCarrier
extends Node
## Lets the body it's a child of (a CharacterBody3D player, typically) pick
## up, carry, drop, throw and place items. Add it to the player and set
## `eye` to the camera; that's all. Verbs (action names from the
## item_kit/input/* settings; missing actions are added with these keys):
## - interact (E): pick up the LOOSE item you look at (a loose group comes
##   whole); drop what you carry. Fixed, attached and mounted items don't
##   come off with E: use removal mode.
## - primary (left mouse): a click drops what you carry where it's shown
##   (with the camera's swing, so a flick tosses it); holding charges a
##   throw, let go to throw. In placement mode, places it: fixed in place,
##   or set down loose for items that place loose (see
##   ItemDefinition.placement_state; a loose one set on a wall or ceiling
##   stays pinned there until E picks it up).
## - place_mode (F): placement mode on/off while carrying.
##   place_rotate (R) turns it a quarter, place_further / place_closer
##   (wheel) move the spot, place_grid (G) cycles the snap grid,
##   place_cancel (right mouse) leaves placement mode. Near a mount point
##   of a placement host (ItemMountHost) the ghost snaps onto it (red, with
##   the reason, if the point won't take the item); a click mounts it.
## - remove_mode (F too, with an empty hand): removal mode on/off. While
##   it's on, holding primary on a fixed, attached or mounted item for
##   item_kit/interaction/removal_hold_time (0.75 s) takes it off (with
##   what's on it) into the hand; letting go early or looking away cancels
##   (removal_progress, 0..1, for a HUD). A mounted item's owner may refuse
##   (its reason is the prompt). Primary's own click is off meanwhile: the
##   carrier consumes primary's events, so a game's click interactions don't
##   see them. Removal mode turns off when the hand fills (a removal, or E
##   on a loose item) and with place_cancel (right mouse).
## Picking up can be moved to primary (item_kit/interaction/pick_up_with,
## or this carrier's `pick_up_with`): with "primary", a click with an empty
## hand picks up the LOOSE item looked at, while E neither picks up nor
## drops and is left to the game (the carrier doesn't handle it); with
## "both", either picks up and E still drops. A held item's click, hold and
## placement click stay as above; removal mode still owns primary.
## pick_up_action() says which action picks up, for a host's own bindings.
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

## Says what the carrier can do now ("Click to drop the crate"), for a HUD
## (translated: see ItemKitText). Keys and buttons in it are the actions'
## current bindings on the device the player used last (see
## ItemKitBindings), so it changes after a rebind or a switch to a gamepad.
signal prompt_changed(text: String)
## Removal mode went on or off.
signal removal_mode_changed(on: bool)
## How far the hold taking an item off has got changed (0..1; 0 when
## cancelled or done), for a HUD.
signal removal_progress_changed(progress: float)
## An item was taken off what it was on into the hand (removal mode, or
## take_off()).
signal item_removed_by_hand(item: ItemInstance)

## The camera (or any Node3D) the carrier looks from; -Z is ahead.
@export var eye: Node3D
## How far away items can be picked up (m).
@export var reach := 3.0
## How far the placement spot can be (m), its range, and each wheel notch.
@export var place_distance := 2.5
@export var place_distance_min := 0.75
@export var place_distance_max := 6.0
@export var place_distance_step := 0.25
## Placement snaps to mount points (ItemMountPoint, see
## ItemKit.snap_spot_for()) near the line of sight. Off: this carrier never
## snaps (the item_kit/placement/snap_enabled setting turns it off for all).
@export var snap_enabled := true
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
## How long primary is held, in removal mode, to take an item off (s).
## Negative: the item_kit/interaction/removal_hold_time setting (0.75).
@export var removal_hold_time := -1.0
## Which verb picks up a loose item for this carrier: "interact" (E),
## "primary" (a click with an empty hand; E is then left to the game) or
## "both". "inherit" (or empty): the item_kit/interaction/pick_up_with
## setting ("interact" unless the project changes it).
@export_enum("inherit", "interact", "primary", "both") var pick_up_with: String = "inherit"

## What it carries, or null.
var held: ItemInstance
## The hand node held items hang from (made under `eye`).
var hand: Node3D
var kit: ItemKit
var placing := false
## Removal mode is on (only ever with an empty hand).
var removing := false
## How far the hold taking an item off has got (0..1), for a HUD.
var removal_progress := 0.0:
	set(value):
		if value != removal_progress:
			removal_progress = value
			removal_progress_changed.emit(value)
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
# Removal mode: the item looked at (this step), the one being taken off and
# for how long, and whether the carrier took primary's press.
var _removal_aimed: ItemInstance
var _removal_target: ItemInstance
var _removal_time := 0.0
var _removal_press := false
# The primary press down now picked an item up: its release is not a drop.
var _pick_up_press := false


func _ready() -> void:
	ItemKitSettings.ensure_input_actions()
	ItemKitBindings.track()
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
## (ItemKit.show_spot_ghost(), which a host's ghost_visual() can draw): the
## body the carrier is a child of, so the ghost keeps up with a player riding
## what they place onto, and each carrier (split screen) has its own ghost.
## Override to follow another node (the eye, a dedicated node). Null: the
## carrier uses ItemKit.show_ghost() / hide_ghost() as before (one ownerless
## ghost in the space, no host body, no ghost_visual()).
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

## Picks up what the eye looks at, if it's a LOOSE item within reach (the
## whole loose group, when it's a member of one). True if it did. Fixed,
## attached and mounted items come off with removal mode (take_off()).
func pick_up_aimed() -> bool:
	if held != null or not can_use_hands():
		return false
	var item := aimed_item()
	if item == null:
		return false
	var group := ItemKit.root_of(item)
	if group.state != ItemInstance.State.LOOSE:
		return false
	take(group)
	return true


## How this carrier picks up loose items: "interact", "primary" or "both"
## (`pick_up_with`, or the item_kit/interaction/pick_up_with setting when
## it's "inherit" or empty; anything unknown counts as "interact").
func pick_up_mode() -> String:
	var mode := pick_up_with.strip_edges().to_lower()
	if mode.is_empty() or mode == "inherit":
		mode = str(ItemKitSettings.value("interaction/pick_up_with")).strip_edges().to_lower()
	return mode if mode == "primary" or mode == "both" else "interact"


## The input action that picks up a loose item for this carrier: the
## interact action, or the primary one when pick_up_mode() is "primary" or
## "both" (with "both", interact picks up too). For a host binding its own
## actions consistently.
func pick_up_action() -> StringName:
	return ItemKitSettings.action("interact" if pick_up_mode() == "interact" else "primary")


## The item the eye looks at within reach, in any state, or null.
func aimed_item() -> ItemInstance:
	return kit.item_from_hit(gaze(reach))


## Takes an item into the hand.
func take(item: ItemInstance) -> void:
	held = item
	_hold_distance = 0.0
	kit.pick_up(item, hand)
	if removing:
		set_removing(false)


## Takes an item that isn't loose (and what's on it) off what it's on into
## the empty hand, at once, if it may come off (see ItemKit.take_off(): a
## mounted item's owner is asked). True if it did: item_removed_by_hand
## fires and removal mode turns off (the hand is full).
func take_off(item: ItemInstance) -> bool:
	if held != null or item == null or not can_use_hands():
		return false
	if not kit.take_off(item, hand):
		return false
	held = item
	_hold_distance = 0.0
	if removing:
		set_removing(false)
	item_removed_by_hand.emit(item)
	return true


## Turns removal mode on or off. It goes on only with an empty hand that's
## free to use (can_use_hands()). Any hold in progress is cancelled.
func set_removing(on: bool) -> void:
	var now := on and held == null and can_use_hands()
	_cancel_removal()
	if now and placing:
		# Its item went without the hand letting go: no ghost left behind.
		set_placing(false)
	if now != removing:
		removing = now
		removal_mode_changed.emit(now)


## How long primary is held, in removal mode, to take an item off (s).
func removal_hold_seconds() -> float:
	if removal_hold_time >= 0.0:
		return removal_hold_time
	return float(ItemKitSettings.value("interaction/removal_hold_time"))


## The item a removal hold in progress is taking off, or null.
func removal_target() -> ItemInstance:
	return _removal_target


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
	var mode := pick_up_mode()
	var primary := ItemKitSettings.action("primary")
	if event.is_action_pressed(primary):
		# A new press: whatever picked up before is over (a lost release).
		_pick_up_press = false
	if _pick_up_press and event.is_action(primary):
		# The release (or a key's echo) of the press that picked an item up:
		# never a drop or the end of a throw charge.
		if event.is_action_released(primary):
			_pick_up_press = false
		get_viewport().set_input_as_handled()
	elif mode != "primary" and event.is_action_pressed(ItemKitSettings.action("interact")):
		if held != null:
			release()
		else:
			pick_up_aimed()
	elif held == null and event.is_action_pressed(ItemKitSettings.action("remove_mode")):
		set_removing(not removing)
	elif (removing or _removal_press) and event.is_action(ItemKitSettings.action("primary")):
		# Removal mode owns primary: its own click (and a game's) is off.
		if event.is_action_pressed(ItemKitSettings.action("primary")):
			_removal_press = true
			_start_removal()
		elif event.is_action_released(ItemKitSettings.action("primary")):
			_removal_press = false
			_cancel_removal()
		get_viewport().set_input_as_handled()
	elif removing and event.is_action_pressed(ItemKitSettings.action("place_cancel")):
		set_removing(false)
	elif event.is_action_pressed(ItemKitSettings.action("primary")):
		if placing:
			place_held()
		elif held != null:
			_primary_down = true
			_primary_time = 0.0
		elif mode != "interact" and pick_up_aimed():
			_primary_down = false
			_pick_up_press = true
			get_viewport().set_input_as_handled()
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
	if removing and (held != null or not can_use_hands()):
		set_removing(false)
	_removal_aimed = aimed_item() if held == null else null
	if removing:
		_update_removal(delta)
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


# Starts a removal hold on the item looked at, if it may come off.
func _start_removal() -> void:
	_cancel_removal()
	var item := aimed_item()
	if item != null and ItemKit.root_of(item).state != ItemInstance.State.LOOSE \
			and kit.removal_refusal(item).is_empty():
		_removal_target = item
		_removal_time = 0.0


func _cancel_removal() -> void:
	_removal_target = null
	_removal_time = 0.0
	removal_progress = 0.0


# Moves a removal hold on: looking away or a refusal cancels it; held long
# enough, the item comes off into the hand.
func _update_removal(delta: float) -> void:
	if _removal_target == null:
		return
	if _removal_aimed != _removal_target or not kit.removal_refusal(_removal_target).is_empty():
		_cancel_removal()
		return
	_removal_time += delta
	var hold := removal_hold_seconds()
	removal_progress = clampf(_removal_time / maxf(hold, 0.001), 0.0, 1.0)
	if _removal_time >= hold:
		var item := _removal_target
		_cancel_removal()
		take_off(item)


func _update_spot() -> void:
	var e := eye_transform()
	var trace := ItemRay.trace(kit, carrier_space(), e.origin, e.origin - e.basis.z * place_distance, exclude())
	var hit: Dictionary = trace.hit
	# Where the ray started, in the hit's space: a mount point near the line
	# of sight snaps even if the ray hit something else (or nothing).
	var ray_from: Vector3 = (trace.through as Transform3D) * e.origin
	if hit.is_empty():
		# Nothing hit: only a snap can give a spot (an empty mount point has
		# nothing to hit), probing where the ray ended.
		var probe := {position = trace.end, space = trace.space, through = trace.through, ray_from = ray_from}
		_spot = kit.snap_spot_for(held, probe) if snap_enabled else {}
		if _spot.is_empty():
			_carrier_hide_ghost()
			return
	else:
		hit.ray_from = ray_from
		# R's turn, for stacking (ItemKit.stack_spot()) through a host too.
		hit.turn = _turn
		if not snap_enabled:
			hit.snap_off = true
		_spot = kit.spot_for(held, hit, -e.basis.z, e.basis.y, _turn, grid_size())
	var o := ghost_owner()
	if o != null:
		kit.show_spot_ghost(o, held, _spot)
	else:
		kit.show_ghost(held, _spot.transform, _spot.valid, _spot.space)
	held.visual.visible = false


func _update_prompt() -> void:
	if held != null and is_instance_valid(held.visual):
		held.visual.visible = not placing or _spot.is_empty()
	if held == null:
		prompt = _empty_hand_prompt(_removal_aimed)
	elif placing:
		if not _spot.is_empty() and not _spot.valid:
			prompt = _spot.reason
		elif _spot.get("stack") is ItemInstance:
			var key := "ITEM_KIT_PROMPT_STACK_SET_DOWN" if kit.places_loose(held, _spot) else "ITEM_KIT_PROMPT_STACK"
			prompt = ItemKitText.text(key, {item = held, target = _spot.stack})
		elif _spot.get("snap") != null:
			prompt = ItemKitText.text("ITEM_KIT_PROMPT_MOUNT", {item = held})
		elif kit.places_loose(held, _spot):
			prompt = ItemKitText.text("ITEM_KIT_PROMPT_SET_DOWN", {item = held})
		else:
			prompt = ItemKitText.text("ITEM_KIT_PROMPT_PLACE", {item = held})
	else:
		prompt = ItemKitText.text("ITEM_KIT_PROMPT_DROP_OR_THROW", {item = held})


# What an empty hand can do with the item looked at (null: nothing).
# Texts are translation keys (ItemKitText; `{item}` = the item's name).
func _empty_hand_prompt(item: ItemInstance) -> String:
	var loose := item != null and ItemKit.root_of(item).state == ItemInstance.State.LOOSE
	var what := {item = item}
	if not removing:
		if item == null:
			return ""
		return ItemKitText.text(_pick_up_prompt_key() if loose else "ITEM_KIT_PROMPT_REMOVAL_HINT", what)
	if item == null:
		return ItemKitText.text("ITEM_KIT_PROMPT_REMOVAL_MODE")
	if loose:
		# Removal mode owns primary: only E picks up (not in "primary" mode).
		var key := "ITEM_KIT_PROMPT_REMOVAL_LOOSE" if pick_up_mode() == "primary" else "ITEM_KIT_PROMPT_REMOVAL_PICK_UP"
		return ItemKitText.text(key, what)
	var why := kit.removal_refusal(item)
	return why if not why.is_empty() else ItemKitText.text("ITEM_KIT_PROMPT_REMOVAL_TAKE", what)


# The pick-up prompt's key for pick_up_mode().
func _pick_up_prompt_key() -> String:
	match pick_up_mode():
		"primary":
			return "ITEM_KIT_PROMPT_PICK_UP_PRIMARY"
		"both":
			return "ITEM_KIT_PROMPT_PICK_UP_EITHER"
	return "ITEM_KIT_PROMPT_PICK_UP"


func _track_swing(delta: float) -> void:
	var forward := -eye_transform().basis.z
	if _last_forward == Vector3.ZERO or delta <= 0.0:
		_swing = Vector3.ZERO
	else:
		var now := ItemCarryMath.swing_velocity(_last_forward, forward, delta)
		_swing = _swing.lerp(now, clampf(delta / 0.06, 0.0, 1.0))
	_last_forward = forward
