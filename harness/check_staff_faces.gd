extends "res://harness/check_expansion.gd"

const Faces := WorldView.StaffFaces

func _run() -> void:
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.start_level(0, false)
	var sim := game.sim
	for role in Faces.MODELS:
		for variant in StaffProfiles.PORTRAIT_VARIANTS:
			check(Faces.portrait({"portrait": variant}, role) != null, "%s %d has a portrait" % [role, variant])
			check(ResourceLoader.exists(Faces.MESH_DIR + "%s-%d.res" % [role, variant]), "%s %d has a skinned 3D character mesh" % [role, variant])
		var candidates: Array = sim.S.cands[role]
		var portraits := {}
		for candidate in candidates:
			portraits[StaffProfiles.portrait_variant(candidate)] = true
		check(portraits.size() == candidates.size(), "applicants for %s have distinct appearances" % role)

	# Verify multiple distinct doctors with different 3D faces, heights, and body builds
	var doc_heights := {}
	var doc_widths := {}
	var doc_meshes := {}
	for v in StaffProfiles.PORTRAIT_VARIANTS:
		var doc_entry := {"id": 900 + v, "type": "doctor", "portrait": v, "state": "idle", "name": "Врач %d" % v}
		var doc_puppet := game.view._make_puppet(doc_entry, true)
		var doc_surf := doc_puppet.model.find_child(Faces.SURFACES.doctor, true, false) as MeshInstance3D
		var doc_coat := doc_puppet.model.find_child("TherapistCoatPanels", true, false) as MeshInstance3D
		check(doc_surf != null and doc_surf.skin != null, "doctor %d has skinned surface" % v)
		doc_heights[snappedf(doc_puppet.model.scale.y, 0.01)] = true
		if doc_coat and doc_coat.mesh:
			doc_widths[snappedf(doc_coat.mesh.get_aabb().size.z, 0.005)] = true
		if doc_surf and doc_surf.mesh:
			doc_meshes[doc_surf.mesh.resource_path] = true
		doc_puppet.free()
	check(doc_meshes.size() == StaffProfiles.PORTRAIT_VARIANTS, "all 6 doctors use distinct 3D character meshes")
	check(doc_heights.size() >= 4, "doctors have visibly varied heights")
	check(doc_widths.size() >= 3, "doctors have visibly varied body builds")

	var nurse: Dictionary = sim.S.cands.nurse[0]
	nurse.portrait = 5
	game.hud.show_hire("nurse")
	var hired: Dictionary = sim.hire("nurse", 0)
	var selection := {"k": "staff", "id": hired.id}
	game.hud.show_sel(selection)
	var pictures := game.hud.panel_vb.find_children("*", "TextureRect", true, false)
	check(pictures.size() == 1 and pictures[0].texture == Faces.portrait(nurse, "nurse"), "hired nurse shows the original candidate photo")
	var actor := game.view._make_puppet(hired, true)
	var skin := actor.model.find_child(Faces.SURFACES.nurse, true, false) as MeshInstance3D
	check(skin.skin != null and skin.mesh.resource_path.ends_with("nurse-5.res") and skin.mesh.get_surface_count() >= 2, "nurse uses the matching skinned 3D head and body")

	var disp_entry := {"id": 950, "type": "dispatcher", "portrait": 2, "state": "idle", "name": "Диспетчер"}
	var disp_actor := game.view._make_puppet(disp_entry, true)
	check(disp_actor.props.has("staff_headset"), "dispatcher wears headset in 3D")
	disp_actor.free()

	# Verify all 36 staff role+variant combinations (including female doctors, male nurse Медбрат, male receptionist/dispatchers)
	for role2 in ["doctor", "nurse", "receptionist", "dispatcher", "handyman", "orderly"]:
		for v2 in StaffProfiles.PORTRAIT_VARIANTS:
			var st_entry := {"id": 960 + v2, "type": role2, "portrait": v2, "state": "idle", "name": "%s %d" % [role2, v2]}
			var st_pup := game.view._make_puppet(st_entry, true)
			var surf_nm: String = Faces.surface_for(role2, v2)
			var surf_mi := st_pup.model.find_child(surf_nm, true, false) as MeshInstance3D
			check(surf_mi != null and surf_mi.skin != null and surf_mi.mesh.resource_path.ends_with("%s-%d.res" % [role2, v2]),
				"%s-%d instantiates matching skinned mesh on %s" % [role2, v2, surf_nm])
			st_pup.free()

	var doctor: Dictionary = sim.hire("doctor", 0)
	doctor.portrait = 1
	var physician := game.view._make_puppet(doctor, true)
	var face := physician.model.find_child(Faces.SURFACES.doctor, true, false) as MeshInstance3D
	var mesh := face.mesh
	physician.set_duty_uniform("surgeon")
	check(face.mesh == mesh and face.mesh.get_surface_count() >= 2, "surgery uniform keeps the doctor's unique head and build")

	var loaded := Sim.new()
	loaded.load_data()
	loaded.load_state(JSON.parse_string(sim.save_json()).S)
	check(StaffProfiles.portrait_variant(loaded.staff_by_id(hired.id)) == 5, "appearance survives a saved game")
	await process_frame
	print("STAFF_FACES_CHECK: ", "OK" if failures == 0 else failures)
	quit(failures)
