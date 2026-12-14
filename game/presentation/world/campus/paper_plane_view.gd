class_name PaperPlaneView
extends Node3D
## Original folded paper, four fingers and follow camera. Never moves the player's physical body.

var plane: MeshInstance3D
var hand: Node3D
var camera: Camera3D
var _previous: Camera3D
var marker: Label
var _landing_y := .07

func _material(color: String, emission: String) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(color)
	mat.emission_enabled = true
	mat.emission = Color(emission)
	return mat

func build() -> void:
	name = "PaperPlane"
	plane = MeshInstance3D.new()
	plane.name = "Plane"
	var mesh := ArrayMesh.new()
	var points := PackedVector3Array([Vector3(0,0,.22),Vector3(-.11,0,-.12),Vector3(0,-.025,-.1),Vector3(0,0,.22),Vector3(0,-.025,-.1),Vector3(.11,0,-.12)])
	var normals := PackedVector3Array()
	for i in [0,3]:
		var normal := (points[i+1]-points[i]).cross(points[i+2]-points[i]).normalized()
		for _j in 3: normals.append(normal)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(.5,0),Vector2(0,1),Vector2(.5,.9),Vector2(.5,0),Vector2(.5,.9),Vector2(1,1)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0,2,1,3,5,4])
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	plane.mesh = mesh
	var paper := ReferenceFinishes.material("J01", CampusData.tier).duplicate() as StandardMaterial3D
	paper.emission_enabled = true
	paper.emission = Color("aca283")
	paper.cull_mode = BaseMaterial3D.CULL_DISABLED
	RenderMaterials.set_override(plane, paper)
	add_child(plane)
	hand = Node3D.new()
	hand.name = "Hand"
	add_child(hand)
	var skin := _material("cdbca6","1c1610")
	for i in 5:
		var part := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(.09,.11,.03) if i==0 else Vector3(.018,.08,.02)
		part.mesh = box
		RenderMaterials.set_override(part, skin)
		if i>0: part.position = Vector3(-.033+(i-1)*.022,.09,0)
		hand.add_child(part)

	marker = Label.new()
	marker.name = "PlaneDirection"
	marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker.theme = preload("res://content/ui/theme.tres")
	marker.add_theme_font_size_override("font_size", 24)
	marker.add_theme_constant_override("outline_size", 6)
	marker.add_theme_color_override("font_outline_color", Color("100f0e"))
	marker.add_theme_color_override("font_color", Color("ffdfac"))
	add_child(marker)


func _guide(cam: Camera3D, target: Vector3, text: String) -> void:
	# Keep the cue in the safe centre of a wide phone even if the player turned around.
	var viewport := cam.get_viewport().get_visible_rect().size
	var point := to_global(target)
	var side := cam.to_local(point)
	var screen := cam.unproject_position(point) if side.z < -.01 else Vector2(-1 if side.x < 0 else viewport.x + 1, viewport.y * .5)
	if screen.x < 0: text = "← " + text
	elif screen.x > viewport.x: text += " →"
	elif screen.y > viewport.y * .78: text += " ↓"
	elif screen.y < viewport.y * .18: text += " ↑"
	else: text += " ◇"
	marker.text = text
	marker.reset_size()
	marker.position = (screen - Vector2(marker.size.x * .5, marker.size.y + 48)).clamp(
		viewport * Vector2(.12,.22), viewport * Vector2(.86,.76) - marker.size)


func show_event(event: Dictionary, room: Dictionary, window: Dictionary, source_camera: Camera3D, remaining: float = 0.0) -> void:
	var wp := CampusGeometry.to_scene(room,window["p"])
	var lp := CampusGeometry.to_scene(room,Vector2(event["lx"],event["ly"]))
	var phase := String(event["phase"])
	if not has_meta("sampled_floor"):
		var world := get_parent() as CampusWorld
		if world != null:
			_landing_y += clampf(world.visual_ground.height(lp.x, lp.y), 0.0, 1.2)
		set_meta("sampled_floor", true)
	hand.visible = event["kind"]=="danger" and phase!="ground"
	hand.position = Vector3(wp.x+.3,1.55,wp.y+window["nz"]*.14)
	plane.visible = phase in ["fly","ground","wait","flight"]
	if phase=="fly":
		var k := minf(1,float(event["t"])/PaperPlaneModule.FLY_IN)
		plane.position = Vector3(lerpf(wp.x,lp.x,k),1.7-k*k+.3*sin(k*PI)+(_landing_y-.7)*k,lerpf(wp.y,lp.y,k))
		plane.rotation_order = EULER_ORDER_XYZ
		plane.rotation = Vector3(0,atan2(lp.x-wp.x,lp.y-wp.y),.3*sin(k*9))
	elif phase in ["ground","wait"]:
		plane.position = Vector3(lp.x,_landing_y,lp.y)
		plane.rotation_order = EULER_ORDER_XYZ
		plane.rotation = Vector3(0,.6,.1)
	elif phase=="flight":
		var f: Dictionary = event["f"]
		var fp := CampusGeometry.to_scene(room,Vector2(f["x"],f["y"]))
		plane.position = Vector3(fp.x,f["h"],fp.y)
		plane.rotation_order = EULER_ORDER_YXZ
		plane.rotation = Vector3(-f["pitch"],atan2(cos(f["yaw"]),sin(f["yaw"])),0)
		if not is_instance_valid(camera):
			_previous = source_camera
			camera = Camera3D.new()
			camera.fov = source_camera.fov
			camera.near = source_camera.near
			camera.far = source_camera.far
			camera.keep_aspect = source_camera.keep_aspect
			add_child(camera)
		camera.make_current()
		var direction := Vector3(cos(f["yaw"]),0,sin(f["yaw"]))
		camera.position = plane.position-direction*.9+Vector3(0,.28,0)
		camera.look_at(to_global(plane.position+direction*2+Vector3(0,sin(f["pitch"])*2,0)))
	if phase!="flight": cancel_camera()
	marker.visible = phase in ["fly", "ground", "wait", "aim"] and is_instance_valid(source_camera)
	if marker.visible:
		var caption := "纸飞机"
		if phase == "wait": caption = "捡起或离开  %d 秒" % ceili(remaining)
		if phase == "aim": caption = "原窗  %d 秒" % ceili(remaining)
		_guide(source_camera, hand.position if phase == "aim" else plane.position, caption)

func cancel_camera() -> void:
	if not is_instance_valid(camera): return
	if camera.is_current() and is_instance_valid(_previous): _previous.make_current()
	camera.queue_free()
	camera = null
	_previous = null

func _exit_tree() -> void:
	cancel_camera()
