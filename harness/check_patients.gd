# godot --headless --path . -s res://harness/check_patients.gd
# Add -- --shot=patients.png on a graphical run for a camera preview of the trio.
extends SceneTree

var failures := 0
const SHOWCASE := ["pocketwinter", "receiptfall", "moonboots"]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var shot := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="): shot = arg.substr(7)
	if not shot.is_empty() and DisplayServer.get_name() != "headless":
		await _showcase(shot)
	else:
		_test_spawn()
		_test_appearance()
		_test_treatment()
		_test_individual_reactions()
		await process_frame
	print("PATIENT_CHECK: ", "OK" if failures == 0 else "%d errors" % failures)
	quit(0 if failures == 0 else 1)

func _check(condition: bool, description: String) -> void:
	if condition: return
	failures += 1
	printerr("FAIL: ", description)

func _test_spawn() -> void:
	var sim := Sim.new()
	sim.load_data()
	sim.load_data()
	for d in Sim.PATIENT_PACK:
		_check(sim.D.diseases.filter(func(entry): return entry.id == d.id).size() == 1, d.id + " unique in catalogue")
		for i in sim.D.levels.size():
			var lv: Dictionary = sim.D.levels[i]
			var in_pool: bool = lv.diseases.has(d.id)
			_check(in_pool == (i >= d.first_level - 1 and lv.rooms.has(d.cure)), d.id + " unlock on level " + str(i + 1))
	sim.rng.seed = 145
	sim.newGame(1)
	var seen := {}
	var recent: Array[String] = []
	for i in 180:
		var p: Dictionary = sim.spawnPatient()
		_check(not recent.has(p.dis), "ordinary arrivals use available alternatives to the two latest cases")
		recent.append(p.dis)
		if recent.size() > 2: recent.pop_front()
		seen[p.dis] = true
	_check(sim.pick_arrival_disease([recent[-1]]) == recent[-1], "a narrow service still receives eligible patients")
	for id in SHOWCASE: _check(seen.has(id), id + " can appear in normal spawning")

func _test_appearance() -> void:
	var game := _scene()
	var shades := {}
	var builds := {}
	var models := {}
	for i in range(1, 9):
		var patient: Dictionary = game.sim.spawnPatient()
		patient.dis = ""
		var look := LookPool.roll(patient, "", false)
		builds[look.build] = true
		models[look.glb] = true
		var base: Color = LookPool.FACE_ALBEDO.get(look.glb, LookPool.FACE_ALBEDO.patient_a)
		var tint: Color = look.skin_tint
		var albedo := (base.srgb_to_linear() * tint.srgb_to_linear()).linear_to_srgb()
		var shade := posmod(patient.id, LookPool.SKIN_COLORS.size())
		_check(albedo.is_equal_approx(LookPool.SKIN_COLORS[shade]), "base texture maps to the same palette on " + look.glb)
		shades[shade] = true
		var puppet := game.view._make_puppet(patient, false)
		_check(not puppet.skin_mats.is_empty(), "skin material is present on " + look.glb)
		for mi in puppet.model.find_children("*", "MeshInstance3D", true, false):
			_check(mi.mesh != null and mi.mesh.get_surface_count() > 0, "patient geometry survives torso shaping")
		puppet.queue_free()
	if OS.get_environment("LOOK_GLB").is_empty():
		_check(models.size() == 3 and builds.size() == 5 and shades.size() == 7, "consecutive patients cover different models, builds and tones")
	game.queue_free()

func _scene() -> GameMain:
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.sim.rng.seed = 165
	game.sim.newGame(1)
	game.view.reset_level()
	game.hud.hide()
	game.center_cam()
	return game

func _put_patients(game: GameMain) -> Array[Dictionary]:
	var patients: Array[Dictionary] = []
	for i in SHOWCASE.size():
		var p: Dictionary = game.sim.spawnPatient()
		p.dis = SHOWCASE[i]
		p.x = float(game.sim.S.ent.x) + (i - 1) * 2.10
		p.y = float(game.sim.S.ent.y) + (1 - i) * .21
		p.yaw = .78
		p.state = "queue"
		patients.append(p)
	return patients

