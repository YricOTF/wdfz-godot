extends SceneTree
## Raking-light study of the actual material resources. The specimen is framed
## in units of the authored repeat, so mortar, weave and relief stay in scale.
## Pass an output directory, optionally followed by finish IDs, after --.

const Finishes := preload("res://game/presentation/world/reference_finishes.gd")
const FABRIC := ["G01","G02","G03","G09","I01","I02","I03","I04","I05","I06","I08","J09","K09","N03","O02"]
const ROUND := ["C05","E02","F04","F09","G04","K01","K03","K07","K08","L01","L02","L03","L04","N04","Q01","Q05","Q07"]
const CLEAR := ["C01","C02","C03","C04","F09","K02","K08","L02","L03","L04","L05","L08","N09","P01","P02","P06","Q05"]
const SINGLE_FACE := ["E03","E04","E05","E09","L09","M01","M02","M03","M06","M07","M09","O03","O05","P05","P08"]
var studio := Node3D.new()
var samples := Node3D.new()
var stripes := Node3D.new()
var backing_plate: MeshInstance3D
var camera := Camera3D.new()
var shapes: Dictionary[String, MeshInstance3D] = {}


func _initialize() -> void:
	call_deferred("_run")


func _mesh(parent: Node3D, source: Mesh) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	item.mesh = source
	parent.add_child(item)
	return item


