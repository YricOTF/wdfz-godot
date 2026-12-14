class_name GameSettingsPanel
extends Control
## Presentation-only settings editor. Values are persisted/applied by GameApp;
## widgets stay alive while values change so dragging never loses its pointer.

signal setting_changed(key: String, value: int)
signal layout_requested
## Key bindings: put key on (action, slot); clear a slot; reset one action ("" = all).
signal binding_changed(action: String, slot: int, key: int)
signal binding_cleared(action: String, slot: int)
signal bindings_reset(action: String)

const INK := UISkin.INK
const MUTED := UISkin.MUTED
const ACCENT := UISkin.ACCENT
const PAGES := [
	["画面", []],
	["声音", [
		["vol", "主音量", "控制游戏音乐、环境声与音效的音量。", [0,100,5]],
		["amb", "环境声", "保留校园底噪、风声等环境声层。", []],
	]],
	["操作", [
		["touch_sprint_mode", "疾跑方式", "按住时疾跑。混合模式下，轻点切换，长按只在按住时疾跑。", [["长按",0],["切换",1],["混合",2]]],
		["touch", "触屏视角灵敏度", "数值越高，滑动时转动视角越快。", [25,250,5]],
		["touch_size", "触屏控件总大小", "一起调整按钮和浮动摇杆。", [85,125,5]],
		["keyboard_sprint_mode", "疾跑方式", "默认按键是 Shift，可在键位页修改。", [["长按",0],["切换",1]]],
		["mouse", "鼠标视角灵敏度", "影响桌面端鼠标环视的速度。", [25,250,5]],
	]],
	["键位", []],
	["舒适", [
		["ui_size", "界面大小", "缩放菜单、暂停和设置界面，默认 100%。", [["60%",60],["70%",70],["85%",85],["100%",100],["125%",125]]],
		["text", "界面文字大小", "", [85,150,5]],
		["shake", "镜头晃动", "控制走路和环视时的镜头起伏。", []],
		["camera_motion", "镜头摇晃强度", "", [0,100,10]],
		["horror_visual", "恐怖视觉强度", "减弱非必要的 SAN 画面效果。", [0,100,10]],
		["horror_audio", "恐怖音效强度", "调整心跳与喘气声，服从主音量。", [0,100,10]],
		["hallucination", "幻影强度", "", [0,100,10]],
		["auto_brightness", "允许自动调整设备亮度", "Android 使用游戏窗口亮度，其余平台使用游戏画面亮度。", []],
		["brightness_cap", "自动亮度上限", "自动亮度开启后适用。", [20,90,5]],
		["distortion", "视野扭曲", "控制异象及感官变化时的画面扭曲。", [["关闭",0],["减弱",1],["完整",2]]],
		["reduce_flash", "减少闪光", "减弱强光、界面动效和手印。", []],
		["sub", "提示文字与字幕", "调整提示和字幕字号。小档关闭环境声字幕。", [["小",0],["中",1],["大",2]]],
	]],
	["数据", []],
]
const QUALITY_NOTES := ["桌面 360p，移动端 480p。双线性放大，最多两盏局部灯，无实时阴影。", "600p 像素预算，最多三盏局部灯，无实时阴影。", "720p 像素预算，保留太阳与手电阴影，最多四盏局部灯。", "900p 像素预算，较精细的模型与 2× 抗锯齿。", "1080p 像素预算。桌面 Forward+ 使用 4× 抗锯齿和室内反弹光，移动端使用 2× 抗锯齿。", "自定义：独立调整清晰度、模型与必要的光影；帧率单独保存。"]
const PRESET_ROW := ["quality","画质预设","可从预设开始，再逐项调整。保留帧率上限、垂直同步与舒适设置。",[["流畅",0],["均衡",1],["精细",2],["高清",3],["极清",4],["自定义",5]]]
const GRAPHICS_SECTIONS := [
	["显示",[
		["glass","暂停背景","完整保留少量环境痕迹，简化静态压暗，不透明为纯黑。",[["完整",0],["简化",1],["不透明",2]]],
		["fps_limit","帧率上限","默认 60 FPS。较低上限有助于控制发热；0 表示不限，也可输入 20–360。",[0,360,1]],
		["vsync","垂直同步","减少画面撕裂；开启后实际帧率也受屏幕刷新率限制。",[]],
		["bright","亮度","调整游戏画面的整体明暗。",[50,150,5]],
		["full_screen","全屏显示","在窗口与全屏之间切换。",[]],
		["auto_land","横屏自动旋转","开启时可左右翻转；关闭后固定横屏。",[]],
		["menu_orbit","主菜单实景环绕","显示缓慢转动的校园全景图。关闭后显示夜间教学楼走廊。",[]],
	]],
	["细节",[
		["render_budget","3D 像素预算","限制场景渲染像素总数；宽屏会相应降低高度。界面文字始终清晰。原生分辨率负载更高。",[["360p",6],["480p",0],["600p",1],["720p",2],["900p",3],["1080p",4],["原生",5]]],
		["render_scale","3D 渲染比例","在像素预算内进一步降低场景分辨率；不影响界面。",[50,100,5]],
		["upscaler","低分辨率放大","场景低于屏幕分辨率时使用。",[["双线性",0],["FSR 1",1]]],
		["model_detail","模型细节","独立选择建筑与陈设细节，切换时需要重新准备场景。",[["低",0],["标准",1],["精细",2],["高",3]]],
		["lod_detail","远处模型细节","保留远处细节会增加模型绘制负载。",[["节省性能",0],["标准",1],["精细",2]]],
		["particle_detail","异象与粒子细节","调整雨滴、蛾群和异象装饰的表现数量；危险判定不变。",[["低",0],["较低",1],["中",2],["高",3],["最高",4]]],
		["msaa","多重采样抗锯齿","平滑栏杆、桌腿等几何边缘。桌面 Forward+ 最高 4×，移动端最高 2×。",[["关闭",0],["2×",1],["4×",2]]],
		["fxaa","快速抗锯齿","以较低开销平滑边缘；多重采样开启时暂停使用。",[]],
	]],
	["光影",[
		["lighting_detail","局部光照","调整灯光、表面法线与粗糙度细节。桌面高档增加接触阴影，最高档增加室内近距离漫反射。",[["低",0],["较低",1],["中",2],["高",3],["最高",4]]],
		["sun_shadows","太阳与月光阴影","绘制室外与建筑的方向光投影。",[]],
		["sun_shadow_detail","太阳阴影精度","室内单张阴影图，室外最多两级。",[["1024",0],["2048",1]]],
		["shadow_resolution","手电阴影分辨率","只供手电使用，普通灯具不再重复投影。",[["关闭",0],["1024",1],["2048",2]]],
		["shadow_filter","阴影边缘","选择硬边或低成本的柔和边缘。",[["硬边",0],["柔和",1]]],
		["torch_shadows","手电阴影","让手电照射的物体产生投影。",[]],
	]],
	["后期",[
		["post_detail","感官效果精度","调整低 SAN 模糊的采样精度，保留全部感官反馈。",[["精简",0],["完整",1]]],
		["grain","胶片颗粒","为画面添加细微的颗粒质感。",[]],
		["grain_strength","颗粒强度","胶片颗粒开启时使用的质感强度。",[0,100,5]],
	]],
]

