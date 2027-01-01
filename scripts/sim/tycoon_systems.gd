class_name TycoonSystems
extends RefCounted

# Core tycoon depth module:
# 1. Staff Traits, Prima Donna salary demands & Staffroom Romances
# 2. Hospital Price Policy (-20% .. +50%) & Player-chosen Shady Pharma/VIP Deals
# 3. "Karachun-Gram" Patient Social Media Feed & PR Actions
# 4. Masked Diagnoses & Botched Forced-Cure Mutations
# 5. Room Prestige / Equipment Upgrades (Tiers I-III) & Machine Sparks/Breakdowns
# 6. Queue Brawls (resolved by Orderlies)
# 7. 3-Star Level Rating & Post-Win Endless Progression

const TRAITS := {
	"tireless": {
		"icon": "💪", "name": "Двужильный",
		"desc": "Устаёт на 35% медленнее на посту.",
		"sal_k": 1.10, "fat_k": 0.65, "good": true,
	},
	"charmer": {
		"icon": "😊", "name": "Душа отделения",
		"desc": "Очередь к его кабинету теряет терпение на 25% медленнее.",
		"sal_k": 1.08, "pat_k": 0.75, "good": true,
	},
	"prodigy": {
		"icon": "🧠", "name": "Быстроучка",
		"desc": "Набирает опыт в 1.6 раза быстрее в работе и библиотеке.",
		"sal_k": 1.10, "xp_k": 1.60, "good": true,
	},
	"golden_hands": {
		"icon": "✨", "name": "Золотые руки",
		"desc": "+6% к шансу излечения и +10% к скорости приёма.",
		"sal_k": 1.14, "cure_add": 0.06, "spd_k": 1.10, "good": true,
	},
	"neat": {
		"icon": "🧼", "name": "Чистюля",
		"desc": "Уборка и ремонт на 30% быстрее; поддерживает порядок.",
		"sal_k": 1.06, "clean_k": 1.30, "good": true,
	},
	"coffee_addict": {
		"icon": "☕", "name": "Кофеман",
		"desc": "Оклад −12%. Сам бегает за эспрессо и после кофе лечит, чинит и ходит на +38% быстрее!",
		"sal_k": 0.88, "fat_k": 1.15, "coffee_spd": 1.38, "good": false,
	},
	"cynic": {
		"icon": "😒", "name": "Циник",
		"desc": "Оклад −15%. Ведёт приём на 18% быстрее, но ворчит на пациентов (−5 терпения).",
		"sal_k": 0.85, "spd_k": 1.18, "pat_hit": 5.0, "good": false,
	},
	"slob": {
		"icon": "🧃", "name": "Неряха",
		"desc": "Оклад −18%. Экономит бюджет, но без урн рядом изредка роняет стаканчик.",
		"sal_k": 0.82, "good": false,
	},
	"gossip": {
		"icon": "💬", "name": "Душа курилки",
		"desc": "Оклад −10%. Обожает сплетни и служебные романы на перерывах.",
		"sal_k": 0.90, "romance_k": 2.0, "good": false,
	},
	"amorous": {
		"icon": "💘", "name": "Любвеобильный",
		"desc": "Флиртует с коллегами в перерывах. После свидания работает на 25% быстрее два дня.",
		"sal_k": 0.94, "romance_k": 3.0, "good": false,
	},
	"prima_donna": {
		"icon": "👑", "name": "Примадонна",
		"desc": "+6% к шансу лечения, но при навыке ≥75 требует звёздную прибавку к окладу.",
		"sal_k": 1.05, "cure_add": 0.06, "good": false,
	},
}

const GOOD_TRAITS := ["tireless", "charmer", "prodigy", "golden_hands", "neat"]
const QUIRK_TRAITS := ["coffee_addict", "cynic", "slob", "gossip", "prima_donna"]
const MALE_QUIRK_TRAITS := ["amorous", "coffee_addict", "cynic", "slob", "gossip", "prima_donna"]

const PRICE_POLICIES := [
	{"k": 0.80, "label": "−20% Демпинг", "desc": "Поток больных +18%, очереди спокойнее, репутация за лечение выше"},
	{"k": 1.00, "label": "100% Стандарт", "desc": "Обычные расценки без штрафов и наценок"},
	{"k": 1.25, "label": "+25% Коммерция", "desc": "Выручка +25%, но пациенты в очередях раздражаются на 15% быстрее"},
	{"k": 1.50, "label": "+50% Обдираловка", "desc": "Выручка +50%, но очереди кипят на 35% быстрее и пишут жалобы в соцсети"},
]

const SHADY_DEALS := [
	{
		"id": "pharma_syrup",
		"title": "🧪 Испытание бодрящего сиропа",
		"desc": "Фармконцерн платит аванс $1200 и бонус $2400 за 6 вылеченных в Аптеке/Палате за 14 дней. Побочка (30%): свечение кожи или статика.",
		"advance": 1200, "reward": 2400, "target": 6, "days": 14,
	},
	{
		"id": "cheap_generics",
		"title": "💊 Партия «эконом-дженериков»",
		"desc": "Мгновенная экономия +$2000 и +$1500 через 10 дней (нужно вылечить 8 пациентов). Побочка (25%): у вылеченного в Аптеке случается приступ медвежьей болезни.",
		"advance": 2000, "reward": 1500, "target": 8, "days": 10,
	},
	{
		"id": "secret_vip",
		"title": "🕶 Тайный приём скандальной звезды",
		"desc": "Инкогнито прибывает капризная знаменитость. Вылечите без огласки за 12 дней — гонорар $4200! Если уйдёт или погибнет — скандал (−35 репутации).",
		"advance": 800, "reward": 4200, "target": 1, "days": 12,
	},
]

const PRESTIGE_COSTS := [0.0, 0.45, 0.75]
const PRESTIGE_NAMES := ["Ур. I · Базовый", "Ур. II · Комфорт+", "Ур. III · Люкс"]
const MUTATION_POOL := ["balloonhead", "monochrome", "statichair", "soapsneeze", "pixel", "lighthead"]

const NEW_DISEASES := [
	{
		"id": "lighthead", "name": "Лампоголовость",
		"desc": "Голова светится как тёплая лампа накаливания и освещает весь коридор (+2 к уюту рядом).",
		"cure": "electro", "fee": 1850, "diff": 0.48, "color": "#ffe270", "icon": "💡", "first_level": 6,
	},
	{
		"id": "kingcomplex", "name": "Королевский комплекс",
		"desc": "Пациент уверен, что он король эстрады: носит корону, поёт в золотой микрофон и ждёт аплодисментов.",
		"cure": "psych", "fee": 1750, "diff": 0.45, "color": "#ffd15c", "icon": "👑", "first_level": 2,
	},
	{
		"id": "mimecrisis", "name": "Мимический кризис",
		"desc": "Застрял в воображаемой стеклянной коробке посреди больницы и не может выбраться без психотерапевта.",
		"cure": "psych", "fee": 1600, "diff": 0.42, "color": "#d88ca8", "icon": "🎭", "first_level": 2,
	},
	{
		"id": "alphapatient", "name": "Синдром альфа-клиента",
		"desc": "Уверен, что все ему должны: щеголяет золотой цепью и норовит пролезть в очереди без талона, зля соседей.",
		"cure": "psych", "fee": 2150, "diff": 0.52, "color": "#f2a65a", "icon": "🕶", "first_level": 3,
	},
	{
		"id": "egoplastics", "name": "Бартерный тюнинг",
		"desc": "Последствия рекламной пластики по бартеру: раздутое самомнение и непрерывные селфи-репортажи.",
		"cure": "surgery", "fee": 2950, "diff": 0.62, "color": "#ff9ec4", "icon": "💋", "first_level": 3,
	},
	{
		"id": "bedface", "name": "Подушечное лицо",
		"desc": "Так крепко спал, что подушка приклеилась к щеке. Клюёт носом прямо на ходу.",
		"cure": "ward", "fee": 1500, "diff": 0.38, "color": "#a8d0ff", "icon": "🛏", "first_level": 2,
	},
]

