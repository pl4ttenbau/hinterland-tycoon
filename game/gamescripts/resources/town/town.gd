@tool
@icon("res://assets/icons/icon_town_white.png")
class_name TownData extends GameEntityData

const BUIDLING_BLOCKAGE_RADIUS = 20.0

signal town_name_changed(new_name: String)
signal buildings_changed()

#region Properties
@export var town_name: String:
	set(value):
		town_name = value
		self.town_name_changed.emit(value)
	get():
		return town_name

@export var pos_xz: Vector2
@export var is_minor: bool = false

## The town's money, in DM: half of what the shops earn on its residents (ShopCustomers), and taxes.
@export_storage var wealth: float = 0.0

@export var autogenerate_houses: bool = false
@export_storage var res_bld_containers: Array[Residence3D] = []

@export_storage var stations: Array[AbstractStation] = []
@export_storage var station_blds_assigned: bool = false

## How this town's stops serve their passengers this session (lines plan 7c; not saved, like lines).
## Counted by TownSatisfaction: passengers who boarded a vehicle at one of its stops, and passengers who
## gave up waiting there (PassengerPatience). Both count everyone at those stops, people changing
## there included: it measures the service at the town's stops, which is what the player can fix.
var picked_up: int = 0
var gave_up: int = 0

## Share of passengers at this town's stops who were picked up rather than giving up, 0 to 1; -1 while
## nobody has done either yet (no service to judge).
func satisfaction() -> float:
	var total: int = picked_up + gave_up
	return float(picked_up) / total if total > 0 else -1.0

## What the residents wanted to buy and what they got, over the last game day or so (PopulationConsumptionManager).
var supply := TownSupply.new()

## How happy the residents are, 0 to 1: half transport (satisfaction()), half shopping (supply). What can't be judged yet
## is left out; -1 while neither can. The taxes depend on it (collect_taxes()).
func happiness() -> float:
	var transport: float = satisfaction()
	var goods: float = supply.share()
	if transport < 0.0 or goods < 0.0:
		return maxf(transport, goods)
	return (transport + goods) / 2.0

#region Wealth
## What every resident pays in a game day, in DM, when the town is perfectly happy (user, 2026-12-27).
const TAX_PER_RESIDENT: float = 0.30
## With this much money per resident, in DM, a town counts as rich.
const RICH_PER_RESIDENT: float = 5.0

## Where the wealth came from in the last day.
var budget := TownBudget.new()

## `amount` DM come in from `source` (TownBudget.TAXES or SHOPS).
func earn(amount: float, source: StringName) -> void:
	wealth += amount
	budget.note(source, amount, GoodsWaiting.now_minutes())

## `days` game days have passed: everyone pays taxes. The happier they are, the more; a town nobody serves gets nothing, so
## that it can't become rich by itself. Returns how much came in.
func collect_taxes(days: float) -> float:
	var taxes: float = TAX_PER_RESIDENT * population() * maxf(0.0, happiness()) * maxf(0.0, days)
	earn(taxes, TownBudget.TAXES)
	return taxes

## How rich the town is for its size, from 0 (no money) to 1 (rich). A town that grows becomes a bit poorer by that.
func prosperity() -> float:
	var residents: int = population()
	return clampf(wealth / (RICH_PER_RESIDENT * residents), 0.0, 1.0) if residents > 0 else 0.0
#endregion

@export_group("Town Center")
## Persistent road ID. -1 leaves the center unassigned.
@export var center_road_num: int = -1
## Zero-based index of a crossing node on that road. -1 leaves it unassigned.
@export var center_node_index: int = -1
#endregion

static var last_town_num: int = 0

func _init():
	super(EnumEntityType.TOWN)
	# A newly instantiated map starts with its own town data, including wealth.
	resource_local_to_scene = true
	# assign town num
	self.num = TownData.last_town_num
	TownData.last_town_num += 1

#region Constructors
static func of(_name: String, _pos2: Vector2, _minor: bool = false,
		_autogenerate_houses: bool = false) -> TownData:
	var instance := TownData.new()
	instance.town_name = _name
	instance.pos_xz = _pos2
	instance.is_minor = _minor
	instance.autogenerate_houses = _autogenerate_houses
	return instance
	
static func with_num(_town_num: int) -> TownData:
	var instance := TownData.new()
	instance.num = _town_num
	return instance
#endregion

#region Buildings
func add_res_bld(outer_res_bld: Residence3D):
	self.res_bld_containers.append(outer_res_bld)
	GlobalState.res_bld_containers.append(outer_res_bld)
	self.buildings_changed.emit()
	
## How many people live in this town: everyone in its houses. There is no figure of its own, so a town grows
## by getting more or bigger houses, and with them more passengers (PassengerTripPlanner).
func population() -> int:
	return _residents(self.res_bld_containers)

## Share of the town's people whose house has a station in reach, 0 to 1; -1 when nobody lives here.
func connected_share() -> float:
	var everyone: int = population()
	if everyone == 0:
		return -1.0
	var connected: Array[Residence3D] = []
	for house: Residence3D in self.res_bld_containers:
		if is_instance_valid(house) and house.res_bld_obj != null and house.res_bld_obj.connected_interchange != null:
			connected.append(house)
	return float(_residents(connected)) / everyone

## The people in `houses`; houses without data (not loaded yet) are empty.
static func _residents(houses: Array[Residence3D]) -> int:
	var count: int = 0
	for house: Residence3D in houses:
		if is_instance_valid(house) and house.res_bld_obj != null:
			count += house.res_bld_obj.population()
	return count

func has_bld_around(check_pos: Vector3) -> bool:
	for outer_res_bld: Residence3D in self.res_bld_containers:
		var dist_to := outer_res_bld.position.distance_to(check_pos)
		if dist_to <= BUIDLING_BLOCKAGE_RADIUS: return true
	# Loggie.warn("Pos %v blocked by building in town %s" % [check_pos, self.town_name])
	return false
#endregion

#region Stations
func connect_new_station(station: AbstractStation):
	if not self.stations.has(station):
		self.stations.append(station)
#endregion

#region Helper-Methods
## Resolve against supplied map roads, without coupling authoring data to managers.
## Invalid, removed, or non-crossing references have no center; no origin fallback.
func get_center_node(roads: Array[RoadData]) -> RoadNode:
	if self.center_road_num < 0 or self.center_node_index < 0:
		return null
	for road: RoadData in roads:
		if road == null or road.num != self.center_road_num:
			continue
		if self.center_node_index >= road.nodes.size():
			return null
		var node: RoadNode = road.nodes[self.center_node_index]
		if node == null or node.cross == null or node.cross.connecting_roads.is_empty():
			return null
		return node
	return null

func _to_string():
	return "<Town %s>" % self.town_name
	
static func get_town_by_num(_num: int) -> TownData:
	var found: TownData = Managers.towns.storage.get_by_num(_num)
	if !found: Loggie.error("Cannot get town with num %d" % _num)
	return found
	
func get_initial_bld_count() -> int:
	if self.is_minor: return 3
	else: return 5
#endregion
