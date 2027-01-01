# Verify all 7 new tycoon gameplay pillars end-to-end:
# 1. Staff Traits, Romances & Prima Donna raise demands
# 2. Hospital Price Policy (-20% .. +50%) & Shady Pharma/VIP Contracts
# 3. "Karachun-Gram" Social Media Feed & PR Department actions
# 4. Masked Diagnoses & Botched Forced-Cure Mutations
# 5. Room Prestige Upgrades (Tiers I-III) & Emergency Machine Repair
# 6. Queue Brawls (Orderly intervention) & 3D Floor Heatmap Overlays
# 7. 3-Star Level Progression (including post-win endless 2* and 3*) & SaveStore round-trip
extends "res://harness/check_expansion.gd"

func _run() -> void:
	var shot_path := ""
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--shot="): shot_path = arg.substr(7)

	_test_traits_and_romances()
	_test_pricing_and_shady_deals()
	_test_social_and_pr()
	_test_masked_and_mutations()
	_test_prestige_and_repair()
	_test_queue_brawls()
	_test_new_diseases()
	_test_ghosts_and_rivals()
	_test_difficulty_and_sandbox()
	_test_three_stars_and_save()
	await _test_priority2_machines_and_ruins()
	await _test_priority3_features()
	await _test_priority4_features()
	await _test_ui_and_heatmap(shot_path)

	print("TYCOON_SYSTEMS_CHECK: ", "OK" if failures == 0 else "%d failures" % failures)
	quit(0 if failures == 0 else 1)

func _test_traits_and_romances() -> void:
	var sim := fresh(2)
	for role in sim.S.cands:
		var group: Array = sim.S.cands[role]
		check(group.size() == 3, "three candidates generated for " + role)
		check(TycoonSystems.GOOD_TRAITS.has(group[0].get("trait")), "slot 0 candidate has positive trait")
		var quirks: Array = TycoonSystems.MALE_QUIRK_TRAITS if StaffProfiles.role_sex(role) == "m" else TycoonSystems.QUIRK_TRAITS
		check(quirks.has(group[1].get("trait")), "slot 1 candidate has a quirk from the role's pool")
		for c in group:
			check(TycoonSystems.TRAITS.has(c.get("trait", "")), "valid trait id on candidate")

	var doc: Dictionary = sim.hire("doctor", 0)
	check(doc.get("trait") is String and TycoonSystems.TRAITS.has(doc.trait), "hired doctor keeps trait")

	# Prima donna raise demand & grant
	doc.trait = "prima_donna"
	doc.skill = 82
	sim.S.day = 15
	TycoonSystems.on_day(sim)
	check(doc.get("raise_wanted") == true, "prima donna doctor at skill 82 requests a raise on day 15")
	var sal_before: int = doc.salary
	check(TycoonSystems.grant_raise(sim, doc.id) and doc.salary == sal_before + 120 and not doc.get("raise_wanted"),
		"granting prima donna raise adds $120/mo and clears penalty")
	check(float(doc.get("inspired_until", 0.0)) > float(sim.S.t), "prima donna becomes inspired after raise")

	# Staffroom romance
	var sr := build(sim, "staffroom")
	var n1: Dictionary = sim.hire("nurse", 0)
	n1.trait = "gossip"
	doc.sex = "m"; n1.sex = "f"
	doc.state = "rest"; doc.x = float(sr.x + 1); doc.y = float(sr.y + 1); doc.fat = 60.0
	n1.state = "rest"; n1.x = float(sr.x + 1); n1.y = float(sr.y + 1); n1.fat = 60.0
	var saw_romance := false
	for step_i in 12:
		sim.S.t = 30.0 + step_i * 40.0
		sim.S.break_scene = null
		sim.S.break_next = 0.0
		Sim.Expansion.staff_break(sim)
		TycoonSystems.tick_staff_quirks(sim, 0.1)
		if int(sim.S.get("romances", 0)) > 0:
			saw_romance = true
			break
	check(saw_romance and n1.fat < 60.0, "staffroom banter sparks office romance and relieves extra fatigue")

func _test_pricing_and_shady_deals() -> void:
	var sim := fresh(2)
	var gp := build(sim, "gp")
	var pharm := build(sim, "pharmacy")
	var doc := assign(sim, gp, "doctor")
	var nurse := assign(sim, pharm, "nurse")

	TycoonSystems.set_price_policy(sim, 1.50)
	check(is_equal_approx(TycoonSystems.price_mul(sim), 1.50), "price policy set to +50%")

	var p: Dictionary = sim.spawnPatient()
	p.dis = "receiptfall"; p.need = "gp"; p.state = "treat"; gp.busy = p.id
	var m0: float = sim.S.money
	sim.finish(p, gp, doc)
	check(sim.S.money == m0 + roundi(Sim.CONSULTATION_FEE * 1.50), "GP consultation fee scales with +50% price policy")

	# Accept shady pharma deal
	var m1: float = sim.S.money
	check(TycoonSystems.accept_shady_deal(sim, "pharma_syrup"), "shady pharma deal accepted")
	check(sim.S.money == m1 + 1200 and sim.S.get("shady_active") != null, "shady deal pays $1200 advance immediately")
	for i in 12:
		if sim.S.get("shady_active") == null: break
		var tp: Dictionary = sim.spawnPatient()
		tp.dis = "receiptfall"; tp.known = true; tp.cert = 1.0; tp.need = "pharmacy"; tp.state = "treat"
		pharm.busy = tp.id
		sim.rng.seed = 100 + i
		sim.finish(tp, pharm, nurse)
	check(sim.S.get("shady_active") == null and int(sim.S.get("shady_done", 0)) == 1, "completing 6 pharmacy cures finishes shady deal")

	# Secret VIP scandal on walkout
	sim.S.shady_cd_day = -1
	check(TycoonSystems.accept_shady_deal(sim, "secret_vip"), "secret VIP deal accepted")
	var svip = sim.pat_by_id(sim.S.shady_active.vip_id)
	check(svip != null and svip.get("secret_vip") == true, "secret VIP patient spawned")
	var rep_before: float = sim.S.rep
	sim.patLeave(svip)
	check(sim.S.rep <= rep_before - 35.0 and sim.S.get("shady_active") == null, "secret VIP walking out triggers -35 rep scandal")

