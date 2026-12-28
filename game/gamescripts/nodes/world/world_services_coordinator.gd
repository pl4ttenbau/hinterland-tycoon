@icon("res://assets/icons/icon_gears_white.png")
class_name WorldServicesCoordinator extends Node

signal services_initialized()
signal initialization_failed(error: int)
## A map could not be started; `reason` says why in words the player can act on (GameSession shows it).
signal map_loading_failed(map_data: MapData, reason: String)

var is_initialized: bool = false
var _registered_services: Dictionary = {}
## This session's lines. Not a node like the services above, so not in _registered_services.
var _lines: LineStore
## This session's failed passenger trips, made like the lines.
var _unserved_trips: UnservedTrips
## Floating "+DM" texts where money is earned, made in _register_services().
var _income_popups: IncomePopups
## This session's game clock (economy plan 1), made in _register_services(), started in
## _start_services().
var _clock: GameClock
## Sends the industries' own trucks, made in _register_services() like the clock.
var _private_deliveries: PrivateDeliveryService
## Notes how well the residents of each town are supplied, made in _register_services() too.
var _population_consumption: PopulationConsumptionManager
var _connections: Array[Dictionary] = []

@onready var towns: TownPlacer = $Towns
@onready var town_buildings: TownBuildingHolder = $Towns/WorldTownBldPlacer
@onready var rails: RailsLoader = $Infr/Rails
@onready var forks: RailJunctionLoader = $Infr/Rails/RailJunctionLoader
@onready var rail_builder: NewRailBuilder = $Infr/Rails/NewRailBuilder
@onready var stations: StationsHolder = $Infr/Stations
@onready var interchanges: InterchangesLoader = $Infr/Interchanges
@onready var road_stops: RoadStopsLoader = $Infr/RoadStops
@onready var industry_connector: StationIndustriesConnector = $Infr/Stations/StationIndustryConnector
@onready var residence_connector: StationResidencesConnector = $Infr/Stations/StationResidenceConnector
@onready var passenger_spawner: StationGoodsSpawner = $Infr/Stations/StationGoodsSpawner
@onready var passenger_transit: PassengerTransitManager = $Infr/PassengerTransit
@onready var roads: RoadsLoader = $Infr/Roads
@onready var road_exit_connector: RoadIndustryExitConnector = $Infr/Roads/RoadIndustryExitConnector
@onready var tram_tracks: TramTracksLoader = $Infr/TramTracks
@onready var vehicles: VehiclePlacer = $Vehicles
@onready var industries: IndustrySpawner = $Industries
@onready var eraser: EraserManager = $Eraser
@onready var construction: ConstructionManager = $Construction
@onready var prospecting: ProspectingManager = $Prospecting
@onready var depots: DepotLoader = $Depots
@onready var map_spawner: MapSpawner = $LoadedMap
@onready var world_timer: Timer = $LoadedMap/WorldUpdateTimer
@onready var passenger_timer: Timer = $Infr/Stations/StationGoodsSpawner/SpawnPassengersTimer

## GameSession calls this after types are ready. No service discovers dependencies
## during construction or tree entry; every registration precedes every connection.
func initialize() -> Error:
	if self.is_initialized:
		return OK
	if not self.is_node_ready() or not GameTypes.is_initialized:
		return self._fail(ERR_UNCONFIGURED)
	if is_instance_valid(Managers.world_services) and Managers.world_services != self:
		return self._fail(ERR_ALREADY_IN_USE)
	# Stage 1: validate the complete dependency set before publishing anything.
	self._collect_services()
	if not self._has_required_services():
		self._registered_services.clear()
		return self._fail(ERR_UNCONFIGURED)
	# Stage 2: publish dependencies, then connect all session listeners.
	self._register_services()
	self._wire_services()
	# Stage 3: start simulation and announce readiness only after wiring finishes.
	self._start_services()
	return OK

