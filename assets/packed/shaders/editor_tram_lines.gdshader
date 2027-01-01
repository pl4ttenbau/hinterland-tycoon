// The editor's preview of a tram track: one path, drawn as two thin lines, one on the middle of each of its two tracks.
//
// A tram track lies on a road, so its path is simply the road's own curve. Drawn like any other editor line it would hide
// the road's line. So vertex() pulls the line apart into a wide flat band, and fragment() cuts out the middle of it. What
// is left are its two edges: two lines that follow every bend, without a second path anywhere.
//
// What the mesh hands in (LineGen3D.draw_from_points_strip(), the same for every LinePath3D):
//   VERTEX : place on the middle of the path; every place comes twice, once for each edge of the band
//   NORMAL : not a normal, but the direction in which the path runs there
//   UV.y   : which edge: 0 or 1
//
// Set as_two_lines to false to see the whole band.

shader_type spatial;
// Visible from below too, and always in its own colour, whatever the time of day.
render_mode cull_disabled, unshaded;

uniform bool as_two_lines = true;
// From the middle of the road to the middle of each track, in metres. The same as EditorTramTracksStore.TRACK_OFFSET.
uniform float track_offset = 1.2;
uniform float line_width = 0.25;
uniform vec4 color : source_color = vec4(1.0);

// Metres from the middle of the path, negative on one side.
varying float across;

void vertex() {
	// 1. The outer edge of the band is the outer edge of the two lines.
	float half_band = track_offset + line_width * 0.5;
	across = (UV.y * 2.0 - 1.0) * half_band;
	// 2. Sideways, but flat: where the road climbs, both lines stay at the same height, like the real rails.
	//    Straight up there would be no sideways; the tiny number only avoids dividing by zero.
	vec3 sideways = cross(NORMAL, vec3(0.0, 1.0, 0.0));
	VERTEX += sideways / max(length(sideways), 0.0001) * across;
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	// 3. Everything further inside than the inner edge of the lines is cut out.
	if (as_two_lines && abs(across) < track_offset - line_width * 0.5) {
		discard;
	}
	ALBEDO = color.rgb;
}
