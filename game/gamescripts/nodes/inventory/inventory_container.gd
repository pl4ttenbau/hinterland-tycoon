## Reusable inventory component. Attach to any entity; no entity inheritance is required.
##
## Which stock it gives access to is the owner's call (get_inventory()): an InventoryEntity3D that is
## an access point for another entity's stock (a stop of an interchange, an industry linked to one)
## answers with that; anything else gets the component's own stock (own_inventory()).
##
## The capacity is applied when it changes (the setters below), never by reading: until 2026-12-01
## every get_inventory() call reapplied capacity_override, and Train3D called it just for that.
@icon("res://assets/icons/inventory/inventory_container.svg")
class_name InventoryContainer extends Node

## Godot group every inventory component is in while in the tree: the inventory access points of the
## world. InventorySelectionService finds what is near the player through it, without knowing which
## kinds of entities have goods. An owner can describe itself for that with inventory_label() and
## inventory_access_point() (see InventoryEndpoint.from_node()).
const GROUP := &"INVENTORY_ACCESS"

## The component's own stock; made on first use when a scene doesn't give one.
@export var inventory: GoodsInventory:
	set(value):
		inventory = value
		_apply_capacity()
## -1 uses the inventory resource's existing capacity. Zero explicitly accepts no stock. Applied to
## the own stock at once when set (vehicles change it with their consist, see Train3D).
@export var capacity_override: float = -1:
	set(value):
		capacity_override = value
		_apply_capacity()
## Empty accepts all categories; vehicles can restrict their supported cargo class.
@export var accepted_categories: Array[BaseGoodsType.ResourceCategory] = []
@export var display_name: String = ""

func _enter_tree() -> void:
	# The node stays in the group after leaving the tree, but SceneTree.get_nodes_in_group() only
	# lists nodes in the tree, so discovery sees inventories that are in the world, nothing else.
	add_to_group(GROUP)
	own_inventory()

## The stock this component gives access to: what its owner says (InventoryEntity3D.get_inventory(),
## which may be a shared stock), else its own.
func get_inventory() -> GoodsInventory:
	var view := get_parent() as InventoryEntity3D
	if view != null:
		var answered: GoodsInventory = view.get_inventory()
		if answered != null:
			return answered
	return own_inventory()

## The component's own stock, ignoring any sharing: made once on first use with the default capacity
## (or capacity_override, applied by the inventory setter).
func own_inventory() -> GoodsInventory:
	if inventory == null:
		var made := GoodsInventory.new()
		made.amount_max = BaseGoodsStorage.DEFAULT_MAX_STORAGE
		inventory = made
	return inventory

func accepts(key: StringName) -> bool:
	var good: BaseGoodsType = GameTypes.resource_types.get(key)
	return good != null and (accepted_categories.is_empty() or good.res_cat in accepted_categories)

## Cargo and passengers each get the full allowance. No key means cargo.
func free_capacity(key: StringName = &"") -> float:
	var data: GoodsInventory = get_inventory()
	var good: BaseGoodsType = GameTypes.resource_types.get(key)
	var of_passengers: bool = good != null and good.is_passenger()
	return maxf(0, data.capacity(of_passengers) - data.used_capacity(of_passengers))

## Discover only a direct component, avoiding accidental access to a child vehicle's stock.
static func find_on(_owner: Node) -> InventoryContainer:
	if not is_instance_valid(_owner):
		return null
	if _owner is InventoryContainer:
		return _owner
	for child: Node in _owner.get_children():
		if child is InventoryContainer:
			return child
	return null

## Put capacity_override on the own stock, if both are there.
func _apply_capacity() -> void:
	if inventory != null and capacity_override >= 0:
		inventory.amount_max = capacity_override
