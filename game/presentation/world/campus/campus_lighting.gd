class_name CampusLighting
extends Node3D
## Presentation port of the Web version's lighting (reference wd-fz.github.io@0bf508a): lighting.js
## (sunAt, skyRGB, lightState, updateLighting, roomFlicker, lampHealth, dyingTube, lampTick) and
## engine/scene.js addRoomLights with content/scene-data.js ROOM_LIGHTS. Reads the game clock only;
## never writes game state. Three.js physical light units are mapped by fixed factors (see ENERGY_*).

const SKY_NIGHT := ["#03060a", "#070c11", "#0c141a", "#111b22"]
const SKY_DAY := ["#4f5961", "#66707a", "#848c93", "#9aa0a3"]
const SKY_GOLD := ["#2a2f3c", "#4c4852", "#7d6559", "#94776a"]
const MOON_DIR := Vector3(-0.42, 0.80, 0.43)
## three.js candela (decay 2) -> Godot omni energy; ambient / directional radiance -> energy.
const ENERGY_POINT := 1.0 / 14.0
## Render layer of the first-person hands: they are lit by the ambient and their own fill light only (hands.js drew them in a separate scene).
const HAND_LAYER := 1 << 19
const WORLD_LIGHT_MASK := 0xFFFFF & ~HAND_LAYER
const ENERGY_AMBIENT := 0.9
const ENERGY_DIR := 0.8
const LAMP_POOL := 4
const RADIANCE_SHADER := preload("res://game/presentation/world/campus/campus_radiance.gdshader")
const RADIANCE_COLORS := [
	[Vector3(.008,.015,.027), Vector3(.028,.038,.046), Vector3(.003,.004,.006)],
	[Vector3(.042,.055,.08), Vector3(.12,.093,.083), Vector3(.012,.011,.012)],
	[Vector3(.18,.23,.27), Vector3(.35,.39,.42), Vector3(.038,.045,.047)],
]
const LIVE_INDEX := &"campus_live_sources"
static var _outdoor_skies: Dictionary[int, Sky] = {}

var scene_id := "out"
var room: Variant = null
var campus: Dictionary = {}
var env: Environment
var options: Dictionary = {}
var sun_light: DirectionalLight3D
var cam_light: OmniLight3D
var room_lights: Array[OmniLight3D] = []
var room_base: Array[float] = []
var room_col: Array[Color] = []
var lamps: Array = []
var lamp_pool: Array[OmniLight3D] = []
var live_mats: Dictionary = {}     # name -> Array[BaseMaterial3D]
var time := 0.0
var clock_minutes := 700.0
var reduce_flash := false
## VisualState.patrolFlick / patrolRed: the patroller's approach beat and its threat tint.
var patrol_flick := 0.0
## Lamp crackles since the last take (k, pan), heard from crackle_from (the camera).
var crackles: Array = []
## A revisit's broken lamp (index, modulo the room's lamps), −1 for none.
var dread_lamp := -1
static var shadows_on := false     # the quality setting (sun shadows from 精细 up)
## The picture quality (GameSettings 0–4) and whether the Mobile renderer runs (no SSAO / SSIL / volumetric fog).
static var quality := 2
static var mobile_renderer := false
## Local fill lights are shadowless and bounded; only the sun and held torch cast shadows.
const LOCAL_LIGHT_LIMIT := [2, 3, 4, 4, 4]
## Light contrast from 精细 up: part of the flat ambient (and the eye-level camera fill, which hides every shadow) moves
## into the lamps and the sun, so light pools, falloff and shadows read — the average brightness stays about the same.
const Q_LAMP_GAIN := [1.0, 1.0, 3.4, 3.6, 3.8]
const Q_INDOOR_AMB := [1.0, 1.0, 0.8, 0.78, 0.76]
const Q_CAM_GAIN := [1.0, 1.0, 0.75, 0.72, 0.7]
const Q_SUN_GAIN := [1.0, 1.0, 1.6, 1.7, 1.8]
const Q_OUTDOOR_AMB := [1.0, 1.0, 0.8, 0.76, 0.72]
## In the normal-coloured world (opening, false-normal) the lamps already run at full power: cap the lamp gain there
## so the ceiling above a tube does not burn out.
const NORMAL_LAMP_GAIN := 1.5
## The old lamps sit a hand's width under the ceiling; with the stronger lamps that burns a white patch into it.
## From 精细 up the light itself hangs this much lower (the tube model does not move).
const LAMP_DROP := 0.45
## Tubes, screens and signs: emission pushed past the glow threshold.
const Q_EMIT_GAIN := [1.0, 1.6, 2.2, 2.4, 2.6]
var _shadow_pick := 0.0
var brightness := 1.0              # the brightness setting (100 % = 1.0)
var world_normal := 0.0
var fake_normal := 0.0
var post_exposure := 1.0
var night_vision := false
var night_vision_strength := 0.0
var gaze := 0.0
var crowd_state: Dictionary = {}
var terms := {}  # lightState terms before physical-unit mapping and overcast
var lamp_dark: Dictionary = {}     # A2: corridor lamps whose tubes are dead (AtmosModule.dark_lamps)
var lamp_mul: Dictionary = {}      # lamp index → multiplier (the timed lamp scene)
var atmos_mods: Dictionary = {}    # A7: AtmosModule.light_mods, set each frame
var crackle_from: Node3D
var _flick_prev: Dictionary = {}
var _crackle_last := 0.0
var patrol_red := 0.0
## Anomaly effects on the light: the blackout, and the rains pressing the sky down (overcast eases 0.6 / s).
var blackout := false
var overcast_target := 0.0
var overcast := 0.0
var resident := false
var garage_depth := -1.0
var shelter := -1.0
var _lamp_pick := 0.0
var _stair_rise := 0.0
var _stair_levels := 0


