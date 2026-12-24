extends SceneTree
# Motion reels for docs/План движений персонажей.md (Ф0; not part of the check suite).
# Two passes over the same deterministic game (AutoPlayer builds a level, then the view runs at a fixed frame step):
#   1. scan (headless is fine): every visible character is watched for the moments below, every episode is written
#      to a JSON list with its start / end frame, the body's travel and a note; totals per kind are printed.
#        godot --headless --path . -s res://harness/motion_reel.gd -- --scan=<events.json> --frames=12000
#   2. reel (needs a window): the same game is played again; for the chosen episodes the camera is aimed at the
#      character from <pre> frames before the moment to the end and the frames are saved as PNGs, one folder each.
#      The moment must fire again on the same frame for the same character ("CONFIRMED"; "MISSED" = the run is not
#      repeatable and a before / after comparison of that episode is void).
#        godot --path . -s res://harness/motion_reel.gd -- --events=<events.json> --out=<dir> [--per=2]
#          [--pick=corner:3,lie:0] (episode index within its kind in the JSON) [--kinds=corner,lie]
#          [--all=1] (film every episode in the file) [--save-picks=<file>] (write the chosen episodes to a small
#          JSON that --all=1 can film again: harness/motion_reel_f0.json holds the Ф0 baseline set)
#      Besides the view moment, the reel pass compares the sim position of the character at the moment with the
#      scan's ("sim same" / "SIM MOVED"): a view-only change must keep it; the moments that come from the view
#      itself (run, push, overlap, lie, work_*) may move or vanish after a view change, which is the point.
#      harness/reel_gif.py then turns each folder into a GIF and a contact sheet.
# Common options: --lv=5 --days=40 --seed=7 --gfx=high --zoom=6 (22 = the game's default) --frames=12000
#   --jogspeed=<m/s> --runswing=<0..1> (CharPuppet.jog_speed and run_swing, for picking the run by eye) --nogait=1 --noblend=1 --nofollow=1 --nofree=1 --notired=1 (view-only
#   switches, also a check that a view change keeps the sim moments) --crop=360x440 (pixels around the
#   screen centre; 0 = whole frame) --every=2 (keep every n-th frame; corner, arc and turn keep every frame)
#   --trace=<id>:<from>:<to>[,...] (print the sim speed, path, clip, state of one character on those frames and,
#   for a worker, the patients within 1.2 m with their seat weight and pelvis / knee distance)
#   The scan and the reel pass must get the same --lv --days --seed --gfx and view options.
# Every character is posed every frame (view.audit_all), so the far LOD never decides what is seen; the LOD itself is
# judged from main-scene bursts at zoom 22 instead (game_main --burst).
# The camera stands still at the middle of the episode when the body travels less than 3 m in it (feet on a still
# floor are what the eye judges), otherwise it follows the body.
# Kinds:
#   corner    stops at a path corner and turns on the spot      turn      turns on the spot while standing
#   arc       walks round a path corner without stopping (SimBody.smooth_corners; --corners=old switches it off,
#             --corners=late builds the level without it and films with it: the same people as with --corners=old)
#   start     sets off after standing                           stop      stops at the end of a walk
#   sit       sits down (from the last steps of the approach)   stand     gets up from a seat and walks off
#   lie       lies down (from 2.5 s before: the bed approach)    unlie     gets up from lying
#   work_in   from walking to a work clip                       work_out  from a work clip to walking
#   run       Jog_Fwd begins                                    push      a standing body slides > 0.3 m/s
#   queue     a patient in a queue moves up                     symptom   a patient whose disease has a gesture,
#   close     a worker's pelvis comes within 0.35 m of a seated            once per disease
#             patient's pelvis or knee (row 4 of the plan)      role      each staff kind, once, 4 s
#   dead      a patient dies                                    overlap   two bodies' pelvises within 0.2 m in the
#                                                                         plane (not both lying), until 0.3 m apart

const KINDS := ["corner", "arc", "turn", "start", "stop", "sit", "stand", "lie", "unlie", "work_in", "work_out", "run", "push",
	"queue", "symptom", "close", "role", "dead", "overlap"]
