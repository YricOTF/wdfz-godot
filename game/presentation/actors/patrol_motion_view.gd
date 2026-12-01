class_name PatrolMotionView
extends RefCounted
## A short host-time buffer keeps the patrol moving between the 20 Hz pose packets.

const DELAY := 0.10
const MAX_GAP := 0.55
const MAX_SAMPLES := 12

var received := false
var _samples: Array[Dictionary] = []
var _cursor := 0.0


func receive(packet: Variant, stamp: float, space: CampusSpace) -> void:
	received = true
	if not packet is Array or packet.size() != 7:
		_samples.clear()
		return
	var region := String(packet[0])
	var room: Variant = CampusData.rooms().get(region)
	var at := CampusGeometry.to_scene(room, Vector2(packet[1], packet[2]) / 100.0)
	var toward := CampusGeometry.to_scene(room, Vector2(packet[4], packet[5]) / 100.0)
	var frame := Transform3D.IDENTITY
	var reference := region
	if space != null and space.contains(region):
		frame = space.frame(region)
		reference = "out"
	var position := frame * Vector3(at.x, float(packet[3]) / 1000.0, at.y)
	var direction := frame.basis * Vector3(toward.x - at.x, 0.0, toward.y - at.y)
	var yaw := atan2(-direction.x, -direction.z)
	if not _samples.is_empty():
		var prior: Dictionary = _samples.back()
		var gap := stamp - float(prior["at"])
		if gap <= 0.0: return
		# Avoid walking across a long outdoor blink or interpolating between isolated spaces.
		if reference != prior["reference"] or gap > MAX_GAP or position.distance_to(prior["position"]) > maxf(1.5, 9.0 * gap):
			_samples.clear()
	if _samples.is_empty(): _cursor = stamp - DELAY
	_samples.append({"at": stamp, "reference": reference, "position": position, "yaw": yaw, "behavior": packet[6]})
	while _samples.size() > MAX_SAMPLES: _samples.pop_front()


func advance(dt: float) -> void:
	if _samples.is_empty() or dt <= 0.0: return
	var latest := float(_samples.back()["at"])
	var rate := clampf(1.0 + (latest - DELAY - _cursor) * 3.0, 0.85, 1.15)
	_cursor = minf(latest, _cursor + dt * rate)
	while _samples.size() > 1 and float(_samples[1]["at"]) <= _cursor: _samples.pop_front()


func view(region: String, space: CampusSpace) -> Dictionary:
	if _samples.is_empty(): return {}
	var a := _samples[0]
	var b := _samples[mini(1, _samples.size() - 1)]
	var frame := Transform3D.IDENTITY
	if region != a["reference"]:
		if a["reference"] != "out" or space == null or not space.contains(region): return {}
		frame = space.frame(region).affine_inverse()
	var t := clampf((_cursor - float(a["at"])) / maxf(0.001, float(b["at"]) - float(a["at"])), 0.0, 1.0)
	var at := frame * (a["position"] as Vector3).lerp(b["position"], t)
	var yaw := lerp_angle(float(a["yaw"]), float(b["yaw"]), t)
	return {"position": at, "look": at + frame.basis * Vector3.FORWARD.rotated(Vector3.UP, yaw),
		"behavior": b["behavior"] if t >= 0.5 else a["behavior"]}
