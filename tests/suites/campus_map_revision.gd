extends "res://tests/support/test_suite.gd"

const V1_PLAYER := {"position": [70.222, 0.05, 127.1], "pitch": 0.08, "yaw": -1.2}


func test_migration() -> void:
	var known := CampusData.room_ids().duplicate()
	known.append("out")
	var source := SessionFactory.create()
	var native: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/campus-save-v068.json"))
	check(source.validate(native, known).is_empty(), "a native v0.6.8 save passes legacy validation")
	var legacy_map: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CampusMapMigration.V1_LAYOUT))
	var old_mid := (float(legacy_map.bound.z0) + float(legacy_map.bound.z1)) * .5
	native.modules["anomaly.world"].data.traces.append({"k":"fence","room":null,"x":float(legacy_map.bound.x1)*2.0-6.0,"y":old_mid/CampusGeometry.U2M})
	var native_v2 := CampusMapMigration.single(native)
	var east: Dictionary = native_v2.modules["anomaly.world"].data.traces.back()
	var current_map := CampusData.campus_map()
	var walkable: Dictionary = CampusData.layout("out").bound
	check(absf(float(east.x)*CampusGeometry.U2M - float(current_map.bound.x1)*float(current_map.unit_scale) + 6.0*CampusGeometry.U2M)<.0001
		and absf(float(east.y)*CampusGeometry.U2M - (float(walkable.z0)+float(walkable.z1))*.5)<.0001,
		"a v0.6.8 fence trace midway along the wall stays halfway along the relocated east wall")
	var native_at: Array = native_v2.player.position
	var old_garage := CampusLandmarks.at_door(CampusData.layout("out"), "garw")
	check(source.validate(native_v2, known).is_empty() and Vector2(native_at[0], native_at[2]).distance_to(old_garage) < 8.0
		and int(native_v2.modules["items.bag"].data.counts.get("battery", 0)) == 2 and native_v2.modules["school.day"].data.san == 73.0,
		"native v0.6.8 garage save retains the entrance, the two batteries and SAN")
	source.start("out")
	var bag := source.modules.get_module(&"items.bag") as InventoryModule
	bag.add("battery")
	bag.add("battery")
	bag.place_on_ground("snack", "out", Vector3(70.222, .05, 127.1), 2)
	bag.place_on_ground("battery", "lab1", Vector3(2, .05, 3))
	var old := source.capture(V1_PLAYER)
	old.erase("map_version")
	var patrol: Dictionary = old.modules["patrol.world"].data.pat
	patrol.merge({"room":"out", "routeVersion":3, "x":70.222*9, "y":127.1*9, "locked":true, "permanent":true}, true)
	var input_copy := old.duplicate(true)
	var upgraded := CampusMapMigration.single(old)
	var at: Array = upgraded.player.position
	var expected := CampusLandmarks.at_door(CampusData.layout("out"), "garw")
	var dest := Vector2(at[0], at[2])
	var nav := CampusData.patrol_nav()
	var c := nav.cell("out", PatrolNav.point("out", dest.x*9, dest.y*9))
	check(dest.distance_to(expected)<8.0 and nav.is_free("out", c.x,c.y), "v0.6.8 saved at the garage resumes on a walkable approach to the same entrance")
	check(source.validate(upgraded,known).is_empty(), "updated native save passes full module validation")
	check(input_copy==old and upgraded.map_version==SaveSchema.MAP_VERSION and is_same(CampusMapMigration.single(upgraded), upgraded), "migration is in-memory and idempotent")
	var items: Array = upgraded.modules["items.bag"].data.ground
	check(items[0].quantity==2 and is_equal_approx(items[0].x, dest.x) and is_equal_approx(items[0].z, dest.y) and items[1]==old.modules["items.bag"].data.ground[1], "ground stacks and interior drops retain location and ownership")
	check(upgraded.modules["school.day"]==old.modules["school.day"] and upgraded.modules["items.bag"].data.counts==old.modules["items.bag"].data.counts and upgraded.clock==old.clock, "clock, school rules and inventory stay intact")
	var moved: Dictionary = upgraded.modules["patrol.world"].data.pat
	check(moved.routeVersion==PatrolModule.ROUTE_VERSION and moved.permanent and moved.locked and Vector2(moved.x,moved.y).distance_to(dest*9)<.01, "patrol world units, progress and lock survive the route rebuild")
	old.world_id="lab2"
	check(CampusMapMigration.single(old).player==old.player, "indoor feet and view are room-local")
	old.world_id="out"
	old.player.position=[-9900.0, -40.0, 9800.0]
	var rescued: Array = CampusMapMigration.single(old).player.position
	var cell := nav.cell("out", PatrolNav.point("out", rescued[0]*9,rescued[2]*9))
	check(nav.is_free("out",cell.x,cell.y) and rescued[1]>=0.0, "unmappable exterior position recovers to a safe floor")
	old.player.position = [0.0,400.0,90.0]
	var garage: Dictionary = old.modules["garage.world"].data
	garage.chase = {"distance":97.0, "hp":2, "pos":-1.5}
	var drive := CampusMapMigration.single(old)
	var gate := CampusGeometry.gate_center(CampusData.campus(),"n") * CampusGeometry.U2M
	var parked: Array = drive.player.position
	check(Vector2(parked[0], parked[2]).distance_to(gate) < 12 and parked[1] < 1, "old detached-road body returns beside the new north gate")
	check(drive.modules["garage.world"].data.chase == garage.chase, "driving progress, health and lane are independent of the campus")
	for bad: Variant in [0, 1.5, SaveSchema.MAP_VERSION + 1, "2", null]:
		old.map_version=bad
		check(not source.validate(old,known).is_empty(), "invalid map version rejected")
	var pack := {"v":1,"scenes":["out","teach1"],"pat":[[4,0,316,572]],"events":[[4,"note","hello",0,0,316,572]],"track":RunTrack.encode([[3,0,316,572,5],[4,1,97,95,8]])}
	var revised := CampusMapMigration.replay(pack)
	var decoded := RunTrack.decode(revised.track)
	check(decoded[0].slice(2,4) == revised.pat[0].slice(2,4) and revised.events[0].slice(5,7) == decoded[0].slice(2,4), "outdoor replay, events and patrol overlay stay aligned")
	check(decoded[1]==[4,1,97,95,8] and is_same(revised,CampusMapMigration.replay(revised)), "indoor replay points and headings retain their reference frame")
	source.stop()


