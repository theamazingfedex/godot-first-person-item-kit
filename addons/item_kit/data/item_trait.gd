class_name ItemTrait
extends Resource
## One thing an item is (food, a drink, fuel, a wheel...) and the settings
## that go with being it. An ItemDefinition lists any number of traits, so
## an item can be several things at once: a can of soup with a FoodTrait
## and a DrinkTrait restores both hunger and thirst.
##
## Some settings differ from one copy of an item to the next (how full a
## jerry can is, how worn a tyre is). Those are a copy's "values": each
## trait gives its defaults, and a range to roll them from when the world
## places many copies (see ItemDefinition.roll_values). The F3 spawn menu
## always makes the defaults.


## Adds this trait's values for one copy of the item to `values`: the
## defaults when `rng` is null, else rolled from the trait's ranges.
func add_values(_values: Dictionary, _rng: RandomNumberGenerator) -> void:
	pass


## The values a player can choose for a new copy (the F3 spawn menu's
## settings for the selected item), each a Dictionary: key (in the values),
## label, min, max, step and suffix (its unit). Empty for none.
func value_fields() -> Array[Dictionary]:
	return []


## A short description of a copy with these values, for the HUD ("" for
## none).
func describe(_values: Dictionary) -> String:
	return ""


## `default` when there's no `rng`, else a number rolled from `bounds`
## (x to y).
static func roll(rng: RandomNumberGenerator, default: float, bounds: Vector2) -> float:
	if rng == null:
		return default
	return rng.randf_range(minf(bounds.x, bounds.y), maxf(bounds.x, bounds.y))
