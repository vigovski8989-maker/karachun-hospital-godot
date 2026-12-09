# CPU profile of Sim.update by hook (plan 3.1). A subclass of Sim wraps the hooks of the patch chain with timers,
# so the game code is untouched. Inclusive and self time per hook, p50/p95/max per update, the worst updates.
#   godot --headless --path . -s res://harness/sim_profile.gd -- --lv=6 --days=80 --frames=600 --speed=1
# --speed=N     sim speed while measuring (the game: one update of 1/60 * 0.56 * N s per frame)
# --leaves=1    also wrap hot small functions (walk, roomAt, doorOut...): call counts; wrapper cost inflates times
# --helpers=1   also wrap mid-level helpers (patRate, eff, room_by_id, can_work_post, v42OwnFree...)
# --plain=1     no wrappers: total time and state hash only, to check the profiler's overhead and that it changes nothing
# --nomissions  without LevelMissions (real play enables them; perf_probe's start_level(5, false) does not)
extends SceneTree

const FRAME_STEP := 1.0 / 60.0 * 0.56   # game_main.GAME_PACE
const SimHash = preload("res://harness/sim_hash.gd")

class Prof:
	var on := false
	var calls := {}
	var incl := {}
	var self_t := {}
	var cur := {}     # self time of the current update, by hook
	var st := []      # [name, start_us, child_us]
	func b(n: String) -> void:
		if on: st.append([n, Time.get_ticks_usec(), 0])
	func e() -> void:
		if not on or st.is_empty(): return
		var f: Array = st.pop_back()
		var d: int = Time.get_ticks_usec() - f[1]
		var n: String = f[0]
		calls[n] = calls.get(n, 0) + 1
		incl[n] = incl.get(n, 0) + d
		var s: int = d - f[2]
		self_t[n] = self_t.get(n, 0) + s
		cur[n] = cur.get(n, 0) + s
		if not st.is_empty(): st[-1][2] += d

class ProfSim extends Sim:
	var P := Prof.new()
	func update(dt: float) -> void: P.b("update"); super.update(dt); P.e()
	func updPatient(p, dt: float) -> void: P.b("updPatient"); super.updPatient(p, dt); P.e()
	func updStaff(s, dt: float) -> void: P.b("updStaff"); super.updStaff(s, dt); P.e()
	func tickVs(e, dt: float) -> void: P.b("tickVs"); super.tickVs(e, dt); P.e()
	func tickDoors(dt: float) -> void: P.b("tickDoors"); super.tickDoors(dt); P.e()
	func mechTick(dt: float) -> void: P.b("mechTick"); super.mechTick(dt); P.e()
	func checkEnd() -> void: P.b("checkEnd"); super.checkEnd(); P.e()
	func body_tick(e, dt: float) -> void: P.b("body_tick"); super.body_tick(e, dt); P.e()
	func onDay() -> void: P.b("onDay"); super.onDay(); P.e()
	func spawnPatient() -> Variant: P.b("spawnPatient"); var r = super.spawnPatient(); P.e(); return r
	func path(sx, sy, tx, ty, avoid := Rect2i()) -> Variant: P.b("path"); var r = super.path(sx, sy, tx, ty, avoid); P.e(); return r
	func waitSpot(r, p) -> Dictionary: P.b("waitSpot"); var v = super.waitSpot(r, p); P.e(); return v
	func _pat_seek(p, dt: float) -> void: P.b("_pat_seek"); super._pat_seek(p, dt); P.e()
	func _pat_queue(p, dt: float) -> void: P.b("_pat_queue"); super._pat_queue(p, dt); P.e()
	func _call_patient(p, room) -> bool: P.b("_call_patient"); var v = super._call_patient(p, room); P.e(); return v
	func _advance_waiting(p, room, dt: float) -> bool: P.b("_advance_waiting"); var v = super._advance_waiting(p, room, dt); P.e(); return v
	func updHandy(s, dt: float) -> void: P.b("updHandy"); super.updHandy(s, dt); P.e()
	func may_admit_walk_in() -> bool: P.b("may_admit_walk_in"); var v = super.may_admit_walk_in(); P.e(); return v
	func v18Rebalance() -> void: P.b("v18Rebalance"); super.v18Rebalance(); P.e()
	func finish(p, r, s) -> void: P.b("finish"); super.finish(p, r, s); P.e()
	func _available_bench(p, origin, max_dist: float) -> Dictionary: P.b("_available_bench"); var v = super._available_bench(p, origin, max_dist); P.e(); return v
	func comfortAt(x, y) -> float: P.b("comfortAt"); var v = super.comfortAt(x, y); P.e(); return v
	func _index_walkers() -> bool: P.b("_index_walkers"); var v = super._index_walkers(); P.e(); return v
	func _refresh_walker(e) -> void: P.b("_refresh_walker"); super._refresh_walker(e); P.e()
	func goTo(e, x, y) -> bool: P.b("goTo"); var v = super.goTo(e, x, y); P.e(); return v
	func move(e, dt: float, sp := 2.2) -> bool: P.b("move"); var v = super.move(e, dt, sp); P.e(); return v

