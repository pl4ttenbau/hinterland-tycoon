// Roads and tracks on the minimap: gives a line its width, a soft edge and, for railways, the white dashes.
//
// All roads of a map are one mesh in world metres, made once (MinimapRibbon). Moving, turning and zooming the map only
// changes the numbers below, so nothing has to be drawn anew. The mesh knows no width: both edges of a line lie on its
// middle, and vertex() pulls them apart by as many pixels as fit the zoom. That keeps thin lines visible when zoomed out.
//
// What the mesh hands in:
//   VERTEX : place on the middle of the line, world x and z in metres
//   UV.x   : metres along the line, for the dashes
//   UV.y   : which edge and which way it lies: the sign is the side, the value is 1 + the angle (radians) of the direction
//            across the line. The 1 keeps the sign readable when the angle is 0.

shader_type canvas_item;

// The view, set by MinimapLineLayer.show_view().
uniform float pixels_per_metre = 1.0;
uniform vec2 centre = vec2(0.0);
uniform float radius_pixels = 100.0;

// The look, set per layer in minimap.tscn. A line is as wide as in reality, but never thinner than least_pixels;
// border_pixels are added on both sides (the dark edges of the roads are a wider line below them).
uniform float metres_wide = 5.5;
uniform float least_pixels = 2.0;
uniform float border_pixels = 0.0;
uniform vec4 colour : source_color = vec4(1.0);
uniform bool dashed = false;
uniform vec4 dash_colour : source_color = vec4(1.0);
// Metres along the line before which nothing is drawn: the part of a route already driven (MinimapRouteLayer).
uniform float starts_at = 0.0;

varying vec2 world;
varying float side;
varying float along;

float half_width() {
	return max(metres_wide * pixels_per_metre, least_pixels) * 0.5 + border_pixels;
}

void vertex() {
	world = VERTEX;
	side = sign(UV.y);
	along = UV.x;
	float angle = abs(UV.y) - 1.0;
	// One pixel more than the line is wide, as room for the soft edge.
	VERTEX += vec2(cos(angle), sin(angle)) * side * (half_width() + 1.0) / pixels_per_metre;
}

void fragment() {
	float from_middle = abs(side) * (half_width() + 1.0);
	vec4 line = colour;
	if (dashed) {
		// A dash and a gap together are 16 m, or twice, four times … that, so they are always 10 to 20 pixels. Doubling
		// instead of stretching keeps the dashes in place while the map zooms.
		float period = 16.0 * exp2(ceil(log2(10.0 / (16.0 * pixels_per_metre))));
		float in_dash = step(fract(along / period), 0.5);
		line = mix(line, dash_colour, in_dash * (1.0 - smoothstep(half_width() - 1.5, half_width() - 0.5, from_middle)));
	}
	line.a *= 1.0 - smoothstep(half_width() - 0.5, half_width() + 0.5, from_middle);
	line.a *= step(starts_at, along);
	// The map is round.
	line.a *= 1.0 - smoothstep(radius_pixels - 1.0, radius_pixels, distance(world, centre) * pixels_per_metre);
	COLOR = line;
}
