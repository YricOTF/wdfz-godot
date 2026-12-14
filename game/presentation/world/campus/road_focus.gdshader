shader_type canvas_item;
render_mode unshaded;
uniform sampler2D scene : hint_screen_texture, filter_linear, repeat_disable;
uniform float strength = 0.0;
uniform float distortion = 0.0;
void fragment() {
	vec2 p = SCREEN_UV - vec2(0.5);
	float edge = smoothstep(0.04, 0.44, length(p));
	vec2 uv = SCREEN_UV + p * dot(p, p) * distortion * 0.022;
	vec2 spread = SCREEN_PIXEL_SIZE * vec2(1.0, 0.4) * (0.28 + 1.25 * edge) * strength;
	vec3 color = texture(scene, uv).rgb * 0.52;
	color += texture(scene, uv - spread).rgb * 0.24;
	color += texture(scene, uv + spread).rgb * 0.24;
	float ghost = smoothstep(1.0, 3.0, strength) * edge;
	color = mix(color, texture(scene, uv + vec2(0.009, -0.002) * ghost).rgb, 0.28 * ghost);
	COLOR = vec4(color, 1.0);
}
