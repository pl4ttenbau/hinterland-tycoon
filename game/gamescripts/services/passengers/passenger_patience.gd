## How long passengers wait at a stop before they give up and go home (lines plan step 7a).
##
## Passengers are stock rows ("12 for Hauptbahnhof"); nobody stores when each of them arrived. So
## patience is a steady trickle instead of a timer per passenger: in every stretch of `seconds`, each
## waiting passenger leaves with the same small chance, leave_chance(). That makes the waiting time
## before giving up exponential with mean PATIENCE_SECONDS: some leave early, most stay a while, a few
## very long. Nothing to remember, and it still does what matters:
## - a stop served every three minutes loses few (each passenger waits a minute and a half on average,
##   about 1 in 8 gives up in that time; see GameConstants.PASSENGER_PATIENCE_SECONDS);
## - a stop nobody serves drains away over half an hour or so instead of filling up for ever.
##
## Who is exempt is decided by the caller (StationGoodsSpawner, step 7b): passengers on board never
## give up, and neither do those whose only way to their target is a line with no vehicle yet (the
## player promised it; see protected()).
##
## How it plays and how to tune it: doc/passenger-waiting.md.
##
## Pure rules: no nodes, no clock, the random numbers come in from outside so tests can fix them.
class_name PassengerPatience extends RefCounted

## Average time a passenger waits before giving up, in world seconds: GameConstants
## .PASSENGER_PATIENCE_SECONDS (12 real minutes; the numbers are explained there).
const PATIENCE_SECONDS: float = GameConstants.PASSENGER_PATIENCE_SECONDS


## The chance that one waiting passenger gives up within `seconds`: 1 − e^(−seconds / patience).
## Exact for any stretch, so a long tick (a slow frame, a fast-forwarded clock) is no different from
## many short ones. 0 for no time or no patience limit (patience 0 or less means endless patience).
static func leave_chance(seconds: float, patience: float = PATIENCE_SECONDS) -> float:
	if seconds <= 0.0 or patience <= 0.0:
		return 0.0
	return 1.0 - exp(-seconds / patience)


## How many of `waiting` passengers give up within `seconds`: each one draws on its own, so the
## result varies around waiting × leave_chance() and is a whole number, as passengers are.
static func leaving(waiting: int, seconds: float, rng: RandomNumberGenerator, patience: float = PATIENCE_SECONDS) -> int:
	var chance: float = leave_chance(seconds, patience)
	if waiting <= 0 or chance <= 0.0:
		return 0
	var count: int = 0
	for passenger: int in range(waiting):
		if rng.randf() < chance:
			count += 1
	return count


## Whether passengers at `from` for `target` keep waiting whatever happens, because a line with no
## vehicle is their only way: `full` is the network with every line, `running` the same without lines
## that have no vehicle. Reachable in full but not while running means the empty line closes the gap
## (user, 2026-12-04: "when an empty line fills a gap, do not yet despawn").
static func protected(full: TransitNetwork, running: TransitNetwork, from: int, target: int) -> bool:
	return full != null and running != null and full.is_reachable(from, target) and not running.is_reachable(from, target)
