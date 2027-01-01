# Main scene driver: sim + 3D view + HUD + input + saves (user://), level progress, 45.x save import.
class_name GameMain
extends Node3D

const SAVE_KEY := "hohotun_trial45_save_v1"
const SaveStore = preload("res://scripts/save_store.gd")

# Folder for saves, progress and settings. Headless checks (`-s res://harness/...`) get their own subfolder,
# so a test run never overwrites the player's saves, medals or settings.
var storage_dir := "user://"
var prog_file := "user://progress.json"
var settings_file := "user://settings.json"

var sim: Sim
var sim_clock := SimClock.new()   # per frame by default; SimClock.fixed = whole 0.05 s updates (setting "sim_fixed")
var sim_fixed := false   # the player's setting; --fixedstep turns SimClock.fixed on for one launch without saving it
var perf_overlay_on := false   # the player's setting "Замеры на экране"; --perf shows it for one launch without saving it
var perf_overlay: PerfOverlay
var t_sim_us := 0    # this frame: time spent in the simulation and in view.sync (PerfOverlay)
var t_view_us := 0
# Main-thread CPU of the last frame: every _process callback (game logic, view, HUD, sound), from the tree's
# process_frame signal (just before the first _process) to RenderingServer.frame_pre_draw (after the last).
# Performance.TIME_PROCESS is no use here: it is the maximum of the last second, refreshed once a second.
var t_logic_us := 0
var _t_frame_start_us := 0
var view: WorldView
var cam: IsoCam
var hud: Hud
var snd_node: Snd
var sun: DirectionalLight3D
var env: WorldEnvironment
const MAX_UNDO := 6

var ghost = null            # room ghost {type,w,h,side,x,y}
var ghost_problem := ""
var ghost_node: Node3D
var item_mode = null        # corridor item key while placing
var addon_mode: String = "" # indoor room addon id while placing
var item_ghost: Node3D
var ig = Vector2i(0, 0)
var drag_corner: int = -1
var drag_anchor: Vector2i = Vector2i.ZERO
var undo_stack: Array[Dictionary] = []
var in_game = false
var sound_on = true
var music_on := true
var music_vol := 0.42
var sfx_vol := 0.85
var day_night_on := true
var battery_saver := false   # 30 FPS cap instead of 60
var active_slot := 0
var interface_scale := 100
var claw_id := -1
const GAME_PACE := .56
var _running_pace := 0.0
var remodel_id := -1
var clone_paint := ""
var gfx = "medium"
var gfx_user = false
const AdaptiveQuality = preload("res://scripts/view/adaptive_quality.gd")
var adaptive_quality := AdaptiveQuality.new()
var autosave_t = 0.0
var drag_ghost = null
var auto_play = false
var ap = null
var ap_frame = 0
var start_lv = -1
var dbg_ui = ""
var dbg_zoom = 0.0
var boot_check = false
var dbg_mess = 0
var dbg_dz = 0
var dbg_dz_n = 0
var dbg_focus = ""
var dbg_watch = ""
var dbg_demo = ""
var dbg_watch_q = 0.5
var dbg_watch_n = 0
var dbg_wmax = 20000
var dbg_rbench = 0   # debug: put N benches near the first reception (shots)
var dbg_crowd = 0   # debug: spawn N extra patients right away (busy reception shots)
var ff_days = 0
var shot_path = ""
var shot_frames = -1
var clean_shot := false
var dbg_speed = 0
var dbg_big = 0
var dbg_staff = "doctor"
var dbg_audit = null
var dbg_missions := false
var dbg_tryst_demo := false

func _enter_tree() -> void:
	# A `-s` check runs on a scripted SceneTree; the game itself runs on the plain one.
	if get_tree().get_script() != null: _set_storage_dir("user://harness/")
	# Autoplay, boot checks, screenshots and audits from the main scene autosave too: keep them off the player's slots.
	elif Array(OS.get_cmdline_user_args()).any(func(a: String):
		return a in ["--auto", "--bootcheck"] or a.begins_with("--shot=") or a.begins_with("--audit=")):
		_set_storage_dir("user://debug/")

func _set_storage_dir(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	storage_dir = dir
	prog_file = dir.path_join("progress.json")
	settings_file = dir.path_join("settings.json")

func _ready() -> void:
	_load_settings()
	sim = Sim.new()
	sim.load_data()
	_migrate_sandbox_saves()
	_env()
	view = WorldView.new()
	view.sim = sim
	add_child(view)
	cam = IsoCam.new()
	add_child(cam)
	view.cam = cam
	cam.tapped.connect(_on_tap)
	cam.drag_start_cb = _on_drag_start
	cam.dragged.connect(_on_drag)
	cam.drag_ended.connect(_on_drag_end)
	ghost_node = Node3D.new(); add_child(ghost_node)
	item_ghost = Node3D.new(); add_child(item_ghost)
	snd_node = Snd.new(); add_child(snd_node)
	snd_node.on = sound_on
	snd_node.music_on = music_on
	snd_node.music_vol = music_vol
	snd_node.sfx_vol = sfx_vol
	snd_node._apply_volumes()
	var cl = CanvasLayer.new(); add_child(cl)
	hud = Hud.new()
	hud.game = self
	hud.sim = sim
	cl.add_child(hud)
	cam.hud = hud
	set_gfx(gfx, false)
	get_viewport().size_changed.connect(_fit_3d_scale)
	_parse_args()
	apply_frame_cap()
	_apply_perf_overlay()
	get_tree().process_frame.connect(_on_frame_start)
	RenderingServer.frame_pre_draw.connect(_on_frame_logic_done)
	_apply_sh_dbg()
	# start: continue last level if saved, else level 1, then show level select (as 45.x)
	var last = _last_lv()
	sim.newGame(0)
	LevelMissions.enable(sim)
	var resumed: bool = last >= 0 and has_save(last) and load_game(last)
	_after_new()
	# Without a save the fresh level 1 behind the level picker is only a backdrop, not a game: autosave or a pause
	# save would write it over the real level-1 save in this slot (and its .bak on the next save).
	if not resumed: in_game = false
	if start_lv >= 0:
		start_level(start_lv, false)
		# fast-forward headless-style for screenshots
		if ff_days > 0:
			ap = AutoPlayer.new(sim) if auto_play else null
			sim.speed = 4
			var fr = 0
			while sim.S.day < ff_days and not sim.S.won and not sim.S.lost:
				sim.step(0.05)
				fr += 1
				if ap and fr % 30 == 0: ap.tick()
			sim.events = []
		if auto_play: set_speed(dbg_speed if dbg_speed > 0 else 1)
		if dbg_demo != "" and ap:
			# debug-only screenshot scenario: make sure a <type> room exists and route a few patients to it
			sim.S.money += 60000
			if dbg_big > 0:
				for r0 in sim.rooms_of(dbg_demo).duplicate(): sim.sellRoom(r0.id)
				sim.S.money += 60000
				print("BIG ", ap.tryBuild(dbg_demo, true, 0, dbg_big), " slots ", sim.rooms_of(dbg_demo).size())
			if sim.rooms_of(dbg_demo).is_empty(): ap.tryBuild(dbg_demo)
			ap.hireNeeds()
			var n = 0
			for p in sim.S.pats:
				if n < (6 if dbg_big > 0 else 3) and p.state in ["queue", "seek"] and not p.get("vs"):
					sim.unqueue(p); p.need = dbg_demo; p.known = true; p.cert = 1.0; p.state = "seek"; n += 1
			var keep_w = dbg_watch.begins_with("seat:")
			if not keep_w: dbg_watch = dbg_demo
			if dbg_demo == "staffroom":
				for s0 in sim.S.staff: s0.fat = 96.0
				if not keep_w: dbg_watch = "s_" + dbg_staff
			print("DEMO ", dbg_demo, " rooms ", sim.rooms_of(dbg_demo).size(), " routed ", n)
		if dbg_dz > 0 and sim.D.dis.has("diarrhea"):
			# debug-only (screenshots): a few waiting patients get diarrhea and need the toilet soon
			if sim.rooms_of("toilet").is_empty() and ap: sim.S.money += 20000; ap.tryBuild("toilet")
			var n2 = 0
			for p in sim.S.pats:
				if n2 < dbg_dz and p.state == "queue" and not p.get("healed"):
					p.dis = "diarrhea"; p.dzInit = true; p.wc = 0.0; p.wcAt = 3.0 + n2 * 14.0; p.wcDone = true; n2 += 1
					if view and view.puppets.has(p.id): view.puppets[p.id].queue_free(); view.puppets.erase(p.id)
			print("DZ ", n2, " toilets ", sim.rooms_of("toilet").size())
		if dbg_rbench > 0 and not sim.rooms_of("reception").is_empty():
			var rr = sim.rooms_of("reception")[0]
			var o = sim.doorOut(rr)
			var nb = 0
			sim.S.money += 5000
			for dy in [2, -2, 3, -3, 4, -4]:
				for dx in [-4, -2, 2, 4, -6, 6]:
					if nb < dbg_rbench and sim.placeItem("bench", o.x + dx, o.y + dy, 1) != null: nb += 1
			print("RBENCH ", nb)
		if dbg_crowd > 0:
			for i in dbg_crowd:
				var np = sim.spawnPatient()
				if np is Dictionary: np.x = float(sim.S.ent.x) + float(i % 3) * 0.0
			print("CROWD ", sim.S.pats.size())
		if dbg_tryst_demo:
			sim.S.money += 50000
			var ap_t := AutoPlayer.new(sim)
			if sim.rooms_of("staffroom").is_empty():
				ap_t.tryBuild("staffroom")
			var sr_d = sim.first_room("staffroom")
			if sr_d != null:
				var handy_d: Dictionary = sim.hire("handyman", 0)
				handy_d.trait = "amorous"
				var nurse_d: Dictionary = sim.hire("nurse", 0)
				nurse_d.merge({"sex": "f", "portrait": 0}, true)
				var doc_intruder: Dictionary = sim.hire("doctor", 0)
				doc_intruder.trait = "coffee_addict"
				if TraitBehaviors._begin_staffroom_tryst(sim, sr_d, handy_d, nurse_d):
					var tr_d: Dictionary = sim.S.tryst_scene
					handy_d.x = float(tr_d.ax); handy_d.y = float(tr_d.ay); handy_d.path = []
					nurse_d.x = float(tr_d.bx); nurse_d.y = float(tr_d.by); nurse_d.path = []
					var door_d: Dictionary = sr_d.door
					doc_intruder.x = float(door_d.x); doc_intruder.y = float(door_d.y)
					doc_intruder.state = "torest"
					TraitBehaviors.tick_romance_and_tryst(sim, 0.0)
					_events()
					cam.focus = Vector3(float(sr_d.x) + float(sr_d.w) * 0.5, 0.0, float(sr_d.y) + float(sr_d.h) * 0.5)
					cam.zoom = 17.5
					set_speed(1)
		if dbg_zoom > 0: cam.zoom = dbg_zoom
		if dbg_focus != "":
			var f = dbg_focus.split(",")
			if dbg_focus == "ent": cam.focus = Vector3(sim.S.ent.x + .5, 0, sim.S.h - 2.0)
			elif dbg_focus == "leaf": pass
			elif dbg_focus == "wc" and not sim.rooms_of("toilet").is_empty():
				var wsp = sim.rooms_of("toilet")[0].sp.patient
				cam.focus = Vector3(wsp.x + .5, 0, wsp.y + 1.0)
			elif dbg_focus.begins_with("door:") and not sim.rooms_of(dbg_focus.substr(5)).is_empty():
				var rd = sim.rooms_of(dbg_focus.substr(5))[0].door
				cam.focus = Vector3(rd.x + .5, 0, rd.y + .5)
			elif dbg_focus.begins_with("room:") and not sim.rooms_of(dbg_focus.substr(5)).is_empty():
				var r = sim.rooms_of(dbg_focus.substr(5))[0]
				cam.focus = Vector3(r.x + r.w * .5, 0, r.y + r.h * .5)
			elif f.size() == 2 and f[0].is_valid_float() and f[1].is_valid_float():
				cam.focus = Vector3(float(f[0]), 0, float(f[1]))
		cam.apply()
		_dbg_ui()
	elif not auto_play:
		show_levels()
	else:
		set_speed(4)
	if clean_shot and shot_path != "": hud.hide()

func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--bootcheck": boot_check = true
		elif a.begins_with("--mess="): dbg_mess = int(a.substr(7))
		elif a.begins_with("--dz="): dbg_dz = int(a.substr(5))
		if a.begins_with("--shot="): shot_path = a.substr(7)
		elif a == "--clean-shot": clean_shot = true
		elif a.begins_with("--frames="): shot_frames = int(a.substr(9))
		elif a == "--auto": auto_play = true
		elif a == "--missions": dbg_missions = true
		elif a == "--tryst-demo": dbg_tryst_demo = true
		elif a.begins_with("--ui="): dbg_ui = a.substr(5)
		elif a.begins_with("--zoom="): dbg_zoom = float(a.substr(7))
		elif a.begins_with("--focus="): dbg_focus = a.substr(8)
		elif a.begins_with("--demo="): dbg_demo = a.substr(7)
		elif a.begins_with("--camrot="): cam.custom_dir = true; cam.dir = cam.dir.rotated(Vector3.UP, deg_to_rad(float(a.substr(9))))
		elif a.begins_with("--watch="):
			var w = a.substr(8).split(":")
			dbg_watch = w[0]
			if w[0] in ["wc", "seat"]: dbg_watch = a.substr(8)
			elif w.size() > 1: dbg_watch_q = float(w[1])
		elif a.begins_with("--lv="): start_lv = int(a.substr(5))
		elif a.begins_with("--days="): ff_days = int(a.substr(7))
		elif a.begins_with("--campitch="):
			cam.custom_dir = true
			var pd = deg_to_rad(float(a.substr(11)))
			var hd = Vector3(cam.dir.x, 0, cam.dir.z).normalized()
			cam.dir = (hd * cos(pd) + Vector3.UP * sin(pd)).normalized()
		elif a.begins_with("--burst="):
			var bw = a.substr(8).split(",")
			dbg_burst_n = int(bw[0]); dbg_burst_step = int(bw[1]) if bw.size() > 1 else 20
		elif a.begins_with("--sh="):
			var w2 = a.substr(5).split(",")
			dbg_sh = Array(w2)
		elif a.begins_with("--staff="): dbg_staff = a.substr(8)
		elif a.begins_with("--big="): dbg_big = int(a.substr(6))
		elif a.begins_with("--wmax="): dbg_wmax = int(a.substr(7))
		elif a.begins_with("--crowd="): dbg_crowd = int(a.substr(8))
		elif a.begins_with("--rbench="): dbg_rbench = int(a.substr(9))
		elif a.begins_with("--speed="): dbg_speed = int(a.substr(8))
		elif a.begins_with("--quality="):
			set_gfx(a.substr(10), false)
			gfx_user = true # This preview session only.
		elif a.begins_with("--audit="):
			var au = load("res://harness/audit.gd").new()
			au.game = self; au.frames_left = int(a.substr(8))
			view.audit_all = true
			add_child(au); dbg_audit = au
		elif a.begins_with("--trace=") and dbg_audit: dbg_audit.trace_room = a.substr(8)
		elif a.begins_with("--ashot=") and dbg_audit: dbg_audit.shot_dir = a.substr(8)

var dbg_sh: Array = []
var dbg_burst_n = 0
var dbg_burst_step = 20
var burst_i = -1
var burst_wait = 0
func _apply_sh_dbg() -> void:
	if dbg_sh.size() >= 5:
		sun.directional_shadow_max_distance = float(dbg_sh[0]); sun.shadow_bias = float(dbg_sh[1])
		sun.shadow_normal_bias = float(dbg_sh[2]); sun.shadow_blur = float(dbg_sh[3])
		RenderingServer.directional_shadow_atlas_set_size(int(dbg_sh[4]), true)

func _env() -> void:
	env = WorldEnvironment.new()
	var e = Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#5d9fd6")
	sky_mat.sky_horizon_color = Color("#dfeaf0")
	sky_mat.ground_horizon_color = Color("#8aa478")
	sky_mat.ground_bottom_color = Color("#4d6b3c")
	sky_mat.sky_curve = 0.15
	sky_mat.ground_curve = 0.14
	var sky := Sky.new()
	sky.sky_material = sky_mat
	e.sky = sky
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("#427435")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_sky_contribution = 0.58
	e.ambient_light_color = Color("#d8e4ec")
	e.ambient_light_energy = 0.34
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.tonemap_exposure = 0.97
	e.tonemap_white = 4.5
	e.adjustment_enabled = true
	e.adjustment_brightness = 1.02
	e.adjustment_contrast = 1.14
	e.adjustment_saturation = DAY_SATURATION
	e.glow_enabled = false
	env.environment = e
	add_child(env)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -36, 0)
	sun.light_energy = DAY_SUN
	sun.light_color = DAY_COLOR
	sun.light_specular = 0.34
	sun.light_angular_distance = 0.85
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 88.0
	sun.shadow_opacity = 0.76
	sun.shadow_blur = 1.35
	sun.shadow_bias = 0.022
	sun.shadow_normal_bias = 0.72
	add_child(sun)

