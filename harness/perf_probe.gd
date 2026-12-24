extends SceneTree
# Performance probe for docs/План графики и плавности.md (not part of the check suite).
# Builds a hospital with AutoPlayer, then times sim / view / hud per frame.
#   godot --path . -s res://harness/perf_probe.gd -- --lv=5 --days=80 --frames=400 --gfx=high
# Options: --speed=1|2|4  --zoom=<cam zoom>  --advtest=1 (AnimationPlayer.advance cost, --advdt=<s>)
#   --parts=1 (view.sync split; mirrors world_view.sync, keep in step with it)  --census=1 (geometry counts)
#   --focus=<staff type> (centre the camera on the first such worker, e.g. doctor)
#   --seed=<n> (default 7; frame timing still makes runs differ slightly)
#   --pan=1 (camera sweeps left-right across the map: max frame / frames over 33 ms; puppet churn)
#   --nobake=1 (props unbaked), --noproxy=1 (hide static shadow proxies before --shot), --dcsplit=1 (draw calls per group)
#   --nospread=1 (old lockstep: pose refresh / status bubble not phased by id), --nocadence=1 (no 15 Hz floor or
#   screen-size pose step), --posestep=<n> (every puppet at pose step n, e.g. 3 with --nocadence): reports pose
#   refreshes per frame (min / max / spread) for the stagger check
#   --skate=1 (every puppet visible at full pose rate; stance-foot skate while walking: planar world speed of the
#   lower ankle along the body's travel / body speed. 0 = planted, +0.2 = the clip is 20 % too slow for the body,
#   negative = too fast. Per model+scale and per state/clip/speed; therapist models carry foot IK, listed apart;
#   also turns on the spot (SimBody.turning episodes: at a path corner / standing / at a seat, per game minute,
#   angle and length) and body overlaps (pelvis to pelvis, or to a seated body's knees, closer than 0.35 m in the
#   plane: pairs per frame and distinct pairs, by posture: standing / seated / lying))
#   --nogait=1 (walk/jog clip speed from the per-branch constants, not from the body's real travel)
#   --nofollow=1 (old view follow: the walk lags a body faster than 1.5 m/s, the run clip is not held; plan 1.8)
#   --nofree=1 (old: a figure can be left in a closed corner or at the entrance while its body walks on; plan 1.9)
#   --notired=1 (old: tired staff and stooped patients walk with the plain swing of the clip; plan 1.3)
#   --noidlephase=1 (standing idles start at phase 0, not at a phase from the id)
#   --noblend=1 (one 0.25 s cross-fade for every pair of clips)
#   --fixed=1 (SimClock.fixed: whole 0.05 s sim updates, view interpolated between them), --nointerp=1 (fixed without
#   the interpolation), --stepscan=1 (per-frame motion of puppets (body, yaw, right hand) and ambulance nodes: jitter
#   = sum |change of per-frame motion| / sum |motion|, and motion on frames with a sim update / without one),
#   --stepscan=2 (also every other Node3D under the view, grouped by its top node and name; groups that move more on
#   frames with an update are the ones still stepped)
#   --noblobs=1 (no blob shadows under characters on low)
#   --ambulance=1 (books an ambulance just before the measured frames), --md5=1 (md5 of the sim state at the end: interpolation must not leak into it)
#   With DBG_OVERLAP=1 in the environment world_view prints overlapping pairs (< 0.4 m) every 600 frames.
#   --lodcheck=1 and --shot=<png> need a window (no --headless): LOD presence, character triangle share, screenshot.
# Run with APPDATA pointed at a scratch folder; saves go to user://harness/ anyway.

var game
var args := {}
var frame := 0
var warm := 150
var count := 600
var rows := {"sim": [], "view": [], "hud": [], "total": [], "draw": [], "objs": [], "prims": [], "fps": [], "poses": []}

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv = a.trim_prefix("--").split("=")
		if kv.size() == 2: args[kv[0]] = kv[1]
	count = int(args.get("frames", "600"))
	_setup.call_deferred()

var ready := false
func _setup() -> void:
	if args.has("nobake"): load("res://scripts/view/prop_bake.gd").enabled = false   # parity check: props as separate meshes
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	CharPuppet.spread_by_id = not args.has("nospread")
	game.view.pose_cadence = not args.has("nocadence")
	game.view.pose_step_min = int(args.get("posestep", "1"))
	if args.has("skate"): game.view.audit_all = true
	CharPuppet.gait_match = not args.has("nogait")
	CharPuppet.follow_body = not args.has("nofollow")
	CharPuppet.free_figures = not args.has("nofree")
	CharPuppet.tired_gait = not args.has("notired")
	CharPuppet.idle_phase_by_id = not args.has("noidlephase")
	CharPuppet.blend_by_pair = not args.has("noblend")
	SimClock.fixed = args.has("fixed")
	SimClock.interpolate = not args.has("nointerp")
	game.snd_node.on = false
	var seed_v := int(args.get("seed", "7"))
	# --corners=old: stop and turn on every corner; late: build the level the old way, measure with arcs (same hospital)
	Sim.smooth_corners = args.get("corners", "") not in ["old", "late"]
	seed(seed_v)
	game.sim.rng.seed = seed_v
	game.start_level(int(args.get("lv", "4")), false)
	var ap = AutoPlayer.new(game.sim)
	game.sim.speed = 4
	var steps := 0
	while game.sim.S.day < int(args.get("days", "60")) and not game.sim.S.won and not game.sim.S.lost:
		game.sim.step(0.05)
		steps += 1
		if steps % 30 == 0: ap.tick()
	game.sim.events = []
	if args.get("corners", "") == "late": Sim.smooth_corners = true
	game.set_gfx(str(args.get("gfx", "high")), false)
	if args.has("noblobs"): game.view.set_ground_blobs(false)   # A/B for the low-preset blobs under characters
	game.set_speed(int(args.get("speed", "1")))
	game.center_cam()
	if args.has("zoom"):
		game.cam.zoom = float(args.zoom)
		game.cam.apply()
	if args.has("focus"):
		for st in game.sim.S.staff:
			if st.type == str(args.focus) and st.get("state", "") != "shift_home":
				game.cam.focus = Vector3(float(st.x) + .5, 0.0, float(st.y) + .5)
				game.cam.apply()
				break
	ready = true

