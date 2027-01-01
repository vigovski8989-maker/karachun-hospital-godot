class_name StaffProfiles
extends RefCounted

# Role-matched & gender-matched Russian names, professional ranks, and 3-stat staff profiles.
# Matches 3D character meshes strictly:
# - nurse & receptionist -> female (.glb models are female)
# - doctor, handyman & orderly -> male (.glb models are male)
# - patients -> matched to disease-specific .glb gender or LookPool parity.

const DOC_FIRST := [
	"Виктор", "Илья", "Аркадий", "Павел", "Лев", "Роман",
	"Константин", "Андрей", "Сергей", "Михаил", "Григорий", "Дмитрий",
	"Борис", "Алексей", "Николай", "Валентин", "Георгий", "Станислав",
]
const DOC_FIRST_F := [
	"Елена", "Ольга", "Татьяна", "Ирина", "Наталья", "Светлана",
	"Мария", "Анна", "Екатерина", "Вероника", "Дарья", "Юлия",
	"Ксения", "Алина", "Полина", "Софья", "Надежда", "Валерия",
]
const DOC_LAST := [
	"Пульсов", "Стетоскопов", "Диагнозов", "Скальпелев", "Пилюлькин", "Градусов",
	"Рецептов", "Наркозов", "Рентгенов", "Анатомиев", "Терапевтов", "Ланцетов",
	"Кардионов", "Аспиринов", "Консилиумов", "Фонендоскопов",
]

const NURSE_FIRST := [
	"Анна", "Елена", "Ольга", "Дарья", "Софья", "Мария",
	"Надежда", "Татьяна", "Ирина", "Полина", "Светлана", "Ксения",
	"Юлия", "Алина", "Наталья", "Вера", "Валерия", "Маргарита",
]
const NURSE_FIRST_M := [
	"Денис", "Артём", "Максим", "Илья", "Роман", "Кирилл",
	"Антон", "Павел", "Глеб", "Никита", "Вадим", "Тимур",
]
const NURSE_LAST := [
	"Перевязкина", "Ромашкова", "Микстурова", "Бинтова", "Капельницына", "Ваткина",
	"Сиропова", "Витаминова", "Пипеткина", "Компрессова", "Зелёнкина", "Пластырева",
	"Шприцева", "Грелкина", "Марлева", "Сердечкина",
]

const RECEP_FIRST := [
	"Вероника", "Марина", "Алёна", "Кристина", "Виктория", "Екатерина",
	"Оксана", "Диана", "Зоя", "Кира", "Лидия", "Мила",
	"Нина", "Тамара", "Яна", "Жанна",
]
const RECEP_FIRST_M := [
	"Роман", "Артём", "Алексей", "Павел", "Константин", "Кирилл",
	"Станислав", "Валентин", "Евгений", "Максим", "Андрей", "Илья",
]
const RECEP_LAST := [
	"Талонова", "Справкина", "Журналова", "Окошкина", "Карточкина", "Печаткина",
	"Бахилова", "Запискина", "Анкеткина", "Номеркова", "Звонкова", "Улыбкина",
	"Бланкова", "Печатова",
]

const HANDY_FIRST := [
	"Фёдор", "Семён", "Пётр", "Кузьма", "Макар", "Василий",
	"Геннадий", "Степан", "Захар", "Мирон", "Анатолий", "Юрий",
	"Тимофей", "Прохор",
]
const HANDY_LAST := [
	"Гайкин", "Трубкин", "Вентилев", "Швабрин", "Лампочкин", "Отвёрткин",
	"Пружинкин", "Паяльников", "Фильтров", "Болтиков", "Маслёнкин", "Шлангов",
	"Клюшкин", "Клеммов",
]

const ORD_FIRST := [
	"Егор", "Глеб", "Максим", "Денис", "Тимур", "Антон",
	"Руслан", "Вадим", "Артур", "Кирилл", "Олег", "Игорь",
	"Ярослав", "Даниил",
]
const ORD_LAST := [
	"Крепышов", "Каталкин", "Носилкин", "Халатов", "Бромов", "Спокойнов",
	"Дежурнов", "Бодряков", "Заслонов", "Стражев", "Плечистов", "Постов",
]

