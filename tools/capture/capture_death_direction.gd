extends SceneTree
## Runtime archive route, with actual maps, scene assets, settings and physical camera.
## -- --out=/path --from=1 --to=28 --mobile --reduced
const UI := preload("res://game/presentation/ui/game_ui.tscn")
func _initialize() -> void: call_deferred("_run")

func _run() -> void:
	var output := "res://build/previews/death-direction"
	var extras := ""
	var only := PackedStringArray()
	var first := 1
	var last := 28
	var reduced := false
	var mobile := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--extras="): extras = arg.trim_prefix("--extras=")
		if arg.begins_with("--only="): only = arg.trim_prefix("--only=").split(",",false)
		if arg.begins_with("--out="): output = arg.trim_prefix("--out=")
		if arg.begins_with("--from="): first = arg.trim_prefix("--from=").to_int()
		if arg.begins_with("--to="): last = arg.trim_prefix("--to=").to_int()
		if arg == "--reduced": reduced = true
		if arg == "--mobile": mobile = true
	root.size = Vector2i(844,390) if mobile else Vector2i(1280,720)
	root.content_scale_size = root.size
	DirAccess.make_dir_recursive_absolute(output)
	if extras != "": DirAccess.make_dir_recursive_absolute(extras)
	var settings := GameSettings.new("user://capture-death-direction/settings.json")
	settings.set_value("quality",1)
	settings.set_value("reduce_flash",int(reduced))
	settings.set_value("glass",3)
	var ui: GameUI = UI.instantiate()
	root.add_child(ui)
	ui.apply_glass_settings(settings.values)
	await process_frame
	var entries: Array = CampusData.archive().deaths.duplicate()
	entries.append(ArchiveFlow.KNOCK)
	for i in range(first-1,mini(last,entries.size())):
		if not only.is_empty() and not only.has(str(i+1)): continue
		var entry: Dictionary = entries[i]
		var stage := ArchiveStage.new()
		root.add_child(stage)
		var worlds: Array[WorldDefinition] = [load("res://content/worlds/campus/%s.tres" % String(entry.stage))]
		var error := stage.begin(entry,worlds,ui,settings,true,StudentCast.IDS[i%4])
		if not error.is_empty(): push_error(error); quit(1); return
		stage.set_process(false)
		stage._skip.hide()
		var death := stage.death
		var sheet: Dictionary = DeathSceneCatalog.BEATS[death.fx]
		var number := 0
		for beat: String in DeathSceneCatalog.PHASES:
			number += 1
			if (reduced or mobile) and beat != "loss": continue
			var span: Array = sheet[beat]
			death.update(lerpf(span[0],span[1],.63)*death.dur)
			await process_frame
			await RenderingServer.frame_post_draw
			var path := "%s/D%02d-%02d.jpg" % [output,i+1,number]
			var image := root.get_texture().get_image()
			if image.is_empty() or image.save_jpg(path,.85) != OK: push_error(path); quit(1); return
		if extras != "":
			var midpoint := lerpf(sheet.loss[0],sheet.loss[1],.63)*death.dur
			death.reduced_flash = true
			death.update(midpoint)
			await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_jpg("%s/D%02d-reduced.jpg" % [extras,i+1],.86)
			if i+1 in [2,8,15,21,26]:
				root.size = Vector2i(844,390)
				root.content_scale_size = root.size
				death.update(midpoint)
				await process_frame
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_jpg("%s/D%02d-phone.jpg" % [extras,i+1],.86)
				root.size = Vector2i(1280,720)
				root.content_scale_size = root.size
		stage.cancel()
		stage.queue_free()
		await process_frame
		print("CAPTURED D%02d" % (i+1))
	ui.queue_free()
	await process_frame
	CampusData.clear_caches()
	quit()
