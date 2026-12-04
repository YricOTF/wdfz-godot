shader_type canvas_item;
render_mode unshaded;
#include "window.gdshaderinc"
uniform sampler2D still : source_color, repeat_disable, filter_linear;
uniform bool has_still=false;
uniform bool opaque=false;
uniform float brightness=1.0;
uniform vec4 still_transform=vec4(1.0,1.0,0.0,0.0);
void fragment() {
	vec3 back=vec3(0.0);
	if (has_still) { vec2 uv=SCREEN_UV*still_transform.xy+still_transform.zw; back=texture(still,vec2(fract(uv.x),clamp(uv.y,0.0,1.0))).rgb; }
	COLOR=window_color(UV,back,brightness,has_still,opaque,TIME)*COLOR;
}
