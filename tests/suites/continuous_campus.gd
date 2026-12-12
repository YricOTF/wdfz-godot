extends "res://tests/support/test_suite.gd"


func test_collision() -> void:
	var worlds: Array[CampusWorld] = []
	var space := CampusSpace.new(CampusData.rooms(),CampusData.layout("out"),CampusData.campus())
	_check_footprint_index(space)
	# Independent holes in one sheet of masonry keep one material surface throughout.
	var panel := QuadMesh.new()
	panel.size = Vector2(18, 3)
	var cut_panel: Mesh = panel
	for i in 7:
		var x := float(i-3)*2.0
		cut_panel = CampusShell._subtract(cut_panel, Transform3D.IDENTITY, AABB(Vector3(x-.30,-.8,-.2),Vector3(.60,1.6,.4)))
		check(cut_panel.get_surface_count() == 1, "successive campus openings retain one surface per source material")
	var panel_faces := cut_panel.generate_triangle_mesh()
	check(panel_faces.intersect_segment(Vector3(0,0,.4),Vector3(0,0,-.4)).is_empty()
		and not panel_faces.intersect_segment(Vector3(1,0,.4),Vector3(1,0,-.4)).is_empty(), "the cut wall keeps solid masonry between adjacent openings")
	var wall := BoxMesh.new()
	wall.size=Vector3(5,10,.2)
	var xf := Transform3D(Basis.IDENTITY,Vector3(0,5,0))
	var floors := ["teach1","teach2","teach3","teach4"]
	var parts := CampusShell._floor_parts(wall,xf,"teach2",CampusShell._bands(floors,space))
	check(parts.size()==5 and parts.has(CampusShell.ROOFLINE),"a tall facade retains the strips between its four playable storeys")
	for id: String in floors:
		var bounds: AABB=xf*(parts[id] as Mesh).get_aabb()
		var y:=space.frame(id).origin.y
		check(bounds.position.y>=y-.001 and bounds.end.y<=y+3.201,"facade "+id+" cannot cover another storey's open doorway")
	var shafts: Array[Dictionary]=[{"rect":Rect2(-1,-1,2,2),"floors":["lift_teach"]}]
	var broad_wall:=QuadMesh.new()
	broad_wall.size=Vector2(34,2)
	var flat:=Transform3D(Basis.IDENTITY,Vector3(0,1,0))
	var pieces:=CampusShell._partition_faces(broad_wall,flat,shafts,space)
	check(pieces.has("lift_teach") and pieces.has("") and absf((pieces.lift_teach as Mesh).get_aabb().size.x-2)<.001,"a 34 m exterior wall loses only the two metres inside the shaft footprint")
	var area:=0.0
	for part: Mesh in pieces.values():
		var faces:=part.get_faces()
		for i in range(0,faces.size(),3): area+=(faces[i+1]-faces[i]).cross(faces[i+2]-faces[i]).length()*.5
	check(absf(area-68)<.001,"cutting across the shaft retains the complete visible wall area")
	for id: String in space.frames:
		var world := CampusWorld.new()
		world.scene_id=id
		world.space=space
		world.resident=true
		world.collision_only=true
		world.transform=space.frame(id)
		worlds.append(world)
		root.add_child(world)
	await _frames(2)
	for stair: Dictionary in space.campus.stair_layout:
		for level in stair.rooms.size():
			var id: String=stair.rooms[level]
			var port:=CampusPortals.stair_port(stair,level,space.rooms,space.outside)
			var p:=CampusGeometry.to_scene(space.rooms.get(id),port.p)
			var a:=space.frame(id)*Vector3(p.x,0,p.y)
			var b:=space.frame(stair.id)*Vector3(0,level*float(stair.rise),-2.8)
			check(a.distance_to(b)<.001,"align "+id+" "+String(stair.id))
			for d: float in [-.7,0,.7,1.4]:
				var point: Vector3=space.frame(stair.id)*Vector3(0,level*float(stair.rise)+.92,-2.8+d)
				free_at(point,"stair "+id+" "+String(stair.id)+" d="+str(d))
		if stair.host in ["lab","admin","teach"]:
			var way := CampusPortals.stair_line(stair.rooms.size(),stair.rise,CampusPortals.stair_half_width(stair))
			var state := root.world_3d.direct_space_state
			for i in range(1,way.size()):
				var start := Vector3(way[i-1].x,way[i-1].h,way[i-1].z)
				var end := Vector3(way[i].x,way[i].h,way[i].z)
				var steps := ceili(start.distance_to(end)/.32)
				for n in steps:
					var feet: Vector3 = space.frame(stair.id)*start.lerp(end,float(n)/steps)
					var label := "%s flight %d sample %d" % [stair.id,i,n]
					free_at(feet+Vector3.UP*.94,label)
					var support := PhysicsRayQueryParameters3D.create(feet+Vector3.UP*.25,feet-Vector3.UP*.24,1)
					check(not state.intersect_ray(support).is_empty(), "floor under "+label)
	# Both corridors pass the east teaching stair at different heights.
	var east_stair := space.frame("stair_teach_e")
	for surface: Dictionary in CampusData.rules().stair_surfaces("stair_teach_e"):
		if is_equal_approx(float(surface.h0), float(surface.h1)) or minf(surface.h0, surface.h1) >= 6.4: continue
		var x := (float(surface.x0) + float(surface.x1)) * .5
		for z: float in [1.4, 2.4, 3.4, 4.4, 5.4]:
			var height := CampusPortals.surface_height(surface, z)
			free_at(east_stair * Vector3(x, height + .94, z), "east teaching stair flight beside a corridor")
	for door: Dictionary in space.campus.campus_doors.doors:
		var port:=CampusGeometry.door_port(space.rooms[door.room],door)
		var p:=CampusGeometry.to_scene(space.rooms[door.room],port.p)
		for d: float in [-1,0,1]:
			var point:=space.frame(door.room)*Vector3(p.x+port.n.x*d,.92,p.y+port.n.y*d)
			free_at(point,"door "+String(door.room)+" "+str(d))
	for id: String in space.frames:
		for link: Dictionary in CampusPortals.link_ports(space.campus.get("campus_link",{}),space.rooms,id):
			var port: Dictionary=link.self
			var p:=CampusGeometry.to_scene(space.rooms[id],port.p)
			var peer: String = link.peer.room
			var entrance := CampusGeometry.to_scene(space.rooms[peer], link.peer.p)
			check((space.frame(id) * Vector3(p.x, 0, p.y)).is_equal_approx(space.frame(peer) * Vector3(entrance.x, 0, entrance.y)),
				"the bridge and its room share the same physical threshold: " + id)
			for d: float in [-.8,0,.8]:
				free_at(space.frame(id)*Vector3(p.x+port.n.x*d,.92,p.y+port.n.y*d),"bridge "+id+" "+str(d))
	# Ground-floor galleries originally left a street column inside a bridge,
	# beyond the doorway itself. Sweep the approaches and the complete deck.
	for id: String in ["link1_1", "link2_1"]:
		var deck := space.local_bounds(id)
		for offset: float in [-.85, -.28, 0, .28, .85]:
			var from := space.frame(id) * Vector3(offset, 1.5, deck.position.y - .45)
			var to := space.frame(id) * Vector3(offset, 1.5, deck.end.y + .45)
			var ray := PhysicsRayQueryParameters3D.create(from, to, 1)
			check(root.world_3d.direct_space_state.intersect_ray(ray).is_empty(),
				"the ground-floor bridge stays open along its full length at %s/%s" % [id, offset])
	for host: String in ["teach1", "gear1", "admin1", "lab1", "dorm1", "dorm4", "canteen1"]:
		var center := space.frame(host).origin
		var previous := {"position":[center.x, .05, center.z], "yaw":.4, "pitch":.1}
		var safe := space.outdoor_resume_pose(previous)
		check(safe.position != previous.position and safe.yaw == previous.yaw, "an old outdoor save inside " + host + " moves to its entrance")
		free_at(Vector3(safe.position[0], safe.position[1] + .87, safe.position[2]), "old outdoor save outside " + host)
	for id: String in ["stair_teach_w", "stair_teach_e"]:
		var centre := space.stair_bounds(id).get_center()
		var safe := space.outdoor_resume_pose({"position": [centre.x, .05, centre.y], "yaw": .4, "pitch": .1})
		check(safe.position != [centre.x, .05, centre.y], "a v0.6.3 plaza save moves outside the relocated " + id)
		free_at(Vector3(safe.position[0], .92, safe.position[2]), "old plaza save after moving " + id)
	var lift:=ElevatorModule.new(space.rooms)
	lift.reset()
	lift.lifts.teach.door=1.0
	lift.lifts.lab.door=1.0
	lift.lifts.admin.door=1.0
	for node: CampusWorld in worlds: node.apply_lift_doors(lift)
	await _frames(2)
	for id: String in ["teach1","lab1","admin1"]:
		for d: float in [1.0,.4,0,-.7,-1.2]:
			var local:=CampusGeometry.to_scene(space.rooms[id],lift.world(id,d,0))
			free_at(space.frame(id)*Vector3(local.x,.92,local.y),"lift "+id+" "+str(d))
	for world in worlds:
		if world.layout.get("walls",[]).is_empty() or world.scene_id in ElevatorModule.CARS: continue
		var gallery := world._gallery_edge(world._extent())
		var cut := space.cabin_cut(world.scene_id)
		for wall_rect: Dictionary in world.layout.walls:
			var rect := world._rect_of(wall_rect)
			for piece in CampusSpace.subtract_rect(rect, cut):
				for masonry in CampusSpace.subtract_rect(piece, gallery):
					var center := masonry.get_center()
					check(_shape_at(world, Vector3(center.x, 1.2, center.y), "wall"),
						"solid masonry blocks at eye height in %s at %s" % [world.scene_id, center])
				var rail := piece.intersection(gallery)
				if rail.has_area():
					check(_shape_at(world, Vector3(rail.get_center().x, .65, gallery.position.y + .08), "gallery_rail"),
						"the visible gallery railing still stops a walking player on " + world.scene_id)
		if gallery.has_area():
			for x: float in [-15, -6, 8, 18]:
				var inside := world.to_global(Vector3(x, CameraMotion.EYE, gallery.position.y - .3))
				var outside := world.to_global(Vector3(x, CameraMotion.EYE, gallery.end.y + .3))
				var ray := PhysicsRayQueryParameters3D.create(inside, outside, 1)
				check(root.world_3d.direct_space_state.intersect_ray(ray).is_empty(),
					"the open air above the gallery railing has no wall in %s at x=%s" % [world.scene_id, x])
		if world.layout.get("host") == "teach":
			var desks := (world.get_node("Collision") as StaticBody3D).get_children().filter(func(shape: Node) -> bool: return shape.get_meta("kind", "") == "desk")
			var places := 0
			for row: String in world.layout.grid: places += row.count("d") + row.count("P")
			check(desks.size() == places, "each classroom desk has one tabletop on " + world.scene_id)
			if not desks.is_empty():
				var table := (desks[0] as Node3D).position
				var chair := table + Vector3(.4 + CampusArchitecture.DESK_SETBACK, 0, 0)
				check(_shape_at(world, Vector3(table.x, .6, table.z), "desk") and not _shape_at(world, Vector3(table.x, 1.0, table.z), "desk"), "desk collision ends at its tabletop")
				check(_shape_at(world, Vector3(chair.x, .3, chair.z), "chair") and not _shape_at(world, Vector3(chair.x, .9, chair.z), "chair"), "chair collision leaves the seated head and torso clear")
	# The garage stair only replaces the middle of a seven-metre outdoor obstruction.
	var kiosk: Dictionary = space.outside.objects.filter(func(o: Dictionary) -> bool: return o.id == "garw")[0]
	var scale_m := float(space.outside.SC) * CampusGeometry.U2M
	for dir: float in [-1,1]:
		var x := (float(kiosk.x) if dir < 0 else float(kiosk.x + kiosk.w)) * scale_m - dir * .055
		var outside := Vector3(x+.2*dir,1.2,(float(kiosk.y)+.5*float(kiosk.h))*scale_m-.17)
		var ray:=PhysicsRayQueryParameters3D.create(outside,outside-Vector3.RIGHT*dir*.4,1)
		var hit:=root.world_3d.direct_space_state.intersect_ray(ray)
		check(not hit.is_empty() and hit.collider.get_parent().scene_id=="out","shaft cut retains the outdoor wall beyond each side")
	await _check_terrace(space)
	await _check_garage_entrance(space)
	for bounds: AABB in space.lift_walls():
		var point:=bounds.get_center()
		var across:=(Vector3.RIGHT if bounds.size.x<bounds.size.z else Vector3.BACK)*.19
		for sign_value: float in [-1,1]:
			var ray:=PhysicsRayQueryParameters3D.create(point+across*sign_value,point-across*sign_value,1)
			var hit:=root.world_3d.direct_space_state.intersect_ray(ray)
			check(not hit.is_empty(),"fixed shaft blocks from either side while car is downstairs")
	for world: CampusWorld in worlds: world.queue_free()
	await _frames(2)


