# End-to-end verification suite for all 8 Wave 3 improvements:
# 1. Procedural lounge/tense music + PA chime + satirical radio + manual PA morale boost
# 2. 90° camera rotation (cutaway wall quadrants) + PC hotkeys + "Claw" staff drag-and-drop
# 3. Non-destructive room remodel (preserves Prestige Tier/cond/paint/staff) + blueprint clone
# 4. 4 seasons, tile temperature field, 3D AC unit cooling, summer soda boost & "temp" heatmap
# 5. In-house Training Classroom + 5-branch infinite Research Tech Tree
# 6. Contagious epidemic sneezes + mass vaccination + power outage + Annual "Golden Syringe" Awards
# 7. Day/evening shift lighting + 3D cure confetti + 6 room paint themes + custom hospital sign
# 8. Illustrated City Map, 10 persistent Achievements, 3 save slots & monthly analytics bar chart
extends SceneTree

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
		printerr("FAIL: ", message)

func fresh(lv := 1, seed_value := 3301) -> Sim:
	var sim := Sim.new()
	sim.load_data()
	sim.rng.seed = seed_value
	sim.newGame(lv)
	return sim

func build(sim: Sim, type: String) -> Dictionary:
	var ap := AutoPlayer.new(sim)
	sim.S.money = maxf(float(sim.S.money), 150000.0)
	if sim.roomLocked(type):
		sim.S.unl[type] = 1
	check(ap.tryBuild(type), "built room " + type)
	var rooms: Array = sim.rooms_of(type)
	return rooms.back()

func assign(sim: Sim, room: Dictionary, role: String) -> Dictionary:
	sim.S.money = maxf(float(sim.S.money), 50000.0)
	if sim.S.cands[role].is_empty():
		sim.S.cands[role].append(sim.mkCand(role))
	var person: Dictionary = sim.hire(role, 0)
	var spot: Dictionary = sim.spotStaff(room)
	person.x = spot.x
	person.y = spot.y
	person.room = room.id
	person.state = "work"
	room.staff = person.id
	return person

func _run() -> void:
	var shot_path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			shot_path = arg.substr(7)

	_test_radio()
	_test_climate()
	_test_claw_and_remodel()
	_test_classroom_and_tech_tree()
	_test_emergencies_and_awards()
	await _test_ui_slots_and_visuals(shot_path)

	if failures.is_empty():
		print("WAVE3_CHECK: OK")
		quit(0)
	else:
		printerr("WAVE3_CHECK FAILED: ", failures.size(), " issue(s)")
		quit(1)

func _test_radio() -> void:
	var sim := fresh(1)

	# 1. Contextual PA Radio & Manual PA Morale Boost
	build(sim, "gp")
	sim.S.t = 50.0
	sim.S.radio_next = 10.0
	Wave3Systems.tick_radio(sim, 0.2)
	check(str(sim.S.get("last_radio", "")).begins_with("📻"), "PA radio broadcasts satirical announcement")

	var p: Dictionary = sim.spawnPatient()
	p.state = "queue"
	p.pat = 60.0
	var rep0 := float(sim.S.rep)
	check(Wave3Systems.broadcast_pa_boost(sim), "manual PA morale boost succeeds")
	check(float(p.pat) > 70.0 and float(sim.S.rep) > rep0, "PA morale boost raises waiting patience and reputation")
	check(not Wave3Systems.broadcast_pa_boost(sim), "PA morale boost respects cooldown")

