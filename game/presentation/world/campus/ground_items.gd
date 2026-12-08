class_name GroundItems
extends Node3D
## Loot and dropped items use their own models and soft contact shadows.
## The focused item lifts slightly. Item models do not block movement.

const SIZE := 0.34
const LIFT := 0.012         # above the floor, clear of z-fighting

var ground_height: Callable
var _data: Array = []
var _models: Array[MeshInstance3D] = []
var _focus := -1
var _falling: MeshInstance3D
var _t := 0.0
static var _shadow_texture: Texture2D
static var _pack_meshes: Dictionary = {}


func _init() -> void:
	name = "GroundItems"
	set_process(false)


func count() -> int:
	return _models.size()


## Rebuild only when the list for this scene actually changed (positions and ids).
func sync(list: Array) -> void:
	if list == _data:
		return
	_data = list.duplicate(true)
	_falling = null
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_models.clear()
	set_process(false)
	_focus = -1
	for i in _data.size():
		_build(i, _data[i])


static func find_unit(entries: Array, id: String, at: Vector3, uid: String) -> int:
	for i in range(entries.size() - 1, -1, -1):
		var e: Dictionary = entries[i]
		if e.id != id or (not uid.is_empty() and e.get("uid", "") != uid): continue
		if Vector3(e.x, e.y, e.z).distance_squared_to(at) < .000001: return i
	return -1


func unit_pose(id: String, at: Vector3, uid: String) -> Transform3D:
	var index := find_unit(_data, id, at, uid)
	return _models[index].global_transform if index >= 0 else Transform3D(Basis.IDENTITY, Vector3.INF)


func fall_from(index: int, release: Transform3D) -> void:
	if index < 0 or index >= _models.size() or not release.origin.is_finite(): return
	var item := _models[index]
	var landed := item.transform
	if item.global_position.distance_squared_to(release.origin) > 6.25: return
	_falling = item
	item.global_transform = release
	var tween := item.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(item, "transform", landed, .20)
	tween.tween_callback(func() -> void:
		if _falling == item: _falling = null)


func _floor_y(x: float, y: float, z: float) -> float:
	if ground_height.is_valid():
		var gy := float(ground_height.call(x, z))
		if is_finite(gy) and absf(gy - y) < 0.35:
			return gy
	return y


func _build(i: int, entry: Dictionary) -> void:
	var holder := Node3D.new()
	holder.name = "Ground_%d_%s" % [i, String(entry["id"])]
	var x := float(entry["x"])
	var z := float(entry["z"])
	var y := float(entry["y"])
	holder.position = Vector3(x, y if entry.has("site") else _floor_y(x, y, z), z)
	# A stable small turn per item so a pile does not look stamped.
	var orientation: String = entry.get("site", "%s:%d" % [entry["id"], i])
	holder.rotation.y = float(entry.get("yaw", float(orientation.hash() % 628) / 100.0))
	add_child(holder)
	var shadow := Sprite3D.new()
	shadow.name = "Shadow"
	shadow.texture = _shadow()
	shadow.axis = Vector3.AXIS_Y
	shadow.pixel_size = SIZE * 1.25 / 64.0
	shadow.modulate = Color(0, 0, 0, 0.55)
	shadow.position.y = LIFT * 0.5
	shadow.shaded = false
	shadow.transparent = true
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(shadow)
	var id := String(entry["id"])
	var art := _pack_model(id) if InventoryModule.is_pack(id) else SchoolObjectModels.make(id)
	art.name = "Art"
	art.position.y = LIFT
	holder.add_child(art)
	if art.mesh != null:
		var bounds := art.mesh.get_aabb()
		if entry.has("site"):
			# A coin or USB stick should still read as a pickup at standing height.
			var width := maxf(bounds.size.x, bounds.size.z)
			art.scale *= clampf(.12 / maxf(width, .01), 1.0, 2.2)
		var size := bounds.size * art.scale
		shadow.scale = Vector3(maxf(.06, size.x) / SIZE, 1.0, maxf(.06, size.z) / SIZE)
	_models.append(art)


