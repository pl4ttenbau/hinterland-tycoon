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
## The same fixed shape for every road type; only the width, height and textures differ. The shoulder
## top and the slope are separate surfaces: the top has the type's shoulder texture (grass on rural
## roads, gravel or concrete in town), the slope is grass everywhere, so it blends into the terrain. Where the
## terrain falls away faster than the slope beside the road, the slope ends above it; that is accepted
## for now (bridges, which need no slope at all, are a later step).
##
## Texture coordinates: v runs along the road, the distance along the whole curve divided by the
## texture's length in metres, so a trimmed road lines up with its own corner piece; joined roads
## also start where their neighbour stops (RoadData.texture_offset, RoadJoints.chain_textures()). u runs across:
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
## Surface indices in the built mesh: the roadway, both shoulder tops, both slopes. Separate so the
## slope can be grass whatever the shoulder top is made of.
const ROADWAY_SURFACE: int = 0
const SHOULDER_SURFACE: int = 1
const SLOPE_SURFACE: int = 2
## Mesh metadata: the collision triangles (PackedVector3Array, three points each), see the class doc.
const COLLISION_FACES_META: StringName = &"collision_faces"
## Surface indices in a junction ring (ring()).
const RING_SHOULDER_SURFACE: int = 0
const RING_SLOPE_SURFACE: int = 1
## Largest angle between two frames where a junction ring turns round a corner, in radians.
const RING_TURN_STEP: float = PI / 12.0
## Shortest piece worth a mesh, in metres; a road trimmed to less gets an empty mesh.
const MIN_LENGTH: float = 0.01

## Project setting that switches the edge blend of roadways and shoulder tops on (default) or off.
## Off, they use the plain material() of their texture: no shader, no extra cost. Read when a roadway material is
## first made, so a change shows after a restart (or clear_materials() and a respawn).
const EDGE_BLEND_SETTING: String = "hinterland/roads/edge_blend"
## The edge blend shader: a strip's texture (roadway or shoulder top) fading into another texture
## along a ragged line near each of its two edges. Explained in the shader itself and in
## doc/road-profiles.md.
const EDGE_BLEND_SHADER_PATH: String = "res://assets/packed/shaders/road_edge_blend.gdshader"
## UV2 of points with no roadway edge near (junction patches): both distances far beyond any blend.
const NO_EDGE: float = 1000.0
## Size of the blend noise image in pixels, and how many metres one copy covers on the road: 256 px
## over 4 m is 1.6 cm a pixel, so the noise's blobs (FastNoiseLite at EDGE_NOISE_FREQUENCY, about
## 20 px) are some 30 cm across, the scale at which asphalt crumbles.
const EDGE_NOISE_SIZE: int = 256
const EDGE_NOISE_METRES: float = 4.0
const EDGE_NOISE_FREQUENCY: float = 0.05
## How far the roadway's blend reaches in from each edge, in metres: the asphalt or cobbles
## crumbling into the roadside dirt. (Per road type later, step 4g.)
const ROADWAY_BLEND: float = 0.35
## How far the shoulder top's blend reaches in from its inner edge (into the roadside dirt, which
## carries on from the roadway's edge there) and from its outer edge (into the slope's grass), in
## metres. The shoulder is only SHOULDER_WIDTH wide, so both stay well short of half of it.
const SHOULDER_INNER_BLEND: float = 0.15
const SHOULDER_OUTER_BLEND: float = 0.12

## Materials per texture key, made once: every road of a type shares them.
static var _materials: Dictionary[String, StandardMaterial3D] = {}
## Roadway and shoulder top materials (edge blend or plain), made once: per road type key, the
## shoulder ones as "shoulder:<key>".
static var _roadway_materials: Dictionary[String, Material] = {}
## The blend noise, made once for all road types.
static var _edge_noise: NoiseTexture2D

## The mesh of `road`, from its type's width, height and textures, without the parts its corner trims
## cut off. Empty when the road type is unknown.
static func for_road(road: RoadData) -> ArrayMesh:
	var definition: RoadType = road.get_road_type()
	if definition == null:
		return ArrayMesh.new()
	var curve: Curve3D = road.ensure_curve()
	return for_type(curve, road.start_corner_trim, curve.get_baked_length() - road.end_corner_trim, definition,
		road.texture_offset, road.texture_reversed)

