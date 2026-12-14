extends "res://tests/support/test_suite.gd"


func test_paper() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 619
	var exam := EntranceExam.new()
	check(not EntranceExam.pending_in({}) and not EntranceExam.pending_in({"modules": []}), "legacy and malformed saves can be presented to the normal loader")
	check(EntranceExam.pending_in({"modules": {"school.entrance_exam": {"data": {"phase": "graded"}}}}), "a submitted paper still opens in the classroom on continue")
	var seen := {}
	for subject in 6:
		check(EntranceExam.rows(subject).size() == 50, "50 questions in " + EntranceExamBank.SUBJECTS[subject])
		for row: String in EntranceExam.rows(subject):
			var cells := row.split("|")
			var options := {}
			for i in range(1, cells.size()): options[cells[i]] = true
			check(cells.size() == 5 and options.size() == 4 and not seen.has(cells[0]), "unique four-option question: " + cells[0])
			seen[cells[0]] = true
	var seen_answers := {}
	for seed_index in 20:
		exam.prepare()
		exam.start(10, rng)
		check(exam.validate(exam.capture()).is_empty() and exam.deadline == 610, "balanced paper with a ten-minute deadline")
		for i in EntranceExam.COUNT:
			check(exam.question(i).subject == EntranceExamBank.SUBJECTS[floori(i / 5.0)], "five questions per subject")
			seen_answers[exam.option_order(i).find(0)] = true
	check(seen_answers.size() == 4, "correct choices appear in all four slots")
	exam.answer(0, 0, 100)
	exam.answer(0, 1, 200)
	var save: Dictionary = JSON.parse_string(JSON.stringify(exam.capture()))
	var copy := EntranceExam.new()
	copy.restore(save)
	check(copy.question(0) == exam.question(0) and copy.answers[0] == 1 and copy.deadline == 610, "restoring preserves choices, edits and clock")
	check(not copy.answer(0, 3, 610) and not copy.answer(-1, 2, 300), "late and invalid updates rejected")
	for i in EntranceExam.COUNT: copy.answer(i, copy.option_order(i).find(0), 500)
	check(copy.submit() and not copy.submit() and copy.score == 30 and not copy.capture().has("answers"), "one grade, no answer sheet after submission")
	var all := TalentModule.new(copy)
	for key: String in TalentModule.KEYS: check(all.has(key), "full marks grant " + key)
	check(all.prevent_death() and not all.prevent_death() and all.face_remedy() and not all.face_remedy(), "one-shot talents retain independent charges")
	copy.wake()
	check(copy.phase == "done" and all.all_active(), "all effects survive waking")
	var partial := EntranceExam.new()
	partial.restore(save)
	partial.answers.fill(-1)
	partial.submit()
	check(partial.score == 0 and not TalentModule.new(partial).all_active(), "blank paper gets zero")
	var difficulty := StoryModule.new()
	var kid := WudaKidModule.new(difficulty)
	kid.start(true, 1.0, false)
	var personal := EntranceExam.new(kid)
	for old_phase: String in ["graded", "done"]:
		var historical := {"phase": old_phase, "score": 27}
		personal.restore(historical)
		partial.restore(historical)
		check(personal.qualifies_for_talents() and not partial.qualifies_for_talents() and personal.score == 27,
			"already graded legacy awards depend on the student's earlier rule")
		var migrated := personal.capture()
		personal.restore(migrated)
		check(personal.qualifies_for_talents() and migrated.talents_awarded, "a migrated grade keeps its recorded award")
	for marks: int in [26, 27, 28, 29, 30]:
		for mode: String in ["easy", "hard"]:
			difficulty.diff = mode
			var earned := marks >= (28 if mode == "easy" else 27)
			personal.restore(save)
			personal.answers.fill(-1)
			for i in marks: personal.answer(i, personal.option_order(i).find(0), 500)
			personal.submit()
			check(personal.score == marks and personal.qualifies_for_talents() == earned,
				"a paper still being written earns rewards under the rules at submission")
			check(is_equal_approx(personal.time_limit(), 645 if mode == "easy" else 660), "personal paper time scales with difficulty")
			var result := personal.capture()
			difficulty.diff = "hard" if mode == "easy" else "easy"
			personal.restore(result)
			check(personal.qualifies_for_talents() == earned, "reloading a settled result does not regrade it")
	var ach := AchievementsModule.new()
	ach.reset()
	check(not ach.entries().any(func(entry: Dictionary) -> bool: return entry.id == "h.perfect_paper"), "full marks stay hidden before discovery")
	check(ach.fact({"kind": "entrance_exam", "score": 29}).is_empty() and ach.fact({"kind": "entrance_exam", "score": 30}).has("h.perfect_paper"), "only full marks unlock the secret")
	var invalid: Dictionary = save.duplicate(true)
	invalid.paper[1] = invalid.paper[0]
	check(not exam.validate(invalid).is_empty(), "duplicate saved draws rejected")


