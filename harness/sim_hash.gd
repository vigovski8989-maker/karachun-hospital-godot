# Sim determinism gate: the same seed must give the same state, bit for bit.
#   godot --headless --path . -s res://harness/sim_hash.gd -- --lv=1,5 --days=40 --mode=test,frame [--nomissions]
# mode test  = speed 4, sim.step(0.05) (the harness path: 0.05 s updates)
# mode frame = speed 4, sim.step(1/60 * GAME_PACE) (the game's per-frame path: one 0.037 s update per frame)
# mode fixed = speed 4, the game's frame time through SimClock.advance with SimClock.fixed (whole 0.05 s updates from
#   an accumulator); AutoPlayer every 120 updates, so it must print the same md5 as mode fixedref
# mode fixedref = speed 4, sim.step(0.05 / 4): exactly one update(0.05) per call, AutoPlayer every 120 calls
# --corners=old = the sim before the corner arcs (SimBody.smooth_corners off)
# Prints one HASH line per level and mode: md5 of save_json at full float precision. A sim change that is meant to
# keep behaviour must leave every hash unchanged; run the unmodified sim twice first to see the gate is stable.
extends SceneTree

const FRAME_STEP := 1.0 / 60.0 * 0.56   # game_main.GAME_PACE

func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv = a.substr(2).split("=")
			args[kv[0]] = kv[1]
	Sim.smooth_corners = args.get("corners", "") != "old"
	var lvs: Array = []
	for s in str(args.get("lv", "1,5")).split(","): lvs.append(int(s) - 1)
	var days := int(args.get("days", "40"))
	var modes: PackedStringArray = str(args.get("mode", "test,frame")).split(",")
	var missions := not OS.get_cmdline_user_args().has("--nomissions")
	for lv in lvs:
		for mode in modes:
			var t0 := Time.get_ticks_msec()
			var r := run(lv, days, mode, missions)
			print("HASH lv=", lv + 1, " mode=", mode, " day=", r.day, " updates=", r.updates, " cured=", r.cured, " pats=", r.pats,
				" md5=", r.md5, "  (", (Time.get_ticks_msec() - t0) / 1000.0, " s)")
	quit()

static func run(lv: int, days: int, mode: String, missions: bool, sim = null) -> Dictionary:
	if sim == null: sim = Sim.new()
	seed(7 + lv)
	sim.rng.seed = 7919 + lv * 104729
	sim.load_data()
	sim.newGame(lv)
	if missions: LevelMissions.enable(sim)
	var ap := AutoPlayer.new(sim)
	var step := 0.05 if mode == "test" else (0.05 / 4.0 if mode == "fixedref" else FRAME_STEP)
	var n := 0
	var updates := 0
	if mode == "fixed":
		var clock := SimClock.new()
		var was := SimClock.fixed
		SimClock.fixed = true
		var next_tick := 120
		while sim.S.day < days and not sim.S.won and not sim.S.lost:
			sim.speed = 4
			clock.advance(sim, FRAME_STEP * 4.0)
			if clock.updates >= next_tick:
				ap.tick()
				next_tick += 120
		SimClock.fixed = was
		updates = clock.updates
	else:
		var every := 120 if mode == "fixedref" else 30
		while sim.S.day < days and not sim.S.won and not sim.S.lost:
			sim.speed = 4
			sim.step(step)
			n += 1
			if n % every == 0: ap.tick()
		updates = n
	return {"day": sim.S.day, "updates": updates, "cured": sim.S.cured, "pats": sim.S.pats.size(), "md5": state_md5(sim)}

static func state_md5(sim) -> String:
	return (JSON.stringify(sim.S, "", true, true) + "|" + str(sim.msgs.size())).md5_text()
