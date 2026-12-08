# godot --headless --path . -s res://harness/check_missions_and_staff.gd
extends SceneTree

const SaveStore = preload("res://scripts/save_store.gd")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(cond: bool, msg: String) -> void:
	if cond: return
	failures += 1
	printerr("FAIL: ", msg)

func _run() -> void:
	_test_gender_names_and_grammar()
	_test_staff_ranks_and_stats()
	_test_wings_on_all_12_levels()
	_test_progressive_missions_and_inbox()
	_test_coffee_patient_traits_and_tryst()
	await _test_inbox_and_wings_ui()
	await _test_priority1_improvements()
	print("MISSIONS_AND_STAFF_CHECK: ", "OK" if failures == 0 else "%d failures" % failures)
	quit(0 if failures == 0 else 1)

func _test_gender_names_and_grammar() -> void:
	var sim := Sim.new()
	sim.rng.seed = 2026
	sim.load_data()
	sim.newGame(0)
	var saw_female_doc := false
	var saw_male_nurse := false
	for slot in 6:
		sim.S.cands.doctor.clear()
		sim.S.cands.nurse.clear()
		sim.S.day = slot * sim.MONTH_DAYS
		for role in ["doctor", "nurse", "receptionist", "dispatcher", "handyman", "orderly"]:
			sim.S.cands[role] = []
			for s_i in 3:
				var c: Dictionary = sim.cand_new(role, s_i)
				sim.S.cands[role].append(c)
				var parts: PackedStringArray = str(c.name).split(" ")
				_check(parts.size() == 2, "two-part name for " + role)
				var expected_sex: String = StaffProfiles.variant_sex(role, StaffProfiles.portrait_variant(c))
				_check(str(c.sex) == expected_sex, "%s portrait %d matches sex %s" % [role, int(c.portrait), expected_sex])
				if expected_sex == "f":
					_check(parts[1].ends_with("а"), "female %s has feminine surname (%s)" % [role, str(c.name)])
					if role == "doctor": saw_female_doc = true
				else:
					_check(not parts[1].ends_with("а"), "male %s has masculine surname (%s)" % [role, str(c.name)])
					if role == "nurse":
						saw_male_nurse = true
						_check(StaffProfiles.staff_type_title(c, "nurse", sim) == "Медбрат", "male nurse is titled Медбрат")
						_check("медбрат" in StaffProfiles.rank_title(c, "nurse").to_lower(), "male nurse rank uses медбрат")
	_check(saw_female_doc, "doctor pool includes female doctors")
	_check(saw_male_nurse, "nurse pool includes male nurses (Медбрат)")

	# Hire & fire grammar check (no "(а)" parentheticals)
	sim.newGame(0)
	sim.S.money = 100000
	sim.S.rep = 100
	var nurse: Dictionary = sim.hire("nurse", 0) # slot 0 -> variant 0 (female)
	var doc_m: Dictionary = sim.hire("doctor", 0) # slot 0 -> variant 0 (male)
	while sim.S.cands.doctor.size() < 5:
		sim.S.cands.doctor.append(sim.cand_new("doctor", sim.S.cands.doctor.size()))
	var fem_slot := -1
	for ci in sim.S.cands.doctor.size():
		if StaffProfiles.is_female(sim.S.cands.doctor[ci]):
			fem_slot = ci; break
	_check(fem_slot >= 0, "found female doctor candidate in pool")
	if fem_slot < 0: return
	sim.S.rep = sim.hire_reputation("doctor", sim.S.cands.doctor[fem_slot])
	var doc_f: Dictionary = sim.hire("doctor", fem_slot)
	var all_msgs: String = "\n".join(sim.msgs.map(func(m): return str(m.text)))
	_check("принята на работу" in all_msgs and "принят на работу" in all_msgs and not ("принят(а)" in all_msgs), "hire uses gender-agreed verb without parenthetical")
	sim.fire(nurse.id)
	_check("уволена" in str(sim.msgs.back().text) and not ("уволен(а)" in str(sim.msgs.back().text)), "female staff fire message uses уволена")
	sim.fire(doc_f.id)
	_check("уволена" in str(sim.msgs.back().text), "female doctor fire message uses уволена")
	sim.fire(doc_m.id)
	_check("уволен" in str(sim.msgs.back().text) and not ("уволена" in str(sim.msgs.back().text)), "male staff fire message uses уволен")

	# Patient names & model gender parity
	for _p in 50:
		var pat: Dictionary = sim.spawnPatient()
		var sx: String = str(pat.get("sex", ""))
		_check(sx in ["m", "f"], "patient has explicit sex")
		var pparts: PackedStringArray = str(pat.name).split(" ")
		if sx == "f":
			_check(StaffProfiles.PAT_FIRST_F.has(pparts[0]) and pparts[1].ends_with("а"), "female patient has female name & surname: " + str(pat.name))
		else:
			_check(StaffProfiles.PAT_FIRST_M.has(pparts[0]) and not pparts[1].ends_with("а"), "male patient has male name & surname: " + str(pat.name))

