# Verify all 19 semi-realistic 65-bone characters (7 staff/specialist/VIP roles + all 12 approved patient models),
# render a two-row full-cast studio portrait (--lineup=<path>), and render a 5-second (150 frames @ 30 FPS)
# bustling hospital showcase (--frames-dir=<dir>).
extends "res://harness/check_expansion.gd"

const ALL_12_PATIENTS := [
	["pocketwinter", "PocketWinterReferenceSurface"],
	["receiptfall", "ReceiptfallReferenceSurface"],
	["moonboots", "MoonbootsReferenceSurface"],
	["diarrhea", "DiarrheaReferenceSurface"],
	["rubberjoint", "RubberjointReferenceSurface"],
	["echo", "EchoReferenceSurface"],
	["sneezykidney", "SneezykidneyReferenceSurface"],
	["lowbattery", "LowbatteryReferenceSurface"],
	["thoughtknot", "ThoughtknotReferenceSurface"],
	["drumheart", "DrumheartReferenceSurface"],
	["hiccupclock", "HiccupclockReferenceSurface"],
	["selfiesyndrome", "SelfiesyndromeReferenceSurface"],
]

func _run() -> void:
	var out_dir := ""
	var lineup_path := ""
	var total_frames := 150
	var fps := 30.0
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--frames-dir="): out_dir = arg.substr(13)
		elif arg.begins_with("--lineup="): lineup_path = arg.substr(9)
		elif arg.begins_with("--frames="): total_frames = int(arg.substr(9))
	if not out_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(out_dir)

	var can_render := DisplayServer.get_name() != "headless"
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.sim = fresh(5)
	game.view.sim = game.sim
	game.hud.hide()
	game.set_gfx("high", false)
	game.sun.directional_shadow_max_distance = 26.0
	game.sun.shadow_bias = 0.012
	game.sun.shadow_normal_bias = 0.44

	var sim := game.sim
	sim.S.money = 250000
	for lot in sim.S.get("lots", []):
		lot.own = true
	sim.S.unl["chief"] = true

	# Build Reception, GP, Trauma (Surgeon), Chief Office, and Pharmacy (Nurse)
	check(sim.buildRoom({"type": "reception", "x": 3, "y": 5, "w": 7, "h": 5, "side": 0}) == null, "reception built")
	var rec_room: Dictionary = sim.rooms_of("reception")[0]
	var receptionist: Dictionary = assign(sim, rec_room, "receptionist")

	check(sim.buildRoom({"type": "gp", "x": 10, "y": 5, "w": 6, "h": 5, "side": 0}) == null, "gp built")
	var gp_room: Dictionary = sim.rooms_of("gp")[0]
	var doctor: Dictionary = assign(sim, gp_room, "doctor")

	check(sim.buildRoom({"type": "trauma", "x": 16, "y": 5, "w": 6, "h": 5, "side": 0}) == null, "trauma built")
	var trauma_room: Dictionary = sim.rooms_of("trauma")[0]
	var surgeon: Dictionary = assign(sim, trauma_room, "doctor")
	surgeon.spec = "surgeon"

	var chief_room: Dictionary = build(sim, "chief")
	check(not chief_room.is_empty(), "chief built")
	var chief: Dictionary = sim.hire("doctor", 0)
	sim.appointChief(chief.id)

	var nurse: Dictionary = sim.hire("nurse", 0)
	var orderly: Dictionary = sim.hire("orderly", 0)
	var handyman: Dictionary = sim.hire("handyman", 0)

	# Spawn all 12 signature patients + VIP guest + monochrome general patient
	var pat_list: Array[Dictionary] = []
	for i in ALL_12_PATIENTS.size():
		var p: Dictionary = sim.spawnPatient()
		p.dis = ALL_12_PATIENTS[i][0]
		p.wcDone = true
		pat_list.append(p)

	sim.spawnVip()
	var vip_guest: Dictionary = sim.S.pats[-1]

	var mono_pat: Dictionary = sim.spawnPatient()
	mono_pat.dis = "monochrome"
	mono_pat.wcDone = true

	game.view.reset_level()
	game.view.audit_all = true
	game.view.sync(0.0)

	# Assert every staff/specialist role has its dedicated 65-bone ReferenceSurface
	var expected_staff := [
		[doctor.id, "TherapistReferenceSurface"],
		[surgeon.id, "SurgeonReferenceSurface"],
		[chief.id, "ChiefReferenceSurface"],
		[nurse.id, "NurseReferenceSurface"],
		[receptionist.id, "ReceptionistReferenceSurface"],
		[orderly.id, "OrderlyReferenceSurface"],
		[handyman.id, "HandymanReferenceSurface"],
	]
	for pair in expected_staff:
		var sp: CharPuppet = game.view.puppets.get(pair[0])
		var smi := sp.model.find_child(pair[1], true, false) as MeshInstance3D if sp else null
		check(smi != null and smi.skin != null and sp.skel.get_bone_count() == 65,
			"staff/specialist %s rigged on 65 bones" % pair[1])

	# Assert all 12 approved patient models load with their own 65-bone ReferenceSurface
	for i in ALL_12_PATIENTS.size():
		var pp: CharPuppet = game.view.puppets.get(pat_list[i].id)
		var surf: String = ALL_12_PATIENTS[i][1]
		var pmi := pp.model.find_child(surf, true, false) as MeshInstance3D if pp else null
		check(pmi != null and pmi.skin != null and pp.skel.get_bone_count() == 65,
			"patient %s (%s) rigged on 65 bones" % [ALL_12_PATIENTS[i][0], surf])

	# Assert VIP guest uses ChiefReferenceSurface + top-hat prop, and monochrome patient uses a clinic ReferenceSurface
	var vip_p: CharPuppet = game.view.puppets.get(vip_guest.id)
	check(vip_p != null and vip_p.model.find_child("ChiefReferenceSurface", true, false) != null and vip_p.props.has("vip_hat"),
		"VIP guest uses executive model and top hat")
	var mono_p: CharPuppet = game.view.puppets.get(mono_pat.id)
	check(mono_p != null and mono_p.ref_surface_mesh != null and mono_p.ref_surface_mesh.get_surface_override_material(0) != null,
		"general/monochrome patient uses semi-realistic pool with greyscale override")

	if can_render and not lineup_path.is_empty():
		await _render_full_lineup(game, [chief, doctor, surgeon, nurse, receptionist, orderly, handyman, vip_guest], pat_list, lineup_path)

	# Stage a rich, bustling 5-second corridor + clinic scene showing the full cast in motion!
	var rec_door: Dictionary = sim.doorOut(rec_room)
	var gp_door: Dictionary = sim.doorOut(gp_room)
	var tr_door: Dictionary = sim.doorOut(trauma_room)

	pat_list[1].need = "reception"; pat_list[1].x = float(rec_door.x); pat_list[1].y = float(rec_door.y)
	pat_list[0].need = "gp"; pat_list[0].known = false; pat_list[0].x = float(gp_door.x); pat_list[0].y = float(gp_door.y)
	pat_list[4].need = "trauma"; pat_list[4].known = true; pat_list[4].cert = 1.0; pat_list[4].x = float(tr_door.x); pat_list[4].y = float(tr_door.y)

	var dt := 1.0 / fps
	for warm in 150:
		sim.update(dt)
		game.view.sync(dt)
		if pat_list[0].state == "treat" and pat_list[4].state == "treat":
			break

	# Arrange remaining patients, nurse, orderly, handyman, and VIP strolling/interacting across the main concourse
	var concourse_starts := [
		[pat_list[2], 6.2, 11.2, 16, 11],
		[pat_list[3], 8.0, 12.1, 18, 12],
		[pat_list[5], 18.2, 11.4, 7, 11],
		[pat_list[6], 14.4, 12.4, 6, 12],
		[pat_list[7], 11.2, 11.0, 19, 11],
		[pat_list[8], 16.5, 12.2, 8, 12],
		[pat_list[9], 9.4, 11.6, 17, 11],
		[pat_list[10], 13.0, 11.2, 5, 11],
		[pat_list[11], 15.2, 12.6, 9, 12],
		[nurse, 17.2, 10.6, 8, 10],
		[vip_guest, 12.2, 12.0, 6, 12],
	]
	for item in concourse_starts:
		var ent: Dictionary = item[0]
		ent.x = float(item[1]); ent.y = float(item[2])
		if ent != vip_guest:
			ent.state = "seek" if not ent.has("skill") else "idle"
		sim.goTo(ent, int(item[3]), int(item[4]))
		var cp_w: CharPuppet = game.view.puppets.get(ent.id)
		if cp_w:
			var p0 := Vector3(ent.x + 0.5, 0.0, ent.y + 0.5)
			cp_w.position = p0; cp_w.nav_pos = p0; cp_w._prev_tgt = p0; cp_w.sep_off = Vector3.ZERO
			cp_w.rotation.y = atan2(float(item[3]) + 0.5 - p0.x, float(item[4]) + 0.5 - p0.z)
			ent.yaw = cp_w.rotation.y

	# Park unused extra patients off-camera so concourse stays readable and uncluttered
	mono_pat.x = 1.0; mono_pat.y = 18.0
	orderly.x = 10.2; orderly.y = 10.6; orderly.state = "idle"; sim.goTo(orderly, 18, 10)
	handyman.x = 7.2; handyman.y = 10.6; handyman.state = "idle"
	sim.S.litter.clear()
	sim.S.litter.append({"x": 9, "y": 10})
	for cl_s in [orderly, handyman]:
		var cp_c: CharPuppet = game.view.puppets.get(cl_s.id)
		if cp_c:
			var pc := Vector3(float(cl_s.x) + 0.5, 0.0, float(cl_s.y) + 0.5)
			cp_c.position = pc; cp_c.nav_pos = pc; cp_c._prev_tgt = pc; cp_c.sep_off = Vector3.ZERO

	game.cam.dir = Vector3(1.0, 1.06, 1.0).normalized()
	game.cam.map_size = Vector2(sim.S.w, sim.S.h)
	game.cam.focus = Vector3(12.4, 0.38, 10.3)
	game.cam.zoom = 11.8
	game.cam.apply()

	game.view.sync(0.0)
	if can_render:
		await RenderingServer.frame_post_draw

	for f in total_frames:
		sim.update(dt)
		game.view.sync(dt)
		if can_render:
			await RenderingServer.frame_post_draw
			if not out_dir.is_empty():
				root.get_texture().get_image().save_png("%s/frame_%04d.png" % [out_dir, f])

	print("FULL_CAST_OK failures=", failures, " total_characters_verified=20")
	quit(0 if failures == 0 else 1)

