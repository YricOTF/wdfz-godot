shader_type spatial;

void fragment() {
	// Solid enamel scatters a little amber light through the tips of the chipped incisors.
	ALBEDO = vec3(.24, .182, .103);
	ROUGHNESS = .39;
	SPECULAR = .38;
	EMISSION = vec3(.061, .037, .013);
}