func setup(id: String, room_data: Variant, model: Node, stair_rise: float, primary: bool = true) -> void:
	scene_id = id
	room = room_data
	campus = CampusData.campus()
	env = Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	# Android grades the 3D target before the transparent sensory overlay.
	env.tonemap_mode = Environment.TONE_MAPPER_ACES if OS.has_feature("android") else Environment.TONE_MAPPER_LINEAR
	# Gameplay owns the visible horizon and fog throughout the clock and weather cycle.
	env.background_mode = Environment.BG_COLOR
	sun_light = DirectionalLight3D.new()
	sun_light.light_cull_mask = WORLD_LIGHT_MASK
	sun_light.shadow_enabled = bool(options.get("sun_shadows",shadows_on))
	sun_light.name = "SunMoon"
	add_child(sun_light)
	cam_light = OmniLight3D.new()
	cam_light.light_cull_mask = WORLD_LIGHT_MASK
	cam_light.name = "CameraFill"
	cam_light.omni_range = float(campus.get("light_cfg", {}).get("camDist", 6.5))
	cam_light.omni_attenuation = 1.8
	add_child(cam_light)
	if room != null:
		_add_room_lights(stair_rise)
		var tile := float(room.get("th", CampusGeometry.TTILE)) * CampusGeometry.U2M
		var half := float(room["rows"]) * tile * 0.5
		var lamp_rows: Array = []
		for l: OmniLight3D in room_lights:
			lamp_rows.append(floori((l.position.z + half) / tile))
		lamp_dark = AtmosModule.dark_lamps(room, lamp_rows)
	else:
		lamps = CampusData.layout("out").get("lamps", [])
		for i in LAMP_POOL:
			var l := OmniLight3D.new()
			l.name = "StreetLamp%d" % i
			l.light_cull_mask = WORLD_LIGHT_MASK
			l.omni_range = float(campus.get("light_cfg", {}).get("lampDist", 15))
			l.omni_attenuation = 2.0
			l.light_color = Color(1.0, 0.86, 0.62)
			l.light_energy = 0.0
			add_child(l)
			lamp_pool.append(l)
	if model != null:
		_collect_live(model)
	set_primary(primary)
	apply_quality()


func set_primary(value: bool) -> void:
	var current := get_node_or_null("Environment")
	if value and current == null:
		var world_env := WorldEnvironment.new()
		world_env.name = "Environment"
		world_env.environment = env
		add_child(world_env)
	elif not value and current != null:
		current.free()
	sun_light.visible = value
	cam_light.visible = value


## The shared outdoor sky contributes specular only. Indoor practicals and the
## highest tier's near-field diffuse bounce follow the actual room lamps.
static func _outdoor_sky(phase: int) -> Sky:
	if not _outdoor_skies.has(phase):
		var mat := ShaderMaterial.new()
		mat.shader = RADIANCE_SHADER
		mat.set_shader_parameter("zenith", RADIANCE_COLORS[phase][0])
		mat.set_shader_parameter("horizon", RADIANCE_COLORS[phase][1])
		mat.set_shader_parameter("ground", RADIANCE_COLORS[phase][2])
		var sky := Sky.new()
		sky.radiance_size = Sky.RADIANCE_SIZE_64
		sky.process_mode = Sky.PROCESS_MODE_QUALITY
		sky.sky_material = mat
		_outdoor_skies[phase] = sky
	return _outdoor_skies[phase]


