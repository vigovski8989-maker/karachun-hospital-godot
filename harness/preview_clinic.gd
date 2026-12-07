# Render the standard therapist's office with the game's own sim, viewer and camera.
# Use -- --shot=<path> for the office, --portrait=<path> for the cast, or --stations=3.
extends "res://harness/check_expansion.gd"

func _run() -> void:
	var shot := ""
	var portrait := ""
	var stations := 1
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="): shot = arg.substr(7)
		if arg.begins_with("--portrait="): portrait = arg.substr(11)
		if arg == "--stations=3": stations = 3
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.sim = fresh(0)
	game.view.sim = game.sim
	game.hud.hide()
	game.set_gfx("high", false)
	var sim := game.sim
	var ghost := {"type": "gp", "x": 2, "y": 4, "w": 6, "h": 5, "side": 0}
	if stations == 3: sim.v24Pre(ghost, 2)
	check(sim.buildRoom(ghost) == null, "clinic fits the map")
	var slots := sim.rooms_of("gp")
	check(slots.size() == stations, "one therapist per station")
	var staff: Array[Dictionary] = []
	for room in slots:
		var doctor: Dictionary = sim.hire("doctor", 0)
		doctor.skill = 92
		staff.append(doctor)
	var ward := build(sim, "ward")
	if not ward.is_empty(): staff.append(assign(sim, ward, "nurse"))
	var door := sim.doorOut(slots[0])
	var patients: Array[Dictionary] = []
	for i in 4 + stations - 1:
		var patient: Dictionary = sim.spawnPatient()
		patient.need = "gp"
		patient.wcDone = true
		patient.x = float(door.x)
		patient.y = float(door.y + i + 1)
		patients.append(patient)
	game.view.reset_level()
	game.cam.map_size = Vector2(sim.S.w, sim.S.h)
	game.cam.focus = Vector3(ghost.x + ghost.w * .5, .4, ghost.y + ghost.h * .5 + 1.0)
	game.cam.zoom = 13.0
	game.cam.apply()
	game.view.audit_all = true
	game.view.sync(0.0)
	check(staff.size() == stations + 1, "ward has a nurse for the preview")
	if staff.size() > stations:
		var nurse: CharPuppet = game.view.puppets.get(staff[-1].id)
		var nurse_mesh := nurse.model.find_child("NurseReferenceSurface", true, false) as MeshInstance3D if nurse else null
		check(nurse_mesh != null and nurse_mesh.skin != null and not nurse.props.has("cap"),
			"nurse uses her own reference model and uniform")
	var types := {}
	var patient_spoke := false
	var doctor_spoke := false
	var reference_model_checked := false
	var photographed := 0
	var can_render := DisplayServer.get_name() != "headless"
	var entered := {}
	var seated_stations := {}
	var strides := {}
	var largest_floor_error := 0.
	for frame in 4200:
		sim.update(1.0 / 60.0)
		game.view.sync(1.0 / 60.0)
		var settled := 0
		for slot in slots:
			var arriving: CharPuppet = game.view.puppets.get(slot.staff)
			if arriving and arriving.footing and arriving.cur == "Walk" and arriving.vel.length() > .45:
				var soles = arriving.footing.feet
				if soles.size() == 2:
					var left: float = arriving.footing.sole_y(arriving, soles[0])
					var right: float = arriving.footing.sole_y(arriving, soles[1])
					largest_floor_error = maxf(largest_floor_error, absf(minf(left, right)))
					var lifted := (1 if left > .035 else 0) | (2 if right > .035 else 0)
					strides[slot.id] = int(strides.get(slot.id, 0)) | lifted
			if arriving and arriving.cur == "Sitting_Enter" and arriving._seat_w > .02:
				entered[slot.id] = true
			var patient = sim.pat_by_id(slot.busy)
			if not patient or patient.state != "treat": continue
			types[slot.id] = true
			var doctor_view: CharPuppet = game.view.puppets.get(slot.staff)
			var patient_view: CharPuppet = game.view.puppets.get(patient.id)
			if doctor_view == null or patient_view == null: continue
			if not reference_model_checked:
				var mesh := doctor_view.model.find_child("TherapistReferenceSurface", true, false) as MeshInstance3D
				check(mesh != null and mesh.skin != null and doctor_view.skel.get_bone_count() == 65,
					"the game uses the reconstructed therapist and the standard rig")
				if mesh != null and mesh.mesh.get_surface_count() == 2:
					var material := mesh.mesh.surface_get_material(0) as StandardMaterial3D
					check(material != null and material.albedo_texture != null and material.normal_texture != null
						and material.roughness_texture != null, "Blender export keeps the three surface textures")
					var frames := mesh.mesh.surface_get_material(1) as StandardMaterial3D
					check(frames != null and "Eyeglass" in frames.resource_name, "eyeglasses are a separate surface")
				else:
					check(false, "coat, skin and eyeglasses imported")
				check(doctor_view.footing != null and doctor_view.footing.feet.size() == 2
					and doctor_view.model.find_child("TherapistTrousers", true, false) != null, "separate shoes and trousers imported")
				var trousers := doctor_view.model.find_child("TherapistTrousers", true, false) as MeshInstance3D
				check(trousers != null and trousers.mesh.surface_get_material(0).vertex_color_use_as_albedo,
					"the woven trousers keep their charcoal fabric in the game renderer")
				var stethoscope := doctor_view.model.find_child("TherapistStethoscope", true, false) as MeshInstance3D
				check(stethoscope != null and stethoscope.skin != null
					and stethoscope.get_node_or_null(stethoscope.skeleton) == doctor_view.skel
					and stethoscope.mesh.get_surface_count() == 4, "the modeled stethoscope follows the doctor rig")
				reference_model_checked = true
			if doctor_view._seat_w >= .999 and patient_view._seat_w >= .999 and doctor_view.footing:
				settled += 1
				var feet = doctor_view.footing
				var spot := sim.spotStaff(slot)
				var hip := (doctor_view.hand_world("thigh_l") + doctor_view.hand_world("thigh_r")) * .5
				if feet.feet.size() == 2 and absf(hip.y - .58) < .025 and Vector2(hip.x, hip.z).distance_to(Vector2(spot.x + .5, spot.y + .5)) < .21:
					if feet.feet.all(func(f): return absf(feet.sole_y(doctor_view, f)) < .012):
						seated_stations[slot.id] = true
			var doctor_talking: bool = doctor_view.cur == doctor_view.anim_name("Sitting_Talking")
			var patient_talking: bool = patient_view.cur == patient_view.anim_name("Sitting_Talking")
			if doctor_talking and patient_talking:
				check(false, "doctor and patient take turns speaking")
			doctor_spoke = doctor_spoke or doctor_talking
			patient_spoke = patient_spoke or patient_talking
		if can_render and not shot.is_empty() and settled > photographed:
			await RenderingServer.frame_post_draw
			check(root.get_texture().get_image().save_png(shot) == OK, "office screenshot saved")
			photographed = settled
		if doctor_spoke and patient_spoke and seated_stations.size() == stations:
			if not can_render or shot.is_empty() or photographed == stations: break
	check(types.size() == stations, "each station receives a patient")
	check(strides.size() == stations and strides.values().all(func(mask): return mask == 3) and largest_floor_error <= .005,
		"both legs swing in turn and the supporting outsole stays at floor height")
	check(entered.size() == stations, "every newly hired doctor walks in and lowers onto the chair")
	check(seated_stations.size() == stations, "every doctor's hips are on the chair and both shoes touch the floor during consultation")
	check(doctor_spoke and patient_spoke, "once seated, patient and doctor each have a turn")
	check(reference_model_checked, "reconstruction present at a real appointment")
	if can_render:
		if not shot.is_empty():
			check(photographed > 0, "office screenshot shows an active appointment")
			print("CLINIC_PREVIEW: simultaneous seated appointments=", photographed)
		if not portrait.is_empty(): await _cast(game, staff, patients, portrait)
	print("CLINIC_PREVIEW: ", "OK" if failures == 0 else "%d failures" % failures)
	quit(0 if failures == 0 else 1)

