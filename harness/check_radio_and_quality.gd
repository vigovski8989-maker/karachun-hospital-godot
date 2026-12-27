extends "res://harness/check_expansion.gd"

const Radio = preload("res://scripts/audio/hospital_radio.gd")
const Ambience = preload("res://scripts/audio/clinic_ambience.gd")
const Quality = preload("res://scripts/view/adaptive_quality.gd")

func _run() -> void:
	_check_radio()
	_check_sound_sources()
	_check_adaptation()
	await _check_hints()
	await _check_phone_picture()
	print("RADIO_AND_QUALITY_CHECK: ", "OK" if failures == 0 else failures)
	quit(failures)

func _check_radio() -> void:
	var sim := fresh(0)
	build(sim, "gp")
	for key in Radio.LINES:
		var recording := load("res://assets/audio/radio/radio_%s.wav" % key) as AudioStreamWAV
		check(recording != null and recording.get_length() > 1.0, "Russian voice available for " + key)
	sim.S.power_outage = {"until": 140.0}
	sim.S.t = 45.0
	Wave3Systems.tick_radio(sim, .05)
	var voice: Array = sim.events.filter(func(e): return e[0] == "voice_pa")
	check(voice.size() == 1 and voice[0][1].clip == "radio_blackout" and voice[0][1].priority < 82, "radio emits context and dispatch retains emergency priority")
	check(Radio.LINES.blackout in sim.S.last_radio, "saved subtitle matches the selected recording")
	check(Wave3Systems.broadcast_pa_boost(sim) and sim.events[-1][1].clip == "radio_morale", "manual radio action also uses its voice clip")

func _check_sound_sources() -> void:
	var sim := fresh(0)
	var gp := build(sim, "gp")
	assign(sim, gp, "doctor")
	var patient: Dictionary = sim.spawn_special_patient()
	var spot := sim.spotPatient(gp)
	var here := Vector3(spot.x + .5, 0.0, spot.y + .5)
	patient.x = float(spot.x)
	patient.y = float(spot.y)
	patient.state = "enter"
	gp.busy = patient.id
	check(Ambience.nearby(sim, here).is_empty(), "a room stays quiet while the patient enters")
	patient.state = "treat"
	var sources := Ambience.nearby(sim, here)
	check(sources.size() == 1 and sources[0].cue == "consult", "an actual consultation has a local audio source")
	check(Ambience.nearby(sim, here + Vector3(40, 0, 0)).is_empty(), "distant rooms are inaudible")
	var coffee: Dictionary = sim.staff_by_id(gp.staff)
	coffee.state = "coffee"
	sources = Ambience.nearby(sim, here)
	check(sources.size() == 1 and sources[0].cue == "coffee", "coffee sound follows the worker and idle post is quiet")

func _advance_frames(controller, current: String, fps: float, seconds: float) -> String:
	for i in roundi(fps * seconds): current = controller.sample(1.0 / fps, current, "medium")
	return current

func _check_adaptation() -> void:
	var controller := Quality.new()
	check(_advance_frames(controller, "medium", 30.0, 4.8) == "medium", "one slow interval keeps the current quality")
	check(_advance_frames(controller, "medium", 30.0, 4.0) == "low", "sustained low FPS drops one preset")
	check(_advance_frames(controller, "low", 60.0, 5.0) == "low", "short recovery avoids oscillating")
	check(controller.sample(.8, "low", "medium") == "low", "resume from a long frame starts a fresh measurement")
	check(_advance_frames(controller, "low", 60.0, 18.5) == "medium", "good sustained FPS restores the mobile default")
	var cpu_side := Quality.new()
	var q := "medium"
	for i in roundi(30.0 * 9.0): q = cpu_side.sample(1.0 / 30.0, q, "medium", 30.0, 12.0)
	check(q == "medium" and cpu_side.cpu_bound, "slow frames spent on the CPU keep the graphics preset and ask for CPU relief")
	q = "medium"
	var gpu_side := Quality.new()
	for i in roundi(30.0 * 9.0): q = gpu_side.sample(1.0 / 30.0, q, "medium", 12.0, 30.0)
	check(q == "low" and not gpu_side.cpu_bound, "slow frames spent on the GPU still drop one preset")
	for i in roundi(60.0 * 6.0): cpu_side.sample(1.0 / 60.0, "medium", "medium", 8.0, 6.0)
	check(not cpu_side.cpu_bound, "a fast interval ends the CPU relief")