const GFX_ANIM_STEP := {"high": 3, "medium": 4, "low": 6}
const CPU_RELIEF_ANIM_STEP := 8
# On phones with 1440 pixels across the 3D picture is drawn with 1080 and stretched; the interface keeps every pixel.
# There the graphics chip spends a third less on a frame, and signs and marks look the same. "high" is never cut.
const SHARP_SIDE := 1080.0
var _gfx_scale := 1.0
func _fit_3d_scale() -> void:
	var win := get_window().size
	var cap := 1.0 if gfx == "high" else minf(1.0, SHARP_SIDE / maxf(1.0, minf(win.x, win.y)))
	get_viewport().scaling_3d_scale = minf(_gfx_scale, cap)

func set_gfx(q: String, persist := true) -> void:
	if q not in ["low", "medium", "high"]: q = "medium"
	gfx = q
	var vp = get_viewport()
	var shadow_atlas := 4096
	var interior_lamps := 0
	match q:
		"low":
			shadow_atlas = 2048
			sun.shadow_enabled = false
			_gfx_scale = 0.85
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			env.environment.glow_enabled = false
		"medium":
			interior_lamps = 8
			shadow_atlas = 4096
			sun.shadow_enabled = true
			sun.directional_shadow_max_distance = 80.0
			_gfx_scale = 1.0
			vp.msaa_3d = Viewport.MSAA_2X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED   # FXAA on top of MSAA only blurred textures and signs
			env.environment.glow_enabled = false
		_:
			interior_lamps = 16
			shadow_atlas = 4096
			sun.shadow_enabled = true
			sun.directional_shadow_max_distance = 90.0
			_gfx_scale = 1.0
			vp.msaa_3d = Viewport.MSAA_4X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			env.environment.glow_enabled = false
	_fit_3d_scale()
	RenderingServer.directional_shadow_atlas_set_size(shadow_atlas, true)
	# without sun shadows: blobs under characters and darker contact shading under furniture and along walls
	view.set_ground_blobs(not sun.shadow_enabled)
	WorldBuild.InteriorArt.contact_finish().set_shader_parameter("gain", 1.0 if sun.shadow_enabled else 1.7)
	view.set_interior_light_budget(interior_lamps)
	view.set_lamp_level(_lamp_level())
	view.distant_animation_step = GFX_ANIM_STEP[q]
	view.cpu_relief = false
	if persist:
		gfx_user = true
		_save_settings()

func _default_graphics() -> String:
	return "medium" if OS.has_feature("mobile") else "high"

func enable_auto_graphics() -> void:
	gfx_user = false
	adaptive_quality.reset()
	set_gfx(_default_graphics(), false)
	_save_settings()

# ---------- loop ----------
# --bootcheck: also scan every puppet skeleton for runaway bone transforms (NaN, scale drift, bones far from the body)
func _bone_report() -> void:
	var worst = 0.0; var wname = ""; var nan = 0; var far = 0.0; var fname = ""; var n = 0
	for id in view.puppets:
		var p = view.puppets[id]
		if not is_instance_valid(p) or p.skel == null: continue
		n += 1
		var sk: Skeleton3D = p.skel
		for bi in sk.get_bone_count():
			var sc: Vector3 = sk.get_bone_pose_scale(bi)
			var o: Vector3 = sk.get_bone_global_pose(bi).origin
			if is_nan(sc.x + sc.y + sc.z + o.x + o.y + o.z): nan += 1; continue
			var dev = maxf(maxf(absf(sc.x - 1.0), absf(sc.y - 1.0)), absf(sc.z - 1.0))
			if dev > worst and not sk.get_bone_name(bi) in ["head", "spine_03"]: worst = dev; wname = "%s/%s %s dis=%s" % [p.kind, sk.get_bone_name(bi), sc, p.dis_k]
			if o.length() > far: far = o.length(); fname = "%s/%s dis=%s" % [p.kind, sk.get_bone_name(bi), p.dis_k]
	print("BONES puppets ", n, " nan ", nan, " worst_scale_dev ", snappedf(worst, 0.0001), " ", wname, " farthest ", snappedf(far, 0.01), " ", fname, " simclock fixed=", SimClock.fixed, " updates=", sim_clock.updates, " t=", snappedf(float(sim.S.get("t", 0.0)), 0.01))

