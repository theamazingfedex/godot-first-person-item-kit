extends SceneTree
## ItemKit.mount() / spawn_mounted() and the MOUNTED state, with an
## ItemCarrier on a plain player:
## - mounting a loose item keeps it in kit.items (and items_in() its space),
##   frees the kit's body and visual and leaves no kit-built node anywhere in
##   the tree; item_mounted fires once;
## - carrier.take() brings a mounted item back into the hand;
## - mounting it from the hand (in placement mode, ghost showing) makes the
##   carrier let go: held null, placement off, ghost gone, hand empty;
## - spawn_mounted() makes an item straight into MOUNTED in a given space,
##   with values, with no nodes; item_spawned and item_mounted fire; take()
##   works on it too;
## - mounting an attached item detaches it and rebuilds the base; mounting a
##   group root keeps its members ATTACHED, in the mount's space.
## Negative controls: a loose item does have kit-built nodes (the count can
## fail); before mount() no item_mounted fires; spawn_mounted() of an unknown
## kind returns null, adds nothing and fires nothing.
##   godot --headless --path <clean project> --script res://addons/item_kit/tests/mount_check.gd

const State = ItemInstance.State

var bad := 0
var _frame := 0
var _kit: ItemKit
var _carrier: ItemCarrier
var _camera: Camera3D
var _crate: ItemDefinition
var _item: ItemInstance
var _spawned := []
var _mounted := []
var _base: ItemInstance
var _top: ItemInstance
var _old_body: Node
var _old_visual: Node
var _other_space: ItemSpace


func expect(ok: bool, what: String) -> void:
	if not ok:
		bad += 1
		print("FAIL ", what)


func _physics_process(_delta: float) -> bool:
	_frame += 1
	if _frame == 1:
		_setup()
	elif _frame == 3:
		_kit = _carrier.kit
		expect(_kit != null and _kit.is_inside_tree(), "an ItemKit was made")
		_kit.item_spawned.connect(func(i: ItemInstance) -> void: _spawned.append(i))
		_kit.item_mounted.connect(func(i: ItemInstance) -> void: _mounted.append(i))
		_item = _kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(0, 0.5, -2)))
	elif _frame == 5:
		# Negative controls: a loose item has nodes, and nothing was mounted yet.
		expect(_kit_nodes(_item) > 0, "negative control: a loose item has kit-built nodes")
		expect(_mounted.is_empty(), "negative control: no item_mounted before mount()")
		_old_body = _item.body
		_old_visual = _item.visual
		_kit.mount(_item)
		expect(_item.state == State.MOUNTED and _item.space == _kit.root_space, "mount(): MOUNTED in the root space")
		expect(_item in _kit.items and _item in _kit.items_in(_kit.root_space), "a mounted item stays in items")
		expect(_item.body == null and _item.visual == null and _item.carrier == null, "no body, visual or carrier")
		expect(_mounted == [_item], "item_mounted fired once")
	elif _frame == 7:
		expect(not is_instance_valid(_old_body) and not is_instance_valid(_old_visual), "the old nodes are freed")
		expect(_kit_nodes(_item) == 0, "no kit-built nodes for a mounted item")
		_carrier.take(_item)
		expect(_item.state == State.HELD and _carrier.held == _item, "take() brings it back from MOUNTED")
		expect(is_instance_valid(_item.visual) and _item.visual.get_parent() == _carrier.hand, "drawn in the hand")
		_look(-40.0)
		_carrier.set_placing(true)
	elif _frame == 10:
		expect(_kit.ghost() != null, "placement mode shows a ghost")
		_kit.mount(_item)
		expect(_carrier.held == null and not _carrier.placing, "the carrier lets go of a mounted item")
		expect(_kit.ghost() == null, "the ghost goes")
		expect(_item.state == State.MOUNTED and _item in _kit.items, "mounted from the hand")
		expect(_mounted.size() == 2, "item_mounted fired again")
	elif _frame == 12:
		expect(_carrier.hand.get_child_count() == 0, "the hand is empty")
		expect(_kit_nodes(_item) == 0, "no kit-built nodes after mounting from the hand")
		_carrier.take(_item)
		expect(_carrier.held == _item and _item.visual.get_parent() == _carrier.hand, "taken back again")
		_carrier.release()
		# spawn_mounted
		_spawned.clear()
		_mounted.clear()
		var count := _kit.items.size()
		expect(_kit.spawn_mounted(&"no_such_item") == null, "negative control: unknown kind is null")
		expect(_kit.items.size() == count and _spawned.is_empty() and _mounted.is_empty(),
			"negative control: unknown kind adds and fires nothing")
		_other_space = ItemSpace.new(&"cart", _kit)
		var m := _kit.spawn_mounted(_crate, _other_space, {note = 3})
		expect(m != null and m.state == State.MOUNTED and m.space == _other_space, "spawn_mounted(): MOUNTED there")
		expect(m in _kit.items and m.body == null and m.visual == null, "in items, no nodes")
		expect(_spawned == [m] and _mounted == [m], "item_spawned and item_mounted fire")
		expect(m != null and m.definition.values.get("note") == 3 and m.id() == "crate", "with its values")
		_item = m
	elif _frame == 14:
		expect(_kit_nodes(_item) == 0, "no kit-built nodes for spawn_mounted()")
		_carrier.take(_item)
		expect(_item.state == State.HELD and _carrier.held == _item, "take() works on a spawned mounted item")
		_carrier.release()
		# Groups: an attached item, then a group root.
		_base = _kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(3, 0, 0)), null, true)
		_top = _kit.spawn(_crate, Transform3D(Basis.IDENTITY, Vector3(3, 0.5, 0)))
		_kit.attach(_top, _base, Transform3D(Basis.IDENTITY, Vector3(3, 0.5, 0)))
		expect(_top.state == State.ATTACHED and _top.parent == _base, "attached")
		_kit.mount(_top)
		expect(_top.state == State.MOUNTED and _top.parent == null and _top not in _base.children,
			"mounting an attached item detaches it")
		expect(_base.state == State.FIXED and is_instance_valid(_base.body), "its base is rebuilt")
		_kit.attach(_top, _base, Transform3D(Basis.IDENTITY, Vector3(3, 0.5, 0)))
		_kit.mount(_base, _other_space)
		expect(_base.state == State.MOUNTED and _top.state == State.ATTACHED and _top.space == _other_space,
			"a mounted group keeps its members attached, in its space")
	elif _frame == 16:
		expect(_kit_nodes(_base) == 0 and _kit_nodes(_top) == 0, "no kit-built nodes for a mounted group")
		ItemVisualsDefault.clear_cache()
		print("RESULT: ", "PASS" if bad == 0 else "FAIL (%d problems)" % bad)
		for n in root.get_children():
			n.queue_free()
		quit(1 if bad > 0 else 0)
		return true
	return false


