class_name LootFixtures
extends RefCounted
## The same exported handles and leaf shapes drive the local view and LAN authority.

var _sites: Array
var _opened := {}
var _leaves := {}
var _model_parts := {}


func _init(layout: Dictionary) -> void:
	_sites = layout.get("loot_sites", [])


func build_collision(body: StaticBody3D) -> void:
	for site: Dictionary in _sites:
		if not site.has("handle"): continue
		var leaves: Array = []
		for part: Dictionary in site.parts:
			var shapes: Array[CollisionShape3D] = []
			var bounds: Array = part.bounds
			var box := BoxShape3D.new()
			box.size = CampusLoot.point(bounds.slice(3))
			for opened: bool in [false, true]:
				var node := CollisionShape3D.new()
				node.shape = box
				node.transform = _pose(part, opened) * Transform3D(Basis.IDENTITY, CampusLoot.point(bounds))
				node.disabled = opened != _opened.has(site.id)
				body.add_child(node)
				shapes.append(node)
			leaves.append(shapes)
		_leaves[site.id] = leaves


func bind_model(model: Node3D) -> void:
	_model_parts.clear()
	for holder: Node3D in model.get_children():
		var extras: Dictionary = holder.get_meta("extras", {})
		if extras.has("loot_part"): _model_parts[extras.loot_part] = holder
	for site: Dictionary in _sites:
		_set_parts(site, _opened.has(site.id), false)


func add_signs(parent: Node3D) -> void:
	for site: Dictionary in _sites:
		if not site.has("sign"): continue
		var label := Label3D.new()
		label.text = site.label
		label.position = CampusLoot.point(site.sign)
		label.rotation.y = float(site.yaw)
		label.font_size = 32
		label.outline_size = 2
		label.pixel_size = .003
		label.modulate = Color("e2e4cf")
		parent.add_child(label)


func apply(opened: Dictionary, animate: bool = true) -> void:
	for site: Dictionary in _sites:
		if not site.has("handle"): continue
		var open := opened.has(site.id)
		if open == _opened.has(site.id): continue
		if open: _opened[site.id] = true
		else: _opened.erase(site.id)
		for shapes: Array in _leaves.get(site.id, []):
			shapes[0].set_deferred("disabled", open)
			shapes[1].set_deferred("disabled", not open)
		_set_parts(site, open, animate)


func target(feet: Vector3, eye: Vector3, look: Vector3, visible: Callable) -> Dictionary:
	var best := {}
	var angle := .24
	for site: Dictionary in _sites:
		if not site.has("handle"): continue
		var opened := _opened.has(site.id)
		var stand := CampusLoot.point(site.stand)
		if Vector2(feet.x - stand.x, feet.z - stand.z).length() > .62 or absf(feet.y - stand.y) > .35: continue
		var handle := handle_position(site, opened)
		var to_handle := handle - eye
		var aim := look.angle_to(to_handle)
		if aim >= angle or not clear_to_move(site, feet) or not visible.call(eye, handle): continue
		angle = aim
		best = site
	return best


static func handle_position(site: Dictionary, opened: bool) -> Vector3:
	var handle := CampusLoot.point(site.handle)
	if not opened: return handle
	# The authored handle is in closed coordinates. Move it with the leaf
	# nearest its original position (or the only part of a sliding drawer).
	var moved := handle
	var distance := INF
	for part: Dictionary in site.parts:
		var closed := _pose(part, false)
		var contact := closed.affine_inverse() * handle
		var candidate := CampusLoot.point(part.bounds)
		var gap := contact.distance_squared_to(candidate)
		if gap < distance:
			distance = gap
			var open_pose := _pose(part, true)
			var stand := open_pose.affine_inverse() * CampusLoot.point(site.stand)
			var clearance := maxf(absf(contact.z - candidate.z), float(part.bounds[5]) * .5 + .04)
			contact.z = candidate.z + clearance * signf(stand.z - candidate.z)
			moved = open_pose * contact
	return moved


static func prefers_handle(site: Dictionary, opened: bool, eye: Vector3, look: Vector3, item: Dictionary) -> bool:
	if site.is_empty(): return false
	if item.is_empty(): return true
	var point := Vector3(item.x, item.y, item.z)
	if item.has("site"): point.y += .04
	return look.angle_to(handle_position(site, opened) - eye) < look.angle_to(point - eye)


static func action_text(site: Dictionary, opened: bool) -> String:
	if site.type == "drawer":
		return ("推回" if opened else "拉开") + String(site.label)
	return ("关闭" if opened else "打开") + String(site.label)


## Both directions follow the same arc. A player can stand inside that arc
## without intersecting either end of the leaf.
static func clear_to_move(site: Dictionary, feet: Vector3) -> bool:
	if absf(feet.y - CampusLoot.point(site.stand).y) > .70: return true
	for step in 9:
		if not _clear_of_parts(site, feet, step * .125): return false
	return true


static func _clear_of_parts(site: Dictionary, feet: Vector3, fraction: float) -> bool:
	for part: Dictionary in site.parts:
		var bounds: Array = part.bounds
		var offset := _pose_at(part, fraction).affine_inverse() * feet - CampusLoot.point(bounds)
		var gap := Vector2(maxf(0.0, absf(offset.x) - float(bounds[3]) * .5),
			maxf(0.0, absf(offset.z) - float(bounds[5]) * .5))
		if gap.length_squared() < .34 * .34: return false
	return true


func _set_parts(site: Dictionary, opened: bool, animate: bool) -> void:
	for part: Dictionary in site.parts:
		var model: Variant = _model_parts.get(part.name)
		if not is_instance_valid(model): continue
		if model.has_meta("loot_tween"):
			var previous: Tween = model.get_meta("loot_tween")
			if previous.is_valid(): previous.kill()
		var pose := _pose(part, opened)
		if not animate:
			model.transform = pose
			continue
		var tween: Tween = model.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		model.set_meta("loot_tween", tween)
		tween.tween_property(model, "position", pose.origin, .22)
		var yaw := float(part.yaw) + float(part.get("turn", 0)) * int(opened)
		tween.tween_property(model, "rotation:y", lerp_angle(model.rotation.y, yaw, 1.0), .22)


static func _pose(part: Dictionary, opened: bool) -> Transform3D:
	return _pose_at(part, 1.0 if opened else 0.0)


static func _pose_at(part: Dictionary, fraction: float) -> Transform3D:
	var yaw := float(part.yaw)
	var pivot := CampusLoot.point(part.pivot)
	pivot += Vector3.BACK.rotated(Vector3.UP, yaw) * float(part.get("slide", 0)) * fraction
	return Transform3D(Basis(Vector3.UP, yaw + float(part.get("turn", 0)) * fraction), pivot)