func _test_staff_ranks_and_stats() -> void:
	var sim := Sim.new()
	sim.rng.seed = 99
	sim.load_data()
	sim.newGame(1)
	sim.S.money = 120000
	for role in ["doctor", "nurse", "receptionist", "handyman", "orderly"]:
		var st: Dictionary = sim.hire(role, 0)
		var vals: Array = StaffProfiles.stats_of(st)
		_check(vals.size() == 3, role + " has 3 role stats")
		for v in vals:
			_check(int(v) >= 18 and int(v) <= 100, role + " stat in valid range")
		var r0: String = StaffProfiles.rank_title(st)
		_check(r0 != "", role + " has rank title")
		var before0: int = int(vals[0])
		st.skill = mini(100, int(st.skill) + 15)
		StaffProfiles.sync_stats(st)
		var after0: int = int(StaffProfiles.stats_of(st)[0])
		_check(after0 >= before0, role + " stats grow with skill training")

func _test_wings_on_all_12_levels() -> void:
	var sim := Sim.new()
	sim.load_data()
	for lv in sim.D.levels.size():
		sim.newGame(lv)
		var lots_arr: Array = sim.S.get("lots", [])
		_check(lots_arr.size() >= 2, "level %d has at least 2 purchasable building wings" % (lv + 1))
		var l0: Dictionary = lots_arr[0]
		var tx: int = int(l0.x) + 1
		var ty: int = int(l0.y) + 1
		_check(sim.inLot(tx, ty) and not sim.walk0(tx, ty), "unowned wing blocks building/walking on level %d" % (lv + 1))
		sim.S.money = 200000
		_check(sim.buyLot(0), "can purchase wing 0 on level %d" % (lv + 1))
		_check(not sim.inLot(tx, ty) and sim.walk0(tx, ty), "purchased wing opens building space on level %d" % (lv + 1))

