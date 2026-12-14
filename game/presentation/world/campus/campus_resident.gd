class_name CampusResident
extends Node3D
## The World3D and collision stay live through every ordinary campus crossing.
const INDOOR_VIEW_DISTANCE := 10.0
# From the courtyard there is time to mount a small interior first. Start the
# final pass well before a doorway can reveal it (also for sprinting players).
const PREVIEW_DISTANCE := 64.0
const PROMOTE_DISTANCE := 32.0
const GARAGE_PREFETCH_DISTANCE := 54.0
const PORTAL_TRANSITION_DISTANCE := 2.0
const PORTAL_VIEW_HEIGHT := 1.5
const MODEL_RETRY_MS := 10000
const EVICTION_INTERVAL_MS := 400
const VISUAL_BUDGET_USEC := 2300
const DETAIL_LIMIT := 12
const MOBILE_DETAIL_LIMIT := 4
const MEMORY_PROBE_INTERVAL_MS := 10000
const ANDROID_TRIM_PRESSURE := 2

var regions: Dictionary = {}
var _collision_boxes: Dictionary[Vector3, BoxShape3D] = {}
var space: CampusSpace
var configure: Callable
var active := ""
var builds := 0
## Direct joins and cold teleports use the same nearby visual set as menu loads.
var nearby_visuals := true
var mobile_streaming := OS.get_name() == "Android" or OS.has_feature("web")
var _low_memory := false
var _memory_events: Object
var _next_memory_probe := 0
var _portals: Array[Dictionary] = []
var _visible_neighbours := PackedStringArray()
var _preview_lights: Dictionary = {}
var _wanted := PackedStringArray()
var _entry_models := PackedStringArray()
var _retry_after: Dictionary = {}
var _worker: Thread
var _staging: CampusWorld
var _staging_tier := -1
var _requested_quality := -1
var _previews := {}
var _reading_raw_exterior := false
var _loaded: PackedScene
var _candidate: Node3D
var _surfaces: SceneMaterials.MaterialPass
var _openings: CampusShell.OpeningWork
var _phase := -1
var _generation := 0
var _request_generation := 0
var _read_started := 0
var _measure := {}
var last_visual_costs := {}
var cancelled_requests := 0
var _figure_reader: Thread
var _figure_resource: PackedScene
var _figure_path := ""
var _figure_requested := ""
var _motion := Vector3.ZERO
var _lift_landing := ""
var _view_at := Vector3.ZERO
var _shelter := -1.0
var _evict_at := 0
var _prefetch_after := -1
var _light_time := 0.0
var _overcast := 0.0


func _ready() -> void:
	_portals = CampusConnections.resident_portals(space)
	if OS.get_name() == "Android" and CampusEntryLog.available():
		_memory_events = Engine.get_singleton("WdfzEntryDiagnostics")
		_memory_events.connect("memory_trim_requested", _consume_android_trim, CONNECT_DEFERRED)
		_consume_android_trim()


func _make(id: String) -> CampusWorld:
	var world := CampusWorld.new()
	world.name = id
	world.scene_id = id
	world.resident = true
	world.collision_boxes = _collision_boxes
	world.streamed_detail = nearby_visuals and not permanent_model(id)
	world.space = space
	if configure.is_valid(): configure.call(world)
	world.transform = space.frame(id)
	return world


static func permanent_model(id: String) -> bool:
	# Only the two main spans have permanent exhibits. Upper decks use
	# exterior proxies until a connected threshold comes into view.
	return id in ["out", "link1", "link2"]


func prepare(id: String, with_model: bool = true) -> CampusWorld:
	var world := regions.get(id) as CampusWorld
	var fresh := world == null
	if fresh: world = _make(id)
	var loading_detail := with_model and not world.geometry_ready
	if loading_detail: world.prepare_geometry()
	world.prepare_collision()
	if fresh:
		regions[id] = world
		world.set_collision_enabled(visible)
		add_child(world)
		builds += 1
	if loading_detail and world.geometry_ready and visible:
		_refresh_visibility()
	return world


func warm_entry_models(ids: PackedStringArray) -> void:
	_warm_figure()
	_entry_models.clear()
	for id: String in ids:
		if not _current(regions[id]):
			_entry_models.append(id)