func _test_treatment() -> void:
	var game := _scene()
	var sim := game.sim
	sim.S.money = 150000
	var ap := AutoPlayer.new(sim)
	for type in ["ward", "pharmacy", "pump"]:
		_check(ap.tryBuild(type), "build " + type)
	var patients := _put_patients(game)
	game.view.audit_all = true
	for i in 20: game.view.sync(1.0 / 60.0)
	var cold: CharPuppet = game.view.puppets[patients[0].id]
	var paper: CharPuppet = game.view.puppets[patients[1].id]
	var moon: CharPuppet = game.view.puppets[patients[2].id]
	_check(cold.props.has("winter_scarf"), "winter wears a scarf")
	var winter_mesh := cold.model.find_child("PocketWinterReferenceSurface", true, false) as MeshInstance3D
	_check(winter_mesh != null and winter_mesh.skin != null, "winter arrives with the reference model and rig")
	_check(paper.cue.story_paper.mesh.get_surface_count() == 1, "receipt is drawn")
	_check(moon.props.has("moon_foot_l") and moon.props.has("moon_foot_r"), "moon has two boots")
	_check(moon.model.position.y > .12, "moon floats in the corridor")
	var long_paper: float = paper.cue.story_paper.mesh.get_aabb().size.length()
	for p in patients:
		var type: String = sim.D.dis[p.dis].cure
		var r: Dictionary = sim.first_room(type)
		_check(not r.is_empty(), "treatment room exists")
		var sp: Dictionary = sim.spotPatient(r)
		sim.treatNow(p.id)
		_check(p.need == type, p.dis + " sends patient to its treatment room")
		p.x = sp.x
		p.y = sp.y
		p.state = "treat"
		p.room = r.id
		p.cert = 1.0
		p.tT = sim.r_dur(p)
		p.t = p.tT * (.10 if type == "pharmacy" else .22)
		if type == "ward": p.vs = {"pose": "lie", "ph": "sat", "t": 3.0, "sp": sp}
	for i in 36: game.view.sync(1.0 / 60.0)
	_check(cold.cue.get("story_blanket") != null and cold.cue.story_blanket.visible, "ward covers the lying patient")
	_check(paper.cue.story_paper.mesh.get_aabb().size.length() < long_paper * .65, "receipt retracts after treatment")
	_check(moon.cue.story_lift < .045 and absf(moon.head_scale - 1.0) < .01, "pump lowers the boots without inflating the head")
	_check(moon.hose != null and moon.hose.visible, "pump connects a hose for the boots")
	for puppet in [cold, paper, moon]:
		var skel: Skeleton3D = puppet.skel
		for i in skel.get_bone_count():
			_check(skel.get_bone_global_pose(i).is_finite(), puppet.dis_k + " has finite pose transforms")
	for p in patients:
		var id: String = p.dis
		var type: String = sim.D.dis[id].cure
		var cash: float = sim.S.money
		var fee: float = sim.D.dis[id].fee
		var supplies := roundf(fee * (.10 if sim.drm(type).get("machine") else .065))
		sim.rng.seed = 71
		sim.finish(p, sim.first_room(type), {"skill": 100})
		_check(p.get("healed") == true and sim.S.money == cash + fee - supplies, id + " cures and earns its fee after supplies")
		_check(DisCue.icon(id) != null, id + " has a bundled icon")
		_check(LookPool.roll(p, id, false) == LookPool.roll(p, "", false), id + " keeps face and outfit after recovery")
		game.view.on_healed(p.id)
	game.view.sync(1.0 / 60.0)
	_check(game.view.emotes.filter(func(e): return e.has("story")).size() == 3, "three different recovery effects")
	for p in patients:
		var clean: CharPuppet = game.view.puppets[p.id]
		_check(clean.cue.is_empty() and clean.badge == null, p.dis + " symptoms are removed on cure")
		if p.dis == "pocketwinter":
			var recovered := clean.model.find_child("PocketWinterReferenceSurface", true, false) as MeshInstance3D
			_check(recovered != null and winter_mesh != null and recovered.mesh == winter_mesh.mesh
				and not clean.props.has("winter_scarf"), "winter keeps the same model and removes the scarf")
	var save: Dictionary = JSON.parse_string(sim.save_json())
	var loaded := Sim.new()
	loaded.load_data()
	loaded.load_state(save.S)
	for p in patients:
		var copy: Dictionary = loaded.pat_by_id(p.id)
		_check(copy.dis == p.dis and copy.get("healed") == true, p.dis + " survives save/load")
	game.queue_free()

func _test_individual_reactions() -> void:
	var game := _scene()
	var sim := game.sim
	game.view.audit_all = true
	for disease in DisCue.QUIET_RECOVERY:
		var patient: Dictionary = sim.spawnPatient()
		patient.dis = disease
		patient.state = "queue"
		patient.dir = null
		var look := LookPool.roll(patient, disease, false)
		game.view.sync(1.0 / 60.0)
		var puppet: CharPuppet = game.view.puppets.get(patient.id)
		_check(puppet != null and not puppet.cue.is_empty(), disease + " has an arrival pose")
		if puppet == null or puppet.cue.is_empty(): continue
		puppet.cue.u = .56
		game.view.sync(1.0 / 60.0)
		_check(puppet.cue.active, disease + " can take priority over idle gestures")
		_check(puppet.hand_world("hand_r").is_finite(), disease + " keeps a finite hand pose")
		DisCue.tick(puppet, 1.0 / 60.0, false, false)
		_check(not puppet.cue.active, disease + " yields to the treatment pose")
		patient.healed = true
		patient.state = "leave"
		patient.react = {"t": 1.35}
		game.view.sync(1.0 / 60.0)
		var healed: CharPuppet = game.view.puppets[patient.id]
		_check(healed.cue.is_empty() and healed.cur == healed.anim_name("Idle"), disease + " has a quiet recovery")
		_check(look == LookPool.roll(patient, "", false), disease + " retains identity on recovery")
		if disease == "selfiesyndrome":
			_check(puppet.props.has("c_phone") and healed.props.has("c_phone"), "the personal phone stays after recovery")
		sim.S.pats.erase(patient)
	game.queue_free()

func _showcase(shot: String) -> void:
	var game := _scene()
	game.set_gfx("high", false)
	game.sim.S.money = 120000
	var ap := AutoPlayer.new(game.sim)
	for type in ["reception", "gp", "staffroom"]: ap.tryBuild(type)
	_put_patients(game)
	game.cam.focus = Vector3(game.sim.S.ent.x + .50, .70, game.sim.S.ent.y + .45)
	game.cam.zoom = 7.5
	game.cam.apply()
	game.view.audit_all = true
	for i in 155:
		game.view.sync(1.0 / 60.0)
		if i < 3: await process_frame
	for puppet in game.view.puppets.values():
		if puppet.badge:
			puppet.badge.visible = true
			puppet.badge.modulate.a = 1.0
	await RenderingServer.frame_post_draw
	_check(root.get_texture().get_image().save_png(shot) == OK, "write preview")
	game.queue_free()
