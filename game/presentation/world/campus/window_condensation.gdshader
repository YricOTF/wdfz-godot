shader_type spatial;
render_mode cull_disabled, depth_draw_never;

float hash(vec2 cell) { return fract(sin(dot(cell, vec2(17.123, 61.73))) * 27613.92); }
float grain(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1,0)), f.x), mix(hash(i + vec2(0,1)), hash(i + vec2(1,1)), f.x), f.y);
}
void fragment() {
	float mist = .55 * grain(UV * vec2(8,12)) + .33 * grain(UV * vec2(23, 61)) + .12 * grain(UV * 355.0);
	vec2 cell = UV * vec2(45, 71);
	vec2 seed = floor(cell);
	vec2 delta = fract(cell) - vec2(.2 + .6 * hash(seed), .2 + .6 * hash(seed + 2.7));
	float d = length(delta * vec2(1.7,.80));
	float drop = (1.0 - smoothstep(.04, .16, d)) * step(.58, hash(seed + 17.));
	float rim = smoothstep(.095, .14, d) * (1.0-smoothstep(.14,.17,d)) * step(.58,hash(seed+17.));
	float printmark = 1.0 - smoothstep(.13,.32,length((UV-vec2(.37,.31))*vec2(1.,1.7)));
	ALBEDO = mix(vec3(.20,.25,.28), vec3(.50,.59,.63), mist+rim*.48);
	NORMAL_MAP = vec3(.5+delta.x*drop,.5+delta.y*drop,1.);
	ROUGHNESS = .76 - drop*.6;
	SPECULAR = .35;
	ALPHA = clamp(.11 + .39 * mist - .11 * printmark - .14 * drop + .26 * rim, .045, .56);
}
