extends Node3D
## The saloon interior is built in metres around the driver's eye. The door,
## pillars and glass share their edges so the window openings stay continuous.

const MIRROR_ORIGIN := Vector3(-.652, -.142, -.732)
const MIRROR_YAW := .53
const GLASS := preload("res://game/presentation/world/campus/car_chase_windscreen.gdshader")

var _leather: StandardMaterial3D
var _lower: StandardMaterial3D
var _headliner: StandardMaterial3D
var _rubber: StandardMaterial3D
var _satin: StandardMaterial3D
var _bodywork: StandardMaterial3D


func build(reflection: Material) -> void:
	_leather = _finish("N02", "#87908c", .38)
	_lower = _finish("N03", "#616b6c", .28)
	_headliner = _finish("N02", "#626565", .25)
	_rubber = _solid("#1d2424", .89)
	_satin = _solid("#767d79", .42, .28)
	_bodywork = _solid("#353c3d", .37, .38)
	_bodywork.clearcoat_enabled = true
	_bodywork.clearcoat = .55
	_dashboard()
	_left_door()
	_glazing()
	_left_mirror(reflection)


func _dashboard() -> void:
	var fascia: Array = []
	# The dash tapers against the doors. The console comes forward on the
	# passenger side and the existing analog instrument faces sit in the binnacle.
	for row: Vector3 in [Vector3(-.49, -.255, -.70), Vector3(-.43, -.217, -.595),
		Vector3(-.32, -.213, -.569), Vector3(-.20, -.208, -.595), Vector3(-.16, -.177, -.640),
		Vector3(.16, -.177, -.640), Vector3(.21, -.195, -.585), Vector3(.31, -.190, -.525),
		Vector3(.49, -.205, -.53), Vector3(.67, -.22, -.596), Vector3(.90, -.239, -.683),
		Vector3(.985, -.266, -.74)]:
		var x := row.x
		var y := row.y
		var nose := row.z
		fascia.append([Vector3(x, -.86, nose + .12), Vector3(x, y - .19, nose + .018),
			Vector3(x, y - .069, nose + .023), Vector3(x, y - .015, nose),
			Vector3(x, y + .018, nose - .052), Vector3(x, -.221, -.77),
			Vector3(x, -.242, -.91)])
	_panel("DashboardShell", fascia, _leather)
	var brow: Array = []
	for i in 13:
		var x := lerpf(-.165, .176, float(i) / 12.0)
		var h := -.118 - .059 * pow(absf((x - .0055) / .1705), 2.8)
		brow.append([Vector3(x, h - .016, -.620), Vector3(x, h - .002, -.604),
			Vector3(x, h + .004, -.623), Vector3(x, h - .009, -.707),
			Vector3(x, -.211, -.792)])
	_panel("InstrumentBinnacle", brow, _leather)
	_vent(Vector3(-.313, -.251, -.552), .116, .044)
	_vent(Vector3(.306, -.232, -.509), .146, .035)
	_vent(Vector3(.474, -.237, -.517), .136, .035)
	_vent(Vector3(.807, -.264, -.639), .122, .043)
	_box("StereoBezel", Vector3(.377, -.303, -.509), Vector3(.264, .086, .028), _rubber)
	_box("RadioDisplay", Vector3(.362, -.291, -.492), Vector3(.167, .021, .004), _solid("#354744", .47))
	for x: float in [.274, .476]:
		var knob := _box("RadioDial", Vector3(x, -.319, -.479), Vector3(.022, .022, .012), _satin)
		knob.rotation.z = .785
	_box("HazardSwitch", Vector3(.393, -.244, -.489), Vector3(.024, .016, .009), _solid("#6b3834", .48))
	_box("GloveBoxSeam", Vector3(.681, -.326, -.588), Vector3(.27, .005, .007), _rubber).rotation.y = .44


func _vent(at: Vector3, width: float, height: float) -> void:
	_box("VentSurround", at, Vector3(width + .011, height + .009, .013), _lower)
	_box("VentRecess", at + Vector3(0, 0, .008), Vector3(width, height, .007), _rubber)
	for i in 4:
		var y := (float(i) - 1.5) * height * .222
		_box("VentLouvre", at + Vector3(0, y, .014), Vector3(width - .008, .0025, .004), _satin)
	_box("VentThumbwheel", at + Vector3(.009, -.004, .018), Vector3(.010, .020, .006), _lower)


