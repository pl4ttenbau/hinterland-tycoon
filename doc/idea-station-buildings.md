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

## Decided (user, 2026-12-25)

- **Placed anywhere** near the station, not on fixed spots: the buildings are also there to make real stations look
  more like themselves.
- **Several buildings add up,** in patience and in room.
- **Goods get the same** with buildings of their own. Room for people and room for cargo become separate numbers.
- **Shorter waiting without buildings, maybe:** once they exist, the general 12 minutes can come down again. A bare
  stop then loses more passengers, and a building earns that time back.
- **Models:** the passenger building exists but is not in the project yet. The goods building still has to be made.

## Checking the site

`ConstructionManager` (`Managers.construction`) already is the shared placement service, used by `MinePlacement`.
`site_error()` lays the building's placement shape (`Constructable`) on the chosen spot and refuses it when it
touches anything solid. The station buildings should use and extend it instead of getting checks of their own. Missing
so far: turning the building, a limit for slopes, and saying *what* is in the way.

## Open questions

1. **How much** patience and room each building gives, and what it costs. With 12 minutes of patience, a train every
   20 minutes loses about half of its passengers. With 24 it would be about a third.
2. **A limit.** Without one, enough waiting rooms make service unimportant. Does each further building add less?
3. **How near** is near? A new stop joins a station within 50 m (`StationCreator.JOIN_RADIUS`).
4. **Saving.** Buildings the player places have to be saved with the game once there are savegames.

## Related

Platforms that bend along the track, made of middle and end pieces, are a separate idea from the same day.