const PAT_FIRST_M := [
	"Артём", "Богдан", "Вадим", "Всеволод", "Данила", "Евгений",
	"Захар", "Игнат", "Леонид", "Матвей", "Никита", "Платон",
	"Родион", "Савелий", "Тарас", "Филипп", "Эдуард", "Юрий",
]
const PAT_FIRST_F := [
	"Агата", "Белла", "Варвара", "Галина", "Дина", "Евгения",
	"Злата", "Инна", "Клара", "Лариса", "Майя", "Нелли",
	"Олеся", "Раиса", "Сима", "Ульяна", "Элина", "Ярослава",
]
const PAT_LAST_STEMS := [
	"Смирнов", "Ковалёв", "Пряников", "Бубликов", "Карасёв", "Чижиков",
	"Огурцов", "Зябликов", "Форточкин", "Тапочкин", "Ватрушкин", "Сквозняков",
	"Чайников", "Пуговицын", "Блинчиков", "Калачов", "Пчёлкин", "Сугробов",
	"Морозов", "Веснушкин", "Кренделёв", "Ромашкин", "Бараночкин", "Яблочкин",
]

const FEMALE_DISEASES := ["receiptfall", "echo", "selfiesyndrome", "sneezykidney"]
const MALE_DISEASES := [
	"pocketwinter", "moonboots", "diarrhea", "rubberjoint",
	"lowbattery", "thoughtknot", "drumheart", "hiccupclock",
]

const RANKS := {
	"doctor": ["Интерн", "Ординатор", "Врач-специалист", "Старший консультант"],
	"nurse": ["Младшая медсестра", "Постовая медсестра", "Старшая медсестра", "Главная сестра"],
	"receptionist": ["Стажёр стойки", "Регистратор", "Старший администратор", "Заведующая приёмной"],
	"dispatcher": ["Стажёр диспетчерской", "Диспетчер", "Старший диспетчер", "Руководитель смены"],
	"handyman": ["Подсобник", "Слесарь-завхоз", "Старший техник", "Главный инженер"],
	"orderly": ["Младший санитар", "Санитар отделения", "Старший санитар", "Шеф порядка"],
}

const STAT_DEFS := {
	"doctor": [
		["🔍", "Диагностика", "Точность постановки диагноза на осмотрах"],
		["💊", "Лечение", "Шанс успешного исцеления в кабинетах и операционных"],
		["⚡", "Стойкость", "Запас бодрости и устойчивость к усталости"],
	],
	"nurse": [
		["🛏", "Уход", "Эффективность процедур в палатах и терапии"],
		["🧪", "Фармация", "Точность дозировок и шанс успешного лечения"],
		["⚡", "Расторопность", "Скорость работы и выносливость на смене"],
	],
	"receptionist": [
		["📋", "Оформление", "Скорость приёма и выдачи направлений"],
		["😊", "Приветливость", "Спокойствие очереди у стойки регистрации"],
		["⚡", "Усидчивость", "Стойкость к утомлению при большом потоке"],
	],
	"dispatcher": [
		["📻", "Координация", "Скорость реакции на очереди и переводы"],
		["📋", "Приоритеты", "Сколько пациентов диспетчер успевает сориентировать"],
		["⚡", "Выдержка", "Устойчивость к усталости"],
	],
	"handyman": [
		["🔧", "Механика", "Скорость обслуживания и ремонта аппаратов"],
		["🧹", "Чистота", "Скорость уборки коридоров и полива растений"],
		["🏃", "Обход", "Выносливость при дежурстве по корпусу"],
	],
	"orderly": [
		["🛡", "Порядок", "Урегулирование споров и поимка призраков"],
		["🚑", "Сопровождение", "Помощь буйным больным и санитарный уход"],
		["💪", "Выдержка", "Запас сил и скорость наведения чистоты"],
	],
}

static func role_sex(role: String) -> String:
	return "f" if role in ["nurse", "receptionist", "dispatcher"] else "m"

static func is_female(entity: Dictionary) -> bool:
	var sx: String = str(entity.get("sex", ""))
	if sx == "f": return true
	if sx == "m": return false
	var tp: String = str(entity.get("type", ""))
	if tp != "":
		return role_sex(tp) == "f"
	var nm: String = str(entity.get("name", ""))
	return nm.ends_with("а") or nm.ends_with("я")

static func verb(entity: Dictionary, male_form: String, female_form: String) -> String:
	return female_form if is_female(entity) else male_form

