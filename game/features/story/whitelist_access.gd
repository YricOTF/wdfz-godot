class_name WhitelistAccess
extends RefCounted
## One run, including dream retries and every team member, uses a single token.
const FILE := "/school/whitename/pass.txt"
const WIDTH := 8
const MISS_LIMIT := 3


static func code(run_seed: String) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(["register-v1", run_seed])
	return "%08d" % rng.randi_range(0, 99999999)


static func encoded(run_seed: String) -> String:
	var key := 1 + posmod(hash([run_seed, "xor"]), 255)
	var data := code(run_seed).to_ascii_buffer()
	for i in data.size(): data[i] ^= key
	return "XOR %02X %s" % [key, data.hex_encode()]


static func decode(text: String) -> String:
	var fields := text.split(" ")
	if fields.size()!=3 or fields[0]!="XOR" or fields[1].length()!=2 or fields[2].length()!=16: return ""
	if not fields[1].is_valid_hex_number(false) or not fields[2].is_valid_hex_number(false): return ""
	var key := fields[1].hex_to_int()
	var bytes := fields[2].hex_decode()
	for i in bytes.size():
		bytes[i] ^= key
		if bytes[i] < 48 or bytes[i] > 57: return ""
	return bytes.get_string_from_ascii()


static func fresh(run_seed: String) -> Dictionary:
	return {"seed": run_seed, "code": code(run_seed), "mask": 0, "miss": 0, "draw": 0}


static func valid(value: Variant) -> bool:
	if not value is Dictionary: return false
	if value.is_empty(): return true # pre-update slot, bound on session activation
	return value.get("seed") is String and value.seed.length() <= 64 and value.get("code")==code(value.seed) \
		and SaveSchema.is_integer(value.get("mask"),0,255) and SaveSchema.is_integer(value.get("draw"),0,2147483647) \
		and SaveSchema.is_integer(value.get("miss"),0,MISS_LIMIT)


static func draw(state: Dictionary) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([state.seed, "paper", int(state.draw)])
	state.draw = int(state.draw)+1
	var n := rng.randi_range(0,9)
	var mask := int(state.mask)
	if int(state.miss) >= MISS_LIMIT and mask != 255:
		var missing := []
		for i in WIDTH:
			if not mask & (1<<i): missing.append(i)
		n = missing[rng.randi_range(0,missing.size()-1)]
	if n < WIDTH and not mask & (1<<n):
		state.mask = mask | (1<<n)
		state.miss = 0
	else:
		state.miss = mini(MISS_LIMIT, int(state.miss)+1)
	return n


static func found(state: Dictionary) -> String:
	var result := ""
	for i in WIDTH:
		result += state.code[i] if int(state.mask) & (1<<i) else "·"
	return result
