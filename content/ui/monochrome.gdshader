shader_type canvas_item;
render_mode unshaded;

uniform bool keep_emergency_red = false;

void fragment() {
	float luminance = dot(COLOR.rgb, vec3(0.2126, 0.7152, 0.0722));
	float spill = 0.0;
	if (keep_emergency_red) {
		spill = smoothstep(0.05, 0.25, COLOR.r - max(COLOR.g, COLOR.b)) * smoothstep(0.1, 0.32, COLOR.r);
	}
	COLOR.rgb = mix(vec3(luminance), COLOR.rgb, spill * 0.87);
}
