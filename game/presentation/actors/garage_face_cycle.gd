extends RefCounted
## One clock per observer. Only the live garage advances it. No gameplay RNG,
## wall clock, shared material, or additional network state.
const SKIN := preload("res://game/presentation/world/campus/garage_face.gdshader")
var material: ShaderMaterial
var _rng := RandomNumberGenerator.new()
var _white := false
var _hold := 0.0
var _amount := 0.0


func _init(face: MeshInstance3D) -> void:
	_rng.randomize()
	_hold = _rng.randf_range(.7, 2.1)
	if face.mesh == null: return
	for i in face.mesh.get_surface_count():
		var ash := face.mesh.surface_get_material(i) as BaseMaterial3D
		if ash == null or not ash.resource_name.contains("Fractured ash skin"): continue
		material = ShaderMaterial.new()
		material.shader = SKIN
		material.set_shader_parameter(&"ash", ash.albedo_texture)
		material.set_shader_parameter(&"detail", ash.normal_texture)
		RenderMaterials.set_surface_override(face, i, material)
		break


static func white_seconds(hard: bool, san: float) -> float:
	return .80 + (.85 if hard else 0.0) + 1.60 * (1.0 - clampf(san, 0.0, 100.0) / 100.0)


func advance(dt: float, hard: bool, san: float, reduced: bool) -> void:
	if dt <= 0.0 or material == null: return
	# Spend a full hold at each end, even after a render stall. Sample SAN on
	# entering white so a mid-cycle heal cannot cut the current hold short.
	if _hold > 0.0:
		_hold -= dt
		if _hold > 0.0: return
		dt = -_hold
		_white = not _white
	var next := move_toward(_amount, 1.0 if _white else 0.0, dt / (.65 if reduced else .16))
	if next == _amount: return
	_amount = next
	material.set_shader_parameter(&"white_phase", smoothstep(0., 1., _amount))
	if _amount == 1.0:
		_hold = white_seconds(hard, san)
	elif _amount == 0.0:
		_hold = _rng.randf_range(2.2, 5.2) if reduced else _rng.randf_range(.85, 4.1)