func apply_quality(camera: Camera3D = null) -> void:
	if env == null:
		return
	var q := _detail()
	var high := q >= 3 and not mobile_renderer and RenderingServer.get_current_rendering_method() == "forward_plus"
	env.ssao_enabled = high
	env.ssao_radius = .56 if q == 4 else .42
	env.ssao_intensity = 1.35
	env.ssao_power = 1.45
	env.ssao_detail = .48
	env.ssao_horizon = .085
	env.ssao_light_affect = .12
	# Short-range diffuse bounce reads in enclosed rooms; rain and the broad
	# open grounds use the sky reflection and their actual street lights.
	env.ssil_enabled = high and q == 4 and not _open_air()
	env.ssil_radius = 1.15
	env.ssil_intensity = .46
	env.ssil_sharpness = .85
	env.ssil_normal_rejection = .85
	env.glow_enabled = high and q == 4
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	# A bright point in a rain streak can occupy less than one MSAA sample.
	# Bound its HDR contribution before downsampling so it stays a wet glint.
	env.glow_hdr_threshold = 1.4
	env.glow_hdr_scale = .85
	env.glow_hdr_luminance_cap = 2.4
	env.glow_bloom = 0.0
	env.glow_strength = .65
	env.glow_intensity = .018 if _open_air() else .032
	for level in 7:
		env.set_glow_level(level, [0.0, .5, .18, .04, 0.0, 0.0, 0.0][level])
	if not high:
		env.sky = null
		env.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	env.volumetric_fog_enabled = false
	sun_light.shadow_enabled = bool(options.get("sun_shadows", shadows_on))
	sun_light.shadow_blur = 1.0
	var detail := clampi(int(options.get("sun_shadow_detail", 0 if q < 3 else 1)), 0, 1)
	var local_shadows := room != null and not _open_air() and not resident
	sun_light.directional_shadow_max_distance = (22.0 if local_shadows else 32.0) + detail * 10.0
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if local_shadows else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	if _stair_rise <= 0.0:
		for l: OmniLight3D in room_lights:
			l.position.y = float(l.get_meta("rest_y", l.position.y)) - (LAMP_DROP if q >= 2 else 0.0)
	for l: OmniLight3D in room_lights + lamp_pool:
		l.light_specular = (.60 if q == 4 else .45) if high else 0.0
		l.shadow_enabled = false
		l.distance_fade_enabled = true
		l.distance_fade_begin = 12.0
		l.distance_fade_length = 6.0
	cam_light.light_specular = 0.0
	for mats: Array in live_mats.values():
		for mat: BaseMaterial3D in mats:
			if mat.emission_enabled:
				mat.emission_energy_multiplier = float(Q_EMIT_GAIN[q]) * float(mat.get_meta(&"campus_lamp_emission", 1.0))
	_select_local_lights(camera)


func _select_local_lights(camera: Camera3D) -> void:
	var at := camera.global_position if camera != null else Vector3.ZERO
	select_local_lights(room_lights + lamp_pool, at, LOCAL_LIGHT_LIMIT[_detail()])


static func select_local_lights(lights: Array[OmniLight3D], at: Vector3, limit: int) -> void:
	# Cache distances once, reject dark/distant bulbs, and keep the nearest K.
	# Preserve input order at equal distance so neighbouring lights do not flicker.
	var nearest: Array[OmniLight3D] = []
	var distances := PackedFloat32Array()
	for lamp: OmniLight3D in lights:
		if lamp.shadow_enabled: lamp.shadow_enabled = false
		if limit <= 0 or lamp.light_energy <= .001: continue
		var distance := lamp.global_position.distance_squared_to(at)
		if distance >= 18.0 * 18.0: continue
		var pos := distances.bsearch(distance, false)
		if pos >= limit: continue
		distances.insert(pos, distance)
		nearest.insert(pos, lamp)
		if nearest.size() > limit:
			distances.remove_at(limit)
			nearest.pop_back()
	for lamp: OmniLight3D in lights:
		var show_lamp := nearest.has(lamp)
		if lamp.visible != show_lamp: lamp.visible = show_lamp


func local_light_count() -> int:
	var count := 0
	for l: OmniLight3D in room_lights + lamp_pool:
		if l.visible and l.light_energy > .001: count += 1
	return count


func shadow_lamps() -> int:
	var count := 0
	for l: OmniLight3D in room_lights + lamp_pool:
		count += 1 if l.shadow_enabled else 0
	return count


func _open_air() -> bool:
	if room == null:
		return true
	return scene_id == "teach6" or bool(room.get("flags", {}).get("gallery", false))


## Ordinary buildings share the campus sky. Underground/otherworld spaces retain their own light.
func campus_daylight() -> bool:
	return scene_id not in ["garage1", "stair_garage", "portal_tunnel", "lift_dream", "dream_top"]


static func _hex(h: String) -> Color:
	return Color.html(h)


