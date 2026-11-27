@icon("res://assets/icons/icon_road_white.png")
class_name TramTrackStore extends AbstractInfrLineStore

@export var _list: Array[TramTrackData] = []
## Tram track views arrive with the visuals step (T2); the store already keeps them like roads do.
@export_storage var _containers: Array[InfrLine3D] = []

func _lines() -> Array:
	return self._list

func _views() -> Array:
	return self._containers

func _kind_name() -> String:
	return "tram track"

#region Get Tram Tracks
func get_all() -> Array[TramTrackData]:
	return self._list

## The tram tracks laid on one road.
func on_road(road_num: int) -> Array[TramTrackData]:
	var found: Array[TramTrackData] = []
	for track: TramTrackData in self._list:
		if track.road_num == road_num:
			found.append(track)
	return found
#endregion
