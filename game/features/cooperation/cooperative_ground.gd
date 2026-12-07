class_name CooperativeGround
extends RefCounted
## Project legacy region-local ground entries into the viewer's continuous school frame.
static func local_entries(entries: Array, viewer: String, space: CampusSpace) -> Array:
	var out: Array = []
	for i in entries.size():
		var source: Dictionary = entries[i]
		var world := String(source["world"])
		if world != viewer and (space == null or not space.contains(world) or not space.contains(viewer)): continue
		var e := source.duplicate()
		var p := Vector3(e["x"], e["y"], e["z"])
		if world != viewer: p = space.frame(viewer).affine_inverse() * (space.frame(world) * p)
		e.merge({"world": viewer, "x": p.x, "y": p.y, "z": p.z, "index": i}, true)
		out.append(e)
	return out

static func target(entries: Array, feet: Vector3, eye: Vector3, look: Vector3, visible: Callable = Callable()) -> int:
	var best := -1
	var angle := InventoryModule.PICK_AIM
	for i in entries.size():
		var e: Dictionary = entries[i]
		var p := Vector3(e["x"], e["y"], e["z"])
		var stock := e.has("site")
		var reach := InventoryModule.LOOT_REACH if stock else InventoryModule.PICK_REACH
		if absf(p.y - feet.y) > InventoryModule.PICK_RISE or Vector2(p.x - feet.x, p.z - feet.z).length() > reach: continue
		var aim := p + Vector3.UP * .04 if stock else p
		var candidate := look.angle_to(aim - eye)
		var limit := minf(angle, InventoryModule.LOOT_AIM) if stock else angle
		if candidate < limit and (not visible.is_valid() or visible.call(eye, p)):
			angle = candidate
			best = i
	return best
