# Handoff: town list and town screen (lines plan 7d)

Written 2026-12-04, at the end of the lines 6–7 session. Everything up to and including 7c is in
place. 7d (the UI) is the next piece, put off on purpose ("we don't do the list today").

## Where the lines plan stands

| Step | What | Commit |
| --- | --- | --- |
| 6a+6b | One passenger route per line (empty lines count), headway per line | d12c22cb |
| 6c | Waiting priced from the headway; empty line waits as if hourly | d14e39d1 |
| 6d | Network rebuilds when a line's headway drifts > 20 % | 72adc9bb |
| 6e | Serving a line's stop by hand (`HandStopService`) | dd5b2556 |
| 6f+6g | Radial "Open Doors" and "Set line" (`LinePickerDialog`), take off with everybody out | 3075b7fe |
| 6h | Line Manager "Comes" column | ae39b70c |
| 7a | `PassengerPatience` rule, `GameConstants.PASSENGER_PATIENCE_SECONDS` = 240 | 7dc7bf97 |
| 7b | Waiting passengers give up on the spawner tick (`StationGoodsSpawner.send_home()`) | 374e0131 |
| 7c | Per-town counters `TownData.picked_up` / `gave_up` / `satisfaction()` (`TownSatisfaction`) | 70397c7c |
| 7d-1a | `TownList` + `TownStationsFinder`: name, stations (interchanges), waiting, refresh every 3 s | 0583f15e |
| 7d-1b | `TownsDialog` on T | 188fd1ab |
| 7d-2a | `TownDialog` from the list ("Show town…", double-click, Enter) | bec0d346 |
| 7d-2b | `TownStationList`: the town's stations, kinds of stops, waiting | 124e0d0e |
| 7d-2c | `TownFigures`: population, picked up, gave up, satisfaction | 5c30d634 |

**7d is done (2026-12-17); the lines plan is complete.** The rest of this note is the original handoff.

How passengers decide, wait and give up is documented in `doc/passenger-transit.md`.

## 7d: what the user asked for

- A **very minimal town screen** and a **town list** ("ledger/list"). There is no town UI yet at all.
- The **list only needs the town name**. Maybe also the **number of stations** (user, 2026-12-04).
- The figures go on the town screen: population (`TownData.population()`, everyone in its houses), number of stops/stations,
  passengers picked up, gave up, satisfaction %.

## Data already there

- `TownData` (`game/gamescripts/resources/town/town.gd`): `town_name`, `population()`, `stations`
  (stops), and since 7c `picked_up`, `gave_up`, `satisfaction()` (0–1, or −1 when nothing counted
  yet; show "—" then). The counters are per session and **not saved**, like lines.
- All towns: `GlobalState.towns` (`game_state.gd`), placed by `Managers.towns` (`TownPlacer`).
- Interchanges link to their town with `InterchangeData.connected_town`. Counting happens at the
  stops a passenger waits at: boarding there = picked up, giving up there = gave up. People changing
  at a town's stop count there too; it measures the service at that town's stops.

## How to build it here (project conventions)

- **Screens are opened by keys, not by radial entries.** The radial menu is only for "do it now"
  actions. Existing keys: C company, L lines, V vehicles, K cinematic mode, P pause (`ActionHandler._unhandled_key_input`,
  input actions in `project.godot`). A new action such as `show_towns` on T (not bound in project.godot as of 2026-12-04).
- **Dialogs are scenes, signals are connected in GDScript**, never as `[connection]`s in the `.tscn`.
- Copy the shape of the Lines/Vehicles dialogs: `VehiclesDialog` / `LinesDialog` with a list control
  (`LineList` is a `Tree` table with a `filter` Callable) in `scenes/ui/dialogs/lines/`. A
  `TownList` + `TownsDialog` (list) and a small `TownInfo` panel or dialog would fit the same pattern.
  `SectionHeader` (`ui/dialogs/common`) for section titles.
- Small, separately testable steps, each green before the next. Proposed:
  - **7d-1** `TownsDialog` with a name-only `TownList` (+ stations count if wanted), key binding, test
    in a SubViewport like `test_line_vehicles` in `tests/line_assignment_suite.gd`.
  - **7d-2** Town screen: select a town → its figures (population, stops, picked up, gave up,
    satisfaction), test with set counters.
- Comments generously (`##` docs, the why). Everything in htc is English. Commit messages: one short
  line, no Co-Authored-By trailer.
- Claude can't run Godot: give the user the test command, e.g.
  `GODOT_BIN=godot4.7.2 tests/run-tests.sh line_assignment`, and read `tmp/<suite>_test.log`.

## Ideas noted for later (not part of 7d)

- Station buildings / shelters raise passenger patience (`doc/idea-station-buildings.md`).
- Spawning may *prefer* reachable targets (soft bias, never exclude).
- Walking between nearby stops, and a "closer to the target" fallback when no route chain exists.
- Rail lines: only road and tram vehicles drive route plans today, so rail > tram > bus only shows
  between trams and buses so far.
- Town satisfaction feeding back into the game (growth, economy plan 5a).
- 6e open question, decided "no" for now: hand-driven laps don't count towards a line's measured lap.
