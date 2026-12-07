extends SceneTree

const SaveStore = preload("res://scripts/save_store.gd")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var sim := fresh(5)
	for type in Sim.Expansion.DEPARTMENTS:
		var room := build(sim, type)
		check(not room.is_empty(), "%s can be built through the usual placement rules" % type)
		sim = fresh(5)
	_admissions_unlock()
	_ambulance()
	_psych_and_isolation()
	_accounting_and_service()
	_payroll_calendar()
	_consultation_and_queue()
	_reception_prepares_next()
	_multi_room_service()
	_restore_gp_aisle()
	_paired_session()
	_chief_cover()
	_staff_break()
	_ui_and_view()
	print("EXPANSION_CHECK: ", "OK" if failures == 0 else "%d failures" % failures)
	quit(0 if failures == 0 else 1)

func fresh(level: int) -> Sim:
	var sim := Sim.new()
	sim.rng.seed = 412
	sim.load_data()
	sim.newGame(level)
	sim.S.money = 150000
	sim.S.spawnT = 100000.0
	sim.S.mt = {"em": -1, "epi": -1, "vip": -1, "quake": -1}
	return sim

func build(sim: Sim, type: String) -> Dictionary:
	var size: Array = sim.drm(type).min
	var w := int(size[0]) + 2
	var h := int(size[1]) + 2
	var rows := [int(sim.S.h) - h - 1] if type == "intake" else range(int(sim.S.h) - h - 2, 0, -1)
	for y in rows:
		for x in range(1, int(sim.S.w) - w):
			var ghost := {"type": type, "x": x, "y": y, "w": w, "h": h, "side": 0}
			if sim.validRoom(ghost) == null and sim.buildRoom(ghost) == null:
				return sim.rooms_of(type).filter(func(room): return not room.get("bed_parent"))[-1]
	check(false, "could not place " + type)
	return {}

func assign(sim: Sim, room: Dictionary, type: String) -> Dictionary:
	var staff: Dictionary = sim.hire(type, 0)
	var spot: Dictionary = sim.spotStaff(room)
	staff.x = float(spot.x)
	staff.y = float(spot.y)
	staff.room = room.id
	staff.state = "work"
	staff.skill = 92
	room.staff = staff.id
	return staff

func tick(sim: Sim, seconds: float) -> void:
	for frame in roundi(seconds * 20): sim.update(.05)

func check(condition: bool, description: String) -> void:
	if condition: return
	failures += 1
	printerr("FAIL: ", description)

func _restore_gp_aisle() -> void:
	var sim := fresh(0)
	var ghost := {"type":"gp", "x":3, "y":4, "w":10, "h":5, "side":1}
	check(sim.buildRoom(ghost) == null, "side-entry office fits two stations")
	var rooms := sim.rooms_of("gp")
	if rooms.size() != 2:
		check(false, "two GP stations for the saved appointment")
		return
	# Reproduce the original save, with two chair/desk/chair sets across its only aisle.
	for room in rooms:
		var legacy = sim.layout(room)
		room.it = legacy.items; room.sp = legacy.sp
	var slot: Dictionary = rooms.back()
	var doctor := assign(sim, slot, "doctor")
	var patient: Dictionary = sim.spawnPatient()
	patient.need = "gp"; patient.room = slot.id; patient.state = "treat"
	slot.busy = patient.id
	sim.takeSeat(patient, sim.spotPatient(slot))
	sim.takeSeat(doctor, sim.spotStaff(slot))
	doctor.vs.ph = "sat"; patient.vs.ph = "sat"
	sim = restore(sim)
	slot = sim.room_by_id(slot.id)
	doctor = sim.staff_by_id(doctor.id)
	patient = sim.pat_by_id(patient.id)
	var actual: Dictionary = slot.sp.staff
	check(slot.busy == patient.id and slot.staff == doctor.id and actual.dir == 0,
		"loading opens the GP aisle and preserves the active appointment")
	check(doctor.vs.sp == actual and doctor.x == actual.x and doctor.y == actual.y
		and patient.vs.sp == slot.sp.patient and patient.x == slot.sp.patient.x and patient.y == slot.sp.patient.y,
		"both seated people follow their own relocated chairs")