func _shape_at(world: CampusWorld, local: Vector3, kind: String) -> bool:
	var body := world.get_node("Collision") as StaticBody3D
	var query := PhysicsPointQueryParameters3D.new()
	query.position = world.to_global(local)
	query.collision_mask = 1
	for hit in root.world_3d.direct_space_state.intersect_point(query, 32):
		if hit.collider == body:
			var shape := body.shape_owner_get_owner(body.shape_find_owner(hit.shape))
			if shape.get_meta("kind", "") == kind: return true
	return false


func _check_footprint_index(space: CampusSpace) -> void:
	var footprints: Array[Dictionary] = [
		{"rect": Rect2(30, -2, 2, 4), "floors": ["lift_teach"]},
		{"rect": Rect2(20, -8, 20, 16), "floors": ["teach1"]},
		{"rect": Rect2(-40, -4, 10, 8), "floors": ["lab1"]},
	]
	var grid := CampusShell._index_footprints(footprints)
	for x: float in [-34.0, -32.0, 0.0, 30.5, 31.5, 32.0, 33.0]:
		var box := AABB(Vector3(x, 1, 0), Vector3(.8, 1, .2))
		var nearby := CampusShell._candidates(box, footprints, grid)
		check(CampusShell._box_owner(box, nearby, space) == CampusShell._box_owner(box, footprints, space),
			"facade footprint index preserves shaft priority and shared edges at x=" + str(x))


