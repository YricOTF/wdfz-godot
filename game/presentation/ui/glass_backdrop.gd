class_name GlassBackdrop
extends Node2D
## Owns the single shared screen copy. Menus switch to a small immutable image on entry.
signal quality_changed
const COVER := preload("res://assets/ui/menu_key_art_blur.jpg")
const PANORAMA := preload("res://assets/ui/menu_panorama_blur.jpg")
var state := HorrorGlassState.new()
var preference := 0
var quality := 2
var mobile := false
var capable := false
var effective := 0
var mode := "menu"
var overlay := false
var orbit := false
var grain := 0.03
var still: Texture2D
var _freeze_id := 0
var copies := 0
var live_count := 0
var last_ms := 0.0
var gpu_ms := 0.0
var budget_ms := 0.3
var brightness := 1.0
var _target_brightness := 1.0
var _copy: BackBufferCopy
var _surfaces: Array[GlassSurface] = []
var _shown: Array[GlassSurface] = []
var _queued := false
var _automatic := 0
var _sample_accum := 0.0
var _over_budget := 0
var _time_spent := 0
var _sample_frames := 0
var _probe_done := false
var _calibrating := false
var _calibration_view: SubViewport
var _brightness_probe: SubViewport
var _probe_age := 0.0
var _read_light := false
var _velocity := Vector2.ZERO
var _weather_key := PackedFloat32Array()
var panorama_transform := Vector4(1,1,0,0)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group(&"campus_glass_backdrop")
	capable = DisplayServer.get_name()!="headless" and RenderingServer.get_current_rendering_method() in ["forward_plus","mobile"] and RenderingServer.get_rendering_device()!=null
	mobile = OS.get_name() in ["Android","iOS"]
	budget_ms = 0.6 if mobile else 0.3
	still = COVER
	_tier()

func register(surface: GlassSurface) -> void:
	_surfaces.append(surface)
	queue_layout()

func unregister(surface: GlassSurface) -> void:
	_surfaces.erase(surface)
	_shown.erase(surface)
	if is_inside_tree(): queue_layout()

func queue_layout() -> void:
	if not _queued:
		_queued = true
		_refresh.call_deferred()

func configure(values: Dictionary) -> void:
	var next_quality := int(values.get("quality",2))
	if next_quality==5:
		next_quality = 2 if int(values.get("render_budget",2)) in [2,3,4,5] and int(values.get("lighting_detail",2))>=2 and int(values.get("model_detail",2))>=2 and int(values.get("render_scale",100))>=75 else 0
	var next_preference := int(values.get("glass",1 if mobile else 0))
	if preference!=next_preference or quality!=next_quality:
		_cancel_calibration()
		_automatic = 0
		_probe_done = false
	preference = next_preference
	quality = next_quality
	state.reduced = bool(values.get("reduce_flash",0))
	state.distortion = int(values.get("distortion",2))
	state.shake = bool(values.get("shake",1))
	grain = float(values.get("grain_strength",100))*0.0003 if bool(values.get("grain",1)) else 0.0
	orbit = bool(values.get("menu_orbit",0))
	if mode=="menu": still = PANORAMA if orbit else COVER
	_tier()
	queue_layout()

func _tier() -> void:
	var previous := effective
	effective = maxi(preference, _automatic)
	if effective==0 and (quality<2 or not capable): effective=1
	state.full = effective==0
	if previous!=effective: quality_changed.emit()

func actual_label() -> String:
	if effective==2: return "不透明（纯黑）"
	if effective==1: return "简化（仅压暗）"
	return "完整（环境痕迹）"

func set_mode(next: String) -> void:
	var changed := mode!=next
	if changed and next!="play": _cancel_calibration()
	if changed and next!="pause": _freeze_id+=1
	if changed and next=="pause":
		freeze()
		state.pause_open()
	if next=="menu": still = PANORAMA if orbit else COVER
	elif next=="play" and changed:
		still=null
	mode = next
	overlay = false
	queue_layout()

func set_overlay(open: bool) -> void:
	if overlay==open: return
	if open: _cancel_calibration()
	if open and mode=="play": freeze()
	overlay = open
	if not open and mode=="play":
		_freeze_id+=1
		still=null
	queue_layout()

