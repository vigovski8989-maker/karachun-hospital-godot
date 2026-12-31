extends "res://harness/check_expansion.gd"

func _run() -> void:
	_reception()
	_toilet_and_cleanup()
	_corridor_and_staff()
	_doctor_romance()
	_chances_by_game_time()
	print("HYGIENE_AND_STAFF_CHECK: ", "OK" if failures == 0 else failures)
	quit(failures)

func _reception() -> void:
	for side in 4:
		var sim := fresh(0)
		var ghost := {"type": "reception", "x": 7, "y": 8, "w": 7, "h": 5, "side": side}
		check(sim.validRoom(ghost) == null and sim.buildRoom(ghost) == null, "minimum reception fits on facing %d" % side)
		var room = sim.first_room("reception")
		if not room: continue
		assign(sim, room, "receptionist")
		var p: Dictionary = sim.spawnPatient()
		for frame in 1000:
			sim.update(.05)
			if p.get("registration_paid"): break
		check(p.get("registration_paid", false), "patient reaches the desk and registers on facing %d" % side)

func _toilet_and_cleanup() -> void:
	var sim := fresh(3)
	var stall := build(sim, "toilet")
	if stall.is_empty(): return
	var patient: Dictionary = sim.spawnPatient()
	patient.dis = "yawn"
	for visit in 4: Sim.Hygiene.use_toilet(sim, stall, patient)
	check(stall.get("dirty") and Sim.Hygiene.soil(stall) == 76, "four ordinary visits build up enough dirt to close the stall")
	check(Sim.Hygiene.toilet_for(sim, patient) == null, "a dirty stall is not assigned")
	var cleaner: Dictionary = sim.hire("handyman", 0)
	var spot = sim.wcCleanSpot(stall)
	cleaner.x = float(spot.x)
	cleaner.y = float(spot.y)
	stall.busy = patient.id
	sim.updHandy(cleaner, .05)
	check(not cleaner.get("task"), "a cleaner waits for the visitor to leave")
	stall.busy = null
	for frame in 420: sim.updHandy(cleaner, .05)
	check(not stall.get("dirty") and Sim.Hygiene.soil(stall) == 0, "a completed cleanup reopens the stall with no leftover dirt")
	patient.dis = "diarrhea"
	Sim.Hygiene.use_toilet(sim, stall, patient)
	check(stall.dirty, "a severe case can close the stall after one visit")

func _corridor_and_staff() -> void:
	var sim := fresh(3)
	var gp := build(sim, "gp")
	var wc := build(sim, "toilet")
	if gp.is_empty() or wc.is_empty(): return
	var doctor := assign(sim, gp, "doctor")
	sim.S.cured = 2
	sim.S.day = 5
	sim.S.t = 40.0
	doctor.wc_pressure = 400.0
	check(Sim.Hygiene.staff_update(sim, doctor, .05) and doctor.state == "staff_wc" and wc.busy == doctor.id,
		"a doctor leaves between consultations and reserves an available stall")
	for frame in 1100:
		sim.updStaff(doctor, .05)
		sim.tickVs(doctor, .05)
		if doctor.state != "staff_wc": break
	check(wc.busy == null and Sim.Hygiene.soil(wc) == 19 and doctor.room == gp.id, "doctor washes hands and returns to the original post")
	var door := sim.doorOut(gp)
	doctor.x = float(door.x)
	doctor.y = float(door.y)
	check(Sim.Hygiene.spill(sim, doctor, 1), "a staff member can leave a vomit stain in a corridor")
	var p: Dictionary = sim.spawnPatient()
	p.x = doctor.x
	p.y = doctor.y
	p.dis = "diarrhea"
	p.need = "gp"
	p.state = "queue"
	p.room = gp.id
	p.wc = 80.0
	p.wcAt = 10.0
	p.dzInit = true
	p.wc_urge_since = sim.S.t - 16.0
	gp.busy = -99
	gp.queue = [p.id]
	wc.dirty = true
	sim._dz_queue(p, .05)
	check(sim.S.litter.any(func(mess): return mess.get("v") == 2 and mess.get("source") == p.id), "waiting too long at a dirty toilet causes a corridor accident")
	var issues := Sim.Dispatch.incidents(sim)
	check(issues.any(func(issue): return issue.kind == "hall_cleanup") and issues.any(func(issue): return issue.kind == "toilet_cleanup"), "hygiene incidents are actionable in the summary")

