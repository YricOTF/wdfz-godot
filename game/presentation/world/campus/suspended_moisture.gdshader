shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D moisture : source_color, repeat_disable, filter_linear_mipmap;
uniform float strength = 0.16;

void fragment() {
	vec4 trace = texture(moisture, UV);
	vec2 edges = min(UV, vec2(1.0) - UV);
	float veil = smoothstep(0.0, 0.22, edges.x) * smoothstep(0.0, 0.25, edges.y);
	ALBEDO = trace.rgb;
	ALPHA = trace.a * veil * strength;
}