func _process(delta: float) -> void:
	t_sim_us = 0; t_view_us = 0
	# debug-only (screenshots): every 1.5 s a waiting patient in the hall drops litter / is sick next to themselves
	if dbg_mess > 0 and sim and not sim.S.is_empty() and Engine.get_process_frames() % 90 == 45:
		var cand = sim.S.pats.filter(func(q): return not (q.state in ["treat", "dead", "leave"]) and not q.get("vs"))
		for _k in 3:
			if cand.is_empty() or dbg_mess <= 0: break
			var q = cand[randi() % cand.size()]
			var l = {"x": float(q.x) + randf_range(-.3, .3), "y": float(q.y) + randf_range(-.3, .3)}
			if dbg_focus != "" and cam:
				var fx = cam.focus.x - 0.5 + randf_range(-1.5, 1.5); var fz = cam.focus.z - 0.5 + randf_range(-1.5, 1.5)
				if sim.walk(int(round(fx)), int(round(fz))): l = {"x": fx, "y": fz}
			if dbg_mess % 3 == 0: l.v = 1
			sim.S.litter.append(l); dbg_mess -= 1
	if dbg_dz > 0 and sim and not sim.S.is_empty() and sim.D.dis.has("diarrhea") and Engine.get_process_frames() % 30 == 0:
		for p in sim.S.pats:
			if p.has("dzDbg") or p.get("healed") or not (p.state in ["seek", "queue"]): continue
			p.dzDbg = true
			if randf() < 0.6 and dbg_dz_n < dbg_dz * 4:
				dbg_dz_n += 1
				p.dis = "diarrhea"; p.dzInit = true; p.wc = 0.0; p.wcAt = randf_range(4.0, 12.0); p.wcDone = true
				if view and view.puppets.has(p.id): view.puppets[p.id].queue_free(); view.puppets.erase(p.id)
	if dbg_dz > 0 and OS.get_environment("DBG_WC") != "" and Engine.get_process_frames() % 120 == 0:
		for p in sim.S.pats:
			if p.dis == "diarrhea": print("DZP ", p.id, " ", p.state, " pos ", snappedf(p.x, .1), ",", snappedf(p.y, .1), " path ", p.path.size(), " v ", snappedf(float(p.get("v", 0)), .1), " wc ", snappedf(float(p.get("wc", 0)), .1), "/", snappedf(float(p.wcAt), .1), " room ", p.room, " need ", p.need, " th ", p.thought, " vs ", p.vs != null)
	if boot_check and Engine.get_process_frames() % 300 == 0:
		print("BOOT_OK frame ", Engine.get_process_frames(), " game ", not sim.S.is_empty(), " day ", sim.S.get("day", -1), " pats ", sim.S.get("pats", []).size(), " rooms ", sim.S.get("rooms", []).size(), " puppets ", view.puppets.size(), " nodes ", get_tree().get_node_count())
	if boot_check and Engine.get_process_frames() % 300 == 150: _bone_report()
	if sim.S.is_empty(): return
	# There is no game behind the level picker yet: whatever closed it (a panel, an info box) leads back to it.
	if not in_game and not auto_play and not hud.modal_bg.visible and not hud.panel.visible:
		cancel_modes()
		show_levels()
	var dt = minf(delta, 0.1)
	_pan_keys(dt)
	if auto_play and ap:
		ap_frame += 1
		if ap_frame % 30 == 0: ap.tick()
	var target_pace := GAME_PACE * float(sim.speed)
	_running_pace = move_toward(_running_pace, target_pace, dt * 1.8) if target_pace > 0.0 else 0.0
	var t0 := Time.get_ticks_usec()
	sim_clock.advance(sim, dt * _running_pace)
	t_sim_us = Time.get_ticks_usec() - t0
	_events()
	if in_game and not auto_play and not boot_check and shot_path == "" and ghost == null and item_mode == null and claw_id < 0:
		hud.try_room_guide()
	if snd_node:
		var tense: bool = sim.S.get("em") != null or sim.S.get("epi") != null or sim.S.get("quake") != null or sim.S.get("power_outage") != null
		snd_node.set_active_state(in_game and (not hud.modal_bg.visible or hud._inbox_modal_open or hud._room_guide_open), tense, dt)
		snd_node.sync_clinic(sim, cam, cam.get_focus(), in_game and sim.speed > 0 and not hud.modal_bg.visible, dt)
	_update_lighting()
	var gdt: float = dt * _running_pace
	if sun and sun.shadow_enabled and cam and dbg_sh.is_empty():
		var shadow_reach := maxf(68.0, cam.cam_dist + cam.zoom * 1.55)
		sun.directional_shadow_max_distance = minf(shadow_reach, 86.0) if OS.has_feature("mobile") else shadow_reach
	var t1 := Time.get_ticks_usec()
	sim_clock.view_begin(sim)
	view.sync(gdt)
	sim_clock.view_end()
	t_view_us = Time.get_ticks_usec() - t1
	_sync_ghost()
	hud.tick(dt)
	autosave_t += dt
	if not gfx_user and not battery_saver and in_game and not boot_check and not auto_play and shot_path == "" and not hud.modal_bg.visible and sim.speed > 0:
		var next_quality: String = adaptive_quality.sample(delta, gfx, _default_graphics(), _frame_cpu_ms(), _frame_gpu_ms())
		if next_quality != gfx: set_gfx(next_quality, false)
		view.distant_animation_step = CPU_RELIEF_ANIM_STEP if adaptive_quality.cpu_bound else GFX_ANIM_STEP[gfx]
		view.cpu_relief = adaptive_quality.cpu_bound
	if autosave_t > 60:
		autosave_t = 0
		if in_game: save_game(true)
	if dbg_focus == "leaf" and view.wb and not view.wb.doors.is_empty():
		var lf = view.wb.doors.values()[int(dbg_watch_q * 10) % view.wb.doors.size()]
		cam.focus = Vector3(lf.position.x, 0, lf.position.z); cam.apply()
		print("LEAF ", view.wb.doors.keys(), " ", lf.position)
		dbg_focus = "leaf_done"
	if dbg_watch != "":
		var hit = null
		if dbg_watch.begins_with("s_"):
			for q in sim.S.staff:
				if q.type == dbg_watch.substr(2): hit = q; break
			if hit:
				cam.focus = Vector3(hit.x + .5, 0, hit.y + .5); cam.apply()
			hit = null
		for p in sim.S.pats:
			if p.state == "treat":
				var r = sim.room_by_id(p.get("room"))
				if r and r.type == dbg_watch: hit = p; break
		if hit:
			cam.focus = Vector3(hit.x + .5, 0, hit.y + .5)
			cam.apply()
		dbg_watch_n += 1
		if dbg_watch.begins_with("wc:"):
			# debug (screenshots): wc:run follows a diarrhea patient running to the toilet, wc:mop waits for a janitor
			# cleaning a dirty toilet, wc:dirty waits for a dirty toilet
			var ok = false
			var ph = dbg_watch.substr(3)
			if ph == "wait":
				# someone who needs the toilet waits / grumbles while the toilet is dirty
				if not sim.rooms_of("toilet").is_empty() and sim._wc_all_dirty():
					var wr = sim.rooms_of("toilet")[0].sp.patient
					for q in sim.S.pats:
						if q.thought in ["😖", "🤢"] and q.state == "queue" and absf(q.x - wr.x) + absf(q.y - wr.y) < 9.0:
							cam.focus = Vector3((q.x + wr.x) * .5 + .5, 0, (q.y + wr.y) * .5 + .5); cam.apply(); ok = true; break
			elif ph == "run":
				for q in sim.S.pats:
					if q.get("rush") and q.state == "wc1":
						cam.focus = Vector3(q.x + .5, 0, q.y + .5); cam.apply(); ok = true; break
			else:
				for r in sim.rooms_of("toilet"):
					if not r.get("dirty"): continue
					var cleaning = false
					for h in sim.S.staff:
						var tk = h.get("cl") if h.get("cl") else h.get("task")
						if tk and tk.get("k") == "wc" and is_same(tk.get("o"), r) and h.get("mop"): cleaning = true
					if ph == "dirty" or cleaning:
						cam.focus = Vector3(r.sp.patient.x + .5, 0, r.sp.patient.y + 1.0); cam.apply(); ok = true; break
			if shot_frames == 1 and not ok and dbg_watch_n < dbg_wmax: shot_frames = 2
		elif dbg_watch.begins_with("seat:"):
			# debug: follow someone seated on a given seat kind (sofa / chair / bench ...)
			var ok = false
			if dbg_watch_n % 120 == 0:
				for q in sim.S.staff + sim.S.pats:
					if q.get("vs"): print("SEATW ", q.id, " ", q.vs.pose, " ", q.vs.ph, " ", q.vs.t, " ", q.vs.get("sp"))
			for q in sim.S.staff + sim.S.pats:
				var qv = q.get("vs")
				if qv and qv.ph == "sat" and qv.pose == "sit" and qv.get("sp") and str(qv.sp.get("seat")) == dbg_watch.substr(5) and float(qv.t) > 1.2:
					cam.focus = Vector3(q.x + .5, 0, q.y + .5); cam.apply(); ok = true; break
			if shot_frames == 1 and not ok and dbg_watch_n < dbg_wmax: shot_frames = 2
		elif shot_frames == 1 and not dbg_watch.begins_with("s_") and dbg_watch_n < dbg_wmax and (hit == null or CharPuppet.procQ(hit) < dbg_watch_q):
			shot_frames = 2
	if shot_frames >= 0:
		shot_frames -= 1
		if shot_frames == 0 and shot_path != "":
			if dbg_burst_n > 0:
				burst_i = 0; burst_wait = 0
				shot_frames = -1
			else:
				get_viewport().get_texture().get_image().save_png(shot_path)
				get_tree().quit()
	if burst_i >= 0:
		burst_wait -= 1
		if burst_wait <= 0:
			get_viewport().get_texture().get_image().save_png(shot_path.replace(".png", "_%02d.png" % burst_i))
			burst_i += 1; burst_wait = dbg_burst_step
			if burst_i >= dbg_burst_n: get_tree().quit()

func _events() -> void:
	var ev: Array = sim.events
	if ev.is_empty(): return
	sim.events = []
	for e in ev:
		match e[0]:
			"snd": snd(e[1])
			"voice_pa":
				if snd_node: snd_node.queue_dispatch(e[1])
			"voice_pa_resolved":
				if snd_node: snd_node.withdraw_dispatch(str(e[1]))
			"won":
				if hud._room_guide_open or hud._inbox_modal_open: hud.close_modal()
				_mark_done(sim.S.lv)
				save_game(true)
				hud.show_win()
			"stars":
				_save_stars(int(e[1][0]), int(e[1][1]))
				save_game(true)
			"lost":
				if hud._room_guide_open or hud._inbox_modal_open: hud.close_modal()
				_delete_save(sim.S.lv)
				hud.show_lose(e[1])
			"modal": hud.show_info("", str(e[1]))
			"vip_report":
				if not auto_play and not boot_check and shot_path == "":
					hud.show_vip_report(e[1])
			"autosave": save_game(true)
			"quake": cam.shake(1.2)
			"explode": cam.shake(0.6)
			"explode_at":
				cam.shake(0.75)
				view.spawn_explosion_fx(float(e[1][0]), float(e[1][1]))
			"died": view.on_died(e[1])
			"healed": view.on_healed(e[1])
			"room_stage": view.stage_room(int(e[1][0]), bool(e[1][1]))
			"sneeze_fx": view.spawn_sneeze_fx(float(e[1][0]), float(e[1][1]))
			"hearts_fx": view.spawn_hearts_fx(float(e[1][0]), float(e[1][1]), int(e[1][2]))
			"throw_prop": view.spawn_thrown_prop(float(e[1][0]), float(e[1][1]), float(e[1][2]), float(e[1][3]), str(e[1][4]), int(e[1][5]))
			"awards":
				if not auto_play and not boot_check and shot_path == "":
					hud.show_awards(e[1])
			"ach": _save_ach(str(e[1]))
			"challenge_result":
				var medal := int(sim.S.challenge.medal)
				if medal > 0: _save_challenge_medal(str(e[1]), medal)
				save_game(true)
				hud.show_challenge_result()

const DAY_SUN := 1.22
const DAY_COLOR := Color("#ffecc9")
const DAY_SATURATION := 1.22
const NIGHT_COLOR := Color("#c3cdec")
const NIGHT_SATURATION := .92     # with the colours of the day the hall is bright blue at night
# Room lamps on "medium" light up towards the evening: by day the sun drowns them, yet they are a quarter of the work
# of the graphics chip. "high" keeps them on round the clock.
var _dark := 0.0      # 0 by day, 1 at night
func _lamp_level() -> float:
	return 1.0 if gfx == "high" else snappedf(smoothstep(0.0, .35, _dark), .02)

func _update_lighting() -> void:
	if sun == null or env == null or env.environment == null: return
	var surroundings := env.environment
	if sim.S.get("power_outage") != null:
		sun.light_energy = 0.34 + 0.14 * absf(sin(Time.get_ticks_msec() / 110.0))
		sun.light_color = Color("#d8e4ff")
		env.environment.ambient_light_energy = 0.28
		surroundings.adjustment_saturation = 1.15     # else it stays as the hour of the failure left it
		return
	if not day_night_on or not dbg_sh.is_empty() or shot_path != "":
		sun.light_energy = DAY_SUN
		sun.light_color = DAY_COLOR
		surroundings.adjustment_saturation = DAY_SATURATION
		surroundings.ambient_light_energy = 0.34
		surroundings.background_color = ClinicBiomes.ground_color(sim) if (sim and not sim.S.is_empty()) else Color("#427435")
		_dark = 0.0
		view.set_lamp_level(_lamp_level())
		return
	if sim.S.is_empty(): return
	var hour := Sim.Duty.hour(sim)
	var dark := maxf(1.0 - smoothstep(5.0, 8.0, hour), smoothstep(19.0, 23.0, hour))
	_dark = dark
	view.set_lamp_level(_lamp_level())
	var twilight := sin(dark * PI)
	var color := DAY_COLOR.lerp(Color("#ffc088"), twilight * .67)
	sun.light_energy = lerpf(DAY_SUN, .40, dark)
	sun.light_color = color.lerp(NIGHT_COLOR, dark)
	surroundings.adjustment_saturation = lerpf(DAY_SATURATION, NIGHT_SATURATION, dark)
	surroundings.ambient_light_energy = lerpf(.34, .38, dark)
	surroundings.background_color = ClinicBiomes.ground_color(sim).lerp(Color("#243556"), dark)

func _pan_keys(dt: float) -> void:
	if not in_game or cam == null or hud == null or hud.modal_bg.visible: return
	if get_viewport().gui_get_focus_owner() is LineEdit: return
	var dz := 0.0
	if Input.is_physical_key_pressed(KEY_Z) or Input.is_key_pressed(KEY_PAGEUP) or Input.is_key_pressed(KEY_MINUS) or Input.is_key_pressed(KEY_KP_SUBTRACT):
		dz += 1.0
	if Input.is_physical_key_pressed(KEY_X) or Input.is_key_pressed(KEY_PAGEDOWN) or Input.is_key_pressed(KEY_EQUAL) or Input.is_key_pressed(KEY_KP_ADD):
		dz -= 1.0
	if dz != 0.0:
		cam.zoom = clampf(cam.zoom * pow(1.85, dz * dt), cam.min_zoom, cam.max_allowed_zoom())
		cam.apply()
	var mv := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): mv.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): mv.x += 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): mv.y += 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): mv.y -= 1.0
	if mv == Vector2.ZERO: return
	mv = mv.normalized()
	var right := cam.global_transform.basis.x
	var fwd := Vector3(-cam.dir.x, 0.0, -cam.dir.z).normalized()
	var spd: float = cam.size * 0.85 * dt
	cam.focus += (right * mv.x + fwd * mv.y) * spd
	cam.apply()

