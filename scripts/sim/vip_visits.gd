class_name VipVisits
extends RefCounted

# Live VIP / Sanitary Inspector / Mayor / Celebrity tours (Priority 4.1):
# Guests walk inside built rooms with a clipboard, inspect toilets, staffroom, machines & queues,
# speak 3D observations above their head, and issue a Polaroid inspection report.

const PERSONAS := {
	"inspector": {
		"title": "Инспектор Минздрава",
		"people": [["Аркадий Стерильный", 1], ["Тамара Ревизорова", 4], ["Борис Санпинов", 3]],
		"role": "doctor",
		"quote_good": "Стерильность на зависть столице! Даже бахилы выстроены по линейке.",
		"quote_mid": "Есть мелкие недочёты в коридорах, но в целом больница держит марку.",
		"quote_bad": "Антисанитария и нервные очереди! Срочно наведите порядок в отделениях!",
	},
	"mayor": {
		"title": "Мэр города",
		"people": [["Виктор Ленточкин", 2], ["Олег Градостроилов", 4], ["Ирина Бюджетная", 1]],
		"role": "dispatcher",
		"quote_good": "Образцовая клиника! Город выделяет дополнительный грант на развитие.",
		"quote_mid": "Горожане благодарят за приём, хотя очереди стоит разгрузить.",
		"quote_bad": "Жители жалуются на задержки и тесноту — ждём исправлений!",
	},
	"celebrity": {
		"title": "Звезда «Карачун-Грама»",
		"people": [["Жанна Блеск", 3], ["Антон Прайм-Тайм", 4], ["Кира Люкс", 2]],
		"role": "receptionist",
		"quote_good": "Какой интерьер и забота! Выкладываю серию сторис с 5 звёздами!",
		"quote_mid": "Уютно, но паре кабинетов не помешают растения и декор.",
		"quote_bad": "Скучно и душно, подписчикам такое не порекомендуешь!",
	},
}


static func pick_persona(sim, forced := "") -> String:
	if forced != "" and PERSONAS.has(forced):
		return forced
	var lv: int = int(sim.S.get("lv", 0))
	if lv in [6, 9]:
		return "inspector"
	if lv in [7, 10]:
		return "celebrity"
	var order: Array[String] = ["inspector", "mayor", "celebrity"]
	return order[posmod(int(sim.S.get("day", 0)) + lv, order.size())]


static func _room_inspection_point(sim, r: Dictionary, tryst_active: bool) -> Dictionary:
	var door_out: Dictionary = sim.doorOut(r)
	if str(r.get("type", "")) == "staffroom" and tryst_active:
		return {"x": int(door_out.x), "y": int(door_out.y), "rid": int(r.id), "kind": str(r.type)}
	var din: Dictionary = sim.doorInner(r)
	var ix: int = int(din.x)
	var iy: int = int(din.y)
	if sim.walk(ix, iy):
		return {"x": ix, "y": iy, "rid": int(r.id), "kind": str(r.type)}
	var inner: Dictionary = sim.inner(r)
	for yy in range(int(inner.y), int(inner.y) + int(inner.h)):
		for xx in range(int(inner.x), int(inner.x) + int(inner.w)):
			if sim.walk(xx, yy):
				return {"x": xx, "y": yy, "rid": int(r.id), "kind": str(r.type)}
	return {"x": int(door_out.x), "y": int(door_out.y), "rid": int(r.id), "kind": str(r.type)}


