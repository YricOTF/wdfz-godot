extends RefCounted
## Metric wrist/contact targets and the finger keyframes used by both play and film.
const LENGTH := {"inspect": 1.5, "pickup": .88, "drop": .85, "door": .81, "drawer": .92, "keyboard": 1.02,
	"usb": .91, "key": 1.0, "card": 1.18, "pill": 1.62, "snack": 1.48, "medkit": 1.60, "chalk": 1.12,
	"watch": 1.46, "map": 1.52, "radio": .9, "wake": 1.42, "cover": .92, "phone_tap": .68}
const GRIP_PHASE := {"pickup": .42, "drop": .56}
const WHEEL_TURN_DEGREES := 57.0
# Centre of the 29 mm leather rim in each student's wrist space. These points
# and the steer finger rotations are fitted against the final skinned surfaces.
const WHEEL_PAD := {
	"lin":Vector3(.00017,.08846,-.03726), "shen":Vector3(.00017,.08855,-.03668),
	"qiao":Vector3(.00026,.08862,-.03847), "xu":Vector3(.00021,.08855,-.03924),
}
const REFLECTION := Basis(Vector3(-1,0,0), Vector3.UP, Vector3.BACK)
const AXES := {
	"rest": [Vector3(-.75,-.11,-.65),Vector3(-.22,.87,-.44)],
	"palm": [Vector3(-.89,.18,.32),Vector3(.12,.87,-.30)],
	"torch": [Vector3(.36,-.64,.68),Vector3(.23,.80,.56)],
	"brolly": [Vector3(-.28,-.94,.19),Vector3(-.75,.02,-.67)],
	"phone": [Vector3(.19,-.97,-.12),Vector3(-.96,-.16,.19)],
	"reach": [Vector3(.70,.43,-.58),Vector3(-.33,.49,-.81)],
	"down": [Vector3(.88,-.18,-.44),Vector3(-.46,-.06,-.88)],
	"pinch": [Vector3(.51,-.29,.81),Vector3(-.58,.54,-.65)],
	"support": [Vector3(.10,-.67,-.73),Vector3(-.73,.38,-.46)],
	"watch": [Vector3(.15,.97,-.10),Vector3(-.98,.14,-.11)],
	"page": [Vector3(.93,.04,.32),Vector3(-.19,.85,-.48)],
	"shield": [Vector3(.90,.20,.39),Vector3(-.20,.92,.16)],
	"wheel": [Vector3(.27,-.92,.28),Vector3(.34,-.427,-.84)],
}


static func axes(x: Vector3, y: Vector3) -> Basis:
	var right := x.normalized()
	var up := (y - y.dot(right) * right).normalized()
	return Basis(right, up, right.cross(up))


static func frame(orientation: String, left: bool) -> Basis:
	var v: Array = AXES[orientation]
	var b := axes(v[0], v[1])
	return REFLECTION * b * REFLECTION if left else b


static func pose(wrist: Vector3, orientation: String, initial: String, final: String, blend: float, left: bool) -> Dictionary:
	if left: wrist.x *= -1.
	return {"position": wrist, "basis": frame(orientation, left), "from": initial, "to": final,
		"blend": blend, "object": "", "prop": Transform3D.IDENTITY}


static func put(p: Dictionary, item: String, grip: Vector3, model_axes: Basis = Basis.IDENTITY, model_anchor: Vector3 = Vector3.ZERO) -> Dictionary:
	p.object = item
	p.prop = Transform3D(model_axes, grip - model_axes * model_anchor)
	return p


static func finger(length_ratio: float, left: bool, point: Vector3) -> Vector3:
	if left: point.x *= -1
	return point * length_ratio


static func equipped(item: String, left: bool, ratio: float) -> Dictionary:
	if item.is_empty(): return {}
	var s := -1. if left else 1.
	var p: Dictionary
	match item:
		"torch", "brolly":
			var umbrella := item == "brolly"
			var grip := "shaft" if umbrella else "cylinder"
			p = pose(Vector3(.175,-.087,-.400) if umbrella else Vector3(.119,-.193,-.383), item, grip, grip, 1, left)
			var center := finger(ratio, left, Vector3(.003,.087,-.026) if umbrella else Vector3(.002,.084,-.023))
			# School torch points down its native -Z; the canopy rises along +Y.
			if umbrella: return put(p, "open_umbrella", center, Basis(Vector3.BACK, PI * .5 * s))
			return put(p, "torch", center, Basis(Vector3.UP, PI * .5 * s), Vector3(0,.04,.010))
		"phone":
			p = pose(Vector3(.127,-.161,-.352), "phone", "phone", "phone", 1, left)
			# Normal of the glass is +Y on the flat world model and -Z at the palm.
			var b := axes(Vector3(0,-s,0),Vector3.FORWARD)
			var grip := finger(ratio,left,Vector3(-.023,.098,-.026))
			anchored(p,Vector3(s*.136,-.089,-.344),grip)
			return put(p,item,grip,b,Vector3(0,.006,0))
	return {}


