class_name HorrorGlassState
extends RefCounted
## Local presentation signals, never raw sanity, enemy identity, inventory or game rules.

signal handprint_recorded

const FOG := [0.0, 0.15, 0.35, 0.55]
var tier := 0
var locked := false
var raining := false
var uneasy := false
var clean := 0.0
var day := 1
var elapsed := 0.0
var last_print := -1200.0
var prints := 0
var fog := 0.0
var handprint := false
var crack_left := 0.0
var breath := 0.0
var reduced := false
var distortion := 2
var shake := true
var full := true
var tick_phase := 0.0

func reset_run() -> void:
	tier = 0
	locked = false
	raining = false
	uneasy = false
	clean = 0.0
	day = 1
	elapsed = 0.0
	last_print = -1200.0
	prints = 0
	fog = 0.0
	handprint = false
	crack_left = 0.0
	breath = 0.0

func patrol(level: int, is_locked: bool) -> void:
	tier = clampi(level, 0, FOG.size()-1)
	locked = is_locked
	if tier == 0: fog = 0.0

func weather(wet: bool, sheltered: bool, current_day: int) -> void:
	raining = wet and not sheltered
	day = current_day

func pause_open() -> void:
	handprint = full and not reduced and day > 1 and prints < 3 and elapsed-last_print >= 1200.0
	if handprint:
		prints += 1
		last_print = elapsed
		handprint_recorded.emit()

func step(delta: float, playing: bool) -> void:
	if playing: elapsed += delta
	tick_phase = fmod(tick_phase + delta, 2.0)
	var target: float = FOG[tier] * (1.0-clean) if full and not reduced else 0.0
	fog = move_toward(fog, target, delta*1.1)
	breath = 2.0*sin(PI*tick_phase)*(1.0-clean) if full and uneasy and distortion==2 and not reduced else 0.0
	crack_left = maxf(0.0, crack_left-delta)

func lag_seconds() -> float:
	return 0.06 if full and uneasy and shake and not reduced else 0.0

func refraction() -> float:
	return 1.0 if full and distortion>0 and not reduced else 0.0


func limiter_record() -> Dictionary:
	return {"elapsed":elapsed,"last":last_print,"count":prints}

func restore_limiter(raw: Variant) -> void:
	reset_run()
	if not raw is Dictionary: return
	for key: String in ["elapsed","last","count"]:
		if not raw.get(key) is float and not raw.get(key) is int: return
		if not is_finite(float(raw[key])): return
	elapsed=clampf(float(raw.elapsed),0.0,1.0e9)
	last_print=clampf(float(raw.last),-1200.0,elapsed)
	prints=clampi(int(raw.count),0,3)
