# Road profiles and generated roads

How roads are drawn: their cross-section ("profile"), the textures, junctions, and the edge blend
shader. Since the generated-roads plan (December 2026) every road mesh is built in code from the
road's curve; there are no hand-made road tiles any more.

## Parts of a road

A road cut across. The left half mirrors the right:

```
            shoulder  footpath  kerb        roadway (carriageway)        kerb  footpath  shoulder
           ┌────────┬─────────┬─┐                                     ┌─┬─────────┬────────┐
  grass/   │ grass  │ paving  │▐│                                     │▌│ paving  │ grass  │  grass/
  terrain ~╲________│_________│▐│_____________________________________│▌│_________│________╱~ terrain
                               ↑         asphalt or cobblestone          ↑
                          step up ~10–15 cm                         step up
```

- **Roadway** (carriageway): the part vehicles drive on. Asphalt, cobblestone or mud;
  `drivable_width_metres` in the road types.
- **Kerb** (German: Bordstein): the edge stone between roadway and footpath. Not built yet.
- **Footpath** (German: Gehweg, Bürgersteig): the raised strip for pedestrians. Not built yet;
  planned as its own mesh with its own collision and shoulder (plan step 6).
- **Shoulder** (German: Bankett): the unpaved strip at the very edge, where the road meets the
  terrain. Built today as a flat top plus a slope, see below.

## The profile today

Every road type has the same shape; only width, height and textures differ.
`RoadMeshBuilder` (game/gamescripts/nodes/infr/road_mesh_builder.gd) sweeps it along the curve, one
cross-section every metre:

```
     roadway                 shoulder top     slope
   ───────────────────────●──────────────●
   mesh_height above       0.5 m wide,     ╲   1.0 m further out,
   the curve               0.05 m lower      ╲  0.6 m lower: below the terrain,
                                              ●  so no gap shows beside the road
```

Three surfaces, three textures, all from `game/jsondata/road_types.json`:

| Surface      | Road type key | Today                                     |
|--------------|---------------|-------------------------------------------|
| roadway      | `texture`     | rural asphalt, cobbles, mud, dirt path    |
| shoulder top | `shoulder`    | grassy gravel (rural), concrete (city)    |
| slope        | `slope`       | grass everywhere, so it blends in         |

A fourth key, `edge`, names what the roadway fades into at its edges (see the edge blend shader):
`edge_dirt`, compacted roadside dirt, for every type today. Without it the shoulder texture is used.

The city shoulder (`shoulder_city`, 256×1024 px for 0.5×2 m) is laid once across: its left side
meets the road, its right side has a worn edge towards the grass, and a joint crosses it every 2 m.

Collision covers the roadway and the shoulder top, not the slope: nothing should drive down it, and
the lane ground probe must not take it for road.

## Textures

All textures are tileable images laid out in metres, so roads, corners and junctions show them at
the same scale. The catalog is `game/jsondata/road_textures.json`; `tools/roads/textures.sh` cuts
and scales the sources in `assets/textures/roads/_source/` (kept locally, not in git) into
`assets/textures/roads/<name>/<name>_<map>.png`, and gives new outputs the import settings road
textures need (VRAM compressed, mipmaps, normal maps as normal maps). Maps: `_d` colour, `_n` normal (OpenGL), `_r`
roughness, `_ao` ambient occlusion.

The rural shoulder (`shoulder_rural`, grassy gravel) and the slope (`slope_grass`) come from the
terrain's own textures in `assets/textures/terrain_new/packed/`, so the roadside looks like the
landscape it runs into. Terrain3D packs them two maps to a file (`_dh` colour + height, `_nr` normal
+ roughness); a map file ending in `:rgb` keeps only the colour, `:a` takes the alpha as a grey map.

- `metres`: how much road one copy of the image covers, across and along.
- `tint` (optional): multiplies the image's colour, to match the terrain without editing the
  image. One number darkens or brightens (concrete 0.72), `[r, g, b]` also shifts the colour (the
  pale slope grass made darker and greener). Works with and without the edge blend shader.
- `directional`: the image is laid **once across** its strip (a road with edge lines, wheel ruts);
  otherwise it repeats every `metres` across (cobbles, grass, gravel).

Along the road, the texture position is the distance along the curve. Roads joined end to end carry
it on from one to the next (`RoadJoints.chain_textures()`): the next road starts where the last one
stopped, plus the rounded corner in between, and runs the same way. Without that, the pattern would
jump at every joint.

## Junctions

Where three or more roads meet, the road ends stop short and a flat patch covers the middle
(`RoadCrossing`, `RoadCrossing3D`): the convex hull of the road ends, which leaves room to turn.

- The patch continues the widest road's texture as if that road ran straight on through, so on a
  road passing through, the patch shows exactly the texture beneath it. Beyond that road's edges a
  directional texture is mirrored instead of repeated.
- A shoulder ring runs around the patch wherever no road continues beyond its edge, with the same
  shoulder top and slope as the roads.
- The patch lies 2 cm (`RoadCrossing.LIFT`) above the roads so it never flickers against a road
  passing beneath. Where its edge meets a road, a skirt hangs 8 cm down, lit and textured like the
  patch, so the step does not show as a dark slit from the road side. The collision leaves the
  skirt out.
- Side roads still meet the patch with a visible seam.

Sharp corners between two roads are rounded on the inside: both roads stop short and a corner piece
(`RoadCorner3D`) is built with the same builder along a rounded line.

## Edge blend shader

File: `assets/packed/shaders/road_edge_blend.gdshader`. Two kinds of strip use it, each with its own
material:

