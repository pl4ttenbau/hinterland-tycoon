# Clicks in the world

How a mouse click reaches a house, a station or a train, and how to make something new clickable.

## The path of a click

1. `WorldInteraction` takes the mouse click, unless a dialog or a HUD button got it first.
2. `WorldPicker` shoots a ray from the camera (300 m) and reports the first body it hits.
3. `BaseEntityClickHandler` hands the click to that body.
4. A `ClickableCollider` passes it up to the first node with an `on_click()`, starting with itself and
   going up through its parents.
5. That node decides what happens: `Residence3D` opens its dialog, `RailJunction3D` flips the switch,
   `RailVehicle3D` lets the player board, or shows whose train it is when it isn't theirs.

`on_click()` returns whether the click did something. There is deliberately none in `GameEntity3D`:
otherwise every view would count as clickable. `RoadVehicle3D` is its own physics body, so the handler
asks it directly.

## Making something clickable

1. Give the thing's script an `on_click()`:

   ```gdscript
   func on_click() -> bool:
   	return GameDialog.open(MyDialog.create(my_data))
   ```

   `GameDialog.open()` shows the dialog only when no other one is open.
2. Put a `StaticBody3D` with the script `clickable_collider.gd` anywhere below it, with one or more
   `CollisionShape3D`. No subclass is needed.

## Solid or only clickable: layer 20

The body's collision layer decides whether you bump into it:

| Body | Layer | Mask | Player and vehicles | Mouse |
| --- | --- | --- | --- | --- |
| Solid and clickable (houses, platform deck) | 1 "World" (default) | default | bump into it | hits it |
| Only clickable (shelters, switches, survey signs) | 20 "ClickTargets" | 0 | pass through | hits it |

This works because the mouse ray tests all layers, while no collision mask in the game includes layer 20.
Keep it that way: a mask with layer 20 in it would make every click target solid for that body.

In a scene file, layer 20 is `collision_layer = 524288` (1 << 19). In code, use
`CollisionLayers.CLICK_TARGETS`. All layers are described in `game/gamescripts/collision_layers.gd`.

A thing can have both kinds of body. The passenger platform is the example
(`assets/meshes/infr/stops/passenger_platform/passenger_platform.tscn`):

- `StationBody`, layer 1: the deck you walk on.
- `BuildingClick`, layer 20: the shelter and the station board. You walk through them, and a click opens
  the station.

Fit click shapes closely to what can be seen. The ray stops at the first body, so a box that also covers
the air around a building catches clicks meant for the train behind it.

## Tests

`tests/clickable_collider_suite.gd` checks that a click reaches the right node in every house, industry,
depot, switch and bus stop scene, and that the passenger platform has one solid and one click-only body.
