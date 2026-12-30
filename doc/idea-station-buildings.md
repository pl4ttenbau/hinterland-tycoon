# Idea: station buildings

*Noted 2026-12-25, first mentioned 2026-12-01. The waiting hut, the station house and the goods shed can be built.*

The player places buildings near a station: a shelter, a waiting room, a station hall. Passengers there

- **wait longer** before they give up, and
- **find more room,** so fewer are turned away from a full stop.

## Why

- It gives the player a reason to invest in a station, not only in vehicles.
- It helps where more vehicles are too expensive: far routes with one train.
- Stations look like stations.

## What already exists

- **Patience and room per station.** A `StationBenefit` says what one building adds: seconds of patience, room for
  passengers, room for cargo. `InterchangeData.add_benefit()` adds it to a station and `remove_benefit()` takes it away
  again; several add up. How waiting works: [passenger-waiting.md](passenger-waiting.md).
- **"Near a station"** has a precedent: a new stop joins an existing station within 25 m, or
  further with a waiting hut (40 m) or station house (50 m): `StationReach.to_join()`.
- **Names.** In the code these buildings are *station facilities*, because `StationBuilding3D` and
  `station_buildings.json` already mean the platforms.
- **Building one:** `FacilityPlacement` shows the preview, `StationFacilityBuilder` finds the station, charges the price
  and puts the building up, and `StationFacility3D` gives the station its benefit for as long as it stands.
- **Seeing and removing them:** the Stops tab of the station window lists the buildings with what they add, and the
  station's totals (`StationFacilityList`). "Remove" there tears one down, without a refund. When a station's last stop
  is removed, its buildings go too (`StopEraser`); the question before it names them.

## Adding a building

1. A scene with a `StationFacility3D` root, a collision body and a `Constructable` child (example:
   `building_altefaehr_bahnhofsgebaeude.tscn`). A `preview.png` next to it shows up in the build menu.
2. An entry in `game/jsondata/station_facilities.json` with its scenes, `cost`, and `benefit`: `patience_minutes`,
   `passenger_room`, `cargo_room`, `passenger_reach`, `cargo_reach`, `join_reach` (metres).
3. A button in `scenes/ui/dialogs/build/build_option_list.tscn` with that key.

## Decided (user, 2026-12-25)

- **Placed anywhere** near the station, not on fixed spots: the buildings are also there to make real stations look
  more like themselves.
- **Several buildings add up,** in patience and in room.
- **Goods get the same** with buildings of their own. Room for people and room for cargo become separate numbers.
- **Shorter waiting without buildings, maybe:** once they exist, the general 12 minutes can come down again. A bare
  stop then loses more passengers, and a building earns that time back.
- **Models:** the station house is from Altefähr (15,000 DM, 6 minutes, 60 people), the goods shed from Gartz (12,000 DM,
  room for 60 more units of cargo).
- **Waiting hut** (user, 2026-12-27): a corrugated iron hut for small stops, with half the patience of the station house and
  room for 15 people. 5,000 DM.

- **Reach** (user, 2026-12-28): a bare platform reaches homes and industries within 90 m, a bus stop 60 m
  (`StationReach`). The waiting hut reaches homes 5 m further away, the station house 10 m; the goods shed
  reaches industries 10 m further away, not homes. Only the station's best building counts, and only for platforms;
  otherwise a few cheap huts would cover a whole town again. Building or removing one connects homes and industries anew.

## Checking the site

`ConstructionManager.site_error()` is the shared check, used by `MinePlacement` too. Its rules are in `SiteRules`: even
ground, distance to tracks, nothing solid in the way. "Near a station" would be an extra rule passed along for these
buildings only. The preview (`BuildPreview`) turns the building and shows red where it cannot stand. Still
missing: saying *what* is in the way.

## Open questions

1. **How much** patience and room each building gives, and what it costs. With 12 minutes of patience, a train every
   20 minutes loses about half of its passengers. With 24 it would be about a third.
2. **A limit.** Without one, enough waiting rooms make service unimportant. Does each further building add less?
3. **How near** is near? A building may stand up to 50 m from a stop
   (`StationFacilityBuilder.STATION_RADIUS`).
4. **Saving.** Buildings the player places have to be saved with the game once there are savegames.

## Related

Platforms that bend along the track, made of middle and end pieces, are a separate idea from the same day.