func _paper_with_consecutive_detection(now: float) -> EntranceExam:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var exam := EntranceExam.new()
	exam.prepare()
	exam.start(now, rng)
	return exam


func test_phone_assistance() -> void:
	var exam := _paper_with_consecutive_detection(1000.0)
	var phone := PhoneModule.new()
	phone.reset()
	phone.set_context({"held": true})
	check(exam.peek(0, 1001, phone, "easy") == EntranceExam.PeekResult.REVEALED
		and phone.device.battery == 95.0 and exam.attention(1001) == 10, "a deliberate peek costs five battery points and raises exam attention")
	check(exam.peeked_option(0) == exam.option_order(0).find(0) and exam.answers[0] == -1
		and exam.peeked_option(1) == -1, "only the requested hint appears without answering the question")
	check(exam.peek(0, 1002, phone, "easy") == EntranceExam.PeekResult.ALREADY_SHOWN
		and phone.device.battery == 95.0 and exam.attention(1002) == 9, "an already opened hint costs nothing and leaves cooldown running")
	exam.answer(0, 0, 1003)
	check(exam.consecutive_peek(1, 1003) and exam.attention(1003) == 8,
		"answering from a phone hint only cools down by elapsed time")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(exam.capture()))
	var copied := EntranceExam.new()
	copied.restore(saved)
	check(copied.peeked_option(0) == exam.peeked_option(0) and copied.consecutive_peek(1, 1004)
		and copied.attention(1004) == 7 and exam.validate(saved).is_empty(),
		"continuing a paper restores its hints and actual remaining attention")
	check(copied.peek(1, 1004, phone, "easy") == EntranceExam.PeekResult.CAUGHT
		and copied.phase == "done" and phone.device.battery == 90.0, "reopening an unsafe paper keeps the same consequence for a second peek")
	var invalid := saved.duplicate(true)
	invalid["peeked"] = [0, 0]
	check(not exam.validate(invalid).is_empty(), "duplicate peeks in a save are rejected")
	invalid = saved.duplicate()
	invalid["attention_at"] = exam.deadline + 1
	check(not exam.validate(invalid).is_empty(), "a checkpoint cannot put attention after the deadline")
	var legacy := saved.duplicate()
	legacy.erase("attention")
	legacy.erase("attention_at")
	copied.restore(legacy)
	check(exam.validate(legacy).is_empty() and copied.peeked_option(0) >= 0 and copied.attention(1004) == 0,
		"legacy hints remain available without converting hint history into attention")

	phone.reset()
	copied.restore(saved)
	check(copied.attention(1010) == 1 and copied.attention(1011) == 0
		and not copied.consecutive_peek(1, 1011), "waiting clears attention and ends the streak while the paper is idle")
	check(copied.peek(1, 1011, phone, "easy") == EntranceExam.PeekResult.REVEALED
		and copied.peeked_option(0) >= 0 and copied.attention(1011) == 10, "a cooled-down peek starts fresh without losing earlier hints")

	phone.reset()
	check(exam.answer(2, 1, 1005) and exam.attention(1005) == 1 and not exam.consecutive_peek(1, 1005)
		and exam.consecutive_peek(2, 1005), "a fresh independent answer lowers attention and breaks the streak for another question")
	check(exam.answer(2, 0, 1005) and exam.attention(1005) == 1, "revising an answer cannot lower attention again")
	check(exam.peek(1, 1006, phone, "hard") == EntranceExam.PeekResult.REVEALED
		and phone.device.battery == 92.0 and exam.attention(1006) == 20, "a separated nightmare hint adds twenty attention and costs eight battery points")
	exam.answer(3, 0, 1007)
	phone.device["battery"] = 7.0
	check(exam.peek(4, 1008, phone, "hard") == EntranceExam.PeekResult.NO_POWER
		and exam.peeked_option(4) == -1 and exam.attention(1008) == 13 and not exam.consecutive_peek(4, 1008),
		"insufficient power leaves no hint, charge or additional attention")
	phone.device["battery"] = 8.0
	check(exam.peek(4, 1009, phone, "hard") == EntranceExam.PeekResult.REVEALED
		and phone.device.battery == 0.0 and not phone.device.powered, "a hint using the last charge shuts the phone down")
	check(exam.peek(5, exam.deadline, phone, "easy") == EntranceExam.PeekResult.INVALID, "closed papers reject hints")