func freeze() -> void:
	_freeze_id+=1
	if preference==2 or DisplayServer.get_name()=="headless" or not is_inside_tree(): return
	if not _surfaces.any(func(s: GlassSurface) -> bool: return is_instance_valid(s) and s.menu_surface and not s.is_pause_veil): return
	var generation:=_freeze_id
	var viewport:=get_viewport()
	var target:=SubViewport.new()
	var dimensions:=Vector2(get_window().size)
	target.size=Vector2i((dimensions*minf(1.0,160.0/maxf(dimensions.x,dimensions.y))).round()).max(Vector2i.ONE)
	target.disable_3d=true
	target.render_target_update_mode=SubViewport.UPDATE_ONCE
	add_child(target)
	var picture:=TextureRect.new()
	picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	picture.size=Vector2(target.size)
	picture.texture=viewport.get_texture()
	target.add_child(picture)
	# Only this thumbnail crosses the GPU/CPU boundary, including on high-DPI Android.
	await RenderingServer.frame_post_draw
	if not is_instance_valid(target): return
	if generation!=_freeze_id or (mode!="pause" and not overlay):
		target.queue_free()
		return
	var capture:=target.get_texture().get_image()
	target.queue_free()
	if capture==null or capture.is_empty(): return
	capture.resize(maxi(1,capture.get_width()/2),maxi(1,capture.get_height()/2),Image.INTERPOLATE_BILINEAR)
	still=ImageTexture.create_from_image(capture)
	_target_brightness=float(_sample_light(capture)>0.6)
	queue_layout()


func _refresh() -> void:
	_queued = false
	if not is_inside_tree(): return
	_shown.clear()
	for s in _surfaces:
		if is_instance_valid(s) and s.is_visible_in_tree(): _shown.append(s)
	_shown.sort_custom(func(a: GlassSurface,b: GlassSurface) -> bool: return a.live_priority>b.live_priority)
	live_count = 0
	var frozen_count := 0
	for s in _shown:
		var pipe := GlassSurface.FROSTED
		if effective==2: pipe = GlassSurface.SOLID
		elif mode=="play" and not overlay:
			if capable and not _calibrating and effective==0 and s.live_priority>0 and s.variant!=GlassSurface.CLEAR and live_count<3:
				pipe = GlassSurface.LIVE
				live_count += 1
		elif still!=null and s.menu_surface and not s.is_pause_veil and frozen_count<4 and s.variant!=GlassSurface.CLEAR:
			pipe = GlassSurface.FROZEN
			frozen_count += 1
		s.set_pipeline(pipe)
		if pipe==GlassSurface.FROZEN:
			s.parameter(&"still",still)
			s.parameter(&"still_transform",panorama_transform if mode=="menu" and orbit else Vector4(1,1,0,0))
		else: s.parameter(&"still",null)
		_apply(s)
	copies = int(live_count>0)
	if copies and _copy==null:
		_copy = BackBufferCopy.new()
		_copy.name = "SharedWindowCopy"
		_copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
		add_child(_copy)
	elif not copies and is_instance_valid(_copy):
		remove_child(_copy)
		_copy.free()
		_copy=null
	if copies and not _probe_done:
		_probe_done = true
		_benchmark.call_deferred()
	if copies and _brightness_probe==null: _make_light_probe()
	elif not copies and _brightness_probe!=null:
		_brightness_probe.queue_free()
		_brightness_probe=null
		_read_light=false

func _apply(s: GlassSurface) -> void:
	var effects := state.full and not state.reduced and not s.phone_system
	var no_weather := s.variant==GlassSurface.CLEAR or s.phone_system or s.host==null or s.host.modulate.a<0.5
	s.parameter(&"fog_amount",state.fog if effects and not no_weather else 0.0)
	s.parameter(&"rain_amount",float(effects and not no_weather and state.raining))
	s.parameter(&"clean",1.0 if s.phone_system else state.clean)
	s.parameter(&"grain",grain if s.variant!=GlassSurface.CLEAR and effective!=2 else 0.0)
	s.parameter(&"breath",state.breath if effects else 0.0)
	s.parameter(&"refraction",state.refraction())
	s.parameter(&"danger",float(state.locked))
	s.parameter(&"hand",float(effects and s.is_pause_veil and state.handprint))
	s.parameter(&"crack",state.crack_left/0.15 if not state.reduced else 0.0)
	s.parameter(&"brightness",brightness if s.pipeline in [GlassSurface.LIVE, GlassSurface.FROZEN] or s.variant==GlassSurface.CLEAR else 1.0)
	if s.live_priority>0: s.parameter(&"lag_pixels",_velocity*state.lag_seconds())

func environment_light(daylight: float, outdoors: bool) -> void:
	# The already-rendered daylight signal provides darkening without reading the scene on low tiers.
	if copies==0 and mode=="play" and not overlay:
		_target_brightness=1.0 if outdoors and daylight>0.6 else 0.0


func menu_pan(yaw: float, span: float, tall: float, centre: float) -> void:
	var transform:=Vector4(span,tall,yaw-span*0.5,centre-tall*0.5)
	if panorama_transform.is_equal_approx(transform): return
	panorama_transform=transform
	for surface in _shown:
		if surface.pipeline==GlassSurface.FROZEN: surface.parameter(&"still_transform",transform)


func camera_motion(turn: Vector2) -> void:
	_velocity = turn.limit_length(32.0)