## The mesh along `curve` between `from` and `to` for a road of type `definition`, with its materials.
## Roads use it through for_road(); corner pieces along their own rounded line. Empty when the type
## lacks textures. `texture_offset` and `texture_reversed`: see build().
static func for_type(curve: Curve3D, from: float, to: float, definition: RoadType,
		texture_offset: float = 0.0, texture_reversed: bool = false) -> ArrayMesh:
	if definition.texture == null or definition.shoulder == null or definition.slope == null:
		return ArrayMesh.new()
	var mesh: ArrayMesh = build(curve, from, to, definition.drivable_width_metres, definition.mesh_height_metres,
		definition.texture, definition.shoulder, definition.slope, texture_offset, texture_reversed)
	if mesh.get_surface_count() == 3:
		mesh.surface_set_material(ROADWAY_SURFACE, roadway_material(definition))
		mesh.surface_set_material(SHOULDER_SURFACE, shoulder_material(definition))
		mesh.surface_set_material(SLOPE_SURFACE, material(definition.slope))
	return mesh

## The mesh along `curve` between the distances `from` and `to`: surface ROADWAY_SURFACE `width`
## wide at `height` above the curve, SHOULDER_SURFACE both shoulder tops, SLOPE_SURFACE both slopes.
## No materials; see for_road(). Empty when less than MIN_LENGTH remains.
## The texture runs from `texture_offset` metres at the curve's start (RoadData.texture_offset), and
## with `texture_reversed` against the curve, turned half round: v counts down and the roadway's u
## runs from the right edge, so it lines up with a neighbour drawn the other way round.
static func build(curve: Curve3D, from: float, to: float, width: float, height: float,
		roadway: RoadTexture, shoulder: RoadTexture, slope: RoadTexture, texture_offset: float = 0.0,
		texture_reversed: bool = false) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if curve == null or curve.point_count < 2:
		return mesh
	var length: float = curve.get_baked_length()
	from = clampf(from, 0.0, length)
	to = clampf(to, from, length)
	if to - from < MIN_LENGTH:
		return mesh
	var frames: Array[Dictionary] = sections(curve, from, to)
	# From here on "distance" is the texture position, which v is made from.
	for frame: Dictionary in frames:
		frame.distance = texture_offset + (-float(frame.distance) if texture_reversed else float(frame.distance))
	var half: float = width / 2.0
	# Roadway: one row across, left edge to right edge.
	var road_profile: Array[Vector2] = [Vector2(-half, height), Vector2(half, height)]
	var road_u: Array[float] = _across_u(road_profile, roadway, texture_reversed)
	# UV2: metres from the left edge and from the right edge, for the edge blend shader. Whichever way
	# the texture runs, the blend only cares how near the nearer edge is.
	var road_uv2: Array[Vector2] = [Vector2(0.0, width), Vector2(width, 0.0)]
	_add_surface(mesh, [{"frames": frames, "profile": road_profile, "u": road_u, "uv2": road_uv2}] as Array[Dictionary], roadway)
	# Shoulder tops, then slopes: the right one from the roadway edge outwards, the left one its
	# mirror, also listed left to right so all triangles face up the same way.
	var top := Vector2(half + SHOULDER_WIDTH, height - SHOULDER_DROP)
	var foot := Vector2(half + SHOULDER_WIDTH + SLOPE_WIDTH, height - SHOULDER_DROP - SLOPE_DEPTH)
	for part: Array in [[[Vector2(half, height), top] as Array[Vector2], shoulder], [[top, foot] as Array[Vector2], slope]]:
		var right: Array[Vector2] = part[0]
		var texture: RoadTexture = part[1]
		var left: Array[Vector2] = _mirrored(right)
		# UV2 for the edge blend (shoulder tops only, the slope has no blend): metres from the inner
		# edge and from the outer edge. The right strip runs inner → outer, the left one, listed left
		# to right too, outer → inner.
		var inner_outer: Array[Vector2] = _strip_uv2(right)
		var outer_inner: Array[Vector2] = [inner_outer[1], inner_outer[0]]
		_add_surface(mesh, [{"frames": frames, "profile": left, "u": _across_u(left, texture, true), "uv2": outer_inner},
			{"frames": frames, "profile": right, "u": _across_u(right, texture, false), "uv2": inner_outer}] as Array[Dictionary], texture)
	# Collision: roadway plus the shoulders' top, from one shoulder's outer edge to the other's.
	var reach: float = half + SHOULDER_WIDTH
	mesh.set_meta(COLLISION_FACES_META, _faces(frames, [Vector2(-reach, height - SHOULDER_DROP), Vector2(-half, height),
		Vector2(half, height), Vector2(reach, height - SHOULDER_DROP)]))
	return mesh