var actual_glass := ""
var selected := "画面"
var reduce_motion := false
var fullscreen_toggle_allowed := GameSettings.can_toggle_fullscreen()
var values := {}
var shell: PanelContainer
var scroll: TouchScroll
var controls := {}
var _page_boxes := {}
var _nav_buttons := {}
var _value_labels := {}
var _nav: GridContainer
var _page_heading: Label
var _graphics_tabs: HFlowContainer
var _status: Label
var _quality_note: Label
var _preview: Label
var _close: Button
var _clear: Button
var _confirm_clear := false
var _font_scale := 1.0
var _return_focus: WeakRef
var bindings: Dictionary = KeyBindings.defaults()
var _key_buttons := {}      # action -> [Button, Button]
var _capturing: Array = []  # [action, slot] while waiting for a key
var _bind_note: Label
var graphics_section := "显示"
var mobile_renderer := RenderingServer.get_current_rendering_method()=="mobile"
var _graphics_boxes := {}
var _graphics_buttons := {}
var _graphics_summary: Label
var _fps_buttons: Dictionary = {}
var _device_slider: HSlider
var _desktop_label: Label
var _phone_label: Label
var _desktop_options: Array[Control] = []
var _phone_options: Array[Control] = []
var _phone_settings := false


func _ready() -> void:
	name = "SettingsPanel"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UISkin.THEME.duplicate()
	UISkin.shade(self, 0.32)
	shell = PanelContainer.new()
	shell.name = "SettingsCard"
	shell.add_theme_stylebox_override("panel", UISkin.frameless(12))
	shell.minimum_size_changed.connect(func() -> void: fit.call_deferred())
	add_child(shell)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	shell.add_child(outer)
	var heading := HBoxContainer.new()
	outer.add_child(heading)
	var title := _label("设置", 23, INK)
	title.theme_type_variation = "HeadingLabel"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	heading.add_child(title)
	_close = _button("完成", "CloseSettings")
	_close.custom_minimum_size = Vector2(84, 40)
	_close.theme_type_variation = "MenuRow"
	_close.pressed.connect(dismiss)
	heading.add_child(_close)
	_nav = GridContainer.new()
	_nav.add_theme_constant_override("v_separation", 4)
	_nav.add_theme_constant_override("h_separation", 12)
	outer.add_child(_nav)
	var detail := VBoxContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail.add_theme_constant_override("separation", 8)
	outer.add_child(detail)
	var page_header := HBoxContainer.new()
	detail.add_child(page_header)
	_page_heading = _label("", 19, INK)
	_page_heading.theme_type_variation = "HeadingLabel"
	page_header.add_child(_page_heading)
	_graphics_summary = _label("", 13, ACCENT)
	_graphics_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	page_header.add_child(_graphics_summary)
	_graphics_tabs = HFlowContainer.new()
	_graphics_tabs.add_theme_constant_override("h_separation", 6)
	_graphics_tabs.add_theme_constant_override("v_separation", 6)
	detail.add_child(_graphics_tabs)
	scroll = TouchScroll.new()
	scroll.name = "SettingsScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	detail.add_child(scroll)
	var pages := VBoxContainer.new()
	pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(pages)
	var nav_group := ButtonGroup.new()
	for page: Array in PAGES:
		var id := String(page[0])
		var nav := _button(id, "Page_" + id)
		nav.theme_type_variation = "MenuRow"
		nav.custom_minimum_size.y = 40
		nav.toggle_mode = true
		nav.button_group = nav_group
		nav.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nav.pressed.connect(select_page.bind(id))
		_nav.add_child(nav)
		_nav_buttons[id] = nav
		var column := VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.add_theme_constant_override("separation", 10)
		pages.add_child(column)
		_page_boxes[id] = column
		if id == "操作":
			var layout := _button("编辑触屏布局", "EditTouchLayout")
			layout.alignment = HORIZONTAL_ALIGNMENT_LEFT
			layout.pressed.connect(func() -> void: layout_requested.emit())
			column.add_child(layout)
			_phone_options.append(layout)
		for row: Array in page[1]:
			_add_setting(column, row)
		if id == "画面": _add_graphics(column)
		elif id == "操作":
			var tip := _label("左侧拖动唤起浮动摇杆，右侧空白滑动转向。", 14, MUTED)
			column.add_child(tip)
			_phone_options.append(tip)
		elif id == "键位":
			_add_bindings(column)
		elif id == "舒适":
			var preview_card := UISkin.card(column)
			preview_card.add_child(_label("阅读预览", 13, ACCENT))
			_preview = _label("去北门旁的保安岗柜台核对底联。", 16, INK)
			preview_card.add_child(_preview)
		elif id == "数据":
			_add_data(column)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	outer.add_child(footer)
	_status = _label("更改即时生效并自动保存", 13, MUTED)
	footer.add_child(_status)
	_desktop_label = _device_label("电脑", footer)
	_device_slider = HSlider.new()
	_device_slider.name = "DeviceSettingsView"
	_device_slider.accessibility_name = "切换电脑或手机设置"
	_device_slider.tooltip_text = "只切换设置页显示的选项"
	_device_slider.custom_minimum_size = Vector2(60, 36)
	_device_slider.max_value = 1
	_device_slider.step = 1
	_device_slider.scrollable = false
	_device_slider.value_changed.connect(func(v: float) -> void: _set_device_view(v == 1))
	footer.add_child(_device_slider)
	_phone_label = _device_label("手机", footer)
	visibility_changed.connect(_visibility_changed)
	get_viewport().size_changed.connect(fit)
	_set_device_view(not fullscreen_toggle_allowed)
	select_page(selected)
	fit()


