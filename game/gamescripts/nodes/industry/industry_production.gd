@icon("res://assets/icons/icon_gears_white.png")
class_name IndustryProduction extends Node

enum BatchResult { COMPLETED, MISSING_INPUTS, STORAGE_FULL, UNAVAILABLE, INVALID_RECIPE, DEPOSIT_EXHAUSTED, NO_CUSTOMERS }

const CAPACITY_EPSILON: float = 0.00001
const WEALTH_PER_CONSUMED_UNIT: float = 0.1

@export var industry3d: Industry3D

func _ready() -> void:
	if industry3d == null:
		industry3d = get_parent() as Industry3D
	var production_timer := IndustryProductionTimer.new(seconds_between_batches())
	production_timer.timeout.connect(run_cycle)
	add_child(production_timer)

## The pace of this industry's recipe (IndustryType.batch_seconds).
func seconds_between_batches() -> float:
	var industry: IndustryData = industry3d.industry if industry3d != null else null
	return industry.ind_type.batch_seconds if industry != null and industry.ind_type != null else IndustryType.DEFAULT_BATCH_SECONDS

## Resolve stock at the start of each cycle so station links are picked up even
## when the industry entered the scene before the map connected its stops.
func run_cycle() -> BatchResult:
	if not is_instance_valid(industry3d) or industry3d.industry == null:
		return BatchResult.UNAVAILABLE
	var industry: IndustryData = industry3d.industry
	var inventory: GoodsInventory = industry3d.get_inventory()
	if industry.ind_type != null and inventory != null:
		industry.waiting.update(industry.ind_type, inventory, GoodsWaiting.now_minutes(), industry.as_owner)
	if industry.ind_type != null and industry.ind_type.is_shop():
		return PopulationConsumptionManager.sell(industry3d)
	if industry.mine_reserves.is_empty():
		return run_batch(industry.ind_type, inventory, [], 1.0, industry.closest_town, industry3d)
	var manager: ProspectingManager = Managers.prospecting
	if not is_instance_valid(manager):
		return BatchResult.UNAVAILABLE
	return run_batch(industry.ind_type, inventory, industry.mine_reserves, manager.depletion_factor, null, industry3d)