const WORK := ["Interact", "Fixing_Kneeling", "Crouch_Idle"]
const PRE := {"corner": 40, "arc": 50, "turn": 20, "start": 30, "stop": 50, "sit": 60, "stand": 20, "lie": 150, "unlie": 20,
	"work_in": 60, "work_out": 20, "run": 20, "push": 20, "queue": 20, "symptom": 0, "close": 60, "role": 0, "dead": 30, "overlap": 60}
const HIST := 480       # frames of position history per character (pre + longest episode)

var game
var args := {}
var ready := false
var done := false
var frame := 0
var maxframes := 12000
var scan_path := ""
var crop := Vector2i(360, 440)
var every := 2

var snap := {}           # entity id -> this frame's snapshot
var prev := {}           # entity id -> last frame's snapshot
var hist := {}           # entity id -> Array of [frame, Vector3]
var vmax40 := {}         # entity id -> Array of last 40 body speeds
var open := {}           # "kind|id" -> episode being recorded
var episodes: Array = []
var fires := {}          # kind -> fired count
var seen_dis := {}
var seen_role := {}

# reel pass
var plan: Array = []     # chosen episodes, sorted by first frame
var filming = null
var shots: Array[Image] = []
var out_dir := ""
var made := {}
var confirmed := 0
var missed := 0

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv = a.trim_prefix("--").split("=")
		if kv.size() == 2: args[kv[0]] = kv[1]
	maxframes = int(args.get("frames", "12000"))
	scan_path = str(args.get("scan", ""))
	out_dir = str(args.get("out", "user://reels"))
	every = maxi(1, int(args.get("every", "2")))
	var cs := str(args.get("crop", "360x440"))
	crop = Vector2i.ZERO if cs == "0" else Vector2i(int(cs.split("x")[0]), int(cs.split("x")[1]))
	if scan_path == "": _choose()
	if args.has("trace"):
		for t in str(args.trace).split(","):
			var q := t.split(":")
			traces.append([q[0], int(q[1]), int(q[2])])
	Sim.smooth_corners = args.get("corners", "") not in ["old", "late"]
	_setup.call_deferred()

var traces: Array = []
func _trace() -> void:
	for t in traces:
		if frame < t[1] or frame > t[2]: continue
		for id in game.view.puppets:
			if str(id) != t[0]: continue
			var pp = game.view.puppets[id]
			var e = _entity(id, pp)
			if not (e is Dictionary): continue
			var line := "TRACE %d id=%s v=%.3f turning=%s path=%d state=%s clip=%s spd=%.2f gait_v=%.2f seat=%.2f lab_sit=%s" % [frame, str(id),
				float(e.get("v", 0.0)), str(e.get("turning", false)), e.path.size() if e.get("path") != null else 0, str(e.get("state", "")),
				str(pp.cur), float(pp.cur_speed), float(pp._gait_v), float(pp._seat_w), str(pp.lab_sit)]
			var me = _bone(pp, "pelvis")
			if pp.is_staff and me != null:
				line += " at %.2f,%.2f errand=%s arrived=%s route=%s" % [me.x, me.z, pp.vw_goal, str(pp.vw_arrived), str(pp.vw_pts)]
				for oid in game.view.puppets:
					var o = game.view.puppets[oid]
					if o.is_staff or not o.visible: continue
					var op = _bone(o, "pelvis")
					if op == null or Vector2(me.x - op.x, me.z - op.z).length() > 1.2: continue
					var kd := 9.0
					for b in ["calf_l", "calf_r", "thigh_l", "thigh_r"]:
						var bp = _bone(o, b)
						if bp != null: kd = minf(kd, Vector2(me.x - bp.x, me.z - bp.z).length())
					line += " | pat %s seat=%.2f lab_sit=%s seated=%s pelvis %.2f m knee/thigh %.2f m" % [str(oid), float(o._seat_w), str(o.lab_sit), str(o.seated), Vector2(me.x - op.x, me.z - op.z).length(), kd]
					line += " (%s at %.2f,%.2f yaw %.0f)" % [str(_entity(oid, o).state), op.x, op.z, rad_to_deg(o.rotation.y)]
			print(line)

