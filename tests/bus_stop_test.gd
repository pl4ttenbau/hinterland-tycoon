## Regression checks for road stops, runtime signs and editor label persistence.
class_name BusStopTest extends Node

var failures: int = 0
var stations: Array[RoadStationData] = []

func _ready() -> void:
	self._run.call_deferred()

func check(condition: bool, message: String) -> void:
	if not condition:
		self.failures += 1
		push_error(message)

func _run() -> void:
	self.check(self.test_json(), "Road stop JSON checks completed")
	self.check(self.test_scene(), "Bus stop scene checks completed")
	self.check(self.test_shelter_orientation(), "Shelter orientation checks completed")
	self.check(self.test_kinds(), "Stop model checks completed")
	self.check(self.test_editor_labels(), "Editor stop label checks completed")
	self.stations.clear()
	print("Bus stop tests: %d failures" % self.failures)
	get_tree().quit(1 if self.failures > 0 else 0)

func make_station(data: Dictionary) -> RoadStationData:
	var station: RoadStationData = StopMapper.road_stop_from_dict(data)
	if station != null:
		self.stations.append(station)
	return station

func test_json() -> bool:
	var record: Dictionary = JSON.parse_string('{"num":0,"roadNum":0,"nodeIndex":0,"roadStopDirection":"ROAD_NODES_INCREASE"}')
	var stop: RoadStationData = self.make_station(record)
	self.check(stop != null and stop is AbstractStation, "A minimal road record creates station data")
	self.check(stop.num == 0 and stop.road_num == 0 and stop.anchor.node_index == 0 and stop.anchor.offset == 0.0, "JSON numbers accept stop ID, road ID and node index zero")
	self.check(stop.direction == Enums.RoadStopDirection.ROAD_NODES_INCREASE and stop.town_num == -1 \
		and stop.station_name.is_empty() and not stop.hide_building, "Minimal records retain optional station defaults")
	self.check(not record.has("name") and record["roadStopDirection"] == "ROAD_NODES_INCREASE", "Parsing leaves the source record unchanged")
	for direction: String in Enums.RoadStopDirection.keys():
		var variant: Dictionary = record.duplicate(true)
		variant["roadStopDirection"] = direction
		self.check(self.make_station(variant).direction == Enums.RoadStopDirection[direction], "All three road stop directions load")
	var full: Dictionary = record.duplicate(true)
	full.merge({"name": "Village", "townNum": 3, "townName": "Town", "type": "BUS_STOP", "hideBuilding": true})
	var named: RoadStationData = self.make_station(full)
	self.check(named.station_name == "Village" and named.town_num == 3 and named.town_name == "Town" \
		and named.station_type == "BUS_STOP" and named.hide_building, "Optional metadata follows rail station conventions")
	print("Checking invalid road stops; the following validation errors are expected.")
	var legacy: Dictionary = record.duplicate()
	legacy.erase("roadStopDirection")
	legacy["roadSide"] = "LEFT"
	self.check(self.make_station(legacy) == null, "Legacy side cannot stand in for the required road stop direction")
	for field: String in ["num", "roadNum", "nodeIndex", "roadStopDirection"]:
		var missing: Dictionary = record.duplicate(true)
		missing.erase(field)
		self.check(self.make_station(missing) == null, "Each of the four core fields is required")
	for fields: Dictionary in [
		{"num": -1}, {"num": true}, {"roadNum": "1"}, {"nodeIndex": 0.5},
		{"nodeIndex": null}, {"roadStopDirection": "STOP"}, {"roadStopDirection": 1},
		{"name": null}, {"townNum": -1}, {"townName": 3}, {"type": false}, {"hideBuilding": "true"}
	]:
		var invalid: Dictionary = record.duplicate(true)
		invalid.merge(fields, true)
		self.check(self.make_station(invalid) == null, "Invalid field values are rejected")
	return true