func restore(sim: Sim) -> Sim:
	var state := SaveStore.decode(sim.save_json(), sim.D)
	check(not state.is_empty(), "save accepts the expansion state")
	if state.is_empty(): return sim
	var restored := Sim.new()
	restored.load_data()
	restored.rng.seed = 412
	restored.load_state(state)
	return restored

func _admissions_unlock() -> void:
	for level in [0, 1]:
		var sim := fresh(level)
		check(not sim.L().rooms.has("intake"), "admissions is absent from early construction menus")
		var ghost := {"type": "intake", "x": 2, "y": int(sim.S.h) - 7, "w": 6, "h": 6, "side": 0}
		check(not sim.canStartRoom("intake") and sim.buildRoom(ghost) != null, "direct early construction is blocked")
		sim.S.mt.em = 1
		tick(sim, 10)
		check(sim.S.em == null and sim.S.get("ambulance") == null and sim.S.mt.em == -1, "an old early schedule cannot start a new call")
	var third := fresh(2)
	check(third.L().rooms.has("intake") and third.canStartRoom("intake"), "admissions unlocks on the third level")

	# Emulate a level-one save that had already opened admissions in version 1.3.
	var legacy := fresh(0)
	legacy.L().rooms.append("intake")
	var intake := build(legacy, "intake")
	var trauma := build(legacy, "trauma")
	if intake.is_empty() or trauma.is_empty(): return
	assign(legacy, intake, "nurse")
	assign(legacy, legacy.room_by_id(intake.doctor_post), "doctor")
	assign(legacy, trauma, "doctor")
	tick(legacy, 15)
	check(legacy.S.em != null and legacy.S.em.ids.size() == 1, "legacy fixture saves during the ambulance handoff")
	legacy = restore(legacy)
	var restored = legacy.room_by_id(intake.id)
	check(restored != null and int(restored.doctor_post) == int(intake.doctor_post), "old admissions and its doctor post survive")
	tick(legacy, 5)
	check(legacy.S.em != null and legacy.S.em.ids.size() == 3, "the active legacy call finishes unloading after the update")

func _ambulance() -> void:
	var sim := fresh(2)
	var intake := build(sim, "intake")
	var trauma := build(sim, "trauma")
	var icu := build(sim, "icu")
	if intake.is_empty() or trauma.is_empty() or icu.is_empty(): return
	assign(sim, intake, "nurse")
	check(not sim.staffReady(intake), "the admissions nurse waits for the duty doctor")
	var doctor_post = sim.room_by_id(intake.get("doctor_post"))
	check(doctor_post != null, "admissions has a duty doctor station")
	if not doctor_post: return
	var orderly: Dictionary = sim.hire("orderly", 0)
	orderly.skill = 90
	assign(sim, trauma, "doctor")
	assign(sim, icu, "nurse")
	tick(sim, 10)
	check(sim.S.em == null and sim.S.get("ambulance") == null, "the third level waits for the admissions team")
	assign(sim, doctor_post, "doctor")
	check(sim.staffReady(intake), "both medics are working at admissions")
	tick(sim, 8)
	check(sim.S.get("ambulance") != null and sim.S.pats.is_empty(), "the staffed departments trigger an advance warning")
	sim = restore(sim)
	tick(sim, 5)
	check(sim.S.em.ids.size() == 1 and sim.S.em.until == int(sim.S.day) + 20, "first handoff starts the deadline")
	check(sim.S.ambulance.gate_x == intake.door.x and sim.S.ambulance.gate_x != sim.S.ent.x, "the ambulance uses the door at the separate entrance")
	sim = restore(sim)
	tick(sim, 5)
	check(sim.S.em.ids.size() == 3 and sim.S.pats.size() == 3, "saving mid-unload keeps exactly three patients")
	var seen := {}
	for i in 340:
		tick(sim, .4)
		for p in sim.S.pats: seen[p.need] = true
	check(seen.has("intake") and seen.has("icu") and seen.has("trauma"), "triage, stabilization and treatment all run")
	check(int(sim.S.get("stretcher_delivered", 0)) == 1, "an orderly takes the stretcher from the bay to admissions")
	if sim.S.em.cured < 2:
		print("Ambulance status ", sim.S.em, " patients ", sim.S.pats.map(func(p): return [p.need, p.state, p.health, p.pat, p.t, p.path.size()]))
		print("Last messages ", sim.msgs.slice(-10))
	check(sim.S.em.cured >= 2 and sim.S.get("ambulance") == null, "emergency completes and vehicle departs")
	var short_staffed := fresh(5)
	build(short_staffed, "intake")
	build(short_staffed, "trauma")
	Sim.Expansion.book_ambulance(short_staffed, "rubberjoint")
	tick(short_staffed, 16.0)
	var waiting: Array = short_staffed.S.pats.filter(func(p): return p.state == "stretcher")
	check(waiting.size() == 1 and waiting[0].health < 38.0, "unstaffed stretcher waits and health decays")
	short_staffed = restore(short_staffed)
	var money: float = short_staffed.S.money
	tick(short_staffed, 65.0)
	check(int(short_staffed.S.get("dl", {}).get("stretcher_delay", 0)) == 1, "waiting outside can end in death after reload")
	check(short_staffed.S.money == money - 350.0, "failed stretcher handoff incurs a hospital fine")

