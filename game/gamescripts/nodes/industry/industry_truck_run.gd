## A rented truck on its way for an industry: loads at the sender, drives to the target, unloads there and disappears.
##
## When the target has no room any more, or the road there is gone, the truck drives back and unloads at the sender (user,
## 2026-12-25). When it can't do that either, or is stuck, the goods go back without it, so nothing is lost.
##
## The goods move in GoodsTransactions of their own instead of through the InventoryTransferService, which would take the
## truck for one of the player's and pay the company.
##
## Hangs on the truck as a child and goes with it. The driving is that of the player's vehicles (RoadPlanExecutor), on
## plans of road nodes; no stops are needed.
class_name IndustryTruckRun extends Node

## The trip is over, the truck is about to disappear. `delivered` is false when the goods went back to the sender.
signal finished(delivered: bool)

## A truck that hasn't moved for this many seconds is stuck: it is taken away, with a warning (user, 2026-12-27).
const STUCK_SECONDS: float = 60.0
## Less than this many metres is no movement.
const STUCK_METRES: float = 1.0

var trip: IndustryTruckTrip
var vehicle: RoadVehicle3D
## Bringing the goods back to the sender.
var returning: bool = false
var _still_at: Vector3
var _still_seconds: float = 0.0


## Send the truck of `for_trip` off, loaded and with its rent paid. Null when it can't leave now, with nothing moved or
## paid: the place at the exit is taken, or goods, money or road have gone since the trip was planned.
static func start(for_trip: IndustryTruckTrip) -> IndustryTruckRun:
	if for_trip == null or not is_instance_valid(Managers.vehicles) or not _can_send(for_trip):
		return null
	var leg: Array[RoadNode] = _first_leg(for_trip.road)
	if leg.is_empty():
		return null
	var truck: RoadVehicle3D = Managers.vehicles.spawn_hired_truck(for_trip.truck.key, leg[0], leg[1],
		for_trip.renter().industry.as_owner)
	if truck == null:
		return null
	if not _drive(truck, for_trip.road.front(), for_trip.road.back()) or not _load(for_trip, truck.get_inventory()):
		truck.free()
		return null
	var run := IndustryTruckRun.new()
	run.name = "IndustryTruckRun"
	run.trip = for_trip
	run.vehicle = truck
	run._still_at = truck.global_position
	truck.add_child(run)
	return run


## The truck that is under way with goods of `sender`, whoever ordered it, or null.
static func sent_by(sender: Industry3D) -> IndustryTruckRun:
	if not is_instance_valid(Managers.vehicles):
		return null
	for truck: RoadVehicle3D in Managers.vehicles.hired_trucks:
		var run: IndustryTruckRun = of_truck(truck)
		if run != null and run.trip.sender == sender:
			return run
	return null


## The truck `buyer` has ordered to fetch something, or null.
static func ordered_by(buyer: Industry3D) -> IndustryTruckRun:
	if not is_instance_valid(Managers.vehicles):
		return null
	for truck: RoadVehicle3D in Managers.vehicles.hired_trucks:
		var run: IndustryTruckRun = of_truck(truck)
		if run != null and run.trip.fetched and run.trip.target == buyer:
			return run
	return null


## The trip `truck` is making, or null when it isn't a rented one.
static func of_truck(truck: Node) -> IndustryTruckRun:
	for child: Node in truck.get_children():
		if child is IndustryTruckRun:
			return child
	return null


## Where it is going, for the player: "Yard", or "Sawmill, bringing the goods back".
func heading() -> String:
	if not returning and is_instance_valid(trip.target):
		return IndustryList.name_of(trip.target.industry)
	if is_instance_valid(trip.sender):
		return "%s, bringing the goods back" % IndustryList.name_of(trip.sender.industry)
	return "Nowhere"


## For the player: "Truck to Yard: 12 Boards", or "Truck coming back with 12 Boards".
func describe() -> String:
	var good: GoodsType = GameTypes.resource_types.get(trip.good)
	var goods: String = "%d %s" % [roundi(trip.amount), good.get_display_text() if good != null else String(trip.good)]
	if returning or not is_instance_valid(trip.target):
		return "Truck coming back with %s" % goods
	return "Truck to %s: %s" % [IndustryList.name_of(trip.target.industry), goods]


func _physics_process(delta: float) -> void:
	var execution: AbstractRoutePlanExecutor = vehicle.plan_execution
	if execution.running:
		if _is_stuck(delta):
			# With the place, so that whatever holds trucks up there can be found.
			push_warning("%s hasn't moved for %d seconds at %v and is taken away; its goods go back" % [describe(), STUCK_SECONDS, vehicle.global_position])
			_give_back()
		return
	# Past the last point only when the plan was driven to its end; a plan that failed stays at the point it was heading for.
	var arrived: bool = execution.current_point >= execution.plan_size()
	if returning:
		_give_back()
	elif arrived and _unload():
		_finish(true)
	elif not _turn_back():
		_give_back()


#region Driving
## Drive to `to`. The truck stands at `from` already, so it heads for the second point right away: driving to the first
## could mean turning round, as a truck at the end of a road is placed a few metres into it.
static func _drive(truck: RoadVehicle3D, from: RoadNode, to: RoadNode) -> bool:
	var plan := RoutePlan.new()
	plan.points = [_point_at(from), _point_at(to)]
	truck.route_plan = plan
	return truck.plan_execution.start(truck, 1)


