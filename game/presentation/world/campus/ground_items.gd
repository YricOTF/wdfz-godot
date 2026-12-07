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
	holder.rotation.y = float(orientation.hash() % 628) / 100.0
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
	var art := SchoolObjectModels.make(String(entry["id"]))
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
