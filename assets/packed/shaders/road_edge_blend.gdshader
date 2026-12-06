// Road surface with a ragged edge.
//
// What it does, in one sentence: in the middle of a strip it shows the strip's own texture (asphalt,
// cobbles, concrete, grass), and over the last few decimetres towards each of its two edges it fades
// into another texture, along a broken, irregular line instead of a straight one. That makes a road
// look worn in at its edges instead of cut out with scissors.
//
// Two kinds of strip use it, each with its own material:
//   - the roadway (RoadMeshBuilder.roadway_material()): both edges fade into the same texture, the
//     road type's "edge" (roadside dirt).
//   - each shoulder top (RoadMeshBuilder.shoulder_material()): the edge next to the road fades into
//     the same roadside dirt, the outer edge into the slope's grass. So at the seam between roadway
//     and shoulder both sides show dirt, and no straight line is left there.
// The two edges are called "first" and "second" below: for the roadway the left and the right one,
// for a shoulder the inner and the outer one.
//
// The full explanation with pictures is in doc/road-profiles.md, section "Edge blend shader".
// The project setting hinterland/roads/edge_blend switches this shader off (roads then use plain
// StandardMaterial3Ds).
//
// What the mesh hands in (RoadMeshBuilder.build() and ring()):
//   UV  : the strip texture's coordinate, exactly as a StandardMaterial3D would use it.
//   UV2 : how far this point is from the strip's two edges, in metres:
//         x = distance from the first edge, y = distance from the second edge.
//         Both change evenly across the strip, so the GPU can interpolate them exactly between the
//         mesh's two edge points. Junction patches have no edges and put 1000 m here: no blend.

shader_type spatial;

// The same lighting model as a default StandardMaterial3D, so a road looks the same with the blend
// switched off, apart from the edges.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// --- Where the edge textures and the noise are laid out ---------------------------------------
// Not along the strip, but on the ground of the world, seen from above (world x and z, in metres).
// The roadway and its shoulders are separate surfaces with their own UVs; laid out on the world
// instead, the dirt and the ragged line run on across the seam between them without a jump.
// Roads never move, so nothing swims. The edge textures (dirt, grass) have no direction, so it
// doesn't matter that they don't turn with the road.
varying vec2 ground_metres;

