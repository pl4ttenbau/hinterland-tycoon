## Private deliveries: sends the industries' rented trucks (doc/private-deliveries.md). About every two game hours, one
## industry of the map orders one: to send its goods to someone, or to fetch what it needs. Which one is drawn at random, by its cash. So the
## popular ones look after themselves, and the poor and forgotten ones are left to the player (user, 2026-12-27).
##
## Drawing one instead of asking all keeps it sparing and cheap: only the drawn industry has to look for a way. When it
## has no trip, another is drawn, so a truck leaves as long as any industry has a sensible one.
##
## Waits on the game clock, so it stands still while the world is paused. Made by WorldServicesCoordinator, one per
## session.
class_name PrivateDeliveryService extends Node

## Game minutes from one truck to the next, drawn anew every time so that it doesn't tick like a metronome. Two game
## hours are one real minute (GameClock).
const MIN_WAIT_MINUTES: float = 90.0
const MAX_WAIT_MINUTES: float = 150.0
## So many trucks on the road at once, for the frame rate. A trip of 2 km takes some 4 real minutes, so usually there
## are fewer.
const MAX_TRUCKS: int = 6

var random := RandomNumberGenerator.new()
## Game minute the next truck is due; negative before the first look at the clock.
var _next_at: float = -1.0
## Trips under way. A trip leaves the list when its truck does, however that happens.
var _under_way: Array[IndustryTruckTrip] = []
var _network := RoadPathfinder.new()
## The roads _network was built from: network revision and number of roads.
var _network_state := Vector2i(-1, -1)


func _process(_delta: float) -> void:
	var clock: GameClock = Managers.clock
	if not is_instance_valid(clock):
		return
	if _next_at < 0.0:
		_next_at = clock.elapsed_minutes + _wait()
	elif clock.elapsed_minutes >= _next_at:
		_next_at = clock.elapsed_minutes + _wait()
		send_one()


## Let one industry order a truck now. Null when none can, or enough are on the road.
func send_one() -> IndustryTruckRun:
	if not is_instance_valid(Managers.industries) or not is_instance_valid(Managers.roads) or not is_instance_valid(Managers.vehicles):
		return null
	if Managers.vehicles.hired_trucks.size() >= MAX_TRUCKS:
		return null
	var senders: Array[Industry3D] = []
	var targets: Array[Industry3D] = []
	for view: Industry3D in Managers.industries.storage.get_containers():
		if not is_instance_valid(view) or view.industry == null:
			continue
		# One truck at a time, for the sender and for the target: what is on its way there isn't in its storage yet.
		if not _under_way.any(func(trip: IndustryTruckTrip) -> bool: return trip.sender == view):
			senders.append(view)
		if not _under_way.any(func(trip: IndustryTruckTrip) -> bool: return trip.target == view):
			targets.append(view)

	_refresh_network()
	var orderers: Array[Industry3D] = senders.duplicate()
	for view: Industry3D in targets:
		if not orderers.has(view):
			orderers.append(view)
	while not orderers.is_empty():
		var orderer: Industry3D = draw(orderers)
		if orderer == null:
			return null
		# It first tries to sell what it makes, then to get what it needs.
		var run: IndustryTruckRun = null
		if senders.has(orderer):
			run = IndustryTruckRun.start(IndustryTruckPlanner.trip_for(orderer, targets, _network))
		if run == null and targets.has(orderer):
			run = IndustryTruckRun.start(IndustryTruckPlanner.fetch_for(orderer, senders, _network))
		if run != null:
			var trip: IndustryTruckTrip = run.trip
			_under_way.append(trip)
			run.tree_exiting.connect(func() -> void: _under_way.erase(trip), CONNECT_ONE_SHOT)
			return run
		orderers.erase(orderer)
	return null


## One of `views` at random, by weight; null when none has any money.
func draw(views: Array[Industry3D]) -> Industry3D:
	var total: float = 0.0
	for view: Industry3D in views:
		total += weight(view.industry)
	if total <= 0.0:
		return null
	var left: float = random.randf() * total
	var last: Industry3D = null
	for view: Industry3D in views:
		var share: float = weight(view.industry)
		if share <= 0.0:
			continue
		last = view
		left -= share
		if left < 0.0:
			break
	return last


## How likely an industry is drawn, compared with the others: twice the cash, twice the chance. The rich may well order most
## trucks; whoever nobody drives for is the player's business.
static func weight(industry: IndustryData) -> float:
	return maxf(0.0, industry.wealth)


func _wait() -> float:
	return random.randf_range(MIN_WAIT_MINUTES, MAX_WAIT_MINUTES)


## Building the network takes a moment on a big map, so only when the roads have changed.
func _refresh_network() -> void:
	var roads: Array[RoadData] = Managers.roads.storage.get_all()
	var state := Vector2i(Managers.roads.network_revision, roads.size())
	if state != _network_state:
		_network_state = state
		_network.build(roads)
