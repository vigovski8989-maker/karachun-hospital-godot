extends RefCounted

const ID := "turbogurgle"
const WING := "epidemiology"
const MEDICINE := "Булькостоп"
const RESEARCH_COST := 900
const SAMPLES := 2
const RESEARCH_TIME := 25.0
const MAX_CASES := 18
const SEED_CASES := 3
const DISEASE := {
	"id": ID, "name": "Турбобульк", "desc": "Живот включает режим турбо, туалеты выходят из строя, а коридоры приходится отмывать. В эпидкрыле разработайте «Булькостоп».",
	"cure": WING, "fee": 1250, "diff": .43, "color": "#cb9137", "icon": "🦠",
}

static func register(sim) -> void:
	var disease := DISEASE.duplicate(true)
	sim.D.diseases.append(disease)
	sim.D.dis[ID] = disease

static func state(sim) -> Dictionary:
	return sim.S.get("enteric_outbreak", {})

static func sick(actor: Dictionary) -> bool:
	return (actor.get("dis") == ID and not actor.get("healed")) or actor.get("enteric_sick", false)

static func contagious(actor: Dictionary) -> bool:
	return sick(actor) and actor.state not in ["leave", "dead", "gone", "off_shift"]

static func on_day(sim) -> void:
	if sim.S.has("enteric_outbreak") or sim.S.has("challenge") or sim.S.lv < 2 or sim.S.day < 24 or sim.S.cured < 9: return
	if not sim.L().rooms.has(WING) or Sim.Missions.is_room_locked(sim, WING): return
	sim.S.enteric_outbreak = {"phase": "warning", "start_day": int(sim.S.day) + 4, "next": 0.0,
		"seeded": 0, "cases": 0, "samples": 0, "progress": 0.0, "funded": false, "ready": false, "cured": 0}
	notify(sim, "🦠 В городе замечен Турбобульк. Через четыре дня ждём первых больных. Подготовьте эпидкрыло, медсестру, отдельный туалет и уборщика.")

static func notify(sim, message: String) -> void:
	sim.msg(message, true, "enteric")
	sim.snd("pa")

static func tick(sim) -> void:
	var wave := state(sim)
	if wave.is_empty(): return
	if wave.phase == "done":
		if sim.S.t >= float(wave.next) and wave.funded and not wave.ready:
			wave.next = sim.S.t + 2.0
			research(sim, wave)
		return
	if wave.phase == "warning":
		if sim.S.day < int(wave.start_day): return
		wave.phase = "active"
		wave.next_seed = sim.S.t
		notify(sim, "🦠 Вспышка Турбобулька! Осмотрите двух больных в эпидкрыле, чтобы собрать образцы для «Булькостопа».")
	if sim.S.t < float(wave.next): return
	wave.next = sim.S.t + 2.0
	if int(wave.seeded) < SEED_CASES and sim.S.t >= float(wave.next_seed):
		var arrival: Dictionary = sim.spawn_special_patient()
		infect_patient(sim, arrival, wave)
		wave.seeded = int(wave.seeded) + 1
		wave.next_seed = sim.S.t + 14.0
	var patients: Array = sim.S.pats.filter(func(p): return contagious(p))
	var employees: Array = sim.S.staff.filter(func(s): return sick(s))
	for actor in patients + employees: symptoms(sim, actor, wave)
	research(sim, wave)
	if int(wave.cases) < MAX_CASES - (SEED_CASES - int(wave.seeded)):
		spread(sim, wave, patients, employees.filter(func(s): return contagious(s)))
	if patients.is_empty() and employees.is_empty() and int(wave.seeded) >= SEED_CASES:
		if sim.S.t < float(wave.get("quiet_since", sim.S.t)) + 14.0:
			wave.get_or_add("quiet_since", sim.S.t)
			return
		wave.phase = "done"
		var success: bool = wave.ready and int(wave.cured) >= 3
		if success:
			sim.cash("grants", 3200)
			sim.change_reputation(18, "enteric_outbreak")
			notify(sim, "🦠 Вспышка остановлена. Больница получила $3200 за «Булькостоп» и лечение пациентов.")
		else:
			sim.change_reputation(-12, "enteric_outbreak")
			notify(sim, "🦠 Вспышка сошла на нет. Часть больных осталась без лечения, репутация −12.")
	else:
		wave.erase("quiet_since")

static func infect_patient(sim, patient: Dictionary, wave: Dictionary) -> void:
	patient.dis = ID
	patient.known = true
	patient.cert = .9
	patient.inf = false
	patient.erase("masked_dis")
	patient.erase("epi_return")
	patient.pat = maxf(float(patient.pat), 92.0)
	patient.wc = 0.0
	patient.wcAt = 7.0 + float(int(patient.id) % 5)
	patient.dzInit = true
	patient.enteric_vomit_at = sim.S.t + 4.0 + float(int(patient.id) % 6)
	if patient.state in ["queue", "seek"]: Sim.Expansion.route(sim, patient, WING)
	wave.cases = int(wave.cases) + 1

