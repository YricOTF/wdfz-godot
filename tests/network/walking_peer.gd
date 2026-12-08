extends SceneTree
## A real client holds the normal movement action while the other process owns
## campus collision. Deliberate host frame stalls complement the UDP fault proxy.
var app: GameApp
var network: LanSession
var hosting := false
var port := 0
var starting := false
var reserved := false
var checks := 0
var failures := 0
var last_authority := Vector3.ZERO
var held_field_snapshot: Dictionary = {}


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg == "--role=host": hosting = true
		if arg.begins_with("--port="): port = int(arg.trim_prefix("--port="))
	call_deferred("run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL: ", label)


func room_changed(_data: Dictionary) -> void:
	if network.room.phase != "lobby" or not network.room.members.has(network.local_id): return
	var member: Dictionary = network.room.members[network.local_id]
	if not hosting and member.character != "xu":
		if not reserved:
			reserved = true
			network.select_character("xu")
		return
	if not member.ready: network.ready(true, "none")
	if hosting and not starting and network.room.can_start():
		starting = true
		check(network.start().is_empty(), "authority starts the confirmed squad")


func motion(data: Dictionary) -> void:
	var local: Dictionary = data.players.get(network.local_id, {})
	if local.get("world") != "out": return
	var p: Array = local.pose.position
	last_authority = Vector3(p[0],p[1],p[2])


func run() -> void:
	app = preload("res://game/app/app.tscn").instantiate()
	app.saves = SaveStore.new("user://walking/slot.json")
	app.settings = GameSettings.new(app.saves.side_path("settings.json"))
	app.settings.set_value("quality",0)
	app.settings.set_value("fps_limit",60)
	root.add_child(app)
	await process_frame
	network = app.lan.network
	network.room_changed.connect(room_changed)
	network.motion_received.connect(motion)
	if not hosting:
		network.snapshot_received.disconnect(app.lan._snapshot)
		network.snapshot_received.connect(_hold_field_snapshot)
	network.snapshot_received.connect(func(data: Dictionary) -> void: preload("res://tests/support/exam_participant.gd").advance(network, data, app))
	var reason := network.host("walking","host",port) if hosting else network.join("127.0.0.1:%d" % port,"guest-1")
	check(reason.is_empty(),"real ENet connection starts")
	var deadline := Time.get_ticks_msec()+120000
	var checked_barrier := false
	while Time.get_ticks_msec()<deadline and (not app.lan.playing() or network.room.phase!="playing"):
		if not checked_barrier and network.room != null and network.room.phase == "loading":
			checked_barrier = true
			check(app.ui.loading() and not app.player.enabled, "the full application keeps a loading cover and no control during the shared barrier")
		await process_frame
	print("PLAY: ", "host" if hosting else "guest", " ", Time.get_ticks_msec())
	if not app.lan.playing() or network.room.phase!="playing":
		check(false,"both full applications enter the campus")
	else:
		check(checked_barrier and network.is_ready() and not app.ui.loading(), "the group enters only after local readiness and the room's playing phase")
		while Time.get_ticks_msec() < deadline and (app.lan.current.get("exam_pending", true) or app.exam_flow.active()):
			if app.lan.current.has("session") and not app.lan.current.get("exam_pending", false) and app.exam_flow.paper().phase == "done" and not app.exam_flow.active(): break
			await process_frame
		check(app.exam_flow.paper().phase == "done" and not app.exam_flow.active(), "both players have handed in their paper and woken up")
		var notice := app.ui.get_node("%Toast") as Label
		check(notice.text == OpeningStory.handover(app.session.character_id), "each new co-op player sees their own character and the first lead")
		await _check_standing_eye()
		if hosting:
			# Wait for the guest to measure the camera before a teleport can reset it.
			var ready_to_leave := func() -> bool:
				for other: CooperativeActor in network.simulation.actors.values():
					if other.id != network.local_id and float(other.pose["pitch"]) < .25: return false
				return true
			var stand_deadline := Time.get_ticks_msec() + 8000
			while not ready_to_leave.call() and Time.get_ticks_msec() < stand_deadline: await physics_frame
			for actor: CooperativeActor in network.simulation.actors.values():
				var inventory := network.simulation.inventory
				if actor.bag().worn_pack.is_empty():
					var pack := actor.bag().seat_pack("teach1", actor.pose, actor.own_seat)
					var index := inventory.ground.find_custom(func(entry: Dictionary) -> bool:
						return entry["id"] == pack["id"] and entry["world"] == pack["world"] and entry["x"] == pack["x"])
					check(index >= 0 and inventory.pickup(actor, inventory.ground[index]["uid"], func(_actor, _entry): return true),
						"equip the seat backpack for the outdoor inventory scenario")
				actor.bag().add("phone")
				actor.bag().add("pen")
				actor.bag().add("pill")
				actor.bag().add("pill")
				actor.bag().take_notices()
				network.simulation.travel(actor,"out",{"position":[76.,.05,74.],"yaw":0.,"pitch":0.})
		while app.session.world_id != "out" and Time.get_ticks_msec()<deadline: await physics_frame
		print("FIELD: ", "host" if hosting else "guest", " ",app.session.world_id, " ",Time.get_ticks_msec())
		check(app.session.world_id=="out","the campus applies the outdoor authority frame")
		await create_timer(.8).timeout
		if hosting: await observe_student()
		else: await walk()
	print("LAN RESULT: ",JSON.stringify({"role":"host" if hosting else "guest-1","checks":checks,"failures":failures}))
	app.return_to_menu()
	app.queue_free()
	await process_frame
	quit(1 if failures else 0)


