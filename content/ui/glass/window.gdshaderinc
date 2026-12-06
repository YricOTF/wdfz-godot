// All distances are in logical UI pixels. Text is drawn by ordinary Controls after this pass.
uniform vec2 pane_size = vec2(240.0, 54.0);
uniform float corner_radius = 14.0;
uniform int glass_variant = 0;
uniform vec4 wiped_rects[8];
uniform int wipe_count = 0;
uniform vec4 selected_rect=vec4(0.0);
uniform float fog_amount = 0.0;
uniform float rain_amount = 0.0;
uniform float clean = 0.0;
uniform float grain = 0.0;
uniform float pressure = 0.0;
uniform float breath = 0.0;
uniform float danger = 0.0;
uniform float dark_battery = 0.0;
uniform float hand = 0.0;
uniform float crack = 0.0;
uniform float inscription = 0.0;
uniform bool scene_veil = false;
uniform vec4 tint : source_color = vec4(0.0);
uniform bool grouped = false;
uniform sampler2D ground_glass : source_color, repeat_enable, filter_linear;
uniform sampler2D edge_light : source_color, repeat_disable, filter_linear;
uniform vec4 pill_a;
uniform vec4 pill_b;
uniform float joint = 0.0;

float rounded_pane(vec2 p, vec2 size, float r) {
	r = min(r, min(size.x, size.y)*0.5);
	vec2 d = abs(p - size*0.5) - size*0.5 + r;
	return length(max(d, vec2(0.0))) + min(max(d.x,d.y),0.0)-r;
}
float pane_distance(vec2 p) {
	if (!grouped) { return rounded_pane(p,pane_size,corner_radius); }
	float a=rounded_pane(p-pill_a.xy,pill_a.zw,100.0);
	float b=rounded_pane(p-pill_b.xy,pill_b.zw,100.0);
	float k=max(0.01,8.0*joint);
	float h=max(k-abs(a-b),0.0)/k;
	return min(a,b)-h*h*k*0.25;
}
float paper_hash(vec2 p) { return fract(sin(dot(p,vec2(21.17,78.49)))*13467.251); }
float text_mask(vec2 p) {
	float mask=1.0;
	if (selected_rect.z>0.0) { mask=smoothstep(0.0,3.0,rounded_pane(p-selected_rect.xy,selected_rect.zw,7.0)); }
	for (int i=0;i<8;i++) {
		if (i>=wipe_count) { break; }
		vec4 r=wiped_rects[i];
		mask=min(mask,smoothstep(0.0,4.0,rounded_pane(p-r.xy,r.zw,2.0)));
	}
	return mask;
}
vec4 window_color(vec2 uv, vec3 back, float bright, bool sampled, bool opaque, float time) {
	vec2 p=uv*pane_size;
	float d=pane_distance(p);
	float boundary=1.0-smoothstep(-0.8,0.4,d);
	float edge=1.0-smoothstep(0.0,1.5,-d);
	float edge_band=1.0-smoothstep(1.0,12.0,-d);
	// In a frozen or unsampled scene the conservative bright fill always protects type.
	float fill=glass_variant==2 ? 0.30+0.35*bright :
		(glass_variant==1 ? mix(0.82,0.88,bright) : mix(0.78,0.85,bright));
	fill=mix(fill,0.95,dark_battery*0.35);
	vec3 ink=scene_veil ? vec3(0.0) : vec3(0.06275,0.08627,0.10980);
	float lum=dot(back,vec3(0.2126,0.7152,0.0722));
	vec3 background=mix(vec3(lum),back,mix(glass_variant==2 ? 0.9:0.8,1.1,clean));
	vec3 body=sampled ? mix(background,ink,fill) : ink;
	float alpha=(sampled || opaque) ? 1.0 : fill;
	if (opaque) { body=ink; }
	float permitted=(fog_amount>0.0 || rain_amount>0.0 || hand>0.0 || crack>0.0) ? text_mask(p)*(1.0-clean) : (1.0-clean);
	// In a circle this band covers exactly the requested area; on an oblong pane it covers less.
	float inward=min(pane_size.x,pane_size.y)*0.5*(1.0-sqrt(max(0.0,1.0-fog_amount)));
	float wipe=sin((p.y+p.x*0.135)*0.14)*0.02;
	float fog=(1.0-smoothstep(0.0,max(0.001,inward),-d))*fog_amount;
	body+=vec3(0.19,0.21,0.20)*permitted*(fog+edge_band*0.035)*(1.0-float(opaque));
	if (!opaque && rain_amount>0.0 && glass_variant==0) {
		// 4 columns x 3 rows. Each cell holds at most one streak/drop.
		vec2 cell=uv*vec2(4.0,3.0);
		float seed=paper_hash(floor(cell));
		vec2 q=fract(cell)-vec2(mix(0.22,0.78,seed),fract(seed+time*0.045));
		vec2 pixel=q*pane_size/vec2(4.0,3.0);
		float drop=1.0-smoothstep(0.4,1.6,length(pixel*vec2(1.0,0.50)));
		body+=vec3(0.19)*drop*rain_amount*permitted;
	}
	if (!opaque && hand>0.0) {
		vec2 q=(p-vec2(pane_size.x*0.76,pane_size.y*0.22))/40.0;
		float mark=1.0-smoothstep(0.29,0.42,length((q-vec2(0.0,0.17))*vec2(1.0,0.82)));
		for (int i=0;i<5;i++) {
			float k=float(i)-2.0;
			mark=max(mark,1.0-smoothstep(0.06,0.12,length((q-vec2(k*0.15,-0.35+abs(k)*0.09))*vec2(1.0,0.55))));
		}
		body+=vec3(0.055,0.060,0.054)*mark*permitted*hand;
	}
	if (crack>0.0) {
		vec2 q=uv-vec2(0.52,0.6);
		float seam=abs(sin(atan(q.y,q.x)*6.0+sin(length(q)*25.0)*0.38));
		body=mix(body,vec3(0.40,0.36,0.32),(1.0-smoothstep(0.0,0.08,seam))*crack*permitted*0.6);
	}
	if (!opaque && clean < .99) {
		vec3 ground = texture(ground_glass, p / 238.0).rgb;
		float bloom = dot(ground, vec3(.22,.65,.13));
		body += vec3(.095,.107,.105) * bloom * (edge_band+.35*fog) * permitted;
	}
	body+=vec3(wipe)*fog*permitted;
	body+=vec3((paper_hash(floor(p))-0.5)*grain*(1.0-clean))*permitted;
	if (scene_veil) {
		float level=dot(body,vec3(0.2126,0.7152,0.0722));
		return opaque ? vec4(0.0,0.0,0.0,1.0) : vec4(vec3(level),0.74);
	}
	body=mix(body,tint.rgb,tint.a);
	vec3 rim=mix(vec3(0.80,0.87,0.87),vec3(1.0,0.90,0.72),clean);
	if (glass_variant==1) { rim=mix(rim,vec3(0.47,0.15,0.14),danger); }
	float shine=(glass_variant==2 ? 0.22 : (glass_variant==1 ? 0.18:0.12));
	shine+=(pressure*0.34+inscription*0.12);
	// P08: a polished bevel picks up the cold upper/left edge and warm lower edge separately.
	float edge_tone = texture(edge_light, vec2(.012, .20+uv.x*.60)).g;
	float bevel = (1.0-smoothstep(.5,2.8,abs(-d-2.5)))*(1.0-uv.y)*(.55+.45*uv.x);
	body=mix(body,rim,(edge*shine+bevel*(.095+.08*edge_tone)*(1.0-clean)*float(!opaque))*(1.0-dark_battery*0.6));
	if (glass_variant==1) {
		body=mix(body,rim,(1.0-smoothstep(0.4,1.6,p.y))*0.18);
		body*=1.0-(1.0-smoothstep(0.4,1.6,pane_size.y-p.y))*0.35;
	}
	body+=vec3(0.12*pressure)*(1.0-smoothstep(0.0,6.0,-d));
	return vec4(body,boundary*alpha);
}
