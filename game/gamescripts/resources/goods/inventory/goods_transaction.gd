## Stock changes that belong together and happen together, or not at all: the two sides of a
## transfer, a recipe's inputs and outputs, a batch of passengers cleared from a stop.
##
## Why: a run of stock changes passes through half-finished states (the ore is gone but the ingots
## aren't in yet; the truck is unloaded but the stop hasn't got the cargo). Two things must not see
## those: listeners, which would redraw a wrong picture, and the stock itself, which must not stay
## half changed when a later step fails. A transaction takes care of both.
##
## How to use it:
##     var transaction := GoodsTransaction.new()
##     transaction.change(truck_stock, &"coal", -1, -4.0)    # take 4 coal out of the truck
##     transaction.change(stop_stock, &"coal", -1, 4.0)      # put them into the stop
##     if not transaction.transact():
##         return "..."    # nothing changed; failed_at says which change refused
##
## What transact() does, step by step:
## 1. Holds every inventory involved (GoodsInventory.hold_changes()): from now on their changes are
##    real at once (anyone reading sees them) but aren't announced with goods_change yet.
## 2. Notes what it may have to put back: the owners of the goods it touches (GoodsOwners),
##    which a removal shrinks and a mere re-adding wouldn't restore.
## 3. Applies the changes in the order they were added (GoodsInventory.change_stack(), which checks
##    each one: enough stock, a valid destination, whole passengers).
## 4. If a change refuses: undoes the ones already applied, newest first, restores the noted
##    owners, and releases the holds without announcing anything. The stock is exactly as before;
##    failed_at is the index of the refusing change. transact() returns false.
## 5. If all went through: runs `after` (optional) while still held, for work that belongs to the
##    same moment, such as delivery bookkeeping, payment or a mine's reserves, so listeners see that
##    too. Then releases the holds: each inventory that changed announces once. Returns true.
##
## A transaction is used once: transact() runs it, a second call does nothing and returns false.
## Introduced 2026-12-01 (inventory signals step 1); until then callers passed notify = false to
## each change and fired goods_change, and rolled back, by hand at every exit.
@icon("res://assets/icons/inventory/goods_transaction.svg")
class_name GoodsTransaction extends RefCounted

## One stock change of the transaction: `delta` of good `key` with passenger destination
## `destination` (-1 for none) in `inventory`, as GoodsInventory.change_stack() takes it.
## `owner` and `paid`: whose goods they are.
class Change extends RefCounted:
	var inventory: GoodsInventory
	var key: StringName
	var destination: int
	var delta: float
	var owner: OwnerData
	var paid: float

	func _init(target: GoodsInventory, good: StringName, to: int, amount: float, whose: OwnerData, price: float) -> void:
		inventory = target
		key = good
		destination = to
		delta = amount
		owner = whose
		paid = price

## The changes in the order they will be applied.
var changes: Array[Change] = []
## After a failed transact(): the index in `changes` of the change that refused; -1 otherwise.
var failed_at: int = -1
## transact() has run (successfully or not); a transaction runs once.
var _done: bool = false


## Add a change: `delta` (negative to take out) of good `key` with passenger destination
## `destination` (-1: none) in `inventory`. `owner` and `paid`: whose goods they are, see change_stack(). Nothing happens until transact(). Returns this
## transaction, so changes can be chained.
func change(inventory: GoodsInventory, key: StringName, destination: int, delta: float,
		owner: OwnerData = null, paid: float = 0.0) -> GoodsTransaction:
	changes.append(Change.new(inventory, key, destination, delta, owner, paid))
	return self


## Apply all changes together, or none (see the class description for the steps). `after` runs once
## all changes went through, before anything is announced. True when the changes were made.
func transact(after: Callable = Callable()) -> bool:
	if _done:
		return false
	_done = true
	var inventories: Array[GoodsInventory] = _inventories()
	for inventory: GoodsInventory in inventories:
		inventory.hold_changes()
	var marks: Array[Dictionary] = _owners_before()
	var applied: int = 0
	while applied < changes.size():
		var step: Change = changes[applied]
		if not step.inventory.change_stack(step.key, step.destination, step.delta, step.owner, step.paid):
			break
		applied += 1
	if applied < changes.size():
		failed_at = applied
		_undo(applied, marks)
		for inventory: GoodsInventory in inventories:
			# The stock is as it was: nothing to announce.
			inventory.release_changes(false)
		return false
	if after.is_valid():
		after.call()
	for inventory: GoodsInventory in inventories:
		inventory.release_changes()
	return true


## Every inventory the changes touch, each once.
func _inventories() -> Array[GoodsInventory]:
	var found: Array[GoodsInventory] = []
	for step: Change in changes:
		if step.inventory != null and not found.has(step.inventory):
			found.append(step.inventory)
	return found


## The owners of every (inventory, good) the changes touch, before anything happens:
## [{inventory, key, owners}], for _undo() to put back.
func _owners_before() -> Array[Dictionary]:
	var marks: Array[Dictionary] = []
	for step: Change in changes:
		var known: bool = marks.any(func(mark: Dictionary) -> bool: return mark.inventory == step.inventory and mark.key == step.key)
		if step.inventory != null and not known:
			marks.append({"inventory": step.inventory, "key": step.key, "owners": step.inventory.owners.copy_of(step.key)})
	return marks


## Take back the first `applied` changes, newest first, and restore the owners.
func _undo(applied: int, marks: Array[Dictionary]) -> void:
	for index: int in range(applied - 1, -1, -1):
		var step: Change = changes[index]
		step.inventory.change_stack(step.key, step.destination, -step.delta)
	for mark: Dictionary in marks:
		(mark.inventory as GoodsInventory).owners.restore(mark.key, mark.owners)
