extends RefCounted

const LIMIT := 8

static func remember(sim, p: Dictionary, worker, satisfied: bool) -> void:
	if sim.S.day < 12 or sim.S.lv < 1 or sim.S.get("sandbox") or sim.S.has("challenge"): return
	if p.get("noted_visit") or p.get("story_guest") or p.get("postman") or p.get("postman_colleague") or p.get("emg") or p.get("inf") or p.has("town_event"): return
	if int(p.id) % (5 if satisfied else 4) != 0: return
	if satisfied and p.pat < 62.0: return
	if not satisfied and not p.known: return
	var entries: Array = sim.S.get_or_add("followups", [])
	if entries.size() >= LIMIT: return
	p.noted_visit = true
	var doctor := str(worker.name) if worker and worker.has("name") else ""
	entries.append({"name": p.name, "sex": p.sex, "look_id": int(p.get("look_id", p.id)), "look_case": str(p.get("look_case", p.dis)),
		"disease": p.dis, "trait": str(p.get("pat_trait", "")), "doctor": doctor, "doctor_id": int(worker.id) if worker and worker.has("id") else -1,
		"due": int(sim.S.day) + (9 if satisfied else 6), "expires": int(sim.S.day) + 65, "satisfied": satisfied, "relative": satisfied and int(p.id) % 2 == 0})

static func on_day(sim) -> void:
	if sim.S.day < int(sim.S.get("next_followup", 0)): return
	var entries: Array = sim.S.get("followups", [])
	for entry in entries.duplicate():
		if sim.S.day >= entry.expires:
			entries.erase(entry)
			continue
		if sim.S.day < entry.due: continue
		var cure: String = sim.D.dis[entry.disease].cure
		var active: Array = sim.rooms_of(cure).filter(func(room):
			return room.queue.size() <= 2 and sim.staffReady(room))
		if active.is_empty(): continue
		# One follow-up per period, without accelerating the ordinary spawn timer.
		entries.erase(entry)
		sim.S.next_followup = int(sim.S.day) + 7
		_return_visit(sim, entry, cure, active)
		return

static func _return_visit(sim, entry: Dictionary, cure: String, active: Array) -> void:
	var p: Dictionary = sim.spawn_special_patient()
	p.dis = entry.disease
	p.need = cure
	p.known = true
	p.cert = .93
	p.wcDone = true
	p.noted_visit = true
	p.followup = true
	p.erase("masked_orig")
	p.erase("masked_into")
	if entry.relative:
		p.look_case = p.dis
		p.recommended_by = entry.name
		p.story_line = "Меня к вам отправили по рекомендации."
		Sim.Stories.note(sim, p, "Повторное обращение семьи · рекомендация %s" % entry.name)
	else:
		p.name = entry.name
		p.sex = entry.sex
		p.look_case = entry.look_case
		p.look_id = entry.look_id
		if not str(entry.trait).is_empty(): p.pat_trait = entry.trait
		p.pat = 100.0 if entry.satisfied else 82.0
		p.story_line = "Теперь я знаю, куда идти." if entry.satisfied else "В прошлый раз я ушёл из очереди."
		Sim.Stories.note(sim, p, "Вернулся на осмотр" if entry.satisfied else "Вернулся, когда заработал нужный кабинет")
	for room in active:
		if room.staff == entry.doctor_id:
			p.dispatch_room = room.id
			p.preferred_staff = entry.doctor
			break
	sim.S.followup_visits = int(sim.S.get("followup_visits", 0)) + 1
	sim.msg("%s · %s" % [p.name, str(p.story_line)])

static func valid_state(s: Dictionary, data: Dictionary) -> bool:
	var entries = s.get("followups", [])
	if not entries is Array or entries.size() > LIMIT: return false
	for entry in entries:
		if not entry is Dictionary or not data.dis.has(entry.get("disease")) or not entry.get("satisfied") is bool or not entry.get("relative") is bool: return false
		for key in ["name", "sex", "look_case", "trait", "doctor"]:
			if not entry.get(key) is String: return false
		for key in ["look_id", "doctor_id", "due", "expires"]:
			var number = entry.get(key)
			if not (number is int or number is float) or not is_finite(float(number)): return false
	return true
