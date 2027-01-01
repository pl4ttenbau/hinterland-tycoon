@icon("res://assets/icons/icon_road_white.png")
class_name RoadsLoader extends AbstractInfrLineLoader

## A road was cut in two (RoadSplitter). Sent before network_changed, so whoever keeps a place on a road can move it before
## vehicles look for their way again.
signal road_splitted(split: RoadSplit)

@export var storage: RoadStore = RoadStore.new()
@export var markers: RoadMarkerStore = RoadMarkerStore.new()

func _ready() -> void:
	var tool: Node = load("res://game/gamescripts/nodes/marker/road_marker_tool.gd").new()
	tool.roads = self
	add_child(tool)
	# Splits and erased crosses change which road ends meet; re-align the joints so the changed
	# roads still join without seams. Their views redraw on curve_built.
	network_changed.connect(_align_joints)

var network_revision: int = 0

#region Road Loading
func load_roads() -> void:
	var full_json_path := MapPaths.json(GlobalState.selected_map_name, "roads")
	var roads_arr_str: String = FileAccess.get_file_as_string(full_json_path)
	for json_road in JSON.parse_string(roads_arr_str):
		self.storage.add(RoadMapper.road_from_data_json(json_road))
	# Before anyone copies or draws the curves: tram tracks copy them, views warp meshes along them.
	self._align_joints()
	SignalBus.roads_loaded.emit(self.storage.get_all())

## Give roads meeting at joints seamless ends, see RoadJoints: a shared end direction at gentle
## joints, a rounded corner piece at sharp ones. After a network change the roads are already
## spawned, so the corner pieces are replaced too; at load time spawn_roads() makes them.
func _align_joints() -> void:
	RoadJoints.align(self.storage.get_all())
	if not self._corners.is_empty() or not self._crossings.is_empty() or not self.storage.get_containers().is_empty():
		self._spawn_corners()
#endregion

#region Road Spawning
## The rounded corner pieces (RoadCorner3D) currently shown, replaced as a whole by _spawn_corners().
var _corners: Array[RoadCorner3D] = []
## The crossing patches (RoadCrossing3D) currently shown, replaced with the corners.
var _crossings: Array[RoadCrossing3D] = []

func spawn_roads():
	for road in self.storage.get_all():
		spawn_road(road)
	self._spawn_corners()
	# emit signals
	SignalBus.roads_spawned.emit()

## Replace all corner pieces and crossing patches with fresh ones from the roads' current trims.
## A corner looks like the view of its first road, a patch like the widest road at its crossing;
## one whose road has no view (unknown road type) is skipped.
func _spawn_corners() -> void:
	for old: RoadCorner3D in self._corners:
		if is_instance_valid(old):
			old.queue_free()
	for old: RoadCrossing3D in self._crossings:
		if is_instance_valid(old):
			old.queue_free()
	self._corners.clear()
	self._crossings.clear()
	for crossing: RoadCrossing in RoadJoints.crossings(self.storage.get_all()):
		var widest: RoadWay3D = self.storage.find_container(crossing.widest_road().num)
		if widest == null:
			continue
		var patch: RoadCrossing3D = RoadCrossing3D.of(crossing, widest)
		add_child(patch, true)
		self._crossings.append(patch)
	for corner: RoadCorner in RoadJoints.corners(self.storage.get_all()):
		var look: RoadWay3D = self.storage.find_container(corner.first.road.num)
		if look == null:
			continue
		var view: RoadCorner3D = RoadCorner3D.of(corner, look)
		add_child(view, true)
		self._corners.append(view)

## The corner pieces currently shown. For tests and debugging.
func get_corner_views() -> Array[RoadCorner3D]:
	return self._corners

## The crossing patches currently shown. For tests and debugging.
func get_crossing_views() -> Array[RoadCrossing3D]:
	return self._crossings

func spawn_road(road: RoadData):
	var instanciated: RoadWay3D = RoadWay3D.of(road)
	if instanciated == null:
		return
	add_child(instanciated, true)
	self.storage.add_container(instanciated)
	SignalBus.road_spawned.emit(instanciated)
#endregion

