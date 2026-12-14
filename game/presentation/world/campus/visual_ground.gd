class_name VisualGround
extends RefCounted
## Read the first rendered surface between 1.5 m above and 0.5 m below the local ground.
## Mesh BVHs are lazy and owned by this world; no global scene resource retention.
var outdoor_layout: Dictionary
var _model: Node3D
var _nodes: Array[GeometryInstance3D]=[]
var _trees: Dictionary={}
var _instances: Dictionary={}
const CELL := 4.0


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.z / CELL))


func set_model(model: Node3D) -> void:
	_model = model
	_nodes.clear()
	_trees.clear()
	_instances.clear()
	if model == null: return
	for n: Node in model.find_children("*","GeometryInstance3D",true,false):
		if n is MeshInstance3D or n is MultiMeshInstance3D: _nodes.append(n)


func _hit(mesh: Mesh, transform: Transform3D, begin: Vector3, end: Vector3) -> float:
	if mesh==null: return -INF
	var inverse:=transform.affine_inverse()
	var a:=inverse*begin
	var b:=inverse*end
	if mesh.get_aabb().intersects_segment(a,b)==null: return -INF
	if not _trees.has(mesh): _trees[mesh]=mesh.generate_triangle_mesh()
	var tree: TriangleMesh=_trees[mesh]
	var hit:=tree.intersect_segment(a,b)
	return (transform*(hit["position"] as Vector3)).y if not hit.is_empty() else -INF


func height(x: float, z: float) -> float:
	var base := CampusGeometry.outdoor_height(outdoor_layout, Vector2(x, z)) if not outdoor_layout.is_empty() else 0.0
	var begin := Vector3(x, base + 1.5, z)
	var end := Vector3(x, base - .5, z)
	var frame := _model.get_parent_node_3d() if is_instance_valid(_model) else null
	var inverse_frame := frame.global_transform.affine_inverse() if is_instance_valid(frame) else Transform3D.IDENTITY
	var highest:=-INF
	for n: GeometryInstance3D in _nodes:
		if not is_instance_valid(n) or not n.is_visible_in_tree(): continue
		var xf := inverse_frame * n.global_transform
		if n is MeshInstance3D:
			highest=maxf(highest,_hit(n.mesh,xf,begin,end))
		else:
			var mm: MultiMesh=n.multimesh
			var inverse:=xf.affine_inverse()
			if mm==null: continue
			if not _instances.has(n):
				if not CampusStream.uses_dummy_renderer():
					var broad := mm.get_aabb()
					if broad.has_volume() and broad.intersects_segment(inverse * begin, inverse * end) == null: continue
				var transforms: Array[Transform3D]=[]
				var box:=AABB()
				var cells := {}
				var indexed := mm.instance_count >= 32
				var wide := PackedInt32Array()
				var data: PackedFloat32Array=n.get_meta("campus_transforms",PackedFloat32Array())
				for i in mm.instance_count:
					var o:=i*12
					var transform:=Transform3D(Basis(Vector3(data[o],data[o+1],data[o+2]),Vector3(data[o+3],data[o+4],data[o+5]),Vector3(data[o+6],data[o+7],data[o+8])),Vector3(data[o+9],data[o+10],data[o+11])) if data.size()>=o+12 else mm.get_instance_transform(i)
					transforms.append(transform)
					var bounds: AABB=transform*mm.mesh.get_aabb()
					box=bounds if i==0 else box.merge(bounds)
					if not indexed: continue
					var start := _cell(bounds.position)
					var stop := _cell(bounds.end)
					if (stop.x - start.x + 1) * (stop.y - start.y + 1) > 16:
						wide.append(i)
						continue
					for cx in range(start.x, stop.x + 1):
						for cz in range(start.y, stop.y + 1):
							var key := Vector2i(cx, cz)
							if not cells.has(key): cells[key] = []
							cells[key].append(i)
				_instances[n]={"xf":transforms,"box":box,"cells":cells,"wide":wide}
			var entry: Dictionary=_instances[n]
			if (entry["box"] as AABB).intersects_segment(inverse*begin,inverse*end)==null: continue
			var count:=mm.instance_count if mm.visible_instance_count<0 else mm.visible_instance_count
			var first := _cell(inverse * begin)
			var last := _cell(inverse * end)
			if mm.instance_count < 32 or first != last:
				# Inclined batches may cross multiple cells during a vertical query.
				for i in count: highest=maxf(highest,_hit(mm.mesh,xf*entry["xf"][i],begin,end))
			else:
				for i: int in entry.cells.get(first, []):
					if i < count: highest=maxf(highest,_hit(mm.mesh,xf*entry.xf[i],begin,end))
				for i: int in entry.wide:
					if i < count: highest=maxf(highest,_hit(mm.mesh,xf*entry.xf[i],begin,end))
	return highest if is_finite(highest) else base
