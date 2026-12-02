## Builds a road's mesh from its curve: the roadway strip, and on both sides a shoulder that runs from
## the roadway edge down into the terrain. Replaces the hand-made tile meshes the roads used to warp
## along their curves (step 2 of the generated-roads plan).
##
## Why generated: the old tiles carried an atlas texture (asphalt beside grass and gravel), and an atlas
## region cannot repeat. Junction patches could never match it. Here every surface has its own tileable
## texture (RoadTexture), laid out in metres, so roads, corners and junctions all show the same texture at
## the same scale.
##
## The cross-section, half of it (the other side mirrors it), heights relative to the road curve:
##
##     roadway            shoulder        slope
##   ──────────────────●─────────────●
##   height (0.18 m)    edge          ╲  SHOULDER_WIDTH wide, SHOULDER_DROP lower
##                                      ╲
##                                       ●  SLOPE_WIDTH further out, SLOPE_DEPTH lower:
##                                          below the terrain, so no gap shows beside the road
##
## The same fixed shape for every road type; only the width, height and textures differ. Where the
## terrain falls away faster than the slope beside the road, the slope ends above it; that is accepted
## for now (bridges, which need no slope at all, are a later step).
##
## Texture coordinates: v runs along the road, the distance along the whole curve divided by the
## texture's length in metres, so a trimmed road and its untrimmed neighbour line up. u runs across:
## a directional texture (RoadTexture.directional) goes once across its strip (0 at the left edge, 1 at
## the right; for shoulders 0 at the roadway edge, 1 at the outer edge), any other repeats every
## metres.x.
##
## Collision covers only the roadway and the shoulders' top (COLLISION_FACES_META on the mesh), not
## the slope: nothing should drive down it, and the lane ground probe (RoadVehicleRoute.is_road_under)
## must not take the slope for road.
##
## Pure geometry: no nodes, no scene tree. The view (RoadWay3D) puts the mesh into a MeshInstance3D and
## builds its collision from those faces.
class_name RoadMeshBuilder extends RefCounted

## Distance between two cross-sections along the curve, in metres: close enough to follow curves.
const STEP: float = 1.0
## Width of the shoulder beside the roadway, in metres, and how much it falls towards its outer edge.
const SHOULDER_WIDTH: float = 0.5
const SHOULDER_DROP: float = 0.05
## Width and depth of the slope from the shoulder's outer edge down into the terrain, in metres.
const SLOPE_WIDTH: float = 1.0
const SLOPE_DEPTH: float = 0.6
## Surface indices in the built mesh.
const ROADWAY_SURFACE: int = 0
const SHOULDER_SURFACE: int = 1
## Mesh metadata: the collision triangles (PackedVector3Array, three points each), see the class doc.
const COLLISION_FACES_META: StringName = &"collision_faces"
## Shortest piece worth a mesh, in metres; a road trimmed to less gets an empty mesh.
const MIN_LENGTH: float = 0.01

## Materials per texture key, made once: every road of a type shares them.
static var _materials: Dictionary[String, StandardMaterial3D] = {}

## The mesh of `road`, from its type's width, height and textures, without the parts its corner trims
## cut off. Empty when the road type is unknown.
static func for_road(road: RoadData) -> ArrayMesh:
	var definition: RoadType = road.get_road_type()
	if definition == null:
		return ArrayMesh.new()
	var curve: Curve3D = road.ensure_curve()
	return for_type(curve, road.start_corner_trim, curve.get_baked_length() - road.end_corner_trim, definition)

## The mesh along `curve` between `from` and `to` for a road of type `definition`, with its materials.
## Roads use it through for_road(); corner pieces along their own rounded line. Empty when the type
## lacks textures.
static func for_type(curve: Curve3D, from: float, to: float, definition: RoadType) -> ArrayMesh:
	if definition.texture == null or definition.shoulder == null:
		return ArrayMesh.new()
	var mesh: ArrayMesh = build(curve, from, to, definition.drivable_width_metres, definition.mesh_height_metres,
		definition.texture, definition.shoulder)
	if mesh.get_surface_count() == 2:
		mesh.surface_set_material(ROADWAY_SURFACE, material(definition.texture))
		mesh.surface_set_material(SHOULDER_SURFACE, material(definition.shoulder))
	return mesh

