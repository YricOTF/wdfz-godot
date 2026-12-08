class_name WudaKidModule
extends FeatureModule
## Hidden additive starting gift; never replaces the chosen talent or enters its random pool.
const REACTION_WINDOW_BONUS := 0.15
const ACTION_COOLDOWN_CHANGE := -0.10
const CHANCE := .03
const TELL_AFTER := 6.0
const LINE := "我：书包侧袋里有一支手电。……小时候在珞珈山上跑，天一黑就得带着它。"
var on := false
var told := false
var t := 0.0
var via := ""
var _story: StoryModule


func _init(story: StoryModule = null) -> void:
	_story = story


## Scales a signed change from the ordinary rate using this student's current run.
func factor(hard_delta: float) -> float:
	if not on:
		return 1.0
	var strength := 0.75 if _story != null and _story.diff == "easy" else 1.0
	return 1.0 + hard_delta * strength


func reaction_window_mul() -> float:
	return factor(REACTION_WINDOW_BONUS)


func action_cooldown_mul() -> float:
	return factor(ACTION_COOLDOWN_CHANGE)


func module_id() -> StringName:
	return &"story.wuda_kid"


func reset() -> void:
	on=false
	told=false
	t=0
	via=""


func capture() -> Dictionary:
	return {"on":on,"told":told,"t":t,"via":via}


func validate(data: Dictionary) -> String:
	if not data.get("on") is bool or not data.get("told") is bool or not SaveSchema.number_in(data.get("t"),0,1e12) or not data.get("via") in ["","menu","chance"]:
		return "开局侧袋状态无效"
	return ""


func restore(data: Dictionary) -> void:
	on=data["on"]
	told=data["told"]
	t=data["t"]
	via=data["via"]


func start(armed: bool, roll: float, speedrun: bool, bag: InventoryModule = null) -> bool:
	if speedrun:
		reset()
		return false
	via="menu" if armed else ("chance" if roll<CHANCE else "")
	on=via!=""
	told=false
	t=0
	if on and bag != null:
		if bag.add("torch") and (bag.worn_pack.is_empty() or bag.hot[0] == null): bag.set_hot(0, "torch")
		bag.take_notices()
	return on


func tick(dt: float) -> String:
	if not on or told or dt<=0: return ""
	t+=dt
	if t<TELL_AFTER: return ""
	told=true
	return LINE


static func tap(taps: Array, now_ms: float) -> bool:
	for i in range(taps.size()-1,-1,-1):
		if now_ms-float(taps[i])>=1600: taps.remove_at(i)
	taps.append(now_ms)
	if taps.size()<3: return false
	taps.clear()
	return true