class ProfSimLeaves extends ProfSim:
	func walk(x, y) -> bool: P.b("walk"); var v = super.walk(x, y); P.e(); return v
	func walk0(x, y) -> bool: P.b("walk0"); var v = super.walk0(x, y); P.e(); return v
	func roomAt(x, y) -> Variant: P.b("roomAt"); var v = super.roomAt(x, y); P.e(); return v
	func doorOut(r) -> Dictionary: P.b("doorOut"); var v = super.doorOut(r); P.e(); return v
	func staffReady(r) -> bool: P.b("staffReady"); var v = super.staffReady(r); P.e(); return v
	func task_taken(o) -> bool: P.b("task_taken"); var v = super.task_taken(o); P.e(); return v

class ProfSimHelpers extends ProfSim:
	func patRate(p, c, dt) -> float: P.b("patRate"); var v = super.patRate(p, c, dt); P.e(); return v
	func icuOn() -> bool: P.b("icuOn"); var v = super.icuOn(); P.e(); return v
	func eff(s) -> float: P.b("eff"); var v = super.eff(s); P.e(); return v
	func treatment_staff(room): P.b("treatment_staff"); var v = super.treatment_staff(room); P.e(); return v
	func room_by_id(id) -> Variant: P.b("room_by_id"); var v = super.room_by_id(id); P.e(); return v
	func staff_by_id(id) -> Variant: P.b("staff_by_id"); var v = super.staff_by_id(id); P.e(); return v
	func pat_by_id(id) -> Variant: P.b("pat_by_id"); var v = super.pat_by_id(id); P.e(); return v
	func first_room(t: String) -> Variant: P.b("first_room"); var v = super.first_room(t); P.e(); return v
	func rooms_of(t: String) -> Array: P.b("rooms_of"); var v = super.rooms_of(t); P.e(); return v
	func patient_rooms(p) -> Array: P.b("patient_rooms"); var v = super.patient_rooms(p); P.e(); return v
	func spotStaff(r) -> Dictionary: P.b("spotStaff"); var v = super.spotStaff(r); P.e(); return v
	func spotPatient(r) -> Dictionary: P.b("spotPatient"); var v = super.spotPatient(r); P.e(); return v
	func takeSeat(e, sp) -> void: P.b("takeSeat"); super.takeSeat(e, sp); P.e()
	func leaveSeat(e) -> void: P.b("leaveSeat"); super.leaveSeat(e); P.e()
	func clearSeat(e) -> void: P.b("clearSeat"); super.clearSeat(e); P.e()
	func seatT(pose, def: float) -> float: P.b("seatT"); var v = super.seatT(pose, def); P.e(); return v
	func r_dur(p) -> float: P.b("r_dur"); var v = super.r_dur(p); P.e(); return v
	func staff_at_work_spot(s, room, spot: Dictionary) -> bool: P.b("staff_at_work_spot"); var v = super.staff_at_work_spot(s, room, spot); P.e(); return v
	func may_take_break(s, post, threshold: float) -> bool: P.b("may_take_break"); var v = super.may_take_break(s, post, threshold); P.e(); return v
	func restSpot(sr, me) -> Dictionary: P.b("restSpot"); var v = super.restSpot(sr, me); P.e(); return v
	func handOver(s, r) -> void: P.b("handOver"); super.handOver(s, r); P.e()
	func can_work_post(s: Dictionary, post: Dictionary, role := "") -> bool: P.b("can_work_post"); var v = super.can_work_post(s, post, role); P.e(); return v
	func roomItem(sp, k) -> Variant: P.b("roomItem"); var v = super.roomItem(sp, k); P.e(); return v
	func rCap(r) -> float: P.b("rCap"); var v = super.rCap(r); P.e(); return v
	func v24Spd(c) -> float: P.b("v24Spd"); var v = super.v24Spd(c); P.e(); return v
	func staff_engaged(s) -> bool: P.b("staff_engaged"); var v = super.staff_engaged(s); P.e(); return v
	func patLeave(p) -> void: P.b("patLeave"); super.patLeave(p); P.e()
	func canCover(s, t) -> bool: P.b("canCover"); var v = super.canCover(s, t); P.e(); return v
	func v17Init() -> void: P.b("v17Init"); super.v17Init(); P.e()
	func releaseBench(e) -> void: P.b("releaseBench"); super.releaseBench(e); P.e()
	func resDone() -> bool: P.b("resDone"); var v = super.resDone(); P.e(); return v
	func litter_has(o) -> bool: P.b("litter_has"); var v = super.litter_has(o); P.e(); return v
	func items_has(o) -> bool: P.b("items_has"); var v = super.items_has(o); P.e(); return v
	func v42Claimed(o, me) -> bool: P.b("v42Claimed"); var v = super.v42Claimed(o, me); P.e(); return v
	func v42OnFurn(x, y) -> Variant: P.b("v42OnFurn"); var v = super.v42OnFurn(x, y); P.e(); return v
	func staff_work_spot_open(spot: Dictionary) -> bool: P.b("staff_work_spot_open"); var v = super.staff_work_spot_open(spot); P.e(); return v
	func cureChance(p, s = null) -> float: P.b("cureChance"); var v = super.cureChance(p, s); P.e(); return v
	func diagRooms() -> Array: P.b("diagRooms"); var v = super.diagRooms(); P.e(); return v
	func queue_len_of(t: String) -> int: P.b("queue_len_of"); var v = super.queue_len_of(t); P.e(); return v
	func body_init(e) -> void: P.b("body_init"); super.body_init(e); P.e()
	func _dz_queue(p, dt: float) -> bool: P.b("_dz_queue"); var v = super._dz_queue(p, dt); P.e(); return v
	func v42OwnFree(s) -> Variant: P.b("v42OwnFree"); var v = super.v42OwnFree(s); P.e(); return v
	func v42FindJob(s) -> Variant: P.b("v42FindJob"); var v = super.v42FindJob(s); P.e(); return v

