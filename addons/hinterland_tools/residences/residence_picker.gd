@tool
## Lets the Select Object tool pick houses, saved ones as well as those in the EditorCache. Godot's own
## selection cannot: a click on a saved house selects the whole Residences scene instead.
class_name ResidencePicker extends EditorObjectPicker

## Return the house itself, not one of the meshes it is made of.
func get_hits(world: Node, camera: Camera3D, mouse: Vector2, max_depth: float = INF) -> Array[EditorPickHit]:
	var hits: Array[EditorPickHit] = []
	var query: EditorPickQuery = EditorPickQuery.from_camera(camera, mouse, max_depth)
	for house: EditorResidence3D in ResidenceSceneStore.houses_below(world):
		# A saved house is hidden while its copy is in the cache; the copy is picked instead.
		if not house.is_visible_in_tree():
			continue
		var hit: EditorPickHit = _pick_house(house, query)
		if hit != null:
			hits.append(hit)
	return hits

func _pick_house(house: EditorResidence3D, query: EditorPickQuery) -> EditorPickHit:
	var best: EditorPickHit
	for node: Node in house.find_children("*", "MeshInstance3D", true, false):
		var hit: EditorPickHit = _pick_mesh(node as MeshInstance3D, query)
		if hit != null and (best == null or hit.depth < best.depth):
			best = hit
	if best != null:
		best.target = house
		best.label = "House · %s · Town %d · Double-click to move it" % [house.name, house.placed_town_num]
	return best

func _pick_mesh(instance: MeshInstance3D, query: EditorPickQuery) -> EditorPickHit:
	if instance.mesh == null or not instance.is_visible_in_tree():
		return null
	# Test in the mesh's own space, so that rotated and scaled houses need no special care.
	var to_mesh: Transform3D = instance.global_transform.affine_inverse()
	var origin: Vector3 = to_mesh * query.origin
	var direction: Vector3 = (to_mesh.basis * query.direction).normalized()
	# The bounding box is cheap and rules out nearly every house on the map; only then look at the triangles.
	if instance.mesh.get_aabb().intersects_ray(origin, direction) == null:
		return null
	var triangles: TriangleMesh = instance.mesh.generate_triangle_mesh()
	if triangles == null:
		return null
	var found: Dictionary = triangles.intersect_ray(origin, direction)
	if found.is_empty():
		return null
	var position: Vector3 = instance.global_transform * (found.position as Vector3)
	var depth: float = (position - query.origin).dot(query.direction)
	# Same tolerance as for lines: the terrain's depth is not exact.
	if depth < 0.0 or depth > query.max_depth + 0.3:
		return null
	return EditorPickHit.at_position(position, depth, 0.0)