void vertex() {
	// MODEL_MATRIX takes the point from the mesh's own coordinates into the world's.
	ground_metres = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

// --- The strip's own texture -----------------------------------------------------------------
// Called "road" for short, also on a shoulder, where it is the shoulder's texture. Four maps, like a StandardMaterial3D: colour, surface bumps (normal map), shininess (roughness)
// and ambient occlusion (darkening in cracks). The hints tell Godot how to read each image:
// source_color = colours stored for the eye (sRGB), hint_normal = a normal map, and the
// hint_default_* values are what the shader sees if a map is missing (white = "no effect").
uniform sampler2D road_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D road_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D road_roughness : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D road_ao : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
// A colour the road image is multiplied with (RoadTexture.tint): grey below white makes it darker,
// a colour shifts it. source_color treats it like a StandardMaterial3D's albedo colour, so a road
// looks the same with the blend switched off.
uniform vec4 road_tint : source_color = vec4(1.0);

// --- The first edge's texture -----------------------------------------------------------------
// The same four maps for what the strip fades into at its first edge.
uniform sampler2D edge_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D edge_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D edge_roughness : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D edge_ao : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
// How many metres one copy of the edge texture covers (across, along).
uniform vec2 edge_metres = vec2(1.0);
// The edge image's tint, like road_tint.
uniform vec4 edge_tint : source_color = vec4(1.0);
// How far in from the first edge the blend can reach, in metres. 0 switches it off there.
uniform float blend_width : hint_range(0.0, 2.0) = 0.35;

// --- The second edge's texture ----------------------------------------------------------------
// The same again for the second edge. On the roadway it is the same texture as the first edge's.
uniform sampler2D outer_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D outer_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D outer_roughness : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D outer_ao : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 outer_metres = vec2(1.0);
uniform vec4 outer_tint : source_color = vec4(1.0);
// How far in from the second edge the blend can reach, in metres.
uniform float outer_blend_width : hint_range(0.0, 2.0) = 0.35;

// --- The ragged line --------------------------------------------------------------------------
// A cloudy greyscale noise image (made in code from FastNoiseLite, seamless so it repeats without a
// visible border). Its grey value decides, point by point, how far in the edge eats into the road.
uniform sampler2D blend_noise : hint_default_black, filter_linear_mipmap, repeat_enable;
// How many metres one copy of the noise covers. Larger = bigger, calmer blobs.
uniform float noise_metres = 4.0;
// How soft the border between road and edge is: 0 = a hard cut along the ragged line, higher =
// a softer fade. In units of the 0..1 ramp below, not metres.
uniform float blend_softness : hint_range(0.0, 0.5) = 0.08;
// How ragged the line is: 0 = a straight, even fade; 1 = the noise decides everything.
uniform float noise_strength : hint_range(0.0, 1.0) = 0.8;

// How much of an edge texture to show at a point `distance` metres from that edge, 0..1, for a
// blend reaching `width` metres in; `threshold` is the point's own noise threshold (see step 2).
float edge_amount(float distance, float width, float threshold) {
	// A ramp from 1 (right at the edge) down to 0 (`width` metres in, and everywhere further inside).
	// max() avoids dividing by zero when the blend is off.
	float ramp = 1.0 - clamp(distance / max(width, 0.001), 0.0, 1.0);
	// A soft step from 0 to 1 as the ramp passes the threshold, blend_softness wide on each side.
	// Right at the edge the ramp is 1, above every threshold: pure edge. Far inside it is 0, below
	// every threshold: pure strip. In between the noise draws the ragged border.
	float amount = smoothstep(threshold - blend_softness, threshold + blend_softness, ramp);
	// A width of 0 means no blend at all, not even the thin line right at the edge.
	return width > 0.0 ? amount : 0.0;
}

void fragment() {
	// Step 1: how far is this point from each of the two edges? (metres, from the mesh)
	float first_distance = UV2.x;
	float second_distance = UV2.y;

	// Step 2: read the noise here (0..1), laid out on the ground (see ground_metres). Each point gets
	// its own threshold: where the noise is dark, the edge texture wins already at a small ramp value
	// (it reaches far in); where it is bright, only right at the edge. mix() leans the threshold from
	// an even 0.5 (no raggedness) towards the noise by noise_strength.
	float noise = texture(blend_noise, ground_metres / noise_metres).r;
	float threshold = mix(0.5, noise, noise_strength);

	// Step 3: how much of each edge texture to show here, 0 = none, 1 = only that edge texture.
	// See edge_amount() above. The two blends are a few decimetres wide and the strips wider, so
	// they don't meet; where a very narrow strip lets them, the second one is laid over the first.
	float first = edge_amount(first_distance, blend_width, threshold);
	float second = edge_amount(second_distance, outer_blend_width, threshold);

	// Step 4: read the textures. The strip uses its own UV, unchanged; the edge textures are laid out
	// on the ground at their own size in metres.
	vec2 edge_uv = ground_metres / edge_metres;
	vec2 outer_uv = ground_metres / outer_metres;
	// Each multiplied with its tint, so all can be matched to the terrain separately.
	vec3 road_colour = texture(road_albedo, UV).rgb * road_tint.rgb;
	vec3 edge_colour = texture(edge_albedo, edge_uv).rgb * edge_tint.rgb;
	vec3 outer_colour = texture(outer_albedo, outer_uv).rgb * outer_tint.rgb;

	// Step 5: mix every map by the same amounts, so colour, bumps, shine and shading all change
	// together and the edge looks like a different material, not just a different colour.
	// First the strip towards the first edge's texture, then that towards the second edge's.
	ALBEDO = mix(mix(road_colour, edge_colour, first), outer_colour, second);
	ROUGHNESS = mix(mix(texture(road_roughness, UV).r, texture(edge_roughness, edge_uv).r, first),
		texture(outer_roughness, outer_uv).r, second);
	AO = mix(mix(texture(road_ao, UV).r, texture(edge_ao, edge_uv).r, first),
		texture(outer_ao, outer_uv).r, second);
	// Normal maps are stored as colours (0..1 for -1..+1); mixing the stored values and letting
	// Godot decode the result is close enough for a blend this narrow.
	NORMAL_MAP = mix(mix(texture(road_normal, UV).rgb, texture(edge_normal, edge_uv).rgb, first),
		texture(outer_normal, outer_uv).rgb, second);
}
