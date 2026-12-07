extends "res://harness/check_expansion.gd"

func _run() -> void:
	_transport_and_theatre()
	_hiring_and_training()
	_dispatch_flow()
	_incident_changes()
	_workload_and_reputation()
	print("HOSPITAL_FLOW_CHECK: ", "OK" if failures == 0 else "%d failures" % failures)
	quit(0 if failures == 0 else 1)

func _transport_and_theatre() -> void:
	var sim := fresh(8)
	sim.S.money = 350000
	for key in sim.L().get("locked", {}): sim.S.unl[key] = 1
	var intake := build(sim, "intake")
	var theatre := build(sim, "surgery")
	var icu := build(sim, "icu")
	var ward := build(sim, "ward")
	var morgue := build(sim, "morgue")
	if intake.is_empty() or theatre.is_empty() or icu.is_empty() or ward.is_empty() or morgue.is_empty(): return
	assign(sim, intake, "nurse")
	assign(sim, sim.room_by_id(intake.doctor_post), "doctor")
	assign(sim, icu, "nurse")
	assign(sim, ward, "nurse")
	var lead := assign(sim, theatre, "doctor")
	check(not sim.staffReady(theatre), "an unstaffed theatre team cannot start surgery")
	var posts := Sim.Theatre.posts(sim, theatre)
	check(posts.size() == 3, "theatre has three distinct assistant posts")
	for post in posts: assign(sim, post, str(sim.drm(post.type).staff))
	check(sim.staffReady(theatre), "two doctors and two nurses can operate")
	var orderly: Dictionary = sim.hire("orderly", 0)
	orderly.skill = 94
	sim.hire("orderly", 0)
	var p: Dictionary = sim.spawnPatient()
	var op: Array = sim.D.dis.keys().filter(func(id): return sim.D.dis[id].cure == "surgery")
	if op.is_empty():
		check(false, "surgery has a disease fixture")
		return
	p.dis = op[0]
	p.known = true
	p.cert = 1.0
	p.need = "intake"
	p.health = 42.0
	p.wcDone = true
	p.x = float(intake.door.x)
	p.y = float(sim.S.h - 1)
	Sim.Transport.unload(p)
	var stops := []
	for frame in 4100:
		sim.update(.05)
		if p.state == "stretcher" and p.transport.moving and p.need not in stops: stops.append(p.need)
		if p.state == "leave" or p.state == "dead": break
	check(stops == ["intake", "icu", "surgery", "ward"], "orderlies take the same patient through all four stops: " + str(stops))
	check(p.get("healed", false) and sim.S.cured == 1 and int(lead.get("cases_cured", 0)) == 1, "recovery pays a single completed operation")
	var old_station: Dictionary = theatre.duplicate(true)
	old_station.id = sim.S.nid
	old_station.par = theatre.id
	old_station.staff = null
	sim.S.nid += 1
	sim.S.rooms.append(old_station)
	check(Sim.Theatre.posts(sim, old_station).size() == 3, "an extra station from an older save shares the operating crew")
	sim.S.rooms.erase(old_station)
	var deceased: Dictionary = sim.spawnPatient()
	sim.die(deceased, "fixture")
	var deceased_id: int = deceased.id
	tick(sim, 6)
	sim = restore(sim)
	for i in 160:
		tick(sim, .5)
		if sim.pat_by_id(deceased_id) == null: break
	check(sim.pat_by_id(deceased_id) == null and sim.S.morgue.size() == 1, "an available orderly takes the deceased to the morgue after reload")

func _hiring_and_training() -> void:
	var sim := fresh(5)
	var gp := build(sim, "gp")
	var cls := build(sim, "classroom")
	if gp.is_empty() or cls.is_empty(): return
	var candidate: Dictionary = sim.S.cands.doctor[1]
	candidate.skill = 91
	sim.S.rep = 350
	check(sim.hire("doctor", 1) == null, "poor reputation blocks the strongest specialist")
	sim.S.rep = 830
	var expert = sim.hire("doctor", 1)
	check(expert != null, "high reputation opens the strong candidate")
	if expert:
		expert.spec = "pathology"
		check(not sim.assign_post(expert.id, gp.id), "a pathologist cannot be manually assigned to therapy")
	var nurse: Dictionary = sim.hire("nurse", 0)
	nurse.skill = 58
	var receipt: float = sim.S.money
	check(Wave3Systems.enroll_in_classroom(sim, nurse.id, cls.id, "scrub"), "a nurse can enter operating specialization")
	tick(sim, 90)
	check(nurse.get("spec") == "scrub" and nurse.skill > 58 and sim.S.money == receipt - 1400,
		"classroom specialization charges its fee and grants both skill and profile")

