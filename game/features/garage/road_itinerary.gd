class_name RoadItinerary
extends RefCounted
## JSON-only, sampled once by the authority. Rendering never advances this state.
const VERSION := 1
const LIMIT := 2000.0
const TYPES := ["tunnel", "circle", "bridge", "crossing"]
const PERIOD := 17.0
const LOOP_INDEX := 1


static func make(seed_value: int, hard: bool) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	var seed_id := seed_value if seed_value >= 0 and seed_value <= 2147483647 else 42
	rng.seed = seed_id
	var forced := rng.randi_range(1, 3) if rng.randf() < (.08 if hard else .05) else 0
	var extra := 0
	if forced > 0:
		while extra < 2 and rng.randf() < .38: extra += 1
	var forks := []
	var obstacles := []
	var sections := []
	var pool := TYPES.duplicate()
	var at := 0.0
	for i in range(4):
		var gap := rng.randi_range(264, 306) if i > 0 else rng.randi_range(232, 268)
		var kind: String = pool.pop_at(rng.randi_range(0, pool.size()-1))
		# Each module has an unobstructed approach, including room to brake.
		var center := at + (gap - 98 if i else 94)
		sections.append([kind, center])
		at += gap
		forks.append([at, 1 if rng.randf() < .5 else -1])
		if kind != "crossing" and kind != "circle":
			obstacles.append([center, 1.8 if rng.randf() < .5 else -1.8, .92, .64, "barrier"])
	var finish := at + rng.randi_range(208, 257)
	obstacles.append([at + 144.0, -1.75, 1.02, 2.38, "car"])
	return {"version": VERSION, "seed": seed_id, "hard": hard, "forks": forks,
		"obstacles": obstacles, "sections": sections, "length": finish, "phase": rng.randi_range(0, 16),
		"bend": rng.randi_range(-26, 26), "forced": forced, "extra": extra, "laps": 0,
		"mistakes": 0, "clock": 0.0, "passed_light": false, "grace": 0.0}


static func valid(route: Variant) -> bool:
	if not route is Dictionary or route.get("version") != VERSION or not route.get("hard") is bool: return false
	if not SaveSchema.is_integer(route.get("seed"), 0, 2147483647): return false
	var expected := make(int(route.seed), route.hard)
	for k: String in ["forks", "sections", "obstacles", "forced", "extra", "length", "phase", "bend"]:
		if not _same(route.get(k), expected[k]): return false
	return SaveSchema.is_integer(route.get("laps"),0,100000) and SaveSchema.is_integer(route.get("mistakes"),0,1) \
		and SaveSchema.number_in(route.get("clock"),0,86400) and SaveSchema.number_in(route.get("grace"),0,10) and route.get("passed_light") is bool


static func _same(a: Variant, b: Variant) -> bool:
	if b is Array:
		if not a is Array or a.size() != b.size(): return false
		for i in b.size():
			if not _same(a[i],b[i]): return false
		return true
	if b is String: return a is String and a == b
	return SaveSchema.number_in(a,b,b)


static func height(r: Dictionary, s: float) -> float:
	if r.is_empty(): return 0.0
	return 3.2 * (1.0 - cos((s + float(r.bend)) * .018))


static func closed(r: Dictionary, i: int) -> bool:
	return i == LOOP_INDEX and int(r.get("laps",0)) < int(r.get("forced",0)) + int(r.get("extra",0))


static func marker(r: Dictionary, kind: String) -> float:
	for entry: Array in r.get("sections", []):
		if entry[0] == kind: return float(entry[1])
	return -1000.0


static func signal_phase(r: Dictionary) -> int:
	var t := fposmod(float(r.clock) + float(r.phase), PERIOD)
	return 0 if t < 7.0 else (1 if t < 9.0 else 2) # red, amber, green


static func cost(r: Dictionary, seconds: float) -> float:
	if r.is_empty(): return 0.0
	# Budget at a moderate speed, including forced detours and a red-light stop.
	var duration := (float(r.length) + (int(r.forced) + int(r.extra)) * 132.0) / 21.0 + 8.0
	return seconds * (33.0 if r.hard else 24.0) / duration


static func traffic(r: Dictionary, before: float, now: float, events: Array) -> bool:
	if r.is_empty(): return false
	var line := marker(r,"crossing")
	if before < line and now >= line and not r.passed_light:
		r.passed_light = true
		if signal_phase(r) == 0: events.append({"type": "red"})
	# The rear threat yields to a legal stop, including a short restart window.
	if before < line and before > line - 70.0 and signal_phase(r) != 2: r.grace = 3.0
	return float(r.grace) > 0


static func complete_fork(d: Dictionary, correct: bool, events: Array) -> bool:
	var r: Dictionary = d.route
	var i := int(d.nextFork)
	var loop := i == LOOP_INDEX and int(r.forced) > 0
	if not closed(r, i) and correct: return false
	if not loop and int(r.mistakes) > 0: return false
	if loop: r.laps = int(r.laps) + 1
	else: r.mistakes = 1
	d.distance = float(r.forks[i][0]) - 88.0
	d.branch = 0
	d.x = 0.0
	d.lateralSpeed = 0.0
	d.speed = clampf(float(d.speed), 14.0, 20.0)
	d.pursuit = minf(float(d.pursuit), 25.0)
	r.grace = 3.0
	events.append({"type": "loop" if loop else "detour"})
	return true


static func guidance(d: Dictionary, gps: bool) -> String:
	var r: Dictionary = d.get("route", {})
	if r.is_empty(): return ""
	var s := float(d.distance)
	var i := int(d.nextFork)
	var lines := PackedStringArray()
	if gps:
		var ahead := float(r.length) if i == r.forks.size() else float(r.forks[i][0])
		var arrow := "直行" if i == r.forks.size() else ("左转" if int(r.forks[i][1]) < 0 else "右转")
		if int(d.branch) != 0: arrow = "驶入匝道"
		if closed(r, i): arrow = "定位漂移 · 核对里程"
		lines.append("导航  %.2f km · %s  %s" % [s / 1000.0, "↖" if float(d.steering)<-.28 else ("↗" if float(d.steering)>.28 else "↑"), arrow])
		if int(d.branch) == 0: lines.append("前方 %d m" % maxi(0,roundi(ahead - s)))
	var delta := marker(r, "crossing") - s
	if delta > 0 and delta < 135:
		lines.append(["红灯 · 刹车等候", "黄灯 · 减速", "绿灯 · 通行"][signal_phase(r)])
	elif i < r.forks.size() and float(r.forks[i][0]) - s < 108 and int(d.branch)==0:
		if closed(r, i): lines.append("116 公里又到了。两块牌子里程相同。")
		elif i == LOOP_INDEX and int(r.laps)>0: lines.append("里程变了，跟随递增的 G42 标记。")
		elif not gps: lines.append("认准 G42 里程牌。")
	else:
		for section: Array in r.sections:
			var gap := float(section[1]) - s
			if gap > 0 and gap < 84:
				lines.append({"circle":"环岛 · 绕行中央岛", "bridge":"桥面有侧风", "tunnel":"隧道 · 注意路障", "crossing":"前方路口"}[section[0]])
	return "  ·  ".join(lines)
