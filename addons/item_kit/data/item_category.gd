class_name ItemCategory
extends Resource
## A type of item ("Storage", "Lighting"). Each ItemDefinition has one;
## random ItemSpawners pick among the items of a category, and the F3 spawn
## menu groups items by it. Make new ones the same way as items.

## What the spawn menu calls it.
@export var display_name := ""
## Shown as a tooltip in the spawn menu.
@export_multiline var description := ""