func _test_social_and_pr() -> void:
	var sim := fresh(2)
	var rec := build(sim, "reception")
	var p: Dictionary = sim.spawnPatient()
	p.dis = "selfiesyndrome"; p.state = "queue"; p.room = rec.id; rec.queue.append(p.id)
	for i in 4:
		sim.S.litter.append({"x": p.x, "y": p.y, "v": 1})
	sim.S.soc_t = 26.5
	var rep0: float = sim.S.rep
	TycoonSystems.tick_social_media(sim, 0.5)
	var feed: Array = sim.S.get("social_feed", [])
	check(not feed.is_empty() and feed[0].get("bad") == true and sim.S.rep < rep0,
		"selfie patient near litter posts negative Karachun-Gram review")
	var rep1: float = sim.S.rep
	check(TycoonSystems.pr_scrub_scandal(sim) and sim.S.rep == rep1 + 10.0 and feed.is_empty(),
		"PR scrub deletes negative post and restores +10 rep")
	check(TycoonSystems.pr_ad_campaign(sim) and float(sim.S.get("pr_until", 0.0)) > float(sim.S.t),
		"PR ad campaign activates 10-day arrival boost")

func _test_masked_and_mutations() -> void:
	var sim := fresh(4)
	var xray := build(sim, "xray")
	var pharm := build(sim, "pharmacy")
	var pump := build(sim, "pump")
	var doc := assign(sim, xray, "doctor")
	var nurse := assign(sim, pharm, "nurse")

	var p: Dictionary = sim.spawnPatient()
	p.dis = "nosewhistle"
	p.masked_orig = "nosewhistle"
	p.masked_into = "balloonhead"
	p.need = "xray"; p.state = "treat"; xray.busy = p.id
	sim.finish(p, xray, doc)
	check(p.dis == "balloonhead" and p.get("look_case") == "nosewhistle" and int(sim.S.get("masked_found", 0)) == 1,
		"X-Ray unmasks hidden diagnosis and preserves the original look")

	# Premature forced cure mutation ("Лечить сейчас" with cert = 0.15)
	var p2: Dictionary = sim.spawnPatient()
	p2.dis = "nosewhistle"; p2.cert = 0.15
	sim.treatNow(p2.id)
	check(p2.get("force") == true and p2.need == "pharmacy", "treatNow forces premature treatment")
	p2.state = "treat"; pharm.busy = p2.id
	nurse.skill = 10
	sim.L().risk = 0.95 # Guarantee treatment failure to verify mutation branch
	sim.finish(p2, pharm, nurse)
	check(p2.get("mutated") == true and p2.state != "dead" and p2.dis != "nosewhistle" and p2.get("look_case") == "nosewhistle",
		"failed premature forced treatment mutates into a comical side-effect instead of killing")

func _test_prestige_and_repair() -> void:
	var sim := fresh(2)
	var pump := build(sim, "pump")
	check(TycoonSystems.room_tier(pump) == 0, "new room starts at Tier I (0)")
	check(TycoonSystems.upgrade_room(sim, pump.id) and TycoonSystems.room_tier(pump) == 1, "upgraded to Tier II")
	check(TycoonSystems.upgrade_room(sim, pump.id) and TycoonSystems.room_tier(pump) == 2, "upgraded to Tier III")
	check(not TycoonSystems.can_upgrade_room(pump), "Tier III is max")
	check(is_equal_approx(TycoonSystems.room_fee_mul(sim, pump), 1.35), "Tier III grants +35% treatment fee")

	pump.cond = 22
	var hm: Dictionary = sim.hire("handyman", 0)
	hm.x = float(sim.S.ent.x); hm.y = float(sim.S.ent.y)
	check(TycoonSystems.call_emergency_repair(sim, pump.id) and hm.state == "goto" and hm.task.k == "fix",
		"emergency repair dispatches free handyman immediately")

func _test_queue_brawls() -> void:
	var sim := fresh(2)
	var gp := build(sim, "gp")
	var door: Dictionary = sim.doorOut(gp)
	var brawlers: Array[Dictionary] = []
	for i in 4:
		var p: Dictionary = sim.spawnPatient()
		p.dis = "pocketwinter"; p.need = "gp"; p.state = "queue"; p.room = gp.id
		p.x = float(door.x); p.y = float(door.y)
		p.pat = 14.0 if i < 2 else 55.0
		p.wcDone = true
		gp.queue.append(p.id)
		brawlers.append(p)
	var ord: Dictionary = sim.hire("orderly", 0)
	ord.x = float(door.x); ord.y = float(door.y)
	sim.S.t = 40.0; sim.S.brawl_next = 0.0
	TycoonSystems.tick_queue_brawls(sim, 0.1)
	check(int(sim.S.get("brawls", 0)) == 1 and brawlers[0].state == "crisis" and brawlers[0].get("brawl") == true,
		"overheated queue triggers a patient brawl")
	tick(sim, 12.0)
	check(int(sim.S.get("crises_resolved", 0)) >= 1 and brawlers[0].need == "gp" and brawlers[0].pat > 30.0,
		"orderly resolves the queue brawl and returns the calmer patient to GP queue")

