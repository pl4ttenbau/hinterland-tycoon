## The icons on the minimap. Places on the map have their icon where they are; places a little outside it stick to the
## edge and show the way there. The farther away such a place is, the smaller its icon, and beyond EDGE_REACH there is none:
## otherwise the whole edge would be full of icons on every map.
class_name MinimapIcons extends Control

## Width of an icon on the map, in pixels.
const ICON_SIZE: float = 24.0
## How far beyond the edge of the map a place may be to get an icon there, in metres.
const EDGE_REACH: float = 300.0
## Size of an icon at the edge whose place is EDGE_REACH away, compared to ICON_SIZE.
const FARTHEST_SCALE: float = 0.55
## From this share of EDGE_REACH on the icon fades away, so it doesn't vanish all at once.
const FADE_FROM: float = 0.7
## Seconds between two looks at what there is: stations and industries are built and removed now and then, not every frame.
const REFRESH_SECONDS: float = 1.0

var places: Array[MinimapPlace] = []
var _view := MinimapView.new()
var _since_refresh: float = REFRESH_SECONDS


func _process(delta: float) -> void:
	_since_refresh += delta
	if _since_refresh < REFRESH_SECONDS or not is_visible_in_tree():
		return
	_since_refresh = 0.0
	places = MinimapPlaces.all()


func show_view(view: MinimapView) -> void:
	_view = view
	queue_redraw()


func _draw() -> void:
	# Icons at the edge first: what is really on the map lies over them.
	for at_edge: bool in [true, false]:
		for shown: MinimapPlace in places:
			var beyond: float = metres_beyond(_view, shown.place)
			if beyond >= EDGE_REACH or (beyond > 0.0) != at_edge:
				continue
			var far: float = beyond / EDGE_REACH
			var see_through: float = 1.0 - smoothstep(FADE_FROM, 1.0, far)
			var box: Rect2 = icon_box(_view, shown.place)
			box.position += size / 2.0
			draw_texture_rect(shown.icon, box, false, Color(1, 1, 1, see_through))


## Where there are icons now, in pixels from the middle of the map, so that names can keep clear of them.
func icon_boxes(view: MinimapView) -> Array[Rect2]:
	var result: Array[Rect2] = []
	for shown: MinimapPlace in places:
		if metres_beyond(view, shown.place) < EDGE_REACH:
			result.append(icon_box(view, shown.place))
	return result


## The square the icon for `place` fills, in pixels from the middle of the map.
static func icon_box(view: MinimapView, place: Vector2) -> Rect2:
	var far: float = minf(1.0, metres_beyond(view, place) / EDGE_REACH)
	var icon_size: Vector2 = Vector2.ONE * ICON_SIZE * lerpf(1.0, FARTHEST_SCALE, far)
	return Rect2(icon_place(view, place) - icon_size / 2.0, icon_size)


## Where the icon for `place` goes, in pixels from the middle of the map: at the place itself, or at the edge in its
## direction.
static func icon_place(view: MinimapView, place: Vector2) -> Vector2:
	return view.to_map(place).limit_length(edge(view))


## How many metres `place` lies beyond the line where icons stop; 0 on the map.
static func metres_beyond(view: MinimapView, place: Vector2) -> float:
	return maxf(0.0, view.centre.distance_to(place) - edge(view) * view.metres_across / view.pixels_across)


## How far from the middle an icon may be, in pixels, so that all of it is on the map and none under the rim.
static func edge(view: MinimapView) -> float:
	return view.radius() - ICON_SIZE / 2.0 - 2.0
