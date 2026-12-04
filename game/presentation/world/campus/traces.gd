class_name Traces
extends Node3D
## The traces that are always there (fx/traces.js TRACE_STATIC, reference wd-fz.github.io@0bf508a): marks of things that
## happened before you came — scratches by the toilet door, two drag marks in the garage, wet footprints at the dormitory
## stairs (only the way in), a chalk outline on the roof, a white sneaker by the sports ground, hand prints on the lab glass
## (pressed from outside). Dynamic leftovers keep their original global list index,
## stable hash and models across scene changes, quality changes and saved games.

const STATIC := [
	{"k": "scratch", "room": "teach1", "c": 56.98, "r": 17.2},
	{"k": "drag", "room": "garage1", "c": 40.0, "r": 13.5},
	{"k": "wetfeet", "room": "dorm1", "c": 38.0, "r": 7.5},
	{"k": "outline", "room": "teach6", "c": 20.0, "r": 6.0},
	{"k": "shoe", "room": "", "plot": "field"},
	{"k": "hands", "room": "lab1", "c": 24.0, "r": 16.01}]

var _count := 0
var ground_height: Callable


static func for_scene(scene_id: String) -> Array:
	var out: Array = []
	for t: Dictionary in STATIC:
		if String(t["room"]) == ("" if scene_id == "out" else scene_id):
			out.append(t)
	return out


func count() -> int:
	return _count


func _mat(col: Color, op: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col.r, col.g, col.b, op)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if op < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.depth_draw_mode=BaseMaterial3D.DEPTH_DRAW_ALWAYS
	return m


func _box(m: Material, w: float, h: float, d: float, x: float, y: float, z: float, rot: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.rotation_order=EULER_ORDER_XYZ
	var bm := BoxMesh.new()
	bm.size = Vector3(w, h, d)
	mi.mesh = bm
	RenderMaterials.set_override(mi, m)
	mi.position = Vector3(x, y, z)
	mi.rotation.y = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_count += 1
	return mi


func _flat(m: Material, w: float, d: float, x: float, z: float, rot: float, y: float = 0.016) -> void:
	_box(m, w, 0.004, d, x, y, z, rot)


func _mark(id: String, size: Vector2, pos: Vector3, angle: Vector3, suspended := 0.0) -> void:
	var mark := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = size
	mark.mesh = quad
	var finish := ReferenceFinishes.material(id, CampusData.tier)
	if suspended > 0:
		var veil := ShaderMaterial.new()
		veil.shader = preload("res://game/presentation/world/campus/suspended_moisture.gdshader")
		veil.set_shader_parameter("moisture", finish.albedo_texture)
		veil.set_shader_parameter("strength", suspended)
		RenderMaterials.set_override(mark, veil)
	elif id == "M03":
		var transfer := finish.duplicate() as StandardMaterial3D
		transfer.resource_name = finish.resource_name
		transfer.albedo_color.a = .32+.12*sin(pos.x*13.)
		if sin(pos.x*11.) < 0.:
			transfer.uv1_scale.x = -1
			transfer.uv1_offset.x = 1
		RenderMaterials.set_override(mark, transfer)
	else:
		RenderMaterials.set_override(mark, finish)
	mark.name = "Trace_" + id
	mark.set_meta("reference_id", id)
	mark.position = pos
	mark.rotation = angle
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mark)
	_count += 1


func _crack(pos: Vector3) -> void:
	var crack := MeshInstance3D.new()
	crack.mesh = SchoolObjectModels.raw_mesh("concrete_fracture", SchoolObjectModels.FIXTURES)
	crack.name = "ConcreteJoint"
	crack.position = pos
	crack.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var plaster := ReferenceFinishes.material("M05", CampusData.tier).duplicate() as StandardMaterial3D
	plaster.albedo_color = Color("#5a5c54")
	plaster.cull_mode = BaseMaterial3D.CULL_DISABLED
	RenderMaterials.set_override(crack, plaster)
	add_child(crack)
	_count += 1


