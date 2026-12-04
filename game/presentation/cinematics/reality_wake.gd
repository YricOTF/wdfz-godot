class_name RealityWake
extends "res://game/presentation/cinematics/ending_classroom.gd"
## Shared three-second ending shot from the seated player’s eyes.
const SECONDS := 3.0
const ROUTES := ["face", "car_tail", "portal", "cyber", "dismissal", "international"]


static func lift(seconds: float) -> float:
	return smoothstep(0.0, .8, seconds)


static func seated_eye(at: Vector3, rise: float, yaw: float = PI / 2) -> Vector3:
	return at + Vector3(-sin(yaw), 0, -cos(yaw)) * (.26 * (1.0 - rise)) + Vector3.UP * lerpf(.88, 1.35, rise)


func _cue(id: String, sound_id: String, gain := .55) -> void:
	if _played.has(id): return
	_played[id] = true
	if _sound.is_valid(): _sound.call(sound_id,{"k":gain})


func apply(t: float, camera: Camera3D, ui: GameUI) -> void:
	camera.environment = env
	ui.set_normal_world(1)
	ui.cut_flash(0)
	ui.scene_post().parameter("exposure",1.0)
	var rise := lift(t-.3)
	var eye := seated_eye(seat,rise)
	var gaze := eye + Vector3(-1,lerpf(-1.55,-.05,rise),0)
	var detail := book.position
	match _detail:
		"car_tail","cyber": detail = hand.position
		"dismissal": detail = clock.get_parent_node_3d().position
		"international","portal": detail = reader.position + Vector3.UP*1.5
	var turn := smoothstep(1.05,2.25,t)
	if _detail in ["face","car_tail","cyber"]:
		eye = eye.lerp(detail + Vector3(.29,.34,.055),turn)
	elif _detail == "dismissal":
		eye = eye.lerp(detail + Vector3(1.0,-.12,.1),turn)
	camera.look_at_from_position(to_global(eye),to_global(gaze.lerp(detail,turn)),Vector3.UP)
	clock.rotation.z = -TAU*(15.0+floorf(t))/60.0
	for i in students.size():
		var pupil := students[i]
		FigureGait.sample_clip(pupil.animation,"sit",t+i*.37)
		pupil.rotation.z = sin(t*1.7+i)*.005
	ui.cut_caption(("「%s。」" % _name if _detail == "international" else "到。") if _detail in ["international","portal"] and t > 1.3 else "")
	ui.cut_fade(maxf(1.0-smoothstep(.3,.72,t),smoothstep(2.56,3.0,t)))
	if t > .3:
		_cue("bird","campus.bird",.38)
		_cue("page","scene.page",.35)
	if _detail == "cyber" and t >= 1.27: _cue("chair","dread.chair",.5)
	elif _detail == "dismissal" and t >= 1.0: _cue("tick%d"%floori(t),"scene.tick",.6)
	elif _detail in ["international","portal"] and t >= 1.2: _cue("call","dread.call",.25)
