# Minimap

The round map at the top right of the HUD: the land around the player, drawn like an old survey map.

- **What lies ahead is at the top.** The map turns with the player's camera, and N, E, S and W go round on the rim, so it
  is the compass too (the 3D compass went on 2026-12-29).
- **The ground** comes straight from Terrain3D's height maps on the graphics card. There is no second camera, so it costs
  next to nothing, and it always fits the terrain.

| Part | File |
|---|---|
| Scene | `scenes/ui/ingame/minimap.tscn`, placed in `ingame_overlay.tscn` |
| Place, heading, zoom, `to_map()` | `game/gamescripts/ui/minimap/minimap.gd` |
| Rim with letters | `game/gamescripts/ui/minimap/minimap_rim.gd` |
| Ground | `assets/packed/shaders/minimap_ground.gdshader` |
| Lakes, rivers, sea for shaders | `game/gamescripts/nodes/world/water_planes.gd`, also used by the grass |

## How the ground is drawn

For each pixel the shader works out its place in the world, reads the height there and at four points around it, and gets:

1. **Paper**, lighter on slopes facing north-west and darker on those facing away. Printed maps are always lit from there;
   with light from below, hills look like valleys.
2. **Contour lines** every 5 m of height (`contour_step`). They fade out on flat ground, where a line would become a blot,
   and on slopes so steep that they would touch.
3. **Water** wherever the ground is lower than a water plane, with a darker line along the shore.

Colours and strengths are uniforms at the top of the shader and can be changed in the scene's material.

## Putting something on the map

`Minimap.to_map(world_xz)` gives the place in pixels from the middle of the map. Beyond `radius()` it is outside.
