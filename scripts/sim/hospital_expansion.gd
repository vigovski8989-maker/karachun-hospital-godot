extends RefCounted

# Definitions reuse working layouts and unlock by campaign level. New illnesses
# enter the ordinary admission pool only once their treatment is available.
const DEPARTMENTS := {
	"intake": ["ward", 3, "Приёмное отделение", 3200, "#d5f4ef", "Поставьте у переднего фасада, дверью к подъезду для скорой. Медсестра принимает пациента, дежурный врач проводит осмотр и назначает отделение."],
	"trauma": ["surgery", 1, "Травматология", 5400, "#ffe0c3", "Врач лечит «Резиновый вывих». Откройте приёмное отделение, чтобы принимать вызовы скорой."],
	"accounting": ["chief", 1, "Бухгалтерия", 2200, "#ede3ca", "Доходы и расходы по статьям, прошлый месяц и резерв на зарплаты и проценты."],
	"epidemiology": ["lab", 3, "Эпидемиологическое крыло", 4200, "#f1db93", "Медсестра в защитной форме принимает заразных пациентов в изоляторе. Во время вспышки здесь собирают образцы и разрабатывают Булькостоп. В карточке ближайшего туалета можно выделить его для крыла."],
	"acoustics": ["psych", 3, "Кабинет акустики", 4800, "#dfd4ed", "Хоровой шёпот лечат в тишине. Скамейка рядом с дверью сокращает потери терпения."],
	"neurosurgery": ["surgery", 4, "Нейрохирургия", 9400, "#d1e6ff", "Врач снимает «Узел мыслей». Если есть рентген, пациента сначала направят на снимок."],
	"sync": ["ward", 5, "Отделение синхронизации", 5700, "#d8e1f8", "Медсестра исправляет «Сдвиг на секунду». При двух пациентах в очереди парный режим ускоряет сеанс."],
	"crematorium": ["morgue", 6, "Крематорий", 5000, "#e1ddd8", "Санитар перевозит умерших из морга. Больница оплачивает обслуживание."],
	"colors": ["pharmacy", 6, "Цветовосстановление", 5500, "#f7d5e9", "Медсестра возвращает цвет одежде. В каждом кабинете шесть картриджей. Пополняйте запас за $350."],
}
const ILLNESSES := [
	{"id": "rubberjoint", "name": "Резиновый вывих", "desc": "Сустав гнётся, как резиновая трубка. Травматолог возвращает ему форму.", "cure": "trauma", "fee": 1800, "diff": .40, "color": "#f3a754", "icon": "🩹"},
	{"id": "thoughtknot", "name": "Узел мыслей", "desc": "Мысли сбились в клубок. Нейрохирург разбирает его по ниточке.", "cure": "neurosurgery", "fee": 3300, "diff": .58, "color": "#97b6ff", "icon": "🧵"},
	{"id": "choruswhisper", "name": "Хоровой шёпот", "desc": "Каждый шёпот повторяет невидимый хор. Пациенту легче ждать в тихом уголке.", "cure": "acoustics", "fee": 1750, "diff": .42, "color": "#ac8edd", "icon": "🎵"},
	{"id": "secondshift", "name": "Сдвиг на секунду", "desc": "Жесты повторяются с задержкой. Медсестра помогает синхронизироваться.", "cure": "sync", "fee": 2100, "diff": .46, "color": "#77bdd8", "icon": "⏱"},
	{"id": "monochrome", "name": "Монохром", "desc": "Одежда потеряла цвет. Цветовосстановление вернёт краски.", "cure": "colors", "fee": 2250, "diff": .42, "color": "#a2a6ac", "icon": "🎨"},
	{"id": "quarrelradio", "name": "Радио-спор", "desc": "Воображаемое радио спорит с пациентом. Долгое ожидание может вызвать вспышку, тогда санитар поможет успокоиться.", "cure": "psych", "fee": 1600, "diff": .40, "color": "#fda481", "icon": "⚡"},
]
const AMBULANCE_APPROACH := 6.0
const AMBULANCE_DEPARTURE := 4.0
const CARTRIDGES := 6
const REFILL := 350
const CREMATION_COST := 180