const PORTRAIT_VARIANTS := 6
const PORTRAIT_ORDER := [0, 4, 2, 1, 5, 3]
const VARIANT_SEX := {
	"doctor": ["m", "m", "m", "m", "f", "f"],
	"nurse": ["f", "f", "m", "f", "f", "f"],
	"receptionist": ["f", "f", "f", "f", "m", "f"],
	"dispatcher": ["f", "f", "m", "f", "m", "f"],
	"handyman": ["m", "m", "m", "m", "m", "m"],
	"orderly": ["m", "m", "m", "m", "m", "m"],
}
const RANKS_NURSE_M := ["Младший медбрат", "Постовой медбрат", "Старший медбрат", "Главный медбрат"]

static func variant_sex(role: String, variant: int) -> String:
	var arr: Array = VARIANT_SEX.get(role, ["m"])
	return str(arr[posmod(variant, arr.size())])

# A romance begins only between a man and a woman. Who is who goes by what the player sees: where an old save has no
# "sex", by the portrait the model is made from.
static func man_and_woman(a: Dictionary, b: Dictionary) -> bool:
	return _seen_as_woman(a) != _seen_as_woman(b)

static func _seen_as_woman(member: Dictionary) -> bool:
	if str(member.get("sex", "")) in ["m", "f"]: return member.sex == "f"
	return variant_sex(str(member.get("type", "")), portrait_variant(member)) == "f"

static func staff_type_title(entry: Dictionary, role_override := "", sim = null) -> String:
	var role: String = role_override if role_override != "" else str(entry.get("type", "doctor"))
	if role == "nurse" and not is_female(entry):
		return "Медбрат"
	if sim != null and sim.D.get("staff") and sim.D.staff.has(role):
		return str(sim.D.staff[role].name)
	return {"doctor": "Врач", "nurse": "Медсестра", "receptionist": "Регистратор", "dispatcher": "Диспетчер", "handyman": "Завхоз", "orderly": "Санитар"}.get(role, role)

static func portrait_variant(member: Dictionary) -> int:
	return posmod(int(member.get("portrait", hash(str(member.get("name", ""))))), PORTRAIT_VARIANTS)

static func next_portrait(sim, role: String, candidate_slot: int) -> int:
	var candidates: Array = sim.S.cands.get(role, []) if sim.S.get("cands") else []
	var unavailable := []
	for i in candidates.size(): unavailable.append(portrait_variant(candidates[i]))
	var first := posmod(candidate_slot + int(sim.S.day) / sim.MONTH_DAYS, PORTRAIT_VARIANTS)
	for offset in PORTRAIT_VARIANTS:
		var variant: int = PORTRAIT_ORDER[(first + offset) % PORTRAIT_VARIANTS]
		if variant not in unavailable: return variant
	return first

static func roll_staff_identity(sim, role: String, variant := -1) -> Dictionary:
	var sx: String = variant_sex(role, variant) if variant >= 0 else role_sex(role)
	var f_pool: Array = DOC_FIRST
	var l_pool: Array = DOC_LAST
	match role:
		"nurse":
			f_pool = NURSE_FIRST if sx == "f" else NURSE_FIRST_M
			l_pool = NURSE_LAST
		"receptionist", "dispatcher":
			f_pool = RECEP_FIRST if sx == "f" else RECEP_FIRST_M
			l_pool = RECEP_LAST
		"handyman":
			f_pool = HANDY_FIRST
			l_pool = HANDY_LAST
		"orderly":
			f_pool = ORD_FIRST
			l_pool = ORD_LAST
		_:
			f_pool = DOC_FIRST_F if sx == "f" else DOC_FIRST
			l_pool = DOC_LAST
	# Exactly 2 sim.pick() calls to preserve RNG stream parity with legacy pname().
	var first_name: String = str(sim.pick(f_pool))
	var raw_last: String = str(sim.pick(l_pool))
	var last_name: String = raw_last
	if sx == "f" and not raw_last.ends_with("а"):
		last_name = raw_last + "а"
	elif sx == "m" and raw_last.ends_with("а"):
		last_name = raw_last.left(raw_last.length() - 1)
	return {"name": first_name + " " + last_name, "sex": sx}

static func disease_sex(dis_id: String, pid: int) -> String:
	if FEMALE_DISEASES.has(dis_id):
		return "f"
	if MALE_DISEASES.has(dis_id):
		return "m"
	return "f" if posmod(pid, 2) == 1 else "m"