func test_cooperation() -> void:
	var room := CooperativeRoom.new()
	room.add_member("a", "房主", true)
	room.add_member("b", "同学")
	for id: String in ["a","b"]: room.ready(id, true, "none")
	room.begin("map-revision")
	for id: String in ["a","b"]: room.loaded(id)
	var sim := CooperativeSimulation.new()
	root.add_child(sim)
	sim.setup(room, 39)
	var old := sim.capture()
	old.erase("map_version")
	for id: String in ["a","b"]: old.actors[id].session.erase("map_version")
	old.actors.a.session.world_id="out"
	old.actors.a.session.player=V1_PLAYER.duplicate(true)
	var interior: Dictionary = old.actors.b.session.player.duplicate(true)
	var serial := int(old["items"]["serial"]) + 1
	old["items"]["serial"]=serial
	old["items"]["ground"].append({"id":"battery","uid":"item-%d"%serial,"world":"out","x":70.222,"y":.05,"z":127.1})
	check(CooperativeValidation.validate(old).is_empty(), "a legacy two-player room can be loaded")
	var updated := CampusMapMigration.cooperative(old)
	check(CooperativeValidation.validate(updated).is_empty(), "migrated actors and the shared item ledger validate together")
	sim.restore(old)
	var restored := sim.capture()
	var item: Dictionary = restored["items"]["ground"].back()
	var at: Array = restored.actors.a.session.player.position
	check(absf(item.x-at[0])<.02 and absf(item.z-at[2])<.02 and item.uid=="item-%d"%serial, "host restores the shared item once at the migrated actor's feet")
	check(restored.actors.b.session.player==interior and restored.actors.b.session.map_version==SaveSchema.MAP_VERSION, "the indoor member keeps their own pose")
	updated.actors.a.session.map_version=1
	check(not CooperativeValidation.validate(updated).is_empty(), "mixed actor and room revisions reject before applying state")
	var plan := CampusData.campus_map()
	var fence_x := float(plan.bound.x1)*float(plan.unit_scale)/CampusGeometry.U2M-6.0
	var guest := sim.actor("b")
	sim.travel(guest, "out", {"position":[fence_x*CampusGeometry.U2M-2.0, .05, 90.0],"yaw":0.0,"pitch":0.0})
	var effect := guest.feature(&"anomaly.world") as AnomalyModule
	effect.an.merge({"id":"necker","active":true,"t":20.0},true)
	sim.gameplay.anomaly_owner = guest.id
	sim.gameplay._anomaly_tick(1.0/60.0)
	var trace: Dictionary = effect.traces.back()
	check(is_equal_approx(trace.x,fence_x) and is_equal_approx(trace.y*CampusGeometry.U2M,90.0)
		and (sim.actor("a").feature(&"anomaly.world") as AnomalyModule).traces.is_empty(),
		"finishing a guest's fence encounter through the host leaves the mark on that guest's stretch of the east wall")
	sim.restore(sim.capture())
	check(same_json((sim.actor("b").feature(&"anomaly.world") as AnomalyModule).traces,[trace]),
		"the personal east-wall mark survives the room checkpoint")
	sim.queue_free()
	await _frames(2)
