shader_type canvas_item;
render_mode unshaded;

uniform float amount = 0.0;
uniform float side = 1.0;
uniform bool edges_only = false;
uniform sampler2D static_grain : repeat_enable, filter_linear;

float band(float y, float centre, float half_width) {
	return 1.0 - smoothstep(half_width * 0.75, half_width, abs(y - centre));
}

void fragment() {
	vec2 cell = floor(UV * vec2(52.0, 126.0));
	float noise = fract(sin(dot(cell, vec2(37.4, 11.7)) + side) * 1171.3);
	float phosphor = texture(static_grain,UV*vec2(1.0,3.0)).g;
	float strip = max(band(UV.y, 0.27 + side * 0.029, 0.014), band(UV.y, 0.61, 0.027));
	strip = max(strip, band(UV.y, 0.81 - side * 0.045, 0.012));
	if (edges_only) {
		strip = (1.0 - smoothstep(0.007, 0.019, min(UV.x, 1.0 - UV.x))) * (0.25 + 0.75 * strip);
	}
	COLOR = vec4(0.0, 0.0, 0.0, amount * strip * (0.08 + 0.15 * noise + .13 * phosphor));
}