func _test_new_diseases() -> void:
	var sim := fresh(4)
	var expected := ["lighthead", "kingcomplex", "mimecrisis", "alphapatient", "egoplastics", "bedface"]
	for did in expected:
		check(sim.D.dis.has(did) and DisCue.BEH.has(did), "registered new satirical disease + DisCue: " + did)

	# Lighthead boosts nearby corridor comfort by +2.0
	var base_c: float = sim.comfortAt(10, 10)
	var lp: Dictionary = sim.spawnPatient()
	lp.dis = "lighthead"; lp.x = 10.0; lp.y = 10.0
	check(sim.comfortAt(10, 10) >= base_c + 1.9, "lighthead patient illuminates nearby tiles (+2 comfort)")

	# Alphapatient cuts queue when unguarded, blocked when orderly guards nearby
	var gp := build(sim, "gp")
	var p0: Dictionary = sim.spawnPatient(); p0.state = "queue"; p0.room = gp.id; gp.queue.append(p0.id)
	var p1: Dictionary = sim.spawnPatient(); p1.state = "queue"; p1.room = gp.id; p1.pat = 60.0; gp.queue.append(p1.id)
	var pa: Dictionary = sim.spawnPatient(); pa.dis = "alphapatient"; pa.state = "queue"; pa.room = gp.id; pa.x = 8.0; pa.y = 8.0
	gp.queue.append(pa.id)
	TycoonSystems.tick_patient_satire(sim, pa, 23.0)
	check(int(gp.queue[1]) == int(pa.id) and float(p1.pat) < 60.0, "alphapatient cuts ahead in queue and annoys bypassed patient")

	var ord: Dictionary = sim.hire("orderly", 0)
	ord.x = 8.0; ord.y = 8.0
	gp.queue = [p0.id, p1.id, pa.id]
	TycoonSystems.tick_patient_satire(sim, pa, 23.0)
	check(int(gp.queue[2]) == int(pa.id), "nearby orderly prevents alphapatient from cutting queue")

	# Egoplastics posts social media review
	var pe: Dictionary = sim.spawnPatient()
	pe.dis = "egoplastics"; pe.state = "queue"; pe.x = 10.0; pe.y = 10.0
	var before_n: int = sim.S.get("social_feed", []).size()
	TycoonSystems.tick_patient_satire(sim, pe, 35.0)
	check(sim.S.get("social_feed", []).size() == before_n + 1, "egoplastics patient posts review to Karachun-Gram")

func _test_ghosts_and_rivals() -> void:
	var sim := fresh(2)
	var ent_x := float(sim.S.ent.x)
	var ent_y := float(sim.S.ent.y - 2)
	TycoonSystems.spawn_ghost(sim, ent_x, ent_y, "Дед Пихто", true)
	check(sim.S.get("ghosts", []).size() == 1, "guaranteed ghost spawns on corridor")

	var ord: Dictionary = sim.hire("orderly", 0)
	ord.state = "idle"; ord.x = ent_x; ord.y = ent_y
	var money_before: float = sim.S.money
	var rp_before: float = sim.S.get("rp", 0.0)
	TycoonSystems.tick_ghosts(sim, 0.2)
	check(ord.state == "ghost_hunt", "idle orderly is dispatched to hunt ghost")
	TycoonSystems.tick_ghost_hunter(sim, ord, 1.5)
	check(sim.S.ghosts.is_empty() and int(sim.S.get("ghosts_caught", 0)) == 1
		and sim.S.money == money_before + 250 and float(sim.S.get("rp", 0.0)) >= rp_before + 8.0,
		"orderly traps ghost in ecto-trap (+$250 and +8 RP)")

	# Paid HUD exorcism
	TycoonSystems.spawn_ghost(sim, ent_x, ent_y, "Призрак №2", true)
	check(TycoonSystems.exorcise_all_ghosts(sim) and sim.S.ghosts.is_empty(), "remote ecto-service clears ghosts for $150")

	# Rival clinic poaching offer -> retain & release
	var doc1: Dictionary = sim.hire("doctor", 0)
	doc1.skill = 85
	var doc2: Dictionary = sim.hire("doctor", 0)
	doc2.skill = 78
	TycoonSystems.maybe_trigger_rival_event(sim)
	check(sim.S.get("poach_offer") is Dictionary and int(sim.S.poach_offer.staff_id) == int(doc1.id),
		"rival clinic targets highest-skill doctor for poaching")
	check(TycoonSystems.retain_poached_staff(sim) and sim.S.get("poach_offer") == null and doc1.get("no_poach") == true,
		"retaining poached doctor pays $900 loyalty bonus and immunizes them")

	TycoonSystems.maybe_trigger_rival_event(sim)
	check(sim.S.get("poach_offer") is Dictionary and int(sim.S.poach_offer.staff_id) == int(doc2.id),
		"next rival event targets second eligible doctor")
	var m_rel: float = sim.S.money
	check(TycoonSystems.release_poached_staff(sim) and sim.staff_by_id(doc2.id) == null and sim.S.money == m_rel + 1200,
		"releasing poached doctor grants +$1200 transfer compensation")

func _test_difficulty_and_sandbox() -> void:
	var sim := fresh(1)
	TycoonSystems.set_difficulty(sim, "kind")
	check(TycoonSystems.decay_mul(sim) < 1.0, "kind difficulty slows patient health/patience decay")
	TycoonSystems.set_difficulty(sim, "chaos")
	check(TycoonSystems.decay_mul(sim) > 1.15, "chaos difficulty accelerates crisis pressure")

	TycoonSystems.setup_sandbox(sim)
	check(sim.S.get("sandbox") == true and int(sim.S.money) == 500000, "sandbox starts with $500,000")
	check(sim.S.get("lots", []).all(func(l): return bool(l.own)), "sandbox unlocks all expansion lots")
	check(not sim.roomLocked("surgery") and sim.L().diseases.has("lighthead") and sim.L().diseases.has("bedface"),
		"sandbox unlocks all rooms and all diseases")
	sim.S.money = -60000
	sim.S.rep = 5
	sim.checkEnd()
	check(not sim.S.lost, "sandbox mode disables bankruptcy and reputation game-over")

