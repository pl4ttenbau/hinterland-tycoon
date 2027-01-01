# In-game station creator

On foot, open the action menu and choose **Create stop** (**Build platform** when
standing on a track). A green stop appears and follows the view along roads and
tracks, up to 80 m away (`StopAim`); where no road or track is in sight, it stands
where the player does. What it reaches is tinted and counted meanwhile. **Enter**
holds the place and opens the dialog, **Esc** cancels. Cancelling the dialog goes
back to aiming.

`LineFinder` finds the road or track by distance, with a height limit for bridges.
Asking the physics what lies underfoot failed at junctions and corners, which are
patches of their own on top of the roads.

The stop anchors to the curve at the player's position, including between authored
nodes. Road shelters sit beside the road as usual; rail platforms follow the local
track direction. Placement does not insert nodes or change authored geometry.

## Two dialogs

The creator searches physical rail and road stops within **25 metres inclusive**
of the captured player position, using world-space 3D distance. A building for
passengers extends that for its station, so that roads further away can be
connected: a waiting hut to 40 m, a station house to 50 m. Only the best building
counts (`StationReach.to_join()`, `join_reach` in `station_facilities.json`).
Stops that have joined stay when the building is removed.

- With nearby stops, **Add stop to station** shows the existing interchange name
  and town. If several interchanges qualify, a selector defaults to the one with
  the nearest physical stop. Equal-distance ties use the interchange number.
  Multiple stops in one interchange produce only one entry.
- Without nearby stops, **Create station** asks for a name and town. The nearest
  town is selected initially. Confirmation creates the interchange and its first
  stop together; cancellation publishes neither.

Road stops come in three kinds, listed with price and reach in
`game/jsondata/road_stop_types.json`: **H sign**, **Shelter** (preselected) and
**Cargo drop-off**. The dialog shows both for the selected kind. All three
have a model of their own (`RoadStopMesh3D`, see `road-stops.md`).

They also offer **Left**, **Right**, or **Both sides**, relative to the direction
the player was facing when opening the dialog. The default follows the side of
the road where the player stands. A green shelter preview updates with the
selection. Both sides creates two shelters for one physical stop.

Rail construction offers the passenger platform with its attached building and
the cargo loading platform.
Added stops inherit their interchange's name, town, and shared inventory.

Rail confirmation shows a green platform preview at the captured track position.
Choose **Left** or **Right** facing from the track start toward its end. **Hide
platform** previews only the stopping point and leaves the finished stop's sign
and catchment active. Each interchange can build one platform per track, including
hidden platforms.
**Place platform** places it (see below). **Cancel** or **Esc** clears the
preview. The platform and mesh scenes live under `assets/meshes/infr/stops` and
are registered in `game/jsondata/station_buildings.json`. Each platform scene
instances the same mesh scene used by its preview.

Confirmation revalidates infrastructure and interchange proximity. A stop on the
same infrastructure less than 2 m away blocks duplicate placement. Invalid input
stays in the dialog with an explanation. Cancel and Escape restore the previous
mouse, movement and player process settings.

## Placing and building

Confirming the dialog only **places** the stop. The green preview stays where it is (`PlannedStop`), nothing is paid, and
the player can walk around it. The building mode icon shows kind, price and keys: **Enter** builds the stop, **R**
or the **mouse wheel** changes the side (right, left, both for a road stop; half a turn for a platform), **Esc** discards
it. Building checks everything again; if something is in the way now, the reason is shown and the plan stays.

While the stop is placed, the homes it would serve are green, the industries orange, and buildings in reach that stay with
a closer station blue (`PlannedCatchment`, `CoverageHighlight`). The icon shows the numbers. The rules are those for
finished stops (`StationReach`).

There is one plan at a time. Placing another stop or starting to build tracks replaces it.

`BuildPlan` is the general part (keys, `UiState.build_plan`, mode `BUILD_STRUCTURE`, icon). Anything else that should be
placed first and built later can extend it.

Tracks work the same way (`PlannedTrack`): clicks on the terrain add points, **Backspace** takes the last one away, the first **Enter** places the track, the second
builds it. **Esc** goes back from placed to drawing, and from drawing it discards the plan. Length, gauge and price are in the
icon. Roads too (`PlannedRoad`, "Build road" in the Road tab): they start and end wherever the player clicks. A click on another road joins it at that spot; green balls show the points of the roads around, which catch clicks close to them, and closer than 8 m to a road's end the click goes to the end. Roads are only connected at their ends, so a road joined in its middle is cut in two there, without changing its shape (`RoadSplitter`, signal `RoadsLoader.road_splitted`). `PlannedLine` holds what every drawn line has in common.

## Runtime integration

The creator is a session-owned child of `InterchangesLoader`. Both stop loaders
register and spawn new stops through their normal resources and scene types.
Town membership and residence/industry catchments refresh immediately. Each
physical stop gives access to the shared inventory of its interchange.

`AbstractStation.curve_offset >= 0` marks a curve-anchored gameplay stop; `-1`
retains the existing authored node anchor. Road route targets resolve runtime
stops to `RoadRouteAnchor` with the selected arrival direction. Runtime rail
adapters retain a nearby node reference without replacing its `station` link.

Creation only changes session state. The managers do not write authored map JSON;
cross-session persistence belongs to a future game-save integration.

## Checks

```sh
godot --headless --path . --fixed-fps 60 --script res://tests/station_creator_test.gd -- --no-mcp
```

Checks cover real road/rail collision picking, exact curve placement, registration,
views and inventories, cross-mode joining, join distances, multiple nearby
stations, routing anchors, catchment refresh, validation, both dialogs, action
dispatch, vehicle exclusion, cancellation and session cleanup.

Run without `--headless` and append `--station-preview` after `--` to render the
two dialogs to `/tmp/station-creator-create.png` and `/tmp/station-creator-add.png`.
