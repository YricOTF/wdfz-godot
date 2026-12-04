class_name PaperSurface
extends ColorRect
enum { NOTEBOOK, GRAPH, ARCHIVE, REPORT, DESK, CRT }
const PAPER := Color("d8d0bf")
const INK := Color("2a251e")
const PEN := Color("494639")
const RED := Color("9e2b25")
const SHADER := preload("res://content/ui/materials/school_paper.gdshader")
var _ink := ShaderMaterial.new()

static func attach(host: Control, kind: int = ARCHIVE) -> PaperSurface:
	if host.has_meta(&"paper_surface"): return host.get_meta(&"paper_surface") as PaperSurface
	var sheet := PaperSurface.new()
	sheet.name = "SchoolPaper"
	host.set_meta(&"paper_surface",sheet)
	GlassSurface.strip_style(host)
	var mount := Node2D.new()
	mount.show_behind_parent = true
	host.add_child(mount,false,Node.INTERNAL_MODE_FRONT)
	sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sheet._ink.shader = SHADER
	sheet._ink.set_shader_parameter(&"stock",kind)
	var stock_id: String = ["J02","J08","P03","P03","M04","P04"][clampi(kind, NOTEBOOK, CRT)]
	sheet._ink.set_shader_parameter(&"fibre", ReferenceFinishes.material(stock_id, 0).albedo_texture)
	sheet.material = sheet._ink
	mount.add_child(sheet)
	var fit := func() -> void:
		sheet.size = host.size
		sheet._ink.set_shader_parameter(&"sheet_size",host.size)
	host.resized.connect(fit)
	fit.call()
	return sheet

func set_reduced(value: bool) -> void:
	_ink.set_shader_parameter(&"reduced",value)

static func ink_text(node: Node) -> void:
	for child: Node in node.get_children():
		if child is BaseButton or child.has_meta(&"glass_surface"): continue
		if child is Label: child.add_theme_color_override("font_color",INK)
		if child is RichTextLabel: child.add_theme_color_override("default_color",INK)
		ink_text(child)

static func paper_button(button: Button) -> void:
	var normal:=StyleBoxFlat.new()
	normal.bg_color=PAPER.lightened(0.12)
	normal.border_color=Color(PEN,0.45)
	normal.set_content_margin_all(6)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(3)
	var selected:=normal.duplicate() as StyleBoxFlat
	selected.bg_color=PAPER.lightened(0.29)
	selected.border_width_left=3
	selected.border_color=RED
	var focus:=normal.duplicate() as StyleBoxFlat
	focus.draw_center=false
	focus.border_color=INK
	focus.set_border_width_all(2)
	focus.shadow_color=UISkin.WARM
	focus.shadow_size=2
	button.add_theme_stylebox_override("normal",normal)
	button.add_theme_stylebox_override("focus",focus)
	for key: String in ["hover","pressed","hover_pressed"]:
		button.add_theme_stylebox_override(key,selected)
	for key: String in ["font_color","font_hover_color","font_pressed_color","font_hover_pressed_color","font_focus_color"]:
		button.add_theme_color_override(key,INK)