static func wheel_rotation(steer: float) -> float:
	return -deg_to_rad(WHEEL_TURN_DEGREES) * clampf(steer, -1.0, 1.0)


static func wheel(left: bool, steer: float, ratio: float, character: String = StudentCast.DEFAULT) -> Dictionary:
	var turn := wheel_rotation(steer)
	var a := deg_to_rad(168.0 if left else 12.0) + turn
	var up := Vector3(0,.89,-.455).normalized()
	var center := Vector3(0,-.218,-.45)
	var target := center + .163 * (Vector3.RIGHT * cos(a) + up * sin(a))
	var b := frame("wheel", left)
	var normal := Vector3.RIGHT.cross(up).normalized()
	b = Basis(normal, turn) * b
	var grip := finger(ratio,left,WHEEL_PAD.get(character,WHEEL_PAD.lin))
	var p := pose(Vector3.ZERO, "wheel", "steer", "steer", 1, left)
	p.basis = b
	p.position = target - b * grip
	return p


static func window(t: float, rise: float, peak: float, hold: float, end: float) -> float:
	return smoothstep(rise,peak,t) * (1.-smoothstep(hold,end,t))


static func rest(left: bool) -> Dictionary:
	return pose(Vector3(.207,-.284,-.316), "rest", "relax", "relax", 1., left)


static func mix_pose(a: Dictionary, b: Dictionary, amount: float) -> Dictionary:
	var result := b.duplicate()
	var first: Basis = a.basis
	result.basis = first.slerp(b.basis, amount)
	var pos: Vector3 = a.position
	result.position = pos.lerp(b.position, amount)
	return result


static func anchored(p: Dictionary, target: Vector3, pad: Vector3, strength: float = 1.) -> void:
	var b: Basis = p.basis
	var pos: Vector3 = p.position
	p.position = pos.lerp(target - b * pad, strength)


static func looked_at(target: Vector3, usual: Vector3) -> Vector3:
	# A distant reachable interaction still points at the same location on screen.
	if not target.is_finite() or target.z > -.075: return usual
	if target.length()<=.60: return target
	var depth := clampf(-target.z,.35,.57)
	var here := target * depth / -target.z
	here.x = clampf(here.x,-.27,.28)
	here.y = clampf(here.y,-.25,.17)
	return here


static func held_small(p: Dictionary, item: String, ratio: float, left: bool, opened: bool = false) -> void:
	var s := -1. if left else 1.
	var pinch := finger(ratio,left,Vector3(-.029,.113,-.056))
	var grip := finger(ratio,left,Vector3(.001,.087,-.029))
	var broad := axes(Vector3(-s,0,0),Vector3(0,0,-1))
	match item:
		"key", "roomkey", "archivekey", "broadcastkey":
			put(p,item,pinch,axes(Vector3(0,1,0),Vector3(0,0,-1)),Vector3(-.029,.005,0))
		"usb": put(p,item,pinch,axes(Vector3(0,1,0),Vector3(0,0,-1)),Vector3(-.016,.005,0))
		"card", "seat_card", "receipt": put(p,"card",pinch,broad,Vector3(s*.034,.002,.024))
		"chalk", "pen": put(p,item,pinch,Basis(Vector3.RIGHT,-PI*.53),Vector3(0,.005,.006))
		"pill", "loose_pill": put(p,"loose_pill" if opened else "pill",pinch,broad)
		"snack": put(p,"open_snack" if opened else item,grip,broad,Vector3(-s*.04,.01,0))
		"medkit": put(p,"open_medkit" if opened else item,grip,broad,Vector3(s*.055,.015,.031))
		"chalk_box": put(p,item,finger(ratio,left,Vector3(.001,.091,-.038)),axes(Vector3.RIGHT,Vector3.BACK),Vector3(s*.037,.025,.008))
		"bottle_cap": put(p,item,pinch,broad)
		"medicine_bottle": put(p,item,grip,Basis(Vector3.BACK,s*PI*.5),Vector3(0,.025,0))
		"strap_watch": put(p,item,Vector3.ZERO)
		_: put(p,item,grip,broad)


