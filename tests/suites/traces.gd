extends "res://tests/support/test_suite.gd"


func _fixture() -> Dictionary:
	var bytes:=FileAccess.get_file_as_bytes("res://tests/fixtures/traces-reference.json.gz")
	return JSON.parse_string(bytes.decompress_dynamic(16*1024*1024,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())


func _triangles(n: Node3D) -> int:
	var count:=0
	if n is MeshInstance3D: count=n.mesh.get_faces().size()/3
	for child in n.get_children():
		if child is Node3D: count+=_triangles(child)
	return count


func test_reference() -> void:
	var fixture:=_fixture()
	var traces:=Traces.new()
	var plan := CampusData.campus_map()
	var field: Dictionary = plan.objects.filter(func(plot: Dictionary) -> bool: return plot.id=="field")[0]
	var shoe_x := (float(field.x) + .15 * float(field.w)) * float(plan.unit_scale)
	var shoe_z := (float(field.y) + float(field.h)) * float(plan.unit_scale) + .5
	for sample: Array in fixture["hashes"]:
		check(absf(traces._hash2(int(sample[0]),int(sample[1]))-sample[2])<.000000001,"original spatial hash for %s,%s" % [sample[0],sample[1]])
	traces.free()
	for spec: Dictionary in fixture["cases"]:
		traces=Traces.new()
		root.add_child(traces)
		traces.ground_height=func(_x: float,_z: float) -> float: return spec["gy"]
		traces.build(spec["scene"],null if spec["scene"]=="out" else CampusData.layout(spec["scene"]),spec["dynamic"])
		var errors:=[]
		var anchors: Array[Node] = []
		var wear: Array[Node] = []
		for child in traces.get_children():
			if child.get_meta("reference_id","") in ["M01","M02","M06","M07"] or child.name == "ConcreteJoint":
				wear.append(child)
			else: anchors.append(child)
		if anchors.size()!=spec["children"].size(): errors.append("anchor count %d != %d" % [anchors.size(),spec["children"].size()])
		var expected_wear: Dictionary={"teach1":1,"garage1":3 if CampusData.tier>=2 else 1,"lab1":1,"dorm1":1}
		if wear.size()!=int(expected_wear.get(spec.scene,0)): errors.append("wear layers %d" % wear.size())
		for i in mini(anchors.size(),spec["children"].size()):
			var n: Node3D=anchors[i]
			var old: Dictionary=spec["children"][i]
			var expected := Vector3(old.p[0],old.p[1],old.p[2])
			var surface: BaseMaterial3D
			if n is MeshInstance3D: surface=(n as MeshInstance3D).get_active_material(0) as BaseMaterial3D
			var finish := String(surface.get_meta("reference_id","")) if surface else ""
			if spec.scene=="out" and i<2:
				expected.x = shoe_x
				expected.z = shoe_z
			if finish=="M03" and spec.scene=="lab1":
				var panes:=WindowGazeModule.new(CampusData.rooms()).windows("lab1")
				var room:=CampusData.layout("lab1")
				var on_glass:=panes.any(func(pane: Dictionary) -> bool:
					var centre:=CampusGeometry.to_scene(room,pane.p)
					return absf(n.position.x-centre.x)<.64 and absf(n.position.z-centre.y-float(pane.nz)*.12)<.001)
				if not on_glass or n.position.y<1.4 or n.position.y>1.65: errors.append("handprint outside window %d" % i)
			elif n.position.distance_to(expected)>(.006 if finish in ["M03","M09"] else .0001):
				errors.append("position %d: %s != %s" % [i,n.position,expected])
			if n.scale.distance_to(Vector3(old.s[0],old.s[1],old.s[2]))>.0001: errors.append("scale %d" % i)
			if finish in ["M03","M09"]:
				if not n is MeshInstance3D or not (n as MeshInstance3D).mesh is QuadMesh or surface.transparency!=BaseMaterial3D.TRANSPARENCY_ALPHA:
					errors.append("transparent contact trace %d" % i)
				continue
			var q: Array=old.q
			var actual:=Basis.from_euler(n.rotation,n.rotation_order).get_rotation_quaternion()
			if absf(actual.dot(Quaternion(q[0],q[1],q[2],q[3])))<.99999: errors.append("rotation %d" % i)
			if old.get("alpha")!=null and finish not in ["J01","M04"]:
				var mesh: MeshInstance3D=n if n is MeshInstance3D else n.find_children("*","MeshInstance3D",true,false)[0]
				var material:=mesh.get_active_material(0) as BaseMaterial3D
				if absf(material.albedo_color.a-old.alpha)>.00001 or material.albedo_color.to_html(false)!=old.color: errors.append("material %d" % i)
			if old.triangles!=null and _triangles(n)!=int(old.triangles): errors.append("triangles %d" % i)
		check(errors.is_empty(),"original persistent traces %s %s: %s" % [spec["scene"],spec["dynamic"].map(func(t: Dictionary) -> String: return t["k"]),errors.slice(0,5)])
		traces.free()
	_check_east_wall(plan)
	CampusData.clear_caches()


func _check_east_wall(plan: Dictionary) -> void:
	var rim := float(plan.bound.x1) * float(plan.unit_scale)
	var wall_units := rim / CampusGeometry.U2M - 6.0
	var outside := CampusData.layout("out")
	var upper_z := float(outside.terrace.edge_z) + 5.0
	var rules := CampusData.make_anomaly()
	rules.reset()
	rules.set_context({"scene":"out","x":wall_units-9.0,"y":upper_z/CampusGeometry.U2M})
	rules.an.merge({"id":"necker", "active":true, "t":20.0},true)
	rules.tick(1.0/60.0)
	check(is_equal_approx(rules.traces[0].x,wall_units), "a finished encounter leaves marks at the actual east fence")
	var current := rules.capture()
	current.traces[0].x = outside.bound.x1*2.0-6.0
	rules.restore(current)
	check(is_equal_approx(rules.traces[0].x,wall_units) and is_equal_approx(rules.traces[0].y,upper_z/CampusGeometry.U2M), "an older native fence mark regains the east wall while retaining its along-wall position")
	var scene := Traces.new()
	root.add_child(scene)
	rules.traces[0].room = "out"
	scene.build("out",null,rules.traces)
	var valid := scene.get_child_count()==8
	for i in range(2,scene.get_child_count()):
		var part := scene.get_child(i) as Node3D
		valid = valid and absf(part.position.x - (rim - 6.0*CampusGeometry.U2M + .02))<.0001 \
			and part.position.y >= float(outside.terrace.height)+.6 and part.position.y <= float(outside.terrace.height)+1.3
	check(valid, "all six scratch marks rise with the south half of the east fence")
	scene.free()
