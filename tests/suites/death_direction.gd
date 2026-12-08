extends "res://tests/support/test_suite.gd"

func test_sheets() -> void:
	var identities := {}
	var budget := {"strong":0,"soft":0,"quiet":0}
	var sounds: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(AudioFx.INDEX)).sfx
	var entries: Array = CampusData.archive().deaths.duplicate()
	entries.append(ArchiveFlow.KNOCK)
	for entry: Dictionary in entries:
		var id := DeathCG.resolve(String(entry.id),String(entry.fx))
		check(DeathSceneCatalog.DIRECTION.has(id) and not identities.has(id),"unique live direction "+id)
		identities[id] = true
		check(DeathSceneCatalog.PRECUE.has(entry.id),"earned source has its signal "+id)
		var beats: Dictionary = DeathSceneCatalog.BEATS[id]
		budget[beats.budget] += 1
		check((beats.jolt < 0) == (beats.budget == "quiet"),"one budgeted impact "+id)
		for prior in 4:
			var expected := "short" if id != "patrol" and prior >= 3 else "full"
			check(DeathSceneCatalog.variant_for(id, prior) == expected, "live death variant %s at count %d" % [id, prior])
			check(DeathSceneCatalog.variant_for(id,prior,true)=="full","archives always run full "+id)
		for at: float in [.15,.8,1.55]:
			var here := DeathSceneCatalog.sample_time(id,at,"short")
			var phase := String(DeathSceneCatalog.beat(id,here).name)
			check(phase==("omen" if at<.6 else ("loss" if at<1.2 else "coda")),"short selects exact authored segment "+id)
	check(identities.size() == 29 and budget == {"strong": 9, "soft": 11, "quiet": 9},
		"29 causes share the authored impact budget")
	check(DeathSceneCatalog.SHORT_SECONDS<=2.4 and DeathSceneCatalog.PREVIEW_FAMILIES.size()==20,"short timing and legacy catalogue")
	for id: String in DeathCG.CAUSES:
		var end := 0.
		var beats: Dictionary = DeathSceneCatalog.BEATS[id]
		for name: String in DeathSceneCatalog.PHASES:
			var span: Array = beats[name]
			check(is_equal_approx(span[0],end) and span[1]>end and DeathSceneCatalog.beat(id,lerpf(span[0],span[1],.5)).name==name,"ordered complete beat "+id)
			end = span[1]
		check(is_equal_approx(end,1),"final beat ends at one "+id)
		var sound_at := -1.
		for row: Array in DeathCueSheet.script_for(id):
			check(sounds.has(row[1]) and row[0]>=sound_at,"valid ordered sound cue "+id)
			sound_at = row[0]

func test_camera_and_restoration() -> void:
	var site := Node3D.new()
	root.add_child(site)
	var world := Node3D.new()
	site.add_child(world)
	var player: PlayerController = preload("res://game/presentation/actors/player.tscn").instantiate()
	site.add_child(player)
	player.enabled = false
	player.set_physics_process(false)
	var options := GameSettings.new()
	options.set_value("shake",0)
	options.set_value("distortion",0)
	options.set_value("reduce_flash",1)
	var before := player.camera.transform
	var fov := player.camera.fov
	var pose := player.capture_pose()
	var seen := []
	var cg := DeathCG.new()
	site.add_child(cg)
	cg.options = options
	cg.character = "qiao"
	cg.sound_output = func(id: String,_opts: Dictionary) -> void: seen.append(id)
	for cause: String in ["patrol","mirror","trash","garage","campus_fall"]:
		for stop: float in [0,.5,1]:
			seen.clear()
			var duration := DeathCG.duration(cause,1)
			cg.begin_live(cause,player,world,null,duration,true,"full")
			cg.update(duration*.57)
			var camera := player.camera.transform
			var heard := seen.size()
			cg.update(duration*.3)
			cg.update(duration*.57)
			check(player.camera.transform.is_equal_approx(camera) and heard==seen.size(),"scrubbing is silent and repeatable "+cause)
			check(is_zero_approx(player.camera.rotation.z) and is_equal_approx(player.camera.fov,fov),"accessible camera "+cause)
			if cause=="mirror":
				var body := cg.shots.p.get("reflection") as DeathDouble
				check(body!=null and body.character=="qiao" and body.find_children("*","CollisionObject3D",true,false).is_empty(),"local collision-free selected double")
			cg.update(duration*stop)
			cg.finish()
			check(cg.F==null and before.is_equal_approx(player.camera.transform) and same_json(pose,player.capture_pose()) and world.visible,"complete cancellation "+cause)
	var space := player.get_world_3d().direct_space_state
	var exclude: Array[RID] = [player.get_rid()]
	for feet: Vector3 in [Vector3.ZERO,Vector3(0,4,0),Vector3(7,-2,0),Vector3(-3,7,4),Vector3(4,0,9)]:
		var site_eye := Transform3D(Basis(),feet+Vector3.UP*1.65)
		var target := feet+Vector3.UP*.72
		var result := DeathAftermath.place(site_eye,target,space,exclude)
		check(not result.is_empty() and result.camera.origin.distance_to(target)>=1.6 and space.intersect_ray(PhysicsRayQueryParameters3D.create(result.camera.origin,target,1,exclude)).is_empty(),"verified coda line of sight")
	var wall := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3.ONE*10
	collision.shape = box
	wall.add_child(collision)
	site.add_child(wall)
	await physics_frame
	await physics_frame
	check(DeathAftermath.place(Transform3D.IDENTITY,Vector3.UP,space,exclude).is_empty(),"unusable physical site falls back to black")
	site.queue_free()
	await _frames(2)

