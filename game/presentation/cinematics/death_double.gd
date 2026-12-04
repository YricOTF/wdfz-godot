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
	for lid in _lids:
		lid.visible = blink > .015
		lid.scale.y = maxf(.02,blink)
	for part: MeshInstance3D in _eyelids:
		for index in _eyelids[part]: part.set_blend_shape_value(index,blink)

var _eyelids := {}
var _lids: Array[MeshInstance3D] = []

func _ready() -> void:
	for part: MeshInstance3D in find_children("*","MeshInstance3D",true,false):
		for i in part.get_blend_shape_count():
			var label := String(part.mesh.get_blend_shape_name(i)).to_lower()
			if "blink" in label or "eyelid" in label:
				if not _eyelids.has(part): _eyelids[part] = []
				_eyelids[part].append(i)

	if _eyelids.is_empty(): _fit_lids_to_rig()


## Some shipped uniforms have rigid eye surfaces instead of facial morphs.
## Fit the matte upper lids to that actor's actual eye surface in head space.
func _fit_lids_to_rig() -> void:
	if skeleton == null: return
	var head := skeleton.find_bone(&"Head")
	if head < 0: return
	var attachment := BoneAttachment3D.new()
	attachment.bone_name = &"Head"
	skeleton.add_child(attachment)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("aa8a78")
	for part: MeshInstance3D in _model.find_children("*","MeshInstance3D",true,false):
		var mesh := part.mesh as ArrayMesh
		if mesh == null: continue
		for surface in mesh.get_surface_count():
			var skin := mesh.surface_get_material(surface)
			if skin == null or String(skin.resource_name).to_lower() != "high-poly": continue
			var vertices: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			if vertices.is_empty(): continue
			var rest := skeleton.get_bone_global_rest(head)
			var mesh_to_skeleton := skeleton.global_transform.affine_inverse()*part.global_transform
			for side in [-1,1]:
				var bounds := AABB()
				var initialized := false
				for v in vertices:
					if signf(v.x) != side: continue
					if initialized: bounds = bounds.expand(v)
					else:
						bounds = AABB(v,Vector3.ZERO)
						initialized = true
				if not initialized: continue
				var lid := MeshInstance3D.new()
				var shape := SphereMesh.new()
				shape.radial_segments = 10
				shape.rings = 4
				shape.radius = maxf(bounds.size.x*.53,.008)
				shape.height = maxf(bounds.size.y*1.08,.016)
				lid.mesh = shape
				lid.material_override = material
				lid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				attachment.add_child(lid)
				lid.position = rest.affine_inverse()*mesh_to_skeleton*(bounds.get_center()+Vector3(0,0,-bounds.size.z*.48))
				lid.scale.z = .13
				lid.hide()
				_lids.append(lid)
			return
