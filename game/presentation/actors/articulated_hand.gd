extends Node3D
## Wrist space is metric. +Y follows the fingers, +Z is the back of the hand.
const GESTURE_OBJECTS := "res://assets/campus/hands/gesture_objects.glb"
const MOVING_OBJECTS := ["open_umbrella", "open_map", "chalk_box", "medicine_bottle", "bottle_cap", "loose_pill", "open_medkit", "used_medkit", "dressing", "foil_tab", "open_snack", "strap_watch"]
## Only the hand versions of these objects differ from their world counterparts.
const CLOSE_UP := ["torch", "phone", "usb", "chalk", "card", "snack", "medkit"]
const SHARED := preload("res://game/presentation/world/campus/school_object_models.gd")
static var _tables: Dictionary = {}
static var _boxes: Dictionary = {}
static var _skin_details: Dictionary[String,WeakRef] = {}


static func pickup_point(id: String) -> Vector3:
	var key := "%s/%d" % [id, int(CampusData.selected_model_detail >= CampusData.EXTENDED_MIN_DETAIL)]
	if not _boxes.has(key):
		var path: String = GESTURE_OBJECTS if id in MOVING_OBJECTS else SHARED.OBJECTS
		var model := SHARED.make(id,path)
		_boxes[key] = model.get_aabb() if model.mesh else AABB()
		model.free()
	var bounds: AABB = _boxes[key]
	return bounds.position + bounds.size*Vector3(.83,.65,.61)

var projected := false
var skeleton: Skeleton3D
var side := "R"
var model_id := StudentCast.DEFAULT
var _poses: Dictionary = {}
var _joints := PackedInt32Array()
var _forearm := -1
var _upper_arm := -1
var _last_from := ""
var _last_to := ""
var _last_blend := -1.0
var _attached := ""
var _skin_mesh: MeshInstance3D
var _skin_surface := -1
var _detail := -1
var _prop: MeshInstance3D
var lens: Array[StandardMaterial3D] = []


func build(character: String, which_side: String, first_person: bool) -> void:
	model_id = StudentCast.resolve(character)
	side = which_side
	name = "Hand_" + side
	var path := "hand/%s_%s" % [model_id, side]
	var packed := CampusData.actor_scene(path)
	if not packed: return
	if not packed.resource_path.is_empty(): path = packed.resource_path
	var instance := packed.instantiate()
	add_child(instance)
	skeleton = instance.find_child("*Skeleton*", true, false) as Skeleton3D
	var players := instance.find_children("*", "AnimationPlayer", true, false)
	if not skeleton or players.is_empty(): return
	var player := players[0] as AnimationPlayer
	player.active = false
	_forearm = skeleton.find_bone("Forearm")
	_upper_arm = skeleton.find_bone("UpperArm")
	for i in skeleton.get_bone_count():
		if String(skeleton.get_bone_name(i)).begins_with("F") and i != _forearm:
			_joints.append(i)
	# The exported clips contain calibrated joint rotations, constant in time.
	# Store the 15-joint rotations once per character/side; runtime only blends.
	if not _tables.has(path):
		var library := {}
		for clip: StringName in player.get_animation_list():
			var animation := player.get_animation(clip)
			var joints := {}
			for t in animation.get_track_count():
				var track_path := animation.track_get_path(t)
				if animation.track_get_type(t) == Animation.TYPE_ROTATION_3D and track_path.get_subname_count() > 0:
					joints[track_path.get_subname(0)] = animation.rotation_track_interpolate(t, 0)
			var values: Array[Quaternion] = []
			for i in _joints:
				values.append(joints.get(skeleton.get_bone_name(i), skeleton.get_bone_rest(i).basis.get_rotation_quaternion()))
			library[String(clip)] = values
		_tables[path] = library
	_poses = _tables[path]
	for mesh: MeshInstance3D in instance.find_children("*","MeshInstance3D",true,false):
		if first_person:
			mesh.layers = CampusLighting.HAND_LAYER
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for surface in mesh.mesh.get_surface_count():
			var src := mesh.mesh.surface_get_material(surface)
			if src and src.resource_name.replace("_"," ").to_lower()=="hand skin":
				_skin_mesh = mesh
				_skin_surface = surface
	set_quality(CampusData.tier)


func set_quality(tier: int) -> void:
	var detailed := int(tier>=2)
	if _detail==detailed: return
	_detail = detailed
	if not _attached.is_empty(): object("",Transform3D.IDENTITY)
	if not _skin_mesh or _skin_surface<0: return
	# Projected hands carry normal maps in their own UV layout.
	var source := _skin_mesh.mesh.surface_get_material(_skin_surface) as StandardMaterial3D
	if source and source.normal_texture:
		projected = true
		return
	var finish: StandardMaterial3D
	if detailed:
		var key := model_id
		var previous := _skin_details.get(key) as WeakRef
		if previous: finish = previous.get_ref()
		if not finish:
			finish = _skin_mesh.mesh.surface_get_material(_skin_surface).duplicate()
			var base := "res://assets/campus/hands/articulated/skin_detail/"+model_id
			finish.normal_texture = load(base+"_normal.png")
			finish.normal_enabled = true
			finish.normal_scale = .80
			finish.roughness_texture = load(base+"_roughness.png")
			finish.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
			finish.roughness = 1.
			_skin_details[key] = weakref(finish)
	RenderMaterials.set_surface_override(_skin_mesh,_skin_surface,finish)


