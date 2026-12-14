class_name ScenePost
extends ColorRect
## One screen pass below the interface. Godot's SDR scene is decoded to linear
## light, then the original Three.js post curve is applied once. No gameplay state.

var world_normal := 0.0
var fake_normal := 0.0
var sensory_active := false
var grain := true
var quality := 1
var render_options: Dictionary = {}
var clock := 0.0
var gaze_level := 0.0
const GRADE_SHADER := preload("res://game/presentation/world/scene_post.gdshader")
const BLUR_SHADER := preload("res://game/presentation/world/scene_post_blur.gdshader")
const OVERLAY_SHADER := preload("res://game/presentation/world/scene_overlay.gdshader")
const SIGNAL_NOISE := preload("res://game/presentation/world/atmos_signal_noise.gdshader")
var _parameters: Dictionary = {}
var _mipmaps := false
var _direct_scene: bool
var _signal_grain: Texture2D
var _signal_overlay: ColorRect
var _weather_overlay: ColorRect

func _init(direct_scene: bool = OS.has_feature("android")) -> void:
	_direct_scene = direct_scene
	name = "ScenePost"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var mat := ShaderMaterial.new()
	mat.shader = OVERLAY_SHADER if direct_scene else GRADE_SHADER
	# If the overlay material is unavailable, the ordinary ColorRect is transparent.
	if direct_scene: color = Color.TRANSPARENT
	material = mat

func parameter(key: String, value: Variant) -> void:
	if _parameters.has(key) and _parameters[key] == value: return
	_parameters[key] = value
	(material as ShaderMaterial).set_shader_parameter(key,value)
	if not _direct_scene and key in ["blur", "focus", "normal"]:
		var radius := (13.0 * float(_parameters.get("blur",0.0)) + 4.5 * float(_parameters.get("focus",0.0))) * (1.0-float(_parameters.get("normal",0.0)))
		var needs_mips := radius >= .3
		if needs_mips != _mipmaps:
			_mipmaps = needs_mips
			var mat := material as ShaderMaterial
			mat.shader = BLUR_SHADER if _mipmaps else GRADE_SHADER
			for name: String in _parameters: mat.set_shader_parameter(name,_parameters[name])

func reset() -> void:
	world_normal = 0.0
	fake_normal = 0.0
	clock = 0.0
	gaze_level = 0.0
	sensory({},0.0,0.0)
	for key: String in ["normal","gaze","red","hurt","night_vision", "atmos_light", "atmos_ripple"]:
		parameter(key,0.0)
	parameter("exposure",1.0)
	parameter("san",1.0)
	signal_disturbance(0.0, 0.0, false, false)
	weather(0.0, 0.0)


func weather(frost: float, mist: float) -> void:
	var live := maxf(frost, mist) > 0.0
	if live and not is_instance_valid(_weather_overlay):
		_weather_overlay = ColorRect.new()
		_weather_overlay.name = "WeatherOverlay"
		_weather_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var shader := ShaderMaterial.new()
		shader.shader = preload("res://content/ui/campus_weather.gdshader")
		_weather_overlay.material = shader
		add_child(_weather_overlay)
		_weather_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not is_instance_valid(_weather_overlay): return
	_weather_overlay.visible = live
	if live:
		var shader := _weather_overlay.material as ShaderMaterial
		shader.set_shader_parameter("frost", frost)
		shader.set_shader_parameter("mist", mist)


func signal_disturbance(amount: float, side: float, distortion: bool, reduced: bool) -> void:
	var sample_scene := not _direct_scene and distortion and int(render_options.get("post_detail", quality)) >= 2
	if not _direct_scene:
		parameter("atmos_signal", amount if sample_scene else 0.0)
		if sample_scene and amount > 0.0:
			if _signal_grain == null: _signal_grain = ReferenceFinishes.material("M08",0).albedo_texture
			parameter("signal_grain",_signal_grain)
			parameter("signal_side", side)
			parameter("signal_reduced", reduced)
	var approx := amount > 0.0 and not sample_scene
	if approx and not is_instance_valid(_signal_overlay):
		_signal_overlay = ColorRect.new()
		_signal_overlay.name = "AtmosSignalNoise"
		_signal_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_signal_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var shader := ShaderMaterial.new()
		shader.shader = SIGNAL_NOISE
		shader.set_shader_parameter("static_grain", ReferenceFinishes.material("M08",0).albedo_texture)
		_signal_overlay.material = shader
		add_child(_signal_overlay)
	if is_instance_valid(_signal_overlay):
		_signal_overlay.visible = approx
		if approx:
			var mat := _signal_overlay.material as ShaderMaterial
			mat.set_shader_parameter("amount", amount * (.38 if reduced else 1.0))
			mat.set_shader_parameter("side", side)
			mat.set_shader_parameter("edges_only", not distortion)

func normal() -> float:
	return maxf(world_normal,fake_normal)

func step(dt: float, fake: bool, san: float) -> void:
	fake_normal += ((1.0 if fake else 0.0)-fake_normal)*minf(1.0,dt*1.6)
	parameter("normal",normal())
	parameter("san",clampf(san/100.0,0.0,1.0))

func sensory(v: Dictionary, blink: float, t: float) -> void:
	sensory_active = float(v.get("tunnel",0.0))>.01 or blink>0 or float(v.get("halo",0.0))>.01 or float(v.get("ghost_env",0.0))>.01
	for key: String in ["tunnel","blur","focus","drain","warp","halo"]:
		parameter(key,float(v.get(key,0.0)))
	parameter("breath",float(v.get("inhale",0.0)))
	parameter("pulse",float(v.get("pulse_env",0.0)))
	parameter("ghost",float(v.get("ghost_env",0.0)))
	var direction: Array = v.get("ghost_dir",[1.0,0.0])
	parameter("ghost_dir",Vector2(direction[0],direction[1]))
	parameter("blink",blink)
	clock=t
	parameter("t",clock)

func tick(dt: float) -> void:
	clock+=dt
	parameter("t",clock)
	parameter("grain",(1.0 if grain else 0.0)*float(render_options.get("grain_strength",60 if quality==4 else 100))/100.0)
	parameter("lite",int(render_options.get("post_detail",0 if quality==0 else 1))==0)