#region Junction ring
## The shoulder round a junction patch: the same shoulder and slope as beside a road, swept along each
## run of the patch outline (RoadCrossing.shoulder_runs(): points counter-clockwise seen from above, so
## outward is to the right, like a road's right shoulder). At the outline's corners the shoulder turns
## round the corner point in steps of at most RING_TURN_STEP; at a run's ends it turns on to meet the
## road there (its "start_side"/"end_side"), but only outwards, never back over that road's shoulder.
## Two surfaces like a road's: RING_SHOULDER_SURFACE the shoulder top, RING_SLOPE_SURFACE the slope,
## v along the run; collision on the shoulder top like roads. No materials; the caller sets
## shoulder_material() and material(slope). Empty when there are no runs.
static func ring(runs: Array[Dictionary], shoulder: RoadTexture, slope: RoadTexture) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var top := Vector2(SHOULDER_WIDTH, -SHOULDER_DROP)
	var foot := Vector2(SHOULDER_WIDTH + SLOPE_WIDTH, -SHOULDER_DROP - SLOPE_DEPTH)
	var top_profile: Array[Vector2] = [Vector2.ZERO, top]
	var slope_profile: Array[Vector2] = [top, foot]
	var top_strips: Array[Dictionary] = []
	var slope_strips: Array[Dictionary] = []
	var faces := PackedVector3Array()
	for run: Dictionary in runs:
		var frames: Array[Dictionary] = ring_frames(run.points, run.start_side, run.end_side)
		if frames.size() < 2:
			continue
		# UV2 like a road's right shoulder: metres from the inner edge (along the patch) and the outer.
		top_strips.append({"frames": frames, "profile": top_profile, "u": _across_u(top_profile, shoulder, false),
			"uv2": _strip_uv2(top_profile)})
		slope_strips.append({"frames": frames, "profile": slope_profile, "u": _across_u(slope_profile, slope, false)})
		faces.append_array(_faces(frames, top_profile))
	if top_strips.is_empty():
		return mesh
	_add_surface(mesh, top_strips, shoulder)
	_add_surface(mesh, slope_strips, slope)
	mesh.set_meta(COLLISION_FACES_META, faces)
	return mesh

## Frames along the outline `points` (see ring()): one per point with the outward side of the edge
## before it, plus turning frames at the corners and run ends. "distance" runs along the shoulder's
## middle, so the texture is not squeezed round the corners.
static func ring_frames(points: Array[Vector3], start_side: Vector3, end_side: Vector3) -> Array[Dictionary]:
	var frames: Array[Dictionary] = []
	# Drop repeated points: an edge needs a direction.
	var kept: Array[Vector3] = []
	for point: Vector3 in points:
		if kept.is_empty() or Vector2(point.x - kept[-1].x, point.z - kept[-1].z).length() > MIN_LENGTH:
			kept.append(point)
	if kept.size() < 2:
		return frames
	var outward: Array[Vector3] = []
	for index: int in kept.size() - 1:
		var along := Vector3(kept[index + 1].x - kept[index].x, 0.0, kept[index + 1].z - kept[index].z)
		outward.append(along.normalized().cross(Vector3.UP).normalized())
	var distance: float = 0.0
	if _turns_out(start_side, outward[0]):
		frames.append({"origin": kept[0], "side": start_side, "distance": distance})
		distance = _turn(frames, kept[0], start_side, outward[0], distance)
	else:
		frames.append({"origin": kept[0], "side": outward[0], "distance": distance})
	for index: int in range(1, kept.size()):
		distance += Vector2(kept[index].x - kept[index - 1].x, kept[index].z - kept[index - 1].z).length()
		frames.append({"origin": kept[index], "side": outward[index - 1], "distance": distance})
		if index < kept.size() - 1:
			distance = _turn(frames, kept[index], outward[index - 1], outward[index], distance)
	if _turns_out(outward[-1], end_side):
		_turn(frames, kept[-1], outward[-1], end_side, distance)
	return frames

## Whether going from side `from` to side `to` turns outwards round the corner (counter-clockwise seen
## from above, like the outline). False when `to` is unknown (ZERO) or the turn is negligible.
static func _turns_out(from: Vector3, to: Vector3) -> bool:
	return not from.is_zero_approx() and not to.is_zero_approx() and from.signed_angle_to(to, Vector3.UP) > 0.01