func test_scene() -> bool:
	var packed: PackedScene = load("res://scenes/subscenes/infr/station/bus_stop_3d.tscn")
	var stop: BusStop3D = packed.instantiate()
	var other: BusStop3D = packed.instantiate()
	var first: RoadStationData = self.make_station({"num": 1, "roadNum": 4, "nodeIndex": 0, "roadStopDirection": "ROAD_NODES_DECREASE"})
	var second: RoadStationData = self.make_station({"num": 2, "roadNum": 4, "nodeIndex": 1, "roadStopDirection": "ROAD_NODES_INCREASE", "hideBuilding": true})
	first.station_name = "First stop"
	second.station_name = "Second stop"
	first.position = Vector3(4, 2, 6)
	second.position = Vector3(-3, 1, 9)
	stop.station = first
	var parent := Node3D.new()
	self.add_child(parent)
	parent.position = Vector3(40, 3, 20)
	parent.rotation.y = 0.5
	parent.add_child(stop)
	parent.add_child(other)
	self.check(stop.entity == first and stop.global_position.is_equal_approx(first.position), "Pre-tree assignment resolves world position under a transformed parent")
	self.check(stop.get_node("Model").get_child_count() > 0, "Reusable bus stop scene includes the authored mesh")
	var inventory: GoodsInventory = stop.get_inventory()
	var other_inventory: GoodsInventory = other.get_inventory()
	self.check(inventory != null and inventory.amount_max == 60.0, "Bus stops expose the existing station inventory contract")
	self.check(inventory != other_inventory and inventory.storage != other_inventory.storage, "Each bus stop owns independent inventory and storage")
	var sign: StationSign3D = stop.get_node("StationSign3D")
	self.check(sign.parent_station == first and sign.station_name == "First stop" and sign.billboard == BaseMaterial3D.BILLBOARD_ENABLED, "Runtime road stops use the existing station billboard")
	self.check(sign.texture is ViewportTexture and sign.texture.get_local_scene().get_node(sign.texture.viewport_path) == sign.get_node("SubViewport"), "Each sign resolves its own viewport texture")
	inventory.storage.total_passengers = 3
	inventory.storage.total_cargo = 4
	inventory.goods_change.emit()
	self.check(sign.station_sign_ui.passengers_amount == 3 and sign.station_sign_ui.cargo_amount == 4, "Station signs display live inventory amounts")
	first.position = Vector3(8, 3, 7)
	self.check(stop.global_position.is_equal_approx(first.position), "Station position events move the view")
	stop.station = second
	stop.station = second
	self.check(not first.positioned.is_connected(stop._on_station_positioned), "Reassignment releases the previous data signal")
	self.check(second.positioned.get_connections().size() == 1, "Assigning the same station does not duplicate listeners")
	self.check(not stop.get_node("Model").visible and stop.global_position.is_equal_approx(second.position), "Reassignment updates world position and building visibility")
	self.check(sign.visible and sign.parent_station == second and sign.station_name == "Second stop", "Hidden station buildings retain a named billboard")
	self.check(inventory.goods_change.get_connections().filter(func(connection: Dictionary) -> bool: return connection.callable == sign._on_inventory_change).size() == 1, "Repeated assignment does not duplicate inventory listeners")
	first.position = Vector3(99, 99, 99)
	self.check(stop.global_position.is_equal_approx(second.position), "The previous station cannot move the reassigned view")
	parent.remove_child(stop)
	self.check(second.positioned.get_connections().is_empty(), "Tree exit disconnects data signals")
	second.position = Vector3(2, 5, 3)
	parent.add_child(stop)
	self.check(stop.global_position.is_equal_approx(second.position), "Reentering the tree reconnects and catches up to data changes")
	stop.station = null
	self.check(stop.entity == null and second.positioned.get_connections().is_empty() \
		and stop.get_node("Model").visible, "Clearing station data disconnects cleanly and restores the model")
	self.check(not sign.visible, "Clearing station data hides its billboard")
	stop.station = second
	parent.free()
	self.check(second.positioned.get_connections().is_empty(), "Deleting the view leaves no signal listeners")
	return true

## Verify the model's long axis follows the road and its entrance faces inward.
func test_shelter_orientation() -> bool:
	# Use a diagonal road under a rotated parent to exercise world-space placement.
	var parent := Node3D.new()
	self.add_child(parent)
	parent.position = Vector3(40, 3, 20)
	parent.rotation.y = 0.6
	var heading := Vector3(1, 0, -1).normalized()
	var packed: PackedScene = load("res://scenes/subscenes/infr/station/bus_stop_3d.tscn")

	var right: Vector3 = heading.cross(Vector3.UP)
	for direction: String in Enums.RoadStopDirection.keys():
		var stop: BusStop3D = packed.instantiate()
		stop.station = self.make_station({"num": 50, "roadNum": 4, "nodeIndex": 0, "roadStopDirection": direction})
		stop.station.position = Vector3(8, 2, 6)
		parent.add_child(stop)
		stop.configure_road_layout(heading, 4.0)
		var shelters: Array[Node] = stop.get_node("Model").get_children()
		self.check(shelters.size() == (2 if direction == "BOTH_DIRECTIONS" else 1), "Only stops serving both directions get two shelters")
		var side_sign: float = -1.0 if direction == "ROAD_NODES_DECREASE" else 1.0
		for shelter: Node3D in shelters:
			var toward_road: Vector3 = (stop.station.position - shelter.global_position).normalized()
			self.check(absf(shelter.global_basis.z.normalized().dot(heading)) > 0.999, "Shelter long edge is parallel to the road for %s" % direction)
			self.check((-shelter.global_basis.x.normalized()).dot(toward_road) > 0.999, "Shelter entrance faces the road for %s" % direction)
			self.check(is_equal_approx(shelter.global_position.distance_to(stop.station.position), 4.0), "Orientation preserves the roadside offset")
			self.check(is_equal_approx(toward_road.dot(right), -side_sign), "Shelter is on the right-hand traffic side for %s" % direction)
			side_sign = -side_sign
		stop.free()

	# Free views before the shared station-resource cleanup in the runner.
	parent.free()
	return true

