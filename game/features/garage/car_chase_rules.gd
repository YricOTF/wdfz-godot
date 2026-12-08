class_name CarChaseRules
extends RefCounted
## Distances are in metres and speed is in metres per second. The road mesh and
## the authoritative chase both use the same centre lines, shoulders and forks.

const DISTANCE := 810.0
const MAX_SPEED := 31.0
const PURSUIT_LIMIT := 80.0
const HALF_WIDTH := 4.75
const RAMP_HALF := 3.55
const CAR_HALF_WIDTH := 0.89
const CAR_HALF_LENGTH := 2.1
const FORK_START := 50.0
const FORK_END := 105.0
const FORK_CLEAR := 44.0
const ROAD_VERSION := 2
const INITIAL_PURSUIT := 37.0

## [distance, offset from centre line, half width, half length, scenery]
const OBSTACLES := [
	[59.0, 1.55, 1.14, 0.45, "barrier"], [116.0, -1.65, 1.01, 2.38, "car"],
	[264.0, -1.75, 1.15, 0.48, "barrier"], [316.0, 1.85, 0.78, 1.1, "debris"],
	[479.0, 1.65, 1.02, 2.38, "car"], [548.0, -1.65, 1.18, 0.55, "barrier"],
	[710.0, -1.75, 1.0, 2.38, "car"], [766.0, 1.7, 1.12, 0.55, "barrier"],
]
## [gore nose distance, G42 side]. The three gantries use different false messages.
const FORKS := [[190.0, -1], [402.0, 1], [627.0, -1]]


static func controls(axis: Vector2) -> Dictionary:
	return {"throttle": clampf((-axis.y - 0.15) / 0.85, 0.0, 1.0),
		"braking": clampf((axis.y - 0.15) / 0.85, 0.0, 1.0), "steering": clampf(axis.x, -1.0, 1.0)}


static func new_state() -> Dictionary:
	return {"roadVersion": ROAD_VERSION, "distance": 0.0, "x": 0.0, "speed": 0.0,
		"lateralSpeed": 0.0, "steering": 0.0, "scraping": false, "branch": 0,
		"hp": 3, "pursuit": INITIAL_PURSUIT, "nextObstacle": 0, "nextFork": 0}


static func split_at(s: float, index: int) -> float:
	return 17.0 * smoothstep(-FORK_START, FORK_END, s - float(FORKS[index][0]))


static func approach_center(s: float, index: int) -> float:
	var centre := 8.0 * sin(s * 0.012) - 5.0 * sin(s * 0.021)
	for i in index:
		centre += float(FORKS[i][1]) * split_at(s, i)
	return centre


static func ramp_center(s: float, index: int, side: int) -> float:
	return approach_center(s, index) + float(side) * split_at(s, index)


static func ramp_half(s: float, index: int, side: int) -> float:
	var after := s - float(FORKS[index][0])
	return lerpf(RAMP_HALF, HALF_WIDTH, smoothstep(27.0, 83.0, after)) if side == int(FORKS[index][1]) else RAMP_HALF


## Route used by the car and anything travelling behind it. The chosen ramp only
## affects points at that fork. Earlier forks keep their own correct centre lines.
static func centre_at(s: float, next_fork: int, branch: int) -> float:
	var centre := approach_center(s, next_fork)
	if branch != 0:
		centre += branch * split_at(s, next_fork)
	return centre


static func world_x(d: Dictionary, s: float) -> float:
	return centre_at(s, int(d.get("nextFork", 0)), int(d.get("branch", 0))) + float(d["x"])


static func shadow_gap(d: Dictionary) -> float:
	return maxf(0.0, PURSUIT_LIMIT - float(d.get("pursuit", INITIAL_PURSUIT)))


static func reset_to(d: Dictionary, checkpoint: float) -> void:
	d.merge(new_state(), true)
	d["distance"] = checkpoint
	for o: Array in OBSTACLES:
		if float(o[0]) + float(o[3]) + CAR_HALF_LENGTH < checkpoint:
			d["nextObstacle"] += 1
	for f: Array in FORKS:
		if float(f[0]) + FORK_CLEAR <= checkpoint:
			d["nextFork"] += 1


