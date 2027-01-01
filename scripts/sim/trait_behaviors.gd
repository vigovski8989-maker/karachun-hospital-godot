class_name TraitBehaviors
extends RefCounted

# Live simulation behaviors for Staff Traits (including Coffee Boost, Neatness, Charmer,
# Amorous Handyman corridor flirting & Staffroom Tryst with flying projectiles at intruders)
# and Patient Personality Traits (Thirsty, Fastidious, Rowdy, Blogger, Chilly, Generous).

const PATIENT_TRAITS := {
	"thirsty": {
		"icon": "🥤", "name": "Жаждущий",
		"desc": "Ищет автомат с газировкой (+выручка и терпение). Без напитков раздражается быстрее.",
	},
	"fastidious": {
		"icon": "🧼", "name": "Чистюля",
		"desc": "Терпеть не может мусор и грязный туалет, но оставляет +$90 чаевых за идеальную чистоту.",
	},
	"rowdy": {
		"icon": "😤", "name": "Скандалист",
		"desc": "Нетерпелив и норовит пролезть вперёд в очереди, если рядом нет санитара.",
	},
	"blogger": {
		"icon": "📱", "name": "Блогер",
		"desc": "Снимает обзоры коридоров в «Карачун-Грам» прямо из очереди.",
	},
	"chilly": {
		"icon": "🥶", "name": "Мерзляк",
		"desc": "Обожает сидеть у тёплых батарей; на сквозняке теряет терпение быстрее.",
	},
	"generous": {
		"icon": "💝", "name": "Добряк",
		"desc": "Спокойно ждёт приёма, подбадривает соседей и оставляет $120 на чай при выписке после лечения.",
	},
}
const PAT_TRAIT_KEYS := ["thirsty", "fastidious", "rowdy", "blogger", "chilly", "generous"]

const FLIRT_PAIRS := [
	["💘 Сестричка, у вас пульс шалит или это мой разводной ключ?", "🤭 Ой, товарищ завхоз, тут же пациенты ходят!"],
	["💘 Девушка, давайте проверим диван в ординаторской на скрип!", "😘 Только на пять минуток, пока старшая не видит!"],
	["💘 Какая встреча в коридоре! У вас халатик просто огонь!", "🤭 Тише вы, у меня анализы в руках остынут!"],
	["💘 Может, внеплановый техосмотр наедине?", "😊 Ну разве что профилактический, в комнате отдыха!"],
]
const CLINICAL_FLIRT_PAIRS := [
	["💘 Личный консилиум после обхода?", "🤭 Запишу в календарь как «особо важный приём»."],
	["💘 Кажется, рядом с вами пульс выше нормы.", "😊 Проверим ещё раз за чашкой кофе?"],
	["💘 На двоих осталось одно печенье.", "🤭 Для таких случаев и придумали совместный приём."],
]

const THROWN_PROPS := [
	["boot", "резиновый сапог", "🥾 Ай! Кто кидается сапогами из ординаторской?!"],
	["mug", "кофейная кружка", "☕ Ой-ёй! Кружкой прямо в лоб — там ЗАНЯТО!"],
	["slipper", "больничный тапок", "🥿 Прицельно тапком! Извините, зайду попозже!"],
	["pillow", "диванная подушка", "😳 Ого, подушкой в нос! Не буду мешать!"],
	["wrench", "разводной ключ (муляж)", "🔧 Караул, из комнаты отдыха вещи летают!"],
]

static func _hash_int(key: String) -> int:
	return absi(key.hash())

# ---------- Patient Traits ----------

static func ensure_patient_trait(p: Dictionary) -> String:
	if p.is_empty(): return ""
	if p.has("pat_trait"):
		return str(p.get("pat_trait", ""))
	var pid: int = int(p.get("id", 1))
	var h: int = _hash_int("ptrait_v1:%d" % pid)
	# ~72% of patients have a distinct personality trait
	if (h % 100) >= 72:
		p.pat_trait = ""
		return ""
	var tk: String = str(PAT_TRAIT_KEYS[(h / 7) % PAT_TRAIT_KEYS.size()])
	p.pat_trait = tk
	return tk

static func patient_trait_label(p: Dictionary) -> String:
	var tk: String = ensure_patient_trait(p)
	if tk == "" or not PATIENT_TRAITS.has(tk): return ""
	var d: Dictionary = PATIENT_TRAITS[tk]
	return "%s %s" % [str(d.icon), str(d.name)]

static func patient_trait_desc(p: Dictionary) -> String:
	var tk: String = ensure_patient_trait(p)
	if tk == "" or not PATIENT_TRAITS.has(tk): return ""
	return str(PATIENT_TRAITS[tk].desc)

static func set_bubble(entity: Dictionary, text: String, now: float, duration := 3.8) -> void:
	entity.bubble_line = text
	entity.bubble_until = now + duration