static func spawn(sim, forced_persona := "") -> Dictionary:
	if sim.S.get("vip") != null:
		return {}
	var persona_id: String = pick_persona(sim, forced_persona)
	var pdef: Dictionary = PERSONAS[persona_id]
	var people: Array = pdef.people
	var person: Array = people[posmod(int(sim.S.get("day", 0)) + int(sim.S.get("lv", 0)), people.size())]
	var chosen_name: String = person[0]
	var variant: int = person[1]

	var p: Dictionary = sim.spawn_special_patient()
	p.vip = true
	p.name = chosen_name
	p.sex = StaffProfiles.variant_sex(str(pdef.role), variant)
	p.vip_look_role = str(pdef.role)
	p.vip_look_variant = variant
	p.state = "vip"
	p.pat = 100.0
	p.health = 100.0
	p.wcDone = true
	p.vip_pause = 0.0
	p.vip_persona = persona_id

	var route: Array = []
	var used_ids: Dictionary = {}
	var wc = sim.first_room("toilet")
	if wc != null:
		used_ids[int(wc.id)] = true
		route.append(_room_inspection_point(sim, wc, false))
	var sr = sim.first_room("staffroom")
	if sr != null:
		used_ids[int(sr.id)] = true
		route.append(_room_inspection_point(sim, sr, TraitBehaviors.is_tryst_in_room(sim, int(sr.id))))

	var other_rooms: Array = []
	for r in sim.S.rooms:
		if r.get("par") != null or used_ids.has(int(r.id)):
			continue
		other_rooms.append(r)
	other_rooms.sort_custom(func(a, b):
		var origin: Dictionary = route[-1] if not route.is_empty() else sim.S.ent
		var da: float = absf(float(a.door.x) - origin.x) + absf(float(a.door.y) - origin.y)
		var db: float = absf(float(b.door.x) - origin.x) + absf(float(b.door.y) - origin.y)
		return da < db if not is_equal_approx(da, db) else int(a.id) < int(b.id))
	for r in other_rooms.slice(0, maxi(1, 5 - route.size())):
		route.append(_room_inspection_point(sim, r, false))

	if route.is_empty():
		var ent_x: int = int(sim.S.ent.x)
		var ent_y: int = maxi(1, int(sim.S.ent.y) - 3)
		route.append({"x": ent_x, "y": ent_y, "rid": -1, "kind": "hall"})

	p.vt = route
	sim.S.vip = {
		"id": int(p.id),
		"deaths0": int(sim.S.deaths),
		"cured0": int(sim.S.cured),
		"litter": 0,
		"n": 0,
		"q": 0,
		"score_delta": 0,
		"persona": persona_id,
		"name": chosen_name,
		"title": str(pdef.title),
		"role": str(pdef.role),
		"variant": variant,
		"notes": [],
	}
	sim.S.mt.vip = -1
	TraitBehaviors.set_bubble(p, "📋 Начинаю обход больницы!", float(sim.S.get("t", 0.0)), 3.2)
	sim.msg("🎩 %s %s прибыл в больницу с инспекцией!" % [str(pdef.title), chosen_name], true)
	return p


static func invite_vip(sim, forced_persona := "") -> bool:
	if sim.S.get("vip") != null:
		sim.msg("Проверка уже идёт!")
		return false
	if sim.S.rooms.size() < 2:
		sim.msg("Постройте хотя бы 2 кабинета перед приглашением инспекции.")
		return false
	var last_day: int = int(sim.S.get("vip_invite_day", -99))
	if int(sim.S.day) - last_day < 10:
		var wait_d: int = 10 - (int(sim.S.day) - last_day)
		sim.msg("🎩 Следующий визит VIP можно пригласить через %d дн." % wait_d)
		return false
	sim.S.vip_invite_day = int(sim.S.day)
	var guest := spawn(sim, forced_persona)
	return not guest.is_empty()


