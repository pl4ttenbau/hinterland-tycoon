## One selectable inventory row. Passengers going somewhere have a row per destination, which is
## the number of an interchange, not of a stop; -1 is everything without a destination, so all cargo.
@icon("res://assets/icons/inventory/inventory_stack.svg")
class_name InventoryStack extends RefCounted

var good_key: StringName
var amount: float
var destination_interchange: int = -1

func _init(key: StringName = &"", quantity: float = 0, destination: int = -1) -> void:
	good_key = key
	amount = quantity
	destination_interchange = destination

func identity() -> String:
	return "%s:%d" % [good_key, destination_interchange]
