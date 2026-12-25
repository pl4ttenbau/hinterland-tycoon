@icon("res://assets/icons/icon_good_white.png")
## Spawns passengers at stops on a timer and, on the same tick, clears those who arrived and lets
## those who waited too long go home (lines plan 7b, PassengerPatience).
class_name StationGoodsSpawner extends Node

@export var has_map_selected: bool = false

var passenger_planner := PassengerTripPlanner.new()
## Random draws for who gives up; seeded from the clock, as giving up needs no repeatable game.
var _patience_rng := RandomNumberGenerator.new()
## World time (GameClock.world_seconds) of the last patience check; negative before the first.
var _patience_checked: float = -1.0

func _ready() -> void:
	$SpawnPassengersTimer.timeout.connect(_on_passenger_spawn_tick)
	_patience_rng.randomize()

## One attempt per existing timer tick. Failed plans create no passenger and are
## not retried, so unconnected destinations retain their intended discard chance; they are announced
## on SignalBus.trip_failed (UnservedTrips counts them).
func spawn_rnd_passenger() -> bool:
	if not has_map_selected or GlobalState.loaded_map == null:
		return false
	passenger_planner.refresh(GlobalState.res_bld_containers)
	var request: PassengerSpawnRequest = passenger_planner.plan()
	if spawn_passenger(request):
		return true
	var reason: UnservedTrip.Reason = passenger_planner.failure
	if request != null and _is_full(request.origin_stop):
		reason = UnservedTrip.Reason.STOP_FULL
	if reason != UnservedTrip.Reason.NONE:
		SignalBus.trip_failed.emit(passenger_planner.origin, passenger_planner.destination, reason)
	return false

## Whether `stop` takes passengers but has no room for one more.
func _is_full(stop: AbstractStation) -> bool:
	var view: InventoryEntity3D = stop.get_inventory_view()
	var component: InventoryContainer = InventoryContainer.find_on(view) if is_instance_valid(view) else null
	return component != null and component.accepts(&"passenger") and component.free_capacity(&"passenger") < 1

## Add one passenger to origin stock, tagged with the destination interchange.
func spawn_passenger(request: PassengerSpawnRequest) -> bool:
	if request == null or request.origin_stop == null or request.destination_interchange == null:
		return false
	var destination: InterchangeData = request.destination_interchange
	if request.origin_stop.num < 0 or request.origin_stop.interchange == null or destination.num < 0:
		return false
	if request.origin_stop.interchange.num == destination.num:
		return false
	var origin: InventoryEntity3D = request.origin_stop.get_inventory_view()
	if not is_instance_valid(origin) or not origin.is_inside_tree() or not _has_live_stop(destination):
		return false
	var component: InventoryContainer = InventoryContainer.find_on(origin)
	if component == null or not component.accepts(&"passenger") or component.free_capacity(&"passenger") < 1:
		return false
	return component.get_inventory().change_stack(&"passenger", destination.num, 1)

func _has_live_stop(interchange: InterchangeData) -> bool:
	for stop: AbstractStation in interchange.stops:
		var view: InventoryEntity3D = stop.get_inventory_view()
		if is_instance_valid(view) and view.is_inside_tree():
			return true
	return false

func _on_passenger_spawn_tick() -> void:
	if has_map_selected and is_instance_valid(Managers.interchanges):
		_remove_arrived_passengers()
		_lose_patience()
	spawn_rnd_passenger()

## Let waiting passengers give up for the world time since the last check. Measured on the game
## clock, not the timer's wait time: a paused world stops the timer anyway, but a faster clock later
## (economy 1e) must make passengers give up faster as well. The first check only starts the count.
func _lose_patience() -> void:
	var now: float = LineSpacing.now()
	var seconds: float = now - _patience_checked if _patience_checked >= 0.0 else 0.0
	_patience_checked = now
	if seconds > 0.0:
		send_home(Managers.interchanges.interchanges, Managers.passenger_transit, seconds, _patience_rng)

## Passengers waiting at `interchanges` give up over `seconds` of world time (PassengerPatience), later where the
## station has buildings (InterchangeData.patience_seconds()):
## each row loses its share, drawn with `rng`, in one transaction per interchange. Exempt are those
## whose only way to their target is a line without vehicles (PassengerPatience.protected(), needs
## `transit`; without it nobody is exempt). Passengers on board are not in interchange stock, so they
## never give up. Every row that loses someone is announced on SignalBus.passengers_gave_up.
## Returns how many went home in all.
static func send_home(interchanges: Array[InterchangeData], transit: PassengerTransitManager, seconds: float, rng: RandomNumberGenerator) -> int:
	var full: TransitNetwork = transit.network() if is_instance_valid(transit) else null
	var running: TransitNetwork = transit.running_network() if is_instance_valid(transit) else null
	var total: int = 0
	for interchange: InterchangeData in interchanges:
		var stock: GoodsInventory = interchange.inventory if interchange != null else null
		if stock == null:
			continue
		var gone: Array[Array] = []
		var transaction := GoodsTransaction.new()
		for row: InventoryStack in stock.stacks(true):
			var target: int = row.destination_interchange
			if target < 0 or target == interchange.num or PassengerPatience.protected(full, running, interchange.num, target):
				continue
			var leaving: int = PassengerPatience.leaving(roundi(row.amount), seconds, rng, interchange.patience_seconds())
			if leaving > 0:
				transaction.change(stock, row.good_key, target, -leaving)
				gone.append([target, leaving])
		if gone.is_empty():
			continue
		if not transaction.transact():
			continue # Nothing was changed; nobody counts as gone.
		for entry: Array in gone:
			total += entry[1]
			SignalBus.passengers_gave_up.emit(interchange, entry[0], entry[1])
	return total

## Older unloads and trips between stops in one interchange could leave
## passengers waiting at their destination. Clear those batches in place.
func _remove_arrived_passengers() -> void:
	for interchange: InterchangeData in Managers.interchanges.interchanges:
		var stock: GoodsInventory = interchange.inventory
		if stock == null:
			continue
		# All batches cleared here in one transaction: one announcement, none when there were none.
		var transaction := GoodsTransaction.new()
		for batch: InventoryStack in stock.stacks(true):
			if batch.destination_interchange == interchange.num:
				transaction.change(stock, batch.good_key, interchange.num, -batch.amount)
		transaction.transact()

func _on_map_selected(_selected_map: MapData) -> void:
	has_map_selected = true
