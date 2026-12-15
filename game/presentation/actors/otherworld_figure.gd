class_name OtherworldFigure
extends Node3D
## The campus actors face -Z. Their feet and routes belong to the simulation;
## their necks, expressions and uniforms belong to this presentation.
const DIRECTORY := "figure/%s"
const GarageFaceCycle := preload("res://game/presentation/actors/garage_face_cycle.gd")
const GRIN_SHADER := preload("res://game/presentation/world/campus/garage_grin.gdshader")
const APPARITION_SCALE := {"patroller":1.12, "roam":1.15}
static var _models: Dictionary = {}
static var _pupil_faces: Dictionary[String, Mesh] = {}
var face: MeshInstance3D
var animation: AnimationPlayer
var _face_cycle: GarageFaceCycle
var _patrol_time := 0.0


static func make(kind: String, packed: PackedScene = null, variant: int = 0, apparent: bool = true) -> OtherworldFigure:
	var path := DIRECTORY % kind
	var resolved := CampusData.actor_key(path)
	var actor := OtherworldFigure.new()
	var scene := _models.get(resolved) as PackedScene
	if scene == null:
		if packed != null and packed.resource_path == resolved: scene = packed
		else: scene = CampusData.actor_scene(path)
		if scene != null: _models[resolved] = scene
	var model := scene.instantiate() as Node3D if scene != null else null
	if model == null:
		actor.face = MeshInstance3D.new()
		actor.add_child(actor.face)
		return actor
	model.scale = Vector3.ONE * (float(APPARITION_SCALE.get(kind, 1.0)) if apparent else 1.0)
	actor.add_child(model)
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		finish(mesh)
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	actor.face = model.find_child("Visage", true, false) as MeshInstance3D
	if actor.face == null:
		actor.face = MeshInstance3D.new()
		model.add_child(actor.face)
	elif kind in ["person", "sit"] and variant % 2 == 1:
		# Both classroom appearances share geometry and materials across an entire seating row.
		var key := CampusData.actor_key(path)
		var pupil_face := _pupil_faces.get(key) as Mesh
		if pupil_face == null:
			pupil_face = actor.face.mesh.duplicate() as Mesh
			_pupil_faces[key] = pupil_face
			for index in pupil_face.get_surface_count():
				var base := pupil_face.surface_get_material(index) as StandardMaterial3D
				if base != null and base.resource_name.contains("cornea"):
					var cloudy := base.duplicate() as StandardMaterial3D
					cloudy.albedo_color = Color("98a29a")
					pupil_face.surface_set_material(index, cloudy)
		actor.face.mesh = pupil_face
	actor.animation = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if actor.animation != null:
		var rig := model.find_child("Skeleton3D", true, false) as Skeleton3D
		if rig == null:
			actor.animation = null
			return actor
		var mount := BoneAttachment3D.new()
		rig.add_child(mount)
		mount.bone_name = "Head"
		actor.face.owner = null
		actor.face.reparent(mount, false)
		actor.face.transform = Transform3D.IDENTITY
		FigureGait.attach(actor)
	return actor


static func finish(part: MeshInstance3D) -> void:
	if part.mesh == null: return
	for index in part.mesh.get_surface_count():
		var mat := part.mesh.surface_get_material(index) as BaseMaterial3D
		if mat != null and part.mesh.surface_get_format(index) & Mesh.ARRAY_FORMAT_COLOR:
			mat.vertex_color_use_as_albedo = true


static func garage_shadow() -> OtherworldFigure:
	var actor := make("roam")
	actor.name = "GarageShadow"
	var enamel := actor.face.get_node_or_null("LuminousGrin/Enamel") as MeshInstance3D
	if enamel != null:
		var glow := ShaderMaterial.new()
		glow.shader = GRIN_SHADER
		RenderMaterials.set_override(enamel, glow)
	actor.face.rotation = Vector3(-.28, .20, -.24)
	return actor


func advance_garage_face(dt: float, hard: bool, san: float, reduced: bool) -> void:
	if _face_cycle == null: _face_cycle = GarageFaceCycle.new(face)
	_face_cycle.advance(dt, hard, san, reduced)


func set_limb(bone: String, degrees: Vector3) -> void:
	var rig := find_child("Skeleton3D", true, false) as Skeleton3D
	if rig == null: return
	var index := rig.find_bone(bone)
	if index >= 0: rig.set_bone_pose_rotation(index, Quaternion.from_euler(degrees * PI / 180.0))


func _global_bone_basis(rig: Skeleton3D, index: int, orientation: Basis) -> void:
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(index)).basis.orthonormalized()
	rig.set_bone_pose_rotation(index, (parent.inverse() * orientation).get_rotation_quaternion())


