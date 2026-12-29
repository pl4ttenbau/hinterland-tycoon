## What a passenger pays on reaching their destination (economy step 4a, 2026-12-06): a base fare plus a
## rate per kilometre of the straight line from where they first boarded to their destination. Until
## then every passenger paid the same flat 100, so a 300 m hop earned as much as a cross-country trip.
##
## A trip of about 1 km pays 200: shorter trips pay a little less, longer ones clearly more. Both numbers were
## doubled on 2026-12-29 (40 + 60 per km before, so 1 km paid the old 100), together with twice as many
## travellers, because money was far too tight in a passengers-only game. Distance only for now; a speed bonus
## may follow (economy 4b).
##
## Where a passenger first boarded comes from CargoOrigins, which InventoryTransferService keeps for
## passengers too (per destination, see origin_key()): the origin travels with them from vehicle to
## stop to vehicle, so a change of vehicles on the way still pays for the whole trip, once, on arrival.
## Straight line rather than distance travelled, so detours and riding back and forth earn nothing.
class_name PassengerFares extends RefCounted

## Paid for every passenger brought to their destination, however short the trip.
const BASE_FARE: float = 80.0
## Paid per real kilometre (world metres / GameConstants.MAP_DISTANCE_SCALE) from origin to destination.
const FARE_PER_KM: float = 120.0


## The CargoOrigins key for passengers of `key` going to interchange `destination`: kept apart per
## destination, as the stock is (PassengerGroups), so unloading one group takes that group's origins.
static func origin_key(key: StringName, destination: int) -> StringName:
	return StringName("%s>%d" % [key, destination])


## The fare for one passenger going from `origin` to `destination`, both interchange positions.
## Unknown origins (Vector3.INF) pay the base fare.
static func fare(origin: Vector3, destination: Vector3) -> float:
	return BASE_FARE + FARE_PER_KM * trip_km(origin, destination)


## Straight-line real kilometres between two world positions; 0 when one is unknown.
static func trip_km(origin: Vector3, destination: Vector3) -> float:
	if not origin.is_finite() or not destination.is_finite():
		return 0.0
	return origin.distance_to(destination) / GameConstants.MAP_DISTANCE_SCALE / 1000.0


## What `amount` passengers arriving at interchange `destination` pay, `origins` being where they
## boarded (origin inventory instance id → amount, from CargoOrigins.take()). Passengers without an
## origin record pay the base fare.
static func total(origins: Dictionary, amount: float, destination: InterchangeData) -> float:
	var target: Vector3 = position_of(destination)
	var recorded: float = 0.0
	var sum: float = 0.0
	for origin_id: int in origins:
		var part: float = float(origins[origin_id])
		recorded += part
		sum += part * fare(position_of(interchange_of_inventory(origin_id)), target)
	return sum + maxf(0.0, amount - recorded) * BASE_FARE


## The interchange whose shared inventory has instance id `inventory_id`, or null.
static func interchange_of_inventory(inventory_id: int) -> InterchangeData:
	if not is_instance_valid(Managers.interchanges):
		return null
	for interchange: InterchangeData in Managers.interchanges.by_num.values():
		if interchange != null and interchange.inventory != null and interchange.inventory.get_instance_id() == inventory_id:
			return interchange
	return null


## Where an interchange is: the middle of its stops. Vector3.INF when there is none.
static func position_of(interchange: InterchangeData) -> Vector3:
	if interchange == null:
		return Vector3.INF
	var sum := Vector3.ZERO
	var count: int = 0
	for stop: AbstractStation in interchange.stops:
		if stop != null and stop.position.is_finite():
			sum += stop.position
			count += 1
	return sum / count if count > 0 else Vector3.INF
