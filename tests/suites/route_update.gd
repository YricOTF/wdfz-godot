extends "res://tests/support/test_suite.gd"

const Driver := preload("res://tests/support/chase_driver.gd")


func test_itinerary() -> void:
	for hard: bool in [false, true]:
		var counts := [0,0,0,0]
		for seed_id in 2000:
			var r := RoadItinerary.make(seed_id, hard)
			counts[r.forced] += 1
			if r.forced and counts[r.forced] == 1:
				_test_loops(seed_id, hard)
				_run_drive(seed_id, hard, 1.0 / 30.0)
		var rate: float = 1 - counts[0] / 2000.0
		check(counts.min() > 0 and absf(rate - (.08 if hard else .05)) < .02, "loop sampling %s" % str(counts))
		for seed_id in 8: _run_drive(seed_id, hard, 1.0 / (60 if seed_id % 2 else 30))
	# A previous 11 m threshold could strand a braking driver at 11.05 m.
	for fps in [24, 30, 60, 120]:
		_run_drive(9, true, 1.0 / fps)
	var stop := CarChaseRules.itinerary(9, true)
	var crossing := {"at": 50.0, "kind": "crossing", "crossing": false, "remaining": 3.0}
	stop.incidents.active = crossing
	var brake := {"braking": 1.0}
	DrivingIncidents.advance(stop.incidents, stop, brake, .1, [])
	check(not crossing.crossing and DrivingIncidents.prompt(crossing, stop).contains("靠近"), "early stop gives approach guidance")
	stop.distance = 38.95
	DrivingIncidents.advance(stop.incidents, stop, {}, .1, [])
	check(not crossing.crossing, "the driver must brake")
	DrivingIncidents.advance(stop.incidents, stop, brake, .1, [])
	check(crossing.crossing and crossing.remaining < 3.0, "a safe stop starts the crossing countdown")
	var d := CarChaseRules.itinerary(-1,true)
	check(d.route.seed == 42, "invalid seed fallback")
	d.route.seed = -1
	check(CarChaseRules.restore_state(d).route.seed == 42, "invalid saved seed fallback")
	var r := RoadItinerary.make(2,false)
	var line := RoadItinerary.marker(r, "crossing")
	var events := []
	r.phase = 0
	check(RoadItinerary.traffic(r,line-3,line-3,events), "red light holds pursuit")
	RoadItinerary.traffic(r,line-.3,line+.1,events)
	check(events.size() == 1 and events[0].type == "red","nonlethal violation")
	for t in [8,11,18]:
		r.clock = t
		check(RoadItinerary.signal_phase(r) == [1,2,0][[8,11,18].find(t)], "repeatable signal phase")
	var phone := PhoneModule.new()
	phone.reset()
	phone.set_context({"held":true})
	phone.acquire()
	check(not phone.download_map(),"cannot download on a disconnected device")
	phone.device.network = true
	check(phone.download_map(),"download with power and network")
	phone.device.network = false
	var charge := float(phone.device.battery)
	phone.navigation_tick(10,true)
	check(phone.navigating(true) and not phone.navigating(false) and float(phone.device.battery)<charge,"offline navigation checks ownership and charge")
	phone.navigation_tick(3000,true)
	check(not phone.navigating(true),"battery exhausted")
	var garage := GarageModule.new()
	garage.reset()
	garage.start_chase()
	garage.take_events()
	var snapshot := garage.capture()
	garage.chase_step(0.0, {})
	check(same_json(garage.capture(), snapshot) and garage.take_events().is_empty(),"paused road is frozen")
	for san in [100,75,74,50,49,25,24,1]:
		garage.set_context({"san":san})
		garage.chase_step(.05, {})
		check(garage.chase.response == (1.0 if san >= 50 else (.88 if san >= 25 else .76)), "response at SAN %d" % san)
		check(garage.take_events().filter(func(e): return e.kind == "road_cost").size()==1,"single charge")