static func register(sim) -> void:
	for type in DEPARTMENTS:
		var entry: Array = DEPARTMENTS[type]
		var room: Dictionary = sim.D.rooms[entry[0]].duplicate(true)
		room.merge({"name": entry[2], "cost": entry[3], "color": entry[4], "desc": entry[5]}, true)
		if type == "accounting":
			room.passive = true
		elif type == "epidemiology":
			room.erase("diag")
			room.min = [5, 4]
			room.layout = {
				"items": [{"k": "tubes", "c": 0, "r": 0}, {"k": "sink", "c": 4, "r": 0},
					{"k": "cabinet", "c": 3, "r": 1}, {"k": "chair", "c": 1, "r": 3, "soft": true, "dir": 3},
					{"k": "chair", "c": 3, "r": 3, "soft": true, "dir": 3}, {"k": "chair", "c": 4, "r": 3, "soft": true, "dir": 3}],
				"spots": {"staff": {"c": 2, "r": 0, "pose": "stand", "face": "patient"},
					"patient": {"c": 2, "r": 2, "pose": "stand", "dir": 3},
					"observe_a": {"c": 1, "r": 3, "pose": "sit", "seat": "chair", "dir": 3},
					"observe_b": {"c": 3, "r": 3, "pose": "sit", "seat": "chair", "dir": 3},
					"observe_c": {"c": 4, "r": 3, "pose": "sit", "seat": "chair", "dir": 3}},
			}
		elif type == "intake":
			room.layout.spots.duty = {"c": 2, "r": 2, "pose": "stand", "face": "patient"}
		sim.D.rooms[type] = room
		for level in sim.D.levels.slice(entry[1] - 1):
			level.rooms.append(type)
	sim.D.rooms.icu.desc = "Реанимация стабилизирует тяжёлых пациентов и снижает риск ухудшения, пока на посту медсестра."
	sim.D.rooms.cardio.name = "Кардиология"
	sim.D.rooms.cardio.desc = "Кардиология лечит капризные сердца. Пациентов в тяжёлом состоянии сначала стабилизируют в реанимации."
	sim.D.rooms.psych.name = "Психиатрия"
	sim.D.rooms.psych.desc = "Психиатрия лечит вымышленные болезни беседой. При кризисе санитар помогает пациенту успокоиться."
	sim.D.rooms.intake_doctor = {"name": "Дежурный врач", "staff": "doctor", "cost": 0, "min": [4, 4], "passive": true, "color": "#d5f4ef"}
	var introduction: Dictionary = sim.D.levels[DEPARTMENTS.intake[1] - 1]
	introduction.intro += "\n\nНа этом уровне открывается приёмное отделение. Когда освоитесь, постройте его у фасада и наймите дежурного врача и медсестру. Первый вызов скорой поступит, когда приёмное и травматология заработают."
	for disease in ILLNESSES:
		var entry: Dictionary = disease.duplicate(true)
		sim.D.dis[entry.id] = entry
		sim.D.diseases.append(entry)

static func pick_case(sim, p) -> void:
	var eligible := []
	for illness in ILLNESSES:
		if sim.first_room(illness.cure) == null: continue
		if illness.id == "quarrelradio" and (not sim.L().rooms.has("intake") or not sim.first_room("intake")): continue
		eligible.append(illness.id)
	if not eligible.is_empty() and sim.rand() < .23: p.dis = sim.pick_arrival_disease(eligible, int(p.id))

static func postman_visit(sim) -> void:
	if sim.S.lv != 0 or sim.S.day < 8 or sim.S.get("postman_called"): return
	var ward = sim.first_room("ward")
	if not ward or not sim.staffReady(ward): return
	sim.S.postman_called = true
	var p: Dictionary = sim.spawnPatient()
	p.dis = "pocketwinter"
	p.look_case = p.dis
	p.postman = true
	StaffProfiles.sync_patient_gender(p)
	p.name = "Почтальон " + p.name
	sim.msg("✉ Почтальон замёрз на обходе и пришёл на приём.")

