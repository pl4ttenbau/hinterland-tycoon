# Soviet signal

Use `soviet_signal.tscn` in this folder for independent lamp switching. The child Model remains an external instance of `mesh/soviet_signal.gltf`.

The raw glTF has all three lamps on. The wrapper starts at red stop and applies one shared ShaderMaterial. Each mesh instance has independent `red_level`, `amber_level`, and `green_level` values from 0 to 1. Set these sliders on the scene root in the Inspector, or call:

```gdscript
signal_visual.set_lamps(1.0, 0.0, 0.0) # stop
signal_visual.set_lamps(0.0, 1.0, 0.0) # caution
signal_visual.set_lamps(0.0, 0.0, 1.0) # clear
signal_visual.set_lamps(0.0, 0.0, 0.0) # off
signal_visual.set_lamps(1.0, 1.0, 1.0) # all on, for testing
```

`set_aspect()` also accepts the script's `Aspect` enum: OFF, STOP, CAUTION, CLEAR, ALL_ON. These presets describe the visual state only; the wrapper itself contains no signalling/interlocking logic; RailSignalTool supplies the current block state. For fades or flashing, animate the root's brightness properties with a Tween or AnimationPlayer. There is no per-frame script loop.

One mesh, one material, 1,488 triangles. The unchanged albedo and new all-lamps emission map use the same 1024 x 1024 atlas layout. The shader darkens unlit glass and sets its emission to zero. A signal changing state does not modify the shared material or another signal.

Layout:
- `soviet_signal.tscn`, `.gd`, `.gdshader`, `_material.tres`: controllable wrapper and shared material.
- `mesh/soviet_signal.gltf` and `mesh/soviet_signal.bin`: exported mesh.
- `mesh/tex/`: albedo and all-lamps emission maps.

Front is +Z, up +Y, ground pivot at mast centre. Approximately 6.79 m tall. No collider, light nodes, or gameplay wiring added. The shader uses emission; scene/environment settings determine bloom.

Verified in an isolated Godot 4.7.2 Mobile/Vulkan test: independent off/stop/caution/clear/all-on states; shared mesh/material; brightness clamping and fading values; scene import; one surface and 1488 triangles. A rendered five-state comparison is stored with the asset-generation project. RailSignalTool now uses this scene for placed railway signals: red for an occupied block, green for a clear block, and two independent masts for BOTH directions. Amber remains off until caution look-ahead is implemented. The extended rail-signal test scene passes; a manual main-game playthrough has not been performed.