func _device_label(text: String, parent: Control) -> Label:
	var label := _label(text, 14, MUTED)
	label.size_flags_horizontal = Control.SIZE_SHRINK_END
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	parent.add_child(label)
	return label


func _set_device_view(phone: bool) -> void:
	_phone_settings = phone
	_device_slider.set_value_no_signal(float(phone))
	_desktop_label.add_theme_color_override("font_color", MUTED if phone else INK)
	_phone_label.add_theme_color_override("font_color", INK if phone else MUTED)
	for row: Control in _desktop_options: row.visible = not phone
	for row: Control in _phone_options: row.visible = phone
	_nav_buttons["键位"].visible = not phone
	fit()
	select_page("操作" if phone and selected == "键位" else selected)



func _label(text: String, pixels: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.set_meta("base_font_size", pixels)
	label.add_theme_font_size_override("font_size", roundi(pixels * _font_scale))
	label.add_theme_color_override("font_color", color)
	return label


func _button(text: String, id: String) -> Button:
	var button := Button.new()
	button.name = id
	button.text = text
	button.custom_minimum_size.y = 46
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return button


func _add_graphics(column: VBoxContainer) -> void:
	var group:=ButtonGroup.new()
	for section: Array in GRAPHICS_SECTIONS:
		var id:=String(section[0])
		var button:=_button(id,"Graphics_"+id)
		button.custom_minimum_size.x=86
		button.toggle_mode=true
		button.button_group=group
		button.pressed.connect(select_graphics_section.bind(id))
		button.theme_type_variation = "RailButton"
		_graphics_tabs.add_child(button)
		_graphics_buttons[id]=button
		var box:=VBoxContainer.new()
		box.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		box.add_theme_constant_override("separation",12)
		column.add_child(box)
		_graphics_boxes[id]=box
		if id=="细节": _add_setting(box,PRESET_ROW)
		for row: Array in section[1]: _add_setting(box,row)
		if id == "细节":
			var extended := _label("新版人物 · 全档启用\n模型细节影响建筑与道具。精细和高启用拓展道具。", 13, MUTED)
			extended.name = "ExtendedModelsStatus"
			extended.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			box.add_child(extended)
	select_graphics_section(graphics_section)


func select_graphics_section(id: String) -> void:
	if not _graphics_boxes.has(id): return
	var changed := graphics_section != id
	scroll.stop_motion()
	graphics_section=id
	for key: String in _graphics_boxes:
		_graphics_boxes[key].visible=key==id
		_graphics_buttons[key].set_pressed_no_signal(key==id)
	scroll.scroll_vertical=0
	if changed: UISkin.reveal(_graphics_boxes[id], reduce_motion)


func _add_frame_limit(column: VBoxContainer) -> void:
	var inputs := HFlowContainer.new()
	inputs.add_theme_constant_override("h_separation", 10)
	column.add_child(inputs)
	var line:=HBoxContainer.new()
	line.add_theme_constant_override("separation",10)
	inputs.add_child(line)
	var spin:=SpinBox.new()
	spin.name="FpsLimit"
	spin.min_value=0
	spin.max_value=360
	spin.step=1
	spin.suffix=" FPS"
	spin.custom_minimum_size=Vector2(112,46)
	spin.get_line_edit().virtual_keyboard_type=LineEdit.KEYBOARD_TYPE_NUMBER
	spin.value_changed.connect(func(value: float) -> void: _changed("fps_limit",int(value)))
	var less:=_button("−","Less_fps_limit")
	var more:=_button("+","More_fps_limit")
	for button: Button in [less,more]: button.custom_minimum_size.x=46
	less.pressed.connect(func() -> void: spin.value=maxf(0,spin.value-5))
	more.pressed.connect(func() -> void: spin.value=maxf(20,spin.value+5))
	line.add_child(less)
	line.add_child(spin)
	line.add_child(more)
	controls["fps_limit"]=spin
	var group := ButtonGroup.new()
	for fps: int in [30,60,90,120,144,240,0]:
		var button:=_button("不限" if fps==0 else str(fps),"Fps_%d" % fps)
		button.custom_minimum_size.x = 52
		button.toggle_mode = true
		button.button_group = group
		button.pressed.connect(func() -> void: _changed("fps_limit",fps))
		inputs.add_child(button)
		_fps_buttons[fps] = button


func _unavailable(key: String) -> bool:
	if mobile_renderer and key == "fxaa": return true
	if key=="fxaa" and int(values.get("msaa",0))>0: return true
	if key == "torch_shadows" and int(values.get("shadow_resolution",2))==0: return true
	if key=="sun_shadow_detail" and int(values.get("sun_shadows",1))==0: return true
	if key=="grain_strength" and int(values.get("grain",1))==0: return true
	return false


func _add_setting(parent: Control, row: Array) -> void:
	var key := String(row[0])
	if key == "full_screen" and not fullscreen_toggle_allowed: return
	var spec: Array = row[3]
	var column := UISkin.card(parent)
	column.name = "Setting_" + key
	var card := column.get_parent() as PanelContainer
	card.add_theme_stylebox_override("panel", UISkin.frameless(8))
	column.add_theme_constant_override("separation", 5)
	if key in ["touch", "touch_size", "touch_sprint_mode", "auto_land"]:
		_phone_options.append(card)
	elif key in ["keyboard_sprint_mode", "mouse", "full_screen"]:
		_desktop_options.append(card)
	var head := HBoxContainer.new()
	column.add_child(head)
	var label := _label(row[1], 15, INK)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(label)
	if spec.is_empty():
		var toggle := _button("关闭", "O_" + key)
		toggle.toggle_mode = true
		toggle.custom_minimum_size.x = 94
		toggle.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		toggle.theme_type_variation = "MenuRow"
		toggle.toggled.connect(func(on: bool) -> void: _changed(key, int(on)))
		head.add_child(toggle)
		controls[key] = toggle
	if not String(row[2]).is_empty(): column.add_child(_label(row[2], 13, MUTED))
	if mobile_renderer and key in ["fxaa","upscaler"]:
		column.add_child(_label("当前移动渲染模式不提供此效果；已有选择会保留。" if key!="upscaler" else "当前移动渲染模式使用双线性放大。",13,MUTED))
	if key=="fps_limit":
		_add_frame_limit(column)
		return
	if spec.is_empty(): return
	if spec[0] is Array:
		var choices := HFlowContainer.new()
		choices.add_theme_constant_override("h_separation", 8)
		choices.add_theme_constant_override("v_separation", 8)
		column.add_child(choices)
		var group := ButtonGroup.new()
		var options := {}
		for opt: Array in spec:
			var value := int(opt[1])
			var button := _button(opt[0], "O_%s_%d" % [key,value])
			button.custom_minimum_size.x = 76
			button.theme_type_variation = "MenuRow"
			button.toggle_mode = true
			button.button_group = group
			button.pressed.connect(func() -> void: _changed(key,value))
			choices.add_child(button)
			options[value] = button
		controls[key] = options
		if key == "quality":
			_quality_note = _label("", 13, ACCENT)
			column.add_child(_quality_note)
	else:
		var value_label := _label("", 16, ACCENT)
		value_label.size_flags_horizontal = Control.SIZE_SHRINK_END
		value_label.custom_minimum_size.x = 62
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		head.add_child(value_label)
		_value_labels[key] = value_label
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 10)
		column.add_child(line)
		var slider := HSlider.new()
		slider.name = "S_" + key
		slider.min_value = spec[0]
		slider.max_value = spec[1]
		slider.step = spec[2]
		slider.scrollable = false
		slider.custom_minimum_size = Vector2(60,46)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.value_changed.connect(func(value: float) -> void: _changed(key,int(value)))
		var less := _button("−", "Less_"+key)
		var more := _button("+", "More_"+key)
		for button: Button in [less,more]: button.custom_minimum_size.x = 46
		less.pressed.connect(func() -> void: slider.value -= slider.step)
		more.pressed.connect(func() -> void: slider.value += slider.step)
		line.add_child(less)
		line.add_child(slider)
		line.add_child(more)
		controls[key] = slider


