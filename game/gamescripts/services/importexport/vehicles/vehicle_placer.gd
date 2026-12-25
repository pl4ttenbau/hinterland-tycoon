@icon("res://assets/icons/icon_locomotive_white.png")
class_name VehiclePlacer extends Node

@export var rail_containers: Array[RailTrack3D]
@export var trains: Array[Train3D] = []
@export var start_vehicles_spawned: bool = false

## The player's road vehicles. The vehicle list, the lines and scrapping go by this list.
var road_vehicles: Array[RoadVehicle3D] = []
## Trucks the industries have rented for a trip (IndustryTruckRun). Kept apart from the player's, but as solid as they
## are: whatever asks "is something in the way?" has to look at all_road_vehicles().
var hired_trucks: Array[RoadVehicle3D] = []
## User-facing reason for a rejected depot spawn, read by the selection dialog.
var last_road_spawn_error: String = ""
const ROAD_DEPOT_SPAWN_DISTANCE: float = 10.0
## User-facing reason for a rejected tram purchase, read by the tram buy dialog.
var last_tram_spawn_error: String = ""
## A new tram rolls out of its depot by its own length plus this, like a train (SpawnAction).
const TRAM_DEPOT_CLEARANCE_METRES: float = 10.0

#region Initialization
func _check_rails_and_terrain() -> bool:
	if !GlobalState:
		push_warning("Cannot save vehicle in scene: Globals not found")
		return false
	if !rail_containers:
		push_warning("RailContainers not loaded; aboring vehicle creation")
		return false
	return true
	
func load_vehicles():
	var all_loaded: bool = self._check_rails_and_terrain()
	if  !all_loaded: return
	Loggie.info("Globals & rails found: initializing vehicles...")
	self.start_vehicles_spawned = true
#endregion

#region Vehicle Spawning
## Ordered road IDs form a continuous route; no arbitrary branch is chosen at
## intersections. The first road's direction can be reversed explicitly.
func spawn_road_vehicle(type_key: String, road_numbers: Array[int], backwards: bool = false, start_distance: float = -1.0) -> RoadVehicle3D:
	var paths: Array[Path3D] = _resolve_road_paths(road_numbers)
	if paths.is_empty():
		return null
	var vehicle := RoadVehicle3D.of(type_key)
	if vehicle == null:
		return null
	if not vehicle.set_route(paths, backwards):
		vehicle.free()
		return null
	if start_distance > vehicle.route.curve.get_baked_length():
		vehicle.free()
		return null
	_put_on_road(vehicle, start_distance, road_vehicles)
	return vehicle

## Everything that drives on the roads: the player's vehicles and the industries' rented trucks.
func all_road_vehicles() -> Array[RoadVehicle3D]:
	return road_vehicles + hired_trucks

## A truck that `renter` has rented, at road node `from`, in its lane and facing `towards`, another node of the same
## road. It costs the player nothing and is in none of their lists. It stands still until it gets a route. Null when it can't be placed, for example
## because another vehicle stands there.
func spawn_hired_truck(type_key: String, from: RoadNode, towards: RoadNode, renter: OwnerData) -> RoadVehicle3D:
	var paths: Array[Path3D] = _resolve_road_paths([from.parent_line.num])
	if paths.is_empty():
		return null
	var vehicle := RoadVehicle3D.of(type_key)
	if vehicle == null:
		return null
	var backwards: bool = towards.offset() < from.offset()
	if not vehicle.set_route(paths, backwards):
		vehicle.free()
		return null
	# Distances count in the driving direction. Keep the whole truck on the road when the node is one of its ends.
	var length: float = vehicle.route.curve.get_baked_length()
	var room: float = minf(vehicle.dimensions_metres.z * 0.6, length * 0.5)
	var start: float = clampf(length - from.offset() if backwards else from.offset(), room, length - room)
	vehicle.owned_by = renter
	_put_on_road(vehicle, start, hired_trucks)
	# Nothing for the player to load or unload by hand.
	vehicle.inventory_component.remove_from_group(InventoryContainer.GROUP)
	_move_into_lane(vehicle, paths[0])
	if _is_road_spawn_occupied(vehicle):
		vehicle.free()
		return null
	vehicle.clear_route()
	return vehicle

