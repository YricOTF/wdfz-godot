class_name DeathSceneCatalog
extends RefCounted
## Presentation identities are separate from gameplay FX and persistent death sources.
## [title, set / action family, seconds]. Replays resolve the same source as live deaths.
const SCENES := {
	"patrol":["巡察者 · 最后一次点名","rollcall",5.4],
	"garage":["车库 · 灯下的长影","garage",5.8],
	"car_entry":["后座 · 多出的乘客","backseat",5.6],
	"car_chase":["追车 · 路的尽头","crash",5.4],
	"san":["失神 · 教室被擦去","classroom",6.0],
	"assimilation":["同化 · 永久留座","classroom",6.4],
	"trap_out":["正门 · 重复的出口","corridor",6.0],
	"trap_wall":["围墙 · 合拢的缝隙","corridor",6.0],
	"trap_beg":["问路人 · 没有脸的方向","face",5.6],
	"trash":["食堂后勤间 · 从里面关上","trash",5.6],
	"liftdoor":["电梯 · 门缝里的来客","door",6.0],
	"crowd":["满员 · 遗落的学生证","crowd",5.4],
	"grip":["拘留 · 被划去的名字","rollcall",4.6],
	"neck":["围栏 · 越过横杆的头","fence",5.8],
	"shadow":["黑影 · 最后一束灯光","garage",4.6],
	"twin":["分身 · 迟到半拍","double",6.2],
	"shatter":["破裂 · 玻璃后的世界","crash",4.6],
	"drown":["暴雨 · 水面越过视线","flood",6.0],
	"water":["积水 · 颠倒的窗光","flood",4.8],
	"freeze":["寒冷 · 挂起的校服","frost",4.6],
	"stare":["注视 · 全班转头","classroom",4.8],
	"voice":["广播 · 只剩下你的声音","broadcast",4.6],
	"bell":["钟声 · 停在最后一下","bell",4.8],
	"follow":["队列 · 多出来的位置","assembly",6.4],
	"deep":["食堂 · 永远到不了的餐桌","banquet",4.8],
	"floor":["水杯 · 杯口成为天空","cup",5.4],
	"ring":["仪式 · 空缺被补齐","ritual",6.0],
	"loop":["走廊 · 出口退后一步","corridor",4.8],
	"lamps":["灯列 · 黑暗逐盏走近","corridor",4.8],
	"laugh":["笑声 · 笑容越过边框","face",5.6],
	"swarm":["蛾群 · 扑灭最后的灯","swarm",6.0],
	"gaze":["拍肩 · 回头的人","face",4.8],
	"window_gaze":["窗外 · 玻璃上的呼吸","face",6.2],
	"paper_sender":["纸飞机 · 飞回来的信","paper",6.4],
	"misread":["通告 · 最后一行字","broadcast",5.6],
	"campus_fall":["坠落 · 向上流动的窗","fall",5.4],
	"void":["迷失 · 没有出口的白廊","void",5.0],
	"abyss":["深渊 · 最后的落脚点","abyss",5.0],
	"vignette":["失焦 · 空下来的课桌","classroom",4.6],
	"hand":["后排 · 肩膀上的重量","backseat",4.6],
	"names":["名册 · 下一行是你","rollcall",4.6],
	"chalk":["黑板 · 擦不掉的人影","classroom",4.6],
	"mirror":["镜面 · 倒影先动了","mirror",6.0],
	"face":["面孔 · 多出来的笑","face",4.6],
	"squeeze":["窄廊 · 墙在呼吸","corridor",4.6],
	"slit":["纸缝 · 另一面的眼睛","paper",4.6],
	"wall":["墙面 · 被抹掉的门","corridor",4.6],
	"rules_knock":["寝室 · 门外第三声","door",7.0],
	"exam_caught":["交出来","classroom",4.4],
}

const SOURCE_SCENES := {
	"an:rain":"drown", "an:moth":"swarm", "an:exercise":"follow",
	"an:rite":"ring", "an:necker":"neck", "an:twin":"twin", "an:cup":"floor",
	"void_lost":"void", "void_fall":"abyss", "x.rules.knock":"rules_knock",
}

