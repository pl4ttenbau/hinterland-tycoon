## Shared terrain picking and placement checks for the current world session.
class_name ConstructionManager extends Node

const NON_BLOCKING_GROUP := &"construction_non_blocking"


func terrain_hit(terrain: Terrain3D, camera: Camera3D, cursor: Vector2) -> Vector3:
	if not is_instance_valid(terrain) or camera == null or terrain.data == null:
		return Vector3.INF
	# Query terrain directly so the preview can follow the cursor past existing structures.
	var hit: Vector3 = terrain.get_intersection(camera.project_ray_origin(cursor), camera.project_ray_normal(cursor))
	return hit if BuildingSite.has_ground(terrain.data, hit) else Vector3.INF


## Why `building` cannot stand at `proposed`, as a sentence for the player, or "" if it can. The building can stay
## outside the scene tree; `proposed` places its root in world space.
##
## The rules are in SiteRules. `extra_rules` come on top for this one building: functions that take the BuildingSite
## and return a problem or "".
func site_error(world: WorldMapScene, building: Node3D, proposed: Transform3D, extra_rules: Array[Callable] = []) -> String:
	var site: BuildingSite = BuildingSite.of(world, building, proposed)
	if not site.problem.is_empty():
		return site.problem
	for rule: Callable in SiteRules.standard() + extra_rules:
		var problem: String = rule.call(site)
		if not problem.is_empty():
			return problem
	return ""
