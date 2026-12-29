@icon("res://assets/icons/nodes_3d/icon_locomotive.svg")
class_name Train3D extends InventoryEntity3D

const EMPTY_SCENE_PATH = "res://scenes/subscenes/vehicle/train_3d.tscn"

signal on_vehicle_added(veh3d: RailVehicle3D)
## The consist changed: a vehicle was added (spawning) or the consist rebuilt (TrainCoupling: coupling
## or splitting); vehicles, their order, facing or the train's direction may have changed.
## The lamps (VehicleLightsControl) follow it.
signal consist_changed
signal player_driving_changed

static var _last_train_num: int = 0

@export var num: int

@export var train_obj: TrainData:
	get(): return self.entity as TrainData
	set(value):
		self.entity = value

@export var vehicles: Array[RailVehicle3D] = []
@export var locomotive: RailVehicle3D

## The train scene wires its movement controller before factory setup or scene insertion.
@export var movement: TrainMovement

@export var current_station: StationCatchmentArea

## Automatic route (trams: tram routes step 4; railway trains: train routing step 4b): the editable
## plan, and the executor driving a frozen copy of it.
@export var route_plan: RoutePlan = RoutePlan.new()
## TramPlanExecutor for a tram, TrainPlanExecutor for a railway train. Made on first use, once the
## locomotive is known (scene setup adds the vehicles after the train itself exists).
var plan_execution: AbstractRailPlanExecutor:
	get():
		if _plan_execution == null:
			_plan_execution = TramPlanExecutor.new() if self.locomotive is TramVehicle3D else TrainPlanExecutor.new()
		return _plan_execution
var _plan_execution: AbstractRailPlanExecutor = null
## The transit line this vehicle runs on (TransitLine.num), 0 for its own route. Set and cleared by
## LineAssignment only, which also gives the vehicle a copy of the line's plan.
@export var line_num: int = 0
## What it earned and what its cargo cost.
var account := TransportAccount.new()
## The player sits in the train and drives it by hand (PlayerControl). Automatic route driving pauses
## meanwhile and resumes from wherever the player leaves the train.
var player_driving: bool = false:
	set(value):
		if player_driving != value:
			player_driving = value
			player_driving_changed.emit()

## Whose train it is: its locomotive's owner, or its first vehicle's when it has none. Setting it goes for all its
## vehicles (VehicleData.owned_by).
var owned_by: OwnerData:
	set(value):
		for vehicle: RailVehicle3D in vehicles:
			vehicle.vehicle_obj.owned_by = value
	get():
		var leading: RailVehicle3D = locomotive
		if not is_instance_valid(leading) and not vehicles.is_empty():
			leading = vehicles.front()
		return leading.vehicle_obj.owned_by if is_instance_valid(leading) and leading.vehicle_obj != null else null

static func _next_train_num() -> int:
	Train3D._last_train_num += 1
	return Train3D._last_train_num

#region Initialization
## Scene instantiation has created the children, but no runtime dependency is used yet.
func _notification(what: int) -> void:
	if what == NOTIFICATION_SCENE_INSTANTIATED:
		self.movement = self.get_node("TrainMovement")
		self.movement.configure(self)

static func of(_veh_type_key: String, _start_pos: VehicleStartPos) -> Train3D:
	var definition: VehicleTypeData = GameTypes.get_veh_type(_veh_type_key)
	if definition is RailVehicleTypeData and not definition.spawn_error().is_empty():
		return null
	var inst: Train3D = load(EMPTY_SCENE_PATH).instantiate()
	inst.spawn_locomotive(VehicleData.of(_veh_type_key), _start_pos)
	inst.movement.init_segment_path()
	return inst

#endregion

func set_player_driving(enabled: bool) -> void:
	self.player_driving = enabled

## Movement runs first (its physics priority is one lower), so the executor sees this tick's position.
func _physics_process(_delta: float) -> void:
	self.plan_execution.tick(self)

#region Inventory access
## Where the train's inventory is reached (InventoryEndpoint.access_point_of()): its middle vehicle, as
## a train stands centred at a stop (RailStopPlaces) and the stop's reach is measured from there; a long
## train's locomotive may stand beyond it (train routing step 7). For a tram or a single railcar that is
## the vehicle itself. The Train3D root stays at the world origin while the vehicles move.
func inventory_access_point() -> Node3D:
	var middle: RailVehicle3D = vehicles[vehicles.size() / 2] if not vehicles.is_empty() else null
	if is_instance_valid(middle):
		return middle
	return locomotive if is_instance_valid(locomotive) else self

## The train's name in inventory lists.
func inventory_label() -> String:
	return "Train %d" % num
#endregion

#region Vehicle Spawning
func spawn_locomotive(veh_data: VehicleData, start_pos: VehicleStartPos):
	if veh_data.veh_type is RailVehicleTypeData and not veh_data.veh_type.spawn_error().is_empty():
		return
	self.train_obj = TrainData.of(veh_data)
	self.movement.direction = start_pos.dir
	# load vehicle 
	self.add_vehicle(RailVehicle3D.of_vehicle_obj(veh_data, self), true)
	# set starting node
	self.movement.last_node = start_pos.start_node()
	_spawn_required_tender(veh_data)

