extends SceneTree
## ItemCarryMath: a throw goes the way the gaze sweeps, faster for a faster
## turn, capped, and nothing when still or at strength 0; scrolling moves a
## carried item straight ahead along the view, from the hand up to the
## maximum and back; a drop is kept clear of the body, moved straight ahead
## (not up or down); tap vs hold.
## Negative controls: without the cap a fast flick exceeds the limit; a long
## press or a turned press isn't a tap; pushing a drop out along the
## eye-to-hand line (instead of straight ahead) would sink it.
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/carry_math_check.gd

var bad := 0


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _initialize() -> void:
	var dt := 1.0 / 60.0
	var fwd := Vector3.FORWARD
	var left := Basis(Vector3.UP, deg_to_rad(90.0) * dt) * fwd
	var swing := ItemCarryMath.swing_velocity(fwd, left, dt)
	expect(absf(swing.length() - deg_to_rad(90.0) * ItemCarryMath.THROW_ARM) < 0.01 and swing.x < 0.0,
		"a turn to the left swings left at arm x rate")
	expect(ItemCarryMath.throw_velocity(Vector3.ZERO, 1.0, 8.0) == Vector3.ZERO, "still: no throw")
	expect(ItemCarryMath.throw_velocity(swing, 0.0, 8.0).is_zero_approx(), "strength 0: no throw")
	var flick := ItemCarryMath.swing_velocity(fwd, Basis(Vector3.UP, deg_to_rad(1500.0) * dt) * fwd, dt)
	expect(absf(ItemCarryMath.throw_velocity(flick, 1.0, 8.0).length() - 8.0) < 1e-4, "a flick is capped")
	expect(ItemCarryMath.throw_velocity(flick, 1.0, INF).length() > 8.0, "negative control: uncapped exceeds")

	var d := 0.0
	for i in 20:
		d = ItemCarryMath.stepped_hold_distance(d, 1)
	expect(is_equal_approx(d, ItemCarryMath.HOLD_FURTHER_MAX), "scrolls out to the maximum")
	for i in 20:
		d = ItemCarryMath.stepped_hold_distance(d, -1)
	expect(d == 0.0, "and back to the hand")
	expect(is_equal_approx(ItemCarryMath.stepped_hold_distance(0.0, 1, 0.5, 3.0), 0.5), "a custom step")
	var near := ItemCarryMath.hold_point(0.0)
	var far := ItemCarryMath.hold_point(2.0)
	expect(near.is_equal_approx(ItemCarryMath.HAND_POSITION) and (far - near).is_equal_approx(Vector3(0, 0, -2)),
		"held straight ahead of the hand")

	var eye := Transform3D(Basis.IDENTITY, Vector3(0, 1.6, 0))
	var wide := ItemCarryMath.clear_of_body(eye * near, eye.origin, Basis.IDENTITY, 0.7)
	expect(absf(-(wide - eye.origin).z - (0.7 + ItemCarryMath.DROP_BODY_CLEARANCE)) < 1e-5
		and is_equal_approx(wide.y, (eye * near).y), "a wide drop is moved straight ahead, clear of the body")
	var old_way := eye * near + (eye * near - eye.origin).normalized() * 1.0
	expect(old_way.y < (eye * near).y - 0.3, "negative control: along the eye-hand line it sinks")
	var far_drop := ItemCarryMath.clear_of_body(eye * far, eye.origin, Basis.IDENTITY, 0.1)
	expect(far_drop.is_equal_approx(eye * far), "a far drop isn't moved")

	expect(ItemCarryMath.is_tap(80, 0.0) and ItemCarryMath.is_tap(200, 0.02), "short presses are taps")
	expect(not ItemCarryMath.is_tap(600, 0.0), "negative control: a long press isn't a tap")
	expect(not ItemCarryMath.is_tap(80, 0.3), "negative control: a turned press isn't a tap")

	print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
	quit(1 if bad > 0 else 0)