func _collect_services() -> void:
	self._registered_services = {
		&"towns": self.towns, &"town_buildings": self.town_buildings,
		&"rails": self.rails, &"forks": self.forks, &"stations": self.stations,
		&"interchanges": self.interchanges, &"road_stops": self.road_stops,
		&"passenger_transit": self.passenger_transit,
		&"roads": self.roads, &"tram_tracks": self.tram_tracks, &"vehicles": self.vehicles,
		&"industries": self.industries, &"eraser": self.eraser, &"construction": self.construction,
		&"prospecting": self.prospecting, &"depots": self.depots,
		&"map_spawner": self.map_spawner
	}

func _has_required_services() -> bool:
	var required: Array = self._registered_services.values() + [
		self.rail_builder, self.industry_connector, self.residence_connector,
		self.passenger_spawner, self.road_exit_connector,
		self.world_timer, self.passenger_timer
	]
	for service: Node in required:
		if not is_instance_valid(service):
			return false
	return true

## Application services (such as the map-list loader) are not session-owned.
func _register_services() -> void:
	for service_name: StringName in self._registered_services:
		Managers.set(service_name, self._registered_services[service_name])
	Managers.world_services = self
	# A fresh store per session, so a new game starts without the last game's lines.
	self._lines = LineStore.new()
	Managers.lines = self._lines
	self._unserved_trips = UnservedTrips.new()
	Managers.unserved_trips = self._unserved_trips
	# Shows the money earned where it is earned (economy plan 3d); one per session.
	if not is_instance_valid(self._income_popups):
		self._income_popups = IncomePopups.new()
		self._income_popups.name = "IncomePopups"
		self.add_child(self._income_popups)
	# A fresh clock per session: a new game starts at Day 1 again. It stands still until the services
	# start, so loading the map takes no game time.
	if is_instance_valid(self._clock):
		self._clock.queue_free()
	self._clock = GameClock.new()
	self._clock.name = "GameClock"
	self._clock.set_process(false)
	self.add_child(self._clock)
	Managers.clock = self._clock
	# Goes by the clock, so it waits for the start and stands still with it.
	if is_instance_valid(self._private_deliveries):
		self._private_deliveries.queue_free()
	self._private_deliveries = PrivateDeliveryService.new()
	self._private_deliveries.name = "PrivateDeliveries"
	self.add_child(self._private_deliveries)
	if is_instance_valid(self._population_consumption):
		self._population_consumption.queue_free()
	self._population_consumption = PopulationConsumptionManager.new()
	self._population_consumption.name = "PopulationConsumption"
	self.add_child(self._population_consumption)
	# What stops while the world is paused (economy plan 1d); everything else keeps running, see
	# WorldPause. Vehicles, trains, industries and depots' vehicles are children of these.
	WorldPause.mark_simulation([self.vehicles, self.industries, self.passenger_spawner,
		self.passenger_transit, self.world_timer, self._clock, self._income_popups,
		self._population_consumption] as Array[Node])
	self.town_buildings.has_res_bld_types_loaded = GameTypes.is_initialized

func _start_services() -> void:
	self.is_initialized = true
	self._clock.set_process(true)
	self.world_timer.start()
	self.passenger_timer.start()
	# Publish globally before the local signal lets GameSession announce readiness.
	SignalBus.services_initialized.emit()
	self.services_initialized.emit()

#region Session signal wiring
func _wire_services() -> void:
	self.eraser.rails = self.rails
	self.eraser.roads = self.roads
	_wire_world_placement()
	_wire_towns()
	_wire_rails()
	_wire_stops_and_catchments()
	_wire_roads()
	_wire_depots()
	# Passenger configuration precedes the callback that loads and spawns the map.
	self._listen(SignalBus.map_selected, self.passenger_spawner._on_map_selected)
	self._listen(SignalBus.map_selected, self._on_map_selected)