func _test_three_stars_and_save() -> void:
	var sim := fresh(0)
	var gp := build(sim, "gp")
	var pharm := build(sim, "pharmacy")
	TycoonSystems.upgrade_room(sim, gp.id)
	TycoonSystems.upgrade_room(sim, pharm.id)
	TycoonSystems.set_price_policy(sim, 1.25)
	TycoonSystems.accept_shady_deal(sim, "pharma_syrup")
	TycoonSystems._push_post(sim, "Тест", "Пост сохранения", 4)

	var t3: Dictionary = TycoonSystems.star_targets(sim)[2]
	sim.S.cured = int(t3.cured)
	sim.S.money = int(t3.money) + 5000
	sim.S.rep = int(t3.rep)
	sim.checkEnd()
	check(sim.S.won and int(sim.S.get("stars", 0)) == 3, "meeting 3-star goals awards all 3 stars")

	var decoded := SaveStore.decode(sim.save_json(), sim.D)
	check(not decoded.is_empty(), "SaveStore validates state with all new tycoon fields")
	var loaded := Sim.new()
	loaded.load_data()
	loaded.load_state(decoded)
	check(int(loaded.S.get("stars", 0)) == 3 and is_equal_approx(TycoonSystems.price_mul(loaded), 1.25)
		and loaded.S.get("shady_active") != null and loaded.S.get("social_feed", []).size() >= 1,
		"stars, price policy, shady contract and social feed survive save/load round-trip")

func _test_ui_and_heatmap(shot_path: String) -> void:
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.sim = fresh(2)
	game.view.sim = game.sim
	game.hud.sim = game.sim
	game.set_gfx("high", false)

	var rec := build(game.sim, "reception")
	var gp := build(game.sim, "gp")
	var pharm := build(game.sim, "pharmacy")
	assign(game.sim, rec, "receptionist")
	assign(game.sim, gp, "doctor")
	assign(game.sim, pharm, "nurse")
	TycoonSystems.upgrade_room(game.sim, gp.id)
	TycoonSystems.upgrade_room(game.sim, gp.id)
	game.sim.placeItem("bench", gp.x + 1, gp.y + gp.h + 1)
	game.sim.placeItem("plant", gp.x, gp.y + gp.h + 1)
	game.sim.placeItem("soda", pharm.x + 1, pharm.y + pharm.h + 1)
	TycoonSystems.set_price_policy(game.sim, 1.25)
	TycoonSystems.accept_shady_deal(game.sim, "pharma_syrup")
	TycoonSystems._push_post(game.sim, "Анна Таблеткина", "Люкс-кабинет терапевта с двумя звёздами — красота, но цены +25%! #КарачунГрам", 4)
	for i in 6:
		var p: Dictionary = game.sim.spawnPatient()
		p.dis = ["lighthead", "kingcomplex", "mimecrisis", "alphapatient", "egoplastics", "bedface"][i]
		p.x = float(gp.x + 1 + (i % 3))
		p.y = float(gp.y + gp.h + 2 + int(i / 3))
		p.need = "reception"
	TycoonSystems.spawn_ghost(game.sim, float(gp.x + 2), float(gp.y + gp.h + 1.5), "Барон фон Кашель", true)
	var doc_star: Dictionary = game.sim.S.staff[1]
	doc_star.skill = 84
	TycoonSystems.maybe_trigger_rival_event(game.sim)

	game.view.reset_level()
	game.center_cam()
	game.cam.focus = Vector3(gp.x + 2.5, 0.3, gp.y + gp.h + 1.5)
	game.cam.zoom = 14.5
	game.cam.apply()
	game.view.sync(0.1)

	check(game.view.ghost_nodes.size() == 1, "WorldView spawns 3D ghost mesh node")
	var expected_props := {"lighthead": "c_bulb", "kingcomplex": "c_crown", "mimecrisis": "c_beret",
		"alphapatient": "c_shades", "egoplastics": "c_visor", "bedface": "c_pillow"}
	for p in game.sim.S.pats:
		if expected_props.has(p.dis):
			var cp: CharPuppet = game.view.puppets.get(p.id)
			var pname: String = expected_props[p.dis]
			check(cp != null and cp.props.has(pname), "3D DisCue prop built for " + p.dis)
			if cp != null and cp.props.has(pname):
				for mi in (cp.props[pname] as Node).find_children("*", "MeshInstance3D", true, false):
					check(mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "attached prop disables directional shadow casting: " + pname)
					break

	# Exercise all 3 heatmap modes + UI panels
	var m1 := game.view.cycle_heatmap()
	check(m1 == "comfort" and game.view.heatmap_mm.visible and game.view.heatmap_mm.multimesh.instance_count > 20,
		"comfort heatmap renders floor overlay tiles")
	var m2 := game.view.cycle_heatmap()
	check(m2 == "hygiene" and game.view.heatmap_mm.visible, "hygiene heatmap renders")
	var m3 := game.view.cycle_heatmap()
	check(m3 == "queues" and game.view.heatmap_mm.visible, "queues heatmap renders")

	game.hud.show_hire()
	game.hud.show_staff()
	game.hud.show_social()
	game.hud.show_goals()
	game.hud.show_menu()
	game.hud.show_levels()
	game.hud.close_modal()
	game.hud._hud()

	if DisplayServer.get_name() != "headless" and not shot_path.is_empty():
		game.hud.close_modal()
		game.view.set_heatmap("comfort")
		game.hud.show_social()
		game.hud._hud()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(shot_path) == OK, "tycoon preview screenshot saved")
		game.hud.close_panel()
		game.hud._hud()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(shot_path.replace(".png", "_heatmap.png")) == OK, "heatmap 3D screenshot saved")
	else:
		var m4 := game.view.cycle_heatmap()
		check(m4 == "temp" and game.view.heatmap_mm.visible, "fourth cycle activates temperature heatmap")
		var m5 := game.view.cycle_heatmap()
		check(m5 == "" and not game.view.heatmap_mm.visible, "fifth cycle turns heatmap off cleanly")

	game.queue_free()