## Each kind of stop has its own look; kinds without a model and older stops look like a shelter.
func test_kinds() -> bool:
	var packed: PackedScene = load("res://scenes/subscenes/infr/station/bus_stop_3d.tscn")
	var record: Dictionary = {"num": 60, "roadNum": 4, "nodeIndex": 0, "roadStopDirection": "BOTH_DIRECTIONS"}
	for key: String in ["H_SIGN", "SHELTER", "CARGO_DROP_OFF", "STATION_GOODS", ""]:
		var stop: BusStop3D = packed.instantiate()
		var data: RoadStationData = self.make_station(record)
		data.station_type = key
		data.position = Vector3(8, 2, 6)
		stop.station = data
		self.add_child(stop)
		stop.configure_road_layout(Vector3.FORWARD, 4.0)
		var models: Array[Node] = stop.get_node("Model").get_children()
		self.check(models.size() == 2, "\"%s\" stands on both sides: %d" % [key, models.size()])
		for model: Node in models:
			self.check(model is RoadStopMesh3D, "\"%s\" is a RoadStopMesh3D" % key)
			self.check((model.get_node_or_null("Stop") != null) == (key == "H_SIGN"), "Only the H sign is a patch of gravel, not \"%s\"" % key)
			self.check((model.get_node_or_null("DropOff") != null) == (key == "CARGO_DROP_OFF"), "Only the cargo drop-off is a goods shed, not \"%s\"" % key)
			var click := model.get_node_or_null("ShelterClick") as ClickableCollider
			self.check(click != null and click.click_owner() == stop, "\"%s\" can be clicked on both sides" % key)
		stop.free()

	# The gravel lies along the road, and its sign on the side away from it.
	var gravel: Node3D = RoadStopTypeCatalog.get_type("H_SIGN").model_scene().instantiate()
	self.add_child(gravel)
	var box := AABB()
	for mesh: MeshInstance3D in gravel.get_node("Stop").find_children("*", "MeshInstance3D", true, false):
		box = box.merge(mesh.global_transform * mesh.get_aabb()) if box.has_volume() else mesh.global_transform * mesh.get_aabb()
	self.check(box.size.z > 4.0 and box.size.x < 2.0 and box.size.y > 2.0, "Its long side runs along the road: %s" % box.size)
	self.check((gravel.get_node("Stop") as Node3D).global_basis.z.is_equal_approx(Vector3.LEFT), "Its straight edge is at the road")
	gravel.free()

	# The goods shed is much deeper than a shelter: its yard starts beside the widest road, not on the lane.
	var shed: Node3D = RoadStopTypeCatalog.get_type("CARGO_DROP_OFF").model_scene().instantiate()
	self.add_child(shed)
	box = AABB()
	for mesh: MeshInstance3D in shed.get_node("DropOff").find_children("*", "MeshInstance3D", true, false):
		box = box.merge(mesh.global_transform * mesh.get_aabb()) if box.has_volume() else mesh.global_transform * mesh.get_aabb()
	self.check(box.size.z > 13.0 and box.size.x < 7.5, "The shed runs along the road: %s" % box.size)
	self.check((shed.get_node("DropOff") as Node3D).global_basis.z.is_equal_approx(Vector3.LEFT), "Its loading side faces the road")
	# 4 m is RoadStopsLoader.roadside_offset_metres, 2.75 m half of the widest road.
	self.check(4.0 + box.position.x > 2.75, "Its yard stays off the lane: %.2f m from the middle" % (4.0 + box.position.x))
	shed.free()
	return true

