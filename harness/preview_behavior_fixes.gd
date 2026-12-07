# Regression check + 5-second (150 frames @ 30 FPS) showcase of:
# 1) Seated GP doctor with hands visibly resting/gesturing above the desk in Sitting_Idle & Sitting_Talking.
# 2) Handyman and Orderly mopping corridor litter/puddles with a rigid two-handed mop and zero 180/360 spin.
extends "res://harness/check_expansion.gd"

func _point_line_dist(pt: Vector3, a: Vector3, dir_n: Vector3) -> float:
	var v := pt - a
	return (v - dir_n * v.dot(dir_n)).length()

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
	game.sun.shadow_bias = 0.011
	game.sun.shadow_normal_bias = 0.42

	var sim := game.sim
	var gp_g := {"type": "gp", "x": 8, "y": 5, "w": 6, "h": 5, "side": 0}
	check(sim.buildRoom(gp_g) == null, "gp office built")
	var gp_room: Dictionary = sim.rooms_of("gp")[0]
	var doctor: Dictionary = assign(sim, gp_room, "doctor")
	doctor.skill = 50

	var handyman: Dictionary = sim.hire("handyman", 0)
	var orderly: Dictionary = sim.hire("orderly", 0)

	game.view.reset_level()
	game.view.audit_all = true
	game.view.sync(0.0)

	var gp_door: Dictionary = sim.doorOut(gp_room)
	var pat_gp: Dictionary = sim.spawnPatient()
	pat_gp.dis = "pocketwinter"
	pat_gp.need = "gp"
	pat_gp.known = false
	pat_gp.wcDone = true
	pat_gp.x = float(gp_door.x)
	pat_gp.y = float(gp_door.y)

	# Close-medium framing: GP desk & doctor in upper-right, corridor mopping right in foreground-left
	game.cam.dir = Vector3(1.0, 1.04, 1.0).normalized()
	game.cam.map_size = Vector2(sim.S.w, sim.S.h)
	game.cam.focus = Vector3(10.65, 0.36, 10.15)
	game.cam.zoom = 6.65
	game.cam.apply()

	var dt := 1.0 / fps
	# Park cleaners off-stage while warming up the GP consultation until both doctor & patient are seated
	# and progress reaches ~0.30 (so the 5s window captures Sitting_Idle -> Sitting_Talking -> Sitting_Idle).
	handyman.x = 3.0; handyman.y = 14.0
	orderly.x = 4.0; orderly.y = 14.0
	for warm in 360:
		sim.update(dt)
		game.view.sync(dt)
		var doc_p: CharPuppet = game.view.puppets.get(doctor.id)
		var pat_p: CharPuppet = game.view.puppets.get(pat_gp.id)
		if pat_gp.state == "treat" and doc_p and pat_p and doc_p._seat_w >= 0.999 and pat_p._seat_w >= 0.999:
			if CharPuppet.procQ(pat_gp) >= 0.24:
				break

	# Stage corridor litter & puddle right outside the GP office so both Handyman & Orderly walk up and mop
	sim.S.litter.clear()
	sim.S.litter.append({"x": 9, "y": 11})
	sim.S.litter.append({"x": 10, "y": 11})
	sim.S.litter.append({"x": 11, "y": 11, "v": 1})

	handyman.x = 7.8; handyman.y = 10.6
	handyman.state = "idle"; handyman.task = null; handyman.cl = null; handyman.mop = false; handyman.path = []

	orderly.x = 12.4; orderly.y = 11.3
	orderly.state = "idle"; orderly.task = null; orderly.cl = null; orderly.mop = false; orderly.path = []

	for st_e in [handyman, orderly]:
		var pp: CharPuppet = game.view.puppets.get(st_e.id)
		if pp:
			var p0 := Vector3(float(st_e.x) + 0.5, 0.0, float(st_e.y) + 0.5)
			var goal_x := 9.5 if st_e == handyman else 11.5
			var goal_z := 11.5 if st_e == handyman else 11.5
			pp.position = p0; pp.nav_pos = p0; pp._prev_tgt = p0; pp.sep_off = Vector3.ZERO
			pp.rotation.y = atan2(goal_x - p0.x, goal_z - p0.z)
			st_e.yaw = pp.rotation.y

	var can_render := DisplayServer.get_name() != "headless"
	game.view.sync(0.0)
	if can_render:
		await RenderingServer.frame_post_draw

	var doc_saw_idle := false
	var doc_saw_talk := false
	var min_doc_hand_y := 99.0
	var mop_frames := {handyman.id: 0, orderly.id: 0}
	var prev_mop_yaw := {}
	var mop_yaw_travel := {handyman.id: 0.0, orderly.id: 0.0}
	var prev_mop_face := {}
	var max_grip_dist := 0.0
	var max_mop_head_y := 0.0

	for f in total_frames:
		sim.update(dt)
		game.view.sync(dt)
		if can_render:
			await RenderingServer.frame_post_draw

		var doc_v: CharPuppet = game.view.puppets.get(doctor.id)
		if doc_v and doc_v._seat_w >= 0.99:
			if doc_v.cur == doc_v.anim_name("Sitting_Idle"): doc_saw_idle = true
			if doc_v.cur == doc_v.anim_name("Sitting_Talking"): doc_saw_talk = true
			var hl := doc_v.hand_world("hand_l")
			var hr := doc_v.hand_world("hand_r")
			min_doc_hand_y = minf(min_doc_hand_y, minf(hl.y, hr.y))

		for cl_e in [handyman, orderly]:
			var cp: CharPuppet = game.view.puppets.get(cl_e.id)
			if cp and cp.mop_node and cp.mop_node.visible:
				mop_frames[cl_e.id] += 1
				max_mop_head_y = maxf(max_mop_head_y, cp.mop_node.global_position.y)
				if prev_mop_face.get(cl_e.id, Vector3.INF) != cp.mop_face:
					prev_mop_face[cl_e.id] = cp.mop_face
					prev_mop_yaw[cl_e.id] = cp.rotation.y
					mop_yaw_travel[cl_e.id] = 0.0
				else:
					var dyaw := absf(Sim.angd(cp.rotation.y, float(prev_mop_yaw[cl_e.id])))
					mop_yaw_travel[cl_e.id] = float(mop_yaw_travel[cl_e.id]) + dyaw
					prev_mop_yaw[cl_e.id] = cp.rotation.y
					check(float(mop_yaw_travel[cl_e.id]) < 0.95,
						"%s does not spin while mopping (travel=%.2f)" % [cl_e.type, mop_yaw_travel[cl_e.id]])
				var s0 := cp.mop_shaft_piv.global_position
				var dir_u := cp.mop_shaft_piv.global_basis.y.normalized()
				var palm_l := cp.hand_world("hand_l").lerp(cp.hand_world("middle_03_l"), 0.48)
				var palm_r := cp.hand_world("hand_r").lerp(cp.hand_world("middle_03_r"), 0.48)
				var dl := _point_line_dist(palm_l, s0, dir_u)
				var dr := _point_line_dist(palm_r, s0, dir_u)
				max_grip_dist = maxf(max_grip_dist, maxf(dl, dr))
			else:
				prev_mop_face.erase(cl_e.id)

		if can_render and not out_dir.is_empty():
			root.get_texture().get_image().save_png("%s/frame_%04d.png" % [out_dir, f])

	check(doc_saw_idle and doc_saw_talk, "doctor showed both Sitting_Idle and Sitting_Talking")
	check(min_doc_hand_y >= 0.775, "doctor hands stayed above desk/coat (min_y=%.3f)" % min_doc_hand_y)
	check(mop_frames[handyman.id] >= 20, "handyman mopped visibly (%d frames)" % mop_frames[handyman.id])
	check(mop_frames[orderly.id] >= 20, "orderly mopped visibly (%d frames)" % mop_frames[orderly.id])
	check(max_mop_head_y < 0.020, "mop head stayed pressed on floor (max_y=%.3f)" % max_mop_head_y)
	check(max_grip_dist < 0.105, "both cleaner palms wrapped the rigid mop shaft (max_d=%.3f)" % max_grip_dist)

	print("BEHAVIOR_FIXES_CHECK failures=", failures,
		" min_doc_hand_y=", snappedf(min_doc_hand_y, 0.001),
		" mop_frames=", mop_frames,
		" max_grip_dist=", snappedf(max_grip_dist, 0.001))
	quit(0 if failures == 0 else 1)