func _left_door() -> void:
	var shell: Array = []
	var cap: Array = []
	var accent: Array = []
	var armrest: Array = []
	for row: Vector3 in [Vector3(.34, -.543, -.196), Vector3(-.11, -.531, -.208),
		Vector3(-.37, -.515, -.219), Vector3(-.59, -.503, -.223), Vector3(-.70, -.496, -.227),
		Vector3(-.80, -.491, -.239)]:
		var x := row.y
		var y := row.z
		var z := row.x
		shell.append([Vector3(x - .021, y, z), Vector3(x + .018, y - .023, z),
			Vector3(x + .044, y - .097, z), Vector3(x + .088, y - .166, z),
			Vector3(x + .044, y - .258, z), Vector3(x + .023, -.91, z)])
		cap.append([Vector3(x - .035, y -.018, z), Vector3(x - .023, y + .006, z),
			Vector3(x + .004, y + .003, z), Vector3(x + .029, y - .023, z)])
		accent.append([Vector3(x + .030, y - .051, z), Vector3(x + .038, y - .061, z),
			Vector3(x + .042, y - .072, z)])
		armrest.append([Vector3(x + .045, y - .109, z), Vector3(x + .082, y - .098, z),
			Vector3(x + .108, y - .106, z), Vector3(x + .113, y - .133, z),
			Vector3(x + .076, y - .146, z)])
	_panel("DriverDoorCard", shell, _lower)
	_panel("DriverWindowSill", cap, _leather)
	_panel("DoorInlay", accent, _satin)
	_panel("PaddedArmrest", armrest, _leather)
	_box("DoorReleaseRecess", Vector3(-.467, -.295, -.591), Vector3(.017, .033, .093), _rubber)
	_box("DoorReleaseLever", Vector3(-.454, -.290, -.591), Vector3(.012, .011, .065), _satin).rotation.x = -.16
	_box("WindowControlPanel", Vector3(-.405, -.327, -.548), Vector3(.062, .010, .101), _rubber)
	for z: float in [-.577, -.552, -.527]:
		_box("WindowRocker", Vector3(-.405, -.319, z), Vector3(.032, .008, .014), _lower)
	_box("WindowLockLamp", Vector3(-.397, -.315, -.575), Vector3(.010, .002, .005), _solid("#755c35", .50))

	# The passenger door closes the opposite end of the dash at wide aspect ratios.
	_panel("PassengerDoorCard", [
		[Vector3(.996, -.217, -.827), Vector3(.941, -.292, -.798), Vector3(.904, -.416, -.79), Vector3(.958, -.92, -.78)],
		[Vector3(1.065, -.215, -.48), Vector3(1.018, -.283, -.47), Vector3(.974, -.411, -.46), Vector3(1.019, -.92, -.45)],
		[Vector3(1.08, -.202, .30), Vector3(1.031, -.279, .27), Vector3(.997, -.405, .27), Vector3(1.046, -.92, .27)]
	], _lower)


func _glazing() -> void:
	var pillars := [
		[Vector3(-.503, -.234, -.798), Vector3(-.483, -.089, -.719), Vector3(-.461, .078, -.615), Vector3(-.445, .225, -.528), Vector3(-.443, .327, -.455)],
		[Vector3(.982, -.235, -.838), Vector3(.951, -.089, -.759), Vector3(.927, .078, -.650), Vector3(.897, .224, -.554), Vector3(.879, .327, -.487)]
	]
	for i in pillars.size():
		var side := -1.0 if i == 0 else 1.0
		var trim: Array = []
		for anchor: Vector3 in pillars[i]:
			trim.append([anchor + Vector3(side * .023, 0, .02),
				anchor + Vector3(side * .023, .007, .031), anchor + Vector3(-side * .015, .005, .027),
				anchor + Vector3(-side * .039, 0, .007), anchor + Vector3(-side * .040, -.006, -.012)])
		_panel("DriverAPillar" if i == 0 else "PassengerAPillar", trim, _headliner)

	var roof: Array = []
	var cowl: Array = []
	var glass: Array = []
	for i in 9:
		var u := float(i) / 8.0
		var arch := sin(u * PI)
		var lower: Vector3 = (pillars[0][0] as Vector3).lerp(pillars[1][0], u)
		var upper: Vector3 = (pillars[0][4] as Vector3).lerp(pillars[1][4], u)
		lower.z -= arch * .092
		upper.z -= arch * .067
		upper.y += arch * .024
		roof.append([upper + Vector3(0, -.014, -.006), upper + Vector3(0, -.006, .025),
			upper + Vector3(0, .062, .094), upper + Vector3(0, .09, .60)])
		cowl.append([lower + Vector3(0, .005, -.041), lower + Vector3(0, .013, -.008),
			lower + Vector3(0, -.005, .032)])
		glass.append([lower, lower.lerp(upper, .32) + Vector3(0, 0, -.027 * arch),
			lower.lerp(upper, .67) + Vector3(0, 0, -.032 * arch), upper])
	_panel("WindscreenHeader", roof, _headliner)
	_panel("WindscreenSeal", cowl, _rubber)
	var tint := ShaderMaterial.new()
	tint.shader = GLASS
	_panel("LaminatedWindscreen", glass, tint)

	_panel("Bonnet", [
		[Vector3(-.555, -.39, -.94), Vector3(-.583, -.428, -1.51), Vector3(-.545, -.487, -2.20)],
		[Vector3(-.405, -.321, -.95), Vector3(-.426, -.344, -1.55), Vector3(-.451, -.437, -2.25)],
		[Vector3(.272, -.286, -.99), Vector3(.280, -.311, -1.58), Vector3(.28, -.41, -2.28)],
		[Vector3(.952, -.356, -.96), Vector3(1.013, -.389, -1.53), Vector3(.997, -.449, -2.25)],
		[Vector3(1.104, -.408, -.91), Vector3(1.163, -.445, -1.46), Vector3(1.111, -.495, -2.20)]
	], _bodywork)
	_box("RearViewMirrorMount", Vector3(.218, .302, -.616), Vector3(.022, .093, .05), _rubber).rotation.x = -.46
	_box("RearViewMirrorBack", Vector3(.214, .261, -.581), Vector3(.235, .046, .020), _solid("#303938", .38, .32)).rotation.y = -.12


