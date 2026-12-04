extends SceneTree
## Photograph the actual bridge thresholds and garage landing used by the resident world.
## Pass an optional baked scene (out_2.scn) to reuse the exact package asset.

const DEST := "res://pictures/校园地图重构/"
var viewport: SubViewport
var camera: Camera3D
var lighting: CampusLighting
var space: CampusSpace
var stage: Node3D
var facades: Dictionary
const DETAIL_IDS := ["admin1", "link1_1", "lab1", "stair_garage", "garage1"]


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Campus photographs need a rendering display")
		quit(1)
		return
	viewport = SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d = Viewport.MSAA_2X
	root.add_child(viewport)
	stage = Node3D.new()
	viewport.add_child(stage)
	space = CampusSpace.new(CampusData.rooms(), CampusData.layout("out"), CampusData.campus())
	var args := OS.get_cmdline_user_args()
	var exterior := _model("out") if args.is_empty() else CampusWorld.BakedExterior.restore(ResourceLoader.load(args[0],"PackedScene"))
	if exterior == null:
		push_error("Exterior was unavailable")
		quit(1)
		return
	stage.add_child(exterior)
	facades = exterior.get_meta("facades", {})
	camera = Camera3D.new()
	camera.fov = 68
	camera.far = 385
	stage.add_child(camera)
	camera.current = true
	lighting = CampusLighting.new()
	stage.add_child(lighting)
	lighting.setup("out", null, exterior, 0)
	for id: String in DETAIL_IDS:
		var region := _model(id)
		stage.add_child(region)
		region.transform = space.frame(id)
	var bridge := space.frame("link1_1")
	var half_length := space.local_bounds("link1_1").size.y / 2
	await _shot("11-行政楼一楼连廊门槛.jpg", bridge * Vector3(.12, 1.62, -half_length-1.25), bridge * Vector3(.12,1.45,half_length-2.0))
	var shaft := space.frame("stair_garage")
	var street := -shaft.origin.y
	await _shot("12-地下车库人行入口.jpg",shaft * Vector3(-1.8,street+1.67,-8.1),shaft * Vector3(.25,street+.76,-1.75))
	viewport.queue_free()
	await process_frame
	quit()


func _model(id: String) -> Node3D:
	var world := CampusWorld.new()
	world.scene_id = id
	world.resident = true
	world.streamed_detail = not CampusResident.permanent_model(id)
	world.space = space
	world.layout = CampusData.layout(id)
	var model := world._prepare_visual(2, CampusData.instantiate_model(id,2))
	world.free()
	return model


func _shot(name: String, eye: Vector3, subject: Vector3) -> void:
	# Street views retain facades; the occupied detailed room hides its own outside skin.
	for id: String in DETAIL_IDS:
		if not facades.has(id) or id.begins_with("stair_"): continue
		var local := space.frame(id).affine_inverse() * eye
		facades[id].visible = local.y < 0 or local.y >= space.floor_height(id) or not space.local_bounds(id).has_point(Vector2(local.x, local.z))
	camera.position = eye
	camera.look_at(subject, Vector3.UP)
	for frame in 9:
		lighting.update(.15, 925.0, camera)
		await process_frame
	await RenderingServer.frame_post_draw
	var photo := viewport.get_texture().get_image()
	photo.convert(Image.FORMAT_RGB8)
	if photo.save_jpg(DEST.path_join(name), .94) != OK:
		push_error("Could not save campus photograph " + name)
	print("Photographed ", name)
