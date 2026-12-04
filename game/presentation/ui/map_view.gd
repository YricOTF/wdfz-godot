class_name MapView
extends Control
## The handbook's map pages (exploration-map.js and ui.js renderMap): the walked-floor sketch of one
## room, or the campus plan. Drawn on a dark paper; only what was seen is inked.

const PAPER := PaperSurface.PAPER
const DOT := Color("a8a29a")
const WALL_FILL := Color("898477")
const WALL_LINE := PaperSurface.INK
const FLOOR_A := Color("e6dece")
const FLOOR_B := Color("e1d8c7")
const TONES := {"route": PaperSurface.INK, "seal": PaperSurface.RED, "brass": Color("70592e"), "done": Color("3a5c4d"), "prop": PaperSurface.PEN}
const MARKS := {"S": "梯", "J": "电", "L": "廊", "O": "出", "H": "藏", "T": "台", "K": "台", "D": "机", "Q": "服", "u": "书", "j": "门", "M": "售", "d": "桌", "f": "柜", "R": "架", "q": "柜", "k": "台", "N": "镜", "C": "仪", "Y": "球", "Z": "摆"}
const PLAN_LABELS := ["roof", "plaza", "garden", "link"]
const AERIAL := preload("res://assets/ui/campus_satellite.jpg")
const PLAYER_PIN := PaperSurface.RED
const TARGET_PIN := Color("ffd681")

var room: Dictionary = {}
var seen: PackedByteArray
var label_of: Callable           # (room, c, r) -> String, for the dynamic marks (open, locked, left behind)
var me := Vector2.ZERO           # world position and facing on this sketch
var appearance_offset := Vector2.ZERO:
	set(value):
		if appearance_offset != value:
			appearance_offset = value
			queue_redraw()
var ang := 0.0
var here := false
var cell := 12.0
var scroll_min_width := 480.0
var scroll_max_height := 400.0
## Overlays for the replay and the footprint map: {pts: PackedVector2Array (world), col: Color} polylines, {p: Vector2, r: float} dwell circles.
var trails: Array = []
var dwells: Array = []

# The campus plan.
var plan: Dictionary = {}        # {bound, objects, gates, me, ang}
var plan_scale := 0.4


## The printed plan faces north. Give the same bearing in text at phone sizes.
static func landmark_note(landmark: String, offset: Vector2, indoors: bool, action: String = "") -> String:
	const DIRECTIONS := ["东", "东南", "南", "西南", "西", "西北", "北", "东北"]
	if not offset.is_finite(): return landmark if action.is_empty() else "%s · %s" % [landmark, action]
	if offset.length() <= 22.0: return "%s就在附近。" % landmark + (action + "。" if not action.is_empty() else "")
	var bearing: String = DIRECTIONS[posmod(roundi(offset.angle() / (PI / 4.0)), DIRECTIONS.size())]
	var direction := "%s在%s侧。" % [landmark, bearing]
	if not action.is_empty(): direction += ("出楼后" if indoors else "") + action + "。"
	return direction


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN


static func tone(mark: String) -> String:
	if mark == "留":
		return "brass"
	if mark == "锁" or mark == "×":
		return "seal"
	if mark in ["✓", "开", "记"]:
		return "done"
	if "梯电廊出".contains(mark):
		return "route"
	return "prop"


static func static_mark(ch: String) -> String:
	return String(MARKS.get(ch, ""))


## Floor sketch of one room.
func show_floor(r: Dictionary, bits: PackedByteArray, labeler: Callable, player: Vector2, facing: float, is_here: bool, avail: float = 460.0, zoom: float = 1.0) -> void:
	room = r
	seen = bits
	label_of = labeler
	me = player
	ang = facing
	here = is_here
	plan = {}
	cell = clampf(floorf(avail / float(r["cols"])), 9.0, 22.0) * zoom
	custom_minimum_size = Vector2(float(r["cols"]) * cell, float(r["rows"]) * cell)
	_fit_scroll()
	queue_redraw()


