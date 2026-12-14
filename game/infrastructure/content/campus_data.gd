class_name CampusData
extends RefCounted
## Adapter: reads the layout JSON exported from the Web version (tools/export_scenes)
## and hands plain dictionaries to the rules. Cached per process; the data is read-only.

const LAYOUT_DIR := "res://assets/campus/layout/"
const SCENE_DIR := "res://assets/campus/scenes/"
## The model tier the player chose (GameSettings model_detail 0–3; the default tier is 2, the one in SCENE_DIR). A tier's exports live in
## res://assets/campus_q<N>/scenes/ (tools/export_scenes/export_scenes.py --quality N --out assets/campus_qN); a scene missing there falls
## back to the default tier, so tiers can be added one by one. Only the models change: the layout and the collision are the same.
const MOBILE_SCENE_DIR := "res://assets/campus_q0/scenes/"
const FALLBACK_GLB := preload("res://game/infrastructure/content/fallback_glb.gd")
const DEFAULT_TIER := 2
const MODEL_TIERS := [0, 1, 2, 3]
static var tier := DEFAULT_TIER
## Actors have stable role IDs. Only props retain a second, low-detail resource.
const EXTENDED_MODELS := {
	"figure/corridor": "res://assets/campus/figures/otherworld/approved/corridor.glb",
	"figure/hand": "res://assets/campus/figures/otherworld/approved/hand.glb",
	"figure/mouthless": "res://assets/campus/figures/otherworld/approved/mouthless.glb",
	"figure/offset": "res://assets/campus/figures/otherworld/approved/offset.glb",
	"figure/patroller": "res://assets/campus/figures/otherworld/approved/patroller.glb",
	"figure/perimeter": "res://assets/campus/figures/otherworld/approved/perimeter.glb",
	"figure/person": "res://assets/campus/figures/otherworld/approved/person.glb",
	"figure/roam": "res://assets/campus/figures/otherworld/approved/roam.glb",
	"figure/sit": "res://assets/campus/figures/otherworld/approved/sit.glb",
	"figure/teacher": "res://assets/campus/figures/otherworld/approved/teacher.glb",
	"figure/wide": "res://assets/campus/figures/otherworld/approved/wide.glb",
	"figure/x07": "res://assets/campus/figures/otherworld/approved/x07.glb",
	"figure/x07b": "res://assets/campus/figures/otherworld/approved/x07b.glb",
	"hand/lin_L": "res://assets/campus/hands/approved/lin_L.glb",
	"hand/lin_R": "res://assets/campus/hands/approved/lin_R.glb",
	"hand/qiao_L": "res://assets/campus/hands/approved/qiao_L.glb",
	"hand/qiao_R": "res://assets/campus/hands/approved/qiao_R.glb",
	"hand/shen_L": "res://assets/campus/hands/approved/shen_L.glb",
	"hand/shen_R": "res://assets/campus/hands/approved/shen_R.glb",
	"hand/xu_L": "res://assets/campus/hands/approved/xu_L.glb",
	"hand/xu_R": "res://assets/campus/hands/approved/xu_R.glb",
	"res://assets/campus/hands/gesture_objects.glb": "res://assets/campus/hands/approved/gesture_objects.glb",
	"res://assets/campus/props/garage_vehicle.glb": "res://assets/campus/props/approved/garage_vehicle.glb",
	"res://assets/campus/props/school_fixtures.glb": "res://assets/campus/props/approved/school_fixtures.glb",
	"res://assets/campus/props/school_objects.glb": "res://assets/campus/props/approved/school_objects.glb",
	"cast/class_boy": "res://assets/characters/approved/class_boy.glb",
	"cast/class_girl": "res://assets/characters/approved/class_girl.glb",
	"cast/classmates": "res://assets/characters/approved/classmates.glb",
	"cast/lin": "res://assets/characters/approved/lin.glb",
	"cast/qiao": "res://assets/characters/approved/qiao.glb",
	"cast/shen": "res://assets/characters/approved/shen.glb",
	"cast/teacher": "res://assets/characters/approved/teacher.glb",
	"cast/xu": "res://assets/characters/approved/xu.glb",
}
const EXTENDED_MIN_DETAIL := DEFAULT_TIER
static var selected_model_detail := 0
static var _room_models: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/campus/room_models.json"))


static func model_id(id: String) -> String:
	return String(_room_models.get(id, id))


