shader_type canvas_item;
render_mode unshaded;
#include "window.gdshaderinc"
uniform sampler2D backdrop : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float refraction = 1.0;
uniform float brightness = 1.0;
uniform vec2 lag_pixels = vec2(0.0);
void fragment() {
	float edge=1.0-smoothstep(0.0,12.0,-pane_distance(UV*pane_size));
	float radius=glass_variant==1 ? 28.0 : (glass_variant==2 ? 6.0:16.0);
	float bend=(glass_variant==1 ? 5.0:3.0)*edge*refraction+pressure*3.0;
	vec2 uv=SCREEN_UV+(normalize(vec2(0.501)-UV)*(bend+breath)+lag_pixels)*SCREEN_PIXEL_SIZE;
	vec3 back=textureLod(backdrop,uv,log2(radius*0.5)+edge*0.5).rgb;
	COLOR=window_color(UV,back,brightness,true,false,TIME)*COLOR;
}