func show_plan(p: Dictionary, avail: Vector2 = Vector2(440, 520), zoom: float = 1.0) -> void:
	room = {}
	plan = p
	var b: Dictionary = p["bound"]
	var bw := float(b["x1"]) - float(b["x0"])
	var bh := float(b["y1"]) - float(b["y0"])
	plan_scale = minf(avail.x / bw, avail.y / bh) * zoom
	custom_minimum_size = Vector2(roundf(bw * plan_scale), roundf(bh * plan_scale))
	_fit_scroll()
	queue_redraw()


static func aerial_bounds(data: Dictionary) -> Rect2:
	var b: Dictionary = data["bound"]
	var origin := Vector2(b["x0"], b["y0"])
	return Rect2(origin, Vector2(b["x1"], b["y1"]) - origin)


func player_pixel() -> Vector2:
	if not plan.is_empty():
		return (Vector2(plan.get("me", Vector2.INF)) - aerial_bounds(plan).position) * plan_scale
	if room.is_empty() or not here: return Vector2.INF
	return (me - Vector2(room["ox"], room["oy"])) / Vector2(room["tw"], room["th"]) * cell


## Scrolling and navigation always use player_pixel(). Only the ink shifts.
func displayed_player_pixel() -> Vector2:
	var at := player_pixel()
	if not at.is_finite() or appearance_offset == Vector2.ZERO: return at
	return (at + appearance_offset).clamp(Vector2.ONE * 8.0, size.max(Vector2.ONE * 16.0) - Vector2.ONE * 8.0)


static func pointer(at: Vector2, angle: float, length: float) -> PackedVector2Array:
	return PackedVector2Array([at + Vector2.from_angle(angle) * length,
		at + Vector2.from_angle(angle + 2.5) * length * .70,
		at + Vector2.from_angle(angle - 2.5) * length * .70])


## The scroll area follows the picture (a short floor does not leave a tall empty page).
func _fit_scroll() -> void:
	var sc := get_parent() as ScrollContainer
	if sc != null:
		sc.custom_minimum_size = Vector2(scroll_min_width, clampf(custom_minimum_size.y + 14.0, minf(120,scroll_max_height), scroll_max_height))