func _footprints(m: Material, x: float, z: float, a: float, n: int, gap: float) -> void:
	for i in n:
		var fx := x + cos(a) * float(i) * gap
		var fz := z + sin(a) * float(i) * gap
		var side := (1.0 if i % 2 == 1 else -1.0) * 0.12
		_flat(m, 0.11, 0.26, fx - sin(a) * side, fz + cos(a) * side, -a + PI / 2.0)


## The ones an anomaly left (AnomalyModule.traces): the same builder, after the fixed ones.
static func dynamic_for(list: Array, scene_id: String) -> Array:
	var out: Array = []
	for t: Variant in list:
		if t is Dictionary and _room_id(t) == ("" if scene_id == "out" else scene_id):
			out.append(t)
	return out


static func _room_id(trace: Dictionary) -> String:
	return "" if trace.get("room") in [null, "out"] else String(trace["room"])


func _hash2(a: int, b: int) -> float:
	var h:=_int32(float(a)*374761393+float(b)*668265263)^0x5bf03635
	h=_int32(float(h^(h>>13))*1274126177)
	return ((h^(h>>16))&0xffffffff)/4294967295.0


func _int32(value: float) -> int:
	var n:=int(fmod(value,4294967296.0))&0xffffffff
	return n-4294967296 if n>=2147483648 else n


func _disc(m: Material, radius: float, x: float, z: float, y: float = 0.018) -> void:
	var cm:=_circle(radius,10)
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	RenderMaterials.set_override(mi, m)
	mi.position = Vector3(x, y, z)
	mi.rotation.x=-PI/2
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_count += 1


func _circle(radius: float, segments: int, inner: float = 0) -> ArrayMesh:
	var vertices:=PackedVector3Array()
	var indices:=PackedInt32Array()
	if inner==0:
		vertices.append(Vector3.ZERO)
		for i in segments+1: vertices.append(Vector3(cos(i*TAU/segments),sin(i*TAU/segments),0)*radius)
		for i in segments: indices.append_array([0,i+2,i+1])
	else:
		for i in segments+1:
			var p:=Vector3(cos(i*TAU/segments),sin(i*TAU/segments),0)
			vertices.append(p*inner)
			vertices.append(p*radius)
		for i in segments: indices.append_array([i*2,i*2+2,i*2+1,i*2+1,i*2+2,i*2+3])
	var arrays:=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertices
	arrays[Mesh.ARRAY_INDEX]=indices
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh


func _leftover(t: Dictionary, idx: int, room: Variant, dark: Material, wet: Material, chalk: Material) -> void:
	var p := CampusGeometry.to_scene(room, Vector2(float(t.get("x", 0.0)), float(t.get("y", 0.0))))
	var pale := _mat(Color("#b8b2a0"), 0.85)
	match String(t["k"]):
		"puddle":
			for j in 6:
				_disc(wet, 0.5 + _hash2(j, idx) * 0.9, p.x + (_hash2(idx, j) - 0.5) * 7.0, p.y + (_hash2(j + 3, idx) - 0.5) * 7.0)
		"stain":
			for q: Dictionary in t.get("pts", []):
				var sp := CampusGeometry.to_scene(room, Vector2(float(q["x"]), float(q["y"])))
				_disc(wet, 0.7, sp.x, sp.y)
				_box(_mat(Color("#2a2420"), 0.6), 0.9, 0.01, 0.7, sp.x, 2.985, sp.y)
		"chalkring":
			for j in 30:
				if _hash2(idx, j) < 0.3:
					continue
				var ra := float(j) / 30.0 * 6.283
				_flat(chalk, 0.28, 0.05, p.x + cos(ra) * 2.1, p.y + sin(ra) * 2.1, -ra + PI / 2.0)
			for j in 4:
				var ca := float(j) / 4.0 * 6.283 + 0.6
				_box(pale, 0.12, 0.03, 0.12, p.x + cos(ca) * 1.6, 0.03, p.y + sin(ca) * 1.6)
		"moths":
			for j in 40:
				_flat(dark, 0.05, 0.03, p.x + (_hash2(idx, j) - 0.5) * 5.0, p.y + (_hash2(j, idx + 7) - 0.5) * 5.0, _hash2(j, 3) * 6.0)
		"rows":
			for j in 6:
				_footprints(dark, p.x - 5.0 + float(j) * 2.0, p.y - 2.0, PI / 2.0, 7, 0.62)
		"feet":
			_footprints(dark, p.x, p.y, float(t.get("a", 0.0)), 9, 0.6)
		"paper":
			for j in 7:
				_flat(ReferenceFinishes.material("J01", CampusData.tier), 0.18, 0.12, p.x + (_hash2(idx, j) - 0.5) * 1.6, p.y + (_hash2(j, idx) - 0.5) * 1.6, _hash2(j, idx + 1) * 6.0)
			_mark("M09", Vector2(.18,.10), Vector3(p.x,.021,p.y), Vector3(-PI/2,0,.40))
		"handprint":
			for j in 3:
				_mark("M03", Vector2(.18,.22), Vector3(p.x + j*.35,.019,p.y + (j%2)*.2), Vector3(-PI/2, 0, .3*j))
		"fence":
			for j in 6:
				_box(dark, 0.02, 0.18, 0.14, p.x + 0.02, 0.6 + _hash2(idx, j) * 0.7, p.y - 1.5 + float(j) * 0.6)
		"bowl":
			_box(_mat(Color("#e8e2d4"), 1.0), 0.16, 0.08, 0.16, p.x + 0.6, 0.04, p.y)
			_box(_mat(Color("#3a2a1a"), 1.0), 0.012, 0.2, 0.012, p.x + 0.6, 0.14, p.y)
		"dust":
			for j in 14:
				_flat(chalk, 0.08, 0.08, p.x + (_hash2(idx, j) - 0.5) * 1.4, p.y + (_hash2(j, idx) - 0.5) * 1.4, 0.0)
		"cup":
			var gy:=float(ground_height.call(p.x,p.y)) if ground_height.is_valid() else 0.0
			var mi:=Node3D.new()
			mi.add_child(FallingProps.model("cup",CampusData.tier))
			mi.rotation_order=EULER_ORDER_XYZ
			mi.position = Vector3(p.x, gy+.07, p.y)
			mi.rotation = Vector3(0.0, _hash2(idx, 7) * 6.28, PI / 2.0)
			mi.scale=Vector3(2.2,2.2,1.7)
			add_child(mi)
			var la := _hash2(idx, 11) * 6.28
			var lid:=Node3D.new()
			lid.add_child(FallingProps.model("lid",CampusData.tier))
			lid.rotation_order=EULER_ORDER_XYZ
			lid.scale=Vector3.ONE*2.2
			lid.rotation=Vector3(0,la,PI/2)
			lid.position=Vector3(p.x+cos(la+1.2)*.9,gy+.0462*2.2,p.y+sin(la+1.2)*.9)
			add_child(lid)
			_count += 2
			_flat(_mat(Color("#d8d4cc"), 0.5), 0.22, 0.18, p.x + 0.05, p.y - 0.02, _hash2(idx, 3) * 3.0, gy+.014)