static func scene_path(id: String, model_tier: int = -1) -> String:
	id = model_id(id)
	var selected := clampi(tier if model_tier < 0 else model_tier, 0, 3)
	var base := SCENE_DIR + id + ".glb"
	var extension := extended_model_path(base, mini(selected, selected_model_detail))
	if not extension.is_empty(): return extension
	if selected != DEFAULT_TIER:
		var alt := "res://assets/campus_q%d/scenes/%s.glb" % [selected, id]
		if ResourceLoader.exists(alt):
			return alt
	return base


static func revised_actor(base: String) -> bool:
	return not base.begins_with("res://") and EXTENDED_MODELS.has(base)


static func extended_model_path(base: String, detail: int, models: Dictionary = EXTENDED_MODELS) -> String:
	if detail < EXTENDED_MIN_DETAIL and not revised_actor(base): return ""
	var path := String(models.get(base, ""))
	return path if not path.is_empty() and ResourceLoader.exists(path, "PackedScene") else ""


## Keep caches from returning an earlier tier's meshes after a graphics change.
static func actor_key(base: String) -> String:
	if revised_actor(base): return EXTENDED_MODELS[base]
	var path := extended_model_path(base, selected_model_detail)
	return base if path.is_empty() else path


static func portrait(id: String) -> Texture2D:
	var path := "res://assets/characters/approved/%s.webp" % id
	return ResourceLoader.load(path, "Texture2D") as Texture2D if ResourceLoader.exists(path, "Texture2D") else null


static func extended_actor_scene(base: String) -> PackedScene:
	var path := extended_model_path(base, selected_model_detail)
	if path.is_empty(): return null
	return _read_imported_scene(path, "拓展角色导入")


static func _has_mesh(scene: PackedScene) -> bool:
	if scene == null or not scene.can_instantiate(): return false
	var state := scene.get_state()
	for i in state.get_node_count():
		if state.get_node_type(i) != &"MeshInstance3D": continue
		for j in state.get_node_property_count(i):
			if state.get_node_property_name(i, j) == &"mesh" and state.get_node_property_value(i, j) is Mesh: return true
	return false


static func _read_imported_scene(path: String, stage: String) -> PackedScene:
	var started := CampusEntryLog.begin_asset_measurement()
	var packed := ResourceLoader.load(path, "PackedScene") as PackedScene
	var usable := _has_mesh(packed)
	CampusEntryLog.finish_asset_measurement(stage, started, usable)
	return packed if usable else null


static func load_scene(id: String, model_tier: int = -1) -> PackedScene:
	var path := scene_path(id, model_tier)
	var packed := _read_imported_scene(path, "房间模型导入")
	if packed != null: return packed
	var base := SCENE_DIR + model_id(id) + ".glb"
	if path == base: return null
	return _read_imported_scene(base, "默认档模型导入")


static func instantiate_model(id: String, model_tier: int = -1) -> Node3D:
	return instantiate_loaded_model(load_scene(id, model_tier), id, model_tier)


static func instantiate_loaded_model(packed: PackedScene, id: String, model_tier: int) -> Node3D:
	if packed != null:
		var native_start := CampusEntryLog.begin_asset_measurement()
		var root := packed.instantiate()
		CampusEntryLog.finish_asset_measurement("房间模型实例化", native_start, root is Node3D)
		if root is Node3D:
			return root
		if root != null:
			root.free()
	var source := MOBILE_SCENE_DIR + model_id(id) + ".glb.source"
	var source_start := CampusEntryLog.begin_asset_measurement()
	if not FileAccess.file_exists(source):
		CampusEntryLog.finish_asset_measurement("房间 glTF 回退", source_start, false)
		CampusEntryLog.resource_issue("模型 %s · 导入模型未能实例化，备用文件不存在 · %s" % [id, scene_path(id, model_tier)])
		return null
	var bytes := FALLBACK_GLB.read(source)
	var recovered := decode_model(bytes, source)
	CampusEntryLog.finish_asset_measurement("房间 glTF 回退", source_start, recovered != null, bytes.size())
	var selected := scene_path(id, model_tier)
	var remap := ConfigFile.new()
	var native := selected if remap.load(selected + ".remap") != OK else String(remap.get_value("remap", "path", selected))
	var file := FileAccess.open(native, FileAccess.READ)
	var evidence := "%s (%s)" % [native, "%d B" % file.get_length() if file != null else error_string(FileAccess.get_open_error())]
	CampusEntryLog.resource_issue("模型 %s · 原生 %s · 备用 glTF %d B · %s" % [id, evidence, bytes.size(), "已恢复" if recovered != null else "读取失败"])
	return recovered


