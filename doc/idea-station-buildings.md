# Idea: station buildings

*Noted 2026-12-25, first mentioned 2026-12-01. An idea for later: nothing is designed or built yet.*

The player places buildings near a station: a shelter, a waiting room, a station hall. Passengers there

- **wait longer** before they give up, and
- **find more room,** so fewer are turned away from a full stop.

## Why

- It gives the player a reason to invest in a station, not only in vehicles.
- It helps where more vehicles are too expensive: far routes with one train.
- Stations look like stations.

## What already exists

- **Patience.** `PassengerPatience.leaving()` and `leave_chance()` already take the patience as a parameter.
  `StationGoodsSpawner.send_home()` goes through the interchanges one by one, so it could pass a value per
  interchange instead of the general 12 minutes. How waiting works: [passenger-waiting.md](passenger-waiting.md).
- **Room.** All stops of an interchange share one stock, with room for 60
  (`InterchangeData.DEFAULT_INVENTORY_CAPACITY`, set as `inventory.amount_max`). A building could raise it.
- **"Near a station"** has a precedent: a new stop joins an existing station within 50 m
  (`StationCreator.JOIN_RADIUS`).
- **Names.** `StationBuilding3D` and `station_buildings.json` exist, but mean the *platforms*. A hall that raises
  patience would be something new and needs a clear name of its own.

## Open questions

1. **Placing.** Freely near the station, or on fixed spots next to the platform? Free placing needs a check for
   roads, tracks, houses and slopes.
2. **Which buildings.** For example shelter, waiting room, station hall, each with its own price, patience and room.
   Do several add up, or does only the best one count?
3. **Passengers or goods too.** `amount_max` applies to passengers and to cargo, each up to the full amount.
   Raising it for a waiting room would make room for more cargo as well, so the two may need separate limits.
   A goods shed could then be the counterpart for cargo.
4. **How much.** With 12 minutes of patience, a train every 20 minutes loses about half of its passengers. With 24 it
   would be about a third.
5. **Models.** Which buildings are there already, and which need to be made?
6. **Saving.** Buildings the player places have to be saved with the game once there are savegames.

## Related

Platforms that bend along the track, made of middle and end pieces, are a separate idea from the same day.
