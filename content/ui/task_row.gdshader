shader_type canvas_item;
render_mode unshaded;

void fragment() {
	float line_width = max(fwidth(UV.y), 0.001);
	float line = 1.0 - smoothstep(0.0, line_width * 1.5, UV.y);
	float lower_fade = 1.0 - smoothstep(0.42, 1.0, UV.y);
	float side_width = min(fwidth(UV.x) * 12.0 * UV.y, 0.25);
	float sides = smoothstep(0.0, max(side_width, 0.001), min(UV.x, 1.0 - UV.x));
	float gray = mix(0.19, 1.0, line);
	COLOR = vec4(vec3(gray), max(0.78 * lower_fade * sides, 0.94 * line) * COLOR.a);
}