func _add_data(column: VBoxContainer) -> void:
	var comfort := UISkin.card(column)
	comfort.add_child(_label("恢复操作与文字默认", 16, INK))
	comfort.add_child(_label("重置灵敏度、疾跑方式、文字大小和触屏布局。保留画质、声音与游戏进度。", 13, MUTED))
	var reset := _button("恢复默认", "ResetComfort")
	reset.pressed.connect(func() -> void: setting_changed.emit("reset_comfort",0))
	comfort.add_child(reset)
	var traces := UISkin.card(column)
	traces.add_child(_label("上一局的痕迹", 16, INK))
	traces.add_child(_label("清除上一局留在校园里的痕迹，不删除当前存档。此操作无法撤销。", 13, MUTED))
	_clear = _button("清除痕迹", "ClearLastLife")
	_clear.theme_type_variation = "DangerButton"
	_clear.pressed.connect(func() -> void:
		if _confirm_clear:
			setting_changed.emit("clear_last_life",0)
			_cancel_clear()
			_status.text = "已清除上一局的痕迹"
		else:
			_confirm_clear = true
			_clear.text = "再次点击确认清除"
		)
	traces.add_child(_clear)


func _add_bindings(column: VBoxContainer) -> void:
	var top := UISkin.card(column)
	top.add_child(_label("点按一个键位，再按下新键。Esc 取消，退格清除这一格（每个动作至少留一个键）。新键已被别的动作使用时，两者互换。", 13, MUTED))
	_bind_note = _label("", 13, ACCENT)
	top.add_child(_bind_note)
	var all := _button("全部恢复默认", "ResetBindings")
	all.pressed.connect(func() -> void:
		_stop_capture()
		bindings_reset.emit(""))
	top.add_child(all)
	var group := ""
	var card: VBoxContainer
	for a: Array in KeyBindings.ACTIONS:
		if a[2] != group:
			group = String(a[2])
			column.add_child(_label(group, 15, ACCENT))
			card = UISkin.card(column)
		var line := HBoxContainer.new()
		line.name = "Bind_" + String(a[0])
		line.add_theme_constant_override("separation", 8)
		card.add_child(line)
		var name_label := _label(String(a[1]), 16, INK)
		line.add_child(name_label)
		var pair: Array = []
		for slot in 2:
			var b := _button("", "Key_%s_%d" % [a[0], slot])
			b.custom_minimum_size.x = 104
			b.pressed.connect(_start_capture.bind(String(a[0]), slot))
			line.add_child(b)
			pair.append(b)
		_key_buttons[a[0]] = pair
		var reset := _button("默认", "KeyReset_" + String(a[0]))
		reset.custom_minimum_size.x = 64
		reset.add_theme_color_override("font_color", MUTED)
		reset.pressed.connect(func() -> void:
			_stop_capture()
			bindings_reset.emit(String(a[0])))
		line.add_child(reset)
	var fixed := UISkin.card(column)
	var esc := HBoxContainer.new()
	fixed.add_child(esc)
	esc.add_child(_label("暂停 / 关闭菜单", 16, INK))
	esc.add_child(_label("Esc（固定）", 15, MUTED))
	set_bindings(bindings)


