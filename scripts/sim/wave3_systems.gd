# Wave 3 Systems for «Больница Карачун 3D»:
# 1. Satirical Hospital PA Radio Announcements
# 2. "Claw" Staff Drag-and-Drop Contextual Assignment
# 3. Non-Destructive Room Move / Resize & Blueprint Cloning
# 4. Seasons, Tile Temperature Climate, AC Units & Thermal Comfort
# 5. In-House Training Classroom & Infinite Research Tech Tree
# 6. Contagious Epidemics, Power Outages & Annual "Golden Syringe" Awards
# 7. Department Paint Themes & Custom Hospital Name
# 8. Monthly Analytics Snapshots & Achievements
class_name Wave3Systems
extends RefCounted

const Radio = preload("res://scripts/audio/hospital_radio.gd")

const SEASONS := [
	{"id": "spring", "name": "Весна", "icon": "🌸", "base_c": 21.0, "desc": "Мягкая погода, умеренный климат"},
	{"id": "summer", "name": "Лето", "icon": "☀", "base_c": 26.5, "desc": "Жара: нужны кондиционеры и газировка (+35% продаж)"},
	{"id": "autumn", "name": "Осень", "icon": "🍂", "base_c": 18.5, "desc": "Сырость и сквозняки у входа"},
	{"id": "winter", "name": "Зима", "icon": "❄", "base_c": 15.0, "desc": "Мороз у дверей: нужны батареи отопления"},
]

const HOT_ROOMS := ["xray", "pump", "electro", "crematorium", "reboot", "inflate"]

const TECH_TREE := [
	{"id": "turbo", "name": "⚡ Турбо-приводы", "max_lv": 2, "costs": [35, 70], "desc": "+15% / +30% к скорости всех диагностических и лечебных процедур"},
	{"id": "serums", "name": "🧬 Чистые сыворотки", "max_lv": 2, "costs": [40, 80], "desc": "+6% / +12% к шансу исцеления и защита от побочных мутаций"},
	{"id": "stabilizers", "name": "🛡 Авто-стабилизаторы", "max_lv": 2, "costs": [35, 75], "desc": "−25% / −45% к износу всех медицинских аппаратов"},
	{"id": "ectonet", "name": "👻 Квантовая экто-сеть", "max_lv": 1, "costs": [45], "desc": "+$150 премии за поимку призраков и мгновенный захват"},
	{"id": "ergonomics", "name": "🌿 Эргономика смен", "max_lv": 2, "costs": [30, 65], "desc": "−15% / −28% к накоплению усталости всего персонала"},
]

const PAINT_THEMES := {
	"": {"label": "Стандарт", "wall": "", "accent": ""},
	"mint": {"label": "🌿 Мята", "wall": "#d8dfd0", "accent": "#528f76"},
	"azure": {"label": "💎 Лазурь", "wall": "#d6dbe0", "accent": "#527fa3"},
	"peach": {"label": "🍑 Персик", "wall": "#e6d3bd", "accent": "#bd764e"},
	"lavender": {"label": "🪻 Лаванда", "wall": "#ddd3de", "accent": "#826b9c"},
	"gold": {"label": "👑 Люкс", "wall": "#e6d6b8", "accent": "#b58938"},
}
const PAINT_ORDER := ["", "mint", "azure", "peach", "lavender", "gold"]

const ACHIEVEMENTS := [
	{"id": "first_cure", "icon": "🩺", "title": "Клятва Карачуна", "desc": "Вылечить первых 10 пациентов"},
	{"id": "rich_clinic", "icon": "💰", "title": "Золотая касса", "desc": "Накопить $100 000 на счёте клиники"},
	{"id": "ghostbuster", "icon": "👻", "title": "Охотник за привидениями", "desc": "Поймать хотя бы одного больничного призрака"},
	{"id": "three_stars", "icon": "🌟", "title": "Три звезды Минздрава", "desc": "Заработать рейтинг 3⭐ на любом уровне"},
	{"id": "claw_master", "icon": "✋", "title": "Ручное управление", "desc": "Перенести сотрудников «клешнёй» 3 раза"},
	{"id": "architect", "icon": "🏗", "title": "Гибкая перепланировка", "desc": "Перестроить или клонировать кабинет без сноса"},
	{"id": "tech_pioneer", "icon": "🔬", "title": "Двигатель науки", "desc": "Открыть улучшение в дереве технологий лаборатории"},
	{"id": "academy_dean", "icon": "🎓", "title": "Кузница кадров", "desc": "Подготовить специалиста в собственном Учебном классе"},
	{"id": "golden_syringe", "icon": "🏆", "title": "Лауреат «Золотого шприца»", "desc": "Получить ежегодную премию Минздрава"},
	{"id": "climate_pro", "icon": "🌡", "title": "Климат-контроль", "desc": "Установить в клинике и отопление, и кондиционеры"},
]

static func _hash_f(tag: String) -> float:
	return float(absi(hash(tag)) % 10000) / 10000.0

static func _hash_pick(arr: Array, tag: String):
	if arr.is_empty(): return null
	return arr[absi(hash(tag)) % arr.size()]

# ---------- 0. Dynamic Registration of New Items & Rooms ----------

static func register_defs(sim) -> void:
	if not sim.D.items.has("ac_unit"):
		sim.D.items["ac_unit"] = {
			"id": "ac_unit",
			"name": "Кондиционер",
			"cost": 180,
			"fp": [1, 1],
			"comfort": 1.2,
		}
	if not sim.D.furn.has("ac_unit"):
		sim.D.furn["ac_unit"] = {"fp": [1, 1]}
	if not sim.D.rooms.has("classroom"):
		var cls_def: Dictionary = sim.D.rooms["library"].duplicate(true)
		cls_def.merge({
			"id": "classroom",
			"name": "Учебный класс",
			"cost": 3200,
			"color": "#7aa2c4",
			"passive": true,
			"desc": "Внутреннее обучение врачей, медсестёр и персонала без отрыва от больницы.",
		}, true)
		sim.D.rooms["classroom"] = cls_def
	for i in sim.D.levels.size():
		var lv: Dictionary = sim.D.levels[i]
		if i >= 1 and lv.has("rooms") and not lv.rooms.has("classroom"):
			lv.rooms.append("classroom")

