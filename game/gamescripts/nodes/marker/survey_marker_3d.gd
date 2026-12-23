## The scene shares the road stops' mouse-only collision layer.
class_name SurveyMarker3D extends ClickableCollider

var marker_num: int
var readings: Dictionary[String, float]


## Clicked in the world; the marker is its own ClickableCollider. Shows its readings.
func on_click() -> bool:
	return Prospecting.open_marker(marker_num)