func _check_terrace(space: CampusSpace) -> void:
	var terrace: Dictionary = space.outside.terrace
	var stair: Dictionary = terrace.stairs
	var center_x := .5 * float(stair.x0 + stair.x1)
	var top := float(terrace.height)
	var state := root.world_3d.direct_space_state
	for x: float in [float(stair.x0)-1.0, float(stair.x1)+2.0, space.local_bounds("out").get_center().x]:
		var edge := Vector3(x, top+.55, terrace.edge_z)
		check(not state.intersect_ray(PhysicsRayQueryParameters3D.create(edge+Vector3.FORWARD,edge+Vector3.BACK,1)).is_empty(),"the raised garden rail blocks both sides of the stair opening")
	var player: PlayerController = preload("res://game/presentation/actors/player.tscn").instantiate()
	root.add_child(player)
	player.set_physics_process(false)
	for up in [true,false]:
		player.global_position = Vector3(center_x, .045 if up else top+.045, float(stair.z0)-.9 if up else float(stair.z1)+.9)
		player.velocity = Vector3.ZERO
		for tick in 120:
			await physics_frame
			var direction := Vector2.DOWN if up else Vector2.UP
			CharacterMotor.advance(player, direction if tick < 100 else Vector2.ZERO, 0.0, true, 1.0, 1.0/60.0)
		var passed := player.global_position.z > float(stair.z1)+.3 if up else player.global_position.z < float(stair.z0)-.3
		check(passed and player.is_on_floor() and absf(player.global_position.y-(top if up else 0.0)) < .03, "actual character walks across the terrace stair in both directions")
	player.queue_free()