## Into the world and into `list`, which it leaves again by itself when it goes.
func _put_on_road(vehicle: RoadVehicle3D, start_distance: float, list: Array[RoadVehicle3D]) -> void:
	add_child(vehicle)
	_place_road_vehicle_at_path_start(vehicle, start_distance)
	list.append(vehicle)
	vehicle.tree_exiting.connect(func(): list.erase(vehicle), CONNECT_ONE_SHOT)

## From the centre line into the right-hand lane it will drive in (RoadVehicleRoute.lane_offset), so it doesn't slide
## sideways into it when it sets off.
func _move_into_lane(vehicle: RoadVehicle3D, path: Path3D) -> void:
	var lane: float = RoadVehicleRoute.lane_on(path, vehicle.dimensions_metres.x * 0.5)
	var forward: Vector3 = Vector3(vehicle.global_basis.z.x, 0.0, vehicle.global_basis.z.z).normalized()
	vehicle.global_position += forward.cross(Vector3.UP) * lane

## Depot cars are parked until the player enters or a driving path is assigned.
## Distance is measured along the road, not as a straight offset from its node.
func spawn_road_vehicle_at_depot(type_key: String, depot: RoadDepotData) -> RoadVehicle3D:
	last_road_spawn_error = ""
	if depot == null or depot.road_pos not in ["START", "END"]:
		return _reject_road_depot_spawn("This depot has no valid road endpoint.")
	var paths: Array[Path3D] = _resolve_road_paths([depot.road_num])
	if paths.is_empty():
		return _reject_road_depot_spawn("The depot's road is unavailable.")
	var company := CompanyData.current()
	var price: Variant
	if company != null:
		var type := GameTypes.get_veh_type(type_key) as RoadVehicleTypeData
		price = type.get_purchase_price() if type != null else null
		if price == null:
			return _reject_road_depot_spawn("This vehicle has no purchase price.")
		var problem: String = company.spending_error(price)
		if not problem.is_empty():
			return _reject_road_depot_spawn(problem)
	var vehicle: RoadVehicle3D = spawn_road_vehicle(
		type_key, [depot.road_num], depot.road_pos == "END", ROAD_DEPOT_SPAWN_DISTANCE
	)
	if vehicle == null:
		return _reject_road_depot_spawn("Could not spawn: the road must extend at least 10 m from the depot.")
	# Before the occupancy check, which then measures from where the vehicle really stands.
	_move_into_lane(vehicle, paths[0])
	if _is_road_spawn_occupied(vehicle):
		vehicle.free()
		return _reject_road_depot_spawn("Move the vehicle at the spawn point before spawning another.")
	vehicle.clear_route()
	if company != null and not company.spend(price):
		vehicle.free()
		return _reject_road_depot_spawn(company.spending_error(price))
	if company != null:
		vehicle.owned_by = company.as_owner
	return vehicle

## Include pending spawns before the physics server has registered their shapes.
func _is_road_spawn_occupied(candidate: RoadVehicle3D) -> bool:
	for other: RoadVehicle3D in all_road_vehicles():
		if other == candidate or not is_instance_valid(other):
			continue
		var clearance: float = (candidate.dimensions_metres.z + other.dimensions_metres.z) * 0.5 + 0.5
		if candidate.global_position.distance_to(other.global_position) < clearance:
			return true
	return false

func _reject_road_depot_spawn(message: String) -> RoadVehicle3D:
	last_road_spawn_error = message
	return null

## Resolve every ID before constructing a vehicle; missing roads reject the request.
func _resolve_road_paths(road_numbers: Array[int]) -> Array[Path3D]:
	if Managers.roads == null or road_numbers.is_empty():
		return []
	var paths: Array[Path3D] = []
	for road_number: int in road_numbers:
		var road: RoadWay3D = Managers.roads.storage.get_container_by_num(road_number)
		if road == null:
			return []
		paths.append(road.get_path_3d())
	return paths