func _test_progressive_missions_and_inbox() -> void:
	var sim := Sim.new()
	sim.rng.seed = 314
	sim.load_data()
	for lv in sim.D.levels.size():
		sim.newGame(lv)
		LevelMissions.enable(sim)
		_check(LevelMissions.is_enabled(sim), "missions enabled on level %d" % (lv + 1))
		_check(not sim.roomLocked("reception") and not sim.roomLocked("gp") and not sim.roomLocked("pharmacy"), "starter rooms unlocked on level %d" % (lv + 1))
		var locked_any: bool = sim.L().rooms.any(func(rk): return LevelMissions.is_room_locked(sim, str(rk)))
		_check(locked_any, "advanced rooms start mission-locked on level %d" % (lv + 1))

	# Full 3-stage progression + Problem accept/decline + Save/Load roundtrip on Level 1
	sim.newGame(0)
	sim.S.money = 200000
	LevelMissions.enable(sim)
	_check(LevelMissions.is_room_locked(sim, "ward") and LevelMissions.is_room_locked(sim, "pump"), "ward and pump start locked on Level 1")
	var ap := AutoPlayer.new(sim)
	_check(ap.tryBuild("reception") and ap.tryBuild("gp") and ap.tryBuild("pharmacy"), "starter clinic rooms built")
	sim.S.cured = 2
	LevelMissions.tick(sim)
	_check(int(LevelMissions.state(sim).stage) == 1, "stage 1 completed")
	_check(not LevelMissions.is_room_locked(sim, "ward") and not LevelMissions.is_room_locked(sim, "lab"), "ward & lab unlocked after stage 1")
	_check(LevelMissions.is_room_locked(sim, "pump"), "pump still locked before stage 3")

	_check(ap.tryBuild("ward"), "newly unlocked ward can now be built")
	sim.S.cured = 6
	LevelMissions.tick(sim)
	_check(int(LevelMissions.state(sim).stage) == 2, "stage 2 completed")
	_check(not LevelMissions.is_room_locked(sim, "diag") and not LevelMissions.is_room_locked(sim, "psych"), "diag & psych unlocked after stage 2")

	# Spawn & test staff problem letter (Принять / Отказать)
	sim.S.day = 10
	LevelMissions.maybe_spawn_problem(sim)
	var inbox: Array = LevelMissions.state(sim).get("inbox", [])
	var prob_items: Array = inbox.filter(func(it): return str(it.get("kind", "")) == "problem")
	_check(not prob_items.is_empty(), "staff problem letter arrived in Inbox")
	if not prob_items.is_empty():
		var pid: int = int(prob_items[0].id)
		_check(LevelMissions.accept_letter(sim, pid), "problem letter accepted")
		var saved: String = sim.save_json()
		var decoded: Dictionary = SaveStore.decode(saved, sim.D)
		_check(not decoded.is_empty(), "SaveStore validates missions_v1 and staff stats")

	sim.S.cured = 12
	LevelMissions.tick(sim)
	_check(int(LevelMissions.state(sim).stage) == 3 and not LevelMissions.is_room_locked(sim, "pump") and not LevelMissions.is_room_locked(sim, "trauma"), "stage 3 unlocks remaining level departments")