#region Building
## Puts a road the player has built into the world. It gets its number here, joins the roads its points touch, and vehicles,
## houses and industries can use it at once. Ask join_problem() first.
##
## Roads are only connected at their ends. So where an older road is touched anywhere between its ends, or the new one at a
## middle point, that road is cut in two there (RoadSplitter).
func build_road(road: RoadData) -> void:
	road.num = self.storage.next_num()
	road.line_name = "New Road %d" % road.num
	# An older road that is touched between two of its points gets one there.
	for node: RoadNode in road.nodes:
		for other: RoadData in _roads_passing(node.position):
			RoadSplitter.add_point(other, node.position)
	var joined: Array[RoadNode] = []
	var touched: Array[RoadNode] = []
	for node: RoadNode in road.nodes:
		var others: Array[RoadNode] = nodes_at(node.position)
		touched.append_array(others)
		if not others.is_empty():
			joined.append(node)
	self.storage.add(road)
	spawn_road(road)
	# A cut moves points to a new road, but they remain the same points. So each one still knows its road and index.
	for node: RoadNode in touched + joined:
		if not node.is_first() and not node.is_last():
			RoadSplitter.split(self, node.parent_line, node.index)
	for node: RoadNode in joined:
		link_all_at(node.position)
	self._publish_network_change()


## Why `road` can't be joined to the roads it touches, as a sentence for the player, or "".
func join_problem(road: RoadData) -> String:
	for node: RoadNode in road.nodes:
		for other: RoadNode in nodes_at(node.position):
			if other.is_first() or other.is_last():
				continue
			var problem: String = RoadSplitter.problem(self, other.parent_line)
			if not problem.is_empty():
				return problem
		for other: RoadData in _roads_passing(node.position):
			var problem: String = RoadSplitter.problem(self, other)
			if not problem.is_empty():
				return problem
	return ""


## The points of all roads at `place`. In all three directions: a bridge doesn't touch the road below.
func nodes_at(place: Vector3) -> Array[RoadNode]:
	var found: Array[RoadNode] = []
	for road: RoadData in self.storage.near(place, RoadPathfinder.JOIN_TOLERANCE):
		for node: RoadNode in road.nodes:
			if node.position.distance_to(place) <= RoadPathfinder.JOIN_TOLERANCE:
				found.append(node)
	return found


## The roads that run through `place` without having a point there.
func _roads_passing(place: Vector3) -> Array[RoadData]:
	var found: Array[RoadData] = []
	for road: RoadData in self.storage.near(place, RoadPathfinder.JOIN_TOLERANCE):
		if road.nodes.any(func(node: RoadNode) -> bool: return node.position.distance_to(place) <= RoadPathfinder.JOIN_TOLERANCE):
			continue
		if road.ensure_curve().get_closest_point(place).distance_to(place) <= RoadPathfinder.JOIN_TOLERANCE:
			found.append(road)
	return found


## Vehicles only turn from one road into another where a RoadCross names it, even at two road ends. This links every road at
## `place` with every other one there.
func link_all_at(place: Vector3) -> void:
	var nodes: Array[RoadNode] = nodes_at(place)
	for node: RoadNode in nodes:
		for other: RoadNode in nodes:
			if other.parent_line != node.parent_line:
				_link(node, other.parent_line.num)


func _link(node: RoadNode, road_num: int) -> void:
	if node.cross == null:
		var nobody: Array[int] = []
		(node.parent_line as RoadData).crosses.append(RoadCross.of(node, nobody))
	if road_num not in node.cross.connecting_roads:
		node.cross.connecting_roads.append(road_num)
#endregion

#region Callbacks
func _on_world_spawned(_container: WorldMapScene):
	spawn_roads()

func _on_map_selected(_selected_map: MapData):
	self.load_roads()
#endregion

## Disconnect this junction anchor from other roads. Its geometry survives.
func erase_cross(road: RoadData, index: int) -> Error:
	if not _has_line(road) or not road.has_node_index(index):
		return ERR_INVALID_PARAMETER
	if _road_has_active_vehicle(road):
		return ERR_BUSY
	var node: RoadNode = road.nodes[index]
	var changed: bool = node.cross != null
	var empty_anchors: Array[RoadNode] = []
	if changed:
		_clear_cross(node)
	for other: RoadData in storage.get_all():
		if other == road:
			continue
		for anchor: RoadNode in other.nodes:
			if anchor.cross == null or anchor.position.distance_to(node.position) > RoadPathfinder.JOIN_TOLERANCE:
				continue
			if road.num in anchor.cross.connecting_roads:
				changed = true
				anchor.cross.connecting_roads.erase(road.num)
				if anchor.cross.connecting_roads.is_empty():
					empty_anchors.append(anchor)
	if not changed:
		return ERR_DOES_NOT_EXIST
	_prune_empty_crosses(empty_anchors)
	_publish_network_change()
	return OK


