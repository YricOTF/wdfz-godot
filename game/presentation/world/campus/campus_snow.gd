extends Node3D
## One exposed-ground mesh and one camera-centred GPU flurry. Coordinates are
## metres in the outdoor region, so walking, saving and re-entering do not
## move snow patches or restart the storm.
const COVER := preload("res://game/presentation/world/campus/snow_cover.gdshader")
const FLAKES := preload("res://game/presentation/world/campus/snowfall.gdshader")
const DENSITY := [1200, 2100, 3300, 4500, 5600]
const SCALE := 4.0 # Four mask samples per metre.
var ground: MeshInstance3D
var air: MultiMeshInstance3D
var snow: ShaderMaterial
var wind: ShaderMaterial


static func mask(layout: Dictionary) -> Image:
	var b: Dictionary = layout.bound
	var image := Image.create(ceili(b.x1 * SCALE), ceili(b.z1 * SCALE), false, Image.FORMAT_R8)
	image.fill(Color.WHITE)
	var metres := float(layout.SC) * float(layout.U2M)
	for road: Array in layout.roads:
		var area := Rect2(road[0],road[1],road[2]-road[0],road[3]-road[1]).abs()
		_paint(image,area,metres,.74)
	for o: Dictionary in layout.objects:
		if o.k not in ["roof","link","passage"] and o.id != "pavilion": continue
		var area := Rect2(o.x,o.y,o.w,o.h)
		if o.get("open1f",false): area.size.y += 12.0
		if o.id == "shed": area = area.grow(3.0)
		_paint(image,area,metres,0.0)
	return image


static func _paint(image: Image, area: Rect2, metres: float, red: float) -> void:
	var a := (area.position * metres * SCALE).floor()
	var b := (area.end * metres * SCALE).ceil()
	image.fill_rect(Rect2i(a,b-a).intersection(Rect2i(Vector2i.ZERO,image.get_size())),Color(red,0,0))


func _surface(tool: SurfaceTool, x0: float, z0: float, x1: float, z1: float, level: float) -> void:
	var a := Vector3(x0,level,z0)
	var b := Vector3(x1,level,z0)
	var c := Vector3(x1,level,z1)
	var d := Vector3(x0,level,z1)
	for point: Vector3 in [a,b,c,a,c,d]:
		tool.set_normal(Vector3.UP)
		tool.add_vertex(point)


func build(layout: Dictionary) -> void:
	name = "CampusSnow"
	var image := mask(layout)
	var map := ImageTexture.create_from_image(image)
	var extent := Vector2(image.get_size()) / SCALE
	snow = ShaderMaterial.new()
	snow.shader = COVER
	wind = ShaderMaterial.new()
	wind.shader = FLAKES
	for material: ShaderMaterial in [snow,wind]:
		material.set_shader_parameter("shelter",map)
		material.set_shader_parameter("extent",extent)
	var b: Dictionary = layout.bound
	var t: Dictionary = layout.terrace
	var stairs: Dictionary = t.stairs
	var geometry := SurfaceTool.new()
	geometry.begin(Mesh.PRIMITIVE_TRIANGLES)
	_surface(geometry,b.x0,b.z0,b.x1,t.edge_z,0.0)
	_surface(geometry,b.x0,t.edge_z,b.x1,b.z1,t.height)
	var count := int(stairs.risers)
	var step := float(stairs.z1 - stairs.z0) / count
	for i in count:
		var z := float(stairs.z0) + step*i
		_surface(geometry,stairs.x0,z,stairs.x1,z+step,float(t.height)*(i+1)/count)
	ground = MeshInstance3D.new()
	ground.mesh = geometry.commit()
	ground.material_override = snow
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = QuadMesh.new()
	batch.instance_count = DENSITY.back()
	batch.custom_aabb = AABB(Vector3(-18,-10,-18),Vector3(36,20,36))
	# The vertex shader uses the instance index, no per-frame CPU transforms.
	air = MultiMeshInstance3D.new()
	air.multimesh = batch
	air.material_override = wind
	air.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(air)


func update_snow(camera: Vector3, level: Vector2, quality: int) -> void:
	visible = level.x > .001 or level.y > .001
	if not visible: return
	ground.visible = level.y > .001
	snow.set_shader_parameter("settled",level.y)
	air.visible = level.x > .001
	if air.visible:
		air.position = camera
		var limit := int(DENSITY[clampi(quality,0,4)])
		air.multimesh.visible_instance_count = ceili(limit * level.x)
		wind.set_shader_parameter("eye",camera)
		wind.set_shader_parameter("strength",level.x)