func _test_loops(seed_id: int, hard: bool) -> void:
	var d := CarChaseRules.itinerary(seed_id,hard)
	CarChaseRules.reset_to(d,float(d.route.forks[1][0])-88.0)
	var required := int(d.route.forced) + int(d.route.extra)
	for n in required:
		check(RoadItinerary.closed(d.route,1) and RoadItinerary.guidance(d,true).contains("定位漂移"), "no exit or GPS solution")
		for correct: bool in [true,false]:
			var copy := d.duplicate(true)
			check(RoadItinerary.complete_fork(copy,correct,[]) and copy.route.laps==n+1, "both ramps repeat")
		RoadItinerary.complete_fork(d,true,[])
		var saved: Dictionary = JSON.parse_string(JSON.stringify(d))
		check(CarChaseRules.valid_state(saved), "validate checkpoint after a full lap")
		d = CarChaseRules.restore_state(saved)
		check(int(d.route.laps) == n+1 and int(d.route.forced)+int(d.route.extra)==required, "load restores sample")
	check(not RoadItinerary.closed(d.route,1) and required<=5,"bounded exit")
	check(RoadItinerary.complete_fork(d,false,[]) and not RoadItinerary.complete_fork(d,true,[]),"wrong turn repeats, correct exit available")


func _run_drive(seed_id: int, hard: bool, dt: float) -> void:
	var d := CarChaseRules.itinerary(seed_id,hard)
	var spent := 0.0
	for i in int(180/dt):
		var controls := CarChaseRules.controls(Driver.axis(d))
		var result := CarChaseRules.step(d,controls,dt)
		spent += RoadItinerary.cost(d.route,dt)
		for event: Dictionary in result.events:
			spent += float({"hit":1,"scrape":1,"red":2,"reply_missed":5,"loop":.75}.get(event.type,0))
		if result.get("won",false):
			check(spent < 75 and d.route.laps >= d.route.forced,"drive within SAN budget %s %.1f" % [seed_id,spent])
			return
		if result.has("failure"): break
	check(false, "drive stuck seed %d hard %s at %.2f m %s" % [seed_id,hard,d.distance,d.incidents.active])




func test_access() -> void:
	var zero := ""
	var bins := [0,0,0,0,0,0,0,0,0,0]
	var unique := {}
	var matches_all := true
	for n in 3000:
		var run_seed := str(n)
		var digits := WhitelistAccess.code(run_seed)
		matches_all = matches_all and WhitelistAccess.decode(WhitelistAccess.encoded(run_seed))==digits and digits.length()==8
		if digits[0]=="0": zero=run_seed
		unique[digits] = true
		bins[WhitelistAccess.draw(WhitelistAccess.fresh(run_seed))]+=1
	check(matches_all and unique.size()>2950 and zero!="","per-run cipher and leading zero")
	check(bins.min()>215 and bins.max()<390, "ten equiprobable outcomes %s"%str(bins))
	var world := CampusData.make_module()
	var lab := CampusData.layout("lab1")
	var p := CampusGeometry.to_scene(lab,CampusGeometry.tile_center(lab,43,17))
	var pose := {"position":[p.x,.05,p.y],"yaw":0.0,"pitch":0.0}
	check(world.interact_at("lab1",pose).has("paper_bin") and world.hint("lab1",pose)=="翻找纸篓","search from public corridor")
	for by_phone: bool in [true,false]:
		var rt := RoutesModule.new(CampusData.campus())
		rt.reset()
		rt.bind_run(zero)
		rt.use_terminal("lab3", true, 1)
		check(not rt.sync("phone") and not rt.sync("terminal","111") and not rt.data_synced,"no alternate bypass")
		var digits := ""
		if by_phone:
			var phone := PhoneModule.new()
			phone.reset()
			phone.run_seed = zero
			phone.puzzle = CampusTerminal.fresh(zero,2)
			phone.set_context({"held":true,"scene":"lab3","x":500.0,"y":500.0})
			phone.device.network = true
			phone.device.wireless = {"status":"complete","target":200,"elapsed":200}
			phone.device.download = {"status":"complete","target":60,"elapsed":60}
			check(phone.open_terminal(500,500) and phone.run_line("ls").contains("whitename"),"directory discoverable")
			phone.run_line("cd whitename")
			check(phone.run_line("cat pass.txt")==WhitelistAccess.encoded(zero),"virtual file from same run")
			check(CampusTerminal.run(phone.puzzle,"edit pass.txt x").get("error",false),"read-only")
			phone.restore(JSON.parse_string(JSON.stringify(phone.capture())))
			digits = WhitelistAccess.decode(phone.device.cipher)
			check(phone.xor_screen().contains(rt.access.code),"decrypted on powered phone")
			phone.device.network = false
			check(not phone.xor_screen().contains(rt.access.code),"decoder requires network")
		else:
			rt.take_events()
			for i in 32:
				rt.collect_paper()
				if i==4:
					var saved: Dictionary=JSON.parse_string(JSON.stringify(rt.capture()))
					check(rt.validate(saved)=="","clue slot valid")
					rt.restore(saved)
					rt.bind_run(zero)
				if rt.access.mask==255: break
			digits = WhitelistAccess.found(rt.access)
			check(digits==rt.access.code and digits[0]=="0","all clues available without a phone")
			var pity := WhitelistAccess.fresh(zero)
			pity.mask=127
			pity.miss=3
			check(WhitelistAccess.draw(pity)==7 and pity.mask==255, "guaranteed missing slip")
		check(rt.sync("phone" if by_phone else "terminal",digits),"verified sync")
		var old := rt.capture()
		old.erase("access")
		rt.restore(old)
		rt.bind_run(zero)
		check(rt.data_synced and rt.access.code==digits,"grandfather accepted slots")
		rt.use_gate("w",1)
		for n in 3:
			rt.choose(RoutesModule.QUESTIONS[rt.face_quiz.order[n]].answer,"easy")
		rt.choose(0,"easy")
		check(rt.ending=="face","either solution reaches the same gate and ending")