static func clear_expired_bubble(entity: Dictionary, now: float) -> void:
	if entity.has("bubble_until") and now >= float(entity.get("bubble_until", 0.0)):
		entity.erase("bubble_line")
		entity.erase("bubble_until")

static func patient_patience_mul(sim, p: Dictionary) -> float:
	var tk: String = ensure_patient_trait(p)
	if tk == "": return 1.0
	match tk:
		"generous":
			return 0.78
		"rowdy":
			return 1.24
		"thirsty":
			var has_soda: bool = sim.S.items.any(func(i): return str(i.type) == "soda")
			return 0.92 if has_soda else 1.25
		"fastidious":
			var near_dirt: int = 0
			for l in sim.S.litter:
				if absf(float(l.x) - float(p.x)) + absf(float(l.y) - float(p.y)) <= 3.5:
					near_dirt += 1
			return 1.35 if near_dirt >= 2 else 0.92
		"chilly":
			var near_rad: bool = sim.S.items.any(func(i): return str(i.type) == "radiator" and absf(float(i.x) - float(p.x)) + absf(float(i.y) - float(p.y)) <= 4.0)
			return 0.76 if near_rad else 1.18
	return 1.0

static func on_patient_cured_bonus(sim, p: Dictionary) -> int:
	var tk: String = ensure_patient_trait(p)
	var now: float = float(sim.S.get("t", 0.0))
	if tk == "generous":
		var tip: int = 120
		sim.cash("patients", float(tip))
		sim.S.earn = sim.gnum(sim.S, "earn", 0) + float(tip)
		set_bubble(p, "💝 Спасибо за заботу! +$%d на чай!" % tip, now, 4.0)
		return tip
	if tk == "fastidious":
		var clean_hall: bool = sim.S.litter.size() <= 1 and not sim._wc_all_dirty()
		if clean_hall:
			var tip2: int = 90
			sim.cash("patients", float(tip2))
			sim.S.earn = sim.gnum(sim.S, "earn", 0) + float(tip2)
			set_bubble(p, "🧼 Идеальная стерильность! +$%d" % tip2, now, 4.0)
			return tip2
	return 0

