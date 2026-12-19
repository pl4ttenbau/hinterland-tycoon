// Terrain3D GPU placement, adapted from its particle_example (Cory Petkovsek,
// Roope Palmroos and contributors). Work runs at tile creation, not per blade/frame.
shader_type particles;
render_mode disable_velocity, disable_force;

uniform uint instance_rows = 16u;
uniform float instance_spacing = 1.0;
uniform float density = 0.75;
// Clumping: 0 = even spread as before, 1 = almost no grass between clumps.
uniform float clump_strength = 0.0;
// Rough clump diameter in metres; a second, finer noise octave breaks the edges.
uniform float clump_size = 3.5;
// Set by terrain_grass.gd only when the shared Terrain3D albedo array is valid.
uniform bool ground_tint_enabled = false;
uniform float ground_tint_strength = 0.6;
uniform float ground_tint_saturation = 0.8;
uniform float ground_tint_mip = 6.0;
uniform int ground_texture_count = 0;
uniform float ground_uv_scales[32];
uniform vec4 ground_texture_colors[32];
uniform highp sampler2DArray ground_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform uint grass_texture_mask = 1u;
uniform bool grass_area_mask_enabled = false;
uniform bool grass_area_includes_terrain = false;
uniform sampler2D grass_area_mask : hint_default_white, filter_linear, repeat_disable;
uniform vec2 grass_area_origin = vec2(0.0);
uniform vec2 grass_area_size = vec2(1.0);
uniform bool rail_clearance_enabled = false;
uniform sampler2D rail_clearance_mask : hint_default_white, filter_linear, repeat_disable;
uniform float minimum_normal_y = 0.85;
uniform float _vertex_spacing = 1.0;
uniform float _region_size = 256.0;
uniform int _region_map[1024];
uniform highp sampler2DArray _height_maps : repeat_disable;
uniform highp sampler2DArray _control_maps : repeat_disable;
uniform highp sampler2DArray _color_maps : repeat_disable;
uniform int water_count = 0;
uniform mat4 water_inverse[32];
uniform vec4 water_limits[32];

// Bounds must be checked before the array read (outside Terrain3D's 32x32 map).
ivec3 terrain_index(vec2 grid) {
	ivec2 region = ivec2(floor(grid / _region_size)) + ivec2(16);
	if (any(lessThan(region, ivec2(0))) || any(greaterThanEqual(region, ivec2(32)))) {
		return ivec3(0, 0, -1);
	}
	return ivec3(ivec2(mod(grid, _region_size)), _region_map[region.y * 32 + region.x] - 1);
}

float random(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

// Smooth value noise in [0, 1]: random values at integer corners, blended with a
// smoothstep curve so neighbouring roots get similar values (patches, not speckle).
float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(random(i), random(i + vec2(1, 0)), u.x),
		mix(random(i + vec2(0, 1)), random(i + vec2(1, 1)), u.x), u.y);
}

// How "inside a clump" a world position is, 0..1. The coarse octave sets where
// clumps are; the fine one keeps their outline ragged instead of round blobs.
// World coordinates keep the pattern fixed when tiles are recycled.
float clump_field(vec2 xz) {
	vec2 p = xz / max(clump_size, 0.5);
	float n = value_noise(p + 31.7) * 0.7 + value_noise(p * 2.7 - 17.3) * 0.3;
	// Contrast: push the middle values apart so there are clear clumps and gaps.
	return smoothstep(0.35, 0.7, n);
}

float grass_weight(uint control) {
	uint base = (control >> 27u) & 31u;
	uint over = (control >> 22u) & 31u;
	float blend = float((control >> 14u) & 255u) / 255.0;
	return mix(float((grass_texture_mask >> base) & 1u), float((grass_texture_mask >> over) & 1u), blend);
}

vec3 ground_layer_color(uint id, vec2 xz) {
	// This is Terrain3D's lightweight shader UV scale, without its detail shading.
	vec2 uv = xz * ground_uv_scales[id] * 0.5 + vec2(0.5);
	return textureLod(ground_albedo, vec3(uv, float(id)), ground_tint_mip).rgb
		* ground_texture_colors[id].rgb;
}

vec3 ground_color_tint(uint control, vec2 xz) {
	uint base = (control >> 27u) & 31u;
	uint overlay = (control >> 22u) & 31u;
	float blend = float((control >> 14u) & 255u) / 255.0;
	if ((blend < 1.0 && base >= uint(ground_texture_count))
		|| (blend > 0.0 && overlay >= uint(ground_texture_count))) {
		return vec3(1.0);
	}
	// One read for a single layer, two for a painted base/overlay blend.
	vec3 ground;
	if (blend >= 1.0) {
		ground = ground_layer_color(overlay, xz);
	} else {
		ground = ground_layer_color(base, xz);
		if (blend > 0.0 && overlay != base) {
			ground = mix(ground, ground_layer_color(overlay, xz), blend);
		}
	}
	const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);
	float luminance = dot(ground, LUMA);
	if (luminance < 0.001) {
		return vec3(1.0);
	}
	// Transfer a muted colour bias, not the ground's absolute brightness.
	vec3 chroma = mix(vec3(1.0), ground / luminance, ground_tint_saturation);
	chroma = clamp(chroma, vec3(0.35), vec3(2.0));
	chroma /= dot(chroma, LUMA);
	return mix(vec3(1.0), chroma, ground_tint_strength);
}

