class_name EntranceExam
extends FeatureModule
## Personal classroom paper. The host owns the clock and the answer sheet in co-op.
const PER_SUBJECT := 5
const COUNT := 30
const LEGACY_KID_PASS := 27
const SECONDS := 600
const PERMUTATIONS := 24
const CAUGHT_SOURCE := "exam_caught"
const CAUGHT_LINE := "交出来"
const PEEK_ATTENTION := 14.0
const HARD_PEEK_ATTENTION := 20.0
const ATTENTION_PER_SECOND := 1.0
const INDEPENDENT_ATTENTION_RELIEF := 4.0
const MAX_CONSECUTIVE_RISK := 0.70
enum PeekResult { INVALID, ALREADY_SHOWN, NO_POWER, REVEALED, CAUGHT }
static var _subjects: Array = []

# An absent module in a legacy save means the student already woke up.
var phase := "done"
var score := -1
var _talents_awarded := false
var paper: Array = []
var answers: Array = []
var deadline := 0.0
var _peeked: Array[int] = []
var _independent_index := -1
var _attention := 0.0
var _attention_at := 0.0
var _kid: WudaKidModule


func _init(kid: WudaKidModule = null) -> void:
	_kid = kid


func qualifies_for_talents() -> bool:
	return _talents_awarded


func time_limit() -> float:
	return SECONDS * _kid.factor(.10) if _kid != null else float(SECONDS)


func module_id() -> StringName:
	return &"school.entrance_exam"


func reset() -> void:
	phase = "done"
	score = -1
	_talents_awarded = false
	paper = []
	answers = []
	deadline = 0
	_clear_assistance()


func _clear_assistance() -> void:
	_peeked.clear()
	_independent_index = -1
	_attention = 0.0
	_attention_at = 0.0


static func rows(subject: int) -> PackedStringArray:
	if _subjects.is_empty():
		for group: String in EntranceExamBank.BANK:
			_subjects.append(group.split("\n", false))
	return _subjects[subject]


## Read the loading-screen hint before the rest of a save is validated.
static func pending_in(snapshot: Dictionary) -> bool:
	var modules: Variant = snapshot.get("modules")
	if not modules is Dictionary: return false
	var wrapper: Variant = modules.get("school.entrance_exam")
	if not wrapper is Dictionary: return false
	var data: Variant = wrapper.get("data")
	return data is Dictionary and data.get("phase") in ["waiting", "writing", "graded"]


func prepare() -> void:
	reset()
	phase = "waiting"


func start(now: float, rng: RandomNumberGenerator) -> void:
	if phase != "waiting": return
	for subject in EntranceExamBank.SUBJECTS.size():
		var pool := range(rows(subject).size())
		for n in PER_SUBJECT:
			var draw := rng.randi_range(0, pool.size() - 1)
			var row := int(pool.pop_at(draw))
			paper.append(row * PERMUTATIONS + rng.randi_range(0, PERMUTATIONS - 1))
			answers.append(-1)
	if deadline == 0.0: deadline = now + time_limit()
	phase = "writing"


## Decode the saved permutation without relying on a future engine's shuffle algorithm.
func option_order(index: int) -> Array:
	var remaining := [0, 1, 2, 3]
	var order := []
	var code := int(paper[index]) % PERMUTATIONS
	for stride: int in [6, 2, 1, 1]:
		order.append(remaining.pop_at(floori(float(code) / stride)))
		code %= stride
	return order


func question(index: int) -> Dictionary:
	var subject := floori(float(index) / PER_SUBJECT)
	var row := floori(float(paper[index]) / PERMUTATIONS)
	var cells := rows(subject)[row].split("|")
	var choices := PackedStringArray()
	for option: int in option_order(index):
		choices.append(cells[option + 1])
	return {"subject": EntranceExamBank.SUBJECTS[subject], "text": cells[0], "choices": choices}


func answer(index: int, option: int, now: float) -> bool:
	if phase != "writing" or now >= deadline or index < 0 or index >= COUNT or option < 0 or option > 3: return false
	if not _peeked.is_empty() and answers[index] == -1 and not _peeked.has(index):
		_independent_index = index
		_attention = maxf(0.0, attention(now) - INDEPENDENT_ATTENTION_RELIEF)
		_attention_at = now
	answers[index] = option
	return true


static func peek_cost(difficulty: String) -> int:
	return 8 if difficulty == "hard" else 5


func attention(now: float) -> float:
	var elapsed := maxf(0.0, now - _attention_at)
	return maxf(0.0, _attention - elapsed * ATTENTION_PER_SECOND)


func peeked_option(index: int) -> int:
	return option_order(index).find(0) if _peeked.has(index) else -1


func consecutive_peek(index: int, now: float) -> bool:
	return attention(now) > 0.0 and (_independent_index < 0 or _independent_index == index)


func peek(index: int, now: float, phone: PhoneModule, difficulty: String) -> PeekResult:
	if phase != "writing" or now >= deadline or index < 0 or index >= COUNT or phone == null: return PeekResult.INVALID
	if _peeked.has(index): return PeekResult.ALREADY_SHOWN
	if not phone.spend_charge(peek_cost(difficulty)): return PeekResult.NO_POWER
	var consecutive := consecutive_peek(index, now)
	_peeked.append(index)
	_independent_index = -1
	var increase := HARD_PEEK_ATTENTION if difficulty == "hard" else PEEK_ATTENTION
	_attention = minf(100.0, attention(now) + increase)
	_attention_at = now
	if consecutive and _detection_roll() < minf(_attention / 100.0, MAX_CONSECUTIVE_RISK):
		reset()
		return PeekResult.CAUGHT
	return PeekResult.REVEALED


