class_name HudGlyph
extends Control
## Shape-coded status strip or progress arc, drawn independently of the text.
enum { STATUS, RING, TIMER }
var kind := STATUS
var level := 0
var fraction := 0.0

func _init() -> void:
	mouse_filter=Control.MOUSE_FILTER_IGNORE

func set_level(next: int) -> void:
	if level==next: return
	level=next
	queue_redraw()

func progress(value: float) -> void:
	if is_equal_approx(fraction,value): return
	fraction=value
	queue_redraw()

func _draw() -> void:
	if kind!=STATUS:
		var center:=size*0.5
		var r:=minf(size.x,size.y)*0.5-3.0
		var tint:=UISkin.WARM if kind==TIMER and level>0 else UISkin.INK
		draw_arc(center,r,0,TAU,36,Color(UISkin.SHADE,0.74),4,true)
		if fraction>0: draw_arc(center,r,-PI*0.5,-PI*0.5+TAU*fraction,36,tint,3.0 if level>0 else 2.0,true)
		return
	var top:=4.0
	var bottom:=maxf(top+2.0,size.y-4.0)
	if level==0:
		draw_line(Vector2(3,top),Vector2(3,bottom),UISkin.ACCENT,3.0,true)
	elif level==1:
		draw_dashed_line(Vector2(3,top),Vector2(3,bottom),UISkin.WARM,3.0,4.0,true,true)
	else:
		var points:=PackedVector2Array()
		for i in range(ceili((bottom-top)/4.0)+1):
			points.append(Vector2(2.0+3.0*(i%2),minf(top+i*4.0,bottom)))
		draw_polyline(points,UISkin.DANGER,2.0,true)
