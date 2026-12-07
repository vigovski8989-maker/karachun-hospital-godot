extends RefCounted

const JOURNAL_LIMIT := 18

static func note(sim, p: Dictionary, wording: String) -> void:
	var history: Array = p.get_or_add("route_log", [])
	if not history.is_empty() and history.back().get("text") == wording: return
	history.append({"day": int(sim.S.day) + 1, "text": wording})
	if history.size() > JOURNAL_LIMIT: history.pop_front()

static func observe(sim, p: Dictionary) -> void:
	if not p.has("route_log"):
		note(sim, p, "Доставлен скорой" if p.get("ambulance") else "Поступил в больницу")
	if p.known and sim.D.dis.has(p.dis) and p.get("route_diagnosis") != p.dis:
		var changed := p.has("route_diagnosis")
		p.route_diagnosis = p.dis
		note(sim, p, ("Диагноз уточнён — " if changed else "Подтверждён диагноз — ") + str(sim.D.dis[p.dis].name))
	var signature := str(p.state, ":", p.need, ":", p.room)
	if p.get("route_signature", "") == signature: return
	p.route_signature = signature
	var department: String = sim.D.rooms.get(p.need, {}).get("name", "")
	match str(p.state):
		"queue":
			if department != "": note(sim, p, "Ожидает приёма · " + department)
		"treat":
			if department != "": note(sim, p, "Начат приём · " + department)
		"seek":
			if department != "": note(sim, p, "Направление · " + department)
		"stretcher":
			if department != "": note(sim, p, "Ожидает перевозки · " + department)
		"crisis": note(sim, p, "Ожидает помощи санитара")
		"dead": note(sim, p, "Лечение завершилось неудачно")
		"leave":
			var text := "Выписан после лечения" if p.get("healed") else "Ушёл из больницы"
			if p.get("story_guest"): text = "Ушёл после визита"
			note(sim, p, text)

static func postman_day(sim) -> void:
	if sim.S.lv != 0 or sim.S.get("sandbox"): return
	var story: Dictionary = sim.S.get("postman_story", {})
	match str(story.get("phase", "")):
		"waiting_to_thank":
			if sim.S.day < story.due: return
			story.phase = "thanking"
			var p := _visitor(sim, story.name, "pocketwinter")
			p.postman = true
			p.healed = true
			p.story_guest = true
			p.state = "story_visit"
			p.visit_left = 3.0
			p.route_log = story.first_route.duplicate(true)
			note(sim, p, "Визит 2 · пришёл поблагодарить")
			_send_to_entrance_hall(sim, p)
		"waiting_for_colleagues":
			if sim.S.day < story.due: return
			story.phase = "colleagues"
			var guide := _visitor(sim, story.name, "pocketwinter")
			guide.postman = true
			guide.healed = true
			guide.story_guest = true
			guide.state = "story_visit"
			guide.visit_left = 3.0
			guide.route_log = story.first_route.duplicate(true)
			note(sim, guide, "Визит 3 · привёл коллег")
			_send_to_entrance_hall(sim, guide)
			for i in 2:
				var colleague := _visitor(sim, "Коллега почтальона " + sim.pname(), "pocketwinter")
				colleague.need = "ward"
				colleague.known = true
				colleague.cert = .95
				colleague.postman_colleague = true
				colleague.look_case = ["receiptfall", "echo"][i]
			sim.msg("✉ Почтальон привёл двух коллег. В палате снова нужна помощь.", true)

static func treatment_done(sim, p: Dictionary) -> void:
	if not p.get("healed") or p.get("story_guest"): return
	if p.get("postman"):
		var story: Dictionary = sim.S.get_or_add("postman_story", {})
		if not story.is_empty(): return
		note(sim, p, "Выписан после первого визита")
		story.merge({"phase": "waiting_to_thank", "due": int(sim.S.day) + 3,
			"name": str(p.name), "first_route": p.route_log.duplicate(true)})
		sim.msg("✉ «Спасибо, теперь доставлю письма, пока они не замёрзли!»")
	elif p.get("postman_colleague"):
		var story: Dictionary = sim.S.get("postman_story", {})
		if story.get("phase") != "colleagues": return
		story.helped = int(story.get("helped", 0)) + 1
		if story.helped == 2:
			story.phase = "complete"
			sim.msg("✉ «Обход снова по расписанию!» Почтальон передал открытку от всей бригады.", true)
	elif int(p.id) % 6 == 0 and p.pat >= 55.0:
		var quips := {
			"moonboots": "Теперь до дома пешком. Без взлётной полосы.",
			"receiptfall": "Чек сохраню. Сегодня он всего один.",
			"rubberjoint": "Обещаю больше не проверять, как далеко поворачивается колено.",
			"pocketwinter": "Кажется, шарф наконец-то можно снять.",
		}
		if quips.has(p.dis): p.story_line = quips[p.dis]