func _cast(game: GameMain, staff: Array[Dictionary], patients: Array[Dictionary], path: String) -> void:
	game.view.hide()
	var cast_node := Node3D.new()
	game.add_child(cast_node)
	var cast: Array[Dictionary] = [staff[0], staff[-1]]
	cast.append_array(patients.slice(0, 4))
	game.env.environment.background_color = Color("#a4ab9d")
	game.env.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	game.env.environment.tonemap_exposure = 1.0
	game.env.environment.adjustment_enabled = false
	game.env.environment.glow_enabled = false
	game.sun.light_energy = .74
	var ground := Geo.box(cast_node, Vector3(12, .2, 8), Geo.mat(Color("#b0b4a8"), .92), Vector3(4, -.10, 4), 0)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in cast.size():
		var subject := cast[i].duplicate()
		if i >= 2: subject.dis = ""
		var puppet := game.view._make_puppet(subject, i < 2)
		puppet.reparent(cast_node)
		puppet.position = Vector3(1.15 + i * 1.13, 0, 4)
		puppet.rotation.y = .19 if i % 2 == 0 else -.23
		if puppet.badge: puppet.badge.hide()
		puppet.play("Idle")
		puppet.ap.advance(.45 + float(i) * .23)
		if i > 1: DisCue.pose(puppet)
		else: puppet._narrow_legs()
	game.cam.dir = Vector3(0, .17, 1).normalized()
	game.cam.focus = Vector3(3.98, .92, 4)
	game.cam.zoom = 6.70
	game.cam.apply()
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(path) == OK, "cast screenshot saved")
