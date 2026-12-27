## The residents as consumers: how many of them buy at a shop, the sale itself, and how well each town is supplied
## (TownSupply). Which shop a house goes to is up to ShopFinder, how much 100 people want to ConsumptionDemandLoader.
## See doc/consumption.md.
##
## Customers are counted anew for every sale, as houses and shops come and go. Selling is static, so a shop doesn't need
## the manager for it. The manager itself notes once per game hour what the residents of each town wanted, including
## those without any shop.
##
## Made by WorldServicesCoordinator, one per session.
@icon("res://assets/icons/inventory/population_consumption.svg")
class_name PopulationConsumptionManager extends Node

## Real seconds between two notes of what was wanted; the same pace as the shops ("batch_seconds" in industries.json).
const PERIOD_SECONDS: float = 30.0

## What 100 residents want per game day, in all kinds of shops together.
var _wanted_by_100: Dictionary[StringName, float] = {}


func _ready() -> void:
	var demand := ConsumptionDemandLoader.new()
	if demand.read() != OK:
		push_error(demand.problem)
		return
	_wanted_by_100 = demand.all_units_per_day()
	var timer := Timer.new()
	timer.wait_time = PERIOD_SECONDS
	timer.autostart = true
	timer.timeout.connect(func() -> void: note_wanted(GlobalState.towns))
	add_child(timer)


## Note for each town what its residents wanted in the last period. Everyone wants everything: people without a
## restaurant or a big store go without, which makes such a shop worth building (user, 2026-12-26).
func note_wanted(towns: Array[TownData]) -> void:
	var days: float = _days(PERIOD_SECONDS)
	for town: TownData in towns:
		var hundreds: float = town.population() / 100.0
		var wanted: Dictionary[StringName, float] = {}
		if hundreds > 0.0:
			for good: StringName in _wanted_by_100:
				wanted[good] = _wanted_by_100[good] * hundreds * days
		town.supply.end_period(wanted, days)


## Sell at `view`, a shop, what its customers want in the time of one batch (IndustryProduction calls this).
static func sell(view: Industry3D) -> IndustryProduction.BatchResult:
	var shop: IndustryData = view.industry
	var by_town: Dictionary[int, int] = customers_by_town(shop, GlobalState.res_bld_containers, GlobalState.industries)
	var customers: int = _sum(by_town)
	if customers <= 0:
		return IndustryProduction.BatchResult.NO_CUSTOMERS
	var recipe: IndustryType = shop.ind_type.sales_recipe(customers, _days(shop.ind_type.batch_seconds))
	var stock: GoodsInventory = view.get_inventory()
	var before: Dictionary[StringName, float] = {}
	if stock != null:
		for row: RecipeItem in recipe.requires:
			before[StringName(row.good)] = stock.stack_amount(row.good)
	var result: IndustryProduction.BatchResult = IndustryProduction.run_batch(recipe, stock, [], 1.0, shop.closest_town, view)
	if result == IndustryProduction.BatchResult.COMPLETED:
		for good: StringName in before:
			_note_sold(good, before[good] - stock.stack_amount(good), by_town, customers)
	return result


## Share what was sold among the towns of the customers: when goods are short, everyone gets the same part.
static func _note_sold(good: StringName, units: float, by_town: Dictionary[int, int], customers: int) -> void:
	if units <= 0.0:
		return
	for town: TownData in GlobalState.towns:
		if by_town.has(town.num):
			town.supply.note_sold(good, units * by_town[town.num] / customers)


## How many people buy at `shop`: the residents of all `houses` whose nearest shop of its kind it is, out of `all`.
static func customers_of(shop: IndustryData, houses: Array[Residence3D], all: Array[IndustryData]) -> int:
	return _sum(customers_by_town(shop, houses, all))


## The same by town: number of the town → customers who live there.
static func customers_by_town(shop: IndustryData, houses: Array[Residence3D], all: Array[IndustryData]) -> Dictionary[int, int]:
	var found: Dictionary[int, int] = {}
	if shop == null or shop.ind_type == null or not shop.ind_type.is_shop():
		return found
	# Only shops of the same kind can take a house away. Few are left, so asking for every house stays cheap.
	var kind: StringName = shop.ind_type.shop_kind
	var rivals: Array[IndustryData] = []
	for industry: IndustryData in all:
		if industry != null and industry.ind_type != null and industry.ind_type.shop_kind == kind:
			rivals.append(industry)
	for house: Residence3D in houses:
		if not is_instance_valid(house) or not house.is_inside_tree() or house.res_bld_obj == null:
			continue
		var place: Vector3 = house.global_position
		if ShopFinder.metres_between(place, shop.pos) <= shop.ind_type.shop_radius and ShopFinder.nearest(place, kind, rivals) == shop:
			var town_num: int = house.res_bld_obj.town_num
			found[town_num] = found.get(town_num, 0) + house.res_bld_obj.population()
	return found


static func _sum(by_town: Dictionary[int, int]) -> int:
	var total: int = 0
	for town_num: int in by_town:
		total += by_town[town_num]
	return total


## Real seconds of world time in game days.
static func _days(seconds: float) -> float:
	return seconds / (GameClock.configured_minutes_per_day() * 60.0)
