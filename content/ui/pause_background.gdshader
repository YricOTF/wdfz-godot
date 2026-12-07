shader_type canvas_item;
render_mode unshaded;

uniform sampler2D scene : hint_screen_texture, filter_linear_mipmap, repeat_disable;

void fragment() {
	vec3 blurred = textureLod(scene, SCREEN_UV, 3.25).rgb;
	float gray = dot(blurred, vec3(0.2126, 0.7152, 0.0722));
	float edge = smoothstep(0.22, 0.68, length((SCREEN_UV - vec2(0.5)) * vec2(1.0, 0.86)));
	vec3 shadow = mix(blurred * 0.53 + gray * 0.20, vec3(0.083, 0.029, 0.035), edge * 0.88);
	COLOR = vec4(shadow, 1.0);
}