func _test_priority2_machines_and_ruins() -> void:
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.start_level(5, false)
	var sim := game.sim
	var view := game.view
	var hud := game.hud
	view.audit_all = true
	sim.S.money = 320000
	var ap := AutoPlayer.new(sim)
	for rt in ["reception", "pump", "electro", "lab", "colors"]:
		check(ap.tryBuild(rt), "build Priority 2 room " + rt)
	view.sync(0.05)

	# 2.1 Dynamic animated machine mechanisms in WorldBuild.parts
	var pump_r: Dictionary = sim.first_room("pump")
	var el_r: Dictionary = sim.first_room("electro")
	var lab_r: Dictionary = sim.first_room("lab")
	var col_r: Dictionary = sim.first_room("colors")
	check(view.wb.parts.get(pump_r.id, {}).has("piston") and view.wb.parts.get(pump_r.id, {}).has("lever") and view.wb.parts.get(pump_r.id, {}).has("beacon"),
		"pump machine has moving piston, lever and warning beacon")
	check(view.wb.parts.get(el_r.id, {}).has("halo_bob") and view.wb.parts.get(el_r.id, {}).has("tesla_orb"),
		"electro chair has animated halo and Tesla orbs")
	check(view.wb.parts.get(lab_r.id, {}).has("centrifuge"), "lab bench has spinning centrifuge rotor")
	check(view.wb.parts.get(col_r.id, {}).has("prism_spin"), "colors cabinet has chromatic spinning prism")

	# Active animation step changes piston height & centrifuge rotation when gdt > 0
	var piston_mi: MeshInstance3D = view.wb.parts[pump_r.id]["piston"][0]
	var y_idle: float = piston_mi.global_position.y
	view.set_room_k(pump_r.id, 1.0, true)
	view._anim_rooms(0.18)
	check(absf(piston_mi.global_position.y - y_idle) > 0.001, "active pump treatment animates 3D piston")

	# 2.2 Wear beacons + Handyman 3D wrench + Exploded ruin 1-click rebuild
	pump_r.cond = 18.0
	pump_r.tier = 2
	pump_r.paint = "warm"
	var hm: Dictionary = sim.hire("handyman", 0)
	var sp_hm: Dictionary = sim.spotStaff(pump_r)
	hm.x = float(sp_hm.x); hm.y = float(sp_hm.y)
	hm.state = "do"
	hm.task = {"k": "fix", "o": pump_r.id, "x": sp_hm.x, "y": sp_hm.y}
	view.sync(0.05)
	var hp: CharPuppet = view.puppets.get(hm.id)
	check(view.wear_beacons.has(pump_r.id) and view.repair_nodes.has(pump_r.id) and hp != null and hp.wrench_prop != null and hp.wrench_prop.visible,
		"worn machine shows beacon, open repair hatch & handyman wrench prop")

	# Explode pump and verify ruin record, 3D ruin site, HUD panel and 1-click rebuild
	var orig_x: int = int(pump_r.x)
	var orig_y: int = int(pump_r.y)
	var orig_id: int = int(pump_r.id)
	var m_before: float = float(sim.S.money)
	sim.explode(pump_r)
	check(sim.roomAt(orig_x, orig_y) == null and TycoonSystems.ruin_at(sim, orig_x, orig_y) != null,
		"explode creates non-blocking ruin entry at exact room footprint")
	view.sync(0.05)
	check(view.ruin_nodes.has(orig_id), "WorldView renders 3D ruin debris for exploded room")
	hud.show_sel({"k": "ruin", "id": orig_id})
	await process_frame
	check(hud.panel.visible and hud.panel_kind == "sel_ruin", "HUD opens 1-click rebuild card for selected ruin")

	var ruin_rec: Dictionary = TycoonSystems.ruin_by_id(sim, orig_id)
	var expect_cost: int = int(ruin_rec.rebuild_cost)
	var m_pre_rebuild: float = float(sim.S.money)
	var rebuilt: Dictionary = TycoonSystems.rebuild_ruin(sim, orig_id)
	check(not rebuilt.is_empty() and int(rebuilt.x) == orig_x and int(rebuilt.y) == orig_y, "rebuild_ruin restores room in 1 click at exact footprint")
	check(int(rebuilt.get("tier", 0)) == 2 and str(rebuilt.get("paint", "")) == "warm", "rebuilt room keeps saved prestige tier and paint")
	check(is_equal_approx(float(sim.S.money), m_pre_rebuild - float(expect_cost)), "rebuild_ruin charges exact discounted rebuild cost")
	view.sync(0.05)
	check(not view.ruin_nodes.has(orig_id), "3D ruin node disappears immediately after 1-click restore")

	# 2.3 Prestige tier 0 -> 1 -> 2 visual rebuild without light-cap regression
	var tier_l0: int = view.wb.interior_lights.size()
	check(TycoonSystems.upgrade_room(sim, int(el_r.id)) and int(el_r.get("tier", 0)) == 1, "electro upgrades to Tier II")
	check(TycoonSystems.upgrade_room(sim, int(el_r.id)) and int(el_r.get("tier", 0)) == 2, "electro upgrades to Tier III")
	view.sync(0.05)
	check(view.wb.interior_lights.size() == tier_l0, "prestige upgrades add zero extra SpotLight3D lights")

	game.queue_free()
	await process_frame

