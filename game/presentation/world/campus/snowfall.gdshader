shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never;
uniform sampler2D shelter : filter_linear, repeat_disable;
uniform vec2 extent;
uniform vec3 eye;
uniform float strength;
varying float fade;
varying vec2 campus;

void vertex() {
	float id = float(INSTANCE_ID) + .5;
	vec4 r = fract(sin(id*vec4(37.61,52.33,64.93,22.51))*4321.753);
	float radius = mix(5.0,15.0,r.w);
	float phase = r.x*6.28318 + TIME*(.55+r.z*.8);
	vec3 span = vec3(radius,5.5,radius);
	vec3 travel = vec3(.29*TIME + .64*sin(TIME*.44) + .24*sin(phase),
		-(.56+.82*r.x)*TIME, .11*TIME + .31*cos(phase*.73));
	vec3 p = mod(r.xyz*2.0*span + travel - eye,2.0*span)-span;
	float dist = length(p);
	campus = p.xz + eye.xz;
	fade = smoothstep(.28,1.1,dist) * (1.0-smoothstep(.72,1.,length(p.xz)/radius));
	fade *= (1.0-smoothstep(4.,5.5,abs(p.y))) * (.52+.4*r.y) * (.7+.3*strength);
	vec2 shape = VERTEX.xy * mix(.019,.068,r.z);
	shape.x *= .8 + .18 * sin(phase*2.);
	shape.y *= 1.1;
	vec3 center = mat3(VIEW_MATRIX) * p;
	POSITION = PROJECTION_MATRIX * vec4(center+vec3(shape,0.),1.);
}

void fragment() {
	float open = smoothstep(.1,.6,texture(shelter,campus/extent).r);
	float d = length(UV*2.-1.);
	ALBEDO = vec3(.85,.91,1.);
	ALPHA = fade * open * (1.0 - smoothstep(.18,1.,d));
}
