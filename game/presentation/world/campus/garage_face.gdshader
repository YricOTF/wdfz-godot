shader_type spatial;
render_mode cull_disabled;

uniform sampler2D ash : source_color, filter_linear_mipmap;
uniform sampler2D detail : hint_normal, filter_linear_mipmap;
uniform float white_phase : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	// Keep the baked fissures visible even in the unlit lanes.
	vec3 skin = texture(ash, UV).rgb;
	float luma = dot(skin, vec3(.2126, .7152, .0722));
	float grain = smoothstep(.025, .44, OUTPUT_IS_SRGB ? luma : sqrt(luma));
	float tone = mix(.04 + .11 * grain, .37 + .59 * grain, white_phase);
	float glow = mix(.012 + .055 * grain, .35 + .51 * grain, white_phase);
	ALBEDO = vec3(OUTPUT_IS_SRGB ? tone : tone * tone);
	EMISSION = vec3(OUTPUT_IS_SRGB ? glow : glow * glow);
	NORMAL_MAP = texture(detail, UV).rgb;
	ROUGHNESS = .94;
	SPECULAR = .13;
}