static func protected_worker(sim, staff: Dictionary) -> bool:
	var post = sim.room_by_id(staff.get("room"))
	if post and post.type == WING and staff.state in ["work", "goto"]: return true
	var job = staff.get("task")
	if not job or not staff.get("mop"): return false
	return (job.k == "wc" and (job.o.get("enteric_only", false) or job.o.get("enteric_dirt", false))) or (job.k == "clean" and job.o.get("enteric", false))

static func contained(sim, actor: Dictionary) -> bool:
	var room = sim.roomAt(roundi(actor.x), roundi(actor.y))
	return room != null and (room.type == WING or room.get("enteric_only", false))

static func spread(sim, wave: Dictionary, patients: Array, employees: Array) -> void:
	var hazards: Array = sim.S.litter.filter(func(l): return l.get("enteric", false) and not contained(sim, l))
	hazards.append_array((patients + employees).filter(func(actor): return not contained(sim, actor)))
	if hazards.is_empty(): return
	for target in sim.S.pats + sim.S.staff:
		var staff: bool = target.has("type")
		if target.state not in (["idle", "goto", "work", "rest", "clean"] if staff else ["seek", "queue"]): continue
		if target.get("healed") or target.get("vip") or target.get("story_guest") or target.get("emg") or target.get("followup") or target.get("postop") or sick(target): continue
		if target.get("enteric_immune") or (staff and protected_worker(sim, target)): continue
		if target.y >= sim.S.h - 1: continue
		if contained(sim, target): continue
		var high: bool = hazards.any(func(h): return absf(h.x - target.x) + absf(h.y - target.y) <= 2.5)
		if not high:
			target.erase("enteric_exposure")
			continue
		target.enteric_exposure = int(target.get("enteric_exposure", 0)) + 1
		if target.enteric_exposure < (4 if staff else 2): continue
		target.erase("enteric_exposure")
		if staff:
			target.enteric_sick = true
			target.enteric_recover_at = sim.S.t + 68.0
			target.enteric_vomit_at = sim.S.t + 3.0
			if target.type in Sim.Hygiene.STAFF_ROLES: target.wc_pressure = 500.0
			wave.cases = int(wave.cases) + 1
		else:
			infect_patient(sim, target, wave)
		return

static func symptoms(sim, actor: Dictionary, wave: Dictionary) -> void:
	if actor.get("enteric_sick") and (wave.ready or sim.S.t >= float(actor.enteric_recover_at)):
		actor.erase("enteric_sick")
		actor.enteric_immune = true
		return
	if not contagious(actor) or sim.S.t < float(actor.get("enteric_vomit_at", 0.0)): return
	if (actor.get("vs") and actor.vs.ph != "sat") or actor.state in ["enter", "treat", "staff_wc", "wcL", "wc2", "wcF", "wcD", "stretcher"]: return
	if Sim.Hygiene.spill(sim, actor, 1):
		actor.enteric_vomit_at = sim.S.t + 13.0 + float(int(actor.id) % 7)

static func prepare_patient(sim, patient: Dictionary) -> void:
	if not sick(patient) or patient.state not in ["queue", "seek"]: return
	if patient.need != WING: Sim.Expansion.route(sim, patient, WING)

static func waiting_for_medicine(sim, patient: Dictionary) -> bool:
	return sick(patient) and patient.get("enteric_sampled", false) and not state(sim).get("ready", false)

static func finish_visit(sim, patient: Dictionary, wing, nurse) -> void:
	var wave := state(sim)
	if not patient.get("enteric_sampled"):
		patient.enteric_sampled = true
		wave.samples = int(wave.get("samples", 0)) + 1
		if int(wave.samples) == SAMPLES and not wave.ready:
			notify(sim, "🧪 Образцы готовы. Откройте эпидкрыло и запустите разработку «Булькостопа».")
	if wave.get("ready", false):
		sim.cash("supplies", -90)
		sim.complete_treatment(patient, wing, nurse)
		wave.cured = int(wave.get("cured", 0)) + 1
	else:
		patient.pat = minf(125.0, float(patient.pat) + 22.0)
		Sim.Expansion.route(sim, patient, WING)

static func fund(sim) -> bool:
	var wave := state(sim)
	if wave.is_empty() or wave.funded or int(wave.samples) < SAMPLES or sim.S.money < RESEARCH_COST: return false
	var wing = sim.first_room(WING)
	if not wing: return false
	wave.funded = true
	sim.cash("research", -RESEARCH_COST)
	notify(sim, "🧪 Разработка «Булькостопа» началась. Дежурная медсестра ведёт исследование, а сотрудники анализной могут помочь.")
	return true

static func research(sim, wave: Dictionary) -> void:
	if not wave.funded or wave.ready: return
	var in_service: bool = sim.rooms_of(WING).any(func(r): return sim.staffReady(r))
	if not in_service: return
	var lab: bool = sim.rooms_of("lab").any(func(r): return sim.staffReady(r))
	wave.progress = minf(RESEARCH_TIME, float(wave.progress) + (3.5 if lab else 2.0))
	if wave.progress >= RESEARCH_TIME:
		wave.ready = true
		notify(sim, "💊 Булькостоп готов! Медсёстры начинают лечение в эпидкрыле.")
