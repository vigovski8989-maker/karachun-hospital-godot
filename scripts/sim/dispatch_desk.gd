extends RefCounted

static func register(sim) -> void:
	var staff: Dictionary = sim.D.staff.receptionist.duplicate(true)
	staff.name = "Диспетчер"
	staff.base = 520
	sim.D.staff.dispatcher = staff
	var room: Dictionary = sim.D.rooms.reception.duplicate(true)
	room.merge({"name": "Диспетчерская", "staff": "dispatcher", "cost": 3800, "passive": true,
		"desc": "Диспетчер следит за очередями, координирует переводы и сообщает о свободных постах и задержках по громкой связи."}, true)
	room.layout.items = [
		{"k": "recdesk", "c": 0, "r": 1}, {"k": "chair_office", "c": 0, "r": 0, "soft": true, "dir": 1},
		{"k": "cabinet", "c": 4, "r": 0}, {"k": "noticeboard", "c": 3, "r": 0, "soft": true, "dir": 1},
		{"k": "plant", "c": 4, "r": 2, "soft": true}]
	sim.D.rooms.dispatch = room
	for level in sim.D.levels.slice(2): level.rooms.append("dispatch")

static func accepts_ambulance(sim) -> bool:
	if sim.S.lv == 2 and sim.S.rep >= 350 and not sim.S.get("first_trauma"): return true
	return sim.rand() < ambulance_trust(sim)

static func ambulance_trust(sim) -> float:
	var trust := lerpf(.10, .96, smoothstep(120.0, 850.0, float(sim.S.rep)))
	return clampf(trust + (float(sim.S.get("transfer_trust", 50)) - 50.0) * .002, .08, .98)

static func patience_factor(sim, p: Dictionary) -> float:
	if p.state != "queue" or p.get("dispatched_until", 0.0) < sim.S.t: return 1.0
	return float(p.get("dispatch_patience", 1.0))

static func _incident(key: String, priority: int, kind: String, target: int, title: String, detail: String, clip: String) -> Dictionary:
	return {"key": key, "priority": priority, "kind": kind, "target": target, "title": title, "detail": detail, "clip": clip}

