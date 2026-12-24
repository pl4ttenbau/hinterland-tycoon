# Passenger transit

Vehicles on automatic routes can pick up passengers for **any stop they bring them closer to**, not
only for destinations picked one by one. Passengers can change between routes at interchanges.
Manual vehicles are not part of this: they keep loading by explicit destination, because the game
cannot know where the player will drive next.

Only bus routes (road route plans) exist today. Rail and tram routes plug in the same way once they
exist (see [Adding a route type](#adding-a-route-type)).

## Using it

In the road route dialog, select a stop on *Route points*, then tick **Board and alight passengers
automatically** on *Load and unload*. The stop must belong to an interchange, and the vehicle must
carry passengers. At such a stop the vehicle first lets passengers off, then on, then runs the
explicit actions of that stop, if any.

A route only counts for passengers **while a vehicle drives it**. When the plan stops (finished,
failed, stopped by the player, or the vehicle is sold), the route drops out. Passengers still on
board get off at the next stop the vehicle serves, or stay until unloaded by hand.

## How passengers decide

Passengers are stock rows: *good + destination interchange + amount* (`InventoryStack`). Nothing else
is stored about them, in particular no planned path. At every stop they decide again from the routes
running now, which keeps them right when routes change.

**Cost.** Every way is measured in *metres of bus ride* (`TransitCostModel`):

| Part | Cost |
| --- | --- |
| Riding a bus | 1.0 per metre |
| Riding a tram | 0.9 per metre |
| Riding a train | 0.8 per metre |
| Every boarding | 250 |
| Waiting for the route (when planning) | half its headway × 10 per second |
| Waiting for an empty line | as if it ran hourly: 1800 s × 10 = 18000 |

So rail beats tram beats bus when they are roughly as long, but a bus still beats a big train detour.
Every change costs another boarding and another wait, so a direct ride beats a chain of changes of
the same length. A bus every minute adds 300 of waiting, one every 20 minutes 6000: the frequent line
wins unless it is several kilometres longer. A running line always beats an empty one (rail's cheaper
metres would only make up 18000 on a 90 km trip), but where only an empty line connects, passengers
still plan with it.

Waiting only counts **when planning**. A vehicle standing at the stop has no wait, so boarding it
costs the 250 alone: passengers take a good ride that is here instead of waiting out the one that is
best on paper.

**Best cost.** `TransitNetwork` knows, for every interchange and target, the cheapest way over all
running routes, changes included. It is solved per target the first time anyone asks (Dijkstra
backwards from the target) and cached until the routes change.

**Getting on** (`PassengerBoardingPolicy.boards`), at interchange S, for target T:

1. The ride must make **strict progress**: some later stop S′ on this route has a lower best cost to T
   than S. This alone rules out riding in circles.
2. Boarding (250, no wait: the vehicle is here) + ride to the best S′ + best cost from S′ must be
   within **15 % slack** of the best cost from S. So passengers take any nearly-best ride instead of waiting for the one perfect vehicle.

**Getting off** (`PassengerBoardingPolicy.alights`):

- at the target;
- when the route makes no more progress towards the target (they wait for another route);
- when changing here is clearly better than staying on, by more than the same 15 %. Because both
  rules use the same slack, a group that gets off never boards the same vehicle again straight away.

## Classes

| Class | Kind | Job |
| --- | --- | --- |
| `PassengerTransitManager` | Node, `Managers.passenger_transit` | The central entry point: route registration (`register_route()`, `register_plan()`), best costs, reachability, `next_hops()`, serving stops (`serve_stop()`, `serve_plan_point()`). |
| `TransitCostModel` | constants | Mode factors, boarding cost, slack. The tuning knobs. |
| `TransitRoute` | data | One route: interchanges in visiting order, section lengths, mode, circular or not; the line it stands for, its vehicles and headway. |
| `TransitHeadway` | pure numbers | How often a vehicle comes: measured or estimated lap time / vehicles. |
| `TransitNetwork` | data | All running routes; best costs per target. |
| `PassengerBoardingPolicy` | pure rules | Get on / get off. |
| `RouteTransitBuilder` | adapter | Bus plan (`RoutePlan`) to `TransitRoute`. |
| `PassengerServiceResult` | data | What happened at a stop: completed, changing, boarded, error. |

Files: `game/gamescripts/services/passengers/passenger_transit_manager.gd` and
`game/gamescripts/services/passengers/transit/`. Tests: `tests/passenger_transit_suite.gd` (rules,
no world) and `tests/road_route_transfer_suite.gd` (`test_auto_passengers`,
`test_physical_auto_passengers`: real stops and vehicles).

## Flow of a bus route

1. `RoadPlanExecutor.start()` freezes the plan and hands it to
   `PassengerTransitManager.register_plan()`, which builds its `TransitRoute` with
   `RouteTransitBuilder` and registers it.
2. At a stop with automatic service the vehicle parks, and `_finish_visit()` calls
   `PassengerTransitManager.serve_plan_point()`. The manager finds the vehicle's route and the visit
   at that plan point, then `serve_stop()` lets passengers off first, then on, all through
   `InventoryTransferService.transfer_maximum()` (same reach check, payment and capacity rules as
   manual transfers).
3. `RoadPlanExecutor.stop()` unregisters the route. A freed vehicle drops out on its own the next
   time anyone asks the manager for the network.

Section lengths are straight lines between consecutive plan points, not road paths: cheap, and good
enough to rank ways against each other.

## Lines

Passengers plan with one route per line (`LineStore`), built from the line's own plan, plus the own
route of every running vehicle that is on no line (`PassengerTransitManager.network_routes()`).

- **One line, one route.** Three buses on a line are one way to travel that comes three times as
  often, not three ways. Each bus still registers its own route, which tells it where it stands
  when it serves a stop; only the network counts the line instead.
- **Empty lines count.** A line with no vehicle stays in the network: the player has promised that
  connection and may put a vehicle on it or drive it by hand. Passengers can plan with it.
- **Headway** (`TransitRoute.headway`, `TransitHeadway`): seconds of world time between two vehicles,
  the line's lap time divided by its running vehicles. The lap is `TransitLine.lap_seconds` once
  `LineSpacing` has measured one, and an estimate until then (lap metres at a per-mode lap speed,
  plus 15 s per stop). No vehicles means INF: nothing is coming. A vehicle on no line has its own
  lap as headway.
- The network is rebuilt when a line is added, removed or changed (`LineStore` signals), when a
  vehicle starts or stops its plan, and when a vehicle leaves a line (`LineAssignment.release()`
  calls `invalidate()`). Measured laps tell nobody, so `network()` itself checks whether a line's
  headway moved more than 20 % (`HEADWAY_DRIFT`) from the one it was built with and rebuilds then.
  Smaller steps are ignored: rebuilding for every lap would drop the cached costs each time and let
  passengers flicker between near-equal ways.

The headway is priced as waiting (step 6c, see *How passengers decide*).

## Adding a route type

Write an adapter that turns the new plan type into a `TransitRoute` (with the right `mode`, e.g.
`EnumInfrDomain.RAIL`), register it with `Managers.passenger_transit` when the plan starts and
unregister it when it stops, and call `serve_stop()` at stops that serve passengers. Nothing in the
network or the rules needs to change.

## Open points

- **Room for changing passengers.** Passengers who get off to change wait in the interchange's
  shared stock (60 by default). If it is full, they stay on the vehicle and get off at a later stop.
- **Passengers nobody can carry.** Spawning does not ask whether a target is reachable on running
  routes. Waiting passengers give up instead (lines 7, `PassengerPatience`, on the spawner's tick in
  `StationGoodsSpawner.send_home()`): in world time each one leaves with chance 1 − e^(−t / 240 s)
  (`GameConstants.PASSENGER_PATIENCE_SECONDS`), so on average after 4 real minutes. Passengers on
  board never give up, and neither do those whose only way is a line without vehicles
  (`PassengerTransitManager.running_network()` compared with `network()`). Every row that loses
  someone is announced on `SignalBus.passengers_gave_up`. Towns count passengers picked up at their
  stops and those who gave up there (`TownSatisfaction`, `TownData.satisfaction()`); the town screen
  that shows them is still to come (`doc/handoff-town-screen.md`).
- **Trips that failed.** `UnservedTrips` (`Managers.unserved_trips`) remembers for 3 game days who didn't
  make it: from town, to town, how many and why (`UnservedTrip.Reason`). It counts passengers who gave up and,
  through `SignalBus.trip_failed`, trips that never started for lack of a station or room at the stop.
  The Passengers tab of the World dialog (M) lists them, for all towns or one (`UnservedTripList`).
- **Riding and driving by hand.** Board a running service to ride along. **Take controls** ends
  the current run and hands over driving. **Set line** while driving by hand assigns a line whose
  plan waits in the background. **Open Doors** serves the stop by the line's rules and advances the
  plan to the next point, where automatic driving picks up after the player gets out. To remove the
  line assignment, use **Take off line** in the line picker. Passengers get out at the stop in reach
  and the plan stops (`HandStopService.leave_line()`).
