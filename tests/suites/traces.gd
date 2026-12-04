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
		if traces.get_child_count()!=spec["children"].size(): errors.append("count %d != %d" % [traces.get_child_count(),spec["children"].size()])
		else:
			for i in traces.get_child_count():
				var n: Node3D=traces.get_child(i)
				var s: Dictionary=spec["children"][i]
				var expected := Vector3(s.p[0],s.p[1],s.p[2])
				if spec.scene=="out" and i<2:
					# The sole and its stripe now lie half a metre beyond the field's south edge.
					expected.x = shoe_x
					expected.z = shoe_z
				if n.position.distance_to(expected)>.0001: errors.append("position %d: %s != %s" % [i,n.position,expected])
				if n.scale.distance_to(Vector3(s["s"][0],s["s"][1],s["s"][2]))>.0001: errors.append("scale %d" % i)
				var q: Array=s["q"]
				var actual:=Basis.from_euler(n.rotation,n.rotation_order).get_rotation_quaternion()
				if absf(actual.dot(Quaternion(q[0],q[1],q[2],q[3])))<.99999: errors.append("rotation %d" % i)
				if s.get("alpha")!=null:
					var mesh: MeshInstance3D=n if n is MeshInstance3D else n.find_children("*","MeshInstance3D",true,false)[0]
					var material:=mesh.get_active_material(0) as BaseMaterial3D
					if absf(material.albedo_color.a-s["alpha"])>.00001 or material.albedo_color.to_html(false)!=s["color"]: errors.append("material %d" % i)
				if s["triangles"]!=null and _triangles(n)!=int(s["triangles"]): errors.append("triangles %d: %d != %d" % [i,_triangles(n),s["triangles"]])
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