func _choose() -> void:
	var f := FileAccess.open(str(args.get("events", "")), FileAccess.READ)
	if f == null:
		printerr("REEL no --events file"); quit(1); return
	var all: Dictionary = JSON.parse_string(f.get_as_text())
	for k in ["lv", "days", "seed"]:   # the game the episodes came from, unless overridden
		if not args.has(k) and all.get(k) != null: args[k] = str(int(all[k]))
	var by := {}
	for ep in all.episodes:
		if not by.has(ep.kind): by[ep.kind] = []
		by[ep.kind].append(ep)
	if args.has("all"):
		plan = all.episodes.duplicate()
	elif args.has("pick"):
		for p in str(args.pick).split(","):
			var kv := p.split(":")
			if by.has(kv[0]) and int(kv[1]) < by[kv[0]].size(): plan.append(by[kv[0]][int(kv[1])])
	else:
		var kinds: Array = Array(str(args.get("kinds", ",".join(KINDS))).split(","))
		var per := int(args.get("per", "2"))
		for k in kinds:
			if not by.has(k): continue
			var good: Array = by[k].filter(func(ep): return bool(ep.get("good", true)))
			if good.is_empty(): good = by[k]
			# spread the picks over the run, not the first n
			var n: int = mini(per, good.size())
			for i in n: plan.append(good[int(float(i) * good.size() / n)])
	plan.sort_custom(func(a, b): return a.first < b.first)
	# overlapping episodes cannot share the camera: keep the earlier one
	var kept: Array = []
	for ep in plan:
		if kept.is_empty() or int(ep.first) > int(kept.back().last): kept.append(ep)
		else: print("REEL skip (overlaps ", kept.back().kind, "): ", ep.kind, " ", ep.id, " @", ep.frame)
	plan = kept
	if args.has("save-picks"):
		var sf := FileAccess.open(str(args["save-picks"]), FileAccess.WRITE)
		sf.store_string(JSON.stringify({"frames": all.frames, "lv": all.get("lv"), "days": all.get("days"), "seed": all.get("seed"),
			"note": "Ф0 baseline reels (docs/План движений персонажей.md); film with --all=1", "episodes": plan}, " "))
		sf.close()
	maxframes = int(plan.back().last) + 2 if not plan.is_empty() else 0
	print("REEL plan ", plan.size(), " episodes, last frame ", maxframes)

func _setup() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.view.audit_all = true
	if args.has("jogspeed"): CharPuppet.jog_speed = float(args.jogspeed)
	if args.has("runswing"): CharPuppet.run_swing = float(args.runswing)
	CharPuppet.gait_match = not args.has("nogait")        # view-only A/B switches, as in perf_probe
	CharPuppet.follow_body = not args.has("nofollow")
	CharPuppet.free_figures = not args.has("nofree")
	CharPuppet.tired_gait = not args.has("notired")
	CharPuppet.blend_by_pair = not args.has("noblend")
	game.snd_node.on = false
	var seed_v := int(args.get("seed", "7"))
	seed(seed_v)
	game.sim.rng.seed = seed_v
	game.start_level(int(args.get("lv", "5")), false)
	var ap = AutoPlayer.new(game.sim)
	var steps := 0
	while game.sim.S.day < int(args.get("days", "40")) and not game.sim.S.won and not game.sim.S.lost:
		game.sim.step(0.05)
		steps += 1
		if steps % 30 == 0: ap.tick()
	game.sim.events = []
	game.set_gfx(str(args.get("gfx", "high")), false)
	game.set_speed(int(args.get("speed", "1")))
	game.hud.hide()
	game.cam.zoom = float(args.get("zoom", "6"))
	game.cam.apply()
	if scan_path == "": DirAccess.make_dir_recursive_absolute(out_dir)
	if args.get("corners", "") == "late": Sim.smooth_corners = true
	ready = true

