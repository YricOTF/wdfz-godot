shader_type canvas_item;
render_mode unshaded;

uniform int corner = 0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float grain(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0)), f.x), f.y);
}

void fragment() {
	vec2 p = vec2(corner % 2 == 0 ? UV.x : 1.0 - UV.x,
		corner < 2 ? UV.y : 1.0 - UV.y);
	vec2 seed = vec2(float(corner) * 17.0, float(corner) * 29.0);
	float smear = 1.0 - length((p - vec2(0.03, 0.06)) * vec2(1.45, 1.72));
	float mottling = grain(p * 9.0 + seed) * 0.48 + grain(p * 24.0 + seed) * 0.19;
	float blot = smoothstep(0.59, 0.80, smear + mottling - 0.29);
	float satellite = smoothstep(0.62, 0.83, grain(p * 15.0 + seed)) *
		(1.0 - smoothstep(0.21, 0.61, length(p - vec2(0.19, 0.20))));
	float corner_contact = 1.0 - smoothstep(0.04, 0.23, length(p * vec2(0.95, 1.20)));
	float interior_fade = 1.0 - smoothstep(0.66, 0.99, max(p.x, p.y));
	float tone = mix(0.045, 0.135, grain(p * 12.0 + seed));
	float opacity = max(blot * 0.76, max(satellite * 0.34, corner_contact * 0.60));
	COLOR = vec4(vec3(tone * 1.27, tone * 0.46, tone * 0.48), opacity * interior_fade * COLOR.a);
}