## The opening uses actors immediately after the world is ready. Keep a successfully
## decoded fallback scene so a classroom of pupils does not decode the same rig repeatedly.
static var _recovered_actors: Dictionary = {}
static var _recovery_lock := Mutex.new()


static func actor_scene(path: String, allow_extended: bool = true) -> PackedScene:
	if revised_actor(path):
		path = EXTENDED_MODELS[path]
	elif allow_extended:
		var extension := extended_actor_scene(path)
		if extension != null: return extension
	_recovery_lock.lock()
	var cached := _recovered_actors.get(path) as PackedScene
	_recovery_lock.unlock()
	if cached: return cached
	var scene := _read_imported_scene(path, "角色模型导入")
	if scene != null: return scene
	var source := path + ".source"
	var source_start := CampusEntryLog.begin_asset_measurement()
	var bytes := FALLBACK_GLB.read(source) if FileAccess.file_exists(source) else PackedByteArray()
	if not bytes.is_empty():
		scene = decode_actor(bytes, source)
		if scene != null:
			CampusEntryLog.finish_asset_measurement("角色 glTF 回退", source_start, true, bytes.size())
			_recovery_lock.lock()
			cached = _recovered_actors.get(path) as PackedScene
			if not cached: _recovered_actors[path] = scene
			_recovery_lock.unlock()
			if cached: return cached
			CampusEntryLog.resource_issue("开场人物已从原始 glTF 恢复 · " + path)
			return scene
	CampusEntryLog.finish_asset_measurement("角色 glTF 回退", source_start, false, bytes.size())
	CampusEntryLog.resource_issue("开场人物读取失败 · " + path)
	return null


static func decode_actor(bytes: PackedByteArray, path: String) -> PackedScene:
	var model := decode_model(bytes, path)
	if model == null: return null
	# The editor importer strips the _loop suffix and enables looping. Match it
	# so existing game calls to read, sit and walk work on either loading path.
	for player: AnimationPlayer in model.find_children("*", "AnimationPlayer", true, false):
		for library_id in player.get_animation_library_list():
			var library := player.get_animation_library(library_id)
			for clip in library.get_animation_list():
				if String(clip).ends_with("_loop"):
					library.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
					library.rename_animation(clip, String(clip).trim_suffix("_loop"))
	var packed := PackedScene.new()
	var result := packed.pack(model)
	model.free()
	return packed if result == OK else null


## Use the original low-detail geometry, extras and materials through Godot's runtime glTF loader.
static func decode_model(bytes: PackedByteArray, source: String) -> Node3D:
	var state := GLTFState.new()
	var document := GLTFDocument.new()
	if bytes.is_empty() or document.append_from_buffer(bytes, source, state) != OK:
		return null
	var root := document.generate_scene(state)
	if root is Node3D:
		return root
	if root != null:
		root.free()
	return null


static func tiers_available() -> Array:
	var out: Array = [DEFAULT_TIER]
	for q in MODEL_TIERS:
		if q != DEFAULT_TIER and DirAccess.dir_exists_absolute("res://assets/campus_q%d/scenes" % q):
			out.append(q)
	out.sort()
	return out

static var _cache: Dictionary = {}
static var _room_ids: PackedStringArray = []
static var _rooms: Dictionary = {}


static func layout(id: String) -> Dictionary:
	if _cache.has(id):
		return _cache[id]
	var path := LAYOUT_DIR + id + ".json"
	var text := FileAccess.get_file_as_string(path)
	var data: Variant = JSON.parse_string(text) if not text.is_empty() else null
	if not data is Dictionary:
		push_error("校园布局缺失或损坏：%s" % path)
		return {}
	_cache[id] = data
	return data


static func campus() -> Dictionary:
	return layout("campus")


static func campus_map() -> Dictionary:
	if not _cache.has("campus_map"):
		var outside := layout("out")
		var gates: Array = []
		var names := {"n": "北门", "w": "西小门", "s": "栖园门"}
		for key: String in names:
			var gate: Dictionary = campus()["gates"][key]
			gates.append([names[key], gate.x, gate.y])
		_cache["campus_map"] = {"objects": outside.objects, "roads": outside.roads,
			"bound": campus()["bound_map"], "gates": gates, "terrace": outside.get("terrace", {}),
			"unit_scale": float(outside["SC"]) * CampusGeometry.U2M}
	return _cache["campus_map"]


