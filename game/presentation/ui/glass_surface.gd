class_name GlassSurface
extends ColorRect
## A background only. The host keeps its input, focus, margins and ordinary text drawing.

enum { THIN, THICK, CLEAR }
enum { FROSTED, LIVE, FROZEN, SOLID }
const STATIC_SHADER := preload("res://content/ui/glass/frosted_surface.gdshader")
const LIVE_SHADER := preload("res://content/ui/glass/glass_surface.gdshader")
var variant := THIN
var corner_radius := 14.0
var live_priority := 0
var _hud_stock := false
var menu_surface := true:
	set(value):
		menu_surface = value
		if is_node_ready(): _glass_stock()
var phone_system := false
var is_pause_veil := false
var wiped_rects: Array[Rect2] = []
var pipeline := -1
var mask_source: Control
var manual_mask := false
var host: Control
var backdrop: Variant
var params := {}
var _pending_mask := false
var _locals := ShaderMaterial.new()
var _press_tween: Tween

static func attach(target: Control, kind: int = THIN, radius: float = 14.0) -> GlassSurface:
	if target.has_meta(&"glass_surface"): return target.get_meta(&"glass_surface") as GlassSurface
	var surface := GlassSurface.new()
	surface.host = target
	surface.variant = kind
	surface.corner_radius = radius
	surface.name = "WindowGlass"
	target.set_meta(&"glass_surface", surface)
	strip_style(target)
	# An internal non-Control is invisible to container layout and child-index APIs.
	var mount := Node2D.new()
	mount.name = "SurfaceMount"
	mount.show_behind_parent = true
	target.add_child(mount, false, Node.INTERNAL_MODE_FRONT)
	mount.add_child(surface)
	return surface

static func strip_style(target: Control) -> void:
	var key := &"panel" if target is PanelContainer or target is Panel else &"normal"
	if not target.has_theme_stylebox(key): return
	var old := target.get_theme_stylebox(key)
	var empty := StyleBoxEmpty.new()
	for side: int in [SIDE_LEFT,SIDE_TOP,SIDE_RIGHT,SIDE_BOTTOM]:
		empty.set_content_margin(side, old.get_content_margin(side))
	target.add_theme_stylebox_override(key, empty)

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	material = _locals

func _ready() -> void:
	set_pipeline(FROSTED)
	_glass_stock()
	parameter(&"glass_variant", variant)
	parameter(&"corner_radius", corner_radius)
	parameter(&"scene_veil", is_pause_veil)
	if host != null:
		host.resized.connect(_fit)
		host.item_rect_changed.connect(_queue_mask)
		host.child_order_changed.connect(_queue_mask)
		if host is BaseButton:
			var button := host as BaseButton
			button.button_down.connect(press.bind(true))
			button.button_up.connect(press.bind(false))
	_fit()
	visibility_changed.connect(_visibility)
	for owner_ui: Node in get_tree().get_nodes_in_group(&"campus_glass_backdrop"):
		if owner_ui.get_viewport() == get_viewport():
			backdrop = owner_ui
			backdrop.register(self)
			break

func _exit_tree() -> void:
	if is_instance_valid(backdrop): backdrop.unregister(self)

func _fit() -> void:
	if host != null: size = host.size
	parameter(&"pane_size", size.max(Vector2.ONE))
	_queue_mask()

func _visibility() -> void:
	if is_visible_in_tree(): _queue_mask()
	if is_instance_valid(backdrop): backdrop.queue_layout()

func _queue_mask() -> void:
	if _pending_mask or not is_inside_tree() or not is_visible_in_tree(): return
	_pending_mask = true
	refresh_mask.call_deferred()

func refresh_mask() -> void:
	_pending_mask = false
	if not is_inside_tree() or not is_visible_in_tree() or host == null or manual_mask: return
	var rects: Array[Rect2] = []
	if host is Label or host is Button or host is RichTextLabel:
		var protected := Rect2(Vector2.ZERO,size).grow(-4.0)
		rects.append(protected)
	else:
		_collect_text(mask_source if is_instance_valid(mask_source) else host, rects)
	set_wipes(rects)

func _collect_text(parent: Node, rects: Array[Rect2]) -> void:
	for child: Node in parent.get_children():
		if child is not Control or not child.is_visible_in_tree(): continue
		if child is Label or child is Button or child is RichTextLabel or child is LineEdit:
			var rect: Rect2 = child.get_global_rect()
			rect.position -= global_position
			rect = rect.intersection(Rect2(Vector2.ZERO,size))
			if rect.has_area(): rects.append(rect.grow(2.0))
		else:
			_collect_text(child,rects)

func set_wipes(rects: Array[Rect2]) -> void:
	wiped_rects = rects.duplicate()
	while wiped_rects.size()>8:
		var tail: Rect2 = wiped_rects.pop_back()
		wiped_rects[-1] = wiped_rects[-1].merge(tail)
	var packed := PackedVector4Array()
	packed.resize(8)
	for i in wiped_rects.size():
		var r := wiped_rects[i]
		packed[i] = Vector4(r.position.x,r.position.y,r.size.x,r.size.y)
	parameter(&"wiped_rects",packed)
	parameter(&"wipe_count",wiped_rects.size())

func hud_glass() -> GlassSurface:
	_hud_stock = true
	if is_node_ready(): _glass_stock()
	return self


func _glass_stock() -> void:
	parameter(&"ground_glass", ReferenceFinishes.material("P01" if menu_surface and not _hud_stock else "P02", 0).albedo_texture)
	parameter(&"edge_light", ReferenceFinishes.material("P08", 0).albedo_texture)


func set_pipeline(next: int) -> void:
	if pipeline == next: return
	pipeline = next
	_locals.shader = LIVE_SHADER if next==LIVE else STATIC_SHADER
	for key: StringName in params:
		_locals.set_shader_parameter(key,params[key])
	_locals.set_shader_parameter(&"opaque",next==SOLID)
	_locals.set_shader_parameter(&"has_still",next==FROZEN)

func parameter(key: StringName, value: Variant) -> void:
	if params.has(key) and params[key]==value: return
	params[key] = value
	_locals.set_shader_parameter(key,value)

func press(down: bool) -> void:
	if _press_tween != null: _press_tween.kill()
	var level := 1.0 if down else 0.0
	if is_instance_valid(backdrop) and backdrop.state.reduced:
		parameter(&"pressure",level)
		return
	_press_tween = create_tween()
	_press_tween.tween_method(func(v: float) -> void: parameter(&"pressure",v),float(params.get(&"pressure",0.0)),level,0.06 if down else 0.14)