# Nodes anywhere in the tree the kit made for `item`: bodies and shapes
# tagged with it, visuals naming it as their member.
func _kit_nodes(item: ItemInstance) -> int:
	var n := 0
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if not node.is_queued_for_deletion() and (
				(node.has_meta(ItemKit.ITEM_META) and node.get_meta(ItemKit.ITEM_META) == item)
				or (node.has_meta(&"member") and node.get_meta(&"member") == item)):
			n += 1
		stack.append_array(node.get_children())
	return n


func _setup() -> void:
	var ground := StaticBody3D.new()
	var gs := CollisionShape3D.new()
	var gb := BoxShape3D.new()
	gb.size = Vector3(50, 1, 50)
	gs.shape = gb
	ground.add_child(gs)
	ground.position.y = -0.5
	root.add_child(ground)
	var player := CharacterBody3D.new()
	var ps := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	ps.shape = cap
	ps.position.y = 0.9
	player.add_child(ps)
	_camera = Camera3D.new()
	_camera.position.y = 1.6
	player.add_child(_camera)
	_carrier = ItemCarrier.new()
	_carrier.eye = _camera
	player.add_child(_carrier)
	root.add_child(player)
	_crate = ItemDefinition.new()
	_crate.display_name = "crate"
	_crate.id_override = &"crate"
	_crate.mass = 5.0
	_crate.traits.append(_NoteTrait.new())
	var model := Node3D.new()
	var body := StaticBody3D.new()
	model.add_child(body)
	body.owner = model
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.5, 0.5, 0.5)
	shape.shape = box
	shape.position.y = 0.25
	body.add_child(shape)
	shape.owner = model
	var packed := PackedScene.new()
	packed.pack(model)
	model.free()
	_crate.scene = packed


func _look(pitch_degrees: float) -> void:
	_camera.rotation = Vector3(deg_to_rad(pitch_degrees), 0, 0)


# A trait with one value, so the crate has copies (variant() makes one).
class _NoteTrait extends ItemTrait:
	func add_values(values: Dictionary, _rng: RandomNumberGenerator) -> void:
		values.note = 1
