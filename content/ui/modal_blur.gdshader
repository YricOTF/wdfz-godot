shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform bool economical = false;

void fragment() {
	// Sample the smaller mip directly. Clamp all taps to the screen at notches and edges.
	vec3 behind = textureLod(screen, SCREEN_UV, economical ? 3.25 : 2.5).rgb;
	if (!economical) {
		vec2 spread = SCREEN_PIXEL_SIZE * 3.1;
		behind *= 0.32;
		behind += 0.17 * (textureLod(screen, SCREEN_UV + spread, 2.25).rgb
			+ textureLod(screen, SCREEN_UV - spread, 2.25).rgb
			+ textureLod(screen, SCREEN_UV + vec2(spread.x, -spread.y), 2.25).rgb
			+ textureLod(screen, SCREEN_UV + vec2(-spread.x, spread.y), 2.25).rgb);
	}
	COLOR = vec4(mix(behind, COLOR.rgb, COLOR.a), 1.0);
}
