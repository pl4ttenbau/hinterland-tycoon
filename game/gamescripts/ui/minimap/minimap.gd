## The round map in the corner of the HUD: the land around the player like on an old survey map. It turns with the player,
## so what lies ahead is always at the top, and N, E, S and W go round on the rim (MinimapRim) instead of a compass.
##
## The ground is drawn by a shader straight from the terrain's height maps (minimap_ground.gdshader), without a second
## camera. What is to lie on top of it asks to_map() where it belongs.
##
## North is -Z on every map (row 0 of a heightmap is its northern edge, see WorldUtils). Headings are in radians: 0 looks
## north, PI/2 west, -PI/2 east.
class_name Minimap extends Control

## How much of the world is seen on foot, from edge to edge, in metres.
const METRES_ON_FOOT: float = 300.0

## The place in the middle of the map: world x and z.
var centre: Vector2 = Vector2.ZERO
## Where the player looks: this direction is at the top.
var heading: float = 0.0
var metres_across: float = METRES_ON_FOOT

## The map whose ground is shown now, and its height maps: Terrain3D makes new ones when the terrain changes.
var _world: WorldMapScene = null
var _height_maps := RID()

@onready var _ground: ColorRect = %Ground
@onready var _rim: MinimapRim = %Rim


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	# This control lives in the main viewport, so this is the player's camera, walking or in a vehicle. There is none for a
	# moment while a map loads.
	var camera: Camera3D = get_viewport().get_camera_3d()
	var world: WorldMapScene = GlobalState.world_container
	if camera == null or not is_instance_valid(world) or not is_instance_valid(world.terrain) or world.terrain.data == null:
		return
	if world != _world or world.terrain.data.get_height_maps_rid() != _height_maps:
		show_ground_of(world)
	look_at_place(Vector2(camera.global_position.x, camera.global_position.z), heading_of(camera.global_basis))


## Show the map around `place` (world x and z) as seen by someone looking towards `towards`.
func look_at_place(place: Vector2, towards: float) -> void:
	centre = place
	heading = towards
	var drawn: ShaderMaterial = ground_material()
	drawn.set_shader_parameter("centre", centre)
	drawn.set_shader_parameter("heading", heading)
	drawn.set_shader_parameter("metres_across", metres_across)
	drawn.set_shader_parameter("pixels_across", _ground.size.x)
	_rim.heading = heading


## Take the terrain and water of `world`.
func show_ground_of(world: WorldMapScene) -> void:
	_world = world
	var terrain: Terrain3D = world.terrain
	_height_maps = terrain.data.get_height_maps_rid()
	var drawn: ShaderMaterial = ground_material()
	drawn.set_shader_parameter("_vertex_spacing", terrain.vertex_spacing)
	drawn.set_shader_parameter("_region_size", float(terrain.region_size))
	drawn.set_shader_parameter("_region_map", terrain.data.get_region_map())
	# Terrain3D's textures only exist on the graphics card, so there is no Texture to set as a parameter.
	RenderingServer.material_set_param(drawn.get_rid(), "_height_maps", _height_maps)
	WaterPlanes.bind(drawn, terrain)


func ground_material() -> ShaderMaterial:
	return _ground.material as ShaderMaterial


## Where the place `world_xz` lies on the map, in pixels from the map's middle: x to the right, y down. Farther away than
## radius() means outside.
func to_map(world_xz: Vector2) -> Vector2:
	return on_map(world_xz - centre, heading) * _ground.size.x / metres_across


## From the middle of the map to its edge, in pixels.
func radius() -> float:
	return _ground.size.x / 2.0


## A distance in the world (x, z) as seen on a map with `towards` at the top: x to the right, y down, still in metres.
## The shader does the same the other way round.
static func on_map(offset: Vector2, towards: float) -> Vector2:
	var ahead := Vector2(-sin(towards), -cos(towards))
	var right := Vector2(cos(towards), -sin(towards))
	return Vector2(offset.dot(right), -offset.dot(ahead))


## Rotation of a camera around the vertical axis. It is read from the camera's right-hand side, not from its view
## direction: the right-hand side stays level when the camera pitches, so the heading is sound even when looking straight
## down.
static func heading_of(camera_basis: Basis) -> float:
	return atan2(-camera_basis.x.z, camera_basis.x.x)