func toggle_high_cam() -> void:
	if cam == null or sim == null or sim.S.is_empty(): return
	var S: Dictionary = sim.S
	var vsz := get_viewport().get_visible_rect().size
	var high_z := clampf((float(S.w) + float(S.h)) * (0.72 if vsz.y > vsz.x else 0.94) + 8.0, 44.0, cam.max_allowed_zoom())
	cam.map_size = Vector2(S.w, S.h)
	if cam.zoom < high_z * 0.78:
		cam.focus = Vector3(float(S.w) * 0.5, 0.0, float(S.h) * 0.52)
		cam.zoom = high_z
		sim.msg("🔭 Камера поднята над всей больницей")
	else:
		home_cam()
		sim.msg("🔍 Рабочая высота камеры")
	cam.apply()
	snd("click")

func rotate_cam(step := 1) -> void:
	if cam == null: return
	var q: int = cam.rotate_step(step)
	snd("click")
	const DIRS_RU := ["Юго-Восток", "Юго-Запад", "Северо-Запад", "Северо-Восток"]
	if sim and not sim.S.is_empty():
		sim.msg("🔄 Камера: %s (%d°)" % [DIRS_RU[q], q * 90])

func _unhandled_key_input(e: InputEvent) -> void:
	if not (e is InputEventKey): return
	var ke: InputEventKey = e
	if not ke.pressed or ke.echo: return
	if get_viewport().gui_get_focus_owner() is LineEdit: return
	if ke.keycode == KEY_ESCAPE and go_back():
		get_viewport().set_input_as_handled()
		return
	if not in_game or hud == null or hud.modal_bg.visible or sim == null or sim.S.is_empty(): return
	match ke.keycode:
		KEY_SPACE:
			set_speed(1 if sim.speed == 0 else 0)
			get_viewport().set_input_as_handled()
		KEY_1:
			set_speed(1); get_viewport().set_input_as_handled()
		KEY_2:
			set_speed(2); get_viewport().set_input_as_handled()
		KEY_3:
			set_speed(4); get_viewport().set_input_as_handled()
		KEY_Q:
			rotate_cam(-1); get_viewport().set_input_as_handled()
		KEY_E:
			rotate_cam(1); get_viewport().set_input_as_handled()
		KEY_V, KEY_HOME:
			toggle_high_cam(); get_viewport().set_input_as_handled()
		KEY_Z:
			if ke.ctrl_pressed:
				undo_last_action()
				get_viewport().set_input_as_handled()
		KEY_R:
			if ghost != null: ghost_door()
			elif item_mode != null or addon_mode != "": item_rotate()
			else: rotate_cam(1)
			get_viewport().set_input_as_handled()
		KEY_H:
			if view:
				var hm: String = view.cycle_heatmap()
				sim.msg("🗺 Тепловая карта: " + WorldView.HEATMAP_TITLES.get(hm, "Выкл"))
				hud._hud()
			get_viewport().set_input_as_handled()
		KEY_I, KEY_M:
			if hud and LevelMissions.is_enabled(sim):
				hud.show_inbox()
				get_viewport().set_input_as_handled()

# Esc and the Android "Back" button: cancel a placement, close a panel or a window, otherwise open the menu.
# Returns false when there is nothing to go back to (the level picker with no game behind it).
func go_back() -> bool:
	if hud == null or sim == null or sim.S.is_empty(): return false
	if claw_id >= 0 or ghost != null or item_mode != null or addon_mode != "":
		cancel_modes()
	elif hud.panel.visible:
		hud.close_panel()
	elif hud.modal_bg.visible:
		if not in_game: return false
		resume_level()
	elif in_game:
		hud.show_menu()
	else:
		return false
	return true

func snd(n: String) -> void:
	if snd_node: snd_node.play(n)
func click() -> void: snd("click")

func set_speed(s: int) -> void:
	if s > 0 and not in_game and not auto_play: return # the backdrop behind the level picker never runs
	if sim.S.get("lost") and s > 0: return
	if sim.S.get("won") and s > 0 and hud.modal_bg.visible: return
	sim.speed = s

func on_modal_closed() -> void:
	pass

func _dbg_ui() -> void:
	for u in dbg_ui.split("+", false):
		var a = u.split(":")
		match a[0]:
			"rooms": hud.show_rooms()
			"overview": hud.show_room_overview()
			"hire": hud.show_hire()
			"staff": hud.show_staff()
			"goals": hud.show_goals()
			"inbox": hud.show_inbox(int(a[1]) if a.size() > 1 else -1)
			"stages": hud.show_inbox(-1, "stages")
			"wings": hud.show_wings()
			"menu": hud.show_menu()
			"journal": hud.show_journal()
			"levels": hud.show_levels()
			"win": hud.show_win()
			"lose": hud.show_lose("Репутация упала ниже допустимой.")
			"ghost": start_room(a[1])
			"ok":
				ghost_ok(); print("GHOST after ok: ", ghost, " rooms ", sim.S.rooms.size())
			"item": pick_item(a[1])
			"pat":
				for p in sim.S.pats:
					if p.state == a[1] if a.size() > 1 else true:
						hud.show_sel({"k": "pat", "id": p.id}); break
			"room":
				var r = sim.first_room(a[1])
				if r: hud.show_sel({"k": "room", "id": r.id})

# ---------- levels / progress ----------
func progress() -> Dictionary:
	var j = _read_dict(prog_file)
	if j == null: j = _read_dict(prog_file + ".bak")
	if j == null: return {"done": [], "stars": {}, "ach": [], "challenge_medals": {}}
	var done = []
	for x in j.get("done", []): done.append(int(x))
	var stars := {}
	var raw_stars = j.get("stars", {})
	if raw_stars is Dictionary:
		for k in raw_stars: stars[str(k)] = int(raw_stars[k])
	var ach := []
	var raw_ach = j.get("ach", [])
	if raw_ach is Array:
		for a in raw_ach:
			var ak := str(a)
			if not ach.has(ak): ach.append(ak)
	var medals = j.get("challenge_medals", {})
	return {"done": done, "stars": stars, "ach": ach, "challenge_medals": medals if medals is Dictionary else {}}

static func _read_dict(path: String) -> Variant:
	if not FileAccess.file_exists(path): return null
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(path)) != OK: return null
	return parser.data if parser.data is Dictionary else null

# Campaign progress is written the same way as level saves (temp file + rename, previous copy kept in .bak):
# a crash or an app kill mid-write must not wipe unlocked levels, stars and medals.
func _write_progress(p: Dictionary) -> void:
	var backup := FileAccess.get_file_as_string(prog_file) if _read_dict(prog_file) != null else ""
	if SaveStore.replace_text(prog_file, JSON.stringify(p), backup) != OK and sim:
		sim.msg("⚠ Не удалось сохранить прогресс кампании", true)

func _save_challenge_medal(mode: String, medal: int) -> void:
	var p := progress()
	p.challenge_medals[mode] = maxi(int(p.challenge_medals.get(mode, 0)), medal)
	_write_progress(p)

func _save_ach(aid: String) -> void:
	if aid == "": return
	var p := progress()
	if not p.ach.has(aid):
		p.ach.append(aid)
		_write_progress(p)

func _mark_done(i: int) -> void:
	var p = progress()
	if not i in p.done: p.done.append(i)
	var cur := maxi(1, int(sim.S.get("stars", 1)))
	p.stars[str(i)] = maxi(int(p.stars.get(str(i), 0)), cur)
	_write_progress(p)

func _save_stars(i: int, count: int) -> void:
	var p = progress()
	p.stars[str(i)] = maxi(int(p.stars.get(str(i), 0)), count)
	_write_progress(p)

func star_count(i: int) -> int:
	var p := progress()
	var saved := int(p.stars.get(str(i), 0))
	if saved > 0: return saved
	return 1 if i in p.done else 0

func unlocked(i: int) -> bool:
	return i == 0 or (i - 1) in progress().done

# The game being replaced (another level, the sandbox, a challenge) keeps its last minute of play.
func _save_before_switch() -> void:
	if in_game and not sim.S.is_empty(): save_game(true)

func start_level(i: int, show_intro := true) -> void:
	_save_before_switch()
	hud.close_modal()
	hud.close_panel()
	cancel_modes()
	sim.newGame(i)
	if perf_overlay: perf_overlay.reset_session()
	if show_intro or dbg_missions:
		LevelMissions.enable(sim)
	_after_new()
	var intro = sim.L().get("intro")
	if show_intro and intro:
		set_speed(0)
		hud.show_info("🏥 " + sim.L().name, str(intro) + "\n\n" + hud.goal_line(sim.L().goals), func(): set_speed(1))
	else:
		set_speed(1)

func start_sandbox() -> void:
	_save_before_switch()
	hud.close_modal()
	hud.close_panel()
	cancel_modes()
	TycoonSystems.setup_sandbox(sim)
	_after_new()
	set_speed(1)

func start_challenge(mode: String) -> void:
	var next := Sim.new()
	next.load_data()
	if not Sim.Challenges.setup(next, mode):
		hud.show_info("Испытание", "Не удалось подготовить больницу для этого сценария.")
		return
	_save_before_switch()
	hud.close_modal()
	hud.close_panel()
	cancel_modes()
	sim = next
	view.sim = sim
	hud.sim = sim
	_after_new()
	save_game(true)
	set_speed(0)
	var definition: Dictionary = Sim.Challenges.MODES[mode]
	hud.show_info(str(definition.name), str(definition.objective), func(): set_speed(1))

func _after_new() -> void:
	in_game = true
	autosave_t = 0.0
	adaptive_quality.reset()
	undo_stack.clear()
	sim.events.clear()
	if snd_node: snd_node.reset_dispatch()
	view.reset_level()
	hud.reset_msgs()
	home_cam()
	if auto_play:
		ap = AutoPlayer.new(sim)

func show_levels() -> void:
	set_speed(0)
	hud.show_levels()

func resume_level() -> void:
	if sim.S.lost:
		hud.show_lose(sim.loss_reason())
		return
	var resume_speed: int = hud._guide_resume_speed if hud._room_guide_open else (int(sim.speed) if hud._inbox_modal_open else 1)
	hud.close_modal()
	set_speed(resume_speed)

func focus_room(id: int) -> void:
	var r = sim.room_by_id(id)
	if r == null: return
	view.mark_room(id)
	cam.focus = Vector3(r.x + r.w * 0.5, 0, r.y + r.h * 0.5)
	cam.apply()
	hud.close_panel()

func focus_patient(id: int) -> void:
	var patient = sim.pat_by_id(id)
	if not patient: return
	view.mark_patient(id)
	cam.focus = Vector3(float(patient.x) + .5, 0.0, float(patient.y) + .5)
	cam.apply()
	hud.show_sel({"k": "pat", "id": id})

# What the player sees first and comes back to: the busiest part of the hospital, close enough to tell people apart.
# With hardly anybody there it is the built part with the entrance; on an empty plot, the entrance and the hall behind it.
const HOME_ZOOM := 16.0
const HOME_ZOOM_MAX := 22.0
const HOME_PEOPLE := 6
func home_cam() -> void:
	var S: Dictionary = sim.S
	cam.map_size = Vector2(S.w, S.h)
	var screen := get_viewport().get_visible_rect().size
	var area: Rect2 = hud.map_area()
	var wide := 1.0 if screen.y > screen.x else 1.4
	cam.zoom = HOME_ZOOM * wide
	cam.apply()   # the tilt goes with the height: measure with that of the new frame, not of the one the camera comes from
	# the ground as the camera sees it: x to the right, y away from the viewer, both in metres
	var right := Vector2(cam.global_basis.x.x, cam.global_basis.x.z).normalized()
	var away := -Vector2(cam.dir.x, cam.dir.z).normalized()
	var flat := func(p: Vector2) -> Vector2: return Vector2(p.dot(right), p.dot(away))
	var sight := Vector2(area.size.x, area.size.y / cam.dir.y) / screen.x   # what one metre of zoom shows of the ground
	var entrance: Vector2 = flat.call(Vector2(float(S.ent.x) + .5, float(S.ent.y)))
	var people: Array[Vector2] = []
	for e in S.staff + S.pats:
		if e.get("state", "") not in ["shift_home", "shift_exit", "gone"] and float(e.y) < float(S.ent.y):
			people.append(flat.call(Vector2(float(e.x) + .5, float(e.y) + .5)))
	var seen: Array[Vector2] = []
	var zoom := HOME_ZOOM
	if people.size() >= HOME_PEOPLE:
		# the frame around one of the people that holds the most of the others; of equal ones, the nearest to the entrance
		var half := sight * HOME_ZOOM * wide * .45
		var best := -INF
		for c in people:
			var inside := people.filter(func(p: Vector2) -> bool: return absf(p.x - c.x) < half.x and absf(p.y - c.y) < half.y)
			var score := float(inside.size()) - c.distance_to(entrance) * .001
			if score > best:
				best = score
				seen.assign(inside)
	else:
		seen.append(entrance)
		for r in S.rooms:
			for k: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN, Vector2.ONE]:
				seen.append(flat.call(Vector2(r.x, r.y) + k * Vector2(r.w, r.h)))
		if S.rooms.is_empty():
			for k: Vector2 in [Vector2(-8, 0), Vector2(8, 0), Vector2(-8, -14), Vector2(8, -14)]:
				seen.append(flat.call(Vector2(float(S.ent.x) + .5, float(S.ent.y)) + k))
	var box := Rect2(seen[0], Vector2.ZERO)
	for p in seen: box = box.expand(p)
	if people.size() < HOME_PEOPLE:
		zoom = clampf(maxf(box.size.x / sight.x, box.size.y / sight.y) / wide * 1.1, HOME_ZOOM, HOME_ZOOM_MAX)
	var middle := box.get_center()
	# The street outside is not to take more than about a third of the picture, as long as nobody chosen above leaves it.
	var shown := sight * zoom * wide
	var depth := float(S.ent.y) - (right * middle.x + away * middle.y).y
	var spare := maxf(0.0, shown.y * .45 - box.size.y * .5)
	middle.y -= signf(away.y) * clampf((minf(shown.x, shown.y) * .3 - depth) / absf(away.y), 0.0, spare)
	var ground := right * middle.x + away * middle.y
	cam.zoom = zoom * wide
	cam.place(Vector3(ground.x, 0, ground.y), area.get_center())