## Map progress in the old two-fork road to the start of the equivalent leg.
static func restore_state(saved: Dictionary) -> Dictionary:
	var d := new_state()
	if int(saved.get("roadVersion", 0)) == ROAD_VERSION:
		d.merge(saved, true)
		return d
	var old_forks := clampi(int(saved.get("nextFork", 0)), 0, 2) if SaveSchema.is_integer(saved.get("nextFork"), 0, 2) else 0
	if old_forks > 0:
		reset_to(d, float(FORKS[old_forks - 1][0]) + FORK_CLEAR + 1.0)
	d["hp"] = int(saved["hp"])
	return d


static func valid_state(d: Dictionary) -> bool:
	if not SaveSchema.is_integer(d.get("roadVersion"), ROAD_VERSION, ROAD_VERSION):
		return false
	if not (SaveSchema.number_in(d.get("x"), -10.0, 10.0)
		and SaveSchema.number_in(d.get("speed"), 0.0, MAX_SPEED)
		and SaveSchema.number_in(d.get("pursuit"), 0.0, PURSUIT_LIMIT)
		and SaveSchema.number_in(d.get("steering"), -1.0, 1.0)
		and SaveSchema.is_integer(d.get("nextObstacle"), 0, OBSTACLES.size())
		and SaveSchema.is_integer(d.get("nextFork"), 0, FORKS.size())
		and SaveSchema.is_integer(d.get("branch"), -1, 1)):
		return false
	var index := int(d["nextFork"])
	var s := float(d["distance"])
	if index > 0 and s < float(FORKS[index - 1][0]) + FORK_CLEAR:
		return false
	if index == FORKS.size():
		return int(d["branch"]) == 0
	var nose := float(FORKS[index][0])
	return (s < nose) if int(d["branch"]) == 0 else (s >= nose and s < nose + FORK_CLEAR)


static func step(d: Dictionary, input: Dictionary, dt: float) -> Dictionary:
	var events: Array = []
	var previous_s := float(d["distance"])
	var previous_x := float(d["x"])
	var fork_index := int(d["nextFork"])
	var branch := int(d["branch"])
	var throttle := clampf(float(input.get("throttle", 0.0)), 0.0, 1.0)
	var brake := clampf(float(input.get("braking", 0.0)), 0.0, 1.0)
	var speed := float(d["speed"])
	var pace := speed / MAX_SPEED
	# Engine pull falls with speed, and wet-road braking costs steering grip.
	var acceleration := 8.4 * throttle * (1.0 - 0.66 * pace) * (1.0 - brake)
	acceleration -= 0.28 + 1.96 * pace * pace + 10.8 * brake
	speed = clampf(speed + acceleration * dt, 0.0, MAX_SPEED)
	d["speed"] = speed
	var steering := lerpf(float(d["steering"]), clampf(float(input.get("steering", 0.0)), -1.0, 1.0), 1.0 - exp(-7.0 * dt))
	d["steering"] = steering
	var s := previous_s + speed * dt
	var bend := centre_at(s + 7.0, fork_index, branch) + centre_at(s - 7.0, fork_index, branch) - 2.0 * centre_at(s, fork_index, branch)
	var drift := clampf(-bend * pace * pace * 1.45, -1.1, 1.1)
	var steer_speed := steering * smoothstep(0.0, 8.0, speed) * lerpf(5.4, 4.0, pace) * (1.0 - 0.4 * brake) + drift
	var side_speed := lerpf(float(d["lateralSpeed"]), steer_speed, 1.0 - exp(-lerpf(8.0, 3.6, pace) * dt))
	d["lateralSpeed"] = side_speed
	d["distance"] = s
	d["x"] = previous_x + side_speed * dt

	var result := _follow_fork(d, previous_s)
	if not result.is_empty():
		return {"events": events, "failure": result}

	branch = int(d["branch"])
	var edge := HALF_WIDTH
	if branch != 0:
		edge = ramp_half(s, fork_index, branch)
	elif fork_index > 0 and s < float(FORKS[fork_index - 1][0]) + FORK_END:
		edge = ramp_half(s, fork_index - 1, int(FORKS[fork_index - 1][1]))
	elif fork_index < FORKS.size():
		edge = maxf(HALF_WIDTH, split_at(s, fork_index) + RAMP_HALF)
	var limit := edge - CAR_HALF_WIDTH
	var lateral := float(d["x"])
	if absf(lateral) > limit:
		d["x"] = clampf(lateral, -limit, limit)
		d["lateralSpeed"] = 0.0
		if speed > 7.0 and not bool(d["scraping"]):
			_damage(d, events, "scrape", 0.72, 7.0)
		d["scraping"] = true
	elif absf(lateral) < limit - 0.35:
		d["scraping"] = false

	_check_obstacles(d, events, previous_s, previous_x)
	if int(d["hp"]) <= 0:
		var message := "车失控撞上路障。玻璃外面，有手在摸索门把。"
		if not events.is_empty() and events.back()["type"] == "scrape":
			message = "车侧撞上护栏，方向盘猛地打了回来。"
		return {"events": events, "failure": _failure(d, message)}

	# The chase closes under braking or after an impact. At highway speed
	# the group falls back slowly enough to remain visible in the mirror.
	var pursuit_speed := clampf(8.8 + 0.62 * float(d["speed"]), 10.5, 27.6)
	d["pursuit"] = clampf(float(d["pursuit"]) + (pursuit_speed - float(d["speed"])) * dt, 4.0, PURSUIT_LIMIT)
	if shadow_gap(d) <= 2.8:
		return {"events": events, "failure": _failure(d, "黑影追上了车。后窗上全是贴上来的手。")}

	if int(d["branch"]) != 0 and s >= float(FORKS[fork_index][0]) + FORK_CLEAR:
		if int(d["branch"]) != int(FORKS[fork_index][1]):
			return {"events": events, "failure": _failure(d, "前方的路灯重新亮起。路尽头，又是学校的闸门。")}
		d["branch"] = 0
		d["nextFork"] = fork_index + 1
		events.append({"type": "fork"})
	return {"events": events, "won": s >= DISTANCE and int(d["nextFork"]) == FORKS.size()}