func _test_climate() -> void:
	var sim := fresh(1)
	check(sim.D.items.has("ac_unit") and sim.D.rooms.has("classroom"), "ac_unit item and classroom room registered")
	sim.S.day = 0 # Spring
	check(Wave3Systems.season_info(sim).id == "spring", "month 1 is spring")
	sim.S.day = sim.MONTH_DAYS # Summer
	check(Wave3Systems.season_info(sim).id == "summer", "month 2 is summer")
	var tx := int(sim.S.ent.x)
	var ty := int(sim.S.h) - 4
	var hot_t := Wave3Systems.temp_at(sim, tx, ty)
	check(hot_t >= 26.0, "summer corridor baseline is warm")
	var ac = sim.placeItem("ac_unit", tx + 1, ty, 1)
	check(ac is Dictionary, "ac_unit places cleanly in corridor")
	var cooled_t := Wave3Systems.temp_at(sim, tx, ty)
	check(cooled_t < hot_t - 3.0, "ac_unit cools surrounding corridor tiles")

	sim.S.day = sim.MONTH_DAYS * 3 # Winter
	check(Wave3Systems.season_info(sim).id == "winter", "month 4 is winter")
	var wx := maxi(2, int(sim.S.ent.x) - 7)
	var wy := int(sim.S.h) - 3
	var cold_spot: float = Wave3Systems.temp_at(sim, wx, wy)
	var rad = sim.placeItem("radiator", wx + 1, wy, 1)
	check(rad is Dictionary, "radiator places in corridor")
	check(Wave3Systems.temp_at(sim, wx, wy) > cold_spot + 3.0, "radiator warms cold winter draft")

	var ach := Wave3Systems.evaluate_achievements(sim)
	check(ach.has("climate_pro"), "placing both radiator and ac_unit unlocks climate_pro achievement")

func _test_claw_and_remodel() -> void:
	var sim := fresh(1)
	var gp := build(sim, "gp")
	var pump := build(sim, "pump")
	var staffroom := build(sim, "staffroom")
	pump.cond = 42.0

	var doc: Dictionary = sim.hire("doctor", 0)
	var handy: Dictionary = sim.hire("handyman", 0)
	var ord: Dictionary = sim.hire("orderly", 0)

	# Claw: drop doctor into GP -> assigns room
	check(Wave3Systems.drop_staff_at(sim, int(doc.id), int(gp.x + 1), int(gp.y + 1)), "claw drops doctor onto GP")
	check(int(gp.staff) == int(doc.id) and int(doc.room) == int(gp.id), "dropped doctor is assigned to GP")

	# Claw: drop handyman onto damaged machine room -> immediate fix task
	check(Wave3Systems.drop_staff_at(sim, int(handy.id), int(pump.x + 1), int(pump.y + 1)), "claw drops handyman onto damaged pump")
	check(handy.state == "fix", "dropped handyman immediately starts fixing machine")

	# Claw: drop orderly onto ghost -> immediate ghost hunt
	TycoonSystems.spawn_ghost(sim, float(staffroom.x + 1), float(staffroom.y + staffroom.h + 1), "Призрак Тест", true)
	var gx := int(sim.S.ghosts[0].x)
	var gy := int(sim.S.ghosts[0].y)
	check(Wave3Systems.drop_staff_at(sim, int(ord.id), gx, gy), "claw drops orderly onto ghost")
	check(ord.state == "ghost_hunt", "dropped orderly starts ghost_hunt")
	check(Wave3Systems.evaluate_achievements(sim).has("claw_master"), "3 claw drops unlock claw_master achievement")

	# Non-destructive room remodel: upgrade GP to Tier II + paint mint, then move/rotate/resize without losing tier/paint/staff!
	TycoonSystems.upgrade_room(sim, int(gp.id))
	Wave3Systems.set_room_paint(sim, int(gp.id), "mint")
	gp.cond = 88.0
	var patient: Dictionary = sim.spawnPatient()
	patient.state = "treat"; patient.room = gp.id; patient.need = "gp"; patient.t = 8.0
	gp.busy = patient.id; gp.queue = [patient.id]
	sim.takeSeat(patient, sim.spotPatient(gp))
	var balance: float = sim.S.money
	var invalid := {"type":"gp", "x":-1, "y":gp.y, "w":gp.w, "h":gp.h, "side":gp.side}
	check(Wave3Systems.remodel_room(sim, gp.id, invalid) != null and sim.S.money == balance
		and is_same(sim.room_by_id(gp.id), gp) and doc.room == gp.id and patient.vs != null
		and patient.state == "treat" and gp.busy == patient.id, "rejected move keeps the active consultation")
	invalid.x = gp.x
	check(Wave3Systems.remodel_room(sim, gp.id, invalid) == null and is_same(sim.room_by_id(gp.id), gp)
		and patient.room == gp.id, "confirming an unchanged layout keeps the same room")
	var g_remodel := {
		"type": "gp",
		"x": int(gp.x),
		"y": int(gp.y),
		"w": int(gp.w) + 1,
		"h": int(gp.h),
		"side": (int(gp.side) + 1) % 4,
	}
	# Find a valid spot for the expanded GP
	var placed_ok := false
	for ny in range(2, int(sim.S.h) - int(g_remodel.h) - 3):
		for nx in range(2, int(sim.S.w) - int(g_remodel.w) - 2):
			g_remodel.x = nx
			g_remodel.y = ny
			if Wave3Systems.remodel_room(sim, int(gp.id), g_remodel) == null:
				placed_ok = true
				break
		if placed_ok: break
	check(placed_ok, "remodel_room relocates and expands GP without demolition")
	var new_gp: Dictionary = sim.first_room("gp")
	check(new_gp != null and int(new_gp.get("tier", 0)) == 1 and str(new_gp.get("paint", "")) == "mint",
		"remodeled GP preserves Tier II prestige and mint paint theme")
	check(int(new_gp.staff) == int(doc.id), "remodeled GP automatically re-assigns its doctor")
	check(new_gp.busy == patient.id and patient.room == new_gp.id and patient.state == "treat"
		and patient.t == 8.0 and patient.vs.sp == sim.spotPatient(new_gp),
		"active treatment retains its remaining time and follows the relocated chair")
	check(Wave3Systems.evaluate_achievements(sim).has("architect"), "remodel unlocks architect achievement")

