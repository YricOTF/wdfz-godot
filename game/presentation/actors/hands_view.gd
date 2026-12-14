class_name HandsView
extends Node3D
## Camera-local wrists and articulated fingers. A character keeps the same two
## hand rigs while tools change. World models, film and live input share poses.
const Rig := preload("res://game/presentation/actors/articulated_hand.gd")
const Gestures := preload("res://game/presentation/actors/hand_gestures.gd")
const SIZE := {"lin":1.0, "shen":1.0391, "qiao":.9665, "xu":.9218}

# Grip corrections in the prop frame, in millimetres. The four hands have
# different finger envelopes even after scaling the wrist to the same length.
const USB_PAD := {
	"lin": Vector3(2.47,5.24,-9.65), "shen": Vector3(2.28,6.63,-7.81),
	"qiao": Vector3(2.43,6.59,-9.39), "xu": Vector3(2.19,6.94,-9.04),
}
const PASS_PAD := {
	"lin": Vector3(-9.43,-1.03,6.41), "shen": Vector3(-8.37,-.68,6.73),
	"qiao": Vector3(-9.37,-.50,6.92), "xu": Vector3(-9.56,-.57,7.04),
}

var _hands := {}
var _holding := {"L":"", "R":""}
var _character := StudentCast.DEFAULT
var _phase := 0.
var _sprint_grip := 0.
var _action := ""
var _elapsed := 0.
var _item := ""
var _contact := Vector3.INF
var _support := Transform3D(Basis.IDENTITY,Vector3.INF)
var _ground_pose := Transform3D.IDENTITY
var _has_ground_pose := false
var _last_held_pose := Transform3D(Basis.IDENTITY,Vector3.INF)
var _driving := false
var _steering := 0.
var _crouched := false
var _brace := Transform3D(Basis.IDENTITY,Vector3.INF)
var _brace_origin := Vector3.INF
var _brace_facing := Vector3.FORWARD
var _shown := false
var _fill: OmniLight3D
var _lens: Array[StandardMaterial3D] = []


static func uses(torch_on: bool, brolly_up: bool, phone_open: bool, shown: bool) -> Dictionary:
	var left := "brolly" if shown and brolly_up else ""
	var right := "torch" if shown and torch_on else ""
	if phone_open and shown:
		if left.is_empty(): left = "phone"
		elif right.is_empty(): right = "phone"
	return {"L":left,"R":right}


static func make_world_hand(character_id: String, side: String, pose: String = "relax") -> Node3D:
	var hand := Rig.new()
	hand.build(character_id,side,false)
	hand.fingers(pose,pose,1.)
	return hand


func set_character(id: String) -> void:
	var character := StudentCast.resolve(id)
	if _character == character: return
	_character = character
	_lens.clear()
	for model: Node in _hands.values(): model.free()
	_hands.clear()


func set_driving(active: bool, steering: float = 0.) -> void:
	_driving = active
	_steering = clampf(steering,-1,1)


func release_pose() -> Transform3D:
	return _last_held_pose


func set_pickup_origin(world_pose: Transform3D) -> void:
	_ground_pose = world_pose
	_contact = world_pose * Rig.pickup_point(_item)
	_has_ground_pose = true


func set_crouched(active: bool, world_contact: Vector3 = Vector3.INF) -> void:
	if not active:
		_brace.origin = Vector3.INF
		_brace_origin = Vector3.INF
	elif is_inside_tree() and (not _crouched or world_contact.is_finite() or global_position.distance_to(_brace_origin)>.17 or _brace_facing.dot(-global_basis.z)<.94):
		_brace_origin = global_position
		_brace_facing = -global_basis.z
		_brace = _support_surface(world_contact)
	_crouched = active


func cancel_action() -> void:
	_action = ""
	_item = ""
	_elapsed = 0.
	_contact = Vector3.INF


static func grip_seconds(action: String) -> float:
	return float(Gestures.LENGTH.get(action,0.)) * float(Gestures.GRIP_PHASE.get(action,0.))


func has_transferred() -> bool:
	return Gestures.GRIP_PHASE.has(_action) and _elapsed >= grip_seconds(_action)


func action_name() -> String:
	return _action


func hand_node(side: String) -> Node3D:
	if not _hands.has(side):
		var hand := Rig.new()
		hand.build(_character,side,true)
		add_child(hand)
		_hands[side] = hand
	return _hands[side]