static func incidents(sim) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var vehicle = sim.S.get("ambulance")
	if vehicle and vehicle.phase != "departure":
		result.append(_incident("ambulance", 95, "intake", int(vehicle.get("intake", -1)) if vehicle.get("intake") != null else -1,
			"Скорая у приёмного" if vehicle.phase == "unload" else "Скорая в пути",
			"Дежурная бригада и санитар нужны у отдельного входа.", "ambulance"))
	var trip = sim.S.get("partner_trip")
	if trip and trip.phase != "departure":
		result.append(_incident("partner_trip:%d" % int(trip.patient), 63, "partner_active", int(trip.patient),
			"Перевозка в соседнюю больницу", str(trip.clinic), "partner" if trip.phase == "approach" else ""))
	if sim.S.get("power_outage"):
		result.append(_incident("power", 85, "power", -1, "Авария электросети", "Аппараты работают медленнее. Вызовите завхоза к щитку.", "power"))
	var toilets: Array = sim.S.rooms.filter(func(room): return room.type == "toilet" and room.get("dirty"))
	if not toilets.is_empty():
		var room: Dictionary = toilets[0]
		var parent: int = room.par if room.get("par") else room.id
		result.append(_incident("toilet_cleanup", 63, "toilet_cleanup", parent, "Туалеты закрыты на уборку",
			"Грязных кабинок %d. Завхоз или свободный санитар наведёт порядок после выхода посетителей." % toilets.size(), ""))
	var messes: Array = sim.S.litter.filter(func(entry): return int(entry.get("v", 0)) > 0)
	if not messes.is_empty() or sim.S.litter.size() >= 5:
		var mess: Dictionary = messes[0] if not messes.is_empty() else sim.S.litter[0]
		var tile := roundi(mess.y) * int(sim.S.w) + roundi(mess.x)
		result.append(_incident("hall_cleanup", 48, "hall_cleanup", tile, "Коридору нужна уборка",
			"Загрязнений на полу %d. Грязь ускоряет потерю терпения в очереди." % sim.S.litter.size(), ""))
	for p in sim.S.pats:
		if p.state in ["seek", "queue", "stretcher"] and p.get("known") and p.need != Sim.Partner.NEED:
			var offer := Sim.Partner.quote(sim, p)
			if not offer.is_empty() and offer.reason == "":
				result.append(_incident("partner:%d" % p.id, 65, "partner", p.id, p.name + " · доступен перевод", str(offer.clinic), ""))
		if p.state == "crisis" and p.get("crisis_staff") == null:
			result.append(_incident("crisis:%d" % p.id, 88, "crisis", p.id, p.name + " · нужен санитар",
				"Пациенту нужно сопровождение в спокойное место.", "crisis"))
		if not p.get("transport") or p.state == "ambulance_walkout": continue
		var ride: Dictionary = p.transport
		var dead: bool = p.state == "dead"
		var room = Sim.Transport.destination(sim, p) if not ride.moving else sim.room_by_id(ride.get("target"))
		var detail := "Куда · %s" % sim.drm(p.need).name
		var clip := "morgue" if dead else "transfer"
		var priority := 43 if dead else 94 - roundi(clampf(float(p.health), 0, 100) * .45)
		if not dead and ride.get("outside", false): priority = maxi(priority, 84)
		if room == null:
			detail += " · нет места" if dead and sim.first_room("morgue") else " · нужен кабинет"
		elif ride.carrier != null:
			var carrier = sim.staff_by_id(ride.carrier)
			if carrier: detail += " · %s" % carrier.name
		elif ride.unload < Sim.Transport.UNLOAD_TIME:
			detail += " · идёт разгрузка"
		else:
			detail += " · ждёт санитара"
		if ride.get("priority"): detail += " · приоритет"
		if not dead: detail += " · здоровье %d%%" % clampi(roundi(p.health), 0, 100)
		if ride.carrier != null or ride.unload < Sim.Transport.UNLOAD_TIME or (room == null and dead): clip = ""
		result.append(_incident("transport:%d" % p.id, priority if ride.carrier == null else 12, "transport",
			p.id, ("Перевозка · " if ride.moving else "Ожидает перевода · ") + p.name, detail, clip))
	if sim.S.get("epi"):
		var patients: Array = sim.S.pats.filter(func(p): return p.get("inf") and p.state not in ["dead", "leave"])
		if not patients.is_empty():
			result.append(_incident("isolation", 86, "isolation", int(patients[0].id), "Заразные пациенты",
				"Нужно изолировать или вакцинировать. Пациентов с признаками инфекции %d." % patients.size(), "isolation"))
	for room in sim.S.rooms:
		if room.get("par") or not sim.drm(room.type).get("staff"): continue
		var group: Array = sim.v25Group(room)
		var waiting := 0
		for slot in group: waiting += slot.queue.size() - int(slot.queue.has(slot.busy))
		if waiting <= 0: continue
		var name: String = sim.drm(room.type).name
		var fault := _room_fault(sim, room, group)
		var kind: String = fault.get("kind", "queue")
		if fault.is_empty() and waiting < 3: continue
		result.append(_incident("%s:%d" % [kind, room.id], int(fault.get("rank", 12)) + mini(waiting, 12),
			kind, int(fault.get("target", room.id)), name, "%s · ждут %d" % [fault.get("detail", "Очередь"), waiting],
			str(fault.get("clip", "queue"))))
	result.sort_custom(func(a, b): return a.priority > b.priority if a.priority != b.priority else a.key < b.key)
	return result

static func _room_fault(sim, room, group: Array) -> Dictionary:
	if sim.drm(room.type).get("machine") and group.all(func(slot): return slot.cond <= 20):
		return {"kind": "repair", "rank": 59, "clip": "repair", "detail": "Аппарат остановлен"}
	if Sim.Theatre.is_operating(room.type):
		if not sim.first_room("icu") and not sim.first_room("ward"):
			return {"kind": "recovery", "rank": 62, "clip": "recovery", "detail": "Нет отделения для восстановления"}
		for post in Sim.Theatre.posts(sim, room):
			if sim.staff_by_id(post.staff) == null:
				return {"kind": "post", "target": post.id, "rank": 63, "clip": room.type, "detail": "Нужен %s" % str(sim.drm(post.type).name).to_lower()}
		var patient = sim.pat_by_id(group[0].queue.front()) if not group[0].queue.is_empty() else null
		if patient and room.busy != patient.id and not Sim.Beds.available(sim, room, float(patient.health)):
			return {"kind": "recovery", "rank": 62, "clip": "recovery", "detail": "Нет готовой койки для брони после операции"}
	if room.type == "intake":
		var doctor = sim.room_by_id(room.get("doctor_post"))
		if doctor and sim.staff_by_id(doctor.staff) == null:
			return {"kind": "post", "target": doctor.id, "rank": 67, "clip": "intake", "detail": "Нужен дежурный врач"}
	if group.all(func(slot): return sim.treatment_staff(slot) == null):
		return {"kind": "post", "target": room.id, "rank": 46, "clip": room.type, "detail": "Свободный пост"}
	if Sim.Duty.enabled(sim) and Sim.Duty.night(sim) and group.all(func(slot):
		var employee = sim.treatment_staff(slot)
		return employee == null or employee.state in Sim.Duty.STATES):
		return {"kind": "night_post", "target": room.id, "rank": 56, "clip": room.type, "detail": "Нет сотрудника на ночной смене"}
	return {}