const DIFFICULTIES := {
	"kind": {"label": "😊 Добрый", "desc": "Мягкий распад здоровья (−30%) и терпеливые очереди", "decay_k": 0.70, "pat_k": 0.75, "fee_k": 1.05, "spawn_k": 0.92},
	"normal": {"label": "⚖ Стандарт", "desc": "Классический баланс кампании", "decay_k": 1.00, "pat_k": 1.00, "fee_k": 1.00, "spawn_k": 1.00},
	"cynic": {"label": "💼 Циничный", "desc": "Выручка +20%, но злые очереди (+25%), капризы и происки конкурентов", "decay_k": 1.10, "pat_k": 1.25, "fee_k": 1.20, "spawn_k": 1.15},
	"chaos": {"label": "🔥 Аврал", "desc": "Наплыв больных +35%, быстрый износ и частые призраки", "decay_k": 1.25, "pat_k": 1.35, "fee_k": 1.25, "spawn_k": 1.35},
}
const DIFF_ORDER := ["kind", "normal", "cynic", "chaos"]

static func _hash_f(seed_key: String) -> float:
	var h: int = absi(seed_key.hash())
	return float(h % 10000) / 10000.0

static func _hash_pick(arr: Array, seed_key: String):
	var h: int = absi(seed_key.hash())
	return arr[h % arr.size()]

# ---------- 1. Staff Traits & Romances ----------

static func decorate_candidate(sim, role: String, idx: int, cand: Dictionary) -> void:
	if cand.has("trait"): return
	var day: int = int(sim.S.get("day", 0))
	var lv: int = int(sim.S.get("lv", 0))
	var key := "%s:%d:%d:%d:%s:%d" % [role, lv, day, idx, str(cand.get("name", "")), int(cand.get("skill", 50))]
	var trait_id: String
	var is_male: bool = (not StaffProfiles.is_female(cand)) if cand.has("sex") else (StaffProfiles.role_sex(role) == "m")
	var q_pool: Array = MALE_QUIRK_TRAITS if is_male else QUIRK_TRAITS
	if idx == 0:
		trait_id = str(_hash_pick(GOOD_TRAITS, key))
	elif idx == 1:
		if role == "handyman" and (absi(key.hash()) % 100) < 70:
			trait_id = "amorous"
		else:
			trait_id = str(_hash_pick(q_pool, key))
	else:
		var all_keys: Array = GOOD_TRAITS + q_pool
		trait_id = str(_hash_pick(all_keys, key))
	cand.trait = trait_id
	if idx > 0:
		var sal_k := float(TRAITS[trait_id].get("sal_k", 1.0))
		cand.salary = maxi(200, int(round(float(cand.salary) * sal_k / 10.0)) * 10)

static func apply_hire_trait(staff: Dictionary, cand: Dictionary) -> void:
	if cand.get("trait") is String and TRAITS.has(cand.trait):
		staff.trait = cand.trait

static func trait_of(staff) -> Dictionary:
	if staff == null: return {}
	var tid := str(staff.get("trait", ""))
	return TRAITS.get(tid, {})

static func trait_label(staff_or_cand) -> String:
	if staff_or_cand == null: return ""
	var tid := str(staff_or_cand.get("trait", ""))
	if not TRAITS.has(tid): return ""
	var t: Dictionary = TRAITS[tid]
	return "%s %s" % [t.icon, t.name]

static func trait_desc(staff_or_cand) -> String:
	if staff_or_cand == null: return ""
	var tid := str(staff_or_cand.get("trait", ""))
	if not TRAITS.has(tid): return ""
	return str(TRAITS[tid].desc)

static func staff_eff_mul(sim, s) -> float:
	if s == null: return 1.0
	var mul := StaffProfiles.work_speed_mul(s)
	var tr := trait_of(s)
	if not tr.is_empty():
		mul *= float(tr.get("spd_k", 1.0))
		if s.type in ["handyman", "orderly"] and (s.state in ["do", "clean"] or s.get("mop")):
			mul *= float(tr.get("clean_k", 1.0))
	mul *= TraitBehaviors.coffee_speed_mul(sim, s)
	if float(s.get("inspired_until", 0.0)) > float(sim.S.get("t", 0.0)):
		mul *= 1.25
	if float(s.get("quarrel_until", 0.0)) > float(sim.S.get("t", 0.0)):
		mul *= 0.88
	if s.get("raise_wanted"):
		mul *= 0.85
	return mul

static func staff_fat_mul(s) -> float:
	if s == null: return 1.0
	var tr := trait_of(s)
	return float(tr.get("fat_k", 1.0)) * StaffProfiles.stamina_fat_mul(s)

static func staff_xp_mul(s) -> float:
	if s == null: return 1.0
	var tr := trait_of(s)
	return float(tr.get("xp_k", 1.0))

static func grant_raise(sim, staff_id: int) -> bool:
	var s = sim.staff_by_id(staff_id)
	if s == null or not s.get("raise_wanted"): return false
	var add := 120
	s.salary = int(s.salary) + add
	s.erase("raise_wanted")
	s.inspired_until = float(sim.S.t) + sim.DAY * 5.0
	sim.msg("👑 %s %s прибавку +$%d/мес и работает с удвоенным энтузиазмом!" % [s.name, StaffProfiles.verb(s, "получил", "получила"), add])
	sim.snd("cash")
	return true

static func tick_staff_quirks(sim, dt: float) -> void:
	var now := float(sim.S.get("t", 0.0))
	for s in sim.S.staff:
		var tid := str(s.get("trait", ""))
		if tid == "slob" and s.state in ["idle", "torest", "goto"] and not sim.roomAt(roundi(s.x), roundi(s.y)):
			s.slob_t = float(s.get("slob_t", 0.0)) + dt
			if s.slob_t >= 55.0:
				s.slob_t = 0.0
				var near_bin: bool = sim.S.items.any(func(it): return str(it.type) == "bin" and absf(float(it.x) - float(s.x)) + absf(float(it.y) - float(s.y)) <= 3.5 and float(it.get("fill", 0)) < 95.0)
				if not near_bin and sim.S.litter.size() < 24 and _hash_f("slob:%d:%d" % [int(s.id), int(now)]) < 0.45:
					sim.S.litter.append({"x": float(s.x), "y": float(s.y)})
					TraitBehaviors.set_bubble(s, "🧃 Упс, стаканчик выпал…", now, 3.0)
	# Upgrade staffroom banter of a man and a woman into occasional office romances!
	var scene = sim.S.get("break_scene")
	if scene and not scene.get("romance_checked"):
		scene.romance_checked = true
		var a = sim.staff_by_id(scene.first)
		var b = sim.staff_by_id(scene.second)
		if a and b and StaffProfiles.man_and_woman(a, b):
			var chance := 0.32
			if str(a.get("trait", "")) == "gossip" or str(b.get("trait", "")) == "gossip":
				chance = 0.65
			if _hash_f("rom:%d:%d:%d" % [int(a.id), int(b.id), int(now)]) < chance:
				a.break_line = "❤️ Закрытый консилиум?"
				b.break_line = "❤️ Только никому ни слова!"
				a.inspired_until = now + sim.DAY * 4.0
				b.inspired_until = now + sim.DAY * 4.0
				a.fat = maxf(0.0, float(a.fat) - 25.0)
				b.fat = maxf(0.0, float(b.fat) - 25.0)
				sim.S.romances = int(sim.S.get("romances", 0)) + 1
				# Check if VIP is nearby to witness the office romance!
				var sr = sim.first_room("staffroom")
				if sr and sim.S.get("vip"):
					var door: Dictionary = sim.doorOut(sr)
					for vp in sim.S.pats:
						if vp.get("vip") and absf(vp.x - door.x) + absf(vp.y - door.y) <= 6.0:
							_push_post(sim, "🎩 VIP-инспектор", "Заглянул в ординаторскую, а там «внеплановый романтический консилиум»! Весёлая у вас клиника… #СлужебныйРоман", 2)
							break