static func book_ambulance(sim, dispatch_case := "", check_capacity := false) -> void:
	if sim.S.em or sim.S.get("ambulance") or sim.S.get("partner_trip"): return
	var eligible := []
	if sim.first_room("trauma"):
		eligible.append("rubberjoint")
	for disease in sim.L().diseases:
		var cure: String = sim.D.dis[disease].cure
		if cure != "transplant" and sim.first_room(cure): eligible.append(disease)
	if check_capacity:
		eligible = eligible.filter(func(disease):
			var rooms: Array = sim.rooms_of(sim.D.dis[disease].cure)
			return rooms.any(func(room): return sim.staffReady(room) and room.queue.size() <= 2))
	if eligible.is_empty():
		sim.S.mt.em = sim.S.day + 4
		return
	var disease: String = "rubberjoint" if eligible.has("rubberjoint") and not sim.S.get("first_trauma") else sim.pick(eligible)
	if dispatch_case in eligible: disease = dispatch_case
	var n := 3
	var intake = preferred_intake(sim)
	sim.S.ambulance = {"phase": "approach", "time": 0.0, "disease": disease, "remaining": n,
		"gate_x": gate_for_room(sim, intake), "intake": int(intake.id) if intake else null}
	sim.S.em = {"dis": disease, "ids": [], "n": n, "cured": 0, "until": sim.S.day + 20, "bonus": n * sim.D.dis[disease].fee}
	sim.msg("🚑 Скорая в пути. Подготовьте дежурную бригаду и свободного санитара для носилок.", true, "intake")
	sim.snd("pa")

static func ambulance_tick(sim, dt: float) -> void:
	var a = sim.S.get("ambulance")
	if a == null: return
	a.time += dt
	match a.phase:
		"approach":
			if a.time < AMBULANCE_APPROACH: return
			a.phase = "unload"
			a.time = 0.0
		"unload":
			if a.time < .8: return
			a.time = 0.0
			var p: Dictionary = sim.spawnPatient()
			p.dzInit = null
			p.dis = a.disease
			p.wcDone = true
			p.emg = true
			p.ambulance = true
			var intake = sim.room_by_id(a.get("intake")) if a.has("intake") else preferred_intake(sim)
			p.intake_room = intake.id if intake else null
			p.need = "intake" if intake else "gp"
			p.cert = .55
			if p.need == "intake": p.health = 38.0 if a.remaining == 3 else 82.0
			if a.remaining == 3:
				sim.S.em.until = sim.S.day + 20
				sim.msg("🚑 Скорая на месте. До окончания вызова 20 дней.", true, "intake")
			p.x = float(unload_x(sim))
			p.y = float(sim.S.h - 1)
			if a.remaining == 3:
				p.health = 38.0
				Sim.Transport.unload(p)
				sim.msg("🚑 Тяжёлый пациент на носилках у входа. Санитар должен доставить его к врачу.", true, "intake")
			else:
				Sim.Transport.unload(p, false)
			sim.S.em.ids.append(p.id)
			a.remaining -= 1
			if a.disease == "rubberjoint": sim.S.first_trauma = true
			if a.remaining <= 0:
				a.phase = "departure"
		"departure":
			if a.time >= AMBULANCE_DEPARTURE + 1.0: sim.S.ambulance = null

static func unload_x(sim) -> int:
	var vehicle = sim.S.get("ambulance")
	return int(vehicle.gate_x) if vehicle and vehicle.has("gate_x") else gate_for_room(sim, preferred_intake(sim))

static func preferred_intake(sim):
	var rooms: Array = sim.rooms_of("intake").filter(func(room): return not room.get("par"))
	for r in rooms:
		if sim.staffReady(r): return r
	return rooms[0] if not rooms.is_empty() else null

