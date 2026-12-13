extends "res://tests/run_tests.gd"
## Exercise restored scenes at their original paths, through the real campus loader.
## Only for an imported editor checkout. The temporary pack contains reconstructed
## scenes, not a proposal for loading all tiers into memory in a shipped build.

const RangeCodec := preload("res://tools/benchmarks/native_scene_range.gd")
const RSCC := preload("res://addons/package_optimizer/rscc.gd")
var _native := {}
var _proofs := {}
var _directory := "user://native-range-%d-%d/" % [OS.get_process_id(), Time.get_ticks_usec()]
var _shared := 0


func _queue(pack: PCKPacker, scene_id: String) -> bool:
	var inputs := []
	var paths := PackedStringArray()
	for tier: int in CampusData.MODEL_TIERS:
		var source := CampusData.scene_path(scene_id, tier)
		var cfg := ConfigFile.new()
		if cfg.load(source + ".import") != OK: return false
		var path := String(cfg.get_value("remap", "path", ""))
		if not path.begins_with("res://.godot/imported/") or _native.has(path): return false
		var input := FileAccess.get_file_as_bytes(path)
		var compact := RSCC.compact(input)
		if compact.has("error"): return false
		paths.append(path)
		inputs.append(compact.data)
		_native[path] = {"source": source, "tier": tier, "id": scene_id, "sha256": FileAccess.get_sha256(path)}

	var pair := RangeCodec.split(inputs[1], inputs[2])
	if not pair.is_empty(): _shared += 1
	for tier: int in CampusData.MODEL_TIERS:
		var bytes: PackedByteArray = inputs[tier]
		if not pair.is_empty() and tier in [1, 2]:
			var unique: PackedByteArray = pair.first if tier == 1 else pair.second
			bytes = RangeCodec.restore(pair.common, unique)
			if bytes.is_empty() or RSCC.unpack(bytes).get("data") != RSCC.unpack(inputs[tier]).data:
				return false
		var disk := _directory + "%s-q%d.scn" % [scene_id, tier]
		var file := FileAccess.open(disk, FileAccess.WRITE)
		if file == null or not file.store_buffer(bytes): return false
		file.close()
		_proofs[paths[tier]] = FileAccess.get_sha256(disk)
		if pack.add_file(paths[tier], disk) != OK: return false
	return true


func _mount() -> bool:
	var pack := PCKPacker.new()
	var path := ProjectSettings.globalize_path(_directory + "restored.pck")
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK or pack.pck_start(path) != OK:
		return false
	for file in DirAccess.get_files_at(CampusData.SCENE_DIR):
		if not file.ends_with(".glb"): continue
		if not _queue(pack, file.get_basename()):
			printerr("Failed to reconstruct ", file)
			return false
	if _shared == 0 or _proofs.size() != _native.size() or pack.flush() != OK: return false
	if not ProjectSettings.load_resource_pack(path, true): return false
	var replaced := 0
	for key: String in _native:
		var row: Dictionary = _native[key]
		if ResourceLoader.has_cached(row.source) or ResourceLoader.has_cached(key):
			printerr("Scene cached before mount: ", key)
			return false
		if FileAccess.get_sha256(key) != _proofs[key]:
			printerr("Pack did not supply expected scene at ", key)
			return false
		replaced += int(_proofs[key] != row.sha256)
	print("NATIVE MOUNT: ", _native.size(), " verified scenes, ", _shared, " shared pairs, ", replaced, " different containers")
	return replaced > 0


func _cleanup() -> void:
	if not DirAccess.dir_exists_absolute(_directory): return
	for file in DirAccess.get_files_at(_directory):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_directory + file))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_directory))


func _run() -> void:
	var mounted := _mount()
	check(mounted, "Cold pack at original native import paths")
	if mounted:
		for key: String in _native:
			var row: Dictionary = _native[key]
			var scene := CampusData.load_scene(row.id, row.tier)
			var instance := scene.instantiate() as Node3D if scene != null else null
			check(instance != null and scene.resource_path == row.source, "Native tier loaded without fallback: " + row.source)
			if instance != null: instance.free()
		var campus := preload("res://tests/suites/campus.gd").new(self)
		await campus.test_action_targets()
		await campus.test_public_landings()
		var geometry := preload("res://tests/suites/geometry.gd").new(self)
		await geometry.test_upper_orange_walk()
		await geometry.test_resident_doorways()
		await geometry.test_stair_entrances()
		var continuous := preload("res://tests/suites/continuous_campus.gd").new(self)
		await continuous.test_collision()
		var streaming := preload("res://tests/suites/campus_streaming.gd").new(self)
		for tier: int in CampusData.MODEL_TIERS:
			await streaming.test_residency(tier)
	_cleanup()
	_finish()