func test_course_paper() -> void:
	var session := SessionFactory.create()
	var school := session.modules.feature(&"school.day") as SchoolModule
	var exam := session.modules.feature(&"school.course_exam") as CourseExam
	var phone := session.modules.feature(&"phone.network") as PhoneModule
	school.tsec = 500.0
	school.exam_start()
	var pose := school.start_seated("teach1")
	var at := CampusGeometry.to_world(CampusData.rooms()["teach1"], pose["position"][0], pose["position"][2])
	check(exam.can_use(school, "teach1", at) and exam.open(school, "course-test") and exam.paper.size() == 5,
		"the actual seat opens a five-question paper for the current lesson")
	phone.set_context({"held": true})
	phone.reset()
	var clock := school.game_clock()
	check(exam.peek(0, 1000.0, phone, "easy", clock) == ExamPaper.PeekResult.REVEALED and exam.attention(1000) == 10 and phone.device.battery == 95.0,
		"the course uses the same fixed phone costs and attention rules")
	check(exam.answer(1, 0, 1000.0, clock) and exam.attention(1000) == 5, "independent work reduces attention by five")
	var original := exam.capture()
	var copy := CourseExam.new()
	copy.restore(original)
	check(exam.validate(original).is_empty() and copy.open(school, "course-test") and same_json(copy.capture(), original),
		"continuing or reopening a lesson preserves its draws, hints and attention")
	school.stand_up()
	check(not exam.can_use(school, "teach1", at), "the exam interface is restricted to the player's own seat")
	var deadline := exam.deadline
	check(exam.peek(2, 1002.0, phone, "hard", deadline) == ExamPaper.PeekResult.INVALID and phone.device.battery == 95.0,
		"the shared school clock closes the paper regardless of the attention clock")
	exam.confiscate()
	check(not exam.open(school, "course-test"), "the same lesson cannot reopen a seized paper")
	school.tsec = 550.0
	check(exam.open(school, "course-test") and exam.attention(1002) == 0 and exam.peeked_option(0) < 0,
		"the next lesson starts a separate sheet and retains the same phone")


