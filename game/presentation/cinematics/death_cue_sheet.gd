class_name DeathCueSheet
extends RefCounted
## Omen, contact, loss, last subjective sound, clean tail. The catalogue supplies
## their actual scene-specific timecodes. Captions belong to the sound, not a HUD notice.
const SOUNDS := {
	"misread": ["dread.radio","death.misread","world.crackle","dread.whisper","ui.click"],
	"patrol": ["threat.precursor","dread.steps","dread.desk","world.chalkScratch","dread.call"],
	"garage": ["scene.hum","step.garage","step.garage","threat.breath","world.lampFlicker"],
	"car_entry": ["foley.door","world.creak","death.hand","threat.breath","foley.door"],
	"car_chase": ["scene.engine","step.squeak","death.shatter","distant.tinnitus","ui.click"],
	"san": ["distant.tinnitus","threat.heartLow","death.chalk","world.chalkScratch","foley.chalk"],
	"assimilation": ["dread.call","dread.chair","world.chalkScratch","dread.whisper","foley.chalk"],
	"trash": ["world.creak","death.trash","dread.knock","threat.breath","ui.click"],
	"liftdoor": ["foley.door","threat.breath","death.liftdoor","world.creak","void.ping"],
	"drown": ["world.patter","anomaly.raindots","death.drown","threat.breath","world.drip"],
	"swarm": ["world.moth","world.mothThump","death.swarm","world.moth","world.moth"],
	"follow": ["world.chant","step.track","death.follow","world.chant","step.track"],
	"ring": ["world.chalkScratch","anomaly.rite","death.ring","foley.chalk","world.chalkScratch"],
	"neck": ["dread.steps","world.creak","death.neck","threat.breath","step.road"],
	"twin": ["step.roof","dread.steps","death.twin","dread.whisper","foley.door"],
	"floor": ["foley.cupFall","anomaly.cup","death.floor","threat.breath","foley.cupHit"],
	"campus_fall": ["void.gust","step.roof","void.fall","distant.tinnitus","void.gust"],
	"paper_sender": ["dread.knock","foley.chalk","dread.run","world.crackle","foley.chalk"],
	"window_gaze": ["threat.breath","dread.knock","death.gaze","threat.breath","world.creak"],
	"mirror": ["world.drip","step.wet","death.twin","threat.breath","ui.click"],
	"laugh": ["distant.giggle","dread.whisper","death.laugh","threat.breath","distant.giggle"],
	"trap_out": ["world.creak","foley.door","death.loop","dread.steps","foley.door"],
	"trap_wall": ["step.road","foley.stairs","death.squeeze","threat.breath","world.creak"],
	"trap_beg": ["dread.call","step.road","death.face","dread.whisper","dread.steps"],
	"void": ["void.ping","foley.door","death.void","void.gust","void.moan"],
	"crowd": ["event.liftOverload","threat.breath","death.crowd","threat.heartLow","void.ping"],
	"abyss": ["void.gust","void.fall","death.abyss","threat.breath","void.thud"],
	"rules_knock": ["dread.knock","threat.breath","world.chalkScratch","dread.whisper","dread.call"],
	"freeze": ["world.creak","anomaly.cold","death.freeze","threat.breath","world.creak"],
	"deep": ["dread.chair","anomaly.feast","death.deep","dread.hum","foley.cupHit"],
	"bell": ["distant.ball","event.bigBell","death.bell","distant.tinnitus","event.bell"],
}
const CAPTIONS := {
	"misread":["［话筒里有电流声］","［广播声变成了你的声音］","［扬声器失真］"],
	"patrol":["［灯闪了三下，走廊里有脚步］","［有人点到你的名字］","到。"],
	"garage":["［车库里只剩下灯管的嗡鸣］","［脚步又近了一步］","［车灯熄灭］"],
	"car_entry":["［车顶灯亮了］","［后座响了一声］","［车门关上］"],
	"car_chase":["［引擎声变尖］","［前窗裂开］","［电台停了］"],
	"san":["［耳鸣］","［心跳停了］","［粉笔落地］"],
	"assimilation":["［讲台上点到了你的名字］","［椅脚擦过地面］","［有人继续写字］"],
	"trash":["［塑料袋在桶里响］","［桶壁上有敲击声］","［桶盖扣紧］"],
	"liftdoor":["［电梯门正在合拢］","［门缝里响起呼吸声］","［电梯到层］"],
	"drown":["［雨点落在镜头上］","［雨声沉入水下］","［最后一滴水］"],
	"swarm":["［灯边有扑翅声］","［蛾翼擦过眼睑］","［扇翅声远去］"],
	"follow":["一、二、三、四。","［七双脚同时落下］","［操场上只剩脚步声］"],
	"ring":["［粉笔划过地面］","［圈合上了］","［粉笔停下］"],
	"neck":["［围栏外有脚步声］","［栏杆扭动］","［脚步远去］"],
	"twin":["［两串脚步错了半拍］","［两串脚步重合］","［楼梯门关上］"],
	"floor":["［头顶一声闷响］","［杯口里传来呼吸］","［白杯轻轻落地］"],
	"campus_fall":["［栏杆回弹，风声骤起］","［只剩风声］","［天台上的风］"],
	"paper_sender":["［窗户被拍了两下］","［纸张展开］","［最后一架纸飞机落地］"],
	"window_gaze":["［窗外有人呼吸］","［一只手按在玻璃上］","［窗框轻响］"],
	"mirror":["［水龙头滴水］","［镜里的人先迈了一步］","［灯熄了］"],
	"laugh":["［你轻轻笑了一声］","［身边的笑声同时停下］","［远处还有一声笑］"],
	"trap_out":["［衣服擦过铁门］","［铁门反复打开］","［门轴响了一下］"],
	"trap_wall":["［手掌擦过砖面］","［墙内传来呼吸声］","［砖面轻响］"],
	"trap_beg":["请问……","你知道怎么出去吗？","［脚步渐远］"],
	"void":["［门缝里传来声响］","［门上的标记变了］","［远处的低鸣］"],
	"crowd":["［满员蜂鸣］","［身后有人呼吸］","［电梯到层］"],
	"abyss":["［风从脚下升起］","［手电开关声］","［远处一声闷响］"],
	"rules_knock":["［门外响了三下］","［名牌上有粉笔摩擦声］","在吗？查寝。"],
	"bell":["［远处传来钟声］","［钟声越来越近］","［第十三下］"],
	"deep":["［椅脚挪动］","［餐具轻响］","［餐厅恢复安静］"],
	"freeze":["［窗缝发出轻响］","［布料擦过衣架］","［衣架摇晃］"],
}

static func script_for(id: String) -> Array:
	var family := id if SOUNDS.has(id) else String(DeathSceneCatalog.PREVIEW_FAMILIES.get(id,id))
	var sounds: Array = SOUNDS[family]
	var captions: Array = CAPTIONS[family]
	var b: Dictionary = DeathSceneCatalog.BEATS[id]
	var loss := float(b.jolt) if b.jolt >= 0 else float(b.loss[0]) + .04
	var impact_gain := .68 if b.budget == "strong" else (.48 if b.budget == "soft" else .34)
	return [
		[0.0,sounds[0],{"k":.5,"ambient":true,"subtitle":captions[0]}],
		[b.contact[0],sounds[1],{"k":.46,"ambient":true}],
		[loss,sounds[2],{"k":impact_gain,"subtitle":captions[1]}],
		[b.last[0],sounds[3],{"k":.38,"lp":.24,"cinematic_close":true,"ambient":true}],
		[b.coda[0],sounds[4],{"k":.43,"subtitle":captions[2]}],
	]