static func tick_patient(sim, p: Dictionary, dt: float) -> void:
	var now: float = float(sim.S.get("t", 0.0))
	clear_expired_bubble(p, now)
	if p.state in ["dead", "leave", "treat", "enter"] or bool(p.get("healed", false)):
		p.erase("_cold_now")
		p.erase("_warm_hands_until")
		return
	var tk: String = ensure_patient_trait(p)
	if tk == "": return
	p._pt_t = float(p.get("_pt_t", 0.0)) + dt
	if float(p._pt_t) < 6.5:
		return
	p._pt_t = 0.0
	var h: int = _hash_int("pt_act:%d:%d" % [int(p.id), int(now)])

	match tk:
		"thirsty":
			var best_soda = null
			var best_d: float = 18.0
			for it in sim.S.items:
				if str(it.type) == "soda":
					var d: float = absf(float(it.x) - float(p.x)) + absf(float(it.y) - float(p.y))
					if d < best_d:
						best_d = d; best_soda = it
			if best_soda != null and not bool(p.get("drank_soda", false)):
				p.drank_soda = true
				sim.cash("sales", 25.0)
				sim.S.earn = sim.gnum(sim.S, "earn", 0) + 25.0
				p.pat = minf(100.0, float(p.pat) + 20.0)
				set_bubble(p, "🥤 Холодная газировка — красота! (+$25)", now, 3.6)
			elif best_soda == null and (h % 4) == 0:
				p.thought = "🥤"
				set_bubble(p, "🥤 В горле пересохло, а автомата нет…", now, 3.2)
		"fastidious":
			var near_l: int = 0
			for l in sim.S.litter:
				if absf(float(l.x) - float(p.x)) + absf(float(l.y) - float(p.y)) <= 3.5:
					near_l += 1
			if near_l >= 1 and (h % 3) == 0:
				p.thought = "🤢"
				set_bubble(p, "🧼 Фу, мусор под ногами в больнице!", now, 3.4)
		"rowdy":
			if p.state == "queue" and float(p.pat) < 68.0 and (h % 3) == 0:
				var r = sim.room_by_id(p.get("room"))
				if r != null and r.queue.size() >= 3:
					var idx: int = r.queue.find(p.id)
					if idx >= 2:
						var guard = null
						for st in sim.S.staff:
							if str(st.type) == "orderly" and absf(float(st.x) - float(p.x)) + absf(float(st.y) - float(p.y)) <= 6.5:
								guard = st
								break
						if guard != null:
							set_bubble(p, "😤 Хотел без очереди, да санитар смотрит…", now, 3.4)
							set_bubble(guard, "🛡 Спокойно, гражданин, очередь строго по талонам!", now, 3.8)
							if guard.path.is_empty():
								var gdx: float = float(p.x) - float(guard.x)
								var gdy: float = float(p.y) - float(guard.y)
								guard.dir = (0 if gdx >= 0.0 else 2) if absf(gdx) >= absf(gdy) else (1 if gdy >= 0.0 else 3)
							for qpid in r.queue:
								var qp = sim.pat_by_id(qpid)
								if qp != null and int(qp.id) != int(p.id):
									qp.pat = minf(100.0, float(qp.pat) + 7.0)
							S_count_inc(sim, "orderly_calmed")
						else:
							var prev_id: int = int(r.queue[idx - 1])
							var victim = sim.pat_by_id(prev_id)
							if victim != null and not victim.get("emg") and r.busy != prev_id:
								r.queue[idx] = prev_id
								r.queue[idx - 1] = p.id
								victim.pat = maxf(8.0, float(victim.pat) - 9.0)
								set_bubble(p, "😤 Мне только спросить! Пропустите!", now, 3.8)
								set_bubble(victim, "😠 Эй! Куда без талона?!", now, 3.5)
		"chilly":
			var near_rad = null
			for it in sim.S.items:
				if str(it.type) == "radiator" and absf(float(it.x) - float(p.x)) + absf(float(it.y) - float(p.y)) <= 4.2:
					near_rad = it
					break
			if near_rad != null:
				p._cold_now = false
				p._warm_hands_until = now + 4.8
				p.pat = minf(100.0, float(p.pat) + 9.0)
				if (h % 2) == 0:
					set_bubble(p, "🔥 Ух, тёпленькая батарея — красота!", now, 3.6)
			else:
				p._cold_now = true
				if (h % 3) == 0:
					p.thought = "🥶"
					set_bubble(p, "🥶 Брр, сквозняк в коридоре! Где батарея?..", now, 3.4)
		"blogger":
			if p.state == "queue" and (h % 4) == 0:
				var comf: float = sim.comfortAt(roundi(float(p.x)), roundi(float(p.y)))
				set_bubble(p, "📸 Стрим из «Карачуна»: уют на пятёрку!" if comf >= 4.0 else "📸 Снимаю очередь для подписчиков…", now, 3.5)
		"generous":
			if p.state == "queue" and (h % 3) == 0:
				for near_p in sim.S.pats:
					if near_p.id != p.id and near_p.state == "queue" and absf(float(near_p.x) - float(p.x)) + absf(float(near_p.y) - float(p.y)) <= 2.5:
						near_p.pat = minf(100.0, float(near_p.pat) + 5.0)
						set_bubble(p, "😊 Не переживайте, врачи тут отличные!", now, 3.2)
						break

# ---------- Coffee Boost & Staff Quirks ----------

static func on_coffee_finished(sim, s: Dictionary) -> bool:
	var now: float = float(sim.S.get("t", 0.0))
	var is_addict: bool = str(s.get("trait", "")) == "coffee_addict"
	var dur_days: float = 7.0 if is_addict else 5.0
	s.coffee_boost = now + sim.DAY * dur_days
	s.fat = maxf(0.0, float(s.get("fat", 0.0)) - (46.0 if is_addict else 22.0))
	S_count_inc(sim, "coffees_drunk")
	if is_addict:
		set_bubble(s, "☕⚡ Двойной эспрессо! Скорость +38%!", now, 4.8)
		# If sufficiently refreshed, skip the sofa nap and rush right back to work!
		if float(s.fat) <= 38.0:
			var r = sim.room_by_id(s.get("room"))
			if r != null:
				var sp: Dictionary = sim.spotStaff(r)
				if sim.goTo(s, sp.x, sp.y):
					s.state = "goto"
					return true
			s.state = "idle"
			return true
	else:
		set_bubble(s, "☕ Бодрящий кофе! (+20% к работе)", now, 4.2)
	return false

static func S_count_inc(sim, key: String) -> void:
	sim.S[key] = int(sim.S.get(key, 0)) + 1

static func has_coffee_boost(sim, s: Dictionary) -> bool:
	if s == null or s.is_empty(): return false
	return float(s.get("coffee_boost", 0.0)) > float(sim.S.get("t", 0.0))

static func coffee_speed_mul(sim, s: Dictionary) -> float:
	if not has_coffee_boost(sim, s): return 1.0
	return 1.38 if str(s.get("trait", "")) == "coffee_addict" else 1.20

static func coffee_walk_mul(sim, s: Dictionary) -> float:
	if not has_coffee_boost(sim, s): return 1.0
	return 1.20 if str(s.get("trait", "")) == "coffee_addict" else 1.08