func set_bindings(current: Dictionary, note: String = "") -> void:
	bindings = current.duplicate(true)
	for id: String in _key_buttons:
		var pair: Array = _key_buttons[id]
		var keys: Array = bindings.get(id, [0, 0])
		for slot in 2:
			var k := int(keys[slot])
			(pair[slot] as Button).text = KeyBindings.key_name(k) if k != 0 else "—"
	if _bind_note != null:
		_bind_note.text = note
	if not _capturing.is_empty():
		_mark_capture()


func capturing() -> Array:
	return _capturing.duplicate()


func _start_capture(action: String, slot: int) -> void:
	set_bindings(bindings)
	_capturing = [action, slot]
	_mark_capture()
	((_key_buttons[action] as Array)[slot] as Button).grab_focus()   # scrolls the cell into view


func _mark_capture() -> void:
	var b: Button = (_key_buttons[_capturing[0]] as Array)[_capturing[1]]
	b.text = "按下新键…"
	if _bind_note != null:
		_bind_note.text = "正在设置「%s」：按下新键，Esc 取消" % KeyBindings.label(_capturing[0])


func _stop_capture() -> void:
	_capturing = []
	set_bindings(bindings, _bind_note.text if _bind_note != null else "")


## A key while capturing: Esc cancels, Backspace/Delete clears the slot, anything else is offered to the app.
func _capture_key(ev: InputEventKey) -> void:
	var action := String(_capturing[0])
	var slot := int(_capturing[1])
	var key := int(ev.physical_keycode) if ev.physical_keycode != KEY_NONE else int(ev.keycode)
	_capturing = []
	if key == KEY_ESCAPE:
		set_bindings(bindings, "已取消")
	elif key == KEY_BACKSPACE or key == KEY_DELETE:
		binding_cleared.emit(action, slot)
	else:
		binding_changed.emit(action, slot, key)


