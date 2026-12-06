extends Node3D
## Item Kit's demo: a floor, a wall, three items and a player with an
## ItemCarrier. E picks up (loose items) and drops, a click drops, holding the
## left button throws, F shows where it would be placed (R turns, G snaps to a
## grid, the wheel moves it, left click places). With an empty hand, F is
## removal mode: hold the left button on a placed item to take it off.
##
## With Impossible Portals in the project (addons/impossible_portals,
## Godot 4.8+), it also adds a pair of portals; items fall and fly through
## them, and you can pick up, drop and place through them.

const ITEMS: Array[ItemDefinition] = [
	preload("res://addons/item_kit/demo/items/crate.tres"),
	preload("res://addons/item_kit/demo/items/ball.tres"),
	preload("res://addons/item_kit/demo/items/sign.tres"),
]

## The portal pair, when Impossible Portals is there.
var portals: Array[Node3D] = []

@onready var kit: ItemKit = $ItemKit
@onready var player: CharacterBody3D = $Player
@onready var prompt: Label = $HUD/Prompt


func _ready() -> void:
	($Player/ItemCarrier as ItemCarrier).prompt_changed.connect(func(text: String) -> void: prompt.text = text)
	for i in ITEMS.size():
		kit.spawn(ITEMS[i], Transform3D(Basis.IDENTITY, Vector3(-2.0 + i * 2.0, 0.5, -3.0)))
	if ItemPortalsBridge.available():
		_add_portals()


# Two portals facing each other across the floor, a renderer on the camera
# and a Traveler on the player (all by path: this script must also run
# without Impossible Portals).
func _add_portals() -> void:
	var portal_script: Script = load("res://addons/impossible_portals/portal.gd")
	var a: Node3D = portal_script.new()
	a.name = "PortalA"
	a.transform = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-8, 0, 2))
	var b: Node3D = portal_script.new()
	b.name = "PortalB"
	b.transform = Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(8, 0, 2))
	for p in [a, b]:
		p.set(&"size", Vector3(2.5, 2.5, 0.5))
		add_child(p)
		portals.append(p)
	a.set(&"destination", b)
	b.set(&"destination", a)
	var renderer: Node = load("res://addons/impossible_portals/portal_renderer.gd").new()
	player.get_node(^"Camera3D").add_child(renderer)
	var traveler: Node = load("res://addons/impossible_portals/traveler.gd").new()
	traveler.set(&"crossing_point", player.get_node(^"Camera3D"))
	player.add_child(traveler)