# ---------- 1. Hospital PA Radio ----------

static func tick_radio(sim, _dt: float) -> void:
	var now := float(sim.S.get("t", 0.0))
	var next_t := float(sim.S.get("radio_next", 42.0))
	if now < next_t: return
	if sim.S.rooms.is_empty(): return
	sim.S.radio_next = now + 59.0 + _hash_f("rad_dt:%d" % int(now)) * 14.0
	var clip := Radio.choose(sim)
	if sim.S.get("radio_last_clip") == clip:
		clip = Radio.GENERAL[posmod(int(sim.S.get("radio_serial", 0)), Radio.GENERAL.size())]
	sim.S.radio_last_clip = clip
	sim.S.radio_serial = int(sim.S.get("radio_serial", 0)) + 1
	Radio.broadcast(sim, clip)

static func broadcast_pa_boost(sim) -> bool:
	var last_day := int(sim.S.get("pa_boost_day", -99))
	if int(sim.S.day) - last_day < 2:
		sim.msg("📻 Диктор отдыхает: следующее бодрящее объявление доступно через день.")
		return false
	sim.S.pa_boost_day = int(sim.S.day)
	for p in sim.S.pats:
		if p.state in ["queue", "seek"]:
			p.pat = minf(100.0, float(p.pat) + 12.0)
	sim.S.rep = minf(1000.0, float(sim.S.rep) + 3.0)
	Radio.broadcast(sim, "morale", true)
	return true

# ---------- 2. "Claw" Staff Drag & Drop ----------

static func drop_staff_at(sim, staff_id: int, tx: int, ty: int) -> bool:
	var s = sim.staff_by_id(staff_id)
	if s == null: return false
	if sim.staff_engaged(s) or s.state == "mentor_study":
		sim.msg("Сотрудник сейчас отвечает за пациента.")
		return false
	tx = clampi(tx, 0, int(sim.S.w) - 1)
	ty = clampi(ty, 0, int(sim.S.h) - 1)
	var r = sim.roomAt(tx, ty)
	if r != null and r.get("par"): r = sim.room_by_id(r.par)
	if r and sim.drm(r.type).get("staff") and r.type not in ["chief", "classroom", "staffroom"] and s.type not in ["handyman", "orderly"]:
		var slots: Array = sim.v25Group(r) + Sim.Theatre.posts(sim, r)
		if r.type == "intake":
			var doctor = sim.room_by_id(r.get("doctor_post"))
			if doctor: slots.append(doctor)
		slots.sort_custom(func(a, b):
			var ap: Dictionary = sim.spotStaff(a)
			var bp: Dictionary = sim.spotStaff(b)
			return absi(tx - ap.x) + absi(ty - ap.y) < absi(tx - bp.x) + absi(ty - bp.y))
		for slot in slots:
			if slot.staff != null and slot.staff != staff_id: continue
			if not sim.assign_post(staff_id, int(slot.id), true): continue
			sim.S.claw_moves = int(sim.S.get("claw_moves", 0)) + 1
			sim.snd("drop")
			return true
		var compatible: Array = slots.filter(func(slot): return sim.can_work_post(s, slot))
		var reason: String = "Для этого поста нужна другая специальность."
		if not compatible.is_empty():
			reason = sim.assignment_issue(s, compatible[0])
			if reason.is_empty(): reason = "Пост занят или проход перекрыт. Выберите пост в карточке кабинета."
		sim.msg(reason, false, "room", int(r.id))
		return false

	# Unseat cleanly before relocating
	if s.get("vs") != null:
		sim.clearSeat(s)
	s.path = []
	s.goRest = false
	s.mop = false

	# Increment claw counter for achievement
	sim.S.claw_moves = int(sim.S.get("claw_moves", 0)) + 1
	s.drop_revision = int(s.get("drop_revision", 0)) + 1

	# 1. Check nearby ghost for orderly / handyman
	if s.type in ["orderly", "handyman"]:
		for g in sim.S.get("ghosts", []):
			if absf(float(g.x) - float(tx)) + absf(float(g.y) - float(ty)) <= 4.0:
				s.x = clampf(float(tx), 1.0, float(sim.S.w - 2))
				s.y = clampf(float(ty), 1.0, float(sim.S.h - 2))
				s.state = "ghost_hunt"
				s.ghost_id = int(g.id)
				s.ghost_t = 0.0
				s.task = null; s.cl = null
				g.catcher = int(s.id)
				sim.snd("drop")
				sim.msg("✋ %s брошен(а) прямо на перехват призрака!" % s.name)
				return true

	# 2. Check power outage repair for handyman
	if s.type == "handyman" and sim.S.get("power_outage") != null:
		var po: Dictionary = sim.S.power_outage
		if absf(float(po.x) - float(tx)) + absf(float(po.y) - float(ty)) <= 4.5:
			s.x = float(po.x); s.y = float(po.y)
			sim.S.power_outage = null
			sim.snd("power_up")
			sim.msg("⚡ Завхоз %s вручную перезапустил электрощиток! Свет восстановлен." % s.name, true)
			return true

	# 3. Dropped onto Classroom -> enroll for in-house training!
	if r != null and r.type == "classroom" and int(s.skill) < 100:
		if enroll_in_classroom(sim, int(s.id), int(r.id)):
			sim.snd("drop")
			return true

	# 4. Dropped onto Staffroom -> immediate rest!
	if r != null and r.type == "staffroom":
		_detach_staff_from_room(sim, s)
		var rs: Dictionary = sim.restSpot(r, s)
		s.x = float(rs.x); s.y = float(rs.y)
		s.state = "rest"
		sim.snd("drop")
		sim.msg("☕ %s отправлен(а) передохнуть в ординаторскую." % s.name)
		return true

	# 5. Handyman dropped onto damaged machine room or dirty toilet / litter
	if s.type == "handyman":
		if r != null and sim.drm(r.type).get("machine") and float(r.get("cond", 100)) < 99.0:
			var sp_f: Dictionary = sim.spotStaff(r)
			s.x = float(sp_f.x); s.y = float(sp_f.y)
			s.task = {"k": "fix", "o": r.id, "x": sp_f.x, "y": sp_f.y}
			s.cl = null; s.state = "fix"; s.t = 1.8
			sim.snd("drop")
			sim.msg("🔧 %s доставлен(а) чинить аппарат в «%s»!" % [s.name, sim.drm(r.type).name])
			return true
		if r != null and r.type == "toilet" and r.get("dirty"):
			var sp_w: Dictionary = sim.wcCleanSpot(r)
			s.x = float(sp_w.x); s.y = float(sp_w.y)
			s.task = {"k": "wc", "o": r, "x": sp_w.x, "y": sp_w.y}
			s.state = "goto"
			sim.snd("drop")
			sim.msg("🧹 %s отправлен(а) убирать санузел!" % s.name)
			return true
		var best_lit = null
		var best_d := 4.5
		for l in sim.S.litter:
			var d := absf(float(l.x) - float(tx)) + absf(float(l.y) - float(ty))
			if d < best_d: best_d = d; best_lit = l
		if best_lit != null:
			s.x = clampf(float(best_lit.x), 1.0, float(sim.S.w - 2))
			s.y = clampf(float(best_lit.y), 1.0, float(sim.S.h - 2))
			s.task = {"k": "clean", "o": best_lit, "x": int(best_lit.x), "y": int(best_lit.y)}
			s.state = "do"; s.mop = true; s.t = 2.0
			sim.snd("drop")
			sim.msg("🧹 %s поставлен(а) прямо к мусору со шваброй!" % s.name)
			return true

	# 6. Clinical / Office Room Assignment
	if r != null:
		if r.type == "chief" and s.type in ["doctor", "nurse"]:
			sim.appointChief(int(s.id))
			sim.snd("drop")
			return true
		var slots: Array = sim.v25Group(r) + Sim.Theatre.posts(sim, r)
		if r.type == "intake":
			var doctor = sim.room_by_id(r.get("doctor_post"))
			if doctor: slots.append(doctor)
		for slot in slots:
			if slot.staff == null and sim.assign_post(staff_id, int(slot.id), true):
				sim.snd("drop")
				return true
		if sim.drm(r.type).get("staff") and s.type != "handyman":
			sim.msg("Подходящий свободный пост можно выбрать в карточке кабинета.")
			if s.room != null: sim.v42Back(s)
			return false

	# 7. Corridor drop -> place on nearest walkable floor tile
	for rad in range(0, 4):
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				var nx := tx + dx; var ny := ty + dy
				if sim.walk(nx, ny) and sim.roomAt(nx, ny) == null:
					if s.state == "class_study": s.state = "idle"
					s.x = float(nx); s.y = float(ny)
					s.state = "idle" if s.room == null else "goto"
					if s.room != null:
						var rm = sim.room_by_id(s.room)
						if rm:
							var sp_back: Dictionary = sim.spotStaff(rm)
							sim.goTo(s, sp_back.x, sp_back.y)
					sim.snd("drop")
					sim.msg("✋ %s перемещён(а) в коридор." % s.name)
					return true
	return false