func _check_standing_eye() -> void:
	check(app.player.seated and absf(app.player.camera.position.y - CameraMotion.SEATED_EYE) < .02,
		"the player starts with the seated eye height after waking")
	var scene := app.lan._view_scene
	var deadline := Time.get_ticks_msec() + 4000
	Input.action_press("move_forward")
	while app.player.seated and Time.get_ticks_msec() < deadline: await physics_frame
	Input.action_release("move_forward")
	await create_timer(.65).timeout
	check(not app.player.seated and app.lan._view_scene == scene and absf(app.player.camera.position.y - CameraMotion.EYE) < .02,
		"standing at the same desk restores the real eye height without a scene reset")
	if not hosting: app.player.set_pitch(.33)


func observe_student() -> void:
	var saw_walking := false
	var saw_stop := false
	var at_door := false
	var in_car := false
	var deadline := Time.get_ticks_msec()+120000
	var frame := 0
	while Time.get_ticks_msec()<deadline:
		await physics_frame
		frame += 1
		if saw_walking and frame % 93 == 0: OS.delay_msec(270)
		var connected := false
		for id: String in network.room.members:
			if id == network.local_id: continue
			connected = network.room.members[id].connected
			var remote := network.simulation.actor(id)
			if not at_door and remote.pose.pitch > .65:
				print("Guest requested school doorway")
				at_door = true
				var layout := CampusData.layout("teach1")
				var entry := CampusGeometry.door_port(layout,CampusData.campus().campus_doors.doors[0])
				var normal: Vector2 = entry.n
				var start := CampusGeometry.to_scene(layout,entry.p)-normal*1.25
				network.simulation.travel(remote,"teach1",{"position":[start.x,.05,start.y],"yaw":atan2(-normal.x,-normal.y),"pitch":0.})
			elif at_door and not in_car and remote.pose.pitch > 1.0:
				in_car = true
				var sim := network.simulation
				sim.travel(remote, GarageModule.ROOM, sim.spawn(GarageModule.ROOM))
				sim.gameplay._start_car(remote)
			var figure: Node3D = app.lan.avatars.peers.get(id)
			if figure != null:
				var avatar: StudentAvatar = figure.get_child(0)
				if avatar.character=="xu" and avatar.clip=="walk": saw_walking=true
				if saw_walking and avatar.clip=="idle": saw_stop=true
		if not connected: break
	check(saw_walking,"the host sees the selected guest animate while travelling")
	check(saw_stop,"the remote feet return to idle when the guest releases the movement action")


