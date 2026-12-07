extends RefCounted

const MODES := {
	"ambulances": {
		"name": "Две скорые подряд",
		"objective": "Два вызова по три пациента. Вылечите не меньше четырёх из шести.",
		"goal": 4, "total": 6, "days": 75,
	},
	"one_team": {
		"name": "Смена с одной бригадой",
		"objective": "Вылечите хотя бы восемь пациентов силами одного врача и одной медсестры.",
		"goal": 8, "total": 12, "days": 90,
	},
}
const MEDALS := ["", "Бронза", "Серебро", "Золото"]

static func setup(sim, mode: String) -> bool:
	if not MODES.has(mode): return false
	TycoonSystems.setup_sandbox(sim)
	sim.S.money = 35000
	sim.S.spawnT = 100000.0
	sim.S.mt = {"em": -1, "epi": -1, "quake": -1, "vip": -1}
	sim.S.challenge = {"mode": mode, "arrivals": 0, "peak_staff": 0, "next_day": 2}
	if mode == "ambulances":
		var intake := _build(sim, "intake")
		var trauma := _build(sim, "trauma")
		var icu := _build(sim, "icu")
		if intake.is_empty() or trauma.is_empty() or icu.is_empty(): return false
		var post: Dictionary = sim.room_by_id(intake.doctor_post)
		_staff(sim, intake, "nurse")
		_staff(sim, post, "doctor")
		_staff(sim, trauma, "doctor")
		_staff(sim, icu, "nurse")
		var orderly: Dictionary = sim.hire("orderly", 0)
		orderly.no_poach = true
	else:
		var gp := _build(sim, "gp")
		var ward := _build(sim, "ward")
		if gp.is_empty() or ward.is_empty(): return false
		_staff(sim, gp, "doctor")
		_staff(sim, ward, "nurse")
	sim.S.challenge.peak_staff = sim.S.staff.size()
	sim.S.money = 12000
	sim.S.ledger = {}
	return true

static func _build(sim, kind: String) -> Dictionary:
	var minimum: Array = sim.drm(kind).min
	var w := int(minimum[0]) + 2
	var h := int(minimum[1]) + 2
	var columns: Array = range(1, int(sim.S.w) - w)
	var entrance := int(sim.S.ent.x)
	var center := entrance + (8 if kind == "intake" else 0)
	columns.sort_custom(func(a, b): return absi(a + w / 2 - center) < absi(b + w / 2 - center))
	var rows: Array = [int(sim.S.h) - h - 1] if kind == "intake" else range(int(sim.S.h) - h - 2, 0, -1)
	for y in rows:
		for x in columns:
			var ghost := {"type": kind, "x": x, "y": y, "w": w, "h": h, "side": 0}
			if sim.validRoom(ghost) == null and sim.buildRoom(ghost) == null:
				return sim.roomAt(x, y)
	return {}

static func _staff(sim, room: Dictionary, role: String) -> void:
	var worker: Dictionary = sim.hire(role, 0)
	var spot: Dictionary = sim.spotStaff(room)
	room.staff = worker.id
	worker.room = room.id
	worker.state = "work"
	worker.skill = 94
	worker.no_poach = true
	worker.x = float(spot.x); worker.y = float(spot.y)
	worker.dir = spot.get("dir", 1)
	sim.takeSeat(worker, spot)
	if worker.vs: worker.vs.ph = "sat"

static func tick(sim) -> void:
	var run: Dictionary = sim.S.get("challenge", {})
	if run.is_empty() or run.has("medal"): return
	var day := int(sim.S.day)
	var mode: String = run.mode
	run.peak_staff = maxi(int(run.peak_staff), sim.S.staff.size())
	if mode == "one_team" and not run.get("over_staff", false):
		var roles := {}
		for worker in sim.S.staff:
			if worker.type not in ["doctor", "nurse"] or roles.has(worker.type):
				run.over_staff = true
				break
			roles[worker.type] = true
	if mode == "ambulances":
		if run.arrivals < 2 and day >= run.next_day and not sim.S.em and not sim.S.get("ambulance"):
			Sim.Expansion.book_ambulance(sim, "rubberjoint")
			if sim.S.get("ambulance"):
				run.arrivals += 1
				run.next_day = day + 1
				sim.msg("🚑 Испытание · вызов %d из 2." % int(run.arrivals), true)
		if run.arrivals == 2 and not sim.S.em and not sim.S.get("ambulance"):
			_finish(sim, run)
			return
	elif run.arrivals < 12 and day >= run.next_day:
		for i in 3:
			var p: Dictionary = sim.spawnPatient()
			p.dis = "pocketwinter"
			p.erase("masked_orig"); p.erase("masked_into")
			p.need = "gp"; p.wcDone = true
			p.pat = 130.0
		run.arrivals += 3
		run.next_day = day + 6
	if day >= MODES[mode].days or (mode == "one_team" and run.arrivals == 12 and sim.S.pats.is_empty()):
		_finish(sim, run)

static func _finish(sim, run: Dictionary) -> void:
	var def: Dictionary = MODES[run.mode]
	var cured := int(sim.S.cured)
	var medal := 0
	if cured >= def.goal and not run.get("over_staff", false):
		medal = 3 if cured >= def.total else (2 if cured >= def.total - (1 if run.mode == "ambulances" else 2) else 1)
	run.medal = medal
	sim.speed = 0
	sim.events.append(["challenge_result", run.mode])

static func valid_state(state: Dictionary) -> bool:
	if not state.has("challenge"): return true
	var run = state.challenge
	if not run is Dictionary or not MODES.has(run.get("mode")) or state.get("sandbox") != true: return false
	for key in ["arrivals", "next_day", "peak_staff", "medal"]:
		if key == "medal" and not run.has(key): continue
		var number = run.get(key)
		if not (number is int or number is float) or number < 0 or int(number) != number: return false
	return int(run.get("medal", 0)) <= 3