static func maybe_proactive_coffee(sim, s: Dictionary) -> bool:
	if str(s.get("trait", "")) != "coffee_addict": return false
	if has_coffee_boost(sim, s): return false
	var now: float = float(sim.S.get("t", 0.0))
	if now < float(s.get("next_coffee_try", 8.0)): return false
	s.next_coffee_try = now + 10.0
	# Don't interrupt active treatment/repair
	if s.type == "handyman":
		if s.state != "idle": return false
	else:
		if s.state not in ["work", "idle"]: return false
		var r = sim.room_by_id(s.get("room"))
		if r != null and (r.busy != null or r.queue.size() >= 3): return false
		if float(s.get("fat", 0.0)) < 24.0 and now < 22.0: return false
	var sr = sim.first_room("staffroom")
	if sr != null and not is_tryst_in_room(sim, int(sr.id)):
		var cspot: Dictionary = RoomAddons.pick_free_coffee_spot(sim, sr, s)
		if not cspot.is_empty():
			if s.get("vs"):
				if s.vs.ph == "sat": sim.leaveSeat(s)
				s.next_coffee_try = now + .2
				return true
			if sim.goTo(s, int(cspot.x), int(cspot.y)):
				var r0 = sim.room_by_id(s.get("room"))
				if r0 != null: sim.handOver(s, r0)
				s.coffee_tx = int(cspot.x)
				s.coffee_ty = int(cspot.y)
				s.coffee_dir = int(cspot.face_dir)
				s.state = "tocoffee"
				set_bubble(s, "☕ Срочно за кофеином!", now, 3.2)
				return true
	# Fallback: quick canned espresso from a corridor vending machine!
	for it in sim.S.items:
		if str(it.type) == "soda" and absf(float(it.x) - float(s.x)) + absf(float(it.y) - float(s.y)) <= 1.5:
			s.coffee_boost = now + sim.DAY * 5.0
			s.fat = maxf(0.0, float(s.get("fat", 0.0)) - 20.0)
			set_bubble(s, "☕ Баночный эспрессо из автомата! +38% к темпу!", now, 4.2)
			return true
	return false

# ---------- Amorous Handyman Corridor Flirting & Staffroom Tryst ----------

static func is_tryst_in_room(sim, room_id: int) -> bool:
	var tr = sim.S.get("tryst_scene")
	return tr is Dictionary and tr.get("phase") == "active" and int(tr.get("room", -1)) == room_id and sim.S.t < tr.until

static func is_in_romance_lock(sim, s: Dictionary) -> bool:
	var now: float = float(sim.S.get("t", 0.0))
	if float(s.get("flirt_until", 0.0)) > now:
		return true
	var tr = sim.S.get("tryst_scene")
	if tr is Dictionary and now < float(tr.get("until", 0.0)):
		var sid: int = int(s.id)
		if sid == int(tr.get("a", -1)) or sid == int(tr.get("b", -1)):
			return true
	return false