static func _detach_staff_from_room(sim, s: Dictionary) -> void:
	if s.get("room") != null:
		var old_r = sim.room_by_id(s.room)
		if old_r != null and old_r.staff == s.id:
			old_r.staff = null
		s.room = null
	s.cover = false
	if s.state == "class_study":
		s.erase("class_id")

# ---------- 3. Non-Destructive Room Remodel / Move ----------

static func remodel_problem(sim, orig: Dictionary, g: Dictionary) -> Variant:
	if g.type != orig.type: return "Тип кабинета нельзя менять при переносе"
	if _same_floorplan(orig, g): return null
	var rooms: Array = sim.S.rooms
	sim.S.rooms = rooms.filter(func(r): return r.id != orig.id and r.get("par") != orig.id)
	sim.invBlk()
	var problem = sim.validRoom(g)
	sim.S.rooms = rooms
	sim.invBlk()
	return problem

static func _same_floorplan(room: Dictionary, g: Dictionary) -> bool:
	return g.x == room.x and g.y == room.y and g.w == room.w and g.h == room.h and g.side == room.side

static func remodel_room(sim, room_id: int, g: Dictionary) -> Variant:
	var orig = sim.room_by_id(room_id)
	if orig == null: return "Кабинет не найден"
	if orig.get("par"): orig = sim.room_by_id(orig.par)
	if orig == null: return "Кабинет не найден"
	var bad = remodel_problem(sim, orig, g)
	if bad != null:
		sim.msg("Нельзя перестроить сюда: " + str(bad))
		return bad
	if _same_floorplan(orig, g): return null

	var old_group: Array = sim.v25Group(orig)
	if orig.type in Sim.Beds.TYPES and old_group.any(func(bed): return bed.busy != null or Sim.Beds.booked_for(sim, bed) != null):
		var message := "Дождитесь выписки пациентов или освобождения забронированных коек"
		sim.msg(message)
		return message
	old_group.sort_custom(func(a, b):
		if (a.busy != null) != (b.busy != null): return a.busy != null
		return int(a.get("slot", 0)) < int(b.get("slot", 0)))
	var n: int = sim.v25N(g.type, g.w, g.h, g.side)
	if old_group.filter(func(r): return r.busy != null).size() > n:
		var message := "Дождитесь окончания приёма, чтобы уменьшить число рабочих мест"
		sim.msg(message)
		return message
	var doctor_post = sim.room_by_id(orig.get("doctor_post")) if orig.type == "intake" else null
	var auxiliary := Sim.Theatre.posts(sim, orig)
	var saved_tier := int(orig.get("tier", 0))
	var saved_cond := float(orig.get("cond", 100.0))
	var saved_paint := str(orig.get("paint", ""))
	var saved_cost := int(orig.get("cost", sim.drm(orig.type).cost))
	var saved_cart := int(orig.get("cartridges", 8))
	var saved_custom: Array = []
	for old_slot in old_group:
		for it_c in old_slot.get("it", []):
			if it_c is Dictionary and bool(it_c.get("custom", false)):
				saved_custom.append(it_c.duplicate(true))
	var new_base_cost: int = sim.roomBuildCost(g)
	var old_base_cost: int = sim.roomBuildCost(orig)
	var extra_cost := maxi(0, new_base_cost - old_base_cost)
	if float(sim.S.money) < extra_cost:
		sim.msg("Недостаточно денег на расширение ($%d)" % extra_cost)
		return "Недостаточно денег"

	for slot in old_group:
		sim.S.rooms.erase(slot)
	for post in auxiliary: sim.S.rooms.erase(post)
	if doctor_post: sim.S.rooms.erase(doctor_post)
	sim.invBlk()

	if extra_cost > 0:
		sim.cash("building", -extra_cost)
	var nr: Dictionary = sim.makeRoom(g.type, g.x, g.y, g.w, g.h, g.side)
	nr.cost = saved_cost + extra_cost
	nr.tier = saved_tier
	nr.cond = saved_cond
	if saved_paint != "": nr.paint = saved_paint
	if g.type == "colors": nr.cartridges = saved_cart
	nr.uses = orig.uses
	for key in ["dirty", "sterile", "cartridges", "quiet_breaks", "planned_service"]:
		if orig.has(key): nr[key] = orig[key]
	if not sim.v25Slot(g.type): nr.cap = sim.cap_v24(g.type, g.w, g.h)
	sim.S.rooms.append(nr)
	if n > 1: sim.v25Split(nr, n)
	if nr.type == "gp": sim._open_gp_aisle(nr)
	if nr.type == "intake": Sim.Expansion.ensure_intake_posts(sim)
	if Sim.Theatre.is_operating(nr.type) or nr.type == "morgue":
		Sim.Theatre.prepare(sim)
		var replacements := Sim.Theatre.posts(sim, nr)
		for post in auxiliary:
			var matched := replacements.filter(func(next): return next.type == post.type)
			_move_room_staff(sim, post, matched[0] if matched.size() > 0 else null)
	var new_slots: Array = sim.v25Group(nr)
	if nr.type in Sim.Beds.TYPES:
		for station in new_slots: Sim.Beds.add_beds(sim, station)
		new_slots = sim.v25Group(nr)
	new_slots.sort_custom(func(a, b): return int(a.get("slot", 0)) < int(b.get("slot", 0)))
	for slot in new_slots:
		slot.tier = saved_tier
		slot.cond = saved_cond
		if saved_paint != "": slot.paint = saved_paint
	sim.invBlk()
	if not saved_custom.is_empty():
		RoomAddons.transfer_on_remodel(sim, saved_custom, nr)

	for i in old_group.size():
		var old: Dictionary = old_group[i]
		var next: Dictionary = new_slots[mini(i, new_slots.size() - 1)]
		_move_room_patients(sim, old, next)
		_move_room_staff(sim, old, next if i < new_slots.size() else null)
	if doctor_post: _move_room_staff(sim, doctor_post, sim.room_by_id(nr.get("doctor_post")))
	if orig.type == "intake":
		for p in sim.S.pats:
			if p.get("intake_room") == orig.id: p.intake_room = nr.id
	sim.S.remodels = int(sim.S.get("remodels", 0)) + 1
	for p in sim.S.pats:
		if p.state in ["queue", "seek"]: p.path = []
	sim.snd("build")
	sim.events.append(["room_stage", [int(nr.id), true]])
	sim.msg("🏗 «%s» перестроен без потери престижа%s!" % [sim.drm(nr.type).name, (" (−$%d)" % extra_cost) if extra_cost > 0 else " (бесплатно)"])
	return null

