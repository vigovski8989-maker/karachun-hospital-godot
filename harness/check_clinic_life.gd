extends "res://harness/check_expansion.gd"

func _run() -> void:
	_test_postman()
	_test_reserve()
	_test_scenes()
	for mode in Sim.Challenges.MODES: _test_challenge(mode)
	_test_challenge_buttons()
	print("CLINIC_LIFE_CHECK: ", "OK" if failures == 0 else "%d failures" % failures)
	quit(0 if failures == 0 else 1)

func _test_postman() -> void:
	var sim := fresh(0)
	var room := build(sim, "ward")
	var nurse := assign(sim, room, "nurse")
	sim.S.day = 8
	sim.S.t = 8 * Sim.DAY
	Sim.Expansion.postman_visit(sim)
	var letter: Dictionary = sim.S.pats.back()
	var original_name: String = letter.name
	letter.known = true; letter.cert = 1.0; letter.need = "ward"
	letter.room = room.id; letter.state = "treat"
	room.busy = letter.id; room.queue = [letter.id]
	Sim.Stories.observe(sim, letter)
	sim.finish(letter, room, nurse)
	check(letter.get("healed") == true and sim.S.postman_story.phase == "waiting_to_thank",
		"curing the postman schedules a gratitude visit")
	if not sim.S.has("postman_story"): return
	check(letter.route_log.any(func(entry): return "Начат приём" in entry.text), "the patient journal records the department")
	var cured: int = sim.S.cured
	sim = restore(sim)
	var due: int = sim.S.postman_story.due
	sim.S.day = due
	sim.S.t = due * Sim.DAY
	Sim.Stories.postman_day(sim)
	Sim.Stories.postman_day(sim)
	var guests: Array = sim.S.pats.filter(func(p): return p.state == "story_visit")
	check(guests.size() == 1 and guests[0].name == original_name and guests[0].look_case == "pocketwinter",
		"only one returning visitor appears after reloading, with the same name and model")
	sim = restore(sim)
	tick(sim, 23.)
	check(sim.S.postman_story.phase == "waiting_for_colleagues" and sim.S.cured == cured, "a gratitude visit is not charged as a cure")
	due = int(sim.S.postman_story.due)
	sim.S.day = due; sim.S.t = due * Sim.DAY
	Sim.Stories.postman_day(sim)
	var crew: Array = sim.S.pats.filter(func(p): return p.get("postman_colleague"))
	check(crew.size() == 2 and crew[0].look_case != crew[1].look_case, "both colleagues get distinct identities")

func _test_reserve() -> void:
	var sim := fresh(2)
	var gp := build(sim, "gp")
	var ward := build(sim, "ward")
	var intake := build(sim, "intake")
	var doc := assign(sim, gp, "doctor")
	var nurse := assign(sim, ward, "nurse")
	Sim.Reserve.choose(sim, "doctor", doc.id)
	Sim.Reserve.choose(sim, "nurse", nurse.id)
	var patient: Dictionary = sim.spawnPatient()
	gp.busy = patient.id
	check(not Sim.Reserve.options(sim).any(func(o): return o.id == intake.id), "an active consultation keeps its doctor")
	gp.busy = null
	sim.takeSeat(doc, sim.spotStaff(gp)); doc.vs.ph = "sat"
	Sim.Reserve.deploy(sim, intake.id)
	check(doc.state == "reserve_move" and doc.vs.ph == "up" and gp.staff == null and ward.staff == null,
		"dispatch makes both source posts vacant and lets the doctor stand before walking")
	sim = restore(sim)
	tick(sim, 38.)
	intake = sim.room_by_id(intake.id)
	check(sim.staffReady(intake), "both crew members reach admissions after a save and reload")
	Sim.Reserve.recall(sim)
	tick(sim, 38.)
	check(sim.room_by_id(gp.id).staff == doc.id and sim.room_by_id(ward.id).staff == nurse.id,
		"recall returns both people to their original posts")

func _test_scenes() -> void:
	var sim := fresh(2)
	var office := build(sim, "accounting")
	var p: Dictionary = sim.spawnPatient()
	p.dis = "receiptfall"; p.state = "queue"
	p.x = office.door.x; p.y = office.door.y
	sim.S.t = 53.
	Sim.Stories.scene_tick(sim)
	check(p.has("story_line") and p.state == "queue", "a receipt scene leaves the patient's route alone")
	sim.S.t += 4.0
	Sim.Stories.scene_tick(sim)
	check(not p.has("story_line") and p.get("receipt_scene") == true, "the rare scene ends and cannot restart for the same patient")

func _test_challenge(mode: String) -> void:
	var sim := fresh(0)
	check(Sim.Challenges.setup(sim, mode), "preset builds through the sandbox construction rules")
	if not sim.S.has("challenge"): return
	sim = restore(sim)
	for i in int(96 * Sim.DAY / .05):
		if sim.S.challenge.has("medal"): break
		sim.update(.05)
	var run: Dictionary = sim.S.challenge
	check(run.get("arrivals") == (2 if mode == "ambulances" else 12) and run.has("medal"),
		"challenge completes every scheduled arrival and calculates a result")
	check(run.get("medal", 0) > 0, "a functioning preset can earn a medal through normal play")
	print("CHALLENGE ", mode, " arrivals=", run.arrivals, " cured=", sim.S.cured, " medal=", run.get("medal"), " day=", sim.S.day)

func _test_challenge_buttons() -> void:
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.start_level(0, false)
	game.save_game(true)
	var campaign := FileAccess.get_file_as_string(game.slot_path(0))
	game.hud.show_challenges()
	check(game.hud.modal_bg.visible, "the challenge list is reachable from the game")
	game.start_challenge("one_team")
	check(game.has_challenge_save("one_team") and FileAccess.get_file_as_string(game.slot_path(0)) == campaign,
		"challenge progress is saved separately from campaign progress")
	var layout_ids: Array = game.sim.S.rooms.map(func(r): return r.id)
	check(game.load_challenge("one_team") and game.sim.S.rooms.map(func(r): return r.id) == layout_ids,
		"the challenge reloads its own clinic and progress")
	game.queue_free()