func _process(_delta: float) -> bool:
	if not ready or done: return false
	frame += 1
	var dt := 1.0 / 60.0
	var gdt: float = dt * game.GAME_PACE * float(maxi(1, int(game.sim.speed)))
	game.sim_clock.advance(game.sim, gdt)
	game._events()
	game.sim_clock.view_begin(game.sim)
	game.view.sync(gdt)
	game.sim_clock.view_end()
	game.hud.tick(dt)
	_snapshots(gdt)
	if not traces.is_empty(): _trace()
	_detect()
	if scan_path == "": _film()
	prev = snap
	if frame >= maxframes: _finish()
	return false

func _finish() -> void:
	done = true
	var keys: Array = fires.keys()
	keys.sort()
	for k in keys: print("REEL fired ", k, " ", fires[k])
	if scan_path != "":
		var by := {}
		for ep in episodes: by[ep.kind] = by.get(ep.kind, 0) + 1
		print("REEL episodes by kind ", by)
		var f := FileAccess.open(scan_path, FileAccess.WRITE)
		f.store_string(JSON.stringify({"frames": maxframes, "lv": int(args.get("lv", "5")), "days": int(args.get("days", "40")),
			"seed": int(args.get("seed", "7")), "episodes": episodes}, " "))
		f.close()
		print("REEL scan saved ", episodes.size(), " episodes to ", scan_path)
	else:
		print("REEL done: confirmed ", confirmed, " missed ", missed, " clips ", made)
	quit()

func _entity(id, pp):
	return game.sim.staff_by_id(id) if pp.is_staff else game.sim.pat_by_id(id)

func _bone(pp, name: String):
	if pp.skel == null: return null
	var i: int = pp.skel.find_bone(name)
	if i < 0: return null
	return pp.skel.global_transform * pp.skel.get_bone_global_pose(i).origin

func _snapshots(gdt: float) -> void:
	snap = {}
	for id in game.view.puppets:
		var pp = game.view.puppets[id]
		if not pp.visible: continue
		var e = _entity(id, pp)
		if not (e is Dictionary): continue
		var vs = e.get("vs")
		var path = e.get("path")
		var pos: Vector3 = pp.global_position
		var p0 = prev.get(id)
		var slide := 0.0
		if p0 != null and gdt > 0.0: slide = Vector2(pos.x - p0.pos.x, pos.z - p0.pos.z).length() / gdt
		var s := {
			"pos": pos, "cur": str(pp.cur), "turning": bool(e.get("turning", false)),
			"path_n": path.size() if path != null else 0, "v": float(e.get("v", 0.0)), "yaw": float(e.get("yaw", 0.0)),
			"vs_ph": str(vs.ph) if vs else "", "vs_pose": str(vs.get("pose", "")) if vs else "",
			"lie": float(pp.lie_k), "seat": float(pp._seat_w), "state": str(e.get("state", "")),
			"slide": slide, "staff": bool(pp.is_staff), "kind": str(pp.kind) if pp.is_staff else "patient",
			"dis": str(e.get("dis", "")) if not pp.is_staff else "",
			"cue": (not pp.cue.is_empty()) and bool(pp.cue.get("pose_live", false)),
		}
		s.moving = s.path_n > 0 and s.v > 0.03 and not s.turning
		s.still_n = (p0.still_n + 1) if p0 != null and not s.moving else 0
		s.pelvis = _bone(pp, "pelvis")
		if s.seat > .6 and not s.staff:
			s.knees = [_bone(pp, "calf_l"), _bone(pp, "calf_r")]
		snap[id] = s
		if not hist.has(id): hist[id] = []
		hist[id].append([frame, pos])
		if hist[id].size() > HIST: hist[id].pop_front()
		if not vmax40.has(id): vmax40[id] = []
		vmax40[id].append(s.v)
		if vmax40[id].size() > 40: vmax40[id].pop_front()

func _vmax(id) -> float:
	var m := 0.0
	for v in vmax40.get(id, []): m = maxf(m, v)
	return m

