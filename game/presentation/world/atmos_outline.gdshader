shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;
// The reduced peripheral sighting leaves just the visible silhouette.
void fragment() {
	float rim = 1.0 - max(0.0, dot(normalize(NORMAL), normalize(VIEW)));
	ALBEDO = vec3(.15, .16, .17);
	ALPHA = smoothstep(.69, .90, rim) * .78;
}