func _test_coffee_patient_traits_and_tryst() -> void:
	var sim := Sim.new()
	sim.rng.seed = 777
	sim.load_data()
	sim.newGame(0)
	sim.S.money = 180000
	var ap := AutoPlayer.new(sim)
	_check(ap.tryBuild("staffroom") and ap.tryBuild("gp"), "staffroom and gp built for trait test")

	# 1. Coffee Boost genuinely speeds up doctor work & movement
	var doc: Dictionary = sim.hire("doctor", 0)
	doc.trait = "coffee_addict"
	var eff_before: float = sim.eff(doc)
	doc.state = "coffee"
	TycoonSystems.tick_staff_quirks(sim, 0.1)
	_check(not TraitBehaviors.has_coffee_boost(sim, doc), "coffee only takes effect after the drink finishes")
	doc.oa = {"act": "coffee", "d": 3, "t": 3.5, "T": 3.2}
	doc.fat = 30.0
	sim.updStaff(doc, 0.1)
	_check(TraitBehaviors.has_coffee_boost(sim, doc), "doctor received active coffee_boost after drinking coffee")
	var eff_after: float = sim.eff(doc)
	_check(eff_after > eff_before * 1.30, "coffee_addict work efficiency increased by >30%% after coffee (%.2f -> %.2f)" % [eff_before, eff_after])

	# 2. Patient Traits: deterministic assignment, generous tip, thirsty soda purchase
	var p_gen: Dictionary = sim.spawnPatient()
	p_gen.pat_trait = "generous"
	var money0: float = float(sim.S.money)
	var tip: int = TraitBehaviors.on_patient_cured_bonus(sim, p_gen)
	_check(tip == 120 and float(sim.S.money) == money0 + 120.0, "generous patient leaves +$120 tip on cure")

	var soda_placed := false
	for yy in range(2, int(sim.S.h) - 2):
		for xx in range(2, int(sim.S.w) - 2):
			if sim.placeItem("soda", xx, yy) != null:
				soda_placed = true; break
		if soda_placed: break
	_check(soda_placed, "placed soda machine in open corridor")
	var p_th: Dictionary = sim.spawnPatient()
	var soda_it: Dictionary = sim.S.items.back()
	p_th.x = float(soda_it.x); p_th.y = float(soda_it.y)
	p_th.pat_trait = "thirsty"
	p_th.pat = 60.0
	p_th._pt_t = 7.0
	var money1: float = float(sim.S.money)
	TraitBehaviors.tick_patient(sim, p_th, 0.2)
	_check(bool(p_th.get("drank_soda", false)) and float(p_th.pat) > 70.0 and float(sim.S.money) == money1 + 25.0, "thirsty patient buys soda and regains patience")

	var blogger: Dictionary = sim.spawnPatient()
	blogger.pat_trait = "blogger"
	blogger.state = "queue"
	sim.S.soc_t = 26.0
	TycoonSystems.tick_social_media(sim, 0.1)
	_check(not sim.S.get("social_feed", []).is_empty() and sim.S.social_feed[0].author == blogger.name,
		"the blogger actually posts the queue report")

	# 3. Amorous Handyman Corridor Flirt + Staffroom Tryst + Thrown Projectile at Intruder!
	var handy: Dictionary = sim.hire("handyman", 0)
	handy.trait = "amorous"
	var nurse: Dictionary = sim.hire("nurse", 0)
	nurse.sex = "f"
	if int(nurse.get("portrait", 0)) == 2: nurse.portrait = 0
	var intruder: Dictionary = sim.hire("orderly", 0)
	handy.x = float(sim.S.ent.x); handy.y = float(sim.S.h) - 3.0; handy.state = "idle"; handy.path = []
	nurse.x = float(sim.S.ent.x); nurse.y = float(sim.S.h) - 4.0; nurse.state = "idle"; nurse.path = []
	sim.S.t = 10.0
	sim.S._rom_scan_next = 0.0
	TraitBehaviors.tick_romance_and_tryst(sim, 0.2)
	_check(float(handy.get("flirt_until", 0.0)) > 10.0 and float(nurse.get("flirt_until", 0.0)) > 10.0, "amorous handyman corners nurse in corridor")

	# Now start staffroom tryst and walk an extra person into the staffroom
	var sr: Dictionary = sim.first_room("staffroom")
	_check(ap.tryBuild("ward"), "a post is available for the nurse to return to")
	var ward: Dictionary = sim.first_room("ward")
	nurse.room = ward.id
	ward.staff = nurse.id
	_check(TraitBehaviors._begin_staffroom_tryst(sim, sr, handy, nurse), "the pair has a route to the staffroom")
	var tr: Dictionary = sim.S.tryst_scene
	_check(tr.phase == "approach" and ward.staff == nurse.id, "the scene reserves the nurse's post while she is walking")
	for step in 500:
		sim.S.t += 0.05
		sim.updStaff(handy, 0.05)
		sim.updStaff(nurse, 0.05)
		TraitBehaviors.tick_romance_and_tryst(sim, 0.05)
		if tr.phase == "active": break
	_check(tr.phase == "active" and tr.until > sim.S.t + 10.0, "the scene clock starts after both workers walk there")
	intruder.x = float(sr.door.x); intruder.y = float(sr.door.y); intruder.state = "torest"
	sim.events.clear()
	TraitBehaviors.tick_romance_and_tryst(sim, 0.2)
	var threw: bool = sim.events.any(func(ev): return ev[0] == "throw_prop" and int(ev[1][5]) == int(intruder.id))
	_check(threw and int(sim.S.get("tryst_throws", 0)) >= 1, "entering occupied staffroom launches a projectile at the intruder")
	_check(not intruder.path.is_empty() and str(intruder.get("bubble_line", "")) != "", "intruder yelps and flees out into the corridor")
	sim.S.t = tr.until + 0.1
	TraitBehaviors.tick_romance_and_tryst(sim, 0.1)
	_check(nurse.state == "goto" and nurse.room == ward.id and ward.staff == nurse.id, "the nurse returns to the same post after the scene")