static func update(sim, p: Dictionary, dt: float) -> void:
	var v = sim.S.get("vip")
	if not (v is Dictionary):
		p.vip = false
		sim.leave(p, "🎩", 0)
		return
	var now: float = float(sim.S.get("t", 0.0))
	TraitBehaviors.clear_expired_bubble(p, now)
	var pause_left: float = float(p.get("vip_pause", 0.0))
	if pause_left > 0.0:
		p.vip_pause = maxf(0.0, pause_left - dt)
		return
	if p.path.is_empty():
		if p.has("_vip_next_stop"):
			var pending: Dictionary = p._vip_next_stop
			if roundi(p.x) == int(pending.x) and roundi(p.y) == int(pending.y):
				_inspect_stop(sim, p, pending)
				p.erase("_vip_next_stop")
				p.vip_pause = 2.1
				return
			# Paths are deliberately discarded on save load. Resume the same stop.
			if sim.goTo(p, pending.x, pending.y): return
			p.erase("_vip_next_stop")
		var stops: Array = p.get("vt", [])
		if not stops.is_empty():
			var stop = stops.pop_front()
			var tx: int
			var ty: int
			var rid: int = -1
			var rkind: String = "hall"
			if stop is Dictionary:
				tx = int(stop.get("x", sim.S.ent.x))
				ty = int(stop.get("y", sim.S.ent.y))
				rid = int(stop.get("rid", -1))
				rkind = str(stop.get("kind", "hall"))
			elif stop is Array and stop.size() >= 2:
				tx = int(stop[0]); ty = int(stop[1])
			else:
				tx = int(sim.S.ent.x); ty = int(sim.S.ent.y)
			p._vip_next_stop = {"rid": rid, "kind": rkind, "x": tx, "y": ty}
			if not sim.goTo(p, tx, ty):
				p.erase("_vip_next_stop")
				return
		else:
			finish_tour(sim, p)
			sim.leave(p, "🎩", 0)
			return
	if sim.move(p, dt):
		if p.has("_vip_next_stop"):
			_inspect_stop(sim, p, p._vip_next_stop)
			p.erase("_vip_next_stop")
			p.vip_pause = 2.1


static func _inspect_stop(sim, p: Dictionary, stop: Dictionary) -> void:
	var v = sim.S.get("vip")
	if not (v is Dictionary):
		return
	var now: float = float(sim.S.get("t", 0.0))
	v.litter = int(v.get("litter", 0)) + sim.S.litter.size()
	v.n = int(v.get("n", 0)) + 1
	var total_q := 0
	for rm in sim.S.rooms:
		total_q += rm.queue.size()
	v.q = int(v.get("q", 0)) + total_q

	var rid: int = int(stop.get("rid", -1))
	var r = sim.room_by_id(rid) if rid > 0 else sim.roomAt(int(stop.get("x", -1)), int(stop.get("y", -1)))
	var notes: Array = v.get("notes", [])
	var rname: String = str(sim.drm(str(r.type)).name) if r != null else "Холл клиники"
	var delta := 0
	var line := "📋 Заглянул в «%s» — осматриваю порядок." % rname

	if r != null:
		# Face room center visually
		var cx: float = float(r.x) + float(r.w) * 0.5
		var cy: float = float(r.y) + float(r.h) * 0.5
		var dx: float = cx - float(p.x)
		var dy: float = cy - float(p.y)
		if absf(dx) > absf(dy):
			p.dir = 0 if dx > 0.0 else 2
		else:
			p.dir = 1 if dy > 0.0 else 3

		var rtype: String = str(r.type)
		var persona_id: String = str(v.get("persona", "inspector"))
		if rtype == "toilet":
			var dirty_cnt := 0
			var max_soil := 0
			for st_wc in sim.v25Group(r):
				max_soil = maxi(max_soil, Sim.Hygiene.soil(st_wc))
				if st_wc.get("dirty"):
					dirty_cnt += 1
			if dirty_cnt > 0 or max_soil >= 65:
				delta = -12
				line = "🤢 В туалете грязно и не убрано!"
			else:
				delta = 9
				line = "✨ Санузел блестит — чистота образцовая!"
		elif rtype == "staffroom":
			if TraitBehaviors.is_tryst_in_room(sim, int(r.id)):
				delta = 4 if persona_id == "celebrity" else -6
				line = "😳 В ординаторской что-то очень… романтичное!"
			elif RoomAddons.count_in_room(sim, r, "extra_coffee") > 0 or RoomAddons.count_in_room(sim, r, "extra_sofa") > 0 or RoomAddons.count_in_room(sim, r, "water_cooler") > 0:
				delta = 8
				line = "☕ Отличная комната отдыха с кофе и уютом!"
			else:
				delta = 3
				line = "🛋 Персонал отдыхает по расписанию."
		else:
			var broken_or_worn: bool = sim.drm(rtype).get("machine") != null and float(r.get("cond", 100.0)) < 45.0
			var jammed: bool = r.queue.size() >= 4
			var tier: int = TycoonSystems.room_tier(r)
			var c_add: float = RoomAddons.comfort_bonus(sim, r)
			if broken_or_worn:
				delta = -10
				line = "🔧 В «%s» аппарат изношен до %d%%!" % [rname, int(round(float(r.get("cond", 100.0))))]
			elif jammed:
				delta = -8
				line = "😠 В «%s» собралась большая очередь (%d)!" % [rname, r.queue.size()]
			elif tier >= 1 or c_add >= 1.5:
				delta = 9
				line = "⭐ Впечатлён престижем и декором «%s»!" % rname
			else:
				delta = 4
				line = "👍 «%s» работает чётко и спокойно." % rname

	v.score_delta = int(v.get("score_delta", 0)) + delta
	TraitBehaviors.set_bubble(p, line, now, 3.3)
	if notes.size() < 6:
		notes.append({"room": rname, "delta": delta, "text": line})
		v.notes = notes


