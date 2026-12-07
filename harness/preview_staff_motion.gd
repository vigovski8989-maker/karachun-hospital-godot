# Render a studio lineup of all 5 reconstructed hospital staff roles + a 5-second (150 frames @ 30 FPS)
# in-game showcase of the full staff working together (Receptionist, Nurse, Therapist, Orderly, Handyman).
extends "res://harness/check_expansion.gd"

func _run() -> void:
	var out_dir := ""
	var lineup_path := ""
	var total_frames := 150
	var fps := 30.0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--frames-dir="): out_dir = arg.substr(13)
		elif arg.begins_with("--lineup="): lineup_path = arg.substr(9)
		elif arg.begins_with("--frames="): total_frames = int(arg.substr(9))
	if not out_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(out_dir)

	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.sim = fresh(0)
	game.view.sim = game.sim
	game.hud.hide()
	game.set_gfx("high", false)
	game.sun.directional_shadow_max_distance = 24.0
	game.sun.shadow_bias = 0.012
	game.sun.shadow_normal_bias = 0.45

	var sim := game.sim
	# Reception (6x4 with walls -> 5x3 min + 2 = 7x5) at left, GP (6x5) at right
	var rec_g := {"type": "reception", "x": 4, "y": 6, "w": 7, "h": 5, "side": 0}
	check(sim.buildRoom(rec_g) == null, "reception built")
	var rec_room: Dictionary = sim.rooms_of("reception")[0]
	var receptionist: Dictionary = assign(sim, rec_room, "receptionist")

	var gp_g := {"type": "gp", "x": 11, "y": 6, "w": 6, "h": 5, "side": 0}
	check(sim.buildRoom(gp_g) == null, "gp built")
	var gp_room: Dictionary = sim.rooms_of("gp")[0]
	var doctor: Dictionary = assign(sim, gp_room, "doctor")

	var pharm_g := {"type": "pharmacy", "x": 18, "y": 6, "w": 6, "h": 5, "side": 0}
	check(sim.buildRoom(pharm_g) == null, "pharmacy built")
	var pharm_room: Dictionary = sim.rooms_of("pharmacy")[0]
	var nurse: Dictionary = assign(sim, pharm_room, "nurse")

	var orderly: Dictionary = sim.hire("orderly", 0)
	var handyman: Dictionary = sim.hire("handyman", 0)

	# Verify all 5 custom reconstructed surfaces load cleanly on the 65-bone rig
	game.view.reset_level()
	game.view.audit_all = true
	game.view.sync(0.0)
	var expected := {
		doctor.id: "TherapistReferenceSurface",
		nurse.id: "NurseReferenceSurface",
		receptionist.id: "ReceptionistReferenceSurface",
		orderly.id: "OrderlyReferenceSurface",
		handyman.id: "HandymanReferenceSurface",
	}
	for sid in expected:
		var p: CharPuppet = game.view.puppets.get(sid)
		var surf_name: String = expected[sid]
		var mi := p.model.find_child(surf_name, true, false) as MeshInstance3D if p else null
		check(mi != null and mi.skin != null and p.skel.get_bone_count() == 65,
			"staff surface %s is rigged on 65 bones" % surf_name)

	# 1. Optional studio lineup portrait of all 5 staff roles
	if not lineup_path.is_empty():
		await _render_lineup(game, [doctor, nurse, receptionist, orderly, handyman], lineup_path)

	# 2. Stage active 5-second foyer & corridor scene
	var rec_door: Dictionary = sim.doorOut(rec_room)
	var pat_rec: Dictionary = sim.spawnPatient()
	pat_rec.dis = "pocketwinter"
	pat_rec.need = "reception"
	pat_rec.wcDone = true
	pat_rec.x = float(rec_door.x)
	pat_rec.y = float(rec_door.y)

	var gp_door: Dictionary = sim.doorOut(gp_room)
	var pat_gp: Dictionary = sim.spawnPatient()
	pat_gp.dis = "pixel"
	pat_gp.need = "gp"
	pat_gp.known = false
	pat_gp.wcDone = true
	pat_gp.x = float(gp_door.x)
	pat_gp.y = float(gp_door.y)

	game.cam.dir = Vector3(1.0, 1.08, 1.0).normalized()
	game.cam.map_size = Vector2(sim.S.w, sim.S.h)
	game.cam.focus = Vector3(10.6, 0.35, 10.6)
	game.cam.zoom = 11.4
	game.cam.apply()

	var dt := 1.0 / fps
	for warm in 180:
		sim.update(dt)
		game.view.sync(dt)
		if pat_rec.state == "treat" and pat_gp.state == "treat":
			break

	# Place litter in front of Reception/GP so Handyman naturally mops it, while Nurse & Orderly cross the foyer
	sim.S.litter.append({"x": 9.5, "y": 11.5, "v": 1})
	sim.S.litter.append({"x": 10.6, "y": 11.8})
	handyman.x = 8.4
	handyman.y = 11.5
	handyman.state = "idle"
	handyman.cl = null
	handyman.task = null

	orderly.x = 5.6
	orderly.y = 12.1
	orderly.state = "idle"
	sim.goTo(orderly, 15, 12)

	nurse.x = 15.2
	nurse.y = 11.2
	nurse.state = "idle"
	sim.goTo(nurse, 6, 11)

	# Snap puppet visual positions to their staged corridor starts before frame 0
	for st_e in [handyman, orderly, nurse]:
		var pp: CharPuppet = game.view.puppets.get(st_e.id)
		if pp:
			var p0 := Vector3(float(st_e.x) + .5, 0, float(st_e.y) + .5)
			pp.position = p0; pp.nav_pos = p0; pp._prev_tgt = p0; pp.sep_off = Vector3.ZERO

	game.view.sync(0.0)
	await RenderingServer.frame_post_draw

	for f in total_frames:
		sim.update(dt)
		game.view.sync(dt)
		await RenderingServer.frame_post_draw
		if not out_dir.is_empty():
			root.get_texture().get_image().save_png("%s/frame_%04d.png" % [out_dir, f])

	print("STAFF_MOTION_OK failures=", failures, " frames=", total_frames)
	quit(0 if failures == 0 else 1)