func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv = a.substr(2).split("=")
			args[kv[0]] = kv[1]
	var lv := int(args.get("lv", "6")) - 1
	var days := int(args.get("days", "80"))
	var frames := int(args.get("frames", "600"))
	var spd := float(args.get("speed", "1"))
	var plain := args.has("plain")
	var sim = Sim.new() if plain else (ProfSimLeaves.new() if args.has("leaves") else (ProfSimHelpers.new() if args.has("helpers") else ProfSim.new()))
	# same warm-up as the determinism gate (mode test): AutoPlayer builds the hospital up to the given day
	var t0 := Time.get_ticks_msec()
	var r: Dictionary = SimHash.run(lv, days, "test", not OS.get_cmdline_user_args().has("--nomissions"), sim)
	print("WARMUP lv=", lv + 1, " day=", r.day, " pats=", sim.S.pats.size(), " staff=", sim.S.staff.size(), " rooms=", sim.S.rooms.size(),
		" md5=", r.md5, " (", (Time.get_ticks_msec() - t0) / 1000.0, " s)")
	var per := []
	var worst := []   # [ms, {hook: self us}]
	var TP = load("res://scripts/sim/_tprof.gd") if ResourceLoader.exists("res://scripts/sim/_tprof.gd") else null   # temporary section timers
	if TP: TP.t.clear(); TP.n.clear()
	if not plain: sim.P.on = true
	for f in frames:
		sim.speed = spd
		if not plain: sim.P.cur = {}
		var a := Time.get_ticks_usec()
		sim.step(FRAME_STEP)
		var ms := (Time.get_ticks_usec() - a) / 1000.0
		per.append(ms)
		if not plain:
			worst.append([ms, sim.P.cur])
			worst.sort_custom(func(x, y): return x[0] > y[0])
			if worst.size() > 4: worst.resize(4)
	if not plain: sim.P.on = false
	var srt := per.duplicate()
	srt.sort()
	var tot := 0.0
	for v in per: tot += v
	print("FRAMES ", frames, " speed ", spd, " day ", sim.S.day, " pats ", sim.S.pats.size(), " staff ", sim.S.staff.size(),
		"  sim.step ms: avg %.2f  p50 %.2f  p95 %.2f  max %.2f" % [tot / frames, srt[frames / 2], srt[int(frames * .95)], srt[-1]])
	print("END md5=", SimHash.state_md5(sim))
	if plain:
		quit(); return
	var P: Prof = sim.P
	var names: Array = P.incl.keys()
	names.sort_custom(func(x, y): return P.self_t[x] > P.self_t[y])
	print("  %-18s %8s %10s %10s %9s" % ["hook", "calls", "incl ms/f", "self ms/f", "self %"])
	var self_sum := 0
	for n in names: self_sum += P.self_t[n]
	for n in names:
		print("  %-18s %8d %10.3f %10.3f %8.1f%%" % [n, P.calls[n], P.incl[n] / 1000.0 / frames, P.self_t[n] / 1000.0 / frames, 100.0 * P.self_t[n] / maxf(1, self_sum)])
	if TP:
		var tk: Array = TP.t.keys()
		tk.sort_custom(func(x, y): return TP.t[x] > TP.t[y])
		for k in tk: print("  section %-40s %8d calls %8.3f ms/f" % [k, TP.n[k], TP.t[k] / 1000.0 / frames])
	for w in worst:
		var ks: Array = w[1].keys()
		ks.sort_custom(func(x, y): return w[1][x] > w[1][y])
		var parts := []
		for k in ks.slice(0, 6): parts.append("%s %.2f" % [k, w[1][k] / 1000.0])
		print("  worst update %.2f ms: %s" % [w[0], ", ".join(parts)])
	quit()
