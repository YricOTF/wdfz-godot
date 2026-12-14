shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert, specular_disabled;
uniform sampler2D shelter : filter_linear, repeat_disable;
uniform vec2 extent;
uniform float settled : hint_range(0.0,1.0);
varying vec2 campus;

float hash(vec2 point) {
	vec3 p = fract(point.xyx * vec3(.1031,.11369,.13787));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

float noise_at(vec2 point) {
	vec2 p = floor(point);
	vec2 f = fract(point);
	f = f*f*(3.0-2.0*f);
	return mix(mix(hash(p), hash(p+vec2(1,0)), f.x),
			mix(hash(p+vec2(0,1)), hash(p+vec2(1)), f.x), f.y);
}

void vertex() {
	campus = VERTEX.xz;
	VERTEX.y += .018 + settled * .023;
}

void fragment() {
	float open = texture(shelter,campus/extent).r;
	if (open < .18) { discard; }
	float drift = noise_at(campus*vec2(.62,1.13)) * .46
		+ noise_at(campus*3.4) * .32 + noise_at(campus*14.) * .22;
	float frost = smoothstep(.12,.98,open) * settled;
	float cover = smoothstep(.70,.94, drift + frost * .85);
	float crystal = hash(floor(campus*115.));
	ALBEDO = mix(vec3(.46,.55,.66),vec3(.91,.94,.96),drift + .065*crystal);
	ROUGHNESS = .93;
	ALPHA = mix(.14,.95,cover) * smoothstep(.0,.3,frost);
}