#region Split hooks
func _store() -> AbstractInfrLineStore:
	return storage


func _new_line() -> AbstractInfrLine:
	return RoadData.new()


func _spawn_view(track: AbstractInfrLine) -> void:
	spawn_road(track)


func _split_blocker(track: AbstractInfrLine) -> Error:
	return ERR_BUSY if _road_has_dependencies(track) else OK


func _copy_line_fields(fragment: AbstractInfrLine, source: AbstractInfrLine) -> void:
	super(fragment, source)
	(fragment as RoadData).autosmooth = (source as RoadData).autosmooth


func _init_fragment(fragment: AbstractInfrLine, _cut_start: bool, _cut_end: bool) -> void:
	var road := fragment as RoadData
	road.crosses.clear()
	for node: RoadNode in road.nodes:
		if node.cross != null:
			road.crosses.append(node.cross)


func _relink(split: AbstractInfrLineLoader.Split) -> void:
	var old_nodes: Array = split.old_nodes
	# Collect before the erased nodes drop their crosses.
	var old_anchors: Array[RoadNode] = []
	for node: RoadNode in old_nodes:
		if node == old_nodes.front() or node == old_nodes.back() or node.cross != null:
			old_anchors.append(node)
	for node: RoadNode in split.removed_nodes():
		_clear_cross(node)
	_retarget_crosses(split.line.num, old_anchors, split.surviving)
#endregion


## A cross references a road ID plus where the anchors meet. Reassign only
## links whose original anchor survives, including directional authored links.
func _retarget_crosses(old_num: int, anchors: Array[RoadNode], surviving: Dictionary) -> void:
	var empty_anchors: Array[RoadNode] = []
	for other: RoadData in storage.get_all():
		for node: RoadNode in other.nodes:
			if node.cross == null or old_num not in node.cross.connecting_roads:
				continue
			var links: Array[int] = node.cross.connecting_roads
			links.erase(old_num)
			for anchor: RoadNode in anchors:
				if anchor == node or not surviving.has(anchor) or node.position.distance_to(anchor.position) > RoadPathfinder.JOIN_TOLERANCE:
					continue
				var target: int = anchor.parent_line.num
				if target != other.num and target not in links:
					links.append(target)
			if links.is_empty():
				empty_anchors.append(node)
	_prune_empty_crosses(empty_anchors)


func _prune_empty_crosses(anchors: Array[RoadNode]) -> void:
	for anchor: RoadNode in anchors:
		_clear_cross(anchor)


func _clear_cross(node: RoadNode) -> void:
	if node.cross == null:
		return
	(node.parent_line as RoadData).crosses.erase(node.cross)
	node.cross.connecting_roads.clear()
	node.cross.parent_node = null
	node.cross = null


## Path-relative dependencies cannot be rebased safely by a topology edit.
func _road_has_dependencies(road: RoadData) -> bool:
	return not what_uses(road).is_empty()


## What keeps a place on `road` or drives there, in words ("a stop"), or "".
func what_uses(road: RoadData) -> String:
	for marker: RoadMarkerData in markers.markers:
		if marker.road_num == road.num:
			return "a road marker"
	if Managers.roads != self:
		return ""
	if is_instance_valid(Managers.road_stops):
		for stop: RoadStationData in Managers.road_stops.stops:
			if stop.road_num == road.num:
				return "a stop"
	if is_instance_valid(Managers.depots):
		for depot: RoadDepotData in Managers.depots.road_depots:
			if depot.road_num == road.num:
				return "a depot"
	if is_instance_valid(Managers.vehicles):
		for vehicle: RoadVehicle3D in Managers.vehicles.all_road_vehicles():
			if not is_instance_valid(vehicle):
				continue
			if vehicle.plan_execution.references_road_nodes(road.num) \
					or (vehicle.route_plan != null and vehicle.route_plan.references_road_nodes(road.num)):
				return "a vehicle's route"
	return "a vehicle" if _road_has_active_vehicle(road) else ""


func _road_has_active_vehicle(road: RoadData) -> bool:
	var view: RoadWay3D = storage.find_container(road.num)
	if Managers.roads == self and is_instance_valid(view) and is_instance_valid(Managers.vehicles):
		for vehicle: RoadVehicle3D in Managers.vehicles.all_road_vehicles():
			if is_instance_valid(vehicle) and vehicle.uses_road(view):
				return true
	return false


func _publish_network_change() -> void:
	network_revision += 1
	network_changed.emit()
