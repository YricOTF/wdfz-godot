extends SceneTree
## Compare two clean Godot imports, one with WDFZ_KEEP_EMBEDDED_TEXTURES=1.
## The digest includes each resource's stored properties at every use site,
## independent of the number of byte-identical texture objects.

const DIRECTORIES := [
	"assets/campus/figures/otherworld", "assets/campus/figures/otherworld/approved",
	"assets/campus/hands/approved", "assets/characters", "assets/characters/approved",
]

var records := {}
var tex := {}
var slots := 0
var materials := {}
var meshes := {}


func _digest(value: Variant) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	if typeof(value) == TYPE_PACKED_BYTE_ARRAY: h.update(value)
	else: h.update(var_to_bytes(value))
	return h.finish().hex_encode()



func _flatten(value: Variant) -> Variant:
	if value is Resource:
		if value is PortableCompressedTexture2D:
			tex[value] = true
			slots += 1
		if value is BaseMaterial3D: materials[value] = true
		if value is Mesh: meshes[value] = true
		if records.has(value): return records[value]
		records[value] = "recursive"
		var props := [value.get_class()]
		for field in value.get_property_list():
			if (field.usage & PROPERTY_USAGE_STORAGE) == 0: continue
			props.append([String(field.name), _flatten(value.get(field.name))])
		records[value] = _digest(props)
		return records[value]
	if value is Dictionary:
		var arr := []
		for k in value: arr.append([_flatten(k), _flatten(value[k])])
		return arr
	if value is Array:
		var arr := []
		for item in value: arr.append(_flatten(item))
		return arr
	if value is PackedByteArray: return _digest(value)
	return value


func _initialize() -> void:
	PortableCompressedTexture2D.set_keep_all_compressed_buffers(true)
	var args := OS.get_cmdline_user_args()
	if args.size() not in [1, 2]:
		printerr("Expected -- output.json [baseline.json]")
		quit(2)
		return
	var manifest := PackedStringArray()
	for dir: String in DIRECTORIES:
		for file in DirAccess.get_files_at("res://" + dir):
			if file.ends_with(".glb"): manifest.append(dir.path_join(file))
	var result := {}
	for rel in manifest:
		var scene := load("res://" + rel) as PackedScene
		if scene == null:
			printerr("Missing imported model ", rel)
			quit(1)
			return
		records.clear()
		tex.clear()
		materials.clear()
		meshes.clear()
		slots = 0
		var state := scene.get_state()
		var rows := []
		for i in state.get_node_count():
			var row := [state.get_node_path(i), state.get_node_type(i), state.get_node_groups(i), state.get_node_owner_path(i)]
			for j in state.get_node_property_count(i):
				row.append([state.get_node_property_name(i, j), _flatten(state.get_node_property_value(i, j))])
			rows.append(_digest(row))
		if tex.is_empty(): continue
		result[rel] = {
			"texture_objects": tex.size(), "slots": slots, "meshes": meshes.size(),
			"materials": materials.size(), "nodes": rows.size(), "hash": _digest(rows),
		}
	var out := FileAccess.open(args[0], FileAccess.WRITE)
	if out == null or result.is_empty():
		printerr("Failed to write embedded texture inventory or no models found")
		quit(1)
		return
	out.store_string(JSON.stringify(result, "\t"))
	out.close()
	print("Embedded texture inventory: ", result.size(), " models")
	if args.size() == 2:
		var baseline: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[1]))
		if not baseline is Dictionary or baseline.size() != result.size():
			printerr("Model inventory changed or invalid baseline")
			quit(1)
			return
		var saved := 0
		for rel: String in result:
			var ref: Dictionary = baseline.get(rel, {})
			if ref.get("hash") != result[rel].hash or int(ref.get("texture_objects", -1)) < result[rel].texture_objects:
				printerr("Model changed or new textures introduced: ", rel)
				quit(1)
				return
			saved += int(ref.texture_objects) - int(result[rel].texture_objects)
		print("Identical resource data, texture objects removed: ", saved)
	quit()