func _test_inbox_and_wings_ui() -> void:
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.start_level(0, true)
	var hud := game.hud
	var sim := game.sim
	_check(LevelMissions.is_enabled(sim), "campaign start_level(0, true) enables missions")
	hud.close_modal()
	hud._hud()
	_check(hud.inbox_button != null and hud.inbox_button.visible, "HUD shows Inbox button during campaign")
	hud.show_inbox()
	await process_frame
	_check(hud.modal_bg.visible and hud._inbox_modal_open and not hud._inbox_fullscreen and hud.modal_bg.color.a < .3, "Inbox opens over the hospital")
	hud.show_inbox(-1, "stages")
	await process_frame
	_check(hud.modal_bg.visible, "Full-screen All Stages roadmap tab renders cleanly")
	hud.close_modal()
	hud.show_wings()
	await process_frame
	_check(hud.panel.visible and hud.panel_kind == "wings", "Building wings expansion panel opens cleanly")
	game.queue_free()
	await process_frame

func _test_priority1_improvements() -> void:
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.start_level(0, false)
	var sim := game.sim
	var hud := game.hud
	var view := game.view
	view.audit_all = true
	sim.S.money = 180000
	var ap := AutoPlayer.new(sim)
	for rt in ["reception", "gp", "pump", "staffroom"]:
		ap.tryBuild(rt)

	# 1.1 Male nurse (Медбрат) + Female doctor 3D models & ranks
	var male_nurse := {"id": 880, "type": "nurse", "portrait": 2, "sex": "m", "skill": 50, "state": "idle", "x": 18.0, "y": 18.0, "name": "Илья Бинтов"}
	_check(StaffProfiles.staff_type_title(male_nurse) == "Медбрат", "nurse-2 is titled Медбрат")
	_check(StaffProfiles.rank_title(male_nurse) == "Постовой медбрат", "nurse-2 gets masculine rank title")
	var mn_puppet := view._make_puppet(male_nurse, true)
	_check(mn_puppet.carried_tray != null, "male nurse carries kidney tray prop in 3D")
	# phase 2.2: procedural props bake into one mesh per pivot, same bounds as the separate parts
	var baked: Array = mn_puppet.carried_tray.find_children("*", "MeshInstance3D", true, false)
	CharPuppet.PropBake.enabled = false
	var raw_puppet := view._make_puppet(male_nurse, true)
	CharPuppet.PropBake.enabled = true
	var raw: Array = raw_puppet.carried_tray.find_children("*", "MeshInstance3D", true, false)
	var raw_box := AABB()
	for i in raw.size():
		var b: AABB = raw[i].transform * raw[i].get_aabb()
		raw_box = b if i == 0 else raw_box.merge(b)
	var baked_box: AABB = baked[0].transform * baked[0].get_aabb() if baked.size() == 1 else AABB()
	_check(raw.size() == 11 and baked.size() == 1 and baked[0].mesh.get_surface_count() == 1
		and (baked_box.position - raw_box.position).length() < .001 and (baked_box.size - raw_box.size).length() < .001,
		"kidney tray: 11 parts bake into one mesh with the same bounds (%d -> %d)" % [raw.size(), baked.size()])
	raw_puppet.free()
	mn_puppet.free()

	var male_recep := {"id": 881, "type": "receptionist", "portrait": 4, "sex": "m", "skill": 92, "state": "idle", "x": 18.0, "y": 18.0, "name": "Валерий Талонов"}
	_check(StaffProfiles.rank_title(male_recep) == "Заведующий приёмной", "male top-tier receptionist gets Заведующий приёмной")

	var fem_doc := {"id": 882, "type": "doctor", "portrait": 4, "sex": "f", "skill": 70, "state": "idle", "x": 18.0, "y": 18.0, "name": "Ольга Скальпелева"}
	_check(StaffProfiles.is_female(fem_doc), "doctor-4 is recognized as female")
	for roll_i in 30:
		var cand_f := {"id": 900 + roll_i, "type": "doctor", "portrait": 4, "sex": "f", "skill": 60, "salary": 300}
		TycoonSystems.decorate_candidate(sim, "doctor", roll_i, cand_f)
		_check(str(cand_f.get("trait", "")) != "amorous", "female doctor never rolls male-only amorous trait")

	# 1.2 Patient 3D Portrait Box (Before & After cure)
	var pat_card: Dictionary = sim.spawnPatient()
	pat_card.dis = "balloonhead"
	pat_card.healed = false
	hud.show_sel({"k": "pat", "id": pat_card.id})
	await process_frame
	var pboxes_before: Array = hud.panel_vb.find_children("*", "PanelContainer", true, false).filter(func(n): return n.has_meta("patient_portrait"))
	_check(pboxes_before.size() == 1 and bool(pboxes_before[0].get_meta("patient_healed")) == false and str(pboxes_before[0].get_meta("patient_dis")) == "balloonhead",
		"patient card shows sick 3D portrait before cure")
	pat_card.healed = true
	hud.show_sel({"k": "pat", "id": pat_card.id})
	await process_frame
	var pboxes_after: Array = hud.panel_vb.find_children("*", "PanelContainer", true, false).filter(func(n): return n.has_meta("patient_portrait"))
	_check(pboxes_after.size() == 1 and bool(pboxes_after[0].get_meta("patient_healed")) == true and str(pboxes_after[0].get_meta("patient_dis")) == "",
		"patient card updates to cured 3D portrait after cure")

	# 1.3 Elder walking cane, cured moonboots cane, and fatigued staff gait
	var moon_pat: Dictionary = sim.spawnPatient()
	moon_pat.dis = "moonboots"
	moon_pat.healed = true
	moon_pat.state = "leave"
	moon_pat.x = float(sim.S.ent.x)
	moon_pat.y = float(sim.S.ent.y) - 2.0
	view.sync(1.0 / 60.0)
	var moon_pup: CharPuppet = view.puppets.get(moon_pat.id)
	_check(moon_pup != null and moon_pup.stoop >= 0.14 and moon_pup.elder_cane != null and moon_pup.elder_cane.visible,
		"cured moonboots elder walks with wooden walking cane")

	var fresh_doc: Dictionary = sim.hire("doctor", 0)
	sim.S.cands.doctor.append(sim.cand_new("doctor", 0))
	var tired_doc: Dictionary = sim.hire("doctor", 0)
	fresh_doc.x = float(sim.S.ent.x) - 1.0; fresh_doc.y = float(sim.S.h) - 2.0; fresh_doc.yaw = PI / 2.0
	tired_doc.x = float(sim.S.ent.x) - 1.0; tired_doc.y = float(sim.S.h) - 3.0; tired_doc.yaw = PI / 2.0
	fresh_doc.fat = 10.0; fresh_doc.state = "goto"; fresh_doc.v = 1.1; fresh_doc.path = [{"x": int(fresh_doc.x) + 3, "y": int(fresh_doc.y)}]
	tired_doc.fat = 95.0; tired_doc.state = "goto"; tired_doc.v = 1.1; tired_doc.path = [{"x": int(tired_doc.x) + 3, "y": int(tired_doc.y)}]
	view.sync(1.0 / 60.0)
	fresh_doc.x += 0.08; tired_doc.x += 0.08
	view.sync(1.0 / 60.0)
	var fp: CharPuppet = view.puppets.get(fresh_doc.id)
	var tp: CharPuppet = view.puppets.get(tired_doc.id)
	_check(fp != null and tp != null and tp.cur_speed < fp.cur_speed, "exhausted staff has slower fatigued walk cadence")

	# 1.4 Live 3D trait micro-scenes (chilly + radiator, neat equipment polish, rowdy + orderly, prima_donna)
	var rad_placed := false
	var rad_pos := Vector2i(int(sim.S.ent.x), int(sim.S.h) - 3)
	for dy in range(-5, 0):
		for dx in range(-4, 5):
			var rx: int = int(sim.S.ent.x) + dx
			var ry: int = int(sim.S.h) + dy
			if sim.placeItem("radiator", rx, ry) != null:
				rad_pos = Vector2i(rx, ry)
				rad_placed = true
				break
		if rad_placed: break
	_check(rad_placed, "placed corridor radiator for chilly trait test")
	var p_chilly: Dictionary = sim.spawnPatient()
	p_chilly.pat_trait = "chilly"
	p_chilly.state = "queue"
	p_chilly.x = float(rad_pos.x)
	p_chilly.y = float(rad_pos.y)
	p_chilly.pat = 55.0
	p_chilly._pt_t = 7.0
	TraitBehaviors.tick_patient(sim, p_chilly, 0.2)
	_check(float(p_chilly.get("_warm_hands_until", 0.0)) > float(sim.S.t) and float(p_chilly.pat) >= 63.0,
		"chilly patient warms hands near radiator and regains patience")

	var pump_rm: Dictionary = sim.first_room("pump")
	pump_rm.cond = 85.0
	pump_rm.busy = null
	fresh_doc.trait = "neat"
	fresh_doc.room = pump_rm.id
	fresh_doc.state = "work"
	fresh_doc.path = []
	fresh_doc.vs = null
	fresh_doc._neat_t = 18.5
	TraitBehaviors.tick_staff_individual(sim, fresh_doc, 0.2)
	_check(float(pump_rm.cond) >= 88.0 and float(fresh_doc.get("_polish_until", 0.0)) > float(sim.S.t),
		"neat staff polishes idle machine and restores +3% condition")

	var gp_rm: Dictionary = sim.first_room("gp")
	var q1: Dictionary = sim.spawnPatient(); q1.state = "queue"; q1.room = gp_rm.id
	var q2: Dictionary = sim.spawnPatient(); q2.state = "queue"; q2.room = gp_rm.id; q2.pat = 60.0
	var q_rowdy: Dictionary = sim.spawnPatient(); q_rowdy.state = "queue"; q_rowdy.room = gp_rm.id; q_rowdy.pat_trait = "rowdy"; q_rowdy.pat = 45.0
	gp_rm.queue = [q1.id, q2.id, q_rowdy.id]
	var ord_guard: Dictionary = sim.hire("orderly", 0)
	ord_guard.x = float(q_rowdy.x) + 1.0
	ord_guard.y = float(q_rowdy.y)
	ord_guard.path = []
	for step_h in 6:
		sim.S.t += 1.0
		q_rowdy._pt_t = 7.0
		TraitBehaviors.tick_patient(sim, q_rowdy, 0.2)
		if int(sim.S.get("orderly_calmed", 0)) >= 1:
			break
	_check(int(sim.S.get("orderly_calmed", 0)) >= 1 and str(ord_guard.get("bubble_line", "")).contains("Спокойно"),
		"orderly calms rowdy patient in queue and reassures neighbors")

	tired_doc.trait = "prima_donna"
	tired_doc.raise_wanted = true
	tired_doc.state = "idle"
	tired_doc.path = []
	tired_doc.room = null
	tired_doc._prima_t = 22.5
	TraitBehaviors.tick_staff_individual(sim, tired_doc, 0.2)
	_check(float(tired_doc.get("_prima_until", 0.0)) > float(sim.S.t) and str(tired_doc.get("bubble_line", "")).contains("оклад"),
		"prima donna with raise_wanted performs salary demand scene")

	game.queue_free()
	await process_frame