func test_live() -> void:
	var app: GameApp = APP.instantiate()
	app.saves = SaveStore.new(_test_path.get_base_dir() + "/exam/slot.json")
	app.settings = GameSettings.new(app.saves.side_path("settings.json"))
	root.add_child(app)
	await _frames(2)
	app._start_at_desk("hard", "code", StudentCast.DEFAULT, false)
	await _until_started(app)
	var exam := app.exam_flow.paper()
	var panel := app.exam_flow.panel
	check(app.school().seated and paused and not app.player.enabled and exam.phase == "waiting", "normal campus starts seated at the exam")
	var uniforms := ClassmatesView._uniforms
	check(not uniforms.is_empty() and (uniforms[0].surface_get_material(0) as BaseMaterial3D).vertex_color_use_as_albedo, "normal students wear the colours painted on the meshes")
	var painted := false
	var fabric := false
	var skin := false
	for child in app._mates_nodes.teacher.get_children():
		if not child is StudentAvatar: continue
		for part: MeshInstance3D in child.find_children("*", "MeshInstance3D", true, false):
			for surface in part.mesh.get_surface_count():
				var mat := part.get_active_material(surface) as BaseMaterial3D
				if mat == null: continue
				if mat.resource_name == "CampusCloth": painted = mat.vertex_color_use_as_albedo
				if mat.resource_name == "R06_casualsuit": fabric = mat.albedo_texture != null
				if mat.resource_name == "Skin": skin = mat.albedo_texture != null
	var teacher := "cast/teacher"
	var detailed := CampusData.actor_key(teacher) != teacher
	check((fabric and skin) if detailed else painted, "the invigilator uses the selected model's authored clothing and skin colours")
	panel._submit.pressed.emit()
	check(not panel._peek_row.visible, "only the tech talent can use phone hints in the exam")
	panel._pick(2)
	panel._go(1)
	panel._pick(0)
	panel._go(0)
	panel._pick(1)
	check(exam.answers[0] == 1 and exam.answers[1] == 0, "navigation permits revising answers")
	var original := exam.capture()
	app.return_to_menu()
	app.load_game()
	exam = app.exam_flow.paper()
	panel = app.exam_flow.panel
	check(same_json(original, exam.capture()) and paused and panel.visible, "continue resumes the same signed paper in class")
	exam.deadline = Time.get_unix_time_from_system() - 1
	app.exam_flow._expired()
	check(exam.phase == "graded" and panel._prompt.text.begins_with("得分") and not panel._options[0].visible, "time expiry shows only the score")
	panel._submit.pressed.emit()
	check(app.opening_busy() and not app.player.enabled, "score hands off to falling asleep")
	if app.ui.opening_on(): app.ui._end_opening(true)
	elif is_instance_valid(app._opening_cut):
		app._opening_cut.tick(OpeningCut.DUR_SHORT)
	check(app.exam_flow.paper().phase == "done" and not paused and app.player.enabled, "waking returns control and starts the school")
	app.return_to_menu()
	app.load_game()
	check(not app.opening_busy() and app.player.enabled, "completed prologue stays complete")
	app.school().tsec = 500.0
	app.school().exam_start()
	app.school().start_seated("teach1")
	app.player.seated = true
	app._campus_interact()
	check(app.exam_flow.course_visible() and not paused and not app.player.enabled, "an actual desk opens the paper while the campus clock continues")
	app.exam_flow.course_panel._pick(1)
	check(app.exam_flow.course().answers[0] == 1, "the live course panel records an individual answer")
	app.exam_flow.close_course()
	app._reach_ending("false_normal")
	check(app.story().ended.is_empty(), "the ending requires full assimilation")
	app.school().tt = 100
	app.school()._resolve_assimilation()
	app._handle_deaths()
	check(app.story().ended == "false_normal" and not app.saves.exists() and app._last_result.is_empty(), "assimilation ends run without a clear or a resumable save")
	var entry: Dictionary = app.archive_flow.rules.entries["end:false_normal"]
	check(app.archive_flow.rules.real(entry, app._read_side("ends.json"), false), "the false ending is recorded in the archive")
	app.return_to_menu()
	app.queue_free()
	await _frames(2)