func has_pending_model(id: String) -> bool:
	return _staging != null and _staging.scene_id == id and _valid_request()


func waiting_region() -> String:
	if active.is_empty() or not visible or not nearby_visuals or not _entry_models.is_empty(): return ""
	if Time.get_ticks_msec() < int(_retry_after.get(active, 0)): return ""
	var current := regions.get(active) as CampusWorld
	return active if current != null and not current.geometry_ready else ""


func entry_models_left() -> int:
	return _entry_models.size()


func cancel_entry_models() -> void:
	_generation += 1
	_entry_models.clear()
	_retry_after.clear()
	_drop_detached()


func _desired_tier(id: String) -> int:
	if id == active or id == _lift_landing or _entry_models.has(id) or _visible_neighbours.has(id):
		return CampusData.tier
	return 0 if _previews.has(id) else CampusData.tier


func _current(world: CampusWorld) -> bool:
	if not world.geometry_ready: return false
	# Keep an already promoted neighbour at its current quality when backing away.
	return world.visual_tier == CampusData.tier or (world.visual_tier == 0 and _desired_tier(world.scene_id) == 0)


func _warm_figure() -> void:
	if OS.has_feature("web") or CampusStream.uses_dummy_renderer() or _low_memory: return
	_figure_path = CampusWorld.PATROL_FIGURE
	if _figure_reader != null or _figure_path == _figure_requested: return
	_figure_resource = null
	if not ResourceLoader.exists(_figure_path, "PackedScene"): return
	_figure_requested = _figure_path
	_figure_reader = Thread.new()
	if _figure_reader.start(ResourceLoader.load.bind(_figure_requested, "PackedScene"), Thread.PRIORITY_LOW) != OK:
		_figure_reader = null
		_figure_requested = ""


func _poll_figure() -> void:
	if _figure_reader == null or _figure_reader.is_alive(): return
	var result := _figure_reader.wait_to_finish() as PackedScene
	_figure_reader = null
	if _figure_path.is_empty() or _low_memory: return
	if _figure_path == _figure_requested:
		_figure_resource = result
	else:
		_warm_figure()


func select(id: String, ready_only: bool = false) -> CampusWorld:
	var previous := regions.get(active) as CampusWorld
	var world := prepare(id, not ready_only)
	if _figure_requested.is_empty(): _warm_figure()
	if previous != null and id != active:
		_light_time = previous.lighting.time
		_overcast = previous.lighting.overcast
		previous.pass_patrol_to(world)
		previous.deactivate(true)
		_preview_lights[active] = previous
	var changed := active != id
	active = id
	_preview_lights.erase(id)
	if not world.geometry_ready:
		_wanted = PackedStringArray([id])
	# A buffered crossing seeds the view once the player is in the destination frame.
	if not ready_only: _refresh_visibility()
	world.activate()
	if changed:
		world.lighting.time = _light_time
		world.lighting.overcast = _overcast
		if ready_only and previous != null and nearby_visuals:
			# The old view can still point at a different building this frame.
			# Dispatch the actual destination before the first draw, but do not
			# speculate until we have observed a frame in the new coordinate space.
			_prefetch_after = Engine.get_process_frames() + 1
			if not OS.has_feature("web") and not CampusStream.uses_dummy_renderer(): _request_active()
	return world


func suspend() -> void:
	cancel_entry_models()
	_figure_resource = null
	_figure_path = ""
	_figure_requested = ""
	var previous := regions.get(active) as CampusWorld
	if previous != null:
		_light_time = previous.lighting.time
		_overcast = previous.lighting.overcast
		previous.deactivate()
	for world: CampusWorld in _preview_lights.values(): world.clear_lighting()
	_preview_lights.clear()
	active = ""
	_wanted.clear()
	_visible_neighbours.clear()
	hide()
	for world: CampusWorld in regions.values(): world.set_collision_enabled(false)


func resume() -> void:
	if visible: return
	show()
	for world: CampusWorld in regions.values(): world.set_collision_enabled(true)