var _not_ready := 0
func _process(delta: float) -> bool:
	if not ready and not done:
		_not_ready += 1
		if _not_ready > 3000:   # setup died (a script error): don't hang until the shell timeout
			printerr("PROBE setup never finished")
			done = true
			quit(1)
		return false
	if done: return false
	frame += 1
	var dt := 1.0 / 60.0
	var speed: int = maxi(1, int(game.sim.speed))
	var pace: float = game.GAME_PACE * float(speed)
	if args.has("pan") and frame > warm:
		var S: Dictionary = game.sim.S
		var u := float(frame - warm) / 240.0
		var k := absf(fposmod(u, 2.0) - 1.0)
		game.cam.focus = Vector3(lerpf(4.0, float(S.w) - 4.0, k), 0.0, float(S.h) * 0.5)
		game.cam.apply()
	if args.has("ambulance") and frame == warm - 30: Sim.Expansion.book_ambulance(game.sim)   # its drive in falls inside the measured frames
	var poses0: int = CharPuppet.pose_refreshes
	var t0 := Time.get_ticks_usec()
	var nupd: int = game.sim_clock.advance(game.sim, dt * pace)
	var t1 := Time.get_ticks_usec()
	game._events()
	game.sim_clock.view_begin(game.sim)
	if args.has("parts"): _view_parts(dt * pace)
	else: game.view.sync(dt * pace)
	game.sim_clock.view_end()
	var t2 := Time.get_ticks_usec()
	game.hud.tick(dt)
	var t3 := Time.get_ticks_usec()
	adv_dt = float(args.get("advdt", "0.0093"))
	if args.has("advtest") and frame > warm:
		var a0 := Time.get_ticks_usec()
		for id in game.view.puppets:
			var pp = game.view.puppets[id]
			if pp.visible: pp.ap.advance(adv_dt)
		adv_sum += (Time.get_ticks_usec() - a0) / 1000.0
	if frame > warm:
		var cur := {}
		var made_now := []
		for id in game.view.puppets:
			var pp = game.view.puppets[id]
			cur[pp.get_instance_id()] = true
			if not _known.has(pp.get_instance_id()):
				made += 1
				made_now.append(str(pp.kind, ":", pp.get_meta("vis_role", "")))
		if (t2 - t1) / 1000.0 > 50.0 and frame > warm + 1:
			slow_frames.append("view %.0f ms, built %s" % [(t2 - t1) / 1000.0, made_now])
		for iid in _known:
			if not cur.has(iid): freed += 1
		_known = cur
		if frame == warm + 1: made = 0
		rows.sim.append((t1 - t0) / 1000.0)
		if nupd > 0: tick_sim.append((t1 - t0) / 1000.0)
		upd_n += nupd
		if args.has("stepscan"): _step_sample(nupd > 0)
		rows.view.append((t2 - t1) / 1000.0)
		rows.hud.append((t3 - t2) / 1000.0)
		rows.total.append((t3 - t0) / 1000.0)
		rows.draw.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		rows.objs.append(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
		rows.prims.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		rows.fps.append(Performance.get_monitor(Performance.TIME_FPS))
		rows.poses.append(CharPuppet.pose_refreshes - poses0)
		if args.has("skate"):
			_skate_sample(dt * pace)
			_turn_sample(dt * pace)
			_overlap_sample()
			_follow_sample()
	if frame == warm + count:
		var S: Dictionary = game.sim.S
		print("PROBE lv=", S.lv, " day=", S.day, " speed=", game.sim.speed, " gfx=", game.gfx, " pats=", S.pats.size(),
			" staff=", S.staff.size(), " rooms=", S.rooms.size(), " items=", S.items.size(), " puppets=", game.view.puppets.size(),
			" nodes=", get_node_count())
		var over := 0
		var over16 := 0
		for v in rows.total:
			if v > 33.0: over += 1
			if v > 16.7: over16 += 1
		for sf in slow_frames.slice(0, 8): print("  slow frame: ", sf)
		print("  frames over 33 ms: ", over, "  over 16.7 ms: ", over16, " of ", rows.total.size(), "   puppets created: ", made, "  freed: ", freed)
		var ts: Array = tick_sim.duplicate()
		ts.sort()
		if not ts.is_empty(): print("  sim updates: %d in %d frames (fixed=%s interp=%s); sim on frames with an update avg %.2f ms  p95 %.2f  max %.2f" % [upd_n, count, SimClock.fixed, SimClock.interpolate, _avg(ts), ts[int(ts.size() * .95)], ts.back()])
		if args.has("stepscan"): _step_report()
		if args.has("md5"): print("  STATE md5=", (JSON.stringify(game.sim.S, "", true, true) + "|" + str(game.sim.msgs.size())).md5_text(), " t=", game.sim.S.t)
		for k in ["sim", "view", "hud", "total"]:
			var a: Array = rows[k].duplicate()
			a.sort()
			print("  %-5s avg %.2f ms  p50 %.2f  p95 %.2f  max %.2f" % [k, _avg(a), a[a.size() / 2], a[int(a.size() * .95)], a.back()])
		print("  render: draw calls avg %.0f  objects avg %.0f  primitives avg %.0f  fps avg %.1f" % [_avg(rows.draw), _avg(rows.objs), _avg(rows.prims), _avg(rows.fps)])
		var lods := {}
		var vis := 0
		for id in game.view.puppets:
			var pp = game.view.puppets[id]
			if pp.visible:
				vis += 1
				lods[pp.lod_every] = lods.get(pp.lod_every, 0) + 1
		print("  cam.size=", game.cam.size, " visible=", vis, " lod=", lods)
		var ps: Array = rows.poses.duplicate()
		ps.sort()
		print("  pose refreshes per frame: avg %.1f  min %d  max %d  spread %d  (spread_by_id=%s)" % [_avg(ps), ps[0], ps.back(), ps.back() - ps[0], CharPuppet.spread_by_id])
		if args.has("advtest"): print("  ap.advance(0) over visible puppets avg %.2f ms" % (adv_sum / count))
		if args.has("skate"):
			_skate_report()
			_follow_report()
		done = true
		_finish()
	return false

var tick_sim := []
var upd_n := 0
# --stepscan: per tracked value the last position and last per-frame motion; per class the sums
var _ss_last := {}
var _ss := {}
var _ss_nodes := {}   # --stepnodes=<text>: per node motion on frames with / without an update, for classes containing text
func _ss_track(cls: String, key, p: Vector3, tick: bool, seen: Dictionary) -> void:
	seen[key] = true
	var last = _ss_last.get(key)
	if last == null:
		_ss_last[key] = [p, null]
		return
	var d: Vector3 = p - last[0]
	if args.has("stepnodes") and cls.contains(str(args.stepnodes)) and key is int and d.length() < 2.0:
		var nd: Array = _ss_nodes.get(key, [0.0, 0.0, cls])
		nd[0 if tick else 1] += d.length()
		_ss_nodes[key] = nd
	var c: Dictionary = _ss.get(cls, {})
	if c.is_empty():
		c = {"mot": 0.0, "jerk": 0.0, "mt": 0.0, "nt": 0, "mn": 0.0, "nn": 0}
		_ss[cls] = c
	if d.length() < 2.0:   # a teleport (seat, pool) is not motion
		c.mot += d.length()
		if last[1] != null: c.jerk += (d - last[1]).length()
		if tick:
			c.mt += d.length(); c.nt += 1
		else:
			c.mn += d.length(); c.nn += 1
	_ss_last[key] = [p, d]

func _step_sample(tick: bool) -> void:
	var seen := {}
	for id in game.view.puppets:
		var pp = game.view.puppets[id]
		if not pp.visible: continue
		_ss_track("puppet body", str(id, "b"), pp.global_position, tick, seen)
		_ss_track("puppet yaw (x1 m/rad)", str(id, "y"), Vector3(pp.rotation.y, 0, 0), tick, seen)
		if pp.skel:
			var hb: int = pp.skel.find_bone("hand_r")
			if hb >= 0: _ss_track("puppet right hand", str(id, "h"), pp.skel.to_global(pp.skel.get_bone_global_pose(hb).origin), tick, seen)
	var av = game.view.ambulance_view
	if av:
		for n in av.find_children("*", "Node3D", true, false):
			if n.is_visible_in_tree(): _ss_track("ambulance " + str(n.name).left(14), n.get_instance_id(), n.global_position, tick, seen)
	if str(args.get("stepscan", "")) == "2":
		for top in game.view.get_children():
			if not (top is Node3D) or top == av or top is CharPuppet: continue
			var tname := _ss_name(top)
			for n in [top] + top.find_children("*", "Node3D", true, false):
				if n.is_visible_in_tree(): _ss_track("w " + tname + "/" + _ss_name(n.get_parent()) + "/" + _ss_name(n) + ("/" + str(n.mesh.resource_name if n.mesh.resource_name != "" else n.mesh.get_class()).left(14) if n is MeshInstance3D and n.mesh else ""), n.get_instance_id(), n.global_position, tick, seen)
	for k in _ss_last.keys():
		if not seen.has(k): _ss_last.erase(k)

static func _ss_name(n: Node) -> String:
	var s := str(n.name).replace("@", "")
	var o := ""
	for ch in s:
		if not ch.is_valid_int(): o += ch
	return o.left(18)

func _step_report() -> void:
	print("  stepscan (jitter: 0 = even motion; on/off: motion per frame with / without a sim update)")
	var ks := _ss.keys()
	ks.sort()
	var amb := {"mot": 0.0, "jerk": 0.0, "mt": 0.0, "nt": 0, "mn": 0.0, "nn": 0}
	for k in ks:
		var c: Dictionary = _ss[k]
		if str(k).begins_with("w "):
			if c.mot > 0.05: _ss_line(k, c)
			continue
		if str(k).begins_with("ambulance"):
			for f in amb: amb[f] += c[f]
			continue
		_ss_line(k, c)
	_ss_line("ambulance (all nodes)", amb)
	var nk := _ss_nodes.keys()
	nk.sort_custom(func(x, y): return _ss_nodes[x][0] > _ss_nodes[y][0])
	for k in nk.slice(0, 8):
		var o = instance_from_id(k)
		var path: String = str(o.get_path()) if o is Node else "?"
		var par = o.get_parent() if o is Node else null
		print("    node on %.2f off %.2f  %s  %s  parent meta %s" % [_ss_nodes[k][0], _ss_nodes[k][1], _ss_nodes[k][2], path.right(70), par.get_meta_list() if par else []])

func _ss_line(k: String, c: Dictionary) -> void:
	if c.mot < 0.001: return
	var on: float = c.mt / maxf(1.0, c.nt)
	var off: float = c.mn / maxf(1.0, c.nn)
	print("    %-26s motion %8.2f  jitter %.3f  on %.4f  off %.4f  on/off %s" % [k, c.mot, c.jerk / c.mot, on, off, ("%.2f" % (on / off)) if off > 0.0 else "-"])

var done := false
func _finish() -> void:
	var WB = load("res://scripts/view/world_build.gd")
	if WB.get_script_method_list().any(func(m): return m.name == "poll_shadow_proxies"):
		WB.poll_shadow_proxies(true)   # shadow proxies are built on worker threads: land them all first
	if args.has("matcensus"):
		var by_mat := {}
		var shadow_n := 0
		var total := 0
		for m in game.view.geometry_root.find_children("*", "GeometryInstance3D", true, false):
			if not m.is_visible_in_tree(): continue
			total += 1
			if m.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF: shadow_n += 1
			var mat: Material = m.material_override
			if mat == null and m is MeshInstance3D and m.mesh: mat = m.get_active_material(0)
			var key := _mat_key(mat)
			if not by_mat.has(key): by_mat[key] = [0, 0]
			by_mat[key][0] += 1
			if m is MeshInstance3D and m.mesh: by_mat[key][1] += int(RenderingServer.mesh_get_surface(m.mesh.get_rid(), 0).get("index_count", 0)) / 3
		var keys := by_mat.keys()
		keys.sort_custom(func(a, b): return by_mat[a][0] > by_mat[b][0])
		var vtx_all := 0; var vtx_cast := 0
		for m in game.view.geometry_root.find_children("*", "MeshInstance3D", true, false):
			if not m.is_visible_in_tree() or m.mesh == null: continue
			for si in m.mesh.get_surface_count():
				var vc: int = int(RenderingServer.mesh_get_surface(m.mesh.get_rid(), si).get("vertex_count", 0))
				vtx_all += vc
				if m.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF: vtx_cast += vc
		print("  matcensus vertices all ", vtx_all, " in shadow casters ", vtx_cast)
		var proxies := 0
		var bytes := {"proxy": 0, "visual": 0}
		for m in game.view.geometry_root.find_children("*", "MeshInstance3D", true, false):
			if not m.is_visible_in_tree() or m.mesh == null: continue
			var is_proxy: bool = m.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			if is_proxy: proxies += 1
			for si in m.mesh.get_surface_count():
				var sd: Dictionary = RenderingServer.mesh_get_surface(m.mesh.get_rid(), si)
				var b: int = sd.get("vertex_data", PackedByteArray()).size() + sd.get("attribute_data", PackedByteArray()).size() + sd.get("index_data", PackedByteArray()).size()
				bytes["proxy" if is_proxy else "visual"] += b
		print("  matcensus shadow proxies ", proxies, "  vertex memory MB: proxies %.1f, visual static %.1f" % [bytes.proxy / 1048576.0, bytes.visual / 1048576.0])
		var self_cast := {}
		for m in game.view.geometry_root.find_children("*", "MeshInstance3D", true, false):
			if not m.is_visible_in_tree() or m.cast_shadow in [GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY]: continue
			var sm: Material = m.material_override if m.material_override else (m.get_active_material(0) if m.mesh else null)
			var sk: String = _mat_key(sm) + (" path=" + sm.shader.resource_path if sm is ShaderMaterial and sm.shader else "")
			if sm is BaseMaterial3D: sk += " transp=%d" % (sm as BaseMaterial3D).transparency
			self_cast[sk] = self_cast.get(sk, 0) + 1
		for k in self_cast: print("  matcensus self-cast ", self_cast[k], "x ", k)
		print("  matcensus geometry instances ", total, " (casting shadow ", shadow_n, "), distinct materials ", keys.size())
		for k in keys.slice(0, 25): print("  matcensus ", by_mat[k][0], "x  ", k)
		var per_kind := {}
		for lk in game.view.wb._layers:
			var kind: String = str(lk).get_slice(":", 0)
			var b = game.view.wb._layers[lk].builder
			var n := 0
			for mi in b.root.get_children(): if mi is MeshInstance3D and mi.visible: n += 1
			if not per_kind.has(kind): per_kind[kind] = [0, 0]
			per_kind[kind][0] += 1
			per_kind[kind][1] += n
		print("  matcensus layers kind -> [layers, meshes] ", per_kind)
		var parents := {}
		for c in game.view.geometry_root.get_children(): parents[c.get_class()] = parents.get(c.get_class(), 0) + 1
		print("  matcensus direct children by class ", parents)
	if args.has("dcsplit"):
		# draw calls per scene group (needs a window): hide one group for a few frames and read the drop,
		# once with shadows on (group total incl. its shadow draws) and once with the sun shadow off (main pass only)
		var v = game.view
		var grp := {"static geometry": v.geometry_root, "fixtures": v.fixtures_root, "chars": v.chars_root,
			"street life": v.street_life, "ambulance": v.ambulance_view}
		var lit := []
		for l in game.find_children("*", "Light3D", true, false):
			if l.shadow_enabled and l.is_visible_in_tree(): lit.append(l)
		for pass_shadow in [true, false]:
			for l in lit: l.shadow_enabled = pass_shadow
			for i in 4: await RenderingServer.frame_post_draw
			var base := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
			var out := []
			for gname in grp:
				var node: Node3D = grp[gname]
				if node == null or not node.visible: continue
				node.visible = false
				for i in 4: await RenderingServer.frame_post_draw
				out.append("%s %d" % [gname, base - Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
				node.visible = true
			# dyn_root minus fixtures: hide its other children
			var hid := []
			for c in v.dyn_root.get_children():
				if c != v.fixtures_root and c is Node3D and c.visible: c.visible = false; hid.append(c)
			for i in 4: await RenderingServer.frame_post_draw
			out.append("dyn w/o fixtures %d" % (base - Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
			for c in hid: c.visible = true
			print("  dcsplit shadows ", "on " if pass_shadow else "off", " total ", base, ": ", ", ".join(out))
		for l in lit: l.shadow_enabled = true
	if args.has("lodcheck"):
		var with_lods := 0; var without := 0; var shoe := 0
		var samples := {}
		for c in game.view.chars_root.get_children():
			if not c.visible: continue
			for m in c.find_children("*", "MeshInstance3D", true, false):
				if not m.is_visible_in_tree() or m.mesh == null: continue
				var d: Dictionary = RenderingServer.mesh_get_surface(m.mesh.get_rid(), 0)
				var n: int = d.get("lods", []).size()
				if CharPuppet._shoe_meshes.values().has(m.mesh): shoe += 1
				if n > 0: with_lods += 1
				else:
					without += 1
					var src_key: String = (m.mesh.resource_path if m.mesh.resource_path != "" else "<runtime " + m.mesh.get_class() + ">") + " name=" + str(m.name).left(24) + " skin=" + str(m.skin != null)
					var tri: int = int(d.get("index_count", d.get("vertex_count", 0)) / 3)
					if not samples.has(src_key): samples[src_key] = [0, 0]
					samples[src_key][0] += 1
					samples[src_key][1] += tri
		var sk := samples.keys()
		sk.sort_custom(func(a, b): return samples[a][1] > samples[b][1])
		for k in sk.slice(0, 12): print("  nolod ", samples[k][0], "x  tris_total ", samples[k][1], "  ", k)
		print("  lodcheck visible char meshes: with lods ", with_lods, ", without ", without, ", of them shoe-rebaked ", shoe)
		var f0 := Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		game.view.chars_root.visible = false
		for i in 4: await RenderingServer.frame_post_draw
		var f1 := Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		game.view.chars_root.visible = true
		var vis := 0
		for c in game.view.chars_root.get_children(): if c.visible: vis += 1
		print("  lodcheck primitives with chars ", f0, " without ", f1, " delta per visible puppet ", (f0 - f1) / maxf(1, vis), " (", vis, " visible)")
	if args.has("census"):
		var groups := {}
		var tri_by := {}
		for m in game.find_children("*", "GeometryInstance3D", true, false):
			if not m.is_visible_in_tree(): continue
			var path := str(game.get_path_to(m)).split("/")
			var key := "/".join(path.slice(0, mini(3, path.size() - 1)))
			groups[key] = groups.get(key, 0) + 1
		var keys := groups.keys()
		keys.sort_custom(func(a, b): return groups[a] > groups[b])
		for k in keys.slice(0, 6): print("  census ", groups[k], "  ", k)
		var chars_total := 0
		for c in game.view.chars_root.get_children():
			for m in c.find_children("*", "GeometryInstance3D", true, false):
				if m.is_visible_in_tree(): chars_total += 1
		print("  census chars total ", chars_total, " over ", game.view.chars_root.get_child_count(), " puppets")
		var biggest = null; var bn := 0
		for c in game.view.chars_root.get_children():
			var n := 0
			for m in c.find_children("*", "GeometryInstance3D", true, false):
				if m.is_visible_in_tree(): n += 1
			if n > bn: bn = n; biggest = c
		if biggest:
			var kinds := {}
			for m in biggest.find_children("*", "GeometryInstance3D", true, false):
				if m.is_visible_in_tree():
					var k: String = m.get_class() + ":" + str(m.name).left(18)
					kinds[k] = kinds.get(k, 0) + 1
			print("  census biggest puppet: ", kinds)
			var chains := {}
			for m in biggest.find_children("*", "GeometryInstance3D", true, false):
				if not m.is_visible_in_tree(): continue
				var ch := []
				var q2: Node = m.get_parent()
				while q2 != biggest and q2 != null:
					ch.push_front(q2.get_class() + ("(" + str(q2.bone_name) + ")" if q2 is BoneAttachment3D else ""))
					q2 = q2.get_parent()
				var mm = m.mesh if m is MeshInstance3D else null
				var k4: String = "/".join(ch) + " :: " + ("null" if mm == null else mm.get_class()) + " skin=" + str(m.skin != null if m is MeshInstance3D else false)
				chains[k4] = chains.get(k4, 0) + 1
			for k in chains: print("  census biggest chain ", chains[k], "  ", k)
			# where puppet instances come from: prop name (BoneAttachment3D in p.props) or body/clothes
			var src := {}
			for c in game.view.chars_root.get_children():
				if not c.visible: continue
				var owner_of := {}
				for nm in c.props: owner_of[c.props[nm]] = str(nm)
				for m in c.find_children("*", "GeometryInstance3D", true, false):
					if not m.is_visible_in_tree(): continue
					var k3 := "body"
					var q: Node = m
					while q != c and q != null:
						if owner_of.has(q): k3 = "prop:" + owner_of[q]; break
						q = q.get_parent()
					src[k3] = src.get(k3, 0) + 1
			var sks := src.keys()
			sks.sort_custom(func(a, b): return src[a] > src[b])
			for k in sks.slice(0, 20): print("  census puppet src ", src[k], "  ", k)
		var st_kinds := {}
		var uniq := {}
		for m in game.view.find_children("*", "GeometryInstance3D", true, false):
			if m.is_visible_in_tree() and str(game.get_path_to(m)).contains("Static"):
				var mres = m.mesh if m is MeshInstance3D else null
				var k2: String = "null" if mres == null else (mres.get_class() + ":" + (mres.resource_path.get_file() if mres.resource_path != "" else ("id" + str(mres.get_instance_id()) if mres is ArrayMesh else str(mres.size if "size" in mres else ""))))
				uniq[mres] = true
				st_kinds[k2] = st_kinds.get(k2, 0) + 1
		var sk := st_kinds.keys()
		sk.sort_custom(func(a, b): return st_kinds[a] > st_kinds[b])
		for k in sk.slice(0, 12): print("  census static ", st_kinds[k], "  ", k)
		print("  census static unique meshes ", uniq.size())
	var mk := []
	for e in game.sim.S.pats.slice(0, 4) + game.sim.S.staff.slice(0, 4):
		var a0 := Time.get_ticks_usec()
		var pp = game.view._make_puppet_into(e, game.sim.S.staff.has(e), game.view.chars_root)
		pp.sync(game.sim, e, 0.016, game.view)
		mk.append(snappedf((Time.get_ticks_usec() - a0) / 1000.0, 0.1))
		pp.queue_free()
	print("  make_puppet+first sync ms: ", mk)
	if args.has("shot"):
		if args.has("noproxy"):   # negative control for the shadow parity diff
			for n in game.view.geometry_root.find_children("*", "GeometryInstance3D", true, false):
				if n.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY: n.visible = false
			for i in 3: await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(str(args.shot))
		print("  shot saved ", args.shot)
	quit()

var _sk_prev := {}    # puppet instance id -> [position, left ankle, right ankle, frame, clip]
var _sk := {}         # table -> group -> {r: [], spd: float, v: float, gv: float}
func _skate_add(table: String, key: String, r: float, spd: float, v: float, gv := 0.0, fwd := 1.0) -> void:
	if not _sk.has(table): _sk[table] = {}
	var g: Dictionary = _sk[table].get(key, {"r": [], "spd": 0.0, "v": 0.0, "gv": 0.0, "fwd": 0.0})
	g.r.append(r); g.spd += spd; g.v += v; g.gv += gv; g.fwd += fwd
	_sk[table][key] = g

func _skate_sample(gdt: float) -> void:
	if gdt <= 0.0: return
	for id in game.view.puppets:
		var pp = game.view.puppets[id]
		if not pp.visible or pp.skel == null: continue
		var li: int = pp.skel.find_bone("foot_l")
		var ri: int = pp.skel.find_bone("foot_r")
		if li < 0 or ri < 0: continue
		var gt: Transform3D = pp.skel.global_transform
		var al: Vector3 = gt * pp.skel.get_bone_global_pose(li).origin
		var ar: Vector3 = gt * pp.skel.get_bone_global_pose(ri).origin
		var pos: Vector3 = pp.global_position
		var iid: int = pp.get_instance_id()
		var prev = _sk_prev.get(iid)
		_sk_prev[iid] = [pos, al, ar, frame, pp.cur]
		if prev == null or prev[3] != frame - 1 or prev[4] != pp.cur: continue
		if pp.cur.begins_with("Idle") and pp.lie_k < .05 and pp._seat_w < .05:
			# standing still: any planar travel of the body is a slide without steps (separation, nudges)
			var sv := Vector2(pos.x - prev[0].x, pos.z - prev[0].z).length() / gdt
			_idle_frames += 1
			if sv > .05: _idle_slides.append(sv)
			continue
		if not (pp.cur.begins_with("Walk") or pp.cur.begins_with("Jog")): continue
		var e = game.sim.staff_by_id(id) if pp.is_staff else game.sim.pat_by_id(id)
		var st: String = str(e.get("state", "?")) if e is Dictionary else "?"
		if e is Dictionary and e.get("vs") != null: st += "+seat"
		if pp.vw_pos != null: st += "+duty"
		var model: String = pp.model.scene_file_path.get_file().get_basename() if pp.model else "?"
		var who := "%s x%.2f%s" % [model, pp.model.scale.x if pp.model else 1.0, " (foot IK)" if pp.footing else ""]
		var bv := Vector2(pos.x - prev[0].x, pos.z - prev[0].z)
		var v := bv.length() / gdt
		var left_low: bool = al.y < ar.y
		var a_now: Vector3 = al if left_low else ar
		var a_prev: Vector3 = prev[1] if left_low else prev[2]
		var fv := Vector2(a_now.x - a_prev.x, a_now.z - a_prev.z)
		if v < 0.15:
			# walking in place (turn on the spot, blocked step): the planted foot's own speed, m/s
			_skate_add("in place: stance-foot speed m/s", "%s %s" % [st, pp.cur], fv.length() / gdt, pp.cur_speed, v)
			continue
		if (prev[1].y < prev[2].y) != left_low or absf(al.y - ar.y) < 0.02: continue
		var r := fv.dot(bv.normalized()) / bv.length()
		# buckets by body speed (not clip speed: gait matching changes the clip speed itself)
		var sb := "v<.5" if v < .5 else ("v<1" if v < 1.0 else ("v<1.5" if v < 1.5 else "v>=1.5"))
		_skate_add("by model", who, r, pp.cur_speed, v)
		# travel along the facing: 1 = straight ahead, 0 = sideways, negative = backwards
		var fwd := bv.normalized().dot(Vector2(sin(pp.rotation.y), cos(pp.rotation.y)))
		_skate_add("by state", "%s %s %s%s" % [st, pp.cur, sb, " IK" if pp.footing else ""], r, pp.cur_speed, v, pp._gait_v, fwd)

var _idle_frames := 0
var _idle_slides := []
var _turn_open := {}    # entity id -> [context, yaw at start, game time at start, largest yaw change]
var _turns := []        # [context, degrees, game seconds]
var _skate_t := 0.0     # game seconds sampled
var _ov := {}           # posture pair -> [pair-frames, {pair: true}]
var _ov_frames := 0
var _seated_near := []   # per frame, the closest standing body to any seated body (pelvis to pelvis / knees), m

# turning on the spot, from the sim's own flag; and path corners walked on an arc (the heading moves while the body
# keeps going), 45 degrees or more in one go
var _arc_open := {}     # entity id -> [last yaw, turned so far, start time]
func _turn_sample(gdt: float) -> void:
	_skate_t += gdt
	for e in game.sim.S.pats + game.sim.S.staff:
		var id = e.id
		var tr: bool = e.get("turning", false)
		var yw := float(e.get("yaw", 0.0))
		var ao = _arc_open.get(id)
		if ao == null: _arc_open[id] = [yw, 0.0, _skate_t]
		else:
			var dy := wrapf(yw - ao[0], -PI, PI)
			if absf(dy) > .002 and not tr and e.get("path") != null and e.path.size() > 0 and float(e.get("v", 0.0)) > .1:
				ao[1] += dy
			else:
				if absf(ao[1]) >= PI / 4.0: _turns.append(["path corner on an arc", rad_to_deg(absf(ao[1])), _skate_t - ao[2]])
				ao[1] = 0.0
				ao[2] = _skate_t
			ao[0] = yw
		if tr and not _turn_open.has(id):
			var ctx := "standing"
			if e.get("vs"): ctx = "seat"
			elif e.get("path") != null and e.path.size() > 0: ctx = "path corner"
			_turn_open[id] = [ctx, float(e.get("yaw", 0.0)), _skate_t, 0.0]
		elif tr:
			var o = _turn_open[id]
			o[3] = maxf(o[3], absf(wrapf(float(e.get("yaw", 0.0)) - o[1], -PI, PI)))
		elif _turn_open.has(id):
			var o2 = _turn_open[id]
			_turns.append([o2[0], rad_to_deg(o2[3]), _skate_t - o2[2]])
			_turn_open.erase(id)

# bodies inside each other: pelvis to pelvis (and to a seated body's knees) in the plane
func _overlap_sample() -> void:
	var pts := []   # [id, posture, [points]]
	for id in game.view.puppets:
		var pp = game.view.puppets[id]
		if not pp.visible or pp.skel == null: continue
		var pv: int = pp.skel.find_bone("pelvis")
		if pv < 0: continue
		var gt: Transform3D = pp.skel.global_transform
		var posture := "lying" if pp.lie_k > .5 else ("seated" if pp._seat_w > .6 else "standing")
		var ps := [gt * pp.skel.get_bone_global_pose(pv).origin]
		if posture == "seated":
			for b in ["calf_l", "calf_r"]:
				var bi: int = pp.skel.find_bone(b)
				if bi >= 0: ps.append(gt * pp.skel.get_bone_global_pose(bi).origin)
		var e = game.sim.staff_by_id(id) if pp.is_staff else game.sim.pat_by_id(id)
		var who := "%s %s %s" % [pp.kind if pp.is_staff else "patient", str(e.get("state", "")) if e is Dictionary else "?", pp.cur]
		pts.append([id, posture, ps, who])
	_ov_frames += 1
	var near_seated := 9.0
	for i in pts.size():
		for j in range(i + 1, pts.size()):
			var a = pts[i]
			var b = pts[j]
			if a[1] == "lying" and b[1] == "lying": continue
			var dmin := 9.0
			for pa in a[2]:
				for pb in b[2]:
					dmin = minf(dmin, Vector2(pa.x - pb.x, pa.z - pb.z).length())
			if (a[1] == "seated") != (b[1] == "seated") and "standing" in [a[1], b[1]]: near_seated = minf(near_seated, dmin)
			if dmin >= .35: continue
			var names := [a[1], b[1]]
			names.sort()
			var k := "%s + %s" % names
			if not _ov.has(k): _ov[k] = [0, {}]
			_ov[k][0] += 1
			var pk := "%s-%s" % [str(a[0]), str(b[0])]
			if not _ov[k][1].has(pk): _ov[k][1][pk] = [0, "%s / %s, %.2f m" % [a[3], b[3], dmin]]
			_ov[k][1][pk][0] += 1
	if near_seated < 9.0: _seated_near.append(near_seated)
# The drawn figure against its sim body while the body walks: how far behind it is (m), and for hurrying bodies (sim
# speed above 1.9 m/s) whether the run clip plays and how long each run of Jog_Fwd lasts, in frames
var _fol := {}          # "patient" / "staff" / "hurry" -> lags
var _hurry := [0, 0]    # hurrying frames: [with Jog_Fwd, all]
var _run_open := {}     # puppet id -> frames of Jog_Fwd so far
var _runs := []         # finished runs, frames
# Whole trips (path non-empty to empty) on which the body went faster than 1.9 m/s at least once: frames of walking
# (body moving, walk or run clip) with the run clip, and switches between Walk and Jog_Fwd per trip
var _trip := {}         # entity id -> [hurried, walk frames, jog frames, switches, last clip]
var _trips := []        # finished hurried trips: [walk frames, jog frames, switches]
func _trip_sample(id, pp, e) -> void:
	var on_path: bool = e is Dictionary and e.get("path") != null and not e.path.is_empty() and pp.visible
	if not on_path:
		if _trip.has(id):
			var t: Array = _trip[id]
			if t[0] and t[1] > 0: _trips.append([t[1], t[2], t[3]])
			_trip.erase(id)
		return
	var t: Array = _trip.get(id, [false, 0, 0, 0, ""])
	if float(e.get("v", 0.0)) > 1.9: t[0] = true
	if float(e.get("v", 0.0)) > .3 and (pp.cur == "Walk" or pp.cur == "Jog_Fwd"):
		t[1] += 1
		if pp.cur == "Jog_Fwd": t[2] += 1
		if t[4] != "" and t[4] != pp.cur: t[3] += 1
		t[4] = pp.cur
	_trip[id] = t

func _follow_sample() -> void:
	for id in game.view.puppets:
		var pp = game.view.puppets[id]
		_trip_sample(id, pp, game.sim.staff_by_id(id) if pp.is_staff else game.sim.pat_by_id(id))
		var jog: bool = pp.visible and pp.cur == "Jog_Fwd"
		if jog: _run_open[id] = int(_run_open.get(id, 0)) + 1
		elif _run_open.has(id):
			_runs.append(_run_open[id]); _run_open.erase(id)
		if not pp.visible or pp.vw_pos != null or pp.lie_k > .05: continue
		var e = game.sim.staff_by_id(id) if pp.is_staff else game.sim.pat_by_id(id)
		if not (e is Dictionary) or e.get("vs") != null or e.get("path") == null or e.path.is_empty(): continue
		var v: float = float(e.get("v", 0.0))
		if v < .3: continue
		var who := "hurry" if v > 1.9 else ("staff" if pp.is_staff else "patient")
		var drawn: Vector3 = pp.position - pp.sep_off
		var lag := Vector2(drawn.x - (float(e.x) + .5), drawn.z - (float(e.y) + .5)).length()
		if not _fol.has(who): _fol[who] = []
		_fol[who].append(lag)
		if who == "hurry":
			_hurry[1] += 1
			if jog: _hurry[0] += 1

func _follow_report() -> void:
	print("  drawn figure behind its walking sim body (m):")
	for who in ["patient", "staff", "hurry"]:
		if not _fol.has(who): continue
		var a: Array = _fol[who].duplicate()
		a.sort()
		print("    %-8s frames %6d  median %.2f  p90 %.2f  max %.2f" % [who, a.size(), a[a.size() / 2], a[int(a.size() * .9)], a.back()])
	var r: Array = _runs.duplicate()
	r.sort()
	var short := 0
	for n in r: if n <= 18: short += 1
	var tw := 0
	var tj := 0
	var sw := []
	for t in _trips:
		tw += t[0]; tj += t[1]; sw.append(t[2])
	sw.sort()
	if not sw.is_empty(): print("  hurried trips %d: walking frames %d, with the run clip %.0f %%; walk/run switches per trip median %d  p90 %d  max %d, total %d" % [_trips.size(), tw, 100.0 * tj / maxf(1, tw), sw[sw.size() / 2], sw[int(sw.size() * .9)], sw.back(), sw.reduce(func(a, b): return a + b, 0)])
	print("  hurrying (sim > 1.9 m/s): %d frames, run clip on %d (%.0f %%); finished runs %d, frames median %s, 18 frames or fewer %d" % [_hurry[1], _hurry[0], 100.0 * _hurry[0] / maxf(1, _hurry[1]), r.size(), str(r[r.size() / 2]) if not r.is_empty() else "-", short])

func _skate_report() -> void:
	var sl: Array = _idle_slides.duplicate()
	sl.sort()
	if not sl.is_empty():
		var fast := 0
		for v in sl: if v > .3: fast += 1
		print("  idle slide: %d of %d standing frames move > 0.05 m/s (%.1f %%), > 0.3 m/s: %d; median %.2f  p90 %.2f  max %.2f m/s" % [sl.size(), _idle_frames, 100.0 * sl.size() / maxf(1, _idle_frames), fast, sl[sl.size() / 2], sl[int(sl.size() * .9)], sl.back()])
	var tby := {}
	for t in _turns:
		if not tby.has(t[0]): tby[t[0]] = []
		tby[t[0]].append(t)
	var bodies: int = game.sim.S.pats.size() + game.sim.S.staff.size()
	print("  turns on the spot: %d in %.0f game s (%d bodies now)" % [_turns.size(), _skate_t, bodies])
	for k in tby:
		var bins := [0, 0, 0, 0, 0]
		var secs := 0.0
		for t in tby[k]:
			var d: float = t[1]
			bins[0 if d < 10 else (1 if d < 30 else (2 if d < 60 else (3 if d < 120 else 4)))] += 1
			secs += t[2]
		print("    %-12s n %4d  per game min %5.1f  deg <10 / 10-30 / 30-60 / 60-120 / >120 = %s  avg %.2f game s" % [k, tby[k].size(), tby[k].size() * 60.0 / maxf(1.0, _skate_t), bins, secs / tby[k].size()])
	print("  overlaps (< 0.35 m, pelvis / seated knees) over %d frames:" % _ov_frames)
	for k in _ov:
		print("    %-20s pair-frames %5d  distinct pairs %3d" % [k, _ov[k][0], _ov[k][1].size()])
		var pairs: Array = _ov[k][1].values()
		pairs.sort_custom(func(x, y): return x[0] > y[0])
		for pr in pairs.slice(0, 5): print("      %5d frames  %s" % pr)
	var sn: Array = _seated_near.duplicate()
	sn.sort()
	if not sn.is_empty():
		var under := [0, 0, 0]
		for d in sn:
			if d < .35: under[0] += 1
			if d < .5: under[1] += 1
			if d < .7: under[2] += 1
		print("  standing body closest to a seated one (pelvis / knees), per frame with both: min %.2f  p5 %.2f  median %.2f m; frames < 0.35 / 0.5 / 0.7 m: %s of %d" % [sn[0], sn[int(sn.size() * .05)], sn[sn.size() / 2], under, sn.size()])
	# idle phase twins: standing puppets in the same idle clip within 0.03 s of each other (lockstep idles)
	var by_clip := {}
	for id in game.view.puppets:
		var pp = game.view.puppets[id]
		if not pp.visible or not pp.cur.begins_with("Idle") or pp._seat_w > .05: continue
		if not by_clip.has(pp.cur): by_clip[pp.cur] = []
		by_clip[pp.cur].append(pp.ap.current_animation_position)
	for c in by_clip:
		var ph: Array = by_clip[c]
		var twins := 0
		for i in ph.size():
			for j in ph.size():
				if i != j and absf(ph[i] - ph[j]) < .03: twins += 1; break
		print("  idle phase: %s %d standing, %d have a twin within 0.03 s" % [c, ph.size(), twins])
	for table in _sk:
		print("  skate ", table, ":")
		var keys: Array = _sk[table].keys()
		keys.sort_custom(func(a, b): return _sk[table][a].r.size() > _sk[table][b].r.size())
		for k in keys:
			var g: Dictionary = _sk[table][k]
			var a: Array = g.r.duplicate()
			if a.size() < 8: continue
			a.sort()
			var n := float(a.size())
			print("    %-46s n %5d  median %+.2f  p25 %+.2f  p75 %+.2f  clip spd %.2f  body %.2f m/s  gait_v %.2f  fwd %+.2f" % [k, a.size(), a[a.size() / 2], a[int(n * .25)], a[int(n * .75)], g.spd / n, g.v / n, g.gv / n, g.fwd / n])

var adv_sum := 0.0
var made := 0
var slow_frames := []
var freed := 0
var _known := {}
var adv_dt := 0.0
var parts := {}
func _view_parts(gdt: float) -> void:
	var v = game.view
	var steps := [
		["sig", func():
			var buildings: String = v.structure_sig()
			var ns := buildings
			for i in v.sim.S.items: ns += str(":", i.type, ",", i.x, ",", i.y, ",", i.get("dir"))
			if ns != v.sig:
				v.sig = ns
				v.rebuild(buildings != v._structure_sig)
				v._structure_sig = buildings
				v._tiles = {}
				v._nav_grid = null],
		["roomfx+lamps+doors", func(): v._start_room_fx(); v._sync_interior_lamps(); v._sync_doors(gdt)],
		["chars", func(): v._sync_chars(gdt)],
		["litter+wc+heat", func(): v._sync_dirty_wc(gdt); v._sync_litter(gdt); v._sync_heatmap(gdt)],
		["machines+ruins+ghosts", func(): v._sync_machine_wear(gdt); v._sync_ruins(gdt); v._sync_ghosts(gdt); v._sync_tryst_scene(gdt)],
		["fx+ambulance+street", func():
			v._tick_projectiles(maxf(gdt, 0.016)); v.ambulance_view.sync(v.sim, gdt, v)
			if v.street_life: v.street_life.sync(v.sim, gdt)],
		["markers+rooms+emotes", func():
			v._sync_markers()
			if gdt > 0.0: v._anim_rooms(gdt)
			v._tick_emotes(gdt)],
	]
	for st in steps:
		var a := Time.get_ticks_usec()
		st[1].call()
		if frame > warm: parts[st[0]] = parts.get(st[0], 0.0) + (Time.get_ticks_usec() - a) / 1000.0
	if frame == warm + count:
		for k in parts: print("  view.%-22s avg %.2f ms" % [k, parts[k] / count])

static func _mat_key(mat: Material) -> String:
	if mat == null: return "<none>"
	var id := mat.resource_name if mat.resource_name != "" else ""
	if mat is ShaderMaterial:
		return "Shader " + (mat.shader.resource_path.get_file() if mat.shader else "?") + " " + id
	if mat is StandardMaterial3D:
		var sm: StandardMaterial3D = mat
		var tex := sm.albedo_texture.resource_path.get_file() if sm.albedo_texture else "-"
		return "Std tex=%s vc=%s tr=%d cull=%d emis=%s shade=%d r=%.2f m=%.1f col=%s %s" % [tex, sm.vertex_color_use_as_albedo, sm.transparency, sm.cull_mode, sm.emission_enabled, sm.shading_mode, sm.roughness, sm.metallic, sm.albedo_color.to_html(false), id]
	return mat.get_class()

func _avg(a: Array) -> float:
	var s := 0.0
	for v in a: s += float(v)
	return s / maxf(1.0, float(a.size()))
