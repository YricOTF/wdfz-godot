@tool
extends RefCounted
## Translate the source exporter's material buckets into named finishes during
## import. The compact instance table was recovered from the original model pack.
const INSTANCES := preload("res://assets/campus/layout/instance_finishes.json")
const FAMILY := {
	"55e2aa62":"plaster","17dd5006":"plaster","98044819":"plaster",
	"de5d7d70":"tile","5a6553f9":"tile","4a1f5f2c":"tile",
	"9658dced":"terrazzo","83b78c95":"terrazzo","149b608d":"terrazzo",
	"2dbab66f":"ceiling","969b7a3c":"ceiling","f3a6247d":"ceiling",
	"ef20f52f":"wood","634af403":"wood","67d3e986":"wood",
	"1b02c681":"metal","5cda5507":"metal","efacbb1c":"metal",
	"7c4a10c5":"plastic","ff8c8d12":"plastic","ade3e8fb":"plastic",
	"7997c36c":"fabric","0857457f":"fabric","fd986f5c":"fabric",
	"a7cd8310":"brick","f46d9424":"brick","1b70534c":"brick",
	"7ad300d7":"concrete","1a178443":"concrete","983a6335":"concrete",
	"550a5073":"stone","6319ed00":"stone","5e9a9828":"stone",
	"deddd769":"board","338652dd":"board","390e84bd":"board",
	"f8e540ac":"grass","f873c786":"grass","5e950197":"grass",
	"715ce0a0":"leaf","1ce865f4":"leaf","a0bae58c":"leaf",
	"e0dce355":"bark","53b8c11a":"bark","303872bf":"bark",
	"07cdb06f":"paper","e1228151":"paper","dce5525b":"paper",
}
const METRES := {"plaster":2.4,"tile":1.2,"terrazzo":2.0,"ceiling":1.2,"wood":1.0,
	"metal":.8,"plastic":1.0,"fabric":.6,"brick":2.4,"concrete":3.0,"stone":2.0,
	"paper":.5,"board":2.0,"grass":3.0,"leaf":1.6,"bark":.8}
const LIVE := {"wdfz_live:emit":"L01","wdfz_live:emitDying":"L02",
	"wdfz_live:lampHead":"L03","wdfz_live:winLit":"L05"}
const SLOT := &"campus_reference"
const PERIOD := &"campus_uv_metres"
const PREPARED := &"campus_reference_slots"
const SLOT_VERSION := 2
static var _faces: Dictionary = {}
static var _faces_lock := Mutex.new()


## A subset of source assets was flattened into a single material bucket. The
## three edge lengths survive rotation, translation and importer vertex welding.
## Only millimetre profiles unique to a single finish in *every* source LOD enter
## this table. Generic box faces and ambiguous triangles follow the room rules.
static func _profiles() -> Dictionary:
	_faces_lock.lock()
	if _faces.is_empty():
		for family_name: String in INSTANCES.data.faces:
			var profiles := {}
			var groups: Dictionary = INSTANCES.data.faces[family_name]
			for code: String in groups:
				for signature: int in groups[code]: profiles[signature] = code
			_faces[family_name] = profiles
	_faces_lock.unlock()
	return _faces


static func family(material: BaseMaterial3D) -> String:
	if material.albedo_texture == null: return ""
	return FAMILY.get(material.albedo_texture.resource_path.get_file().left(8), "")