# The middle of the map from the old height. Measurements and harness pictures are framed by it, so it stays as it was.
func center_cam() -> void:
	var S: Dictionary = sim.S
	cam.map_size = Vector2(S.w, S.h)
	cam.focus = Vector3(float(S.w) * 0.5, 0, float(S.h) * 0.58)
	var vsz = get_viewport().get_visible_rect().size
	cam.zoom = 22.0 if vsz.y > vsz.x else 31.0
	cam.apply()

# ---------- saves ----------
func slot_path_for(lv: int, slot_i: int) -> String:
	var suf := "" if slot_i <= 0 else ("_S" + str(slot_i))
	return storage_dir + SAVE_KEY + "_L" + str(lv) + suf + ".json"
func slot_path(lv: int) -> String:
	return slot_path_for(lv, active_slot)
func has_save(lv: int) -> bool:
	var path := slot_path(lv)
	return FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak")
func has_save_in_slot(lv: int, slot_i: int) -> bool:
	var path := slot_path_for(lv, slot_i)
	return FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak")
func set_save_slot(sl: int) -> void:
	active_slot = clampi(sl, 0, 2)
	_save_settings()
	if sim and not sim.S.is_empty():
		sim.msg("💾 Активен слот сохранения №%d" % (active_slot + 1))
func _last_lv() -> int:
	var st = _settings()
	return int(st.get("last", -1))
func _delete_save(lv: int) -> void:
	var path := slot_path(lv)
	for file in [path, path + ".bak"]:
		if FileAccess.file_exists(file): DirAccess.remove_absolute(file)

func save_game(silent: bool) -> void:
	if sim.S.get("lost"):
		if not silent: sim.msg("Проигранную игру нельзя сохранить")
		return
	var mode: String = str(sim.S.get("challenge", {}).get("mode", ""))
	if mode != "":
		if not _write_challenge(mode, sim.save_json()): return
	elif _is_sandbox(sim.S):
		if not _write_sandbox(sim.save_json()): return
	elif not _write_slot(sim.S.lv, sim.save_json()): return
	if not silent: sim.msg("💾 Игра сохранена")

# ---------- sandbox saves ----------
# The sandbox is built on the last campaign map, so it used to share the level-12 slot file and overwrote it.
# It now has its own file per slot; _migrate_sandbox_saves moves old sandbox saves out of the level-12 slot.
static func _is_sandbox(state: Dictionary) -> bool:
	return bool(state.get("sandbox", false)) and not state.has("challenge")

func sandbox_path_for(slot_i: int) -> String:
	return "%s%s_sandbox_S%d.json" % [storage_dir, SAVE_KEY, slot_i]

func has_sandbox_save() -> bool:
	var path := sandbox_path_for(active_slot)
	return FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak")

func _write_sandbox(payload: String) -> bool:
	var path := sandbox_path_for(active_slot)
	var previous := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	var backup := previous if _is_sandbox(SaveStore.decode(previous, sim.D)) else ""
	if SaveStore.replace_text(path, payload, backup) == OK: return true
	sim.msg("⚠ Не удалось сохранить песочницу", true)
	return false

func load_sandbox() -> bool:
	var path := sandbox_path_for(active_slot)
	for file in [path, path + ".bak"]:
		if not FileAccess.file_exists(file): continue
		var state := SaveStore.decode(FileAccess.get_file_as_string(file), sim.D)
		if not _is_sandbox(state): continue
		if not _is_sandbox(sim.S): _save_before_switch()
		_restore_state(state)
		resume_level()
		return true
	hud.show_info("Песочница", "Не удалось прочитать сохранение.")
	return false

func _migrate_sandbox_saves() -> void:
	var lv: int = sim.D.levels.size() - 1
	for slot_i in 3:
		var legacy := slot_path_for(lv, slot_i)
		var target := sandbox_path_for(slot_i)
		if FileAccess.file_exists(target) or FileAccess.file_exists(target + ".bak"): continue
		var kept := ""   # a campaign level-12 state that survives in the old file pair
		var moved := false
		for suffix in ["", ".bak"]:
			if not FileAccess.file_exists(legacy + suffix): continue
			var text := FileAccess.get_file_as_string(legacy + suffix)
			var state := SaveStore.decode(text, sim.D)
			if _is_sandbox(state):
				moved = DirAccess.rename_absolute(legacy + suffix, target + suffix) == OK or moved
			elif kept.is_empty() and state.get("lv") == lv:
				kept = text
		if moved and not kept.is_empty() and not FileAccess.file_exists(legacy):
			SaveStore.replace_text(legacy, kept)

func challenge_path(mode: String) -> String:
	return "%s%s_challenge_%s_S%d.json" % [storage_dir, SAVE_KEY, mode, active_slot]

func has_challenge_save(mode: String) -> bool:
	var path := challenge_path(mode)
	return FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak")

func _write_challenge(mode: String, payload: String) -> bool:
	var path := challenge_path(mode)
	var previous := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	var old := SaveStore.decode(previous, sim.D)
	var backup := previous if old.get("challenge", {}).get("mode") == mode else ""
	if SaveStore.replace_text(path, payload, backup) == OK: return true
	sim.msg("⚠ Не удалось сохранить испытание", true)
	return false

func load_challenge(mode: String) -> bool:
	if not Sim.Challenges.MODES.has(mode): return false
	var path := challenge_path(mode)
	for file in [path, path + ".bak"]:
		if not FileAccess.file_exists(file): continue
		var state := SaveStore.decode(FileAccess.get_file_as_string(file), sim.D)
		if state.get("challenge", {}).get("mode") != mode: continue
		if sim.S.get("challenge", {}).get("mode") != mode: _save_before_switch()
		_restore_state(state)
		if sim.S.challenge.has("medal"): hud.show_challenge_result()
		else: resume_level()
		return true
	hud.show_info("Испытание", "Не удалось прочитать сохранение.")
	return false

func _write_slot(lv: int, text: String) -> bool:
	var path := slot_path(lv)
	var previous := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	var old := SaveStore.decode(previous, sim.D) if not previous.is_empty() else {}
	var backup := previous if old.get("lv") == lv and not _is_sandbox(old) else ""
	if SaveStore.replace_text(path, text, backup) != OK:
		sim.msg("⚠ Не удалось записать сохранение", true)
		return false
	var st := _settings()
	st.last = lv
	_write_settings(st)
	return true

func load_game(lv := -1) -> bool:
	if lv < 0 and sim.S.has("challenge"): return load_challenge(str(sim.S.challenge.mode))
	if lv < 0 and _is_sandbox(sim.S): return load_sandbox()
	if lv < 0: lv = int(sim.S.lv) if not sim.S.is_empty() else _last_lv()
	if not has_save(lv):
		sim.msg("Нет сохранения"); return false
	var path := slot_path(lv)
	for file in [path, path + ".bak"]:
		if not FileAccess.file_exists(file): continue
		var state := SaveStore.decode(FileAccess.get_file_as_string(file), sim.D)
		if state.get("lv") != lv or _is_sandbox(state): continue
		if sim.S.has("challenge") or _is_sandbox(sim.S) or int(sim.S.get("lv", -1)) != lv: _save_before_switch()
		_restore_state(state)
		sim.msg("📂 Игра загружена" if file == path else "📂 Игра восстановлена из резервной копии", true)
		return true
	sim.msg("⚠ Не удалось прочитать сохранение", true)
	return false

func _load_text(t: String) -> bool:
	var state := SaveStore.decode(t, sim.D)
	if state.is_empty():
		sim.msg("⚠ Не удалось прочитать сохранение", true)
		return false
	_restore_state(state)
	sim.msg("📂 Игра загружена")
	return true

func _restore_state(state: Dictionary) -> void:
	cancel_modes()
	hud.close_panel()
	sim.load_state(state)
	_after_new()
	if sim.S.lost:
		set_speed(0)
		hud.show_lose(sim.loss_reason())

# 45.x importer: the WebView localStorage is not reachable from a native app, so the player copies the save JSON
# (value of hohotun_trial45_save_v1_L<n>) to the clipboard / a file; both {"S":..,"v":1} and bare S are accepted.
func import_clipboard() -> void:
	var t = DisplayServer.clipboard_get().strip_edges()
	if t == "":
		hud.show_info("📋 Импорт", "Буфер обмена пуст. Скопируйте JSON сохранения 45.x (ключ " + SAVE_KEY + "_L<номер>) и нажмите снова.")
		return
	import_text(t)

func import_text(t: String) -> bool:
	var state := SaveStore.decode(t, sim.D, true)
	if state.is_empty():
		sim.msg("⚠ Не удалось прочитать импортируемое сохранение", true)
		return false
	if not state.lost:
		var payload := JSON.stringify({"S": state, "v": 1})
		if state.has("challenge"):
			if not _write_challenge(str(state.challenge.mode), payload): return false
		elif _is_sandbox(state):
			if not _write_sandbox(payload): return false
		elif not _write_slot(int(state.lv), payload): return false
	_restore_state(state)
	sim.msg("📥 Сохранение импортировано", true)
	return true

func export_clipboard() -> void:
	DisplayServer.clipboard_set(sim.save_json())
	sim.msg("📤 Сохранение скопировано в буфер обмена")

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		if sim and not sim.S.is_empty() and in_game: save_game(true)
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		# project.godot turns off application/config/quit_on_go_back: "Back" steps out of the UI first and leaves
		# the app only from the level picker with no game behind it (there is nothing to save there).
		if not go_back(): get_tree().quit()

# ---------- settings ----------
func _settings() -> Dictionary:
	var j = _read_dict(settings_file)
	return j if j != null else {}
func _write_settings(st: Dictionary) -> void:
	SaveStore.replace_text(settings_file, JSON.stringify(st))
func _load_settings() -> void:
	var st = _settings()
	sound_on = bool(st.get("sound", true))
	music_on = bool(st.get("music_on", true))
	music_vol = clampf(float(st.get("music_vol", 0.42)), 0.0, 1.0)
	sfx_vol = clampf(float(st.get("sfx_vol", 0.85)), 0.0, 1.0)
	day_night_on = bool(st.get("day_night", true))
	battery_saver = bool(st.get("battery_saver", false))
	sim_fixed = bool(st.get("sim_fixed", false))
	SimClock.fixed = sim_fixed or OS.get_cmdline_user_args().has("--fixedstep")
	perf_overlay_on = bool(st.get("perf_overlay", false))
	active_slot = clampi(int(st.get("slot", 0)), 0, 2)
	var saved_scale := int(st.get("interface_scale", 100))
	interface_scale = saved_scale if saved_scale in [90, 100, 110] else 100
	gfx = st.get("gfx", _default_graphics())
	gfx_user = st.has("gfx")
func _save_settings() -> void:
	var st = _settings()
	st.sound = sound_on
	st.music_on = music_on
	st.music_vol = music_vol
	st.sfx_vol = sfx_vol
	st.day_night = day_night_on
	st.battery_saver = battery_saver
	st.sim_fixed = sim_fixed
	st.perf_overlay = perf_overlay_on
	st.slot = active_slot
	st.interface_scale = interface_scale
	if gfx_user: st.gfx = gfx
	else: st.erase("gfx")
	_write_settings(st)
