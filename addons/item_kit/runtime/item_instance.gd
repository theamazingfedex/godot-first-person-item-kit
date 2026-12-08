class_name ItemInstance
extends RefCounted
## One item in the game: which kind it is, whether it's lying loose, fixed in
## place, held or attached to another item, in which space, and the nodes
## that make it up now (they're rebuilt whenever its state changes, so keep
## the ItemInstance, not them).
##
## Items placed on fixed items are attached to them: `parent` is what an item
## sits on, `rel` its transform relative to that item, and `children` what
## sits on it. An item with no parent is the root of its group, and owns the
## nodes for the whole group (one body, one visual), so the group always
## moves as one: carried, dropped, thrown or placed. Attached items have no
## nodes of their own.

enum State {
	## A physics body (RigidBody3D) lying, sliding or flying about.
	LOOSE,
	## Fixed in place: placed.
	FIXED,
	## In a carrier's hand: no body, only a visual under the hand.
	HELD,
	## Part of another item's group (see `parent`).
	ATTACHED,
	## Fixed to a moving part of something (a vehicle's door, a cart); the
	## game decides what that means.
	MOUNTED,
}

## Its kind (a copy's definition, when it has values).
var definition: ItemDefinition
var state := State.LOOSE
## The space it's in (LOOSE, FIXED and MOUNTED roots).
var space: ItemSpace
## A root's body (LOOSE, FIXED), else null.
var body: CollisionObject3D
## A root's visual: under its body, under its space's visual parent, or under
## the hand when held.
var visual: Node3D
## Who holds it (HELD): the hand node.
var carrier: Node
## Who owns it while MOUNTED (a root): the placement host given to
## ItemKit.mount() / spawn_mounted() (see ItemKit.add_placement_host()), or
## null. The kit clears it when the item leaves MOUNTED.
var host: Object
## A LOOSE root held still where it was set down (placed loose on a wall or
## a ceiling, see ItemKit.place()): its body is frozen, so it stays put even
## when bumped, but it's still loose, so E picks it up. The kit clears it
## whenever the item leaves LOOSE or is dropped or thrown; it survives
## rebuilds where it is (a member detached, move_to_space()). A game that
## saves items saves it too and restores it with ItemKit.set_pinned().
var pinned := false
## Anything the game wants to keep with the item across rebuilds (a light's
## switch, a fill level...).
var data := {}

## What it's attached to (null for a root), where relative to that item, and
## what's attached to it.
var parent: ItemInstance
var rel := Transform3D.IDENTITY
var children: Array[ItemInstance] = []


func _init(p_definition: ItemDefinition = null) -> void:
	definition = p_definition


## Its id (its definition's).
func id() -> String:
	return definition.id


## Whether its definition has this tag (see ItemDefinition.tags); false
## without a definition.
func has_tag(tag: StringName) -> bool:
	return definition != null and definition.has_tag(tag)
