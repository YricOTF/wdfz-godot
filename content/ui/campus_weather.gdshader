shader_type canvas_item;
render_mode unshaded, blend_mix;

uniform float frost = 0.0;
uniform float mist = 0.0;

void fragment() {
	float edge = smoothstep(0.36, 1.25, length(UV * 2.0 - 1.0));
	float opacity = clamp(edge * frost * 0.26 + mist * 0.12, 0.0, 0.8);
	COLOR = vec4(vec3(0.76, 0.83, 0.88), opacity);
}