# ---------- 2. Price Policy & Shady Deals ----------

static func price_mul(sim) -> float:
	return clampf(float(sim.S.get("price_k", 1.0)), 0.80, 1.50)

static func set_price_policy(sim, k: float) -> void:
	sim.S.price_k = clampf(k, 0.80, 1.50)
	var pct := roundi((sim.S.price_k - 1.0) * 100.0)
	var tag := ("+%d%%" % pct) if pct > 0 else (("%d%%" % pct) if pct < 0 else "100% (стандарт)")
	sim.msg("💵 Ценовая политика больницы: " + tag)

static func patience_policy_mul(sim, room) -> float:
	var pk := price_mul(sim)
	var mul := float(diff_cfg(sim).get("pat_k", 1.0))
	if pk < 0.99: mul *= 0.85
	elif pk > 1.35: mul *= 1.35
	elif pk > 1.10: mul *= 1.15
	if room != null:
		var tier := int(room.get("tier", 0))
		if tier == 1: mul *= 0.90
		elif tier >= 2: mul *= 0.80
		var c_add: float = RoomAddons.comfort_bonus(sim, room)
		if c_add > 0.0: mul *= maxf(0.72, 1.0 - 0.045 * c_add)
		var st = sim.staff_by_id(room.get("staff"))
		if st:
			mul *= float(trait_of(st).get("pat_k", 1.0)) * StaffProfiles.reception_calm_mul(st)
	return mul

static func arrival_policy_mul(sim) -> float:
	var pk := price_mul(sim)
	var mul := float(diff_cfg(sim).get("spawn_k", 1.0))
	if pk < 0.99: mul *= 1.18
	elif pk > 1.35: mul *= 0.88
	if float(sim.S.get("pr_until", 0.0)) > float(sim.S.get("t", 0.0)):
		mul *= 1.25
	if float(sim.S.get("hype_until", 0.0)) > float(sim.S.get("t", 0.0)):
		mul *= 1.12
	return mul

static func available_shady_deals(sim) -> Array:
	if sim.S.get("shady_active") != null: return []
	var cooldown_day := int(sim.S.get("shady_cd_day", -1))
	if int(sim.S.day) < cooldown_day: return []
	return SHADY_DEALS

static func accept_shady_deal(sim, deal_id: String) -> bool:
	if sim.S.get("shady_active") != null: return false
	var def: Dictionary = {}
	for d in SHADY_DEALS:
		if d.id == deal_id: def = d; break
	if def.is_empty(): return false
	var active := {
		"id": deal_id,
		"title": def.title,
		"progress": 0,
		"target": int(def.target),
		"due": int(sim.S.day) + int(def.days),
		"reward": int(def.reward),
	}
	sim.cash("grants", float(def.advance))
	sim.S.earn = sim.gnum(sim.S, "earn", 0) + float(def.advance)
	if deal_id == "secret_vip":
		var p: Dictionary = sim.spawnPatient()
		p.name = "Инкогнито " + p.name
		p.secret_vip = true
		p.rich = true
		p.pat = 82.0
		p.wcDone = true
		active.vip_id = int(p.id)
		sim.msg("🕶 В больницу тайно прибыл звёздный пациент %s! Аванс +$%d." % [p.name, int(def.advance)], true)
	else:
		sim.msg("%s подписан! Аванс +$%d." % [def.title, int(def.advance)], true)
	sim.S.shady_active = active
	sim.snd("cash")
	return true

static func on_shady_cure(sim, p: Dictionary, r: Dictionary) -> void:
	var active = sim.S.get("shady_active")
	if not (active is Dictionary) or active.is_empty(): return
	var id := str(active.get("id", ""))
	if id == "pharma_syrup" and r.type in ["pharmacy", "ward"]:
		active.progress = int(active.progress) + 1
		if _hash_f("syrup:%d:%d" % [int(p.id), int(sim.S.day)]) < 0.30:
			sim.msg("🧪 Побочка сиропа у %s: лёгкое био-свечение, но пациент бодр!" % p.name)
			_push_post(sim, p.name, "Выпил экспериментальный сироп в Карачуне — теперь можно читать под одеялом без фонарика! #ФармаКарачун", -2)
	elif id == "cheap_generics" and r.type in ["pharmacy", "ward", "gp", "derma"]:
		active.progress = int(active.progress) + 1
		if r.type == "pharmacy" and _hash_f("gen:%d:%d" % [int(p.id), int(sim.S.day)]) < 0.25 and sim.S.litter.size() < 25:
			sim.S.litter.append({"x": float(p.x), "y": float(p.y), "v": 2})
			sim.msg("💊 Дешёвый дженерик скрутил живот у %s на выходе из аптеки!" % p.name)
	elif id == "secret_vip" and p.get("secret_vip"):
		active.progress = int(active.target)
	if int(active.progress) >= int(active.target):
		var rew := int(active.reward)
		sim.cash("grants", rew)
		sim.S.earn = sim.gnum(sim.S, "earn", 0) + rew
		sim.S.shady_done = int(sim.S.get("shady_done", 0)) + 1
		sim.msg("💼 Сделка выполнена (%s): бонус +$%d!" % [active.title, rew], true)
		sim.S.shady_active = null
		sim.S.shady_cd_day = int(sim.S.day) + 5
		sim.snd("win")

static func on_patient_lost_or_left(sim, p: Dictionary, died: bool) -> void:
	var active = sim.S.get("shady_active")
	if active is Dictionary and str(active.get("id", "")) == "secret_vip" and p.get("secret_vip"):
		sim.change_reputation(-35.0, "press")
		sim.msg("📸 СКАНДАЛ! Тайный звёздный пациент %s %s — пресса разнесла больницу (−35 репутации)!" % [p.name, "скончался" if died else "сбежал из очереди"], true)
		_push_post(sim, "Жёлтая пресса", "Эксклюзив! Тайный визит звезды в «Карачун» закончился полным провалом! #СкандалКарачун", -15, true)
		sim.S.shady_active = null
		sim.S.shady_cd_day = int(sim.S.day) + 7
		sim.snd("bad")

static func check_shady_expiry(sim) -> void:
	var active = sim.S.get("shady_active")
	if not (active is Dictionary) or active.is_empty(): return
	if int(sim.S.day) >= int(active.get("due", 999999)):
		var id := str(active.get("id", ""))
		if id == "secret_vip":
			sim.change_reputation(-20.0, "press")
			sim.msg("🕶 Срок тайного приёма звезды истёк — репутация −20.", true)
		else:
			sim.msg("💼 Срок фарм-контракта истёк (%s)." % active.title)
		sim.S.shady_active = null
		sim.S.shady_cd_day = int(sim.S.day) + 4