func walk() -> void:
	_check_ground_prompt()
	_check_patrol_motion()
	await _check_local_windows()
	var start := app.player.global_position
	var previous := start
	var reverse_ticks := 0
	var worst := 0.0
	Input.action_press("move_forward")
	for i in 240:
		await physics_frame
		var at := app.player.global_position
		var backward := at.z-previous.z
		if backward>.002:
			reverse_ticks += 1
			worst = maxf(worst,backward)
		previous=at
	Input.action_release("move_forward")
	check(start.z-previous.z>5.0,"holding forward moves the guest through the field")
	check(reverse_ticks==0,"late input and host frame stalls never reverse a forward stride")
	for i in 120: await physics_frame
	var error := last_authority.distance_to(app.player.position)
	check(error<.08,"after stopping the guest and the authority converge within eight centimetres")
	print("WALK: distance_m=",start.z-previous.z," reverse_ticks=",reverse_ticks," max_reverse_m=",worst," stopped_error_m=",error)

	await _walk_with_touch()

	# Looking up signals the host to place this guest just inside the real school door.
	app.player.set_pitch(.72)
	var deadline := Time.get_ticks_msec()+20000
	while app.session.world_id!="teach1" and Time.get_ticks_msec()<deadline: await physics_frame
	check(app.session.world_id=="teach1","the host places the client inside the building")
	if app.session.world_id!="teach1": return
	for i in 20: await physics_frame
	# Let movement packets through while deliberately withholding reliable baselines.
	# A delayed pre-crossing snapshot must not send us back through the door.
	var old_snapshot := app.lan.current.duplicate(true)
	network.snapshot_received.disconnect(app.lan._snapshot)
	var patrol := app._campus_world()._patrol_figure
	var ahead := -app.player.global_basis.z
	start = app.player.global_position
	previous = start
	reverse_ticks = 0
	var worst_forward := 0.
	Input.action_press("move_forward")
	for i in 105:
		await physics_frame
		var at := app.player.global_position
		var step := (at-previous).dot(ahead)
		if step < -.002: reverse_ticks += 1
		worst_forward = maxf(worst_forward,step)
		previous=at
	Input.action_release("move_forward")
	check(app.session.world_id=="out" and (previous-start).dot(ahead)>2.0,"holding one direction crosses the ordinary teaching-building threshold")
	check(reverse_ticks==0 and worst_forward<.13,"crossing spaces preserves motion and camera position without a backwards or double stride")
	check(is_instance_valid(patrol) and app._campus_world()._patrol_figure == patrol, "the same prepared patrol model survives a real doorway crossing")
	var current_region := app.lan._view_scene
	network.snapshot_received.connect(app.lan._snapshot)
	app.lan._snapshot(old_snapshot)
	check(app.session.world_id=="out" and app.lan._view_scene==current_region,"an older reliable snapshot cannot undo an already presented crossing")
	print("DOOR: distance_m=",(previous-start).dot(ahead)," reverse_ticks=",reverse_ticks," max_forward_m=",worst_forward)
	await _drive_with_touch()


# A resident doorway can be presented by motion before the next reliable inventory.
# Hold the first outdoor baselines until the guest opens the bag in that interval.
func _hold_field_snapshot(data: Dictionary) -> void:
	if data["session"]["world_id"] == "out":
		held_field_snapshot = data
	else:
		app.lan._snapshot(data)


func _wait_for_guest(condition: Callable, label: String) -> bool:
	var deadline := Time.get_ticks_msec() + 15000
	while not condition.call() and app.lan.playing() and Time.get_ticks_msec() < deadline:
		await process_frame
	var reached := bool(condition.call())
	check(reached, label)
	if not reached:
		print("GUEST STATE: ", {"snapshot": app.lan.current.get("snapshot"), "world": app.session.world_id,
			"scene": app.lan.current.get("scene"), "items": app.lan.current.get("items"), "bag_open": app.ui.bag_open()})
	return reached


func _press_bag_button(button_name: String) -> bool:
	var button := app.ui.bag_panel.find_child(button_name, true, false) as Button
	var available := button != null and button.is_visible_in_tree() and not button.disabled
	check(available, "the guest can press %s in the open bag" % button_name)
	if available: button.pressed.emit()
	return available


