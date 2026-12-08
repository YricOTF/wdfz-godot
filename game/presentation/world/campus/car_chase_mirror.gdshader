shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

uniform sampler2D rear_view : filter_linear, repeat_disable;

void fragment() {
	vec2 p = UV - 0.5;
	vec2 corner = abs(p + vec2(0.0, 0.018 * p.x)) - vec2(0.386, 0.32);
	float edge = length(max(corner, vec2(0.0)) * vec2(1.46, 1.0)) + min(max(corner.x, corner.y), 0.0);
	if (edge > 0.133) {
		discard;
	}
	vec2 reflected = vec2(0.5 - p.x * (0.97 + dot(p, p) * 0.13), UV.y);
	vec3 road = texture(rear_view, reflected).rgb;
	if (!OUTPUT_IS_SRGB) {
		// The rear viewport writes an sRGB colour buffer. Keep a slight lift for night visibility.
		road = pow(max(road, vec3(0.0)), vec3(1.65));
	}
	float glass_edge = smoothstep(0.05, 0.48, length(p * vec2(0.9, 0.62)));
	vec3 glass = road * vec3(0.82, 0.94, 0.97) * (1.0 - glass_edge * 0.28) + vec3(0.006, 0.008, 0.009);
	vec3 trim = mix(vec3(0.008, 0.009, 0.010), vec3(0.023, 0.025, 0.024), 1.0 - UV.y);
	ALBEDO = mix(glass, trim, smoothstep(0.077, 0.098, edge));
}
