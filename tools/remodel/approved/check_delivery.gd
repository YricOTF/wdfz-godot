extends SceneTree
## godot --headless --path . --script res://tools/remodel/approved/check_delivery.gd
## Import the project first. No SaveStore, gameplay or user settings are touched.
const HAND := preload("res://game/presentation/actors/articulated_hand.gd")
var errors := PackedStringArray()
var samples := 0
var gloss_samples := 0


func _initialize() -> void:
	call_deferred("_review")


func _check(ok: bool, info: String) -> void:
	if not ok:
		errors.append(info)
		push_error(info)


func _actors() -> void:
	for key: String in CampusData.EXTENDED_MODELS:
		var expanded: String = CampusData.EXTENDED_MODELS[key]
		var shipped: String = expanded if CampusData.revised_actor(key) else key
		var prior := CampusData.actor_scene(key, false)
		_check(prior != null and prior.resource_path == shipped, "baseline " + key)
		var high := CampusData.extended_actor_scene(key)
		_check(high != null and high.resource_path == expanded, "expansion " + key)
		if high == null: continue
		var inst := high.instantiate()
		var meshes := inst.find_children("*", "MeshInstance3D", true, false)
		_check(not meshes.is_empty(), "missing surfaces " + key)
		for m: MeshInstance3D in meshes:
			_check(m.mesh != null and m.mesh.get_surface_count() > 0 and m.get_aabb().is_finite(), "geometry " + key)
		inst.free()
		_check(CampusData.extended_model_path(key, 0) == (expanded if CampusData.revised_actor(key) else ""), "low " + key)
		_check(CampusData.extended_model_path(key, 1) == (expanded if CampusData.revised_actor(key) else ""), "standard " + key)
		_check(CampusData.extended_model_path(key, 3) == expanded, "high " + key)
		var missing := {key: "res://assets/characters/approved/absent.glb"}
		_check(CampusData.extended_model_path(key, 3, missing).is_empty(), "missing " + key)
	print("MAPPINGS ", CampusData.EXTENDED_MODELS.size())


func _pose(id: String) -> void:
	var avatar := StudentAvatar.new()
	root.add_child(avatar)
	if id == "teacher":
		avatar.dress_teacher()
	elif id.begins_with("class_"):
		avatar.dress_classmate(int(id == "class_girl"))
	else:
		avatar.dress(id)
	var bones := avatar.skeleton
	var player := avatar.animation
	_check(bones != null and player != null, "skeleton " + id)
	if bones == null or player == null:
		avatar.free()
		return
	_check(avatar._model.scene_file_path.contains("/approved/"), "unselected " + id)
	_check(bones.get_bone_count() == (59 if id == "xu" else 23), "joints " + id)
	var skin_checked := false
	for instance: MeshInstance3D in avatar._model.find_children("*", "MeshInstance3D", true, false):
		for idx in instance.mesh.get_surface_count():
			var mat := instance.mesh.surface_get_material(idx) as BaseMaterial3D
			if not mat: continue
			var extras: Variant = mat.get_meta(&"extras", {})
			if extras is Dictionary and extras.has("wdfz_specular_factor"):
				_check(is_equal_approx(mat.metallic_specular, 0.5 * sqrt(float(extras["wdfz_specular_factor"]))),
						"specular " + id + "/" + mat.resource_name)
				gloss_samples += 1
				if mat.resource_name == "Skin": skin_checked = true
	_check(skin_checked, "imported specular metadata " + id)
	var clips := player.get_animation_list()
	_check(clips.size() == (2 if id == "teacher" else 26), "clips " + id)
	for clip in clips:
		player.play(clip)
		var duration := player.get_animation(clip).length
		for t in [0.0, .25, .5, .75, 1.0]:
			player.seek(duration * float(t), true)
			for b in bones.get_bone_count():
				_check(bones.get_bone_global_pose(b).is_finite(), "transform " + id + "/" + clip)
			samples += 1
	if id == "teacher":
		avatar.advance("read", .3)
		_check(is_instance_valid(avatar._reading_book) and avatar._reading_book.visible, "reading")
	print("RIG ", id, " ", bones.get_bone_count(), " ", clips.size())
	avatar.free()


func _swap() -> void:
	var low: Mesh
	var fine: Mesh
	var stock: Mesh
	var selected: Mesh
	for level: int in [1, 2, 0, 3]:
		CampusData.selected_model_detail = level
		CampusData.tier = level
		var boy := ClassmatesView.seated_pupil(0)
		var girl := ClassmatesView.seated_pupil(1)
		_check(boy != null and girl != null and boy.mesh != girl.mesh, "two seat variants")
		if boy == null or girl == null: return
		_check(boy.mesh.get_surface_count() == 1 and girl.mesh.get_surface_count() == 1, "seat batches")
		for bit in [1, 2, 4]:
			var prop := StudentAvatar._prop(bit)
			var part := prop.get_child(0) as MeshInstance3D
			_check(part != null and part.mesh != null and (part.mesh is ArrayMesh) == (level >= 2), "held prop")
			prop.free()
		var desk := SchoolObjectModels.raw_mesh("torch")
		_check(desk != null, "world object")
		if level == 1:
			low = boy.mesh
			stock = desk
		elif level == 2:
			fine = boy.mesh
			selected = desk
			_check(low == fine and stock != selected, "stale fine meshes")
		elif level == 0:
			_check(boy.mesh.resource_path == low.resource_path and desk == stock, "stale low meshes")
		elif level == 3:
			_check(boy.mesh.resource_path == fine.resource_path and desk == selected, "stale high meshes")
		for id: String in StudentCast.IDS:
			var card := CampusData.portrait(id)
			_check(card != null and card.resource_path.contains("/approved/"), "portrait " + id)
		boy.free()
		girl.free()
	print("TIER SWITCH 1 2 0 3")


func _review() -> void:
	CampusData.tier = 2
	CampusData.selected_model_detail = 2
	if OS.get_cmdline_user_args().has("--missing-lin"):
		var fresh := StudentAvatar.new()
		root.add_child(fresh)
		fresh.dress("lin")
		_check(fresh._model == null, "missing actor must not load a retired mesh")
		_check(CampusData.portrait("lin") == null, "missing portrait")
		fresh.free()
		print("MISSING LIN failures=", errors.size())
		quit(0 if errors.is_empty() else 1)
		return
	_actors()
	for id: String in ["lin", "shen", "qiao", "xu", "class_boy", "class_girl", "teacher"]:
		_pose(id)
	print("MATERIAL SPECULAR ", gloss_samples)
	for id: String in StudentCast.IDS:
		for side: String in ["L", "R"]:
			var hand := HAND.new()
			root.add_child(hand)
			hand.build(id, side, true)
			_check(hand.skeleton != null and hand.skeleton.get_bone_count() == 18, "hand " + id + side)
			_check(hand._poses.size() >= 12, "hand gestures " + id + side)
			hand.free()
	var finishes := 0
	for letter in "ABCDEFGHIJKLMNOPQ":
		for i in range(1, 10):
			var key := "%s%02d" % [letter, i]
			var mat := ReferenceFinishes.material(key, 2)
			_check(mat != null and mat.albedo_texture != null, "finish " + key)
			finishes += 1
	_swap()
	print("RESULT surfaces=", finishes, " poses=", samples, " failures=", errors.size())
	await process_frame
	quit(0 if errors.is_empty() else 1)