static func tick_staff_individual(sim, s: Dictionary, dt: float) -> bool:
	var now: float = float(sim.S.get("t", 0.0))
	clear_expired_bubble(s, now)
	var tid: String = str(s.get("trait", ""))

	# 1. Neat staff walking in corridors pick up nearby litter automatically!
	if tid == "neat" and s.path.size() > 0 and sim.roomAt(roundi(float(s.x)), roundi(float(s.y))) == null:
		for i in range(sim.S.litter.size() - 1, -1, -1):
			var lit: Dictionary = sim.S.litter[i]
			if not lit.get("v") and absf(float(lit.x) - float(s.x)) + absf(float(lit.y) - float(s.y)) <= 0.95:
				sim.S.litter.remove_at(i)
				set_bubble(s, "🧼 Подберу бумажку — люблю порядок!", now, 2.6)
				break

	# 1b. Neat staff in an unbusy room polish instruments (+3% machine condition) & clear room litter!
	if tid == "neat" and s.state == "work" and s.path.is_empty() and s.get("vs") == null:
		s._neat_t = float(s.get("_neat_t", 0.0)) + dt
		if float(s._neat_t) >= 18.0:
			s._neat_t = 0.0
			var rm_n = sim.room_by_id(s.get("room"))
			if rm_n != null and rm_n.get("busy") == null:
				for i in range(sim.S.litter.size() - 1, -1, -1):
					var rl: Dictionary = sim.S.litter[i]
					if not rl.get("v") and sim.roomAt(roundi(float(rl.x)), roundi(float(rl.y))) == rm_n:
						sim.S.litter.remove_at(i)
						break
				s._polish_until = now + 3.2
				S_count_inc(sim, "neat_polishes")
				if rm_n.has("cond") and not bool(rm_n.get("broken", false)) and float(rm_n.get("cond", 100.0)) < 99.5:
					rm_n.cond = minf(100.0, float(rm_n.get("cond", 100.0)) + 3.0)
					set_bubble(s, "🧼 Протру датчик спиртом — приборы блестят! (+3%)", now, 3.4)
				else:
					set_bubble(s, "🧼 На рабочем месте — ни единой пылинки!", now, 3.0)

	# 2. Charmer staff periodically cheer up waiting patients outside their door!
	if tid == "charmer" and s.state == "work":
		s._charm_t = float(s.get("_charm_t", 0.0)) + dt
		if float(s._charm_t) >= 16.0:
			s._charm_t = 0.0
			var rm = sim.room_by_id(s.get("room"))
			if rm != null and not rm.queue.is_empty():
				for pid in rm.queue:
					var qp = sim.pat_by_id(pid)
					if qp != null:
						qp.pat = minf(100.0, float(qp.pat) + 9.0)
				set_bubble(s, "😊 Не скучаем, сейчас всех примем!", now, 3.2)

	# 2b. Prima Donna / salary-demanding staff strike an expressive pose when unbusy!
	if (tid == "prima_donna" or bool(s.get("raise_wanted", false))) and s.state in ["work", "idle"] and s.path.is_empty():
		s._prima_t = float(s.get("_prima_t", 0.0)) + dt
		if float(s._prima_t) >= 22.0:
			s._prima_t = 0.0
			var rm_p = sim.room_by_id(s.get("room"))
			if rm_p == null or rm_p.get("busy") == null:
				s._prima_until = now + 3.4
				if bool(s.get("raise_wanted", false)):
					set_bubble(s, "👑 С моим талантом давно пора поднять оклад!", now, 3.6)
				else:
					set_bubble(s, "👑 Такого специалиста на руках носить надо!", now, 3.2)

	# 2c. Gossip staff exchange quick breakroom/corridor chatter with nearby idle/resting colleagues!
	if tid == "gossip" and s.state in ["rest", "idle"] and s.path.is_empty() and not is_in_romance_lock(sim, s):
		s._gossip_t = float(s.get("_gossip_t", 0.0)) + dt
		if float(s._gossip_t) >= 20.0:
			s._gossip_t = 0.0
			for pal in sim.S.staff:
				if int(pal.id) != int(s.id) and pal.state in ["rest", "idle"] and not is_in_romance_lock(sim, pal):
					if absf(float(pal.x) - float(s.x)) + absf(float(pal.y) - float(s.y)) <= 2.4:
						set_bubble(s, "💬 Слышали новость? В минздраве опять проверка!", now, 3.4)
						set_bubble(pal, "🤭 Да ладно?! Расскажи за чаем!", now, 3.4)
						break

	# 3. Proactive coffee run for coffee_addict (including handyman!)
	if tid == "coffee_addict" and not is_in_romance_lock(sim, s) and maybe_proactive_coffee(sim, s):
		return true
	if s.state == "staffroom_dodge":
		if sim.move(s, dt): _return_to_post(sim, s)
		return true

	# 4. Active corridor flirt lock: stand close facing partner, then optionally head to staffroom!
	if float(s.get("flirt_until", 0.0)) > now:
		s.v = 0.0
		var partner = sim.staff_by_id(s.get("flirt_with"))
		if partner != null:
			var dx: float = float(partner.x) - float(s.x)
			var dy: float = float(partner.y) - float(s.y)
			if absf(dx) >= absf(dy):
				s.dir = 0 if dx >= 0.0 else 2
			else:
				s.dir = 1 if dy >= 0.0 else 3
		return true
	elif s.has("flirt_until"):
		var invite_sr: bool = bool(s.get("flirt_to_sr", false))
		var pid_f: int = int(s.get("flirt_with", -1))
		s.erase("flirt_until")
		s.erase("flirt_with")
		s.erase("flirt_to_sr")
		if invite_sr:
			var partner2 = sim.staff_by_id(pid_f)
			var sr = sim.first_room("staffroom")
			if partner2 != null and sr != null and _begin_staffroom_tryst(sim, sr, s, partner2):
				return true

	# 5. Active staffroom tryst lock: stay at the sofa together!
	var tr = sim.S.get("tryst_scene")
	if tr is Dictionary and now < float(tr.get("until", 0.0)):
		var sid: int = int(s.id)
		if sid == int(tr.get("a", -1)) or sid == int(tr.get("b", -1)):
			var tx: float = float(tr.get("ax" if sid == int(tr.get("a", -1)) else "bx", s.x))
			var ty: float = float(tr.get("ay" if sid == int(tr.get("a", -1)) else "by", s.y))
			if absf(float(s.x) - tx) + absf(float(s.y) - ty) > 0.35:
				if s.path.is_empty():
					sim.goTo(s, roundi(tx), roundi(ty))
				sim.move(s, dt, 2.7)
			else:
				s.x = lerpf(float(s.x), tx, minf(1.0, dt * 6.0))
				s.y = lerpf(float(s.y), ty, minf(1.0, dt * 6.0))
				s.path = []
				s.dir = 0 if tx < float(tr.ax) + float(tr.bx) - tx else 2     # face to face
			return true
	return false

