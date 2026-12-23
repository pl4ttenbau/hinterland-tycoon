# Hinterland Tycoon

**Build and drive historic narrow-gauge railways through rural Germany, Poland, and Sachalin.**

Hinterland Tycoon is a transport simulation in development, built with Godot. Its heart is narrow-gauge railways: historic locomotives, village stations, freight sidings, and the countryside between them. Walk through the world, get behind the controls, and connect settlements and industries by rail and road.

[Try the project](#try-it) · [Controls](#controls) · [Get involved](#get-involved) · [Development docs](#development)

![Narrow-gauge steam train near Drei Annen Hohne on the Harz map](doc/img/preview_harz_steam_train.png)

*A steam train near Drei Annen Hohne on the Harz map — December 2026 development screenshot.*

## What you can explore

- **Historic railways:** drive trains, assemble consists, couple and split vehicles, and work with different track gauges.
- **A world beyond the cab:** explore on foot, enter and leave vehicles, and use the action wheel for nearby tasks.
- **Rail and road connections:** build track, place stops and signals, and drive road vehicles and trams.
- **Passengers and freight:** transfer goods, supply industries, and set up road and tram route plans and lines. Automatic routes for railway trains are still to come.
- **Regional landscapes:** maps inspired by real places, with villages, towns, fields, and industry.

This is a development prototype. Features and maps are at different stages of completion, and bugs and unfinished menus are expected. Save/load is not implemented yet.

![Wernigerode in Hinterland Tycoon, August 2025](doc/img/preview_wernigerode.png)

*Wernigerode — August 2025 development screenshot.*

## Maps

The repository contains these regional settings. Years below are the maps' configured starting years; scenery and vehicle coverage are works in progress.

| Map | Starting year |
| --- | --- |
| MPSB | 1929 |
| Franzburger Kreisbahn | 1955 |
| Harz Mountains | 1958 |
| Gdańskie Koleje Dojazdowe | 1968 |
| Sachalin | 1970 |

## Try it

Run from source with **Godot 4.7.2**, the version used for development in this checkout.

1. Clone or download this repository. For Git:

   ```sh
   git clone https://github.com/pl4ttenbau/hinterland-tycoon.git
   ```

2. Open `project.godot` in Godot and wait for the initial asset import to finish.
3. Press **F5** to run the project.
4. Choose **New Game**, select a map, and give the world time to load.
5. Explore on foot and **right-click** to open the action wheel. It offers tasks for your current situation, including building, inventory, and vehicle interactions.

Start with a short journey or one local connection. If something fails, a report with the map, steps, and error output helps us fix it.

## Controls

| Key / input | Action |
| --- | --- |
| W / A / S / D or arrow keys | Move on foot; drive road vehicles |
| Mouse | Look around on foot |
| Right mouse button | Open the action wheel |
| E | Enter or leave a vehicle |
| H | Horn / whistle |
| C | Company information |
| L | Lines |
| V | Vehicles |
| P | Pause or resume the world |
| N | Skip three game hours ahead (debug builds only), e.g. to see the evening or night sky |
| K | Toggle cinematic mode: hide the HUD and FPS monitor; keep the action wheel available |
| O | Save a PNG of the current view |
| Escape | Close a dialog or cancel the current interaction |

For a clean screenshot, press **K**, close the action wheel and any dialogs, frame the scene, then press **O**. Screenshot capture saves what is visible, including any open UI. Opening a dialog restores the GUI; K is ignored while a dialog or the main menu is open.

Images are saved in `user://screenshots` inside the game's Godot user-data folder. On a typical Linux setup this is `~/.local/share/godot/app_userdata/HinterlandTycoon/screenshots/`. The log reports the full saved path.

## Get involved

Interested in small railways, historic vehicles, rural scenery, or transport simulation? There are useful ways to help at every scale:

- **Playtest a local journey.** Tell us which map you tried, what you expected, and what happened. [Report a bug or suggest an improvement](https://github.com/pl4ttenbau/hinterland-tycoon/issues).
- **Bring local knowledge.** Railway history, station layouts, period photographs with provenance, and details of village life can make these places more convincing.
- **Contribute code or assets.** Pick a small change, include reproduction or verification steps, and credit the sources and permissions for any models, textures, or sounds. For larger changes, open an issue first so we can agree on the direction.
- **Help show the game.** Capture a train at work, a village street, or a wider view of the network. Include the map and what the image shows. See the [presentation and screenshot notes](doc/project-presentation-notes.md) for ideas.

Star or watch the repository if you want to follow development, and share the project with someone who would enjoy this kind of railway.

## Development

Gameplay code lives in `game/`, shared scenes in `scenes/`, regional content in `world/`, and models, textures, sounds, and UI assets in `assets/`.

- [Automated tests and running individual suites](tests/README.md)
- [World services](doc/world-services.md)
- [Terrain3D: updating, saving and pitfalls](doc/terrain3d.md)
- [Train movement and dynamics](doc/rail-movement.md)
- [Passenger transit](doc/passenger-transit.md)
- [Industry production](doc/industry-production.md)
- [Vehicle import workflow](doc/vehicle-import-workflow.md)

## Credits

Special thanks to:

- [Pitagoras991](https://steamcommunity.com/profiles/76561198141027079/myworkshopfiles/) for the Wismar railbus, Umbauwagen and Länderwagen assets, UV mapping, and moral support.
- ComradeSpaceFix from the W&R Soviet Republic WO project. Some vehicle and generation pipeline
  - "Caspar" for texture improvements!
- Reiner Prokein — reinerstilesets.de.
- [emzetgie](https://steamcommunity.com/profiles/76561198965772146/myworkshopfiles/?appid=784150) for the Polish house models.
- Konrad for the village life enhancements.

Built with Godot and addons including [Terrain3D](addons/terrain_3d/README.md), [PathMesh3D](addons/PathMesh3D/README.md), Basic FPS Player, and [Loggie](addons/loggie/). See each addon for its authors and licence.

## Licence

Code is licensed under **MIT**. The project's own models, textures, maps, sounds, and other media are **all rights reserved** unless stated otherwise. Third-party components retain their own licences. See [LICENSE.md](LICENSE.md) for details and asset attribution.
