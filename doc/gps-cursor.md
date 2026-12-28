# Place the world cursor from GPS

Open the world scene (a `WorldMapScene`), select its `WorldCursor3D`, and enter decimal **latitude, longitude** under **GPS** in the Inspector. Click **From GPS Coords**. The cursor moves to that location and samples the open Terrain3D for its height; a running game world is not required. **Put On Ground** resamples terrain at the current cursor position, including zero and negative heights.

The world scene's `map_key` must match a folder under `res://world`, with GPS metadata in `jsondata/mapinfo.json`. For this new map, the key is `gdansk`. The scene's exported `terrain` reference is preferred; nested Terrain3D nodes with other names are also supported.

For area A, useful town-centre reference points from the downloaded OpenStreetMap extract are:

| Place | Paste into GPS |
| --- | --- |
| Nowy Dwór Gdański | `54.2146299, 19.1150846` |
| Nowy Staw | `54.1342754, 19.0086861` |
| Tczew | `54.0865756, 18.7936245` |
| Former Gdańsk narrow-gauge station | `54.346686, 18.672508` |

Gdańsk's central place marker is west of area A and will be rejected as outside the selected bounds. These are reference points for placement, not historical town footprints.

## Coordinate convention

`longLat.topLeft` and `bottomRight` store `[latitude, longitude]` at the outer heightmap sample centres. An N-sample edge has N−1 intervals. For a geographic raster, longitude increases along world X and latitude decreases along world Z. Fractional sample positions are preserved.

If `sizeAndPos.projectedBounds` is present, it takes precedence over `longLat` for GPS placement. Its `topLeft` and `bottomRight` are `[easting, northing]` in metres in the declared `crs`, with `pixelReference: "sampleCenters"`. The map's own UTM zone is used even beyond its nominal zone boundary. Easting increases along world X and northing decreases along world Z. A declared but invalid projection is rejected, not silently replaced by geographic interpolation.

### Calibrated UTM maps

Franzburger, MPSB and Harz use `EPSG:25832` (ETRS89 / UTM 32N). MPSB and Harz bounds were estimated by matching the original EXR source to both local georeferenced elevation rasters `srtm_germany_dtm.tif` and `DE/10_DEM_y50x10.tif` in the MapMaking directory. Geographic, Web Mercator and UTM grid fits were compared; UTM had the strongest terrain/slope agreement. The adopted corners are the midpoint of the two UTM fits, rounded to the nearest metre:

| Map | NW sample (E, N) | SE sample (E, N) | Elevation correlations (SRTM / second DEM) |
| --- | --- | --- | --- |
| MPSB | 771934, 5999937 | 811815, 5960070 | 0.980 / 0.942 |
| Harz | 606305, 5751902 | 627949, 5730253 | 0.9995 / 0.9993 |

These are terrain-derived estimates, not the original surveyed geotransforms. The two fit corners agree within roughly 7 m for MPSB and 5 m for Harz, but absolute accuracy also depends on the DEMs and original export. Sampled imported terrain regions matched the EXRs at their existing zero raster offsets and vertex spacing 1; hand-placed features may intentionally differ from their real locations.


`rasterOffset` is the imported sample origin, in the same sample-coordinate units as Terrain3D's importer `import_position`, not metres. It must match the actual terrain import location, including any centred/negative offset. Conversion applies that offset and then multiplies by `Terrain3D.vertex_spacing`. The cursor sets its global position, so moving a cursor parent does not offset the result.

Invalid coordinate text, missing/degenerate metadata, coordinates outside the GPS bounds, or missing terrain height leave the cursor unchanged and report a warning. The conversion utility returns `Vector2(INF, INF)` for a failed conversion rather than a valid-looking origin.

## Regression checks

```sh
godot --headless --path . --script res://tests/gps_cursor_test.gd -- --no-mcp
```

The suite covers rectangular rasters, all four corners, offsets, fractional positions, the real Gdańsk bounds, a Nowy Dwór reference point, malformed input, missing metadata, absent terrain, negative terrain heights, non-default vertex spacing, transformed cursor parents and nested terrain lookup.

The current Gdańsk terrain is imported at sample offset `[-1800, -1800]` with vertex spacing 1. The map metadata records that offset; town coordinates are therefore centred around the world origin.
