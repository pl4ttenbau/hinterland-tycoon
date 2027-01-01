## Cuts a road in two at one of its points, without a gap and without changing its shape. Needed wherever another road joins in
## the middle: roads are only connected at their ends, so that every turn is rounded and every connection works the same way.
##
## The first part stays the same RoadData with its number; the rest becomes a new road. Ask problem() first. Everything that
## keeps a place on the road hears about the cut through RoadsLoader.road_splitted.
class_name RoadSplitter extends RefCounted


## Why `road` can't be cut now, as a sentence for the player, or "".
static func problem(roads: RoadsLoader, road: RoadData) -> String:
	var user: String = roads.what_uses(road)
	if user.is_empty() and Managers.roads == roads and is_instance_valid(Managers.tram_tracks) \
			and not Managers.tram_tracks.storage.on_road(road.num).is_empty():
		user = "a tram track"
	return "" if user.is_empty() else "This road can't be joined here: there is %s on it." % user


## Cuts `road` at its point `index`, which must not be one of its ends. The caller publishes the change of the network, once
## for everything it does.
static func split(roads: RoadsLoader, road: RoadData, index: int) -> RoadSplit:
	if not road.has_node_index(index) or road.nodes[index].is_first() or road.nodes[index].is_last():
		return null
	_keep_shape(road)
	var old_nodes: Array[RoadNode] = road.nodes.duplicate()
	var cut_node: RoadNode = road.nodes[index]

	# Both parts end at the cut, so the new road needs a point of its own there.
	var second := RoadData.new()
	second.num = roads.storage.next_num()
	roads._copy_line_fields(second, road)
	var start: RoadNode = RoadNode.of(0, cut_node.position, second)
	start.handle_out = cut_node.handle_out
	cut_node.handle_out = Vector3.ZERO
	second.nodes.append(start)
	for node: RoadNode in old_nodes.slice(index + 1):
		node.parent_line = second
		node.index = second.nodes.size()
		second.nodes.append(node)
	road.nodes.resize(index + 1)
	_move_end(road, second)
	for part: RoadData in [road, second]:
		roads._init_fragment(part, false, false)
	# The new road first: once it has its curve and is known, the old one may shrink on screen.
	second.build_curve()
	roads.storage.add(second)
	road.build_curve()
	if roads.storage.find_container(road.num) != null:
		roads.spawn_road(second)

	# Roads at the far end still name the old number. Every old point lives on in one of the parts.
	var surviving: Dictionary = {}
	for node: RoadNode in old_nodes:
		surviving[node] = true
	roads._retarget_crosses(road.num, old_nodes, surviving)
	roads.link_all_at(cut_node.position)

	var result: RoadSplit = RoadSplit.of(road, second)
	roads.road_splitted.emit(result)
	return result


## Writes the curve's handles into the points. Otherwise both parts would be smoothed anew, each without knowing how the road
## went on beyond the cut, and the road would change its shape. An end that was turned towards a neighbour (RoadJoints) keeps
## its own handle, since that turn ends when the neighbour goes.
static func _keep_shape(road: RoadData) -> void:
	var curve: Curve3D = road.ensure_curve()
	for node: RoadNode in road.nodes:
		if (node.is_first() and road.start_heading != Vector3.ZERO) or (node.is_last() and road.end_heading != Vector3.ZERO):
			continue
		node.handle_in = curve.get_point_in(node.index)
		node.handle_out = curve.get_point_out(node.index)


## What RoadJoints has set for the road's far end goes with that end.
static func _move_end(from: RoadData, to: RoadData) -> void:
	to.end_heading = from.end_heading
	to.end_handle_length = from.end_handle_length
	to.end_corner_trim = from.end_corner_trim
	from.end_heading = Vector3.ZERO
	from.end_handle_length = 0.0
	from.end_corner_trim = 0.0