## The mesh along `curve` between the distances `from` and `to`: surface ROADWAY_SURFACE `width`
## wide at `height` above the curve, surface SHOULDER_SURFACE both shoulders. No materials; see
## for_road(). Empty when less than MIN_LENGTH remains.
static func build(curve: Curve3D, from: float, to: float, width: float, height: float,
		roadway: RoadTexture, shoulder: RoadTexture) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if curve == null or curve.point_count < 2:
		return mesh
	var length: float = curve.get_baked_length()
	from = clampf(from, 0.0, length)
	to = clampf(to, from, length)
	if to - from < MIN_LENGTH:
		return mesh
	var frames: Array[Dictionary] = sections(curve, from, to)
	var half: float = width / 2.0
	# Roadway: one row across, left edge to right edge.
	var road_profile: Array[Vector2] = [Vector2(-half, height), Vector2(half, height)]
	var road_u: Array[float] = _across_u(road_profile, roadway, false)
	_add_surface(mesh, frames, [road_profile], [road_u], roadway)
	# Shoulders: the right one from the roadway edge outwards, the left one its mirror, also listed
	# left to right so all triangles face up the same way.
	var right: Array[Vector2] = [
		Vector2(half, height),
		Vector2(half + SHOULDER_WIDTH, height - SHOULDER_DROP),
		Vector2(half + SHOULDER_WIDTH + SLOPE_WIDTH, height - SHOULDER_DROP - SLOPE_DEPTH),
	]
	var left: Array[Vector2] = []
	for index: int in range(right.size() - 1, -1, -1):
		left.append(Vector2(-right[index].x, right[index].y))
	_add_surface(mesh, frames, [left, right], [_across_u(left, shoulder, true), _across_u(right, shoulder, false)], shoulder)
	# Collision: roadway plus the shoulders' top, from one shoulder's outer edge to the other's.
	var reach: float = half + SHOULDER_WIDTH
	mesh.set_meta(COLLISION_FACES_META, _faces(frames, [Vector2(-reach, height - SHOULDER_DROP), Vector2(-half, height),
		Vector2(half, height), Vector2(reach, height - SHOULDER_DROP)]))
	return mesh

## Triangles (three points each) of `profile` swept along `frames`, in the same order as _add_surface().
static func _faces(frames: Array[Dictionary], profile: Array[Vector2]) -> PackedVector3Array:
	var rows: Array[PackedVector3Array] = []
	for frame: Dictionary in frames:
		var row := PackedVector3Array()
		for point: Vector2 in profile:
			row.append((frame.origin as Vector3) + (frame.side as Vector3) * point.x + Vector3.UP * point.y)
		rows.append(row)
	var faces := PackedVector3Array()
	for row: int in rows.size() - 1:
		for column: int in profile.size() - 1:
			var a: Vector3 = rows[row][column]
			var b: Vector3 = rows[row][column + 1]
			var c: Vector3 = rows[row + 1][column]
			var d: Vector3 = rows[row + 1][column + 1]
			faces.append_array(PackedVector3Array([a, c, b, b, c, d]))
	return faces

## Cross-sections from `from` to `to`, at most STEP apart and always including both ends:
## {origin: Vector3 on the curve, side: horizontal unit vector to the right, distance: float}.
static func sections(curve: Curve3D, from: float, to: float) -> Array[Dictionary]:
	var frames: Array[Dictionary] = []
	var count: int = maxi(1, ceili((to - from) / STEP))
	var last_side := Vector3.RIGHT
	for step: int in count + 1:
		var distance: float = lerpf(from, to, float(step) / count)
		var side: Vector3 = _side_at(curve, distance)
		# A vertical piece of curve has no horizontal direction; keep the previous one.
		if side.is_zero_approx():
			side = last_side
		last_side = side
		frames.append({"origin": curve.sample_baked(distance, true), "side": side, "distance": distance})
	return frames