## A batch succeeds as a whole. Inputs free space for this batch's outputs, and
## a recipe with only inputs is a consumer that simply removes those goods.
## The exception is a shop (IndustryType.is_shop()): it sells each good on its own, up to
## what its customers want (sales_recipe()), so missing bread doesn't stop the meat and the last remainder is sold too.
## It leaves alone what other shops at the station have bought, and earns more than its goods cost it (GoodsPrice).
## Boost inputs (RecipeItem.boost) are optional: a batch that finds them in stock uses them and
## makes more. When the bigger batch would not fit, it runs without them and leaves them in stock.
## `site` is the industry, named with the payment for delivered cargo so it can be shown there. What the
## batch makes is added to its produced_total.
static func run_batch(recipe: IndustryType, inventory: GoodsInventory,
		reserves: Array[MineralReserve] = [], depletion_factor: float = 1.0,
		closest_town: TownData = null, site: Node3D = null) -> BatchResult:
	if recipe == null or inventory == null or inventory.storage == null:
		return BatchResult.UNAVAILABLE

	var inputs: Dictionary[StringName, float] = {}
	var outputs: Dictionary[StringName, float] = {}
	var boost_amounts: Dictionary[StringName, float] = {}
	var boost_gains: Dictionary[StringName, float] = {}
	if not _collect_amounts(recipe.requires, inputs, boost_amounts, boost_gains) \
			or not _collect_amounts(recipe.produces, outputs):
		return BatchResult.INVALID_RECIPE
	if inputs.is_empty() and outputs.is_empty():
		return BatchResult.INVALID_RECIPE
	# Boosts multiply outputs; on a pure consumer there is nothing to multiply.
	if not boost_amounts.is_empty() and outputs.is_empty():
		return BatchResult.INVALID_RECIPE

	var user: OwnerData = site.industry.as_owner if site is Industry3D and site.industry != null else null
	if recipe.is_shop():
		_limit_to_stock(inputs, inventory, user)
		if inputs.is_empty():
			return BatchResult.MISSING_INPUTS

	var available: float = 0.0
	if not reserves.is_empty():
		if not inputs.is_empty() or outputs.size() != 1 or not is_finite(depletion_factor) or depletion_factor <= 0.0:
			return BatchResult.INVALID_RECIPE
		available = MineralReserve.total(reserves)
		if available <= 0.0:
			return BatchResult.DEPOSIT_EXHAUSTED

	for key: StringName in inputs:
		# Tagged passenger groups belong to trips. Industry recipes use unassigned stock.
		if inventory.stack_amount(key) < inputs[key]:
			return BatchResult.MISSING_INPUTS
	if not is_finite(inventory.amount_max):
		return BatchResult.INVALID_RECIPE

	# Boosts in stock (beyond what the required inputs of the same good take) join the batch.
	var boosts: Dictionary[StringName, float] = {}
	var gain: float = 0.0
	for key: StringName in boost_amounts:
		if inventory.stack_amount(key) >= inputs.get(key, 0.0) + boost_amounts[key]:
			boosts[key] = boost_amounts[key]
			gain += boost_gains[key]

	# Try the boosted batch first; if its outputs do not fit, the plain one.
	var plan: BatchPlan = null
	var no_boosts: Dictionary[StringName, float] = {}
	for boosted: bool in ([true, false] if not boosts.is_empty() else [false]):
		var attempt := BatchPlan.new(inputs, outputs, boosts if boosted else no_boosts, gain if boosted else 0.0)
		if not reserves.is_empty():
			# Let the final batch ship the fraction that remains in the deposit. A boost digs faster.
			var resource: StringName = attempt.outputs.keys()[0]
			attempt.reserve_cost = minf(attempt.outputs[resource] * depletion_factor, available)
			attempt.outputs[resource] = attempt.reserve_cost / depletion_factor
		var fit: BatchResult = _check_space(attempt, inventory)
		if fit == BatchResult.INVALID_RECIPE:
			return fit
		if fit == BatchResult.COMPLETED:
			plan = attempt
			break
	if plan == null:
		return BatchResult.STORAGE_FULL

	# Inputs out, outputs in, as one transaction. Removals come first, so a recipe that uses and makes
	# the same good uses up the old stock before the new arrives.
	# The industry uses up what it has bought first (GoodsOwners.parts_for_use()). It has paid for that when it was
	# unloaded. But the company may have left goods here before anyone needed them; those are paid for now.
	var transaction := GoodsTransaction.new()
	var company := CompanyData.current()
	var company_owner: OwnerData = company.as_owner if company != null else null
	# What its neighbours at the station have made is paid for now as well (prices 7d). Until someone uses it, it stays
	# theirs, so the player can still buy it from them.
	var companys: float = 0.0
	var pay: float = 0.0
	var pay_neighbours: Dictionary[StringName, float] = {}
	# What the goods cost the industry.
	var cost: float = 0.0
	var user_industry: IndustryData = site.industry if user != null else null
	for key: StringName in plan.inputs:
		for part: OwnedGoods in inventory.owners.parts_for_use(key, plan.inputs[key], user, company_owner, recipe.is_shop() and user != null):
			transaction.change(inventory, key, -1, -part.amount, part.owner)
			if company_owner != null and part.owner == company_owner:
				companys += part.amount
				var price: float = IndustryPrices.paid_for_leftover(inventory, key, part.amount)
				pay += price
				cost += price
			elif part.owner == null:
				# Theirs is used last, after everything else has left the storage.
				var price: float = IndustryPrices.paid_to_neighbours(user_industry, inventory, key, part.amount, plan.inputs[key] - part.amount)
				pay_neighbours[key] = price
				cost += price
			else:
				cost += part.paid
	for key: StringName in plan.outputs:
		transaction.change(inventory, key, -1, plan.outputs[key])
	# Runs inside the transaction, so listeners see the batch fully committed: stock, a mine's
	# reserves (a following batch sees the updated cells), the payment and the town's wealth.
	var commit := func() -> void:
		if plan.reserve_cost > 0.0:
			MineralReserve.draw_down(reserves, plan.reserve_cost, available)
		if company != null:
			company.record_delivery(companys, 0, pay, site)
		if recipe.is_shop() and user != null:
			var income: float = GoodsPrice.paid_by_residents(cost)
			user.earn(income)
			user_industry.sales.note(income, cost, GoodsWaiting.now_minutes())
			# What the company had left here and what the neighbours made is only paid for now, out of what the residents
			# just gave for it. So a shop without money can sell it too.
			user.spend(pay + _total_amount(pay_neighbours))
		for key: StringName in pay_neighbours:
			TransportCredit.pay_makers(inventory.get_instance_id(), key, pay_neighbours[key])
		if site is Industry3D and site.industry != null:
			site.industry.record_production(_total_amount(plan.outputs))
		# A good reaches the end of its chain when the recipe consumes it without producing anything.
		if closest_town != null and plan.outputs.is_empty():
			closest_town.wealth += _total_amount(plan.inputs) * WEALTH_PER_CONSUMED_UNIT
	if not transaction.transact(commit):
		# Can't happen after the stock and capacity checks above; nothing changed if it does.
		return BatchResult.INVALID_RECIPE
	return BatchResult.COMPLETED