# ---------- 3. "Karachun-Gram" Social Media & PR ----------

static func _push_post(sim, author: String, text: String, rep_delta: int, scandalous := false) -> void:
	if not sim.S.has("social_feed") or not (sim.S.social_feed is Array):
		sim.S.social_feed = []
	var post := {
		"day": int(sim.S.get("day", 0)),
		"author": author,
		"text": text,
		"rep": rep_delta,
		"bad": rep_delta < 0 or scandalous,
	}
	sim.S.social_feed.push_front(post)
	while sim.S.social_feed.size() > 10:
		sim.S.social_feed.pop_back()
	sim.change_reputation(rep_delta, "press" if scandalous else "reviews")
	if rep_delta >= 3:
		sim.S.hype_until = float(sim.S.get("t", 0.0)) + sim.DAY * 3.0

static func tick_social_media(sim, dt: float) -> void:
	sim.S.soc_t = float(sim.S.get("soc_t", 0.0)) + dt
	if sim.S.soc_t < 26.0: return
	sim.S.soc_t = 0.0
	if sim.S.pats.is_empty(): return
	# Pick a patient in the hospital to post an observation
	var poster = null
	for p in sim.S.pats:
		if p.state == "queue" and p.get("pat_trait") == "blogger":
			poster = p
			break
	if poster == null:
		for p in sim.S.pats:
			if p.state in ["queue", "seek"] and (p.dis == "selfiesyndrome" or p.get("rich")):
				poster = p; break
	if poster == null:
		for p in sim.S.pats:
			if p.state == "queue": poster = p; break
	if poster == null: return
	poster.thought = "📸"
	var near_litter := 0
	for l in sim.S.litter:
		if absf(float(l.x) - float(poster.x)) + absf(float(l.y) - float(poster.y)) <= 5.0:
			near_litter += 1
	var r = sim.room_by_id(poster.get("room"))
	var q_len: int = r.queue.size() if r else 0
	var comf: float = sim.comfortAt(roundi(poster.x), roundi(poster.y))
	if near_litter >= 3 or sim._wc_all_dirty():
		_push_post(sim, poster.name, "Сделал селфи в коридоре «Карачуна» — на заднем плане три лужи и очередь в туалет… #СанИнспекцияАу", -5, true)
		sim.msg("📸 %s %s негативный отзыв в «Карачун-Грам» (−5 реп.)." % [poster.name, StaffProfiles.verb(poster, "оставил", "оставила")])
	elif price_mul(sim) >= 1.45 and q_len >= 4:
		_push_post(sim, poster.name, "Цены космос (+50%), а сидим в очереди как в автобусе в час пик! #Обдираловка", -6, true)
		sim.msg("📸 Жалоба на наценку в «Карачун-Грам» (−6 реп.)")
	elif q_len >= 7:
		_push_post(sim, poster.name, "Занял очередь ещё утром, уже выучил плакат про плоскостопие наизусть. #ОчередьВечности", -4)
	elif comf >= 5.0 and near_litter == 0:
		_push_post(sim, poster.name, "Чистота, зелёные растения и холодная газировка у кабинета — лайк главврачу! #КарачунТоп", 4)
	elif poster.get("pat_trait") == "blogger":
		_push_post(sim, poster.name, "Прямой эфир из коридора. Проверяю, кто быстрее — очередь или интернет.", 0)

static func pr_scrub_scandal(sim) -> bool:
	var cost := 800
	if float(sim.S.money) < cost: return false
	var feed: Array = sim.S.get("social_feed", [])
	var idx := -1
	for i in feed.size():
		if feed[i].get("bad"): idx = i; break
	if idx < 0: return false
	sim.cash("service", -cost)
	feed.remove_at(idx)
	sim.S.rep = minf(1000.0, float(sim.S.rep) + 10.0)
	sim.msg("🧹 PR-служба удалила скандальный пост из сети (+10 репутации, −$%d)." % cost)
	sim.snd("cash")
	return true

static func pr_ad_campaign(sim) -> bool:
	var cost := 1500
	if float(sim.S.money) < cost: return false
	if float(sim.S.get("pr_until", 0.0)) > float(sim.S.get("t", 0.0)): return false
	sim.cash("service", -cost)
	sim.S.pr_until = float(sim.S.t) + sim.DAY * 10.0
	sim.S.rep = minf(1000.0, float(sim.S.rep) + 8.0)
	_push_post(sim, "Пресс-служба", "«Больница Карачун» запускает неделю открытых дверей и передовой диагностики! #ЗдоровьеРядом", 4)
	sim.msg("📣 Запущена рекламная кампания на 10 дней: приток пациентов +25%!", true)
	sim.snd("win")
	return true

# ---------- 4. Masked Diagnoses & Botched Forced-Cure Mutations ----------

static func setup_masked_case(sim, p: Dictionary) -> void:
	if int(sim.S.lv) < 2 or p.get("vip") or p.get("emg") or p.get("postman"): return
	if _hash_f("mask:%d:%d:%s" % [int(sim.S.lv), int(p.id), str(p.dis)]) >= 0.14: return
	var pool: Array = sim.L().diseases.filter(func(d): return d != p.dis and sim.D.dis[d].cure != "transplant" and not sim.roomLocked(sim.D.dis[d].cure))
	if pool.is_empty(): return
	var real_dis := str(_hash_pick(pool, "mask_pick:%d" % int(p.id)))
	p.masked_orig = str(p.dis)
	p.masked_into = real_dis

static func check_unmask_diagnosis(sim, p: Dictionary, r: Dictionary) -> void:
	if not p.has("masked_into"): return
	if str(p.get("masked_orig", "")) != str(p.dis):
		# Test or external code explicitly reassigned p.dis -> cancel mask cleanly
		p.erase("masked_into")
		p.erase("masked_orig")
		return
	if r.type in ["diag", "lab", "xray"] or float(p.cert) >= 0.82:
		var real_id := str(p.masked_into)
		p.erase("masked_into")
		p.erase("masked_orig")
		if sim.D.dis.has(real_id):
			p.get_or_add("look_case", str(p.dis))
			p.dis = real_id
			sim.cash("patients", 150)
			sim.S.earn = sim.gnum(sim.S, "earn", 0) + 150
			sim.S.masked_found = int(sim.S.get("masked_found", 0)) + 1
			sim.msg("🔍 Скрытый диагноз у %s: обследование выявило «%s» (+$150)!" % [p.name, sim.D.dis[real_id].name])