static func _visitor(sim, title: String, disease: String) -> Dictionary:
	var p: Dictionary = sim.spawnPatient()
	p.name = title
	p.dis = disease
	p.look_case = disease
	p.wcDone = true
	p.erase("masked_orig")
	p.erase("masked_into")
	return p

static func _send_to_entrance_hall(sim, p: Dictionary) -> void:
	var entrance: Dictionary = sim.S.ent
	var front = sim.first_room("reception")
	var target: Dictionary = sim.doorOut(front) if front else {"x": entrance.x, "y": entrance.y - 2}
	sim.goTo(p, target.x, target.y)

static func visit_tick(sim, p: Dictionary, dt: float) -> void:
	if not p.path.is_empty() and not sim.move(p, dt): return
	if not p.get("visit_spoken"):
		p.visit_spoken = true
		var story: Dictionary = sim.S.get("postman_story", {})
		if story.get("phase") == "thanking":
			sim.msg("✉ «Спешил сказать спасибо. Теперь даже печать на конверте не мёрзнет!»", true)
			p.story_line = "Спасибо! Даже печать больше не мёрзнет."
		else:
			p.story_line = "Коллеги, шарфы приберегите для улицы."
	p.visit_left = float(p.get("visit_left", 0.0)) - dt
	if p.visit_left > 0.: return
	p.erase("story_line")
	var story: Dictionary = sim.S.get("postman_story", {})
	if story.get("phase") == "thanking":
		story.phase = "waiting_for_colleagues"
		story.due = int(sim.S.day) + 4
		note(sim, p, "Поблагодарил больницу")
		story.first_route = p.route_log.duplicate(true)
	sim.leave(p, "✉")

static func restore(sim) -> void:
	for p in sim.S.pats:
		if p.state == "story_visit" and not p.get("visit_spoken"):
			_send_to_entrance_hall(sim, p)

static func scene_tick(sim) -> void:
	var active: Dictionary = sim.S.get("hospital_scene", {})
	if not active.is_empty():
		if sim.S.t < active.until: return
		for id in active.ids:
			var actor = sim.staff_by_id(id)
			if actor == null: actor = sim.pat_by_id(id)
			if actor: actor.erase("story_line")
		sim.S.erase("hospital_scene")
	if sim.S.t < float(sim.S.get("scene_at", 52.0)): return
	sim.S.scene_at = sim.S.t + (2. if sim.S.get("ambulance") else 10.)
	var chief = sim.chiefOf()
	var intake = sim.first_room("intake")
	var nurse = sim.staff_by_id(intake.staff) if intake else null
	if sim.S.get("ambulance") and _near(chief, nurse) and not sim.S.get("scene_stretcher"):
		sim.S.scene_stretcher = true
		_scene(sim, chief, nurse, "Позвольте открыть заседание…", "Лучше дверь для каталки.")
		return
	var office = sim.first_room("accounting")
	if not office: return
	for p in sim.S.pats:
		if p.dis != "receiptfall" or p.get("healed") or p.state != "queue" or p.get("receipt_scene"): continue
		if absf(p.x - office.door.x) + absf(p.y - office.door.y) > 4.: continue
		p.receipt_scene = true
		p.story_line = "Поймайте чек! На нём единственная печать."
		sim.msg("📎 Из бухгалтерии: «Печать в полёте не считается!»")
		sim.S.hospital_scene = {"ids": [p.id], "until": sim.S.t + 3.8}
		sim.S.scene_at = sim.S.t + 85.
		break

static func _near(a, b) -> bool:
	return (a != null and b != null and a.state == "work" and b.state == "work"
		and absf(a.x - b.x) + absf(a.y - b.y) <= 6.)

static func _scene(sim, a: Dictionary, b: Dictionary, first: String, second: String) -> void:
	a.story_line = first
	b.story_line = second
	sim.S.hospital_scene = {"ids": [a.id, b.id], "until": sim.S.t + 3.8}
	sim.S.scene_at = sim.S.t + 85.
