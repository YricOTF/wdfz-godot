extends SceneTree
## Fixed-scale head rotations. Uses Godot's imported mesh, UVs, normals and skeleton.
## godot --path . --script res://tools/remodel/approved/inspect_angles.gd -- /path/to/output
const CAST := {"lin":[1.607,-.033],"shen":[1.593,-.030],"qiao":[1.58,-.029],"xu":[1.566,-.01],
	"class_boy":[1.577,-.068],"class_girl":[1.55,-.046],"teacher":[1.596,-.013]}
const ANGLES := [-90,-75,-60,-45,-30,-15,0,15,30,45,60,75,90,180]
const WIDTH := 154
const HEIGHT := 184
const FRAME := .334
var stage := Node3D.new()
var camera := Camera3D.new()
var output: String


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	output = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(output)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = Vector2i(WIDTH * ANGLES.size(), HEIGHT)
	root.add_child(stage)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("303536")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_energy = .68
	env.ambient_light_color = Color.WHITE
	camera.environment = env
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = FRAME
	stage.add_child(camera)
	camera.look_at_from_position(Vector3(0,0,-2), Vector3.ZERO)
	camera.current = true
	for setup: Array in [[Vector3(-38,155,0),.82],[Vector3(-10,-127,0),.34],[Vector3(-32,17,0),.64]]:
		var sun := DirectionalLight3D.new()
		sun.light_energy = setup[1]
		sun.rotation_degrees = setup[0]
		stage.add_child(sun)
	await process_frame
	var sheet := Image.create_empty(WIDTH * ANGLES.size(), HEIGHT * CAST.size(), false, Image.FORMAT_RGB8)
	var row := 0
	for id: String in CAST:
		var actors := Node3D.new()
		stage.add_child(actors)
		var packed := CampusData.actor_scene("cast/" + id)
		for i in ANGLES.size():
			var actor := packed.instantiate() as Node3D
			for mesh: MeshInstance3D in actor.find_children("*", "MeshInstance3D", true, false):
				RenderMaterials.apply_character_palette(mesh.mesh)
			actors.add_child(actor)
			actor.rotation_degrees.y = ANGLES[i]
			actor.position = Vector3((6.5-i) * FRAME * WIDTH / HEIGHT,0,0) - actor.basis * Vector3(0,CAST[id][0],CAST[id][1])
		await process_frame
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		frame.convert(Image.FORMAT_RGB8)
		sheet.blit_rect(frame,Rect2i(Vector2i.ZERO,frame.get_size()),Vector2i(0,row*HEIGHT))
		stage.remove_child(actors)
		actors.free()
		row += 1
	assert(sheet.save_jpg(output.path_join("cast.jpg"),.97) == OK)
	quit()