func _test_priority3_features() -> void:
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.start_sandbox()
	var sim: Sim = game.sim
	var view: WorldView = game.view
	var hud: Hud = game.hud

	# 3.1 Indoor room equipment & decor + BFS reachability guard + gameplay bonuses + SaveStore
	var gp_plan := {"type": "gp", "x": 4, "y": 4, "w": 6, "h": 5, "side": 0}
	check(sim.buildRoom(gp_plan) == null, "build spacious GP room for P3 addons")
	var gp: Dictionary = sim.first_room("gp")
	var sr_plan := {"type": "staffroom", "x": 11, "y": 4, "w": 6, "h": 5, "side": 0}
	check(sim.buildRoom(sr_plan) == null, "build staffroom for second coffee machine")
	var sr: Dictionary = sim.first_room("staffroom")

	# Reject placement on inner door tile (blocks entry)
	var din: Dictionary = sim.doorInner(gp)
	var err_door = RoomAddons.placement_problem(sim, "med_cabinet", int(din.x), int(din.y), 1)
	check(err_door != null, "reject indoor item blocking doorInner tile")

	# Place med_cabinet, vitals_stand, water_cooler inside GP on free tiles
	var cab_x := -1; var cab_y := -1
	var vit_x := -1; var vit_y := -1
	var col_x := -1; var col_y := -1
	var gi: Dictionary = sim.inner(gp)
	for yy in range(int(gi.y), int(gi.y) + int(gi.h)):
		for xx in range(int(gi.x), int(gi.x) + int(gi.w)):
			if cab_x < 0 and RoomAddons.placement_problem(sim, "med_cabinet", xx, yy, null) == null:
				cab_x = xx; cab_y = yy
	check(cab_x >= 0, "found valid tile for med_cabinet in GP")
	var placed_cab = RoomAddons.place(sim, "med_cabinet", cab_x, cab_y, null)
	check(placed_cab is Dictionary and bool(placed_cab.get("custom", false)), "med_cabinet placed inside gp.it")

	for yy in range(int(gi.y), int(gi.y) + int(gi.h)):
		for xx in range(int(gi.x), int(gi.x) + int(gi.w)):
			if vit_x < 0 and RoomAddons.placement_problem(sim, "vitals_stand", xx, yy, null) == null:
				vit_x = xx; vit_y = yy
	var placed_vit = RoomAddons.place(sim, "vitals_stand", vit_x, vit_y, null) if vit_x >= 0 else null
	check(placed_vit is Dictionary, "vitals_stand placed along inner GP wall")

	for yy in range(int(gi.y), int(gi.y) + int(gi.h)):
		for xx in range(int(gi.x), int(gi.x) + int(gi.w)):
			if col_x < 0 and RoomAddons.placement_problem(sim, "water_cooler", xx, yy, null) == null:
				col_x = xx; col_y = yy
	var placed_col = RoomAddons.place(sim, "water_cooler", col_x, col_y, null) if col_x >= 0 else null
	check(placed_col is Dictionary, "water_cooler placed along inner GP wall")

	check(is_equal_approx(RoomAddons.diag_bonus(sim, gp), 0.04), "med_cabinet adds +4% diag bonus")
	check(RoomAddons.cure_bonus(sim, gp) >= 0.07, "med_cabinet + vitals_stand add +7% cure bonus")
	check(RoomAddons.fatigue_mul(sim, gp) <= 0.86, "water_cooler reduces room staff fatigue rate")

	# Verify 2nd coffee machine in staffroom lets 2 staff brew coffee simultaneously
	var sri: Dictionary = sim.inner(sr)
	var cof_x := -1; var cof_y := -1
	for yy in range(int(sri.y), int(sri.y) + int(sri.h)):
		for xx in range(int(sri.x), int(sri.x) + int(sri.w)):
			if RoomAddons.placement_problem(sim, "extra_coffee", xx, yy, null) == null:
				cof_x = xx; cof_y = yy; break
		if cof_x >= 0: break
	check(cof_x >= 0 and RoomAddons.place(sim, "extra_coffee", cof_x, cof_y, null) is Dictionary,
		"extra_coffee placed inside staffroom with reachable approach tile")
	var st1: Dictionary = sim.hire("doctor", 0)
	var st2: Dictionary = sim.hire("nurse", 0)
	var c1: Dictionary = RoomAddons.pick_free_coffee_spot(sim, sr, st1)
	check(not c1.is_empty(), "first staff gets free coffee spot")
	st1.state = "coffee"; st1.coffee_tx = int(c1.x); st1.coffee_ty = int(c1.y)
	var c2: Dictionary = RoomAddons.pick_free_coffee_spot(sim, sr, st2)
	check(not c2.is_empty() and (int(c2.x) != int(c1.x) or int(c2.y) != int(c1.y)),
		"second staff gets distinct second coffee machine simultaneously")
	st1.erase("coffee_tx"); st1.erase("coffee_ty"); st1.state = "idle"

	# Verify SaveStore round-trip preserves custom indoor addons & WorldView builds them cleanly
	var decoded_p3 := SaveStore.decode(sim.save_json(), sim.D)
	check(not decoded_p3.is_empty(), "SaveStore.decode validates rooms with custom indoor addons")
	view.sync(0.05)
	check(view.wb.items_nodes.get(gp.id, []).any(func(it): return str(it.t.get("k", "")) == "med_cabinet"),
		"WorldView renders 3D med_cabinet prefab inside room")

	# 3.2 Touch corner resize handles, exact obstacle tiles, and 1-click Undo
	var bench_pos := Vector2i(int(gp.x) + 1, int(gp.y) + int(gp.h) + 2)
	check(sim.placeItem("bench", bench_pos.x, bench_pos.y, 1) != null, "place bench outside GP")
	game.start_room("pharmacy")
	game.ghost.x = bench_pos.x - 1
	game.ghost.y = bench_pos.y - 1
	var w0: int = int(game.ghost.w)
	var h0: int = int(game.ghost.h)
	game.drag_anchor = Vector2i(int(game.ghost.x), int(game.ghost.y))
	game.drag_corner = 2
	game.resize_ghost_from_corner(2, Vector2(float(game.ghost.x + w0 + 2), float(game.ghost.y + h0 + 1)))
	check(int(game.ghost.w) == w0 + 2 and int(game.ghost.h) == h0 + 1,
		"corner drag handle resizes room ghost smoothly from opposite anchor")
	var obs := game.collect_ghost_obstacles(game.ghost)
	check(obs.has(bench_pos), "obstacle detector highlights exact blocking corridor bench tile")
	game._sync_ghost()
	game.ghost_cancel()

	# Build a room through GameMain.ghost_ok(), verify Undo restores exact balance & removes room
	var pre_rooms: int = sim.S.rooms.size()
	var pre_money: float = float(sim.S.money)
	game.start_room("pharmacy")
	game.ghost.x = 18; game.ghost.y = 4
	game.ghost_ok()
	check(sim.S.rooms.size() == pre_rooms + 1 and float(sim.S.money) < pre_money and game.can_undo(),
		"ghost_ok builds room and pushes undo snapshot")
	check(game.undo_last_action(), "undo_last_action reverts room build")
	check(sim.S.rooms.size() == pre_rooms and is_equal_approx(float(sim.S.money), pre_money),
		"undo restores exact room list and treasury balance")

	# Indoor addon placement + undo through GameMain
	gp = sim.first_room("gp")
	var pre_it_n: int = gp.it.size()
	var pre_m2: float = float(sim.S.money)
	game.pick_addon("indoor_plant", int(gp.id))
	game.item_confirm()
	gp = sim.first_room("gp")
	check(gp.it.size() == pre_it_n + 1 and float(sim.S.money) < pre_m2, "pick_addon + item_confirm places plant inside GP")
	check(game.undo_last_action(), "undo reverts indoor plant placement")
	gp = sim.first_room("gp")
	check(gp.it.size() == pre_it_n and is_equal_approx(float(sim.S.money), pre_m2),
		"undo restores indoor item list and refunds exact price")
	game.item_done()

	# 3.3 Readable 3D status bubbles + zoom-level filtering
	var p_ang: Dictionary = sim.spawnPatient()
	p_ang.state = "queue"; p_ang.pat = 15.0
	var b_ang: Dictionary = StatusBubbles.resolve(sim, p_ang, false)
	check(str(b_ang.get("key", "")) == "angry" and bool(b_ang.get("urgent", false)),
		"low patience queued patient gets urgent angry bubble")
	var p_cold: Dictionary = sim.spawnPatient()
	p_cold.state = "queue"; p_cold.pat = 80.0; p_cold._cold_now = true
	var b_cold: Dictionary = StatusBubbles.resolve(sim, p_cold, false)
	check(str(b_cold.get("key", "")) == "cold" and not bool(b_cold.get("urgent", false)),
		"chilly patient gets non-urgent cold bubble")
	var b_cof: Dictionary = StatusBubbles.resolve(sim, {"state": "tocoffee", "fat": 50.0}, true)
	check(str(b_cof.get("key", "")) == "coffee" and StatusBubbles.icon("coffee") != null,
		"staff heading to coffee gets crisp procedural coffee icon")

	var zv_close: Dictionary = StatusBubbles.zoom_visibility(22.0, false)
	var zv_mid_minor: Dictionary = StatusBubbles.zoom_visibility(37.0, false)
	var zv_mid_urg: Dictionary = StatusBubbles.zoom_visibility(37.0, true)
	var zv_high: Dictionary = StatusBubbles.zoom_visibility(48.0, true)
	check(zv_close.status and zv_close.caption, "close zoom shows all status icons and captions")
	check(not zv_mid_minor.status and not zv_mid_minor.caption and zv_mid_urg.status,
		"mid overview hides minor chatter and keeps urgent status bubbles")
	check(not zv_high.status and not zv_high.badge and not zv_high.caption,
		"high overview hides individual character bubbles cleanly")

	game.queue_free()
	await process_frame