## Back to the sender's exit, from wherever the truck is now. False when there is no way or no sender any more.
func _turn_back() -> bool:
	if not is_instance_valid(trip.sender):
		return false
	returning = true
	_still_seconds = 0.0
	var home: RoadNode = trip.road.front()
	# The plan needs two points, and a way between them. The target's node may be gone with its road, so home is both.
	return _drive(vehicle, home, home)


func _is_stuck(delta: float) -> bool:
	if vehicle.global_position.distance_to(_still_at) > STUCK_METRES:
		_still_at = vehicle.global_position
		_still_seconds = 0.0
	else:
		_still_seconds += delta
	return _still_seconds >= STUCK_SECONDS


## The first two nodes of the way that lie apart on one road: where the truck stands and which way it faces. An exit at a
## junction can start with several nodes at the same place, one per road.
static func _first_leg(road: Array[RoadNode]) -> Array[RoadNode]:
	for index: int in range(1, road.size()):
		var from: RoadNode = road[index - 1]
		var to: RoadNode = road[index]
		if from.parent_line == to.parent_line and absf(to.offset() - from.offset()) > RoadPathfinder.JOIN_TOLERANCE:
			return [from, to]
	return []


static func _point_at(node: RoadNode) -> RoutePoint:
	var point := RoutePoint.new()
	point.kind = RoutePoint.Kind.NODE
	point.road_num = node.parent_line.num
	point.node_index = node.index
	return point
#endregion


#region Goods and money
## The sender still has the goods, not counting the player's, and who ordered the truck still has the money: for the rent,
## and for the goods when it has them fetched.
static func _can_send(for_trip: IndustryTruckTrip) -> bool:
	if not is_instance_valid(for_trip.sender) or not is_instance_valid(for_trip.renter()):
		return false
	var needed_cash: float = for_trip.rent + for_trip.earnings if for_trip.fetched else for_trip.rent
	if not for_trip.renter().industry.as_owner.can_afford(needed_cash):
		return false
	var stock: GoodsInventory = for_trip.sender.get_inventory()
	return stock != null and IndustryTruckPlanner.own_stock(stock, for_trip.good) >= for_trip.amount


## Take the goods out of the sender's storage and pay the rent.
static func _load(for_trip: IndustryTruckTrip, into: GoodsInventory) -> bool:
	var stock: GoodsInventory = for_trip.sender.get_inventory()
	# Without an owner, the goods are taken from what is made here (GoodsOwners); _can_send() has seen that it is enough.
	var transaction := GoodsTransaction.new()
	transaction.change(stock, for_trip.good, -1, -for_trip.amount).change(into, for_trip.good, -1, for_trip.amount)
	return transaction.transact(func() -> void:
		for_trip.sender.industry.waiting.fetched(for_trip.good, GoodsWaiting.now_minutes())
		for_trip.renter().industry.as_owner.spend(for_trip.rent))


## Sell the goods to the target, at its price of the moment; they are its own then, like those the player sells
## (GoodsOwners). Goods it has ordered itself cost what the sender asked for them when the truck left. Who has spent the
## money since then pays what is left. False when the target is gone or has no room for the whole load.
func _unload() -> bool:
	if not is_instance_valid(trip.target):
		return false
	var stock: GoodsInventory = trip.target.get_inventory()
	if stock == null or stock.capacity() - stock.used_capacity() < trip.amount:
		return false
	var buyer: IndustryData = trip.target.industry
	# It may have stopped needing the good since the truck left: then it gets it for nothing.
	var price: float = trip.earnings if trip.fetched else maxf(0.0, IndustryPrices.paid(buyer, stock, trip.good, trip.amount))
	# A factory pays for what is sent to it whatever it has, but what it orders comes out of its own money.
	if trip.fetched or buyer.pays_from_account():
		price = minf(price, maxf(0.0, buyer.wealth))
	# Who had the goods fetched has paid the rent for them as well. So a shop adds its margin to both (GoodsPrice);
	# otherwise it could lose money on goods from far away.
	var cost: float = price + trip.rent if trip.fetched else price
	var transaction := GoodsTransaction.new()
	transaction.change(vehicle.get_inventory(), trip.good, -1, -trip.amount).change(stock, trip.good, -1, trip.amount, buyer.as_owner, cost)
	return transaction.transact(func() -> void:
		if trip.fetched:
			buyer.as_owner.spend(price)
		else:
			buyer.pay(price)
		if is_instance_valid(trip.sender):
			trip.sender.industry.record_own_transport(trip.amount)
			trip.sender.industry.as_owner.earn(price))


## Put the goods back into the sender's storage, wherever the truck is, and end the trip. Even when the storage is full by
## now: they came from there. Without a sender they are lost. The rent stays paid.
func _give_back() -> void:
	var stock: GoodsInventory = trip.sender.get_inventory() if is_instance_valid(trip.sender) else null
	if stock != null:
		var transaction := GoodsTransaction.new()
		transaction.change(vehicle.get_inventory(), trip.good, -1, -trip.amount).change(stock, trip.good, -1, trip.amount)
		transaction.transact()
	_finish(false)


func _finish(delivered: bool) -> void:
	set_physics_process(false)
	finished.emit(delivered)
	vehicle.queue_free()
#endregion