func _check_garage_entrance(space: CampusSpace) -> void:
	var shaft := space.frame("stair_garage")
	var street := space.frame("out").origin.y
	var physics := root.world_3d.direct_space_state
	var model := Node3D.new()
	var kiosk := MeshInstance3D.new()
	var front := BoxMesh.new()
	front.size = Vector3(5, 3, .16)
	kiosk.mesh = front
	kiosk.position = shaft * Vector3(0, street - shaft.origin.y + 1.5, .22)
	model.add_child(kiosk)
	var paving := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(12, 24)
	paving.mesh = plane
	paving.position = Vector3(shaft.origin.x, street, shaft.origin.z)
	model.add_child(paving)
	CampusShell.partition(model, space)
	var visual := VisualGround.new()
	for height: float in [.6, 1.55, 2.15, 2.6]:
		for x: float in [0.0, 1.22]:
			var start := shaft * Vector3(x, street - shaft.origin.y + height, -.4)
			var end := shaft * Vector3(x, street - shaft.origin.y + height, .8)
			var blocked := false
			for piece: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
				if is_finite(visual._hit(piece.mesh, CampusShell._transform(piece, model), start, end)): blocked = true
			check(blocked == (height > StairLining.CLEAR_HEIGHT), "upper garage landing is visibly open under the kiosk header at %s/%s" % [x, height])
	var visible_paving := paving.mesh.generate_triangle_mesh()
	var edges: Array[Vector2] = [Vector2(-1.6, -2.05), Vector2(1.6, -2.05), Vector2(0, -3.15)]
	for z: float in [-0.7, 3.4, 7.05]:
		edges.append(Vector2(-2.48, z))
		edges.append(Vector2(2.48, z))
	for x: float in [-1.7, 0.0, 1.7]:
		edges.append(Vector2(x, 7.52))
	for edge in edges:
		var p := shaft * Vector3(edge.x, 0, edge.y)
		p.y = street
		var hit := physics.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * .15, p - Vector3.UP * .3, 1))
		check(not hit.is_empty() and absf(hit.position.y - street) < .02, "pavement supports the garage perimeter at %s" % edge)
		var local := p - paving.position
		check(not visible_paving.intersect_segment(local + Vector3.UP, local - Vector3.UP).is_empty(), "visible street reaches the same garage edge at %s" % edge)
	for x: float in [-1.25, 1.25]:
		var p := shaft * Vector3(x, 0, 3.2)
		p.y = street
		var hit := physics.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * .15, p - Vector3.UP * 4.0, 1))
		var depth := 2.4 if x < 0 else .8
		check(not hit.is_empty() and absf(hit.position.y - (street - depth)) < .03, "both descending flights remain open at %s" % x)
		var local := p - paving.position
		check(visible_paving.intersect_segment(local + Vector3.UP, local - Vector3.UP).is_empty(), "outdoor paving leaves the visible flight open at %s" % x)
	model.free()
	var player: PlayerController = preload("res://game/presentation/actors/player.tscn").instantiate()
	root.add_child(player)
	player.set_physics_process(false)
	for side: float in [-1.0, 1.0]:
		var start := shaft * Vector3(side * 1.65, 0, -4.3)
		start.y = street + .04
		player.global_position = start
		player.velocity = Vector3.ZERO
		for tick in 105:
			await physics_frame
			var axis := Vector2.DOWN if tick < 36 else Vector2.ZERO
			CharacterMotor.advance(player, axis, shaft.basis.get_euler().y, true, 1.0, 1.0 / 60.0)
		var finish := shaft.affine_inverse() * player.global_position
		check(finish.z > -2.2 and player.is_on_floor() and absf(player.global_position.y - street) < .03, "sprinting past the garage entrance jamb stays on the pavement on side %s" % side)
	player.queue_free()
	for id: String in ["stair_garage", "garage1"]:
		var valid_pose := {"position": [0.0, 0.0, 0.0], "yaw": 1.0, "pitch": -.2}
		check(space.garage_resume_pose(id, valid_pose) == valid_pose, "legal below-street saves use the local floor in " + id)
		var fallen := {"position": [0.0, -25.0, 0.0], "yaw": 1.0, "pitch": -.2}
		var rescued := space.garage_resume_pose(id, fallen)
		var at: Array = rescued.position
		var feet := space.frame(id) * Vector3(at[0], at[1], at[2])
		var ground := physics.intersect_ray(PhysicsRayQueryParameters3D.create(feet, feet - Vector3.UP * .12, 1))
		check(not ground.is_empty() and fallen.position[1] == -25.0 and rescued.yaw == fallen.yaw and rescued.pitch == fallen.pitch, "load restores solid footing and the saved view in " + id)


func free_at(p: Vector3,label: String) -> void:
	var shape:=CapsuleShape3D.new()
	shape.radius=.32
	shape.height=1.72
	var query:=PhysicsShapeQueryParameters3D.new()
	query.shape=shape
	query.collision_mask=1
	query.transform=Transform3D(Basis.IDENTITY,p)
	var hits:=root.world_3d.direct_space_state.intersect_shape(query,10)
	var desc:=[]
	for hit in hits:
		var owner: CollisionObject3D=hit.collider
		var node:=owner.shape_owner_get_owner(owner.shape_find_owner(hit.shape))
		desc.append(str(owner.get_parent().scene_id)+":"+str(node.get_meta("kind","?")))
	check(hits.is_empty(),label+" "+str(p)+" hits "+str(desc))