func set_interface_scale(percent: int) -> void:
	if percent not in [90, 100, 110]: return
	interface_scale = percent
	hud.apply_interface_scale()
	_save_settings()
func toggle_sound() -> void:
	sound_on = not sound_on
	snd_node.on = sound_on
	snd_node._apply_volumes()
	_save_settings()
func toggle_music() -> void:
	music_on = not music_on
	if snd_node:
		snd_node.music_on = music_on
		snd_node._apply_volumes()
	_save_settings()
func set_music_vol(v: float) -> void:
	music_vol = clampf(v, 0.0, 1.0)
	if snd_node:
		snd_node.music_vol = music_vol
		snd_node._apply_volumes()
	_save_settings()
func set_sfx_vol(v: float) -> void:
	sfx_vol = clampf(v, 0.0, 1.0)
	if snd_node:
		snd_node.sfx_vol = sfx_vol
	_save_settings()
# Normal play is capped at 60 FPS (30 with the battery saver): an uncapped phone renders frames nobody sees
# and heats up. Checks, probes and debug launches (their own storage folder) stay uncapped.
func _on_frame_start() -> void: _t_frame_start_us = Time.get_ticks_usec()
func _on_frame_logic_done() -> void: t_logic_us = Time.get_ticks_usec() - _t_frame_start_us

func _frame_cpu_ms() -> float:
	if not _render_timing: return 0.0
	return float(t_logic_us) / 1000.0 + RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid())

func _frame_gpu_ms() -> float:
	if not _render_timing: return 0.0
	return RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())

var _render_timing := false
func apply_frame_cap() -> void:
	if not _render_timing and DisplayServer.get_name() != "headless":
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
		_render_timing = true
	Engine.max_fps = (30 if battery_saver else 60) if storage_dir == "user://" else 0

func set_battery_saver(on: bool) -> void:
	battery_saver = on
	apply_frame_cap()
	_save_settings()

func set_perf_overlay(on: bool) -> void:
	perf_overlay_on = on
	_save_settings()
	_apply_perf_overlay()

func _apply_perf_overlay() -> void:
	var want := perf_overlay_on or OS.get_cmdline_user_args().has("--perf")
	if want and perf_overlay == null:
		perf_overlay = PerfOverlay.new()
		perf_overlay.game = self
		hud.add_child(perf_overlay)
	elif not want and perf_overlay != null:
		perf_overlay.queue_free()
		perf_overlay = null

func set_sim_fixed(on: bool) -> void:
	sim_fixed = on
	SimClock.fixed = on
	_save_settings()

func toggle_day_night() -> void:
	day_night_on = not day_night_on
	_save_settings()

# ---------- building & claw ----------
func cancel_modes() -> void:
	ghost_cancel()
	item_done()
	cancel_claw()

func start_claw(sid: int) -> void:
	var st = sim.staff_by_id(sid)
	if st == null or st.state in Sim.Duty.STATES or sim.staff_engaged(st): return
	cancel_modes()
	hud.close_panel()
	claw_id = sid
	if view:
		view.claw_id = sid
		view.claw_pos = Vector3(float(st.x) + 0.5, 0.0, float(st.y) + 0.5)
	snd("pickup")
	sim.msg("✋ Выберите кабинет, аппарат или место в коридоре для %s" % str(st.name))

func cancel_claw() -> void:
	claw_id = -1
	if view:
		view.claw_id = -1
		view.claw_pos = Vector3.INF

func start_remodel_room(id: int) -> void:
	var r = sim.room_by_id(id)
	if r == null: return
	var base: Dictionary = sim.room_by_id(r.par) if r.get("par") else r
	if base == null: return
	cancel_modes()
	hud.close_panel()
	remodel_id = int(base.id)
	clone_paint = ""
	ghost = {
		"type": str(base.type),
		"w": int(base.w),
		"h": int(base.h),
		"side": int(base.side),
		"x": int(base.x),
		"y": int(base.y),
	}
	sim.ui.ghost = ghost
	hud.show_build_bar_room()

func clone_room(id: int) -> void:
	var r = sim.room_by_id(id)
	if r == null: return
	var base: Dictionary = sim.room_by_id(r.par) if r.get("par") else r
	if base == null: return
	var btype := str(base.type)
	if btype == "intake" and not sim.canStartRoom(btype): return
	var need_cost: int = sim.v24Cost(btype, int(base.w), int(base.h))
	if float(sim.S.money) < need_cost:
		sim.msg("Недостаточно денег для шаблона ($%d)" % need_cost)
		snd("bad")
		return
	cancel_modes()
	hud.close_panel()
	remodel_id = -1
	clone_paint = str(base.get("paint", ""))
	ghost = {
		"type": btype,
		"w": int(base.w),
		"h": int(base.h),
		"side": int(base.side),
		"x": clampi(int(base.x) + 2, 1, maxi(1, int(sim.S.w) - int(base.w) - 1)),
		"y": clampi(int(base.y) + 2, 1, maxi(1, int(sim.S.h) - int(base.h) - 1)),
		"cloned": true,
	}
	sim.ui.ghost = ghost
	hud.show_build_bar_room()

func valid_ghost(g: Dictionary):
	if remodel_id <= 0:
		return sim.validRoom(g)
	var orig = sim.room_by_id(remodel_id)
	if orig == null:
		return sim.validRoom(g)
	return Wave3Systems.remodel_problem(sim, orig, g)

func ghost_cost(g: Dictionary) -> int:
	var nc: int = sim.roomBuildCost(g)
	if remodel_id <= 0: return nc
	var orig = sim.room_by_id(remodel_id)
	if orig == null: return nc
	var oc: int = sim.roomBuildCost(orig)
	return maxi(0, nc - oc)

func start_room(type: String) -> void:
	if type == "intake" and not sim.canStartRoom(type): return
	item_done()
	var d: Dictionary = sim.drm(type)
	if sim.roomLocked(type):
		sim.msg("🔬 Сначала исследуйте «" + d.name + "»"); snd("bad"); return
	if sim.S.money < d.cost:
		sim.msg("Недостаточно денег"); return
	hud.close_panel()
	var c = cam.focus
	ghost = {"type": type, "w": int(d.min[0]) + 2, "h": int(d.min[1]) + 2, "side": 0, "x": int(floor(c.x)) - 2, "y": int(floor(c.z)) - 2}
	if type == "reception" and sim.validRoom(ghost) != null:
		var initial: Dictionary = ghost.duplicate()
		for offset in [0, -8, 8, -13, 13]:
			ghost.x = clampi(int(sim.S.ent.x) + offset - int(ghost.w / 2), 1, int(sim.S.w) - int(ghost.w) - 1)
			ghost.y = int(sim.S.h) - int(ghost.h) - 4
			if sim.validRoom(ghost) == null:
				cam.focus = Vector3(ghost.x + ghost.w * .5, 0, ghost.y + ghost.h * .5)
				cam.apply()
				break
		if sim.validRoom(ghost) != null: ghost = initial
	if type == "intake":
		ghost.y = sim.S.h - 1 - ghost.h
		for offset in [7, -7, 6, -6, 8, -8, 10, -10, 13, -13]:
			ghost.x = int(sim.S.ent.x) + int(offset) - int(ghost.w / 2)
			if sim.validRoom(ghost) == null: break
		cam.focus = Vector3(ghost.x + ghost.w * .5, 0, ghost.y + ghost.h * .5)
		cam.apply()
	sim.ui.ghost = ghost
	hud.show_build_bar_room()

func ghost_size(dw: int, dh: int) -> void:
	if ghost == null: return
	sim.gsz_clamp(ghost, dw, dh)
func ghost_preset(n: int) -> void:
	if ghost == null: return
	sim.v24Pre(ghost, n)
func ghost_door() -> void:
	if ghost == null: return
	ghost.side = (int(ghost.side) + 1) % 4
func ghost_ok() -> void:
	if ghost == null: return
	if remodel_id > 0:
		push_undo("перестройка кабинета")
		var err = Wave3Systems.remodel_room(sim, remodel_id, ghost)
		if err != null:
			pop_discard_undo()
			snd("bad"); return
		Wave3Systems.evaluate_achievements(sim)
		_events()
		ghost_cancel()
		return
	var saved_paint := clone_paint
	var was_clone := bool(ghost.get("cloned", false))
	push_undo("постройка «%s»" % str(sim.drm(str(ghost.type)).get("name", "кабинет")))
	var r = sim.buildRoom(ghost)
	if r is String:
		pop_discard_undo()
		snd("bad"); return
	if saved_paint != "":
		var built = sim.roomAt(ghost.x, ghost.y)
		if built: Wave3Systems.set_room_paint(sim, int(built.id), saved_paint)
	if was_clone:
		sim.S.remodels = int(sim.S.get("remodels", 0)) + 1
		Wave3Systems.evaluate_achievements(sim)
		_events()
	# built (v25 buildRoom returns null on success): leave build mode, no new ghost
	snd("build")
	ghost_cancel()
func ghost_cancel() -> void:
	ghost = null
	_gh_key = ""
	ghost_route_hint = ""
	ghost_detour = ""
	remodel_id = -1
	clone_paint = ""
	drag_corner = -1
	sim.ui.ghost = null
	hud.hide_build_bar()
	for c in ghost_node.get_children(): c.queue_free()

func push_undo(label: String) -> void:
	if sim == null or sim.S.is_empty(): return
	undo_stack.append({"label": label, "state": sim.S.duplicate(true)})
	while undo_stack.size() > MAX_UNDO:
		undo_stack.pop_front()
	if hud: hud._hud()

func pop_discard_undo() -> void:
	if not undo_stack.is_empty():
		undo_stack.pop_back()
	if hud: hud._hud()

func can_undo() -> bool:
	return not undo_stack.is_empty() and sim != null and not sim.S.is_empty()

func last_undo_label() -> String:
	if undo_stack.is_empty(): return ""
	return str(undo_stack.back().get("label", "действие"))

func undo_last_action() -> bool:
	if undo_stack.is_empty() or sim == null: return false
	var snap: Dictionary = undo_stack.pop_back()
	var prev_item = item_mode
	var prev_addon := addon_mode
	var prev_ghost = ghost.duplicate(true) if ghost != null else null
	cancel_modes()
	if hud: hud.close_panel()
	sim.S = snap.state.duplicate(true)
	sim.S.nid = int(sim.S.get("nid", 1)) + 1
	sim.invBlk()
	if view:
		for pup in view.puppets.values():
			if is_instance_valid(pup):
				pup._chair_ref = null
				pup._chair_piv = null
		view._structure_sig = ""
		view.sig = ""
		view._tiles = {}
		view._nav_grid = null
		view._lit_sig = ""
	if prev_addon != "":
		addon_mode = prev_addon
		sim.ui.mode = {"addon": prev_addon}
		if hud: hud.show_build_bar_item(prev_addon, true)
		_item_ghost_rebuild()
	elif prev_item != null:
		item_mode = prev_item
		sim.ui.mode = {"item": prev_item}
		if hud: hud.show_build_bar_item(str(prev_item), false)
		_item_ghost_rebuild()
	elif prev_ghost != null:
		ghost = prev_ghost
		sim.ui.ghost = ghost
		if hud: hud.show_build_bar_room()
	if hud: hud._hud()
	sim.msg("↩ Отменено: " + str(snap.get("label", "действие")))
	snd("click")
	return true

func sell_room(room_id: int) -> void:
	var r = sim.room_by_id(room_id)
	if r == null: return
	var rname: String = str(sim.drm(str(r.type)).get("name", "кабинет"))
	push_undo("продажа «%s»" % rname)
	sim.sellRoom(room_id)
	if hud:
		hud.close_panel()
		hud._hud()

func sell_room_addon(room_id: int, item_index: int) -> bool:
	push_undo("продажа предмета в кабинете")
	if not RoomAddons.sell_custom_item(sim, room_id, item_index):
		pop_discard_undo()
		return false
	if hud: hud._hud()
	return true

