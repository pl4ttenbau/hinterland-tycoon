## Decides which trip an industry would order a rented truck for (doc/private-deliveries.md):
## - trip_for(): send its own goods to the nearest industry that needs them, has room and can be reached by road;
## - fetch_for(): have a good it needs brought from the nearest industry that has enough of it.
##
## Either way the trip has to pay: the goods must be worth more to the buyer than the sender would take for them at its own
## door (IndustryPrices), by more than the rent. And who orders needs the cash: the sender for the rent, the buyer for the
## rent and the goods. A shop also needs the money for goods that are sent to it.
##
## Works it out without changing anything; sending the truck is somebody else's job.
##
## The industries should send sparingly and never get in the player's way:
## - only full trucks, and only when at least as much stays behind, so a train that comes for the goods still finds some;
## - never the goods the player unloaded here to carry them on (GoodsOwners);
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
	return _first_trip(sender, all, network, false)


## The trip `buyer` would order now to get something it needs from one of `all`, or null.
static func fetch_for(buyer: Industry3D, all: Array[Industry3D], network: RoadPathfinder) -> IndustryTruckTrip:
	return _first_trip(buyer, all, network, true)


static func _first_trip(orderer: Industry3D, all: Array[Industry3D], network: RoadPathfinder, fetched: bool) -> IndustryTruckTrip:
	if not _usable(orderer) or orderer.industry.road_exit == null:
		return null
	var views: Dictionary[IndustryData, Industry3D] = {}
	for view: Variant in all:
		if _usable(view):
			views[view.industry] = view
	var partners: Array[IndustryData] = []
	partners.assign(views.keys())

	var connections: Array[PossibleIndustryConnection] = IndustryConnectionFinder.sources_of(orderer.industry, partners) if fetched \
		else IndustryConnectionFinder.targets_of(orderer.industry, partners)
	# First the goods that someone can't work without, then those that only help to make more. Both nearest first.
	for optional: bool in [false, true]:
		for connection: PossibleIndustryConnection in connections:
			if connection.optional != optional:
				continue
			var partner: Industry3D = views[connection.partner]
			var trip: IndustryTruckTrip = _trip(partner, orderer, connection.good, network, true) if fetched \
				else _trip(orderer, partner, connection.good, network, false)
			if trip != null:
				return trip
	return null


## The rent for a truck that carries `units` over `road_km` kilometres of road.
static func rent(units: float, road_km: float) -> float:
	return (RENT_BASE + RENT_PER_KM * maxf(0.0, road_km)) * units / RENT_UNITS


## The truck for a good: the one of the catalogue that carries the most of its kind; null when there is none (liquids,
## until there is a model for them).
static func truck_for(good_key: StringName) -> RoadVehicleTypeData:
	var good: GoodsType = GameTypes.resource_types.get(good_key)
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
	return stock.unowned_amount(good)


## The trip with this good from `sender` to `target`, or null when something speaks against it. The cheap questions come
## first, the way by road last. `fetched`: the target orders it.
static func _trip(sender: Industry3D, target: Industry3D, good: StringName, network: RoadPathfinder, fetched: bool) -> IndustryTruckTrip:
	var stock: GoodsInventory = sender.get_inventory()
	var truck: RoadVehicleTypeData = truck_for(good)
	if stock == null or truck == null or sender.industry.road_exit == null or target.industry.road_exit == null:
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

	var worth_there: float = IndustryPrices.paid(target.industry, target_stock, good, load_size)
	# What the goods are worth to the sender: that is what the player would pay for them, without any rent.
	var worth_here: float = IndustryPrices.wanted(sender.industry, stock, good, load_size)
	if worth_there <= worth_here:
		return null
	if not fetched and IndustryPrices.affordable(target.industry, target_stock, good, load_size) < load_size:
		return null
	var path: Array[RoadNode] = network.find_path(sender.industry.road_exit, target.industry.road_exit)
	var road_metres: float = network.path_length(path)
	# No road between them at all has no length either.
	if road_metres < MIN_ROAD_METRES:
		return null
	var price: float = rent(load_size, road_metres / 1000.0)
	if price >= worth_there - worth_here:
		return null
	# The buyer has to pay for the goods as well.
	var needed_cash: float = price + worth_here if fetched else price
	if needed_cash > (target if fetched else sender).industry.wealth:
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
	trip.fetched = fetched
	trip.earnings = worth_here if fetched else worth_there
	return trip


static func _usable(view: Variant) -> bool:
	return is_instance_valid(view) and view.industry != null and view.industry.ind_type != null