func test_runtime() -> void:
	var app: GameApp = APP.instantiate()
	app.saves = SaveStore.new(_test_path.get_base_dir()+"/resident/slot.json")
	app.settings = GameSettings.new(app.saves.side_path("settings.json"))
	root.add_child(app)
	await _frames(2)
	var loading_at := Time.get_ticks_msec()
	app._load_then("teach1", app.start_new_game)
	var reported := -1
	while app.starting():
		if is_instance_valid(app.router.resident):
			var progress := app.router.resident.regions.size() / 10
			if progress != reported:
				reported = progress
				print("CASE: resident preparation ", app.router.resident.regions.size(), "/", app.router.resident.space.frames.size())
		await _frames(1)
	print("CAMPUS LOAD: ",Time.get_ticks_msec()-loading_at," ms")
	app.set_physics_process(false)
	app._stand_up()
	app.player.set_physics_process(false)
	var school: CampusResident = app.router.resident
	var known := app.router.known_ids()
	check(school.space.frames.keys().all(func(id: String) -> bool: return known.has(id)),
		"every resident map region can be entered and restored through the game scene router")
	var model := app._campus_world().get_node("Model")
	var collision := app._campus_world().get_node("Collision")
	check(school.regions.size() == school.space.frames.size() and school.builds == school.regions.size()
		and (CampusSpace.BRIDGES + CampusSpace.DORM_PASSAGES).all(func(id: String) -> bool: return school.regions.has(id)), "every playable region and connecting floor is prepared once")
	for region: CampusWorld in school.regions.values():
		check(region.get_world_3d() == app.player.get_world_3d(), region.scene_id+" shares the school physics world")
		check(region.door_previews.is_empty() and region._shaft_levels.is_empty(), region.scene_id+" uses real neighbours without preview copies")
	check(school.regions.out.get_node_or_null("Model/"+CampusShell.ROOFLINE)!=null,"the occupied school retains an independent exterior roof")
	var rules:=app.campus()
	for floor_index in range(1,6):
		var floor_id:="teach%d" % floor_index
		var room:=CampusData.layout(floor_id)
		for col in [10,22,34,46]:
			var desk:=CampusGeometry.tile_center(room,col,10)+Vector2(0,float(room.th)*.5)
			for side: float in [-1,1]:
				var standing:=desk+Vector2(0,side*9.0)
				var aim:=_campus_pose(room,standing,-side*PI/2)
				var reply:=rules.interact_at(floor_id,aim)
				check(reply.get("podium")==[col,10],"the real desk can be used from both aisles at %s/%s" % [floor_id,col])
			if floor_index==1 and col==46:
				var exact:=_campus_pose(room,desk+Vector2(0,9),-PI/2)
				app.player.place(exact)
				check(rules.hint(floor_id,exact)=="看移交单","the handover prompt matches its desk")
				app._campus_interact()
				check(app.ui.choice_open() and app.investigation().visible("notice"),"using the lectern opens the transfer note in live single player")
				if app.ui.choice_open(): app._choice_made(1)
				check(app.items().has("chalk"),"the lectern choice really gives chalk")
	app.player._look_pitch=-1.30
	app._process(.03)
	check(not app.player.has_node("FirstPersonBody") and is_instance_valid(app._hands),"looking down keeps the hand view without spawning a local body")
	var port := CampusGeometry.door_port(CampusData.layout("teach1"), CampusData.campus().campus_doors.doors[0])
	app.player.place(_campus_pose(CampusData.layout("teach1"),port.p,PI*.5))
	app.player.set_touch_move(Vector2(0,-1))
	app.player.set_touch_sprint(true)
	app.player.velocity=Vector3(.5,0,2)
	var position := app.player.global_position
	var forward := -app.player.camera.global_basis.z
	app.travel("out", _pose(), true)
	check(app.player.global_position.distance_to(position)<.0001 and (-app.player.camera.global_basis.z).distance_to(forward)<.0001,"ordinary crossing preserves actual position and gaze")
	check(app.player.velocity==Vector3(.5,0,2) and app.player._touch_move==Vector2(0,-1) and app.player._touch_sprint,"ordinary crossing preserves momentum and held touch controls")
	var dining := CampusData.layout("canteen1")
	var dining_door: Dictionary = CampusData.campus().campus_doors.doors.back()
	var dining_port := CampusGeometry.door_port(dining, dining_door)
	var local := _campus_pose(dining, (dining_port.p as Vector2) + Vector2(0, .5), PI * .5)
	var exit := rules.crossing("canteen1", local)
	check(exit.get("world") == "out" and absf(float(exit.pose.yaw) - PI * .5) < .001, "walking out of the dining hall faces west into the courtyard")
	var inward := _campus_pose(dining, (dining_port.p as Vector2) - Vector2(0, .5), -PI * .5)
	var street := school.space.global_pose("canteen1", inward)
	var entry := rules.crossing("out", street)
	var returned: Array = entry.get("pose", {}).get("position", [INF, INF, INF])
	var expected: Array = inward.position
	check(entry.get("world") == "canteen1" and Vector3(returned[0], returned[1], returned[2]).distance_to(
		Vector3(expected[0], expected[1], expected[2])) < .0001 and absf(float(entry.pose.yaw) - float(inward.yaw)) < .0001,
		"the west courtyard door restores the dining hall's local position and facing")
	var initial_builds := school.builds
	for id: String in ["teach2", "link1_4", "stair_teach_w", "dorm_link3", "garage1", "lift_teach", "teach1"]:
		app.travel(id,CampusData.rules().default_spawn(id),false)
		check(school.builds == initial_builds, "visiting " + id + " reuses its existing physical region")
	check(app._campus_world().get_node("Model")==model and app._campus_world().get_node("Collision")==collision,"returning retains original mesh and collider objects")
	var lift:=app.elevator()
	lift.reset()
	var crowd:=lift.crowd
	lift.crowd=null
	var cabin:=lift.world("teach1",-1.2,0)
	app.travel("teach1",_campus_pose(CampusData.layout("teach1"),cabin,0),false)
	lift._enter_cabin("teach",1)
	lift.ride.rare=false
	lift.ride.pending=3
	var boarded_at:=app.player.global_position
	app._apply_result(lift._depart("teach1",app.player.capture_pose()))
	check(app.session.world_id=="lift_teach" and app.player.global_position.distance_to(boarded_at)<.001,"departure keeps the rider in the same physical cabin")
	app._campus_step(1.7)
	check(absf(app.player.global_position.y-boarded_at.y-3.2)<.001,"the moving cabin carries the player through the shared school")
	app._campus_step(1.7)
	check(app.session.world_id=="teach3" and absf(app.player.global_position.y-boarded_at.y-6.4)<.001,"arrival keeps physical height while returning to floor-local rules")
	lift.crowd=crowd
	app.travel("teach1",CampusData.rules().start_pose(),false)
	var options:=app.settings.graphics().duplicate()
	options.sun_shadows=0
	school.configure_graphics(options,app.player.camera)
	check(school.regions.lab3.render_options.sun_shadows==0 and school.regions.out.render_options.sun_shadows==0,"graphics options reach dormant regions and the exterior")
	check(not school.regions.lab3.is_processing() and school.regions.teach1.is_processing(),"dormant regions retain geometry without per-frame presentation work")
	app.campus().restore({"open_doors":["teach1:10:15"]})
	app._sync_world()
	await _frames(2)
	check(school.regions.teach1._door_bodies["teach1:10:15"].disabled,"door rules reach persistent colliders")
	app.travel("portal_tunnel",CampusData.rules().default_spawn("portal_tunnel"),false)
	check(not school.visible and school.regions.teach1.get_node("Collision").collision_layer==0,"special space suspends the school physics")
	app.travel("teach1",CampusData.rules().start_pose(),false)
	check(school.visible and school.regions.teach1.get_node("Collision").collision_layer==1,"returning restores the same school")
	app.school().tsec=1380
	app._sync_world()
	app.save_game(true)
	var pose := app.player.capture_pose()
	app.travel("out",_pose(),false)
	app.load_game()
	check(app.session.world_id=="teach1" and same_json(pose,app.player.capture_pose()),"local-coordinate save reloads in the unified world")
	check(app._campus_world().lighting.clock_minutes==1380,"read restores night lighting before the first frame")
	var environments := school.find_children("*","WorldEnvironment",true,false)
	check(environments.size()==1,"only one environment controls the persistent school")
	var garage_junction := school.space.stair_bounds("stair_garage").get_center()
	var damaged := {"position": [garage_junction.x, -24.0, garage_junction.y], "yaw": .7, "pitch": -.3}
	app.travel("out", damaged, false)
	app.save_game(true)
	app.load_game()
	var restored := app.player.capture_pose()
	check(app.session.world_id == "out" and absf(app.player.global_position.y - .05) < .001 and absf(restored.yaw - damaged.yaw) < .001 and absf(restored.pitch - damaged.pitch) < .001, "loading a run saved under the old garage rim puts the player on the street with the same view")
	await check_presentations(app)
	test_portal_continuity(app)
	app.return_to_menu()
	await _frames(2)
	check(not is_instance_valid(school) and app.router.coordinate_frame.transform==Transform3D.IDENTITY,"menu releases the complete school and coordinate frame")
	var installed := [false]
	app._load_then("teach1",func() -> void: installed[0]=true)
	app.return_to_menu()
	await _frames(3)
	check(not installed[0] and not app.starting() and not is_instance_valid(app.router.resident),"cancelled initial load cannot recreate the school or install a stale session")
	app.queue_free()
	await _frames(2)


