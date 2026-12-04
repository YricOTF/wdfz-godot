extends "res://tests/support/test_suite.gd"


func test_material_lifecycle() -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(0, 2, 5)
	camera.current = true
	for cycle in 12:
		var view := ClassmatesView.new()
		root.add_child(view)
		view.build(CampusData.layout("teach1"), [Vector2i(8, 8), Vector2i(9, 8)])
		var shared := (view.figures[0].actor as OtherworldFigure).face.get_active_material(0) as BaseMaterial3D
		var other := (view.figures[1].actor as OtherworldFigure).face.get_active_material(0)
		check(shared != null and shared.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and shared == other,
			"the two desks share the opaque surface of their faces")
		view.set_normal(true)
		for data: Dictionary in view.figures: view._pose(data,"person")
		await _frames(1)
		check(view.figures.all(func(d: Dictionary) -> bool: return d.civilian.visible and not d.actor.visible),"new poses respect the ordinary opening classroom")
		view.set_normal(false)
		for data: Dictionary in view.figures: view._pose(data,"sit")
		await _frames(1)
		check(view.figures.all(func(d: Dictionary) -> bool:
			return d.actor.visible and d.civilian == null and d.actor.face.get_active_material(0) == shared and d.actor.animation == null),
			"reseated witnesses reuse the material and need no skeleton")
		view.queue_free()
		await _frames(2)
	camera.queue_free()
	await _frames(2)

func test_otherworld() -> void:
	var view:=ClassmatesView.new()
	root.add_child(view)
	var room:=CampusData.layout("teach1")
	view.build(room,[Vector2i(48,8),Vector2i(49,8),Vector2i(12,8)])
	var observer: OtherworldFigure=view.figures[0].actor
	var far: OtherworldFigure=view.figures[2].actor
	var listener: Node3D=view.figures[0].node
	var me:=CampusGeometry.tile_center(room,49,9)
	var player:=CampusGeometry.to_scene(room,me)
	var base:=listener.transform
	var sounds:=[]
	view.room_sound.connect(func(cue: String,_pos: Vector3) -> void: sounds.append(cue))
	for i in 210: view._faces(.1,me,player,0,false,false)
	check(sounds.size()>=1 and sounds.size()<=2,"near classroom movements share a sound cooldown")
	for i in 12: view._faces(.1,me,player,65,true,false)
	check(absf(observer.face.rotation.y)>.4 and far.face.rotation.is_zero_approx() and listener.transform==base,"heads can track nearby players while the body and other classrooms stay put")
	check(view.figures[0].actor.face.mesh!=view.figures[1].actor.face.mesh and observer.animation==null,"seated students have two shared face variants and no per-seat animation mixer")
	for i in 40: view.advance(.1,me,55,null,false,false,null)
	var staff: OtherworldFigure = view.figures.back().actor
	var target := Vector3(player.x,0,player.y)-staff.global_position
	check((-staff.global_basis.z).dot(target.normalized())>.95,"the teacher turns towards the student after leaving the lectern stance")
	view.set_normal(true)
	var heard:=sounds.size()
	for i in 200: view._faces(.1,me,player,80,true,false)
	check(sounds.size()==heard and not observer.visible and observer.face.rotation.is_zero_approx(),"the normal classroom does not run otherworld sounds or poses")
	view.free()
	var pat:=OtherworldFigure.make("patroller")
	root.add_child(pat)
	pat.patrol_pose(2,0,"search")
	var searching:=pat.face.rotation
	pat.patrol_pose(1,.09,"chase")
	check(absf(searching.y)>.6 and absf(pat.face.rotation.y)<.03 and pat.face.rotation.x<-.15 and pat.animation.current_animation=="walk","search sweeps, pursuit fixes the gaze and legs still follow distance")
	pat.free()