func rotate_corridor_item(idx: int) -> bool:
	if idx < 0 or idx >= sim.S.items.size(): return false
	var it: Dictionary = sim.S.items[idx]
	var cur_d: int = int(it.get("dir", 1))
	var next_d: int = (cur_d + 1) % 4
	var it_type: String = str(it.get("type", ""))
	var new_fp: Array = sim.fpDir(it_type, next_d)
	var old_dir = it.get("dir")
	var old_fp = it.get("fp")
	push_undo("поворот предмета")
	it.dir = next_d
	it.fp = new_fp
	sim.S.nid = int(sim.S.get("nid", 1)) + 1
	sim.invBlk()
	var blocked := false
	for t in sim.tilesOf(int(it.x), int(it.y), new_fp):
		var tx: int = int(t[0]); var ty: int = int(t[1])
		if tx < 0 or ty < 0 or tx >= sim.S.w or ty >= sim.S.h - 1 or sim.isHole(tx, ty) or sim.roomAt(tx, ty):
			blocked = true; break
		for oi in sim.S.items.size():
			if oi == idx: continue
			var other: Dictionary = sim.S.items[oi]
			var ofp: Array = other.get("fp") if other.get("fp") != null else sim.fpOf(str(other.type))
			for ot in sim.tilesOf(int(other.x), int(other.y), ofp):
				if int(ot[0]) == tx and int(ot[1]) == ty:
					blocked = true; break
			if blocked: break
		if blocked: break
	if blocked or not sim.paths_ok():
		it.dir = old_dir
		it.fp = old_fp
		sim.invBlk()
		pop_discard_undo()
		sim.msg("Нет места для поворота предмета")
		snd("bad")
		return false
	snd("click")
	if hud: hud._hud()
	return true

func sell_corridor_item(idx: int) -> bool:
	if idx < 0 or idx >= sim.S.items.size(): return false
	var it: Dictionary = sim.S.items[idx]
	var tname: String = str(sim.D.items.get(str(it.type), {}).get("name", "Предмет"))
	var cost: int = int(sim.D.items.get(str(it.type), {}).get("cost", 0))
	var refund: int = roundi(float(cost) * 0.5)
	push_undo("продажа «%s»" % tname)
	sim.S.items.remove_at(idx)
	sim.cash("building", float(refund))
	sim.S.nid = int(sim.S.get("nid", 1)) + 1
	sim.invBlk()
	snd("cash")
	sim.msg("♻ Предмет «%s» продан (+$%d)" % [tname, refund])
	if hud: hud._hud()
	return true

func pick_item(k: String) -> void:
	ghost_cancel()
	addon_mode = ""
	item_mode = k
	sim.ui.mode = {"item": k}
	hud.close_panel()
	ig = Vector2i(int(floor(cam.focus.x)), int(floor(cam.focus.z)))
	hud.show_build_bar_item(k, false)
	_item_ghost_rebuild()

func pick_addon(addon_id: String, target_room_id := -1) -> void:
	if not RoomAddons.CATALOG.has(addon_id): return
	ghost_cancel()
	item_mode = null
	addon_mode = addon_id
	sim.ui.mode = {"addon": addon_id}
	hud.close_panel()
	var target_r = sim.room_by_id(target_room_id) if target_room_id > 0 else null
	if target_r == null:
		target_r = sim.roomAt(int(floor(cam.focus.x)), int(floor(cam.focus.z)))
	var base = RoomAddons.base_room(sim, target_r)
	if base != null:
		var inner: Dictionary = sim.inner(base)
		var found := false
		for yy in range(int(inner.y), int(inner.y) + int(inner.h)):
			for xx in range(int(inner.x), int(inner.x) + int(inner.w)):
				if RoomAddons.placement_problem(sim, addon_id, xx, yy, null) == null:
					ig = Vector2i(xx, yy)
					found = true
					break
			if found: break
		if not found:
			ig = Vector2i(int(base.x) + int(base.w / 2), int(base.y) + int(base.h / 2))
		cam.focus = Vector3(float(base.x) + float(base.w) * 0.5, 0.0, float(base.y) + float(base.h) * 0.5)
		cam.apply()
	else:
		ig = Vector2i(int(floor(cam.focus.x)), int(floor(cam.focus.z)))
	hud.show_build_bar_item(addon_id, true)
	_item_ghost_rebuild()

func item_rotate() -> void:
	sim.v41Rot()
	_item_ghost_rebuild()

func item_confirm() -> void:
	if addon_mode != "":
		var def: Dictionary = RoomAddons.addon_def(addon_mode)
		push_undo("оснащение «%s»" % str(def.get("name", addon_mode)))
		var res = RoomAddons.place(sim, addon_mode, ig.x, ig.y, sim.ui.get("v41rot"))
		if res is Dictionary:
			snd("build")
			_item_ghost_rebuild()
		else:
			pop_discard_undo()
		return
	if item_mode == null: return
	var iname: String = str(sim.D.items.get(str(item_mode), {}).get("name", "предмет"))
	push_undo("установка «%s»" % iname)
	var res2 = sim.placeItem(item_mode, ig.x, ig.y, sim.ui.get("v41rot"))
	if res2 is Dictionary:
		snd("build")
		_item_ghost_rebuild()
	else:
		pop_discard_undo()

func item_done() -> void:
	item_mode = null
	addon_mode = ""
	sim.ui.mode = null
	hud.hide_build_bar()
	for c in item_ghost.get_children(): c.queue_free()

var _ig_key = ""
func _item_ghost_rebuild() -> void:
	for c in item_ghost.get_children(): c.queue_free()
	_ig_key = ""

var _gh_key = ""
const BuildRoutes = preload("res://scripts/view/build_routes.gd")
const Detours = preload("res://scripts/view/detours.gd")
var detours := Detours.new()
var ghost_route_hint := ""
var ghost_detour := ""      # advice only: the room can be built all the same
var _gh_mat_ok: StandardMaterial3D
var _gh_mat_bad: StandardMaterial3D
var _gh_mat_warn: StandardMaterial3D
var _gh_mat_block: StandardMaterial3D
var _gh_mat_handle: StandardMaterial3D
var _gh_mat_handle_hot: StandardMaterial3D

func _ghost_corners(g: Dictionary) -> Array[Vector2]:
	var gx: float = float(g.x)
	var gy: float = float(g.y)
	var gw: float = float(g.w)
	var gh: float = float(g.h)
	return [
		Vector2(gx, gy),
		Vector2(gx + gw, gy),
		Vector2(gx + gw, gy + gh),
		Vector2(gx, gy + gh),
	]

func resize_ghost_from_corner(corner_idx: int, world_pt: Vector2) -> void:
	if ghost == null: return
	var min_sz: Array = sim.drm(str(ghost.type)).min
	var min_w: int = int(min_sz[0]) + 2
	var min_h: int = int(min_sz[1]) + 2
	var gx: int = int(ghost.x)
	var gy: int = int(ghost.y)
	var gw: int = int(ghost.w)
	var gh: int = int(ghost.h)
	if drag_anchor == Vector2i.ZERO and drag_corner != corner_idx:
		match corner_idx:
			0: drag_anchor = Vector2i(gx + gw, gy + gh)
			1: drag_anchor = Vector2i(gx, gy + gh)
			2: drag_anchor = Vector2i(gx, gy)
			_: drag_anchor = Vector2i(gx + gw, gy)
	var ax: int = drag_anchor.x
	var ay: int = drag_anchor.y
	var px: int = roundi(world_pt.x)
	var py: int = roundi(world_pt.y)
	match corner_idx:
		0:
			var nw0: int = clampi(ax - px, min_w, 12)
			var nh0: int = clampi(ay - py, min_h, 12)
			ghost.w = nw0; ghost.h = nh0
			ghost.x = ax - nw0; ghost.y = ay - nh0
		1:
			var nw1: int = clampi(px - ax, min_w, 12)
			var nh1: int = clampi(ay - py, min_h, 12)
			ghost.w = nw1; ghost.h = nh1
			ghost.x = ax; ghost.y = ay - nh1
		2:
			var nw2: int = clampi(px - ax, min_w, 12)
			var nh2: int = clampi(py - ay, min_h, 12)
			ghost.w = nw2; ghost.h = nh2
			ghost.x = ax; ghost.y = ay
		_:
			var nw3: int = clampi(ax - px, min_w, 12)
			var nh3: int = clampi(py - ay, min_h, 12)
			ghost.w = nw3; ghost.h = nh3
			ghost.x = ax - nw3; ghost.y = ay

