extends "res://tests/support/test_suite.gd"
## All 3D appearances use the reviewed bodies even when they are tinted.
func test_figures() -> void:
	for kind: String in FigureModel.ROLES:
		var node := FigureModel.make(kind, Color("#465353"), true, 1.0, Color.BLACK, true, false, null, kind != "sit")
		var actor := node.get_child(0) as OtherworldFigure
		check(actor != null and actor.get_child(0).scene_file_path.contains("/approved/"), "approved silhouette " + kind)
		var bounds := FigureModel._extent(FigureModel.ROLES[kind])
		check(is_equal_approx(actor.scale.y * bounds.y, FigureModel.height(kind)) and is_zero_approx(actor.position.y + bounds.x*actor.scale.y),
			"the new mesh preserves feet and scripted height " + kind)
		check(actor.scale.is_equal_approx(Vector3.ONE*actor.scale.y) and actor.face.mesh != null, "undistorted new face " + kind)
		if kind != "sit":
			FigureGait.step(node,.12,.12)
			check(actor.animation != null and actor.animation.current_animation == "walk", "shared gait " + kind)
		for part: MeshInstance3D in actor.find_children("*", "MeshInstance3D", true, false):
			var tint := part.material_override as StandardMaterial3D
			check(tint != null and tint.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED and tint.albedo_color == Color("#465353"), "preserved shadow tint " + kind)
		node.free()
	var patrol := OtherworldFigure.make("patroller")
	check(patrol.get_child(0).scene_file_path == CampusWorld.PATROL_FIGURE and patrol.face.mesh != null and patrol.animation != null, "patrol uses the same rig as the preloader")
	patrol.free()


func test_dressed() -> void:
	var coat := DeathShots._hanging_coat()
	check(coat != null and coat.get_surface_count() >= 2 and coat == DeathShots._hanging_coat(), "the coat is extracted once from the new uniform")
	# The cinematic body uses the same clothing and rig as the pupils in the classroom.
	var shots := DeathShots.new(null)
	shots.root = Node3D.new()
	var actor := shots._fig(Vector3.ZERO, "person", 1.0, Color("11141a"), {"tone": DeathShots.SKIN})
	var body := actor.get_node("Body") as OtherworldFigure
	var clothes := body.find_child("Uniform", true, false) as MeshInstance3D
	var labels: Array[String] = []
	if clothes != null:
		for i in clothes.mesh.get_surface_count():
			labels.append(clothes.get_active_material(i).resource_name)
	var base := OtherworldFigure.DIRECTORY % "person"
	var expected := ["Worn wool and hardware", "Weathered fabric", "Scuffed soles and uppers", "Fractured ash skin"]
	if CampusData.actor_key(base) != base:
		expected = ["Frayed warp", "X05 Weathered fabric", "X05 Scuffed soles and uppers", "X05 Fractured ash skin"]
	check(labels == expected,
		"the staged pupil has separate jacket, trousers, footwear and skin materials (%s)" % [labels])
	var head := actor.get_meta("head") as Node3D
	var joint := head.get_parent() as BoneAttachment3D
	check(body.animation != null and joint != null and joint.bone_name == "Head" and body.face.get_parent() == head and body.face.mesh != null,
		"the rig drives one modeled face through the cinematic head pivot")
	shots.root.free()
	DeathShots.clear_cache()