static func gate_for_room(sim, intake) -> int:
	if intake and intake.side == 0 and intake.door.y == sim.S.h - 2 and absi(int(intake.door.x) - int(sim.S.ent.x)) >= 4:
		return int(intake.door.x)
	for offset in [7, -7, 6, -6, 8, -8, 5, -5, 9, -9, 4, -4]:
		var x := int(sim.S.ent.x) + int(offset)
		if sim.walk(x, sim.S.h - 1): return x
	for x in int(sim.S.w):
		if x != sim.S.ent.x and sim.walk(x, sim.S.h - 1): return x
	return int(sim.S.ent.x)

static func ensure_intake_posts(sim) -> void:
	for room in sim.S.rooms.duplicate():
		if room.type != "intake" or room.get("par"): continue
		var post = sim.room_by_id(room.get("doctor_post"))
		if not post:
			var duty: Dictionary = room.sp.get("duty", {})
			if duty.is_empty(): duty = legacy_duty_spot(sim, room)
			if duty.is_empty(): continue
			post = {"id": sim.S.nid, "type": "intake_doctor", "x": room.x, "y": room.y,
				"w": room.w, "h": room.h, "side": room.side, "door": room.door.duplicate(),
				"par": room.id, "staff": null, "busy": null, "queue": [], "it": [],
				"sp": {"staff": duty}, "cost": 0, "cap": 1, "cond": 100, "uses": 0}
			sim.S.nid += 1
			sim.S.rooms.append(post)
			sim.invBlk()
		for slot in sim.v25Group(room): slot.doctor_post = post.id

static func legacy_duty_spot(sim, room) -> Dictionary:
	var reserved := {}
	for slot in sim.v25Group(room):
		for spot in slot.sp.values():
			reserved[Vector2i(spot.x, spot.y)] = true
	var door: Dictionary = sim.doorOut(room)
	var patient: Dictionary = sim.spotPatient(room)
	var best := {}
	var distance := INF
	for y in range(int(room.y) + 1, int(room.y + room.h) - 1):
		for x in range(int(room.x) + 1, int(room.x + room.w) - 1):
			if reserved.has(Vector2i(x, y)) or not sim.walk(x, y): continue
			var dist := absf(x - patient.x) + absf(y - patient.y)
			if dist >= distance or sim.path(door.x, door.y, x, y) == null: continue
			distance = dist
			var dx := float(patient.x - x)
			var dy := float(patient.y - y)
			var facing := (0 if dx > 0 else 2) if absf(dx) > absf(dy) else (1 if dy > 0 else 3)
			best = {"x": x, "y": y, "pose": "stand", "dir": facing}
	return best

static func route(sim, p, need: String) -> void:
	sim.unqueue(p)
	p.path = []
	p.wait = 0.0
	p.state = "seek"
	p.need = need
	p.thought = null

static func prepare_patient(sim, p) -> void:
	if p.state not in ["seek", "queue"]: return
	if p.get("healed") or p.get("vip") or p.get("postop"): return
	if p.need == "intake" and not sim.first_room("intake"):
		route(sim, p, "gp")
	if p.need == "icu" and not sim.first_room("icu"):
		route(sim, p, p.get("icu_return", "gp"))
	elif p.need == "epidemiology" and not sim.first_room("epidemiology"):
		route(sim, p, p.get("epi_return", "gp"))
	if p.get("neuro_scan") and p.need == "xray" and not sim.first_room("xray"):
		p.neuro_scan = false
		route(sim, p, "neurosurgery")
	if p.get("inf") and p.need not in ["intake", "icu", "epidemiology"]:
		var isolation = sim.first_room("epidemiology")
		if isolation and sim.staffReady(isolation):
			p.epi_return = p.need
			route(sim, p, "epidemiology")
	if p.health < 45 and p.known and p.need not in ["intake", "icu", "epidemiology"] and not p.get("icu_visited"):
		var icu = sim.first_room("icu")
		if icu and sim.staffReady(icu):
			p.icu_return = p.need
			p.icu_visited = true
			route(sim, p, "icu")
			sim.msg("🩺 %s направлен(а) в реанимацию." % p.name)

