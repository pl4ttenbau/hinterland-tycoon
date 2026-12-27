shader_type spatial;
render_mode cull_disabled;

uniform sampler2D albedo_map : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D specular_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap, repeat_enable;

void fragment() {
	ALBEDO = texture(albedo_map, UV).rgb;
	ROUGHNESS = texture(roughness_map, UV).g;
	METALLIC = 0.0;
	// The source connects a coloured data texture to Blender's scalar specular
	// input. Preserve that response instead of the glTF importer's constant.
	SPECULAR = dot(texture(specular_map, UV).rgb, vec3(0.2126, 0.7152, 0.0722));
	NORMAL_MAP = texture(normal_map, UV).rgb;
	NORMAL_MAP_DEPTH = 1.0;
}