func _cancel_clear() -> void:
	_confirm_clear = false
	if is_instance_valid(_clear): _clear.text = "清除痕迹"


func open(current: Dictionary) -> void:
	var opening := not visible
	if opening: _return_focus = weakref(get_viewport().gui_get_focus_owner())
	set_values(current)
	show()
	fit()
	fit.call_deferred()
	_close.grab_focus()
	if opening: UISkin.reveal(shell, reduce_motion)


func set_reduce_motion(value: bool) -> void:
	reduce_motion = value
	if not value: return
	UISkin.reveal(shell, true)
	UISkin.reveal(_page_boxes[selected], true)
	UISkin.reveal(_graphics_boxes[graphics_section], true)


func set_values(current: Dictionary) -> void:
	var resized := not is_equal_approx(shell.scale.x, float(current.get("ui_size", GameSettings.DEFAULTS.ui_size)) / 100.0)
	values = current.duplicate()
	if resized: fit.call_deferred()
	for key: String in controls:
		var value := int(values.get(key, GameSettings.DEFAULTS[key]))
		if key == "msaa" and mobile_renderer: value = mini(value, 1)
		var control: Variant = controls[key]
		var unavailable:=_unavailable(key)
		if control is SpinBox:
			control.set_value_no_signal(value)
			control.suffix=" · 不限" if value==0 else " FPS"
			for fps: int in _fps_buttons:
				_fps_buttons[fps].set_pressed_no_signal(fps == value)
		elif control is HSlider:
			control.set_value_no_signal(value)
			control.editable=not unavailable
			_value_labels[key].text = str(value)+"%"
			for id: String in ["Less_","More_"]: find_child(id+key,true,false).disabled=unavailable
		elif control is Button:
			control.set_pressed_no_signal(value == 1)
			control.disabled=unavailable
			control.text = "暂不可用" if unavailable else "● 开启" if value == 1 else "○ 关闭"
		else:
			for option: int in control:
				control[option].set_pressed_no_signal(option == value)
				control[option].disabled=unavailable or (key=="upscaler" and option==1 and mobile_renderer) or (key=="msaa" and option==2 and mobile_renderer)
	_quality_note.text = QUALITY_NOTES[clampi(int(values.get("quality",2)),0,5)] + ("\n暂停背景 · " + actual_glass if not actual_glass.is_empty() else "")
	_graphics_summary.text = "画质 · %s" % GameSettings.QUALITY_LABELS[clampi(int(values.get("quality", 2)), 0, 5)]
	var scale := float(values.get("text",100)) / 100.0
	if not is_equal_approx(scale,_font_scale):
		_font_scale = scale
		theme.default_font_size = roundi(16 * scale)
		for label: Node in find_children("*","Label",true,false):
			if label.has_meta("base_font_size"):
				label.add_theme_font_size_override("font_size",roundi(int(label.get_meta("base_font_size"))*scale))
		fit.call_deferred()