## Preserve map_spawned listener order: towns/houses, rails, roads, industries.
## These callbacks place views; load_map_data separately orders their source data.
func _wire_world_placement() -> void:
	self._listen(SignalBus.map_spawned, self.prospecting.set_world)
	self._listen(SignalBus.map_spawned, self.towns._on_map_spawned)
	self._listen(SignalBus.map_spawned, self.town_buildings._on_map_spawned)
	self._listen(SignalBus.map_spawned, self.rails._on_map_spawned)
	self._listen(SignalBus.map_spawned, self.roads._on_world_spawned)
	self._listen(SignalBus.map_spawned, self.industries._on_terrain_loaded)

func _wire_towns() -> void:
	# How each town's stops serve their passengers (lines 7c).
	self._listen(SignalBus.passengers_boarded, TownSatisfaction.count_boarded)
	self._listen(SignalBus.passengers_gave_up, TownSatisfaction.count_gave_up)
	# Where people wanted to go in vain.
	self._listen(SignalBus.passengers_gave_up, self._unserved_trips.count_gave_up)
	self._listen(SignalBus.trip_failed, self._unserved_trips.count_failed)
	self._listen(SignalBus.res_bld_types_loaded, self.town_buildings._on_res_bld_types_loaded)
	self._listen(self.towns.towns_registered, self.town_buildings._on_map_towns_loaded)

func _wire_rails() -> void:
	self._listen(self.rails.track_storage.line_added, self.forks._on_track_loaded)
	self._listen(SignalBus.rails_spawned, self.forks._on_rails_spawned)
	self._listen(SignalBus.ui_mode_switched, self.rail_builder._on_ui_mode_changed)
	self._listen(SignalBus.rails_spawned, self.residence_connector._on_rails_spawned)
	self._listen(SignalBus.rails_spawned, self.vehicles._on_rails_rails_spawned)

## Catchment connectors wait for both their station and building/industry inputs.
func _wire_stops_and_catchments() -> void:
	self._listen(self.towns.towns_registered, self.interchanges._on_map_towns_loaded)
	self._listen(self.towns.towns_registered, self.stations._on_map_towns_loaded)
	self._listen(self.towns.towns_registered, self.road_stops._on_map_towns_loaded)
	self._listen(SignalBus.stations_loaded, self.stations._on_stations_loaded)
	self._listen(SignalBus.rail_stops_spawned, self.industry_connector._on_rail_stops_spawned)
	self._listen(SignalBus.industries_spawned, self.industry_connector._on_industries_spawned)
	self._listen(SignalBus.stations_loaded, self.residence_connector._on_stations_loaded)
	self._listen(self.interchanges.stops_linked, self.residence_connector._on_stops_linked)
	self._listen(self.interchanges.stops_linked, self.industry_connector._on_stops_linked)
	self._listen(SignalBus.town_buildings_spawned, self.residence_connector._on_residences_placed)

func _wire_roads() -> void:
	self._listen(self.roads.network_changed, self.town_buildings.refresh_road_connections)
	self._listen(self.roads.network_changed, self.road_exit_connector.try_industry_exit_finding)
	self._listen(SignalBus.roads_spawned, self.road_exit_connector._on_roads_spawned)
	self._listen(SignalBus.roads_spawned, self.town_buildings._on_roads_spawned)
	self._listen(SignalBus.roads_spawned, self.tram_tracks._on_roads_spawned)
	self._listen(SignalBus.industries_spawned, self.road_exit_connector._on_industries_spawned)

## Depot definitions load after network data; their views spawn after road/rail views.
func _wire_depots() -> void:
	self._listen(SignalBus.rails_loaded, self.depots._on_rails_loaded)
	self._listen(SignalBus.rails_spawned, self.depots._on_rails_spawned)
	self._listen(SignalBus.roads_loaded, self.depots._on_roads_loaded)
	self._listen(SignalBus.roads_spawned, self.depots._on_roads_spawned)
#endregion

## Hand homes and industries out again among the stations. After a stop or a station building was built or removed.
func reconnect_catchments() -> void:
	self.residence_connector.reassign_all_buildings_to_stations()
	self.industry_connector.has_connected = false
	self.industry_connector.connect_industries()