func _fire(kind: String, id, note: String, good := true, extra := {}) -> void:
	fires[kind] = fires.get(kind, 0) + 1
	var key := "%s|%s" % [kind, str(id)]
	if open.has(key): return
	var s: Dictionary = snap[id]
	var en = _entity(id, game.view.puppets[id])
	var ep := {"kind": kind, "id": id, "frame": frame, "ex": float(en.x), "ey": float(en.y), "first": maxi(31, frame - PRE[kind]), "who": "%s %s" % [s.kind, s.dis],
		"state": s.state, "clip": s.cur, "note": note, "good": good, "yaw0": s.yaw, "n": 0, "calm": 0}
	ep.merge(extra)
	open[key] = ep

# the episode ends this many frames after its end condition holds
func _close(key: String, tail: int) -> void:
	var ep: Dictionary = open[key]
	if not ep.has("ending"): ep.ending = frame + tail

func _nearest() -> void:
	var ids: Array = snap.keys()
	for id in ids:
		snap[id].near_d = 9.0
		snap[id].near_id = null
	for i in ids.size():
		var a: Dictionary = snap[ids[i]]
		if a.pelvis == null: continue
		for j in range(i + 1, ids.size()):
			var b: Dictionary = snap[ids[j]]
			if b.pelvis == null or (a.lie > .5 and b.lie > .5): continue
			var d := Vector2(a.pelvis.x - b.pelvis.x, a.pelvis.z - b.pelvis.z).length()
			if d < a.near_d: a.near_d = d; a.near_id = ids[j]
			if d < b.near_d: b.near_d = d; b.near_id = ids[i]