func spawn_wagon(veh_data: VehicleData):
	if veh_data.veh_type is RailVehicleTypeData and not veh_data.veh_type.spawn_error().is_empty():
		return
	self.train_obj.append_vehicle(veh_data)
	self.add_vehicle(RailVehicle3D.of_vehicle_obj(veh_data, self), false)
	_spawn_required_tender(veh_data)

func _spawn_required_tender(veh_data: VehicleData) -> void:
	var definition := veh_data.veh_type as RailVehicleTypeData
	if definition == null or definition.mandatory_tender_key.is_empty():
		return
	var tender := VehicleData.of(definition.mandatory_tender_key)
	self.train_obj.append_vehicle(tender)
	self.add_vehicle(RailVehicle3D.of_vehicle_obj(tender, self), false)

func add_vehicle(veh3d: RailVehicle3D, is_locomotive: bool = false):
	veh3d.train3d = self
	var num_in_train: int = self.vehicles.size()
	veh3d.num_in_train = num_in_train
	self.vehicles.append(veh3d)
	if is_locomotive: 
		self.locomotive = veh3d
	veh3d.offset_to_first = vehicles[num_in_train - 1].offset_to_first \
		+ veh3d.calc_offset_to_previous(num_in_train) if num_in_train > 0 else 0.0
	$TrainVehicles.add_child(veh3d)
	self.refresh_capacity()
	self.on_vehicle_added.emit(veh3d)
	self.consist_changed.emit()

## Retain the actual vehicles, including their models, cameras and collision bodies.
func replace_consist(ordered: Array[RailVehicle3D]) -> void:
	vehicles = ordered
	if locomotive not in vehicles:
		locomotive = null
		for vehicle: RailVehicle3D in vehicles:
			if vehicle.vehicle_obj.veh_type.is_locomotive():
				locomotive = vehicle
				break
	var data: Array[VehicleData] = []
	var container: Node = $TrainVehicles
	var offset: float = 0.0
	for index: int in range(vehicles.size()):
		var vehicle: RailVehicle3D = vehicles[index]
		vehicle.num_in_train = index
		if vehicle.get_parent() != container:
			var pose: Transform3D = vehicle.global_transform
			vehicle.get_parent().remove_child(vehicle)
			vehicle.train3d = self
			container.add_child(vehicle, true)
			vehicle.global_transform = pose
		offset += vehicle.calc_offset_to_previous(index)
		vehicle.offset_to_first = offset
		container.move_child(vehicle, index)
		data.append(vehicle.vehicle_obj)
	var engine: VehicleData = locomotive.vehicle_obj if locomotive != null else null
	train_obj.replace_consist(data, engine)
	self.refresh_capacity()
	self.consist_changed.emit()

#endregion

#region Capacity
## A train has one inventory for the whole consist. It holds what its vehicles can carry together:
## the sum of their catalog capacities, and only their goods categories (like a road vehicle's
## inventory). Recomputed whenever the consist changes. A lone locomotive carries nothing.
## Stock already on board is never removed here; coupling and splitting check the new capacity first
## (TrainCoupling), and a category that no vehicle carries any more only stops further loading.
func refresh_capacity() -> void:
	var container: InventoryContainer = InventoryContainer.find_on(self)
	if container == null:
		return
	container.capacity_override = Train3D.capacity_of(self.vehicles)
	var categories: Array[GoodsType.ResourceCategory] = []
	for vehicle: RailVehicle3D in self.vehicles:
		var capacity: GoodsCapacity = Train3D._capacity_of_vehicle(vehicle)
		if capacity != null and capacity.goods_cat not in categories:
			categories.append(capacity.goods_cat)
	container.accepted_categories = categories

## What these vehicles can carry together, from their catalog capacities.
static func capacity_of(consist: Array[RailVehicle3D]) -> float:
	var total: float = 0.0
	for vehicle: RailVehicle3D in consist:
		var capacity: GoodsCapacity = Train3D._capacity_of_vehicle(vehicle)
		if capacity != null:
			total += capacity.amount
	return total

## What the goods and passengers on board weigh, in kilograms.
func load_kg() -> float:
	var container: InventoryContainer = InventoryContainer.find_on(self)
	if container == null or container.inventory == null:
		return 0.0
	return 1000.0 * (container.inventory.used_capacity(true) * GameConstants.PASSENGER_TONNES
		+ container.inventory.used_capacity(false) * GameConstants.CARGO_UNIT_TONNES)

static func _capacity_of_vehicle(vehicle: RailVehicle3D) -> GoodsCapacity:
	if not is_instance_valid(vehicle) or vehicle.vehicle_obj == null or vehicle.vehicle_obj.veh_type == null:
		return null
	return vehicle.vehicle_obj.veh_type.capacity
#endregion

#region Size Getters
func count() -> int:
	return self.vehicles.size()

func length_in_m() -> float:
	var total_length: float = 0.0
	for attached_veh: RailVehicle3D in self.vehicles:
		if attached_veh.vehicle_obj && attached_veh.vehicle_obj.veh_type:
			total_length += attached_veh.vehicle_obj.veh_type.length_metres
	return total_length
#endregion

#region Node Children Getters
func get_static_body() -> StaticBody3D: return self.get_child(0)

func get_cam() -> Camera3D:
	if not is_instance_valid(locomotive):
		return null
	var model_cam: Camera3D = self.locomotive.find_child("Camera3D", true)
	if !model_cam: Loggie.error("Cannot find camera in vehicle model \"%s\"" % self.locomotive.name)
	return model_cam

#endregion
