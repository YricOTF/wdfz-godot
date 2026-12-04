class_name CampusLandmarks
extends RefCounted
## Stable game-level locations. Plot rectangles and gate positions use printed-map units.
## Return points are in outdoor Godot metres unless a function explicitly returns a plot.

static func plot(outside: Dictionary, id: String) -> Dictionary:
	for site: Dictionary in outside.get("objects", []):
		if site["id"] == id:
			return site
	return {}


static func plot_rect(outside: Dictionary, id: String) -> Rect2:
	var site := plot(outside, id)
	if site.is_empty(): return Rect2()
	return Rect2(site["x"], site["y"], site["w"], site["h"])


static func on_plot(outside: Dictionary, id: String, fraction: Vector2, offset: Vector2 = Vector2.ZERO) -> Vector2:
	var footprint := plot_rect(outside, id)
	return (footprint.position + fraction * footprint.size) * float(outside["SC"]) * CampusGeometry.U2M + offset


static func at_door(outside: Dictionary, id: String) -> Vector2:
	var site := plot(outside, id)
	var doorway: Dictionary = site.get("door_world", {})
	if doorway.is_empty():
		return on_plot(outside, id, Vector2(0.5, 1), Vector2.DOWN)
	var normal: Vector2 = CampusGeometry.NORMALS.get(site.get("door"), Vector2.DOWN)
	return Vector2(doorway["x"], doorway["y"]) * CampusGeometry.U2M + normal


static func point(outside: Dictionary, campus: Dictionary, id: String) -> Vector2:
	var named: Array = outside.get("landmarks", {}).get(id, [])
	if named.size() == 2: return Vector2(named[0], named[1])
	var gates := {"northgate": "n", "westgate": "w", "southgate": "s"}
	if gates.has(id):
		return CampusGeometry.gate_center(campus, gates[id]) * CampusGeometry.U2M
	match id:
		"teach", "trash", "garw", "canteen", "dormN": return at_door(outside, id)
		"playground": return on_plot(outside, "field", Vector2(1, .5), Vector2.RIGHT)
		"garden": return on_plot(outside, "garden", Vector2.ONE * .5)
		"eastroad": return on_plot(outside, "lab", Vector2(1, .5), Vector2(3, 0))
		"eastwall":
			var b: Dictionary = outside["bound"]
			return Vector2(float(b["x1"]) - 1.5, (float(b["z0"]) + float(b["z1"])) * .5)
	return Vector2.INF


## Both the host and a local game resolve a fall against the same traversable exterior.
static func bridge_landing(outside: Dictionary, nav: PatrolNav, host: String, side: int) -> Vector3:
	var bounds := plot_rect(outside, host)
	if not bounds.has_area():
		return Vector3.INF
	var edge := bounds.get_center()
	edge.x = bounds.position.x - 5.0 if side < 0 else bounds.end.x + 5.0
	var goal := edge * float(outside["SC"])
	var p := nav.snap("out", PatrolNav.point("out", goal.x, goal.y))
	if p.is_empty(): return Vector3.INF
	var at := Vector2(p["x"], p["y"]) * CampusGeometry.U2M
	return Vector3(at.x, CampusGeometry.outdoor_height(outside, at) + .05, at.y)
