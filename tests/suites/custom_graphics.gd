extends "res://tests/support/test_suite.gd"


func test_storage() -> void:
	for q in 5:
		var migrated:=GameSettings.normalize({"quality":q})
		check(migrated.quality==q and GraphicsProfile.from_values(migrated)==GraphicsProfile.preset(q),"legacy preset %d expands into its original independent parameters" % q)
	check(GameSettings.normalize({})==GameSettings.DEFAULTS,"new defaults match the original 精细 preset")
	var path:=_test_path.get_base_dir()+"/custom-graphics/settings.json"
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	FileAccess.open(path,FileAccess.WRITE).store_string(JSON.stringify({"version":1,"values":{"quality":3,"mouse":125}}))
	var settings:=GameSettings.new(path)
	settings.load_file()
	check(settings.get_int("model_detail")==3 and settings.get_int("msaa")==1 and settings.get_int("mouse")==125,"v1 file migration preserves quality and comfort")
	settings.set_value("fps_limit",93)
	settings.set_value("vsync",0)
	settings.set_value("render_scale",85)
	settings.set_value("model_detail",0)
	settings.set_value("lighting_detail",4)
	check(settings.get_int("quality")==GraphicsProfile.CUSTOM and settings.get_int("model_detail")==0 and settings.get_int("lighting_detail")==4,"custom graphics separate models from lighting")
	settings.save_file()
	var loaded:=GameSettings.new(path)
	loaded.load_file()
	check(same_json(loaded.values,settings.values),"all custom values and frame pacing survive reload")
	settings.set_value("quality",1)
	check(settings.graphics()==GraphicsProfile.preset(1) and settings.get_int("fps_limit")==93 and settings.get_int("vsync")==0,"preset selection replaces graphics while retaining the frame cap and VSync")
	settings.set_value("quality",GraphicsProfile.CUSTOM)
	check(settings.graphics()==GraphicsProfile.preset(1),"selecting custom preserves the current graphics values")
	var invalid:=GameSettings.normalize({"quality":5,"render_scale":999,"fps_limit":1,"msaa":9,"model_detail":-1,"ssao":INF,"glow":NAN,"bogus":12})
	check(invalid.render_scale==100 and invalid.fps_limit==20 and invalid.msaa==0 and invalid.model_detail==2 and not invalid.has("ssao") and not invalid.has("glow") and not invalid.has("bogus"),"graphics values reject nonfinite numbers and clamp unsafe or invalid input")
	check(GameSettings.normalize({"fps_limit":0}).fps_limit==0,"zero remains an unlimited frame cap")
	var touch:=GameSettings.new(path+"-fresh","Android")
	touch.load_file(true)
	check(touch.graphics()==GraphicsProfile.preset(0,"Android") and touch.get_int("full_screen")==1,"fresh touch profiles expand 流畅 and retain Android fullscreen")

	FileAccess.open(path,FileAccess.WRITE).store_string(JSON.stringify({"version":3,"values":{"quality":4,"msaa":3,"fps_limit":0,"shadow_resolution":3,"glow":1,"volumetric_fog":1}}))
	loaded.load_file()
	check(loaded.graphics()==GraphicsProfile.preset(4) and loaded.get_int("fps_limit")==60 and not loaded.values.has("glow"), "v3 high preset adopts its replacement and the 60 FPS default")
	loaded.set_value("fps_limit",0)
	loaded.save_file()
	loaded.load_file()
	check(loaded.get_int("fps_limit")==0, "an explicit unlimited choice made after migration survives reload")
	FileAccess.open(path,FileAccess.WRITE).store_string(JSON.stringify({"version":3,"values":{"quality":5,"msaa":3,"model_detail":4,"render_scale":150,"fps_limit":90,"shadow_resolution":3,"volumetric_fog":1,"mouse":140}}))
	loaded.load_file()
	check(loaded.get_int("msaa")==1 and loaded.get_int("model_detail")==3 and loaded.get_int("render_scale")==100 and loaded.get_int("shadow_resolution")==2 and loaded.get_int("fps_limit")==90 and loaded.get_int("mouse")==140,
		"legacy custom values are capped while explicit FPS and controls are preserved")