static func smooth01(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## lighting.js sunAt: overcast day 06:00–18:36 with a short muted glow either side.
func sun_at(h: float) -> Dictionary:
	var sun: Dictionary = campus.get("sun", {"rise": 6.0, "set": 18.6})
	var rise := float(sun["rise"])
	var span := float(sun["set"]) - rise
	var e := sin(PI * (h - rise) / span)
	var day := smooth01(-0.10, 0.32, e)
	var gold := smooth01(-0.24, 0.0, e) * (1.0 - smooth01(0.06, 0.42, e)) * 0.55
	var t := clampf((h - rise) / span, 0.0, 1.0)
	var az := PI * t
	return {"e": e, "day": day, "gold": gold, "dir": Vector3(cos(az), 0.10 + maxf(0.0, e) * 1.2, 0.55 * sin(az))}


func sky_colors(h: float) -> Array[Color]:
	var s := sun_at(h)
	var out: Array[Color] = []
	for j in 4:
		var n := _hex(SKY_NIGHT[j])
		var d := _hex(SKY_DAY[j])
		var g := _hex(SKY_GOLD[j])
		var c := n.lerp(d, s["day"])
		c = c.lerp(g, float(s["gold"]) * 0.85)
		out.append(c)
	return out


## Per frame: hour of day from the game clock (tsec), stair height for stairwell lamps.
func update(dt: float, tsec: float, camera: Camera3D) -> void:
	clock_minutes=tsec
	time += dt
	overcast += (overcast_target - overcast) * minf(1.0, dt * 0.6)
	if _stair_rise > 0.0 and camera != null:
		# addRoomLights in a stairwell: the three lamps follow the storey the player is on.
		var floor_i := mini(_stair_levels - 2, int(floorf(maxf(0.0, to_local(camera.global_position).y - 1.65) / _stair_rise)))
		for l: OmniLight3D in room_lights:
			l.position.y = maxi(floor_i, 0) * _stair_rise + float(l.get_meta("base_y", l.position.y))
	var h := fposmod(tsec, 1440.0) / 60.0
	var sun := sun_at(h)
	night_vision_strength = 1.0 - smoothstep(0.0, 0.22, float(sun["day"])) if night_vision else 0.0
	var indoor := room != null and not _open_air()
	var depth := maxf(0, garage_depth)
	var shared_sky := campus_daylight() or garage_depth >= 0.0
	var day := float(sun["day"])
	day += (1.0-day)*.6*world_normal
	day += (maxf(day,.85)-day)*fake_normal
	var am: Dictionary = {} if scene_id == "portal_tunnel" or scene_id == "lift_dream" else atmos_mods
	var dusk := float(am.get("dusk", 0.0))
	var cold := float(am.get("cold", 1.0))
	var tint: Array = am.get("tint", [1.0, 1.0, 1.0])
	day = maxf(0.0, day * (1.0 - dusk))
	var amb: float
	var hemi: float
	var dirv: float
	var pt_k: float
	if shared_sky:
		# A door no longer switches to a permanently dark indoor environment. Daylight, dusk
		# and moonlight have the same base energy on both sides; local lamps remain local.
		amb = 0.018 + 0.177 * day
		hemi = 0.03 + 0.31 * day
		dirv = 0.035 + 0.345 * day
		pt_k = 0.08 + 0.56 * day if indoor else 1.0
		amb = lerpf(amb, .025, depth)
		hemi = lerpf(hemi, .015, depth)
		dirv = lerpf(dirv, .015, depth)
		pt_k = lerpf(pt_k, .8, depth)
		amb = lerpf(amb, .38, world_normal)
		hemi = lerpf(hemi, .28, world_normal)
		dirv = lerpf(dirv, .32, world_normal)
		pt_k = lerpf(pt_k, 1.0, world_normal)
	elif indoor:
		var garage := scene_id == "garage1"
		amb = 0.025 if garage else 0.048 + 0.028 * day
		hemi = 0.015 if garage else 0.022 + 0.030 * day
		dirv = 0.015 if garage else 0.02 + 0.09 * day
		pt_k = 0.8 if garage else 0.30 + 0.34 * day
		if scene_id == "portal_tunnel":
			amb = 0.14
			hemi = 0.1
			dirv = 0.08
			pt_k = 0.9
		amb = lerpf(amb,.38,world_normal)
		hemi = lerpf(hemi,.28,world_normal)
		dirv = lerpf(dirv,.32,world_normal)
		pt_k = lerpf(pt_k,1.0,world_normal)
	else:
		amb = 0.075 + 0.12 * day
		hemi = 0.10 + 0.24 * day
		dirv = 0.11 + 0.27 * day if day > 0.02 else 0.11
		pt_k = 1.0
	if scene_id == "lift_dream":
		var cfg: Dictionary = CampusData.maze_data()["cfg"]
		amb = float(cfg["amb"])
		hemi = float(cfg["hemi"])
		dirv = 0.0
		pt_k = 1.0
	var sun_col := Color(0.86, 0.88, 0.90).lerp(Color(0.92, 0.66, 0.50), sun["gold"])
	terms={"day":day,"amb":amb,"hemi":hemi,"dir":dirv,"pt":pt_k}
	var crowd_here: bool = LiftCrowdFx.here(crowd_state,scene_id) and crowd_state.get("phase") != "gone"
	if crowd_here:
		pt_k *= LiftCrowdFx.light_mul(float(crowd_state.get("age",0)),reduce_flash)
	var gaze_mul := 1.0-.88*gaze
	var dc := Color(0.55, 0.66, 0.86).lerp(sun_col, smooth01(0.0, 0.35, day))
	var hs := Color(0.16, 0.21, 0.30).lerp(Color(0.70, 0.74, 0.78), day).lerp(Color(0.86, 0.62, 0.50), float(sun["gold"]) * 0.5)
	var hg := Color(0.05, 0.05, 0.06).lerp(Color(0.34, 0.34, 0.31), day)
	var ac := Color(0.36, 0.40, 0.50).lerp(Color(0.46, 0.48, 0.50), day)
	amb *= cold * (1.0 - 0.4 * dusk)
	hemi *= cold * (1.0 - 0.4 * dusk)
	ac = Color(ac.r * float(tint[0]), ac.g * float(tint[1]), ac.b * float(tint[2]))
	dc = Color(dc.r * float(tint[0]), dc.g * float(tint[1]), dc.b * float(tint[2]))
	var dim := 0.0 if not blackout else (float(indoor) if shelter < 0.0 else shelter)
	if env.ssao_enabled:
		var outdoor_reflections := not indoor and shared_sky and depth < .25
		var sky_phase := 0 if day < .12 else (2 if day > .65 else 1)
		var reflection_sky: Sky = _outdoor_sky(sky_phase) if outdoor_reflections else null
		if env.sky != reflection_sky:
			env.sky = reflection_sky
			env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY if reflection_sky else Environment.REFLECTION_SOURCE_BG
	amb *= lerpf(1.0, 0.16, dim)
	hemi *= lerpf(1.0, 0.16, dim)
	dirv *= lerpf(1.0, 0.12, dim)
	if blackout and indoor: pt_k = 0.0
	amb *= 1.0 - 0.25 * overcast
	hemi *= 1.0 - 0.30 * overcast
	dirv *= 1.0 - 0.70 * overcast
	# Godot has no hemisphere light: fold it into the ambient term (sky and ground average).
	var ambient := ac * amb + (hs + hg) * 0.5 * hemi
	# Lift the light on geometry as well as grading the image so unlit detail stays visible.
	ambient = ambient.lerp(Color(0.22, 0.42, 0.29), night_vision_strength * 0.82)
	var strength := maxf(ambient.r, maxf(ambient.g, ambient.b))
	env.ambient_light_color = ambient / maxf(strength, 1e-4)
	var qi := _detail()
	var lamp_gain := lerpf(float(Q_LAMP_GAIN[qi]), minf(float(Q_LAMP_GAIN[qi]), NORMAL_LAMP_GAIN), maxf(world_normal, fake_normal))
	var ambient_gain: float = lerpf(Q_OUTDOOR_AMB[qi], Q_INDOOR_AMB[qi], depth) if shared_sky else (Q_INDOOR_AMB[qi] if indoor else Q_OUTDOOR_AMB[qi])
	env.ambient_light_energy = strength * ENERGY_AMBIENT * gaze_mul * ambient_gain
	sun_light.light_color = dc
	var sun_gain := lerpf(Q_SUN_GAIN[qi], 1.0, depth) if shared_sky else (1.0 if indoor else float(Q_SUN_GAIN[qi]))
	sun_light.light_energy = dirv * ENERGY_DIR * gaze_mul * sun_gain
	var d: Vector3 = sun["dir"] if day > 0.02 and (shared_sky or not indoor) else MOON_DIR
	d = d.slerp(MOON_DIR, depth)
	sun_light.look_at_from_position(d * 16.0, Vector3.ZERO, Vector3.UP if absf(d.normalized().y) < 0.99 else Vector3.FORWARD)
	var sky := sky_colors(h)
	var fnight := 1.0 - day
	var dark_fog := Color(0.032 - 0.02 * fnight, 0.040 - 0.024 * fnight, 0.042 - 0.024 * fnight)
	var normal_fog := 0.0 if blackout else world_normal
	dark_fog = dark_fog.lerp(Color(.32, .35, .36), normal_fog)
	if shared_sky or not indoor:
		env.background_color = sky[1].lerp(sky[2], 0.5).lerp(dark_fog, depth)
		var hz := sky[3] * 0.86
		var dens := 0.034 + (0.019 - 0.034) * day
		if room != null and not shared_sky:
			dens *= 1.4
		if overcast > 0.0:
			dens += 0.030 * overcast
			hz = hz * (1.0 - 0.4 * overcast) + Color(0.09, 0.10, 0.12) * 0.4 * overcast
		env.fog_light_color = Color(hz.r, hz.g, hz.b).lerp(dark_fog, depth)
		env.fog_density = lerpf(dens, lerpf(.09, .024, normal_fog), depth)
	else:
		env.fog_light_color = dark_fog
		env.background_color = dark_fog
		env.fog_density = 0.09 if scene_id == "garage1" else (0.04 if scene_id == "portal_tunnel" else 0.072 + 0.03 * fnight)
		env.fog_density = lerpf(env.fog_density,.024,normal_fog)
	env.fog_density *= float(am.get("fog", 1.0))
	if scene_id == "lift_dream":
		var fog: Dictionary = CampusData.maze_data()["cfg"]["fog"]
		env.fog_light_color = Color(float(fog["r"]), float(fog["g"]), float(fog["b"]))
		env.background_color = env.fog_light_color
		env.fog_density = float(fog["density"])
		env.fog_height = .28
		env.fog_height_density = .095
	env.adjustment_enabled = false
	env.adjustment_brightness = 1.0
	# lighting.js dayExpo: outdoors the picture is pressed down to 0.6 at noon (DAY_K).
	post_exposure = 1.0 if indoor and not shared_sky else 1.0 - .4*float(sun["day"])*(1.0-world_normal)*(1.0-depth)
	env.tonemap_exposure = brightness * post_exposure if OS.has_feature("android") else 1.0
	var sum := 0.0
	for i in room_lights.size():
		var flick := 0.94 if reduce_flash else room_flicker(i, time, day) * lamp_health(i)
		if scene_id == "lift_dream" or crowd_here:
			flick = 1.0
		# A revisit's broken lamp (fx/dread-fx.js lampMul): a glimmer, now and then a twitch.
		if dread_lamp >= 0 and i == dread_lamp % room_lights.size():
			flick *= 0.85 if not reduce_flash and (sin(time * 7.3 + 1.1) > 0.985 or sin(time * 2.9) > 0.996) else 0.06
		if lamp_dark.has(i):
			flick *= 0.35   # A2: a dead stretch of tubes, only the emergency signs' green
		flick *= float(lamp_mul.get(i, 1.0))
		if patrol_flick > 0.0:
			flick *= 1.0 - patrol_flick * (1.0 - patrol_beat(time))
		sum += flick
		# lightCrackle: a lamp dropping out (contact jump) crackles when it is within 9 m.
		var was: float = _flick_prev.get(i, -1.0)
		_flick_prev[i] = flick
		if was > 0.5 and flick < 0.3 and time - _crackle_last >= 0.05 and crackle_from != null:
			var to_l := room_lights[i].global_position - crackle_from.global_position
			var dl := Vector2(to_l.x, to_l.z).length()
			if dl <= 9.0:
				_crackle_last = time
				crackles.append({"k": 1.0 - dl / 9.0, "pan": clampf(crackle_from.global_basis.x.dot(to_l.normalized()) * 0.8, -1.0, 1.0)})
		room_lights[i].light_energy = room_base[i] * pt_k * maxf(0.05, flick) * (1.0 + 0.3 * patrol_red) * ENERGY_POINT * gaze_mul * lamp_gain
		var bc := room_col[i]
		var lr := bc.r * 0.86
		var lg := bc.g * 0.98
		var lb := bc.b * 0.84
		room_lights[i].light_color = Color(lr + (1.0 - lr) * patrol_red, lg * (1.0 - 0.92 * patrol_red), lb * (1.0 - 0.95 * patrol_red))
	var k := clampf(sum / room_lights.size(), 0.2, 1.0) if not room_lights.is_empty() else 1.0
	_set_live("emit", Color(k, k, k), 1.0 - dim)
	var dk := 0.3 if reduce_flash else dying_tube(time)
	_set_live("emitDying", Color(dk, dk * 0.97, dk * 0.97), 1.0 - dim)
	var lcfg: Dictionary = campus.get("light_cfg", {})
	if camera != null:
		cam_light.global_position = camera.global_position
	cam_light.light_energy = (float(lcfg.get("camI", 0.9)) + float(lcfg.get("camIk", 0.45)) * day) * ENERGY_POINT * 9.0 * lerpf(1.0, 0.08, dim) * gaze_mul * float(Q_CAM_GAIN[qi])
	if shared_sky:
		cam_light.light_energy *= lerpf(lerpf(0.12, 1.0, day), 1.0, depth)
	_lamps(dt, 1.0 - day if not indoor else 0.0, camera, sky, day)
	_shadow_pick -= dt
	if _shadow_pick <= 0.0:
		_shadow_pick = 0.2
		_select_local_lights(camera)


# ---- room lamps (scene.js addRoomLights) ----

func _add_room_lights(stair_rise: float) -> void:
	var r: Dictionary = room
	var tile_m := CampusGeometry.TTILE * CampusGeometry.U2M
	var w := int(r["cols"]) * tile_m
	var hgt := int(r["rows"]) * tile_m
	var pti := float(campus.get("light_cfg", {}).get("ptI", 26))
	if r.get("flags", {}).get("stairwell", false):
		_stair_rise = stair_rise
		for s: Dictionary in campus.get("stair_layout", []):
			if s["id"] == scene_id:
				_stair_levels = (s["rooms"] as Array).size()
		for p: Array in [[1.8, 2.35, -1.18], [1.8, stair_rise / 2.0 + 2.35, 7.05], [1.8, stair_rise + 2.35, -1.18]]:
			_add_light(Vector3(p[0], p[1], p[2]), 0xc4d5bc, pti * 1.1, 10.0)
			room_lights[room_lights.size() - 1].set_meta("base_y", float(p[1]))
		return
	var host := String(r.get("host", ""))
	var floor := int(r.get("floor", 0)) if r.get("floor") != null else 0
	var teach := host == "teach" and floor >= 1 and floor <= 5
	var table: Dictionary = campus.get("room_lights", {})
	var spec: Array = table.get(scene_id, table.get("teach" if teach else host, table.get("default", [])))
	for v: Array in spec:
		var x := float(v[0])
		var z := float(v[2])
		var mode := String(v[6]) if v.size() > 6 else ""
		if mode == "room":
			x *= w
			z *= hgt
		elif mode == "tile":
			x = x * tile_m - w / 2.0
			z = z * tile_m - hgt / 2.0
		_add_light(Vector3(x, float(v[1]), z), int(v[3]), pti * float(v[4]), float(v[5]))
	if teach:
		_add_light(Vector3(0, 2.75, 18.5 * tile_m - hgt / 2.0), 0xf2dcc0, pti * 1.2, 18.0)
	if teach or (host == "lab" and floor >= 1 and floor <= 5):
		var lift_col := 20.5 if teach else 10.5
		_add_light(Vector3(lift_col * tile_m - w / 2.0, 2.65, (int(r["rows"]) - 1.5) * tile_m - hgt / 2.0), 0xe2eeec, pti * 0.65, 10.0)
	if host == "bell" and r.get("flags", {}).get("spiral", false):
		var sp: Dictionary = campus.get("spiral", {})
		_add_light(Vector3(sp["cx"], float(sp["topH"]) / 2.0, float(sp["cz"]) + 2.0), 0xd8b080, pti * 0.5, 9.0)
		_add_light(Vector3(sp["cx"], float(sp["topH"]) + 2.6, sp["cz"]), 0xc8d0d8, pti * 0.8, 10.0)


func _add_light(pos: Vector3, col: int, intensity: float, dist: float) -> void:
	var l := OmniLight3D.new()
	l.light_cull_mask = WORLD_LIGHT_MASK
	l.position = pos
	l.omni_range = dist
	l.omni_attenuation = 2.0
	var c := Color.hex((col << 8) | 0xff)
	l.light_color = c
	l.set_meta("rest_y", pos.y)
	add_child(l)
	room_lights.append(l)
	room_base.append(intensity)
	room_col.append(c)


# ---- flicker (lighting.js) ----

static func lhash(a: float, b: float) -> float:
	var x := sin(a * 127.1 + b * 311.7) * 43758.5453
	return x - floorf(x)


func room_flicker(i: int, tt: float, day: float) -> float:
	var ph := i * 2.7
	var f := 0.93 + 0.07 * sin(tt * 7.3 + ph) + 0.03 * sin(tt * 23.1 + ph * 1.7)
	var seg := floorf((tt + ph * 3.0) / 7.0)
	if lhash(seg, i) < 0.5:
		var at := lhash(seg, i + 17) * 5.5
		var length := 0.4 + lhash(seg, i + 31) * 0.7
		var u := (tt + ph * 3.0) - seg * 7.0 - at
		if u > 0.0 and u < length and sin(u * 90.0) <= 0.1:
			f *= 0.12
	if day < 0.3 and sin(tt * 0.37 + ph * 5.3) > 0.985:
		f *= 0.15
	return f


## lampHealth: about three in ten lamps are dead, a quarter half-lit; lamp 0 always works.
func lamp_health(i: int) -> float:
	var id := scene_id
	var r := lhash(i * 3.1, id.length() * 7.7 + (id.unicode_at(id.length() - 1) if not id.is_empty() else 0))
	if i == 0:
		return 1.0
	if r < 0.3 and reduce_flash:
		return 0.12
	if r < 0.3:
		return 0.06 + 0.9 * maxf(0.0, sin(time * 0.8 + i * 4.1) - 0.97) * 30.0
	if r < 0.55:
		return 0.45
	return 1.0


## Two short flickers and a long dark, like a heartbeat (patrolBeat).
func patrol_beat(tt: float) -> float:
	if reduce_flash:
		return 0.65 + 0.15 * sin(tt * 1.5)
	var u := fposmod(tt * 0.9, 1.0)
	return 0.1 if (u < 0.08 or (u > 0.16 and u < 0.24)) else (0.25 if (u > 0.5 and u < 0.7) else 1.0)


static func dying_tube(tt: float) -> float:
	var seg := floorf(tt / 2.3)
	var r := lhash(seg, 91)
	var u := tt - seg * 2.3
	if r < 0.45 and u < 0.5:
		return 0.95 if sin(u * 70.0 + r * 9.0) > 0.2 else 0.18
	if r > 0.9 and u < 1.6:
		return 0.75 + 0.2 * sin(u * 120.0)
	return 0.16 + 0.04 * sin(tt * 31.0)


# ---- street lamps and live materials (lampTick) ----

func _lamps(dt: float, night: float, camera: Camera3D, sky: Array[Color], day: float) -> void:
	var lamp_col := Color(0.36, 0.40, 0.42).lerp(Color(1.0, 0.86, 0.62), smooth01(0.15, 0.7, night))
	_set_live("lampHead", lamp_col, smooth01(0.15, 0.7, night))
	var sk := sky[2] * (0.55 + 0.45 * day)
	_set_live("winSky", sk)
	var window_light := smooth01(0.2, 0.8, night)
	_set_live("winLit", Color(0.20, 0.27, 0.31).lerp(Color(0.95, 0.78, 0.48), window_light), 0.0 if blackout else window_light)
	if lamp_pool.is_empty():
		return
	if night < 0.05 or lamps.is_empty() or camera == null:
		for l: OmniLight3D in lamp_pool:
			l.light_energy = 0.0
		return
	_lamp_pick -= dt
	if _lamp_pick <= 0.0:
		_lamp_pick = 0.35
		var c := camera.global_position
		var best := lamps.duplicate()
		best.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return Vector2(float(a["x"]) - c.x, float(a["z"]) - c.z).length_squared() < Vector2(float(b["x"]) - c.x, float(b["z"]) - c.z).length_squared())
		for i in lamp_pool.size():
			if i < best.size():
				lamp_pool[i].position = Vector3(best[i]["x"], float(best[i]["y"]) - 0.25, best[i]["z"])
				lamp_pool[i].set_meta("on", true)
	var lamp_i := float(campus.get("light_cfg", {}).get("lampI", 15))
	for i in lamp_pool.size():
		var fl := 1.0
		if not reduce_flash and i == 1 and sin(time * 1.7) > 0.93:
			fl = 0.25 + 0.5 * absf(sin(time * 31.0))
		lamp_pool[i].light_energy = lamp_i * smooth01(0.15, 0.7, night) * fl * ENERGY_POINT * 2.0 * float(Q_LAMP_GAIN[_detail()]) if lamp_pool[i].get_meta("on", false) else 0.0


