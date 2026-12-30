## The land on the minimap: relief, contour lines and water. minimap_ground.gdshader draws it straight from the terrain's
## height maps, without a second camera; this class tells the shader which terrain and which piece of it.
class_name MinimapGround extends ColorRect

## The map whose ground is shown now, and its height maps: Terrain3D makes new ones when the terrain changes.
var _world: WorldMapScene = null
var _height_maps := RID()


## Show the ground of `world`, taking it over anew only if it or its terrain has changed. Returns whether there is any
## ground to show: while a map loads there is none.
func follow_world(world: WorldMapScene) -> bool:
	if not is_instance_valid(world) or not is_instance_valid(world.terrain) or world.terrain.data == null:
		return false
	if world != _world or world.terrain.data.get_height_maps_rid() != _height_maps:
		_take_ground(world)
	return true


func show_view(view: MinimapView) -> void:
	var drawn: ShaderMaterial = shader_material()
	drawn.set_shader_parameter("centre", view.centre)
	drawn.set_shader_parameter("heading", view.heading)
	drawn.set_shader_parameter("metres_across", view.metres_across)
	drawn.set_shader_parameter("pixels_across", view.pixels_across)


func shader_material() -> ShaderMaterial:
	return material as ShaderMaterial


## Hand the terrain's grid, heights and water to the shader.
func _take_ground(world: WorldMapScene) -> void:
	_world = world
	var terrain: Terrain3D = world.terrain
	_height_maps = terrain.data.get_height_maps_rid()
	var drawn: ShaderMaterial = shader_material()
	drawn.set_shader_parameter("_vertex_spacing", terrain.vertex_spacing)
	drawn.set_shader_parameter("_region_size", float(terrain.region_size))
	drawn.set_shader_parameter("_region_map", terrain.data.get_region_map())
	# Terrain3D's textures only exist on the graphics card, so there is no Texture to set as a parameter.
	RenderingServer.material_set_param(drawn.get_rid(), "_height_maps", _height_maps)
	WaterPlanes.bind(drawn, terrain)
