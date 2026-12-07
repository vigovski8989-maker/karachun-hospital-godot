extends RefCounted

# The financial day is eight simulation seconds. A staffing cycle groups four
# financial days so staff have time to walk, finish cases and hand over posts.
const CYCLE := 32.0
const ROLES := ["doctor", "nurse"]
const STATES := ["shift_exit", "shift_home"]
const INCIDENTS := {
	"toast": ["Алкоголь в ординаторской", 18, 160],
	"cards": ["Карточная игра в рабочее время", 10, 100],
	"prank": ["Розыгрыш с ложным вызовом", 12, 120],
}

static func cycle(sim) -> int:
	return floori(float(sim.S.t) / CYCLE)

static func hour(sim) -> float:
	return fposmod(8.0 + float(sim.S.t) * 24.0 / CYCLE, 24.0)

static func night(sim) -> bool:
	var clock := hour(sim)
	return clock >= 22.0 or clock < 6.0

static func clock_text(sim) -> String:
	var minutes := floori(hour(sim) * 6.0) * 10
	return "%02d:%02d" % [minutes / 60, minutes % 60]

static func enabled(sim) -> bool:
	return sim.S.get("use_roster", false) and not sim.S.has("challenge")

static func mode(worker: Dictionary) -> String:
	return str(worker.get("night_mode", "auto"))

static func mode_title(worker: Dictionary) -> String:
	return {"auto": "По графику", "night": "Ночное дежурство", "day": "Дневная смена"}.get(mode(worker), "По графику")

static func cycle_mode(sim, worker: Dictionary) -> void:
	var choices := ["auto", "night", "day"]
	worker.night_mode = choices[(choices.find(mode(worker)) + 1) % choices.size()]
	sim.S.erase("roster_next")

static func _priority(sim, s: Dictionary) -> int:
	var room = sim.room_by_id(s.room)
	if not room: return 0
	match room.type:
		"icu": return 100
		"ward": return 95
		"intake", "intake_doctor": return 90
		"gp", "pharmacy": return 60
		_: return 25

static func _roster(sim) -> void:
	if not enabled(sim) or not night(sim): return
	if sim.S.t < float(sim.S.get("roster_next", -1.0)): return
	sim.S.roster_next = sim.S.t + .6
	var selected := {}
	for role in ROLES:
		var auto: Array = sim.S.staff.filter(func(s): return s.type == role and mode(s) == "auto")
		var manual: int = sim.S.staff.filter(func(s): return s.type == role and mode(s) == "night").size()
		auto.sort_custom(func(a, b):
			var left := _priority(sim, a)
			var right := _priority(sim, b)
			return left > right if left != right else float(a.skill) > float(b.skill))
		var quota := maxi(0, ceili((auto.size() + manual) / 2.0) - manual)
		for index in mini(quota, auto.size()): selected[int(auto[index].id)] = true
	sim.S.night_auto = selected.keys()

static func on_duty(sim, worker: Dictionary) -> bool:
	if worker.type not in ROLES or not enabled(sim) or not night(sim): return true
	if mode(worker) != "auto": return mode(worker) == "night"
	var auto: Array = sim.S.get("night_auto", [])
	return not sim.S.has("night_auto") or auto.has(int(worker.id))

static func _must_stay(sim, worker: Dictionary) -> bool:
	if sim.staff_engaged(worker): return true
	var room = sim.room_by_id(worker.room)
	return room != null and room.type in Sim.Beds.TYPES and Sim.Beds.booked_for(sim, room) != null

static func update_staff(sim, worker: Dictionary, dt: float) -> bool:
	var state: String = worker.state
	if state == "round_visit":
		_visit(sim, worker, dt)
		return true
	if state == "staff_incident":
		_misconduct(sim, worker, dt)
		return true
	if worker.type not in ROLES: return false
	var duty := on_duty(sim, worker)
	if state in ["shift_home", "shift_exit"] and duty:
		_return_to_post(sim, worker)
		return true
	if state == "shift_exit":
		if sim.move(worker, dt, 3.3): worker.state = "shift_home"
		return true
	if state == "shift_home":
		worker.fat = maxf(0.0, float(worker.fat) - dt * 4.0)
		return true
	if not duty and state in ["idle", "work", "goto"] and not _must_stay(sim, worker):
		var entry: Dictionary = sim.S.ent
		var route = sim.path(worker.x, worker.y, entry.x, entry.y)
		if route != null:
			sim.clearSeat(worker)
			worker.oa = null
			worker.path = route
			worker.state = "shift_exit"
			return true
	return false