func _detect() -> void:
	_nearest()
	for id in snap:
		var s: Dictionary = snap[id]
		var p = prev.get(id)
		if p == null: continue
		if s.turning and s.path_n > 0 and not p.turning:
			var vm := _vmax(id)
			_fire("corner", id, "vmax %.2f before" % vm, vm > .9)
		if s.turning and s.path_n == 0 and s.vs_ph == "" and s.lie < .05 and not p.turning: _fire("turn", id, "")
		# on an arc the sim's heading moves a little every update while the body keeps walking
		var bent: bool = absf(wrapf(s.yaw - p.yaw, -PI, PI)) > .002 and s.moving and p.moving and s.vs_ph == ""
		s.arc_n = int(p.get("arc_n", 0)) + 1 if bent else 0
		if s.arc_n == 6: _fire("arc", id, "v %.2f" % s.v)
		if s.moving and not p.moving and p.still_n > 30 and s.vs_ph == "" and s.lie < .05:
			if s.state == "queue": _fire("queue", id, "")
			else: _fire("start", id, "stood %d frames" % p.still_n)
		if p.moving and not s.moving and s.path_n == 0 and not s.turning and s.vs_ph == "":
			var vm2 := _vmax(id)
			_fire("stop", id, "vmax %.2f before" % vm2, vm2 > .9)
		if s.vs_ph == "down" and p.vs_ph == "": _fire("sit", id, "pose " + s.vs_pose)
		if s.vs_ph == "up" and p.vs_ph == "sat": _fire("stand", id, "pose " + s.vs_pose)
		if s.lie > .1 and p.lie <= .1: _fire("lie", id, "state " + s.state)
		if s.lie < .9 and p.lie >= .9: _fire("unlie", id, "state " + s.state)
		if s.cur in WORK and p.cur.begins_with("Walk"): _fire("work_in", id, s.cur)
		if p.cur in WORK and s.cur.begins_with("Walk"): _fire("work_out", id, p.cur)
		if s.cur == "Jog_Fwd" and p.cur != "Jog_Fwd": _fire("run", id, "v %.2f" % s.v)
		if s.cur.begins_with("Idle") and s.seat < .05 and s.lie < .05 and s.slide > .3 and p.slide <= .3:
			_fire("push", id, "slide %.2f m/s" % s.slide)
		if s.cue and not s.staff and s.lie < .05 and s.seat < .05 and not seen_dis.has(s.dis) and frame > 200:
			seen_dis[s.dis] = true
			_fire("symptom", id, s.dis)
		if s.staff and not seen_role.has(s.kind) and frame > 200 and s.state != "shift_home":
			seen_role[s.kind] = true
			_fire("role", id, s.kind)
		if s.state == "dead" and p.state != "dead": _fire("dead", id, "")
		if s.near_d < .2 and p.get("near_d", 9.0) >= .2 and s.near_id != null and str(id) < str(s.near_id):
			var o: Dictionary = snap[s.near_id]
			_fire("overlap", id, "%.2f m from %s %s (%s, %s)" % [s.near_d, o.kind, str(s.near_id), o.state, o.cur], true, {"other": s.near_id})
		if s.staff and s.get("pelvis") != null:
			var near := _closest_seated(s)
			if near[0] < .35 and p.get("close_d", 9.0) >= .35:
				_fire("close", id, "%.2f m from patient %s" % [near[0], str(near[1])], true, {"other": near[1]})
			s.close_d = near[0]
	# episode ends
	for key in open.keys():
		var ep: Dictionary = open[key]
		var s = snap.get(ep.id)
		var age: int = frame - int(ep.frame)
		if s == null or age > 420:
			_end(key)
			continue
		if ep.has("ending"):
			if frame >= int(ep.ending): _end(key)
			continue
		match ep.kind:
			"corner":
				if s.moving: ep.n += 1
				if ep.n >= 10:
					ep.dyaw = snappedf(rad_to_deg(absf(wrapf(s.yaw - float(ep.yaw0), -PI, PI))), 1)
					_close(key, 10)
			"arc":
				if s.arc_n == 0 and not ep.has("dyaw"):
					ep.dyaw = snappedf(rad_to_deg(absf(wrapf(s.yaw - float(ep.yaw0), -PI, PI))), 1)
					_close(key, 40)
			"turn":
				if not s.turning:
					ep.dyaw = snappedf(rad_to_deg(absf(wrapf(s.yaw - float(ep.yaw0), -PI, PI))), 1)
					_close(key, 20)
			"start", "stop", "work_in", "work_out": if age >= 60: _close(key, 0)
			"sit": if s.vs_ph == "sat": _close(key, 30)
			"stand": if s.vs_ph == "" and s.moving: _close(key, 40)
			"lie": if s.lie > .95: _close(key, 30)
			"unlie": if s.lie < .05: _close(key, 40)
			"run": if s.cur != "Jog_Fwd": _close(key, 20)
			"push", "queue":
				ep.calm = ep.calm + 1 if (s.slide < .05 if ep.kind == "push" else not s.moving) else 0
				if ep.calm >= 15: _close(key, 10)
			"close": if s.get("close_d", 9.0) > .45: _close(key, 30)
			"overlap":
				ep.calm = ep.calm + 1 if s.near_d > .3 else 0
				if ep.calm >= 10: _close(key, 20)
			"symptom", "role", "dead": if age >= 240: _close(key, 0)

func _closest_seated(s: Dictionary) -> Array:
	var best := 9.0
	var who = null
	var a: Vector3 = s.pelvis
	for id in snap:
		var o: Dictionary = snap[id]
		if o.staff or o.seat <= .6 or o.get("pelvis") == null: continue
		for b in [o.pelvis] + o.get("knees", []):
			if b == null: continue
			var d := Vector2(a.x - b.x, a.z - b.z).length()
			if d < best: best = d; who = id
	return [best, who]

func _end(key: String) -> void:
	var ep: Dictionary = open[key]
	open.erase(key)
	if scan_path == "": return
	ep.last = frame
	ep.erase("ending"); ep.erase("n"); ep.erase("calm")
	# travel of the body over the filmed window
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for h in hist.get(ep.id, []):
		if int(h[0]) < int(ep.first): continue
		var q := Vector2(h[1].x, h[1].z)
		lo = Vector2(minf(lo.x, q.x), minf(lo.y, q.y)); hi = Vector2(maxf(hi.x, q.x), maxf(hi.y, q.y))
	if lo.x == INF: return
	ep.centre = [snappedf((lo.x + hi.x) * .5, .01), snappedf((lo.y + hi.y) * .5, .01)]
	ep.extent = snappedf(maxf(hi.x - lo.x, hi.y - lo.y), .01)
	episodes.append(ep)