func test_editor_labels() -> bool:
	var key: String = "__stop_labels_test_%d" % OS.get_process_id()
	# A throwaway map under tmp/, so a crash here never leaves a fake map in world/.
	MapPaths.use_test_root()
	var folder: String = MapPaths.json_dir(key)
	DirAccess.make_dir_recursive_absolute(folder)
	var fixtures: Dictionary = {
		"interchanges.json": [{"num": 7, "name": "Shared interchange", "townNum": 3, "townName": "Gr. Testow", "stops": [
			{"num": 12, "domain": "RAIL", "trackNum": 4, "nodeIndex": 0},
			{"num": 13, "domain": "ROAD", "roadNum": 42, "nodeIndex": 1, "roadStopDirection": "BOTH_DIRECTIONS"}
		]}],
		"tracks.json": [{"num": 4, "points": [{"pos": [10, 2, 20]}, {"pos": [30, 2, 20]}]}],
		"roads.json": [{"num": 42, "points": [{"pos": [10, 2, 25]}, {"pos": [30, 2, 25]}]}]
	}
	for filename: String in fixtures:
		var file := FileAccess.open(folder.path_join(filename), FileAccess.WRITE)
		file.store_string(JSON.stringify(fixtures[filename]))
		file.close()
	var world := WorldEditorObjects.new()
	world.map_key = key
	self.add_child(world)
	world.transform = Transform3D(Basis(Vector3.UP, 0.4), Vector3(100, 3, 20))
	var store := EditorStopLabelsStore.new()
	var history_suite: GDScript = load("res://tests/infr_json_suite.gd")
	var history: RefCounted = history_suite.History.new()
	var result: EditorActionResult = store.load_world(world, history)
	self.check(result.ok and result.count == 2, "Editor JSON action creates both rail and road labels")
	var container: Node3D = world.get_node("EditorStops")
	self.check(container is EditorStops and container.get("load_stop_labels_json") is Callable and world.get("load_stop_labels_json") == null, "The load button sits on EditorStops, not on the root")
	self.check(container.get_children().map(func(node: Node) -> String: return str(node.name)) == ["Gr Testow-Shared interchange (Rail 12)", "Gr Testow-Shared interchange (Road 13)"], "Labels are named after town, station and stop, sorted")
	var rail: StationSign3D = container.get_node("Gr Testow-Shared interchange (Rail 12)")
	var road: StationSign3D = container.get_node("Gr Testow-Shared interchange (Road 13)")
	self.check(rail.station_name == "Shared interchange" and road.station_name == rail.station_name, "Both stop labels show the interchange name")
	self.check(rail.parent_station == null and road.parent_station == null, "Editor labels contain no simulation station data")
	self.check(rail.global_position.is_equal_approx(Vector3(10, 17, 20)) and road.global_position.is_equal_approx(Vector3(30, 17, 25)), "Labels resolve exact JSON anchors under a transformed editor root")
	self.check(rail.owner == world and road.owner == world and container.owner == world, "Editor labels are owned by the edited scene for Ctrl+S")
	self.check(world.find_children("*", "BusStop3D", true, false).is_empty() and world.find_children("*", "RailStop3D", true, false).is_empty(), "Editor loading creates labels without shelters or platforms")
	history.undo.undo()
	self.check(container.get_child_count() == 0, "Undo removes the loaded stop labels")
	history.undo.redo()
	self.check(container.get_child_count() == 2 and rail.station_sign_ui.station_name == "Shared interchange", "Redo restores labels and their panel text")
	self.check(store.load_world(world, history).ok and container.get_child_count() == 2, "Reload replaces labels instead of duplicating BOTH road stops")
	var packed := PackedScene.new()
	self.check(packed.pack(world) == OK, "Generated label previews can be packed with EditorObjects")
	var restored: WorldEditorObjects = packed.instantiate()
	self.check(restored.get_node("EditorStops/Gr Testow-Shared interchange (Rail 12)").station_name == "Shared interchange", "Saved editor previews retain station names")
	self.add_child(restored)
	self.check(not restored.has_node("EditorStops"), "Runtime drops saved editor signs before creating live station views")
	restored.free()
	# Scenes from before have a plain node there.
	var older := Node3D.new()
	var plain := Node3D.new()
	plain.name = "EditorStops"
	older.add_child(plain)
	var sign := Node3D.new()
	plain.add_child(sign)
	var upgraded: EditorStops = EditorStops.ensure(older)
	self.check(upgraded == plain and sign.get_parent() == upgraded and older.get_child_count() == 1, "An older plain node becomes EditorStops and keeps its signs")
	older.free()
	var old_label: Node = container.get_child(0)
	fixtures["interchanges.json"][0]["stops"][0]["nodeIndex"] = 99
	var broken := FileAccess.open(folder.path_join("interchanges.json"), FileAccess.WRITE)
	broken.store_string(JSON.stringify(fixtures["interchanges.json"]))
	broken.close()
	self.check(not store.load_world(world, history).ok and container.get_child(0) == old_label, "Invalid anchors preserve the previously loaded labels")
	history.undo.clear_history()
	history.undo.free()
	world.free()
	for filename: String in fixtures:
		DirAccess.remove_absolute(folder.path_join(filename))
	DirAccess.remove_absolute(folder)
	DirAccess.remove_absolute(MapPaths.map_dir(key))
	MapPaths.use_default_root()
	return true