func _dispatch_flow() -> void:
	var sim := fresh(5)
	var dispatch := build(sim, "dispatch")
	var gp := build(sim, "gp")
	var alternative := build(sim, "gp")
	if dispatch.is_empty() or gp.is_empty() or alternative.is_empty(): return
	var coordinator := assign(sim, dispatch, "dispatcher")
	assign(sim, alternative, "doctor")
	for i in 4:
		var p: Dictionary = sim.spawnPatient()
		p.state = "queue"
		p.need = "gp"
		p.room = gp.id
		gp.queue.append(p.id)
	Sim.Dispatch.tick(sim)
	check(int(coordinator.get("calls", 0)) == 1 and int(coordinator.get("redirected", 0)) == 1 and gp.queue.size() == 3,
		"the dispatcher directs one of four patients to a working doctor")
	check(float(coordinator.get("xp", 0.0)) > 0.0 or coordinator.skill > 92, "dispatch experience is awarded")
	check(sim.events.any(func(event): return event[0] == "voice_pa"), "dispatch sends an audible announcement with subtitles")
	var slow := fresh(0)
	var mature := fresh(0)
	for state in [slow, mature]: state.S.spawnT = 0.0
	mature.S.t = 20.0 * Sim.DAY
	mature.S.day = 20
	mature.S.rep = 780
	slow.update(.05)
	mature.update(.05)
	check(float(slow.S.spawnT) > 2.0 * float(mature.S.spawnT), "opening days and reputation affect the arrival interval")

func _incident_changes() -> void:
	var sim := fresh(5)
	var desk := build(sim, "dispatch")
	var intake := build(sim, "intake")
	assign(sim, desk, "dispatcher")
	assign(sim, intake, "nurse")
	assign(sim, sim.room_by_id(intake.doctor_post), "doctor")
	var gp := build(sim, "gp")
	for i in 3:
		var p: Dictionary = sim.spawnPatient()
		p.state = "queue"
		p.need = "gp"
		p.room = gp.id
		gp.queue.append(p.id)
	Sim.Dispatch.tick(sim)
	var history: Array = sim.events.filter(func(event): return event[0] == "voice_pa")
	check(history.size() == 1 and history[0][1].clip == "gp", "a vacant therapy post triggers the relevant announcement")
	sim.S.t += 1.1
	sim.S.ambulance = {"phase": "approach", "intake": intake.id}
	Sim.Dispatch.tick(sim)
	history = sim.events.filter(func(event): return event[0] == "voice_pa")
	check(history.size() == 2 and history[1][1].clip == "ambulance", "the ambulance call takes priority over a routine queue call")
	sim.S.t += 50.0
	Sim.Dispatch.tick(sim)
	check(sim.events.filter(func(event): return event[0] == "voice_pa").size() == 2, "an active ambulance is announced only once")
	sim.S.ambulance = null
	sim.S.t += 50.0
	Sim.Dispatch.tick(sim)
	sim.S.ambulance = {"phase": "approach", "intake": intake.id}
	sim.S.t += 1.1
	Sim.Dispatch.tick(sim)
	check(sim.events.filter(func(event): return event[0] == "voice_pa").size() == 3, "a later ambulance gets a new announcement")

func _workload_and_reputation() -> void:
	var sim := fresh(5)
	var gp := build(sim, "gp")
	var doctor := assign(sim, gp, "doctor")
	doctor.fat = 92.0
	gp.quiet_breaks = true
	gp.queue.append(5000)
	check(not sim.may_take_break(doctor, gp, 90.0), "the configured break waits for the queue")
	doctor.fat = 98.0
	check(sim.may_take_break(doctor, gp, 90.0), "critical fatigue overrides the queue break policy")
	sim.S.rep = 995.0
	sim.change_reputation(10.0, "treatment")
	sim.change_reputation(-13.0, "waiting")
	check(sim.S.rep == 987.0 and sim.S.rep_ledger == {"treatment": 5.0, "waiting": -13.0}, "the ledger records actual rather than nominal reputation")
	sim.S.day = 30
	sim.onDay()
	check(sim.S.rep_ledger.is_empty() and sim.S.last_rep_ledger.get("waiting") == -13.0, "monthly reputation rolls into the archive")
