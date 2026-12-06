## Session-owned rail waypoints (RailMarkerData), ready to be included in a future game save, like
## RailSignalStore and RoadMarkerStore. Held by RailsLoader.markers.
class_name RailMarkerStore extends Resource

@export var markers: Array[RailMarkerData] = []


## The number for a new marker: one above the highest in use, starting at 1.
func next_num() -> int:
	var next: int = 1
	for marker: RailMarkerData in self.markers:
		next = maxi(next, marker.num + 1)
	return next


func add(marker: RailMarkerData) -> void:
	self.markers.append(marker)


## Remove `marker`; false when it was not in the store.
func remove(marker: RailMarkerData) -> bool:
	var index: int = self.markers.find(marker)
	if index < 0:
		return false
	self.markers.remove_at(index)
	return true


func get_by_num(num: int) -> RailMarkerData:
	for marker: RailMarkerData in self.markers:
		if marker.num == num:
			return marker
	return null


func get_on_track(track_num: int) -> Array[RailMarkerData]:
	var found: Array[RailMarkerData] = []
	for marker: RailMarkerData in self.markers:
		if marker.track_num == track_num:
			found.append(marker)
	return found