static func tick(sim) -> void:
	if sim.S.t < float(sim.S.get("dispatch_next", 0)): return
	sim.S.dispatch_next = sim.S.t + 1.0
	var desk = sim.first_room("dispatch")
	var active := incidents(sim)
	Sim.City.review(sim, active)
	if not desk or not sim.staffReady(desk): return
	var dispatcher: Dictionary = sim.staff_by_id(desk.staff)
	var announced: Dictionary = sim.S.get_or_add("dispatch_announced", {})
	var remaining := {}
	for issue in active: remaining[issue.key] = true
	for key in announced.keys():
		if remaining.has(key): continue
		announced.erase(key)
		sim.events.append(["voice_pa_resolved", key])
	var ready_at: float = sim.S.get("dispatch_ready_at", 0.0)
	for issue in active:
		if issue.clip == "" or announced.has(issue.key): continue
		if sim.S.t < ready_at and (issue.priority < 82 or issue.priority <= int(sim.S.get("dispatch_last_urgency", 0))): continue
		announced[issue.key] = true
		_announce(sim, dispatcher, issue)
		return

static func _announce(sim, dispatcher: Dictionary, issue: Dictionary) -> void:
	var skill: float = dispatcher.skill
	if issue.kind in ["post", "queue", "night_post"]:
		var original = sim.room_by_id(issue.target)
		if original and original.get("par"): original = sim.room_by_id(original.par)
		if original: _manage_queue(sim, dispatcher, original)
	dispatcher.calls = int(dispatcher.get("calls", 0)) + 1
	dispatcher.fat = minf(100.0, float(dispatcher.fat) + 1.2)
	sim.gainXp(dispatcher, .95)
	sim.S.last_dispatch = "%s. %s" % [issue.title, issue.detail]
	sim.S.last_radio = sim.S.last_dispatch
	sim.S.radio_until = sim.S.t + 8.5
	sim.S.dispatch_ready_at = sim.S.t + lerpf(17.0, 8.0, skill / 100.0)
	sim.S.dispatch_last_urgency = issue.priority
	sim.events.append(["voice_pa", issue.duplicate()])
	sim.msg("📻 " + sim.S.last_radio, issue.priority >= 82, "dispatch")

static func _manage_queue(sim, dispatcher: Dictionary, destination: Dictionary) -> void:
	var skill: float = dispatcher.skill
	var alternate = _less_busy_room(sim, destination)
	var addressed := 0
	for id in destination.queue.duplicate():
		var p = sim.pat_by_id(id)
		if not p or p.state != "queue": continue
		if alternate and not p.get("postop") and p.need != "intake" and not p.get("emg") and not p.get("organ"):
			Sim.Expansion.route(sim, p, str(alternate.type))
			p.dispatch_room = alternate.id
			dispatcher.redirected = int(dispatcher.get("redirected", 0)) + 1
			alternate = null
		p.dispatched_until = sim.S.t + 17.0
		p.dispatch_patience = lerpf(.95, .72, skill / 100.0)
		addressed += 1
		if addressed >= 2 + int(skill / 25.0): break

static func _less_busy_room(sim, original):
	var preferred = null
	for room in sim.rooms_of(original.type):
		if room.id == original.id or not sim.staffReady(room) or room.queue.size() + 2 >= original.queue.size(): continue
		if not preferred or room.queue.size() < preferred.queue.size(): preferred = room
	return preferred