static func try_botched_mutation(sim, p: Dictionary, r: Dictionary) -> bool:
	# Triggers only when player forced premature treatment ("Лечить сейчас") with low certainty (< 68%)
	if Wave3Systems.tech_level(sim, "serums") >= 2:
		return false
	if not p.get("force") or float(p.get("cert", 1.0)) >= 0.68 or p.get("mutated"):
		return false
	var choices := MUTATION_POOL.filter(func(d): return d != p.dis and sim.D.dis.has(d) and sim.first_room(sim.D.dis[d].cure) != null)
	if choices.is_empty():
		choices = MUTATION_POOL.filter(func(d): return d != p.dis and sim.D.dis.has(d))
	if choices.is_empty(): return false
	var new_dis := str(_hash_pick(choices, "mut:%d:%d" % [int(p.id), int(r.id)]))
	p.get_or_add("look_case", str(p.dis))
	p.dis = new_dis
	p.mutated = true
	p.force = false
	p.known = true
	p.cert = 1.0
	var cure_room := str(sim.D.dis[new_dis].cure)
	p.need = cure_room
	p.state = "seek"
	p.thought = "💥"
	sim.S.mutations = int(sim.S.get("mutations", 0)) + 1
	var dz_name := str(sim.D.dis[new_dis].name)
	sim.msg("🧪 Врачебный конфуз! Недообследованный %s получил побочный симптом «%s»!" % [p.name, dz_name], true)
	_push_post(sim, p.name, "Пришёл лечить пустяк без анализов — вышел из кабинета с диагнозом «%s»! #ЛечатНаугад" % dz_name, -6, true)
	sim.snd("bad")
	return true

# ---------- 5. Room Prestige / Upgrades (Tiers I-III) & Quick Repair ----------

static func room_tier(r) -> int:
	if r == null: return 0
	return clampi(int(r.get("tier", 0)), 0, 2)

static func room_upgrade_cost(sim, r) -> int:
	if r == null: return 0
	var tier := room_tier(r)
	if tier >= 2: return 0
	var base := float(r.get("cost", sim.drm(r.type).cost))
	return maxi(400, int(round(base * PRESTIGE_COSTS[tier + 1] / 50.0)) * 50)

static func can_upgrade_room(r) -> bool:
	if r == null: return false
	return not r.type in ["toilet", "morgue", "crematorium", "accounting", "intake_doctor"] and room_tier(r) < 2

static func upgrade_room(sim, room_id: int) -> bool:
	var r = sim.room_by_id(room_id)
	if r == null: return false
	if r.get("par"): r = sim.room_by_id(r.par)
	if r == null or not can_upgrade_room(r): return false
	var cost := room_upgrade_cost(sim, r)
	if float(sim.S.money) < cost:
		sim.msg("Недостаточно денег на улучшение кабинета")
		return false
	sim.cash("building", -cost)
	var next_tier := room_tier(r) + 1
	for slot in sim.v25Group(r):
		slot.tier = next_tier
		if sim.drm(slot.type).get("machine"):
			slot.cond = 100
	r.cost = int(r.get("cost", sim.drm(r.type).cost)) + cost
	sim.msg("⭐ «%s» улучшен до %s!" % [sim.drm(r.type).name, PRESTIGE_NAMES[next_tier]])
	if next_tier == 2:
		_push_post(sim, "Пациенты клиники", "В «Карачуне» открыли люкс-кабинет «%s» — блестит как космический корабль! #Престиж" % sim.drm(r.type).name, 5)
	sim.snd("build")
	sim.events.append(["room_stage", [int(r.id), true]])
	return true

static func room_fee_mul(sim, r) -> float:
	var tier := room_tier(r)
	var tier_k := 1.0 + (0.15 if tier == 1 else (0.35 if tier >= 2 else 0.0))
	return tier_k * price_mul(sim) * float(diff_cfg(sim).get("fee_k", 1.0))

static func room_wear_mul(r, sim = null) -> float:
	var tier := room_tier(r)
	var base := 0.85 if tier == 1 else (0.70 if tier >= 2 else 1.0)
	if sim != null:
		base *= Wave3Systems.wear_mul(sim)
		if r != null and r.get("staff") != null:
			var ws = sim.staff_by_id(r.get("staff"))
			if ws != null and str(ws.get("trait", "")) in ["golden_hands", "neat"]:
				base *= 0.75
	return base

static func room_cure_bonus(r, s) -> float:
	var bonus := 0.0
	if r != null and room_tier(r) >= 2: bonus += 0.05
	if s != null:
		bonus += float(trait_of(s).get("cure_add", 0.0))
	return bonus

static func call_emergency_repair(sim, room_id: int) -> bool:
	var r = sim.room_by_id(room_id)
	if r == null or not sim.drm(r.type).get("machine") or float(r.get("cond", 100)) >= 95.0:
		return false
	for h in sim.S.staff:
		if h.type == "handyman" and h.state in ["idle", "goto"]:
			var spot: Dictionary = sim.spotStaff(r)
			if sim.goTo(h, spot.x, spot.y):
				h.task = {"k": "fix", "o": r.id, "x": spot.x, "y": spot.y}
				h.state = "goto"
				h.mop = false
				sim.msg("🔧 %s срочно направлен на ремонт «%s»." % [h.name, sim.drm(r.type).name])
				return true
	# Instant paid service tech if no free handyman
	var fee := 300
	if float(sim.S.money) < fee:
		sim.msg("Нет свободного завхоза и не хватает $300 на вызов техслужбы.")
		return false
	sim.cash("service", -fee)
	r.cond = 100
	sim.msg("🔧 Выездной техник обслужил аппарат в «%s» (−$%d)." % [sim.drm(r.type).name, fee])
	sim.snd("build")
	return true

static func ruin_by_id(sim, ruin_id: int) -> Variant:
	for rn in sim.S.get("ruins", []):
		if int(rn.get("id", -1)) == ruin_id:
			return rn
	return null

static func ruin_at(sim, tx: int, ty: int) -> Variant:
	for rn in sim.S.get("ruins", []):
		if tx >= int(rn.x) and ty >= int(rn.y) and tx < int(rn.x) + int(rn.w) and ty < int(rn.y) + int(rn.h):
			return rn
	return null

static func clear_ruin(sim, ruin_id: int) -> bool:
	var ruins: Array = sim.S.get("ruins", [])
	for i in range(ruins.size() - 1, -1, -1):
		if int(ruins[i].get("id", -1)) == ruin_id:
			ruins.remove_at(i)
			sim.snd("click")
			sim.msg("🧹 Завалы расчищены — участок снова свободен для стройки.")
			return true
	return false

static func rebuild_ruin(sim, ruin_id: int) -> Dictionary:
	var found = ruin_by_id(sim, ruin_id)
	if found == null or not (found is Dictionary):
		return {}
	var rn: Dictionary = found
	var ghost := {
		"type": str(rn.type),
		"x": int(rn.x),
		"y": int(rn.y),
		"w": int(rn.w),
		"h": int(rn.h),
		"side": int(rn.side),
	}
	var bad = sim.validRoom(ghost)
	if bad != null:
		sim.msg("Нельзя восстановить: " + str(bad))
		sim.snd("bad")
		return {}
	var full_cost: int = int(sim.roomBuildCost(ghost))
	var cost: int = mini(int(rn.get("rebuild_cost", full_cost)), full_cost)
	if float(sim.S.money) < float(cost):
		sim.msg("Недостаточно денег для восстановления ($%d)." % cost)
		sim.snd("bad")
		return {}
	var discount: int = maxi(0, full_cost - cost)
	if discount > 0:
		sim.S.money = float(sim.S.money) + float(discount)
	var err = sim.buildRoom(ghost)
	if err != null:
		if discount > 0:
			sim.S.money = float(sim.S.money) - float(discount)
		return {}
	if discount > 0:
		var led: Dictionary = sim.S.get("ledger", {})
		led["building"] = float(led.get("building", 0.0)) + float(discount)
	var nr = sim.roomAt(int(rn.x), int(rn.y))
	if nr == null:
		return {}
	nr.cost = cost
	var saved_tier: int = clampi(int(rn.get("tier", 0)), 0, 2)
	var saved_paint: String = str(rn.get("paint", ""))
	var saved_plan: bool = bool(rn.get("planned_service", false))
	for slot in sim.v25Group(nr):
		if saved_tier > 0:
			slot.tier = saved_tier
		if saved_paint != "":
			slot.paint = saved_paint
		if saved_plan:
			slot.planned_service = true
	var ruins: Array = sim.S.get("ruins", [])
	for i in range(ruins.size() - 1, -1, -1):
		if int(ruins[i].get("id", -1)) == ruin_id:
			ruins.remove_at(i)
	sim.events.append(["room_stage", [int(nr.id), true]])
	sim.msg("🔧 «%s» восстановлен в 1 клик за $%d!" % [str(sim.drm(nr.type).name), cost])
	return nr

