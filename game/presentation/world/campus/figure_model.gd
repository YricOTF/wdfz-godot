class_name FigureModel
extends RefCounted
## Alternate lighting and height for scripted apparitions. Use the same
## approved bodies and walk animations as the hallway. Only the painted
## shadow on the window has no volume.
const ROLES := {"tall":"corridor", "roam":"roam", "person":"person", "teacher":"teacher", "neck":"perimeter", "sit":"sit"}
const HEIGHTS := {"tall":2.55, "roam":2.63, "person":1.85, "teacher":2.49, "neck":2.96, "sit":1.35}
const SHADOW := "res://assets/campus/figures/window_shadow.glb"
static var _sizes := {}


static func available(kind: String) -> bool:
	return ROLES.has(kind) and ResourceLoader.exists(CampusData.actor_key("figure/" + String(ROLES[kind])), "PackedScene")


static func _extent(role: String) -> Vector2:
	if _sizes.has(role): return _sizes[role]
	var scene := CampusData.actor_scene("figure/" + role)
	if scene == null: return Vector2(0.0,1.0)
	var rest := scene.instantiate()
	var lo := INF
	var hi := -INF
	for part: MeshInstance3D in rest.find_children("*","MeshInstance3D",true,false):
		var box := part.transform * part.get_aabb()
		lo = minf(lo, box.position.y)
		hi = maxf(hi, box.end.y)
	rest.free()
	_sizes[role] = Vector2(lo, maxf(.01, hi-lo))
	return _sizes[role]


static func make(kind: String, color: Color, unlit: bool = false, scale: float = 1.0, emission: Color = Color.BLACK, fog_enabled: bool = true, flat_shadow: bool = false, shared_material: StandardMaterial3D = null, articulated: bool = false) -> Node3D:
	var root := Node3D.new()
	root.name = "Figure_" + kind
	if not available(kind): return root
	var inst: Node3D
	if flat_shadow and kind == "person":
		inst = (load(SHADOW) as PackedScene).instantiate()
		inst.rotation.y = PI
	else:
		var role := String(ROLES[kind])
		inst = OtherworldFigure.make(role, null, 0, false)
		var bounds := _extent(role)
		inst.scale = Vector3.ONE * height(kind) / bounds.y
		inst.position.y = -bounds.x * inst.scale.y
	root.add_child(inst)
	var mat := shared_material if shared_material != null else material(color, unlit, emission, fog_enabled)
	for mi: MeshInstance3D in inst.find_children("*", "MeshInstance3D", true, false):
		RenderMaterials.set_override(mi, mat)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if unlit else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if articulated: FigureGait.attach(root)
	root.scale = Vector3.ONE * scale
	return root


static func material(color: Color, unlit: bool = false, emission: Color = Color.BLACK, fog_enabled: bool = true) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	# Original figMesh callers tint the whole person; they do not enable vertexColors.
	# The exported asset carries baked vertex shades for other uses, which must not darken this tint.
	mat.vertex_color_use_as_albedo = false
	mat.albedo_color = color
	mat.roughness = 1.0
	mat.emission_enabled = emission != Color.BLACK
	mat.emission = emission
	mat.disable_fog = not fog_enabled
	if unlit:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return mat


static func height(kind: String) -> float:
	return HEIGHTS.get(kind,1.8)
