# Handoff: Tumauzd terrain from 3.125 m to 1 m

Written 2027-01-01. Nothing is changed yet; this note collects what was found and a plan.

## What the user wants

Tumauzd's terrain tiles are 800 m wide, all other maps have 256 m ("that sucks! maybe we can even
change that"). It came up while planning a grid for finding nearby roads and tracks, whose squares
shall be a fraction of a terrain tile.

## The situation

| | Tumauzd | Other maps |
| --- | --- | --- |
| Distance between terrain points (`vertex_spacing`) | 3.125 m | 1 m |
| Points per tile (`region_size`) | 256 | 256 |
| Tile width | 800 m | 256 m |
| Tiles | 25 (5 × 5) | 123–257 |
| Map size | 4000 × 4000 m | Gdansk and Sachalin about the same |

**Why it is like this:** the heights come from a 1280 × 1280 picture, one sample per 30 m of real
ground. It was stretched to 4 km by pulling the points apart.

**What is bad about it,** besides the tile size: the ground can only bend every 3 m. Road and rail
beds, ditches and banks can't be shaped properly, and painted textures have a 3 m grain.

**Now is the cheapest moment.** The map is still empty: no roads, tracks, towns, houses or
industries. Checked on 2027-01-01:

- The heights of all 25 tiles equal `world/tumauzd/source/tuma_v1_1280_rgb16f.exr` exactly. Nobody
  sculpted by hand.
- Painted so far: 235 roads (texture 11) and the railways (texture 3), both by scripts in
  `world/tumauzd/source/road_paint` and `rail_paint`. All 25 tiles are still exactly as the scripts
  left them, so there is no hand painting to lose.

## Recommendation: new terrain with 1 m between points

Calculate the heights in between, and import them as a normal 1 m terrain. The map keeps its size and
**all coordinates stay valid**, including the planned towns and industries in `source/planning`.

- 16 × 16 = 256 tiles, as many as Gdansk.
- Probably 30–60 MB instead of 2.9 MB, judging by Gdansk (44 MB) and Sachalin (58 MB). They should go into Git LFS,
  see step 0.
- It adds **no real detail**, only a smooth surface that can be shaped later.
- More terrain data to load and hold in memory, like on Gdansk.

**Rejected: only making the tiles smaller** (`region_size` 64 gives 200 m tiles). It is quick, but the
ground stays coarse and the tiles still don't match the other maps.

## Steps

Each step is checked before the next one.

0. **Terrain files into Git LFS** (user's idea, 2027-01-01), before the new tiles are committed.
   Needs the rule `world/*/heightdata/*.res filter=lfs diff=lfs merge=lfs -text` in `.gitattributes`
   (and its comment, which says map data stays in plain git), then `git add --renormalize` by the user.
   Claude's shell has no git-lfs, so the user commits terrain files from then on.
1. **Safety copy.** `world/tumauzd/source` is ignored by git, so the source files exist only on
   the user's disk. Copy `heightdata` and `source` elsewhere first. The user freed disk space (15 GB) on
   2027-01-01.
2. **Heights.** A script turns the 1280 × 1280 samples into a 1 m grid.
   - Old sample `i` lies at `i * 3.125` m. The last one is at 3996.875 m, not 4000.
   - Use a smooth (cubic) interpolation; a linear one leaves visible creases every 3 m.
   - Cubic can overshoot next to steep steps (neighbours differ by up to 3.2 m). Limit each
     result to the lowest and highest of its surrounding samples, so that banks and lake beds stay put.
   - 16 tiles are 4096 m wide. Repeat the edge heights for the last 99 m, or leave them out.
   - Check: at every old sample position the new height is within a few centimetres of the old one
     (samples lie on whole metres only every 25 m, compare by interpolating), and the shoreline at
     Y = 0 has not moved by more than about 1 m.
3. **Import** into a new folder first, not over the old one. `source/import_tuma.gd` shows how the
   first import was done; it has the picture's name, spacing 3.125 and 5 × 5 tiles written into it.
4. **Paint roads and railways again** from `road_trace.json` / `rail_trace.json` and the line data
   in `source/planning/planning_layers.geojson`. Do **not** scale up the painted data: each point
   packs texture numbers and flags into one number, which can't be averaged. Painting from the lines
   also gives clean edges instead of 3 m steps. The paint scripts assume the old grid as well.
5. **Switch the map over:**
   - `mapscenes/terrain/terrain_tumauzd.tscn`: `vertex_spacing` back to 1 (remove the line).
   - `jsondata/mapinfo.json`: `rasterSize` from 1280 to **3998** (the GPS bounds belong to the first
     and last sample, 0 and 3997 m), and the `terrainReference` block (spacing, tiles, widths).
     `WorldUtils.world_pos_to_gps_coords()` multiplies by the spacing, so GPS would be wrong otherwise.
   - `source/validate_world.gd` checks for 1280 and 3.125.
   - Remove the old 25 files. Old and new names overlap (`terrain3d_00_00` exists in both), so a
     mixture would load without an error and look broken.
   - Keep `tuma_terrain_raycaster.gd`: it is needed for the deep lake beds, not because of the spacing.
6. **Look at the result** (user): water edges, noise and size of the ground textures, tile borders,
   and how the FPS compare with before.

## Watch out

- **Close the editor** before replacing terrain files; it may save its old copy over them.
  See [terrain3d.md](terrain3d.md), also for materials losing their settings.
- Claude can't run Godot here. The user runs the import and the tests.
- New files must be written in place, not copied with `cp` (access rights).
- `import_manifest.json` lists a 1334 × 1334 GeoTIFF with different corner coordinates than the map.
  Don't use it for the missing edge without checking its position.

## Open questions for the user

- The last 99 m at the south and east edge: repeat the edge, or let the map end at 3997 m?
- The source notes want some larger hills restored later ("selectively restore larger hills"). Doing
  that before step 3 saves a second import.

## Related: the grid for roads and tracks

The user wants the squares to depend on the terrain tiles, a quarter or smaller. Planned: an **eighth
of a tile**, 32 m on normal maps, worked out from `region_size * vertex_spacing`. Until this is done they are 100 m on Tumauzd. That works,
it is just coarser, so neither task has to wait for the other.