func collect_ghost_obstacles(g: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var seen: Dictionary = {}
	var S: Dictionary = sim.S
	var sw: int = int(S.w)
	var sh: int = int(S.h)
	var excl: Dictionary = {}
	if remodel_id > 0:
		var orig = sim.room_by_id(remodel_id)
		if orig != null:
			for sr in sim.v25Group(orig):
				excl[int(sr.id)] = true
	var other_doors: Dictionary = {}
	for r in S.rooms:
		if r.get("par") != null or excl.has(int(r.id)):
			continue
		var dout: Dictionary = sim.doorOut(r)
		other_doors[int(dout.y) * 1000 + int(dout.x)] = true
	for oy in range(int(g.y), int(g.y) + int(g.h)):
		for ox in range(int(g.x), int(g.x) + int(g.w)):
			var bad_tile := false
			if ox < 0 or oy < 0 or ox >= sw or oy >= sh - 1 or sim.isHole(ox, oy):
				bad_tile = true
			else:
				var rr = sim.roomAt(ox, oy)
				if rr != null and not excl.has(int(rr.id)):
					bad_tile = true
				elif sim.items_cover(ox, oy) or other_doors.has(oy * 1000 + ox):
					bad_tile = true
			if bad_tile:
				var key := oy * 1000 + ox
				if not seen.has(key):
					seen[key] = true
					out.append(Vector2i(ox, oy))
	var dp := _ghost_door_tile(g)
	var d_step: Array = [[0, 1], [1, 0], [0, -1], [-1, 0]][int(g.side)]
	var dox: int = dp.x + int(d_step[0])
	var doy: int = dp.y + int(d_step[1])
	var door_bad := false
	if dox < 0 or doy < 0 or dox >= sw or doy >= sh or sim.isHole(dox, doy):
		door_bad = true
	else:
		var drr = sim.roomAt(dox, doy)
		if drr != null and not excl.has(int(drr.id)):
			door_bad = true
	if door_bad:
		var dk := doy * 1000 + dox
		if not seen.has(dk):
			seen[dk] = true
			out.append(Vector2i(dox, doy))
	return out

func _sync_ghost() -> void:
	if _gh_mat_ok == null:
		_gh_mat_ok = Geo.mat(Color(0.2, 1, 0.2, 0.28), 0.8); _gh_mat_ok.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_gh_mat_ok.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_gh_mat_bad = Geo.mat(Color(1, 0.15, 0.15, 0.3), 0.8); _gh_mat_bad.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_gh_mat_bad.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_gh_mat_warn = Geo.mat(Color(0.95, 0.72, 0.22, 0.18), 0.8); _gh_mat_warn.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_gh_mat_warn.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_gh_mat_block = Geo.mat(Color(1.0, 0.16, 0.14, 0.58), 0.45); _gh_mat_block.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_gh_mat_block.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_gh_mat_handle = Geo.mat(Color("#36b59f"), 0.35, 0.2)
		_gh_mat_handle.emission_enabled = true; _gh_mat_handle.emission = Color("#20947f"); _gh_mat_handle.emission_energy_multiplier = 0.55
		_gh_mat_handle_hot = Geo.mat(Color("#ffd147"), 0.25, 0.35)
		_gh_mat_handle_hot.emission_enabled = true; _gh_mat_handle_hot.emission = Color("#ffbf2b"); _gh_mat_handle_hot.emission_energy_multiplier = 0.9
	if ghost != null:
		var bad = valid_ghost(ghost)
		if remodel_id <= 0 and sim.roomLocked(ghost.type): bad = "не исследовано"
		if bad == null and sim.S.money < ghost_cost(ghost): bad = "не хватает денег"
		ghost_problem = str(bad) if bad != null else ""
		var key = str(ghost.type, ",", ghost.x, ",", ghost.y, ",", ghost.w, ",", ghost.h, ",", ghost.side, ",",
			ghost_problem, ",", sim.S.rooms.size(), ",", sim.S.items.size(), ",", hash(view._structure_sig), ",", remodel_id, ",", drag_corner)
		if key != _gh_key:
			_gh_key = key
			for c in ghost_node.get_children(): c.queue_free()
			var obstacles: Array[Vector2i] = collect_ghost_obstacles(ghost) if bad != null else ([] as Array[Vector2i])
			var base_m: Material = _gh_mat_ok if bad == null else (_gh_mat_warn if not obstacles.is_empty() else _gh_mat_bad)
			var gw: float = ghost.w
			var gh: float = ghost.h
			Geo.box(ghost_node, Vector3(gw - 0.04, 0.06, gh - 0.04), base_m, Vector3(ghost.x + gw / 2.0, 0.03, ghost.y + gh / 2.0), 0.0)
			# walls outline
			for e in [[Vector3(gw, 0.5, 0.18), Vector3(ghost.x + gw / 2.0, 0.25, ghost.y + 0.5)], [Vector3(gw, 0.5, 0.18), Vector3(ghost.x + gw / 2.0, 0.25, ghost.y + gh - 0.5)], [Vector3(0.18, 0.5, gh), Vector3(ghost.x + 0.5, 0.25, ghost.y + gh / 2.0)], [Vector3(0.18, 0.5, gh), Vector3(ghost.x + gw - 0.5, 0.25, ghost.y + gh / 2.0)]]:
				Geo.box(ghost_node, e[0], base_m, e[1], 0.0)
			# Exact red highlights on specific blocking tiles / corridor items / door blocks
			for ot in obstacles:
				Geo.box(ghost_node, Vector3(0.92, 0.22, 0.92), _gh_mat_block, Vector3(float(ot.x) + 0.5, 0.12, float(ot.y) + 0.5), 0.03, false)
				Geo.box(ghost_node, Vector3(0.84, 0.65, 0.84), _gh_mat_bad, Vector3(float(ot.x) + 0.5, 0.44, float(ot.y) + 0.5), 0.04, false)
			# Large touch-friendly 3D corner drag handles for resizing on phones
			var corners := _ghost_corners(ghost)
			for ci in corners.size():
				var cpt: Vector2 = corners[ci]
				var hmat: StandardMaterial3D = _gh_mat_handle_hot if drag_corner == ci else _gh_mat_handle
				Geo.cyl(ghost_node, 0.08, 0.10, 0.58, hmat, Vector3(cpt.x, 0.29, cpt.y), 12)
				Geo.cyl(ghost_node, 0.30, 0.30, 0.12, hmat, Vector3(cpt.x, 0.60, cpt.y), 16)
				Geo.box(ghost_node, Vector3(0.46, 0.05, 0.46), hmat, Vector3(cpt.x, 0.035, cpt.y), 0.02, false)
			# door marker (arrow)
			var dp = _ghost_door_tile(ghost)
			ghost_route_hint = BuildRoutes.show(ghost_node, sim, ghost, dp) if bad == null else ""
			ghost_detour = detours.on_room(sim, ghost, dp, remodel_id) if bad == null else ""
			var dm = Geo.mat(Color(1, 0.85, 0.2), 0.5)
			Geo.box(ghost_node, Vector3(0.8, 0.9, 0.8), dm, Vector3(dp.x + 0.5, 0.45, dp.y + 0.5), 0.05)
			var lab = Label3D.new()
			lab.text = sim.drm(ghost.type).name + (" (%d×%d)" % [int(ghost.w) - 2, int(ghost.h) - 2]) + ("" if bad == null else "\n⚠ " + str(bad))
			lab.font_size = 56; lab.pixel_size = 0.009; lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED; lab.outline_size = 10
			lab.no_depth_test = true
			lab.modulate = Color(0.85, 1, 0.85) if bad == null else Color(1, 0.75, 0.75)
			lab.position = Vector3(ghost.x + gw / 2.0, 1.65, ghost.y + gh / 2.0)
			ghost_node.add_child(lab)
	else:
		ghost_problem = ""
		ghost_route_hint = ""
		if item_mode == null: ghost_detour = ""
	if addon_mode != "":
		var def_a: Dictionary = RoomAddons.addon_def(addon_mode)
		var rot_a = sim.ui.get("v41rot")
		var d_a: int = int(rot_a) if rot_a != null else RoomAddons.auto_dir(sim, addon_mode, ig.x, ig.y)
		var fp_a: Array = RoomAddons.fp_for_dir(addon_mode, d_a)
		var prob_a = RoomAddons.placement_problem(sim, addon_mode, ig.x, ig.y, rot_a)
		if prob_a == null and float(sim.S.money) < float(def_a.get("cost", 0)):
			prob_a = "не хватает денег"
		var ok_a: bool = prob_a == null
		var key_a := str("addon:", addon_mode, ig, d_a, prob_a, sim.S.nid)
		if key_a != _ig_key:
			_ig_key = key_a
			for c in item_ghost.get_children(): c.queue_free()
			Furn.build(item_ghost, str(def_a.get("k", "plant")), ig.x, ig.y, fp_a, d_a)
			var m_a: Material = _gh_mat_ok if ok_a else _gh_mat_block
			Geo.box(item_ghost, Vector3(float(fp_a[0]) - 0.06, 0.06, float(fp_a[1]) - 0.06), m_a, Vector3(ig.x + float(fp_a[0]) / 2.0, 0.04, ig.y + float(fp_a[1]) / 2.0), 0.0)
			var l_a := Label3D.new()
			l_a.text = str(def_a.get("name", "")) + ("\n✓ Готово" if ok_a else "\n⚠ " + str(prob_a))
			l_a.font_size = 42; l_a.pixel_size = 0.007; l_a.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			l_a.outline_size = 8; l_a.no_depth_test = true
			l_a.modulate = Color("#c8ffd0") if ok_a else Color("#ffb0a8")
			l_a.position = Vector3(ig.x + float(fp_a[0]) / 2.0, 1.85, ig.y + float(fp_a[1]) / 2.0)
			item_ghost.add_child(l_a)
	elif item_mode != null:
		var rot = sim.ui.get("v41rot")
		var d = rot if rot != null else sim.v41AutoDir(item_mode, ig.x, ig.y)
		var fp: Array = sim.fpDir(item_mode, d if d != null else 1)
		var ok: bool = sim.v41Fits(item_mode, ig.x, ig.y, d if d != null else 1)
		var key = str(item_mode, ig, d, ok, sim.S.items.size())
		if key != _ig_key:
			_ig_key = key
			ghost_detour = detours.on_item(sim, Rect2i(ig.x, ig.y, fp[0], fp[1])) if ok else ""
			for c in item_ghost.get_children(): c.queue_free()
			Furn.build(item_ghost, item_mode, ig.x, ig.y, fp, d)
			var m: Material = _gh_mat_ok if ok else _gh_mat_block
			Geo.box(item_ghost, Vector3(fp[0] - 0.06, 0.05, fp[1] - 0.06), m, Vector3(ig.x + fp[0] / 2.0, 0.03, ig.y + fp[1] / 2.0), 0.0)
			if not ok:
				var l_i := Label3D.new()
				l_i.text = "⚠ Мешает стена или проход"
				l_i.font_size = 38; l_i.pixel_size = 0.0068; l_i.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				l_i.outline_size = 8; l_i.no_depth_test = true; l_i.modulate = Color("#ffb0a8")
				l_i.position = Vector3(ig.x + fp[0] / 2.0, 1.55, ig.y + fp[1] / 2.0)
				item_ghost.add_child(l_i)

func _ghost_door_tile(g: Dictionary) -> Vector2i:
	var cx: int = g.x + int(floor(g.w / 2.0))
	var cy: int = g.y + int(floor(g.h / 2.0))
	match int(g.side):
		0: return Vector2i(cx, g.y + g.h - 1)
		1: return Vector2i(g.x + g.w - 1, cy)
		2: return Vector2i(cx, g.y)
		_: return Vector2i(g.x, cy)

# ---------- input ----------
func _ground(sp: Vector2) -> Vector2:
	var o = cam.project_ray_origin(sp)
	var d = cam.project_ray_normal(sp)
	if absf(d.y) < 1e-5: return Vector2(-1, -1)
	var t = -o.y / d.y
	var p = o + d * t
	return Vector2(p.x, p.z)

func _on_drag_start(sp: Vector2) -> bool:
	# start dragging the room ghost (or corner resize handle) / item ghost / staff puppet ("claw")
	var w = _ground(sp)
	if ghost != null:
		var corners := _ghost_corners(ghost)
		var best_c: int = -1
		var best_dist: float = INF
		for ci in corners.size():
			var cpt: Vector2 = corners[ci]
			var s_pos: Vector2 = cam.unproject_position(Vector3(cpt.x, 0.55, cpt.y))
			var px_d: float = sp.distance_to(s_pos)
			var w_d: float = w.distance_to(cpt)
			if px_d <= 46.0 or w_d <= 0.92:
				var score: float = minf(px_d, w_d * 40.0)
				if score < best_dist:
					best_dist = score
					best_c = ci
		if best_c >= 0:
			var gx: int = int(ghost.x); var gy: int = int(ghost.y)
			var gw: int = int(ghost.w); var gh: int = int(ghost.h)
			match best_c:
				0: drag_anchor = Vector2i(gx + gw, gy + gh)
				1: drag_anchor = Vector2i(gx, gy + gh)
				2: drag_anchor = Vector2i(gx, gy)
				_: drag_anchor = Vector2i(gx + gw, gy)
			drag_corner = best_c
			drag_ghost = Vector2.ZERO
			return true
		drag_corner = -1
		if w.x >= ghost.x and w.y >= ghost.y and w.x < ghost.x + ghost.w and w.y < ghost.y + ghost.h:
			drag_ghost = Vector2(w.x - ghost.x, w.y - ghost.y)
			return true
	if (item_mode != null or addon_mode != "") and absf(w.x - ig.x - 0.5) < 1.25 and absf(w.y - ig.y - 0.5) < 1.25:
		drag_ghost = Vector2(w.x - ig.x, w.y - ig.y)
		return true
	if ghost == null and item_mode == null and addon_mode == "" and in_game and view != null and sim != null and not sim.S.is_empty():
		var pid = view.puppet_at_screen(sp, 32.0)
		if pid != null and sim.staff_by_id(pid) != null:
			claw_id = int(pid)
			view.claw_id = claw_id
			view.claw_pos = Vector3(w.x, 0.0, w.y)
			snd("pickup")
			drag_ghost = null
			return true
	drag_ghost = null
	return false

func _on_drag(sp: Vector2) -> void:
	if claw_id >= 0:
		var wc := _ground(sp)
		if view: view.claw_pos = Vector3(wc.x, 0.0, wc.y)
		return
	var w = _ground(sp)
	if ghost != null and drag_corner >= 0:
		resize_ghost_from_corner(drag_corner, w)
		return
	if drag_ghost == null: return
	if ghost != null:
		ghost.x = int(floor(w.x - drag_ghost.x + 0.5))
		ghost.y = int(floor(w.y - drag_ghost.y + 0.5))
	elif item_mode != null or addon_mode != "":
		ig = Vector2i(int(floor(w.x - drag_ghost.x + 0.5)), int(floor(w.y - drag_ghost.y + 0.5)))

func _on_drag_end(sp: Vector2) -> void:
	drag_corner = -1
	if claw_id >= 0:
		var wd := _ground(sp)
		Wave3Systems.drop_staff_at(sim, claw_id, int(floor(wd.x)), int(floor(wd.y)))
		Wave3Systems.evaluate_achievements(sim)
		_events()
		cancel_claw()

func _corr_item_at(tx: int, ty: int) -> int:
	if sim == null or sim.S.is_empty(): return -1
	for idx in sim.S.items.size():
		var it: Dictionary = sim.S.items[idx]
		var fp: Array = it.get("fp") if it.get("fp") != null else sim.fpOf(str(it.type))
		for cell in sim.tilesOf(int(it.x), int(it.y), fp):
			if int(cell[0]) == tx and int(cell[1]) == ty:
				return idx
	return -1

func _on_tap(sp: Vector2) -> void:
	var w = _ground(sp)
	var x = int(floor(w.x))
	var y = int(floor(w.y))
	if claw_id >= 0:
		Wave3Systems.drop_staff_at(sim, claw_id, x, y)
		Wave3Systems.evaluate_achievements(sim)
		_events()
		cancel_claw()
		return
	if ghost != null:
		ghost.x = x - int(floor(ghost.w / 2.0)); ghost.y = y - int(floor(ghost.h / 2.0))
		return
	if item_mode != null or addon_mode != "":
		ig = Vector2i(x, y)
		return
	var id = view.puppet_at_screen(sp, 36.0)
	if id != null:
		if sim.pat_by_id(id) != null:
			hud.show_sel({"k": "pat", "id": id}); click(); return
		if sim.staff_by_id(id) != null:
			hud.show_sel({"k": "staff", "id": id}); click(); return
	var li = sim.lotAt(x, y)
	if li != null:
		var idx: int = sim.S.lots.find(li)
		if idx >= 0 and not li.own:
			hud.show_lot(idx); click(); return
	var r = sim.roomAt(x, y)
	if r != null:
		hud.show_sel({"k": "room", "id": r.id}); click(); return
	var item_idx: int = _corr_item_at(x, y)
	if item_idx >= 0:
		hud.show_sel({"k": "corr_item", "id": item_idx}); click(); return
	var ruin = TycoonSystems.ruin_at(sim, x, y)
	if ruin != null:
		hud.show_sel({"k": "ruin", "id": int(ruin.id)}); click(); return
	hud.close_panel()