- **Roadway** (and junction patch), `RoadMeshBuilder.roadway_material()`: both edges fade into the
  road type's `edge` texture (roadside dirt), `ROADWAY_BLEND` = 0.35 m wide.
- **Shoulder top** (beside roads and round junctions), `RoadMeshBuilder.shoulder_material()`: the
  **inner** edge, next to the roadway, fades into the same dirt (`SHOULDER_INNER_BLEND` = 0.15 m);
  the **outer** edge, next to the slope, into the slope's texture (`SHOULDER_OUTER_BLEND` = 0.12 m).

So where the roadway meets the shoulder, both sides show dirt right at the seam, and the concrete
or grass of the shoulder no longer starts at a straight line. Slopes keep their plain material.

### What it does

Without it, the roadway's texture ends at a perfectly straight line where the shoulder begins, as if
cut out with scissors. Real roads don't end like that: asphalt crumbles at the edge, dirt and grit
creep onto cobbles. The shader fades the road texture into a second texture, the **edge texture**,
over the last few decimetres towards each edge, along a **ragged** line:

```
   seen from above, one edge of the road:

   shoulder │ edge zone (blend_width)  │ middle of the road
   ─────────┼──────────────────────────┼──────────────────────
   ░░░░░░░░░│▒▒▒▒░░▒▒▓▓▒▓▓▓████████████│██████████████████████
   ░░░░░░░░░│░░▒▒▒▒▓▓▓▓▓▓█████████████ │██████████████████████
   ░░░░░░░░░│▒░░▒▒▒▒▒▓▓▓▓▓▓▓▓██████████│██████████████████████
   ░ = edge texture, █ = road texture, ▒▓ = mixed; the border wanders
```

Across a whole city road, from the slope to the middle of the road:

```
   slope  │      shoulder top (0.5 m)      │           roadway
   grass  │ grass ▒ concrete ▒ dirt        │ dirt ▒ cobbles …
          │ outer blend      inner blend   │ roadway blend
                                     seam ─┘ (dirt on both sides)
```

The shader calls the strip's two edges **first** and **second**: for the roadway the left and the
right edge (both with the same texture), for a shoulder top the inner and the outer one.

### How it decides, step by step

For every pixel of the road:

1. **How far are the two edges?** The mesh tells the shader, for every point, its distance in
   metres to the first edge and to the second edge (the second UV channel, `UV2`).
2. **Noise:** a cloudy greyscale image, generated by Godot (`FastNoiseLite`), gives every point a
   value between 0 and 1. It becomes the point's **threshold**: where the noise is dark, the edge
   texture already wins at a small ramp value, so it reaches far into the road; where it is bright,
   only right at the edge. `noise_strength` sets how much the noise matters: 0 gives a straight,
   even fade, 1 a fully ragged one.
3. **The mix amounts, one per edge:** each distance becomes a **ramp** from 1 (right at that edge)
   down to 0 (`blend_width` or `outer_blend_width` metres inside, and everywhere further in). Where
   the ramp is above the point's threshold, that edge's texture shows; below it, the strip's own.
   `blend_softness` makes that a soft fade instead of a hard cut. The two blends are narrow and the
   strip wider, so they don't meet.
4. **The textures** are read: the strip at its normal position, the two edge textures at their own
   size in metres.
5. **Everything is mixed by those amounts:** first towards the first edge's texture, then towards the
   second's. Colour, normal map (bumps), roughness (shine) and ambient occlusion all change together,
   so the edge looks like a different material, not just a different colour.

**Laid out on the ground:** the edge textures and the noise are not placed along the strip but on
the world's ground, seen from above (world x and z in metres). The roadway and its shoulders are
separate meshes with their own texture coordinates; on the ground the dirt and the ragged line run
on across the seam between them without a jump. Roads never move, and dirt and grass have no
direction, so nothing shows that they don't turn with the road.

Right at the edge the ramp is 1, above every threshold, so the edge texture shows fully and meets
the shoulder without a line. In the middle of the road the ramp is 0 and only the road shows.

### Settings

| Parameter        | Default | Meaning                                                         |
|------------------|---------|-----------------------------------------------------------------|
| `blend_width`    | 0.35 m  | how far in from the first edge the blend can reach; 0 = off     |
| `outer_blend_width` | 0.35 m | the same for the second edge                                 |
| `blend_softness` | 0.08    | how soft the border is (0 = hard cut along the ragged line)     |
| `noise_strength` | 0.8     | how ragged: 0 = straight fade, 1 = fully noise-driven           |
| `noise_metres`   | 4 m     | how much road one copy of the noise covers; larger = calmer     |

Junction patches have no edges: their `UV2` is 1000 m, so the ramp is 0 everywhere and they stay
plain road.

### Switching it off

Project setting `hinterland/roads/edge_blend` (in `project.godot`, default `true`). Set it to
`false` in the Project Settings, or for one machine only in an `override.cfg` next to
`project.godot`:

```ini
[hinterland]
roads/edge_blend=false
```

Roadways and shoulder tops then use a plain `StandardMaterial3D` with their own texture: no shader, no extra cost, the
straight edge from before. It is read when the road materials are made, so restart the game after
changing it.

### Cost

The shader reads three sets of textures instead of one (thirteen images in all, with the noise), on
roadways and shoulder tops. Slopes keep their plain material. With every road of a type sharing
one roadway and one shoulder material, the cost is negligible next to the rest of the scene.

## Later

- **Footpaths and kerbs** (plan step 6): own mesh, collision and shoulder beside the roadway.
- **Bridges:** reduce or hide the slope.
- **Per-type blend settings** in `road_types.json` (a mud road blending wider), once the dirt
  texture is in and tuned in game.
- **Streaming:** build road meshes only near the player and free far ones.
