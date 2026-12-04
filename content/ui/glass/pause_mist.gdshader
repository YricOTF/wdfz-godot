shader_type canvas_item;
render_mode unshaded;
uniform float veil = 1.0;
uniform float wipe = 1.0;
uniform float rail_end = 0.43;
uniform bool still_fog = false;
void fragment(){
	vec2 edge=min(UV,vec2(1.0)-UV);
	float border=1.0-smoothstep(0.015,0.24,min(edge.x,edge.y));
	float swath=(1.0-smoothstep(rail_end-0.07,rail_end+0.07,UV.x))*
		(1.0-smoothstep(wipe-0.14,wipe+0.06,UV.y+0.025*sin(UV.x*18.0)));
	float streak=sin(UV.y*260.0+sin(UV.x*13.0)*2.0)*0.012;
	float density=(0.09+0.45*border)*veil*(1.0-0.84*swath);
	COLOR=vec4(vec3(0.31,0.35,0.34)+streak,density);
}
