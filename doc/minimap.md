# Minimap

The round map at the bottom left of the HUD, standing on the plate with the player's position: the land around the player, drawn like a printed map with green land.

- **What lies ahead is at the top.** The map turns with the player's camera, and N, E, S and W go round on the rim, so it
  is the compass too (the 3D compass went on 2026-12-29).
- **It zooms out with speed:** 300 m across on foot and up to 10 km/h, 1.5 km from 80 km/h on, evenly in between. It counts
  the vehicle the player sits in, driving or riding along.
- **G hides it** and shows it again (input action `toggle_minimap`). A hidden map costs nothing. The position
  plate stays; it belongs to the bottom bar (`bottom_bar.tscn`) and is as wide as the map.
- **The ground** comes straight from Terrain3D's height maps on the graphics card. There is no second camera, so it costs
  next to nothing, and it always fits the terrain.

## Who does what

The scripts are in `game/gamescripts/ui/minimap/`, the scene is `scenes/ui/ingame/minimap.tscn`, placed in
`ingame_overlay.tscn`.

| Class | Job |
|---|---|
| `Minimap` | Brings the parts together, once per frame |
| `MinimapView` | Which piece of the world is shown (place, heading, metres across), and where a place lies on the map |
| `MinimapZoom` | How many metres across, by the player's speed; all zoom numbers are constants here |
| `MinimapGround` | The land: hands terrain, water and view to `assets/packed/shaders/minimap_ground.gdshader` |
| `MinimapLines`, `MinimapLineLayer` | Roads, railway and tram tracks; one layer each |
| `MinimapRouteLayer` | The way ahead of the vehicle the player sits in |
| `MinimapRibbon` | One road or track as triangles for `minimap_line.gdshader` |
| `MinimapIcons` | Draws the icons, on the map or at its edge |
| `MinimapVehicles` | The player's other vehicles as dots |
| `MinimapLabels` | Writes the names of towns and vehicles |
| `MinimapPlaces`, `MinimapPlace` | Finds what gets an icon: stations, town centres, industries, depots |
| `MinimapRim` | The letters and marks going round on the rim; the rim itself is the picture `assets/ui/theme/textures/gauge_frame.svg` |
| `WaterPlanes` | Finds lakes, rivers and sea for shaders (`nodes/world/water_planes.gd`), also used by the grass |

One frame:

```
player's camera ──> MinimapView <── MinimapZoom <── speed of the player's vehicle
                        │
                        ├──> MinimapGround
                        ├──> MinimapLines <── roads and tracks (once a second)
                        ├──> MinimapIcons <── MinimapPlaces (once a second)
                        └──> MinimapRim
```

## Roads and tracks

All roads of a map are one mesh in world metres, and so are all railway and all tram tracks. It is made once and again only
when something is built or removed. When the player moves, only its position, rotation and scale change.

`minimap_line.gdshader` gives the lines their width on the graphics card: as wide as in reality, but never thinner than a
few pixels, so they stay visible when zoomed out. It also cuts them off at the round edge and draws the white dashes of the
railways. The dark edges of the roads are the same mesh once more, a little wider, below all roads: that way no edge runs
across a junction. Colours and widths are in the materials in `minimap.tscn`.

## The route

In a vehicle that drives by itself, a thick line shows its way to the next point of its route, in the colour of its line,
or pink if it runs on a route of its own. It gets shorter while the vehicle drives and is gone while it stands at a stop. A
vehicle the player steers has no route. On roads the line is the curve the vehicle follows, on rails the tracks its plan
found (`RailRoutePath.points()`).

## Icons

The pictures are in `assets/icons/minimap/`. They are badges with one simple sign each, because they are drawn at 24 pixels
and smaller: round for places (stop sign, church, factory), square for depots (train, truck).

A place on the map has its icon where it is. A place outside sticks to the edge and shows the way there, but only up to 300 m beyond the edge (`MinimapIcons.EDGE_REACH`); its icon gets smaller with
the distance and fades out at the end. So on foot icons reach about 430 m from the player, at full speed about 950 m.

A new kind of icon is a new function in `MinimapPlaces`, added to `all()`.

Towns have their name below the icon (`MinimapPlace.label`), or above it if it covers clearly less of the other icons and
the player's arrow there (`MinimapLabels.goes_above()`). It is always upright. Icons at the edge have no name. A
name that would run into the rim moves towards the middle, or fades away if that is not enough. Of two names on top of each
other only the first is written.

## Vehicles

The player's vehicles are dots in the colour of their line, pink without one. The vehicle the player sits in is the arrow,
and the trucks of industries are not shown. While the map is at most 450 m across (on foot and up to nearly 20 km/h), the
dots have names. Town names come first where two would collide.

## Putting something new on the map

Make it a control of its own in `minimap.tscn` between `Ground` and `Player` (the arrow stays on top), with a `show_view(view: MinimapView)` like the
others have, and call that in `Minimap.refresh()`. `view.to_map(place)` gives the place in pixels from the middle of the
map; beyond `view.radius()` it is outside.

## How the ground is drawn

For each pixel the shader works out its place in the world, reads the height there and at four points around it, and gets:

1. **Green land**, lighter on slopes facing north-west and darker on those facing away. Printed maps are always lit from there;
   with light from below, hills look like valleys.
2. **Contour lines** every 5 m of height (`contour_step`). They fade out on flat ground, where a line would become a blot,
   and on slopes so steep that they would touch.
3. **Water** wherever the ground is lower than a water plane, with a darker line along the shore.

Colours and strengths are uniforms at the top of the shader and can be changed in the scene's material.