func _check_local_windows() -> void:
	app.ui.set_touch_enabled(true)
	app._open_bag()
	check(app.ui.bag_open() and app.lan.current["session"]["world_id"] == "teach1"
		and app.ui.bag_panel.find_child("Slot_pill", true, false) == null,
		"the guest opens the bag outdoors before the reliable inventory arrives")
	await _wait_for_guest(func() -> bool: return not held_field_snapshot.is_empty(), "the reliable outdoor baseline arrives over ENet")
	network.snapshot_received.disconnect(_hold_field_snapshot)
	network.snapshot_received.connect(app.lan._snapshot)
	if not held_field_snapshot.is_empty():
		app.lan._snapshot(held_field_snapshot)
		held_field_snapshot = {}

	var has_inventory := func() -> bool:
		var items: Dictionary = app.lan.current["items"]
		return app.lan.current["session"]["world_id"] == "out" and items.has_all(["pen", "phone", "pill"]) \
			and app.items().count("pill") == 2 and app.lan.current.get("item_units", {}).get("pill", []).size() == 2
	if not await _wait_for_guest(has_inventory, "the guest receives the outdoor items with their individual UIDs"):
		app._close_bag()
		return
	var pill_slot := app.ui.bag_panel.find_child("Slot_pill", true, false) as Button
	var second_pill_slot := app.ui.bag_panel.find_child("Slot_pill_1", true, false) as Button
	check(app.ui.bag_open() and is_instance_valid(pill_slot) and is_instance_valid(second_pill_slot)
		and pill_slot.is_visible_in_tree() and second_pill_slot.is_visible_in_tree()
		and not pill_slot.get_global_rect().intersects(second_pill_slot.get_global_rect()),
		"the already open bag refreshes with two pills in separate visible cells")
	if not _press_bag_button("Slot_pen") or not _press_bag_button("Drop_pen"):
		app._close_bag()
		return
	var snapshot: int = app.lan.current["snapshot"]
	await _wait_for_guest(func() -> bool: return int(app.lan.current["snapshot"]) > snapshot, "a fresh baseline reaches the open discard confirmation")
	check(app.ui._bag_drop_row.is_visible_in_tree() and app.ui.bag_selected() == "pen",
		"the selected pen and its discard confirmation survive the refresh")
	app.lan.send("hot", {"index": 0, "item": "phone"})
	await _wait_for_guest(func() -> bool: return app.items().hot[0] == "phone", "the host updates a different item's hotkey")
	check(app.ui._bag_pending_drop == "pen", "changing a different item preserves the current discard")
	if not _press_bag_button("BagConfirmDrop"):
		app._close_bag()
		return
	await _wait_for_guest(func() -> bool: return not app.items().has("pen"), "confirming the discard removes that item through the host")
	check(app.ui.bag_open(), "confirming the discard keeps the bag open")

	var pill_uids: Array = app.lan.current["item_units"]["pill"]
	var first_pill := String(pill_uids[0])
	var second_pill := String(pill_uids[1])
	if not _press_bag_button("Slot_pill_1") or not _press_bag_button("Drop_pill") or not _press_bag_button("BagConfirmDrop"):
		app._close_bag()
		return
	var dropped_one := func() -> bool:
		var next_pill: String = app.lan.current["items"].get("pill", "")
		var ground: Array = app.lan.current["session"]["modules"]["items.bag"]["data"]["ground"]
		var pills := ground.filter(func(e: Dictionary) -> bool: return e.get("id") == "pill")
		return not first_pill.is_empty() and not second_pill.is_empty() and next_pill == first_pill and app.items().count("pill") == 1 \
			and pills.size() == 1 and pills[0].get("uid") == second_pill
	await _wait_for_guest(dropped_one, "confirming discard on the second cell drops its UID and preserves the first pill")
	pill_slot = app.ui.bag_panel.find_child("Slot_pill", true, false) as Button
	check(app.ui.bag_selected() == "pill" and pill_slot != null and pill_slot.button_pressed
		and app.ui.bag_panel.find_child("Slot_pill_1", true, false) == null,
		"the backpack keeps the remaining pill selected after the refresh")
	if not _press_bag_button("Slot_phone") or not _press_bag_button("Item_phone_-1"):
		app._close_bag()
		return
	if not await _wait_for_guest(app.phone_open, "using the visible phone opens it through the host"): return
	app._phone_select("wireless")
	snapshot = int(app.lan.current["snapshot"])
	await _wait_for_guest(func() -> bool: return int(app.lan.current["snapshot"]) > snapshot, "a fresh baseline reaches the open phone")
	check(app.phone_open() and app.phone().page == "wireless", "snapshot refresh keeps the phone and its current page open")
	var state := app.anomaly().an.duplicate(true)
	app.anomaly().an["active"] = true
	app.lan._present(0.0)
	check(app.phone_open(), "a danger closes games without forcing the normal phone page shut")
	app.anomaly().an = state
	app._close_phone()


