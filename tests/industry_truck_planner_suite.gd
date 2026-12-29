extends RefCounted

const FixedPrices = preload("res://tests/fixed_prices.gd")
## IndustryTruckPlanner: which trip an industry would make with a rented truck of its own, and what keeps it from sending
## one. No map: one straight road, with the test industries standing at its nodes.

## Where the road's nodes are, in metres along it.
const NODES: Array[float] = [0.0, 1000.0, 3000.0, 10000.0]

var passed: int = 0
var failures: int = 0
var spawner: IndustrySpawner
var road: RoadData
var network := RoadPathfinder.new()
var views: Array[Industry3D] = []
## Industries hold their connection weakly, so the suite keeps the interchanges alive.
var interchanges: Array[InterchangeData] = []

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failures += 1
		push_error(message)

func run(tree: SceneTree) -> int:
	GameTypes.ensure_initialized()
	FixedPrices.apply()
	var old_industries: IndustrySpawner = Managers.industries
	spawner = IndustrySpawner.new()
	tree.root.add_child(spawner)
	Managers.industries = spawner
	var definition := {"num": 10, "type": "rural_road", "autosmooth": false, "points": []}
	for metres: float in NODES:
		definition.points.append({"pos": [metres, 0, 0]})
	road = RoadMapper.road_from_data_json(definition)
	road.build_curve()
	network.build([road] as Array[RoadData])

	for test: StringName in [&"test_nearest_target", &"test_stock", &"test_target_storage", &"test_roads", &"test_money", &"test_trucks", &"test_optional_last", &"test_fetch"]:
		if call(test) != true:
			check(false, "%s aborted" % test)
		_clear()

	Managers.industries = old_industries
	spawner.free()
	print("Industry truck planner tests: %d passed, %d failures" % [passed, failures])
	return 0 if failures == 0 else 1

## An industry at road node `node`, with a storage of its own for 60 units.
func _industry(label: String, node: int, requires: Array[RecipeItem], produces: Array[RecipeItem]) -> Industry3D:
	var industry := IndustryData.new(label, Vector3(NODES[node], 0, 0), IndustryType.new(label, label, null, 0, requires, produces))
	industry.road_exit = road.nodes[node]
	var interchange := InterchangeData.new()
	interchange.connections.connect_industry(industry)
	interchange.inventory.amount_max = 60.0
	interchanges.append(interchange)
	var view := Industry3D.new()
	view.industry = industry
	spawner.storage.add_container(view)
	views.append(view)
	return view

func _maker(good: String, amount: float) -> Industry3D:
	var view: Industry3D = _industry("Maker", 0, RecipeItem.of_dict({}), RecipeItem.of_dict({good: 1}))
	check(view.get_inventory().add(good, amount), "The maker has %.0f %s" % [amount, good])
	return view

func _taker(label: String, node: int, good: String) -> Industry3D:
	return _industry(label, node, RecipeItem.of_dict({good: 1}), RecipeItem.of_dict({}))

func _clear() -> void:
	for view: Industry3D in views:
		spawner.storage.remove_runtime_industry(view)
		view.free()
	views.clear()
	interchanges.clear()

func _plan(sender: Industry3D) -> IndustryTruckTrip:
	return IndustryTruckPlanner.trip_for(sender, views, network)

## The name of the target, or "" without a trip.
func _target(sender: Industry3D) -> String:
	var trip: IndustryTruckTrip = _plan(sender)
	return trip.target.industry.ind_name if trip != null else ""

