class_name WindowGazeView
extends Node3D
## A pupil and raised palm occupy the far side of a translucent, damp pane.

const CONDENSATION := preload("res://game/presentation/world/campus/window_condensation.gdshader")
var eyes: Node3D
var pupil: OtherworldFigure


func build(nz: float) -> void:
	name = "WindowGaze"
	pupil = OtherworldFigure.make("person")
	pupil.position = Vector3(0, 0, -nz * .27)
	pupil.rotation.y = PI if nz > 0 else 0.0
	add_child(pupil)
	pupil.raise_palm(1.0)
	eyes = Node3D.new()
	eyes.name = "Eyes"
	eyes.position = Vector3(0, WindowGazeModule.EYE, nz * .018)
	add_child(eyes)
	var glass := MeshInstance3D.new()
	var pane := QuadMesh.new()
	pane.size = Vector2(.83, 1.74)
	glass.mesh = pane
	glass.position.y = .97
	var wet := ShaderMaterial.new()
	wet.shader = CONDENSATION
	glass.material_override = wet
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glass)
	var aluminium := StandardMaterial3D.new()
	aluminium.albedo_color = Color("444c4f")
	aluminium.metallic = .47
	aluminium.roughness = .55
	for side in [-1.,1.]:
		_rail(Vector3(side*.427,.97,0),Vector3(.027,1.79,.035),aluminium)
		_rail(Vector3(0,.97+side*.88,0),Vector3(.88,.026,.036),aluminium)
	_rail(Vector3(0,.76,.007*nz),Vector3(.85,.030,.041),aluminium)


func _rail(at: Vector3, dimensions: Vector3, metal: Material) -> void:
	var rail := MeshInstance3D.new()
	var bar := BoxMesh.new()
	bar.size = dimensions
	rail.mesh = bar
	rail.material_override = metal
	rail.position = at
	add_child(rail)


func track(player_eye: Vector3) -> void:
	if eyes.global_position.distance_squared_to(player_eye) < .000001: return
	eyes.look_at(player_eye, Vector3.UP, true)
	var local := pupil.to_local(player_eye)
	pupil.face.rotation.y = clampf(atan2(-local.x, -local.z), -.36, .36)
