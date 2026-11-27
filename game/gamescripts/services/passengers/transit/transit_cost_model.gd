## The tuning knobs of passenger route choice, in one place.
##
## Passengers compare ways to their target by a single number, the *cost*. It is measured in metres of
## bus ride: a leg on a bus costs its length in metres, faster or more pleasant modes cost less per
## metre, and every boarding adds a fixed penalty. The cheapest way wins, and anything within SLACK of
## it is good enough to take (see PassengerBoardingPolicy).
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

## Added once for every vehicle a passenger boards, in metres of bus ride. It stands for waiting and
## changing, and it is what makes a direct ride beat a chain of changes of the same length. 250 m means
## a passenger accepts a change only if it saves a few hundred metres of riding.
const BOARDING_COST: float = 250.0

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
