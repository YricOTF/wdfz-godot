extends RefCounted
## B2 experiment only. Factor one equal interval of two serialized Godot
## scenes while preserving every byte of both uncompressed resource streams.
const RSCC := preload("res://addons/package_optimizer/rscc.gd")
const PAGE := 4096
const HEADER := 36


static func _digest(data: PackedByteArray) -> PackedByteArray:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(data)
	return h.finish()


static func _delta(data: PackedByteArray, offset: int, length: int) -> PackedByteArray:
	var rest := _digest(data)
	rest.resize(HEADER)
	rest.encode_u32(32, offset)
	rest.append_array(data.slice(0, offset))
	rest.append_array(data.slice(offset + length))
	return RSCC.pack(rest)


static func split(a: PackedByteArray, b: PackedByteArray) -> Dictionary:
	var left := RSCC.unpack(a)
	var right := RSCC.unpack(b)
	if left.has("error") or right.has("error"): return {}
	var x: PackedByteArray = left.data
	var y: PackedByteArray = right.data
	# Resource path and string-table lengths vary near the front. Work
	# backwards so a longer path does not shift all subsequent boundaries.
	var run := 0
	var longest := 0
	var back := 0
	for end in range(PAGE, mini(x.size(), y.size()) + 1, PAGE):
		var i: int = x.size() - end
		var j: int = y.size() - end
		if x.slice(i, i + PAGE) != y.slice(j, j + PAGE):
			run = 0
			continue
		run += PAGE
		if run > longest:
			longest = run
			back = end
	if longest == 0: return {}
	var start := x.size() - back
	var common := RSCC.pack(x.slice(start, start + longest))
	var one := _delta(x, start, longest)
	var two := _delta(y, y.size() - back, longest)
	if common.size() + one.size() + two.size() >= a.size() + b.size(): return {}
	return {"common": common, "first": one, "second": two, "bytes": longest}


static func restore(shared: PackedByteArray, delta: PackedByteArray) -> PackedByteArray:
	var bank := RSCC.unpack(shared)
	var part := RSCC.unpack(delta)
	if part.has("error") or bank.has("error"): return PackedByteArray()
	var data: PackedByteArray = part.data
	var common: PackedByteArray = bank.data
	if data.size() < HEADER or common.is_empty(): return PackedByteArray()
	var offset := HEADER + data.decode_u32(32)
	if offset > data.size() or data.size() - HEADER + common.size() > RSCC.MAX_RESOURCE: return PackedByteArray()
	var result := data.slice(HEADER, offset)
	result.append_array(common)
	result.append_array(data.slice(offset))
	if _digest(result) != data.slice(0, 32): return PackedByteArray()
	return RSCC.pack(result)