func build(scene_id: String, room: Variant, dynamic: Array = []) -> void:
	for c in get_children():
		(c as Node3D).hide()
		c.queue_free()
	_count = 0
	var dark := _mat(Color("#101418"), 0.55)
	var wet := _mat(Color("#18242a"), 0.62)
	var chalk := _mat(Color("#d8d4cc"), 0.35)
	for t: Dictionary in for_scene(scene_id):
		var p: Vector2
		if t.has("c"):
			p = CampusGeometry.to_scene(room, Vector2(float(room["ox"]) + float(t["c"]) * float(room["tw"]), float(room["oy"]) + float(t["r"]) * float(room["th"])))
		else:
			p = CampusLandmarks.on_plot(CampusData.layout("out"), t["plot"], Vector2(.15, 1), Vector2(0, .5))
		var h := 0.0
		match String(t["k"]):
			"scratch":
				var sm := ReferenceFinishes.material("M04", CampusData.tier)
				_mark("M01", Vector2(.56,.25), Vector3(p.x-.012,.16,p.y+.2), Vector3(0,-PI/2,0))
				for j in 5:
					_box(sm, 0.012, 0.9 - float(j) * 0.08, 0.02, p.x, 1.1 + float(j) * 0.03, p.y + float(j) * 0.07)
			"drag":
				_crack(Vector3(p.x+2,.018,p.y-.42))
				if CampusData.tier >= 2:
					_mark("M07", Vector2(5.8,.64), Vector3(p.x+4,.35,p.y+.18), Vector3(0,.18,0), .19)
					_mark("M06", Vector2(1.8,2.1), Vector3(p.x+4.8,1.41,p.y-.73), Vector3(0,-.13,-.24), .47)
				for j in 26:
					_flat(dark, 0.12, 0.42, p.x + float(j) * 0.55, p.y - 0.2, PI / 2.0)
					_flat(dark, 0.12, 0.42, p.x + float(j) * 0.55, p.y + 0.2, PI / 2.0)
			"wetfeet":
				_mark("M01", Vector2(1.0,.43), Vector3(p.x-.27,.018,p.y+.04), Vector3(-PI/2,0,.34))
				_footprints(dark, p.x, p.y, PI, 10, 0.58)
			"outline":
				var seg := [[0.0, 0.95, 0.5, 0.0], [0.0, 0.1, 0.06, 0.5], [-0.22, -0.4, 0.06, 0.9], [0.22, -0.4, 0.06, 0.9], [-0.42, 0.45, 0.06, 0.7], [0.42, 0.45, 0.06, 0.7]]
				for s: Array in seg:
					_flat(chalk, float(s[2]) if float(s[2]) != 0.0 else 0.06, float(s[3]) if float(s[3]) != 0.0 else 0.06, p.x + float(s[0]), p.y + float(s[1]), 0.0)
				var ring := MeshInstance3D.new()
				ring.mesh = _circle(.2,14,.16)
				RenderMaterials.set_override(ring, chalk)
				ring.rotation.x=-PI/2
				ring.position = Vector3(p.x, 0.017, p.y + 1.25)
				add_child(ring)
				_count += 1
			"shoe":
				_box(_mat(Color("#e8e8e2"), 1.0), 0.11, 0.09, 0.27, p.x, 0.045, p.y, 0.7)
				_box(_mat(Color("#6a1a14"), 1.0), 0.11, 0.01, 0.27, p.x, 0.093, p.y, 0.7)
			"hands":
				# The lab's internal partition was moved. Put the disturbed glass
				# at the nearest real external window, as the gaze event does.
				var panes := WindowGazeModule.new(CampusData.rooms()).windows(scene_id)
				if panes.is_empty(): continue
				var nearest: Dictionary = panes[0]
				var distance := INF
				for candidate: Dictionary in panes:
					var site := CampusGeometry.to_scene(room, candidate.p)
					if site.distance_squared_to(p)<distance:
						nearest = candidate
						distance = site.distance_squared_to(p)
				var centre := CampusGeometry.to_scene(room, nearest.p)
				var nz := float(nearest.nz)
				for j in 4:
					_mark("M03", Vector2(.151+.010*(j%2),.197+.012*sin(j)), Vector3(centre.x-.46+j*.30,1.42+(j%2)*.21,centre.y+nz*.12), Vector3(0,0,-.38+.23*j))
				_mark("M02", Vector2(.56,.29), Vector3(centre.x+.28,.79,centre.y+nz*.105), Vector3.ZERO)
		h += 0.0
	for idx in dynamic.size():
		var t: Dictionary=dynamic[idx]
		if _room_id(t) == ("" if scene_id=="out" else scene_id):
			var first := get_child_count()
			_leftover(t,STATIC.size()+idx,room,dark,wet,chalk)
			if scene_id == "out" and t.k != "cup":
				# Cup parts already sample the visible ground. Other leftovers are authored relative to the floor.
				var outside := CampusData.layout("out")
				for i in range(first, get_child_count()):
					var part := get_child(i) as Node3D
					part.position.y += CampusGeometry.outdoor_height(outside, Vector2(part.position.x, part.position.z))
