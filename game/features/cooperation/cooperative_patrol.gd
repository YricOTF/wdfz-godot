class_name CooperativePatrol
extends RefCounted
## One simulation, personal eligibility/evidence. All candidates must be actually observed.
var main: PatrolModule
var target := ""
var permanent: Dictionary = {}
var regions: Dictionary = {}
var reports: Array = []
var lockers: Dictionary = {}
var nightmare_warnings: Dictionary = {}


func synchronize(actors: Dictionary) -> void:
	# Replicate only what a listener renders. The saved host patrol retains the exact RNG
	# and sub-second timers without turning them into reliable network updates for every peer.
	var presentation := NightmarePatrol.fresh()
	for key: String in ["ability", "blinks"]: presentation[key] = main.pat["nightmare"][key]
	var shared_pose := main.pat.duplicate()
	shared_pose["nightmare"] = presentation
	for a: CooperativeActor in actors.values():
		a.watcher().pat = shared_pose.duplicate(true)
		a.watcher().pat["permanent"] = permanent.has(a.id)
		a.watcher().pat["lockerMemory"] = lockers.get(a.id, {}).duplicate(true)
		if a.id != target:
			if shared_pose["behavior"] == "chase": a.watcher().pat["behavior"] = "investigate"
			a.watcher().pat["locked"] = false
			a.watcher().pat["lock"] = 0.0
			a.watcher().pat["wirelessSignal"] = null
			a.watcher().pat["lastSeen"] = null
			a.watcher().pat["search"] = 0.0
			a.watcher().pat["searchPlan"] = {}
		a.watcher().flick = main.flick
		a.watcher().red = main.red if a.id == target else 0.0


func report(a: CooperativeActor) -> void:
	var watcher := a.watcher()
	watcher.reveal_wireless()
	var signal_data: Dictionary = watcher.pat["wirelessSignal"].duplicate(true)
	reports.append({"member": a.id, "signal": signal_data})
	while reports.size() > 16: reports.pop_front()


func sense(a: CooperativeActor, observation: Dictionary) -> void:
	if observation.is_empty(): return
	for pending: Dictionary in reports:
		if pending["member"] == a.id and pending["signal"].get("kind", "") == observation["kind"]:
			pending["signal"] = observation
			return
	reports.append({"member": a.id, "signal": observation})
	while reports.size() > 16: reports.pop_front()


func _take_report(candidates: Array[String], contexts: Dictionary, precise_only: bool) -> Dictionary:
	# Preserve precise network pings, then use nearby sounds or coarser SAN reports.
	for kind: String in ([""] if precise_only else ["", "cola", "sprint", "san"]):
		for i in reports.size():
			var entry: Dictionary = reports[i]
			var signal_data: Dictionary = entry["signal"]
			if entry["member"] not in candidates or signal_data.get("kind", "") != kind: continue
			if kind != "" and bool(contexts[entry["member"]].get("night", false)) and signal_data["point"]["scene"] != "out": continue
			return reports.pop_at(i)
	return {}


func _priority_group(actors: Dictionary, members: Dictionary) -> Array[String]:
	var ordinary: Array[String] = []
	var holders: Array[String] = []
	for id: String in actors:
		var a: CooperativeActor = actors[id]
		var member: Dictionary = members[id]
		if not member["connected"] or member["state"] != "alive" or a.fate().over(): continue
		if a.wuda_kid().on:
			holders.append(id)
		else:
			ordinary.append(id)
	return holders if ordinary.is_empty() else ordinary


## Warning is personal even while the shared NPC has no designated chase target.
func protecting_approach(a: CooperativeActor, context: Dictionary, dt: float) -> bool:
	var watcher := a.watcher()
	watcher.set_context(context)
	var approach := watcher.approach()
	var distance := float(approach.get("distance", INF))
	var w: Dictionary = nightmare_warnings.get(a.id, {"near":false, "remaining":0.0})
	if distance < 190.0 and not w["near"]:
		w["near"] = true
		w["remaining"] = 3.6
	elif distance > 220.0:
		w["near"] = false
	var active := float(w["remaining"]) > 0.0
	w["remaining"] = maxf(0.0, float(w["remaining"]) - dt)
	nightmare_warnings[a.id] = w
	return active