static func reaching(action: String, t: float, item: String, target: Vector3, left: bool, ratio: float, surface_up: Vector3 = Vector3.UP) -> Dictionary:
	if left: return {}
	var p := pose(Vector3(.14,-.17,-.39),"reach","reach","cylinder",0.,false)
	var reach := window(t, 0., .34, .76, 1.)
	var local_pad := Vector3(-.016,.125,-.023) * ratio
	var goal := Vector3(.015,-.017,-.46)
	match action:
		"door", "drawer":
			var grasp := window(t,.21,.4,.64,.81)
			p.blend = grasp
			goal = looked_at(target, goal)
			if action == "door":
				goal.y -= .027 * window(t,.38,.57,.65,.82)
				p.basis = Basis(Vector3.FORWARD, -.15*grasp) * p.basis
			else:
				goal.z += .070 * smoothstep(.39,.68,t)
		"keyboard":
			p = pose(Vector3(.12,-.13,-.38),"down","reach","press",window(t,.04,.21,.77,.95),false)
			goal = looked_at(target,Vector3(.062,-.059,-.44))
			var across := (Vector3.RIGHT-surface_up*surface_up.x).normalized()
			goal += across*.015*sin(PI*2.*t)+surface_up*.009*(1.-absf(sin(PI*4.*t)))
			local_pad = Vector3(-.032,.158,-.046)*ratio
		"usb", "key", "chalk", "card":
			p = pose(Vector3(.15,-.12,-.37),"pinch","pinch","press",.06,false)
			goal = looked_at(target,Vector3(.027,.008,-.46))
			var carried := item if not item.is_empty() else action
			held_small(p,carried,ratio,false)
			local_pad = Vector3(-.029,.123,-.056)*ratio
			if action in ["usb","key","chalk"]:
				var instrument := axes(Vector3.FORWARD,Vector3.UP)
				var held_at := Vector3(-.016,.005,0)
				var tip := Vector3(.0245,.006,0)
				if action=="key":
					held_at = Vector3(-.029,.005,0)
					tip = Vector3(.041,.005,0)
				elif action=="chalk":
					instrument = axes(Vector3.LEFT,Vector3(0,.88,.48))
					held_at = Vector3(0,.005,.003)
					tip = Vector3(0,.005,.034)
				put(p,carried,Vector3(-.029,.113,-.056)*ratio,(p.basis as Basis).inverse()*instrument,held_at)
				local_pad = (p.prop as Transform3D)*tip
			if action == "key":
				p.basis = p.basis * Basis(Vector3.UP, .53*window(t,.32,.51,.60,.80))
			if action == "chalk":
				goal += Vector3((smoothstep(.22,.72,t)-.45)*.083,.013*sin(t*PI*4),0)
		"pickup", "drop":
			var pickup := action == "pickup"
			var grab := smoothstep(.33,.48,t) if pickup else 1.-smoothstep(.48,.60,t)
			p = pose(Vector3(.16,-.18,-.352),"down","open","box",grab,false)
			goal = looked_at(target,Vector3(.004,-.084,-.50))
			if pickup: goal.y += .075*smoothstep(.47,.79,t)
			else: goal.y -= .040*smoothstep(.20,.51,t)
			if (pickup and t>=float(GRIP_PHASE.pickup)) or (not pickup and t<float(GRIP_PHASE.drop)):
				held_small(p,item if not item.is_empty() else "chalk_box",ratio,false)
			local_pad = Vector3(.003,.097,-.033)*ratio
	anchored(p,goal,local_pad)
	return mix_pose(rest(false),p,reach)


