## The goods one place holds: a stop or interchange, an industry, a vehicle, the player's bag. Keeps
## the stock and its capacity; two helpers keep what is known about it besides:
## - passengers: where the passengers in it are going (PassengerGroups);
## - deliveries: cargo delivered here and, for carriers, where cargo was loaded (DeliveryLedger).
## change_stack() is the one way stock changes and keeps all three in step. Moves between inventories
## go through InventoryTransferService. Split into these parts on 2026-12-01 (inventory cleanup).
@icon("res://assets/icons/inventory/goods_inventory.svg")
class_name GoodsInventory extends Resource

signal goods_change()

@export var storage: BaseGoodsStorage

## How much the inventory holds at most, in units; the one capacity value (scenes author it). Until
## 2026-12-01 BaseGoodsStorage.max_storage kept a copy that nothing read.
@export var amount_max: float
## How much it holds now: read straight from the storage, never stored twice (until 2026-12-01 a copy
## refreshed on every change).
var amount_used: float:
	get: return storage.current_storage if storage != null else 0.0
## Where the passengers in the stock are going.
@export var passengers: PassengerGroups
## Cargo delivered here and, for carriers, where their cargo was loaded.
@export_storage var deliveries: DeliveryLedger

func _init() -> void:
	self.resource_local_to_scene = true
	# create BaseStorage child if not already done
	if !self.storage:
		self.storage = BaseGoodsStorage.new()
	if passengers == null:
		passengers = PassengerGroups.new()
	if deliveries == null:
		deliveries = DeliveryLedger.new()

#region Add Or Remove
## Add `amount` of `key` as stock without a destination (cargo, or passengers not yet bound for
## anywhere). False when the amount isn't positive or the good is unknown; nothing changes then.
## Passengers going somewhere, and moves between inventories, use change_stack() and the
## InventoryTransferService. Until 2026-12-01 this took a GoodsAmount (add_goods_amount()).
func add(key: StringName, amount: float) -> bool:
	return amount > 0.0 and change_stack(key, -1, amount)

## Remove `amount` of `key` from the stock without a destination; passengers bound for somewhere
## can't be taken this way. False (nothing changes) when there isn't that much.
func remove(key: StringName, amount: float) -> bool:
	return amount > 0.0 and change_stack(key, -1, -amount)
#endregion

#region Getters
func get_amount(res_type_key: String) -> float:
	return self.storage.get_amount(res_type_key)

func has_any(res_type_key: String) -> bool:
	return self.storage.has_any(res_type_key)
#endregion

## Select a passenger batch without merging people with different destinations.
## `destination` -1 means the stock without a destination: everything minus the passenger groups.
func stack_amount(key: StringName, destination: int = -1) -> float:
	if destination >= 0:
		return passengers.amount(key, destination)
	return maxf(0, storage.get_amount(key) - passengers.assigned_total(key))

## Low-level stack mutation. TransferService validates both ends before calling it.
## notify=false lets a transaction update both inventories before notifying observers.
func change_stack(key: StringName, destination: int, delta: float, notify: bool = true) -> bool:
	var good: BaseGoodsType = GameTypes.resource_types.get(key)
	if good == null or not is_finite(delta) or destination < -1:
		return false
	if good.is_passenger() and not is_equal_approx(delta, roundf(delta)):
		return false
	if not good.is_passenger() and destination != -1:
		return false
	if delta < 0 and stack_amount(key, destination) < -delta:
		return false
	if good.is_passenger() and destination >= 0:
		passengers.change(key, destination, delta)
	if delta < 0.0:
		deliveries.on_removed(key, -delta)
	storage.change_amount(key, delta)
	if notify:
		goods_change.emit()
	return true

## Generate passenger/cargo rows without changing existing aggregate consumers.
func stacks(of_passengers: bool) -> Array[InventoryStack]:
	var result: Array[InventoryStack] = []
	for key: String in storage.get_res_key_list():
		var good: BaseGoodsType = GameTypes.resource_types.get(key)
		if good == null or good.is_passenger() != of_passengers:
			continue
		if of_passengers:
			var groups: Dictionary = passengers.destinations(key)
			for destination: int in groups:
				if float(groups[destination]) > 0:
					result.append(InventoryStack.new(key, groups[destination], destination))
		var unassigned: float = stack_amount(key)
		if unassigned > 0:
			result.append(InventoryStack.new(key, unassigned))
	result.sort_custom(func(a: InventoryStack, b: InventoryStack):
		# Sort the resource names, rather than StringName's interned identifiers.
		return str(a.good_key) < str(b.good_key) if a.good_key != b.good_key else a.destination_interchange < b.destination_interchange)
	return result

## Joining trains folds the retiring inventory into the surviving one. Keep
## destination and delivery metadata, including legacy passenger groups.
func absorb_stock(source: GoodsInventory) -> void:
	for key: String in source.storage.get_res_key_list():
		var amount: float = source.storage.get_amount(key)
		if amount > 0.0:
			storage.change_amount(key, amount)
	passengers.merge(source.passengers)
	deliveries.merge(source.deliveries)
	goods_change.emit()
