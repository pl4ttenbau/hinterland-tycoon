@icon("res://assets/icons/icon_good_white.png")
## The residents as consumers: how many of them buy at a shop, what they want, and the sale itself. Which shop a house
## goes to is up to ShopFinder, how much 100 people want to ConsumptionDemandLoader. See doc/consumption.md.
##
## Static, like the other operation services: it keeps nothing. Customers are counted anew every time, as houses and
## shops come and go.
class_name PopulationConsumption extends RefCounted


## Sell at `view`, a shop, what its customers want in the time of one batch (IndustryProduction calls this).
static func sell(view: Industry3D) -> IndustryProduction.BatchResult:
	var shop: IndustryData = view.industry
	var customers: int = customers_of(shop, GlobalState.res_bld_containers, GlobalState.industries)
	if customers <= 0:
		return IndustryProduction.BatchResult.NO_CUSTOMERS
	var days: float = shop.ind_type.batch_seconds / (GameClock.configured_minutes_per_day() * 60.0)
	return IndustryProduction.run_batch(shop.ind_type.sales_recipe(customers, days), view.get_inventory(), [], 1.0,
		shop.closest_town, view)


## How many people buy at `shop`: the residents of all `houses` whose nearest shop of its kind it is, out of `all`.
static func customers_of(shop: IndustryData, houses: Array[Residence3D], all: Array[IndustryData]) -> int:
	if shop == null or shop.ind_type == null or not shop.ind_type.is_shop():
		return 0
	# Only shops of the same kind can take a house away. Few are left, so asking for every house stays cheap.
	var kind: StringName = shop.ind_type.shop_kind
	var rivals: Array[IndustryData] = []
	for industry: IndustryData in all:
		if industry != null and industry.ind_type != null and industry.ind_type.shop_kind == kind:
			rivals.append(industry)
	var count: int = 0
	for house: Residence3D in houses:
		if not is_instance_valid(house) or not house.is_inside_tree() or house.res_bld_obj == null:
			continue
		var place: Vector3 = house.global_position
		if ShopFinder.metres_between(place, shop.pos) <= shop.ind_type.shop_radius and ShopFinder.nearest(place, kind, rivals) == shop:
			count += house.res_bld_obj.population()
	return count
