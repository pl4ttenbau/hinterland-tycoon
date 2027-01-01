extends RefCounted
## CoverageHighlight: while a StationInfoDialog is open, the homes its station serves are tinted green and
## its industries orange, through a material_overlay on their meshes; closing puts every mesh's own
## overlay back. No map: a station, two homes and two industry buildings are made here.

var tree: SceneTree

var passed: int = 0
var failed: int = 0
## IndustryData registers itself with Managers.industries: the suite gives it a store of its own and
## takes its industries out of the session again afterwards.
var spawner: IndustrySpawner
var old_industries: IndustrySpawner
var made: Array[IndustryData] = []

func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		push_error(message)

func run(context: SceneTree) -> int:
	tree = context
	GameTypes.ensure_initialized()
	old_industries = Managers.industries
	spawner = IndustrySpawner.new()
	tree.root.add_child(spawner)
	Managers.industries = spawner
	for test: Callable in [_test_buildings, _test_tint, _test_planned, _test_dialog]:
		if await test.call() != true:
			check(false, "%s aborted" % test.get_method())
	for industry: IndustryData in made:
		GlobalState.industries.erase(industry)
	Managers.industries = old_industries
	spawner.free()
	print("Coverage highlight tests: %d passed, %d failures" % [passed, failed])
	return 0 if failed == 0 else 1


#region Fixture
## A building node with one mesh and a label (labels are never tinted).
func _with_mesh(building: Node3D) -> Node3D:
	var mesh := MeshInstance3D.new()
	mesh.name = "Mesh"
	mesh.mesh = BoxMesh.new()
	building.add_child(mesh)
	var label := Label3D.new()
	label.name = "Sign"
	building.add_child(label)
	return building

## The node is named after the industry, so give it a name.
func _industry(industry_name: String) -> IndustryData:
	var industry := IndustryData.new("SAWMILL", Vector3.ZERO)
	industry.ind_name = industry_name
	made.append(industry)
	return industry

func _industry_building(industry: IndustryData) -> Industry3D:
	var building := Industry3D.new()
	building.industry = industry
	return _with_mesh(building) as Industry3D

## A station whose first stop serves `home` and `served`.
func _station(home: Residence3D, served: IndustryData) -> InterchangeData:
	var station := InterchangeData.new()
	var stop := RailStationData.new()
	stop.interchange = station
	station.stops.append(stop)
	station.connections.connect_house(home)
	station.connections.connect_industry(served)
	return station

func _overlay_color(building: Node3D) -> Variant:
	var overlay := (building.get_node("Mesh") as MeshInstance3D).material_overlay as StandardMaterial3D
	return overlay.albedo_color if overlay != null else null
#endregion


## Which buildings a station serves: its homes, and the Industry3D of each connected industry.
func _test_buildings() -> bool:
	var home := _with_mesh(Residence3D.new()) as Residence3D
	var served := _industry("Works")
	var station := _station(home, served)
	var served_building := _industry_building(served)
	var other_building := _industry_building(_industry("Other"))
	var stop: AbstractStation = station.stops[0]
	check(CoverageHighlight.homes_of(stop) == ([home] as Array[Node3D]), "The station serves its home")
	var industries := CoverageHighlight.industries_of(stop, [other_building, served_building] as Array[Industry3D])
	check(industries == ([served_building] as Array[Node3D]), "Only the connected industry's building")
	for node: Node in [home, served_building, other_building]:
		node.free()
	return true


## show() tints homes green and served industries orange, leaves labels and other buildings alone;
## clear() puts back each mesh's own overlay.
func _test_tint() -> bool:
	var home := _with_mesh(Residence3D.new()) as Residence3D
	var own_overlay := StandardMaterial3D.new()
	(home.get_node("Mesh") as MeshInstance3D).material_overlay = own_overlay
	var served := _industry("Works")
	var station := _station(home, served)
	var served_building := _industry_building(served)
	var other_building := _industry_building(_industry("Other"))
	var old_buildings: Array[Industry3D] = GlobalState.ind_bld_containers
	GlobalState.ind_bld_containers = [served_building, other_building] as Array[Industry3D]

	var highlight := CoverageHighlight.new()
	highlight.show(station.stops[0])
	check(_overlay_color(home) == CoverageHighlight.HOME_COLOR, "The home is tinted green")
	check(_overlay_color(served_building) == CoverageHighlight.INDUSTRY_COLOR, "The served industry is tinted orange")
	check(_overlay_color(other_building) == null, "Another industry stays as it is")
	check((home.get_node("Sign") as Label3D).material_overlay == null, "Labels are not tinted")
	check(highlight.tinted_count() == 2, "Two meshes tinted: %d" % highlight.tinted_count())

	highlight.clear()
	check((home.get_node("Mesh") as MeshInstance3D).material_overlay == own_overlay, "The home gets its own overlay back")
	check(_overlay_color(served_building) == null and highlight.tinted_count() == 0, "The industry is plain again")

	GlobalState.ind_bld_containers = old_buildings
	for node: Node in [home, served_building, other_building]:
		node.free()
	return true