static func finish_triage(sim, p, r) -> bool:
	match r.type:
		"intake":
			var post = sim.room_by_id(r.get("doctor_post"))
			var doctor = sim.staff_by_id(post.staff) if post else null
			var cure: String = sim.D.dis[p.dis].cure
			p.known = sim.first_room(cure) != null
			if p.known: p.cert = maxf(p.cert, .84 + .001 * float(doctor.skill if doctor else 50))
			var destination := cure if p.known else "gp"
			if p.get("stretcher_case") and p.health < 47 and sim.first_room("icu"):
				p.icu_return = destination
				p.icu_visited = true
				destination = "icu"
			if p.get("stretcher_case"): Sim.Transport.request(sim, p, destination)
			else: route(sim, p, destination)
		"icu":
			p.health = maxf(p.health, 75.0)
			if p.get("stretcher_case"): Sim.Transport.request(sim, p, str(p.get("icu_return", "gp")))
			else: route(sim, p, p.get("icu_return", "gp"))
			sim.msg("🩺 %s стабилизирован(а) и возвращается на лечение." % p.name)
		"epidemiology":
			p.inf = false
			p.immune = true
			route(sim, p, p.get("epi_return", "gp"))
		_:
			return false
	p.wait = 0.0
	return true

static func warmth(sim, p) -> bool:
	return sim.S.items.any(func(i): return i.type == "radiator" and absf(i.x - p.x) + absf(i.y - p.y) < 3)

static func symptoms(sim, p, dt: float) -> void:
	if p.state != "queue" or p.get("healed"): return
	match p.dis:
		"pocketwinter":
			if warmth(sim, p): p.thought = "☀"
			elif p.thought == "☀": p.thought = null
		"receiptfall":
			p.receipt_time = float(p.get("receipt_time", 0.0)) + dt
			if p.receipt_time >= 28.0:
				p.receipt_time = 0.0
				if not sim.S.items.any(func(i): return i.type == "bin" and absf(i.x - p.x) + absf(i.y - p.y) < 3 and sim.gnum(i, "fill") < 95):
					sim.S.litter.append({"x": p.x, "y": p.y, "receipt": true})
		"choruswhisper":
			p.thought = "♪"

static func in_triage(p) -> bool:
	return p.need in ["intake", "icu", "epidemiology", Sim.Partner.NEED] or p.state in ["ambulance_walkout", "stretcher", "crisis", "sync_partner", "leave", "dead"]

static func start_pair(sim, room, primary) -> bool:
	if not room.get("paired") or room.queue.size() < 2: return false
	var second = sim.pat_by_id(room.queue[1])
	if not second or second.state != "queue" or second.get("vs"): return false
	var first: Dictionary = sim.spotPatient(room)
	for bed in room.it:
		if bed.k != "bed" or (first.get("at") and first.at.x == bed.x and first.at.y == bed.y): continue
		var y := int(bed.y) + 2
		if not sim.goTo(second, bed.x, y): continue
		sim.releaseBench(second)
		second.wantSeat = null
		second.state = "sync_partner"
		second.sync_spot = {"x": bed.x, "y": y, "at": {"x": bed.x, "y": bed.y}, "pose": "lie", "dir": first.dir}
		second.thought = null
		room.sync_partner = second.id
		primary.thought = null
		return true
	return false

static func pair_tick(sim, p, dt: float) -> bool:
	if p.state != "sync_partner": return false
	var room = sim.room_by_id(p.room)
	if not room or room.busy == null or room.get("sync_partner") != p.id:
		route(sim, p, "sync")
		return true
	if p.get("vs") == null and sim.move(p, dt):
		sim.takeSeat(p, p.sync_spot)
	return true

static func end_pair(sim, room):
	var second = sim.pat_by_id(room.get("sync_partner"))
	room.erase("sync_partner")
	if not second or second.state != "sync_partner": return null
	if not second.get("vs"):
		route(sim, second, "sync")
		return null
	return second