## Horizontal unit vector to the right of the road at `distance` (looking along the curve), or ZERO.
static func _side_at(curve: Curve3D, distance: float) -> Vector3:
	var length: float = curve.get_baked_length()
	var ahead: Vector3 = curve.sample_baked(minf(distance + 0.25, length), true)
	var behind: Vector3 = curve.sample_baked(maxf(distance - 0.25, 0.0), true)
	var forward := Vector3(ahead.x - behind.x, 0.0, ahead.z - behind.z)
	if forward.is_zero_approx():
		return Vector3.ZERO
	return forward.normalized().cross(Vector3.UP).normalized()

## u for each point of `profile` (see the class doc). `reversed`: count from the last point, so a
## left shoulder starts at the roadway edge like the right one.
static func _across_u(profile: Array[Vector2], texture: RoadTexture, reversed: bool) -> Array[float]:
	var along: Array[float] = [0.0]
	for index: int in range(1, profile.size()):
		along.append(along[-1] + profile[index].distance_to(profile[index - 1]))
	var total: float = along[-1]
	var result: Array[float] = []
	for value: float in along:
		var measured: float = total - value if reversed else value
		if texture.directional:
			result.append(measured / total if total > 0.0 else 0.0)
		else:
			result.append(measured / texture.metres.x)
	return result

## One surface of strips: each profile (points left to right, x across and y up, relative to the
## curve) swept along `frames`, with its u values. Normals and tangents generated, for the normal map.
static func _add_surface(mesh: ArrayMesh, frames: Array[Dictionary], profiles: Array, us: Array, texture: RoadTexture) -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base: int = 0
	for strip: int in profiles.size():
		var profile: Array[Vector2] = profiles[strip]
		var u: Array[float] = us[strip]
		var columns: int = profile.size()
		for frame: Dictionary in frames:
			var origin: Vector3 = frame.origin
			var side: Vector3 = frame.side
			var v: float = float(frame.distance) / texture.metres.y
			for column: int in columns:
				tool.set_uv(Vector2(u[column], v))
				tool.add_vertex(origin + side * profile[column].x + Vector3.UP * profile[column].y)
		# Godot draws clockwise triangles (seen from the front) as front faces. With a the left point of
		# a row, b right of it and c, d the same one row further along, a → c → b turns clockwise seen
		# from above: (c - a) × (b - a) = forward × right points down.
		for row: int in frames.size() - 1:
			for column: int in columns - 1:
				var a: int = base + row * columns + column
				var b: int = a + 1
				var c: int = a + columns
				var d: int = c + 1
				for index: int in [a, c, b, b, c, d]:
					tool.add_index(index)
		base += frames.size() * columns
	tool.generate_normals()
	tool.generate_tangents()
	tool.commit(mesh)

## The material for `texture`: its albedo, normal, roughness and (where it exists) AO maps, filtered
## with mipmaps so distant roads don't shimmer. Shared per texture key.
static func material(texture: RoadTexture) -> StandardMaterial3D:
	if _materials.has(texture.key):
		return _materials[texture.key]
	var made := StandardMaterial3D.new()
	made.resource_name = "road_%s" % texture.key
	made.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	made.albedo_texture = load(texture.map_path(RoadTexture.ALBEDO))
	if texture.has_map(RoadTexture.NORMAL):
		made.normal_enabled = true
		made.normal_texture = load(texture.map_path(RoadTexture.NORMAL))
	if texture.has_map(RoadTexture.ROUGHNESS):
		made.roughness_texture = load(texture.map_path(RoadTexture.ROUGHNESS))
		made.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	if texture.has_map(RoadTexture.OCCLUSION):
		made.ao_enabled = true
		made.ao_texture = load(texture.map_path(RoadTexture.OCCLUSION))
		made.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	_materials[texture.key] = made
	return made
