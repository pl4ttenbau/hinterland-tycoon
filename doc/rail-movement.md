# Train speed and the rail network graph

## Speed model

`TrainMovement` integrates a physical speed (`speed_mps`, metres per second) every
physics tick in `update_speed()`, then `move_forwards()` advances by it. The
`VehicleSpeed` fractions are unchanged for the UI: `speed.target` is the driver's
request and `speed.current` mirrors the physical speed, both as a fraction of the
consist's maximum speed. Writing `speed.current` from outside sets the physical speed.

`TrainDynamics` reads the consist on demand, so coupling and splitting need no
notification:

| Quantity | Source |
| --- | --- |
| Maximum speed | Slowest `max_speed_kmh` in the consist; 6 m/s (the former fixed speed) if none is known |
| Mass | Sum of service masses (`service_mass_tonnes`, else `mass_tonnes`); 10 t for a vehicle without mass. Plus the load: 75 kg per passenger, 0.5 t per unit of cargo (`GameConstants`); the brakes grow with it, so a full train stops like an empty one |
| Traction force | `min(tractive effort, 0.8 · power / v)`, summed over powered vehicles; when not authored, the tractive effort is what the wheels can transmit: adhesive mass × 9.81 × 0.30 (`RailPhysics.DEFAULT_ADHESION`; [prices](vehicle-pricing.md) keep their own 0.25) |
| Throttle | Opens from idle to full over 8 s (`NOTCH_UP_SECONDS`), shut while braking, releasing brakes or standing without a target |
| Running resistance | Strahl: `2.5 + k · ((v_kmh + 12) / 10)²` ‰ of the weight; k = 0.033 (passenger), 0.05 when freight wagons dominate |
| Rotating mass | ξ = 1.2 for locomotives running light, 1.06 for trains |
| Acceleration | `(traction − resistance − slope) / (ξ · mass)`, but at most 0.3 m/s² (`DRIVER_MAX_ACCELERATION`: drivers do not use full pull on light consists); the train settles where traction equals resistance if its target is out of reach; 0.3 m/s² for a motor without any data; zero for an unpowered consist |
| Brake percentage | Σ `braked_mass_tonnes` / mass; 65 % of a vehicle's mass when not catalogued, 0 for unbraked vehicles |
| Full brake | Brake percentage / 100 m/s² (0.65 by default), plus resistance; only when running over the planned stopping curve |
| Service braking | 50 % of the full brake: the brake control, lowering the target, and stopping ahead |
| Brake timing | Force builds up over 3 s (`BRAKE_BUILD_UP_SECONDS`) and releases over 2 s; power returns only after release. Stop planning adds 1.5 s of dead time for the build-up |

The formulas live in the stateless `RailPhysics` helper; `TrainDynamics` only collects
the consist's numbers. Stop planning uses the service brakes alone (never less than
0.05 m/s²), so trains stop slightly early rather than late.

### Slopes

`TrainMovement.get_slope_permille()` is the slope under the train, each vehicle counted with its weight;
its force is `m · g · slope`. Uphill it works against the locomotive, downhill it helps; the top speed still holds.

- **Scaled:** slopes count with `MAP_DISTANCE_SCALE` (0.66). The maps shorten distances but not heights, so
  their hills are steeper than the real ones. 83 ‰ in the Harz counts as 55 ‰.
- **Never stuck:** a train too heavy for a hill creeps up at 5 km/h (`HILL_CRAWL_MPS`) instead of blocking the line.
- **Only while driving:** trains brake as on level track. Stop planning knows no slopes, so
  otherwise they would run past signals and stops downhill.

The driving panel's speedometer has a fixed 0–120 km/h scale (the dial's 0–12 marks × 10).

### Movement authority

`get_movement_authority()` is the distance the train may still travel: the depot
rollout limit, the end of its known route (a buffer, an unset fork or a gauge
change), or the stopping point before the first [signal](#signals) ahead that shows
stop. The speed never exceeds `sqrt(2 · service deceleration · authority)`, so trains brake
smoothly to a stop there instead of halting instantly. The route is planned at least
the stopping distance plus 20 m ahead.

If the authority suddenly shrinks (a switch thrown ahead), the train brakes at the
brake-control rate; if that is not enough, the hard stop at the route end still applies.

## Junctions

A physical switch is one `RailJunctionData` (the junction). Each track endpoint at it
is a `RailJunctionArm`, which references its junction directly through
`junction`. The switch setting lives only on the junction. Positions group arms
into junctions while loading; nothing at runtime looks a junction up by position.

- `get_exit_track_nums(from)`: the root leads to every branch; a branch leads only back to the root.
- `set_connected_track(num)`: select a branch directly, for route setting.

Junctions choose their initial setting themselves; map JSON stores only which tracks
meet at a fork (`connectiveTracks`).

## Rail network graph

`RailNetworkGraph` (`game/gamescripts/services/routing/`) has one vertex per track
and direction of travel (`vertex_id(track_num, direction)`). Edges follow the junction
rules above and skip incompatible gauges, so branch-to-branch moves need a reversal and
are not edges. Entering a vertex costs its track's curve length; `find_path()` uses A*.
The graph describes topology only and ignores current switch settings.

`Managers.rails.get_network_graph()` builds it on first use and rebuilds after a
track is added or the network is edited.

## Signals

A `RailSignalData` sits on one track at `offset` metres from the track's first node and
protects one direction of travel (`NODES_INCREASE`, `NODES_DECREASE`) or `BOTH`.
`Managers.rails.signals` (a `RailSignalStore`) holds them for the session; they are not
saved yet. A track with signals cannot be erased.

Signals are automatic block signals (`RailSignalBlocks`). A signal shows stop while any
train body is on its block: the track ahead in the protected direction, up to the next
signal for that direction, a buffer, or a gauge change. The block follows the current
switch settings, so throwing a switch can change a signal's aspect.

`TrainMovement.get_signal_authority()` looks along the train's known route for signals
that protect its direction of travel and are still ahead of the leading vehicle's nose.
At the first one showing stop, the train must stand with its nose 2 m short of the signal.
A signal that turns red too late to stop for is overrun; the train continues through the block.

Players place signals from the circular menu ("Place rail signal") while standing on a
track. The facing defaults to the view direction. Until signal meshes exist, each signal
shows one `Label3D` per protected direction, beside the track on the right of the travel
direction: the signal name and GO (green) or STOP (red), refreshed four times a second.
Standing within 6 m of a signal adds "Remove rail signal" to the menu, which removes the
nearest one.

## Tests

```sh
godot --headless --path . res://tests/train_movement_test.tscn -- --no-mcp
godot --headless --path . res://tests/train_path_test.tscn -- --no-mcp
godot --headless --path . res://tests/rail_network_graph_test.tscn -- --no-mcp
godot --headless --path . res://tests/rail_signal_test.tscn -- --no-mcp
```