func _test_priority4_features() -> void:
	# 4.1 Live VIP inspection tours + Polaroid report + SaveStore validity
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.start_sandbox()
	var sim: Sim = game.sim
	var view: WorldView = game.view
	var hud: Hud = game.hud

	check(sim.buildRoom({"type": "gp", "x": 4, "y": 4, "w": 6, "h": 5, "side": 0}) == null, "P4 build GP room")
	check(sim.buildRoom({"type": "toilet", "x": 11, "y": 4, "w": 5, "h": 4, "side": 0}) == null, "P4 build toilet for VIP check")
	check(sim.buildRoom({"type": "staffroom", "x": 17, "y": 4, "w": 6, "h": 5, "side": 0}) == null, "P4 build staffroom for VIP check")
	var vip: Dictionary = VipVisits.spawn(sim, "inspector")
	check(not vip.is_empty() and bool(vip.get("vip", false)) and sim.S.get("vip") is Dictionary,
		"VipVisits.spawn creates live VIP inspector with route")
	check(not SaveStore.decode(sim.save_json(), sim.D).is_empty(), "SaveStore round-trip valid during active VIP tour")
	sim.update(.05)
	var target: Dictionary = vip.get("_vip_next_stop", {}).duplicate()
	var loaded := Sim.new()
	loaded.load_data()
	loaded.load_state(JSON.parse_string(sim.save_json()).S)
	var guest_after_load: Dictionary = loaded.pat_by_id(vip.id)
	loaded.update(.05)
	var restored_target: Dictionary = guest_after_load.get("_vip_next_stop", {})
	check(not target.is_empty() and not restored_target.is_empty() and int(restored_target.rid) == int(target.rid)
		and Vector2i(restored_target.x, restored_target.y) == Vector2i(target.x, target.y) and not guest_after_load.path.is_empty(),
		"loading an active inspection restores the route to the same stop")
	check(vip.name == sim.S.vip.name and int(vip.vip_look_variant) == int(sim.S.vip.variant),
		"the report and the guest use the same identity")

	var saw_pause := false
	for _i in 3600:
		sim.update(0.05)
		if sim.S.get("vip") == null:
			break
		if float(vip.get("vip_pause", 0.0)) > 0.0:
			saw_pause = true
			break
	check(saw_pause, "VIP stops inside room and triggers clipboard inspection pause")
	var vstate = sim.S.get("vip")
	if vstate is Dictionary:
		check((vstate.get("notes", []) as Array).size() >= 1, "VIP records per-room inspection notes")

	var rep: Dictionary = VipVisits.finish_tour(sim, vip)
	check(not rep.is_empty() and sim.S.get("vip") == null and sim.S.get("last_vip_report") is Dictionary,
		"finish_tour issues Polaroid inspection report and clears active vip")
	hud.show_vip_report(rep)
	check(hud.modal_bg != null and hud.modal_bg.visible and hud.modal_vb.get_child_count() >= 3,
		"HUD show_vip_report opens Polaroid modal with notes")
	for persona in VipVisits.PERSONAS.values():
		for person in persona.people:
			var card := rep.duplicate(true)
			card.merge({"title": persona.title, "name": person[0], "role": persona.role, "variant": person[1], "score": 100, "day": 360, "bonus": 1500, "pr_days": 3}, true)
			hud.show_vip_report(card)
			# a phone is 540 wide; at the interface scale of 110 % that leaves 433 between the margins
			check(hud.modal_vb.get_combined_minimum_size().x <= 433.0, "the report of %s fits a phone: %d" % [person[0], hud.modal_vb.get_combined_minimum_size().x])
	hud.close_modal()
	check(not SaveStore.decode(sim.save_json(), sim.D).is_empty(), "SaveStore round-trip valid with last_vip_report")

	# Invite VIP button / helper respects room count & cooldown
	check(VipVisits.invite_vip(sim, "mayor"), "invite_vip spawns mayor when off cooldown")
	check(not VipVisits.invite_vip(sim, "celebrity"), "invite_vip rejects overlapping visit")
	VipVisits.finish_tour(sim)
	check(not VipVisits.invite_vip(sim, "celebrity"), "invite_vip enforces 10-day cooldown")

	# 4.2 Level biomes, snow weather particles & deterministic freeze on pause
	var snow_sim := fresh(6) # Arctic Snow Track
	check(str(ClinicBiomes.for_sim(snow_sim).id) == "arctic_snow", "level 6 uses arctic_snow biome")
	check(ClinicBiomes.active_weather(snow_sim) == "snow", "level 6 activates snow particle weather")
	check(ClinicBiomes.temp_offset(snow_sim) <= -4.0, "level 6 applies winter temperature offset")
	var lv1_sim := fresh(1)
	lv1_sim.S.day = Sim.MONTH_DAYS + 4
	var expected := 26.5 + ClinicBiomes.temp_offset(lv1_sim)
	check(is_equal_approx(Wave3Systems.temp_at(lv1_sim, int(lv1_sim.S.ent.x), int(lv1_sim.S.ent.y)), expected),
		"outdoor temperature combines the summer base and autumn hills climate offset")

	game.sim = snow_sim
	view.sim = snow_sim
	view.sig = ""
	view._structure_sig = ""
	view.sync(0.25)
	var sl: StreetLife = view.street_life
	check(sl != null and sl._weather_mm != null and sl._weather_mm.visible and sl._weather_mm.multimesh.instance_count == 72,
		"StreetLife renders 72 snow particles for arctic biome")
	var t_before: float = sl._weather_t
	sl.sync(snow_sim, 0.0)
	check(is_equal_approx(sl._weather_t, t_before), "StreetLife weather freezes deterministically when dt == 0")

	# 4.3 Shift synergy (team_bonds) & team microclimate quarrels/boost
	var syn_sim := fresh(5)
	syn_sim.S.money = 25000.0
	var intake: Dictionary = build(syn_sim, "intake")
	check(not intake.is_empty(), "P4 build intake team room")
	var doc_post: Dictionary = syn_sim.room_by_id(intake.doctor_post)
	var d_co: Dictionary = syn_sim.hire("doctor", 0)
	var n_co: Dictionary = syn_sim.hire("nurse", 0)
	check(not d_co.is_empty() and not n_co.is_empty(), "hire doctor and nurse for team cohesion test")
	doc_post.staff = int(d_co.id)
	d_co.room = int(doc_post.id)
	intake.staff = int(n_co.id)
	n_co.room = int(intake.id)

	var p_tst: Dictionary = syn_sim.spawnPatient()
	p_tst.room = int(intake.id)
	var base_cure: float = syn_sim.cureChance(p_tst, d_co)
	for _k in 3:
		TeamCohesion.record_case(syn_sim, intake, d_co)
	var syn1: Dictionary = TeamCohesion.synergy_for_room(syn_sim, intake)
	check(int(syn1.tier) >= 1 and float(syn1.cure_add) >= 0.039, "team_bonds reaches tier 1 synergy after shared cases")
	for _k2 in 5:
		TeamCohesion.record_case(syn_sim, intake, d_co)
	var syn2: Dictionary = TeamCohesion.synergy_for_room(syn_sim, intake)
	var gold_cure: float = syn_sim.cureChance(p_tst, d_co)
	check(int(syn2.tier) == 2 and gold_cure > base_cure + 0.05, "golden crew tier 2 measurably raises cureChance")

	d_co.fat = 95.0
	check(TeamCohesion.overwork_cure_penalty(d_co) <= -0.08, "severe overwork imposes cure accuracy penalty")
	n_co.fat = 88.0
	d_co.x = 20.0; n_co.x = 22.0
	TeamCohesion.tick_microclimate(syn_sim, 17.0)
	check(float(d_co.get("quarrel_until", 0.0)) > float(syn_sim.S.t) and TycoonSystems.staff_eff_mul(syn_sim, d_co) < 0.95,
		"overworked crew triggers shift quarrel and slows efficiency")
	var pre_m_coh: float = float(syn_sim.S.money)
	check(TeamCohesion.boost_team_morale(syn_sim) and is_equal_approx(float(syn_sim.S.money), pre_m_coh - 450.0),
		"boost_team_morale deducts $450, clears quarrels, and lowers fatigue")
	check(float(d_co.get("quarrel_until", 0.0)) <= float(syn_sim.S.t) and float(d_co.fat) < 80.0,
		"boost_team_morale restores crew readiness")

	game.queue_free()
	await process_frame