func _psych_and_isolation() -> void:
	var sim := fresh(3)
	var psych := build(sim, "psych")
	var epi := build(sim, "epidemiology")
	if psych.is_empty() or epi.is_empty(): return
	assign(sim, epi, "nurse")
	var p: Dictionary = sim.spawnPatient()
	p.dis = "quarrelradio"
	p.known = true
	p.need = "psych"
	p.crisis_wait = 23.9
	p.wcDone = true
	var orderly: Dictionary = sim.hire("orderly", 0)
	tick(sim, 3.8)
	check(p.state == "crisis" and orderly.state == "crisis", "a crisis claims an orderly")
	sim = restore(sim)
	tick(sim, 22)
	p = sim.pat_by_id(p.id)
	check(p.state == "queue" and sim.S.get("crises_resolved", 0) == 1, "orderly completes crisis after reloading")
	p.inf = true
	tick(sim, 35)
	check(not p.inf and p.get("immune") == true and p.need == "psych", "isolation returns the patient to the original queue")

func _accounting_and_service() -> void:
	var sim := fresh(5)
	var before: float = sim.S.money
	var accounting := build(sim, "accounting")
	var morgue := build(sim, "morgue")
	var service := build(sim, "crematorium")
	var colors := build(sim, "colors")
	if accounting.is_empty() or morgue.is_empty() or service.is_empty() or colors.is_empty(): return
	check(sim.S.ledger.building == sim.S.money - before, "ledger accounts for the total cost of construction")
	assign(sim, service, "orderly")
	var nurse := assign(sim, colors, "nurse")
	colors.cartridges = 0
	check(not sim.staffReady(colors), "empty ink stock stops treatment")
	sim.refill_colors(colors.id)
	check(sim.staffReady(colors) and nurse.room == colors.id, "refill restores the treatment slot")
	sim.v12Init()
	sim.S.morgue.append({"name": "Тест", "day": -1})
	tick(sim, 2.0)
	sim = restore(sim)
	tick(sim, 35.0)
	check(sim.S.morgue.is_empty() and sim.S.get("cremations", 0) == 1, "morgue transfer resumes and completes exactly once")
	check(sim.S.ledger.service == -530, "transfer and refill are reflected in the service ledger")
	var forecast := sim.payroll_forecast()
	sim.S.day = 30
	sim.onDay()
	check(sim.S.money == forecast.reserve and sim.S.last_ledger.salary == -forecast.wages, "forecast matches the actual monthly charge")