func saved(current: Dictionary, success: bool) -> void:
	set_values(current)
	_status.text = "已保存 · 更改即时生效" if success else "已生效，但保存失败；下次启动可能无法保留"
	_status.add_theme_color_override("font_color", MUTED if success else INK)


func _changed(key: String, value: int) -> void:
	if int(values.get(key,-1)) == value: return
	values[key] = value
	set_values(values)
	setting_changed.emit(key,value)


func select_page(id: String) -> void:
	if not _page_boxes.has(id) or (_phone_settings and id == "键位"): return
	var changed := selected != id
	scroll.stop_motion()
	selected = id
	_page_heading.text = id
	_graphics_tabs.visible = id == "画面"
	_graphics_summary.visible = id == "画面"
	_cancel_clear()
	if not _capturing.is_empty(): _stop_capture()
	for page: String in _page_boxes:
		_page_boxes[page].visible = page == id
		_nav_buttons[page].set_pressed_no_signal(page == id)
	scroll.scroll_vertical = 0
	if changed: UISkin.reveal(_page_boxes[id], reduce_motion)


func fit() -> void:
	if not is_instance_valid(shell): return
	var physical := get_viewport_rect().size
	var interface_scale := float(values.get("ui_size", GameSettings.DEFAULTS.ui_size)) / 100.0
	var view := physical / interface_scale
	shell.scale = Vector2.ONE * interface_scale
	_nav.columns = 3 if view.x < 620.0 * sqrt(_font_scale) else PAGES.size() - int(_phone_settings)
	shell.size = Vector2(minf(1080, view.x * 0.86), minf(760, view.y - 28))
	shell.position = (physical - shell.size * interface_scale) * 0.5