func rebind_model(model: Node) -> void:
	live_mats.clear()
	if model != null:
		_collect_live(model)
	apply_quality()


## Store representative nodes, never references to a different scene instance.
## A missing index or changed material set falls back to the original full scan.
static func index_exterior(model: Node) -> void:
	var sources := {}
	var groups := _live_groups(_material_nodes(model), sources)
	var paths: Array[NodePath] = []
	for node: Node in sources:
		paths.append(model.get_path_to(node))
	var counts := {}
	for key: String in groups: counts[key] = groups[key].size()
	if not paths.is_empty(): model.set_meta(LIVE_INDEX, {"paths": paths, "counts": counts})


func _collect_live(model: Node) -> void:
	var index: Variant = model.get_meta(LIVE_INDEX, {})
	if index is Dictionary and index.get("paths") is Array and index.get("counts") is Dictionary:
		var sources: Array[Node] = []
		for path: Variant in index.paths:
			if not path is NodePath: break
			var node := model.get_node_or_null(path)
			if node == null: break
			sources.append(node)
		if not sources.is_empty() and sources.size() == index.paths.size():
			var groups := _live_groups(sources)
			if _matches_index(groups, index.counts):
				live_mats = groups
				return
	live_mats = _live_groups(_material_nodes(model))


static func _matches_index(groups: Dictionary, counts: Dictionary) -> bool:
	if groups.size() != counts.size(): return false
	for key: String in groups:
		if groups[key].size() != counts.get(key): return false
	return true


