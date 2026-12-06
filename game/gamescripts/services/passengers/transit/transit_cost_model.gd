## The tuning knobs of passenger route choice, in one place.
##
## Passengers compare ways to their target by a single number, the *cost*. It is measured in metres of
## bus ride: a section on a bus costs its length in metres, faster or more pleasant modes cost less per
## metre, and every boarding adds a fixed penalty plus the expected wait for that route's next vehicle
## (lines plan step 6c). The cheapest way wins, and anything within SLACK of it is good enough to take
## (see PassengerBoardingPolicy).
##
## Waiting counts only when planning: while choosing a way, a passenger expects to wait half a
## route's headway for it. A vehicle already standing at the stop has no wait, so PassengerBoardingPolicy
## prices boarding it with BOARDING_COST alone, and passengers take a good ride that is here rather
## than let it go and wait for the one that is best on paper.
##
## Why weights instead of a strict "rail first, then tram, then bus": a strict order would send a
## passenger on a two-hour train detour rather than a five-minute bus ride. With weights rail wins
## whenever it is roughly comparable, which is what the player expects, and never absurdly.
##
## Changing a value here changes how every passenger decides, so tune by watching the game, not by
## reasoning about one trip. Keep the factors below 1.0 for "preferred" modes: a factor above 1.0
## would make a mode worse than walking the same distance by bus.
class_name TransitCostModel extends RefCounted

## Cost per metre ridden, by the vehicle's infrastructure domain (EnumInfrDomain). The player's
## priority is rail > tram > bus. Domains not listed (water, air, ...) ride at the bus rate until they
## get passenger routes of their own.
const MODE_FACTORS: Dictionary[StringName, float] = {
	EnumInfrDomain.RAIL: 0.8,
	EnumInfrDomain.TRAM: 0.9,
	EnumInfrDomain.ROAD: 1.0,
}

## Added once for every vehicle a passenger boards, in metres of bus ride. It stands for the bother of
## getting on and changing (waiting is priced on its own, see wait_cost()), and it is what makes a
## direct ride beat a chain of changes of the same length. 250 m means a passenger accepts a change
## only if it saves a few hundred metres of riding.
const BOARDING_COST: float = 250.0

## Cost of one second of waiting at a stop, in metres of bus ride. A bus makes about 7 m/s over a lap
## (TransitHeadway.LAP_SPEEDS), and standing around feels worse than riding, so a second of waiting
## counts like 10 m. Examples: a bus every minute adds 30 s × 10 = 300, every 20 minutes 6000, so a
## frequent line wins unless it is several kilometres longer.
const WAIT_COST_PER_SECOND: float = 10.0

## The headway assumed for a line no vehicle runs on (TransitRoute.headway INF), in world seconds:
## an hour, so passengers expect to wait half an hour (18000). The player has promised that line, so
## passengers still plan with it where nothing else connects; but a line that is actually running
## always wins over it. Rail's cheaper metres (0.8 against 1.0) would only make up 18000 on a trip
## about 90 km long, far beyond any map.
const EMPTY_LINE_HEADWAY: float = 3600.0

## How much worse than the best way a ride may be and still be taken, as a fraction (0.15 = 15 %).
## Without slack every passenger would wait for the one perfect vehicle and let good ones leave empty.
## Too much slack makes passengers take clear detours. Boarding also needs strict progress towards the
## target (see PassengerBoardingPolicy), so slack can never make them ride in circles.
const SLACK: float = 0.15

## Rounding margin when comparing costs, so float noise cannot flip a decision.
const EPSILON: float = 0.001

## Cost per metre ridden with a vehicle of this domain.
static func mode_factor(domain: StringName) -> float:
	return MODE_FACTORS.get(domain, 1.0)

## Cost of the expected wait for a vehicle with `headway` seconds between departures: half the
## headway at WAIT_COST_PER_SECOND. INF (nothing running) waits EMPTY_LINE_HEADWAY instead; 0 or less
## (not known) costs nothing.
static func wait_cost(headway: float) -> float:
	if headway == INF:
		headway = EMPTY_LINE_HEADWAY
	return maxf(headway, 0.0) * 0.5 * WAIT_COST_PER_SECOND

## Cost of getting on `route` when planning ahead: BOARDING_COST plus the expected wait for it.
static func boarding_cost(route: TransitRoute) -> float:
	return BOARDING_COST + (wait_cost(route.headway) if route != null else 0.0)