func dismiss() -> void:
	hide()
	if _return_focus != null:
		var previous: Variant = _return_focus.get_ref()
		if is_instance_valid(previous) and previous is Control and previous.is_visible_in_tree(): previous.grab_focus()


func _visibility_changed() -> void:
	if not visible:
		_cancel_clear()
		_capturing = []


func _key_buttons_hit(at: Vector2) -> bool:
	for pair: Array in _key_buttons.values():
		for b: Button in pair:
			if b.get_global_rect().has_point(at): return true
	return false


func _input(event: InputEvent) -> void:
	if not visible: return
	if not _capturing.is_empty():
		if event is InputEventKey and event.pressed and not event.echo:
			_capture_key(event)
			get_viewport().set_input_as_handled()
		elif event is InputEventMouseButton and event.pressed and not _key_buttons_hit(event.position):
			_stop_capture()
		return
	# Keep keyboard navigation inside this modal, while retaining engine slider keys.
	if event is InputEventKey and event.pressed and event.keycode == KEY_TAB:
		var focus := get_viewport().gui_get_focus_owner()
		if focus == null or not is_ancestor_of(focus):
			_close.grab_focus()
			get_viewport().set_input_as_handled()
			return
		var next := focus.find_prev_valid_focus() if event.shift_pressed else focus.find_next_valid_focus()
		if next == null or not is_ancestor_of(next):
			_close.grab_focus()
			get_viewport().set_input_as_handled()