static func _material_nodes(model: Node) -> Array[Node]:
	var nodes := model.find_children("*", "MeshInstance3D", true, false)
	nodes.append_array(model.find_children("*", "MultiMeshInstance3D", true, false))
	return nodes


static func _live_groups(nodes: Array[Node], sources: Dictionary = {}) -> Dictionary:
	var groups := {}
	for node: Node in nodes:
		var mesh: Mesh
		if node is MeshInstance3D: mesh = node.mesh
		elif node is MultiMeshInstance3D and node.multimesh != null: mesh = node.multimesh.mesh
		if mesh == null: continue
		for s in mesh.get_surface_count():
			var mat := mesh.surface_get_material(s) as BaseMaterial3D
			if mat == null or not mat.resource_name.begins_with("wdfz_live:"): continue
			var key := mat.resource_name.substr(10)
			if not groups.has(key): groups[key] = []
			if not (groups[key] as Array).has(mat):
				groups[key].append(mat)
				sources[node] = true
	return groups


func _set_live(key: String, c: Color, emission_power: float = 1.0) -> void:
	for mat: BaseMaterial3D in live_mats.get(key, []):
		mat.albedo_color = c
		if mat.emission_enabled:
			mat.emission = Color(c.r * emission_power, c.g * emission_power, c.b * emission_power)


func live_count() -> int:
	var n := 0
	for k: String in live_mats:
		n += (live_mats[k] as Array).size()
	return n


func _detail() -> int:
	return clampi(int(options.get("lighting_detail",quality)),0,4)