static func _follow_fork(d: Dictionary, previous_s: float) -> Dictionary:
	var index := int(d["nextFork"])
	if index == FORKS.size() or int(d["branch"]) != 0:
		return {}
	var nose := float(FORKS[index][0])
	var s := float(d["distance"])
	if previous_s >= nose or s < nose:
		return {}
	var x := float(d["x"])
	var separation := split_at(s, index)
	if absf(x) < maxf(0.85, separation - RAMP_HALF + CAR_HALF_WIDTH):
		return _failure(d, "车头撞进分流岛，反光桩倒进了挡风玻璃。")
	var side := -1 if x < 0.0 else 1
	d["branch"] = side
	d["x"] = x - separation * side
	return {}


static func _check_obstacles(d: Dictionary, events: Array, from_s: float, from_x: float) -> void:
	while int(d["nextObstacle"]) < OBSTACLES.size():
		var obstacle: Array = OBSTACLES[int(d["nextObstacle"])]
		var s := float(d["distance"])
		var reach := float(obstacle[3]) + CAR_HALF_LENGTH
		var start := float(obstacle[0]) - reach
		var end := float(obstacle[0]) + reach
		if s < start:
			break
		if from_s <= end:
			var entry := clampf(inverse_lerp(from_s, s, start), 0.0, 1.0) if s > from_s else 0.0
			var exit := clampf(inverse_lerp(from_s, s, end), 0.0, 1.0) if s > from_s else 1.0
			var near_x := lerpf(from_x, float(d["x"]), entry)
			var far_x := lerpf(from_x, float(d["x"]), exit)
			var offset := float(obstacle[1])
			var nearest := clampf(offset, minf(near_x, far_x), maxf(near_x, far_x))
			if absf(nearest - offset) < CAR_HALF_WIDTH + float(obstacle[2]):
				_damage(d, events, "hit", 0.42, 12.0)
				d["nextObstacle"] += 1
				break
		if s <= end:
			break
		d["nextObstacle"] += 1


static func _damage(d: Dictionary, events: Array, type: String, speed_factor: float, lost_gap: float) -> void:
	d["hp"] = maxi(0, int(d["hp"]) - 1)
	d["speed"] = float(d["speed"]) * speed_factor
	d["pursuit"] = minf(PURSUIT_LIMIT, float(d["pursuit"]) + lost_gap)
	events.append({"type": type})


static func _failure(d: Dictionary, message: String) -> Dictionary:
	var passed := int(d["nextFork"])
	var checkpoint := float(FORKS[passed - 1][0]) + FORK_CLEAR + 1.0 if passed > 0 else 0.0
	return {"message": message, "checkpoint": checkpoint}
