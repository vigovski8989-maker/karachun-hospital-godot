extends "res://harness/check_expansion.gd"

const Wave := Sim.Enteric

func _run() -> void:
	_check_opening()
	_check_spread_and_cleanup()
	_check_research_and_treatment()
	print("ENTERIC_OUTBREAK_CHECK: ", "OK" if failures == 0 else failures)
	quit(failures)

func _check_opening() -> void:
	var first_level := fresh(0)
	first_level.S.day = 48
	first_level.S.cured = 30
	Wave.on_day(first_level)
	check(Wave.state(first_level).is_empty(), "no outbreak on the introductory level")
	for side in 4:
		var sim := fresh(2)
		var placed := false
		for x in range(1, int(sim.S.w) - 7):
			var spec := {"type": Wave.WING, "x": x, "y": int(sim.S.h) - 8, "w": 7, "h": 6, "side": side}
			if sim.validRoom(spec) != null: continue
			placed = sim.buildRoom(spec) == null
			break
		check(placed, "the minimum wing fits on side %d" % side)
		var wing = sim.first_room(Wave.WING)
		check(wing and wing.sp.has("observe_c"), "the wing has three observation chairs")
		check(not sim.L().diseases.has(Wave.ID), "outbreak disease is excluded from normal arrivals")

func _check_spread_and_cleanup() -> void:
	var sim := fresh(2)
	var wing := build(sim, Wave.WING)
	var isolated := build(sim, "toilet")
	var public_wc := build(sim, "toilet")
	var nurse := assign(sim, wing, "nurse")
	isolated.enteric_only = true
	var patient: Dictionary = sim.spawn_special_patient()
	var exposed: Dictionary = sim.spawn_special_patient()
	var doctor: Dictionary = sim.hire("doctor", 0)
	var x := int(sim.S.ent.x)
	var y := int(sim.S.h) - 2
	for actor in [patient, exposed, doctor]:
		actor.x = x
		actor.y = y
	var wave := {"cases": 0, "ready": false}
	Wave.infect_patient(sim, patient, wave)
	check(Sim.Hygiene.toilet_for(sim, patient) == isolated, "ill patients prefer the isolated toilet")
	check(Sim.Hygiene.toilet_for(sim, exposed) == public_wc, "ordinary patients retain their own toilet")
	Sim.Hygiene.use_toilet(sim, isolated, patient)
	Sim.Hygiene.use_toilet(sim, public_wc, patient)
	check(isolated.dirty and public_wc.dirty and isolated.soil == 100, "one infectious visit can close every used stall")
	check(Sim.Hygiene.spill(sim, patient, 1), "vomit remains on the floor as a cleaning job")
	for sample in 6: Wave.spread(sim, wave, [patient], [])
	check(Wave.sick(exposed) and Wave.sick(doctor) and not Wave.sick(nurse), "the outbreak spreads to patients and unprotected staff")
	check(Wave.protected_worker(sim, nurse), "the assigned nurse wears isolation gear")
	Sim.Hygiene.clean_toilet(isolated)
	check(not isolated.dirty and not isolated.has("enteric_dirt"), "cleaning reopens and clears the isolation toilet")
	var cleaner: Dictionary = sim.hire("handyman", 0)
	cleaner.x = x
	cleaner.y = y
	for frame in 1000: sim.updHandy(cleaner, .05)
	check(sim.S.litter.is_empty() and not public_wc.dirty, "the cleaner removes both kinds of outbreak hazard")

func _check_research_and_treatment() -> void:
	var sim := fresh(2)
	var wing := build(sim, Wave.WING)
	assign(sim, wing, "nurse")
	build(sim, "toilet").enteric_only = true
	var cleaner: Dictionary = sim.hire("handyman", 0)
	cleaner.skill = 82
	sim.S.day = 25
	sim.S.t = 25.0 * Sim.DAY
	sim.S.cured = 11
	Wave.on_day(sim)
	check(Wave.state(sim).phase == "warning" and sim.S.pats.is_empty(), "the hospital receives a warning before the wave")
	check(not Wave.fund(sim), "research requires samples")
	for frame in 1800:
		sim.update(.05)
		if Wave.state(sim).samples >= Wave.SAMPLES: break
	var wave := Wave.state(sim)
	check(wave.samples >= Wave.SAMPLES, "the nurse takes samples from two different patients through the normal queue")
	check(not wave.ready and wave.cured == 0, "observation does not cure an infectious patient before medicine")
	var prior_balance: float = sim.S.money
	check(Wave.fund(sim) and not Wave.fund(sim), "the action funds research once")
	check(is_equal_approx(sim.S.money, prior_balance - Wave.RESEARCH_COST), "the research cost is charged to the hospital")
	tick(sim, 8.0)
	var progress := float(wave.progress)
	var restored := Sim.new()
	restored.load_data()
	restored.load_state(JSON.parse_string(sim.save_json()).S)
	wave = Wave.state(restored)
	check(progress > 0.0 and is_equal_approx(progress, float(wave.progress)) and wave.funded, "research status survives save and load")
	for frame in 2500:
		restored.update(.05)
		if wave.phase == "done": break
	check(wave.ready and wave.cured >= 3 and wave.phase == "done", "the medicine cures patients and ends the outbreak")
	check(restored.S.ledger.get("grants", 0.0) >= 3200.0, "containment pays a grant")