func _support_surface(hint: Vector3) -> Transform3D:
	var missing := Transform3D(Basis.IDENTITY,Vector3.INF)
	if not is_inside_tree(): return missing
	var at := hint
	if not at.is_finite():
		var forward := -global_transform.basis.z
		forward.y = 0
		var head := global_position+forward.normalized()*.42
		var query := PhysicsRayQueryParameters3D.create(head+Vector3.UP*.07,head+Vector3.DOWN*.90)
		query.collide_with_areas = false
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty() or (hit.normal as Vector3).dot(Vector3.UP)<.83: return missing
		at = hit.position
		var local := to_local(at)
		if local.z>-.12 or local.y<-.34 or local.y>.09: return missing
	var right := global_transform.basis.x
	right.y = 0
	right = right.normalized()
	return Transform3D(Basis(right,Vector3.UP,right.cross(Vector3.UP)),at+.002*Vector3.UP)


func play_action(action: String, item: String = "", world_contact: Vector3 = Vector3.INF) -> void:
	if not Gestures.LENGTH.has(action): return
	_action = action
	_item = item
	_elapsed = 0.
	_contact = world_contact
	_support = _support_surface(world_contact) if action=="medkit" else Transform3D(Basis.IDENTITY,Vector3.INF)
	_has_ground_pose = false
	_last_held_pose = Transform3D(Basis.IDENTITY,Vector3.INF)


## Sample a film keyframe without ticking a game clock or queueing input.
func pose_at(action: String, phase: float, item: String = "", world_contact: Vector3 = Vector3.INF) -> void:
	play_action(action,item,world_contact)
	if _action.is_empty(): return
	_elapsed = clampf(phase,0,1)*float(Gestures.LENGTH[_action])
	_shown = true
	_draw(clampf(phase,0,1),false,false)
	if not _fill:
		light(1.12,Color("#c8caca"),_holding.R=="torch")


func held(side: String) -> String:
	return String(_holding.get(side,""))


func update(delta: float, torch_on: bool, brolly_up: bool, phone_open: bool, shown: bool, moving: bool, running: bool) -> void:
	_shown = shown
	_holding = uses(torch_on,brolly_up,phone_open,shown)
	if _action != "":
		_elapsed += delta
		if _elapsed >= float(Gestures.LENGTH[_action]): cancel_action()
	_sprint_grip = move_toward(_sprint_grip, 1.0 if running else 0.0, delta * 5.0)
	_phase += delta * (9. if running else 6. if moving else 1.2)
	_draw(_elapsed / float(Gestures.LENGTH[_action]) if not _action.is_empty() else 0., moving, running)