static func roll_patient_identity(sim, dis_id: String, pid: int) -> Dictionary:
	var sx: String = disease_sex(dis_id, pid)
	var f_pool: Array = PAT_FIRST_F if sx == "f" else PAT_FIRST_M
	# Exactly 2 sim.pick() calls to preserve RNG stream parity with legacy pname().
	var first_name: String = str(sim.pick(f_pool))
	var stem: String = str(sim.pick(PAT_LAST_STEMS))
	var last_name: String = stem + ("а" if sx == "f" else "")
	return {"name": first_name + " " + last_name, "sex": sx}

static func sync_patient_gender(p: Dictionary) -> void:
	if p.is_empty(): return
	var dis_id: String = str(p.get("look_case", p.get("dis", "")))
	var cur_sex: String = str(p.get("sex", ""))
	var target_sex: String = cur_sex
	if bool(p.get("vip", false)) or bool(p.get("postman", false)):
		target_sex = "m"
	elif FEMALE_DISEASES.has(dis_id):
		target_sex = "f"
	elif MALE_DISEASES.has(dis_id):
		target_sex = "m"
	elif cur_sex == "":
		target_sex = disease_sex(dis_id, int(p.get("id", 1)))
	if cur_sex == target_sex and cur_sex != "":
		return
	var pid: int = int(p.get("id", 1))
	var h1: int = absi(hash("pat_fn:%d:%s" % [pid, target_sex]))
	var h2: int = absi(hash("pat_ln:%d:%s" % [pid, target_sex]))
	var f_pool: Array = PAT_FIRST_F if target_sex == "f" else PAT_FIRST_M
	var fn: String = str(f_pool[h1 % f_pool.size()])
	var ln: String = str(PAT_LAST_STEMS[h2 % PAT_LAST_STEMS.size()]) + ("а" if target_sex == "f" else "")
	p.sex = target_sex
	if not str(p.get("name", "")).begins_with("Почтальон "):
		p.name = fn + " " + ln

static func rank_title(entry: Dictionary, role_override := "") -> String:
	var role: String = role_override if role_override != "" else str(entry.get("type", "doctor"))
	var sk: int = int(entry.get("skill", 50))
	var tier: int = 0
	if sk >= 82: tier = 3
	elif sk >= 60: tier = 2
	elif sk >= 36: tier = 1
	if role == "nurse" and not is_female(entry):
		return str(RANKS_NURSE_M[clampi(tier, 0, RANKS_NURSE_M.size() - 1)])
	if role == "receptionist" and not is_female(entry) and tier == 3:
		return "Заведующий приёмной"
	var arr: Array = RANKS.get(role, RANKS["doctor"])
	return str(arr[clampi(tier, 0, arr.size() - 1)])

static func stat_defs(role: String) -> Array:
	return STAT_DEFS.get(role, STAT_DEFS["doctor"])

static func ensure_stats(entry: Dictionary, role_override := "", slot_idx := 0) -> Array:
	var role: String = role_override if role_override != "" else str(entry.get("type", "doctor"))
	var sk: int = clampi(int(entry.get("skill", 50)), 15, 100)
	var existing = entry.get("stats")
	if existing is Array and existing.size() == 3:
		sync_stats(entry)
		return entry.stats
	var key_base: String = "%s:%s:%d:%d" % [role, str(entry.get("name", "")), sk, slot_idx]
	var out: Array = []
	for i in 3:
		var h: int = absi(hash("%s:s%d" % [key_base, i]))
		var spread: int = (h % 27) - 12
		out.append(clampi(sk + spread, 18, 99))
	var tr: String = str(entry.get("trait", ""))
	match tr:
		"golden_hands":
			out[1] = clampi(int(out[1]) + 9, 18, 100)
		"tireless":
			out[2] = clampi(int(out[2]) + 11, 18, 100)
		"prodigy":
			out[0] = clampi(int(out[0]) + 7, 18, 100)
		"neat":
			out[1] = clampi(int(out[1]) + 9, 18, 100)
		"charmer":
			out[1] = clampi(int(out[1]) + 9, 18, 100)
		"prima_donna":
			out[1] = clampi(int(out[1]) + 7, 18, 100)
			out[2] = clampi(int(out[2]) - 5, 18, 100)
		"coffee_addict":
			out[0] = clampi(int(out[0]) + 5, 18, 100)
			out[2] = clampi(int(out[2]) - 6, 18, 100)
	entry.stats = out
	entry.stats_base_sk = sk
	return out