func _draw() -> void:
	if not plan.is_empty():
		_draw_plan()
		return
	if room.is_empty():
		return
	var cols := int(room["cols"])
	var rows := int(room["rows"])
	var grid: Array = room["grid"]
	draw_rect(Rect2(Vector2.ZERO, size), PAPER)
	for x in cols+1: draw_line(Vector2(x*cell,0),Vector2(x*cell,rows*cell),DOT,1.0)
	for y in rows+1: draw_line(Vector2(0,y*cell),Vector2(cols*cell,y*cell),DOT,1.0)
	var is_seen := func(c: int, r: int) -> bool: return c >= 0 and r >= 0 and c < cols and r < rows and seen[r * cols + c] != 0
	for r in rows:
		var row := String(grid[r])
		for c in cols:
			if not is_seen.call(c, r):
				var pen:=Vector2(c,r)*cell
				draw_line(pen+Vector2(2,cell-2),pen+Vector2(cell-2,2),Color(PaperSurface.PEN,0.26),1.0,true)
				continue
			if row.substr(c, 1) == "#":
				draw_rect(Rect2(c * cell, r * cell, cell, cell), WALL_FILL)
			else:
				draw_rect(Rect2(c * cell, r * cell, cell, cell), FLOOR_A if ((c + r) & 1) == 1 else FLOOR_B)
	var lw := maxf(1.5, cell / 8.0)
	for r in rows:
		var row2 := String(grid[r])
		for c in cols:
			if row2.substr(c, 1) != "#" or not is_seen.call(c, r):
				continue
			for d: Vector2i in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
				var nc := c + d.x
				var nr := r + d.y
				var wall_there := nc < 0 or nr < 0 or nc >= cols or nr >= rows or String(grid[nr]).substr(nc, 1) == "#"
				if wall_there or not is_seen.call(nc, nr):
					continue
				var x0 := c * cell
				var y0 := r * cell
				if d.y == -1:
					draw_line(Vector2(x0, y0), Vector2(x0 + cell, y0), WALL_LINE, lw)
				elif d.y == 1:
					draw_line(Vector2(x0, y0 + cell), Vector2(x0 + cell, y0 + cell), WALL_LINE, lw)
				elif d.x == -1:
					draw_line(Vector2(x0, y0), Vector2(x0, y0 + cell), WALL_LINE, lw)
				else:
					draw_line(Vector2(x0 + cell, y0), Vector2(x0 + cell, y0 + cell), WALL_LINE, lw)
	var font := get_theme_default_font()
	for r in rows:
		for c in cols:
			if not is_seen.call(c, r):
				continue
			var mark := String(label_of.call(room, c, r)) if label_of.is_valid() else ""
			if mark.is_empty():
				continue
			var t := tone(mark)
			var fs := roundi(cell * (0.62 if t == "prop" else 0.74))
			if t == "brass" or t == "seal":
				draw_rect(Rect2(c * cell + 1, r * cell + 1, cell - 2, cell - 2), Color(0.84, 0.69, 0.37, 0.22) if t == "brass" else Color(0.71, 0.2, 0.18, 0.28))
			var tw := font.get_string_size(mark, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			if mark in ["梯", "电"]:
				var texture := UIArt.landmark("stairs" if mark == "梯" else "elevator")
				if texture != null:
					draw_texture_rect(texture, Rect2(c * cell, r * cell, cell, cell), false)
					continue
			draw_string(font, Vector2((c + 0.5) * cell - tw / 2.0, (r + 0.5) * cell + fs * 0.36), mark, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, TONES[t])
	for tr: Dictionary in trails:
		var pts := PackedVector2Array()
		for w: Vector2 in tr["pts"]:
			pts.append(Vector2((w.x - float(room["ox"])) / float(room["tw"]), (w.y - float(room["oy"])) / float(room["th"])) * cell)
		if pts.size() >= 2:
			draw_polyline(pts, tr["col"], 2.0)
	for dw: Dictionary in dwells:
		var dwp: Vector2 = dw["p"]
		var dp := Vector2((dwp.x - float(room["ox"])) / float(room["tw"]), (dwp.y - float(room["oy"])) / float(room["th"])) * cell
		draw_circle(dp, cell * (0.35 + minf(float(dw["r"]), 4.0) * 0.18), Color(0.85, 0.28, 0.24, 0.28))
	if here:
		var ink := displayed_player_pixel()
		var px := ink.x
		var py := ink.y
		var L := maxf(9.0, cell * 0.9)
		var pts := PackedVector2Array([Vector2(px, py) + Vector2(cos(ang), sin(ang)) * L, Vector2(px, py) + Vector2(cos(ang + 2.45), sin(ang + 2.45)) * L * 0.62,
			Vector2(px, py) + Vector2(cos(ang - 2.45), sin(ang - 2.45)) * L * 0.62])
		draw_arc(Vector2(px, py), L + 1.0, 0.0, TAU, 32, PLAYER_PIN, 2.0, true)
		draw_colored_polygon(pts, PLAYER_PIN)
		draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[0]]), PAPER, 2.0)


static func road_rects(data: Dictionary, sc: float) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var bound: Dictionary = data["bound"]
	for road: Array in data.get("roads",[]):
		out.append(Rect2((float(road[0])-float(bound["x0"]))*sc,(float(road[1])-float(bound["y0"]))*sc,(float(road[2])-float(road[0]))*sc,(float(road[3])-float(road[1]))*sc))
	return out