func _drive_with_touch() -> void:
	app.player.set_pitch(1.12)
	var deadline := Time.get_ticks_msec() + 20000
	while not app.driving() and Time.get_ticks_msec() < deadline: await physics_frame
	check(app.driving() and app.ui._drive_mode == "driver" and not app.player.enabled, "the guest gets driving controls with walking disabled")
	if not app.driving(): return
	for i in 3: await process_frame
	var gas := app.ui._drive_pedals.get_node("Accelerate") as Control
	var brake := app.ui._drive_pedals.get_node("Brake") as Control
	var stick := app.ui.stick
	var centre := stick.activation_area.get_center()
	var wheel := centre + Vector2.RIGHT * stick.size.x * 0.25
	_touch(5, centre, true)
	_touch(6, gas.get_global_rect().get_center(), true)
	await physics_frame
	_drag_touch(5, centre, wheel)
	var drive_until := network.room.tick + 110
	deadline = Time.get_ticks_msec() + 6000
	while network.room.tick < drive_until and Time.get_ticks_msec() < deadline: await physics_frame
	check(app.garage().chase != null, "the driver stays in the chase while applying touch controls")
	if app.garage().chase == null: return
	var chase: Dictionary = app.garage().chase
	var speed := float(chase.speed)
	check(chase.distance > 3.0 and speed > 4.0 and chase.x > 0.12, "the remote host applies simultaneous touch acceleration and steering")
	_touch(5, wheel, false)
	_touch(6, gas.get_global_rect().get_center(), false)
	_touch(7, brake.get_global_rect().get_center(), true)
	drive_until = network.room.tick + 80
	deadline = Time.get_ticks_msec() + 6000
	while network.room.tick < drive_until and Time.get_ticks_msec() < deadline: await physics_frame
	check(app.garage().chase != null and app.garage().chase.speed < speed - 3.0, "the remote host brakes when the client holds the brake pedal")
	_touch(7, brake.get_global_rect().get_center(), false)
	await physics_frame
	check(not app._drive_input().braking, "releasing the brake clears the client input")