static func _move_room_staff(sim, old: Dictionary, next) -> void:
	var worker = sim.staff_by_id(old.staff)
	if not worker or worker.room != old.id: return
	sim.clearSeat(worker)
	worker.path = []
	if next == null:
		worker.room = null
		worker.state = "idle"
		return
	next.staff = worker.id
	worker.room = next.id
	worker.state = "work"
	var spot: Dictionary = sim.spotStaff(next)
	worker.x = float(spot.x); worker.y = float(spot.y)
	worker.dir = spot.get("dir", 1)
	sim.takeSeat(worker, spot)

static func _move_room_patients(sim, old: Dictionary, next: Dictionary) -> void:
	var queued: Array = old.queue.duplicate()
	if old.busy != null and not queued.has(old.busy): queued.push_front(old.busy)
	for id in queued:
		var p = sim.pat_by_id(id)
		if not p: continue
		var toilet_visit: bool = p.get("wcRoom") == old.id
		if toilet_visit: p.wcRoom = next.id
		elif p.room == old.id: p.room = next.id
		else: continue
		if not next.queue.has(id) and not toilet_visit: next.queue.append(id)
		if id == old.busy:
			next.busy = id
			var spot: Dictionary = sim.spotPatient(next)
			if p.get("vs"):
				var phase: String = p.vs.ph
				var elapsed: float = p.vs.t
				sim.clearSeat(p)
				p.x = float(spot.x); p.y = float(spot.y)
				sim.takeSeat(p, spot)
				if p.vs:
					p.vs.ph = phase
					p.vs.t = elapsed
			elif p.state in ["enter", "wc1"] and not sim.goTo(p, spot.x, spot.y):
				var arrival: Dictionary = sim.doorOut(next)
				p.x = float(arrival.x); p.y = float(arrival.y)
				sim.goTo(p, spot.x, spot.y)
		elif p.state in ["queue", "sync_partner"]:
			sim.clearSeat(p)
			p.path = []; p.wantSeat = null; p.wsp = null
			p.state = "queue"
	if old.get("sync_partner") and next.get("paired") and next.busy != null:
		Sim.Expansion.start_pair(sim, next, sim.pat_by_id(next.busy))

