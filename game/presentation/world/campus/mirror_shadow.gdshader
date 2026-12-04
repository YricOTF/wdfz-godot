shader_type spatial;
render_mode unshaded, shadows_disabled;
uniform sampler2D darkness : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D rim_profile : source_color, repeat_disable, filter_linear;
uniform vec4 fringe : source_color = vec4(.27,.032,.044,1.);
void fragment(){
	float rim = pow(1.0-clamp(dot(normalize(NORMAL),normalize(VIEW)),0.0,1.0),4.2);
	vec3 edge = texture(rim_profile,vec2(mix(.014,.047,1.-rim),.2+.6*UV.y)).rgb;
	ALBEDO = texture(darkness,UV).rgb * .22 + mix(fringe.rgb,edge,.6) * rim*.63;
}