static func rules_dlc() -> Dictionary:
	if not _cache.has("rules_dlc"):
		_cache["rules_dlc"]=JSON.parse_string(FileAccess.get_file_as_string("res://assets/campus/rules_dlc.json"))
	return _cache["rules_dlc"]


static func archive() -> Dictionary:
	if not _cache.has("archive"):
		_cache["archive"] = JSON.parse_string(FileAccess.get_file_as_string("res://assets/campus/archive.json"))
	return _cache["archive"]


## Every room id that has both a layout and an exported model.
static func room_ids() -> PackedStringArray:
	if not _room_ids.is_empty(): return _room_ids
	var result := PackedStringArray()
	for file: String in DirAccess.get_files_at(LAYOUT_DIR):
		if not file.ends_with(".json"):
			continue
		var id := file.get_basename()
		if id in ["campus", "out"]:
			continue
		var asset := model_id(id)
		if ResourceLoader.exists(SCENE_DIR + asset + ".glb") or FileAccess.file_exists(MOBILE_SCENE_DIR + asset + ".glb.source"):
			result.append(id)
	result.sort()
	_room_ids = result
	return result


static func rooms() -> Dictionary:
	if _rooms.is_empty():
		for id: String in room_ids(): _rooms[id] = layout(id)
		for id: String in OtherworldBranch.WORLDS:
			var data := layout("lab1" if id == OtherworldBranch.LAB else "lift_dream").duplicate(true)
			data["name"] = "正常世界 · 安超派智能" if id == OtherworldBranch.LAB else "？？？"
			data["host"] = "otherworld"
			data["flags"].merge({"noAnomaly": true, "noMap": true, "noClock": true}, true)
			_rooms[id] = data
	return _rooms


static var _rules: CampusModule


## Shared read-only rules for geometry queries from scene adapters (no per-run state is read).
static func rules() -> CampusModule:
	if _rules == null:
		_rules = make_module()
	return _rules


static var _lift_geometry: ElevatorModule
static var _maze_geometry: MazeGeometry


static func maze_data() -> Dictionary:
	if not _cache.has("maze_data"):
		_cache["maze_data"] = JSON.parse_string(FileAccess.get_file_as_string("res://assets/campus/maze/maze.json"))
	return _cache["maze_data"]


static func maze_geometry() -> MazeGeometry:
	if _maze_geometry == null:
		_maze_geometry = MazeGeometry.new(maze_data())
	return _maze_geometry


## Read-only elevator geometry (frames, door rectangles, cabin gaps) for scene adapters.
static func lift_geometry() -> ElevatorModule:
	if _lift_geometry == null:
		_lift_geometry = ElevatorModule.new(rooms())
		_lift_geometry.reset()
	return _lift_geometry


const NIGHTMARE_TUNING = preload("res://game/features/patrol/nightmare_rules.tres")
static var _patrol_space: CampusSpace
static var _patrol_data: Dictionary = {}
static var _patrol_nav: PatrolNav


## Exported patrol data (grids, connection graph, route, zones) and the shared navigation caches.
static func patrol_data() -> Dictionary:
	if _patrol_data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/campus/patrol/patrol_data.json"))
		_patrol_data = parsed if parsed is Dictionary else {}
	return _patrol_data


static func make_patrol_nav() -> PatrolNav:
	return PatrolNav.new(patrol_data(), rooms(), campus(), maze_geometry(), layout("out"))


static func patrol_nav() -> PatrolNav:
	if _patrol_nav == null:
		_patrol_nav = make_patrol_nav()
	return _patrol_nav


static func make_anomaly() -> AnomalyModule:
	return AnomalyModule.new(rooms(), layout("out"), campus())


static func make_patrol() -> PatrolModule:
	if _patrol_space == null:
		_patrol_space = CampusSpace.new(rooms(), layout("out"), campus())
	return PatrolModule.new(patrol_nav(), rooms(), patrol_data(), NIGHTMARE_TUNING.make_rules(_patrol_space))


## Drop the shared module/navigation instances (called when the app or a test run ends).
static func clear_caches() -> void:
	_room_ids = []
	_rooms = {}
	_rules = null
	_lift_geometry = null
	_maze_geometry = null
	_patrol_nav = null
	_patrol_space = null
	_patrol_data = {}
	_cache.clear()


static func make_module() -> CampusModule:
	return CampusModule.new(rooms(), layout("out"), campus())