## Initial placement is the only spawn teleport. Physics owns movement afterward.
## Start far enough along the curve for the rear axle and above its surface.
func _place_road_vehicle_at_path_start(vehicle: RoadVehicle3D, start_distance: float = -1.0) -> void:
	var curve: Curve3D = vehicle.route.curve
	var offset: float = start_distance if start_distance >= 0.0 else minf(vehicle.wheelbase, curve.get_baked_length() * 0.25)
	var pos: Vector3 = curve.sample_baked(offset)
	var forward: Vector3 = curve.sample_baked(offset + 0.1) - curve.sample_baked(offset - 0.1)
	vehicle.global_transform = Transform3D(Basis.looking_at(forward, Vector3.UP, true), pos + Vector3.UP * 0.8)
	vehicle.route.progress = offset

## Buy a tram at a tram depot. It is a one-car Train3D on the tram running tracks (TramTrackNetwork),
## placed on the track leading away from the depot, and rolls out like a train from a rail depot.
## Returns null without spending when the tram can't be placed or paid for (see last_tram_spawn_error).
func spawn_tram_at_depot(type_key: String, depot: TramDepotData) -> Train3D:
	last_tram_spawn_error = ""
	var network: TramTrackNetwork = Managers.tram_tracks.network if is_instance_valid(Managers.tram_tracks) else null
	var start_pos: VehicleStartPos = depot.start_position(network) if depot != null else null
	if start_pos == null or start_pos.start_node() == null:
		return _reject_tram_spawn("This depot has no tram track to leave on.")
	var type := GameTypes.get_veh_type(type_key) as TramVehicleTypeData
	if type == null or not ResourceLoader.exists(type.model_scene_path, "PackedScene"):
		return _reject_tram_spawn("This tram is unavailable.")
	var company := CompanyData.current()
	var price: Variant = type.get_purchase_price()
	if company != null:
		if price == null:
			return _reject_tram_spawn("This tram has no purchase price.")
		var problem: String = company.spending_error(price)
		if not problem.is_empty():
			return _reject_tram_spawn(problem)
	var depot_point: Vector3 = start_pos.start_node().position
	if _is_tram_spawn_occupied(depot_point, type.length_metres):
		return _reject_tram_spawn("Move the tram at the depot before buying another.")
	if company != null and not company.spend(price):
		return _reject_tram_spawn(company.spending_error(price))
	var train: Train3D = spawn_train(type_key, start_pos)
	if company != null:
		train.owned_by = company.as_owner
	train.movement.place_vehicles()
	train.movement.start_rollout(train.length_in_m() + TRAM_DEPOT_CLEARANCE_METRES)
	return train

## Whether a vehicle of any train stands closer to the depot exit than a tram length (both halves).
func _is_tram_spawn_occupied(depot_point: Vector3, tram_length: float) -> bool:
	for train: Train3D in trains:
		if not is_instance_valid(train):
			continue
		for vehicle: RailVehicle3D in train.vehicles:
			var clearance: float = (tram_length + vehicle.vehicle_obj.veh_type.length_metres) * 0.5 + 0.5
			if vehicle.global_position.distance_to(depot_point) < clearance:
				return true
	return false

func _reject_tram_spawn(message: String) -> Train3D:
	last_tram_spawn_error = message
	return null

func spawn_train(veh_type_key: String, start_pos: VehicleStartPos) -> Train3D:
	var train3d := Train3D.of(veh_type_key, start_pos)
	if train3d == null:
		return null
	register_train(train3d)
	return train3d

func register_train(train3d: Train3D) -> void:
	train3d.num = Train3D._next_train_num()
	train3d.name = "Train_%d" % train3d.num
	add_child(train3d)
	GlobalState.trains.append(train3d)
	trains.append(train3d)
	train3d.tree_exiting.connect(unregister_train.bind(train3d), CONNECT_ONE_SHOT)

func unregister_train(train3d: Train3D) -> void:
	GlobalState.trains.erase(train3d)
	trains.erase(train3d)
#endregion

#region Callbacks
func _on_rails_rails_spawned(containers: Array[RailTrack3D]) -> void:
	Loggie.info("Rails spawned; initializing vehicles ...")
	self.rail_containers = containers
	load_vehicles()
#endregion
