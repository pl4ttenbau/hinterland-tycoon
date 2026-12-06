## A game entity with goods: stops, industries, trains, the player. Decides which stock it gives
## access to (get_inventory()), the one place for it: its shared stock when it is an access point for
## another entity's (get_shared_inventory(), e.g. a stop of an interchange), else the own stock of its
## InventoryContainer. The container asks here too, so both always agree.
@tool
class_name InventoryEntity3D extends GameEntity3D

## The stock this entity gives access to: the shared one if any, else its component's own; null
## without a component. Cheap to call: the component is a direct child. Until 2026-12-01 it was cached
## (cached_inventory) and announced (inventory_connected), which nothing used.
func get_inventory() -> GoodsInventory:
	var shared_inventory: GoodsInventory = get_shared_inventory()
	if shared_inventory != null:
		return shared_inventory
	var component: InventoryContainer = InventoryContainer.find_on(self)
	return component.own_inventory() if component != null else null

## Override when this view is an access point for another entity's inventory.
func get_shared_inventory() -> GoodsInventory:
	return null

## Make the component's own stock as the entity enters play, as before (subclasses call super._ready()).
func _ready() -> void:
	if not Engine.is_editor_hint():
		get_inventory()
