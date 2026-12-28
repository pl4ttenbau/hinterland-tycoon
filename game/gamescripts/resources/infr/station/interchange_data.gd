@icon("res://assets/icons/icon_station_white.png")
class_name InterchangeData extends GameEntityData

## Room without any building: this many passengers and as many units of cargo.
const DEFAULT_INVENTORY_CAPACITY: float = 60.0
## A station of bus and tram stops only, without a platform, has room for fewer passengers (user, 2026-12-25): the small
## shelter fills up, which makes a station house worth it.
const ROAD_STOP_PASSENGERS: float = 30.0

@export var interchange_name: String
@export var town_num: int = -1
@export var town_name: String

## The name the GUI shows, with the town: "Wernigerode-HBF" (see StationNames).
func display_name() -> String:
	return StationNames.full(town_name, interchange_name)
@export var connected_town: TownData
@export var stops: Array[AbstractStation] = []
@export var connections: StationConnections = StationConnections.new(self)
## Every stop in this interchange accesses this same stock and capacity.
@export var inventory: GoodsInventory
## What the buildings of this station do for it, one entry per building; they add up, except for extra_reach().
## Change it with add_benefit() and remove_benefit(), which keep the room in the inventory in step (update_room()).
var benefits: Array[StationBenefit] = []
## The player's choice in the station window; it counts once _sharing_chosen is set (share_room()).
var _sharing: bool = false
var _sharing_chosen: bool = false

#region Buildings
func add_benefit(benefit: StationBenefit) -> void:
	benefits.append(benefit)
	update_room()

## For a building that is torn down. Goods and people that no longer find room stay; only nothing new comes in until
## there is room again.
func remove_benefit(benefit: StationBenefit) -> void:
	benefits.erase(benefit)
	update_room()

## How long passengers wait here on average before they give up, in seconds of world time (PassengerPatience).
func patience_seconds() -> float:
	var total: float = GameConstants.PASSENGER_PATIENCE_SECONDS
	for benefit: StationBenefit in benefits:
		total += benefit.patience_seconds
	return total

## How much further the platforms reach thanks to the buildings, in metres: homes, or with `cargo` industries. Only the
## best building counts, or a few cheap huts would cover a town again (user, 2026-12-28).
func extra_reach(cargo: bool) -> float:
	var best: float = 0.0
	for benefit: StationBenefit in benefits:
		best = maxf(best, benefit.cargo_reach if cargo else benefit.passenger_reach)
	return best

## Whether each good needed here gets an equal share of the room for cargo, so that no good can take it all. Until the
## player chooses: only where nothing but shops needs goods. A shop sells many goods slowly, while a power plant next to
## it needs far more coal than an equal share.
func shares_room() -> bool:
	return _sharing if _sharing_chosen else connections.supplies_only_shops()

## The player's choice. What is already here stays, also above its share: it is used up in time, and nothing new of it
## comes in until then. The other goods still come in, see GoodsInventory.room_for().
func share_room(on: bool) -> void:
	_sharing = on
	_sharing_chosen = true
	update_room()

## Work out the room from the stops, buildings and industries again. Also called when a stop joins or leaves
## (InterchangesLoader).
func update_room() -> void:
	var has_platform: bool = stops.any(func(stop: AbstractStation) -> bool: return stop is RailStationData)
	inventory.passenger_limit = INF if has_platform or stops.is_empty() else ROAD_STOP_PASSENGERS
	var passengers: float = 0.0
	var cargo: float = 0.0
	for benefit: StationBenefit in benefits:
		passengers += benefit.passenger_room
		cargo += benefit.cargo_room
	inventory.extra_passengers = passengers
	inventory.extra_cargo = cargo
	inventory.shares.clear()
	if not shares_room():
		return
	var goods: Array[StringName] = connections.goods_to_share()
	for key: StringName in goods:
		inventory.shares[key] = inventory.capacity() / goods.size()
#endregion

## Catchment is the union of physical stops, not a radius around a centroid: every stop has its own reach().
## For a home at `position`, or with `cargo` an industry. Nearest first.
func reachable_stops(position: Vector3, cargo: bool) -> Array[AbstractStation]:
	var result: Array[AbstractStation] = []
	for stop: AbstractStation in stops:
		if position.distance_squared_to(stop.position) <= stop.reach(cargo) ** 2:
			result.append(stop)
	result.sort_custom(func(a: AbstractStation, b: AbstractStation) -> bool:
		var da: float = position.distance_squared_to(a.position)
		var db: float = position.distance_squared_to(b.position)
		return a.num < b.num if is_equal_approx(da, db) else da < db)
	return result

func _init() -> void:
	super(EnumEntityType.INTERCHANGE)
	inventory = GoodsInventory.new()
	inventory.amount_max = DEFAULT_INVENTORY_CAPACITY
	connections.industries_changed.connect(update_room)

static func is_valid_num(value: Variant) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) \
		and is_finite(float(value)) and value >= 0 and value == int(value)
