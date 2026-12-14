extends RefCounted
## Steer through the normal driving inputs so single-player and authority tests
## exercise the whole journey, including obstacles and every branch transition.

static func axis(chase: Dictionary, wrong_fork := -1) -> Vector2:
	var s := float(chase["distance"])
	var target := 0.0
	for obstacle: Array in CarChaseRules.obstacles(chase):
		if s >= float(obstacle[0]) - 52.0 and s <= float(obstacle[0]) + 8.0:
			target = -signf(float(obstacle[1])) * 1.65
			break
	for index in CarChaseRules.forks(chase).size():
		var fork: Array = CarChaseRules.forks(chase)[index]
		if s >= float(fork[0]) - 48.0 and s < float(fork[0]):
			target = float(fork[1]) * (-3.0 if index == wrong_fork else 3.0)
			break
	var active: Dictionary = chase.get("incidents", {}).get("active", {})
	var gap := float(active.get("at", -100)) - s
	if active.get("kind") == "crossing" and gap < 18.0:
		return Vector2(0, 1)
	if active.get("kind") in DrivingIncidents.LANE_HAZARDS and gap > 0 and gap < 53.0:
		target = -float(active.blocked) * 1.7
	var steer := (target - float(chase["x"])) * 1.35 - float(chase["lateralSpeed"]) * .32
	return Vector2(clampf(steer, -1.0, 1.0), -1.0)
