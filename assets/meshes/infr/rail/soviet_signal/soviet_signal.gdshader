shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D emission_atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float emission_energy : hint_range(0.0, 10.0) = 2.8;
uniform float off_glass_scale : hint_range(0.0, 1.0) = 0.35;
instance uniform float red_level : hint_range(0.0, 1.0) = 1.0;
instance uniform float amber_level : hint_range(0.0, 1.0) = 0.0;
instance uniform float green_level : hint_range(0.0, 1.0) = 0.0;

void fragment() {
    vec3 base = texture(albedo_atlas, UV).rgb;
    vec3 lamp = texture(emission_atlas, UV).rgb;
    // Only the three optical islands contain emission. Their atlas columns are
    // amber (448 px), green (640 px), red (832 px), independent of UV V origin.
    float is_lens = step(0.001, max(lamp.r, max(lamp.g, lamp.b)));
    float red_mask = step(0.71875, UV.x);
    float amber_mask = 1.0 - step(0.53125, UV.x);
    float green_mask = 1.0 - red_mask - amber_mask;
    float level = clamp(red_mask * red_level + amber_mask * amber_level + green_mask * green_level, 0.0, 1.0);
    vec3 glass = mix(base * off_glass_scale, min(base * 1.7 + lamp * 0.1, vec3(1.0)), level);
    ALBEDO = mix(base, glass, is_lens);
    EMISSION = lamp * level * emission_energy;
    ROUGHNESS = mix(0.72, 0.28, is_lens);
    METALLIC = 0.0;
}
