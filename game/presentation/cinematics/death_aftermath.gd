class_name DeathAftermath
extends RefCounted
## A physical camera, tested both along its approach and back toward the subject.
## All coordinates are world-space. Failure selects the authored black coda.
static func place(site: Transform3D, focus: Vector3, space: PhysicsDirectSpaceState3D, exclude: Array[RID] = []) -> Dictionary:
	if space == null: return {}
	var away := site.basis.z.slide(Vector3.UP).normalized()
	if away.is_zero_approx(): away = Vector3.BACK
	var right := Vector3.UP.cross(away)
	var clearance := SphereShape3D.new()
	clearance.radius = .15
	var probe := PhysicsShapeQueryParameters3D.new()
	probe.shape = clearance
	probe.collision_mask = 1
	probe.exclude = exclude
	for offset: Vector3 in [away*2.45+right*.85, right*2.1, -right*2.15, -away*1.85]:
		var eye := focus + offset + Vector3.UP * .65
		var travel := site.origin.distance_to(eye)
		if travel < 1.6 or travel > 4.0 or eye.distance_to(focus) < 1.6: continue
		probe.transform = Transform3D(Basis(),eye)
		if not space.intersect_shape(probe,1).is_empty(): continue
		var approach := PhysicsRayQueryParameters3D.create(site.origin,eye,1,exclude)
		approach.hit_from_inside = true
		if not space.intersect_ray(approach).is_empty(): continue
		var sight := PhysicsRayQueryParameters3D.create(eye,focus,1,exclude)
		sight.hit_from_inside = true
		if not space.intersect_ray(sight).is_empty(): continue
		return {"camera":Transform3D(Basis(),eye).looking_at(focus,Vector3.UP),"focus":focus}
	return {}