# What a phone with 1440 pixels across draws, when its lamps burn, and that the patient models are read beforehand
func _check_phone_picture() -> void:
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.start_level(4, false)
	await process_frame
	var usual := root.size
	for row in [[Vector2i(540, 1200), 1.0, .85, 1.0], [Vector2i(1080, 2400), 1.0, .85, 1.0], [Vector2i(1440, 3200), .75, .75, 1.0], [Vector2i(3200, 1440), .75, .75, 1.0]]:
		root.size = row[0]
		await process_frame
		var got := []
		for q in ["medium", "low", "high"]:
			game.set_gfx(q, false)
			got.append(root.scaling_3d_scale)
		check(is_equal_approx(got[0], row[1]) and is_equal_approx(got[1], row[2]) and is_equal_approx(got[2], row[3]), "3D pixels at %s: %s" % [row[0], got])
	game.set_gfx("medium", false)
	root.size = Vector2i(1080, 2400)
	await process_frame
	check(is_equal_approx(root.scaling_3d_scale, 1.0), "a turned or resized window fits the 3D picture anew")
	root.size = usual
	for type in ["gp", "ward", "pharmacy", "toilet"]: build(game.sim, type)
	game.center_cam()
	game.day_night_on = true
	var lit := func(hour: float) -> Array:
		game.sim.S.t = fposmod(hour - 8.0, 24.0) / 24.0 * Sim.Duty.CYCLE
		game._update_lighting()
		game.view.sync(0.0)
		return game.view.wb.interior_lights.filter(func(l): return l.visible)
	var night: Array = lit.call(23.5)
	check(not night.is_empty() and night.size() <= 8, "room lamps burn at night on medium")
	var full: float = night[0].light_energy if not night.is_empty() else 0.0
	var dusk: Array = lit.call(20.2)
	check(not dusk.is_empty() and dusk[0].light_energy < full, "they light up gradually")
	check(lit.call(12.0).is_empty(), "by day they are out")
	check(is_equal_approx(lit.call(23.5)[0].light_energy, full), "and come back as bright as before")
	game.set_gfx("high", false)
	check(not lit.call(12.0).is_empty(), "high keeps them on by day")
	game.view.load_ahead = true
	CharPuppet._scenes.clear()
	game.view.reset_level()
	for i in 600:
		game.view.sync(0.0)
		if game.view._prewarm.is_empty() and game.view._models_ahead.is_empty() and game.view._model_coming == "": break
		await process_frame
	check(game.view.PATIENT_GLB.values().all(func(glb): return CharPuppet._scenes.get("res://assets/chars/%s.glb" % glb) is PackedScene), "all patient models are read ahead")
	game.queue_free()
	await process_frame

func _check_hints() -> void:
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.start_level(0, false)
	await process_frame
	game.hud._hud()
	check(game.hud.tutorial_arrow.visible, "opening lesson points to the rooms button")
	check(game.hud.tutorial_arrow.mouse_filter == Control.MOUSE_FILTER_IGNORE, "the hint cannot steal taps")
	game.hud.show_rooms()
	check(not game.hud.tutorial_arrow.visible, "the arrow hides when the player opens the menu")
	game.start_level(1, false)
	game.hud._hud()
	check(not game.hud.tutorial_arrow.visible, "the first-level hint never repeats on a later level")