static func _return_to_post(sim, worker: Dictionary) -> void:
	var post = sim.room_by_id(worker.room)
	if post and post.staff == worker.id:
		var spot: Dictionary = sim.spotStaff(post)
		if sim.goTo(worker, spot.x, spot.y):
			worker.state = "goto"
			return
	worker.room = null
	if post and post.staff == worker.id: post.staff = null
	worker.state = "idle"
	worker.path = []

static func tick(sim) -> void:
	_roster(sim)
	if sim.S.t < float(sim.S.get("duty_next", -1)): return
	sim.S.duty_next = sim.S.t + .7
	var clock := hour(sim)
	if clock >= 6.0 and clock < 14.0: _assign_round(sim)
	if night(sim): _consider_incident(sim)

static func observe_recovery(sim, p: Dictionary, bed: Dictionary) -> void:
	if not enabled(sim) or not night(sim) or p.has("round_due") or p.get("round_done"): return
	if bed.type not in Sim.Beds.TYPES or (not p.get("postop") and bed.type != "icu"): return
	var clock := hour(sim)
	var sunrise := (30.0 - clock) if clock >= 22.0 else (6.0 - clock)
	p.round_due = sim.S.t + (sunrise + 8.0) * CYCLE / 24.0

static func hold_for_round(sim, p: Dictionary, bed: Dictionary) -> bool:
	if not enabled(sim) or p.get("round_done"): return false
	observe_recovery(sim, p, bed)
	if not p.has("round_due") or bed.type not in Sim.Beds.TYPES: return false
	if sim.S.t >= float(p.round_due):
		Sim.Stories.note(sim, p, "Утренний обход не состоялся. Передан под наблюдение по текущему протоколу.")
		p.round_done = true
		return false
	p.round_wait = true
	p.t = .75
	if not p.get("vs"):
		var spot: Dictionary = sim.spotPatient(bed)
		sim.takeSeat(p, spot)
		p.dir = spot.dir if spot.get("dir") != null else p.dir
	return true

static func _profile(sim, doctor: Dictionary, p: Dictionary) -> bool:
	var operation: Dictionary = p.get("postop", {})
	if operation.get("doctor") == doctor.id: return true
	var need: String = operation.get("type", p.get("icu_return", "gp"))
	var post = sim.room_by_id(doctor.room)
	var profile: Dictionary = sim.SPEC.get(doctor.get("spec", ""), {})
	return doctor.get("spec") != "pathology" and ((post and post.type == need) or need in profile.get("rooms", []) or
		(operation.is_empty() and post and post.type == "intake_doctor"))

static func _assign_round(sim) -> void:
	for p in sim.S.pats:
		if p.state != "treat" or not p.has("round_due") or p.get("round_done") or p.get("round_doctor"): continue
		var bed = sim.room_by_id(p.room)
		if not bed or bed.type not in Sim.Beds.TYPES: continue
		for doctor in sim.S.staff:
			if doctor.type != "doctor" or doctor.state not in ["idle", "work"] or sim.staff_engaged(doctor): continue
			var post = sim.room_by_id(doctor.room)
			if post and post.queue.any(func(id):
				var waiting = sim.pat_by_id(id)
				return waiting and (waiting.get("emg") or waiting.health < 55.0)): continue
			if not _profile(sim, doctor, p) or not _walk_to_bed(sim, doctor, bed): continue
			sim.clearSeat(doctor)
			doctor.state = "round_visit"
			doctor.round_patient = p.id
			doctor.round_end = 0.0
			p.round_doctor = doctor.id
			p.round_due = maxf(float(p.round_due), float(sim.S.t) + minf(32.0, 6.0 + float(doctor.path.size()) / 1.1))
			break

static func _walk_to_bed(sim, doctor: Dictionary, bed: Dictionary) -> bool:
	var spot: Dictionary = sim.spotPatient(bed)
	var nurse: Dictionary = sim.spotStaff(bed)
	for offset: Vector2i in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
		var x := int(spot.x) + offset.x
		var y := int(spot.y) + offset.y
		if x == nurse.x and y == nurse.y: continue
		if sim.roomAt(x, y) != sim.roomAt(spot.x, spot.y) or not sim.walk(x, y): continue
		if sim.goTo(doctor, x, y): return true
	return sim.goTo(doctor, nurse.x, nurse.y)

