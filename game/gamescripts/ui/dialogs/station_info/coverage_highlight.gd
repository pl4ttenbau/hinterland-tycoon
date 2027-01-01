## Colours the buildings a station serves while its StationInfoDialog is open: homes green, industries
## orange. The player sees at a glance which houses and works the station reaches, around the dialog.
##
## How: every mesh of those buildings gets a semi-transparent, unshaded `material_overlay`, drawn over
## its own materials, so the building keeps its texture and is only tinted. The overlay each mesh had
## before (usually none) is remembered and put back by clear(); the dialog calls that when it closes
## or shows another stop. Only meshes are tinted, not signs, labels or particles.
##
## Coverage belongs to the station (interchange), not to one stop: the same buildings light up
## whichever of its stops is shown, as in the Coverage tab (StationCoverageList).
##
## Also used for a stop that is only planned (PlannedStop): there, buildings in reach that stay with a closer station are
## blue.
class_name CoverageHighlight extends RefCounted

const HOME_COLOR := Color(0.25, 1.0, 0.35, 0.45)
const INDUSTRY_COLOR := Color(1.0, 0.55, 0.1, 0.5)
## In reach of a planned stop, but served by a closer station.
const TAKEN_COLOR := Color(0.3, 0.55, 1.0, 0.45)

## The tinted meshes and the overlay each had before, to put back.
var _tinted: Dictionary[GeometryInstance3D, Material] = {}

## One shared overlay per colour.
static var _materials: Dictionary[Color, StandardMaterial3D] = {}


## Tint the buildings `stop`'s station serves; clears the previous tint first.
func show(stop: AbstractStation) -> void:
	clear()
	if stop == null:
		return
	for home: Node3D in homes_of(stop):
		_tint(home, _material(HOME_COLOR))
	for industry: Node3D in industries_of(stop, GlobalState.ind_bld_containers):
		_tint(industry, _material(INDUSTRY_COLOR))


## Tint what a planned stop would reach; clears the previous tint first.
func show_planned(catchment: PlannedCatchment) -> void:
	clear()
	for home: Node3D in catchment.homes:
		_tint(home, _material(HOME_COLOR))
	for industry: Node3D in catchment.industries:
		_tint(industry, _material(INDUSTRY_COLOR))
	for building: Node3D in catchment.taken:
		_tint(building, _material(TAKEN_COLOR))


## Put every tinted mesh's own overlay back.
func clear() -> void:
	for mesh: GeometryInstance3D in _tinted:
		if is_instance_valid(mesh):
			mesh.material_overlay = _tinted[mesh]
	_tinted.clear()


## How many meshes are tinted now (for tests).
func tinted_count() -> int:
	return _tinted.size()


## The homes the station of `stop` serves.
static func homes_of(stop: AbstractStation) -> Array[Node3D]:
	var result: Array[Node3D] = []
	for connection: StationResidentialConnection in _connections(stop).houses:
		if is_instance_valid(connection.house):
			result.append(connection.house)
	return result


## The industry buildings the station of `stop` serves, looked up among `buildings` (the session's
## Industry3D nodes) by their IndustryData.
static func industries_of(stop: AbstractStation, buildings: Array[Industry3D]) -> Array[Node3D]:
	var served: Array[IndustryData] = []
	for connection: StationIndustryConnection in _connections(stop).industries:
		if connection.industry != null:
			served.append(connection.industry)
	var result: Array[Node3D] = []
	for building: Industry3D in buildings:
		if is_instance_valid(building) and building.industry in served:
			result.append(building)
	return result


static func _connections(stop: AbstractStation) -> StationConnections:
	return stop.interchange.connections if stop.interchange != null else stop.connections


func _tint(building: Node3D, material: Material) -> void:
	## Not owned: the meshes come from instanced building scenes.
	for node: Node in building.find_children("*", "GeometryInstance3D", true, false):
		if not (node is MeshInstance3D or node is MultiMeshInstance3D):
			continue
		var mesh := node as GeometryInstance3D
		if not _tinted.has(mesh):
			_tinted[mesh] = mesh.material_overlay
		mesh.material_overlay = material


static func _material(color: Color) -> StandardMaterial3D:
	if not _materials.has(color):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = color
		_materials[color] = material
	return _materials[color]