# ---------- 6. Queue Brawls (Orderly Intervention) ----------

static func tick_queue_brawls(sim, dt: float) -> void:
	var now := float(sim.S.get("t", 0.0))
	if now < float(sim.S.get("brawl_next", 30.0)): return
	sim.S.brawl_next = now + 6.0
	for r in sim.S.rooms:
		if r.queue.size() < 4: continue
		for pid in r.queue:
			var p = sim.pat_by_id(pid)
			if p == null or p.state != "queue" or p.get("vs") or p.get("emg") or p.get("vip"): continue
			if float(p.pat) > 18.0: continue
			for qid in r.queue:
				if qid == pid: continue
				var q = sim.pat_by_id(qid)
				if q == null or q.state != "queue" or q.get("vs") or float(q.pat) > 34.0: continue
				if absf(float(p.x) - float(q.x)) + absf(float(p.y) - float(q.y)) <= 3.0:
					var orig_need := str(p.need)
					sim.unqueue(p)
					p.path = []
					p.state = "crisis"
					p.brawl = true
					p.crisis_return = orig_need
					p.crisis_time = 0.0
					p.thought = "🤬"
					q.thought = "😠"
					sim.S.brawl_next = now + 45.0
					sim.S.brawls = int(sim.S.get("brawls", 0)) + 1
					sim.msg("🤬 Потасовка в очереди в «%s»! Нужен санитар, чтобы утихомирить спорщиков." % sim.drm(r.type).name, true)
					return

# ---------- 7. Monthly Prima Donna Check & 3-Star Progression ----------

static func on_day(sim) -> void:
	check_shady_expiry(sim)
	check_poach_expiry(sim)
	if int(sim.S.day) > 0 and int(sim.S.day) % 15 == 0:
		for s in sim.S.staff:
			if str(s.get("trait", "")) == "prima_donna" and int(s.skill) >= 75 and not s.get("raise_asked"):
				s.raise_asked = true
				s.raise_wanted = true
				sim.msg("👑 Звёздный специалист %s требует прибавку +$120/мес (откройте карточку сотрудника)!" % s.name, true)
	var poach_period := 14 if str(sim.S.get("diff_mode", "normal")) in ["cynic", "chaos"] else 20
	if int(sim.S.day) >= poach_period and int(sim.S.day) % poach_period == 0:
		maybe_trigger_rival_event(sim)

static func star_targets(sim) -> Array:
	var g: Dictionary = sim.L().goals
	var base_val := int(g.get("value", int(g.money) * 2))
	return [
		{
			"star": 1,
			"cured": int(g.cured),
			"money": int(g.money),
			"rep": int(g.rep),
			"value": int(g.get("value", 0)),
			"upgraded": 0,
		},
		{
			"star": 2,
			"cured": roundi(float(g.cured) * 1.45),
			"money": roundi(float(g.money) * 1.35),
			"rep": mini(900, int(g.rep) + 50),
			"value": roundi(float(base_val) * 1.25) if g.get("value") else 0,
			"upgraded": 1,
		},
		{
			"star": 3,
			"cured": roundi(float(g.cured) * 2.0),
			"money": roundi(float(g.money) * 1.75),
			"rep": mini(950, int(g.rep) + 95),
			"value": roundi(float(base_val) * 1.50) if g.get("value") else 0,
			"upgraded": 2,
		},
	]

static func upgraded_rooms_count(sim) -> int:
	var n := 0
	for r in sim.S.rooms:
		if not r.get("par") and room_tier(r) >= 1: n += 1
	return n

static func compute_earned_stars(sim) -> int:
	if sim.S.get("lost"): return int(sim.S.get("stars", 0))
	var targets := star_targets(sim)
	var upg := upgraded_rooms_count(sim)
	var cash_net: float = sim.netCash()
	var val: float = sim.hospValue()
	var best := int(sim.S.get("stars", 0))
	for t in targets:
		var ok: bool = int(sim.S.cured) >= int(t.cured) \
			and cash_net >= float(t.money) \
			and float(sim.S.rep) >= float(t.rep) \
			and (int(t.value) <= 0 or val >= float(t.value)) \
			and upg >= int(t.upgraded)
		if ok:
			best = maxi(best, int(t.star))
		else:
			break
	return best

static func update_stars(sim) -> void:
	var prev := int(sim.S.get("stars", 0))
	var now_stars := compute_earned_stars(sim)
	if now_stars > prev:
		sim.S.stars = now_stars
		sim.events.append(["stars", [int(sim.S.lv), now_stars]])
		if now_stars >= 2 and prev >= 1:
			var bonus := 3000 if now_stars == 2 else 6000
			sim.cash("grants", bonus)
			sim.S.earn = sim.gnum(sim.S, "earn", 0) + bonus
			sim.snd("win")
			sim.msg("⭐ Больница получила %d⭐! Премия министерства +$%d!" % [now_stars, bonus], true)

static func stars_badge(n: int) -> String:
	var c := clampi(n, 0, 3)
	return "⭐".repeat(c) + "☆".repeat(3 - c)

# ---------- 8. New Diseases, Ghosts, Rival Poaching, Difficulty & Sandbox ----------

static func register_diseases(sim) -> void:
	for d in NEW_DISEASES:
		if not sim.D.dis.has(d.id):
			var copy: Dictionary = d.duplicate(true)
			sim.D.dis[d.id] = copy
			sim.D.diseases.append(copy)

static func pick_extra_disease(sim, p: Dictionary) -> void:
	if p.get("vip") or p.get("emg") or p.get("postman"): return
	var lv1 := int(sim.S.get("lv", 0)) + 1
	var sandbox := bool(sim.S.get("sandbox", false))
	var eligible := []
	for d in NEW_DISEASES:
		if not sandbox and lv1 < int(d.first_level): continue
		if sim.first_room(d.cure) != null or (sandbox and not sim.roomLocked(d.cure)):
			eligible.append(d.id)
	if eligible.is_empty(): return
	if _hash_f("newdis:%d:%d" % [int(sim.S.lv), int(p.id)]) < 0.18:
		p.dis = str(_hash_pick(eligible, "newdis_pick:%d" % int(p.id)))

static func lighthead_comfort_bonus(sim, x: float, y: float) -> float:
	for p in sim.S.pats:
		if p.dis == "lighthead" and not p.get("healed") and p.state != "dead":
			if absf(float(p.x) - x) + absf(float(p.y) - y) <= 3.5:
				return 2.0
	return 0.0