static func prepare(scene: Node3D, source_path: String) -> void:
	var previous := int(scene.get_meta(PREPARED, 0))
	if previous == SLOT_VERSION: return
	if previous == 1:
		_remove_cached_floor_shadows(scene)
		scene.set_meta(PREPARED, SLOT_VERSION)
		return
	var id := source_path.get_file().get_basename()
	if source_path.ends_with(".source"): id = id.get_basename()
	if id == "": return
	var directory := source_path.get_base_dir().get_base_dir().get_file()
	var tier := directory.trim_prefix("campus_q") if directory.begins_with("campus_q") else "2"
	var bank: int = INSTANCES.data.scenes.get(tier + "/" + id, -1)
	var prototypes: Dictionary = INSTANCES.data.slots[bank] if bank >= 0 else {}
	var room := {}
	var layout_path := "res://assets/campus/layout/" + id + ".json"
	if FileAccess.file_exists(layout_path):
		room = JSON.parse_string(FileAccess.get_file_as_string(layout_path))
	if id.begins_with("teach") and room.get("rows",0) >= 5:
		var row: String = room.grid[int(room.rows)-5]
		for col in range(int(room.cols)-2,0,-1):
			if row[col] == "#" and row[col-1] == ".":
				room["dispenser_center"] = Vector2(col-float(room.cols)*.5-.19,float(room.rows)*.5-4.5)
				break
	var washroom := {}
	for row in room.get("rows", 0):
		for col in room.cols:
			if String(room.grid[row])[col] not in ["B", "G"]: continue
			for y in range(row-3, row+4):
				for x in range(col-3, col+4): washroom[Vector2i(x,y)] = true
	for node: MeshInstance3D in scene.find_children("*","MeshInstance3D",true,false):
		var mesh := node.mesh as ArrayMesh
		if mesh == null or mesh.get_surface_count() != 1: continue
		var old := mesh.surface_get_material(0) as BaseMaterial3D
		if old == null or old.has_meta(SLOT) or old.resource_name.begins_with("WDFZ_"): continue
		var kind := family(old)
		if kind == "" and old.albedo_texture == null and not old.resource_name.begins_with("wdfz_live:"):
			if old.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED: kind = "bare"
			elif absf(old.albedo_color.a-.42)<.006: kind = "glass"
		var code: String = prototypes.get(String(node.name), "")
		if old.resource_name.begins_with("wdfz_live:"): continue
		if not code.is_empty():
			mesh.surface_set_material(0, _mark(old, code, kind))
			continue
		# Artwork, cutout foliage and original sign faces retain their authored alpha and UVs.
		if kind == "" or (kind != "glass" and old.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED): continue
		var repeated: bool = node.get_meta("extras", {}).has("wdfz_instances")
		if repeated:
			code = _uniform(kind, id)
			if code != "": mesh.surface_set_material(0, _mark(old, code, kind))
			continue
		_assign_static(node, old, kind, id, room, washroom)
	scene.set_meta(PREPARED, SLOT_VERSION)


## Some shipped scenes already contain the finish assignments from the editor.
## Run the same geometry cleanup on their remaining untextured floor batches.
static func _remove_cached_floor_shadows(scene: Node3D) -> void:
	for node: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh := node.mesh as ArrayMesh
		if mesh == null or mesh.get_surface_count() != 1: continue
		var bounds := mesh.get_aabb()
		if bounds.position.y > .00455 or bounds.end.y < .00345: continue
		var mat := mesh.surface_get_material(0) as BaseMaterial3D
		if mat == null or mat.albedo_texture != null or mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED: continue
		if node.get_meta("extras", {}).has("wdfz_instances"): continue
		_assign_static(node, mat, "bare", "", {}, {})


static func _mark(raw: BaseMaterial3D, code: String, kind: String) -> BaseMaterial3D:
	# Keep the original albedo until furniture replacement and garage refitting are done.
	var tagged := raw.duplicate() as BaseMaterial3D
	var solid_leaves := kind == "leaf" and code in ["E03","E04","E05","E09"]
	tagged.set_meta(SLOT, code+"_blade" if solid_leaves else code)
	tagged.set_meta(PERIOD, float(METRES.get(kind, 1.0)))
	return tagged


static func _uniform(kind: String, id: String) -> String:
	match kind:
		"brick": return "O07" if id == "portal_tunnel" else "A01"
		"ceiling": return "B08"
		"bark": return "E02"
		"grass": return "E01"
		"leaf": return "E03"
		"board": return "J05" if id in ["admin5","lab3"] else "J04"
	return ""