## Original UI.renderMap label placement. Text metrics are provided by the active font.
static func plan_labels(data: Dictionary, sc: float, extent: Vector2, measure: Callable) -> Array[Dictionary]:
	if not data.get("terrace", {}).is_empty():
		return _campus_labels(data, sc, extent, measure)
	var labels: Array[Dictionary] = []
	var boxes: Array[Rect2] = []
	var used: Array[Rect2] = []
	var bound: Dictionary = data["bound"]
	var origin := Vector2(bound["x0"],bound["y0"])
	var at := func(x: float,y: float) -> Vector2: return (Vector2(x,y)-origin)*sc
	var clamp_label := func(p: Vector2,w: float) -> Vector2: return Vector2(clampf(p.x,3,extent.x-w-3),clampf(p.y,13,extent.y-4))
	for object: Dictionary in data["objects"]:
		if object["k"] == "roof": boxes.append(Rect2(at.call(object["x"],object["y"]),Vector2(object["w"],object["h"])*sc))
	for object: Dictionary in data["objects"]:
		if not object["k"] in PLAN_LABELS or float(object["w"])*sc<=34: continue
		var pos: Vector2 = at.call(object["x"],object["y"])+Vector2(3,12)
		var text := String(object["name"])
		var width: float = measure.call(text,10)
		labels.append({"text":text,"pos":pos,"size":10,"gate":false})
		used.append(Rect2(pos-Vector2(0,10),Vector2(width,10)))
	# Reserve gate labels before placing small buildings, as the source does.
	var gates: Array[Dictionary] = []
	for gate: Array in data["gates"]:
		var width: float = measure.call(gate[0],11)
		var pos: Vector2 = clamp_label.call(at.call(gate[1],gate[2])+Vector2(-11,-6),width)
		used.append(Rect2(pos-Vector2(0,11),Vector2(width,11)))
		gates.append({"text":gate[0],"pos":pos,"size":11,"gate":true})
	for object: Dictionary in data["objects"]:
		if not object["k"] in PLAN_LABELS or float(object["w"])*sc>34: continue
		var text := String(object.get("short",object["name"]))
		var width: float = measure.call(text,10)
		var own: Vector2 = at.call(object["x"],object["y"])
		var end := own+Vector2(object["w"],object["h"])*sc
		var candidates := [Vector2(end.x+3,own.y+12),Vector2(own.x,end.y+11),Vector2(own.x-width-3,own.y+12)]
		var best: Vector2 = candidates[0]
		var cost_best := 1000000
		for candidate: Vector2 in candidates:
			var pos: Vector2 = clamp_label.call(candidate,width)
			var rect := Rect2(pos-Vector2(0,10),Vector2(width,10))
			var cost := 0
			for other: Rect2 in used:
				if rect.intersects(other): cost += 10
			for building: Rect2 in boxes:
				if not building.position.is_equal_approx(own) and rect.intersects(building): cost += 1
			if cost<cost_best:
				cost_best = cost
				best = pos
		best = clamp_label.call(best,width)
		labels.append({"text":text,"pos":best,"size":10,"gate":false})
		used.append(Rect2(best-Vector2(0,10),Vector2(width,10)))
	labels.append_array(gates)
	return labels


## Place mandatory landmarks first. Near a dense group, try alternate positions
## around the same feature instead of discarding its name when the text overlaps.
static func _campus_labels(data: Dictionary, sc: float, extent: Vector2, measure: Callable) -> Array[Dictionary]:
	var origin := Vector2(data["bound"]["x0"], data["bound"]["y0"])
	var features: Array[Dictionary] = []
	for gate: Array in data["gates"]:
		features.append({"text": gate[0], "point": Vector2(gate[1], gate[2]), "gate": true})
	var stairs: Dictionary = data["terrace"]["stairs"]
	var top := Vector2((float(stairs["x0"]) + float(stairs["x1"])) * .5, float(stairs["z1"]))
	features.append({"text": "高台台阶", "point": top / float(data["unit_scale"]), "gate": false})
	var plots: Array = data["objects"].duplicate()
	for id: String in ["field", "guard", "garage"]:
		var index := plots.find_custom(func(o: Dictionary) -> bool: return o["id"] == id)
		if index >= 0: plots.push_front(plots.pop_at(index))
	for o: Dictionary in plots:
		if o["k"] not in ["roof", "link", "passage", "lawn", "fixture", "field", "garden", "plaza"]: continue
		var name := "车库出口坡道" if o["id"] == "garage" else String(o["name"])
		features.append({"text": name, "point": Vector2(o["x"], o["y"]) + Vector2(o["w"], o["h"]) * .5, "gate": false})
	var labels: Array[Dictionary] = []
	var occupied: Array[Rect2] = []
	for feature: Dictionary in features:
		var fs := 11 if feature["gate"] else 10
		var width := float(measure.call(feature["text"], fs))
		var at: Vector2 = (feature["point"] - origin) * sc
		var found := false
		for row: int in [0, -1, 1, -2, 2, -3, 3, -4, 4]:
			for column: int in [0, 1, -1]:
				var pos := at + Vector2(-width * .5 + column * (width * .55 + 4), 4 + row * (fs + 7))
				pos = pos.clamp(Vector2(4, fs + 2), Vector2(extent.x - width - 4, extent.y - 6))
				var tag := Rect2(pos - Vector2(3, fs), Vector2(width + 6, fs + 5))
				if occupied.any(func(other: Rect2) -> bool: return tag.intersects(other)):
					continue
				occupied.append(tag)
				labels.append({"text": feature["text"], "size": fs, "pos": pos, "gate": feature["gate"]})
				found = true
				break
			if found: break
	return labels


