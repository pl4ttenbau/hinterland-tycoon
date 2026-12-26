## Decides which trip an industry would make with a rented truck of its own (doc/private-deliveries.md): the nearest
## industry that needs one of its goods, has room and can be reached by road, as long as the trip pays: the buyer has to
## pay more than the sender would take for the goods at its own door (IndustryPrices), by more than the rent.
##
## Works it out without changing anything; sending the truck is somebody else's job.
##
## The industries should send sparingly and never get in the player's way:
## - only full trucks, and only when at least as much stays behind, so a train that comes for the goods still finds some;
## - never the goods the player unloaded here to carry them on (DeliveryLedger);
## - they don't check whether a line of the player already serves the connection (user, 2026-12-25: not at first).
class_name IndustryTruckPlanner extends RefCounted

## The rent for a truck of RENT_UNITS units, in DM: a base fee and a rate per kilometre of road. Smaller and bigger trucks
## cost in proportion to what they carry (user, 2026-12-25). How far a trip is worth it depends
## on the prices: cheap goods don't travel as far as expensive ones.
const RENT_BASE: float = 300.0
const RENT_PER_KM: float = 100.0
## An IFA W50.
const RENT_UNITS: float = 12.0
## How many truckloads have to stay with the sender.
const LOADS_KEPT: float = 1.0
## Below this many metres of road, sender and target are neighbours: too close for a truck to set off and arrive.
const MIN_ROAD_METRES: float = 50.0


## The trip `sender` would make now, or null when there is none. `all` are the industries of the map, `network` its
## roads, already built (RoadPathfinder.build()): build it once and ask for many industries.
static func trip_for(sender: Industry3D, all: Array[Industry3D], network: RoadPathfinder) -> IndustryTruckTrip:
	if not _usable(sender) or sender.industry.road_exit == null:
		return null
	var stock: GoodsInventory = sender.get_inventory()
	if stock == null:
		return null
	var views: Dictionary[IndustryData, Industry3D] = {}
	for view: Variant in all:
		if _usable(view):
			views[view.industry] = view
	var partners: Array[IndustryData] = []
	partners.assign(views.keys())

	var targets: Array[PossibleIndustryConnection] = IndustryConnectionFinder.targets_of(sender.industry, partners)
	# First those who can't work without the good, then those it only helps to make more. Both nearest first.
	for optional: bool in [false, true]:
		for connection: PossibleIndustryConnection in targets:
			if connection.optional != optional:
				continue
			var trip: IndustryTruckTrip = _trip(sender, stock, views[connection.partner], connection, network)
			if trip != null:
				return trip
	return null


## The rent for a truck that carries `units` over `road_km` kilometres of road.
static func rent(units: float, road_km: float) -> float:
	return (RENT_BASE + RENT_PER_KM * maxf(0.0, road_km)) * units / RENT_UNITS


## The truck for a good: the one of the catalogue that carries the most of its kind; null when there is none (liquids,
## until there is a model for them).
static func truck_for(good_key: StringName) -> RoadVehicleTypeData:
	var good: BaseGoodsType = GameTypes.resource_types.get(good_key)
	if good == null or not good.is_cargo():
		return null
	var best: RoadVehicleTypeData = null
	for type: VehicleTypeData in GameTypes.vehicle_types:
		if not type is RoadVehicleTypeData or not type.has_motor or type.capacity == null \
				or type.capacity.goods_cat != good.res_cat or type.capacity.amount <= 0:
			continue
		if best == null or type.capacity.amount > best.capacity.amount:
			best = type
	return best


## How much of a good an industry at this storage may send away: all but what the player unloaded there, sold or not.
static func own_stock(stock: GoodsInventory, good: StringName) -> float:
	return maxf(0.0, stock.stack_amount(good) - stock.deliveries.delivered_amount(good) - stock.deliveries.sold_amount(good))


## The trip along this one connection, or null when something speaks against it. The cheap questions come first, the way
## by road last.
static func _trip(sender: Industry3D, stock: GoodsInventory, target: Industry3D, connection: PossibleIndustryConnection,
		network: RoadPathfinder) -> IndustryTruckTrip:
	var good: StringName = connection.good
	var truck: RoadVehicleTypeData = truck_for(good)
	if truck == null or target.industry.road_exit == null:
		return null
	var load_size: float = truck.capacity.amount
	if own_stock(stock, good) < load_size * (1.0 + LOADS_KEPT):
		return null

	var target_stock: GoodsInventory = target.get_inventory()
	# Industries at one station share its storage: nothing to carry.
	if target_stock == null or target_stock == stock:
		return null
	# It has enough for now. Without this, one good could fill a storage that needs room for the others too.
	if target_stock.stack_amount(good) >= load_size:
		return null
	if target_stock.capacity() - target_stock.used_capacity() < load_size:
		return null

	var earnings: float = IndustryPrices.paid(target.industry, target_stock, good, load_size)
	# What the goods are worth to the sender: that is what the player would pay for them, without any rent.
	var worth_here: float = IndustryPrices.wanted(sender.industry, stock, good, load_size)
	if earnings <= worth_here:
		return null
	var path: Array[RoadNode] = network.find_path(sender.industry.road_exit, target.industry.road_exit)
	var road_metres: float = network.path_length(path)
	# No road between them at all has no length either.
	if road_metres < MIN_ROAD_METRES:
		return null
	var price: float = rent(load_size, road_metres / 1000.0)
	if price > sender.industry.wealth or price >= earnings - worth_here:
		return null

	var trip := IndustryTruckTrip.new()
	trip.sender = sender
	trip.target = target
	trip.good = good
	trip.amount = load_size
	trip.truck = truck
	trip.road = path
	trip.road_km = road_metres / 1000.0
	trip.rent = price
	trip.earnings = earnings
	return trip


static func _usable(view: Variant) -> bool:
	return is_instance_valid(view) and view.industry != null and view.industry.ind_type != null
