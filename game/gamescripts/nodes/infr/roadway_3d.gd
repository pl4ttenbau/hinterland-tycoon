@icon("res://assets/icons/nodes_3d/icon_road.svg")
class_name RoadWay3D extends InfrLine3D

## Reference measurements of the source tile, before applying the road type.
@export var source_drivable_width_metres: float = 0.0
@export var source_mesh_height_metres: float = 0.0

@export var road: RoadData:
	set(value): self.bind_line(value)
	get(): return self.entity as RoadData

#region Initialization
## Builds the view from the road type's scene; null for an unknown road type.
static func of(road_data: RoadData) -> RoadWay3D:
	var definition: RoadType = road_data.get_road_type()
	if definition == null:
		return null
	road_data.ensure_curve()
	var view := definition.scene.instantiate() as RoadWay3D
	view.road = road_data
	view.apply_mesh_profile(definition)
	return view

func _enter_tree() -> void:
	# Configure before the child's READY builds the warped mesh. The addon owns
	# the static body and rebuilds it whenever the path/mesh changes.
	get_road_mesh().collision_mode = PathMesh3D.COLLISION_MODE_TRIMESH

func _name_prefix() -> String:
	return "Road"

#region Corner trims
## Spacing of the points of the shortened mesh path, in metres: close enough to follow the curve.
const SECTION_SPACING: float = 1.0
## Name of the extra Path3D the mesh follows while the road stops short of a corner.
const MESH_PATH_NAME: StringName = &"MeshPath"

## Show `shown` on the road's Path3D, which routing and vehicles read (child 0, the whole curve, the
## same object as the road's curve). The mesh normally follows that path too. Where the road stops
## short of a sharp corner (RoadData.start_corner_trim/end_corner_trim) it follows a shortened copy
## on a second Path3D instead, and a RoadCorner3D draws the rest: the road's data and its driving path
## stay whole, only the drawing is cut back.
func _show_curve(shown: Curve3D) -> void:
	self.curve = shown
	var mesh: PathMesh3D = self.get_road_mesh()
	var road_data: RoadData = self.road
	if road_data == null or not road_data.has_corner_trims() or shown == null:
		InfrUtils.fit_short_path_mesh(mesh, shown)
		mesh.path_3d = self.get_path_3d()
		self._drop_mesh_path()
		return
	var length: float = shown.get_baked_length()
	var section: Curve3D = trimmed_section(shown, road_data.start_corner_trim, length - road_data.end_corner_trim)
	InfrUtils.fit_short_path_mesh(mesh, section)
	var mesh_path: Path3D = self._mesh_path()
	mesh_path.curve = section
	mesh.path_3d = mesh_path

## A copy of `source` between two distances, as points SECTION_SPACING apart. If the trims leave
## (almost) nothing, a 1 cm piece in the middle, so the mesh shrinks to nothing instead of failing.
static func trimmed_section(source: Curve3D, from: float, to: float) -> Curve3D:
	if to - from < 0.01:
		var middle: float = (from + to) / 2.0
		from = middle - 0.005
		to = middle + 0.005
	var section := Curve3D.new()
	var steps: int = maxi(1, ceili((to - from) / SECTION_SPACING))
	for step: int in steps + 1:
		section.add_point(source.sample_baked(lerpf(from, to, float(step) / steps), true))
	return section

## The Path3D the mesh follows while trimmed, made on first use. Not child 0: get_path_3d() stays the
## driving path. Same transform as that one (both at the origin, curves in world coordinates).
func _mesh_path() -> Path3D:
	var existing: Path3D = self.get_node_or_null(NodePath(MESH_PATH_NAME)) as Path3D
	if existing != null:
		return existing
	var mesh_path := Path3D.new()
	mesh_path.name = MESH_PATH_NAME
	self.add_child(mesh_path)
	return mesh_path

func _drop_mesh_path() -> void:
	var existing: Node = self.get_node_or_null(NodePath(MESH_PATH_NAME))
	if existing != null:
		self.remove_child(existing)
		existing.queue_free()

## The trimmed mesh path, or null while the mesh follows the whole curve. For tests and debugging.
func get_mesh_path() -> Path3D:
	return self.get_node_or_null(NodePath(MESH_PATH_NAME)) as Path3D
#endregion

func _assign_mesh_names(prefix: String, num: int) -> void:
	self.get_road_mesh().name = "%s_%d_Mesh" % [prefix, num]

func has_mesh_profile() -> bool:
	return source_drivable_width_metres > 0.0 and get_child_count() >= 2 \
		and get_child(0) is Path3D and get_child(1) is PathMesh3D and get_road_mesh().mesh != null

## The path modifier works in road-local cross sections, including on bends.
## The generated collision uses the same warped vertices as the visible road.
func apply_mesh_profile(definition: RoadType) -> void:
	var width_scale: float = definition.drivable_width_metres / source_drivable_width_metres
	var height_offset: float = definition.mesh_height_metres - source_mesh_height_metres
	if is_equal_approx(width_scale, 1.0) and is_zero_approx(height_offset):
		return
	var profile := PathModifier3D.new()
	profile.scale_modifier = Vector3(width_scale, 1.0, 1.0)
	profile.position_modifier = Vector3(0.0, height_offset, 0.0)
	get_road_mesh().add_child(profile)
#endregion

#region Getters
func get_road_mesh() -> PathMesh3D:
	return self.get_child(1)
#endregion