func test_portal_continuity(app: GameApp) -> void:
	var school := app.router.resident
	var lift := app.elevator()
	var covered := {}
	app.school().day = 3
	for portal: Dictionary in CampusConnections.resident_portals(school.space):
		var a: String = portal["a"]
		var b: String = portal["b"]
		# The fixture jumps to every doorway without a frame for prefetch.
		# Warm both ends before comparing their fully detailed rendering.
		school.prepare(a)
		school.prepare(b)
		covered[a] = true
		covered[b] = true
		if a.begins_with("lift_"):
			lift.lifts[a.trim_prefix("lift_")]["floor"] = school.space.rooms[b]["floor"]
			school.update_lifts(lift)
		var at: Vector3 = portal["at"] + Vector3.UP * .05
		var pose := {"position": [at.x, at.y, at.z], "yaw": .55, "pitch": -.15}
		var label := a + " / " + b
		for minutes: float in [730.0, 1100.0, 1350.0]:
			app.school().tsec = minutes
			app.anomaly().an["active"] = true
			app.anomaly().an["id"] = "blackout" if minutes == 1350.0 else "rain"
			app.dread().visits.clear() # Compare the shared view without the deliberate revisit scares.
			check(app.travel(a, school.space.local_pose(a, pose), false).is_empty(), "can approach " + label)
			check(school.regions[a].get_node("Model").visible and school.regions[b].get_node("Model").visible, "both models are visible at " + label)
			var visuals := _portal_visuals(school)
			var light := app._campus_world().lighting
			light.time = 19.0
			light.overcast = .6
			app._update_campus_lighting(app._campus_world(), 0)
			var shared := _portal_light_levels(light)
			for destination: String in [b, a]:
				app.dread().visits.clear()
				check(app.travel(destination, pose, true).is_empty(), "can cross " + label + " toward " + destination)
				check(app.player.global_position.distance_to(at) < .001 and _portal_visuals(school) == visuals, "the same position sees the same surfaces through " + label + " toward " + destination)
				light = app._campus_world().lighting
				check(is_equal_approx(light.time, 19.0) and is_equal_approx(light.overcast, .6), "lighting and rain keep their phase through " + label)
				check(_portal_light_levels(light).is_equal_approx(shared), "sky, camera fill and fog stay continuous through %s at %d" % [label, minutes])
	check(covered.size() == school.regions.size(), "every resident region has a tested crossing")
	app.anomaly().an["active"] = false
	for id: String in CampusSpace.SEPARATE:
		check(app.travel(id, CampusData.rules().default_spawn(id), false).is_empty() and not school.visible, "isolated world keeps its own visuals on entry: " + id)
		check(app.travel("teach1", CampusData.rules().start_pose(), false).is_empty() and school.visible, "returning restores the school after " + id)


func _portal_light_levels(light: CampusLighting) -> Vector4:
	return Vector4(light.env.ambient_light_energy, light.env.fog_density, light.cam_light.light_energy, light.post_exposure)


func _portal_visuals(school: CampusResident) -> Array[bool]:
	var result: Array[bool] = []
	for world: CampusWorld in school.regions.values():
		var model := world.get_node_or_null("Model") as Node3D
		result.append(model != null and model.is_visible_in_tree())
		result.append(world._fixed_props != null and world._fixed_props.is_visible_in_tree())
	for facade: Node3D in (school.regions.out as CampusWorld).shells.values():
		result.append(facade.is_visible_in_tree())
	return result


