shader_type canvas_item;
render_mode unshaded;

uniform bool crossing = false;
uniform float level = -0.15;
uniform float flow_time = 0.0;
uniform float aspect = 1.7778;

float grain(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float soft_min(float a, float b, float radius) {
	float h = clamp(0.5 + 0.5 * (b - a) / radius, 0.0, 1.0);
	return mix(b, a, h) - radius * h * (1.0 - h);
}

float oil_drop(float edge, vec2 uv, float x, float reach, float width, float seed) {
	vec2 p = vec2((uv.x - x) * aspect, uv.y - level);
	// Outside this width the drop cannot change the front or its highlight.
	if (abs(p.x) > width * 3.4 + 0.02) {
		return edge;
	}
	// The ligament stretches slowly, pinches, then recoils. Match the ends of
	// each cycle so restarting a drip never pops the entire front.
	float phase = fract(flow_time * (0.23 + 0.036 * seed) + seed * 0.43);
	float pull = smoothstep(0.03, 0.64, phase) * (1.0 - smoothstep(0.64, 0.97, phase));
	float pinch = smoothstep(0.45, 0.65, phase) * (1.0 - smoothstep(0.65, 0.80, phase));
	float drift = width * (0.38 * sin(flow_time * 0.66 + seed) + 0.28);
	vec2 tip = vec2(drift, reach * (0.4 + 0.60 * pull));
	vec2 start = vec2(0.0, -0.05);
	vec2 axis = tip - start;
	float t = clamp(dot(p - start, axis) / dot(axis, axis), 0.0, 1.0);
	float taper = mix(1.85, 0.41, smoothstep(0.24, 0.91, t));
	taper *= 1.0 - 0.95 * pinch * smoothstep(0.55, 0.88, t);
	float neck = length(p - start - t * axis) - taper * width;
	float bulb = length((p - tip) * vec2(1.0, 0.86)) - width * (0.70 - pinch * 0.43);
	float liquid = soft_min(neck, bulb, width * 0.45);
	float fall = max(phase - 0.62, 0.0);
	vec2 centre = vec2(drift, reach + 1.24 * fall * fall);
	float radius = width * 0.73 * smoothstep(0.48, 0.64, phase) * (1.0 - smoothstep(0.82, 0.99, phase));
	if (radius > 0.00001) {
		float drop = length((p - centre) * vec2(1.0, 0.78 + fall * 0.49)) - radius;
		liquid = soft_min(liquid, drop, width * 0.23);
	}
	return soft_min(edge, liquid, width * 1.85);
}

void fragment() {
	vec2 uv = UV;
	float wave = 0.015 * sin(uv.x * 17.0 + 0.25 * sin(flow_time * 0.64))
		+ 0.008 * sin(uv.x * 47.0 + 1.7)
		+ 0.0035 * sin(uv.x * 91.0 - 0.21 * flow_time);
	float pulse = sin(uv.x * 23.0 - flow_time * 0.6) * sin(uv.x * 9.0 + flow_time * 0.83);
	float edge = uv.y - level - wave - 0.023 * pulse;
	if (edge > -0.055 && edge < 0.40) {
		edge = oil_drop(edge, uv, 0.082, 0.087, 0.012, 0.7);
		edge = oil_drop(edge, uv, 0.235, 0.133, 0.016, 2.8);
		edge = oil_drop(edge, uv, 0.436, 0.071, 0.010, 1.6);
		edge = oil_drop(edge, uv, 0.565, 0.151, 0.017, 4.0);
		edge = oil_drop(edge, uv, 0.749, 0.110, 0.013, 2.1);
		edge = oil_drop(edge, uv, 0.923, 0.070, 0.011, 5.3);
	}
	float aa = max(SCREEN_PIXEL_SIZE.y * 1.1, 0.00075);
	float covered = 1.0 - smoothstep(-aa, aa, edge);

	vec2 wall_shift = (uv - vec2(0.54, 0.58)) * vec2(1.05, 0.85);
	float vignette = 1.0 - smoothstep(0.0484, 0.5041, dot(wall_shift, wall_shift));
	vec3 wall = vec3(0.0);
	if (!crossing && covered < 1.0) {
		float haze = sin(uv.x * 11.0 + sin(uv.y * 12.0)) * sin(uv.y * 6.0 - uv.x * 4.0);
		float tone = 0.062 + 0.066 * vignette + 0.007 * haze;
		tone += 0.015 * (grain(floor(FRAGCOORD.xy * 0.5)) - 0.5);
		wall = tone * vec3(1.06, 0.94, 1.0);
	}

	vec3 liquid = (0.015 + 0.010 * vignette) * vec3(1.0, 0.82, 0.87);
	if (covered > 0.0 && abs(edge + 0.012) < 0.055) {
		float band = exp(-abs(edge + 0.003) * 360.0);
		float soft_band = exp(-abs(edge + 0.012) * 95.0);
		float light = 0.51 + 0.26 * sin(uv.x * 31.0 + 1.2)
			+ 0.20 * sin(uv.x * 67.0 + sin(uv.y * 16.0));
		float streak = pow(0.5 + 0.5 * sin(uv.x * 124.0 + sin(uv.y * 12.0)), 12.0);
		float glint = 0.54 + 0.46 * cos(uv.x * 21.0 - flow_time * 1.4 + 24.0 * edge);
		float highlight = (0.62 + glint * 0.55) * band * mix(0.025, 0.35, light * light) + soft_band * (0.022 + 0.12 * streak * light);
		liquid += highlight * vec3(1.0, 0.82, 0.87) + band * light * vec3(0.094, 0.017, 0.026);
	}
	COLOR *= crossing ? vec4(liquid, covered) : vec4(mix(wall, liquid, covered), 1.0);
}
