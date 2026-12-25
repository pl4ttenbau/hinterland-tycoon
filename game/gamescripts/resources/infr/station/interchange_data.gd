@icon("res://assets/icons/icon_station_white.png")
class_name InterchangeData extends GameEntityData

## Room without any building: this many passengers and as many units of cargo.
const DEFAULT_INVENTORY_CAPACITY: float = 60.0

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
## What the buildings of this station do for it, one entry per building; they add up. Change it with add_benefit() and
## remove_benefit(), which keep the room in the inventory in step.
var benefits: Array[StationBenefit] = []

#region Buildings
func add_benefit(benefit: StationBenefit) -> void:
	benefits.append(benefit)
	_apply_room()

## For a building that is torn down. Goods and people that no longer find room stay; only nothing new comes in until
## there is room again.
func remove_benefit(benefit: StationBenefit) -> void:
	benefits.erase(benefit)
	_apply_room()

## How long passengers wait here on average before they give up, in seconds of world time (PassengerPatience).
func patience_seconds() -> float:
	var total: float = GameConstants.PASSENGER_PATIENCE_SECONDS
	for benefit: StationBenefit in benefits:
		total += benefit.patience_seconds
	return total

func _apply_room() -> void:
	var passengers: float = 0.0
	var cargo: float = 0.0
	for benefit: StationBenefit in benefits:
		passengers += benefit.passenger_room
		cargo += benefit.cargo_room
	inventory.extra_passengers = passengers
	inventory.extra_cargo = cargo
#endregion

## Catchment is the union of physical stops, not a radius around a centroid.
func reachable_stops(position: Vector3, radius: float = 200.0) -> Array[AbstractStation]:
	var result: Array[AbstractStation] = []
	for stop: AbstractStation in stops:
		if position.distance_squared_to(stop.position) <= radius * radius:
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

static func is_valid_num(value: Variant) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) \
		and is_finite(float(value)) and value >= 0 and value == int(value)
