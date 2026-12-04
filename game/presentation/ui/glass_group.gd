class_name GlassGroup
extends Control
## Only allocate a merged drawing rectangle while the two HUD pills touch.
var first: GlassSurface
var second: GlassSurface
var merged: GlassSurface
var _pending := false
var _joint := 0.0
var _motion: Tween

func bind(a: Control,b: Control) -> void:
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	first=GlassSurface.attach(a,GlassSurface.THIN,32.0)
	second=GlassSurface.attach(b,GlassSurface.THIN,32.0)
	first.live_priority=30
	second.live_priority=15
	merged=GlassSurface.attach(self,GlassSurface.THIN,32.0)
	merged.live_priority=32
	merged.manual_mask=true
	merged.parameter(&"grouped",true)
	for host: Control in [a,b]:
		host.item_rect_changed.connect(schedule)
		host.visibility_changed.connect(schedule)
	hide()
	schedule()

func schedule() -> void:
	if not _pending:
		_pending=true
		refit.call_deferred()

func refit() -> void:
	_pending=false
	if not is_instance_valid(first) or not is_inside_tree(): return
	var a:=first.host.get_global_rect()
	var b:=second.host.get_global_rect()
	var both:=first.host.is_visible_in_tree() and second.host.is_visible_in_tree()
	var close:=both and a.grow(12.0).intersects(b)
	var bounds:=a.merge(b)
	if both and (close or visible) and bounds.size.length()<900.0:
		global_position=bounds.position
		size=bounds.size
		var delta_a:=a.position-bounds.position
		var delta_b:=b.position-bounds.position
		merged.parameter(&"pill_a",Vector4(delta_a.x,delta_a.y,a.size.x,a.size.y))
		merged.parameter(&"pill_b",Vector4(delta_b.x,delta_b.y,b.size.x,b.size.y))
		merged.set_wipes([Rect2(delta_a,a.size).grow(-5.0),Rect2(delta_b,b.size).grow(-5.0)])
		if close and not visible:
			show()
			first.hide()
			second.hide()
		if _motion!=null: _motion.kill()
		var target:=float(close)
		if is_instance_valid(merged.backdrop) and merged.backdrop.state.reduced:
			_set_joint(target)
			if not close: _separate()
		else:
			_motion=create_tween()
			_motion.tween_method(_set_joint,_joint,target,0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			if not close: _motion.tween_callback(_separate)
	else: _separate()

func _set_joint(v: float) -> void:
	_joint=v
	merged.parameter(&"joint",v)

func _separate() -> void:
	hide()
	first.show()
	second.show()