## Authored beat boundaries in seconds, impact budget, closing mask and physical coda subject.
const DIRECTION := {
	"misread": [Vector4(1.0, 2.5, 4.1, 5.0), "soft", 0, "speaker"],
	"patrol": [Vector4(0.9, 2.4, 4.0, 4.9), "strong", 0, ""],
	"garage": [Vector4(1.0, 2.8, 4.4, 5.2), "soft", 0, "lane"],
	"car_entry": [Vector4(0.9, 2.6, 4.2, 5.0), "strong", 5, "vehicle"],
	"car_chase": [Vector4(1.0, 2.2, 3.8, 4.8), "strong", 2, ""],
	"san": [Vector4(1.1, 2.7, 4.3, 5.4), "soft", 6, ""],
	"assimilation": [Vector4(1.1, 2.8, 4.4, 5.6), "quiet", 6, "seat"],
	"trash": [Vector4(0.8, 2.2, 3.4, 4.8), "quiet", 7, "bin"],
	"liftdoor": [Vector4(1.0, 2.4, 3.8, 5.0), "strong", 8, "lift"],
	"drown": [Vector4(1.0, 2.8, 4.2, 5.2), "quiet", 1, "puddle"],
	"swarm": [Vector4(1.0, 2.6, 4.0, 5.2), "quiet", 5, ""],
	"follow": [Vector4(1.1, 2.8, 4.4, 5.6), "soft", 0, "line"],
	"ring": [Vector4(1.0, 2.6, 4.2, 5.4), "soft", 0, "circle"],
	"neck": [Vector4(1.0, 2.6, 4.0, 5.0), "strong", 4, "rail"],
	"twin": [Vector4(1.0, 2.6, 4.0, 5.2), "soft", 0, "stairs"],
	"floor": [Vector4(0.8, 2.2, 3.4, 4.6), "quiet", 7, "cup"],
	"campus_fall": [Vector4(0.8, 2.4, 3.8, 4.6), "quiet", 3, "roof"],
	"paper_sender": [Vector4(1.0, 2.6, 4.2, 5.4), "soft", 9, "paper"],
	"window_gaze": [Vector4(1.1, 2.8, 4.4, 5.4), "strong", 5, "window"],
	"mirror": [Vector4(1.0, 2.6, 4.2, 5.4), "soft", 0, ""],
	"laugh": [Vector4(1.0, 2.6, 4.0, 4.8), "strong", 5, ""],
	"trap_out": [Vector4(1.0, 2.6, 4.2, 5.4), "soft", 9, ""],
	"trap_wall": [Vector4(1.0, 2.6, 4.2, 5.2), "quiet", 4, "prints"],
	"trap_beg": [Vector4(1.0, 2.8, 4.0, 5.0), "strong", 0, ""],
	"void": [Vector4(0.9, 2.25, 3.6, 4.5), "quiet", 10, ""],
	"crowd": [Vector4(0.97, 2.43, 3.89, 4.86), "strong", 8, "card"],
	"abyss": [Vector4(0.9, 2.25, 3.6, 4.5), "quiet", 10, ""],
	"rules_knock": [Vector4(1.26, 3.15, 5.04, 6.3), "soft", 8, ""],
	"exam_caught": [Vector4(.78, 1.8, 3.0, 3.72), "soft", 0, ""],
}
const PREVIEW_FAMILIES := {
	"grip": "patrol",
	"names": "patrol",
	"shadow": "garage",
	"hand": "car_entry",
	"shatter": "car_chase",
	"water": "drown",
	"freeze": "swarm",
	"stare": "san",
	"vignette": "san",
	"chalk": "san",
	"voice": "misread",
	"bell": "misread",
	"deep": "floor",
	"loop": "trap_out",
	"lamps": "trap_out",
	"wall": "trap_wall",
	"squeeze": "trap_wall",
	"slit": "trap_out",
	"gaze": "window_gaze",
	"face": "laugh",
}
const PRECUE := {
	"misread": "稿纸上的墨水颜色和日期，和播音记录本对不上。",
	"patrol": "灯按拍子闪了，走廊里有不属于你的脚步。",
	"garage": "它一直没动。是你在往前走。",
	"car_entry": "拉车门的那几秒里，车道上的黑影还在。",
	"car_chase": "路牌在路口前就告诉了你方向。",
	"san": "耳鸣变尖、心跳变慢的时候，就该离开了。",
	"assimilation": "你在座位上坐得太久了。",
	"trash": "没有证据说这只桶通向外面。",
	"liftdoor": "它看着你走进电梯。门要立刻关。",
	"an:rain": "雨点在地上排成了字。",
	"an:moth": "蛾子先扑向的是灯。",
	"an:exercise": "队尾有一个空位。",
	"an:rite": "圈上有一个缺口，正在被补上。",
	"an:necker": "墙外的人一直跟着你走。",
	"an:twin": "他的脚步和你的，差了半拍。",
	"an:cup": "头顶的窗台上有东西在晃。棚下是安全的。",
	"campus_fall": "那段栏杆外面写着「外侧悬空」。",
	"paper_sender": "窗被拍了两下。",
	"window_gaze": "窗后有呼吸声。",
	"mirror": "镜子里的它比你先动了。",
	"laugh": "你一直在笑。",
	"trap_out": "门缝不是门。",
	"trap_wall": "墙外的路，没有人走过。",
	"trap_beg": "他一直背对着你。",
	"void_lost": "门缝亮了一下。",
	"crowd": "楼层数字跳动的时候，蜂鸣声已经响了。",
	"void_fall": "脚下的白线在边缘断开了。",
	"x.rules.knock": "熄灯后，门外响了三声。",
	"exam_caught": "鞋底停在了你的椅子旁。",
	"rules_knock": "熄灯后，门外响了三声。",
}
# Fraction of the original shot at which the single impact occurs.
const JOLTS := {"patrol":.50,"car_entry":.55,"car_chase":.40,"liftdoor":.40,"neck":.48,
	"window_gaze":.62,"laugh":.70,"trap_beg":.58,"crowd":.52}