func test_cheating_live() -> void:
	var previous_size := root.size
	root.size = Vector2i(844, 390)
	var app: GameApp = APP.instantiate()
	app.saves = SaveStore.new(_test_path.get_base_dir() + "/exam-phone/slot.json")
	app.settings = GameSettings.new(app.saves.side_path("settings.json"))
	app.wuda_roll = func() -> float: return 1.0
	root.add_child(app)
	await _frames(2)
	app.ui.set_touch_enabled(true)
	app.ui.apply_text_scale(125)
	app._start_at_desk("easy", "tech", StudentCast.DEFAULT, false)
	await _until_started(app)
	var now := Time.get_unix_time_from_system()
	var exam := app.exam_flow.paper()
	exam.restore(_paper_with_consecutive_detection(now).capture())
	app.exam_flow._present(exam.deadline - now)
	var panel := app.exam_flow.panel
	await _frames(2)
	var viewport := root.get_visible_rect()
	check(viewport.encloses(panel._peek_button.get_global_rect()) and viewport.encloses(panel._submit.get_global_rect()),
		"phone assistance and hand-in remain on screen in scaled compact landscape")
	check(panel._peek_row.visible and not panel._peek_button.disabled and panel._peek_button.text.contains("5%"), "the tech paper shows an optional hint with the exact easy-mode charge")
	panel._peek_button.pressed.emit()
	var revealed := exam.peeked_option(0)
	check(revealed >= 0 and panel._options[revealed].text.contains("手机提示")
		and exam.answers[0] < 0 and app.phone().device.battery == 95.0 and panel._peek_button.disabled, "the real panel reveals only the selected hint and updates the battery")
	var first_peek := exam.capture()
	app.return_to_menu()
	app.load_game()
	exam = app.exam_flow.paper()
	panel = app.exam_flow.panel
	check(app.phone().device.battery == 95.0 and exam.peeked_option(0) == revealed
		and absf(exam.attention(float(first_peek.attention_at) + 5.0) - 5.0) < 0.001 and panel.visible,
		"the saved exam restores its hint, battery and running cooldown")
	panel._go(1)
	var deadline_ms := panel._until_ms
	panel._until_ms -= 15000
	panel._process(0.0)
	check(panel._peek_status.text.contains("监考注意 0/100") and panel._peek_button.text.begins_with("偷看本题"),
		"the idle panel refreshes attention and drops the warning without an answer or page change")
	panel._until_ms = deadline_ms
	panel._process(0.0)
	check(panel._peek_button.text.begins_with("冒险") and not panel._peek_button.disabled, "a second peek warns the player before committing")
	panel._peek_button.pressed.emit()
	check(app.story().dead and app.story().death_source == EntranceExam.CAUGHT_SOURCE and not app.exam_flow.active()
		and app.archive_flow.rules.state["unlocked"].has(EntranceExam.CAUGHT_SOURCE), "the new death closes the paper and records its own scene")
	check(app.achievements().unlocked.has("h.exam_caught") and app.phone().device.battery == 90.0, "the real death grants its achievement and charges the attempt")
	var interrupted := app.saves.read()
	check(interrupted.has("data") and int(interrupted["data"]["modules"]["story.death"]["data"]["wakes"]) == 1
		and interrupted["data"]["modules"]["school.entrance_exam"]["data"]["phase"] == "done",
		"a save during the confiscation scene already accounts for the spent wake")
	app._finish_death()
	if is_instance_valid(app._dream_wake): app._dream_wake.finish()
	check(not app.story().dead and app.player.enabled and exam.phase == "done" and app.phone().device.battery == 90.0,
		"the normal dream wake consumes no additional charge and cannot reopen the confiscated paper")
	app.return_to_menu()
	app.load_game()
	check(app.story().wakes == 1 and app.phone().device.battery == 90.0 and not app.exam_flow.active(),
		"continuing after a confiscation restores exactly one spent wake and the charged phone")
	app.return_to_menu()
	app.queue_free()
	await _frames(2)
	root.size = previous_size


