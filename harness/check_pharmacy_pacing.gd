extends "res://harness/check_expansion.gd"

func _run() -> void:
	_check_pharmacy()
	_check_pharmacy_save()
	_check_opening()
	_check_hud()
	await process_frame
	print("PHARMACY_PACING_CHECK: ", "OK" if failures == 0 else failures)
	quit(failures)

func _check_pharmacy() -> void:
	for side in 4:
		var sim := fresh(0)
		var plan := {"type": "pharmacy", "x": 7, "y": 8, "w": 6, "h": 5, "side": side}
		var reason = sim.buildRoom(plan)
		check(reason == null, "the minimum pharmacy can be built with door %d · %s" % [side, str(reason)])
		if reason != null: continue
		var pharmacy = sim.first_room("pharmacy")
		var counter: Dictionary = pharmacy.it[0]
		var door := sim.doorOut(pharmacy)
		var money: float = sim.S.money
		check(sim.v42ItemCheck("bin", door.x, door.y, 1).bad != null, "the preview rejects a bin in front of door %d" % side)
		check(sim.placeItem("bin", door.x, door.y, 1) == null and sim.S.money == money, "placing a bin cannot block door %d or take payment" % side)
		var nurse: Dictionary = sim.hire("nurse", 0)
		if side % 2 == 1: nurse.spec = "critical"
		nurse.state = "rest"
		check(Wave3Systems.drop_staff_at(sim, nurse.id, counter.x, counter.y), "drop on the counter assigns a nurse at the doorway")
		check(sim.walk(nurse.x, nurse.y) and nurse.room == pharmacy.id, "nurse lands on the floor with the correct assignment")
		check(nurse.path.any(func(tile): return tile.x == pharmacy.door.x and tile.y == pharmacy.door.y)
			and nurse.path.all(func(tile): return sim.walk(tile.x, tile.y)), "the nurse walks through the door and around the counter")
		for frame in 500:
			sim.update(.05)
			if sim.staffReady(pharmacy): break
		check(sim.staffReady(pharmacy), "nurse walks to a reachable working spot")
		var patient: Dictionary = sim.spawn_special_patient()
		patient.need = "pharmacy"
		patient.dis = "receiptfall"
		patient.known = true
		patient.wcDone = true
		patient.x = float(door.x); patient.y = float(door.y)
		for frame in 800:
			sim.update(.05)
			if pharmacy.busy == patient.id and patient.state == "treat": break
		check(patient.state == "treat" and pharmacy.busy == patient.id, "a patient enters pharmacy on side %d (state %s, destination %s)" % [side, patient.state, patient.need])

func _check_pharmacy_save() -> void:
	var sim := fresh(0)
	var pharmacy := build(sim, "pharmacy")
	var nurse := assign(sim, pharmacy, "nurse")
	var staff_spot := sim.spotStaff(pharmacy)
	var counter: Dictionary = pharmacy.it[0]
	var door := sim.doorOut(pharmacy)
	# Simulate a save made when the outside door tile could contain furniture.
	sim.S.items.append({"type": "bin", "x": door.x, "y": door.y, "fp": [1, 1], "dir": 1, "fill": 42.0})
	nurse.x = float(counter.x)
	nurse.y = float(counter.y)
	sim.invBlk()
	check(not sim.staffReady(pharmacy), "an adjacent nurse inside the counter does not count as ready")
	var restored := fresh(0)
	restored.load_state(JSON.parse_string(sim.save_json()).S)
	var room: Dictionary = restored.first_room("pharmacy")
	var worker = restored.staff_by_id(nurse.id)
	check(restored.walk(door.x, door.y) and restored.S.items.size() == 1
		and is_equal_approx(float(restored.S.items[0].fill), 42.0) and restored.S.money == sim.S.money,
		"an old save moves the blocking bin to an open tile without selling it")
	for frame in 600:
		restored.update(.05)
		if restored.staffReady(room): break
	check(restored.staffReady(room) and worker.room == room.id and is_equal_approx(worker.x, float(staff_spot.x))
		and is_equal_approx(worker.y, float(staff_spot.y)), "the nurse in an old save returns to her actual working spot")

	var patient: Dictionary = restored.spawn_special_patient()
	patient.need = "pharmacy"
	patient.dis = "receiptfall"
	patient.known = true
	patient.wcDone = true
	for frame in 1100:
		restored.update(.05)
		if room.busy == patient.id and patient.state == "treat": break
	check(room.busy == patient.id and patient.state == "treat", "a patient reaches the pharmacy from the hospital entrance after load")

func _check_opening() -> void:
	var sim := fresh(0)
	sim.S.spawnT = 0.0
	var upper := 0
	for frame in 1200:
		sim.update(.05)
		upper = maxi(upper, sim.S.pats.filter(func(p): return p.state not in ["leave", "dead"]).size())
	check(upper > 0 and upper <= 3, "the first week introduces patients one at a time, with at most three inside")
	var room := build(sim, "pharmacy")
	var nurse := assign(sim, room, "nurse")
	for frame in 800: sim.updStaff(nurse, .05)
	check(nurse.fat < 5.0 and nurse.state == "work", "idle post time alone does not send the nurse on frequent breaks")

func _check_hud() -> void:
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.start_level(0, false)
	var hud := game.hud
	var sim := game.sim
	hud.show_hire("nurse")
	check(hud.panel_vb.find_children("*", "TextureRect", true, false).filter(func(node): return node.has_meta("staff_portrait")).size() == 3, "all three nurse applications show actual portrait textures")
	var c: Dictionary = sim.S.cands.nurse[0]
	var hired: Dictionary = sim.hire("nurse", 0)
	check(StaffProfiles.portrait_variant(c) == StaffProfiles.portrait_variant(hired), "hiring preserves the applicant's portrait")
	hud.reset_msgs()
	sim.msg("⚠ Перегрузка: очередь 7", true, "room", 31)
	hud._msgs(.2)
	var shown := hud._active_notice()
	for count in [8, 9, 11, 8]:
		sim.msg("⚠ Перегрузка: очередь %d" % count, true, "room", 31)
		hud._msgs(.4)
	check(shown and shown == hud._active_notice(), "changing a queue count does not replace the visible alert")
	hud._msgs(10.0)
	check(hud._active_notice() == null, "duplicate alerts do not keep reopening after expiry")