func test_low_preset_migration() -> void:
	var path := _test_path.get_base_dir() + "/low-v4-settings.json"
	var previous := GraphicsProfile.preset(0).merged({"quality":0, "render_budget":0, "upscaler":1, "fps_limit":0, "vsync":0}, true)
	for platform_name in ["Windows", "Android", "iOS"]:
		FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify({"version":4, "values":previous}))
		var settings := GameSettings.new(path, platform_name)
		settings.load_file()
		var desktop: bool = platform_name == "Windows"
		var pixels := RenderQuality.resolution(Vector2i(1280, 720), settings.graphics())
		check(settings.get_int("quality") == 0 and pixels.size == (Vector2i(640,360) if desktop else Vector2i(853,480))
			and settings.get_int("upscaler") == 0 and settings.get_int("fps_limit") == 0 and settings.get_int("vsync") == 0,
			"%s migrates the low preset without changing explicit frame pacing" % platform_name)
		settings.save_file()
		settings.load_file()
		check(settings.get_int("quality") == 0, "the new low preset stays selected after saving on %s" % platform_name)
	previous.quality = GraphicsProfile.CUSTOM
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify({"version":4, "values":previous}))
	var custom := GameSettings.new(path, "Windows")
	custom.load_file()
	check(custom.get_int("quality") == GraphicsProfile.CUSTOM and custom.get_int("render_budget") == 0 and custom.get_int("upscaler") == 1,
		"a saved custom 480p FSR profile keeps both choices")


func test_render_controls() -> void:
	var vp:=SubViewport.new()
	root.add_child(vp)
	var options:=GraphicsProfile.preset(0)
	options.render_budget=5
	options.upscaler=1
	options.render_scale=85
	options.msaa=1
	options.shadow_resolution=1
	options.lod_detail=2
	options.fxaa=1
	RenderQuality.apply(vp,0,RenderingServer.get_current_rendering_method()=="mobile",options)
	check(is_equal_approx(vp.scaling_3d_scale,.85) and vp.msaa_3d==Viewport.MSAA_2X and vp.positional_shadow_atlas_size==1024 and vp.mesh_lod_threshold==1.0,"resolution, AA, shadow atlas and LOD are independent of the preset")
	check(vp.scaling_3d_mode==(Viewport.SCALING_3D_MODE_BILINEAR if RenderingServer.get_current_rendering_method()=="mobile" else Viewport.SCALING_3D_MODE_FSR) and vp.screen_space_aa==Viewport.SCREEN_SPACE_AA_DISABLED,"FSR works below native resolution and FXAA does not stack with MSAA")
	options.msaa=0
	RenderQuality.apply(vp,0,true,options)
	check(vp.scaling_3d_mode==Viewport.SCALING_3D_MODE_BILINEAR and vp.screen_space_aa==Viewport.SCREEN_SPACE_AA_DISABLED,"Mobile keeps supported scaling and the FXAA workaround")
	var light:=CampusLighting.new()
	root.add_child(light)
	light.options=options
	light.setup("teach1",CampusData.layout("teach1"),null,0)
	var camera:=Camera3D.new()
	root.add_child(camera)
	options.sun_shadows=1
	options.lamp_shadows=2 # an old caller cannot restore the retired effect
	options.ssao=3
	options.glow=1
	options.volumetric_fog=1
	light.options=options
	var old_mobile:=CampusLighting.mobile_renderer
	var actual_mobile:=RenderingServer.get_current_rendering_method()=="mobile"
	CampusLighting.mobile_renderer=actual_mobile
	light.apply_quality(camera)
	light.update(0,700,camera)
	light._select_local_lights(camera)
	check(light.sun_light.shadow_enabled and light.shadow_lamps()==0 and not light.env.ssao_enabled and not light.env.glow_enabled and not light.env.volumetric_fog_enabled,"legacy custom flags cannot restore retired passes or omni shadows")
	CampusLighting.mobile_renderer=true
	light.apply_quality(camera)
	check(not light.env.ssao_enabled and not light.env.glow_enabled and not light.env.volumetric_fog_enabled,"both renderers use the same bounded effect policy")
	options.shadow_resolution=0
	light.options=options
	light.apply_quality(camera)
	check(light.shadow_lamps()==0 and light.sun_light.shadow_enabled,"disabling positional shadows does not disable the independently selected sun shadow")
	CampusLighting.mobile_renderer=old_mobile
	var post:=ScenePost.new()
	post.quality=0
	post.render_options=options.merged({"post_detail":1,"bloom":23,"grain_strength":35},true)
	post.tick(0)
	var mat:=post.material as ShaderMaterial
	check(not mat.get_shader_parameter("lite") and is_equal_approx(mat.get_shader_parameter("grain"),.35),"post precision and grain strength do not follow model detail")
	post.free()
	light.queue_free()
	camera.queue_free()
	vp.queue_free()
	await _frames(1)


