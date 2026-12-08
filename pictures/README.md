# 测试截图索引

按 `CLAUDE.md` 约定，每次改动的测试截图放在 `pictures/<轮次或主题>/`，文件名写清楚内容，并在下表加一行。截图记录视口、渲染方式、画质、地点、操作和是否注入状态；截图只能证明所显示的画面，不能替代断言或完整游玩。

框架阶段（PR #1）的截图在 `docs/images/`，这里不重复收录。

| 目录 | 内容 |
| --- | --- |
| [恐怖入场与书包](恐怖入场与书包/) | Godot 4.7.2 Vulkan Mobile 软件渲染。1280×720 主菜单、定格的黑胶加载进度、开局课桌与大号书包，844×390 触屏布局下的普通书包、放下确认和双手物品栏。物品组合和加载进度为截图用状态。 |
| [巡察与氛围](巡察与氛围/) | 2026-12-04，Godot 4.7.2，Vulkan Mobile 软件渲染，1056×620。三张固定机位的教学楼走廊截图记录左后方笑声字幕、在两米处散去前的黑影，以及低 SAN 时走廊尽头的同学。截图指定了事件和时间轴，另有二十分钟游玩统计。 |
| [液态玻璃恐怖风界面](液态玻璃恐怖风界面/README.md) | HUD、菜单、文档、结算与触屏布局。两个渲染器、两种尺寸、三档玻璃与三种背景，共 432 幅。 |
| [校园地图重构](校园地图重构/) | 2026-12-04 用户手稿与游戏关卡设计图。01–02 为第一版手绘总图，04–05 为第二版手绘总图（已裁剪转正）；03、06 为按第一、二版手稿整理的新地图草案（北在上），并与游戏内现状总图对照，红圈为待用户确认项，用 HTML／SVG 绘制后由 Chromium 2 倍取图；07 为巡察者与氛围的手写要求；09 为用户对草案 v2 五个问题的手写回答，08 为据此修改的草案 v3（加回钟楼、确认栏杆／旗杆／1F 走廊、标出比教学楼地面高约半层的花园宿舍食堂高台）。10 为用户确认的米制关卡尺寸图。11、12 在游戏中以玩家眼高从行政楼一楼门槛望向连廊，在地面望向地下车库人行入口。两张为 Godot 4.7.2、Vulkan Mobile、1280×720、第 2 档模型的固定相机画面。 13、14 是实际游戏中的横屏和竖屏校园总图，15 是菜单从新教学区拍摄的全景。 |
| [校园地图三图对照](校园地图重构/16-手稿-草案-实装三图对照.jpg) | 2026-12-04 复核：用户第二版手稿（转 180°，北在上）、草案 v3 与游戏米制图并排对照，PIL 拼图，不是实机画面。 |
| [手稿复核米制图](校园地图重构/18-手稿复核米制图.png) | 18 为确认尺寸图。19、20 分别是 1280×720 与 420×900 的新版校园卫星图界面。21 为从更新后的校园绘制的八向菜单全景。22 是教学楼走廊的花屏与声音字幕。游戏截图使用 Godot 4.7.2、Vulkan Mobile。 |
| [教学楼东梯](校园地图重构/23-教学楼东梯一楼梯段.jpg) | 教学楼一楼东梯入口望向首段楼梯，显示东梯避开走廊侧墙后的通行空间。使用 Godot 4.7.2 和 Vulkan Mobile 渲染第 2 档模型。 |
| [夜间教学楼菜单](夜间教学楼菜单/) | Godot 4.7.2 软件 Vulkan 实机取帧。1280×720 的 Forward+ 画面用键盘从片头进入主菜单、天赋档案和四人选角。Vulkan Mobile 的通关记录由主菜单打开，844×390 的横屏截图使用模拟触摸和 150% 字号。 |
| [行政楼办公室陈设对照](行政楼办公室/一至四楼办公室陈设对照.webp) | 从相同的玩家眼高逐层拍摄接待区、会议室、档案室和文书室，展示新增家具。Godot 4.7.2 Vulkan Mobile 软件渲染，午间照明，一、二楼为模型第 2 档，三楼第 0 档，四楼第 3 档。 |
| [行政楼一至四楼电脑调整对照](行政楼办公室/一至四楼电脑调整对照.webp) | 每层拍摄一个撤去显示器的工位，左右两列为同一机位、同一午间照明下的调整前后画面。Godot 4.7.2 Vulkan Mobile 软件渲染，一、二楼使用模型第 2 档，三楼使用第 0 档，四楼使用第 3 档。 |
| [行政楼办公室](行政楼办公室/分室布局实机.webp) | Godot 4.7.2，Vulkan Mobile 软件渲染。取游戏的行政楼模型、午间照明和固定的玩家眼高机位，记录会议室、档案室、教职工办公室和校长办公室。教职工办公室为最低模型档，其余为第 2 档。 |
| [校园交互与触屏](校园交互与触屏/) | Godot 4.7.2，Vulkan Mobile 软件渲染，使用触摸事件。390×844 竖屏展示手电筒的物品操作和丢弃确认。844×390 横屏展示教室门的交互提示，以及同时转向和踩油门时的驾驶视野。测试指定了门前位置、背包物品和驾驶起点。四人坐姿对照使用游戏内角色、教学楼桌椅和同一侧面镜头，在单独打光的测试场景取帧。 |
| [合作角色](合作角色/) | [四人全身](合作角色/四人全身.webp)和[四人近景](合作角色/四人近景.webp)取自 Godot 4.7.2 的选角场景，使用 Vulkan Forward+ 软件渲染。[体型前后对照](合作角色/四人体型前后对照.webp)固定镜头、地面、灯光和待机取帧，每组左侧为旧骨架，右侧为重新绑定的骨架。[侧身与坐姿](合作角色/四人侧身与坐姿.webp)记录手臂自然垂下和双手放在膝上的画面。 |
| [教学楼北侧柱廊](教学楼北侧柱廊/) | Godot 4.7.2，Vulkan Mobile 软件渲染，960×480，最低画质。座位、教室门内、走廊和广场四张图固定在正午，打开教室门、采用考试光照并隐藏 HUD。课桌材质对照图使用相同条件，左为修复前，右为修复后。另有一张交卷醒来后的走廊实录，保留游戏 11:40 的里世界光照，与正午走廊图使用同一机位。 |
| [正常校园考试](正常校园考试/) | Godot 4.7.2，Vulkan Mobile 软件渲染，横屏 844×390，最低画质。用界面操作签名、答题、交卷。醒来一帧取自完整分镜时间轴的约 87%，此时整间教室一起转向玩家。 |
| [实景校园](实景校园/) | 2026-11-22，Godot 4.6.3，Vulkan Mobile。固定第一人称相机，使用白日常景光照。两张拼图分别记录改模后的教学楼正门、橙色连廊、球场、地理园，以及教室、化学实验室、宿舍和食堂。 |
| [里世界师生与异象](里世界师生与异象/) | Godot 4.6.3 Vulkan Mobile，教学楼和大操场。校园实拍展示醒来后的同学、老师、巡察者、做操队列、粉笔字和点名册。动图展示转头、搜查与锁定、做操慢半拍。使用 `tools/capture/capture_otherworld.gd` 固定机位和事件时刻，原始视口 960×540。 |
| [迁移一致性](迁移一致性) | 原场景边界修复、触屏与特殊空间、隐藏演出等迁移验证；具体批次与限制见[迁移一致性验证](../docs/迁移一致性验证.md)。2026-11-08 新增《盗梦空间》：Godot 4.6.3 Compatibility / Mesa llvmpipe，1280×720；`tools/capture/capture_inception.gd` 经实际拾取、睡眠与坠落触发，注入机位、随机值和 CG 进度，无后期调色。 |
| [正式校园建筑](正式校园建筑) | 2026-11-06，Godot 4.6.3，Xvfb + Compatibility（Mesa llvmpipe 软件渲染），1280×720，`tools/capture/capture_campus.gd` 直接摆放机位（注入位置，非自然行走）。灯光是占位环境光，不代表旧版灯光：教学楼 1F 开局起身位置、走廊、南门门槛（门外黑——门里看门外的表现尚未移植）、室外教学楼正门与行政楼方向、行政楼 1F、食堂、北宿舍 1F、地下车库、钟楼 |
| [楼层通行与校园日程](楼层通行与校园日程) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_campus.gd` 注入机位，占位灯光：西楼梯井一楼平台、连廊二、教学楼一楼电梯门与「E · 电梯」提示、开局教室的 HUD（地点、时段、时间不明） |
| [灯光](灯光) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_lighting.gd` 注入时刻与机位：教学楼 1F 教室 11:40 与 23:00、教学楼前 11:40、19:10、23:20。对照旧仓库 `pictures/恐怖氛围加强/` 校准换算系数，仍是近似（没有旧版后期的颗粒、暗角与 SAN 画面） |
| [巡察者](巡察者) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，注入机位与巡察者位置：教学楼 1F 走廊里迎面走来的巡察者；躲在储物柜里的柜缝画面与「E · 出来」提示 |
| [异象](异象) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_anomaly.gd` 强制开启异象：教学楼走廊平常与停电；操场平常与大暴雨（天色压暗、浓雾） |
| [结局路线](结局路线) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_routes.gd` 注入状态与机位：西小门闸机与交互提示、白名单验证第 1 题、三题答完闸机亮绿灯、《白名单》真结局卡 |
| [异象画面](异象画面) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_anomaly.gd` 强制开启异象并注入数据：操场的大暴雨雨线、做操的人群、仪式圈与蜡烛、黑板字（占位几何，无声音） |
| [成就](成就) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_menu.gd` 注入解锁：主菜单（成就与声音按钮），成就列表（解锁显示回忆句、未解锁只显示名称） |
| [死亡演出](死亡演出) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_death.gd` 以固定进度 0.7 直接显示叠层（非真实死亡流程）：收拢暗角、水面上涨、闪烁斑点、两侧压来 |
| [车库与开车](车库与开车) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_garage.gd` 注入位置与驾驶状态：手电照着车道上的黑影；校外道路上的路障与「出城／回校」路牌（占位几何） |
| [设施与传送门](设施与传送门) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_portal.gd` 注入位置与门已打开的状态：物理实验室隧道；实验台前撑开的光圈（占位） |
| [广播与放学](广播与放学) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_broadcast.gd` 注入位置与长铃状态：广播站菜单；离校人群走向北门（占位胶囊体）；`tools/capture/capture_mic.gd`：话筒面板（四页稿在手、正在朗读，进度条、「松开停播」，门禁已上报的提示） |
| [手机与网安仙人](手机与网安仙人) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_terminal.gd` 注入手机已联网的状态，通过界面信号输入三条命令：机房电脑的模拟 Linux 终端 |
| [天赋](天赋) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720 与 720×1280，`tools/capture/capture_menu.gd`：新游戏的天赋选择（横屏、竖屏可滚动） |
| [异象画面](异象画面)（第二批） | 2026-11-07，同上设置，`tools/capture/capture_anomaly.gd`：走廊里全体回头的脸、盛宴长桌与碗碟热气（占位几何） |
| [天赋](天赋)（开场） | 2026-11-07，同上：前情提要的一页 |
| [同学](同学) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_classroom.gd`：开局座位看到的同学；注入违规 75 后全班转向我（占位胶囊体） |
| [感官反馈](感官反馈) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_sensory.gd`：教学楼 1F 同一走廊在 SAN 100、35、8 时的画面（收窄、失焦、褪色、灯管灯晕；2026-11-07 换成照旧版公式的新着色器） |
| [体检日](体检日) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_checkup.gd` 注入第三天为体检日、10:25：行政楼一楼走廊排队的人与门牌、身高尺与体重秤、视力表（占位几何） |
| [声音字幕](声音字幕) | 历史截图。2026-11-07，教学楼 1F 的下课铃与敲门声字幕，1280×720。现版该处显示调查引导。 |
| [氛围](氛围) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_dread.gd`：同一天第二次回到教学楼 1F 时地上的纸条（回访变化）；`tools/capture/capture_atmos.gd`（第三天傍晚）：走廊暗区与墙边拖把水桶、拖把转过来对着我、教室窗外远处的人影、楼梯口上方的应急指示牌（占位几何；同学一起转头在占位胶囊上看不出来，由规则测试覆盖） |
| [设置](设置) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_settings.gd`：主菜单上打开的设置面板（声音、画面与舒适、操作与文字三组，滚动查看） |
| [调查笔记](调查笔记) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_notes.gd`：读过停车单与移交单、保安岗登记之后的笔记页（当前调查、最近发现、按类型分组的记录） |
| [地图](地图) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_map.gd`：沿教学楼一楼走廊走过一遍后的楼层草图（只画看见过的格子，已看清 54%）；校园总图（建筑、三个校门、玩家位置与朝向） |
| [手机外壳](手机外壳) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_phone.gd`：手机外壳的主页与无线接入页、纸飞机小游戏（结束画面）、相机页拍了两张之后的相册（缩略图带时钟戳） |
| [机房贪吃蛇](机房贪吃蛇) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_snake.gd`：机房电脑旁的贪吃蛇走到墙边结束（得分 3），下面是触屏方向键 |
| [值日表](值日表) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_duty.gd`：教学楼一楼第一间教室黑板旁的值日表，同化 0、2、4 档（4 档整张表只剩连笔的「名字」） |
| [结算画面](结算画面) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_results.gd`：用示例记录（不是真实通关）拍的结算页（B）与九档评级画面中的 F、E、D、C、A、S、SS、SSS（B 在结算页里）；揭示动画拍的是最后一帧 |
| [通关记录](通关记录) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_records.gd`：用示例记录（不是真实通关）拍的通关记录列表（难度／路线筛选、四种排序）、地图回放（脚印、巡察者轨迹、事件列表、播放条）与足迹图 |
| [人形模型](人形模型) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_figures.gd`、`tools/capture/capture_classroom.gd`：旧版 `figure.js` 导出的六种人形（tall／roam／person／teacher／neck／sit）并排；教室里同学换成坐姿人形（面向黑板），同化高时整班转头 |
| [第一人称手部](第一人称手部) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_hands.gd`：右手手电、左手撑开的雨伞加右手手电、手机（旧版 `hands.js` 导出的手与袖口） |
| [第一人称手部](第一人称手部) 续 | 2026-11-08，同上，`tools/capture/capture_hands.gd`：手只受环境光和自己的近光灯照（旧版手单独一个场景），手电亮着时近光更强、灯头发暖光；文件名带「自带近光」 |
| [开场CG](开场CG) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_opening.gd`：新局开场的实时分镜各段（后排推向讲台、老师念到一半、粉笔灰停在半空、镜头转向「你」、趴下、醒来）；取的是分镜某一时刻的静帧 |
| [结局分镜](结局分镜) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_endings.gd`：公开结局《白名单》的实时分镜（闸机灯红、变白、转身、门里站满看着你的人）；分镜某一时刻的静帧 |
| [校庆横幅](校庆横幅) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_banner.gd`：校庆日教学楼正面二楼的红底黄字横幅（树挡了一部分） |
| [粉笔预告与逃课字](粉笔预告与逃课字) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_chalk.gd`：异象来临前写在黑板上的预告时刻（Label3D 粉笔白字）；违规高、在不对的地方时地上与墙上冒出的逃课警告字（右下角小字，较淡） |
| [菜单照片](菜单照片) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_menu_photo.gd`：22:18 夜里的校园（菜单背景的原图），以及放进主菜单后的样子 |
| [结局分镜](结局分镜) 续 | 2026-11-08，同上，`tools/capture/capture_endings_intl.gd`：公开结局《外国语学生》的四个舞台（访客过北门、门卫核对名单、门外递还接待证、接待证上陌生的校名） |
| [结局分镜](结局分镜) 续二 | 2026-11-08，同上，`tools/capture/capture_endings_dis.gd`：公开结局《放学》的四个舞台（广播间、全班起立、楼梯井人流、北门与教学楼）；取的是分镜某一时刻的静帧 |
| [结局分镜](结局分镜) 续三 | 2026-11-08，同上，`tools/capture/capture_endings_portal.gd`：公开结局《门》（简化的装置：充能、导轨闭合、门开、推进环面发白） |
| [结局分镜](结局分镜) 续四 | 2026-11-08，同上，`tools/capture/capture_endings_cyber.gd`：公开结局《网安仙人》（简化布景：机柜指示灯与停机日志、走廊灯管闪与高个子垂肩、档案对照屏、天亮） |
| [结局分镜](结局分镜) 续五 | 2026-11-08，同上，`tools/capture/capture_dismissal.gd`／`capture_cyber.gd`／`capture_portal_device.gd`（文件名带 `real`）：《放学》最后一段改在真实校园里（北门、教学楼前）；《网安仙人》机房／走廊／档案换成导出的设备模型、天亮在真实校园；《门》在真实物理实验室里用整台装置（充能、门开、推进环面） |
| [结局分镜](结局分镜) 续六 | 2026-11-08，同上：实验室里常驻的传送门装置三种状态（`portal-live-1-base`／`-2-ready`／`-3-open`，取代原来的光圈）；《网安仙人》档案屏改成画布（红框圈出三处矛盾、「≠」、最后一行）；分镜演出时 HUD 隐藏 |
| [结局分镜](结局分镜) 续七 | 2026-11-08，`tools/capture/capture_endings_car.gd`：《闸门》片头在真实车库（车灯光圈）与真实室外北门（黑影涌出）（文件名带 `real`） |
| [结局分镜](结局分镜) 续五 | 2026-11-08，同上，`tools/capture/capture_endings_car.gd`：《闸门》开车前的片头（车库里车灯闪、门外黑影追出来；简化布景） |
| [死亡CG](死亡CG) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_death.gd`：按死因的死亡演出各取 25%／55%／85% 三帧（trash 垃圾桶、liftdoor 电梯门缝、grip 脚下伸手、neck 长脖子、shadow 影子、twin 另一个你、shatter 车铃炸开、drown 溺水、water 天花板渗水、freeze 冷库、stare 全体回头、voice 广播点名、bell 十三下钟、follow 做操的人、deep 食堂盛宴坠坑、floor 水杯、ring 圈、loop 无尽走廊、lamps 熄灯、laugh 笑、swarm 蛾群、gaze 拍肩、window_gaze 窗内视线、paper_sender 纸飞机、misread 念错通知、campus_fall 坠落） |
| [粉笔笔触](粉笔笔触) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，`tools/capture/capture_chalk_marks.gd`：八种粉笔符号的贴图（灰边白芯、断续线条、颗粒），以及贴在教室黑板上的叉 |
| [笑脸与幻觉](笑脸与幻觉) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_phantoms.gd`：拍肩的另一种——回头时身后一米多的笑脸（点头淡出）与不回头时的突脸（撑满视野） |
| [广播站道具](广播站道具) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，`tools/capture/capture_broadcast_props.gd`：行政楼二楼广播站的功放、话筒、记录本与「功放保险丝已烧」的牌子 |
| [连廊互看](连廊互看) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_link_view.gd`：站在连廊一里朝两头看，对面那栋楼的模型按端口的刚性变换摆进来，门洞里补了一盏灯 |
| [旧存档导入](旧存档导入) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_import.gd`：主菜单「导入旧存档」面板（粘贴旧版 JSON，不合法时显示原因） |
| [镜中轮廓](镜中轮廓) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_mirror.gd`：教学楼洗手池上方的镜子，SAN 高时轮廓与你同步；SAN 极低时它先抬起一只手 |
| [午夜食堂](午夜食堂) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_canteen.gd`：熄灯后食堂里唯一亮着的灯、地上的光圈与背对着你的打饭的人 |
| [医务室药柜](医务室药柜) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，`tools/capture/capture_clinic.gd`：行政楼一楼西头第一间办公室（医务室）墙上带红十字的药柜 |
| [驾驶仪表盘](驾驶仪表盘) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_drive.gd`：驾驶视角的仪表盘、方向盘与后视镜；追影远时镜里只有一个黑影，近时五个 |
| [异象留下的痕迹](异象留下的痕迹) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，`tools/capture/capture_traces.gd`：异象过后留在教室地上的积水、死飞蛾、脚印与散落的纸 |
| [楼梯井互看](楼梯井互看) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，`tools/capture/capture_stair_view.gd`：站在教学楼一楼走廊，从楼梯间门洞里看得见楼梯井 |
| [门内外互看](门内外互看) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，`tools/capture/capture_door_view.gd`：站在教学楼南门外，门洞里看得见一楼走廊与安全出口灯 |
| [楼梯井互看](楼梯井互看) 续 | 2026-11-08，同上，`tools/capture/capture_shaft.gd`：站在楼梯井二层平台，门洞外是教学楼二层走廊（随所在层只摆当前层与相邻一层） |
| [外廊看校园](外廊看校园) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，`tools/capture/capture_gallery.gd`：站在教学楼三楼敞开的外廊，红栏杆外是真实的校园与对面的楼 |
| [雨与蛾群](雨与蛾群) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，`tools/capture/capture_weather.gd`：异象「下雨」的雨丝（线段）、落地水圈与积水；「蛾群」的身子加两片会扑的翅膀 |
| [画质档](画质档) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，`tools/capture/capture_tier.gd`：第 0 档（流畅）模型下的教学楼一楼教室 |
| [界面审美与光影](界面审美与光影/) | 2026-11-09，Godot 4.6.3，Xvfb + Vulkan（Lavapipe）Forward+，1280×720，`tools/capture/capture_polish.gd`：设置「键位」页（录入中）；触屏布局编辑器（逐个控件、选中「交互」放大到 130 %、网格吸附）与默认触屏布局；光影按画质档对照（流畅／精细／真实的教室白天，流畅／真实的室外傍晚，真实的室外白天；同一时刻、同一机位，平均亮度相近）；新版界面：主菜单、暂停、游戏内界面（时间与状态卡、物品栏、点状准星）、设置画面页、背包 |
| [建模与光影优化](建模与光影优化/) | 2026-11-10，Godot 4.6.3，Xvfb + Vulkan（Lavapipe）Forward+，1280×720：教室北窗的天光落在课桌与地面上（精细档）；开场教室（新人形、灯管不再过曝）；人形新旧对照（`build/dbg_fig.gd` 式的并排：路人、老师、高个子、长脖子、坐姿）与近景；里世界教室里同学的剪影；材质前后对照（走廊）；坐姿穿模检查的侧视与俯视（`build/` 下的临时脚本拍摄，蓝为旧模型、橙为新模型） |
| [地面物品与背包界面](地面物品与背包界面/) | 2026-11-11，Godot 4.6.3，Xvfb + Vulkan（Lavapipe）Forward+，1280×720（另一张 960×540），`tools/capture/capture_ground_items.gd`：教学楼一楼教室地上丢下的笔记本、笔与粉笔（白天、熄灯后、熄灯后开手电），靠近时的「拾取」提示；HUD 快捷栏卡片（按键、图、名字）与贴字宽的提示条；新版背包（左格子含空位与容量、右详情与四个操作；选中手机；960×540；空背包；丢弃确认） |
| [开机动画与侧边主菜单](开机动画与侧边主菜单/) | 2026-11-11，Godot 4.6.3，Xvfb + Vulkan（Lavapipe）Forward+，1280×720（另一张 2520×1080），`tools/capture/capture_side_menu.gd`：开机动画四帧（裂缝、标题浮现、心跳红光、黑幕褪去）；侧边菜单折叠标签、沿脊柱撕裂、横向拉伸、展开与窥视孔、子项、惨绿脉冲坍缩、吸收绿光、褪回血痂色、21:9、减少闪烁静态展开；菜单背后实景环绕的四个角度。撕裂与拉伸两帧为手动定格时间轴（软件渲染太慢） |
| [死亡CG与惊吓建模重做](死亡CG与惊吓建模重做/) | 2026-11-11，Godot 4.6.3，Xvfb + Compatibility（Mesa llvmpipe），1280×720，`tools/capture/capture_death.gd`：改前对照——点名、长脖子、笑脸、后座、蛾群、镜面、双影、电梯门各三帧（25%／58%／81%）拼图，记录重做前无光照平涂与卡通脸的状态；阶段一（Xvfb + Vulkan Lavapipe Forward+，`tools/capture/capture_horror_kit.gd`）：新手模型五种姿态与五种变体、新头模型侧光六种变体、异象里地上伸出的手、死亡分镜换成受光材质与暗场后的三张拼图（阶段一只换共用部件，分镜本身尚未重做）；改后（两轮重做完成，同一渲染方式）：14 张死亡分镜拼图，48 个身份每个一行、25%／58%／81%／87% 四帧；跳脸 0.3 秒（手电下）、回头笑脸 0.4 秒；隔间的手白天近景俯视、熄灯后站立视角、手电；手模型五种变体、头模型侧光、异象双影人形。均为注入状态与机位的截图，不代表自然游玩。合并 main 后另拍一张现场死亡拼图（开局教室，笑、后座、点名、长脖子、双影、镜面各四帧）：真实死亡现在在所在场景里演出，上面的 14 张拼图对应档案回放用的独立布景 |# 测试截图索引

按 `CLAUDE.md` 约定，每次改动的测试截图放在 `pictures/<轮次或主题>/`，文件名写清楚内容，并在下表加一行。截图记录视口、渲染方式、画质、地点、操作和是否注入状态；截图只能证明所显示的画面，不能替代断言或完整游玩。

框架阶段（PR #1）的截图在 `docs/images/`，这里不重复收录。

| 目录 | 内容 |
| --- | --- |
| [迁移一致性](迁移一致性) | 原场景边界修复、触屏与特殊空间、隐藏演出等迁移验证；具体批次与限制见[迁移一致性验证](../docs/迁移一致性验证.md)。2026-11-08 新增《盗梦空间》：Godot 4.6.3 Compatibility / Mesa llvmpipe，1280×720；`tools/capture/capture_inception.gd` 经实际拾取、睡眠与坠落触发，注入机位、随机值和 CG 进度，无后期调色。 |
| [正式校园建筑](正式校园建筑) | 2026-11-06，Godot 4.6.3，Xvfb + Compatibility（Mesa llvmpipe 软件渲染），1280×720，`tools/capture/capture_campus.gd` 直接摆放机位（注入位置，非自然行走）。灯光是占位环境光，不代表旧版灯光：教学楼 1F 开局起身位置、走廊、南门门槛（门外黑——门里看门外的表现尚未移植）、室外教学楼正门与行政楼方向、行政楼 1F、食堂、北宿舍 1F、地下车库、钟楼 |
| [楼层通行与校园日程](楼层通行与校园日程) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_campus.gd` 注入机位，占位灯光：西楼梯井一楼平台、连廊二、教学楼一楼电梯门与「E · 电梯」提示、开局教室的 HUD（地点、时段、时间不明） |
| [灯光](灯光) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_lighting.gd` 注入时刻与机位：教学楼 1F 教室 11:40 与 23:00、教学楼前 11:40、19:10、23:20。对照旧仓库 `pictures/恐怖氛围加强/` 校准换算系数，仍是近似（没有旧版后期的颗粒、暗角与 SAN 画面） |
| [巡察者](巡察者) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，注入机位与巡察者位置：教学楼 1F 走廊里迎面走来的巡察者；躲在储物柜里的柜缝画面与「E · 出来」提示 |
| [异象](异象) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_anomaly.gd` 强制开启异象：教学楼走廊平常与停电；操场平常与大暴雨（天色压暗、浓雾） |
| [结局路线](结局路线) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_routes.gd` 注入状态与机位：西小门闸机与交互提示、白名单验证第 1 题、三题答完闸机亮绿灯、《白名单》真结局卡 |
| [异象画面](异象画面) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_anomaly.gd` 强制开启异象并注入数据：操场的大暴雨雨线、做操的人群、仪式圈与蜡烛、黑板字（占位几何，无声音） |
| [成就](成就) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_menu.gd` 注入解锁：主菜单（成就与声音按钮），成就列表（解锁显示回忆句、未解锁只显示名称） |
| [死亡演出](死亡演出) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_death.gd` 以固定进度 0.7 直接显示叠层（非真实死亡流程）：收拢暗角、水面上涨、闪烁斑点、两侧压来 |
| [车库与开车](车库与开车) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_garage.gd` 注入位置与驾驶状态：手电照着车道上的黑影；校外道路上的路障与「出城／回校」路牌（占位几何） |
| [设施与传送门](设施与传送门) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_portal.gd` 注入位置与门已打开的状态：物理实验室隧道；实验台前撑开的光圈（占位） |
| [广播与放学](广播与放学) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_broadcast.gd` 注入位置与长铃状态：广播站菜单；离校人群走向北门（占位胶囊体）；`tools/capture/capture_mic.gd`：话筒面板（四页稿在手、正在朗读，进度条、「松开停播」，门禁已上报的提示） |
| [手机与网安仙人](手机与网安仙人) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_terminal.gd` 注入手机已联网的状态，通过界面信号输入三条命令：机房电脑的模拟 Linux 终端 |
| [天赋](天赋) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720 与 720×1280，`tools/capture/capture_menu.gd`：新游戏的天赋选择（横屏、竖屏可滚动） |
| [异象画面](异象画面)（第二批） | 2026-11-07，同上设置，`tools/capture/capture_anomaly.gd`：走廊里全体回头的脸、盛宴长桌与碗碟热气（占位几何） |
| [天赋](天赋)（开场） | 2026-11-07，同上：前情提要的一页 |
| [同学](同学) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_classroom.gd`：开局座位看到的同学；注入违规 75 后全班转向我（占位胶囊体） |
| [感官反馈](感官反馈) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_sensory.gd`：教学楼 1F 同一走廊在 SAN 100、35、8 时的画面（收窄、失焦、褪色、灯管灯晕；2026-11-07 换成照旧版公式的新着色器） |
| [体检日](体检日) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_checkup.gd` 注入第三天为体检日、10:25：行政楼一楼走廊排队的人与门牌、身高尺与体重秤、视力表（占位几何） |
| [声音字幕](声音字幕) | 历史截图。2026-11-07，教学楼 1F 的下课铃与敲门声字幕，1280×720。现版该处显示调查引导。 |
| [氛围](氛围) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_dread.gd`：同一天第二次回到教学楼 1F 时地上的纸条（回访变化）；`tools/capture/capture_atmos.gd`（第三天傍晚）：走廊暗区与墙边拖把水桶、拖把转过来对着我、教室窗外远处的人影、楼梯口上方的应急指示牌（占位几何；同学一起转头在占位胶囊上看不出来，由规则测试覆盖） |
| [设置](设置) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_settings.gd`：主菜单上打开的设置面板（声音、画面与舒适、操作与文字三组，滚动查看） |
| [调查笔记](调查笔记) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_notes.gd`：读过停车单与移交单、保安岗登记之后的笔记页（当前调查、最近发现、按类型分组的记录） |
| [地图](地图) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_map.gd`：沿教学楼一楼走廊走过一遍后的楼层草图（只画看见过的格子，已看清 54%）；校园总图（建筑、三个校门、玩家位置与朝向） |
| [手机外壳](手机外壳) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_phone.gd`：手机外壳的主页与无线接入页、纸飞机小游戏（结束画面）、相机页拍了两张之后的相册（缩略图带时钟戳） |
| [机房贪吃蛇](机房贪吃蛇) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_snake.gd`：机房电脑旁的贪吃蛇走到墙边结束（得分 3），下面是触屏方向键 |
| [值日表](值日表) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_duty.gd`：教学楼一楼第一间教室黑板旁的值日表，同化 0、2、4 档（4 档整张表只剩连笔的「名字」） |
| [结算画面](结算画面) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_results.gd`：用示例记录（不是真实通关）拍的结算页（B）与九档评级画面中的 F、E、D、C、A、S、SS、SSS（B 在结算页里）；揭示动画拍的是最后一帧 |
| [通关记录](通关记录) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_records.gd`：用示例记录（不是真实通关）拍的通关记录列表（难度／路线筛选、四种排序）、地图回放（脚印、巡察者轨迹、事件列表、播放条）与足迹图 |
| [人形模型](人形模型) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_figures.gd`、`tools/capture/capture_classroom.gd`：旧版 `figure.js` 导出的六种人形（tall／roam／person／teacher／neck／sit）并排；教室里同学换成坐姿人形（面向黑板），同化高时整班转头 |
| [第一人称手部](第一人称手部) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_hands.gd`：右手手电、左手撑开的雨伞加右手手电、手机（旧版 `hands.js` 导出的手与袖口） |
| [第一人称手部](第一人称手部) 续 | 2026-11-08，同上，`tools/capture/capture_hands.gd`：手只受环境光和自己的近光灯照（旧版手单独一个场景），手电亮着时近光更强、灯头发暖光；文件名带「自带近光」 |
| [开场CG](开场CG) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_opening.gd`：新局开场的实时分镜各段（后排推向讲台、老师念到一半、粉笔灰停在半空、镜头转向「你」、趴下、醒来）；取的是分镜某一时刻的静帧 |
| [结局分镜](结局分镜) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_endings.gd`：公开结局《白名单》的实时分镜（闸机灯红、变白、转身、门里站满看着你的人）；分镜某一时刻的静帧 |
| [校庆横幅](校庆横幅) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_banner.gd`：校庆日教学楼正面二楼的红底黄字横幅（树挡了一部分） |
| [粉笔预告与逃课字](粉笔预告与逃课字) | 2026-11-07，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_chalk.gd`：异象来临前写在黑板上的预告时刻（Label3D 粉笔白字）；违规高、在不对的地方时地上与墙上冒出的逃课警告字（右下角小字，较淡） |
| [菜单照片](菜单照片) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_menu_photo.gd`：22:18 夜里的校园（菜单背景的原图），以及放进主菜单后的样子 |
| [结局分镜](结局分镜) 续 | 2026-11-08，同上，`tools/capture/capture_endings_intl.gd`：公开结局《外国语学生》的四个舞台（访客过北门、门卫核对名单、门外递还接待证、接待证上陌生的校名） |
| [结局分镜](结局分镜) 续二 | 2026-11-08，同上，`tools/capture/capture_endings_dis.gd`：公开结局《放学》的四个舞台（广播间、全班起立、楼梯井人流、北门与教学楼）；取的是分镜某一时刻的静帧 |
| [结局分镜](结局分镜) 续三 | 2026-11-08，同上，`tools/capture/capture_endings_portal.gd`：公开结局《门》（简化的装置：充能、导轨闭合、门开、推进环面发白） |
| [结局分镜](结局分镜) 续四 | 2026-11-08，同上，`tools/capture/capture_endings_cyber.gd`：公开结局《网安仙人》（简化布景：机柜指示灯与停机日志、走廊灯管闪与高个子垂肩、档案对照屏、天亮） |
| [结局分镜](结局分镜) 续五 | 2026-11-08，同上，`tools/capture/capture_dismissal.gd`／`capture_cyber.gd`／`capture_portal_device.gd`（文件名带 `real`）：《放学》最后一段改在真实校园里（北门、教学楼前）；《网安仙人》机房／走廊／档案换成导出的设备模型、天亮在真实校园；《门》在真实物理实验室里用整台装置（充能、门开、推进环面） |
| [结局分镜](结局分镜) 续六 | 2026-11-08，同上：实验室里常驻的传送门装置三种状态（`portal-live-1-base`／`-2-ready`／`-3-open`，取代原来的光圈）；《网安仙人》档案屏改成画布（红框圈出三处矛盾、「≠」、最后一行）；分镜演出时 HUD 隐藏 |
| [结局分镜](结局分镜) 续七 | 2026-11-08，`tools/capture/capture_endings_car.gd`：《闸门》片头在真实车库（车灯光圈）与真实室外北门（黑影涌出）（文件名带 `real`） |
| [结局分镜](结局分镜) 续五 | 2026-11-08，同上，`tools/capture/capture_endings_car.gd`：《闸门》开车前的片头（车库里车灯闪、门外黑影追出来；简化布景） |
| [死亡CG](死亡CG) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_death.gd`：按死因的死亡演出各取 25%／55%／85% 三帧（trash 垃圾桶、liftdoor 电梯门缝、grip 脚下伸手、neck 长脖子、shadow 影子、twin 另一个你、shatter 车铃炸开、drown 溺水、water 天花板渗水、freeze 冷库、stare 全体回头、voice 广播点名、bell 十三下钟、follow 做操的人、deep 食堂盛宴坠坑、floor 水杯、ring 圈、loop 无尽走廊、lamps 熄灯、laugh 笑、swarm 蛾群、gaze 拍肩、window_gaze 窗内视线、paper_sender 纸飞机、misread 念错通知、campus_fall 坠落） |
| [粉笔笔触](粉笔笔触) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，`tools/capture/capture_chalk_marks.gd`：八种粉笔符号的贴图（灰边白芯、断续线条、颗粒），以及贴在教室黑板上的叉 |
| [笑脸与幻觉](笑脸与幻觉) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_phantoms.gd`：拍肩的另一种——回头时身后一米多的笑脸（点头淡出）与不回头时的突脸（撑满视野） |
| [广播站道具](广播站道具) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，`tools/capture/capture_broadcast_props.gd`：行政楼二楼广播站的功放、话筒、记录本与「功放保险丝已烧」的牌子 |
| [连廊互看](连廊互看) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_link_view.gd`：站在连廊一里朝两头看，对面那栋楼的模型按端口的刚性变换摆进来，门洞里补了一盏灯 |
| [旧存档导入](旧存档导入) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_import.gd`：主菜单「导入旧存档」面板（粘贴旧版 JSON，不合法时显示原因） |
| [镜中轮廓](镜中轮廓) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_mirror.gd`：教学楼洗手池上方的镜子，SAN 高时轮廓与你同步；SAN 极低时它先抬起一只手 |
| [午夜食堂](午夜食堂) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_canteen.gd`：熄灯后食堂里唯一亮着的灯、地上的光圈与背对着你的打饭的人 |
| [医务室药柜](医务室药柜) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，`tools/capture/capture_clinic.gd`：行政楼一楼西头第一间办公室（医务室）墙上带红十字的药柜 |
| [驾驶仪表盘](驾驶仪表盘) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，1280×720，`tools/capture/capture_drive.gd`：驾驶视角的仪表盘、方向盘与后视镜；追影远时镜里只有一个黑影，近时五个 |
| [异象留下的痕迹](异象留下的痕迹) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，`tools/capture/capture_traces.gd`：异象过后留在教室地上的积水、死飞蛾、脚印与散落的纸 |
| [楼梯井互看](楼梯井互看) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，`tools/capture/capture_stair_view.gd`：站在教学楼一楼走廊，从楼梯间门洞里看得见楼梯井 |
| [门内外互看](门内外互看) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，`tools/capture/capture_door_view.gd`：站在教学楼南门外，门洞里看得见一楼走廊与安全出口灯 |
| [楼梯井互看](楼梯井互看) 续 | 2026-11-08，同上，`tools/capture/capture_shaft.gd`：站在楼梯井二层平台，门洞外是教学楼二层走廊（随所在层只摆当前层与相邻一层） |
| [外廊看校园](外廊看校园) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，`tools/capture/capture_gallery.gd`：站在教学楼三楼敞开的外廊，红栏杆外是真实的校园与对面的楼 |
| [雨与蛾群](雨与蛾群) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，`tools/capture/capture_weather.gd`：异象「下雨」的雨丝（线段）、落地水圈与积水；「蛾群」的身子加两片会扑的翅膀 |
| [画质档](画质档) | 2026-11-08，Godot 4.6.3，Xvfb + Compatibility 软件渲染，`tools/capture/capture_tier.gd`：第 0 档（流畅）模型下的教学楼一楼教室 |
| [界面审美与光影](界面审美与光影/) | 2026-11-09，Godot 4.6.3，Xvfb + Vulkan（Lavapipe）Forward+，1280×720，`tools/capture/capture_polish.gd`：设置「键位」页（录入中）；触屏布局编辑器（逐个控件、选中「交互」放大到 130 %、网格吸附）与默认触屏布局；光影按画质档对照（流畅／精细／真实的教室白天，流畅／真实的室外傍晚，真实的室外白天；同一时刻、同一机位，平均亮度相近）；新版界面：主菜单、暂停、游戏内界面（时间与状态卡、物品栏、点状准星）、设置画面页、背包 |
| [建模与光影优化](建模与光影优化/) | 2026-11-10，Godot 4.6.3，Xvfb + Vulkan（Lavapipe）Forward+，1280×720：教室北窗的天光落在课桌与地面上（精细档）；开场教室（新人形、灯管不再过曝）；人形新旧对照（`build/dbg_fig.gd` 式的并排：路人、老师、高个子、长脖子、坐姿）与近景；里世界教室里同学的剪影；材质前后对照（走廊）；坐姿穿模检查的侧视与俯视（`build/` 下的临时脚本拍摄，蓝为旧模型、橙为新模型） |
| [地面物品与背包界面](地面物品与背包界面/) | 2026-11-11，Godot 4.6.3，Xvfb + Vulkan（Lavapipe）Forward+，1280×720（另一张 960×540），`tools/capture/capture_ground_items.gd`：教学楼一楼教室地上丢下的笔记本、笔与粉笔（白天、熄灯后、熄灯后开手电），靠近时的「拾取」提示；HUD 快捷栏卡片（按键、图、名字）与贴字宽的提示条；新版背包（左格子含空位与容量、右详情与四个操作；选中手机；960×540；空背包；丢弃确认） |
| [开机动画与侧边主菜单](开机动画与侧边主菜单/) | 2026-11-11，Godot 4.6.3，Xvfb + Vulkan（Lavapipe）Forward+，1280×720（另一张 2520×1080），`tools/capture/capture_side_menu.gd`：开机动画四帧（裂缝、标题浮现、心跳红光、黑幕褪去）；侧边菜单折叠标签、沿脊柱撕裂、横向拉伸、展开与窥视孔、子项、惨绿脉冲坍缩、吸收绿光、褪回血痂色、21:9、减少闪烁静态展开；菜单背后实景环绕的四个角度。撕裂与拉伸两帧为手动定格时间轴（软件渲染太慢） |
| [死亡CG与惊吓建模重做](死亡CG与惊吓建模重做/) | 2026-11-11，Godot 4.6.3，Xvfb + Compatibility（Mesa llvmpipe），1280×720，`tools/capture/capture_death.gd`：改前对照——点名、长脖子、笑脸、后座、蛾群、镜面、双影、电梯门各三帧（25%／58%／81%）拼图，记录重做前无光照平涂与卡通脸的状态；阶段一（Xvfb + Vulkan Lavapipe Forward+，`tools/capture/capture_horror_kit.gd`）：新手模型五种姿态与五种变体、新头模型侧光六种变体、异象里地上伸出的手、死亡分镜换成受光材质与暗场后的三张拼图（阶段一只换共用部件，分镜本身尚未重做）；改后（两轮重做完成，同一渲染方式）：14 张死亡分镜拼图，48 个身份每个一行、25%／58%／81%／87% 四帧；跳脸 0.3 秒（手电下）、回头笑脸 0.4 秒；隔间的手白天近景俯视、熄灯后站立视角、手电；手模型五种变体、头模型侧光、异象双影人形。均为注入状态与机位的截图，不代表自然游玩 |
| [现场死亡演出重做](现场死亡演出重做/) | 2026-11-12，Godot 4.6.3，Xvfb + Vulkan（Lavapipe）Forward+，1280×720，`tools/capture/capture_death.gd`（开局教室、困难模式，注入死因与时间轴）：改前——45 个现场死亡身份每个一行、25%／58%／81%／87% 四帧的五张拼图；改后——同样五张拼图（穿校服的人形、受光道具、各死因的新布景）；档案回放的独立布景换上穿衣人形后的抽样拼图（`capture_death.gd archive …`）；穿衣人形（`tools/capture/capture_dressed.gd`）：四种并排、学生近景、坐姿、较亮光下。均为注入状态的截图，不代表自然游玩；软件渲染，不代表真机亮度 |
| [主菜单全景图轮巡](主菜单全景图轮巡/) | 2026-11-12，Godot 4.6.3，Xvfb + Vulkan（Lavapipe）Forward+：`tools/capture/capture_menu_panorama.gd` 烘焙的 360° 校园全景图（教学楼前草坪上方，傍晚 19:10，缩小一半）；`tools/capture/capture_side_menu.gd`（SHOTS=orbit）拍的主菜单背后全景图四个角度（1280×720）。注入角度的截图，不是自然录屏 |
| [菜单全景亮度、进入动画与开局加载](菜单全景亮度、进入动画与开局加载/) | 2026-11-13，Godot 4.6.3，Xvfb + Vulkan（Lavapipe）Forward+，1280×720：改前全景原图（19:10 草坪上方）；`tools/capture/capture_menu_panorama.gd` 重拍的 360° 全景（18:00 浓雾、教学楼与实验楼之间广场，缩小一半）；`tools/capture/capture_side_menu.gd`（SHOTS=orbit,wake,loading）拍的提亮后主菜单、菜单背后四个角度、主界面「睁眼」进入动画四帧（手动定格时间轴）与开局加载画面。注入状态的截图，不是自然录屏；软件渲染，不代表真机亮度 |
| [联机发现修复、加载与开机动画重做](联机发现修复、加载与开机动画重做/) | 2026-11-14，Godot 4.6.3，Xvfb + Compatibility（Mesa llvmpipe，容器内无 Vulkan），1280×720：`tools/capture/capture_side_menu.gd`（SHOTS=boot,loading）拍的新开机动画八帧（0.27／0.50／1.20／1.90／2.40／2.75／3.05／3.40 秒，定格时间轴）与新加载画面两帧（30%「读取校园」、85%「布置教室」）；临时脚本拍的局域网面板「正在查找」「没有找到房间」排查提示与「找到房间」三张。注入状态的截图，不是自然录屏；软件渲染，不代表真机亮度 |
| [中西恐怖手法落地](中西恐怖手法落地/) | 2026-11-14，Godot 4.6.3，Xvfb + Compatibility（Mesa llvmpipe），1280×720，`tools/capture/capture_horror.gd`（新局开局教室，注入状态）：走廊通知贴在门上的远景与近看（红字一行为假、没有盖章）、回访变化的粉笔字。注入状态的截图，不是自然游玩 |
| [死亡与通关演出重设计](死亡与通关演出重设计/) | 2026-12-04，Godot 4.7.2，Vulkan Forward+ 和 Mobile。28 组死亡现场各取 25%、45%、72%、90%、100% 五帧，15 组结局与过场各按分段取帧。另附减少闪光、结算卡和 844×390 横屏对照。隐藏内容演出，内部。 |

### 消耗品堆叠

Godot 4.7.2 的 Vulkan Mobile 渲染器在 390×844 窗口运行游戏。测试背包装入 101 粒药片、3 条士力架和一支手电筒，通过触摸「手册 → 背包」选中第二叠药片，停在丢弃一件的确认画面。图片可核对两格药片的数量、详情总数、快捷栏和背包占用。[查看竖屏截图](校园交互与触屏/消耗品堆叠.webp)