func fixture() -> Dictionary:
	var bytes := FileAccess.get_file_as_bytes("res://tests/fixtures/classmates-reference.json.gz")
	return JSON.parse_string(bytes.decompress_dynamic(16*1024*1024,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())

func compare(view: ClassmatesView, sample: Array, label: String) -> void:
	check(view.figures.size()==sample.size(),label+" figure count including teacher")
	var mismatch := ""
	for i in mini(view.figures.size(),sample.size()):
		var d: Dictionary = view.figures[i]
		var figure: Node3D = d["node"]
		var ref: Dictionary = sample[i]
		var expected := Vector3(ref["p"][0],ref["p"][1],ref["p"][2])
		if figure.position.distance_to(expected)>.0003 or absf(wrapf(figure.rotation.y-float(ref["yaw"]),-PI,PI))>.0003 or d["kind"]!=ref["kind"] or figure.visible!=ref["visible"] or absf(float(d["standing"])-float(ref["standing"]))>.00001:
			mismatch = "%s figure %d: %s / %s, yaw %f / %f, pose %s / %s" % [label,i,figure.position,expected,figure.rotation.y,ref["yaw"],d["kind"],ref["kind"]]
			break
	check(mismatch.is_empty(),mismatch)

func test_original_motion() -> void:
	var source := fixture()
	var mates := ClassmatesModule.new(CampusData.rooms())
	mates.set_seed(source["seed"])
	var room: Dictionary = CampusData.rules().room("teach1")
	var player := Vector2(source["player"][0],source["player"][1])
	for scenario: Dictionary in source["frames"]:
		var view := ClassmatesView.new()
		root.add_child(view)
		view.build(room,mates.layout("teach1")["seats"])
		compare(view,scenario["initial"],"initial original chairs")
		# Navigation tie-breaking is engine-specific. Feed the original path here to
		# isolate the frame integrator; actual native navigation is exercised below.
		if scenario["context"].get("bell",false):
			for i in view.figures.size():
				view.figures[i]["path"] = scenario["frames"][0]["figures"][i]["path"]
		mates.reset()
		var frame := 0
		for sample: Dictionary in scenario["frames"]:
			while frame<int(sample["frame"]):
				var context: Dictionary = scenario["context"]
				if frame>=90 and context.has("after"): context = context["after"]
				mates.tick("teach1",player,context["viol"],false)
				view.advance(1.0/60,player,context["viol"],mates.state.get("door"),context.get("stare",false),context.get("bell",false),null)
				frame += 1
			compare(view,sample["figures"],"original %s frame %d" % [scenario["context"],frame])
		view.queue_free()
		await _frames(2)

func test_departure_navigation() -> void:
	var nav := CampusData.patrol_nav()
	var mates := ClassmatesModule.new(CampusData.rooms())
	mates.set_seed("classroom-reference")
	for floor_i in range(1,6):
		var id := "teach%d" % floor_i
		var room: Dictionary = CampusData.rules().room(id)
		var view := ClassmatesView.new()
		root.add_child(view)
		view.build(room,mates.layout(id)["seats"])
		var snapshot := mates.capture().duplicate(true)
		for _i in 3600: view.advance(1.0/60,Vector2.ZERO,0,null,false,true,nav)
		var arrived := true
		for d: Dictionary in view.figures:
			if d["teacher"]: continue
			arrived = arrived and not (d["node"] as Node3D).visible and d["path"] != null and not (d["path"] as Array).is_empty()
		check(arrived,"all students follow native paths to the stairs on "+id)
		view.advance(0,Vector2.ZERO,0,null,false,false,nav)
		var restored := true
		for d: Dictionary in view.figures:
			var f: Node3D = d["node"]
			restored = restored and f.visible and Vector2(f.position.x,f.position.z).is_equal_approx(d["home"]) and d["kind"]==("teacher" if d["teacher"] else "sit")
		check(restored and same_json(snapshot,mates.capture()),"bell cancellation restores chairs without changing saved occupancy")
		view.queue_free()
		await _frames(2)

func test_app() -> void:
	var app: GameApp = APP.instantiate()
	app.saves = SaveStore.new(_test_path.get_base_dir()+"/classroom/slot.json")
	app.settings = GameSettings.new(_test_path.get_base_dir()+"/classroom-settings.json")
	root.add_child(app)
	await _frames(2)
	app.wuda_roll = func() -> float: return 1
	app.start_new_game("hard","none","xu")
	app.set_physics_process(false)
	app.set_process(false)
	app.player.set_physics_process(false)
	if DisplayServer.get_name() != "headless":
		app._play_opening()
		check(is_instance_valid(app._mates_nodes) and app._opening_cut._mates.size()==app.classmates().layout("teach1")["seats"].size(),"real new-game opening builds its classmates before taking camera ownership")
		check(app._opening_cut._me.character=="xu" and app._opening_cut._teacher.character=="teacher","opening uses the selected student and a separate faculty model")
		app._opening_cut.end(true)
		await _frames(2)
		app.player.set_physics_process(false)
	app._classmates_step(0)
	check(is_instance_valid(app._mates_nodes.teacher),"own classroom keeps the original teacher")
	var view := app._mates_nodes
	var own_class := "teach1:3"
	var pupils := view.figures.filter(func(d: Dictionary) -> bool: return (d.node as Node3D).get_meta("cls") == own_class)
	var absences := app.atmos().seats
	var class_key := "%d:%s" % [app.school().day, own_class]
	absences[class_key] = 2
	app._classmates_step(0)
	check(not pupils[2].node.visible and pupils[1].node.visible, "the missing pupil follows the original seating order")
	absences[class_key] = 1
	app._classmates_step(0)
	check(pupils[2].node.visible and not pupils[1].node.visible, "moving the empty seat restores its previous occupant")
	var old_phase: String = app.broadcast().b.phase
	app.broadcast().b.phase = "bell"
	app._classmates_step(0)
	app.broadcast().b.phase = old_phase
	app._classmates_step(0)
	check(not pupils[1].node.visible and pupils[2].node.visible, "the bell returns classmates to the same occupied and missing seats")
	absences.erase(class_key)
	app._classmates_step(0)
	check(pupils[1].node.visible, "clearing an absence shows the pupil again")
	app.school().viol = 75
	for _i in 90: app._classmates_step(1.0/60)
	check(view.figures[0]["kind"]=="person","real rule state drives standing figures")
	var before := app.session.capture(app.player.capture_pose()).duplicate(true)
	var seat := app.school().name_card_seat()
	view.show_seat_witness(seat, "xu", CampusGeometry.tile_center(view.room, 48, 11), 5.0)
	var double: Node3D = view._echoes[seat].node
	var card_pose := view._card.transform
	var double_pose := double.transform
	var cut := OpeningCut.new()
	app.add_child(cut)
	cut.begin(app._campus_world(),CampusData.rules().room("teach1"),app.player,app.ui,false,app.session.character_id)
	cut.set_process(false)
	var witness: Dictionary = view.figures[0]
	check(witness.civilian.visible and not witness.actor.visible,"the ordinary opening keeps otherworld faces out of sight")
	check(view.normal and not view.teacher.visible,"full opening uses normal classmates and only one teacher")
	check(cut._me.character=="xu" and cut._me.clip=="sit" and cut._teacher.animation.has_animation("read"),"opening actors are dressed and posed for this run")
	cut._apply(.75)
	var seated := view.figures.filter(func(figure: Dictionary) -> bool: return not figure.teacher)
	check(cut._mates.map(func(mate: Dictionary) -> Node3D: return mate.node) == seated.map(func(figure: Dictionary) -> Node3D: return figure.node), "only occupied student seats receive classroom choreography")
	check(view._card.transform.is_equal_approx(card_pose) and double.transform.is_equal_approx(double_pose), "the desk card and summoned witness keep their own poses throughout the opening")
	check(not cut._me.visible,"the cinematic body is gone before first-person handover")
	check(witness.actor.visible and not witness.civilian.visible and cut._other_teacher.visible and not cut._teacher.visible,"the flip reveals the articulated students and lectern teacher together")
	check(not view.normal,"opening hands the classroom to its otherworld cast")
	cut.cancel()
	check(view.teacher.visible and not view.normal and same_json(before,app.session.capture(app.player.capture_pose())),"opening cancellation restores figures without changing the run")
	cut.queue_free()
	app.return_to_menu()
	check(not is_instance_valid(app._mates_nodes),"menu releases classroom presentation")
	# Compare the original formation at the same moments on today's path to the north gate.
	app.start_new_game("hard","none")
	var bell := app.broadcast()
	bell._start_bell()
	var gathering := bell.crowd()
	app.travel("out",_campus_pose(null,Vector2(gathering.x, gathering.y),gathering.angle),false)
	await _frames(3)
	var crowd := DepartingCrowd.new()
	app._campus_world().add_child(crowd)
	for sample: Dictionary in fixture()["crowd"]:
		var original: Dictionary = sample.p
		bell.b.bell = original.left
		var current := bell.crowd()
		crowd.update(current, Callable(), bell.crowd)
		var heading := Vector2.from_angle(float(current.angle))
		var turn := float(current.angle) - float(original.angle)
		var from := CampusGeometry.to_scene(null,Vector2(original.x, original.y))
		var to := CampusGeometry.to_scene(null,Vector2(current.x, current.y))
		var equal := true
		for i in crowd.people.size():
			var ref: Dictionary = sample["figures"][i]
			var place := to + (Vector2(ref.p[0], ref.p[2]) - from).rotated(turn)
			var p := Vector3(place.x, ref.p[1], place.y)
			var actual := crowd.people[i].position
			if original.left == BroadcastModule.BELL_SECONDS:
				equal = equal and actual.distance_to(p) < .0001
			if crowd.blocked(CampusGeometry.to_world(null, p.x, p.z)):
				# Keep the same place in the procession when a present-day campus prop blocks an old lane.
				var shift := Vector2(actual.x - p.x, actual.z - p.z)
				equal = equal and shift.length() < 1.4 and absf(shift.dot(heading)) < .0001
			else:
				equal = equal and actual.distance_to(p) < .0001
			equal = equal and crowd.people[i].visible and not crowd.blocked(CampusGeometry.to_world(null, actual.x, actual.z))
			equal = equal and absf(actual.y - p.y)<.0001 and absf(wrapf(crowd.people[i].rotation.y - (float(ref.yaw) - turn),-PI,PI))<.0001
		check(equal,"original sixteen students, spacing, collision fallback, bob and facing at "+str(sample["p"]["left"]))
	# The last pair rounds the new guard post on its own part of the route.
	for left: float in [15.5, 15.4]:
		bell.b.bell = left
		app._show_crowd(bell)
		var actual := app._crowd_nodes
		var last := bell.crowd(7 * 5.5)
		var cross_lane := Vector2(-sin(last.angle),cos(last.angle)) * 3.1
		for last_student in [14,15]:
			var actor := actual.people[last_student]
			var place := CampusGeometry.to_world(null, actor.position.x, actor.position.z)
			var spot := Vector2(last.x,last.y) + cross_lane * (-1 if last_student==14 else 1)
			check(actor.visible and not actual.blocked(place) and place.distance_to(spot) < .001,
				"the last pair stays visible in its own lanes around the north gate guard post")
	app.queue_free()
	await _frames(3)
