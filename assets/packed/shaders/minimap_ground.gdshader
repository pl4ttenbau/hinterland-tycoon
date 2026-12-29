// The ground of the minimap, drawn like a printed map: green land, soft hill shading, contour lines, blue water.
//
// There is no second camera. For every pixel of the round map this works out which spot of the world it shows, looks up
// the ground's height there and decides on a colour. The heights are the ones Terrain3D has on the graphics card anyway,
// so this costs next to nothing and always fits the terrain. minimap_ground.gd (class MinimapGround) sets all uniforms.
//
// Step by step, see fragment():
//   1. pixel -> place in the world, turned so that the player looks towards the top
//   2. height there and the slope around it
//   3. hill shading: slopes facing north-west are lighter, those facing away darker. North-west is where the light comes
//      from on printed maps, no matter where the sun stands: with light from below, people see valleys as hills.
//   4. contour lines every few metres of height
//   5. water, with a darker line along the shore
//   6. the round edge

shader_type canvas_item;

// What the map shows: the place in the middle (world x, z), how many metres it is across, and where the player looks:
// radians, 0 = north, PI/2 = west (MinimapView.heading_of()).
uniform vec2 centre = vec2(0.0);
uniform float metres_across = 300.0;
uniform float heading = 0.0;
// Width of the map on the screen in pixels: keeps lines equally thin at every zoom.
uniform float pixels_across = 208.0;

// Pale enough that roads, names and icons stand out on it.
uniform vec3 land : source_color = vec3(0.64, 0.75, 0.48);
// Where there is no terrain.
uniform vec3 outside : source_color = vec3(0.42, 0.49, 0.34);
uniform vec3 contour : source_color = vec3(0.31, 0.41, 0.19);
uniform vec3 water : source_color = vec3(0.56, 0.73, 0.77);
uniform vec3 shore : source_color = vec3(0.20, 0.38, 0.46);
// Metres of height between two contour lines.
uniform float contour_step = 5.0;
// How much stronger than in reality slopes are shaded: seen from above, most of our hills are nearly flat.
uniform float relief = 2.5;

// Terrain3D's maps, bound like in grass_particles.gdshader: one layer per region, and which region lies where.
uniform float _vertex_spacing = 1.0;
uniform float _region_size = 256.0;
uniform int _region_map[1024];
uniform highp sampler2DArray _height_maps : filter_nearest, repeat_disable;

// WaterPlanes.bind()
uniform int water_count = 0;
uniform mat4 water_inverse[32];
uniform vec4 water_limits[32];

// Where the height at this grid point is stored: pixel in the region, and the region's layer (-1: no terrain there).
ivec3 terrain_index(vec2 grid) {
	ivec2 region = ivec2(floor(grid / _region_size)) + ivec2(16);
	if (any(lessThan(region, ivec2(0))) || any(greaterThanEqual(region, ivec2(32)))) {
		return ivec3(0, 0, -1);
	}
	return ivec3(ivec2(mod(grid, _region_size)), _region_map[region.y * 32 + region.x] - 1);
}

float height_at_point(vec2 grid, inout bool known) {
	ivec3 index = terrain_index(grid);
	if (index.z < 0) {
		known = false;
		return 0.0;
	}
	float height = texelFetch(_height_maps, index, 0).r;
	// Holes in the terrain have no number as their height.
	if (isnan(height)) {
		known = false;
		return 0.0;
	}
	return height;
}

// Height in metres at a place in the world, evenly blended between the four grid points around it. `known` becomes false
// where there is no terrain.
float height_at(vec2 world, inout bool known) {
	vec2 grid = world / _vertex_spacing;
	vec2 corner = floor(grid);
	vec2 part = grid - corner;
	float a = height_at_point(corner, known);
	float b = height_at_point(corner + vec2(1.0, 0.0), known);
	float c = height_at_point(corner + vec2(0.0, 1.0), known);
	float d = height_at_point(corner + vec2(1.0, 1.0), known);
	return mix(mix(a, b, part.x), mix(c, d, part.x), part.y);
}

// How far below the water surface the ground is, in metres; 0 or less on dry land.
float water_depth(vec2 world, float height) {
	float depth = 0.0;
	for (int i = 0; i < water_count; i++) {
		vec3 local = (water_inverse[i] * vec4(world.x, height, world.y, 1.0)).xyz;
		if (all(lessThanEqual(abs(local.xz), water_limits[i].xy))) {
			depth = max(depth, water_limits[i].z - height);
		}
	}
	return depth;
}

void fragment() {
	// 1. From the middle of the map: x to the right, y downwards, in metres.
	vec2 offset = (UV - 0.5) * metres_across;
	vec2 ahead = vec2(-sin(heading), -cos(heading));
	vec2 right = vec2(cos(heading), -sin(heading));
	vec2 world = centre + right * offset.x - ahead * offset.y;

	// 2. The slope is measured over about one pixel, but at least one grid step.
	float metres_per_pixel = metres_across / pixels_across;
	float reach = max(metres_per_pixel, _vertex_spacing);
	bool known = true;
	float height = height_at(world, known);
	vec2 slope = vec2(
		height_at(world + vec2(reach, 0.0), known) - height_at(world - vec2(reach, 0.0), known),
		height_at(world + vec2(0.0, reach), known) - height_at(world - vec2(0.0, reach), known)) / (2.0 * reach);

	vec3 colour = outside;
	if (known) {
		// 3. The ground's normal against the light from the north-west (-x, -z) and above. Flat ground stays as it is.
		vec3 normal = normalize(vec3(-slope.x * relief, 1.0, -slope.y * relief));
		vec3 to_light = normalize(vec3(-1.0, 1.4, -1.0));
		float shade = dot(normal, to_light) / to_light.y;
		colour = land * clamp(mix(1.0, shade, 0.6), 0.55, 1.12);

		// 4. How many pixels away the next contour line is. Where the ground is flat a line would become a blot, and where
		// it is so steep that the lines would touch they would only make it brown: they fade out in both cases.
		float steepness = length(slope);
		float climb_per_pixel = max(steepness * metres_per_pixel, 0.0001);
		float level = height / contour_step;
		float to_line = abs(level - round(level)) * contour_step / climb_per_pixel;
		float line = (1.0 - smoothstep(0.4, 1.2, to_line))
			* smoothstep(0.01, 0.04, steepness)
			* (1.0 - smoothstep(0.2, 0.4, climb_per_pixel / contour_step));
		colour = mix(colour, contour, line * 0.55);

		// 5. Water covers all that. Near the shore it is less than about a pixel and a half deep, measured by the slope.
		float depth = water_depth(world, height);
		if (depth > 0.0) {
			float from_shore = depth / climb_per_pixel;
			colour = mix(shore, water, smoothstep(0.8, 2.0, from_shore));
		}
	}

	// 6. Round, with a soft edge of one pixel, and a little darker towards the rim, as if the map lay deeper than that.
	float from_middle = length(UV - 0.5) * 2.0;
	colour *= 1.0 - 0.3 * smoothstep(0.86, 1.0, from_middle);
	float pixel = 2.0 / pixels_across;
	COLOR = vec4(colour, 1.0 - smoothstep(1.0 - pixel, 1.0, from_middle));
}