## Lower each amount to what is in stock for `shop` (null: for anyone) and drop the goods that are sold out. Leftovers from
## rounding, far below anything visible, count as sold out: otherwise a shop would go on selling nothing.
static func _limit_to_stock(amounts: Dictionary[StringName, float], inventory: GoodsInventory, shop: OwnerData) -> void:
	for key: StringName in amounts.keys():
		var there: float = inventory.amount_for(key, shop) if shop != null else inventory.stack_amount(key)
		amounts[key] = minf(amounts[key], there)
		if amounts[key] <= CAPACITY_EPSILON:
			amounts.erase(key)

## What one batch takes and makes: the required inputs plus the boosts it uses, and the outputs
## raised by their gain. `reserve_cost` is what a mine's batch draws from its deposit.
class BatchPlan:
	var inputs: Dictionary[StringName, float] = {}
	var outputs: Dictionary[StringName, float] = {}
	var reserve_cost: float = 0.0

	func _init(required: Dictionary[StringName, float], made: Dictionary[StringName, float],
			boosts: Dictionary[StringName, float], gain: float) -> void:
		inputs = required.duplicate()
		for key: StringName in boosts:
			inputs[key] = inputs.get(key, 0.0) + boosts[key]
		for key: StringName in made:
			outputs[key] = made[key] * (1.0 + gain)

## COMPLETED when the plan fits the inventory, STORAGE_FULL when its outputs would overfill it.
## Passengers and cargo have separate allowances (GoodsInventory.capacity()). Goods with a share of the room
## (GoodsInventory.shares) fit within it even when the storage as a whole is full, as when unloading.
static func _check_space(plan: BatchPlan, inventory: GoodsInventory) -> BatchResult:
	for of_passengers: bool in [false, true]:
		var change_in_used_space: float = _category_amount(plan.outputs, of_passengers) - _category_amount(plan.inputs, of_passengers)
		var final_used_space: float = inventory.used_capacity(of_passengers) + change_in_used_space
		if not is_finite(final_used_space):
			return BatchResult.INVALID_RECIPE
		# Previously overfilled inventories can still run batches that drain that allowance.
		var capacity: float = inventory.capacity(of_passengers)
		if change_in_used_space > 0.0 and (capacity <= 0.0 or final_used_space > capacity + CAPACITY_EPSILON) \
				and (of_passengers or not _fits_shares(plan, inventory)):
			return BatchResult.STORAGE_FULL
	return BatchResult.COMPLETED

## Whether every cargo the plan makes stays within its share. False when one has none.
static func _fits_shares(plan: BatchPlan, inventory: GoodsInventory) -> bool:
	for key: StringName in plan.outputs:
		var good: GoodsType = GameTypes.resource_types.get(key)
		if good != null and good.is_passenger():
			continue
		if not inventory.shares.has(key) or plan.outputs[key] - plan.inputs.get(key, 0.0) > inventory.room_for(key) + CAPACITY_EPSILON:
			return false
	return true

## Combine repeated lines before checking stock or capacity. Boost rows go to `boost_amounts` (what a
## batch uses) and `boost_gains` (their summed boost) instead; without those dictionaries they are invalid.
static func _collect_amounts(rows: Array[RecipeItem], amounts: Dictionary[StringName, float],
		boost_amounts: Variant = null, boost_gains: Variant = null) -> bool:
	for row: RecipeItem in rows:
		if row == null or not is_finite(row.amount) or row.amount <= 0.0:
			return false
		var key := StringName(row.good)
		var good: GoodsType = GameTypes.resource_types.get(key)
		if good == null or (good.is_passenger() and row.amount != floorf(row.amount)):
			return false
		if row.boost != 0.0:
			if boost_amounts == null or not is_finite(row.boost) or row.boost < 0.0:
				return false
			boost_amounts[key] = boost_amounts.get(key, 0.0) + row.amount
			boost_gains[key] = boost_gains.get(key, 0.0) + row.boost
			continue
		var total: float = amounts.get(key, 0.0) + row.amount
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
		var good: GoodsType = GameTypes.resource_types.get(key)
		if good != null and good.is_passenger() == of_passengers:
			total += amounts[key]
	return total