const PHASES := ["omen", "contact", "loss", "last", "coda"]
const SHORT_SECONDS := 1.8
static var BEATS: Dictionary = _make_beats()

static func _make_beats() -> Dictionary:
	var result := {}
	for id: String in SCENES:
		var family := String(PREVIEW_FAMILIES.get(id, id))
		var row: Array = DIRECTION[family]
		var cuts: Vector4 = row[0] / float(SCENES[family][2])
		var stops := [0.0, cuts.x, cuts.y, cuts.z, cuts.w, 1.0]
		var sheet := {"budget": row[1], "jolt": JOLTS.get(family,lerpf(cuts.y,cuts.z,.26)) if row[1] != "quiet" else -1.0,
			"veil": row[2], "aftermath": row[3] if DIRECTION.has(id) else "", "short": DIRECTION.has(id)}
		for n in PHASES.size():
			sheet[PHASES[n]] = [stops[n], stops[n+1]]
		result[id] = sheet
	return result

static func beat(id: String, progress: float) -> Dictionary:
	var sheet: Dictionary = BEATS[id]
	var t := clampf(progress, 0.0, 1.0)
	for phase: String in PHASES:
		var span: Array = sheet[phase]
		if t < span[1] or phase == "coda":
			return {"name": phase, "progress": inverse_lerp(span[0], span[1], t)}
	return {}

static func variant_for(id: String, count_including_this_death: int, replay: bool = false) -> String:
	if id != "patrol" and not replay and count_including_this_death >= 3 and BEATS.get(id,{}).get("short",false):
		return "short"
	return "full"

static func sample_time(id: String, seconds: float, variant: String) -> float:
	var duration := float(SCENES[id][2])
	if variant != "short": return clampf(seconds / duration, 0, 1)
	var sheet: Dictionary = BEATS[id]
	if seconds < .6: return lerpf(0, sheet.omen[1], clampf(seconds/.6,0,1))
	if seconds < 1.2: return sheet.loss[1] - (1.2-seconds) / duration
	return lerpf(sheet.coda[0], 1, clampf((seconds-1.2)/.6,0,1))

## These deaths explicitly enter an impossible space. Ordinary causes stay on site.
const SPACE_TRANSITIONS := ["crowd", "void", "abyss"]

static func uses_live_world(id: String) -> bool:
	return SCENES.has(id) and not SPACE_TRANSITIONS.has(id)

static func resolve(source: String, effect: String) -> String:
	if SCENES.has(source): return source
	if SOURCE_SCENES.has(source): return String(SOURCE_SCENES[source])
	return effect if SCENES.has(effect) else ""

static func title(id: String) -> String:
	return String(SCENES[id][0]) if SCENES.has(id) else id

static func layout(id: String) -> String:
	return String(SCENES[id][1]) if SCENES.has(id) else ""

static func lengths() -> Dictionary:
	var result := {}
	for id: String in SCENES: result[id] = float(SCENES[id][2])
	return result