static func tick_patient_satire(sim, p: Dictionary, dt: float) -> void:
	if p.get("healed") or p.state != "queue": return
	if p.dis == "alphapatient":
		p.alpha_t = float(p.get("alpha_t", 0.0)) + dt
		if p.alpha_t >= 22.0:
			p.alpha_t = 0.0
			var r = sim.room_by_id(p.get("room"))
			if r == null or r.queue.size() < 3: return
			var idx: int = r.queue.find(p.id)
			if idx < 2: return # Never displace the active/being-called patient at 0
			var guarded: bool = sim.S.staff.any(func(s): return s.type == "orderly" and absf(float(s.x) - float(p.x)) + absf(float(s.y) - float(p.y)) <= 6.0)
			if guarded:
				p.thought = "😤"
				return
			var victim_id: int = int(r.queue[idx - 1])
			var victim = sim.pat_by_id(victim_id)
			if victim and not victim.get("emg"):
				r.queue[idx] = victim_id
				r.queue[idx - 1] = p.id
				p.thought = "🕶"
				victim.pat = maxf(5.0, float(victim.pat) - 7.0)
				victim.thought = "😠"
				sim.msg("🕶 Альфа-клиент %s влез вперёд очереди в «%s»!" % [p.name, sim.drm(r.type).name])
	elif p.dis == "egoplastics":
		p.ego_t = float(p.get("ego_t", 0.0)) + dt
		if p.ego_t >= 34.0:
			p.ego_t = 0.0
			var comf: float = sim.comfortAt(roundi(p.x), roundi(p.y))
			if comf >= 4.0:
				_push_post(sim, p.name, "Мой новый профиль прекрасно смотрится в интерьере «Карачуна»! #ТюнингЛюкс", 3)
			else:
				_push_post(sim, p.name, "Где зеркала и диваны?! Звёздам тут негде снять сторис! #ФиКарачун", -3, true)

# ---------- Ghosts & Ghost Hunting ----------

static func spawn_ghost(sim, x: float, y: float, pat_name: String, guaranteed := false) -> void:
	var chance := 1.0 if guaranteed else (0.55 if str(sim.S.get("diff_mode", "normal")) == "chaos" else 0.35)
	if not guaranteed and _hash_f("ghost:%s:%d" % [pat_name, int(sim.S.t * 10.0)]) >= chance:
		return
	if not sim.S.has("ghosts") or not (sim.S.ghosts is Array):
		sim.S.ghosts = []
	if sim.S.ghosts.size() >= 4: return
	var seq := int(sim.S.get("ghost_seq", 0)) + 1
	sim.S.ghost_seq = seq
	var gx := clampf(x, 1.0, float(sim.S.w - 2))
	var gy := clampf(y, 1.0, float(sim.S.h - 2))
	sim.S.ghosts.append({
		"id": seq,
		"name": pat_name,
		"x": gx, "y": gy,
		"tx": gx, "ty": gy,
		"life": 30.0,
		"catcher": null,
	})
	sim.msg("👻 Над коридором поднялся призрак (%s) и пугает очередь! Нужен санитар или завхоз!" % pat_name, true)

static func tick_ghosts(sim, dt: float) -> void:
	var ghosts = sim.S.get("ghosts")
	if not (ghosts is Array) or ghosts.is_empty(): return
	for i in range(ghosts.size() - 1, -1, -1):
		var g: Dictionary = ghosts[i]
		g.life = float(g.get("life", 20.0)) - dt
		if g.life <= 0.0:
			_release_ghost_catcher(sim, int(g.id))
			ghosts.remove_at(i)
			continue
		# Drift smoothly toward target waypoint
		var dx := float(g.tx) - float(g.x)
		var dy := float(g.ty) - float(g.y)
		var dist := sqrt(dx * dx + dy * dy)
		if dist < 0.4:
			var seed_k := "gw:%d:%d" % [int(g.id), int(g.life * 2.0)]
			g.tx = clampf(1.5 + _hash_f(seed_k + "x") * float(sim.S.w - 3), 1.0, float(sim.S.w - 2))
			g.ty = clampf(1.5 + _hash_f(seed_k + "y") * float(sim.S.h - 3), 1.0, float(sim.S.h - 2))
		else:
			var step := minf(dist, dt * 1.35)
			g.x = float(g.x) + dx / dist * step
			g.y = float(g.y) + dy / dist * step
		# Spook nearby waiting patients
		for p in sim.S.pats:
			if p.state in ["queue", "seek"] and absf(float(p.x) - float(g.x)) + absf(float(p.y) - float(g.y)) <= 2.6:
				p.pat = maxf(2.0, float(p.pat) - dt * 1.5)
				p.thought = "👻"
		# Dispatch free orderly or handyman
		if g.get("catcher") != null and sim.staff_by_id(g.catcher) == null:
			g.catcher = null
		if g.get("catcher") == null:
			for s in sim.S.staff:
				if s.type in ["orderly", "handyman"] and s.state == "idle" and not s.get("body") and not s.get("vs"):
					var tx := clampi(roundi(float(g.x)), 1, int(sim.S.w) - 2)
					var ty := clampi(roundi(float(g.y)), 1, int(sim.S.h) - 2)
					if sim.v42Goal(s, {"x": tx, "y": ty}):
						s.state = "ghost_hunt"
						s.ghost_id = int(g.id)
						s.ghost_t = 0.0
						s.task = null; s.cl = null; s.mop = false
						g.catcher = int(s.id)
						break

static func tick_ghost_hunter(sim, s: Dictionary, dt: float) -> bool:
	if s.state != "ghost_hunt": return false
	var gid := int(s.get("ghost_id", -1))
	var ghosts: Array = sim.S.get("ghosts", [])
	var target = null
	for g in ghosts:
		if int(g.id) == gid: target = g; break
	if target == null:
		s.state = "idle"
		s.erase("ghost_id")
		if s.type == "orderly": sim.v42Back(s)
		return true
	var dist := absf(float(s.x) - float(target.x)) + absf(float(s.y) - float(target.y))
	if dist > 1.8:
		if s.path.is_empty():
			var tx := clampi(roundi(float(target.x)), 1, int(sim.S.w) - 2)
			var ty := clampi(roundi(float(target.y)), 1, int(sim.S.h) - 2)
			if not sim.v42Goal(s, {"x": tx, "y": ty}):
				target.catcher = null
				s.state = "idle"; s.erase("ghost_id")
				return true
		sim.move(s, dt, 2.8)
		return true
	s.ghost_t = float(s.get("ghost_t", 0.0)) + dt
	var need_t := 0.5 if Wave3Systems.tech_level(sim, "ectonet") >= 1 else 1.2
	if s.ghost_t >= need_t:
		ghosts.erase(target)
		s.state = "idle"
		s.erase("ghost_id"); s.erase("ghost_t")
		var bounty := 250 + Wave3Systems.ghost_bonus_cash(sim)
		sim.cash("grants", bounty)
		sim.S.earn = sim.gnum(sim.S, "earn", 0) + bounty
		sim.S.rp = float(sim.S.get("rp", 0.0)) + 8.0
		sim.S.ghosts_caught = int(sim.S.get("ghosts_caught", 0)) + 1
		sim.msg("👻 %s поймал(а) призрака в экто-ловушку! Науке +8🔬 и премия +$%d!" % [s.name, bounty])
		sim.snd("cash")
		if s.type == "orderly": sim.v42Back(s)
	return true

static func _release_ghost_catcher(sim, gid: int) -> void:
	for s in sim.S.staff:
		if s.state == "ghost_hunt" and int(s.get("ghost_id", -1)) == gid:
			s.state = "idle"; s.erase("ghost_id"); s.erase("ghost_t")

