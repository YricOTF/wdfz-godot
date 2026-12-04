extends SceneTree
## Export the same metric wrist and finger tracks that HandsView plays in game.
## Consumed by blender_hand_workshop.py. The intermediate data stays outside the project.
const Gestures := preload("res://game/presentation/actors/hand_gestures.gd")
const FPS := 12.
var view := HandsView.new()

func _initialize(): call_deferred("run")

func transform_values(x: Transform3D) -> Array:
	return [x.basis.x.x,x.basis.y.x,x.basis.z.x,x.origin.x,
		x.basis.x.y,x.basis.y.y,x.basis.z.y,x.origin.y,
		x.basis.x.z,x.basis.y.z,x.basis.z.z,x.origin.z]

func frame(model: Node3D) -> Array:
	var result := []
	var rig: Skeleton3D = model.skeleton
	for bone in rig.get_bone_count(): result.append(transform_values(model.transform*rig.get_bone_global_pose(bone)))
	return result

func sample(id: String, action: String, item: String, duration: float) -> Dictionary:
	var sides := {"L":[],"R":[]}
	var visible_sides := {"L":false,"R":false}
	var samples := ceili(duration*FPS)
	var ground := Vector3(.04,-.18,-.46)
	var wall := Vector3(.04,-.015,-.45)
	view.set_crouched(false)
	view.set_driving(false)
	view.cancel_action()
	view.update(0.,false,false,false,true,false,false)
	for f in samples+1:
		var t := float(f)/float(samples)
		match action:
			"torch", "brolly", "both", "phone_left", "phone_right", "walk", "run", "crouch":
				var torch := action in ["torch","both","phone_left","walk","run","crouch"]
				var umbrella := action in ["brolly","both","phone_right"]
				var phone := action in ["phone_left","phone_right"]
				if action=="crouch": view.set_crouched(true,ground)
				view.update(duration/samples,torch,umbrella,phone,true,action in ["walk","run"],action=="run")
			"wheel", "radio":
				view.set_driving(true,sin(TAU*t)*.89 if action=="wheel" else .20)
				view.update(0.,false,false,false,true,false,false)
				if action=="radio": view.pose_at(action,t)
			_:
				var contact := Vector3.INF
				if action in ["pickup","drop","medkit"]: contact = ground
				elif action in ["door","drawer","key","usb","keyboard","chalk"] or item=="receipt": contact = wall
				view.pose_at(action,t,item,contact)
		for side: String in sides:
			var h := view.hand_node(side)
			if h.visible: visible_sides[side] = true
			sides[side].append(frame(h))
	for side: String in sides.keys():
		if not visible_sides[side]: sides.erase(side)
	return {"name":id,"seconds":duration,"frames":sides}

func run():
	var args := OS.get_cmdline_user_args()
	if args.size()!=1: quit(2); return
	root.add_child(view)
	var clips := [["V01_inspect","inspect",""],["V02_flashlight","torch",""],["V02_umbrella","brolly",""],["V02_both","both",""],
		["V03_phone_left","phone_left",""],["V03_phone_right","phone_right",""],["V03_phone_tap","phone_tap",""],["V03_watch","watch",""],["V03_map","map",""],
		["V04_pickup","pickup","chalk_box"],["V04_drop","drop","chalk_box"],["V05_door","door",""],["V05_drawer","drawer",""],["V05_keyboard","keyboard",""],["V05_usb","usb","usb"],["V05_key","key","key"],
		["V06_pill","pill",""],["V06_snack","snack",""],["V06_medkit","medkit","medkit"],["V06_chalk","chalk","chalk"],["V06_read_card","card","card"],["V06_reader","card","receipt"],
		["V07_wheel","wheel",""],["V07_radio","radio",""],["V08_walk","walk",""],["V08_run","run",""],["V08_crouch","crouch",""],["V08_cover","cover",""],["V08_wake","wake",""]]
	var bank := {}
	for role: String in ["lin","shen","qiao","xu"]:
		view.set_character(role)
		var character := {"rest":{},"motion":[]}
		for side: String in ["L","R"]:
			var rig: Skeleton3D = view.hand_node(side).skeleton
			var source := {}
			for i in rig.get_bone_count(): source[String(rig.get_bone_name(i))] = transform_values(rig.get_bone_global_rest(i))
			character.rest[side] = source
		for clip in clips: character.motion.append(sample(clip[0],clip[1],clip[2],float(Gestures.LENGTH.get(clip[1],1.))))
		bank[role] = character
	FileAccess.open(args[0],FileAccess.WRITE).store_string(JSON.stringify(bank,"",false))
	quit()