## Add frames at `origin` turning from side `from` (already added) to side `to`, and return the
## distance after them. A turn back inwards (a dent in the outline) gets a single frame.
static func _turn(frames: Array[Dictionary], origin: Vector3, from: Vector3, to: Vector3, distance: float) -> float:
	var angle: float = from.signed_angle_to(to, Vector3.UP)
	if angle <= 0.0:
		frames.append({"origin": origin, "side": to, "distance": distance})
		return distance
	# Less a hair, so an exact multiple (90° in 15° steps) is not rounded up to one step more.
	var steps: int = maxi(1, ceili(angle / RING_TURN_STEP - 0.0001))
	var middle: float = (SHOULDER_WIDTH + SLOPE_WIDTH) / 2.0
	for step: int in range(1, steps + 1):
		distance += angle / steps * middle
		frames.append({"origin": origin, "side": from.rotated(Vector3.UP, angle * step / steps), "distance": distance})
	return distance
#endregion

## The left-side twin of a right-side `profile`: x negated, listed left to right again.
static func _mirrored(profile: Array[Vector2]) -> Array[Vector2]:
	var left: Array[Vector2] = []
	for index: int in range(profile.size() - 1, -1, -1):
		left.append(Vector2(-profile[index].x, profile[index].y))
	return left

## UV2 of a two-point strip `profile` for the edge blend: the first point 0 m from the first edge and
## the strip's width from the second, the second point the reverse.
static func _strip_uv2(profile: Array[Vector2]) -> Array[Vector2]:
	var width: float = profile[0].distance_to(profile[1])
	return [Vector2(0.0, width), Vector2(width, 0.0)]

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
		var side: Vector3 = side_at(curve, distance)
		# A vertical piece of curve has no horizontal direction; keep the previous one.
		if side.is_zero_approx():
			side = last_side
		last_side = side
		frames.append({"origin": curve.sample_baked(distance, true), "side": side, "distance": distance})
	return frames

## Horizontal unit vector to the right of the road at `distance` (looking along the curve), or ZERO.
## Each cross-section is square to this, so anything meeting a road's cut end face to face (junction
## patches, RoadCrossing) must use it too.
static func side_at(curve: Curve3D, distance: float) -> Vector3:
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

## One surface of strips, each {"frames", "profile", "u"} and optionally "uv2" (one Vector2 per
## profile point, the same in every frame): the profile (points left to right, x across and y up,
## relative to the frame's origin) swept along the frames, with its u values. Normals and tangents
## generated, for the normal map.
static func _add_surface(mesh: ArrayMesh, strips: Array[Dictionary], texture: RoadTexture) -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base: int = 0
	for strip: Dictionary in strips:
		var frames: Array[Dictionary] = strip.frames
		var profile: Array[Vector2] = strip.profile
		var u: Array[float] = strip.u
		var uv2: Array = strip.get("uv2", [])
		var columns: int = profile.size()
		for frame: Dictionary in frames:
			var origin: Vector3 = frame.origin
			var side: Vector3 = frame.side
			var v: float = float(frame.distance) / texture.metres.y
			for column: int in columns:
				tool.set_uv(Vector2(u[column], v))
				if not uv2.is_empty():
					tool.set_uv2(uv2[column])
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

## The roadway material of road type `definition`: the edge blend shader with the type's roadway
## texture fading into its edge texture (RoadType.edge) at both edges, or, with EDGE_BLEND_SETTING
## off, the plain material() of the roadway texture. Shared per road type. Junction patches use it too.
static func roadway_material(definition: RoadType) -> Material:
	if _roadway_materials.has(definition.key):
		return _roadway_materials[definition.key]
	var made: Material = material(definition.texture)
	if edge_blend_enabled() and definition.edge != null:
		made = _blend_material("road_blend_%s" % definition.key, definition.texture, definition.edge, ROADWAY_BLEND,
			definition.edge, ROADWAY_BLEND)
	_roadway_materials[definition.key] = made
	return made