static func _can_flirt_in_corridor(sim, s: Dictionary) -> bool:
	if s.state not in ["idle", "torest", "tocoffee", "goto"]: return false
	if s.get("vs") != null or s.get("oa") != null or s.get("body") != null: return false
	if sim.roomAt(roundi(float(s.x)), roundi(float(s.y))) != null: return false
	var r = sim.room_by_id(s.get("room"))
	return not sim.staff_engaged(s) and (not r or r.queue.size() <= 1 and not _urgent_at_post(sim, r))

static func _urgent_at_post(sim, room: Dictionary) -> bool:
	for post in sim.v25Group(room):
		for id in post.queue:
			var p = sim.pat_by_id(id)
			if p and (p.get("emg") or p.health < 55.0): return true
	return false

const TRYST_GAP := 0.56     # m between the two: in each other's arms, not in each other
static func _begin_staffroom_tryst(sim, sr: Dictionary, first: Dictionary, second: Dictionary) -> bool:
	if first.id == second.id or sim.S.get("tryst_scene") != null: return false
	if not StaffProfiles.man_and_woman(first, second): return false
	for person in [first, second]:
		var post = sim.room_by_id(person.get("room"))
		if person.state not in ["idle", "goto", "rest", "torest", "coffee", "tocoffee"] or sim.staff_engaged(person) or (post and _urgent_at_post(sim, post)):
			return false
	var center := Vector2i(sr.x + int(sr.w / 2), sr.y + int(sr.h / 2))
	var tiles: Array[Vector2i] = []
	for y in range(int(sr.y) + 1, int(sr.y + sr.h) - 1):
		for x in range(int(sr.x) + 1, int(sr.x + sr.w) - 1):
			if sim.walk(x, y): tiles.append(Vector2i(x, y))
	tiles.sort_custom(func(a, b): return (a - center).length_squared() < (b - center).length_squared())
	# Each has a tile of his own and the two stand close on either side of the line between them: on one tile they would walk
	# into each other. Where no two free tiles lie side by side, they share one.
	var places: Array = []
	for left in tiles:
		if left + Vector2i.RIGHT in tiles: places.append([left, left + Vector2i.RIGHT])
	for spot in tiles: places.append([spot, spot])
	for place in places:
		# whoever is nearer takes the nearer side, so that they do not cross on the way
		if (Vector2(first.x - second.x, first.y - second.y)).dot(Vector2(place[1] - place[0])) > 0.0: place = [place[1], place[0]]
		var first_path = sim.path(first.x, first.y, place[0].x, place[0].y)
		var second_path = sim.path(second.x, second.y, place[1].x, place[1].y)
		if first_path == null or second_path == null: continue
		var middle := (float(place[0].x) + float(place[1].x)) * .5
		var aside := TRYST_GAP * (.5 if place[0].x > place[1].x else -.5)
		for person in [first, second]:
			sim.clearSeat(person)
			person.oa = null
			person.task = null
			person.mop = false
			person.restKey = null
			person.erase("flirt_until")
			person.erase("flirt_with")
			person.erase("flirt_to_sr")
			person.state = "tryst"
		first.path = first_path
		second.path = second_path
		var travel := maxf(12.0, maxi(first_path.size(), second_path.size()) * 0.95 + 6.0)
		sim.S.tryst_scene = {
			"room": int(sr.id), "a": int(first.id), "b": int(second.id),
			"ax": middle + aside, "ay": float(place[0].y),
			"bx": middle - aside, "by": float(place[1].y),
			"phase": "approach", "until": sim.S.t + travel,
			"next_heart": 0.0, "throw_cd": 0.0,
		}
		return true
	return false

static func _return_to_post(sim, worker: Dictionary) -> void:
	worker.path = []
	var post = sim.room_by_id(worker.get("room"))
	if post and post.staff == worker.id:
		var stand: Dictionary = sim.spotStaff(post)
		if sim.goTo(worker, stand.x, stand.y):
			worker.state = "goto"
			return
		post.staff = null
	worker.room = null
	worker.state = "idle"

static func _end_tryst(sim, tr: Dictionary, completed: bool) -> void:
	sim.S.erase("tryst_scene")
	for id in [tr.get("a"), tr.get("b")]:
		var worker = sim.staff_by_id(id)
		if not worker or worker.state != "tryst": continue
		if completed:
			worker.fat = maxf(0.0, float(worker.fat) - 28.0)
			worker.inspired_until = sim.S.t + sim.DAY * 2.0
			set_bubble(worker, "❤️ Отличный перерыв! +25% к работе", sim.S.t, 4.5)
		else:
			worker.erase("bubble_line")
			worker.erase("bubble_until")
		_return_to_post(sim, worker)

