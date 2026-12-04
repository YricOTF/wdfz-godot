shader_type spatial;
render_mode diffuse_burley;
uniform sampler2D silver : source_color, repeat_disable, filter_linear_mipmap;
uniform sampler2D patina : source_color, repeat_disable, filter_linear_mipmap;
void fragment(){
	vec2 dist = min(UV,vec2(1.)-UV);
	float worn = 1.-smoothstep(.007,.103,min(dist.x,dist.y));
	vec3 age=texture(silver,UV).rgb;
	vec3 film=texture(patina,UV*1.05).rgb;
	float pane=1.-smoothstep(.025,.18,abs(UV.x-.65+.09*UV.y+VIEW.x*.06));
	vec3 centre=vec3(.185,.235,.218)+vec3(.078,.084,.077)*pane;
	vec3 glaze=mix(centre,age,worn*.86);
	ALBEDO=mix(glaze,film,.08*worn);
	EMISSION=centre*(.34-.20*worn);
	METALLIC=.43-.15*worn;
	ROUGHNESS=.16+.38*worn;
	SPECULAR=.7;
}
