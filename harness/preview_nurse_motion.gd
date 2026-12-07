# Render a 5-second (150 frames @ 30 FPS) close-up in-game showcase of the reconstructed nurse:
# simultaneously shows:
# 1) Lab (left): nurse walks round the counter, draws blood (2-bone IK + tube), and walks back
# 2) Staffroom (right): nurse walks into the lounge, turns, and sits down on the sofa
# 3) Corridor (front): nurse walks briskly carrying the stainless-steel kidney tray with vials
extends "res://harness/check_expansion.gd"

func _run() -> void:
	var out_dir := ""
	var total_frames := 150
	var fps := 30.0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--frames-dir="): out_dir = arg.substr(13)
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
	game.sun.directional_shadow_max_distance = 22.0
	game.sun.shadow_bias = 0.012
	game.sun.shadow_normal_bias = 0.45

	var sim := game.sim
	var lab_g := {"type": "lab", "x": 4, "y": 6, "w": 5, "h": 5, "side": 0}
	check(sim.buildRoom(lab_g) == null, "lab built")
	var lab_room: Dictionary = sim.rooms_of("lab")[0]
	var nurse_lab: Dictionary = assign(sim, lab_room, "nurse")

	var sr_g := {"type": "staffroom", "x": 9, "y": 6, "w": 5, "h": 5, "side": 0}
	check(sim.buildRoom(sr_g) == null, "staffroom built")
	var sr_room: Dictionary = sim.rooms_of("staffroom")[0]

	var pharm_g := {"type": "pharmacy", "x": 15, "y": 6, "w": 6, "h": 5, "side": 0}
	check(sim.buildRoom(pharm_g) == null, "pharmacy built")
	var pharm_room: Dictionary = sim.rooms_of("pharmacy")[0]

	var lab_door: Dictionary = sim.doorOut(lab_room)
	var pat: Dictionary = sim.spawnPatient()
	pat.dis = "pixel"
	pat.need = "lab"
	pat.wcDone = true
	pat.x = float(lab_door.x)
	pat.y = float(lab_door.y)

	game.view.reset_level()
	game.cam.map_size = Vector2(sim.S.w, sim.S.h)
	game.cam.focus = Vector3(8.9, 0.50, 9.15)
	game.cam.zoom = 8.2
	game.cam.apply()
	game.view.audit_all = true
	game.view.sync(0.0)

	var dt := 1.0 / fps
	for warm in 240:
		sim.update(dt)
		game.view.sync(dt)
		if pat.state == "treat":
			break

	# Nurse #2 enters the staffroom doorway and walks over to sit on the sofa
	var nurse_rest: Dictionary = sim.hire("nurse", 0)
	nurse_rest.x = float(sr_room.door.x)
	nurse_rest.y = float(sr_room.door.y)
	nurse_rest.fat = 95.0
	var rest_spot: Dictionary = sim.restSpot(sr_room, nurse_rest)
	sim.goTo(nurse_rest, rest_spot.x, rest_spot.y)
	nurse_rest.state = "torest"

	# Nurse #3 walks along the front corridor carrying her stainless-steel kidney tray
	var nurse_walk: Dictionary = sim.hire("nurse", 0)
	nurse_walk.room = pharm_room.id
	pharm_room.staff = nurse_walk.id
	nurse_walk.x = 5.2
	nurse_walk.y = 11.2
	nurse_walk.state = "idle"
	sim.goTo(nurse_walk, 14, 11)

	game.view.sync(0.0)
	await RenderingServer.frame_post_draw

	for f in total_frames:
		sim.update(dt)
		game.view.sync(dt)
		var pl: CharPuppet = game.view.puppets.get(nurse_lab.id)
		if pl:
			var target_focus := Vector3(lerpf(8.9, pl.position.x + 2.0, 0.25), 0.50, 9.15)
			game.cam.focus = game.cam.focus.lerp(target_focus, 0.08)
			game.cam.apply()
		await RenderingServer.frame_post_draw
		if not out_dir.is_empty():
			var img := root.get_texture().get_image()
			img.save_png("%s/frame_%04d.png" % [out_dir, f])

	print("NURSE_MOTION_OK frames=", total_frames, " lab_pat=", pat.state, " rest=", nurse_rest.state, " walk_x=", snappedf(nurse_walk.x, .1))
	quit(0)
