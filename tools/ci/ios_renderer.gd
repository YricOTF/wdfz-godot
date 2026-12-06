extends SceneTree
## Run with --main-pack on the game data extracted from the finished device IPA.

const SAMPLE := "巡察者在教学楼钟楼碰到闸机，攥紧钥匙。"


func _initialize() -> void:
	var expected := {
		"rendering/rendering_device/driver.ios": "metal",
		"rendering/renderer/rendering_method.mobile": "mobile",
		"rendering/rendering_device/fallback_to_vulkan.ios": false,
		"rendering/rendering_device/fallback_to_opengl3": false,
		"display/window/stretch/mode": "canvas_items",
		"display/window/stretch/aspect.ios": "keep",
		"gui/theme/custom_font": "res://content/fonts/campus-sc.res",
	}
	for key: String in expected:
		if ProjectSettings.get_setting(key) != expected[key]:
			printerr("Unexpected packed iOS setting: ", key, " = ", ProjectSettings.get_setting(key))
			quit(1)
			return
	var face := load("res://content/fonts/campus-sc.res") as FontFile
	if face == null or face.data.slice(0, 4).get_string_from_ascii() != "OTTO" or not _shapes_chinese(face):
		printerr("The packaged OpenType Chinese face could not shape the sample")
		quit(1)
		return
	for font in [GameUI.BASE_THEME.default_font, GameUI.BASE_THEME.get_font("font", "HeadingLabel")]:
		if not font is FontVariation or font.base_font != face or not _shapes_chinese(font):
			printerr("The packed iOS theme must use the bundled face for both font roles")
			quit(1)
			return
	# These spans are the authored v0.7.2 stock. Also check that the later
	# D01 colour atlas did not survive the export overlay.
	var model_spans := {"A01": .96, "D01": 1.2, "E01": .54}
	for id: String in model_spans:
		var material := ReferenceFinishes.material(id, 0)
		if material == null or material.albedo_texture == null or not is_equal_approx(float(material.get_meta("reference_span_m")), model_spans[id]):
			printerr("The modeled material did not load from the IPA: ", id)
			quit(1)
			return
	if ResourceLoader.exists("res://assets/campus/finishes/maps/D01_detail.png"):
		printerr("A later image atlas survived the modeled material export")
		quit(1)
		return
	print("IPA RENDERER SETTINGS: metal / mobile")
	print("IPA PACKED PRESENTATION: bundled Chinese face and modeled finishes")
	if "--verify-metal-frame" in OS.get_cmdline_user_args():
		_render_frame.call_deferred()
	else:
		quit(0)


func _shapes_chinese(font: Font) -> bool:
	var line := TextLine.new()
	line.add_string(SAMPLE, font, 26)
	var glyphs := TextServerManager.get_primary_interface().shaped_text_get_glyphs(line.get_rid())
	return glyphs.size() == SAMPLE.length() and glyphs.all(func(glyph: Dictionary) -> bool:
		return glyph.index != 0 and glyph.font_rid.is_valid())


func _render_frame() -> void:
	if RenderingServer.get_current_rendering_driver_name() != "metal" or RenderingServer.get_current_rendering_method() != "mobile" or RenderingServer.get_rendering_device() == null:
		printerr("No active native Metal Mobile rendering device")
		quit(1)
		return
	GameUI.configure_apple_canvas(root)
	root.transparent_bg = false
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position.z = 3
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.make_current()
	var surface := StandardMaterial3D.new()
	surface.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	surface.albedo_color = Color.RED
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	box.material_override = surface
	root.add_child(box)
	var heading := Label.new()
	heading.theme = GameUI.BASE_THEME
	heading.theme_type_variation = &"HeadingLabel"
	heading.text = "继续游戏"
	heading.position = Vector2(24, 20)
	heading.add_theme_font_size_override("font_size", 46)
	heading.add_theme_color_override("font_color", Color.GREEN)
	root.add_child(heading)
	var body := RichTextLabel.new()
	body.theme = GameUI.BASE_THEME
	body.text = SAMPLE
	body.position = Vector2(24, 420)
	body.size = Vector2(900, 110)
	body.add_theme_font_size_override("normal_font_size", 38)
	body.add_theme_color_override("default_color", Color.CYAN)
	root.add_child(body)
	var cut := CutScreen.new()
	cut.setup("log", 320, 120)
	var fonts: Array[Font] = [heading.get_theme_font("font"), body.get_theme_font("normal_font"), cut._mono, cut._bold_mono]
	cut.free()
	if not fonts.all(_shapes_chinese):
		printerr("A themed label or cutscene lacks the bundled Chinese face")
		quit(1)
		return
	# Wide iPhone and 4:3 iPad ratios, scaled down for the Mac runner.
	for screen in [Vector2i(780, 360), Vector2i(640, 480)]:
		root.size = screen
		for i in 5: await process_frame
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		var scale := root.get_final_transform().get_scale()
		if not scale.is_equal_approx(Vector2.ONE * scale.x) or root.get_visible_rect().size != Vector2(GameUI.LANDSCAPE_CANVAS) or not _has_square_and_text(frame):
			printerr("Apple landscape frame failed at window size ", root.size, " scale ", scale)
			quit(1)
			return
		print("IPA METAL UI: landscape square and Chinese text at ", screen)
	print("IPA METAL FRAME: passed")
	quit(0)


func _has_square_and_text(frame: Image) -> bool:
	if frame == null or frame.is_empty(): return false
	var red := Rect2i()
	var heading_pixels := 0
	var body_pixels := 0
	for y in frame.get_height():
		for x in frame.get_width():
			var pixel := frame.get_pixel(x, y)
			if pixel.r > .4 and pixel.r > 2.0 * maxf(pixel.g, pixel.b):
				red = red.merge(Rect2i(x, y, 1, 1)) if red.has_area() else Rect2i(x, y, 1, 1)
			elif pixel.g > .5 and pixel.r < .2:
				if pixel.b < .2: heading_pixels += 1
				elif pixel.b > .5: body_pixels += 1
	return red.size.x > 24 and absi(red.size.x - red.size.y) <= 2 and heading_pixels > 36 and body_pixels > 36