func check_presentations(app: GameApp) -> void:
	app.travel("lab1",CampusData.rules().default_spawn("lab1"),false)
	var lab := app._campus_world()
	var cut:=EndingCut.new()
	app.add_child(cut)
	cut.begin("portal",lab,CampusData.layout("out"),app.player,app.ui)
	var bench := PortalDevice.bench_spot(lab.layout)
	var ring := lab.to_global(Vector3(bench.x, cut._device.ring_y, bench.y))
	check(cut._root.get_parent() == lab and cut.cam.is_current(), "the portal ending uses the real lab and its live camera")
	cut.tick(3.0)
	var open_eye := lab.to_global(Vector3(bench.x, 1.45, bench.y + 3.4))
	check(cut.cam.global_position.distance_to(open_eye) < .001, "the open portal is framed from the front of the translated lab bench")
	cut.tick(1.0)
	check(lab.to_local(cut.cam.global_position).z > bench.y + 3.4
		and (-cut.cam.global_basis.z).dot(cut.cam.global_position.direction_to(ring)) > .9999,
		"the camera takes a half step back while looking at the real ring")
	cut.tick(2.5)
	check((-cut.cam.global_basis.z).dot(cut.cam.global_position.direction_to(ring)) < -.75, "the camera turns from the bench to look back at the live laboratory")
	cut.tick(4.4)
	var entry_eye := lab.to_global(Vector3(bench.x, cut._device.ring_y, bench.y + .05))
	check(cut.cam.global_position.distance_to(entry_eye) < .001
		and (-cut.cam.global_basis.z).dot(cut.cam.global_position.direction_to(ring)) > .9999,
		"the final push returns to the physical ring in the lab")
	cut.cancel()
	cut.queue_free()
	await _frames(2)
	app.travel("teach1",CampusData.rules().start_pose(),false)
	cut=EndingCut.new()
	app.add_child(cut)
	cut.begin("beast",app._campus_world(),CampusData.layout("out"),app.player,app.ui)
	cut.tick(4.5)
	var shot:=BeastScene.frame(.5,CampusData.layout("teach1"),app.player.view_motion.shake_enabled)
	check(cut.cam.global_position.distance_to(cut._beast.to_global(shot.from))<.001,"live beast camera stays with the classroom")
	cut.cancel()
	cut.queue_free()
	await _frames(2)
	var death:=DeathCG.new()
	app.add_child(death)
	death.begin("crowd",app.player,app._campus_world(),app.ui,4.2)
	check(not app.router.resident.visible,"isolated death stage hides all ordinary school geometry")
	death.finish()
	check(app.router.resident.visible,"death stage restores the school's visibility")
	death.queue_free()
	app.travel("garage1",CampusData.rules().default_spawn("garage1"),false)
	cut=EndingCut.new()
	app.add_child(cut)
	cut.begin("car",app._campus_world(),CampusData.layout("out"),app.player,app.ui,Callable(),{"switch":func() -> void: pass})
	check(absf(cut._beam.global_position.y-app._campus_world().global_position.y-.02)<.001,"car headlights stay on the underground garage floor")
	cut.cancel()
	cut.queue_free()
	await _frames(2)
	app.travel("teach1",CampusData.rules().start_pose(),false)
	var plane:=PaperPlaneView.new()
	app._campus_world().add_child(plane)
	plane.build()
	var room:=CampusData.layout("teach1")
	var spot:=Vector2(room.ox+room.tw*10,room.oy+room.th*10)
	var event:={"kind":"safe","phase":"flight","lx":spot.x,"ly":spot.y,"f":{"x":spot.x,"y":spot.y,"h":1.5,"yaw":.4,"pitch":.1}}
	plane.show_event(event,room,{"p":spot,"nz":1},app.player.camera)
	var target:=plane.to_global(plane.plane.position+Vector3(cos(.4)*2,sin(.1)*2,sin(.4)*2))
	check((-plane.camera.global_basis.z).dot((target-plane.camera.global_position).normalized())>.999,"paper-plane follow camera looks at the actual school position")
	plane.queue_free()
	await _frames(2)


func test_nearby_visuals() -> void:
	var app: GameApp = APP.instantiate()
	app.saves = SaveStore.new(_test_path.get_base_dir() + "/nearby/slot.json")
	app.settings = GameSettings.new(app.saves.side_path("settings.json"))
	root.add_child(app)
	app._setting_changed("quality", 0)
	app.router.school_ids()
	var school := app.router.resident
	school.nearby_visuals = true
	school.mobile_streaming = true
	school.prepare("teach1", false)
	school.warm_entry_models(PackedStringArray(["teach1"]))
	school._staging = school._make("teach1")
	school._staging_tier = (CampusData.tier + 1) % 4
	var stale := Node3D.new()
	school._accept_model(stale)
	check(school.entry_models_left() == 1 and not is_instance_valid(stale), "a model finished at the previous tier cannot release the entry barrier")
	await app._load_then("teach1", app.start_new_game)
	var models := 0
	for world: CampusWorld in school.regions.values():
		check(world.has_node("Collision"), "a cold Android room keeps its physical floor: " + world.scene_id)
		if world.geometry_ready: models += 1
	check(school.regions.size() == school.space.frames.size() and models <= 6 and school.regions.out.geometry_ready and school.regions.teach1.geometry_ready, "mobile entry loads the spawn, permanent models and at most two connected neighbours with every shared collision region")
	for id: String in ["link2_3", "link2_4"]:
		var proxy := school.regions.out.shells.get(id) as Node3D
		check(not school.regions[id].geometry_ready and proxy != null and proxy.visible and bridge_source(school.regions.out, proxy) == CampusArchitecture.ORANGE_WALK.resource_path,
			"the upper teaching bridge has a street facade without a resident interior at spawn: " + id)
	var lab: CampusWorld = school.regions.lab4
	var body := lab.get_node("Collision")
	var door: String = lab.door_keys()[0]
	app.campus().restore({"open_doors": [door]})
	app._sync_world()
	await _frames(2)
	check(not lab.has_node("Model") and lab._door_bodies[door].disabled, "a distant floor receives door changes without loading its meshes")
	school.configure_graphics(app.settings.graphics(), app.player.camera)
	check(not lab.has_node("Model"), "changing graphics leaves distant floors cold")
	# Force a crossing that outruns prefetch: the room adapter changes immediately
	# and the model arrives separately on the same collider and coordinate frame.
	app.travel("stair_lab", {"position":[0.0, 9.65, -2.9], "yaw":0.0, "pitch":0.0}, false)
	var cold_view := lab.get_node_or_null("ColdGeometry")
	check(cold_view != null and cold_view.is_visible_in_tree(), "the cold floor is visible through the doorway before crossing")
	var at := app.player.global_position
	app.player.velocity = Vector3(0, 0, -1)
	app.travel("lab4", CampusData.rules().default_spawn("lab4"), true)
	check(app.session.world_id == "lab4" and app.player.global_position.distance_to(at) < .001 and app.player.velocity.z == -1, "a cold stair crossing keeps position and movement")
	check(not lab.geometry_ready and lab.get_node_or_null("ColdGeometry") == cold_view and lab.get_node("Collision") == body, "crossing retains the same temporary surfaces and live collision")
	var until := Time.get_ticks_msec() + 20000
	while not lab.geometry_ready and Time.get_ticks_msec() < until: await _frames(1)
	check(lab.geometry_ready and not lab.has_node("ColdGeometry"), "the visual worker replaces the temporary surfaces without another crossing")
	if lab.geometry_ready:
		check(lab._door_leaves[door]["open"].visible and lab._door_bodies[door].disabled and lab.get_node("Collision") == body, "adoption retains the current door pose and permanent physics")
	app.travel("teach1", CampusData.rules().start_pose(), false)
	school.update_view(app.player.global_position)
	until = Time.get_ticks_msec() + 8000
	while lab.geometry_ready and Time.get_ticks_msec() < until: await _frames(1)
	check(not lab.has_node("Model") and lab.get_node("Collision") == body and lab.visual_ground._nodes.is_empty(), "distant models are released in bounded steps while physics remains")
	var pose := app.campus().default_spawn("out")
	app.travel("out", pose, false)
	app.items().add("battery")
	app.save_game(true)
	app.return_to_menu()
	await _frames(2)
	app._load_save_result({"data": {"world_id": "out", "player": pose}}, true)
	check(not app.starting() and not is_instance_valid(app.router.resident), "an invalid Continue save stays at the menu before allocating the campus")
	app.router.school_ids()
	school = app.router.resident
	school.mobile_streaming = true
	app.ui.load_requested.emit()
	await _until_started(app)
	check(app.session != null and app.session.world_id == "out" and app.items().has("battery"), "the menu restores an outdoor save and its inventory")
	var occupied := school.prepare("lab4")
	app.travel("lab4", CampusData.rules().default_spawn("lab4"), false)
	var distant := school.prepare("admin4")
	var distant_collision := distant.get_node("Collision")
	check(distant.geometry_ready and occupied.geometry_ready, "both floor models are resident before Android trims the campus")
	school.trim_memory(false)
	check(not distant.geometry_ready and not school._low_memory and occupied.geometry_ready, "hiding Android frees a hidden floor while preserving the active floor and future prefetch")
	school.prepare("admin4")
	var held := SchoolObjectModels.make("torch")
	check(held.mesh != null and not SchoolObjectModels._catalogues.is_empty(), "the held item warms its source catalogue")
	app._notification(Node.NOTIFICATION_OS_MEMORY_WARNING)
	check(school._low_memory and SchoolObjectModels._catalogues.is_empty() and held.mesh.get_surface_count() > 0,
		"a device warning drops detached catalogue resources without breaking held items")
	held.free()
	school.trim_memory(false)
	check(school._low_memory and not distant.has_node("Model") and distant.get_node("Collision") == distant_collision and occupied.geometry_ready and school.regions.out.geometry_ready, "Android memory pressure sheds hidden models and preserves collision, the occupied floor and the permanent exterior")
	app.queue_free()
	await _frames(2)


