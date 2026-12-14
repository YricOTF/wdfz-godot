extends "res://tests/support/test_suite.gd"
## Independent Web frame captures, adjusted only for FigureModel's -Z front.

func original_frames() -> Dictionary:
	var data := FileAccess.get_file_as_bytes("res://tests/fixtures/world_people-reference.json.gz")
	return JSON.parse_string(data.decompress_dynamic(4*1024*1024,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())

func v3(p: Array) -> Vector3:
	return Vector3(p[0],p[1],p[2])

func material(fig: Node3D) -> StandardMaterial3D:
	return fig.find_children("*","MeshInstance3D",true,false)[0].material_override

func appearance(fig: Node3D, old: Dictionary) -> void:
	var actor := fig.get_child(0) as OtherworldFigure
	var role := "corridor" if old["kind"] == "tall" else String(old["kind"])
	var asset := "res://assets/campus/figures/otherworld/approved/" + role + ".glb"
	check(actor != null and actor.get_child_count() > 0 and actor.get_child(0).scene_file_path == asset
		and fig.scale.distance_to(v3(old["scale"])) < .00001, "approved %s body and original scale" % role)
	var mat := material(fig)
	check(mat.albedo_color.is_equal_approx(Color(old["color"])) and (mat.shading_mode==BaseMaterial3D.SHADING_MODE_UNSHADED)==old["unlit"] and mat.disable_fog==not old["fog"] and mat.vertex_color_use_as_albedo==old["vertexColors"],"original colour, lighting, fog and vertex tint flag")
	if old["emission"]!=null:
		check(mat.emission_enabled and mat.emission.is_equal_approx(Color(old["emission"])),"original faint emissive silhouette")

func transform_matches(fig: Node3D, old: Dictionary, shift: Vector3 = Vector3.ZERO) -> void:
	check(fig.position.distance_to(v3(old["p"]) + shift)<.0001,"original formation at the current campus location")
	var facing := Vector3(sin(old["yaw"]),0,cos(old["yaw"]))
	check((-fig.basis.z).normalized().distance_to(facing)<.00001,"original facing after +Z to -Z model conversion")

func test_app() -> void:
	var old := original_frames()
	var app: GameApp = APP.instantiate()
	app.saves = SaveStore.new(_test_path.get_base_dir()+"/people/slot.json")
	app.settings = GameSettings.new(app.saves.side_path("settings.json"))
	root.add_child(app)
	await _frames(2)
	app.wuda_roll = func() -> float: return 1
	app.start_new_game("hard","none")
	app.set_process(false)
	app.set_physics_process(false)
	app.player.set_physics_process(false)
	app.travel("out",_campus_pose(null,Vector2(1080,900),0),false)
	var visit := app.exchange()
	var layout := CampusData.layout("out")
	var admin: Dictionary = layout["objects"].filter(func(o: Dictionary) -> bool: return o["id"] == "admin")[0]
	var north := Vector2(admin["x"] + admin["w"] * 0.5, admin["y"] - 10.0) * float(layout["SC"]) * CampusGeometry.U2M
	var shift := Vector3(north.x, 0.0, north.y) - v3(old["exchange"][0]["figures"][0]["p"])
	var original_sign: Dictionary = old["sign"]
	var panel_position := v3(original_sign["panel"]["p"]) + shift
	# Check the support in sign-local metres so moving the sign never rounds away its offset.
	var original_panel: Array = original_sign["panel"]["p"]
	var original_post: Array = original_sign["post"]["p"]
	var support := Vector3(float(original_post[0]) - float(original_panel[0]), original_post[1],
		float(original_post[2]) - float(original_panel[2]) - .06)
	for sample: Dictionary in old["exchange"]:
		var path: Dictionary = sample["path"].duplicate(true)
		path["pts"] = path["pts"].map(func(p: Array) -> Vector2: return Vector2(p[0],p[1]))
		visit.s["path"] = path
		visit.s["phase"] = sample["phase"]
		visit.s["prog"] = sample["progress"]
		visit.s["search"] = [{"x":1000,"y":800},{"x":1040,"y":700},{"x":900,"y":500}] if sample["phase"]=="escort" else []
		app._show_visit(visit)
		var sign: Node3D = app._visit_nodes.get_node("ExchangeSign")
		var panel: MeshInstance3D = sign.get_node("Panel")
		var post: MeshInstance3D = sign.get_node("Post")
		var panel_material := panel.material_override as BaseMaterial3D
		var texture := panel_material.albedo_texture
		check(panel.global_position.distance_to(panel_position)<.00001 and (panel.mesh as QuadMesh).size.is_equal_approx(Vector2(original_sign["panel"]["size"][0],original_sign["panel"]["size"][1])),"reception panel keeps its dimensions and follows the administration building")
		check(texture.resource_path=="res://assets/campus/exchange/exchange-sign.png" and texture.get_width()==original_sign["textureSize"][0] and texture.get_height()==original_sign["textureSize"][1],"original multilingual reception canvas")
		check(panel_material.albedo_color.is_equal_approx(Color(original_sign["panel"]["color"])) and panel_material.emission.is_equal_approx(Color(original_sign["panel"]["emission"])) and (panel_material.emission_texture==texture)==original_sign["panel"]["emissionMap"] and panel_material.emission_operator==BaseMaterial3D.EMISSION_OP_MULTIPLY,"reception glow multiplies the original texture instead of adding a white wash")
		check(panel_material.cull_mode==BaseMaterial3D.CULL_DISABLED and not panel_material.disable_fog and post.position.distance_to(support)<.00001 and (post.mesh as BoxMesh).size.is_equal_approx(v3(original_sign["post"]["size"])) and post.position.z+.03<panel.position.z,"original two-sided panel and support behind the printed face")
		for i in 7:
			var fig := app._visit_nodes.get_child(i) as Node3D
			var expected: Dictionary = sample["figures"][i]
			appearance(fig,expected)
			check(fig.visible==expected["visible"],"searchers are visible only during escort")
			if fig.visible: transform_matches(fig, expected, shift if sample["phase"] != "escort" else Vector3.ZERO)
	visit.s["phase"] = "over"
	app._show_visit(visit)
	check(app._visit_nodes==null,"group is removed when the visit is over")
	visit.s["phase"] = "escort"
	app._show_visit(visit)
	var returned_panel := app._visit_nodes.get_node("ExchangeSign/Panel") as Node3D
	check(returned_panel.global_position.distance_to(panel_position)<.00001, "entering the scene during an escort leaves the sign at reception")
	visit.s["phase"] = "over"
	app._show_visit(visit)
	app.travel("admin1",CampusData.rules().default_spawn("admin1"),false)
	for sample: Dictionary in old["gaze"]:
		var room: Dictionary = CampusData.rules().room(sample["room"])
		var win: Dictionary = sample["window"]
		app.player.restore_pose(_campus_pose(room,Vector2(sample["player"][0],sample["player"][1]),0))
		app.gaze().s["ev"] = {"room":sample["room"],"c":win["c"],"r":win["r"]}
		app.gaze().set_context(app._gaze_context())
		var before := app.session.capture(app.player.capture_pose()).duplicate(true)
		app._show_gaze(app.gaze())
		var view := app._gaze_nodes
		check(view != null and view.pupil != null, "the window uses the full modeled pupil")
		if view == null or view.pupil == null: continue
		var body := view.pupil
		var expected_front := Vector3(sin(sample["body"]["yaw"]),0,cos(sample["body"]["yaw"]))
		var window_side := signf(expected_front.z)
		var adjusted_body := v3(sample["body"]["p"]) + Vector3(0, .05, .08 * window_side)
		check((view.transform * body.transform).origin.distance_to(adjusted_body) < .00001,
			"the modeled pupil is grounded and stands behind the original window")
		check((-body.global_basis.z).normalized().distance_to(expected_front)<.00001,"body faces into the room at either outer wall")
		var eye_plane := v3(sample["eyes"]["p"]) - Vector3(0, 0, .142 * window_side)
		var eye := app._campus_world().to_global(Vector3(app.player.position.x, CameraMotion.EYE, app.player.position.z))
		var direction := (eye - view.eyes.global_position).normalized()
		check((view.transform * view.eyes.transform).origin.distance_to(eye_plane) < .00001
			and view.eyes.global_basis.z.normalized().dot(direction) > .99999,
			"the gaze stays near the glass and follows the player at three lateral positions")
		var observer := body.to_local(eye)
		var yaw := clampf(atan2(-observer.x, -observer.z), -.36, .36)
		check(body.face.mesh != null and is_equal_approx(body.face.rotation.y, yaw),
			"the authored head turns towards the observer")
		check(same_json(before,app.session.capture(app.player.capture_pose())),"visual tracking never changes gaze rules or saved player pose")
	app.gaze().s["ev"] = null
	app._show_gaze(app.gaze())
	check(app._gaze_nodes==null,"ended gaze removes both figure and eyes")
	var fake: Dictionary = old["fake"]
	var classroom: Dictionary = CampusData.rules().room(fake["room"])
	app.travel(fake["room"],_campus_pose(classroom,Vector2(fake["player"][0],fake["player"][1]),0),false)
	app.fake_normal().showing = true
	app._fake_people_random.seed = 42
	app._fake_people_step(app.fake_normal(),classroom)
	check(app._fake_people.get_child_count()==4,"the false ending places four figures on open tiles")
	for fig: Node3D in app._fake_people.get_children():
		appearance(fig,fake["figures"][0]["body"])
		var to_player := app.player.position-fig.position
		to_player.y = 0
		check(to_player.length()>=2.2 and to_player.length()<=7.5 and (-fig.basis.z).normalized().dot(to_player.normalized())>.9999,"fake-normal figures face the player at the original range")
	app.fake_normal().showing = false
	app._fake_people_step(app.fake_normal(),classroom)
	check(app._fake_people==null,"figures leave when the false ending closes")
	app.return_to_menu()
	app.queue_free()
	await _frames(3)

func test_inspection_and_checkup() -> void:
	var old := original_frames()
	var world := CampusWorld.new()
	root.add_child(world)
	world.set_process(false)
	world.scene_id = "admin1"
	var sample: Dictionary = old["inspection"]
	var room: Dictionary = CampusData.rules().room("admin1")
	var player_scene := CampusGeometry.to_scene(room,Vector2(sample["player"][0],sample["player"][1]))
	world.set_player_scene(Vector3(player_scene.x,0,player_scene.y))
	var points: Array = sample["points"].map(func(p: Dictionary) -> Array: return [p["x"],p["y"]])
	world.show_silhouettes(points,room,0)
	for i in sample["figures"].size():
		var expected: Dictionary = sample["figures"][i]
		var fig := world._silhouettes.get_child(i) as Node3D
		appearance(fig,expected["body"])
		check(fig.position.distance_to(v3(expected["p"]))<.00001 and (-fig.basis.z).normalized().distance_to(Vector3.BACK)<.00001,"inspection originals stand at the sampled points")
	# Scatter must use the original spawn directions even if a penalized player moved during the check.
	world.set_player_scene(Vector3(200,0,-200))
	world.show_silhouettes([],room,0)
	for frame: Dictionary in sample["frames"]:
		world._process(.2)
		if frame["figures"].is_empty():
			check(world._scatter==null,"inspection scatter finishes after the original 0.8 seconds")
			continue
		for i in frame["figures"].size():
			var fig := world._scatter.get_child(i) as Node3D
			check(fig.position.distance_to(v3(frame["figures"][i]["p"]))<.00001 and absf(material(fig).albedo_color.a-frame["figures"][i]["alpha"])<.00001,"inspection scatter follows original movement and opacity frames")
	world.show_checkup(true,true,"reference")
	for i in old["checkup"].size():
		var fig := world._checkup_queue.get_child(i*2) as Node3D
		appearance(fig,old["checkup"][i])
		transform_matches(fig,old["checkup"][i])
		check((world._checkup_queue.get_child(i*2+1) as CollisionShape3D).shape!=null,"queue retains physical collision with the restored figure")
	check(world.checkup_queue_blocks(),"active queue blocks the corridor")
	world.show_checkup(true,false,"reference")
	check(not world.checkup_queue_blocks() and not world._checkup_queue.visible,"queue removal disables both collision and visible figures")
	world.show_checkup(false,false,"")
	check(not world.checkup_shown(),"ordinary day clears the medical scene")
	world.queue_free()
	await _frames(3)
