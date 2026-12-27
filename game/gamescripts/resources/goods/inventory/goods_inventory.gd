## The goods one place holds: a stop or interchange, an industry, a vehicle, the player's bag. Keeps
## the stock and its capacity; three helpers keep what is known about it besides:
## - passengers: where the passengers in it are going (PassengerGroups);
## - owners: whose the cargo in it is (GoodsOwners);
## - origins: for carriers, where their load comes from (CargoOrigins).
## change_stack() is the one way stock changes and keeps passengers and owners in step. Moves between inventories
## go through InventoryTransferService. Split into these parts on 2026-12-01 (inventory cleanup).
@icon("res://assets/icons/inventory/goods_inventory.svg")
class_name GoodsInventory extends Resource

## The stock changed. Fired once per change made on its own, or once per GoodsTransaction that changed
## this inventory (after all its changes), so listeners only ever see a finished state: a transfer's
## both sides done, a recipe's inputs and outputs both in, never the half-way picture in between.
signal goods_change()
## One stock row changed by `delta`: good `key` with passenger destination `destination` (-1: none).
## For listeners that update just that row instead of redrawing everything. Fired with the same
## timing as goods_change, just before it: at once for a change on its own, or at the end of a
## GoodsTransaction, one per row with the row's net change (rows that net to zero, such as a
## rolled-back move, aren't announced). absorb_stock() announces every row it brings in.
signal stock_changed(key: StringName, destination: int, delta: float)

@export var storage: GoodsStorage

## Separate allowances: up to amount_max passengers AND amount_max units of cargo.
## The one capacity value is authored by scenes. Until
## 2026-12-01 GoodsStorage.max_storage kept a copy that nothing read.
@export var amount_max: float
## Room on top of amount_max, for passengers and cargo separately: the buildings of a station (InterchangeData).
var extra_passengers: float = 0.0
var extra_cargo: float = 0.0
## At most this many of amount_max for passengers: a bus stop has less room for people than for cargo.
var passenger_limit: float = INF
## Room of its own for each of these goods, when a station shares its room equally (InterchangeData.shares_room()).
## Empty: all cargo takes from the same room.
var shares: Dictionary[StringName, float] = {}
## How much it holds now: read straight from the storage, never stored twice (until 2026-12-01 a copy
## refreshed on every change).
var amount_used: float:
	get: return storage.current_storage if storage != null else 0.0
## The whole room in one allowance: always ask this rather than amount_max.
func capacity(of_passengers: bool = false) -> float:
	return minf(amount_max, passenger_limit) + extra_passengers if of_passengers else amount_max + extra_cargo
## How much more of `key` may come in; no key means cargo in general. A good with a share only looks at that, even when
## the storage as a whole is full: one good that took all the room must not keep the others out. So a storage can hold
## more than its capacity for a while.
func room_for(key: StringName = &"") -> float:
	if shares.has(key):
		return maxf(0.0, shares[key] - storage.get_amount(key))
	var good: GoodsType = GameTypes.resource_types.get(key)
	var of_passengers: bool = good != null and good.is_passenger()
	return maxf(0.0, capacity(of_passengers) - used_capacity(of_passengers))
## Used space in one allowance; amount_used remains the aggregate for stock accounting.
func used_capacity(of_passengers: bool = false) -> float:
	if storage == null:
		return 0.0
	return storage.total_passengers if of_passengers else storage.total_cargo

## Where the passengers in the stock are going.
@export var passengers: PassengerGroups
## Whose the cargo in the stock is.
@export_storage var owners: GoodsOwners
## Where a carrier's cargo was loaded and its passengers boarded. Runtime only.
var origins := CargoOrigins.new()

## How many hold_changes() are open; goods_change waits while above 0.
var _holds: int = 0
## Something changed while held, so release_changes() has to announce it.
var _changed_while_held: bool = false
## Net change per row while held: "key|destination" → [key, destination, delta], in first-change order.
var _held_rows: Dictionary = {}

func _init() -> void:
	self.resource_local_to_scene = true
	# create BaseStorage child if not already done
	if !self.storage:
		self.storage = GoodsStorage.new()
	if passengers == null:
		passengers = PassengerGroups.new()
	if owners == null:
		owners = GoodsOwners.new()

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

#endregion

## Select a passenger batch without merging people with different destinations.
## `destination` -1 means the stock without a destination: everything minus the passenger groups.
func stack_amount(key: StringName, destination: int = -1) -> float:
	if destination >= 0:
		return passengers.amount(key, destination)
	return maxf(0, storage.get_amount(key) - passengers.assigned_total(key))

## How much of `key` belongs to nobody in particular, which means to those who make it here (GoodsOwners).
func unowned_amount(key: StringName) -> float:
	return maxf(0.0, stack_amount(key) - owners.total(key))

## How much of `key` is there for `owner`, an industry: everything but what other industries have bought.
func amount_for(key: StringName, owner: OwnerData) -> float:
	return maxf(0.0, stack_amount(key) - owners.bought_by_others(key, owner))

