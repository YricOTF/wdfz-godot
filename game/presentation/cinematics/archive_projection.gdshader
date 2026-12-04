shader_type canvas_item;
render_mode unshaded;
uniform sampler2D grain : source_color, repeat_enable, filter_linear;
void fragment() {
	// Silver-grain scatter and dark gate corners, fixed in projector space.
	vec2 edge = min(UV, vec2(1.0) - UV);
	float frame = 1.0 - smoothstep(0.01, 0.21, min(edge.x,edge.y));
	vec3 film = texture(grain, UV * vec2(1.6,1.0)).rgb;
	COLOR = vec4(film * .55, .045 + .11*frame*frame);
}
