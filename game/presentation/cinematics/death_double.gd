class_name DeathDouble
extends StudentAvatar
## Disposable local costume and skeleton. Sample an absolute clip time so replay
## scrubbing cannot accumulate a head turn or change a seated character's pose.
static func make(id: String) -> DeathDouble:
	var body := DeathDouble.new()
	body.name = "PlayerDouble"
	body.dress(id)
	return body

func sample(action: String, seconds: float, head_yaw: float = 0.0) -> void:
	if animation == null or not animation.has_animation(action): return
	if animation.current_animation != action: animation.play(action,0.0)
	var length := animation.get_animation(action).length
	animation.seek(fposmod(maxf(0,seconds),maxf(length,.001)),true)
	if skeleton != null:
		var head := skeleton.find_bone(&"Head")
		if head >= 0:
			var pose := skeleton.get_bone_pose_rotation(head)
			skeleton.set_bone_pose_rotation(head,pose * Quaternion(Vector3.UP,head_yaw))
	var blink := 1.0 - smoothstep(0,.18,absf(fposmod(seconds,5.4)-3.25))
	for part: MeshInstance3D in _eyelids:
		for index in _eyelids[part]: part.set_blend_shape_value(index,blink)

var _eyelids := {}

func _ready() -> void:
	for part: MeshInstance3D in find_children("*","MeshInstance3D",true,false):
		for i in part.get_blend_shape_count():
			var label := String(part.mesh.get_blend_shape_name(i)).to_lower()
			if "blink" in label or "eyelid" in label:
				if not _eyelids.has(part): _eyelids[part] = []
				_eyelids[part].append(i)