static func sync_stats(entry: Dictionary) -> void:
	if entry == null or entry.is_empty(): return
	var raw = entry.get("stats")
	if not (raw is Array and raw.size() == 3):
		ensure_stats(entry)
		return
	var sk: int = clampi(int(entry.get("skill", 50)), 15, 100)
	var base_sk: int = int(entry.get("stats_base_sk", sk))
	var delta: int = sk - base_sk
	if delta == 0:
		return
	var arr: Array = raw
	for i in 3:
		arr[i] = clampi(int(arr[i]) + delta, 18, 100)
	entry.stats = arr
	entry.stats_base_sk = sk

static func stats_of(entry: Dictionary, role_override := "") -> Array:
	if entry == null or entry.is_empty():
		return [50, 50, 50]
	var raw = entry.get("stats")
	if raw is Array and raw.size() == 3:
		sync_stats(entry)
		return entry.stats
	return ensure_stats(entry, role_override)

static func format_stats_inline(entry: Dictionary, role_override := "") -> String:
	var role: String = role_override if role_override != "" else str(entry.get("type", "doctor"))
	var defs: Array = stat_defs(role)
	var vals: Array = stats_of(entry, role)
	var parts := PackedStringArray()
	for i in 3:
		var d: Array = defs[i]
		parts.append("%s %s %d" % [str(d[0]), str(d[1]), int(vals[i])])
	return " · ".join(parts)

static func diag_bonus(s) -> float:
	if s == null or not (s is Dictionary): return 0.0
	var vals: Array = stats_of(s)
	var role: String = str(s.get("type", ""))
	if role == "doctor":
		return clampf((float(vals[0]) - 55.0) * 0.0011, -0.035, 0.05)
	if role == "nurse":
		return clampf((float(vals[0]) - 55.0) * 0.0008, -0.025, 0.035)
	return 0.0

static func cure_bonus(s) -> float:
	if s == null or not (s is Dictionary): return 0.0
	var vals: Array = stats_of(s)
	var role: String = str(s.get("type", ""))
	if role == "doctor":
		return clampf((float(vals[1]) - 55.0) * 0.0009, -0.03, 0.042)
	if role == "nurse":
		var avg: float = (float(vals[0]) + float(vals[1])) * 0.5
		return clampf((avg - 55.0) * 0.0009, -0.03, 0.042)
	return 0.0

static func work_speed_mul(s) -> float:
	if s == null or not (s is Dictionary): return 1.0
	var vals: Array = stats_of(s)
	var role: String = str(s.get("type", ""))
	var primary: float = float(vals[0])
	match role:
		"receptionist":
			primary = float(vals[0])
		"handyman":
			var tk = s.get("task")
			var is_clean: bool = tk is Dictionary and str(tk.get("k", "")) in ["clean", "wc", "bin", "water"]
			primary = float(vals[1]) if is_clean else float(vals[0])
		"orderly":
			primary = (float(vals[0]) + float(vals[1])) * 0.5
		"nurse":
			primary = float(vals[2])
		_:
			primary = (float(vals[0]) + float(vals[1])) * 0.5
	return clampf(1.0 + (primary - 55.0) * 0.0026, 0.88, 1.14)

static func stamina_fat_mul(s) -> float:
	if s == null or not (s is Dictionary): return 1.0
	var vals: Array = stats_of(s)
	return clampf(1.0 - (float(vals[2]) - 55.0) * 0.0032, 0.82, 1.12)

static func reception_calm_mul(s) -> float:
	if s == null or not (s is Dictionary): return 1.0
	if str(s.get("type", "")) != "receptionist": return 1.0
	var vals: Array = stats_of(s, "receptionist")
	return clampf(1.0 - (float(vals[1]) - 50.0) * 0.0032, 0.82, 1.08)

static func valid_stats_field(entry: Dictionary) -> bool:
	if not entry.has("stats") or entry.stats == null:
		return true
	if not (entry.stats is Array) or entry.stats.size() != 3:
		return false
	for v in entry.stats:
		if not (v is int or v is float) or float(v) < 0.0 or float(v) > 120.0:
			return false
	return true