static func crisis_patient(sim, p, dt: float) -> bool:
	if (p.dis != "quarrelradio" and not p.get("brawl")) or p.get("healed"): return false
	if p.dis == "quarrelradio" and p.state == "queue" and p.need == "psych" and not p.get("crisis_done"):
		p.crisis_wait = float(p.get("crisis_wait", 0.0)) + dt
		if p.crisis_wait >= 24.0:
			p.crisis_done = true
			p.crisis_time = 0.0
			sim.unqueue(p)
			p.path = []
			p.state = "crisis"
			p.thought = "⚡"
			sim.msg("⚡ %s теряет спокойствие. Нужен санитар и свободный кабинет разговоров." % p.name, true)
	if p.state != "crisis": return false
	p.crisis_time += dt
	if p.get("vs"):
		if p.vs.ph == "sat": sim.leaveSeat(p)
		return true
	if p.get("crisis_staff") != null:
		if sim.staff_by_id(p.crisis_staff): return true
		p.crisis_staff = null
	if p.crisis_time >= 3.0 and not p.get("crisis_scattered"):
		p.crisis_scattered = true
		for near in sim.S.pats:
			if near.id == p.id or near.state != "queue" or near.get("vs"): continue
			var delta := Vector2(float(near.x - p.x), float(near.y - p.y))
			if delta.length() > 2.2: continue
			for offset in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
				if Vector2(offset).dot(delta) < 0.0: continue
				var tile := Vector2i(roundi(near.x), roundi(near.y)) + Vector2i(offset)
				if sim.walk(tile.x, tile.y) and not sim.roomAt(tile.x, tile.y) and sim.goTo(near, tile.x, tile.y):
					sim.releaseBench(near)
					near.wantSeat = null
					near.thought = "❗"
					break
	if p.crisis_time >= 20.0:
		var ret_room := str(p.get("crisis_return", "psych"))
		var was_brawl := bool(p.get("brawl", false))
		p.erase("brawl"); p.erase("crisis_return")
		if was_brawl: p.pat = maxf(float(p.pat), 35.0)
		sim.msg("⚡ %s успокоился(ась). Пациент возвращается в очередь." % p.name)
		route(sim, p, ret_room)
	return true

static func crisis_staff(sim, s, dt: float) -> bool:
	if s.type != "orderly": return false
	if s.state == "escort":
		if not sim.move(s, dt): return true
		s.state = "idle"
		sim.v42Back(s)
		return true
	if s.state == "crisis":
		var p = sim.pat_by_id(s.get("crisis_patient"))
		if p and p.state == "crisis" and p.get("crisis_staff") == s.id:
			if not sim.move(s, dt): return true
			s.crisis_time += dt
			if s.crisis_time < 2.0: return true
			p.crisis_staff = null
			var ret_room := str(p.get("crisis_return", "psych"))
			var was_brawl := bool(p.get("brawl", false))
			p.erase("brawl"); p.erase("crisis_return")
			if was_brawl: p.pat = minf(100.0, float(p.pat) + 28.0)
			route(sim, p, ret_room)
			sim.msg("✓ %s успокоил(а) пациента и вернул(а) порядок в очереди." % s.name)
			sim.S.crises_resolved = int(sim.S.get("crises_resolved", 0)) + 1
			var dest_room = sim.first_room(ret_room)
			if dest_room:
				var door: Dictionary = sim.doorOut(dest_room)
				if sim.goTo(s, door.x, door.y):
					s.state = "escort"
					s.crisis_patient = null
					return true
		s.crisis_patient = null
		s.state = "idle"
		s.path = []
		sim.v42Back(s)
		return true
	if s.state not in ["idle", "work", "clean"] or s.get("body") or s.get("vs"): return false
	for p in sim.S.pats:
		if p.state != "crisis" or p.crisis_time < 3.0 or p.get("crisis_staff") != null or p.get("vs"): continue
		var target := {"x": roundi(p.x), "y": roundi(p.y)}
		if not sim.v42Goal(s, target): continue
		s.cl = null
		s.task = null
		s.mop = false
		s.state = "crisis"
		s.crisis_time = 0.0
		s.crisis_patient = p.id
		p.crisis_staff = s.id
		return true
	return false