static func finish_tour(sim, _p: Dictionary = {}) -> Dictionary:
	var v = sim.S.get("vip")
	if not (v is Dictionary):
		return {}
	var persona_id: String = str(v.get("persona", "inspector"))
	var pdef: Dictionary = PERSONAS.get(persona_id, PERSONAS["inspector"])
	var n: float = maxf(1.0, float(v.get("n", 1)))
	var lit: float = float(v.get("litter", 0)) / n
	var q_avg: float = float(v.get("q", 0)) / n / maxf(1.0, float(sim.S.rooms.size()))
	var dd: int = int(sim.S.deaths) - int(v.get("deaths0", 0))
	var comf: int = 0
	for it in sim.S.items:
		if sim.gnum(sim.D.items.get(str(it.type), {}), "comfort"):
			comf += 1

	var raw_score: float = 68.0 + float(v.get("score_delta", 0)) - lit * 3.5 - q_avg * 20.0 - float(dd) * 18.0 + minf(12.0, float(comf) * 2.0) + (float(sim.S.rep) - 500.0) / 35.0
	var score: int = clampi(roundi(raw_score), 0, 100)
	var bonus: int = 0
	var fine: int = 0
	var pr_days: int = 0
	if score >= 60:
		var k: float = 110.0 if persona_id == "mayor" else 95.0
		bonus = roundi(float(score) * k / 50.0) * 50
		sim.cash("grants", float(bonus))
		sim.change_reputation(float(score - 48) * 0.55, "inspection")
		if persona_id == "celebrity":
			pr_days = 5
			sim.S.pr_until = maxf(float(sim.S.get("pr_until", 0.0)), float(sim.S.get("t", 0.0)) + sim.DAY * float(pr_days))
			TycoonSystems._push_post(sim, "⭐ " + str(v.get("name", "Звезда")), "Провела ревизию в клинике «%s»: %d/100! Рекомендую всем подписчикам!" % [Wave3Systems.hospital_name(sim), score], 5)
	elif persona_id == "inspector" and score < 45:
		fine = 900
		sim.cash("fines", -float(fine))
		sim.change_reputation(-12.0, "inspection")
	else:
		sim.change_reputation(float(score - 50) * 0.45, "inspection")

	var verdict_q: String = str(pdef.quote_good if score >= 75 else (pdef.quote_mid if score >= 50 else pdef.quote_bad))
	var report := {
		"persona": persona_id,
		"name": str(v.get("name", "VIP-гость")),
		"title": str(v.get("title", "Инспектор")),
		"role": str(v.get("role", "doctor")),
		"variant": int(v.get("variant", 1)),
		"score": score,
		"bonus": bonus,
		"fine": fine,
		"pr_days": pr_days,
		"quote": verdict_q,
		"notes": (v.get("notes", []) as Array).duplicate(true),
		"day": int(sim.S.get("day", 0)) + 1,
	}
	sim.S.last_vip_report = report
	var msg_line: String = "🎩 %s %s: оценка %d/100. " % [str(report.title), str(report.name), score]
	if bonus > 0:
		msg_line += "Грант +$%d!" % bonus
	elif fine > 0:
		msg_line += "Штраф −$%d!" % fine
	else:
		msg_line += "«%s»" % verdict_q
	sim.msg(msg_line, true)
	sim.events.append(["vip_report", report])
	sim.S.vip = null
	sim.S.mt.vip = int(sim.S.day) + sim.ri(16, 24)
	return report
