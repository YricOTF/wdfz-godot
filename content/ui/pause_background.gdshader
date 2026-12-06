shader_type canvas_item;
render_mode unshaded;

uniform sampler2D scene : hint_screen_texture, filter_linear_mipmap, repeat_disable;

void fragment() {
	vec3 blurred = textureLod(scene, SCREEN_UV, 3.25).rgb;
	float gray = dot(blurred, vec3(0.2126, 0.7152, 0.0722));
	COLOR = vec4(vec3(gray), 1.0);
}