func _payroll_calendar() -> void:
	var sim := fresh(0)
	var doctor: Dictionary = sim.hire("doctor", 0)
	var nurse: Dictionary = sim.hire("nurse", 0)
	var wages := int(doctor.salary) + int(nurse.salary)
	sim.S.day = Sim.MONTH_DAYS - 1
	sim.S.t = Sim.MONTH_DAYS * Sim.DAY - .1
	var balance: float = sim.S.money
	sim.update(.05)
	check(sim.S.money == balance, "salary does not post before the month changes")
	sim.update(.06)
	check(sim.S.day == Sim.MONTH_DAYS and sim.S.money == balance - wages and sim.S.last_ledger.salary == -wages,
		"calendar pays both employees automatically without an accounting room")
	sim = restore(sim)
	sim.update(.05)
	check(sim.S.money == balance - wages, "loading after payday does not post the same salaries twice")

func _staff_break() -> void:
	var sim := fresh(2)
	var room := build(sim, "staffroom")
	if room.is_empty(): return
	var first: Dictionary = sim.hire("nurse", 0)
	var second: Dictionary = sim.hire("doctor", 0)
	for staff in [first, second]:
		staff.state = "rest"
		staff.x = float(room.x + 1)
		staff.y = float(room.y + 1)
	sim.S.t = 20.0
	Sim.Expansion.staff_break(sim)
	check(first.get("break_line") is String and second.get("break_line") is String, "two adults on break exchange lines")
	first.state = "goto"
	Sim.Expansion.staff_break(sim)
	check(first.break_line == null and second.break_line == null, "dialogue ends when someone is called to work")

func _consultation_and_queue() -> void:
	var sim := fresh(0)
	var gp := build(sim, "gp")
	if gp.is_empty(): return
	var doctor := assign(sim, gp, "doctor")
	var patient: Dictionary = sim.spawnPatient()
	patient.need = "gp"
	patient.state = "queue"
	patient.room = gp.id
	patient.path = [{"x": sim.S.ent.x + 1, "y": sim.S.ent.y}]
	gp.queue.append(patient.id)
	sim._pat_queue(patient, .05)
	check(patient.state == "enter" and gp.busy == patient.id, "the next patient drops the waiting route as soon as called")
	var before: float = sim.S.money
	sim.finish(patient, gp, doctor)
	check(sim.S.money == before + Sim.CONSULTATION_FEE, "a completed first GP appointment earns its fee")
	sim = restore(sim)
	var restored = sim.pat_by_id(patient.id)
	gp = sim.first_room("gp")
	restored.need = "gp"
	sim.finish(restored, gp, sim.staff_by_id(doctor.id))
	check(sim.S.money == before + Sim.CONSULTATION_FEE, "after loading, a follow-up appointment does not charge the first fee again")
	var forecast := sim.payroll_forecast()
	var construction := sim.payroll_forecast(750, 2, 4200)
	check(construction.reserve == forecast.reserve - 750 - 100 - 4200, "forecast includes construction, added salary, and upkeep")

func _reception_prepares_next() -> void:
	var sim := fresh(0)
	var reception := build(sim, "reception")
	if reception.is_empty(): return
	assign(sim, reception, "receptionist")
	var current: Dictionary = sim.spawnPatient()
	var next: Dictionary = sim.spawnPatient()
	current.dis = "pocketwinter"
	current.state = "treat"
	current.room = reception.id
	next.dis = "pocketwinter"
	next.state = "queue"
	next.room = reception.id
	reception.queue = [current.id, next.id]
	reception.busy = current.id
	sim._pat_queue(next, .05)
	var door: Dictionary = sim.doorOut(reception)
	check(next.state == "queue" and next.called_to_door == reception.id and not next.path.is_empty()
		and next.path.back() == door and reception.busy == current.id,
		"the next patient moves toward the counter while the current appointment is still active")