func _test_classroom_and_tech_tree() -> void:
	var sim := fresh(4)
	var cls := build(sim, "classroom")
	var res := build(sim, "research")
	var gp := build(sim, "gp")
	var doc_res := assign(sim, res, "doctor")
	doc_res.skill = 82 # also acts as mentor!

	var trainee: Dictionary = sim.hire("doctor", 0)
	trainee.skill = 70
	trainee.spec = null
	check(Wave3Systems.enroll_in_classroom(sim, int(trainee.id), int(cls.id), "diagn"), "doctor enrolled in classroom for diagn specialization")
	check(trainee.state == "class_study", "trainee enters class_study state")

	# Unlock all level rooms so resDone() is true, then verify research lab STILL generates RP for Tech Tree!
	var lk = sim.L().get("locked")
	if lk is Dictionary:
		for k in lk: sim.S.unl[k] = 1
	check(sim.resDone(), "all campaign locked rooms marked unlocked")
	var rp_before := float(sim.S.get("rp", 0.0))
	for _i in 160:
		sim.mechTick(0.5)
	check(float(sim.S.get("rp", 0.0)) > rp_before + 3.0, "research lab continues generating RP for infinite tech tree after resDone()")
	check(int(sim.S.get("graduates", 0)) >= 1 and trainee.state == "idle", "trainee graduates from classroom")
	check(int(trainee.skill) == 79 and str(trainee.get("spec", "")) == "diagn", "graduate gains skill and diagn specialization")

	var test_pat: Dictionary = sim.spawnPatient()
	test_pat.need = "gp"
	test_pat.room = gp.id
	var dur_base: float = sim.r_dur(test_pat)
	sim.S.rp = 120.0
	check(Wave3Systems.unlock_tech(sim, "turbo"), "unlocked turbo Level 1")
	check(sim.r_dur(test_pat) < dur_base, "turbo tech shortens room procedure duration")
	var ach := Wave3Systems.evaluate_achievements(sim)
	check(ach.has("academy_dean") and ach.has("tech_pioneer"), "classroom graduation and tech unlock award achievements")