func _box(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


func _face_vertex(face: int, u: float, v: float) -> Vector3:
	match face:
		0: return Vector3(u, v, 1)
		1: return Vector3(-u, v, -1)
		2: return Vector3(1, v, -u)
		3: return Vector3(-1, v, u)
		4: return Vector3(u, 1, -v)
	return Vector3(u, -1, v)


func _slab() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_size := Vector3(.73, .485, .145)
	var inner := half_size - Vector3.ONE * .024
	var grid := PackedFloat32Array([-1, -.96, -.80, 0, .80, .96, 1])
	for face in 6:
		for row in range(grid.size()-1):
			for col in range(grid.size()-1):
				for corner in [Vector2i(0,0),Vector2i(0,1),Vector2i(1,1),Vector2i(0,0),Vector2i(1,1),Vector2i(1,0)]:
					var u := grid[col + corner.x]
					var v := grid[row + corner.y]
					var point := _face_vertex(face, u, v) * half_size
					var core := point.clamp(-inner, inner)
					var normal := (point - core).normalized()
					st.set_normal(normal)
					st.set_uv(Vector2(u, -v) * .5 + Vector2(.5, .5))
					st.add_vertex(core + normal * .024)
	st.generate_tangents()
	st.index()
	return st.commit()


func _fold_vertex(st: SurfaceTool, u: float, v: float) -> void:
	var x := (u - .5) * 1.48
	var y := (.5 - v) * .98
	var z := .069 * cos(2.5 * TAU * u + .7*v) + .016 * sin(TAU*v)
	st.set_uv(Vector2(u,v))
	st.add_vertex(Vector3(x, y, z))


func _fold() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	for row in 8:
		for col in 48:
			for corner in [Vector2i(0,0), Vector2i(1,0), Vector2i(1,1), Vector2i(0,0), Vector2i(1,1), Vector2i(0,1)]:
				_fold_vertex(st, (col+corner.x)/48.0, (row+corner.y)/8.0)
	st.generate_normals()
	st.generate_tangents()
	st.index()
	return st.commit()


func _iris() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 64:
		for p: Vector2 in [Vector2.ZERO,Vector2.from_angle(-TAU*i/64),Vector2.from_angle(-TAU*(i+1)/64)]:
			st.set_normal(Vector3(p.x*.13, p.y*.13, 1).normalized())
			st.set_uv(Vector2(.5+.5*p.x, .5-.5*p.y))
			st.add_vertex(Vector3(p.x*.51, p.y*.51, .05*(1-p.length())))
	st.generate_tangents()
	st.index()
	return st.commit()


func _setup() -> void:
	root.size = Vector2i(432, 300)
	root.content_scale_size = Vector2i.ZERO
	root.add_child(studio)
	studio.add_child(samples)
	studio.add_child(stripes)
	studio.add_child(camera)
	camera.position = Vector3(1.13, .66, 2.88)
	camera.look_at(Vector3.ZERO)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.current = true
	var background := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#293235")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#c7d5d8")
	env.ambient_light_energy = .47
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#788c9b")
	sky_mat.sky_horizon_color = Color("#aebcb8")
	sky_mat.ground_horizon_color = Color("#6f756f")
	sky_mat.ground_bottom_color = Color("#202524")
	sky.sky_material = sky_mat
	env.sky = sky
	background.environment = env
	root.add_child(background)
	var key := DirectionalLight3D.new()
	root.add_child(key)
	key.rotation_degrees = Vector3(-34, -54, 0)
	key.light_color = Color("#f2e6d7")
	key.light_energy = 1.18
	var rim := DirectionalLight3D.new()
	root.add_child(rim)
	rim.rotation_degrees = Vector3(-23, 117, 0)
	rim.light_color = Color("#bccfd4")
	rim.light_energy = .52
	shapes["slab"] = _mesh(samples, _slab())
	shapes["fold"] = _mesh(samples, _fold())
	shapes["iris"] = _mesh(samples, _iris())
	var face := QuadMesh.new()
	face.size = Vector2(1.30, .96)
	shapes["surface"] = _mesh(samples, face)
	backing_plate = _mesh(studio, _box(Vector3(1.31, .97, .024)))
	backing_plate.position.z = -.018
	var mount := StandardMaterial3D.new()
	mount.albedo_color = Color("#4d5754")
	backing_plate.material_override = mount
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = .275
	cylinder.bottom_radius = .275
	cylinder.height = 1.02
	cylinder.radial_segments = 64
	shapes["round"] = _mesh(samples, cylinder)
	shapes["round"].rotation_degrees.z = -52
	for i in range(-3, 4):
		var strip := _mesh(stripes, _box(Vector3(.12, .72, .04)))
		strip.position = Vector3(i*.20, .01, -.25)
		strip.rotation_degrees.z = -12
		var backing := StandardMaterial3D.new()
		backing.albedo_color = Color("#5e736f") if posmod(i,2)==0 else Color("#827361")
		strip.material_override = backing


func _shot(path: String, id: String) -> bool:
	var single := id in SINGLE_FACE or id == "H06"
	var finish := Finishes.material(id, 2) if single else Finishes.world_material(id, 2)
	if not finish: return false
	var span := float(finish.get_meta("reference_span_m"))
	studio.scale = Vector3.ONE * span
	camera.size = 1.22 * span
	camera.near = .015 * span
	camera.far = 18 * span
	var shape := "round" if id in ROUND else ("fold" if id in FABRIC else "slab")
	if single: shape = "iris" if id == "H06" else "surface"
	for key in shapes:
		shapes[key].visible = key == shape
		shapes[key].material_override = finish if key == shape else null
	stripes.visible = id in CLEAR
	backing_plate.visible = shape == "surface" and (id.begins_with("M") or id in ["O03","O05","P05","P08"])
	await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	return frame.save_png(path.path_join(id+".png")) == OK


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var path := ProjectSettings.globalize_path("res://build/previews/finishes") if args.is_empty() else args[0]
	if DirAccess.make_dir_recursive_absolute(path) != OK:
		quit(1)
		return
	_setup()
	var ids := args.slice(1)
	if ids.is_empty():
		for group in "ABCDEFGHIJKLMNOPQ":
			for n in range(1, 10): ids.append("%s%02d" % [group, n])
	var failures := 0
	for id in ids:
		if not await _shot(path, id):
			push_error("Failed to capture " + id)
			failures += 1
	print("Godot captured %d of %d finish specimens." % [ids.size()-failures, ids.size()])
	quit(1 if failures else 0)
