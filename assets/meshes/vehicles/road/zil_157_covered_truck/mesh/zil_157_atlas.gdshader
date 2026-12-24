shader_type spatial;
render_mode cull_disabled;

// Authored atlas: R specular, G roughness, B metallic. The glTF exporter
// preserves R in its metallic/roughness image; Godot ignores the separate
// KHR_materials_specular texture, so read the original response here.
uniform sampler2D albedo_map : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D surface_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float clearcoat_amount = 0.0;
uniform float clearcoat_roughness = 0.23;

void fragment() {
	vec3 surface = texture(surface_map, UV).rgb;
	ALBEDO = texture(albedo_map, UV).rgb;
	SPECULAR = surface.r;
	ROUGHNESS = surface.g;
	METALLIC = surface.b;
	NORMAL_MAP = texture(normal_map, UV).rgb;
	NORMAL_MAP_DEPTH = 1.0;
	CLEARCOAT = clearcoat_amount;
	CLEARCOAT_ROUGHNESS = clearcoat_roughness;
}