## Select models for initial loading and retain familiar areas with a wider cache radius.
func near_view(id: String, at: Vector3, focus: String, margin: float = 0.0) -> bool:
	if permanent_model(id) or id == focus: return true
	var local := space.frame(id).affine_inverse() * at
	var point := Vector2(local.x, local.z)
	var rect := space.local_bounds(id)
	var distance := point.distance_to(point.clamp(rect.position, rect.end))
	if space.rooms[id].get("flags", {}).get("stairwell", false):
		return distance < 35.0 + margin
	return distance < 26.0 + margin and absf(local.y) < 5.0 + margin * .2


func update_view(at: Vector3) -> void:
	if active.is_empty(): return
	var displacement := at - _view_at
	if displacement.length_squared() > 0.002:
		_motion = displacement.normalized() if displacement.length_squared() < 36.0 else Vector3.ZERO
	_view_at = at
	var nearby_portals: Array[Dictionary] = []
	var thresholds: Array[Dictionary] = []
	for portal: Dictionary in _portals:
		var offset: Vector3 = at - portal["at"]
		if absf(offset.y) > PORTAL_VIEW_HEIGHT: continue
		var distance := Vector2(offset.x, offset.z).length_squared()
		if distance <= INDOOR_VIEW_DISTANCE * INDOOR_VIEW_DISTANCE: nearby_portals.append(portal)
		if distance <= PORTAL_TRANSITION_DISTANCE * PORTAL_TRANSITION_DISTANCE: thresholds.append(portal)
	# Treat the two labels at a threshold as one viewpoint. Farther away only
	# show directly connected areas so rooms behind unrelated walls stay culled.
	var sides := {active: true}
	var size := 0
	while sides.size() != size:
		size = sides.size()
		for portal: Dictionary in thresholds:
			if not sides.has(portal["a"]) and not sides.has(portal["b"]): continue
			sides[portal["a"]] = true
			sides[portal["b"]] = true
	var visible_regions := {}
	for portal: Dictionary in nearby_portals:
		if not sides.has(portal["a"]) and not sides.has(portal["b"]): continue
		visible_regions[portal["a"]] = true
		visible_regions[portal["b"]] = true
	_visible_neighbours = PackedStringArray(visible_regions.keys())
	_shelter = _threshold_shelter(at, thresholds, sides)
	_refresh_visibility()
	if not nearby_visuals: return
	_set_wanted_models(not _low_memory)


func _set_wanted_models(prefetch: bool) -> void:
	_previews.clear()
	_wanted = PackedStringArray([active])
	if not _lift_landing.is_empty(): _wanted.append(_lift_landing)
	_wanted.append_array(_visible_neighbours)
	if prefetch:
		_prefetch_garage()
		if active == "out": _approach_entrances()
		var local := space.frame(active).affine_inverse() * _view_at
		var ahead := space.frame(active).basis.inverse() * _motion * 3.5
		for id: String in CampusConnections.nearby(active, local + ahead):
			if _wanted.has(id): continue
			if mobile_streaming and _detail_count() >= MOBILE_DETAIL_LIMIT: break
			_wanted.append(id)
	for id: String in ["out", "link1", "link2"]:
		if regions.has(id) and not _current(regions[id]) and not _wanted.has(id): _wanted.append(id)


func _approach_entrances() -> void:
	# Use real thresholds in the resident frame, including multiple doors to
	# one building. Do not allocate regions or contact the physics server here.
	var nearest := {}
	for portal: Dictionary in _portals:
		if portal.a != "out" or not regions.has(portal.b) or _wanted.has(portal.b): continue
		var offset: Vector3 = portal.at - _view_at
		if absf(offset.y) > 5.0: continue
		var distance := offset.length()
		if distance > PREVIEW_DISTANCE: continue
		var id := String(portal.b)
		var lead := clampf(_motion.dot(offset.normalized()), 0.0, 1.0) * 8.0
		nearest[id] = minf(float(nearest.get(id, INF)), distance - lead)
	# Keep the budget bounded. A nearby door always wins over a distant preview.
	var ordered := nearest.keys()
	ordered.sort_custom(func(a: String, b: String) -> bool: return nearest[a] < nearest[b])
	for id: String in ordered:
		if mobile_streaming and _detail_count() >= MOBILE_DETAIL_LIMIT: break
		if float(nearest[id]) > PROMOTE_DISTANCE:
			if _previews.size() >= (1 if mobile_streaming else 2): break
			_previews[id] = true
		_wanted.append(id)


