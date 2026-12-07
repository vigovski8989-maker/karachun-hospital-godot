extends "res://harness/check_expansion.gd"

func _run() -> void:
	_reception()
	_toilet_and_cleanup()
	_corridor_and_staff()
	_doctor_romance()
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