#region Ordered map loading
func load_map_data(map_key: String) -> Error:
	if not self.is_initialized:
		return ERR_UNCONFIGURED
	if self.stations.is_loaded or self.road_stops.is_loaded:
		return ERR_ALREADY_IN_USE
	# A reason left over from an earlier attempt must not be blamed on this one.
	InterchangesLoader.last_problem = ""
	# Stage 1: interchange parents must exist before either stop domain loads.
	GlobalState.selected_map_name = map_key
	var error: Error = self.interchanges.load_interchanges(map_key)
	if error != OK:
		return error
	# Stage 2: network data also triggers depot-definition loading.
	self.rails.load_rail_tracks()
	self.roads.load_roads()
	# Tram track lies on roads, so it loads right after them.
	error = self.tram_tracks.load_tram_tracks(self.roads.storage, map_key)
	if error != OK:
		return error
	self.depots.load_tram_depots(map_key)
	# Stage 3: validate references, then attach rail and road stops to their parents.
	error = self.interchanges.validate_anchors(self.rails.track_storage, self.roads.storage)
	if error != OK:
		return error
	error = self.stations.load_stops(self.interchanges)
	if error != OK:
		return error
	error = self.road_stops.load_stops(self.interchanges)
	if error != OK:
		return error
	self.interchanges.stops_linked.emit()
	return OK

func _on_map_selected(map_data: MapData) -> void:
	var error: Error = self.load_map_data(map_data.key)
	if error != OK:
		# Say which map and, where a loader knows it, why: the bare error code ("Invalid data") left the
		# player in the empty placeholder world with no hint (2026-12-06). Other loaders log their own
		# reason just before this line.
		var reason: String = InterchangesLoader.last_problem
		push_error("Map \"%s\" can't start, loading stopped before spawning (%s)%s" % [map_data.key, error_string(error),
			": " + reason if not reason.is_empty() else "; see the error above"])
		self.map_loading_failed.emit(map_data, reason if not reason.is_empty() \
			else "%s. The game's log says more." % error_string(error))
		return
	# Stage 4: only validated data may trigger terrain/world-view spawning.
	var problem: String = self.map_spawner.spawn_map(map_data)
	if not problem.is_empty():
		self.map_loading_failed.emit(map_data, problem)
#endregion

#region Listener ownership and cleanup
## Every connection is tracked so detaching the session releases global listeners.
func _listen(source: Signal, callback: Callable) -> void:
	source.connect(callback)
	self._connections.append({"source": source, "callback": callback})

func _fail(error: Error) -> Error:
	self.initialization_failed.emit(error)
	return error

## An unmounted session must stop listening even if its nodes have not been freed.
func _exit_tree() -> void:
	self.is_initialized = false
	if is_instance_valid(eraser):
		eraser.rails = null
		eraser.roads = null
	_disconnect_services()
	_unregister_services()
	_stop_timers()
	# A session left while paused must not leave the next one (or the start menu) paused.
	if is_inside_tree():
		WorldPause.set_paused(get_tree(), false)

func _disconnect_services() -> void:
	for connection: Dictionary in self._connections:
		var source: Signal = connection["source"]
		var callback: Callable = connection["callback"]
		if not source.is_null() and source.is_connected(callback):
			source.disconnect(callback)
	self._connections.clear()

## Clear only registrations still owned by this session.
func _unregister_services() -> void:
	for service_name: StringName in self._registered_services:
		if Managers.get(service_name) == self._registered_services[service_name]:
			Managers.set(service_name, null)
	self._registered_services.clear()
	if Managers.lines == self._lines:
		Managers.lines = null
	self._lines = null
	if Managers.unserved_trips == self._unserved_trips:
		Managers.unserved_trips = null
	self._unserved_trips = null
	if Managers.clock == self._clock:
		Managers.clock = null
	if Managers.world_services == self:
		Managers.world_services = null

func _stop_timers() -> void:
	if is_instance_valid(self._clock):
		self._clock.set_process(false)
	if is_instance_valid(self.world_timer):
		self.world_timer.stop()
	if is_instance_valid(self.passenger_timer):
		self.passenger_timer.stop()

#endregion