func _detail_count() -> int:
	var seen := {}
	for id: String in _wanted:
		if not permanent_model(id): seen[id] = true
	return seen.size()


func _prefetch_garage() -> void:
	if active not in ["out", "stair_garage", "garage1"]: return
	for portal: Dictionary in _portals:
		if portal["a"] not in ["garage1", "stair_garage"] and portal["b"] not in ["garage1", "stair_garage"]: continue
		var offset: Vector3 = _view_at - portal["at"]
		var distance := Vector2(offset.x, offset.z).length()
		if absf(offset.y) > 5.0 or distance > GARAGE_PREFETCH_DISTANCE: continue
		for id: String in ["stair_garage", "garage1"]:
			if id == active or _wanted.has(id) or not regions.has(id): continue
			if mobile_streaming and _detail_count() >= MOBILE_DETAIL_LIMIT: break
			_wanted.append(id)
			if active == "out" and id == "garage1" and distance > PROMOTE_DISTANCE:
				_previews[id] = true
		return


func _consume_android_trim() -> void:
	if _memory_events == null: return
	var request: int = _memory_events.consumeMemoryTrim()
	if request != 0: trim_memory(request >= ANDROID_TRIM_PRESSURE)


func trim_memory(pressure: bool) -> void:
	if pressure: SchoolObjectModels.release_catalogues()
	_low_memory = _low_memory or pressure
	_figure_resource = null
	_figure_path = ""
	_figure_requested = ""
	if not active.is_empty(): _set_wanted_models(false)
	var released := 0
	for id: String in regions:
		if permanent_model(id) or _wanted.has(id) or _entry_models.has(id): continue
		var world := regions[id] as CampusWorld
		if not world.geometry_ready: continue
		world.discard_resident_model()
		if not world.geometry_ready: released += 1
	print("Campus memory trim pressure=%s released=%d" % [pressure, released])


func _threshold_shelter(at: Vector3, thresholds: Array[Dictionary], sides: Dictionary) -> float:
	var shelter := -1.0
	var nearest := INF
	for portal: Dictionary in thresholds:
		if not sides.has(portal["a"]): continue
		var a_open := _open_air(portal["a"])
		if a_open == _open_air(portal["b"]): continue
		var offset: Vector3 = at - portal["at"]
		var distance := offset.length_squared()
		if distance >= nearest: continue
		nearest = distance
		var toward_b: Vector3 = portal["toward_b"]
		var inside := offset.dot(toward_b) * (1.0 if a_open else -1.0)
		shelter = smoothstep(-PORTAL_TRANSITION_DISTANCE, PORTAL_TRANSITION_DISTANCE, inside)
	return shelter


func _open_air(id: String) -> bool:
	return id in ["out", "teach6"] or bool(space.rooms.get(id, {}).get("flags", {}).get("gallery", false))


func _release_distant_model() -> bool:
	var now := Time.get_ticks_msec()
	if now < _evict_at: return false
	_evict_at = now + EVICTION_INTERVAL_MS
	var count := 0
	var candidate: CampusWorld
	var farthest := -1.0
	for id: String in regions:
		var world: CampusWorld = regions[id]
		if not world.geometry_ready or permanent_model(id): continue
		count += 1
		if _wanted.has(id) or id == active: continue
		var distance := world.position.distance_squared_to(_view_at)
		if not near_view(id, _view_at, active, 22.0): distance += 1e6
		if distance > farthest:
			candidate = world
			farthest = distance
	if candidate == null: return false
	var limit := MOBILE_DETAIL_LIMIT if mobile_streaming else DETAIL_LIMIT
	if not _low_memory and count <= limit and near_view(candidate.scene_id, _view_at, active, 22.0): return false
	# Releasing a model also frees GPU resources. Limit it to one outside the crossing.
	candidate.discard_resident_model()
	return true


