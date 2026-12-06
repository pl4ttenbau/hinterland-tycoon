@icon("res://assets/icons/nodes_3d/icon_depot.svg")
## Shared placement of depot buildings (RoadDepot3D, TramDepot3D): a depot stands at the end of its
## road or track with its entrance on that end, facing into the line.
##
## Each depot scene marks its entrance with a Marker3D (RoadEntrance, TrackEntrance). The building is
## placed so that marker lands exactly on the line end and the building's +Z axis points along the
## line. Swapping in a new depot mesh therefore only means moving that marker in the scene; no code
## changes. The subclasses only work out where the line end is and which way it runs.
class_name AbstractDepot3D extends GameEntity3D

## Put the building so `entrance` (a marker in this scene) stands at `at`, with +Z along `heading`.
## The heading is flattened: depots stand upright on slopes. False (nothing moved) when the heading
## has no horizontal part.
func place_entrance(entrance: Marker3D, at: Vector3, heading: Vector3) -> bool:
	var flat: Vector3 = Vector3(heading.x, 0.0, heading.z)
	if flat.is_zero_approx() or entrance == null:
		return false
	var facing: Basis = Basis.looking_at(flat, Vector3.UP, true)
	global_transform = Transform3D(facing, at - facing * entrance.position)
	return true