static func tick_romance_and_tryst(sim, _dt: float) -> void:
	var now: float = sim.S.t
	var tr = sim.S.get("tryst_scene")
	if tr is Dictionary:
		var sr = sim.room_by_id(tr.get("room"))
		var a = sim.staff_by_id(tr.get("a"))
		var b = sim.staff_by_id(tr.get("b"))
		if not sr or not a or not b or a.state != "tryst" or b.state != "tryst":
			_end_tryst(sim, tr, false)
			return
		var inside: bool = sim.roomAt(roundi(a.x), roundi(a.y)) == sr and sim.roomAt(roundi(b.x), roundi(b.y)) == sr
		if now >= tr.until:
			_end_tryst(sim, tr, inside and tr.phase == "active")
			return
		if tr.phase == "approach":
			if not inside or not a.path.is_empty() or not b.path.is_empty(): return
			tr.phase = "active"
			tr.until = now + 10.5
			set_bubble(a, "❤️ Закрывай дверь, у нас личный консилиум!", now, 5.0)
			set_bubble(b, "💋 Хи-хи, только бы никто не вошёл!", now, 5.0)
			S_count_inc(sim, "romances")
			sim.msg("💘 %s и %s уединились в ординаторской." % [a.name, b.name])
		if inside and now >= tr.next_heart:
			tr.next_heart = now + 1.15
			sim.events.append(["hearts_fx", [float(a.x + b.x) * 0.5, float(a.y + b.y) * 0.5, 4]])
		if inside and now >= tr.throw_cd:
			_check_and_repel_intruders(sim, sr, tr, a, b, now)
		return

	# B) Scan every ~1.2s for Amorous Handyman / Staff corridor flirting OR spontaneous staffroom tryst!
	if now < float(sim.S.get("_rom_scan_next", 4.0)) or now < float(sim.S.get("romance_quiet_until", 0.0)):
		return
	sim.S._rom_scan_next = now + 1.25

	# B1: Spontaneous tryst if an amorous/gossip male & female staff are already inside staffroom alone!
	var sr0 = sim.first_room("staffroom")
	if sr0 != null:
		var inside_sr: Array = sim.S.staff.filter(func(st):
			return sim.roomAt(roundi(float(st.x)), roundi(float(st.y))) == sr0 and st.state in ["rest", "coffee", "idle"])
		if inside_sr.size() == 2:
			var s1: Dictionary = inside_sr[0]
			var s2: Dictionary = inside_sr[1]
			var has_amor: bool = str(s1.get("trait", "")) in ["amorous", "gossip"] or str(s2.get("trait", "")) in ["amorous", "gossip"]
			var doctor_pair: bool = "doctor" in [s1.type, s2.type] and _hash_int("rest:%d:%d:%d" % [s1.id, s2.id, floori(now / 10.0)]) % 100 < 30
			if StaffProfiles.man_and_woman(s1, s2) and (has_amor or doctor_pair) and now >= float(s1.get("flirt_cd", 0.0)) and now >= float(s2.get("flirt_cd", 0.0)):
				if _begin_staffroom_tryst(sim, sr0, s1, s2):
					s1.flirt_cd = now + 55.0
					s2.flirt_cd = now + 55.0
					sim.S.romance_quiet_until = now + 40.0
					return

	for s in sim.S.staff:
		var amorous: bool = s.get("trait") == "amorous"
		if not amorous and (s.type != "doctor" or not sr0 or sim.S.cured < 5): continue
		if now < float(s.get("flirt_cd", 0.0)) or is_in_romance_lock(sim, s): continue
		if not _can_flirt_in_corridor(sim, s): continue
		for target in sim.S.staff:
			if target.id == s.id: continue
			if not StaffProfiles.man_and_woman(s, target): continue
			if s.type == "handyman" and target.type not in ["nurse", "receptionist"]: continue
			if now < float(target.get("flirt_cd", 0.0)) or is_in_romance_lock(sim, target): continue
			if float(target.get("sr_ban_until", 0.0)) > now: continue
			if not _can_flirt_in_corridor(sim, target): continue
			var dist: float = absf(float(s.x) - float(target.x)) + absf(float(s.y) - float(target.y))
			if dist <= 3.2:
				var match_roll := _hash_int("flirt:%d:%d:%d" % [int(s.id), int(target.id), floori(now / 8.0)])
				if not amorous and match_roll % 100 >= 28: continue
				var dialogue: Array = FLIRT_PAIRS if s.type == "handyman" and target.type in ["nurse", "receptionist"] else CLINICAL_FLIRT_PAIRS
				var lines: Array = dialogue[match_roll % dialogue.size()]
				s.flirt_until = now + 4.2
				target.flirt_until = now + 4.2
				s.flirt_with = int(target.id)
				target.flirt_with = int(s.id)
				s.flirt_cd = now + 55.0
				target.flirt_cd = now + 55.0
				sim.S.romance_quiet_until = now + 32.0
				var go_sr: bool = sr0 != null and (_hash_int("gosr:%d:%d" % [int(s.id), int(now)]) % 100) < 65
				s.flirt_to_sr = go_sr
				set_bubble(s, str(lines[0]), now, 4.2)
				set_bubble(target, str(lines[1]), now, 4.2)
				sim.events.append(["hearts_fx", [float(s.x + target.x) * 0.5, float(s.y + target.y) * 0.5, 6]])
				sim.msg("💘 %s и %s обменялись комплиментами в коридоре." % [s.name, target.name])
				return