func view_lighting() -> Array[CampusWorld]:
	for id: String in _preview_lights.keys():
		if _visible_neighbours.has(id): continue
		(_preview_lights[id] as CampusWorld).clear_lighting()
		_preview_lights.erase(id)
	var lit: Array[CampusWorld] = []
	for id: String in regions:
		var world: CampusWorld = regions[id]
		if id == active:
			lit.append(world)
		elif _visible_neighbours.has(id):
			if not _preview_lights.has(id):
				world._build_lighting(false)
				_preview_lights[id] = world
			lit.append(world)
	return lit


## Fade into the garage's dedicated palette on the way down the shaft.
func garage_depth() -> float:
	if active not in ["garage1", "stair_garage"] and not _visible_neighbours.has("stair_garage"): return -1.0
	return smoothstep(0.0, -space.frame("garage1").origin.y, -_view_at.y)


func light_shelter() -> float:
	var depth := garage_depth()
	return depth if depth >= 0.0 else _shelter


func _refresh_visibility() -> void:
	var outside := regions.get("out") as CampusWorld
	for id: String in regions:
		var world: CampusWorld = regions[id]
		var model := world.get_node_or_null("Model") as Node3D
		var near_portal := _visible_neighbours.has(id)
		var detail := permanent_model(id) or id == active or near_portal
		if model != null and model.visible != detail: model.visible = detail
		world.set_fixed_props_visible(detail)
		if model == null and detail:
			world.show_cold_geometry()
		elif not detail:
			var cold := world.get_node_or_null("ColdGeometry") as Node3D
			if cold != null: cold.hide()
		if outside == null: continue
		var facade := outside.shells.get(id) as Node3D
		if facade == null or id.begins_with("stair_"): continue
		if id in CampusSpace.BRIDGES:
			facade.visible = not detail or model == null
			continue
		# Street views retain the exterior. At a portal, select it using physical
		# occupancy so both labels draw the same wall from the same position.
		var inside := id == active
		if near_portal:
			var p := space.frame(id).affine_inverse() * _view_at
			inside = p.y >= -.15 and p.y < space.floor_height(id) - .15 and space.local_bounds(id).has_point(Vector2(p.x, p.z))
		var show_facade := not inside or model == null
		if facade.visible != show_facade: facade.visible = show_facade


func _request_active() -> bool:
	if _staging != null or not _entry_models.is_empty() or active.is_empty() or not nearby_visuals: return false
	if _current(regions[active]) or Time.get_ticks_msec() < int(_retry_after.get(active, 0)): return false
	_start_model(active)
	return true


func _process(_delta: float) -> void:
	_poll_figure()
	if _worker != null:
		if _worker.is_alive(): return
		_loaded = _worker.wait_to_finish() as PackedScene
		_worker = null
		_measure["read_wall"] = Time.get_ticks_usec() - _read_started
	if _staging != null:
		if not _valid_request():
			_drop_detached()
			# A stale read may have consumed the last frame. Reuse the single
			# reader immediately rather than spending another tick on eviction.
			_request_active()
			return
		var before := Time.get_ticks_usec()
		var phase := "instantiate"
		if _phase >= CampusWorld.VISUAL_PHASES.size(): phase = "mount"
		elif _phase >= 0: phase = CampusWorld.VISUAL_PHASES[_phase]
		_advance_model()
		var elapsed := Time.get_ticks_usec() - before
		if elapsed > int(_measure.get("longest_step", 0)):
			_measure.longest_step = elapsed
			_measure.longest_step_from = phase
		# A new background read does not consume the visual budget. Dispatch
		# immediately after mounting so short tasks do not add empty frames.
		if _staging != null or _entry_models.is_empty() or CampusStream.uses_dummy_renderer(): return
	while not _entry_models.is_empty():
		var first := _entry_models[0]
		if not _current(regions[first]):
			_start_model(first)
			# The dummy backend cannot render or share RIDs across threads.
			# Complete one entry ticket per tick as on the old headless route.
			if CampusStream.uses_dummy_renderer():
				while _staging != null and _valid_request(): _advance_model()
			return
		_entry_models.remove_at(0)
	if active.is_empty() or not nearby_visuals: return
	if _request_active(): return
	if Engine.get_process_frames() <= _prefetch_after: return
	if _release_distant_model(): return
	for id: String in _wanted:
		var world := regions.get(id) as CampusWorld
		if world == null or _current(world) or Time.get_ticks_msec() < int(_retry_after.get(id, 0)): continue
		_start_model(id)
		return