## The shoulder top material of road type `definition`: the edge blend shader with the shoulder
## texture fading into the type's edge texture at its inner edge (SHOULDER_INNER_BLEND), where the
## roadway fades into the same, and into the slope texture at its outer edge (SHOULDER_OUTER_BLEND).
## With EDGE_BLEND_SETTING off, or a type without an edge texture, the plain material() of the
## shoulder texture. Shared per road type; the junction ring uses it too.
static func shoulder_material(definition: RoadType) -> Material:
	var key: String = "shoulder:" + definition.key
	if _roadway_materials.has(key):
		return _roadway_materials[key]
	var made: Material = material(definition.shoulder)
	if edge_blend_enabled() and definition.edge != null and definition.slope != null:
		made = _blend_material("road_shoulder_blend_%s" % definition.key, definition.shoulder, definition.edge,
			SHOULDER_INNER_BLEND, definition.slope, SHOULDER_OUTER_BLEND)
	_roadway_materials[key] = made
	return made

## Whether roadways and shoulder tops get the edge blend shader (EDGE_BLEND_SETTING, on unless set to
## false).
static func edge_blend_enabled() -> bool:
	return bool(ProjectSettings.get_setting(EDGE_BLEND_SETTING, true))

## Forget all made materials, so the next roads pick up a changed EDGE_BLEND_SETTING. Roads already
## shown keep theirs until they are rebuilt.
static func clear_materials() -> void:
	_materials.clear()
	_roadway_materials.clear()

## An edge blend ShaderMaterial named `name`, every shader parameter set (see the shader): `strip`'s
## texture fading into `first` within `first_width` metres of the strip's first edge (UV2.x) and into
## `second` within `second_width` metres of its second edge (UV2.y).
static func _blend_material(name: String, strip: RoadTexture, first: RoadTexture, first_width: float,
		second: RoadTexture, second_width: float) -> ShaderMaterial:
	var made := ShaderMaterial.new()
	made.resource_name = name
	made.shader = load(EDGE_BLEND_SHADER_PATH)
	_set_maps(made, "road", strip)
	_set_maps(made, "edge", first)
	_set_maps(made, "outer", second)
	# Edge textures are laid out on the ground in metres (see the shader), at their own size.
	made.set_shader_parameter("edge_metres", first.metres)
	made.set_shader_parameter("outer_metres", second.metres)
	made.set_shader_parameter("blend_width", first_width)
	made.set_shader_parameter("outer_blend_width", second_width)
	made.set_shader_parameter("blend_noise", _noise())
	made.set_shader_parameter("noise_metres", EDGE_NOISE_METRES)
	return made

## Hand `texture`'s maps to the shader parameters `<prefix>_albedo`, `_normal`, `_roughness`, `_ao`,
## and its tint to `<prefix>_tint`.
## A missing map stays unset: the shader's defaults then mean "no effect".
static func _set_maps(made: ShaderMaterial, prefix: String, texture: RoadTexture) -> void:
	made.set_shader_parameter(prefix + "_albedo", load(texture.map_path(RoadTexture.ALBEDO)))
	made.set_shader_parameter(prefix + "_tint", texture.tint)
	for pair: Array in [[RoadTexture.NORMAL, "_normal"], [RoadTexture.ROUGHNESS, "_roughness"], [RoadTexture.OCCLUSION, "_ao"]]:
		if texture.has_map(pair[0]):
			made.set_shader_parameter(prefix + pair[1], load(texture.map_path(pair[0])))

## The blend noise: cloudy, seamless (repeats without a border), with mipmaps so it doesn't flicker
## in the distance. Generated by Godot, no image file. See EDGE_NOISE_SIZE.
static func _noise() -> NoiseTexture2D:
	if _edge_noise == null:
		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.frequency = EDGE_NOISE_FREQUENCY
		# A few octaves: big blobs with smaller crumbs on their borders.
		noise.fractal_octaves = 4
		_edge_noise = NoiseTexture2D.new()
		_edge_noise.width = EDGE_NOISE_SIZE
		_edge_noise.height = EDGE_NOISE_SIZE
		_edge_noise.seamless = true
		_edge_noise.generate_mipmaps = true
		_edge_noise.noise = noise
	return _edge_noise

## The material for `texture`: its albedo, normal, roughness and (where it exists) AO maps, filtered
## with mipmaps so distant roads don't shimmer. Shared per texture key.
static func material(texture: RoadTexture) -> StandardMaterial3D:
	if _materials.has(texture.key):
		return _materials[texture.key]
	var made := StandardMaterial3D.new()
	made.resource_name = "road_%s" % texture.key
	made.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	made.albedo_texture = load(texture.map_path(RoadTexture.ALBEDO))
	# The texture's tint (brightness and colour shift), multiplied onto the image.
	made.albedo_color = texture.tint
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
