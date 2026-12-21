# Level outcomes by sim update size, for the fixed-step decision (docs/План графики и плавности.md, 3.2).
#   godot --headless --path . -s res://harness/step_outcomes.gd -- --lv=1 --seed=1 --mode=fixed [--days=500]
# mode fixed  = SimClock.fixed: whole 0.05 s updates (what the game does with the setting on, at any speed and FPS)
# mode frame4 = the game today at 60 FPS on x4: one 0.0373 s update per frame
# mode frame2 = the same on x2: one 0.0187 s update per frame
# All modes go through SimClock.advance with the game's per-frame game time; AutoPlayer acts every 4 game seconds in
# every mode, so only the update size differs. Prints one OUTCOME line.
extends SceneTree

const FRAME_GAME := 1.0 / 60.0 * 0.56   # game seconds per frame on x1 (game_main.GAME_PACE)

func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv = a.substr(2).split("=")
			args[kv[0]] = kv[1]
	Sim.smooth_corners = args.get("corners", "") != "old"   # --corners=old: stop and turn on every corner
	var lv := int(args.get("lv", "1")) - 1
	var sd := int(args.get("seed", "1"))
	var mode := str(args.get("mode", "fixed"))
	var maxd := int(args.get("days", "500"))
	var sim = Sim.new()
	sim.rng.seed = sd * 7919 + lv * 104729
	seed(sd * 31 + lv)
	sim.load_data()
	sim.newGame(lv)
	LevelMissions.enable(sim)
	var ap := AutoPlayer.new(sim)
	var clock := SimClock.new()
	SimClock.fixed = mode == "fixed"
	var spd := 2 if mode == "frame2" else 4
	var t0 := Time.get_ticks_msec()
	var next_ap := 4.0
	var frames := 0
	while not sim.S.won and not sim.S.lost and sim.S.day < maxd:
		sim.speed = spd
		clock.advance(sim, FRAME_GAME * float(spd))
		frames += 1
		if float(sim.S.t) >= next_ap:
			ap.tick()
			next_ap += 4.0
	print("OUTCOME lv=", lv + 1, " seed=", sd, " mode=", mode, " won=", sim.S.won, " lost=", sim.S.lost, " day=", sim.S.day,
		" cured=", sim.S.cured, " deaths=", sim.S.deaths, " rep=", int(sim.S.rep), " net=", int(sim.netCash()),
		" val=", int(sim.hospValue()), " pats=", sim.S.pats.size(), " staff=", sim.S.staff.size(), " rooms=", sim.S.rooms.size(),
		" frames=", frames, " wall_s=", (Time.get_ticks_msec() - t0) / 1000.0)
	quit()