func step(dt: float, actors: Dictionary, contexts: Dictionary, members: Dictionary, nightmare_context: Dictionary = {}) -> Array:
	# Being beyond the patrol's reach (e.g. in a car) does not remove a living teammate.
	if actors.has(target) and (actors[target].feature(&"story.knife") as KnifeModule).captured():
		if members[target]["state"] == "alive" and not actors[target].fate().over():
			synchronize(actors)
			return []
	var group := _priority_group(actors, members)
	var state: Dictionary = main.pat["nightmare"]
	for key: String in ["sightings", "transfer_cooldowns"]:
		for id: String in state[key].keys():
			if not members.has(id) or members[id]["state"] == "departed": state[key].erase(id)
	var candidates: Array[String] = []
	for i in range(reports.size() - 1, -1, -1):
		if reports[i]["member"] not in group:
			reports.remove_at(i)
			continue
		var queued: Dictionary = reports[i]["signal"]
		if not queued.has("kind"): continue
		queued["remaining"] = float(queued["remaining"]) - dt
		if queued["remaining"] <= 0.0: reports.remove_at(i)
	synchronize(actors)
	for id: String in group:
		if not contexts.has(id) or (actors[id].feature(&"story.knife") as KnifeModule).captured(): continue
		if (actors[id].feature(&"story.paper_plane") as PaperPlaneModule).protects_from_patrol(): continue
		candidates.append(id)
		var a: CooperativeActor = actors[id]
		a.watcher().set_context(contexts[id])
		if nightmare_context.get("diff") == "hard" and a.watcher().sees():
			state["sightings"][id] = a.watcher().player_point()
		var region: Variant = a.watcher().region()
		if region != regions.get(id):
			regions[id] = region
			if region != null:
				main.set_context(contexts[id])
				main._enqueue(String(region))
				for e: Dictionary in main.take_events(): a.event("notice", e)
		var noise := a.watcher().sprint_report()
		if id == target and main.pat["sense"] != null:
			main.use_sense(noise)
		else:
			sense(a, noise)
	candidates.sort()
	var responsible := permanent.has(target) or main.pat["wirelessSignal"] != null
	var transferred: bool = state["transferred"] == target and float(main.pat["search"]) > 0.0
	var allowed: bool = target in candidates and (responsible or transferred or (actors[target].watcher().eligible() and not actors[target].watcher().exempt()))
	var maintaining: bool = allowed and (bool(main.pat["locked"]) or float(main.pat["lock"]) > 0.0 or float(main.pat["search"]) > 0.0 or responsible)
	if not maintaining:
		var next := ""
		var next_signal: Variant = null
		var best := INF
		for id: String in candidates:
			var a: CooperativeActor = actors[id]
			var w := a.watcher()
			var known: bool = permanent.has(id) or (w.eligible() and not w.exempt() and (w.sees() or bool(w.hide["seen"])))
			if not known: continue
			var pack_attention := 72.0 if contexts[id].get("exposed_pack", false) else 0.0
			var rank := w.distance() - a.school().viol * 0.1 - pack_attention - (100000.0 if permanent.has(id) else 0.0)
			if rank < best:
				best = rank
				next = id
		if next.is_empty():
			var active_sense: bool = target in candidates and main.pat["sense"] != null
			var report_data := _take_report(candidates, contexts, active_sense)
			if not report_data.is_empty():
				next = String(report_data["member"])
				next_signal = report_data["signal"]
			elif active_sense:
				next = target
		if next != target:
			release_target()
			target = next
		main.pat["wirelessSignal"] = null
		if next_signal != null:
			if next_signal.has("kind"): main.use_sense(next_signal)
			else: main.pat["wirelessSignal"] = next_signal
	var context := {"scene": "", "x": 0.0, "y": 0.0, "dead": false, "playing": true, "viol": 0.0}
	if contexts.has(target):
		context = contexts[target]
		main.hide = actors[target].watcher().hide
		main.camouflage = actors[target].watcher().camouflage
	else:
		main.hide = {"on": false, "c": 0, "r": 0, "seen": false, "t": 0.0, "near": false}
		main.camouflage = Callable()
	main.pat["permanent"] = permanent.has(target)
	main.pat["lockerMemory"] = lockers.get(target, {}).duplicate(true)
	# Only the authoritative shared patrol consumes the decision stream; replicas never roll.
	context = context.duplicate()
	context.merge(nightmare_context, true)
	context["cooperative"] = true
	main.set_context(context)
	main.tick(dt)
	if target != "": lockers[target] = main.pat["lockerMemory"].duplicate(true)
	var events := main.take_events()
	var out: Array = []
	var transfer_requested := false
	for e: Dictionary in events:
		if e["kind"] == "transfer_request":
			transfer_requested = true
			continue
		e["member"] = target
		out.append(e)
	if transfer_requested and not events.any(func(e: Dictionary) -> bool: return e.kind == "kill"):
		out.append_array(_transfer_target(candidates, actors, contexts))
	synchronize(actors)
	return out


func _transfer_target(candidates: Array[String], actors: Dictionary, contexts: Dictionary) -> Array:
	if target.is_empty() or permanent.has(target): return []
	var options: Array[String] = []
	var observations := {}
	for id: String in candidates:
		if id == target or permanent.has(id) or float(nightmare_warnings.get(id, {}).get("remaining", 0.0)) > 0.0: continue
		var watcher: PatrolModule = actors[id].watcher()
		if not watcher.transfer_allowed(): continue
		var point := main.transfer_point(id, watcher.player_point())
		if point.is_empty(): continue
		options.append(id)
		observations[id] = point
	var next := NightmarePatrol.choose_member(main.pat["nightmare"], options)
	if next.is_empty(): return []
	var previous := target
	var origin := main.position()
	release_target()
	target = next
	main.set_context(contexts[next])
	main.hide = actors[next].watcher().hide
	main.camouflage = actors[next].watcher().camouflage
	main.pat["lockerMemory"] = lockers.get(next, {}).duplicate(true)
	main.begin_transfer(next, observations[next])
	return [{"kind": "patrol_cue", "cue": "transfer_away", "recipient": previous, "point": origin},
		{"kind": "patrol_cue", "cue": "transfer_to", "recipient": next, "point": origin}]
func release_target() -> void:
	main.clear_chase()
	main.pat["permanent"] = false
	main.red = 0.0
	main.pat["wirelessSignal"] = null
	main.pat["sense"] = null
	main.pat["memoryVisit"] = null
	target = ""


func capture() -> Dictionary:
	return {"patrol": main.capture(), "target": target, "permanent": permanent.duplicate(true), "regions": regions.duplicate(true), "reports": reports.duplicate(true), "lockers": lockers.duplicate(true), "nightmare_warnings":nightmare_warnings.duplicate(true)}


func restore(data: Dictionary) -> void:
	main.restore(data["patrol"])
	target = String(data["target"])
	permanent = data["permanent"].duplicate(true)
	regions = data["regions"].duplicate(true)
	reports = data["reports"].duplicate(true)
	lockers = data["lockers"].duplicate(true)
	nightmare_warnings = data.get("nightmare_warnings", {}).duplicate(true)