func _process(delta: float) -> void:
	var start := Time.get_ticks_usec()
	var previous_brightness:=brightness
	state.step(delta,mode=="play" and not overlay)
	brightness = move_toward(brightness,_target_brightness,delta/0.4)
	_velocity = _velocity.move_toward(Vector2.ZERO,delta*200.0)
	if capable and _brightness_probe!=null and DisplayServer.get_name()!="headless":
		_probe_age += delta
		if _read_light:
			var pixels := _brightness_probe.get_texture().get_image()
			if pixels!=null and not pixels.is_empty(): _target_brightness=float(_sample_light(pixels)>0.6)
			_read_light = false
		elif _probe_age>=0.6:
			_probe_age=0.0
			_brightness_probe.render_target_update_mode=SubViewport.UPDATE_ONCE
			_read_light=true
	var current:=PackedFloat32Array([state.fog,float(state.raining),state.breath,state.clean,float(state.locked),state.crack_left,brightness,_velocity.x,_velocity.y])
	if state.full and current!=_weather_key:
		_weather_key=current
		for surface in _shown: _apply(surface)
	elif not is_equal_approx(previous_brightness,brightness):
		for surface in _shown:
			if surface.variant==GlassSurface.CLEAR: surface.parameter(&"brightness",brightness)
	_time_spent += Time.get_ticks_usec()-start
	_sample_frames += 1
	_sample_accum += delta
	if _sample_accum>=0.5:
		last_ms = float(_time_spent)/maxi(1,_sample_frames)/1000.0+gpu_ms
		if mode=="play" and not overlay and not _calibrating and effective<2 and not _shown.is_empty() and last_ms>budget_ms: _over_budget+=1
		else: _over_budget=0
		if _over_budget>=3:
			_automatic = mini(2,effective+1)
			gpu_ms=0.0
			_over_budget=0
			_tier()
			queue_layout()
		_sample_accum=0.0
		_time_spent=0
		_sample_frames=0

static func _sample_light(pixels: Image) -> float:
	var total := 0.0
	for y in 4:
		for x in 4:
			total += pixels.get_pixel(mini(pixels.get_width()-1,(x*2+1)*pixels.get_width()/8),mini(pixels.get_height()-1,(y*2+1)*pixels.get_height()/8)).get_luminance()
	return total/16.0

func _make_light_probe() -> void:
	_brightness_probe=SubViewport.new()
	_brightness_probe.size=Vector2i(4,4)
	_brightness_probe.disable_3d=true
	_brightness_probe.render_target_update_mode=SubViewport.UPDATE_DISABLED
	add_child(_brightness_probe)
	var source:=TextureRect.new()
	source.texture=get_viewport().get_texture()
	source.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	source.size=Vector2(4,4)
	_brightness_probe.add_child(source)

func _cancel_calibration() -> void:
	if not is_instance_valid(_calibration_view): return
	_calibration_view.render_target_update_mode=SubViewport.UPDATE_DISABLED
	_calibration_view.queue_free()
	_calibration_view=null
	_calibrating=false
	_probe_done=false


func _benchmark() -> void:
	# Isolate the cost of the copy and three HUD panes from the world's variable 3D time.
	if not is_inside_tree() or not capable or live_count==0 or mode!="play" or overlay or effective!=0: return
	_calibrating=true
	_refresh()
	var viewport := SubViewport.new()
	_calibration_view=viewport
	viewport.size = get_window().size.max(Vector2i(2,2))
	viewport.disable_3d=true
	viewport.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var base := ColorRect.new()
	base.size=Vector2(viewport.size)
	base.color=Color("4a5960")
	viewport.add_child(base)
	var effects := Node2D.new()
	viewport.add_child(effects)
	var copy := BackBufferCopy.new()
	copy.copy_mode=BackBufferCopy.COPY_MODE_VIEWPORT
	effects.add_child(copy)
	var scale_ui:=Vector2(viewport.size)/get_viewport().get_visible_rect().size
	for i in 3:
		var pane:=ColorRect.new()
		pane.size=Vector2(270,48)*scale_ui
		pane.position=Vector2(20+i*60,30+i*68)*scale_ui
		var mat:=ShaderMaterial.new()
		mat.shader=GlassSurface.LIVE_SHADER
		mat.set_shader_parameter(&"pane_size",pane.size)
		pane.material=mat
		effects.add_child(pane)
	RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(),true)
	var samples: Array[float]=[]
	for phase in [false,true]:
		effects.visible=phase
		# Exclude allocation, shader warming and the two buffered frames from both medians.
		var group: Array[float]=[]
		for i in 9:
			await RenderingServer.frame_post_draw
			if not is_instance_valid(viewport) or viewport!=_calibration_view or not is_inside_tree(): return
			if i>=5: group.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport.get_viewport_rid()))
		group.sort()
		samples.append(group[2])
	_calibration_view=null
	viewport.free()
	_calibrating=false
	if effective==0 and mode=="play": gpu_ms=maxf(0.0,samples[1]-samples[0])
	queue_layout()