func _touch(index: int, point: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = root.get_final_transform() * point
	event.pressed = pressed
	Input.parse_input_event(event)


func _drag_touch(index: int, origin: Vector2, point: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = root.get_final_transform() * point
	event.relative = root.get_final_transform().basis_xform(point - origin)
	Input.parse_input_event(event)


func _check_ground_prompt() -> void:
	var label := app.ui.get_node("%Prompt") as Label
	var bag := app.items()
	var prior_ground := bag.ground.duplicate(true)
	var pitch := app.player.look_pitch()
	app.player.set_pitch(-.98)
	bag.place_on_ground("pen", app.session.world_id, app.player.position - app.player.basis.z)
	app.lan._present(0.12)
	check(label.visible and label.text.contains("拾取"), "a new ground target is used by the prompt in the same presentation tick")
	bag.ground = prior_ground
	app._hint_cooldown = 0.1
	app.lan._present(0.12)
	check(not label.text.contains("拾取"), "the prompt leaves the old target after it is picked up by a teammate")
	app.player.set_pitch(pitch)


func _check_patrol_motion() -> void:
	var world := app._campus_world()
	var position := app.player.position + Vector3.FORWARD * 5.0
	var point := CampusGeometry.to_world(null, position.x, position.z)
	var tick := app.lan._last_motion
	var prior_motion := app.lan._patrol_motion
	app.lan._patrol_motion = PatrolMotionView.new()
	var watcher := app.patrol()
	var prior_state: String = watcher.pat["state"]
	watcher.pat["state"] = "idle"
	var sample := ["out", roundi(point.x * 100), roundi(point.y * 100), 0,
		roundi(point.x * 100), roundi((point.y + 9.0) * 100), "patrol"]
	app.lan._motion({"epoch": network.room.epoch, "tick": tick + 1, "players": {}, "patrol": sample})
	app.lan._present(0.0)
	check(world.patrol_figure_shown() and world._patrol_figure.position.distance_to(Vector3(position.x, 0, position.z)) < .01,
		"the visible patrol appears with its motion datagram while the reliable state still says idle")
	var figure := world._patrol_figure
	var continuous := true
	for i in range(1, 10):
		if i != 6:  # One datagram is lost between regularly spaced host samples.
			var next := sample.duplicate()
			next[1] += i * 54
			next[4] += i * 54
			app.lan._motion({"epoch": network.room.epoch, "tick": tick + i * 3 + 1, "players": {}, "patrol": next})
		for frame in 3:
			var before := figure.position.x
			app.lan._present(1.0 / 60.0)
			if i >= 4:
				continuous = continuous and figure.visible and figure.position.x > before + .005 and figure.animation.current_animation == "walk"
	check(continuous, "the patrol moves on every frame and keeps its walk clip through packet gaps")
	var animation_time := figure.animation.current_animation_position
	var paused_at := figure.position
	var prior_pause := network.room.paused_left
	network.room.paused_left = .3
	app.lan._present(.2)
	network.room.paused_left = prior_pause
	check(figure.position == paused_at and figure.animation.current_animation == "walk" and figure.animation.current_animation_position == animation_time,
		"team pause preserves the patrol pose and animation phase")
	var blink := sample.duplicate()
	blink[1] += 9000
	blink[4] += 9000
	app.lan._motion({"epoch": network.room.epoch, "tick": tick + 31, "players": {}, "patrol": blink})
	check(absf((app.lan.patrol_view()["position"] as Vector3).x - position.x - 10.0) < .01, "a long patrol blink does not interpolate across the campus")
	app.lan._motion({"epoch": network.room.epoch, "tick": tick + 34, "players": {}})
	app.lan._present(0.0)
	check(not world.patrol_figure_shown(), "the next motion datagram can also hide the patrol immediately")
	app.lan._last_motion = tick
	app.lan._patrol_motion = prior_motion
	watcher.pat["state"] = prior_state


func _walk_with_touch() -> void:
	app.ui.set_touch_enabled(true)
	await process_frame
	var stick := app.ui.stick
	var axis := Vector2(-0.478357374668121, -0.0964137315750122)
	var centre := stick.activation_area.get_center()
	var point := centre + axis * stick.size.x * 0.35
	app.player.rotation.y = -0.529185771942139
	app.player.set_pitch(0.185979843139648)
	var start := last_authority
	_touch(1, centre, true)
	await physics_frame
	_drag_touch(1, centre, point)
	for i in 105: await physics_frame
	var motion := app.ui.movement_touch()
	check(motion.length() > 0.15 and motion.length() < 0.85 and motion.normalized().dot(axis.normalized()) > 0.99,
		"the guest's real touchscreen drag produces fractional movement in its direction")
	check(start.distance_to(last_authority) > 0.8, "the host keeps moving the guest with fractional touch movement and look")
	_touch(1, point, false)
	for i in 60: await physics_frame
	var stopped := last_authority
	for i in 30: await physics_frame
	check(app.ui.movement_touch().is_zero_approx() and last_authority.distance_to(stopped) < 0.08, "releasing the stick stops the guest on the host")