func _render_lineup(game: GameMain, roles: Array[Dictionary], path: String) -> void:
	var saved_bg: Color = game.env.environment.background_color
	var saved_tm: int = game.env.environment.tonemap_mode
	var saved_exp: float = game.env.environment.tonemap_exposure
	var saved_adj: bool = game.env.environment.adjustment_enabled
	var saved_glow: bool = game.env.environment.glow_enabled
	var saved_sun: float = game.sun.light_energy

	game.view.hide()
	var stage := Node3D.new()
	game.add_child(stage)
	game.env.environment.background_color = Color("#b4bab0")
	game.env.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	game.env.environment.tonemap_exposure = 1.0
	game.env.environment.adjustment_enabled = false
	game.env.environment.glow_enabled = false
	game.sun.light_energy = 0.78

	var ground := Geo.box(stage, Vector3(12, .2, 8), Geo.mat(Color("#b6bcb2"), .92), Vector3(4, -.10, 4), 0)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	for i in roles.size():
		var puppet := game.view._make_puppet(roles[i], true)
		puppet.reparent(stage)
		puppet.position = Vector3(1.55 + i * 1.22, 0, 4.0)
		puppet.rotation.y = .18 if i % 2 == 0 else -.18
		var fake := roles[i].duplicate()
		fake.x = puppet.position.x - .5
		fake.y = puppet.position.z - .5
		fake.yaw = puppet.rotation.y
		fake.state = "idle"
		fake.path = []
		fake.v = 0.0
		for _step in 12:
			puppet.sync(game.sim, fake, 0.08, null)

	game.cam.dir = Vector3(0, .17, 1).normalized()
	game.cam.focus = Vector3(3.99, .94, 4.0)
	game.cam.zoom = 6.55
	game.cam.apply()
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(path) == OK, "staff lineup saved")

	stage.queue_free()
	game.view.show()
	game.env.environment.background_color = saved_bg
	game.env.environment.tonemap_mode = saved_tm
	game.env.environment.tonemap_exposure = saved_exp
	game.env.environment.adjustment_enabled = saved_adj
	game.env.environment.glow_enabled = saved_glow
	game.sun.light_energy = saved_sun