## The nearest taker gets a full truck; planning changes neither stock nor wealth.
func test_nearest_target() -> bool:
	var maker: Industry3D = _maker("boards", 40.0)
	_taker("Far", 2, "boards")
	_taker("Near", 1, "boards")
	_taker("Other", 1, "bricks")
	var trip: IndustryTruckTrip = _plan(maker)
	check(trip != null, "There is a trip")
	if trip == null:
		return true
	check(trip.sender == maker and trip.target.industry.ind_name == "Near", "The nearest taker is the target")
	check(trip.good == &"boards" and trip.truck.key == "ifa_w50_covered" and trip.amount == 12.0, "A full IFA W50: %.0f" % trip.amount)
	check(is_equal_approx(trip.road_km, 1.0) and is_equal_approx(trip.rent, 400.0), "1 km costs 300 + 100: %.0f" % trip.rent)
	check(is_equal_approx(trip.earnings, 4290.0), "12 boards for an empty yard bring 143 %% of 250 DM: %.0f" % trip.earnings)
	check(maker.get_inventory().get_amount("boards") == 40.0 and maker.industry.wealth == IndustryData.STARTING_WEALTH,
		"Planning takes nothing and pays nothing")
	return true

## As much as the truck takes has to stay behind, and the player's unloaded goods don't count.
func test_stock() -> bool:
	var maker: Industry3D = _maker("boards", 23.0)
	_taker("Near", 1, "boards")
	check(_target(maker) == "", "23 boards are too few for a load of 12 and 12 that stay")
	maker.get_inventory().add(&"boards", 1.0)
	check(_target(maker) == "Near", "24 are enough")
	maker.get_inventory().add(&"boards", 5.0)
	maker.get_inventory().owners.add(&"boards", 6.0, OwnerData.of(EnumOwnerKind.PLAYER, "Player", 0.0))
	check(_target(maker) == "", "Of these 29, the player brought 6: too few again")
	return true

## A target that is full, or has enough of the good, is passed over for the next one.
func test_target_storage() -> bool:
	var maker: Industry3D = _maker("boards", 40.0)
	var near: Industry3D = _taker("Near", 1, "boards")
	_taker("Far", 2, "boards")
	near.get_inventory().add(&"bricks", 49.0)
	check(_target(maker) == "Far", "11 units of room are not enough")
	near.get_inventory().remove(&"bricks", 49.0)
	near.get_inventory().add(&"boards", 12.0)
	check(_target(maker) == "Far", "The near one has a truckload already")
	near.get_inventory().remove(&"boards", 1.0)
	check(_target(maker) == "Near", "With less than that, it gets some")
	# At the same station both use one storage.
	interchanges[0].connections.connect_industry(near.industry)
	check(near.get_inventory() == maker.get_inventory() and _target(maker) == "Far", "A neighbour at the same station needs no truck")
	return true

## Without a road there is no trip.
func test_roads() -> bool:
	var maker: Industry3D = _maker("boards", 40.0)
	var near: Industry3D = _taker("Near", 1, "boards")
	near.industry.road_exit = null
	check(_target(maker) == "", "A target without a road exit can't be reached")
	near.industry.road_exit = road.nodes[0]
	check(_target(maker) == "", "At the same road node, there is nothing to drive")
	near.industry.road_exit = road.nodes[1]
	check(IndustryTruckPlanner.trip_for(maker, views, RoadPathfinder.new()) == null, "No connected road, no trip")
	maker.industry.road_exit = null
	check(_target(maker) == "", "Nor from a sender without a road exit")
	return true

## The sender has to afford the rent, and earn more than it on top of what the goods are worth at its own door.
func test_money() -> bool:
	var maker: Industry3D = _maker("boards", 24.0)
	var far: Industry3D = _taker("Too far", 3, "boards")
	# The yard pays 3,905 for 12 more; the maker wants 2,970 at its door. So 935 are left for the rent.
	far.get_inventory().add(&"boards", 11.0)
	maker.industry.wealth = 100_000.0
	check(_target(maker) == "", "10 km cost 1,300 and bring 935 more: not worth it, however rich")
	far.industry.road_exit = road.nodes[2]
	check(_target(maker) == "Too far", "3 km pay")
	maker.industry.wealth = 599.0
	check(_target(maker) == "", "but cost 600, which it can't afford")
	maker.industry.wealth = 600.0
	check(_target(maker) == "Too far", "Now it can")
	far.industry.road_exit = road.nodes[3]
	maker.industry.wealth = 100_000.0
	far.get_inventory().remove(&"boards", 11.0)
	maker.get_inventory().add(&"boards", 36.0)
	check(_target(maker) == "Too far", "A full maker and an empty yard: now even 10 km pay")
	# Only shops have to have the money themselves.
	far.industry.wealth = 1000.0
	check(_target(maker) == "Too far", "A factory always pays")
	far.industry.ind_type.shop_kind = EnumShopKind.STORE
	check(_target(maker) == "", "A shop with 1,000 DM can't pay for a load")
	far.industry.wealth = 30_000.0
	check(_target(maker) == "Too far", "With 30,000 it can")
	return true