func test_internal() -> void:
	var campus := CampusData.make_module()
	var seed_text := ""
	var won := 0
	for seed_id in 1000:
		var s := OfficeRecord.fresh()
		for day in [1,1,1,2]: OfficeRecord.advance(s,day,str(seed_id),true)
		if s.open: won+=1
		else: seed_text = str(seed_id)
	check(won>790 and won<910 and seed_text!="","C02")
	var room := CampusData.layout("admin2")
	var spot := CampusGeometry.to_scene(room,CampusGeometry.tile_center(room,21,17))
	var pose := {"position":[spot.x,.05,spot.y+.18],"yaw":0.0,"pitch":0.0}
	check(campus.interact_at("admin2",pose).get("office_visit",false),"C01")
	for n in 3: campus.office_day(1,seed_text,true)
	check(campus.office.total==2 and not campus.office.open,"C01")
	campus.office_day(2,seed_text,true)
	var saved: Dictionary=JSON.parse_string(JSON.stringify(campus.capture()))
	check(campus.validate(saved)=="","C02")
	campus.restore(saved)
	campus.office_day(2,seed_text,true)
	check(not campus.office.open and campus.office.rolled==2 and campus.office.total==4,"C02")
	for day in range(3,50):
		campus.office_day(day,seed_text)
		if campus.office.open: break
	for key: String in OfficeRecord.DOORS: check(campus.is_open(key),"C03")
	spot = CampusGeometry.to_scene(room,CampusGeometry.tile_center(room,20,2))
	pose.position = [spot.x,.05,spot.y]
	check(campus.interact_at("admin2",pose).has("office_note"), "C03")
	campus.office.note = true
	var net := PhoneModule.new()
	net.reset()
	net.set_context({"scene":"lab3","x":500,"y":500})
	net.office_choose(campus.office,500,500)
	var row := OfficeRecord.question(campus.office,net.run_seed)
	saved=JSON.parse_string(JSON.stringify(campus.capture()))
	campus.restore(saved)
	check(same_json(row,OfficeRecord.question(campus.office,net.run_seed)),"C04")
	net.office_choose(campus.office,500,500,(int(campus.office.slot)+1)%3)
	check(net.termination.status=="idle","C04")
	net.office_choose(campus.office,500,500,int(campus.office.slot))
	check(net.termination.status=="accepted","C04")
	net.take_events()
	net.set_context({"held":false,"dead":false})
	net.tick_termination(0)
	check(net.termination.remaining==600,"C05")
	var stages := []
	for i in 599:
		net.tick_termination(1)
		if i==300:
			var state: Dictionary=JSON.parse_string(JSON.stringify(net.capture()))
			check(net.validate(state)=="","C05")
			net.restore(state)
		for e: Dictionary in net.take_events():
			if e.kind == "warning":
				if not stages.has(e.stage): stages.append(e.stage)
				if e.wave != 12: net.warned_wave = e.wave
				if e.wave == 70:
					var pending: Dictionary = JSON.parse_string(JSON.stringify(net.capture()))
					net.restore(pending)
			if e.kind == "sweep":
				check(net.consume_warning(e.wave) == (e.wave != 12) and not net.consume_warning(e.wave), "C05")
	check(net.termination.remaining==1 and stages==[0,1,2],"C05")
	var before := net.capture()
	net.tick_termination(1)
	net.tick_termination(1)
	check(net.take_events().filter(func(e):return e.kind=="ending").size()==1,"C05")
	net.restore(before)
	net.set_context({"dead":true})
	net.tick_termination(1)
	check(net.take_events().is_empty(),"C05")
