extends SceneTree
## Run with an actual display on each backend. Examines the shader's rendered pixels.
var failures := 0
var checks := 0
var pane: GlassSurface

func _initialize() -> void:
	check_material.call_deferred()

func verify(ok: bool, message: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		push_error(message)

func pixels() -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()

func check_material() -> void:
	root.size=Vector2i(384,192)
	root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
	var sky:=ColorRect.new()
	sky.color=Color("e8eef2")
	sky.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(sky)
	var host:=Control.new()
	host.position=Vector2(32,32)
	host.size=Vector2(320,128)
	sky.add_child(host)
	pane=GlassSurface.attach(host)
	pane.manual_mask=true
	pane.set_wipes([Rect2(2,2,78,40)])
	pane.parameter(&"grain",0.0)
	pane.set_pipeline(GlassSurface.FROSTED)
	pane.parameter(&"brightness",1.0)
	var calm:=await pixels()
	pane.parameter(&"fog_amount",0.55)
	pane.parameter(&"rain_amount",1.0)
	var threat:=await pixels()
	var changed:=false
	var threshold:=2.0/255.0
	for x in range(3,76,5):
		for y in range(3,38,5):
			var a:=calm.get_pixel(x+32,y+32)
			var b:=threat.get_pixel(x+32,y+32)
			verify(maxf(absf(a.r-b.r),maxf(absf(a.g-b.g),absf(a.b-b.b)))<=threshold,"T-U3 ink area acquired fog")
	for x in range(100,295,9):
		for y in range(2,12,2):
			if threat.get_pixel(x+32,y+32).r-calm.get_pixel(x+32,y+32).r>threshold: changed=true
	verify(changed,"T-U3 fog must still be visible beyond text")
	# Reduced-flash controls hold the same optical state across the next 100 ms.
	var state:=HorrorGlassState.new()
	state.full=true
	state.reduced=true
	state.patrol(3,true)
	state.uneasy=true
	state.distortion=0
	state.shake=false
	pane.parameter(&"fog_amount",0.0)
	pane.parameter(&"rain_amount",0.0)
	var previous:=await pixels()
	for i in 6:
		state.step(1.0/60.0,true)
		pane.parameter(&"fog_amount",state.fog)
		pane.parameter(&"breath",state.breath)
		var current:=await pixels()
		var max_change:=0.0
		for x in range(32,352,8):
			for y in range(32,160,6):
				max_change=maxf(max_change,absf(previous.get_pixel(x,y).get_luminance()-current.get_pixel(x,y).get_luminance()))
		verify(max_change<=0.25,"T-U4 100 ms reduced-flash envelope")
		previous=current
	print("GLASS PIXELS ",RenderingServer.get_current_rendering_method()," · ",checks," checks · ",failures," failures")
	quit(int(failures>0))