func _multi_room_service() -> void:
	var sim := fresh(0)
	var ghost := {"type": "gp", "x": 2, "y": 4, "w": 6, "h": 5, "side": 0}
	sim.v24Pre(ghost, 2)
	check(sim.buildRoom(ghost) == null, "a three-place therapist's office can be built")
	var slots := sim.rooms_of("gp")
	check(slots.size() == 3, "the office has three separate work positions")
	if slots.size() != 3: return
	for index in slots.size():
		if index > 0: assign(sim, slots[index], "doctor")
	var p: Dictionary = sim.spawnPatient()
	p.need = "gp"
	p.state = "queue"
	p.room = slots[0].id
	slots[0].queue.append(p.id)
	sim._pat_queue(p, .05)
	check(p.state == "enter" and p.room != slots[0].id, "a free therapist serves patients from a sibling queue")
	assign(sim, slots[0], "doctor")
	for i in 5:
		var waiting: Dictionary = sim.spawnPatient()
		waiting.need = "gp"
	var seen := {}
	for frame in 360:
		tick(sim, .1)
		for slot in slots:
			var patient = sim.pat_by_id(slot.busy)
			if patient and patient.state == "treat": seen[slot.id] = true
	check(seen.size() == 3, "all three therapists actually see patients in one physical room")

func _paired_session() -> void:
	var sim := fresh(4)
	var room := build(sim, "sync")
	if room.is_empty(): return
	assign(sim, room, "nurse")
	room.paired = true
	var primary: Dictionary = sim.spawnPatient()
	var second: Dictionary = sim.spawnPatient()
	for patient in [primary, second]:
		patient.dis = "secondshift"
		patient.known = true
		patient.cert = 1.0
		patient.room = room.id
		patient.need = room.type
		patient.wcDone = true
		room.queue.append(patient.id)
	var first_spot: Dictionary = sim.spotPatient(room)
	var door: Dictionary = sim.doorOut(room)
	primary.x = float(first_spot.x)
	primary.y = float(first_spot.y)
	primary.state = "enter"
	room.busy = primary.id
	second.x = float(door.x)
	second.y = float(door.y)
	second.state = "queue"
	tick(sim, 1)
	check(second.state == "sync_partner", "second patient starts walking to the other bed")
	tick(sim, 19)
	check(room.queue.is_empty() and room.busy == null and second.state != "sync_partner", "paired session frees both beds")

func _chief_cover() -> void:
	var sim := fresh(2)
	var office := build(sim, "chief")
	var target := build(sim, "gp")
	if office.is_empty() or target.is_empty(): return
	var chief: Dictionary = sim.hire("doctor", 0)
	var spare: Dictionary = sim.hire("doctor", 0)
	sim.appointChief(chief.id)
	var p: Dictionary = sim.spawnPatient()
	p.need = "gp"
	sim.updPatient(p, .05)
	var proposal := sim.cover_suggestion()
	check(not proposal.is_empty() and proposal.staff.id == spare.id, "chief suggests a compatible free worker")
	if proposal.is_empty(): return
	sim.apply_cover(target.id, spare.id)
	tick(sim, 24)
	if not sim.staffReady(target):
		print("Substitute status ", [target.staff, spare.state, spare.room, spare.path.size(), spare.x, spare.y])
	check(target.staff == spare.id and sim.staffReady(target), "assigned substitute reaches the room")

func _ui_and_view() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.sim.newGame(5)
	game.sim.S.money = 150000
	var accounting := build(game.sim, "accounting")
	var intake := build(game.sim, "intake")
	var trauma := build(game.sim, "trauma")
	if accounting.is_empty() or intake.is_empty() or trauma.is_empty():
		game.queue_free()
		return
	game.hud.show_sel({"k": "room", "id": accounting.id})
	game.sim.startEmergency()
	game.hud.show_sel({"k": "room", "id": intake.id})
	var patient: Dictionary = game.sim.spawnPatient()
	patient.dis = "monochrome"
	game.hud.show_sel({"k": "pat", "id": patient.id})
	game.view.sync(.05)
	check(game.view.ambulance_view.visible and game.view.puppets.has(patient.id), "3D world displays the ambulance and new patient")
	game.queue_free()
