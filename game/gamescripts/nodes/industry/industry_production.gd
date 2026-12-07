@icon("res://assets/icons/icon_gears_white.png")
class_name IndustryProduction extends Node

enum BatchResult { COMPLETED, MISSING_INPUTS, STORAGE_FULL, UNAVAILABLE, INVALID_RECIPE, DEPOSIT_EXHAUSTED }

const CAPACITY_EPSILON: float = 0.00001
const WEALTH_PER_CONSUMED_UNIT: float = 0.1

@export var industry3d: Industry3D

func _ready() -> void:
	if industry3d == null:
		industry3d = get_parent() as Industry3D
	var production_timer := IndustryProductionTimer.new()
	production_timer.timeout.connect(run_cycle)
	add_child(production_timer)

## Resolve stock at the start of each cycle so station links are picked up even
## when the industry entered the scene before the map connected its stops.
func run_cycle() -> BatchResult:
	if not is_instance_valid(industry3d) or industry3d.industry == null:
		return BatchResult.UNAVAILABLE
	var industry: IndustryData = industry3d.industry
	var inventory: GoodsInventory = industry3d.get_inventory()
	if industry.mine_reserves.is_empty():
		return run_batch(industry.ind_type, inventory, [], 1.0, industry.closest_town, industry3d)
	var manager: ProspectingManager = Managers.prospecting
	if not is_instance_valid(manager):
		return BatchResult.UNAVAILABLE
	return run_batch(industry.ind_type, inventory, industry.mine_reserves, manager.depletion_factor, null, industry3d)

## A batch succeeds as a whole. Inputs free space for this batch's outputs, and
## a recipe with only inputs is a consumer that simply removes those goods.
## `site` is the industry, named with the payment for delivered cargo so it can be shown there.
static func run_batch(recipe: IndustryType, inventory: GoodsInventory,
		reserves: Array[MineralReserve] = [], depletion_factor: float = 1.0,
		closest_town: TownData = null, site: Node3D = null) -> BatchResult:
	if recipe == null or inventory == null or inventory.storage == null:
		return BatchResult.UNAVAILABLE

	var inputs: Dictionary[StringName, float] = {}
	var outputs: Dictionary[StringName, float] = {}
	if not _collect_amounts(recipe.requires, inputs) or not _collect_amounts(recipe.produces, outputs):
		return BatchResult.INVALID_RECIPE
	if inputs.is_empty() and outputs.is_empty():
		return BatchResult.INVALID_RECIPE

	var available: float = 0.0
	var reserve_cost: float = 0.0
	if not reserves.is_empty():
		if not inputs.is_empty() or outputs.size() != 1 or not is_finite(depletion_factor) or depletion_factor <= 0.0:
			return BatchResult.INVALID_RECIPE
		available = MineralReserve.total(reserves)
		if available <= 0.0:
			return BatchResult.DEPOSIT_EXHAUSTED
		# Let the final batch ship the fraction that remains in the deposit.
		var resource: StringName = outputs.keys()[0]
		reserve_cost = minf(outputs[resource] * depletion_factor, available)
		outputs[resource] = reserve_cost / depletion_factor

	for key: StringName in inputs:
		# Tagged passenger groups belong to trips. Industry recipes use unassigned stock.
		if inventory.stack_amount(key) < inputs[key]:
			return BatchResult.MISSING_INPUTS

	if not is_finite(inventory.amount_max):
		return BatchResult.INVALID_RECIPE
	for of_passengers: bool in [false, true]:
		var change_in_used_space: float = _category_amount(outputs, of_passengers) - _category_amount(inputs, of_passengers)
		var final_used_space: float = inventory.used_capacity(of_passengers) + change_in_used_space
		if not is_finite(final_used_space):
			return BatchResult.INVALID_RECIPE
		# Previously overfilled inventories can still run batches that drain that allowance.
		if change_in_used_space > 0.0 and (inventory.amount_max <= 0.0 \
				or final_used_space > inventory.amount_max + CAPACITY_EPSILON):
			return BatchResult.STORAGE_FULL

	# Delivered inputs are paid for; read before the batch, whose removals shrink the marks.
	var delivered: float = 0.0
	for key: StringName in inputs:
		delivered += minf(inputs[key], inventory.deliveries.delivered_amount(key))
	# Inputs out, outputs in, as one transaction. Removals come first, so a recipe that uses and makes
	# the same good settles the delivered input before the new stock arrives.
	var transaction := GoodsTransaction.new()
	for key: StringName in inputs:
		transaction.change(inventory, key, -1, -inputs[key])
	for key: StringName in outputs:
		transaction.change(inventory, key, -1, outputs[key])
	# Runs inside the transaction, so listeners see the batch fully committed: stock, a mine's
	# reserves (a following batch sees the updated cells), the payment and the town's wealth.
	var commit := func() -> void:
		if reserve_cost > 0.0:
			MineralReserve.draw_down(reserves, reserve_cost, available)
		var company := CompanyData.current()
		if company != null:
			company.record_delivery(delivered, 0, 0.0, site)
		# A good reaches the end of its chain when the recipe consumes it without producing anything.
		if closest_town != null and outputs.is_empty():
			closest_town.wealth += _total_amount(inputs) * WEALTH_PER_CONSUMED_UNIT
	if not transaction.transact(commit):
		# Can't happen after the stock and capacity checks above; nothing changed if it does.
		return BatchResult.INVALID_RECIPE
	return BatchResult.COMPLETED

## Combine repeated lines before checking stock or capacity.
static func _collect_amounts(rows: Array[TransformedGood], amounts: Dictionary[StringName, float]) -> bool:
	for row: TransformedGood in rows:
		if row == null or not is_finite(row.res_modifier) or row.res_modifier <= 0.0:
			return false
		var key := StringName(row.res_key)
		var good: BaseGoodsType = GameTypes.resource_types.get(key)
		if good == null or (good.is_passenger() and row.res_modifier != floorf(row.res_modifier)):
			return false
		var total: float = amounts.get(key, 0.0) + row.res_modifier
		if not is_finite(total):
			return false
		amounts[key] = total
	return true

static func _total_amount(amounts: Dictionary[StringName, float]) -> float:
	var total: float = 0.0
	for amount: float in amounts.values():
		total += amount
	return total

## Production shares the same independent passenger/cargo allowances as transfers and spawning.
static func _category_amount(amounts: Dictionary[StringName, float], of_passengers: bool) -> float:
	var total: float = 0.0
	for key: StringName in amounts:
		var good: BaseGoodsType = GameTypes.resource_types.get(key)
		if good != null and good.is_passenger() == of_passengers:
			total += amounts[key]
	return total
