# How passengers wait

What happens to a passenger between leaving home and getting on a vehicle: how long they wait, when they give
up, who never does, and where the player sees it. Which vehicle they take is in
[passenger-transit.md](passenger-transit.md).

## In short

- Passengers wait **12 real minutes on average, one game day**, then they go home.
- That is an average: some leave after a minute, a few stay for half an hour.
- More frequent vehicles and more room on board mean fewer lost passengers.
- On board nobody gives up, however long the ride takes.

## From home to the vehicle

1. **A trip is planned**, one every 1.5 seconds on the whole map (`SpawnPassengersTimer`). Origin and destination
   are drawn by population, so large towns travel more (`PassengerTripPlanner`). Until 2026-12-29 it was one every
   3 seconds, which left too few travellers to fill even one railcar.
2. **They walk to a stop near their home.** Without a stop near home or near the destination, the trip fails at once.
   If both are served by the same interchange, they walk and nothing is counted.
3. **They need room at the stop.** A station with a platform holds 60 passengers
   (`InterchangeData.DEFAULT_INVENTORY_CAPACITY`), one with only bus and tram stops 30 (`ROAD_STOP_PASSENGERS`), more
   with buildings. If it is full, the trip fails too.
4. **They wait,** whether or not a line goes to their destination.
5. **They get on** a vehicle that brings them closer, or **give up** and go home.

Passengers who change vehicles wait at the interchange under the same rules as everybody else. They start
afresh there: how long they waited before doesn't matter.

## Giving up

The rule is `PassengerPatience`, the number is `GameConstants.PASSENGER_PATIENCE_SECONDS` (720). Buildings at a station
can raise it there (`InterchangeData.patience_seconds()`); the tables below are for a station without any.

Passengers have no timer of their own. The game only stores "12 people for Hauptbahnhof", not when each one came.
So in every stretch of time each waiting passenger leaves with the same small chance:

    chance = 1 − e^(−seconds / 720)

Every 1.5 seconds that is about 0.2 %. `StationGoodsSpawner.send_home()` draws it for each passenger on its own.

After this long without a vehicle, so many of the people who were waiting have left:

| Waited | Gone |
| --- | --- |
| 3 min | 22 % |
| 6 min | 39 % |
| 12 min | 63 % |
| 24 min | 86 % |

What matters for a line is how many leave **before the next vehicle comes**. People arrive all the time, so on
average they only wait half the interval:

| A vehicle comes every | Lost | With the old 4 min |
| --- | --- | --- |
| 1 min | 4 % | 12 % |
| 3 min | 12 % | 30 % |
| 10 min | 32 % | 63 % |
| 20 min | 51 % | 80 % |
| 30 min | 63 % | 87 % |

This assumes there is room for everyone who waits. People left behind by a full vehicle wait for the next one, so
more of them give up.

**World time, not clock time.** Patience counts the seconds the world runs. It stands still while the game is
paused and would run faster with a fast-forward. Changing the length of a day (`hinterland/clock/real_minutes_per_day`)
does not change it. Skipping time with the debug key N doesn't either: the clock jumps, but nobody waits longer.

### Who doesn't give up

- **Passengers on board.** They are in the vehicle's inventory, not the stop's.
- **Passengers whose only way is a line without a vehicle** (`PassengerPatience.protected()`). The player has promised
  that connection and may be about to buy the vehicle. As soon as one runs, their patience counts as usual.
- Everyone else does, also those **no line can take** to their destination. That way a stop without service empties
  again and doesn't stay full forever.

## Where the player sees it

- **Unserved trips** (World window, Passengers tab, or the button in a town's window): the last 3 game days, from
  where to where, how many and why (`UnservedTrips`, `UnservedTrip.Reason`):

  | Reason | What helps |
  | --- | --- |
  | `WAITED`: a line goes there, but they gave up | more or larger vehicles, a shorter line |
  | `NO_LINE`: they gave up, and no line goes there | a line |
  | `NO_STATION_FROM`, `NO_STATION_TO`, `NO_STATION` | a stop near their home, near the destination, or both |
  | `STOP_FULL`: no room at the stop | more frequent vehicles, or a station house |

  Solved problems stay in the list for up to 3 days. The number no longer growing already shows that it worked.
- **Satisfaction** (town window): of those who waited at the town's stops, the share that was picked up
  (`TownSatisfaction`). It counts the whole session and only those who waited, not trips that failed before.

For code: `SignalBus.passengers_gave_up` (they waited) and `SignalBus.trip_failed` (they never got that far).

## Why 12 minutes

- One way across a map takes a train at 25–40 km/h about 8 to 17 minutes without stops. On a far route served by one
  train, the next one is therefore easily 20 minutes away.
- With the 4 minutes used until 2026-12-25, such a train lost four out of five passengers. Now it is about half, so a
  first line pays off with a single, expensive train, and a second train still brings clearly more.
- One game day is easy to remember. The two numbers aren't connected, though: change one, and think about the other.

## Tuning

- **Too many people give up everywhere:** raise `PASSENGER_PATIENCE_SECONDS`.
- **Stops are always full:** with more patience more people wait at the same time, at a stop without service three
  times as many as with 4 minutes. Then raise the stops' capacity (30 and 60) before lowering patience.
- **Choosing between lines** uses numbers of its own (`TransitCostModel.WAIT_COST_PER_SECOND`), not patience.

## Ideas, not built

- Station buildings raise patience and make room for more people:
  [idea-station-buildings.md](idea-station-buildings.md). The general patience may then become shorter again.
- People going far wait longer than people going to the next village.

## Tests

`sh tests/run-tests.sh passenger_transit` (the rule and who is protected), `passenger_spawning` (going home, failed
trips), `unserved_trip_list` (the list).