func test_archive_omen() -> void:
	var app: GameApp = APP.instantiate()
	app.saves = SaveStore.new(_test_path.get_base_dir()+"/death-omen/slot.json")
	app.settings = GameSettings.new(app.saves.side_path("settings.json"))
	root.add_child(app)
	await _frames(2)
	# Opening the menu normally restarts its ambient mix. Keep the live clock
	# stationary to measure the replay's own effects on the gameplay RNG.
	app.set_physics_process(false)
	var flow := app.archive_flow
	var snapshots := preload("res://tests/suites/archive.gd").new(_runner)
	var entries: Array = CampusData.archive().deaths.duplicate()
	entries.append(ArchiveFlow.KNOCK)
	for entry: Dictionary in entries:
		check(not flow.play(entry.id,true),"an unopened record cannot expose its omen: "+String(entry.id))
	flow.rules.grant(["patrol",ArchiveFlow.KNOCK.id])
	check(not flow.play("patrol",true) and not flow.play(ArchiveFlow.KNOCK.id,true),"a direct grant has no witnessed omen")
	for entry: Dictionary in CampusData.archive().deaths:
		flow.rules.record(entry.id,entry.fx,false,false,null,1780000000000)
	app._write_side("rules_records.json",{"rules.h.reply":{"at":1780000000000,"ver":"1.0.0"}})
	flow.store.write(flow.rules)
	var bytes := snapshots.files(app.saves.path.get_base_dir())
	var original_pose := app.player.capture_pose().duplicate(true)
	var original_audio := app.audio._rng.state
	for entry: Dictionary in entries:
		var id := String(entry.id)
		app.ui.archive_omen_requested.emit(id)
		var stage := flow.stage
		check(is_instance_valid(stage) and flow.active(),"the actual archive button opens "+id)
		if not is_instance_valid(stage): continue
		stage.set_process(false)
		await _frames(2)
		stage.death.update(0)
		var cause := DeathCG.resolve(id,entry.fx)
		var onsite := DeathSceneCatalog.uses_live_world(cause)
		var world := stage.router.world_instance() as CampusWorld
		var seconds := ArchiveStage.seconds_for(entry)*float(DeathSceneCatalog.BEATS[cause].omen[1])
		check(world.scene_id==entry.stage and world.has_node("Model")==onsite and world.has_node("Collision")==onsite,"source uses its own map geometry during the omen: "+id)
		if onsite and not String(DeathSceneCatalog.BEATS[cause].aftermath).is_empty():
			check(_clear_archive_coda(stage),"the settled room has a clear physical coda or a black fallback: "+id)
		check(stage.player!=app.player and app.session==null and is_equal_approx(stage.duration,seconds) and stage.death.variant=="full","only the first beat is scheduled in the separate archive world: "+id)
		stage._process(seconds-.01)
		check(flow.active(),"the full omen remains visible before the beat boundary: "+id)
		stage._process(.011)
		check(not flow.active() and app.ui.ach_panel.visible and app.player.camera.current,"the first beat returns directly to the archive: "+id)
		await _frames(1)
		check(same_json(app.player.capture_pose(),original_pose),"replay preserves the live pose: "+id)
		check(app.audio._rng.state==original_audio,"replay preserves the gameplay audio RNG: "+id)
		check(snapshots.files(app.saves.path.get_base_dir())==bytes,"replay preserves every profile file: "+id)
	app.queue_free()
	await _frames(2)

func _clear_archive_coda(stage: ArchiveStage) -> bool:
	var shot := stage.death.shots as DeathInPlace
	if shot._placement.is_empty(): return not is_instance_valid(shot._coda) or not shot._coda.visible
	var eye: Vector3 = shot._placement.camera.origin
	var target: Vector3 = shot._placement.focus
	var exclude: Array[RID] = [stage.player.get_rid()]
	var ray := PhysicsRayQueryParameters3D.create(eye,target,1,exclude)
	ray.hit_from_inside = true
	var lens := SphereShape3D.new()
	lens.radius = .15
	var occupancy := PhysicsShapeQueryParameters3D.new()
	occupancy.shape = lens
	occupancy.transform = Transform3D(Basis.IDENTITY,eye)
	occupancy.collision_mask = 1
	occupancy.exclude = exclude
	var space := stage.player.get_world_3d().direct_space_state
	return eye.distance_to(target)>=1.6 and space.intersect_shape(occupancy,1).is_empty() and space.intersect_ray(ray).is_empty()