## Bulk goods go with the small GAZ-AA, whose rent is smaller too; liquids have no truck yet.
func test_trucks() -> bool:
	var pit: Industry3D = _maker("gravel", 40.0)
	var taker: Industry3D = _taker("Brickworks", 1, "gravel")
	var trip: IndustryTruckTrip = _plan(pit)
	check(trip != null and trip.truck.key == "gaz_aa_truck" and trip.amount == 5.0, "Gravel goes with the GAZ-AA, 5 units")
	check(trip != null and is_equal_approx(trip.rent, 400.0 * 5.0 / 12.0), "It costs 5/12 of what the 12-unit truck does")
	taker.industry.road_exit = road.nodes[2]
	check(_target(pit) == "Brickworks", "So 3 km pay for it as well")
	taker.industry.road_exit = road.nodes[3]
	check(_target(pit) == "", "but 10 km don't, as for the big one")
	check(IndustryTruckPlanner.truck_for(&"milk") == null, "There is no truck for liquids yet")
	check(IndustryTruckPlanner.truck_for(&"passenger") == null and IndustryTruckPlanner.truck_for(&"nonsense") == null, "Nor for people or unknown goods")
	return true

## Who only gets a boost from the good waits behind those who can't work without it.
func test_optional_last() -> bool:
	var maker: Industry3D = _maker("tools", 40.0)
	var boost: Array[RecipeItem] = [RecipeItem.new("tools", 1.0, 0.25)]
	_industry("Farm", 1, boost, RecipeItem.of_dict({"grains": 1}))
	check(_target(maker) == "Farm", "Alone, the farm gets the tools")
	_taker("Needs them", 2, "tools")
	check(_target(maker) == "Needs them", "The farther one that needs them comes first")
	return true

## Who needs a good can order it too, with the cash for the goods and the rent. That goes for factories as well as shops.
func test_fetch() -> bool:
	var maker: Industry3D = _maker("boards", 40.0)
	var yard: Industry3D = _taker("Yard", 1, "boards")
	maker.industry.wealth = 0.0
	check(_target(maker) == "", "The maker has no money for a truck")
	# The maker wants 2,410 for 12 of its 40 boards, the truck costs 400.
	yard.industry.wealth = 2800.0
	check(IndustryTruckPlanner.fetch_for(yard, views, network) == null, "2,800 aren't enough for the yard")
	yard.industry.wealth = 2820.0
	var trip: IndustryTruckTrip = IndustryTruckPlanner.fetch_for(yard, views, network)
	check(trip != null, "2,820 are")
	if trip == null:
		return true
	check(trip.fetched and trip.sender == maker and trip.target == yard and trip.renter() == yard, "From the maker to the yard, which pays the rent")
	check(trip.good == &"boards" and trip.amount == 12.0 and is_equal_approx(trip.earnings, 2410.0), "The maker gets what it asks at its door: %.0f" % trip.earnings)
	check(yard.industry.wealth == 2820.0 and maker.get_inventory().get_amount("boards") == 40.0, "Planning pays and moves nothing")
	maker.get_inventory().remove(&"boards", 17.0)
	yard.industry.wealth = 100_000.0
	check(IndustryTruckPlanner.fetch_for(yard, views, network) == null, "With 23 boards, too few would stay for the player")
	check(IndustryTruckPlanner.fetch_for(maker, views, network) == null, "The maker needs nothing")
	return true