func _valid_request() -> bool:
	if _request_generation != _generation or _requested_quality != CampusData.tier: return false
	var id := _staging.scene_id
	if not regions.has(id) or _current(regions[id]): return false
	if not _entry_models.is_empty(): return _entry_models[0] == id
	# A cold destination takes precedence over the old speculative neighbour.
	if active.is_empty() or not _wanted.has(id): return false
	return id == active or _current(regions[active]) or Time.get_ticks_msec() < int(_retry_after.get(active, 0))


func _drop_detached() -> void:
	# Never wait on a rendering worker from a cancellation or a crossing.
	if _worker != null or _staging == null: return
	if _openings != null:
		if _openings.busy(): return
		_openings.join()
		_openings = null
	if _candidate != null: _candidate.free()
	_candidate = null
	_surfaces = null
	_loaded = null
	_staging.free()
	_staging = null
	cancelled_requests += 1


func _start_model(id: String) -> void:
	if _staging != null: return
	if _memory_events != null and not _low_memory and Time.get_ticks_msec() >= _next_memory_probe:
		_next_memory_probe = Time.get_ticks_msec() + MEMORY_PROBE_INTERVAL_MS
		if _memory_events.systemMemoryLow():
			trim_memory(true)
			if not _entry_models.has(id) and not _wanted.has(id): return
	_staging = _make(id)
	_staging.layout = regions[id].layout
	_requested_quality = CampusData.tier
	_staging_tier = _desired_tier(id)
	_request_generation = _generation
	_measure = {"id": id, "tier": _staging_tier}
	_phase = -1
	var path := CampusWorld.BakedExterior.PATH % _staging_tier
	_reading_raw_exterior = id != "out" or not CampusBatches.enabled or not ResourceLoader.exists(path)
	_read_scene()


func _read_scene() -> void:
	var task := CampusData.load_scene.bind(_staging.scene_id, _staging_tier)
	if not _reading_raw_exterior:
		task = ResourceLoader.load.bind(CampusWorld.BakedExterior.PATH % _staging_tier, "PackedScene")
	_read_started = Time.get_ticks_usec()
	if OS.has_feature("web") or CampusStream.uses_dummy_renderer():
		# Dummy RID storage is not thread-safe. Keep the same main-thread phase boundaries.
		_loaded = task.call()
		_measure["read_wall"] = Time.get_ticks_usec() - _read_started
		return
	_worker = Thread.new()
	if _worker.start(task, Thread.PRIORITY_LOW) != OK:
		_worker = null
		# Surface a failed ticket instead of blocking play on another cold read.
		_accept_model(null)


func _advance_model() -> void:
	var start := Time.get_ticks_usec()
	if _phase < 0:
		if not _reading_raw_exterior:
			_candidate = CampusWorld.BakedExterior.restore(_loaded)
			if _candidate == null:
				_loaded = null
				_reading_raw_exterior = true
				_read_scene()
				return
		else:
			_candidate = CampusData.instantiate_loaded_model(_loaded, _staging.scene_id, _staging_tier)
		_loaded = null
		if _candidate == null:
			_accept_model(null)
			return
		_measure["instantiate"] = Time.get_ticks_usec() - start
		_phase = 0
		# Keep an explicit handoff point before mutating any materials.
		return
	if _phase < CampusWorld.VISUAL_PHASES.size():
		while _phase < CampusWorld.VISUAL_PHASES.size():
			var phase: String = CampusWorld.VISUAL_PHASES[_phase]
			var before := Time.get_ticks_usec()
			var prepared := phase == "materials"
			# Dummy entry tickets complete synchronously. Once playing, both
			# backends can send just the triangle arrays to a CPU worker.
			if phase in ["clip", "landings"] and (_entry_models.is_empty() or not CampusStream.uses_dummy_renderer()):
				if _openings == null: _openings = _staging.start_openings(_candidate, phase)
				if _openings != null:
					if not _openings.apply(_candidate, start + VISUAL_BUDGET_USEC):
						_measure[phase] = int(_measure.get(phase, 0)) + Time.get_ticks_usec() - before
						return
					_measure[phase + "_wall"] = _openings.wall_usec
					_openings = null
					prepared = true
			if phase == "materials":
				if _surfaces == null: _surfaces = SceneMaterials.collect(_candidate)
				var cutoff := 0 if not _entry_models.is_empty() and CampusStream.uses_dummy_renderer() else start + VISUAL_BUDGET_USEC
				if not SceneMaterials.advance(_surfaces, _staging.material_quality(), cutoff):
					_measure[phase] = int(_measure.get(phase, 0)) + Time.get_ticks_usec() - before
					return
				_surfaces = null
			_candidate = _staging.advance_visual(_candidate, _staging_tier, phase, prepared)
			_measure[phase] = int(_measure.get(phase, 0)) + Time.get_ticks_usec() - before
			_phase += 1
			if Time.get_ticks_usec() - start >= VISUAL_BUDGET_USEC: return
		start = Time.get_ticks_usec()
	var model := _candidate
	_candidate = null
	_accept_model(model)
	_measure["mount"] = Time.get_ticks_usec() - start
	last_visual_costs = _measure


