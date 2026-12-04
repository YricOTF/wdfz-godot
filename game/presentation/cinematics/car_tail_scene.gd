class_name CarTailScene
extends Node3D
## A camera-only epilogue after the driving module has awarded the escape.
var gate := Vector3.ZERO
var cabin: Node3D
var wheel: Node3D
var hands: Array[Node3D] = []
var wiper: Node3D
var mirror: SubViewport
var rear: Camera3D
var env: Environment
var figures: Array[OtherworldFigure] = []


func begin(north_gate: Vector3, world: Node3D) -> void:
	gate = north_gate
	var light := world.lighting as CampusLighting if world is CampusWorld else null
	env = light.env.duplicate() if light and light.env else Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#b9c6cb")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#cbd4d2")
	env.ambient_light_energy = .85
	env.fog_density = .007
	cabin = Node3D.new()
	add_child(cabin)
	RealityWake.ink_box(self,Vector3(8,.07,75),gate + Vector3(0,-.045,-35),Color("#626566"))
	RealityWake.ink_box(self,Vector3(32,.07,4),gate + Vector3(0,-.035,-12),Color("#656969"))
	for side: float in [-1,1]:
		RealityWake.ink_box(self,Vector3(2.2,.12,66),gate+Vector3(side*5.0,-.045,-32),Color("#928d82"))
		for i in 5:
			var pole := gate + Vector3(side*5.5,0,-i*11.5-2.0)
			RealityWake.ink_box(self,Vector3(.085,3.7,.085),pole+Vector3.UP*1.85,Color("#62706f"))
			RealityWake.ink_box(self,Vector3(.62,.09,.18),pole+Vector3(-side*.27,3.68,0),Color("#d7ceab"))
	for i in 9:
		RealityWake.ink_box(self,Vector3(.1,.006,1.5),gate + Vector3(.95,.004,-i*6.),Color("#bbb78e"))
	for i in 4:
		var watcher := OtherworldFigure.make("person",null,i)
		watcher.position = gate + Vector3(-1.4+i*.82,0,1.6)
		add_child(watcher)
		figures.append(watcher)
	RealityWake.ink_box(cabin,Vector3(1.88,.24,.43),Vector3(0,-.34,-.43),Color("#393c3b"))
	wheel = Node3D.new()
	wheel.position = Vector3(-.07,-.215,-.47)
	wheel.rotation.x = 1.02
	cabin.add_child(wheel)
	var ring := TorusMesh.new()
	ring.inner_radius = .164
	ring.outer_radius = .192
	var rim := MeshInstance3D.new()
	rim.mesh = ring
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#302f2a")
	RenderMaterials.set_override(rim,mat)
	wheel.add_child(rim)
	RealityWake.ink_box(wheel,Vector3(.31,.027,.042),Vector3.ZERO,Color("#494c46"))
	for side: float in [-1,1]:
		var hand := HorrorKit.hand({"side":side,"arm":.26,"fade":Vector2(.98,1.),"tone":Color("#c2a08a"),"long":.98})
		hand.position = wheel.position + Vector3(side*.143,.075,.028)
		hand.rotation = Vector3(-.75,side*-.5,side*.56)
		cabin.add_child(hand)
		var skin := StandardMaterial3D.new()
		skin.albedo_color = Color("#b7927a")
		skin.roughness = .88
		HorrorKit.dress(hand,skin)
		RealityWake.ink_box(hand,Vector3(.075,.064,.145),Vector3(0,0,.201),Color("#3b474d"))
		HorrorKit.pose_hand(hand,.76,.06)
		hands.append(hand)
	wiper = Node3D.new()
	wiper.position = Vector3(.07,-.16,-.70)
	cabin.add_child(wiper)
	RealityWake.ink_box(wiper,Vector3(.59,.012,.014),Vector3(.27,0,0),Color("#363936"))
	mirror = SubViewport.new()
	mirror.size = Vector2i(256,96)
	mirror.render_target_update_mode = SubViewport.UPDATE_DISABLED
	mirror.world_3d = get_viewport().world_3d
	add_child(mirror)
	rear = Camera3D.new()
	mirror.add_child(rear)
	rear.fov = 43
	rear.environment = env
	rear.set_cull_mask_value(15,false)
	var plate := RealityWake.ink_box(cabin,Vector3(.39,.144,.015),Vector3(.13,.115,-.63),Color("#333634"))
	var plane := QuadMesh.new()
	plane.size = Vector2(.375,.128)
	var glass := MeshInstance3D.new()
	glass.mesh = plane
	var surface := StandardMaterial3D.new()
	surface.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	surface.albedo_texture = mirror.get_texture()
	surface.uv1_scale = Vector3(-1,1,1)
	RenderMaterials.set_override(glass,surface)
	glass.position.z = .009
	plate.add_child(glass)
	for mesh: GeometryInstance3D in cabin.find_children("*","GeometryInstance3D",true,false):
		mesh.layers = 1 << 14


func apply(t: float, camera: Camera3D, ui: GameUI) -> void:
	cabin.position = gate + Vector3(-1.25,1.18,-8-t*3.0)
	camera.environment = env
	mirror.render_target_update_mode = SubViewport.UPDATE_ALWAYS if t > 1.55 and t < 4.45 else SubViewport.UPDATE_DISABLED
	rear.look_at_from_position(to_global(cabin.position+Vector3.UP*.12),to_global(gate+Vector3.UP*2.15),Vector3.UP)
	var at := to_global(cabin.position)
	var glance := smoothstep(1.7,2.58,t)*(1-smoothstep(3.47,4.21,t))
	var gaze := Vector3(0,0,-2).lerp(Vector3(.13,.115,-.63),glance)
	gaze = gaze.lerp(wheel.position,smoothstep(3.85,4.65,t))
	camera.look_at_from_position(at,at+gaze,Vector3.UP)
	wiper.rotation.z = PI*.72*sin(PI*smoothstep(2,3.45,t))
	for node: GeometryInstance3D in wheel.get_children(): node.transparency = smoothstep(4.35,5.74,t)
	ui.set_normal_world(smoothstep(0,1.75,t))
	ui.cut_caption("")
	ui.cut_fade(smoothstep(5.70,6,t))
