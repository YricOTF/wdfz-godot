class_name CampusWeather
extends FeatureModule
## Weather shares a seeded calendar. Exposure and protection belong to each student.
const PROBABILITY := {"snow": 0.10, "frost": 0.15, "fog": 0.02}
const COLD_SECONDS := 30.0
const FOG_START := 900.0
const FOG_END := 1020.0
var schedule: Dictionary = {}
var finished: Array = []
var active := ""
var exposed := false
var exposure := 0.0


func module_id() -> StringName:
	return &"school.weather"


func reset() -> void:
	schedule.clear()
	finished.clear()
	active = ""
	exposed = false
	exposure = 0.0


func set_seed(seed_value: int) -> void:
	reset()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x57454154
	var days := [1, 2, 3]
	for kind: String in PROBABILITY:
		if rng.randf() < float(PROBABILITY[kind]):
			schedule[kind] = days.pop_at(rng.randi_range(0, days.size() - 1))


func step(school: SchoolModule, dt: float, outdoors: bool, coat: bool) -> String:
	var next := ""
	for kind: String in schedule:
		if school.day != int(schedule[kind]) or finished.has(kind): continue
		var start := FOG_START if kind == "fog" else (SchoolModule.START_TSEC if school.day == 1 else SchoolClock.DAY_START)
		var end := FOG_END if kind == "fog" else SchoolClock.LIGHTS_OUT
		if school.tsec >= start and school.tsec < end: next = kind
		elif school.tsec >= end: finished.append(kind)
	if active != next:
		exposure = 0.0
		active = next
	exposed = outdoors and not active.is_empty()
	if not exposed or (coat and active != "fog"):
		exposure = 0.0
		return ""
	if active == "fog":
		school.change_san(-0.24 * dt, 0.0)
		return "fog_weather" if school.san <= 0.0 else ""
	var before := exposure
	exposure = minf(COLD_SECONDS, exposure + dt)
	if before < COLD_SECONDS and exposure >= COLD_SECONDS:
		exposure = 0.0
		return "snow_weather" if active == "snow" else "frost_weather"
	return ""


## Instantaneous intensity and accumulated snow. Integrating the same wave
## from the shared school clock keeps a late join, sleep and a reload identical.
func snow_level(day: int, tsec: float) -> Vector2:
	if int(schedule.get("snow", -1)) != day: return Vector2.ZERO
	var start := SchoolModule.START_TSEC if day == 1 else SchoolClock.DAY_START
	if tsec < start: return Vector2.ZERO
	if tsec >= SchoolClock.LIGHTS_OUT:
		return Vector2(0.0, 1.0 - smoothstep(0.0, 95.0, tsec - SchoolClock.LIGHTS_OUT))
	var t := tsec - start
	var strength := .61 - .27 * cos(t*.082) - .10 * cos(t*.23)
	var total := .61*t - .27/.082*sin(t*.082) - .10/.23*sin(t*.23)
	return Vector2(strength,clampf(total/65.0,0.0,1.0))


func speed() -> float:
	if not exposed or active == "fog": return 1.0
	return 0.85 if active == "snow" else 0.9


func traction() -> float:
	return 0.4 if exposed and active == "snow" else 1.0


static func death_line(source: String) -> String:
	match source:
		"snow_weather": return "雪还在落。我已经感觉不到手指。"
		"frost_weather": return "呼出去的那口气，没有再回来。"
		_: return "雾里有一个人。走近以后，我认不出他，也认不出自己。"


func capture() -> Dictionary:
	return {"schedule": schedule.duplicate(), "finished": finished.duplicate(), "active": active, "exposed": exposed, "exposure": exposure}


func validate(data: Dictionary) -> String:
	var saved: Variant = data.get("schedule")
	if not saved is Dictionary or not data.get("finished") is Array or not data.get("exposed") is bool or not SaveSchema.number_in(data.get("exposure"), 0, COLD_SECONDS):
		return "天气状态无效"
	var days := {}
	for kind: String in saved:
		if not PROBABILITY.has(kind) or not SaveSchema.is_integer(saved[kind], 1, 3) or days.has(int(saved[kind])):
			return "天气日程无效"
		days[int(saved[kind])] = true
	var checked := {}
	for kind: Variant in data["finished"]:
		if not kind is String or not saved.has(kind) or checked.has(kind): return "天气结算无效"
		checked[kind] = true
	var selected: Variant = data.get("active")
	if not selected is String or (selected != "" and (not saved.has(selected) or checked.has(selected))): return "当前天气无效"
	return ""


func restore(data: Dictionary) -> void:
	schedule = data["schedule"].duplicate()
	finished = data["finished"].duplicate()
	active = data["active"]
	exposed = data["exposed"]
	exposure = float(data["exposure"])