static func morgue_transfer(sim, s, dt: float) -> bool:
	if s.type != "orderly": return false
	var room = sim.room_by_id(s.room)
	if s.state == "morgue_run":
		if not room or room.type != "crematorium" or sim.S.morgue.is_empty():
			s.state = "idle"
			s.path = []
			sim.v42Back(s)
			return true
		if not sim.move(s, dt): return true
		if s.transfer_phase == "pickup":
			var dest: Dictionary = sim.spotStaff(room)
			if sim.goTo(s, dest.x, dest.y):
				s.transfer_phase = "delivery"
				return true
		elif sim.S.money >= CREMATION_COST:
			var record: Dictionary = sim.S.morgue.pop_front()
			sim.cash("service", -CREMATION_COST)
			sim.S.cremations = int(sim.S.get("cremations", 0)) + 1
			sim.msg("Морг передал запись «%s» крематорию. Обслуживание −$%d." % [record.name, CREMATION_COST])
		s.state = "idle"
		sim.v42Back(s)
		return true
	if s.state != "work" or not room or room.type != "crematorium" or sim.S.money < CREMATION_COST: return false
	if sim.S.get("morgue", []).is_empty() or sim.S.staff.any(func(other): return other.state == "morgue_run"): return false
	if sim.S.day <= sim.S.morgue[0].day: return false
	var morgue = sim.first_room("morgue")
	if not morgue: return false
	var source: Dictionary = sim.spotStaff(morgue)
	if not sim.goTo(s, source.x, source.y): return false
	s.state = "morgue_run"
	s.transfer_phase = "pickup"
	return true

static func restore(sim) -> void:
	ensure_intake_posts(sim)
	for r in sim.S.rooms:
		r.erase("sync_partner")
	for p in sim.S.pats:
		if p.state == "sync_partner": route(sim, p, "sync")
		if p.state == "crisis":
			p.crisis_staff = null
			p.crisis_time = minf(float(p.get("crisis_time", 0)), 15.0)
	for s in sim.S.staff:
		if s.state in ["crisis", "escort", "morgue_run"]:
			s.state = "idle"
			s.crisis_patient = null
			sim.v42Back(s)

static func staff_break(sim) -> void:
	var scene = sim.S.get("break_scene")
	if scene:
		var first = sim.staff_by_id(scene.first)
		var second = sim.staff_by_id(scene.second)
		if sim.S.t < scene.until and can_chat(sim, first) and can_chat(sim, second): return
		if first: first.break_line = null
		if second: second.break_line = null
		sim.S.break_scene = null
		return
	if sim.S.t < float(sim.S.get("break_next", 15.0)): return
	sim.S.break_next = sim.S.t + 5.0
	var staffroom = sim.first_room("staffroom")
	if not staffroom: return
	var available: Array = sim.S.staff.filter(func(s): return can_chat(sim, s) and sim.roomAt(roundi(s.x), roundi(s.y)) == staffroom)
	if available.size() < 2: return
	var first = available[0]
	var second = available[1]
	var lines := [
		["Улыбка тебе идёт.", "А тебе идёт этот халат."],
		["Кофе на двоих?", "Если чашка побольше."],
		["После смены расскажешь?", "Буду ждать у выхода."],
	] if StaffProfiles.man_and_woman(first, second) else [
		["Как смена?", "Бывало и тише."],
		["Кофе будешь?", "Если чашка побольше."],
		["Опять полный коридор.", "Значит, нам доверяют."],
	]
	var index := int(sim.S.get("break_index", 0))
	first.break_line = lines[index][0]
	second.break_line = lines[index][1]
	sim.S.break_scene = {"first": first.id, "second": second.id, "until": sim.S.t + 4.0}
	sim.S.break_next = sim.S.t + 28.0
	sim.S.break_index = (index + 1) % lines.size()

static func can_chat(sim, staff) -> bool:
	if not staff or staff.state not in ["rest", "coffee"]: return false
	var room = sim.room_by_id(staff.room)
	return not room or room.queue.is_empty()
