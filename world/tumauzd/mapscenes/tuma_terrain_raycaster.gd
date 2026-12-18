extends "res://game/gamescripts/nodes/terrain/terrain_raycaster.gd"
## Map-local adapter: the world root is not the SceneTree's World3D, and
## Tuma's designed lake beds reach -15 m. Keep the shared helper unchanged.

func shoot_ray(world_xz: Vector2) -> TerrainRaycastResult:
	var result: TerrainRaycastResult = TerrainRaycastResult.new()
	result.pos = Vector3(INF, INF, INF)
	if not world_xz.is_finite() or not is_inside_tree():
		return result
	var space: PhysicsDirectSpaceState3D = get_viewport().find_world_3d().direct_space_state
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		Vector3(world_xz.x, 256.0, world_xz.y), Vector3(world_xz.x, -64.0, world_xz.y)
	)
	query.collide_with_areas = true
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return result
	return _handle_ray(hit)