func test_app() -> void:
	var old_cap:=Engine.max_fps
	var physics_rate:=Engine.physics_ticks_per_second
	var time_scale:=Engine.time_scale
	var app: GameApp=APP.instantiate()
	app.saves=SaveStore.new(_test_path.get_base_dir()+"/custom-graphics-app/slot.json")
	app.settings=GameSettings.new(app.saves.side_path("settings.json"))
	root.add_child(app)
	app.start_new_game("hard","none")
	if app._opening_cut!=null and app._opening_cut.on: app._opening_cut.end(true)
	else: app.ui._end_opening(true)
	app.set_process(false)
	app.set_physics_process(false)
	app.player.set_physics_process(false)
	app.debug_flow.set_process(false)
	var saved:=app.session.capture(app.player.capture_pose()).duplicate(true)
	var world:=app._campus_world()
	var collision:=world.get_node("Collision").get_instance_id()
	var previous := world.get_node("Model").get_instance_id()
	var old_tier := world.visual_tier
	app._setting_changed("model_detail",0)
	if world.resident and app.router.resident.nearby_visuals and not CampusStream.uses_dummy_renderer() and old_tier != 0:
		check(world.visual_tier == old_tier and world.get_node("Model").get_instance_id() == previous,
			"a tier change leaves the mounted model intact during background loading")
		var deadline := Time.get_ticks_msec() + 30000
		while world.visual_tier != 0 and Time.get_ticks_msec() < deadline: await _frames(1)
		check(world.visual_tier == 0 and world.get_node("Model").get_instance_id() != previous,
			"the resident replaces the current room after preparation")
	var model:=world.get_node("Model").get_instance_id()
	app._setting_changed("lighting_detail",3)
	var contact_shadows := RenderingServer.get_current_rendering_method() == "forward_plus" and not CampusLighting.mobile_renderer
	app._setting_changed("ssao",0)
	app._setting_changed("render_scale",80)
	app._setting_changed("lamp_shadows",0)
	app._setting_changed("torch_shadows",0)
	check(world.visual_tier==0 and world.material_quality()==3 and world.get_node("Model").get_instance_id()==model,"lighting, post and resolution edits retain the independently chosen model")
	check(world.get_node("Collision").get_instance_id()==collision and same_json(saved,app.session.capture(app.player.capture_pose())),"graphics editing preserves physics, player pose and the complete gameplay snapshot")
	check(world.lighting.env.ssao_enabled == contact_shadows and not app.player.camera.get_node("Torch").shadow_enabled and is_equal_approx(root.scaling_3d_scale,.8),"custom preferences reach the live environment, torch and viewport")
	app._setting_changed("fps_limit",93)
	app._setting_changed("vsync",0)
	check(Engine.max_fps==93 and Engine.physics_ticks_per_second==physics_rate and Engine.time_scale==time_scale and world.get_node("Model").get_instance_id()==model and same_json(saved,app.session.capture(app.player.capture_pose())),"a frame-cap change preserves simulation rate, graphics and gameplay")
	app.travel("lab1",app.campus().default_spawn("lab1"),false)
	world=app._campus_world()
	check(world.visual_tier==0 and world.render_options.lighting_detail==3 and world.lighting.env.ssao_enabled == contact_shadows and world.anomaly_fx.particle_quality==2,"new worlds inherit the complete custom configuration before building")
	var live:=app.anomaly().capture().duplicate(true)
	var fake:={"active":true,"id":"rain","data":{},"t":1.0}
	world.anomaly_fx.update(0,fake,world.layout,"lab1",Vector3.ZERO,Vector2.RIGHT)
	app._setting_changed("particle_detail",0)
	world.anomaly_fx.update(0,fake,world.layout,"lab1",Vector3.ZERO,Vector2.RIGHT)
	check(world.anomaly_fx._extra.rain._seeds.size()==WeatherFx.RAIN_COUNTS[0] and same_json(live,app.anomaly().capture()),"live particle changes rebuild presentation without changing the anomaly module")
	app.return_to_menu()
	var menu_camera := app.get_viewport().get_camera_3d()
	var stage:=ArchiveStage.new()
	app.add_child(stage)
	var replay_error:=stage.begin({"stage":"lab1","fx":"vignette"},app.router.worlds,app.ui,app.settings,true)
	var replay_world:=stage.router.world_instance() as CampusWorld
	check(replay_error.is_empty() and replay_world.render_options==app.settings.graphics() and replay_world.lighting.env.ssao_enabled == contact_shadows and not stage.player.camera.get_node("Torch").shadow_enabled,"isolated archive replay inherits custom rendering and torch preferences")
	check(stage.on and is_instance_valid(stage.death) and stage.death.fx=="vignette" and is_equal_approx(stage.duration,ArchiveStage.seconds_for({"fx":"vignette"})),"a legacy effect-only descriptor starts the full onsite film")
	stage.cancel()
	check(not stage.on and app.ui.menu.visible and app.get_viewport().get_camera_3d()==menu_camera,"cancelling the direct preview restores its caller's menu and camera")
	stage.queue_free()
	app.ui.set_mode("menu")
	app._setting_changed("quality",2)
	check(app.settings.graphics()==GraphicsProfile.preset(2) and Engine.max_fps==93,"returning to a preset preserves the user's frame cap")
	app._setting_changed("fps_limit",0)
	app._setting_changed("vsync",1)
	app.queue_free()
	await _frames(2)
	Engine.max_fps=old_cap