func test_cooperation() -> void:
	var room := CooperativeRoom.new()
	room.add_member("a","房主",true)
	room.add_member("b","队友")
	room.add_member("c","队友三")
	room.add_member("d","队友四")
	room.ready("a",true,"none")
	room.ready("b",true,"none")
	room.ready("c",true,"none")
	room.ready("d",true,"none")
	room.begin("resident-fixture")
	room.loaded("a")
	room.loaded("b")
	room.loaded("c")
	room.loaded("d")
	var sim := CooperativeSimulation.new()
	root.add_child(sim)
	sim.setup(room,421)
	var port := CampusGeometry.door_port(CampusData.layout("teach1"),CampusData.campus().campus_doors.doors[0])
	var local := _campus_pose(CampusData.layout("teach1"),port.p,0)
	var global_pose := sim.physics.space.global_pose("teach1",local)
	sim.travel(sim.actor("a"),"out",global_pose)
	sim.travel(sim.actor("b"),"teach1",local)
	await _frames(2)
	var first: CharacterBody3D = sim.physics.bodies.a
	var second: CharacterBody3D = sim.physics.bodies.b
	check(first.get_world_3d()==second.get_world_3d() and first.global_position.distance_to(second.global_position)<.001,"authority actors on opposite sides of a region boundary share actual space")
	var snapshot := sim.motion("a")
	check(snapshot.players.has("b") and snapshot.players.b.school,"replication includes neighbours across ordinary region IDs")
	# Real member IDs have fourteen bytes; allow the same overhead for these fixture IDs.
	check(LanProtocol.encode(snapshot).size()+4*13<1200,"four-player school motion fits one datagram without unreliable fragmentation")
	var avatars := RemoteStudents.new()
	avatars.space=sim.physics.space
	root.add_child(avatars)
	avatars.receive(snapshot,"a","out",room.members)
	avatars._process(.2)
	check(avatars.peers.has("b") and avatars.peers.b.global_position.distance_to(second.global_position)<.001,"remote avatar uses the school position instead of disappearing at a doorway")
	var watched: Node3D = avatars.peers.b
	avatars.remove_from_view("b")
	check(not watched.visible and not avatars.peers.has("b"),"taking a teammate’s first-person view hides that body before the next motion packet")
	var position := second.global_position
	second.velocity=Vector3(.5,-2,1)
	sim.travel(sim.actor("b"),"out",_pose(),true)
	check(second.global_position.distance_to(position)<.001,"authority crossing preserves physical position")
	check(second.velocity==Vector3(.5,-2,1),"authority crossing preserves world-space momentum")
	sim.travel(sim.actor("b"),"portal_tunnel",CampusData.rules().default_spawn("portal_tunnel"))
	check(first.get_world_3d()!=second.get_world_3d() and not sim.motion("a").players.has("b"),"special worlds stay physically and visually separate in cooperation")
	var checkpoint := sim.capture()
	var garage_junction := sim.physics.space.stair_bounds("stair_garage").get_center()
	checkpoint.actors.a.session.player.position = [garage_junction.x, -24.0, garage_junction.y]
	sim.restore(checkpoint)
	var reported: Array = sim.actor("a").pose.position
	check(absf(first.global_position.y - .05) < .001 and first.position.is_equal_approx(Vector3(reported[0], reported[1], reported[2])), "cooperative restore moves the authority and replicated pose back onto the garage pavement")
	var old_position := sim.physics.space.frame("canteen1").origin
	checkpoint.actors.a.session.player.position = [old_position.x, .05, old_position.z]
	sim.restore(checkpoint)
	var relocated: Array = sim.actor("a").pose.position
	check(Vector3(relocated[0], relocated[1], relocated[2]).is_equal_approx(first.global_position)
		and first.global_position.x < old_position.x and first.global_position.y > 1.5, "cooperative restore places an old outdoor pose on the courtyard side of the dining hall")
	avatars.queue_free()
	sim.queue_free()
	await _frames(2)