func _left_mirror(reflection: Material) -> void:
	_panel("MirrorSailPanel", [
		[Vector3(-.518, -.224, -.535), Vector3(-.527, -.204, -.582), Vector3(-.531, -.206, -.61)],
		[Vector3(-.515, -.223, -.66), Vector3(-.525, -.199, -.688), Vector3(-.525, -.176, -.698)],
		[Vector3(-.502, -.235, -.784), Vector3(-.515, -.179, -.746), Vector3(-.517, -.148, -.724)]
	], _rubber)
	_box("DriverMirrorStalk", Vector3(-.571, -.190, -.745), Vector3(.133, .021, .055), _bodywork).rotation.z = -.15
	var pivot := Node3D.new()
	pivot.name = "DriverDoorMirror"
	pivot.position = MIRROR_ORIGIN
	pivot.rotation.y = MIRROR_YAW
	add_child(pivot)
	var housing: Array = []
	for i in 25:
		var a := TAU * float(i) / 24.0
		var x := cos(a)
		var y := sin(a)
		var edge := Vector2(signf(x) * pow(absf(x), .52) * .118, signf(y) * pow(absf(y), .65) * .054 - x * .010)
		housing.append([Vector3(edge.x * .56, edge.y * .60, -.085),
			Vector3(edge.x * .88, edge.y * .86, -.065), Vector3(edge.x, edge.y, -.017),
			Vector3(edge.x * .99, edge.y * .98, -.005), Vector3(edge.x * .86, edge.y * .78, .004)])
	_panel("MirrorHousing", housing, _bodywork, pivot)
	var glass := MeshInstance3D.new()
	glass.name = "LeftDoorMirror"
	var face := QuadMesh.new()
	face.size = Vector2(.225, .097)
	glass.mesh = face
	glass.material_override = reflection
	glass.position.z = .007
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.add_child(glass)


func _panel(id: String, rows: Array, material: Material, parent: Node3D = self) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var across := (rows[0] as Array).size()
	for i in rows.size() - 1:
		for j in across - 1:
			for cell: Vector2i in [Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i + 1, j + 1),
				Vector2i(i, j), Vector2i(i + 1, j + 1), Vector2i(i, j + 1)]:
				surface.set_uv(Vector2(float(cell.x) / (rows.size() - 1), float(cell.y) / (across - 1)))
				surface.add_vertex(rows[cell.x][cell.y])
	surface.index()
	surface.generate_normals()
	surface.generate_tangents()
	_mesh(parent, id, surface.commit(), material)


func _box(id: String, at: Vector3, size: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var part := _mesh(self, id, mesh, material)
	part.position = at
	return part


func _mesh(parent: Node3D, id: String, mesh: Mesh, material: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = id
	part.mesh = mesh
	part.material_override = material
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)
	return part


static func _finish(id: String, tint: String, energy: float) -> StandardMaterial3D:
	var material := ReferenceFinishes.material(id, CampusData.tier).duplicate() as StandardMaterial3D
	material.albedo_color = Color(tint)
	material.roughness = .76
	material.uv1_scale = Vector3(3.0, 2.6, 1.0)
	material.normal_scale = .34
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.emission_enabled = true
	material.emission_texture = material.albedo_texture
	material.emission = Color("#333a39")
	material.emission_energy_multiplier = energy
	return material


static func _solid(tint: String, roughness: float, metal := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(tint)
	material.roughness = roughness
	material.metallic = metal
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material