# ---------- 4. Seasons & Temperature Climate ----------

static func season_index(sim) -> int:
	return posmod(int(floor(float(sim.S.get("day", 0)) / float(sim.MONTH_DAYS))), 4)

static func season_info(sim) -> Dictionary:
	return SEASONS[season_index(sim)]

static func temp_at(sim, x: int, y: int) -> float:
	var sea := season_info(sim)
	var temp := float(sea.base_c) + ClinicBiomes.temp_offset(sim)
	# Cold draft near front entrance and outer edges in winter/autumn
	if sea.id in ["winter", "autumn"]:
		var d_ent := absf(float(x - int(sim.S.ent.x))) + absf(float(y - int(sim.S.ent.y)))
		if d_ent < 6.0:
			temp -= (6.0 - d_ent) * (0.65 if sea.id == "winter" else 0.35)
		if x <= 1 or y <= 1 or x >= int(sim.S.w) - 2 or y >= int(sim.S.h) - 2:
			temp -= 1.8 if sea.id == "winter" else 0.9
	# Heat from heavy medical equipment rooms
	for r in sim.S.rooms:
		if r.get("par"): continue
		if r.type in HOT_ROOMS:
			var cx := float(r.x) + float(r.w) * 0.5
			var cy := float(r.y) + float(r.h) * 0.5
			var dr := absf(float(x) - cx) + absf(float(y) - cy)
			if dr < 6.5:
				temp += (6.5 - dr) * 0.62
	# Radiators (+C) and AC units (-C)
	for it in sim.S.items:
		var t_it := str(it.type)
		if t_it == "radiator":
			var d := absf(float(it.x) - float(x)) + absf(float(it.y) - float(y))
			if d <= 5.5:
				temp += (5.8 - d) * 1.15
		elif t_it == "ac_unit":
			var d2 := absf(float(it.x) - float(x)) + absf(float(it.y) - float(y))
			if d2 <= 5.5:
				temp -= (5.8 - d2) * 1.15
	return clampf(temp, 10.0, 35.0)

static func temp_patience_mul(sim, p: Dictionary) -> float:
	var tc := temp_at(sim, roundi(float(p.x)), roundi(float(p.y)))
	if p.dis == "pocketwinter":
		return 0.85 if tc >= 20.0 else 1.05
	if tc < 17.0:
		if p.state == "queue" and _hash_f("cold:%d:%d" % [int(p.id), int(sim.S.t)]) < 0.08:
			p.thought = "🥶"
		return 1.18
	if tc > 26.0:
		if p.state == "queue" and _hash_f("hot:%d:%d" % [int(p.id), int(sim.S.t)]) < 0.08:
			p.thought = "🥵"
		return 1.16
	return 0.94

static func tick_climate_sales(sim, dt: float) -> void:
	# Hot summer / warm resort halls boost cold soda vending machine sales!
	var is_resort: bool = str(ClinicBiomes.for_sim(sim).get("id", "")) == "resort_island"
	if season_info(sim).id != "summer" and not is_resort: return
	var acc := float(sim.S.get("soda_heat_t", 0.0)) + dt
	if acc < 16.0:
		sim.S.soda_heat_t = acc
		return
	sim.S.soda_heat_t = 0.0
	var sodas := 0
	for it in sim.S.items:
		if it.type == "soda": sodas += 1
	if sodas > 0 and sim.S.pats.size() >= 3:
		var bonus := mini(4, sodas) * 35
		sim.cash("sales", bonus)
		sim.S.earn = sim.gnum(sim.S, "earn", 0) + bonus

# ---------- 5. Classroom Training & Infinite Tech Tree ----------

static func tech_level(sim, tech_id: String) -> int:
	var techs = sim.S.get("techs")
	if not (techs is Dictionary): return 0
	return clampi(int(techs.get(tech_id, 0)), 0, 2)

static func unlock_tech(sim, tech_id: String) -> bool:
	var def = null
	for t in TECH_TREE:
		if t.id == tech_id: def = t; break
	if def == null: return false
	var cur := tech_level(sim, tech_id)
	if cur >= int(def.max_lv): return false
	var cost: int = int(def.costs[cur])
	var rp := float(sim.S.get("rp", 0.0))
	if rp < float(cost):
		sim.msg("🔬 Не хватает очков науки (%d/%d🔬)" % [int(floor(rp)), cost])
		return false
	sim.S.rp = rp - float(cost)
	if not (sim.S.get("techs") is Dictionary): sim.S.techs = {}
	sim.S.techs[tech_id] = cur + 1
	sim.snd("win")
	sim.msg("🔬 Технология изучена: %s (Ур. %d)!" % [str(def.name), cur + 1], true)
	return true

static func speed_mul(sim) -> float:
	var lv := tech_level(sim, "turbo")
	return 1.30 if lv >= 2 else (1.15 if lv == 1 else 1.0)

static func cure_bonus(sim) -> float:
	var lv := tech_level(sim, "serums")
	return 0.12 if lv >= 2 else (0.06 if lv == 1 else 0.0)

