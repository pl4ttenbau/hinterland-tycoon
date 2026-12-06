@icon("res://assets/icons/icon_road_white.png")
@warning_ignore("missing_tool")
## A tram line: always double track (two 1000 mm tracks, ±1.2 m from the centre), laid on a host road.
##
## Its own line type (EnumInfrDomain.TRAM) rather than a road property, so tram track can later run on
## part of a road, or off-road on its own geometry. For now a track covers its whole host road: nodes
## and curve are copied from the road by follow(), never authored. Saved as {"num", "roadNum"} in
## world/<map>/jsondata/tram_tracks.json (TramMapper).
class_name TramTrackData extends AbstractInfrLine

## The road the track lies on.
@export var road_num: int = -1

## At a T fork this track is the side road: the road trams turn into and out of, while the other two
## form the main road trams go straight on along (TramMeeting.t_parts() explains the naming). Without
## the mark the geometry decides: the two roads most in line are the main road. Set it on a depot spur
## or side line that happens to line up better with one of the main roads than they do with each
## other, like the Knieper depot spur. Saved as "forkSide": true.
@export var fork_side: bool = false

@export var nodes: Array[TramNode] = []

## Held weakly: the road store owns roads, and a tram track must not keep an erased road alive.
var _host_road: WeakRef = null

#region Initialization
func _init() -> void:
	super(EnumEntityType.TRAM_TRACK)

static func of(_num: int, _road_num: int) -> TramTrackData:
	var inst := TramTrackData.new()
	inst.num = _num
	inst.road_num = _road_num
	return inst
#endregion

#region Host road
## Lay the track on `road`: one node per road node and the road's finished curve. Call again after
## the road changed shape.
func follow(road: RoadData) -> void:
	self.road_num = road.num
	self._host_road = weakref(road)
	self.nodes.clear()
	for road_node: AbstractInfrNode in road.get_nodes():
		var node := TramNode.of(road_node.index, road_node.position, self)
		node.handle_in = road_node.handle_in
		node.handle_out = road_node.handle_out
		node.is_end = road_node.is_end
		self.nodes.append(node)
	self.build_curve()
	self.line_changed.emit()

## The road this track lies on, or null before follow() or after the road was freed.
func host_road() -> RoadData:
	return self._host_road.get_ref() as RoadData if self._host_road != null else null
#endregion

## Height of the host road's surface above its curve, where the rails lie. Used when the road type
## is unknown (road types say 0.17-0.18 m).
const DEFAULT_SURFACE_HEIGHT: float = 0.18

## Height of the road surface above the track's curve: the rails lie on the road, not on its centre
## curve. Both the view (TramTrack3D) and the running tracks (TramTrackNetwork) use it.
func surface_height() -> float:
	var road: RoadData = self.host_road()
	var definition: RoadType = road.get_road_type() if road != null else null
	return definition.mesh_height_metres if definition != null else DEFAULT_SURFACE_HEIGHT

#region Nodes & Curve
func get_nodes() -> Array:
	return self.nodes

## A copy of the host road's curve, so the track matches the road exactly, including the road's own
## smoothing. Without a host road (not laid yet) the curve is built from the copied nodes as they are.
func build_curve() -> void:
	var road: RoadData = self.host_road()
	if road == null:
		super()
		return
	self.curve = road.ensure_curve().duplicate(true)
	self.curve_built.emit(self.curve)

## The copied nodes already carry the road's handles; smoothing them again would bend the track away.
func _smooths_curve() -> bool:
	return false
#endregion

func _to_string() -> String:
	return "TramTrack_%d" % self.num
