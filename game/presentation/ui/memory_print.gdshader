shader_type canvas_item;

// Grain is fixed in print coordinates, including for reduced-motion users.
uniform float darkening : hint_range(0.0,1.0) = 0.45;
uniform float grain : hint_range(0.0,0.15) = 0.024;
uniform vec4 ink : source_color = vec4(0.093,0.093,0.093,1.0);

varying vec4 print_color;

void vertex() {
	print_color = COLOR;
}

void fragment() {
	vec4 memory = texture(TEXTURE,UV);
	float speck = fract(sin(dot(floor(FRAGCOORD.xy),vec2(12.9898,78.233))) * 43758.5453)-0.5;
	float luminance = dot(memory.rgb, vec3(0.2126, 0.7152, 0.0722));
	COLOR = vec4(mix(vec3(luminance),ink.rgb,darkening)+speck*grain,memory.a) * print_color;
}