static func wear_mul(sim) -> float:
	var lv := tech_level(sim, "stabilizers")
	return 0.55 if lv >= 2 else (0.75 if lv == 1 else 1.0)

static func fatigue_mul(sim) -> float:
	var lv := tech_level(sim, "ergonomics")
	return 0.72 if lv >= 2 else (0.85 if lv == 1 else 1.0)

static func ghost_bonus_cash(sim) -> int:
	return 150 if tech_level(sim, "ectonet") >= 1 else 0

static func enroll_in_classroom(sim, staff_id: int, room_id := -1, spec_key := "") -> bool:
	var s = sim.staff_by_id(staff_id)
	var cls = sim.room_by_id(room_id) if room_id > 0 else sim.first_room("classroom")
	if s == null or cls == null or cls.type != "classroom":
		sim.msg("Сначала постройте «Учебный класс»")
		return false
	if sim.staff_engaged(s) or s.state in ["class_study", "mentor_study"] or (spec_key == "" and s.skill >= 100):
		sim.msg("Сотрудник сейчас не может начать обучение.")
		return false
	if not spec_key.is_empty() and sim.course_price(s, spec_key) < 0:
		sim.msg("Для этого направления нужна другая профессия или более высокий навык.")
		return false
	var seat := ""
	for key in ["read1", "read2"]:
		if cls.sp.has(key) and not sim.S.staff.any(func(other): return other.get("class_id") == cls.id and other.get("class_seat") == key):
			seat = key
			break
	if seat.is_empty():
		sim.msg("В учебном классе нет свободного места.")
		return false
	var sp: Dictionary = cls.sp[seat]
	var route = sim.path(s.x, s.y, sp.x, sp.y)
	if route == null: return false
	var fee := 650 if spec_key == "" else 1400
	if float(sim.S.money) < fee:
		sim.msg("Не хватает $%d на учебные материалы" % fee)
		return false
	sim.cash("courses", -fee)
	_detach_staff_from_room(sim, s)
	if s.get("vs") != null: sim.clearSeat(s)
	s.path = route
	s.state = "class_study"
	s.class_id = int(cls.id)
	s.class_seat = seat
	s.class_t = 0.0
	s.class_spec = spec_key
	sim.msg("🎓 %s %s практикум в Учебном классе (−$%d)!" % [s.name, StaffProfiles.verb(s, "начал", "начала"), fee])
	return true

static func tick_classroom_and_tech(sim, dt: float) -> void:
	# 1. Keep research labs generating RP for the infinite tech tree even in Sandbox / levels without locked rooms!
	var lk_d = sim.L().get("locked")
	if not lk_d or (lk_d is Dictionary and lk_d.is_empty()):
		for r in sim.S.rooms:
			if r.type == "research":
				var doc = sim.staff_by_id(r.staff)
				if doc != null and doc.state == "work":
					var rate := 0.34 + float(doc.skill) / 240.0
					sim.S.rp = float(sim.S.get("rp", 0.0)) + rate * dt

	# 2. Classroom trainees
	var has_mentor: bool = sim.chiefOf() != null or sim.S.staff.any(func(d): return d.type == "doctor" and int(d.skill) >= 75)
	var mentor_k := 1.35 if has_mentor else 1.0
	for s in sim.S.staff:
		if s.state != "class_study": continue
		var cls = sim.room_by_id(s.get("class_id"))
		if cls == null:
			sim.clearSeat(s)
			s.state = "idle"; s.erase("class_id"); s.erase("class_spec"); s.erase("class_seat")
			continue
		if not sim.move(s, dt): continue
		var spot = cls.sp.get(s.get("class_seat", "read1"))
		if spot and not s.get("vs"): sim.takeSeat(s, spot)
		s.class_t = float(s.get("class_t", 0.0)) + dt * mentor_k
		s.fat = maxf(0.0, float(s.fat) - dt * 1.5)
		var sp_k := str(s.get("class_spec", ""))
		if float(s.class_t) >= sim.DAY * (3.0 if sp_k.is_empty() else 5.0):
			var gain := mini(100 - int(s.skill), maxi(5, 12 - int(s.skill) / 20))
			s.skill = mini(100, int(s.skill) + gain)
			StaffProfiles.sync_stats(s)
			var spec_msg := ""
			if sp_k != "" and sim.SPEC.has(sp_k) and sim.SPEC[sp_k].role == s.type:
				s.spec = sp_k
				spec_msg = " + специализация «%s»" % str(sim.SPEC[sp_k].n)
			if int(s.skill) >= 80 and str(s.get("trait", "")) in ["", "slob", "gossip", "cynic"]:
				s.trait = "golden_hands" if s.type == "doctor" else "prodigy"
				spec_msg += " + открыта черта «%s»" % TycoonSystems.trait_label(s)
			s.state = "idle"
			sim.clearSeat(s)
			s.erase("class_id"); s.erase("class_t"); s.erase("class_spec"); s.erase("class_seat")
			sim.S.graduates = int(sim.S.get("graduates", 0)) + 1
			sim.snd("win")
			sim.msg("🎓 %s Учебного класса: %s (+%d навыка%s)!" % [StaffProfiles.verb(s, "Выпускник", "Выпускница"), s.name, gain, spec_msg], true)

# ---------- 6. Interactive Emergencies & Annual "Golden Syringe" Awards ----------