func _key(id):
	# JSON turns integer ids into floats
	if id is float and game.view.puppets.has(int(id)): return int(id)
	return id

func _film() -> void:
	# nothing to film soon: skip drawing (the game logic runs the same either way, the scan pass draws nothing at all)
	var soon: bool = filming != null or (not plan.is_empty() and frame >= int(plan[0].first) - 3)
	if RenderingServer.render_loop_enabled != soon: RenderingServer.render_loop_enabled = soon
	# start filming the next planned episode when its first frame comes
	if filming == null and not plan.is_empty() and frame >= int(plan[0].first):
		filming = plan.pop_front()
		filming.ok = false
		shots = []
	# aim a few frames early: a grab shows the frame drawn before this one
	if filming == null and soon:
		var nx: Dictionary = plan[0]
		if float(nx.extent) < 3.0:
			game.cam.focus = Vector3(float(nx.centre[0]), 0.0, float(nx.centre[1]))
			game.cam.apply()
	if filming == null: return
	var ep: Dictionary = filming
	var id = _key(ep.id)
	if frame == int(ep.frame):
		# the moment fired on this frame for this character in this run as well
		var key := "%s|%s" % [ep.kind, str(id)]
		ep.ok = open.has(key) and int(open[key].frame) == frame
		if ep.has("ex") and game.view.puppets.has(id):
			var en = _entity(id, game.view.puppets[id])
			ep.sim_ok = en is Dictionary and absf(float(en.x) - float(ep.ex)) < 1e-4 and absf(float(en.y) - float(ep.ey)) < 1e-4
	var pp = game.view.puppets.get(id)
	var fixed: bool = float(ep.extent) < 3.0
	if fixed:
		game.cam.focus = Vector3(float(ep.centre[0]), 0.0, float(ep.centre[1]))
	elif pp != null:
		game.cam.focus = Vector3(pp.global_position.x, 0.0, pp.global_position.z)
	game.cam.apply()
	var step: int = 1 if ep.kind in ["corner", "arc", "turn"] else every
	if (frame - int(ep.first)) % step == 0: shots.append(_grab())
	if frame >= int(ep.last):
		_save(ep, step, fixed)
		filming = null

func _grab() -> Image:
	var img: Image = root.get_texture().get_image()
	if crop == Vector2i.ZERO: return img
	var sz := img.get_size()
	var c := Vector2i(mini(crop.x, sz.x), mini(crop.y, sz.y))
	return img.get_region(Rect2i((sz - c) / 2, c))

func _save(ep: Dictionary, step: int, fixed: bool) -> void:
	made[ep.kind] = made.get(ep.kind, 0) + 1
	var dir := out_dir.path_join("%s_%d" % [ep.kind, made[ep.kind]])
	DirAccess.make_dir_recursive_absolute(dir)
	for i in shots.size(): shots[i].save_png(dir.path_join("f_%03d.png" % i))
	var ok := ("CONFIRMED" if ep.ok else "MISSED") + ("" if not ep.has("sim_ok") else (" sim same" if ep.sim_ok else " SIM MOVED"))
	if ep.ok: confirmed += 1
	else: missed += 1
	var note := "%s id=%s %s state=%s clip=%s frames %d..%d (moment %d, +%d) %s dyaw=%s extent=%s m camera=%s" % [ep.kind,
		str(_key(ep.id)), ep.who, ep.state, ep.clip, int(ep.first), int(ep.last), int(ep.frame), int(ep.frame) - int(ep.first),
		ep.note, str(ep.get("dyaw", "-")), str(ep.extent), "still" if fixed else "follow"]
	var f := FileAccess.open(dir.path_join("note.txt"), FileAccess.WRITE)
	f.store_line(note)
	f.store_line("every=%d zoom=%s %s" % [step, str(game.cam.zoom), ok])
	f.close()
	print("REEL ", ok, " ", dir.get_file(), " frames=", shots.size(), " ", note)
	shots = []