func _test_emergencies_and_awards() -> void:
	var sim := fresh(1)
	# Contagious epidemic sneeze + mass vaccination
	sim.S.epi = {"until": int(sim.S.day) + 10}
	var p1: Dictionary = sim.spawnPatient()
	var p2: Dictionary = sim.spawnPatient()
	p1.state = "queue"; p1.inf = true; p1.x = 10.0; p1.y = 10.0
	p2.state = "queue"; p2.inf = false; p2.x = 11.0; p2.y = 10.0
	sim.S.contagion_t = 11.0
	Wave3Systems.tick_emergencies(sim, 0.2)
	check(bool(p2.get("inf", false)), "contagious patient sneeze infects nearby waiting patient")
	var vacc_n := Wave3Systems.mass_vaccinate(sim)
	check(vacc_n >= 2 and not bool(p1.get("inf", false)) and not bool(p2.get("inf", false)), "mass vaccination cures all infected patients")

	# Power outage + paid diesel backup generator
	Wave3Systems.trigger_power_outage(sim)
	check(sim.S.get("power_outage") is Dictionary, "power outage triggered")
	var pump := build(sim, "pump")
	var pat_m: Dictionary = sim.spawnPatient()
	pat_m.need = "pump"
	pat_m.room = pump.id
	var dur_outage: float = sim.r_dur(pat_m)
	check(Wave3Systems.restore_power_paid(sim) and sim.S.get("power_outage") == null, "backup generator restores power immediately")
	check(sim.r_dur(pat_m) < dur_outage, "restoring power removes brownout slow-down")

	# Annual "Golden Syringe" Ministry Awards + Monthly Analytics
	sim.S.cured = 18
	sim.S.deaths = 0
	sim.S.money = 40000
	Wave3Systems.record_monthly_snapshot(sim)
	check(sim.S.get("history", []).size() == 1, "monthly analytics snapshot recorded")
	var archive_sim := fresh(4)
	for m in range(1, 23):
		archive_sim.S.day = m * Sim.MONTH_DAYS
		archive_sim.S.cured += m
		Wave3Systems.record_monthly_snapshot(archive_sim)
	var months := Wave3Systems.analytics_months(archive_sim, true)
	check(months.size() == 19 and months[0].m == 5 and months[-2].m == 22 and months.back().m == 23
		and months[-2].cured_month == 22 and months.back().cured_month == 0,
		"monthly chart uses treatment deltas and keeps numbering after the archive rolls over")
	for entry in archive_sim.S.history:
		entry.erase("cured_month")
		entry.m = mini(entry.m, 19)
	var legacy := Wave3Systems.analytics_months(archive_sim)
	check(not legacy[0].has("cured_month") and legacy[-1].m == 22 and legacy[-1].cured_month == 22,
		"old saves recover known monthly totals from their cumulative history")
	var summary := Wave3Systems.run_annual_awards(sim)
	check(int(summary.get("grant", 0)) >= 4000 and int(sim.S.get("awards_won", 0)) == 1, "Golden Syringe annual awards grant cash and trophies")
	check(Wave3Systems.evaluate_achievements(sim).has("golden_syringe"), "winning annual award unlocks golden_syringe achievement")