func _accept_model(model: Node3D) -> void:
	var id := _staging.scene_id
	var entry := _entry_models.has(id)
	_staging.free()
	_staging = null
	if _requested_quality != CampusData.tier:
		if model != null: model.free()
		return # An entry ticket stays pending until its current detail tier is ready.
	if entry: _entry_models.erase(id)
	if model == null:
		if entry or _wanted.has(id): _retry_after[id] = Time.get_ticks_msec() + MODEL_RETRY_MS
		return
	var world: CampusWorld = regions[id]
	if _current(world) or (not entry and not _wanted.has(id)):
		model.free()
		return
	# Bind just before attaching: doors and the lift may have moved during the load.
	model.visible = id == active or _visible_neighbours.has(id)
	_retry_after.erase(id)
	world._install_model(model, _staging_tier)
	world.geometry_ready = true
	if not active.is_empty(): _refresh_visibility()


func _exit_tree() -> void:
	if _memory_events != null:
		_memory_events.disconnect("memory_trim_requested", _consume_android_trim)
		_memory_events = null
	for thread: Thread in [_worker, _figure_reader]:
		if thread == null: continue
		while thread.is_alive():
			RenderingServer.force_sync()
			OS.delay_usec(100)
		thread.wait_to_finish()
	_worker = null
	_figure_reader = null
	if _openings != null: _openings.join()
	_drop_detached()


func update_lifts(lifts: ElevatorModule) -> void:
	space.update_lifts(lifts)
	_lift_landing = ""
	if not lifts.ride.is_empty() and active == "lift_" + String(lifts.ride.get("host", "")):
		_lift_landing = "%s%d" % [lifts.ride.host, int(lifts.ride.get("target", 0))]
	for world: CampusWorld in regions.values():
		if not world._lift_bodies.is_empty() or not world._lift_leaves.is_empty(): world.apply_lift_doors(lifts)
	for id: String in ElevatorModule.CARS:
		var cabin := regions.get(id) as CampusWorld
		var frame := space.frame(id)
		if cabin != null and cabin.transform != frame:
			cabin.transform = frame


func apply_doors(doors: Dictionary) -> void:
	for world: CampusWorld in regions.values():
		world.apply_doors(doors)


func configure_graphics(options: Dictionary, camera: Camera3D) -> void:
	if _staging != null and (_requested_quality != CampusData.tier or _staging.render_options != options):
		_generation += 1
		_retry_after.clear()
		_drop_detached()
	if not active.is_empty() or not _entry_models.is_empty(): _warm_figure()
	for world: CampusWorld in regions.values():
		var replacing := world.geometry_ready and not _current(world)
		world.configure_rendering(options, camera, replacing)
		if not replacing: continue
		if not nearby_visuals or CampusStream.uses_dummy_renderer():
			world.reload_models(world.to_local(camera.global_position))
		elif world.scene_id != active and not permanent_model(world.scene_id) and not _visible_neighbours.has(world.scene_id):
			world.discard_resident_model()
	update_view(camera.global_position)