# What happens to people by chance (a walk with nothing to do, a book, a soda) comes as often on a fast phone as on a slow one
# and at any speed of the game: updates are 0.0093 s of game time on x1 at 60 frames, 0.037 on x4, 0.05 at the most.
func _chances_by_game_time() -> void:
	var sim := fresh(3)
	var library := build(sim, "library")
	var theatre := build(sim, "transplant")
	if library.is_empty() or theatre.is_empty(): return
	var bare := fresh(3)     # no library to go to
	var hall := Vector2(int(sim.S.ent.x), int(sim.S.h) - 3)
	sim.S.items.append({"type": "soda", "x": int(hall.x) + 4, "y": int(hall.y)})
	var person := func(who: Dictionary, state: String) -> Dictionary:
		who.merge({"x": hall.x, "y": hall.y, "path": [], "state": state, "room": null, "vs": null}, true)
		return who
	var clerk: Dictionary = person.call(sim.hire("receptionist", 0), "idle")     # no post for her here
	var idler: Dictionary = person.call(bare.hire("receptionist", 0), "idle")
	var cleaner: Dictionary = person.call(sim.hire("handyman", 0), "idle")
	var lost: Dictionary = person.call(sim.spawnPatient(), "seek")
	var waits: Dictionary = person.call(sim.spawnPatient(), "seek")
	for id in sim.D.dis:
		if sim.D.dis[id].cure == "transplant" and sim.D.dis[id].get("organ"): waits.dis = id
	var thirsty: Dictionary = person.call(sim.spawnPatient(), "queue")
	thirsty.x = hall.x + 3.0
	var set_off := func(who: Dictionary) -> bool:
		var gone: bool = not who.path.is_empty()
		who.path = []
		return gone
	var cases := {
		"a worker with nothing to do takes a walk": func(dt: float) -> bool:
			bare.updStaff(idler, dt)
			return set_off.call(idler),
		"a worker with nothing to do goes to read": func(dt: float) -> bool:
			sim.updStaff(clerk, dt)
			var reads: bool = clerk.state == "read"
			clerk.merge({"state": "idle", "path": [], "rd": null}, true)
			return reads,
		"a cleaner with nothing to do takes a walk": func(dt: float) -> bool:
			sim.updHandy(cleaner, dt)
			return set_off.call(cleaner),
		"a patient with no office to go to walks about": func(dt: float) -> bool:
			lost.merge({"need": "none", "wait": 0.0}, true)
			sim._pat_seek(lost, dt)
			return set_off.call(lost),
		"a patient waiting for an organ walks about": func(dt: float) -> bool:
			waits.merge({"need": "transplant", "state": "seek", "ow": 0.0, "health": 90.0, "pat": 90.0}, true)
			sim.updPatient(waits, dt)
			return set_off.call(waits),
		"a tired patient takes a soda": func(dt: float) -> bool:
			thirsty.merge({"drank": false, "pat": 40.0}, true)
			sim.patRate(thirsty, 1.0, dt)
			return thirsty.drank}
	for what: String in cases:
		var means := []
		for dt: float in [.05, .0373, .0093]:
			var time := 0.0
			var times := 0
			while times < 200 and time < 100.0 + times * 100.0:
				time += dt
				if cases[what].call(dt): times += 1
			means.append(time / maxf(1.0, times))
		print("  %s: every %.1f s of game time; on x4 %.1f, on x1 %.1f" % [what, means[0], means[1], means[2]])
		check(means[0] < 90.0 and absf(means[1] / means[0] - 1.0) < .3 and absf(means[2] / means[0] - 1.0) < .3,
			"%s as often at any frame rate (every %.1f, %.1f, %.1f s)" % [what, means[0], means[1], means[2]])

func _doctor_romance() -> void:
	var sim := fresh(4)
	var lounge := build(sim, "staffroom")
	if lounge.is_empty(): return
	var doctor: Dictionary = sim.hire("doctor", 0)
	var nurse: Dictionary = sim.hire("nurse", 0)
	doctor.sex = "f"
	doctor.trait = "amorous"
	var spot := sim.doorOut(lounge)
	for worker in [doctor, nurse]:
		worker.x = float(spot.x)
		worker.y = float(spot.y)
	for i in 25:
		sim.S.t = (i + 1) * 8.0
		TraitBehaviors.tick_romance_and_tryst(sim, .05)
		if doctor.get("flirt_with") == nurse.id: break
	check(doctor.get("flirt_with") == nurse.id and nurse.get("flirt_with") == doctor.id, "a doctor can initiate reciprocal flirting without a handyman")
	check(TraitBehaviors._begin_staffroom_tryst(sim, lounge, doctor, nurse), "doctor and nurse can use the existing private staffroom scene")
	var tr: Dictionary = sim.S.get("tryst_scene", {})
	check(tr.get("a") == doctor.id and tr.get("b") == nurse.id, "staffroom scene preserves the selected participants")
