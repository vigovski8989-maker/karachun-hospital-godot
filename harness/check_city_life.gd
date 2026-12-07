extends "res://harness/check_expansion.gd"

func _run() -> void:
	_partner_trip()
	_city_duty()
	_mentor_shift()
	_repeat_visit()
	_route_preview()
	print("CITY_LIFE_CHECK: ", "OK" if failures == 0 else "%d failures" % failures)
	quit(0 if failures == 0 else 1)

func _partner_trip() -> void:
	var sim := fresh(5)
	var intake := build(sim, "intake")
	if intake.is_empty(): return
	var p: Dictionary = sim.spawnPatient()
	p.dis = "rubberjoint"
	p.known = true
	p.cert = .92
	p.need = "trauma"
	p.health = 18.0
	p.x = float(intake.door.x)
	p.y = float(sim.S.h) - 2.0
	var id: int = p.id
	check(not Sim.Partner.send(sim, id), "transfer is unavailable until the patient is stable")
	p.health = 51.0
	var balance: float = sim.S.money
	sim.S.em = {"dis": p.dis, "ids": [id], "n": 3, "cured": 0, "until": 20, "bonus": 5000}
	p.emg = true
	check(Sim.Partner.send(sim, id), "a known case can be referred to a partner")
	tick(sim, 15.0)
	check(sim.S.money == balance and p.state == "stretcher", "the car waits for a patient on a stretcher, with no early payment")
	sim.hire("orderly", 0)
	sim = restore(sim)
	tick(sim, 85.0)
	check(sim.pat_by_id(id) == null and sim.S.get("partner_trip") == null, "a staffed transfer loads the patient and departs after reload")
	if sim.S.money != balance + Sim.Partner.FEE or int(sim.S.em.get("referred", 0)) != 1:
		print("TRIP TRACE ", [balance, sim.S.money, sim.S.em, sim.S.get("ledger", {}), sim.msgs.slice(-4)])
	check(sim.S.money == balance + Sim.Partner.FEE and sim.S.cured == 0 && int(sim.S.em.get("referred", 0)) == 1,
		"the transfer pays once, credits the ambulance call and does not count as a cure")
	check(int(sim.S.get("transfer_trust", 50)) == 58, "successful referral improves future ambulance trust")

func _city_duty() -> void:
	var sim := fresh(4)
	var trauma := build(sim, "trauma")
	if trauma.is_empty(): return
	var surgeon := assign(sim, trauma, "doctor")
	sim.S.day = 22
	sim.S.cured = 6
	Sim.Town.on_day(sim)
	var event: Dictionary = sim.S.get("town_events", {}).get("current", {})
	check(event.get("kind") == "marathon" and event.start == 27, "a planned marathon is announced five days ahead")
	if event.is_empty(): return
	check(Sim.Town.accept(sim, int(event.id)), "repeat city events are optional")
	sim.S.day = int(event.start)
	sim.S.t = sim.S.day * sim.DAY
	var timer: float = sim.S.spawnT
	Sim.Town.tick(sim)
	Sim.Town.tick(sim)
	check(sim.S.pats.size() == 1 and sim.S.spawnT == timer, "the city case does not accelerate ordinary arrivals")
	sim.S.t += 10.1
	Sim.Town.tick(sim)
	sim.S.t += 10.1
	Sim.Town.tick(sim)
	check(sim.S.pats.size() == 3 and sim.S.pats.all(func(p): return p.dis == "finish_fever"), "three marathon patients arrive one at a time")
	sim = restore(sim)
	var funds: float = sim.S.money
	var room = sim.room_by_id(trauma.id)
	for patient in sim.S.pats.slice(0, 2): sim.complete_treatment(patient, room, sim.staff_by_id(surgeon.id))
	sim.S.day = int(event.due)
	Sim.Town.on_day(sim)
	check(sim.S.town_events.history[0].status == "Выполнен" and sim.S.ledger.town_contracts == 1550 and sim.S.money > funds,
		"two cured cases qualify for the promised contract reward after reload")

func _mentor_shift() -> void:
	var sim := fresh(5)
	var gp := build(sim, "gp")
	if gp.is_empty(): return
	var mentor := assign(sim, gp, "doctor")
	var student: Dictionary = sim.hire("doctor", 0)
	var start_skill: int = student.skill
	check(Sim.Mentor.start(sim, int(mentor.id), int(student.id)), "a senior doctor can give a practical shift to a free junior doctor")
	if student.state != "mentor_study": return
	for i in 120:
		tick(sim, .5)
		if student.path.is_empty(): break
	if student.state != "mentor_study" or not student.path.is_empty() or Sim.Mentor.efficiency(sim, mentor) != .86:
		print("MENTOR TRACE ", [student.state, student.path.size(), student.get("study_spot"), mentor.state, mentor.room, mentor.get("coaching"), sim.msgs.slice(-4)])
	check(student.state == "mentor_study" and student.path.is_empty() and Sim.Mentor.efficiency(sim, mentor) == .86,
		"the trainee walks to the consultation and reduces the mentor's throughput")
	sim = restore(sim)
	student = sim.staff_by_id(student.id)
	mentor = sim.staff_by_id(mentor.id)
	var patient: Dictionary = sim.spawnPatient()
	patient.room = gp.id
	patient.need = "gp"
	patient.state = "treat"
	sim.finish(patient, sim.room_by_id(gp.id), mentor)
	check(student.skill > start_skill and int(student.get("mentored_cases", 0)) == 1, "a finished consultation grants practice after reloading")
	Sim.Mentor.stop(sim, int(mentor.id))
	check(student.state == "idle" and Sim.Mentor.efficiency(sim, mentor) == 1.0, "ending the shift releases the student and restores normal speed")

func _repeat_visit() -> void:
	var sim := fresh(5)
	sim.S.day = 14
	var p: Dictionary = sim.spawnPatient()
	while int(p.id) % 4 != 0:
		sim.S.pats.erase(p)
		p = sim.spawnPatient()
	p.known = true
	p.cert = .88
	p.dis = "pocketwinter"
	p.need = "ward"
	sim.leave(p, "🏠", 3.0)
	var history: Array = sim.S.get("followups", [])
	check(history.size() == 1, "an unresolved visit is remembered")
	if history.is_empty(): return
	sim = restore(sim)
	sim.S.day = 23
	Sim.Followup.on_day(sim)
	check(sim.S.get("followup_visits", 0) == 0, "the patient waits for a working ward before deciding to return")
	var ward := build(sim, "ward")
	assign(sim, ward, "nurse")
	Sim.Followup.on_day(sim)
	var returned: Dictionary = sim.S.pats.back()
	check(returned.get("followup", false) and returned.name == p.name and int(returned.look_id) == int(p.id) and returned.id != p.id,
		"the return visit preserves identity with a new appointment")

func _route_preview() -> void:
	var sim := fresh(5)
	var x := int(sim.S.ent.x)
	var y := int(sim.S.ent.y) - 2
	var region := Rect2i(x, y, 1, 1)
	var route = sim.path(x, y + 1, x, y - 1, region)
	check(route != null and route.size() > 2 and route.all(func(cell): return not region.has_point(Vector2i(cell.x, cell.y))),
		"construction preview detours around the proposed footprint")
	var normal = sim.path(x, y + 1, x, y - 1)
	check(normal != null and normal.size() == 2, "preview leaves the live hospital path cache untouched")