func _render_full_lineup(game: GameMain, staff_row: Array, pat_row: Array[Dictionary], path: String) -> void:
	var saved_bg: Color = game.env.environment.background_color
	var saved_tm: int = game.env.environment.tonemap_mode
	var saved_exp: float = game.env.environment.tonemap_exposure
	var saved_adj: bool = game.env.environment.adjustment_enabled
	var saved_glow: bool = game.env.environment.glow_enabled
	var saved_sun: float = game.sun.light_energy

	game.view.hide()
	var stage := Node3D.new()
	game.add_child(stage)
	game.env.environment.background_color = Color("#a8afa4")
	game.env.environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	game.env.environment.tonemap_exposure = 0.94
	game.env.environment.adjustment_enabled = false
	game.env.environment.glow_enabled = false
	game.sun.light_energy = 0.76

	var ground := Geo.box(stage, Vector3(20, 0.2, 12), Geo.mat(Color("#aeb5aa"), 0.94), Vector3(6.0, -0.10, 4.0), 0)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var riser := Geo.box(stage, Vector3(14.6, 0.34, 1.45), Geo.mat(Color("#9ea69a"), 0.94), Vector3(6.0, 0.17, 2.75), 0.02)
	riser.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Back row on riser: 7 Staff Roles + VIP Guest (8 figures)
	for i in staff_row.size():
		var ent: Dictionary = staff_row[i]
		var is_st: bool = not ent.get("vip", false)
		var puppet := game.view._make_puppet(ent, is_st)
		puppet.reparent(stage)
		puppet.position = Vector3(1.65 + i * 1.24, 0.34, 2.75)
		puppet.rotation.y = 0.14 if i % 2 == 0 else -0.14
		if puppet.badge: puppet.badge.hide()
		var fake := ent.duplicate()
		fake.x = puppet.position.x - 0.5; fake.y = puppet.position.z - 0.5
		fake.yaw = puppet.rotation.y; fake.state = "idle"; fake.path = []; fake.v = 0.0
		for _s in 10:
			puppet.sync(game.sim, fake, 0.06, null)
		puppet._narrow_legs()
		puppet.position.y = 0.34

	# Front row: All 12 Approved Semi-Realistic Patients (healthy recovered look so outfits & faces shine clearly)
	for i in pat_row.size():
		var p_copy: Dictionary = pat_row[i].duplicate()
		p_copy.healed = true
		var puppet := game.view._make_puppet(p_copy, false)
		puppet.reparent(stage)
		puppet.position = Vector3(0.55 + i * 0.99, 0.0, 4.35)
		puppet.rotation.y = 0.16 if i % 2 == 0 else -0.16
		if puppet.badge: puppet.badge.hide()
		var fake := p_copy.duplicate()
		fake.x = puppet.position.x - 0.5; fake.y = puppet.position.z - 0.5
		fake.yaw = puppet.rotation.y; fake.state = "idle"; fake.path = []; fake.v = 0.0
		for _s in 10:
			puppet.sync(game.sim, fake, 0.06, null)
		puppet._narrow_legs()

	game.cam.dir = Vector3(0, 0.22, 1.0).normalized()
	game.cam.focus = Vector3(6.0, 1.06, 3.7)
	game.cam.zoom = 12.8
	game.cam.apply()
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(path) == OK, "full cast lineup saved")

	stage.queue_free()
	game.view.show()
	game.env.environment.background_color = saved_bg
	game.env.environment.tonemap_mode = saved_tm
	game.env.environment.tonemap_exposure = saved_exp
	game.env.environment.adjustment_enabled = saved_adj
	game.env.environment.glow_enabled = saved_glow
	game.sun.light_energy = saved_sun
