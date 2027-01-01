## Cuts a road in two at one of its points, without a gap and without changing its shape. Needed wherever another road joins in
## the middle: roads are only connected at their ends, so that every turn is rounded and every connection works the same way.
##
## The first part stays the same RoadData with its number; the rest becomes a new road. Ask problem() first. Everything that
## keeps a place on the road hears about the cut through RoadsLoader.road_splitted.
##
## A road can only be cut at one of its points. To cut it anywhere else, give it a point there first: add_point().
class_name RoadSplitter extends RefCounted


## Why `road` can't be cut now, as a sentence for the player, or "".
static func problem(roads: RoadsLoader, road: RoadData) -> String:
	var user: String = roads.what_uses(road)
	if user.is_empty() and Managers.roads == roads and is_instance_valid(Managers.tram_tracks) \
			and not Managers.tram_tracks.storage.on_road(road.num).is_empty():
		user = "a tram track"
	return "" if user.is_empty() else "This road can't be joined here: there is %s on it." % user


## Gives `road` a point of its own at `place`, which has to lie on its curve between two points. The road keeps its shape. Like
## for split(), ask problem() first: the points after the new one move up by one. Null if `place` is at an end.
##
## The curve between two points is a Bezier curve with two handles. De Casteljau's construction divides it into two that
## together run exactly like the one before: every step below takes the places at the same share `t` between two others.
static func add_point(road: RoadData, place: Vector3) -> RoadNode:
	var curve: Curve3D = road.ensure_curve()
	var found: Vector2 = _segment_at(curve, place)
	var before: int = int(found.x)
	var t: float = found.y
	if before < 0 or t <= 0.0 or t >= 1.0:
		return null
	# What the road's ends would look like without their neighbours, see below. Read before anything changes.
	var own: Curve3D = _without_headings(road)
	_keep_shape(road)

	var from: Vector3 = curve.get_point_position(before)
	var to: Vector3 = curve.get_point_position(before + 1)
	var from_handle: Vector3 = from + curve.get_point_out(before)
	var to_handle: Vector3 = to + curve.get_point_in(before + 1)
	var near_from: Vector3 = from.lerp(from_handle, t)
	var between: Vector3 = from_handle.lerp(to_handle, t)
	var near_to: Vector3 = to_handle.lerp(to, t)
	var arriving: Vector3 = near_from.lerp(between, t)
	var leaving: Vector3 = between.lerp(near_to, t)
	var middle: Vector3 = arriving.lerp(leaving, t)

	# Exactly at `place`, so that the joining road ends at the very same spot. It is at most a few millimetres off the curve.
	var node: RoadNode = RoadNode.of(before + 1, place, road)
	node.handle_in = arriving - middle
	node.handle_out = leaving - middle
	var first: RoadNode = road.nodes[before]
	var second: RoadNode = road.nodes[before + 1]
	first.handle_out = near_from - from
	second.handle_in = near_to - to
	# An end that was turned towards a neighbour keeps its own direction, only shorter. RoadJoints turns it again.
	if first.is_first() and road.start_heading != Vector3.ZERO:
		first.handle_out = own.get_point_out(before) * t
	if second.is_last() and road.end_heading != Vector3.ZERO:
		second.handle_in = own.get_point_in(before + 1) * (1.0 - t)
	road.nodes.insert(before + 1, node)
	for index: int in road.nodes.size():
		road.nodes[index].index = index
	road.build_curve()
	return node


## Where on `curve` the nearest place to `place` is: x the point before it, y how far on to the next point, as the Bezier
## curve's own 0 to 1. x is -1 for a curve without any length.
static func _segment_at(curve: Curve3D, place: Vector3) -> Vector2:
	var best := Vector2(-1, 0)
	var nearest: float = INF
	for segment: int in curve.point_count - 1:
		var chord: float = curve.get_point_position(segment).distance_to(curve.get_point_position(segment + 1))
		# First roughly, about every 5 m ...
		var steps: int = clampi(ceili(chord / 5.0), 8, 200)
		for step: int in steps + 1:
			var distance: float = curve.sample(segment, float(step) / steps).distance_squared_to(place)
			if distance < nearest:
				nearest = distance
				best = Vector2(segment, float(step) / steps)
		if int(best.x) != segment:
			continue
		# ... then closer and closer around the best of them, until it is exact to well below a millimetre.
		var reach: float = 1.0 / steps
		while reach > 0.0000005:
			reach /= 2.0
			for t: float in [maxf(best.y - reach, 0.0), minf(best.y + reach, 1.0)]:
				var distance: float = curve.sample(segment, t).distance_squared_to(place)
				if distance < nearest:
					nearest = distance
					best.y = t
	return best


## The curve `road` would have if no neighbour had turned its ends (RoadJoints). Only built for a road where one did.
static func _without_headings(road: RoadData) -> Curve3D:
	if not road.has_headings():
		return road.curve
	var curve := Curve3D.new()
	for node: RoadNode in road.nodes:
		curve.add_point(node.position, node.handle_in, node.handle_out)
	if road.autosmooth:
		InfrUtils.smooth_curve3d(curve, true)
	return curve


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