bool place(uint index, vec3 emitter, inout mat4 transform, inout vec4 color, inout vec4 custom) {
	vec2 cell = vec2(float(index % instance_rows), float(index / instance_rows));
	vec2 anchor = emitter.xz + (cell + 0.5) * instance_spacing;
	vec3 r = vec3(random(anchor), random(anchor + 7.13), random(anchor - 3.71));
	vec2 xz = anchor + (r.xz - 0.5) * instance_spacing * 0.8;
	vec2 grid = xz / _vertex_spacing;
	vec2 base_grid = floor(grid);
	vec2 f = fract(grid);
	ivec3 a = terrain_index(base_grid);
	ivec3 b = terrain_index(base_grid + vec2(1, 0));
	ivec3 c = terrain_index(base_grid + vec2(0, 1));
	ivec3 d = terrain_index(base_grid + vec2(1, 1));
	transform = mat4(1.0);
	// Inside a clump the full density survives; between clumps only
	// (1 - clump_strength) of it. With clump_strength 0 this is the old even spread.
	float clump = clump_field(xz);
	float keep = density * mix(1.0, clump, clump_strength);
	// Rejected particles are inactive: no NaNs or remote coordinates in culling bounds.
	if (min(min(a.z, b.z), min(c.z, d.z)) < 0 || r.y > keep) {
		return false;
	}
	vec4 h = vec4(texelFetch(_height_maps, a, 0).r, texelFetch(_height_maps, b, 0).r,
		texelFetch(_height_maps, c, 0).r, texelFetch(_height_maps, d, 0).r);
	vec4 w = vec4((1.0-f.x)*(1.0-f.y), f.x*(1.0-f.y), (1.0-f.x)*f.y, f.x*f.y);
	float height = dot(h, w);
	vec3 normal = normalize(vec3(mix(h.x-h.y, h.z-h.w, f.y), _vertex_spacing,
		mix(h.x-h.z, h.y-h.w, f.x)));
	uvec4 control = floatBitsToUint(vec4(texelFetch(_control_maps, a, 0).r,
		texelFetch(_control_maps, b, 0).r, texelFetch(_control_maps, c, 0).r, texelFetch(_control_maps, d, 0).r));
	// Blend terrain eligibility at the root instead of clipping whole terrain cells.
	// Current maps disable auto shading, so its control flag is ignored.
	vec4 coverage = vec4(grass_weight(control.x), grass_weight(control.y),
		grass_weight(control.z), grass_weight(control.w));
	if (any(notEqual(control & uvec4(4u), uvec4(0u))) || normal.y < minimum_normal_y) {
		return false;
	}
	float allowance = grass_area_mask_enabled && grass_area_includes_terrain ? 1.0 : smoothstep(0.25, 0.9, dot(coverage, w));
	if (grass_area_mask_enabled) {
		vec2 uv = (xz - grass_area_origin) / grass_area_size;
		if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
			return false;
		}
		allowance *= textureLod(grass_area_mask, uv, 0.0).r;
	}
	if (rail_clearance_enabled) {
		vec2 tile_uv = (xz - emitter.xz) / (float(instance_rows) * instance_spacing);
		allowance *= textureLod(rail_clearance_mask, tile_uv, 0.0).r;
	}
	// Fixed independent randomness turns gray coverage into stable density, not
	// translucent cards or rectangular blocks. A zero allowance always rejects.
	if (allowance <= 0.0 || random(anchor + vec2(19.37, 41.91)) >= allowance) {
		return false;
	}
	vec3 pos = vec3(xz.x, height, xz.y);
	for (int i = 0; i < water_count; i++) {
		vec3 local = (water_inverse[i] * vec4(pos, 1.0)).xyz;
		if (pos.y < water_limits[i].z && all(lessThanEqual(abs(local.xz), water_limits[i].xy))) {
			return false;
		}
	}
	// Stay mostly upright, with some slope alignment and a small buried root.
	vec3 up = normalize(mix(vec3(0, 1, 0), normal, 0.3));
	vec3 right = normalize(cross(up, vec3(0, 0, 1)));
	vec3 forward = cross(right, up);
	float angle = r.x * TAU;
	// Grass in the middle of a clump grows taller, so clumps also read as tufts
	// in silhouette, not only as denser spots.
	float size = mix(0.45, 0.7, r.z) * mix(1.0, 1.35, clump * clump_strength);
	transform[0].xyz = (right * cos(angle) + forward * sin(angle)) * size;
	transform[1].xyz = up * size;
	transform[2].xyz = (forward * cos(angle) - right * sin(angle)) * size;
	transform[3].xyz = pos - vec3(0, 0.035, 0);
	color = texelFetch(_color_maps, a, 0);
	if (ground_tint_enabled) {
		// COLOR already reaches the draw shader. Sample only after placement survives.
		color.rgb *= ground_color_tint(control.x, xz);
	}
	custom = vec4(r, size);
	return true;
}

void start() {
	ACTIVE = place(INDEX, EMISSION_TRANSFORM[3].xyz, TRANSFORM, COLOR, CUSTOM);
}

void process() {
	// Placement stays fixed between tile recycling; wind/fade run in the draw shader.
}