func test_panel() -> void:
	var old_size:=root.size
	var old_cap:=Engine.max_fps
	var app: GameApp=APP.instantiate()
	app.saves=SaveStore.new(_test_path.get_base_dir()+"/custom-graphics-ui/slot.json")
	app.settings=GameSettings.new(app.saves.side_path("settings.json"))
	root.add_child(app)
	app.ui.settings_requested.emit()
	var panel:=app.ui.settings_panel
	for section in ["显示","细节","光影","后期"]:
		panel.select_graphics_section(section)
		check(panel._graphics_boxes[section].visible,"graphics section %s is available" % section)
	panel.select_graphics_section("显示")
	var spin: SpinBox=panel.controls.fps_limit
	var spin_id:=spin.get_instance_id()
	spin.value=77
	check(app.settings.get_int("fps_limit")==77 and Engine.max_fps==77 and panel.controls.fps_limit.get_instance_id()==spin_id,"numeric FPS entry applies and preserves its editing widget")
	panel.find_child("Fps_0",true,false).pressed.emit()
	check(Engine.max_fps==0 and app.settings.get_int("fps_limit")==0,"the unlimited shortcut clears the cap")
	panel.select_graphics_section("细节")
	panel.controls.render_scale.value=85
	check(app.settings.get_int("quality")==5 and panel.controls.quality[5].button_pressed,"an individual control selects the custom indicator")
	panel.mobile_renderer=true
	panel.set_values(app.settings.values)
	check(not panel.controls.has("glow") and not panel.controls.has("ssao") and panel.controls.upscaler[1].disabled,"retired effects are absent and Mobile disables unsupported FSR")
	panel.mobile_renderer=RenderingServer.get_current_rendering_method()=="mobile"
	for size in [Vector2i(960,540),Vector2i(1280,800),Vector2i(2340,1080)]:
		root.size=size
		app._setting_changed("text",150)
		await _frames(3)
		for section: String in panel._graphics_buttons:
			check(panel.scroll.get_global_rect().size.x>=panel._graphics_buttons[section].get_global_rect().size.x,"graphics tabs fit landscape %s with enlarged text" % size)
		check(root.get_visible_rect().encloses(panel.shell.get_global_rect()) and root.get_visible_rect().encloses(panel._close.get_global_rect()),"settings and Done remain reachable at %s" % size)
	app._setting_changed("text",100)
	app._setting_changed("quality",2)
	app.queue_free()
	await _frames(2)
	root.size=old_size
	Engine.max_fps=old_cap