func _draw_terrace(bounds: Rect2, extent: Vector2) -> void:
	var terrace: Dictionary = plan.get("terrace", {})
	if terrace.is_empty(): return
	var unit := float(plan["unit_scale"])
	var stairs: Dictionary = terrace["stairs"]
	var y := (float(terrace["edge_z"]) / unit - bounds.position.y) * plan_scale
	var left := (float(stairs["x0"]) / unit - bounds.position.x) * plan_scale
	var right := (float(stairs["x1"]) / unit - bounds.position.x) * plan_scale
	draw_line(Vector2(0, y), Vector2(left, y), Color("d0c5a5"), 1.0)
	draw_line(Vector2(right, y), Vector2(extent.x, y), Color("d0c5a5"), 1.0)
	for i in 4:
		var z := lerpf(float(stairs["z0"]), float(stairs["z1"]), float(i) / 3)
		var sy := (z / unit - bounds.position.y) * plan_scale
		draw_line(Vector2(left, sy), Vector2(right, sy), TARGET_PIN, 1.0)


func _draw_plan() -> void:
	var bounds := aerial_bounds(plan)
	var extent := bounds.size * plan_scale
	var font := get_theme_default_font()
	draw_rect(Rect2(Vector2.ZERO, size), Color("0d161b"))
	draw_texture_rect(AERIAL, Rect2(Vector2.ZERO, extent), false, Color("c5d1cb"))
	draw_rect(Rect2(Vector2.ZERO, extent), Color("527068"), false, 1.0)
	_draw_terrace(bounds, extent)
	var measure := func(text: String, font_size: int) -> float: return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var labels := plan_labels(plan, plan_scale, extent, measure)
	labels.reverse() # Give the three gates first claim on the available label space.
	var occupied: Array[Rect2] = []
	for label: Dictionary in labels:
		var fs := int(label["size"])
		var at: Vector2 = label["pos"]
		var ink := TARGET_PIN if label["gate"] else UISkin.INK
		var width := font.get_string_size(label["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var tag := Rect2(at - Vector2(3, fs), Vector2(width + 6, fs + 5))
		if occupied.any(func(other: Rect2) -> bool: return tag.intersects(other)): continue
		occupied.append(tag)
		draw_rect(tag, Color(0.045, 0.085, 0.10, 0.90))
		draw_string(font, at, label["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)
	for gate: Array in plan["gates"]:
		var at := (Vector2(gate[1], gate[2]) - bounds.position) * plan_scale
		draw_rect(Rect2(at - Vector2(2, 2), Vector2(4, 4)), TARGET_PIN)
	for point: Vector2 in plan.get("observations", []):
		var dot := (point - bounds.position) * plan_scale
		draw_rect(Rect2(dot - Vector2(3, 3), Vector2(6, 6)), UISkin.INK, false, 1.5)
	if plan.has("target"):
		var pin: Vector2 = (plan["target"] - bounds.position) * plan_scale
		draw_circle(pin, 9, Color(0.06, 0.10, 0.12, 0.85))
		draw_arc(pin, 8, 0, TAU, 24, TARGET_PIN, 2.0, true)
		draw_circle(pin, 2.5, TARGET_PIN)
	var at := displayed_player_pixel()
	if not at.is_finite(): return
	draw_circle(at, 10, Color(0.06, 0.10, 0.12, 0.94))
	draw_arc(at,9.0,0.0,TAU,36,PLAYER_PIN,2.0,true)
	draw_colored_polygon(pointer(at, float(plan["ang"]), 7.0), PLAYER_PIN)