## What a planned stop would get: everything in reach, except what a closer stop of another station serves already.
func _test_planned() -> bool:
	var station := InterchangeData.new()
	var stop := RoadStationData.new()
	stop.station_type = "SHELTER"
	stop.position = Vector3(100, 0, 0)
	stop.interchange = station
	station.stops.append(stop)
	# Distances from the planned stop at 0: 30 and 59 m are closer to it or at least in reach, 61 m is out.
	var places: Dictionary[String, Vector3] = {"near": Vector3(-30, 0, 0), "edge": Vector3(0, 0, 59), "out": Vector3(0, 0, 61), "taken": Vector3(55, 0, 0)}
	var works: Dictionary[String, Industry3D] = {}
	for key: String in places:
		var industry := _industry(key)
		industry.pos = places[key]
		works[key] = _industry_building(industry)
	var buildings: Array[Industry3D] = []
	buildings.assign(works.values())

	var catchment := PlannedCatchment.new()
	catchment.add_industries(buildings, Vector3.ZERO, 60.0, null, [station] as Array[InterchangeData])
	check(catchment.industries == ([works.near, works.edge] as Array[Node3D]), "The stop gets what is within its reach")
	check(catchment.taken == ([works.taken] as Array[Node3D]), "A building closer to another station stays there")
	check(catchment.describe() == "Reaches 0 homes, 2 industries · 1 more belong to a closer station", "In words: %s" % catchment.describe())
	var joining := PlannedCatchment.new()
	joining.add_industries(buildings, Vector3.ZERO, 60.0, station, [station] as Array[InterchangeData])
	check(joining.industries.size() == 3 and joining.taken.is_empty(), "Joining that station, they are all its own")

	check(StationReach.of_kind(false, "CARGO_DROP_OFF", null, true) == 80.0 and StationReach.of_kind(false, "CARGO_DROP_OFF", null, false) == 40.0,
		"A planned road stop reaches as far as its kind")
	check(StationReach.of_kind(true, "STATION_PASS", null, false) == StationReach.PLATFORM_METRES, "A planned platform reaches 90 m")
	station.add_benefit(StationBenefit.of(0.0, 0.0, 0.0, 10.0, 0.0, 0.0))
	var platform := RailStationData.new()
	platform.interchange = station
	check(StationReach.of_kind(true, "STATION_PASS", station, false) == StationReach.of_stop(platform, false), "and further at a station with buildings, like a finished one")

	var highlight := CoverageHighlight.new()
	highlight.show_planned(catchment)
	check(_overlay_color(works.near) == CoverageHighlight.INDUSTRY_COLOR and _overlay_color(works.taken) == CoverageHighlight.TAKEN_COLOR
		and _overlay_color(works.out) == null, "In reach orange, with a closer station blue, out of reach plain")
	highlight.clear()
	check(_overlay_color(works.near) == null and _overlay_color(works.taken) == null, "All plain again")
	for building: Industry3D in buildings:
		building.free()
	return true


## The station dialog tints while open and clears when it closes.
func _test_dialog() -> bool:
	var home := _with_mesh(Residence3D.new()) as Residence3D
	var station := _station(home, _industry("Works"))
	var dialog := StationInfoDialog.create(station.stops[0])
	tree.root.add_child(dialog)
	await tree.process_frame
	check(_overlay_color(home) == CoverageHighlight.HOME_COLOR, "The open dialog tints the station's home")
	dialog.close_all()
	await tree.process_frame
	check(_overlay_color(home) == null, "Closing the dialog clears the tint")
	home.free()
	return true