func fingers(start: String, finish: String, amount: float) -> void:
	if not skeleton or not _poses.has(start) or not _poses.has(finish): return
	if start == _last_from and finish == _last_to and is_equal_approx(amount, _last_blend): return
	_last_from = start
	_last_to = finish
	_last_blend = amount
	var a: Array = _poses[start]
	var b: Array = _poses[finish]
	for i in _joints.size():
		var q: Quaternion = a[i]
		skeleton.set_bone_pose_rotation(_joints[i], q.slerp(b[i], amount))


func bend_arm(shoulder: Vector3, pole: Vector3) -> void:
	if not skeleton or _forearm < 0 or _upper_arm < 0 or shoulder.length_squared()<.001: return
	var forearm := absf(skeleton.get_bone_rest(_upper_arm).origin.y)
	var upper_arm := forearm*1.17
	var axis := shoulder.normalized()
	var distance := clampf(shoulder.length(),absf(forearm-upper_arm)+.002,forearm+upper_arm-.0001)
	var along := (forearm*forearm-upper_arm*upper_arm+distance*distance)/(2.*distance)
	var bend := (pole-axis*axis.dot(pole)).normalized()
	var elbow := axis*along+bend*sqrt(maxf(0.,forearm*forearm-along*along))
	var lower_rotation := Quaternion(Vector3.DOWN,elbow.normalized())
	var upper_rotation := Quaternion(Vector3.DOWN,(shoulder-elbow).normalized())
	skeleton.set_bone_pose_rotation(_forearm,lower_rotation)
	skeleton.set_bone_pose_rotation(_upper_arm,lower_rotation.inverse()*upper_rotation)


func object(id: String, placement: Transform3D) -> void:
	if id != _attached:
		_attached = id
		lens.clear()
		if is_instance_valid(_prop):
			for i in _prop.get_surface_override_material_count():
				RenderMaterials.set_surface_override(_prop, i, null)
			_prop.free()
		if not id.is_empty():
			var path: String = GESTURE_OBJECTS if id in MOVING_OBJECTS else SHARED.OBJECTS
			if id in CLOSE_UP and not CampusData.extended_model_path(GESTURE_OBJECTS, CampusData.selected_model_detail).is_empty():
				_prop = SHARED.make(id, GESTURE_OBJECTS)
				if not _prop.mesh:
					_prop.free()
					_prop = null
			if not is_instance_valid(_prop): _prop = SHARED.make(id, path)
			_prop.name = "Held_" + id
			add_child(_prop)
			_prop.layers = CampusLighting.HAND_LAYER
			if id in ["open_medkit","used_medkit","dressing","medicine_bottle","bottle_cap","loose_pill"] and _prop.mesh:
				for i in _prop.mesh.get_surface_count():
					var label := String(_prop.mesh.surface_get_material(i).get_meta(&"reference_id", ""))
					if label not in ["J01", "J07"]: continue
					var pack := StandardMaterial3D.new()
					pack.vertex_color_use_as_albedo = true
					pack.vertex_color_is_srgb = false
					pack.roughness = .42 if label == "J07" else .83
					RenderMaterials.set_surface_override(_prop,i,pack)
			if id=="torch" and _prop.mesh:
				for i in _prop.mesh.get_surface_count():
					if _prop.mesh.surface_get_material(i).get_meta(&"reference_id", "") != "K01": continue
					var barrel := _prop.get_active_material(i).duplicate() as StandardMaterial3D
					barrel.roughness = .63
					barrel.metallic = .46
					barrel.metallic_specular = .32
					barrel.normal_scale = minf(.26,barrel.normal_scale)
					RenderMaterials.set_surface_override(_prop,i,barrel)
			if id == "open_map" and _prop.mesh and not _prop.mesh.surface_get_material(0).resource_name.begins_with("V03_"):
				var ink := StandardMaterial3D.new()
				ink.vertex_color_use_as_albedo = true
				ink.vertex_color_is_srgb = false
				ink.roughness = .82
				RenderMaterials.set_surface_override(_prop,0,ink)
			if id == "phone" and _prop.mesh:
				for i in _prop.mesh.get_surface_count():
					if _prop.mesh.surface_get_material(i).get_meta(&"reference_id", "") != "K04": continue
					var display := StandardMaterial3D.new()
					display.albedo_color = Color("#b7c4dc")
					display.roughness = .26
					display.emission_enabled = true
					display.emission = Color("#879ab5")
					display.emission_energy_multiplier = .68
					RenderMaterials.set_surface_override(_prop,i,display)
			if id == "torch" and _prop.mesh:
				for finish_id: String in ["K02", "L02"]:
					for i in _prop.mesh.get_surface_count():
						var source := _prop.mesh.surface_get_material(i)
						if source.get_meta(&"reference_id", "") == finish_id or source.resource_name == "V02_" + finish_id:
							var lit := StandardMaterial3D.new()
							lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
							lit.albedo_color = Color("#fff2c8") if lens.is_empty() else Color.WHITE
							RenderMaterials.set_surface_override(_prop, i, lit)
							lens.append(lit)
							break
	if not id.is_empty() and is_instance_valid(_prop):
		if id=="strap_watch" and _forearm>=0:
			placement.basis = Basis(skeleton.get_bone_pose_rotation(_forearm))*placement.basis
		_prop.transform = placement


func _exit_tree() -> void:
	if is_instance_valid(_skin_mesh) and _skin_surface>=0:
		RenderMaterials.set_surface_override(_skin_mesh,_skin_surface,null)
	if is_instance_valid(_prop):
		for i in _prop.get_surface_override_material_count():
			RenderMaterials.set_surface_override(_prop, i, null)
