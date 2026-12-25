## How often a vehicle comes on a passenger route: the headway, in seconds of world time
## (GameClock.world_seconds, the clock LineSpacing measures laps with). Lines plan step 6b.
##
## A line's headway is its lap time shared among its vehicles, the same gap LineSpacing keeps them
## apart by: three buses on a 15-minute lap come every 5 minutes. The lap time is the one LineSpacing
## measured (TransitLine.lap_seconds) once a vehicle has done a full round, and an estimate from the
## route's length until then, so a new line has a sensible headway from its first minute.
##
## A line with no vehicle has no headway (INF): nothing is coming. Passengers may still plan with it,
## since the player can put a vehicle on it or drive it by hand (lines plan 6e); step 6c turns the
## headway into waiting cost, and gives such a line a long fixed wait instead, so a line that is
## actually running always wins over one that only might be.
##
## Pure numbers: no nodes, no clock. PassengerTransitManager fills TransitRoute.headway with it when
## it builds the network.
class_name TransitHeadway extends RefCounted

## Average speed of a vehicle over a whole lap in metres per second, by EnumInfrDomain, for the
## estimate. Lower than top speed on purpose: corners, crossings, braking and starting are included.
## Route sections are straight lines between points (RouteTransitBuilder), shorter than the real road, so
## these speeds are a little low as well to make up for it. Rough on purpose: the measured lap
## replaces the estimate after one round. Domains not listed estimate at the bus speed.
const LAP_SPEEDS: Dictionary[StringName, float] = {
	EnumInfrDomain.ROAD: 7.0, # ~25 km/h, a town bus
	EnumInfrDomain.TRAM: 6.0, # ~22 km/h, trams wait at their signals
	EnumInfrDomain.RAIL: 12.0, # ~43 km/h, a local train with its stops
}

## Seconds a vehicle spends at each passenger stop (braking, serving, starting again), for the estimate.
const STOP_SECONDS: float = 15.0


## Seconds between two vehicles of a route with `vehicles` running on it: the lap time divided by them.
## `measured_lap` is the lap LineSpacing measured (TransitLine.lap_seconds), 0 or less when none yet;
## then estimate_lap() stands in. INF without vehicles or without a usable route.
static func of(route: TransitRoute, vehicles: int, measured_lap: float = 0.0) -> float:
	if route == null or vehicles <= 0:
		return INF
	var lap: float = measured_lap if measured_lap > 0.0 else estimate_lap(route)
	return lap / vehicles if lap < INF else INF


## Seconds for one lap of `route` before any has been measured: its length at the mode's lap speed,
## plus STOP_SECONDS at every visit. INF for a route without length (nothing to estimate from).
static func estimate_lap(route: TransitRoute) -> float:
	if route == null:
		return INF
	var metres: float = route.lap_metres()
	if metres <= 0.0:
		return INF
	return metres / lap_speed(route.mode) + STOP_SECONDS * route.visit_count()


## Whether headway `now` is more than `fraction` away from `before` (0.2 = 20 %). Going from or to
## INF (a line losing its last vehicle, or getting its first) always counts; two INF don't.
static func drifted(before: float, now: float, fraction: float) -> bool:
	if before == now:
		return false
	if before == INF or now == INF or before <= 0.0:
		return true
	return absf(now - before) > before * fraction


## How often a vehicle comes, for the player (Line Manager, lines plan 6h): "every 45 s", "every 3 min",
## with "≈" while the lap is only estimated (`measured` false), "no vehicles" for INF, "—" when not known.
## In world time, the time the player watches the vehicles in, not in game-clock minutes: the clock runs
## a whole day in twelve real minutes, so a bus every 30 s would read "every 1 h".
static func label(headway: float, measured: bool) -> String:
	if headway == INF:
		return "no vehicles"
	if is_nan(headway) or headway <= 0.0:
		return "—"
	var approx: String = "" if measured else "≈ "
	if headway < 90.0:
		return "every %s%d s" % [approx, roundi(headway)]
	return "every %s%d min" % [approx, roundi(headway / 60.0)]


## Average lap speed in metres per second of vehicles of `domain` (LAP_SPEEDS).
static func lap_speed(domain: StringName) -> float:
	return LAP_SPEEDS.get(domain, LAP_SPEEDS[EnumInfrDomain.ROAD])
