## Which homes and industries a stop reaches, which station they belong to, and how near a new stop must be to join a
## station. The one place for these rules; the
## connectors (StationResidencesConnector, StationIndustriesConnector) ask here and then do the connecting.
##
## - A platform reaches PLATFORM_METRES, a bus or tram stop as far as its kind does (RoadStopType, in
##   road_stop_types.json). Until 2026-12-28 every stop reached 200 m, which covered the biggest towns whole.
## - The station's buildings extend its platforms: a station house for homes, a goods shed for industries
##   (StationBenefit). Only the best building counts, or a few cheap huts would cover a town again.
## - A station reaches what any of its stops reaches. Who wants to reach further builds another stop that joins it.
##
## `cargo` everywhere: true for industries, false for homes.
##
## Only reads. Static and without a memory, so buildings and stops count as soon as they stand.
@icon("res://assets/icons/icon_station_white.png")
class_name StationReach extends RefCounted

## From a station at the edge of a town, such as Friedland's, this covers only the nearest houses.
const PLATFORM_METRES: float = 90.0
## A new stop joins a station when one of its stops is at most this far away. Enough for both sides of a street or a bus stop
## at the platform; to connect roads further away the station needs a building for passengers (to_join()). 50 m until
## 2026-12-29.
const JOIN_METRES: float = 25.0


## How far `stop` reaches, in metres, with the buildings of its station.
static func of_stop(stop: AbstractStation, cargo: bool) -> float:
	return of_kind(not stop is RoadStationData, stop.station_type, stop.interchange, cargo)


## The same for a stop that needn't exist yet: a platform (`rail`) or a road stop of kind `station_type`, at `station`, which
## is null for a new one.
static func of_kind(rail: bool, station_type: String, station: InterchangeData, cargo: bool) -> float:
	if not rail:
		return RoadStopTypeCatalog.get_type(station_type).reach(cargo)
	return PLATFORM_METRES + (extra_by_buildings(station, cargo) if station != null else 0.0)


## How much further the platforms of `station` reach thanks to its best building, in metres.
static func extra_by_buildings(station: InterchangeData, cargo: bool) -> float:
	var best: float = 0.0
	for benefit: StationBenefit in station.benefits:
		best = maxf(best, benefit.cargo_reach if cargo else benefit.passenger_reach)
	return best


## How near a new stop has to be to one of the stops of `station` to join it, in metres: with a waiting hut or a station house
## people don't mind changing over a longer way. Only the best building counts. A stop that has joined stays, also when the
## building is gone.
static func to_join(station: InterchangeData) -> float:
	var best: float = 0.0
	for benefit: StationBenefit in station.benefits:
		best = maxf(best, benefit.join_reach)
	return JOIN_METRES + best


## The stops of `station` that reach a building at `position`, nearest first. Each stop counts from where it stands,
## not from the middle of the station.
static func stops_reaching(station: InterchangeData, position: Vector3, cargo: bool) -> Array[AbstractStation]:
	var result: Array[AbstractStation] = []
	for stop: AbstractStation in station.stops:
		if position.distance_squared_to(stop.position) <= of_stop(stop, cargo) ** 2:
			result.append(stop)
	result.sort_custom(func(a: AbstractStation, b: AbstractStation) -> bool:
		var da: float = position.distance_squared_to(a.position)
		var db: float = position.distance_squared_to(b.position)
		return a.num < b.num if is_equal_approx(da, db) else da < db)
	return result


## A building belongs to one station only: among `stations` the one with the nearest stop that reaches it, at equal
## distance the one with the lower number. Returns all stops of that station that reach it, nearest first; empty when
## none does. The station itself is the interchange of any of them.
static func stops_for(stations: Array[InterchangeData], position: Vector3, cargo: bool) -> Array[AbstractStation]:
	var best: Array[AbstractStation] = []
	var best_distance: float = INF
	for station: InterchangeData in stations:
		var stops: Array[AbstractStation] = stops_reaching(station, position, cargo)
		if stops.is_empty():
			continue
		var distance: float = position.distance_squared_to(stops[0].position)
		if best.is_empty() or distance < best_distance \
				or (is_equal_approx(distance, best_distance) and station.num < best[0].interchange.num):
			best = stops
			best_distance = distance
	return best
