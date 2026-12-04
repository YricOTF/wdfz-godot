class_name SurvivalEffect
extends ColorRect
## A local, input-transparent protection cue. It owns no game state or timers in AI.
const SECONDS := 1.2
var elapsed := 0.0
var _head: Node3D
var _last_turn := 0.0


static func visible_face(world: CampusWorld, source: String, camera: Camera3D) -> Node3D:
	if not is_instance_valid(world): return null
	var face: Node3D
	if source.begins_with("an:") and is_instance_valid(world.anomaly_fx):
		var props := world.anomaly_fx._extra.get("original") as AnomalyProps
		if is_instance_valid(props): face = props._visage
	elif source in ["garage","car_entry","car_chase"] and is_instance_valid(world._garage_shadow):
		face = world._garage_shadow.face
	elif source == "patrol" and is_instance_valid(world._patrol_figure):
		face = world._patrol_figure.face
	return face if is_instance_valid(face) and face.is_visible_in_tree() and camera.is_position_in_frustum(face.global_position) else null


func begin(kind: String, face: Node3D, _camera: Camera3D, reduced: bool, audio: AudioFx) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if kind == "knife":
		var shader := Shader.new()
		shader.code = """
shader_type canvas_item;
uniform float t;
void fragment(){
 float edge = smoothstep(0.27,0.68,length(UV-0.5));
 float envelope = smoothstep(0.0,0.07,t)*(1.0-smoothstep(0.10,0.43,t));
 COLOR = vec4(0.015,0.022,0.023,0.65*edge*envelope);
}"""
		var mat := ShaderMaterial.new()
		mat.shader = shader
		material = mat
		if audio: audio.play("scene.relay", {"k": .50})
	elif kind == "elixir":
		var shader := Shader.new()
		shader.code = """
shader_type canvas_item;
uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_linear;
uniform float t;
uniform bool reduce_flash;
void fragment(){
 vec2 uv = SCREEN_UV;
 float d = length((uv-0.5)*vec2(1.3,1.0));
 float edge = smoothstep(0.30,0.77,d);
 float blur = reduce_flash ? 0.0 : (1.0-smoothstep(0.0,0.15,t))*0.0015;
 vec3 a = texture(scene,uv).rgb;
 vec3 b = 0.25*(texture(scene,uv+vec2(blur,0)).rgb+texture(scene,uv-vec2(blur,0)).rgb+texture(scene,uv+vec2(0,blur)).rgb+texture(scene,uv-vec2(0,blur)).rgb);
 float wave = smoothstep(0.0,0.23,t)*(1.0-smoothstep(0.36,1.2,t));
 COLOR=vec4(mix(b,a*vec3(0.76,1.06,1.02),edge*wave),1.0);
}"""
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("reduce_flash", reduced)
		material = mat
		if audio:
			audio.play("scene.swallow",{"k":.72})
			audio.play("threat.heartLow",{"k":.43})
	else:
		hide()
		_head = face
		if audio: audio.play("threat.breath",{"k":.42})


func _process(delta: float) -> void:
	elapsed += delta
	if elapsed >= SECONDS:
		queue_free()
		return
	if material: (material as ShaderMaterial).set_shader_parameter("t",elapsed)
	if is_instance_valid(_head):
		var turn := .19*sin(PI*smoothstep(0,SECONDS,elapsed))
		_head.rotation.y += turn-_last_turn
		_last_turn = turn


func _exit_tree() -> void:
	if is_instance_valid(_head): _head.rotation.y -= _last_turn