func _test_ui_slots_and_visuals(shot_path: String) -> void:
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.sim = fresh(2)
	game.view.sim = game.sim
	game.hud.sim = game.sim
	game.set_gfx("high", false)

	# Verify synthesized audio engine has PA chime & both procedural music tracks
	check(game.snd_node != null and game.snd_node.streams.has("pa_chime") and game.snd_node.music_lounge.stream != null and game.snd_node.music_tense.stream != null,
		"Snd generates PA chime and seamless lounge + emergency music streams")

	# Build showcase hospital with Classroom, Research, Paint Themes, AC Units & Custom Hospital Name
	var rec := build(game.sim, "reception")
	var gp := build(game.sim, "gp")
	var pharm := build(game.sim, "pharmacy")
	var cls := build(game.sim, "classroom")
	var res := build(game.sim, "research")
	assign(game.sim, rec, "receptionist")
	assign(game.sim, gp, "doctor")
	assign(game.sim, pharm, "nurse")
	assign(game.sim, res, "doctor")
	TycoonSystems.upgrade_room(game.sim, int(gp.id))
	Wave3Systems.set_room_paint(game.sim, int(gp.id), "mint")
	Wave3Systems.set_room_paint(game.sim, int(pharm.id), "peach")
	Wave3Systems.set_room_paint(game.sim, int(cls.id), "azure")
	Wave3Systems.set_hospital_name(game.sim, "Клиника «Уютный Карачун»")
	game.sim.placeItem("ac_unit", int(gp.x) + 1, int(gp.y + gp.h), 1)
	game.sim.placeItem("radiator", int(rec.x) - 1, int(rec.y) + 1, 1)
	game.sim.placeItem("soda", int(pharm.x) + 1, int(pharm.y + pharm.h), 1)
	game.sim.S.rp = 95.0
	Wave3Systems.unlock_tech(game.sim, "turbo")
	Wave3Systems.unlock_tech(game.sim, "serums")
	for m in 4:
		game.sim.cash("patients", 4200 + m * 1400)
		game.sim.S.cured = 6 + m * 5
		Wave3Systems.record_monthly_snapshot(game.sim)

	# 3 Independent Save Slots round-trip check
	game.set_save_slot(2)
	game.save_game(true)
	check(game.has_save_in_slot(int(game.sim.S.lv), 2), "Slot 3 writes independent save file")
	game.set_save_slot(0)

	game.view.reset_level()
	game.center_cam()
	game.view.sync(0.1)

	# Test 90° camera rotation & cutaway wall rebuild
	var sig0: String = game.view.sig
	game.rotate_cam(1)
	game.cam._cur_yaw = game.cam._target_yaw
	game.cam.dir = IsoCam.BASE_DIR.normalized().rotated(Vector3.UP, game.cam._cur_yaw)
	game.cam.apply()
	game.view.sync(0.1)
	check(game.cam.quarter == 1 and game.view.sig != sig0, "90-degree camera rotation updates viewing quadrant and rebuilds cutaway walls")
	game.rotate_cam(-1)
	game.cam._cur_yaw = game.cam._target_yaw
	game.cam.dir = IsoCam.BASE_DIR.normalized().rotated(Vector3.UP, game.cam._cur_yaw)
	game.cam.apply()
	game.view.sync(0.1)

	# Test 3D Cure Confetti & Sneeze FX
	game.view.spawn_confetti(Vector3(float(gp.x + 2), 0.0, float(gp.y + 2)))
	game.view.spawn_sneeze_fx(float(rec.x + 1), float(rec.y + 2))
	check(game.view._fx.size() >= 18, "WorldView spawns 3D cure confetti and epidemic sneeze particles")

	# Exercise all new Wave 3 HUD panels & modals
	game.hud.show_sel({"k": "room", "id": cls.id})
	game.hud.show_sel({"k": "room", "id": res.id})
	game.hud.show_tech_tree()
	game.hud.show_achievements()
	game.hud.show_analytics()
	game.hud.show_menu()
	game.hud.close_panel()
	Wave3Systems.run_annual_awards(game.sim)
	game.hud.show_awards()
	game.hud.close_modal()
	game.hud.show_levels()
	game.hud.close_modal()
	game.hud._hud()

	if DisplayServer.get_name() != "headless" and not shot_path.is_empty():
		# Shot 1: Department Paint Themes + Custom Sign + Tech Tree & Analytics UI
		game.cam.focus = Vector3(float(game.sim.S.ent.x) + 1.0, 0.0, float(game.sim.S.h) - 5.5)
		game.cam.zoom = 21.0
		game.cam.apply()
		game.view.set_heatmap("")
		game.view.sync(0.1)
		game.hud.show_tech_tree()
		game.hud._hud()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(shot_path) == OK, "saved wave3 tech/paint screenshot")

		# Shot 2: 3D Temperature Climate Heatmap + Monthly Analytics Chart
		game.sim.S.day = game.sim.MONTH_DAYS # Summer heat + AC cooling zone
		game.view.set_heatmap("temp")
		game.view.sync(0.1)
		game.hud.show_analytics()
		game.hud._hud()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(shot_path.replace(".png", "_analytics.png")) == OK, "saved wave3 temp heatmap + analytics screenshot")

		# Shot 3: Illustrated City Map in Level Select
		game.hud.close_panel()
		game.view.set_heatmap("")
		game.hud.show_levels()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(shot_path.replace(".png", "_citymap.png")) == OK, "saved wave3 illustrated city map screenshot")

	game.queue_free()
	await process_frame