static func tick_emergencies(sim, dt: float) -> void:
	# A. Contagious sneezes during active epidemic
	if sim.S.get("epi") != null:
		var ct := float(sim.S.get("contagion_t", 0.0)) + dt
		if ct >= 11.0:
			sim.S.contagion_t = 0.0
			for p in sim.S.pats:
				if not p.get("inf") or p.state in ["dead", "leave", "treat"] or p.get("vacc"): continue
				for q in sim.S.pats:
					if q == p or q.get("inf") or q.get("vacc") or q.get("vip") or q.state in ["dead", "leave", "treat"]: continue
					if absf(float(p.x) - float(q.x)) + absf(float(p.y) - float(q.y)) <= 2.4:
						q.inf = true
						q.thought = "🦠"
						p.thought = "🤧"
						sim.events.append(["sneeze_fx", [float(p.x), float(p.y)]])
						sim.msg("🤧 Заразный пациент %s чихнул в очереди и заразил %s! Нужна вакцинация!" % [p.name, q.name], true)
						break
		else:
			sim.S.contagion_t = ct

	# B. Power Outage countdown & Handyman auto-dispatch
	var po = sim.S.get("power_outage")
	if po is Dictionary:
		po.left = float(po.get("left", 18.0)) - dt
		if po.left <= 0.0:
			sim.S.power_outage = null
			sim.snd("power_up")
			sim.msg("⚡ Электроснабжение больницы восстановлено автоматически.")
		else:
			for h in sim.S.staff:
				if h.type == "handyman" and absf(float(h.x) - float(po.x)) + absf(float(h.y) - float(po.y)) <= 2.0:
					sim.S.power_outage = null
					sim.snd("power_up")
					sim.msg("⚡ Завхоз %s починил главный электрощит!" % h.name, true)
					break
				elif h.type == "handyman" and h.state == "idle" and h.path.is_empty():
					sim.goTo(h, int(po.x), int(po.y))

static func trigger_power_outage(sim) -> void:
	if sim.S.get("power_outage") != null or int(sim.S.lv) < 1: return
	var gx := clampi(int(sim.S.ent.x) - 3, 2, int(sim.S.w) - 3)
	var gy := clampi(int(sim.S.h) - 3, 2, int(sim.S.h) - 2)
	sim.S.power_outage = {"x": gx, "y": gy, "left": 24.0}
	sim.snd("power_down")
	sim.msg("⚡ Перегрузка электросети! Свет мигает, аппараты замедлены — направьте завхоза к щитку или включите резервный генератор ($350)!", true, "power")

static func restore_power_paid(sim) -> bool:
	if sim.S.get("power_outage") == null: return false
	var fee := 350
	if float(sim.S.money) < fee:
		sim.msg("Не хватает $350 на запуск дизель-генератора")
		return false
	sim.cash("service", -fee)
	sim.S.power_outage = null
	sim.snd("power_up")
	sim.msg("⚡ Резервный генератор запущен (−$350)! Свет и питание станков в норме.", true)
	return true

static func mass_vaccinate(sim) -> int:
	var infected: Array = sim.S.pats.filter(func(p): return p.get("inf") and p.state != "dead")
	if infected.is_empty(): return 0
	var cost := mini(900, infected.size() * 150)
	if float(sim.S.money) < cost:
		sim.msg("Не хватает $%d на массовую вакцинацию" % cost)
		return 0
	sim.cash("service", -cost)
	for p in infected:
		p.inf = false
		p.vacc = true
		p.thought = "💉"
	sim.snd("heal")
	sim.msg("💉 Экспресс-вакцинация: защищено %d пациентов (−$%d)!" % [infected.size(), cost], true)
	return infected.size()

static func on_day(sim) -> void:
	var d := int(sim.S.day)
	# Record monthly analytics snapshot
	if d > 0 and d % sim.MONTH_DAYS == 0:
		record_monthly_snapshot(sim)
	# Occasional power brownout when running 3+ heavy electric rooms
	if d > 12 and d % 23 == 0:
		var heavy := 0
		for r in sim.S.rooms:
			if not r.get("par") and r.type in HOT_ROOMS: heavy += 1
		if heavy >= 2 and _hash_f("outage:%d:%d" % [int(sim.S.lv), d]) < 0.45:
			trigger_power_outage(sim)
	# Annual "Golden Syringe" Ministry Awards every 120 days (4 months = 1 game year)
	if d > 0 and d % (sim.MONTH_DAYS * 3) == 0:
		run_annual_awards(sim)
	evaluate_achievements(sim)

static func run_annual_awards(sim) -> Dictionary:
	var year_n := maxi(1, int(sim.S.day) / maxi(1, sim.MONTH_DAYS * 3))
	var cured := int(sim.S.cured)
	var deaths := int(sim.S.deaths)
	var clean_ok: bool = sim.S.litter.size() <= 2
	var awards := []
	var total_grant := 0
	var total_rep := 0
	if cured >= 12 and deaths <= maxi(1, cured / 6):
		awards.append({"icon": "🏆", "title": "«Золотой шприц Гиппократа»", "bonus": "+$2500 и +25 реп. за высокую выживаемость"})
		total_grant += 2500; total_rep += 25
	if clean_ok:
		awards.append({"icon": "✨", "title": "«Хрустальная швабра года»", "bonus": "+$1500 и +15 реп. за образцовую чистоту коридоров"})
		total_grant += 1500; total_rep += 15
	if sim.netCash() >= 25000:
		awards.append({"icon": "💎", "title": "«Финансовый пульс Минздрава»", "bonus": "+$2000 за устойчивый профицит бюджета"})
		total_grant += 2000
	if deaths >= 5:
		awards.append({"icon": "🤡", "title": "Антипремия «Почётный сквозняк»", "bonus": "Грамота за смелые эксперименты над статистикой"})
	if awards.is_empty():
		awards.append({"icon": "🎖", "title": "«Стабильный стационар»", "bonus": "+$1000 поощрительного гранта"})
		total_grant += 1000; total_rep += 8

	if total_grant > 0:
		sim.cash("grants", total_grant)
		sim.S.earn = sim.gnum(sim.S, "earn", 0) + total_grant
	if total_rep > 0:
		sim.S.rep = minf(1000.0, float(sim.S.rep) + float(total_rep))
	var summary := {
		"year": year_n,
		"awards": awards,
		"grant": total_grant,
		"rep": total_rep,
	}
	sim.S.last_awards = summary
	sim.S.awards_won = int(sim.S.get("awards_won", 0)) + 1
	sim.snd("award")
	var titles := PackedStringArray()
	for a in awards: titles.append(str(a.icon) + " " + str(a.title))
	sim.events.append(["awards", summary])
	sim.msg("🏆 Итоги %d-го года Минздрава: %s (+$%d)!" % [year_n, ", ".join(titles), total_grant], true)
	return summary