static func _assign_static(node: MeshInstance3D, old: BaseMaterial3D, kind: String, id: String, room: Dictionary, washroom: Dictionary) -> void:
	var mesh := node.mesh as ArrayMesh
	var common := _uniform(kind, id)
	# Fire-rated laboratory leaves have the same glazed vision panel and
	# hinges as classroom doors, but the folded steel skin is powder-coated.
	if id.begins_with("lab") and String(node.name).begins_with("door_"):
		if kind == "wood": common = "C07"
		# Chemical storage doors use obscure glazing in the existing vision lite.
		if kind == "glass" and id in ["lab2","lab4"]: common = "C02"
	if common != "":
		mesh.surface_set_material(0, _mark(old, common, kind))
		return
	if mesh.surface_get_primitive_type(0) != Mesh.PRIMITIVE_TRIANGLES: return
	var arrays := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var by_finish := {}
	var profiles: Dictionary = _profiles().get(kind, {})
	var count := indices.size() if not indices.is_empty() else points.size()
	var source_label := String(node.name)
	var colored: bool = arrays[Mesh.ARRAY_COLOR] != null
	var has_legacy_shadows := kind == "bare" and colored
	for t in range(0, count, 3):
		var a := indices[t] if not indices.is_empty() else t
		var b := indices[t+1] if not indices.is_empty() else t+1
		var c := indices[t+2] if not indices.is_empty() else t+2
		var lo := points[a].min(points[b]).min(points[c])
		var hi := points[a].max(points[b]).max(points[c])
		var color: Color = arrays[Mesh.ARRAY_COLOR][a] if colored else old.albedo_color
		if has_legacy_shadows and _legacy_floor_shadow(lo.y, hi.y, color): continue
		var slot := ""
		if not profiles.is_empty():
			var ab := roundi(points[a].distance_to(points[b])*250)
			var bc := roundi(points[b].distance_to(points[c])*250)
			var ca := roundi(points[c].distance_to(points[a])*250)
			var small := mini(ab,mini(bc,ca))
			var large := maxi(ab,maxi(bc,ca))
			if small > 0 and large < 4096:
				var middle := ab+bc+ca-small-large
				slot = profiles.get((small<<24)|(middle<<12)|large, "")
		if slot == "" or not _belongs_to_room(slot,id): slot = _face(kind,id,source_label,lo,hi,color,room,washroom)
		if not by_finish.has(slot): by_finish[slot] = PackedInt32Array()
		by_finish[slot].append(a)
		by_finish[slot].append(b)
		by_finish[slot].append(c)
	if by_finish.is_empty():
		node.free()
		return
	if by_finish.size() == 1 and by_finish.values()[0].size() == count:
		var only: String = by_finish.keys()[0]
		if only != "": mesh.surface_set_material(0, _mark(old, only, kind))
		return
	# A merged bucket can contain both lino and wall tiles, metal and enamel, etc.
	# Compact once in the editor, so runtime clipping and spatial batching retain the slots.
	var split := ImporterMesh.new()
	for code: String in by_finish:
		split.add_surface(Mesh.PRIMITIVE_TRIANGLES, CampusShell._compact(arrays,by_finish[code]),
			[],{},old if code == "" else _mark(old,code,kind))
	if Engine.is_editor_hint() and id != "garage1" and count >= 768: split.generate_lods(60,25,[])
	node.mesh = split.get_mesh()


## GeoBuilder.aoPatch exported two opaque rectangles over the real floor.
## Match its two heights and four vertex colours to leave other floor art intact.
static func _legacy_floor_shadow(bottom: float, top: float, color: Color) -> bool:
	if absf(top - bottom) > .00005: return false
	if absf(bottom - .0035) < .00005:
		return color.is_equal_approx(Color("#55524c")) or color.is_equal_approx(Color("#5c5952"))
	if absf(bottom - .0045) < .00005:
		return color.is_equal_approx(Color("#403e3a")) or color.is_equal_approx(Color("#4a4844"))
	return false


## Repeated right triangles (such as the side of a procedural metal box) can
## also occur outside the source asset library. Reject matches to a different
## use of the building before touching flattened, anonymously coloured faces.
static func _belongs_to_room(code: String, id: String) -> bool:
	match code:
		"F06","F09": return id.begins_with("lab")
		"G01","G02": return id.begins_with("dorm")
		"G06","G07": return id.begins_with("canteen")
		"Q02","D09","N08": return id in ["out","garage1"]
		"Q05": return id!="out" and not id.begins_with("lift")
		"F03","F05","F08": return id!="out" and not id.begins_with("lift")
	return true


