## What a town's stations look like right now (lines plan 7d): which interchanges belong to it and how
## many passengers wait there. Read by the town list (TownList) and, later, the town screen.
##
## "Station" means an interchange, not a stop: a bus stop with a shelter on each side of the street is
## two stops but one interchange, and the player builds and names it as one place. TownData.stations
## holds the stops, so its size would count that place twice.
##
## Waiting passengers are those in the interchange's shared stock (every stop of an interchange uses
## it). Passengers on board are in the vehicle's stock and don't count.
##
## Only reads, never writes (hence "Finder"; TownSatisfaction is the one that counts into TownData).
## Static: nothing is cached, so the numbers are always current. A plain search
## over tens of interchanges every few seconds costs nothing worth caching.
class_name TownStationsFinder extends RefCounted


## The interchanges of `interchanges` that belong to `town`, in their given order.
static func of(town: TownData, interchanges: Array[InterchangeData]) -> Array[InterchangeData]:
	var result: Array[InterchangeData] = []
	if town == null:
		return result
	for interchange: InterchangeData in interchanges:
		if interchange != null and interchange.connected_town == town:
			result.append(interchange)
	return result


## Passengers waiting at `interchange`, whatever their destination.
static func waiting(interchange: InterchangeData) -> int:
	var stock: GoodsInventory = interchange.inventory if interchange != null else null
	if stock == null:
		return 0
	var total: float = 0.0
	for row: InventoryStack in stock.stacks(true):
		total += row.amount
	return roundi(total)


## Passengers waiting at all of `town`'s interchanges.
static func waiting_in(town: TownData, interchanges: Array[InterchangeData]) -> int:
	var total: int = 0
	for interchange: InterchangeData in of(town, interchanges):
		total += waiting(interchange)
	return total


## Every interchange of the running session, or none (tests, tools without a session).
static func all_interchanges() -> Array[InterchangeData]:
	if is_instance_valid(Managers.interchanges):
		return Managers.interchanges.interchanges
	return []