func _reach(side: String, target: Vector3, elbow_hint: Vector3, palm: Basis) -> void:
	var rig := find_child("Skeleton3D", true, false) as Skeleton3D
	if rig == null: return
	var arm := rig.find_bone("Arm" + side)
	var elbow := rig.find_bone("Elbow" + side)
	var hand := rig.find_bone("Hand" + side)
	var a := rig.get_bone_global_pose(arm).origin
	var b := rig.get_bone_global_pose(elbow).origin
	var c := rig.get_bone_global_pose(hand).origin
	var u := (target-a).normalized()
	var upper := a.distance_to(b)
	var lower := b.distance_to(c)
	var reach := clampf(a.distance_to(target), absf(upper-lower)+.001, upper+lower-.001)
	var along := (upper*upper-lower*lower+reach*reach)/(2.*reach)
	var outward := (elbow_hint-a).slide(u).normalized()
	var aim := a + u*along + outward*sqrt(maxf(0., upper*upper-along*along))
	var joint := rig.get_bone_global_pose(arm)
	_global_bone_basis(rig, arm, Basis(Quaternion((b-a).normalized(),(aim-a).normalized()))*joint.basis.orthonormalized())
	joint = rig.get_bone_global_pose(elbow)
	var end := rig.get_bone_global_pose(hand).origin
	_global_bone_basis(rig, elbow, Basis(Quaternion((end-joint.origin).normalized(),(target-joint.origin).normalized()))*joint.basis.orthonormalized())
	_global_bone_basis(rig, hand, palm)


func at_wall() -> void:
	# He braces on the exterior masonry footing; knees, wrists and neck keep their natural lengths.
	var model := get_child(0) as Node3D
	model.position.y = .12
	if not has_node("WallFooting"):
		var footing := MeshInstance3D.new()
		footing.name = "WallFooting"
		var stone := BoxMesh.new()
		stone.size = Vector3(.58,.12,.31)
		footing.mesh = stone
		footing.position = Vector3(0,.06,0)
		var masonry := StandardMaterial3D.new()
		masonry.albedo_color = Color("535650")
		masonry.roughness = .94
		footing.material_override = masonry
		add_child(footing)
	set_limb("Spine", Vector3(-11, -3, 0))
	set_limb("ThighL", Vector3(23, 0, -5))
	set_limb("KneeL", Vector3(-33, 0, 0))
	set_limb("ThighR", Vector3(13, 0, 4))
	set_limb("KneeR", Vector3(-19, 0, 0))
	for side: String in ["L", "R"]:
		var sign_x := 1.0 if side == "L" else -1.0
		# The boundary has a 1.50 m plinth and a 12 cm cap; the fingertips curl over that ledge.
		_reach(side, Vector3(sign_x*.153,1.542,-.310),Vector3(sign_x*.37,1.25,-.02),Basis(Vector3.RIGHT,1.29)*Basis(Vector3.UP,sign_x*.36))
		set_limb("Fingers" + side, Vector3(-23, 0, 0))
	face.rotation = Vector3(.04, -.10, -.14)


func raise_palm(amount: float) -> void:
	set_limb("ArmR", Vector3.ZERO)
	set_limb("ElbowR", Vector3.ZERO)
	set_limb("HandR", Vector3.ZERO)
	if amount < .005: return
	var reach := Vector3(-.138,1.367,-.246)
	var rig := find_child("Skeleton3D", true, false) as Skeleton3D
	if rig == null: return
	var wrist := rig.get_bone_global_pose(rig.find_bone("HandR"))
	var press := Basis(Vector3.UP,-PI*.5)*Basis(Vector3.FORWARD,PI-.14)
	_reach("R",wrist.origin.lerp(reach,amount),Vector3(-.34,1.15,-.02),wrist.basis.orthonormalized().slerp(press,amount))


func turn_face(yaw: float, pitch: float, cant: float, dt: float) -> void:
	var target := Vector3(pitch, clampf(yaw, -1.42, 1.42), cant)
	face.rotation = face.rotation.move_toward(target, 3.8 * dt)


func patrol_pose(dt: float, distance: float, behavior: String) -> void:
	FigureGait.step(self, distance, dt)
	_patrol_time += dt
	var scan := sin(_patrol_time * .68)
	match behavior:
		"chase": turn_face(0, -.29, -.09, dt)
		"search", "investigate": turn_face(clampf(scan * 1.55, -1.1, 1.1), -.13, scan * .16, dt)
		_: turn_face(scan * .19, -.09, -.03, dt)


func exercise_pose(elapsed: float, index: int, to_player: Vector2) -> void:
	# One pupil completes the count late. The held pose exposes a separately turning head.
	var t := fposmod(elapsed - (.23 if index == 4 else 0.0), 3.4)
	if animation == null or not animation.has_animation("drill"): return
	if animation.current_animation != "drill": animation.play("drill", 0)
	animation.seek(t, true)
	var hold := smoothstep(1.48,1.84,t) * (1.0-smoothstep(2.61,3.1,t))
	face.rotation = Vector3(-.13*hold,clampf(atan2(-to_player.x,-to_player.y),-1.42,1.42)*hold,.13*hold)
