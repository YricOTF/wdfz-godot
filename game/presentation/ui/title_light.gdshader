shader_type canvas_item;
render_mode unshaded;

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float title_width = 240.0;
varying float text_x;

void vertex() {
	text_x = VERTEX.x / max(title_width, 1.0);
}

void fragment() {
	float head = mix(-0.25, 1.23, progress);
	float reveal = 1.0 - smoothstep(head - 0.12, head + 0.18, text_x);
	float light = 1.0 - smoothstep(0.0, 0.13, abs(text_x - head));
	vec2 grain_cell = floor(FRAGCOORD.xy * vec2(0.82, 0.60));
	float grain = fract(sin(dot(grain_cell, vec2(12.9898, 78.233))) * 43758.5453);
	float print_wear = smoothstep(0.76, 1.0, grain);
	COLOR.rgb = mix(COLOR.rgb, vec3(1.0, 0.74, 0.62), light * 0.66);
	COLOR.rgb *= 1.0 - print_wear * 0.23;
	COLOR.a *= mix(0.46, 1.0, reveal);
}