## Low-level stack mutation: the one way stock changes, keeping passenger groups and owners in
## step. `owner` says whose goods come or go: what comes in is theirs for `paid` DM, and only theirs is
## taken out. Without an owner, what comes in is the makers', and what goes out is taken from theirs first. False (and nothing changed) when it can't be done: not enough stock in that group, a cargo
## good with a destination, a fraction of a passenger. Announces the change with goods_change at once,
## unless changes are held (a GoodsTransaction is running), then later, once.
## Changes that belong together go through a GoodsTransaction rather than several calls of this.
func change_stack(key: StringName, destination: int, delta: float, owner: OwnerData = null, paid: float = 0.0) -> bool:
	var good: GoodsType = GameTypes.resource_types.get(key)
	if good == null or not is_finite(delta) or destination < -1:
		return false
	if good.is_passenger() and not is_equal_approx(delta, roundf(delta)):
		return false
	if not good.is_passenger() and destination != -1:
		return false
	if delta < 0.0:
		# A load can be taken in several parts, one per owner; their sum may be off by a rounding error.
		var there: float = stack_amount(key, destination)
		if there < -delta - GoodsOwners.NOTHING:
			return false
		if owner != null and owners.amount_of(key, owner) < -delta - GoodsOwners.NOTHING:
			return false
		delta = maxf(delta, -there)
	if good.is_passenger() and destination >= 0:
		passengers.change(key, destination, delta)
	if delta > 0.0:
		owners.add(key, delta, owner, paid)
	elif owner != null:
		owners.take(key, -delta, owner)
	else:
		owners.take_any(key, -delta, unowned_amount(key))
	storage.change_amount(key, delta)
	_announce(key, destination, delta)
	return true

#region Holding changes
## The machinery under GoodsTransaction; use a transaction rather than these directly.
##
## What holding means: while held, every change still happens at once (whoever reads the stock sees
## the new amounts), only the announcement (goods_change) waits. On release, the inventory announces
## once if anything changed in the meantime: one redraw for a whole transaction instead of one per
## change, and never a half-finished state.
##
## Holds nest like brackets: hold, hold, release, release. Only the outermost release announces, so a
## transaction running inside another one (or inside code that holds) can't announce too early. It is
## a counter, not an on/off switch.
##
## Until 2026-12-01 callers passed notify = false to each change_stack() and fired goods_change by
## hand at every exit of their code, error paths included.

## Start holding announcements (or hold once more inside an open hold).
func hold_changes() -> void:
	_holds += 1

## End one hold. When it was the last open one: announce once if something changed while held, and
## nothing when nothing changed. `announce` false drops the announcement, for a transaction that
## failed and put everything back, so the stock is as before and there is nothing to report.
## An extra release (without a hold) does nothing.
func release_changes(announce: bool = true) -> void:
	_holds = maxi(0, _holds - 1)
	if _holds > 0:
		return
	var changed: bool = _changed_while_held
	var rows: Array = _held_rows.values()
	_changed_while_held = false
	_held_rows = {}
	if not changed or not announce:
		return
	for row: Array in rows:
		if not is_zero_approx(row[2]):
			stock_changed.emit(row[0], row[1], row[2])
	goods_change.emit()

## A change of `delta` to row (`key`, `destination`) happened: announce it now (stock_changed, then
## goods_change), or add it to the row's net change for the last release while held.
func _announce(key: StringName, destination: int, delta: float) -> void:
	if _holds > 0:
		_changed_while_held = true
		var row_key: String = "%s|%d" % [key, destination]
		var row: Array = _held_rows.get(row_key, [key, destination, 0.0])
		row[2] = float(row[2]) + delta
		_held_rows[row_key] = row
	else:
		stock_changed.emit(key, destination, delta)
		goods_change.emit()
#endregion

## Generate passenger/cargo rows without changing existing aggregate consumers.
func stacks(of_passengers: bool) -> Array[InventoryStack]:
	var result: Array[InventoryStack] = []
	for key: String in storage.get_res_key_list():
		var good: GoodsType = GameTypes.resource_types.get(key)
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
## destinations, owners and origins.
func absorb_stock(source: GoodsInventory) -> void:
	# Joined as one held run: every row brought in is announced, then goods_change once.
	hold_changes()
	for key: String in source.storage.get_res_key_list():
		var amount: float = source.storage.get_amount(key)
		if amount <= 0.0:
			continue
		storage.change_amount(key, amount)
		var unassigned: float = amount
		var groups: Dictionary = source.passengers.destinations(key)
		for destination: int in groups:
			_announce(key, destination, float(groups[destination]))
			unassigned -= float(groups[destination])
		if unassigned > 0.0:
			_announce(key, -1, unassigned)
	passengers.merge(source.passengers)
	owners.merge(source.owners)
	origins.merge(source.origins)
	release_changes()