static func _pack_model(id: String) -> MeshInstance3D:
	if not _pack_meshes.has(id):
		var large := id == InventoryModule.LARGE_PACK
		var mesh := ArrayMesh.new()
		var cloth := _pack_shell()
		var length := 0.43 if large else 0.31
		var width := 0.31 if large else 0.23
		var color := Color("695340") if large else Color("303d50")
		_pack_surface(mesh, cloth, [[Vector3(width, .135, length), Vector3(0, .072, 0)]], color)
		_pack_surface(mesh, cloth, [[Vector3(width * .84, .038, length * .49), Vector3(0, .124, length * .16)]], color.lightened(.16))
		var trim := BoxMesh.new()
		_pack_surface(mesh, trim, [
			[Vector3(width * .70, .006, .007), Vector3(0, .144, length * .11)],
			[Vector3(.020, .017, length * .71), Vector3(-width * .28, .017, 0)],
			[Vector3(.020, .017, length * .71), Vector3(width * .28, .017, 0)],
			[Vector3(.070, .014, .021), Vector3(0, .039, -length * .48)],
		], Color("242126"))
		_pack_surface(mesh, trim, [[Vector3(.040, .004, .016), Vector3(.028, .144, length * .24)]], Color("aa9983"))
		_pack_meshes[id] = mesh
	var model := MeshInstance3D.new()
	model.mesh = _pack_meshes[id]
	model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return model


## Turn the round stock into a padded shell with a flatter face and rounded corners.
static func _pack_shell() -> ArrayMesh:
	var stock := SphereMesh.new()
	stock.radial_segments = 28
	stock.rings = 14
	var arrays := stock.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in vertices.size():
		var p := vertices[i] * 2.0
		var direction := p.sign()
		var axes := p.abs()
		vertices[i] = .5 * direction * Vector3(pow(axes.x, .51), pow(axes.y, .62), pow(axes.z, .51))
		normals[i] = (direction * Vector3(pow(axes.x, 1.49), pow(axes.y, 1.38), pow(axes.z, 1.49))).normalized()
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	var shell := ArrayMesh.new()
	shell.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return shell


static func _pack_surface(mesh: ArrayMesh, source: Mesh, parts: Array, color: Color) -> void:
	var fabric := StandardMaterial3D.new()
	fabric.albedo_color = color
	fabric.roughness = .97
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for part: Array in parts:
		surface.append_from(source, 0, Transform3D(Basis.from_scale(part[0]), part[1]))
	surface.set_material(fabric)
	surface.commit(mesh)


## Index in the rendered pickup list, or -1 for no focus.
func set_focus(index: int) -> void:
	if _focus == index: return
	if _focus >= 0 and _focus < _models.size() and _models[_focus] != _falling: _models[_focus].position.y = LIFT
	_focus = index
	if _focus >= 0 and _focus < _models.size() and _models[_focus] != _falling: _models[_focus].position.y = LIFT + .016
	set_process(_focus >= 0)


func focus() -> int:
	return _focus


func _process(delta: float) -> void:
	_t += delta
	if _focus >= 0 and _focus < _models.size() and _models[_focus] != _falling:
		_models[_focus].position.y = LIFT + .016 + .003 * sin(_t * 3.2)


static func _shadow() -> Texture2D:
	if _shadow_texture == null:
		var gradient := Gradient.new()
		gradient.set_color(0, Color(1, 1, 1, 1))
		gradient.set_color(1, Color(1, 1, 1, 0))
		var texture := GradientTexture2D.new()
		texture.gradient = gradient
		texture.fill = GradientTexture2D.FILL_RADIAL
		texture.fill_from = Vector2(0.5, 0.5)
		texture.fill_to = Vector2(0.5, 0.0)
		texture.width = 64
		texture.height = 64
		_shadow_texture = texture
	return _shadow_texture