# ---------- 7. Department Paint Themes & Hospital Name ----------

static func set_room_paint(sim, room_id: int, paint_key: String) -> bool:
	if not PAINT_THEMES.has(paint_key): return false
	var r = sim.room_by_id(room_id)
	if r == null: return false
	var base = sim.room_by_id(r.par) if r.get("par") else r
	if base == null: return false
	for slot in sim.v25Group(base):
		if paint_key == "": slot.erase("paint")
		else: slot.paint = paint_key
	sim.snd("click")
	sim.msg("🎨 Оформление «%s»: %s" % [sim.drm(base.type).name, str(PAINT_THEMES[paint_key].label)])
	return true

static func hospital_name(sim) -> String:
	var n := str(sim.S.get("hosp_name", ""))
	return n if n != "" else "Больница «Карачун»"

static func set_hospital_name(sim, title: String) -> void:
	var clean := title.strip_edges().left(32)
	if clean == "": clean = "Больница «Карачун»"
	sim.S.hosp_name = clean
	sim.msg("🏥 Новое имя на вывеске: " + clean)

# ---------- 8. Monthly Analytics & Achievements ----------

static func record_monthly_snapshot(sim) -> void:
	if not (sim.S.get("history") is Array): sim.S.history = []
	var previous: Dictionary = sim.S.history.back() if not sim.S.history.is_empty() and sim.S.history.back() is Dictionary else {}
	var month := maxi(int(sim.S.day) / Sim.MONTH_DAYS, int(previous.get("m", 0)) + 1)
	sim.S.history.append({
		"m": month,
		"money": roundi(float(sim.S.money)),
		"profit": _ledger_profit(sim),
		"cured": int(sim.S.cured),
		"cured_month": maxi(0, int(sim.S.cured) - int(previous.get("cured", sim.S.get("history_base_cured", 0)))),
		"rep": roundi(float(sim.S.rep)),
	})
	if sim.S.history.size() > 18:
		sim.S.history.pop_front()

static func _ledger_profit(sim) -> int:
	var total := 0.0
	for amount in sim.S.get("ledger", {}).values(): total += float(amount)
	return roundi(total)

static func analytics_months(sim, include_current := false) -> Array[Dictionary]:
	var hist: Array = sim.S.get("history", []).filter(func(entry): return entry is Dictionary)
	var records: Array[Dictionary] = []
	# Older archives capped at 18 records and reused the same month number.
	# Reconstruct their sequence from the calendar without rewriting saves.
	var month := maxi(1, int(sim.S.day) / Sim.MONTH_DAYS - hist.size() + 1)
	var prior := int(sim.S.get("history_base_cured", 0))
	for entry in hist:
		var record: Dictionary = entry.duplicate()
		record.m = month
		if not record.has("cured_month") and (not records.is_empty() or month == 1):
			record.cured_month = maxi(0, int(record.get("cured", 0)) - prior)
		prior = int(record.get("cured", 0))
		records.append(record)
		month += 1
	if include_current:
		records.append({"m": month, "profit": _ledger_profit(sim),
			"cured_month": maxi(0, int(sim.S.cured) - prior), "live": true})
	return records

static func evaluate_achievements(sim) -> Array[String]:
	if not (sim.S.get("ach") is Dictionary): sim.S.ach = {}
	var newly: Array[String] = []
	var checks := {
		"first_cure": int(sim.S.get("cured", 0)) >= 10,
		"rich_clinic": float(sim.S.get("money", 0.0)) >= 100000.0 and not bool(sim.S.get("sandbox", false)),
		"ghostbuster": int(sim.S.get("ghosts_caught", 0)) >= 1,
		"three_stars": int(sim.S.get("stars", 0)) >= 3,
		"claw_master": int(sim.S.get("claw_moves", 0)) >= 3,
		"architect": int(sim.S.get("remodels", 0)) >= 1,
		"tech_pioneer": (sim.S.get("techs") is Dictionary) and not (sim.S.techs as Dictionary).is_empty(),
		"academy_dean": int(sim.S.get("graduates", 0)) >= 1,
		"golden_syringe": int(sim.S.get("awards_won", 0)) >= 1,
		"climate_pro": sim.S.items.any(func(i): return i.type == "radiator") and sim.S.items.any(func(i): return i.type == "ac_unit"),
	}
	for aid in checks:
		if checks[aid] and not sim.S.ach.has(aid):
			sim.S.ach[aid] = 1
			newly.append(aid)
			for def in ACHIEVEMENTS:
				if def.id == aid:
					sim.msg("🏅 %s" % str(def.title), true)
					sim.events.append(["ach", aid])
					break
	return newly

static func restore(sim) -> void:
	if int(sim.S.day) >= Sim.MONTH_DAYS and sim.S.get("history", []).is_empty():
		sim.S.get_or_add("history_base_cured", int(sim.S.cured))
	for s in sim.S.staff:
		if s.state == "class_study" and sim.room_by_id(s.get("class_id")) == null:
			s.state = "idle"
			s.erase("class_id"); s.erase("class_t"); s.erase("class_spec")

static func valid_state(s: Dictionary) -> bool:
	if s.has("techs") and not (s.techs is Dictionary): return false
	if s.has("history") and not (s.history is Array): return false
	if s.has("ach") and not (s.ach is Dictionary): return false
	if s.get("power_outage") != null and not (s.power_outage is Dictionary): return false
	return true
