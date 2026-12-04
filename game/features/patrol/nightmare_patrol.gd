class_name NightmarePatrol
extends Resource
## Dream difficulty tuning. Rolls are independent of AI navigation, presentation and other RNGs.
## Saving PCG seeds/states as decimal strings preserves all 64 bits through JSON.
@export var cadence := 5.0
@export var unseen_delay := 1.0
@export var horizontal_margin := 10.0
@export var teleport_chance := 0.05
@export var ability_chance := 0.10
@export var ability_duration := 20.0
@export var teleport_cooldown := 30.0
@export var chase_min_metres := 50.0
@export var chase_tolerance_metres := 2.0
@export var haste_enabled := true
@export var quiet_enabled := true
@export var memory_enabled := true
@export var intercept_enabled := true

const ABILITIES := ["haste", "quiet", "memory", "intercept"]


static func fresh() -> Dictionary:
	return {"seed": "", "rng": "0", "sequence": 0, "unseen": 0.0, "elapsed": 0.0,
		"ability": "", "remaining": 0.0, "breath": 0.0, "cooldown": 0.0, "blinks": 0}


static func valid(s: Variant) -> bool:
	if not s is Dictionary: return false
	if not s.get("seed") is String or (s["seed"] != "" and not String(s["seed"]).is_valid_int()): return false
	if not s.get("rng") is String or not String(s["rng"]).is_valid_int(): return false
	if not SaveSchema.is_integer(s.get("sequence"), 0, 2147483647) or not SaveSchema.is_integer(s.get("blinks"), 0, 2147483647): return false
	for key: String in ["unseen", "elapsed", "remaining", "breath", "cooldown"]:
		if not SaveSchema.number_in(s.get(key), 0.0, 86400.0): return false
	return s.get("ability") == "" or s.get("ability") in ABILITIES


func enabled() -> Array[String]:
	var pool: Array[String] = []
	if haste_enabled: pool.append("haste")
	if quiet_enabled: pool.append("quiet")
	if memory_enabled: pool.append("memory")
	if intercept_enabled: pool.append("intercept")
	return pool


## Solo runs encode their 32-bit seed in base 36 on the phone module. Hosts already have it
## as an integer. Older handcrafted run IDs keep a deterministic fallback.
static func seed_number(value: Variant) -> int:
	if value is int or value is float: return int(value)
	var raw := String(value)
	var result := 0
	if raw.length() > 0 and raw.length() <= 7:
		for i in raw.length():
			var digit := "0123456789abcdefghijklmnopqrstuvwxyz".find(raw.substr(i, 1))
			if digit < 0: return CampusTerminal.fnv(raw)
			result = result * 36 + digit
		return result
	return CampusTerminal.fnv(raw)


func draw(s: Dictionary, run_seed: Variant) -> String:
	if s["seed"] == "": s["seed"] = str(seed_number(run_seed))
	var rng := RandomNumberGenerator.new()
	rng.seed = int(s["seed"]) + int(s["sequence"])
	var roll := rng.randf()
	var outcome := ""
	if roll < teleport_chance:
		outcome = "teleport"
	elif roll < teleport_chance + ability_chance:
		var pool := enabled()
		if not pool.is_empty(): outcome = pool[rng.randi_range(0, pool.size() - 1)]
	s["rng"] = str(rng.state)
	s["sequence"] = int(s["sequence"]) + 1
	return outcome


static func suspend(s: Dictionary) -> void:
	s["unseen"] = 0.0
	s["ability"] = ""
	s["remaining"] = 0.0
	s["breath"] = 0.0


## A protected interval freezes the cadence. Losing sight of the patrol starts a fresh continuous
## observation window. An occupied ability slot consumes its roll without replacing the active one.
func advance(s: Dictionary, dt: float, run_seed: Variant, hidden: bool, paused: bool) -> String:
	s["cooldown"] = maxf(0.0, float(s["cooldown"]) - dt)
	if paused or not hidden:
		suspend(s)
		if not paused: s["elapsed"] = 0.0
		return ""
	var before := float(s["unseen"])
	s["unseen"] = minf(unseen_delay, before + dt)
	var eligible_dt := maxf(0.0, dt - (float(s["unseen"]) - before))
	if eligible_dt <= 0.0: return ""
	var cue := ""
	if s["ability"] != "":
		s["remaining"] = maxf(0.0, float(s["remaining"]) - eligible_dt)
		if float(s["remaining"]) <= 1e-7 or s["ability"] not in enabled():
			s["ability"] = ""
		elif s["ability"] == "quiet":
			s["breath"] = float(s["breath"]) - eligible_dt
			if float(s["breath"]) <= 1e-7:
				s["breath"] = 6.0
				cue = "breath"
	s["elapsed"] = float(s["elapsed"]) + eligible_dt
	if float(s["elapsed"]) + 1e-7 < cadence: return cue
	s["elapsed"] = maxf(0.0, float(s["elapsed"]) - cadence)
	var outcome := draw(s, run_seed)
	if outcome == "teleport":
		return outcome if float(s["cooldown"]) <= 0.0 else cue
	if outcome != "" and s["ability"] == "":
		s["ability"] = outcome
		s["remaining"] = ability_duration
		s["breath"] = 6.0
		return outcome
	return cue


static func special(scene: String) -> bool:
	return scene in CampusSpace.SEPARATE or scene.begins_with("lift_")