static func exorcise_all_ghosts(sim) -> bool:
	var ghosts: Array = sim.S.get("ghosts", [])
	if ghosts.is_empty() or float(sim.S.money) < 150.0: return false
	sim.cash("service", -150)
	var n := ghosts.size()
	for g in ghosts: _release_ghost_catcher(sim, int(g.id))
	ghosts.clear()
	sim.S.ghosts_caught = int(sim.S.get("ghosts_caught", 0)) + n
	sim.msg("👻 Выездная экто-служба очистила коридоры от призраков (%d шт., −$150)." % n)
	sim.snd("win")
	return true

static func restore(sim) -> void:
	for s in sim.S.staff:
		if s.state == "ghost_hunt":
			s.state = "idle"
			s.erase("ghost_id"); s.erase("ghost_t")
			if s.type == "orderly": sim.v42Back(s)
	for g in sim.S.get("ghosts", []):
		g.catcher = null

# ---------- Rival Poaching & Smear Events ----------

static func maybe_trigger_rival_event(sim) -> void:
	if sim.S.get("poach_offer") != null: return
	if sim.S.lv == 0 and sim.S.cured < 20: return
	sim.v17Init()
	var rivals: Array = sim.S.get("rivals", [])
	if rivals.is_empty(): return
	var candidates: Array = sim.S.staff.filter(func(s):
		return s.type in ["doctor", "nurse"] and _poach_score(s) >= 70.0 and not s.get("no_poach") and sim.chiefOf() != s)
	if candidates.is_empty(): return
	candidates.sort_custom(func(a, b): return _poach_score(a) > _poach_score(b))
	var target: Dictionary = candidates[0]
	var rival: Dictionary = _hash_pick(rivals, "riv:%d:%d" % [int(sim.S.lv), int(sim.S.day)])
	sim.S.poach_offer = {
		"staff_id": int(target.id),
		"staff_name": str(target.name),
		"rival": str(rival.name),
		"due": int(sim.S.day) + 8,
		"cost": 900,
		"comp": 1200,
	}
	sim.msg("🕵️ %s %s предложение о переходе. Ответьте в течение 8 дней." % [target.name, StaffProfiles.verb(target, "получил", "получила")], true, "poach")

static func poach_coverage(sim, offer: Dictionary) -> String:
	var worker = sim.staff_by_id(offer.get("staff_id"))
	var post = sim.room_by_id(worker.room) if worker else null
	var parent = sim.room_by_id(post.par) if post and post.get("par") else post
	return "Пост: %s. При уходе понадобится замена." % sim.drm(parent.type).name if parent else "Сотрудник сейчас без постоянного поста."

static func _poach_score(worker: Dictionary) -> float:
	return float(worker.skill) * Sim.Duty.rating(worker) / 100.0

static func retain_poached_staff(sim) -> bool:
	var offer = sim.S.get("poach_offer")
	if not (offer is Dictionary): return false
	var cost := int(offer.get("cost", 900))
	if float(sim.S.money) < cost: return false
	var s = sim.staff_by_id(offer.get("staff_id"))
	if not s:
		sim.S.poach_offer = null
		return false
	sim.cash("salary", -cost)
	if s != null:
		s.no_poach = true
		s.inspired_until = float(sim.S.t) + sim.DAY * 6.0
		sim.msg("💼 %s %s премию лояльности $%d и %s конкурентам!" % [s.name, StaffProfiles.verb(s, "получил", "получила"), cost, StaffProfiles.verb(s, "отказал", "отказала")])
	sim.S.poach_offer = null
	sim.snd("cash")
	return true

static func release_poached_staff(sim) -> bool:
	var offer = sim.S.get("poach_offer")
	if not (offer is Dictionary): return false
	var comp := int(offer.get("comp", 1200))
	var sid := int(offer.get("staff_id", -1))
	var s = sim.staff_by_id(sid)
	if not s:
		sim.S.poach_offer = null
		return false
	if sim.staff_engaged(s): return false
	var sname := str(offer.get("staff_name", "Сотрудник"))
	var rname := str(offer.get("rival", "Конкурент"))
	var moved_verb: String = StaffProfiles.verb(s, "перешёл", "перешла")
	sim.S.poach_offer = null
	sim.fire(sid)
	sim.cash("grants", comp)
	sim.S.earn = sim.gnum(sim.S, "earn", 0) + comp
	sim.msg("🕵️ %s %s в другую клинику — %s. Компенсация +$%d." % [sname, moved_verb, rname, comp], true)
	return true

static func check_poach_expiry(sim) -> void:
	var offer = sim.S.get("poach_offer")
	if not offer is Dictionary: return
	if not sim.staff_by_id(offer.get("staff_id")):
		sim.S.poach_offer = null
		return
	var left := int(offer.due) - int(sim.S.day)
	if left <= 0:
		release_poached_staff(sim)
	elif left <= 2 and not offer.get("reminded"):
		offer.reminded = true
		sim.msg("🕵️ До ответа на предложение о переходе осталось %d дн." % left, true, "poach")

# ---------- Difficulty & Sandbox ----------

static func diff_mode(sim) -> String:
	var m := str(sim.S.get("diff_mode", "normal"))
	return m if DIFFICULTIES.has(m) else "normal"

static func diff_cfg(sim) -> Dictionary:
	return DIFFICULTIES[diff_mode(sim)]

static func set_difficulty(sim, mode: String) -> void:
	if not DIFFICULTIES.has(mode): return
	sim.S.diff_mode = mode
	sim.msg("⚙ Режим сложности: " + str(DIFFICULTIES[mode].label))

static func decay_mul(sim) -> float:
	return float(diff_cfg(sim).get("decay_k", 1.0))

static func setup_sandbox(sim) -> void:
	sim.newGame(sim.D.levels.size() - 1)
	sim.S.sandbox = true
	sim.S.money = 500000
	sim.S.rep = 800
	sim.S.unl = {}
	var lk = sim.L().get("locked")
	if lk is Dictionary:
		for k in lk: sim.S.unl[k] = 1
	for lot in sim.S.get("lots", []):
		lot.own = true
	for d in sim.D.diseases:
		if not sim.L().diseases.has(d.id):
			sim.L().diseases.append(d.id)
	sim.invBlk()
	sim.msg("🏖 Песочница открыта: $500 000, все участки и технологии разблокированы, банкротство отключено!", true)

# ---------- Save Validation ----------

static func valid_state(s: Dictionary) -> bool:
	if s.has("price_k") and not (s.price_k is int or s.price_k is float): return false
	if s.has("stars") and (not (s.stars is int or s.stars is float) or s.stars < 0 or s.stars > 3): return false
	if s.has("diff_mode") and not DIFFICULTIES.has(str(s.diff_mode)): return false
	if s.get("shady_active") != null:
		var sa = s.shady_active
		if not (sa is Dictionary): return false
		if not sa.get("id") is String or not (sa.get("due") is int or sa.get("due") is float): return false
	if s.get("poach_offer") != null:
		var po = s.poach_offer
		if not (po is Dictionary) or not (po.get("due") is int or po.get("due") is float): return false
	if s.get("ghosts") != null:
		if not (s.ghosts is Array): return false
		for g in s.ghosts:
			if not (g is Dictionary) or not (g.get("x") is int or g.get("x") is float): return false
	if s.get("social_feed") != null:
		if not (s.social_feed is Array): return false
		for post in s.social_feed:
			if not (post is Dictionary) or not post.get("text") is String: return false
	if s.get("team_bonds") != null and not (s.team_bonds is Dictionary):
		return false
	if s.get("last_vip_report") != null and not (s.last_vip_report is Dictionary):
		return false
	return true
