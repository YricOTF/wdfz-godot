extends "res://tests/network/consistency.gd"
## Controlled boundary fixtures: public commands for entry, explicit setup for rare states.

func run() -> void:
	await transactions()
	await garage_and_lockers()
	await games_and_dream()
	await records_and_input()
	await personal_name_cards()
	await west_gate_trial()
	sim.queue_free()
	await process_frame
	print("LAN EDGES: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func personal_name_cards() -> void:
	await fresh()
	var a := sim.actor("a")
	var b := sim.actor("b")
	check(command(a, "seat_card").get("ok", false) and a.choice.get("source") == "seat_card", "desk card opens from a real, assigned seat")
	var dialog := saved("open seat card")
	sim.restore(dialog)
	a = sim.actor("a")
	b = sim.actor("b")
	check(a.choice.get("source") == "seat_card", "an open desk dialog restores through the cooperative save validator")
	command(a, "choice", {"index":0})
	check(a.school().seat_card.armed == "1:0" and b.school().seat_card.armed.is_empty(), "a student's answer cannot spend a teammate's name")
	command(a, "interact")
	check(not command(a, "seat_card").get("ok", true), "standing away from the desk cannot arm the card")
	var stand := func(_p: Vector2) -> bool: return true
	for person: CooperativeActor in [a,b]:
		person.school().start_inspection({"day":1,"slot":0},person.location(),person.point(CampusData.rooms()),stand)
	check(a.school().inspection.current.proxy and not b.school().inspection.current.proxy, "the same team bell permits individual attendance outcomes")
	var during := saved("rollcall in two places")
	sim.restore(during)
	check(sim.actor("a").school().seat_card.outstanding(), "the outstanding counterfoil survives a team resume")
	a = sim.actor("a")
	b = sim.actor("b")
	check(tile(b, "guard1", "k"), "the teammate reaches the guard's real counter")
	command(b, "interact")
	check(a.school().seat_card.outstanding(), "a teammate reading the shared register cannot clear personal debt")
	check(tile(a, "guard1", "k"), "the borrower reaches the guard's real counter")
	command(a, "interact")
	check(a.school().seat_card.checked, "reading the same counter personally releases natural recovery")

func transactions() -> void:
	await fresh()
	var a := sim.actor("a")
	a.terminal = true
	check(not command(a, "cancel", {"choice_id": 999}).get("ok", true) and a.terminal, "C05 stale dialog close cannot cancel a newer terminal")
	command(a, "cancel")
	check(not a.terminal, "C05 current terminal close still releases operation")
	check(tile(a, "teach1", "w"), "rest fixture reaches an actual sink")
	a.school().san = 50
	var before := sim.calendar.tsec
	command(a, "interact")
	check(a.school().san > 50 and a.rest_cool.has("wash"), "the real sink applies a private rest reward and cooldown")
	check(sim.calendar.tsec == before and sim.leases.is_empty(), "rest leaves the shared clock and facilities available")
	a.bag().add("coil")
	sim.inventory.reconcile(a)
	command(a, "drop", {"item": "coil"})
	for person: CooperativeActor in sim.active_actors(): sim.inventory.reconcile(person)
	check((sim.shared[&"campus.facilities"] as FacilitiesModule).flags.get("coil", false), "C27 dropped unique material cannot respawn at source")
	var data := saved("C27 unique material")
	sim.restore(data)
	check(sim.inventory.ground.any(func(e: Dictionary) -> bool: return e["id"] == "coil"), "C27 material remains recoverable after restore")

func garage_and_lockers() -> void:
	await fresh()
	var a := sim.actor("a")
	var b := sim.actor("b")
	var g := sim.shared[&"garage.world"] as GarageModule
	var key := g.car_right_cell().split(":")
	check(aim(a, "garage1", int(key[0]), int(key[1])), "C14 normal car aisle is reachable")
	sim.travel(b, a.location(), a.pose)
	var at := a.point(CampusData.rooms())
	var ang := CampusGeometry.ang_from_yaw(a.pose["yaw"]) + PI
	var shadow := at + Vector2.from_angle(ang) * 20
	a.pose["yaw"] = CampusGeometry.yaw_from_ang(ang)
	b.pose["yaw"] = a.pose["yaw"]
	b.bag().add("torch")
	b.bag().torch_on = true
	a.enter_cool = 0
	b.enter_cool = 0
	g.roam.merge({"on": true, "stage": "approach", "cd": 10.0, "x": shadow.x, "y": shadow.y, "litAcc": 0.0}, true)
	sim.gameplay._garage_tick(.10)
	check(not a.fate().dead and not b.fate().dead and is_equal_approx(float(g.roam["litAcc"]), .10), "C14 one ally light protects both, monster clock advances once")
	sim.gameplay._garage_tick(.11)
	var landing := Vector2(g.roam["x"], g.roam["y"])
	check(g.roam_visible() and g.roam["stage"] == "shelter" and landing.distance_to(at) >= GarageModule.SHELTER_CLEARANCE and not g.lit(), "C14 the shared shadow jumps to another aisle outside the beam")
	check(sim.actor("c").school().san == 100, "C14 remote teammate receives no garage pressure")
	a.bag().add("elixir")
	sim.gameplay.kill(a, "garage contact", "grip", "garage")
	check(not a.fate().dead and g.roam["stage"] == "wait", "C01 protection repels shared shadow instead of repeated instant deaths")
	await fresh()
	a = sim.actor("a")
	a.watcher().hide.merge({"on": true, "c": 2, "r": 2}, true)
	a.watcher().pat.merge({"near": true, "room": "lab5", "state": "walk", "locked": false, "permanent": false}, true)
	a.locker.t = 44.95
	sim.gameplay.personal(a, .1)
	check(a.locker.stage == 1, "C20 another region's near flag cannot freeze this player's locker timer")
	var data := saved("C20 personal locker")
	sim.restore(data)
	check(a.locker.stage == 1 and a.locker.t >= 45, "C20 personal warning stage resumes without replay")
	a.watcher().pat["locked"] = true
	var before := a.locker.t
	sim.gameplay.personal(a, .1)
	check(a.locker.t == before, "C20 an actual chase pauses the locker threat")
	var tale := a.feature(&"campus.tales") as TalesModule
	var mirror: Dictionary = tale.mirrors("teach1")[0]
	var normal: Vector2 = mirror["n"]
	point(a, "teach1", (mirror["glass"] as Vector2) + normal * 14.0)
	a.pose["yaw"] = CampusGeometry.yaw_from_ang((-normal).angle())
	a.school().san = 100.0
	sim.gameplay.prepare(a)
	sim.gameplay.stories.tick(a, 1.0)
	check(is_equal_approx(a.school().san, 97.2) and sim.actor("b").school().san == 100.0, "the host drains only the player who is looking into the mirror")

func games_and_dream() -> void:
	await fresh()
	var a := sim.actor("a")
	check(tile(a, "lab3", "n"), "C22 real computer target exists")
	command(a, "interact")
	check(a.choice.get("menu") == "computer", "C22 real computer offers the minigame")
	command(a, "choice", {"index": 0})
	check(a.activities.game == "snake" and sim.actor("b").activities.game.is_empty(), "the computer immediately starts only the operator's snake game")
	var token := a.activities.id
	check(not command(a, "game_input", {"game_id": token, "operation": "turn", "x": 1, "y": 1}).get("ok", true), "C22 invalid diagonal input cannot forge snake state")
	var data := saved("C22 snake round")
	sim.restore(data)
	check(a.activities.id == token and a.activities.snake.body.size() == 1, "C22 running snake round restores")
	command(a, "game_close", {"game_id": token})
	check(not command(a, "game_close", {"game_id": token}).get("ok", true), "C22 snake reward cannot be replayed")
	await fresh()
	a = sim.actor("a")
	a.bag().add("top")
	var dream := a.feature(&"story.inception") as InceptionModule
	dream.roll = func() -> float: return 0.0 # Control only the rare entry draw.
	check(tile(a, "dorm2", "b"), "C24 dormitory bed is a real interaction target")
	var origin := a.pose.duplicate(true)
	command(a, "interact")
	check(a.location() == InceptionModule.ROOM and sim.actor("b").location() == "teach1", "C25 sleeping enters only the owner's dream")
	dream.roll = func() -> float: return 1.0 # The top falls: exit is a real ending.
	command(a, "item", {"item": "top"})
	point(a, InceptionModule.ROOM, CampusGeometry.tile_center(CampusData.rooms()[InceptionModule.ROOM], InceptionModule.EXIT.x, InceptionModule.EXIT.y))
	command(a, "interact")
	check(a.fate().ended == "inception" and sim.room.phase == "playing", "the dream exit settles only the player who finds it")
	sim.tick(1.0 / 60.0)
	check(a.location() == "dorm2" and absf(a.pose["position"][0] - origin["position"][0]) < .01 and absf(a.pose["position"][2] - origin["position"][2]) < .01, "the completed dream retains its true entrance pose")
	check(sim.actor("b").fate().ended.is_empty() and sim.actor("c").fate().ended.is_empty(), "the remaining teammates can keep playing")
	var partial := saved("personal ending before the room finishes")
	sim.restore(partial)
	sim.normalize_members()
	check(a.fate().ended == "inception" and sim.room.members.a.state == "escaped" and sim.room.phase == "playing", "restoring a partly completed room preserves the personal escape")

func records_and_input() -> void:
	await fresh()
	var a := sim.actor("a")
	var rules := a.feature(&"dlc.campus_rules") as RulesDlcModule
	rules.start(true, "fixture")
	rules.fact({"kind": "paper", "what": "returned"})
	sim.gameplay.stories.flush(a, "rules")
	var data := saved("C26 personal rule records")
	sim.restore(data)
	check(rules.records.has("rules.e.paper_return") and (sim.actor("b").feature(&"dlc.campus_rules") as RulesDlcModule).records.is_empty(), "C26 DLC achievements restore without leaking into teammate records")
	var malformed := data.duplicate(true)
	malformed["actors"]["a"]["runtime"]["story.paper_plane"]["s"]["ev"] = {"phase": "flight"}
	check(not CooperativeValidation.validate(malformed).is_empty(), "C28 malformed personal active events rejected before restore")
	var packet := {"epoch": sim.room.epoch, "seq": 10, "scene": a.scene_version, "x": 0, "y": 0, "yaw": 0, "pitch": 0, "run": false, "vault": true}
	sim.input(a.id, packet)
	check(CooperativeContext.base(a)["space"], "C19 held vault reaches authoritative body context")
	a.clear_input()
	check(not CooperativeContext.base(a)["space"], "C19 cleared input cannot keep vaulting after interruption")
	a.bag().add("coil")
	sim.inventory.reconcile(a)
	var material: String = sim.inventory.owners[a.id]["coil"]
	a.special_return = {"host": "lab", "origin": 3}
	sim.travel(a, MazeModule.ROOM, (a.feature(&"campus.maze") as MazeModule).enter())
	a.fate().wakes = StoryModule.MAX_WAKES # Final death, not the first-day dream rescue.
	sim.gameplay.kill(a, "private fall", "abyss", "maze_fall")
	check(sim.inventory.ground.any(func(e: Dictionary) -> bool: return e["uid"] == material and e["world"] == "lab3"), "C25 private-space death leaves team material at its campus entrance with the same UID")
	saved("C25 death recovery from private space")


func west_gate_trial() -> void:
	await fresh()
	var a := sim.actor("a")
	var b := sim.actor("b")
	var c := sim.actor("c")
	command(a, "seat_card")
	command(a, "choice", {"index":0})
	command(a, "interact")
	var gate := CampusGeometry.gate_center(CampusData.campus(), "w")
	var reader := CampusGeometry.to_scene(null, gate + Vector2(40, -RollcallCard.EXIT_NORTH))
	var outdoors := {"position":[reader.x, .05, reader.y], "yaw": PI / 2, "pitch":0.0}
	sim.travel(a, "out", outdoors)
	sim.travel(c, "out", outdoors)
	a.school().start_inspection({"day":1, "slot":0}, a.location(), a.point(CampusData.rooms()), func(_p: Vector2) -> bool: return true)
	sim.gameplay.personal(a, .05)
	check(b.events.any(func(e: Dictionary) -> bool: return e.kind == "seat_witness" and e.person == a.session.character_id and e.seat == a.own_seat), "the remaining classmate witnesses the absentee's exact seat and appearance")
	check(not c.events.any(func(e: Dictionary) -> bool: return e.kind == "seat_witness") and not a.events.any(func(e: Dictionary) -> bool: return e.kind == "seat_witness"), "the owner and students outside the classroom never see a duplicate")
	check((b.feature(&"story.investigation") as InvestigationModule).visible("witness:%s:1:0" % a.session.character_id), "the witness leaves a sourced team note")
	for j in 10: sim.gameplay.personal(a, 1.0)
	check(tile(b, "guard1", "k"), "another student finds the counterfoil")
	command(b, "interact")
	check(a.school().seat_card.proof == "" and not b.school().seat_card.proof.is_empty(), "only the student at the counter receives personal evidence")
	check(tile(a, "guard1", "k"), "the owner can reread the same register")
	command(a, "interact")
	sim.travel(a, "out", outdoors)
	command(a, "interact")
	check(a.choice.get("source") == "paper_gate" and a.choice.get("labels", []).has("我在校园室外"), "authoritative west gate uses the scene at the bell rather than the subsequent guard visit")
	var reading := saved("personal west-gate question")
	sim.restore(reading)
	a = sim.actor("a")
	b = sim.actor("b")
	c = sim.actor("c")
	command(a, "choice", {"index":1})
	check(a.school().seat_card.clearance == 1 and b.school().seat_card.clearance == 0 and a.fate().ended.is_empty(), "restored approval is personal and does not start a group escape")
	var green := saved("signed paper before crossing")
	sim.restore(green)
	a = sim.actor("a")
	b = sim.actor("b")
	c = sim.actor("c")
	var teammate_pose := c.pose.duplicate(true)
	sim.gameplay.personal(a, .05)
	# Fixed poses bracket the line. The solo controller test walks this corridor with real input.
	a.pose.position[0] -= 2
	sim.gameplay.personal(a, .05)
	check(a.school().seat_card.trial_punch == "proxy" and a.point(CampusData.rooms()).x > gate.x + RollcallCard.EXIT_OFFSET, "only the crossing student returns to the inside of the gate")
	check(not b.school().seat_card.trial_done() and not c.school().seat_card.trial_done() and c.pose == teammate_pose, "teammates retain their own position and progress")
	check(sim.room.phase == "playing" and sim.room.ending.is_empty() and not command(a, "ending_request").get("ok", true), "the exercise cannot open a team ending")
	var notebook := a.feature(&"story.investigation") as InvestigationModule
	check(notebook.entries.get("westTrial", {}).get("kind") == "验证", "the team gets a sourced investigation note from the exercise")
	notebook.set_context(CooperativeContext.investigation(b))
	check(notebook.current_focus() == "identity" and b.school().seat_card.gate_goal().contains("西小门"), "sharing the finding does not overwrite a teammate's own task")

	var legacy := saved("completed west-gate trial")
	legacy.actors["a"].session.modules["school.day"].data.seat_card.erase("trial_punch")
	legacy.gameplay.extra["qualified"] = {"route": "face", "paper": true, "owner": "a", "world": "out", "x": gate.x, "y": gate.y}
	legacy.room["offer"] = {"id": "legacy-paper", "route": "face", "members": ["a", "b", "c"], "confirmed": ["a"]}
	var why := CooperativeValidation.validate(legacy)
	check(why.is_empty(), "older paper-only qualifications remain readable: " + why)
	sim.restore(legacy)
	check(sim.actor("a").school().seat_card.trial_punch == "proxy" and a.fate().ended.is_empty(), "checkpoints keep the evidence and discard the obsolete exit offer")
