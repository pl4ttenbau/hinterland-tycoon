## What one side of a bus or tram stop looks like: a sign, a shelter or a goods shed. The root of every scene named in
## `model_scene_path` of game/jsondata/road_stop_types.json. Only the look: BusStop3D owns the station, the signs and the
## stock, and shows one of these on each side of the road it serves.
##
## To make a new one: put this script on the root, turn the model so that it runs along Z with the road at -X, and add a
## ClickableCollider called ShelterClick. The root stands BusStop3D's roadside offset (4 m) from the middle of the road,
## so move a deep model towards +X until it is off the lane.
@icon("res://assets/icons/nodes_3d/icon_station.svg")
class_name RoadStopMesh3D extends Node3D


## Where a model stands relative to the middle of the road: `offset_metres` beside it, along it, and facing it. The build
## preview and the finished stop both use this, so they match.
##
## `side_sign` is +1 for the side that serves increasing road nodes (right-hand traffic) and -1 for the opposite side,
## which is turned around so that it faces the road too.
static func roadside_transform(heading: Vector3, offset_metres: float, side_sign: float) -> Transform3D:
	var forward: Vector3 = heading * side_sign
	var offset: Vector3 = forward.cross(Vector3.UP).normalized() * offset_metres
	var orientation := Basis.IDENTITY if forward.is_zero_approx() else Basis.looking_at(forward)
	return Transform3D(orientation, offset)