func _gesture(side: String, t: float, ratio: float, target: Vector3, held_item: String) -> Dictionary:
	var left := side == "L"
	var base := Gestures.wheel(left,_steering,ratio,_character) if _driving else Gestures.equipped(held_item,left,ratio)
	if _action.is_empty():
		if base.is_empty() and left and _crouched:
			var surface := global_transform.affine_inverse()*_brace if _brace.origin.is_finite() else _brace
			return Gestures.crouch(surface,ratio)
		return base
	match _action:
		"phone_tap":
			# One occupied hand stays on its tool; two occupied hands keep both.
			if _holding.L=="brolly" and _holding.R=="torch": return base
			var phone_left: bool = _holding.L != "brolly"
			if left==phone_left: return Gestures.equipped("phone",left,ratio)
			if not held_item.is_empty(): return base
			var tap := Gestures.pose(Vector3(.12,-.16,-.32),"pinch","reach","press",.96,left)
			var phone := Gestures.equipped("phone",phone_left,ratio)
			var screen: Transform3D = phone.prop
			var phone_at: Vector3 = phone.position + (phone.basis as Basis)*(screen*Vector3(0,.019,.008))
			Gestures.anchored(tap,phone_at,Gestures.finger(ratio,left,Vector3(-.032,.158,-.046)))
			return Gestures.mix_pose(Gestures.rest(left),tap,Gestures.window(t,.01,.38,.60,.96))
		"radio":
			if left: return Gestures.wheel(true,_steering,ratio,_character) if _driving else base
			var dial := Gestures.pose(Vector3(.16,-.16,-.37),"reach","reach","pinch",Gestures.window(t,.08,.36,.67,.95),false)
			Gestures.anchored(dial,Vector3(.218,-.185,-.50),Vector3(-.029,.113,-.056)*ratio)
			var start := Gestures.wheel(false,_steering,ratio,_character) if _driving else Gestures.rest(false)
			return Gestures.mix_pose(start,dial,Gestures.window(t,0,.4,.67,1))
		"inspect", "wake", "cover", "watch", "map", "pill", "snack", "medkit":
			if _action == "inspect" and not _item.is_empty() and _item != side: return {}
			var surface := global_transform.affine_inverse()*_support if _support.origin.is_finite() else _support
			var projected := _action in ["inspect","cover","pill","snack"] and (hand_node(side) as Rig).projected
			var both := Gestures.together(_action,t,left,ratio,_character,surface,projected)
			return base if both.is_empty() else both
		"card":
			if _item == "receipt":
				var use_left: bool = _holding.L != "brolly"
				if left != use_left: return base
				var present := Gestures.pose(Vector3(.126,-.124,-.365),"page","page","pinch",.95,left)
				var card_axes := Gestures.axes(Vector3.RIGHT,Vector3(0,.96,.27))
				var center := Gestures.looked_at(target,Vector3(.015,.018,-.46))
				# The card goes into the horizontal slit edge-first, while its
				# near corner stays between the thumb and index fingertip.
				center -= card_axes*Vector3(0,.002,-.032)
				var thumb := Gestures.finger(ratio,left,Vector3(-.029,.113,-.056))
				var corner := Vector3(-.037 if left else .037,.003,.020)
				Gestures.anchored(present,center+card_axes*corner,thumb)
				Gestures.put(present,"card",thumb,(present.basis as Basis).inverse()*card_axes,corner)
				return Gestures.mix_pose(Gestures.rest(left),present,Gestures.window(t,0,.31,.68,1))
			else:
				if left: return base
				var read := Gestures.pose(Vector3(.082,-.154,-.333),"palm","reach","pinch",.97,false)
				Gestures.held_small(read,"card",ratio,false)
				return Gestures.mix_pose(Gestures.rest(false),read,Gestures.window(t,0,.23,.78,1))
	if left: return base
	return Gestures.reaching(_action,t,_item,target,left,ratio,global_basis.inverse()*Vector3.UP)


## The V05/V06 prop follows the existing insertion path. Roll the projected
## fingers at the contact corner in the prop frame. Mirror the axial vector
## and the two polar offsets when an umbrella occupies the left hand.
func _finger_fit(prop: Transform3D, usb: bool, right: bool) -> Transform3D:
	var corner := Vector3(-16,5,0) if usb else Vector3(-37,3,20)
	var offset: Vector3 = USB_PAD[_character] if usb else PASS_PAD[_character]
	var turn := Vector3(-12.69,86.60,-90.69) if usb else Vector3(31.77,-12.32,-4.82)
	if not usb and right:
		corner.x *= -1.
		offset.x *= -1.
		turn *= Vector3(1,-1,-1)
	var rotation := Basis(turn.normalized(),deg_to_rad(turn.length()))
	var fit := Transform3D(rotation,(corner - rotation * corner + offset) * .001)
	return prop * fit * prop.affine_inverse()


