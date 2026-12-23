Shared daylight
===============

All maps and the default terrain instance `day_environment.tscn`:

```
DayEnvironment        day_environment.gd
├─ EditorLighting     editor_lighting.tscn: neutral procedural sky + fixed sun
├─ GameLighting       game_lighting.tscn: Sky3D day and night
└─ LocalReflections
```

The root script keeps one lighting and frees the other when it starts: maps in
the editor get EditorLighting (neutral light for editing, user 2026-12-20), the
game gets GameLighting. Opening `day_environment.tscn` itself keeps both (Godot
then warns about two WorldEnvironments); tune each lighting in its own scene.

GameLighting is the Sky3D addon (`addons/sky_3d`, see `UPSTREAM.txt` there):
sun, moon, stars, clouds and sky colour follow the time of day. The root exports
`time_of_day` (hours); in the game it follows the game clock. Sky3D's own clock
is off. Its children (SunLight, MoonLight, SkyDome, TimeOfDay) are saved in
`game_lighting.tscn`; change them there, not in a map.

Look: AgX, exposure 1.2, ambient energy 1.2, restrained glow, contrast 1.03 and
saturation 1.04. The sun keeps the old shadow setup: filtered shadows, bias 0.15,
opacity 0.9, two blended splits fading from 60 to 120 m. The moon casts no
shadows. SDFGI, SSIL, volumetric fog and SSAO stay disabled. SSAO was tested in a
fixed MPSB view and was the largest additional GPU cost; its mild
radius/intensity settings remain available for a future higher quality mode.
Project settings retain Low, half-resolution SSAO with a distance fade if enabled.

Cost: in MPSB the first Sky3D defaults dropped the editor run to about 40 fps
(before: an estimated 55, not measured). These settings brought it back to about
50 (accepted 2026-12-19):
- sun shadows as before (two splits, 120 m) instead of Sky3D's four splits,
- sky radiance map 64 px, updated incrementally over several frames
  (`sky_process_mode`, `sky_radiance_size` on Sky3D and its Sky resource), and no
  clouds, stars or moon in reflections (`detailed_reflections` off),
- Sky3D's own screen-space fog off (`SkyDome.fog_enabled`); Godot's distance fog
  is used instead.
The 3D cumulus clouds are the next suspect if more speed is needed. They render
in the game but not in the editor viewport (probably the quarter-resolution
pass, `cumulus_quarter_res`).

Fog is disabled in the saved GameLighting environment. `day_environment.gd`
enables it on a private Environment copy when the game runs, preserving the
saved fog density and color.

The MPSB camera-distance dark band is still under investigation. The latest
shadow settings are a conservative mitigation, not a confirmed complete fix.

`LocalReflections` creates at most four outdoor probes at runtime, prioritizing
depot yards, then stations, and skipping sites within 60 m of an existing probe.
Each covers 80 x 30 x 80 m, captures from 4 m above the site, and blends over 8 m.
The shared reflection atlas uses 128-pixel faces with eight available slots.
Capture LOD is reduced and captured shadows are disabled to limit startup work.
No continuously updating or camera-following probes are used.

Captures exclude Water and Vehicles; spawned train geometry is normalized onto
the existing Vehicles render layer, including legacy models authored on Deco.
Vehicles still receive probe reflections. Sky reflections cover the rest of the
map. Diffuse ambient lighting continues to come from the shared sky everywhere.

Loading/construction signals request a debounced refresh after 0.75 seconds.
Captures are staggered by eight frames. The periodic world-update tick does not
refresh them. For future construction paths that emit no existing spawn signal,
call `DayEnvironment/LocalReflections.request_refresh()` after the geometry is ready.
Probe settings and the budget can be overridden on the LocalReflections instance;
set `max_probes` to zero to use sky reflections alone.

The automatic probes are outdoors. A future accessible interior should use a
separate room-sized probe with Interior and Box Projection enabled.

Regression check (from the project root):

```sh
godot --headless --path . --log-file /tmp/world-environment-tests.log res://tests/world_environment_test.tscn -- --no-mcp
```

The check covers shared map dependencies, daylight settings, vehicle capture
exclusion, probe limits/spacing, translated environments, loading debounce,
construction refreshes, and absence of recaptures on periodic world ticks.