func _detection_roll() -> float:
	# Use the saved paper and the order of attempts so continuing cannot reroll
	# the same consecutive peek. Normalize the numbers read from JSON.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([PackedInt32Array(paper), PackedInt32Array(_peeked), CAUGHT_SOURCE])
	return rng.randf()


func submit() -> bool:
	if phase != "writing": return false
	score = 0
	for i in COUNT:
		if int(answers[i]) == option_order(i).find(0): score += 1
	var threshold := roundi(COUNT * _kid.factor(-.10)) if _kid != null else COUNT
	_talents_awarded = score >= threshold
	phase = "graded"
	paper.clear()
	answers.clear()
	_clear_assistance()
	deadline = 0
	return true


func wake() -> void:
	if phase == "graded":
		phase = "done"
		deadline = 0.0


func capture() -> Dictionary:
	if phase != "writing":
		var state := {"phase": phase, "score": score}
		if score >= 0: state["talents_awarded"] = _talents_awarded
		if deadline > 0.0: state["deadline"] = deadline
		return state
	var state := {"phase": phase, "score": -1, "paper": paper.duplicate(), "answers": answers.duplicate(), "deadline": deadline}
	if not _peeked.is_empty():
		state["peeked"] = _peeked.duplicate()
		state["independent_index"] = _independent_index
		if _attention_at > 0.0:
			state["attention"] = _attention
			state["attention_at"] = _attention_at
	return state


func validate(data: Dictionary) -> String:
	if data.get("phase") not in ["done", "graded", "writing", "waiting"] or not SaveSchema.is_integer(data.get("score"), -1, COUNT):
		return "考试状态无效"
	if data.phase == "graded" and int(data.score) < 0: return "考试成绩无效"
	if data.phase in ["writing", "waiting"] and int(data.score) != -1: return "试卷尚未评分"
	if data.has("talents_awarded"):
		if not data.talents_awarded is bool or int(data.score) < 0: return "考试奖励状态无效"
		if (data.talents_awarded and int(data.score) < LEGACY_KID_PASS) or (not data.talents_awarded and int(data.score) == COUNT):
			return "考试奖励与成绩不符"
	var has_attention := data.has("attention") or data.has("attention_at")
	if data.phase != "writing":
		if data.has("peeked") or data.has("independent_index") or has_attention: return "交卷后无法偷看"
		return "" if SaveSchema.number_in(data.get("deadline", 0), 0, 1e12) else "考试截止时间无效"
	if not SaveSchema.number_in(data.get("deadline"), 1, 1e12): return "考试截止时间无效"
	for key: String in ["paper", "answers"]:
		if not data.get(key) is Array or data[key].size() != COUNT: return "答卷长度无效"
	var seen := {}
	for i in COUNT:
		var subject := floori(float(i) / PER_SUBJECT)
		if i % PER_SUBJECT == 0: seen.clear()
		if not SaveSchema.is_integer(data.paper[i], 0, rows(subject).size() * PERMUTATIONS - 1): return "试题编号无效"
		var row := floori(float(data.paper[i]) / PERMUTATIONS)
		if seen.has(row) or not SaveSchema.is_integer(data.answers[i], -1, 3): return "答卷内容无效"
		seen[row] = true
	var peeked: Variant = data.get("peeked", [])
	var independent: Variant = data.get("independent_index", -1)
	if not peeked is Array or peeked.size() > COUNT or not SaveSchema.is_integer(independent, -1, COUNT - 1):
		return "答卷偷看记录无效"
	seen.clear()
	for index: Variant in peeked:
		if not SaveSchema.is_integer(index, 0, COUNT - 1) or seen.has(int(index)): return "答卷偷看记录无效"
		seen[int(index)] = true
	if int(independent) >= 0 and (seen.is_empty() or seen.has(int(independent)) or int(data.answers[int(independent)]) < 0):
		return "答卷独立作答记录无效"
	if has_attention and (seen.is_empty() or not SaveSchema.number_in(data.get("attention"), 0, 100)
		or not SaveSchema.number_in(data.get("attention_at"), 1, float(data.deadline))):
		return "答卷监考注意记录无效"
	return ""


func validate_snapshot(modules: Dictionary) -> String:
	var grade: Dictionary = modules.get("school.entrance_exam", {}).get("data", {})
	if grade.get("talents_awarded", false) and int(grade.score) < COUNT and not modules.get("story.wuda_kid", {}).get("data", {}).get("on", false):
		return "考试奖励与学生状态不符"
	if not grade.get("peeked", []).is_empty():
		if modules.get("story.talent", {}).get("data", {}).get("id") != "tech":
			return "答卷偷看记录与天赋不符"
		if not modules.get("items.bag", {}).get("data", {}).get("bag", []).has("phone"):
			return "答卷缺少使用过的手机"
	return ""


func restore(data: Dictionary) -> void:
	phase = data.phase
	score = int(data.score)
	# Previous settled papers used one threshold for both difficulties. Preserve that
	# verdict when upgrading a save. Papers still being written are graded at submit().
	var old_threshold := LEGACY_KID_PASS if _kid != null and _kid.on else COUNT
	_talents_awarded = bool(data.get("talents_awarded", score >= old_threshold))
	deadline = float(data.get("deadline", 0))
	paper = data.get("paper", []).duplicate()
	answers = data.get("answers", []).duplicate()
	_peeked.clear()
	for index: Variant in data.get("peeked", []): _peeked.append(int(index))
	_independent_index = int(data.get("independent_index", -1))
	# Earlier papers recorded hint history without a timestamp for their attention.
	_attention = float(data.get("attention", 0))
	_attention_at = float(data.get("attention_at", 0))
