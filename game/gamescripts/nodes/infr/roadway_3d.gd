@icon("res://assets/icons/nodes_3d/icon_road.svg")
## View of a road: its driving path and its generated mesh with collision.
##
## Child 0 is the Path3D with the road's whole curve (the same Curve3D object as RoadData.curve), which
## routing and vehicles read. Child 1 is the mesh RoadMeshBuilder makes from the road type's width,
## height and textures, with a StaticBody3D for collision (vehicles and the player stand on it). Both
## are rebuilt whenever the road's curve is (RoadData.curve_built), which also covers changed corner
## trims: where the road stops short of a corner (RoadData.start_corner_trim/end_corner_trim), only the
## mesh is cut back and a RoadCorner3D or RoadCrossing3D draws the rest; the driving path stays whole.
##
## Built in code, no scene: road types used to name a scene with a hand-made tile mesh, which this
## replaces (generated-roads plan, step 2b). In world coordinates, at the origin.
class_name RoadWay3D extends InfrLine3D

## Render layer of all road meshes (corners and crossings copy it): layer 5, which the cameras and
## tools treat as infrastructure.
const LAYERS: int = 16
## Roads further away than this are not drawn, in metres, with a fade margin.
const VISIBILITY_RANGE_END: float = 200.0
const VISIBILITY_RANGE_END_MARGIN: float = 20.0

@export var road: RoadData:
	set(value): self.bind_line(value)
	get(): return self.entity as RoadData

#region Initialization
## The view of `road_data`; null for an unknown road type.
static func of(road_data: RoadData) -> RoadWay3D:
	if road_data.get_road_type() == null:
		return null
	road_data.ensure_curve()
	var view := RoadWay3D.new()
	view.road = road_data
	return view

func _init() -> void:
	var path := Path3D.new()
	path.name = "RoadPath"
	self.add_child(path)
	self.add_child(new_mesh_instance("RoadMesh"))

func _name_prefix() -> String:
	return "Road"

func _assign_mesh_names(prefix: String, num: int) -> void:
	self.get_road_mesh().name = "%s_%d_Mesh" % [prefix, num]
#endregion

#region Mesh
## Show `shown` on the driving path and rebuild the mesh and its collision.
func _show_curve(shown: Curve3D) -> void:
	self.curve = shown
	var road_data: RoadData = self.road
	show_mesh(self.get_road_mesh(), RoadMeshBuilder.for_road(road_data) if road_data != null and shown != null else null)

## A MeshInstance3D set up like every road mesh (layers, visibility range), with an empty
## StaticBody3D child "Body" for its collision. Also used by RoadCorner3D and RoadCrossing3D.
static func new_mesh_instance(node_name: String) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.layers = LAYERS
	instance.visibility_range_end = VISIBILITY_RANGE_END
	instance.visibility_range_end_margin = VISIBILITY_RANGE_END_MARGIN
	# On the default layer, CollisionLayers.WORLD: road vehicles drive on it and ground probes find it.
	var body := StaticBody3D.new()
	body.name = "Body"
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	body.add_child(shape)
	instance.add_child(body)
	return instance

## Put `mesh` into `instance` (made by new_mesh_instance()) and give it collision: the faces the
## builder chose (RoadMeshBuilder.COLLISION_FACES_META, roadway and shoulder top), or else all of the
## mesh's triangles (crossing patches). null or an empty mesh clears both.
static func show_mesh(instance: MeshInstance3D, mesh: ArrayMesh) -> void:
	var shape: CollisionShape3D = instance.get_node("Body/Shape")
	if mesh == null or mesh.get_surface_count() == 0:
		instance.mesh = null
		shape.shape = null
		return
	instance.mesh = mesh
	var surface: ConcavePolygonShape3D
	if mesh.has_meta(RoadMeshBuilder.COLLISION_FACES_META):
		surface = ConcavePolygonShape3D.new()
		surface.set_faces(mesh.get_meta(RoadMeshBuilder.COLLISION_FACES_META))
	else:
		surface = mesh.create_trimesh_shape()
	if surface != null:
		# Hit from either side: wheels must not fall through whichever way a slope's faces turned out.
		surface.backface_collision = true
	shape.shape = surface
#endregion

#region Getters
func get_road_mesh() -> MeshInstance3D:
	return self.get_child(1)
#endregion
