## What a train in the composition dialog will be like: its length, top speed and room, and how well its locomotives
## pull it. Worked out from the catalog with the same physics the train drives with later (TrainDynamics), so the
## dialog promises nothing the train can't do. Always for the full train: that is when it matters.
class_name TrainFigures extends RefCounted

## A train that takes longer than this to get up to speed is called slow, in seconds.
const SLOW_START_SECONDS: float = 120.0
## Below this share of its top speed a train counts as too heavy for it. Not 1: a few km/h less are no problem.
const TOP_SPEED_SHARE: float = 0.95
## The hill of uphill_kmh, in per mille: steep, but common on branch lines. That is the slope trains feel
## (TrainMovement.get_slope_permille()); on the map such a hill has 38, about the middle of the Harz railways.
const HILL_PERMILLE: float = 25.0

var length_metres: float = 0.0
## Limit of the slowest vehicle, in km/h.
var top_speed_kmh: float = 0.0
## What the locomotives reach with this train on level track, in km/h: the top speed, or less if it is too heavy.
var reached_kmh: float = 0.0
## The same on a hill of HILL_PERMILLE.
var uphill_kmh: float = 0.0
## Time to get (nearly) as fast as that, in seconds.
var start_seconds: float = 0.0
var has_motor: bool = false
var seats: int = 0
## Everything else than passengers, in units of goods.
var cargo_units: int = 0


## `vehicles` with their tenders: TrainVehicleListDto.purchase_rows().
static func of(vehicles: Array[TrainVehicleDto]) -> TrainFigures:
	var figures := TrainFigures.new()
	var types: Array[VehicleTypeData] = []
	for vehicle: TrainVehicleDto in vehicles:
		var type: VehicleTypeData = vehicle.veh_type_obj
		types.append(type)
		figures.length_metres += type.length_metres
		if type.capacity == null:
			continue
		if type.capacity.goods_cat == BaseGoodsType.ResourceCategory.PASSENGER:
			figures.seats += type.capacity.amount
		else:
			figures.cargo_units += type.capacity.amount
	var dynamics: TrainDynamics = TrainDynamics.of_types(types)
	dynamics.add_load(1000.0 * (figures.seats * GameConstants.PASSENGER_TONNES + figures.cargo_units * GameConstants.CARGO_UNIT_TONNES))
	var reached_mps: float = dynamics.reachable_speed()
	figures.has_motor = dynamics.has_motor
	figures.top_speed_kmh = RailPhysics.mps_to_kmh(dynamics.max_speed_mps)
	figures.reached_kmh = RailPhysics.mps_to_kmh(reached_mps)
	figures.uphill_kmh = RailPhysics.mps_to_kmh(dynamics.reachable_speed(HILL_PERMILLE))
	figures.start_seconds = dynamics.seconds_to_speed(reached_mps * TOP_SPEED_SHARE)
	return figures


## "45 m · 25 km/h · 90 seats · 28 cargo units"; seats and cargo only if there is room for them.
func summary() -> String:
	var parts: PackedStringArray = ["%.0f m" % length_metres, "%.0f km/h" % top_speed_kmh]
	if seats > 0:
		parts.append("%d seats" % seats)
	if cargo_units > 0:
		parts.append("%d cargo units" % cargo_units)
	return "  ·  ".join(parts)


## Whether the locomotives can pull it all, in a few words: "Up to speed in about 40 s · 18 km/h uphill".
func pulling_text() -> String:
	if not has_motor:
		return "Needs a locomotive"
	# To the nearest 5 s: it is an estimate.
	var level: String = "Heavy: only reaches %.0f km/h" % reached_kmh if _is_too_heavy() \
		else "Up to speed in about %.0f s" % maxf(5.0, snappedf(start_seconds, 5.0))
	var uphill: String = "creeps uphill" if _creeps_uphill() else "%.0f km/h uphill" % uphill_kmh
	return "%s  ·  %s" % [level, uphill]


## The colour for pulling_text(): red: it won't drive, amber: it will, but too slowly, green: fine.
func pulling_tone() -> GameDialog.StatusTone:
	if not has_motor:
		return GameDialog.StatusTone.ERROR
	if _is_too_heavy() or _creeps_uphill() or start_seconds > SLOW_START_SECONDS:
		return GameDialog.StatusTone.ACCENT
	return GameDialog.StatusTone.SUCCESS


func _is_too_heavy() -> bool:
	return reached_kmh < top_speed_kmh * TOP_SPEED_SHARE


## The hill is too much for the locomotives, only TrainMovement's creeping gets the train up.
func _creeps_uphill() -> bool:
	return uphill_kmh <= RailPhysics.mps_to_kmh(TrainMovement.HILL_CRAWL_MPS) + 0.1