static func _face(kind: String, id: String, label: String, lo: Vector3, hi: Vector3, color: Color, room: Dictionary, washroom: Dictionary) -> String:
	var mid := (lo+hi)*.5
	var flat := hi.y-lo.y < .003
	var at_floor := flat and absf(mid.y) < .045
	var outdoors := id == "out"
	var shaft := id.begins_with("stair_")
	var lift := id.begins_with("lift_")
	var door := label.begins_with("door_")
	var tile := Vector2i(floori(mid.x+float(room.get("cols",0))*.5),floori(mid.z+float(room.get("rows",0))*.5))
	match kind:
		"plaster":
			if outdoors: return "A05"
			if shaft: return "A08"
			if lo.y >= .112 and hi.y <= .609: return "A06"
			return "A04"
		"tile":
			if not flat and lo.y > -.015 and hi.y < 1.61: return "Q03"
			if at_floor and washroom.has(tile): return "B03"
			if id == "lab3" and tile.x > 34 and tile.y < 15: return "B07"
			if at_floor and id.begins_with("admin"): return "B06"
			return "B02"
		"terrazzo":
			if lift: return "N07"
			return "B01" if shaft else "B02"
		"concrete":
			if id == "portal_tunnel": return "O07" if at_floor or color.r > color.g else "O09"
			if id == "garage1": return "D04" if at_floor else "A08"
			if id == "teach6" and at_floor: return "C09"
			if outdoors:
				var ground_y := mid.y - CampusGeometry.outdoor_height(room, Vector2(mid.x, mid.z))
				if ground_y > .001 and ground_y < .016 and flat:
					if mid.x>=118.0 and mid.x<=126.0 and mid.z>9.9 and mid.z<136.1: return "D03"
					return "D01"
				return "A08"
			return "A08" if not at_floor else "B09"
		"stone":
			if outdoors: return "D02" if mid.y < .44 else "A03"
			if id.begins_with("lab") and mid.y>.83 and mid.y<1.03: return "F06"
			return "B01" if shaft else "B04"
		"wood":
			if door: return "C06"
			if shaft: return "Q01"
			if at_floor: return "B06"
			if id.begins_with("teach") and mid.y>.6 and mid.y < 1.12:
				if tile.x>=0 and tile.y>=0 and tile.y<int(room.get("rows",0)) and tile.x<int(room.get("cols",0)):
					if String(room.grid[tile.y])[tile.x] == "P": return "F02"
			if id.begins_with("admin") and not flat and hi.y > 1.0: return "F03"
		"metal":
			if lift or label.contains("lift_leaf"): return "N06"
			if shaft: return "Q01"
			if door: return "C05"
			if color.r>.17 and color.g < color.r*.43 and color.b < color.r*.43 and not outdoors: return "Q06"
		"paper":
			# The office meeting easel has a separate enamel face; its timetable
			# rulings, clips and handwritten attachments remain on top.
			var along := maxf(hi.x-lo.x,hi.z-lo.z)
			if id.begins_with("admin") and absf(along-1.10)<.009 and absf(hi.y-lo.y-.83)<.009 and absf(mid.y-1.31)<.012: return "J05"
		"glass":
			if door: return "C03"
			if room.has("dispenser_center") and mid.y>.87 and mid.y<1.63:
				if Vector2(mid.x,mid.z).distance_squared_to(room.dispenser_center)<.0484: return "Q05"
			if outdoors: return "C04"
			if id.begins_with("lab") and mid.y>.90 and mid.y<1.32: return "F09"
			if washroom.has(tile): return "C02"
			return "C01"
		"bare":
			if outdoors and flat and mid.x>=54.9 and mid.x<=104.1 and mid.z>=42.9 and mid.z<=115.1:
				if absf(mid.y-.025)<.0015 and color.r>color.g*1.4: return "D05"
				if absf(mid.y-.028)<.0015 and color.get_luminance()>.47: return "D08"
			if outdoors and mid.y<.107 and mid.y>.08 and flat and mid.x>130 and mid.x<193 and mid.z>=75 and mid.z<=90: return "D07" if color.get_luminance()<.43 else "D08"
		"plastic":
			if lo.y>=-.005 and hi.y<=.122 and maxf(hi.x-lo.x,hi.z-lo.z)>.98: return "B04"
			if lift and mid.y>2.4 and color.get_luminance()<.07: return "Q07"
		"fabric":
			if outdoors and absf(mid.x-80.32)<1.1 and absf(mid.z-108.5)<.3: return "J09"
			if id.begins_with("dorm") or id.begins_with("admin"):
				if lo.y>.99 and hi.y<=2.5 and absf(absf(mid.z)-float(room.get("rows",0))*.5+1.)<.4: return "G09"
	return ""
