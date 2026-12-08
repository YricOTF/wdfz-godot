shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, depth_draw_never;

void fragment() {
	vec2 p = UV;
	float shoulder = pow(abs(2.0 * p.x - 1.0), 3.8);
	float upper = smoothstep(0.74, 1.0, p.y);
	float dash = 1.0 - smoothstep(0.0, 0.37, p.y);
	ALBEDO = mix(vec3(0.17, 0.22, 0.22), vec3(0.22, 0.26, 0.25), dash);
	ALPHA = shoulder * 0.057 + upper * 0.057 + dash * 0.020;
}