static func _check_and_repel_intruders(sim, sr: Dictionary, tr: Dictionary, a: Dictionary, b: Dictionary, now: float) -> void:
	var door: Dictionary = sr.get("door", {"x": sr.x, "y": sr.y})
	var out_tile: Dictionary = sim.doorOut(sr)
	var victim = null
	var is_pat: bool = false
	for other in sim.S.staff:
		var oid: int = int(other.id)
		if oid == int(tr.get("a", -1)) or oid == int(tr.get("b", -1)): continue
		if other.state not in ["idle", "goto", "torest", "tocoffee", "rest", "coffee"]: continue
		if float(other.get("sr_ban_until", 0.0)) > now: continue
		var in_sr: bool = sim.roomAt(roundi(float(other.x)), roundi(float(other.y))) == sr
		var at_door: bool = absf(float(other.x) - float(door.x)) + absf(float(other.y) - float(door.y)) <= 1.25 and other.state in ["torest", "tocoffee", "rest", "coffee"]
		if in_sr or at_door:
			victim = other
			break
	if victim == null:
		for p in sim.S.pats:
			if float(p.get("sr_ban_until", 0.0)) > now: continue
			if sim.roomAt(roundi(float(p.x)), roundi(float(p.y))) == sr:
				victim = p; is_pat = true; break
	if victim == null:
		return

	tr.throw_cd = now + 1.4
	var pick_idx: int = _hash_int("throw:%d:%d" % [int(victim.id), int(now * 10.0)]) % THROWN_PROPS.size()
	var prop_def: Array = THROWN_PROPS[pick_idx]
	var prop_kind: String = str(prop_def[0])
	var prop_name: String = str(prop_def[1])
	var yell_line: String = str(prop_def[2])

	var sx: float = (float(a.x) + float(b.x)) * 0.5
	var sy: float = (float(a.y) + float(b.y)) * 0.5
	sim.events.append(["throw_prop", [sx, sy, float(victim.x), float(victim.y), prop_kind, int(victim.id)]])
	sim.snd("bad")
	S_count_inc(sim, "tryst_throws")

	victim.sr_ban_until = now + 9.0
	set_bubble(victim, yell_line, now, 4.6)
	set_bubble(a, "😠 Кыш отсюда, ЗАНЯТО!", now, 3.2)

	# Kick the intruder back out into the corridor away from the door!
	if not is_pat:
		if victim.get("vs") != null:
			sim.clearSeat(victim)
		victim.oa = null
		victim.restKey = null
		victim.fat = maxf(0.0, float(victim.get("fat", 0.0)) - 22.0)
		victim.state = "staffroom_dodge"
	var flee_x: int = int(out_tile.x)
	var flee_y: int = int(out_tile.y)
	for d_off in [[0, 2], [2, 0], [-2, 0], [0, -2], [1, 2], [-1, 2], [0, 1]]:
		var tx: int = int(out_tile.x) + int(d_off[0])
		var ty: int = int(out_tile.y) + int(d_off[1])
		if sim.walk(tx, ty) and sim.roomAt(tx, ty) == null:
			flee_x = tx; flee_y = ty; break
	sim.goTo(victim, flee_x, flee_y)
	sim.msg("💥 %s %s не вовремя в ординаторскую — оттуда прилетел %s!" % [str(victim.name), StaffProfiles.verb(victim, "заглянул", "заглянула"), prop_name], true)

static func restore(sim) -> void:
	sim.S.erase("tryst_scene")
	for s in sim.S.staff:
		if s.state in ["tryst", "staffroom_dodge"]: _return_to_post(sim, s)
		s.erase("flirt_until")
		s.erase("flirt_with")
		s.erase("flirt_to_sr")
		s.erase("sr_ban_until")
