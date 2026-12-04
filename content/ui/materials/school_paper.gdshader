shader_type canvas_item;
render_mode unshaded;
uniform vec2 sheet_size=vec2(400.0,300.0);
uniform int stock=0;
uniform bool reduced=false;
uniform sampler2D fibre : source_color, repeat_enable, filter_linear;
void fragment(){
	vec2 p=UV*sheet_size;
	float speck=fract(sin(dot(floor(p),vec2(21.17,78.49)))*13467.251)-0.5;
	vec3 paper=vec3(0.847,0.816,0.749);
	vec3 col=paper;
	if(stock==0 || stock==3) {
		float line=1.0-smoothstep(0.4,1.05,abs(mod(p.y+7.0,24.0)-12.0));
		col=mix(col,vec3(0.50,0.52,0.53),line*0.32);
		float margin=1.0-smoothstep(0.5,1.2,abs(p.x-21.0));
		col=mix(col,vec3(0.62,0.22,0.19),margin*0.46);
	} else if(stock==1) {
		vec2 d=abs(mod(p,16.0)-8.0);
		col=mix(col,vec3(0.50,0.56,0.56),(1.0-smoothstep(0.4,1.0,min(d.x,d.y)))*0.35);
	} else if(stock==2){
		col=mix(paper,vec3(0.74,0.65,0.48),0.20*UV.y);
	} else if(stock==4) {
		float grain=sin(p.y*0.42+sin(p.x*0.018)*0.9+sin(p.x*0.007+p.y*0.03));
		col=vec3(0.18,0.145,0.123)+vec3(0.012*grain);
	} else {
		float scan=sin((p.y+(reduced ? 0.0:TIME*2.0))*2.094);
		col=vec3(0.027,0.061,0.050)+vec3(0.004*scan);
	}
	vec3 stock_grain=texture(fibre,p/vec2(224.0,244.0)).rgb;
	float fleck=dot(stock_grain,vec3(.22,.66,.12));
	if(stock==5){
		col += vec3(.015,.038,.026)*fleck;
	} else {
		vec2 edges=min(p,sheet_size-p);
		float foxing=1.0-smoothstep(1.0,18.0,min(edges.x,edges.y));
		col *= .93+.085*fleck;
		col = mix(col,vec3(.48,.38,.25),foxing*.09);
	}
	COLOR=vec4(col+speck*(stock==5 ? 0.005:0.022),1.0)*COLOR;
}
