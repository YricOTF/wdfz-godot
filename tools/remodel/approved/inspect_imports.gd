extends SceneTree
## Physical GLB inventory. Render imported meshes in bind pose, splitting the
## object libraries and the two co-located seated models into individual views.
var camera := Camera3D.new()
var count := 0
var out: String
var failed := false
var sweep := false


func _initialize() -> void:
	call_deferred("_run")


func _sweep(label: String, center: Vector3, extent: float) -> void:
	const N := 160
	var line := Image.create_empty(24*N,N,false,Image.FORMAT_RGB8)
	var angle := 0
	var base := Vector3(0,0,-1)
	if label.contains("props") or label.contains("gesture_objects") or label.contains("architecture") or label.begins_with("base-q"): base = Vector3(0,.42,1)
	elif label.begins_with("base-fx-"): base = Vector3.BACK
	elif label.contains("hands"): base = Vector3(0,.7,-1)
	camera.near = extent*.01
	camera.far = extent*5.0
	camera.size = extent*1.02
	for yaw in range(-90,270,15):
		camera.position = center + base.normalized().rotated(Vector3.UP, deg_to_rad(float(yaw)))*extent*2
		camera.look_at(center)
		camera.reset_physics_interpolation()
		await process_frame
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		frame.convert(Image.FORMAT_RGB8)
		line.blit_rect(frame,Rect2i(0,0,N,N),Vector2i(angle*N,0))
		angle += 1
	if line.save_jpg(out.path_join(label+".jpg"),.96) != OK: failed = true
	print("SWEEP ",label," x", angle)
	count += 1


func _shot(label: String, parts: Array[MeshInstance3D]) -> void:
	var bounds := AABB()
	for part in parts:
		var box: AABB = part.global_transform * part.get_aabb()
		bounds = box if not bounds.has_surface() else bounds.merge(box)
	if not bounds.is_finite() or not bounds.has_surface():
		push_error("Empty mesh: " + label)
		failed = true
		return
	var center := bounds.get_center()
	var extent := bounds.size.length()
	if sweep:
		await _sweep(label, center, extent)
		return
	var direction := Vector3(.42, .16, -1)
	if label.begins_with("props"):
		direction = Vector3(.46, .53, 1)
	elif label.begins_with("hands"):
		direction = Vector3(-.6, .86, -1)
	camera.position = center + direction.normalized() * extent * 2
	camera.look_at(center)
	camera.reset_physics_interpolation()
	camera.near = extent * .01
	camera.far = extent * 5
	var facing: AABB = camera.global_transform.affine_inverse() * bounds
	camera.size = maxf(facing.size.x, facing.size.y) * 1.09
	await process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	if frame.save_png(out.path_join(label + ".png")) != OK:
		failed = true
	count += 1


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or not args[0].is_absolute_path():
		push_error("Supply an absolute output directory after --")
		quit(2)
		return
	out = args[0]
	sweep = args.has("--rotations")
	DirAccess.make_dir_recursive_absolute(out)
	CampusData.selected_model_detail = 2
	CampusData.tier = 2
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = Vector2i(160,160) if sweep else Vector2i(512, 512)
	root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	root.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("282b30")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = .68
	camera.environment = env
	for pair: Array in [[Vector3(-32,142,0),.8], [Vector3(-20,-110,0),.25], [Vector3(-30,25,0),.55]]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = pair[0]
		light.light_energy = pair[1]
		root.add_child(light)
	var catalogue := CampusData.EXTENDED_MODELS.duplicate()
	if sweep:
		var groups := ["hands", "props", "figures", "fx", "architecture"]
		for q in 5: groups.append("anomalies/falling/q%d" % q)
		for group in groups:
			var folder := "res://assets/campus/" + str(group) + "/"
			for path in DirAccess.get_files_at(folder):
				if path.ends_with(".glb"): catalogue["base/"+str(group)+"/"+path] = folder + path
	for key: String in catalogue:
		var path: String = catalogue[key]
		var base := key.begins_with("base/")
		var scene := CampusData.actor_scene(path,false) if base else CampusData.extended_actor_scene(key)
		if scene == null or scene.resource_path != path:
			failed = true
			push_error("Missing approved scene: " + key)
			continue
		var instance := scene.instantiate() as Node3D
		# The Godot importer recognizes the _vehicle suffix as a
		# VehicleBody3D. Prevent the catalogue from falling between shots.
		if instance is RigidBody3D:
			(instance as RigidBody3D).freeze = true
		for body: RigidBody3D in instance.find_children("*", "RigidBody3D", true, false):
			body.freeze = true
		root.add_child(instance)
		for player: AnimationPlayer in instance.find_children("*", "AnimationPlayer", true, false):
			player.stop()
		await process_frame
		var group := path.get_base_dir().get_base_dir().get_file()
		if base: group = path.get_base_dir().get_file()
		var name := path.get_file().get_basename()
		var label := ("base-" if base else "") + group + "-" + name
		var parts: Array[MeshInstance3D] = []
		# GLES queries surface dependencies while detaching the last instance.
		var retained: Array[Material] = []
		var split := group == "architecture" or (group == "props" and (not base or name in ["garage_vehicle","school_fixtures","school_objects"])) or name in ["classmates", "gesture_objects"]
		for node: MeshInstance3D in instance.find_children("*", "MeshInstance3D", true, false):
			if group == "characters":
				RenderMaterials.apply_character_palette(node.mesh)
			parts.append(node)
			node.visible = not split
			for i in node.mesh.get_surface_count():
				var material := node.mesh.surface_get_material(i) as BaseMaterial3D
				if material == null: continue
				if group == "props" and material.resource_name.begins_with("Finish_"):
					var code := material.resource_name.trim_prefix("Finish_")
					var finish := SchoolObjectModels.finish(code, 2, true, true)
					retained.append(finish)
					node.set_surface_override_material(i, finish)
				elif node.mesh.surface_get_format(i) & Mesh.ARRAY_FORMAT_COLOR:
					material.vertex_color_use_as_albedo = true
		if split:
			for part in parts:
				if part.name == &"anniversary_cloth":
					var banner := DayBanner.new()
					root.add_child(banner)
					var fabric := StandardMaterial3D.new()
					fabric.albedo_texture = await banner.texture()
					fabric.cull_mode = BaseMaterial3D.CULL_DISABLED
					fabric.roughness = 1.0
					retained.append(fabric)
					part.material_override = fabric
					banner.free()
				part.show()
				await _shot(label + "-" + String(part.name), [part])
				part.hide()
		else:
			await _shot(label, parts)
		instance.free()
		retained.clear()
	print("Imported GLBs ", catalogue.size(), ", views ", count)
	quit(1 if failed or count < CampusData.EXTENDED_MODELS.size() else 0)