func _draw(t: float, moving: bool, running: bool) -> void:
	var ratio: float = SIZE[_character]
	var contact := Vector3.INF
	if _contact.is_finite() and is_inside_tree(): contact = to_local(_contact)
	var visible_hands := false
	_lens.clear()
	for side: String in ["L","R"]:
		var state := _gesture(side,t,ratio,contact,_holding[side]) if _shown else {}
		if state.is_empty():
			if _hands.has(side):
				var hidden_hand: Rig = _hands[side]
				hidden_hand.hide()
				hidden_hand.object("",Transform3D.IDENTITY)
			continue
		visible_hands = true
		var hand := hand_node(side) as Rig
		hand.set_quality(CampusData.tier)
		hand.show()
		var pos: Vector3 = state.position
		var b: Basis = state.basis
		var prop: Transform3D = state.prop
		if hand.projected and state.object == "torch" and state.to == "cylinder":
			# V02 shows the thumb on the switch. Roll the wrist about the grip,
			# preserving the beam axis and centre of the equipped object.
			var pivot := prop * Vector3(0, .04, .010)
			var roll := Basis(Vector3.RIGHT, deg_to_rad(lerpf(99.0, 50.0, _sprint_grip)))
			pos += b * (pivot - roll * pivot)
			b = b * roll
		if hand.projected:
			var usb: bool = _action == "usb" and state.object == "usb"
			var pass_card: bool = _action == "card" and _item == "receipt" and state.object == "card"
			if usb or pass_card:
				var fit := _finger_fit(prop,usb,side == "R")
				pos += b * fit.origin
				b = b * fit.basis
				prop = fit.affine_inverse() * prop
		var braced: bool = side=="L" and _action.is_empty() and _crouched and _brace.origin.is_finite() and not _driving and _holding.L==""
		if _action.is_empty() and not _driving and not braced:
			var q := _phase+(1. if side=="L" else 0.)
			var amp := .017 if running else .0065 if moving else .0018
			pos += Vector3(sin(q)*amp,absf(cos(q))*amp,-.006 if running else 0.)
			b = Basis(Vector3.RIGHT,sin(q)*(.11 if running else .035 if moving else .006))*b
		if hand.projected and state.object in ["torch","open_umbrella"] and state.to in ["cylinder","shaft"]:
			# Retain the established walking path. Turn the hand around the
			# moving shaft, keeping the torch switch under the thumb.
			var umbrella: bool = state.object == "open_umbrella"
			var grip := prop.origin if umbrella else prop * Vector3(0,.04,.010)
			var roll := deg_to_rad(52. if umbrella else lerpf(16.,25.,_sprint_grip))
			state.position = pos
			state.basis = b
			Gestures.turn_at_grip(state,grip,Basis(Vector3.RIGHT,roll),umbrella)
			pos = state.position
			b = state.basis
			prop = state.prop
		# Away from a reachable world object, pull the complete rig toward the
		# eye uniformly. Hands/props keep their natural mutual depth and outline.
		var near_scale := 1. if _driving or braced or contact.is_finite() or (_action=="medkit" and _support.origin.is_finite()) else .82
		hand.transform = Transform3D(b.scaled(Vector3.ONE*near_scale),pos*near_scale)
		var sign_x := -1. if side=="L" else 1.
		var shoulder := Vector3(sign_x*.178,-.218,.040)
		var pole := Vector3(sign_x*.40,-.41,-.078)
		if _action=="cover": pole = Vector3(sign_x*.30,-.19,-.103)
		hand.bend_arm(b.inverse()*(shoulder-pos),b.inverse()*(pole-pos))
		hand.fingers(state["from"],state.to,state.blend)
		if _action=="medkit" and side=="L" and _support.origin.is_finite() and not String(state.object).is_empty():
			prop = hand.global_transform.affine_inverse()*_support
		if _action == "pickup" and _has_ground_pose and not String(state.object).is_empty():
			var initial := hand.global_transform.affine_inverse() * _ground_pose
			prop = initial.interpolate_with(prop,smoothstep(float(Gestures.GRIP_PHASE.pickup),.63,t))
		hand.object(state.object,prop)
		if _action == "drop" and not String(state.object).is_empty() and side=="R" and hand.is_inside_tree():
			_last_held_pose = hand.global_transform * prop
		if not hand.lens.is_empty(): _lens.assign(hand.lens)
	if _fill: _fill.visible = visible_hands


static func fill_energy(camera_energy: float, torch_on: bool) -> float:
	return camera_energy*.35 + (.45*CampusLighting.ENERGY_POINT*9. if torch_on else 0.)


func light(camera_energy: float, camera_color: Color, torch_on: bool) -> void:
	if not _fill:
		_fill = OmniLight3D.new()
		_fill.name = "HandFill"
		_fill.light_cull_mask = CampusLighting.HAND_LAYER
		_fill.omni_range = 3.
		_fill.omni_attenuation = 1.5
		_fill.position = Vector3(.1,.25,.1)
		_fill.shadow_enabled = false
		add_child(_fill)
	_fill.light_color = camera_color
	_fill.light_energy = fill_energy(camera_energy,torch_on)
	_fill.visible = _hands.values().any(func(h: Node3D) -> bool: return h.visible)
	for i in _lens.size():
		_lens[i].albedo_color = (Color("#fff2c8") if i==0 else Color.WHITE) if torch_on else (Color("#30343a") if i==0 else Color("#3a3e44"))
