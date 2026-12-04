shader_type sky;

// A broad overcast lobe for outdoor metal and wet ground. The directional
// light already renders the moon/sun highlight. These colours are linear.
uniform vec3 zenith;
uniform vec3 horizon;
uniform vec3 ground;

void sky() {
	float elevation = EYEDIR.y;
	vec3 upper = mix(horizon, zenith, smoothstep(0.0, 0.86, elevation));
	COLOR = mix(ground, upper, smoothstep(-0.16, 0.04, elevation));
}
