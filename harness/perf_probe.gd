extends SceneTree
# Performance probe for docs/План графики и плавности.md (not part of the check suite).
# Builds a hospital with AutoPlayer, then times sim / view / hud per frame.
#   godot --path . -s res://harness/perf_probe.gd -- --lv=5 --days=80 --frames=400 --gfx=high
# Options: --speed=1|2|4  --zoom=<cam zoom>  --advtest=1 (AnimationPlayer.advance cost, --advdt=<s>)
#   --parts=1 (view.sync split; mirrors world_view.sync, keep in step with it)  --census=1 (geometry counts)
#   --focus=<staff type> (centre the camera on the first such worker, e.g. doctor)
#   --seed=<n> (default 7; frame timing still makes runs differ slightly)
#   --pan=1 (camera sweeps left-right across the map: max frame / frames over 33 ms; puppet churn)
#   --lodcheck=1 and --shot=<png> need a window (no --headless): LOD presence, character triangle share, screenshot.
# Run with APPDATA pointed at a scratch folder; saves go to user://harness/ anyway.

var game
var args := {}
var frame := 0
var warm := 150
var count := 600
var rows := {"sim": [], "view": [], "hud": [], "total": [], "draw": [], "objs": [], "prims": [], "fps": []}

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv = a.trim_prefix("--").split("=")
		if kv.size() == 2: args[kv[0]] = kv[1]
	count = int(args.get("frames", "600"))
	_setup.call_deferred()

var ready := false
func _setup() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.snd_node.on = false
	var seed_v := int(args.get("seed", "7"))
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
	game.set_gfx(str(args.get("gfx", "high")), false)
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

func _process(delta: float) -> bool:
	if not ready or done: return false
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
	var t0 := Time.get_ticks_usec()
	game.sim.step(dt * pace / float(speed))
	var t1 := Time.get_ticks_usec()
	game._events()
	if args.has("parts"): _view_parts(dt * pace)
	else: game.view.sync(dt * pace)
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
		rows.view.append((t2 - t1) / 1000.0)
		rows.hud.append((t3 - t2) / 1000.0)
		rows.total.append((t3 - t0) / 1000.0)
		rows.draw.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		rows.objs.append(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
		rows.prims.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		rows.fps.append(Performance.get_monitor(Performance.TIME_FPS))
	if frame == warm + count:
		var S: Dictionary = game.sim.S
		print("PROBE lv=", S.lv, " day=", S.day, " speed=", game.sim.speed, " gfx=", game.gfx, " pats=", S.pats.size(),
			" staff=", S.staff.size(), " rooms=", S.rooms.size(), " items=", S.items.size(), " puppets=", game.view.puppets.size(),
			" nodes=", get_node_count())
		var over := 0
		for v in rows.total: if v > 33.0: over += 1
		for sf in slow_frames.slice(0, 8): print("  slow frame: ", sf)
		print("  frames over 33 ms: ", over, " of ", rows.total.size(), "   puppets created: ", made, "  freed: ", freed)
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
		if args.has("advtest"): print("  ap.advance(0) over visible puppets avg %.2f ms" % (adv_sum / count))
		done = true
		_finish()
	return false

var done := false
func _finish() -> void:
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
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(str(args.shot))
		print("  shot saved ", args.shot)
	quit()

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
			v._tick_projectiles(maxf(gdt, 0.016)); v.ambulance_view.sync(v.sim)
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

func _avg(a: Array) -> float:
	var s := 0.0
	for v in a: s += float(v)
	return s / maxf(1.0, float(a.size()))