static func _visit(sim, doctor: Dictionary, dt: float) -> void:
	var p = sim.pat_by_id(doctor.get("round_patient"))
	if p and p.state == "treat" and not p.get("round_done"):
		if not sim.move(doctor, dt, 3.7): return
		if float(doctor.round_end) == 0.0:
			doctor.round_end = sim.S.t + 1.8
			doctor.dir = (int(p.dir) + 2) % 4
		if sim.S.t < float(doctor.round_end): return
		p.round_done = true
		p.health = minf(100.0, float(p.health) + 8.0)
		doctor.rounds = int(doctor.get("rounds", 0)) + 1
		sim.gainXp(doctor, .8)
		Sim.Stories.note(sim, p, "Утренний обход · " + str(doctor.name))
		sim.msg("🩺 %s завершил(а) обход у пациента %s." % [doctor.name, p.name])
	if p: p.erase("round_doctor")
	doctor.erase("round_patient")
	doctor.erase("round_end")
	_return_to_post(sim, doctor)

static func _consider_incident(sim) -> void:
	if not enabled(sim) or sim.S.day < 12 or not sim.first_room("staffroom"): return
	if sim.S.t < float(sim.S.get("incident_next", 128.0)): return
	sim.S.incident_next = sim.S.t + CYCLE * 3.0
	var eligible: Array = sim.S.staff.filter(func(s):
		return s.type in ROLES and s.state in ["idle", "work"] and on_duty(sim, s) and not _must_stay(sim, s) and not s.get("misconduct"))
	if eligible.is_empty(): return
	var kind: String = INCIDENTS.keys()[sim.ri(0, INCIDENTS.size() - 1)]
	var count := mini(eligible.size(), 2 if kind in ["toast", "cards"] else 1)
	for index in count: start_incident(sim, eligible[index], kind)

static func start_incident(sim, worker: Dictionary, kind: String) -> bool:
	var lounge = sim.first_room("staffroom")
	if not lounge or not INCIDENTS.has(kind) or worker.get("misconduct") or _must_stay(sim, worker): return false
	var spot: Dictionary = sim.restSpot(lounge, worker)
	if not sim.goTo(worker, spot.x, spot.y):
		worker.erase("restKey")
		return false
	sim.clearSeat(worker)
	worker.state = "staff_incident"
	worker.incident_kind = kind
	worker.incident_noted = false
	worker.incident_release = float(sim.S.t) + 7.0
	return true

static func _misconduct(sim, worker: Dictionary, dt: float) -> void:
	var at_scene: bool = sim.move(worker, dt)
	if at_scene and not worker.get("incident_noted"):
		var kind: String = worker.incident_kind
		worker.misconduct = {"kind": kind, "day": int(sim.S.day), "pending": true}
		worker.incident_noted = true
		worker.professional_rating = maxi(0, rating(worker) - int(INCIDENTS[kind][1]))
		TraitBehaviors.set_bubble(worker, {"toast": "За ночное дежурство!", "cards": "Кто спрятал туза?", "prank": "«Главврач срочно в буфет!»"}[kind], sim.S.t, 3.0)
		worker.incident_release = float(sim.S.t) + 3.5
		sim.change_reputation(-2.0, "discipline")
		sim.msg("📋 Зафиксировано нарушение у %s. %s." % [worker.name, INCIDENTS[kind][0]], true, "staff")
	if sim.S.t < float(worker.incident_release): return
	worker.erase("incident_kind")
	worker.erase("incident_noted")
	worker.erase("incident_release")
	worker.erase("restKey")
	_return_to_post(sim, worker)

static func rating(worker: Dictionary) -> int:
	return int(worker.get("professional_rating", 100))

static func fine(sim, worker: Dictionary) -> bool:
	var record: Dictionary = worker.get("misconduct", {})
	if not record.get("pending") or not INCIDENTS.has(record.get("kind")): return false
	var already := int(worker.get("pay_deduction", 0))
	var amount := mini(int(INCIDENTS[record.kind][2]), floori(float(worker.salary) / 3.0) - already)
	if amount <= 0: return false
	worker.pay_deduction = already + amount
	worker.erase("misconduct")
	sim.msg("Штраф %s будет учтён при ближайшей выплате." % worker.name)
	return true

static func valid_state(state: Dictionary) -> bool:
	if state.has("use_roster") and not state.use_roster is bool: return false
	for worker in state.staff:
		if mode(worker) not in ["auto", "night", "day"]: return false
		var score = worker.get("professional_rating", 100)
		if not (score is float or score is int) or score < 0 or score > 100: return false
		if worker.has("misconduct") and (not worker.misconduct is Dictionary or not INCIDENTS.has(worker.misconduct.get("kind"))): return false
	for p in state.pats:
		var due = p.get("round_due", 0)
		if not (due is float or due is int) or not is_finite(float(due)): return false
	return true