static func together(action: String, t: float, left: bool, ratio: float, character: String, support: Transform3D) -> Dictionary:
	var s := -1. if left else 1.
	var p: Dictionary
	var extent := window(t,0.,.24,.78,1.)
	match action:
		"inspect":
			p = pose(Vector3(.039,-.052,-.287),"palm","open","relax",.55,left)
			p.basis = Basis(Vector3.BACK, -.62 if left else .62) * p.basis
			return p
		"wake":
			p = pose(Vector3(.123,-.143,-.35),"palm","relax","open",.65*smoothstep(.04,.59,t),left)
			p.basis = Basis(Vector3.RIGHT,.13*cos(t*PI*2)) * p.basis
		"cover":
			p = pose(Vector3(.145,-.101,-.342),"shield","open","spread",1.,left)
			p.position.y += (.023 if not left else -.023) + .036*window(t,.11,.35,.66,.93)
			p.position.x += s*.012*sin(PI*t)
		"watch":
			if not left: return {}
			p = pose(Vector3(.042,-.097,-.322),"watch","reach","cylinder",.41,true)
			if character != "qiao": held_small(p,"strap_watch",ratio,true)
		"map":
			p = pose(Vector3(.146,-.152,-.36),"page","relax","pinch",.87,left)
			var map_basis := axes(Vector3.RIGHT,Vector3(0,.57,.82))
			var map_center := Vector3(0,-.045,-.383)
			var corner := Vector3(.154*s,.006,.099)
			anchored(p,map_center+map_basis*corner, finger(ratio,left,Vector3(-.030,.11,-.022)))
			if not left:
				var inverse: Basis = (p.basis as Basis).inverse()
				put(p,"open_map",inverse*(map_center-p.position),inverse*map_basis)
		"pill":
			if t<.43:
				p = pose(Vector3(.105,-.14,-.34),"support" if left else "pinch","reach","box" if left else "pinch",.96,left)
				var bottle_center := Vector3(-.025,-.026,-.357)
				var grasp := finger(ratio,left,Vector3(.003,.084,-.032) if left else Vector3(-.029,.113,-.056))
				var cap_pos := bottle_center+Vector3(.001,.039+.033*smoothstep(.23,.41,t),.001)
				anchored(p,bottle_center if left else cap_pos,grasp)
				var prop_basis: Basis = (p.basis as Basis).inverse()
				if left: put(p,"medicine_bottle",grasp,prop_basis,Vector3(0,.024,0))
				else:
					prop_basis = prop_basis * Basis(Vector3.UP, t*8)
					put(p,"bottle_cap",grasp,prop_basis)
			else:
				p = pose(Vector3(.098,-.139,-.33),"palm" if left else "pinch","open" if left else "reach","open" if left else "pinch",.96,left)
				if not left:
					anchored(p,Vector3(-.020,-.018,-.349),finger(ratio,false,Vector3(-.029,.113,-.056)))
					held_small(p,"loose_pill",ratio,false,true)
		"medkit":
			var on_table := support.origin.is_finite()
			var obj_b := support.basis if on_table else axes(Vector3.RIGHT,Vector3(0,.80,.60))
			var center := support.origin if on_table else Vector3(-.008,-.16,-.37)
			p = pose(Vector3(.14,-.13,-.38),"reach","reach","pinch",.98,left)
			var pad := finger(ratio,left,Vector3(-.029,.113,-.056))
			var opened := t>=.30
			var remove := t>.80
			var edge := Vector3(-.093,.049,-.007) if left else Vector3(.082,.132,-.096)
			if not on_table and left:
				p = pose(Vector3(.12,-.17,-.37),"support","relax","box",.93,left)
				pad = finger(ratio,true,Vector3(.003,.085,-.03))
				edge = Vector3(-.064,.010,.018)
			if not opened and not left: edge = Vector3(.071,.052,-.039)
			if t>.68 and not left:
				var roll := Vector3(.072,.044,.015)
				edge = edge.lerp(roll,smoothstep(.69,.80,t))
				edge.y += .042*smoothstep(.80,.94,t)
			anchored(p,center + obj_b*edge,pad)
			if left:
				var b: Basis = (p.basis as Basis).inverse()*obj_b
				put(p,("used_medkit" if remove else "open_medkit") if opened else "medkit",pad,b,edge)
			elif remove:
				put(p,"dressing",pad,(p.basis as Basis).inverse()*obj_b,Vector3(0,.014,0))
		"snack":
			p = pose(Vector3(.112,-.145,-.33),"support" if left else "pinch","reach","box" if left else "pinch",.92,left)
			var obj_b := axes(Vector3(.45,.73,-.30),Vector3(.13,.32,.90))
			var obj_center := Vector3(0,-.069,-.35)
			var grip := finger(ratio,left,Vector3(.003,.082,-.030) if left else Vector3(-.029,.113,-.056))
			var offset := Vector3(-.050 if left else .052,.010,0)
			var contact := obj_center + obj_b*offset
			if not left:
				contact += (.029*obj_b.x+.012*obj_b.y)*smoothstep(.39,.65,t)
			anchored(p,contact,grip)
			if left:
				put(p,"open_snack" if t>.31 else "snack",grip,(p.basis as Basis).inverse()*obj_b,offset)
			elif t>.40:
				put(p,"foil_tab",grip,(p.basis as Basis).inverse()*obj_b,Vector3(-.008,0,0))
	return mix_pose(rest(left),p,extent) if not p.is_empty() else {}


static func crouch(support: Transform3D, ratio: float) -> Dictionary:
	var p := pose(Vector3(.16,-.18,-.38),"down","relax","open",.86,true)
	if not support.origin.is_finite(): return p
	var dorsal := support.basis.y
	var forward := (-support.basis.z+support.basis.x*.15).normalized()
	p.basis = Basis(forward.cross(dorsal),forward,dorsal)
	p["from"] = "open"
	p.to = "spread"
	p.blend = .56
	var palm_pad := Vector3(0,.084,-.010)*ratio
	anchored(p,support.origin,palm_pad)
	return p