func test_cooperation() -> void:
	var room := CooperativeRoom.new()
	room.add_member("a", "甲", true)
	room.add_member("b", "乙", false, true)
	room.ready("a", true, "ear")
	room.ready("b", true, "night")
	room.begin("exam-test")
	room.loaded("a")
	room.loaded("b")
	var sim := CooperativeSimulation.new()
	root.add_child(sim)
	sim.setup(room, 71)
	var a := sim.actor("a")
	var b := sim.actor("b")
	for actor: CooperativeActor in [a, b]: actor.entrance_exam().prepare()
	var cmd := func(actor: CooperativeActor, op: String, extra: Dictionary = {}) -> Dictionary:
		var msg := {"epoch": room.epoch, "seq": actor.command_sequence + 1, "scene": actor.scene_version, "action": op}
		msg.merge(extra)
		return sim.command(actor.id, msg)
	var clock := sim.calendar.tsec
	sim.tick(0.1)
	var unsigned_deadline := b.entrance_exam().deadline
	check(unsigned_deadline > Time.get_unix_time_from_system() and b.entrance_exam().capture().deadline == unsigned_deadline, "an unsigned LAN exam already has a saved deadline")
	cmd.call(a, "exam_start")
	cmd.call(b, "exam_start")
	check(b.entrance_exam().deadline == unsigned_deadline, "signing cannot restart the shared exam clock")
	check(not cmd.call(a, "interact").ok and sim.exam_pending(), "neither peer can explore during the exam")
	var a_paper := a.entrance_exam()
	for i in EntranceExam.COUNT: cmd.call(a, "exam_answer", {"index": i, "option": a_paper.option_order(i).find(0)})
	for i in 28: cmd.call(b, "exam_answer", {"index": i, "option": b.entrance_exam().option_order(i).find(0)})
	var checkpoint := sim.capture()
	check(CooperativeValidation.validate(checkpoint).is_empty(), "checkpoint with two independent papers is valid")
	cmd.call(a, "exam_submit", {"score": 0})
	cmd.call(a, "exam_wake")
	sim.tick(0.25)
	check(sim.calendar.tsec == clock and a.talent().all_active() and a.bag().is_bound("phone") and a.bag().has("phone"), "host grades its own answers and waits with all gifts")
	check(not b.talent().all_active() and not b.bag().has("phone"), "one student's perfect paper cannot reward another")
	b.entrance_exam().deadline = Time.get_unix_time_from_system() - 1
	sim.tick(.25)
	check(b.entrance_exam().phase == "graded" and b.entrance_exam().score == 28 and b.talent().all_active() and b.bag().has("phone"),
		"the host auto-submits a guest's partial paper, keeps the raw score and awards its earned talents")
	cmd.call(b, "exam_wake")
	sim.tick(.25)
	check(not sim.exam_pending() and sim.calendar.tsec > clock, "both students waking releases the shared calendar")
	b.entrance_exam().prepare()
	b.entrance_exam().deadline = Time.get_unix_time_from_system() - 1
	sim.tick(.25)
	check(b.entrance_exam().phase == "graded" and b.entrance_exam().score == 0, "an unsigned paper is collected automatically")
	b.entrance_exam().deadline = Time.get_unix_time_from_system() - 1
	sim.tick(.25)
	check(not sim.exam_pending() and b.entrance_exam().phase == "done", "an unattended score page releases the team after the grace period")
	b.entrance_exam().prepare()
	room.disconnect_member("b")
	sim.disconnect_member("b")
	var rejoined := room.reconnect("b")
	sim.tick(.25)
	check(rejoined and not sim.exam_pending() and b.entrance_exam().phase == "done", "a returning player cannot reopen an unfinished exam after the team has been released")
	var legacy := sim.capture()
	legacy.actors.b.session.modules["school.entrance_exam"].data = {"phase": "waiting", "score": -1}
	check(CooperativeValidation.validate(legacy).is_empty(), "an older checkpoint can contain an unfinished paper in an active game")
	sim.restore(legacy)
	check(not sim.exam_pending() and b.entrance_exam().phase == "done", "an older active checkpoint resumes without reopening the exam")
	a.school().tt = 100
	sim.gameplay.kill(a, "同化", "names", "assimilation")
	check(a.fate().ended == "false_normal" and room.alive_ids() == ["b"] and room.phase == "playing", "assimilation only ends the affected participant's run")
	sim.queue_free()
	await _frames(2)


