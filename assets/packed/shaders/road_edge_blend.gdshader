// Road surface with a ragged edge.
//
// What it does, in one sentence: in the middle of the road it shows the road's own texture (asphalt,
// cobbles, mud), and over the last few decimetres towards each edge it fades into a second texture
// (the "edge": roadside dirt, or for now the shoulder), along a broken, irregular line instead of a
// straight one. That makes a road look worn in at its edges instead of cut out with scissors.
//
// The full explanation with pictures is in doc/road-profiles.md, section "Edge blend shader".
// RoadMeshBuilder.roadway_material() sets every parameter below; the project setting
// hinterland/roads/edge_blend switches this shader off (roads then use a plain StandardMaterial3D).
//
// What the mesh hands in (RoadMeshBuilder.build()):
//   UV  : the road texture's coordinate, exactly as a StandardMaterial3D would use it.
//         x across the road, y along it.
//   UV2 : how far this point is from the road's two edges, in metres:
//         x = distance from the left edge, y = distance from the right edge.
//         Both change evenly across the road, so the GPU can interpolate them exactly between the
//         mesh's two edge points. Junction patches have no edges and put 1000 m here: no blend.

shader_type spatial;

// The same lighting model as a default StandardMaterial3D, so a road looks the same with the blend
// switched off, apart from the edges.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// --- The road's own texture ------------------------------------------------------------------
// Four maps, like a StandardMaterial3D: colour, surface bumps (normal map), shininess (roughness)
// and ambient occlusion (darkening in cracks). The hints tell Godot how to read each image:
// source_color = colours stored for the eye (sRGB), hint_normal = a normal map, and the
// hint_default_* values are what the shader sees if a map is missing (white = "no effect").
uniform sampler2D road_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D road_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D road_roughness : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D road_ao : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
// How many metres one whole UV unit covers on the road, across (x) and along (y). Turns UV back
// into metres, so the edge texture and the noise can be laid out at their own real-world size.
uniform vec2 road_metres = vec2(1.0);
// A colour the road image is multiplied with (RoadTexture.tint): grey below white makes it darker,
// a colour shifts it. source_color treats it like a StandardMaterial3D's albedo colour, so a road
// looks the same with the blend switched off.
uniform vec4 road_tint : source_color = vec4(1.0);

// --- The edge texture -------------------------------------------------------------------------
// The same four maps for what the road fades into at its edges.
uniform sampler2D edge_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D edge_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D edge_roughness : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D edge_ao : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
// How many metres one copy of the edge texture covers (across, along).
uniform vec2 edge_metres = vec2(1.0);
// The edge image's tint, like road_tint.
uniform vec4 edge_tint : source_color = vec4(1.0);

// --- The ragged line --------------------------------------------------------------------------
// A cloudy greyscale noise image (made in code from FastNoiseLite, seamless so it repeats without a
// visible border). Its grey value decides, point by point, how far in the edge eats into the road.
uniform sampler2D blend_noise : hint_default_black, filter_linear_mipmap, repeat_enable;
// How many metres one copy of the noise covers. Larger = bigger, calmer blobs.
uniform float noise_metres = 4.0;
// How far in from each edge the blend can reach, in metres. 0 switches it off for this road.
uniform float blend_width : hint_range(0.0, 2.0) = 0.35;
// How soft the border between road and edge is: 0 = a hard cut along the ragged line, higher =
// a softer fade. In units of the 0..1 ramp below, not metres.
uniform float blend_softness : hint_range(0.0, 0.5) = 0.08;
// How ragged the line is: 0 = a straight, even fade; 1 = the noise decides everything.
uniform float noise_strength : hint_range(0.0, 1.0) = 0.8;

void fragment() {
	// This point's position on the road in metres: x across, y along. Measured from the road
	// texture's own origin, so the edge texture and noise move with the road texture and never
	// swim when the camera moves.
	vec2 metres = UV * road_metres;

	// Step 1: how close is this point to an edge? The nearer of the two edges counts.
	float edge_distance = min(UV2.x, UV2.y);

	// Step 2: turn that into a ramp from 1 (right at the edge) down to 0 (blend_width metres in,
	// and everywhere further inside). max() avoids dividing by zero when the blend is off.
	float ramp = 1.0 - clamp(edge_distance / max(blend_width, 0.001), 0.0, 1.0);

	// Step 3: read the noise here (0..1). Each point gets its own threshold: where the noise is
	// dark, the edge texture wins already at a small ramp value (it reaches far into the road);
	// where it is bright, only right at the edge. mix() leans the threshold from an even 0.5
	// (no raggedness) towards the noise by noise_strength.
	float noise = texture(blend_noise, metres / noise_metres).r;
	float threshold = mix(0.5, noise, noise_strength);

	// Step 4: how much edge texture to show here, 0 = only road, 1 = only edge. smoothstep() makes
	// a soft step from 0 to 1 as the ramp passes the threshold, blend_softness wide on each side.
	// Right at the edge the ramp is 1, above every threshold: pure edge. Far inside it is 0, below
	// every threshold: pure road. In between the noise draws the ragged border.
	float edge = smoothstep(threshold - blend_softness, threshold + blend_softness, ramp);

	// Step 5: read both textures. The road uses its own UV, unchanged; the edge texture is laid
	// out in metres at its own size.
	vec2 edge_uv = metres / edge_metres;
	// Each multiplied with its tint, so both can be matched to the terrain separately.
	vec3 road_colour = texture(road_albedo, UV).rgb * road_tint.rgb;
	vec3 edge_colour = texture(edge_albedo, edge_uv).rgb * edge_tint.rgb;

	// Step 6: mix every map by the same amount, so colour, bumps, shine and shading all change
	// together and the edge looks like a different material, not just a different colour.
	ALBEDO = mix(road_colour, edge_colour, edge);
	ROUGHNESS = mix(texture(road_roughness, UV).r, texture(edge_roughness, edge_uv).r, edge);
	AO = mix(texture(road_ao, UV).r, texture(edge_ao, edge_uv).r, edge);
	// Normal maps are stored as colours (0..1 for -1..+1); mixing the stored values and letting
	// Godot decode the result is close enough for a blend this narrow.
	NORMAL_MAP = mix(texture(road_normal, UV).rgb, texture(edge_normal, edge_uv).rgb, edge);
}
