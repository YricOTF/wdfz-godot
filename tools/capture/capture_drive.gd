extends SceneTree
## Capture the first-person highway from the same camera used in the game.
## godot --path . --script res://tools/capture/capture_drive.gd
## Add -- --compact for an 844x390 landscape capture. Output: build/previews/drive/

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var compact := "--compact" in OS.get_cmdline_user_args()
	root.size = Vector2i(844, 390) if compact else Vector2i(1280, 720)
	var view := CarChaseView.new()
	root.add_child(view)
	view.camera.make_current()
	var output := "res://build/previews/drive".path_join(RenderingServer.get_current_rendering_method())
	if compact: output = output.path_join("compact")
	DirAccess.make_dir_recursive_absolute(output)
	for spec: Array in [
		["01-highway", 41.0, 0.0, 38.0, 0, 0],
		["02-blank-sign", 119.0, 1.4, 35.0, 0, 0],
		["03-signs", 331.0, 0.25, 54.0, 1, 0],
		["04-mirror-far", 209.0, 0.0, 12.0, 0, -1],
		["05-mirror-near", 209.0, 0.0, 74.0, 0, -1],
		["06-wrong-ramp", 224.0, 0.0, 63.0, 0, 1],
	]:
		var d := CarChaseRules.new_state()
		d.merge({"distance": spec[1], "x": spec[2], "pursuit": spec[3], "nextFork": spec[4],
			"branch": spec[5], "speed": 24.0}, true)
		view.update(d)
		view.camera.rotation.y = CarChaseView.heading(d)
		for i in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(output.path_join("%s.png" % spec[0]))
	quit()