func test_cheating_cooperation() -> void:
	var room := CooperativeRoom.new()
	room.add_member("a", "房主", true)
	room.add_member("b", "队友")
	room.ready("a", true, "tech")
	room.ready("b", true, "code")
	room.begin("exam-phone-test")
	room.loaded("a")
	room.loaded("b")
	var sim := CooperativeSimulation.new()
	root.add_child(sim)
	sim.setup(room, 71)
	var host := sim.actor("a")
	var guest := sim.actor("b")
	check(guest.bag().add("phone"), "the non-tech player holds a phone for the authorization check")
	var now := Time.get_unix_time_from_system()
	for member: CooperativeActor in [host, guest]:
		member.entrance_exam().restore(_paper_with_consecutive_detection(now).capture())
	var command := func(member: CooperativeActor, seq: int, index: Variant) -> Dictionary:
		return sim.command(member.id, {"epoch": room.epoch, "seq": seq, "scene": member.scene_version,
			"action": "exam_peek", "index": index})
	check(not command.call(guest, 1, 0).ok and not command.call(host, 1, 99).ok, "the host rejects unauthorized and invalid hint requests")
	check(command.call(host, 2, 0).ok and command.call(host, 2, 0).ok, "duplicate network requests return the first receipt")
	var phone := host.feature(&"phone.network") as PhoneModule
	var peek_time := float(host.entrance_exam().capture().attention_at)
	check(phone.device.battery == 95.0 and host.entrance_exam().attention(peek_time) == 10 and guest.entrance_exam().attention(peek_time) == 0,
		"the charge, attention and hint are personal and use the host's rules")
	var checkpoint := sim.capture()
	check(CooperativeValidation.validate(checkpoint).is_empty(), "a cooperative checkpoint accepts saved exam assistance")
	sim.restore(checkpoint)
	check(phone.device.battery == 95.0 and host.entrance_exam().peeked_option(0) >= 0
		and host.entrance_exam().attention(peek_time + 5) == 5 and guest.entrance_exam().peeked_option(0) == -1,
		"host restore preserves the charged device, its owner's hint and ongoing cooldown")
	check(command.call(host, host.command_sequence + 1, 1).ok and host.fate().death_source == EntranceExam.CAUGHT_SOURCE
		and not guest.fate().dead and guest.entrance_exam().phase == "writing", "a risky peek affects only the student caught")
	var caught_checkpoint := sim.capture()
	check(CooperativeValidation.validate(caught_checkpoint).is_empty(), "the host can save while a confiscation scene is pending")
	sim.restore(caught_checkpoint)
	check(host.fate().dead and host.fate().wake_pending and host.fate().wakes == 0 and phone.device.battery == 90.0,
		"host restore preserves the pending wake and settled battery charge")
	var wake_checkpoints: Array = []
	sim.checkpoint_requested.connect(func() -> void: wake_checkpoints.append(sim.capture()))
	sim.tick(5.0)
	check(not host.fate().dead and host.entrance_exam().phase == "done" and sim.exam_pending()
		and guest.entrance_exam().phase == "writing", "a caught student's dream can end while the teammate continues writing")
	check(host.fate().wakes == 1 and wake_checkpoints.size() == 1
		and not wake_checkpoints[0]["actors"]["a"]["life"]["wake"],
		"the host checkpoints one completed wake even if the teammate is still writing")
	sim.queue_free()
	await _frames(2)
