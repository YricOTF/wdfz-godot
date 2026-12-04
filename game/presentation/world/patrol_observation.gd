class_name PatrolObservation
extends RefCounted
## Visual observations use the live physical campus, independent of navigation, minimap, phone
## markers and hearing talents. A single clear height or camera frustum vetoes an enhancement.
const SAMPLES := [0.14, 1.24, 2.03]
const STRUCTURE := ["wall", "floor", "door", "lift_door", "car_door", "car_wall", "lift_shaft", "boundary", "annex",
	"stair", "stairwell", "stair_surface", "spiral", "roof", "building", "ceiling", "platform", "perimeter", "retaining"]


static func half_angles(cam: Camera3D) -> Vector2:
	var viewport_size := cam.get_viewport().get_visible_rect().size
	var aspect := viewport_size.x / maxf(1.0, viewport_size.y)
	var half := deg_to_rad(cam.fov) * 0.5
	return Vector2(half, atan(tan(half) / aspect)) if cam.keep_aspect == Camera3D.KEEP_WIDTH else Vector2(atan(tan(half) * aspect), half)


static func view(camera_pose: Transform3D, angles: Vector2, margin: float) -> Dictionary:
	return {"pose": camera_pose.orthonormalized(), "horizontal": minf(PI * 0.49999, angles.x + deg_to_rad(margin) * 0.5),
		"vertical": angles.y}


static func in_frame(sample: Vector3, eye: Dictionary) -> bool:
	var local: Vector3 = (eye["pose"] as Transform3D).affine_inverse() * sample
	if local.length_squared() < 0.00001: return true
	return local.z < 0.0 and atan2(absf(local.x), -local.z) <= float(eye["horizontal"]) and atan2(absf(local.y), -local.z) <= float(eye["vertical"])


static func hidden(feet: Vector3, observers: Array, blocked: Callable) -> bool:
	if observers.is_empty() or not blocked.is_valid(): return false
	for eye: Dictionary in observers:
		for height: float in SAMPLES:
			if in_frame(feet + Vector3.UP * height, eye): return false
	for eye: Dictionary in observers:
		var from: Vector3 = eye["pose"].origin
		for height: float in SAMPLES:
			if not bool(blocked.call(from, feet + Vector3.UP * height)): return false
	return true


static func visually_hidden(feet: Vector3, eye: Dictionary, blocked: Callable) -> bool:
	for height: float in SAMPLES:
		var target := feet + Vector3.UP * height
		if in_frame(target, eye) and not bool(blocked.call(eye["pose"].origin, target)): return false
	return true


static func blocked_by_structure(from: Vector3, to: Vector3, world: World3D) -> bool:
	if world == null or world.direct_space_state == null: return false
	var direction := (to - from).normalized()
	# Furniture and bodies cannot certify occlusion. Probe past a non-structural hit since room
	# fixtures and walls can be distinct shapes on the *same* StaticBody3D.
	for attempt in 8:
		var query := PhysicsRayQueryParameters3D.create(from, to, 3)
		var hit := world.direct_space_state.intersect_ray(query)
		if hit.is_empty(): return false
		var object := hit["collider"] as CollisionObject3D
		if object != null:
			var shape := object.shape_owner_get_owner(object.shape_find_owner(int(hit["shape"])))
			if shape != null and String(shape.get_meta("kind", "")) in STRUCTURE: return true
		var contact: Vector3 = hit["position"]
		if direction.dot(to - contact) < 0.03: return false
		from = contact + direction * 0.025
	return false


static func point_in_space(point: Dictionary, frame: Transform3D) -> Vector3:
	var p := CampusGeometry.to_scene(CampusData.rooms().get(point["scene"]), Vector2(point["x"], point["y"]))
	return frame * Vector3(p.x, point.get("fy", 0.0), p.y)


static var _body_shape: CapsuleShape3D


## The navigation export deliberately treats doors as walkable. A blink must also fit in the
## current physical world, including a newly closed door, and land on a supported surface.
static func can_stand(feet: Vector3, world: World3D) -> bool:
	if world == null or world.direct_space_state == null: return false
	var physics := world.direct_space_state
	var floor_hit := physics.intersect_ray(PhysicsRayQueryParameters3D.create(feet + Vector3.UP * 0.24, feet - Vector3.UP * 0.24, 3))
	if floor_hit.is_empty() or Vector3(floor_hit["normal"]).y < 0.65: return false
	if _body_shape == null:
		_body_shape = CapsuleShape3D.new()
		_body_shape.radius = 0.32
		_body_shape.height = 2.04
	var body := PhysicsShapeQueryParameters3D.new()
	body.shape = _body_shape
	body.collision_mask = 3
	body.transform.origin = Vector3(floor_hit["position"]) + Vector3.UP * 1.045
	return physics.intersect_shape(body, 1).is_empty()
