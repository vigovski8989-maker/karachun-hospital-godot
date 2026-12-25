extends RefCounted

const MESH_DIR := "res://assets/chars/staff_faces/"
const MeshLods = preload("res://scripts/view/mesh_lods.gd")
const PORTRAIT_DIR := "res://assets/ui/staff/"

const MODELS := {
	"doctor": "clinic/therapist_reference", "nurse": "clinic/nurse_v1",
	"receptionist": "clinic/receptionist_v1", "dispatcher": "clinic/receptionist_v1",
	"handyman": "clinic/handyman_v1", "orderly": "clinic/orderly_v1",
}
const SURFACES := {
	"doctor": "TherapistReferenceSurface", "nurse": "NurseReferenceSurface",
	"receptionist": "ReceptionistReferenceSurface", "dispatcher": "ReceptionistReferenceSurface",
	"handyman": "HandymanReferenceSurface", "orderly": "OrderlyReferenceSurface",
}
const MODEL_BY_FILE := {
	"clinic/therapist_reference": "TherapistReferenceSurface",
	"clinic/nurse_v1": "NurseReferenceSurface",
	"clinic/nurse_reference": "NurseReferenceSurface",
	"clinic/surgeon_v1": "SurgeonReferenceSurface",
	"clinic/receptionist_v1": "ReceptionistReferenceSurface",
	"clinic/handyman_v1": "HandymanReferenceSurface",
	"clinic/orderly_v1": "OrderlyReferenceSurface",
}

# Colours of the uniforms are painted into the atlases by build_tools/paint_clothes.py, one colour per role.
# A role that wears a model of another role has a picture of its own; the bake puts it on.
const CLOTHES := {
	"receptionist:clinic/handyman_v1": MESH_DIR + "receptionist_handyman.jpg",
	"dispatcher:clinic/handyman_v1": MESH_DIR + "dispatcher_handyman.jpg",
	"dispatcher:clinic/receptionist_v1": MESH_DIR + "dispatcher_receptionist.jpg",
}
const DOCTOR_TROUSERS := Color("#2aa79c")
const GUEST_TROUSERS := Color("#23252f")

static func model_for(role: String, variant: int) -> String:
	var v_idx := posmod(variant, StaffProfiles.PORTRAIT_VARIANTS)
	if role == "nurse" and v_idx == 2:
		return "clinic/surgeon_v1"
	if role == "receptionist" and v_idx == 4:
		return "clinic/handyman_v1"
	if role == "dispatcher" and v_idx in [2, 4]:
		return "clinic/handyman_v1"
	return str(MODELS.get(role, "clinic/therapist_reference"))

static func surface_for(role: String, variant: int) -> String:
	var m := model_for(role, variant)
	return str(MODEL_BY_FILE.get(m, SURFACES.get(role, "TherapistReferenceSurface")))

# Distinct body silhouettes & heights per role and variant (0..5):
# includes female doctors (doctor 4, 5), male nurse / медбрат (nurse 2), male receptionist (4), and male dispatchers (2, 4).
const BUILDS := {
	"doctor": [
		{"height": 0.99, "shoulder": 0.97, "chest": 0.97, "waist": 0.95, "belly": 0.000, "hip": 0.96, "leg": 0.96},
		{"height": 1.05, "shoulder": 1.15, "chest": 1.13, "waist": 0.95, "belly": 0.000, "hip": 0.98, "leg": 1.04},
		{"height": 1.07, "shoulder": 0.87, "chest": 0.87, "waist": 0.85, "belly": 0.000, "hip": 0.88, "leg": 0.88},
		{"height": 0.93, "shoulder": 1.06, "chest": 1.13, "waist": 1.24, "belly": 0.098, "hip": 1.16, "leg": 1.09},
		{"height": 0.95, "shoulder": 0.86, "chest": 0.96, "waist": 0.83, "belly": 0.000, "hip": 1.03, "leg": 0.91},
		{"height": 0.92, "shoulder": 0.87, "chest": 0.94, "waist": 0.85, "belly": 0.000, "hip": 1.02, "leg": 0.92},
	],
	"nurse": [
		{"height": 0.95, "shoulder": 0.98, "chest": 0.98, "waist": 0.96, "belly": 0.000, "hip": 0.99, "leg": 0.98},
		{"height": 0.98, "shoulder": 1.04, "chest": 1.03, "waist": 0.97, "belly": 0.000, "hip": 1.02, "leg": 1.01},
		{"height": 1.02, "shoulder": 1.05, "chest": 1.04, "waist": 0.94, "belly": 0.000, "hip": 0.97, "leg": 1.01},
		{"height": 0.90, "shoulder": 0.93, "chest": 0.94, "waist": 0.93, "belly": 0.000, "hip": 0.95, "leg": 0.94},
		{"height": 0.93, "shoulder": 1.06, "chest": 1.13, "waist": 1.19, "belly": 0.062, "hip": 1.17, "leg": 1.10},
		{"height": 0.97, "shoulder": 0.97, "chest": 1.02, "waist": 0.93, "belly": 0.000, "hip": 1.05, "leg": 1.00},
	],
	"receptionist": [
		{"height": 0.95, "shoulder": 0.98, "chest": 0.99, "waist": 0.96, "belly": 0.000, "hip": 1.00, "leg": 0.98},
		{"height": 1.00, "shoulder": 0.91, "chest": 0.93, "waist": 0.88, "belly": 0.000, "hip": 0.93, "leg": 0.91},
		{"height": 0.90, "shoulder": 0.92, "chest": 0.93, "waist": 0.91, "belly": 0.000, "hip": 0.94, "leg": 0.93},
		{"height": 0.95, "shoulder": 0.99, "chest": 1.00, "waist": 0.98, "belly": 0.000, "hip": 1.01, "leg": 0.99},
		{"height": 1.02, "shoulder": 0.96, "chest": 0.96, "waist": 0.91, "belly": 0.000, "hip": 0.94, "leg": 0.95},
		{"height": 0.98, "shoulder": 0.96, "chest": 0.98, "waist": 0.93, "belly": 0.000, "hip": 1.02, "leg": 0.97},
	],
	"dispatcher": [
		{"height": 0.97, "shoulder": 1.02, "chest": 1.01, "waist": 0.96, "belly": 0.000, "hip": 1.00, "leg": 0.99},
		{"height": 0.92, "shoulder": 1.03, "chest": 1.07, "waist": 1.11, "belly": 0.044, "hip": 1.10, "leg": 1.04},
		{"height": 1.03, "shoulder": 1.04, "chest": 1.02, "waist": 0.92, "belly": 0.000, "hip": 0.95, "leg": 0.97},
		{"height": 0.93, "shoulder": 0.95, "chest": 0.96, "waist": 0.95, "belly": 0.000, "hip": 0.97, "leg": 0.95},
		{"height": 0.99, "shoulder": 1.07, "chest": 1.07, "waist": 1.01, "belly": 0.015, "hip": 1.02, "leg": 1.03},
		{"height": 0.95, "shoulder": 1.01, "chest": 1.04, "waist": 0.99, "belly": 0.015, "hip": 1.06, "leg": 1.02},
	],
	"handyman": [
		{"height": 0.98, "shoulder": 1.01, "chest": 1.01, "waist": 1.00, "belly": 0.010, "hip": 1.00, "leg": 1.00},
		{"height": 0.93, "shoulder": 1.08, "chest": 1.14, "waist": 1.22, "belly": 0.092, "hip": 1.15, "leg": 1.09},
		{"height": 1.05, "shoulder": 0.89, "chest": 0.88, "waist": 0.86, "belly": 0.000, "hip": 0.89, "leg": 0.89},
		{"height": 0.95, "shoulder": 1.05, "chest": 1.10, "waist": 1.15, "belly": 0.066, "hip": 1.10, "leg": 1.05},
		{"height": 1.00, "shoulder": 1.10, "chest": 1.09, "waist": 1.02, "belly": 0.015, "hip": 1.03, "leg": 1.04},
		{"height": 1.03, "shoulder": 1.04, "chest": 1.02, "waist": 0.92, "belly": 0.000, "hip": 0.95, "leg": 0.96},
	],
	"orderly": [
		{"height": 1.02, "shoulder": 1.10, "chest": 1.09, "waist": 0.98, "belly": 0.000, "hip": 1.01, "leg": 1.04},
		{"height": 1.06, "shoulder": 1.13, "chest": 1.10, "waist": 0.92, "belly": 0.000, "hip": 0.96, "leg": 1.02},
		{"height": 1.02, "shoulder": 0.90, "chest": 0.90, "waist": 0.88, "belly": 0.000, "hip": 0.90, "leg": 0.91},
		{"height": 0.96, "shoulder": 1.12, "chest": 1.15, "waist": 1.19, "belly": 0.078, "hip": 1.13, "leg": 1.09},
		{"height": 1.00, "shoulder": 1.06, "chest": 1.06, "waist": 1.03, "belly": 0.020, "hip": 1.03, "leg": 1.03},
		{"height": 1.05, "shoulder": 1.17, "chest": 1.15, "waist": 1.02, "belly": 0.012, "hip": 1.06, "leg": 1.09},
	],
}

static var _aux_meshes: Dictionary = {}
static var _face_meshes: Dictionary = {}   # baked bodies stay loaded even while no puppet wears them
static var _portrait_cache: Dictionary = {}

static func build_spec(role: String, variant: int) -> Dictionary:
	var arr: Array = BUILDS.get(role, BUILDS.doctor)
	return arr[posmod(variant, arr.size())]

static func height_scale(role: String, variant: int) -> float:
	return float(build_spec(role, variant).get("height", 1.0))

static func portrait(member: Dictionary, role: String) -> Texture2D:
	var file := PORTRAIT_DIR + "%s-%d.webp" % [role, StaffProfiles.portrait_variant(member)]
	if _portrait_cache.has(file):
		return _portrait_cache[file]
	if not ResourceLoader.exists(file):
		return null
	var tex := load(file) as Texture2D
	if tex != null:
		_portrait_cache[file] = tex
	return tex

static func _bell(v: float, center: float, radius: float) -> float:
	return 1.0 - smoothstep(0.0, radius, absf(v - center))

# Smooth rest-space anatomical body sculpting: shapes legs, hips, waist, belly, chest & shoulders
# while leaving soles (y < 0.16), extended T-pose forearms/hands (|x| > 0.27), and collar/neck (y > 1.505) untouched.
static func warp_body(p: Vector3, build: Dictionary) -> Vector3:
	if p.y < 0.16 or p.y > 1.508:
		return p
	var ax := absf(p.x)
	if ax > 0.29:
		return p
	var out := p
	var leg_k: float = float(build.get("leg", 1.0))
	if p.y < 0.84 and absf(leg_k - 1.0) > 0.001:
		var x_c := signf(p.x) * 0.095
		var z_c := -0.012
		var lw := smoothstep(0.16, 0.28, p.y) * (1.0 - smoothstep(0.70, 0.84, p.y)) * (1.0 - smoothstep(0.13, 0.22, absf(ax - 0.095)))
		out.x = x_c + (out.x - x_c) * (1.0 + (leg_k - 1.0) * lw)
		out.z = z_c + (out.z - z_c) * (1.0 + (leg_k - 1.0) * lw)

	var core := 1.0 - smoothstep(0.175, 0.255, ax)
	if core > 0.001 and p.y >= 0.68:
		var hip_k: float = float(build.get("hip", 1.0))
		var waist_k: float = float(build.get("waist", 1.0))
		var chest_k: float = float(build.get("chest", 1.0))
		var belly: float = float(build.get("belly", 0.0))

		var hw := _bell(p.y, 0.84, 0.16) * core
		var ww := _bell(p.y, 1.03, 0.18) * core
		var cw := smoothstep(1.12, 1.27, p.y) * (1.0 - smoothstep(1.39, 1.50, p.y)) * (1.0 - smoothstep(0.185, 0.27, ax))

		var sx := 1.0 + (hip_k - 1.0) * hw + (waist_k - 1.0) * ww + (chest_k - 1.0) * cw
		var sz := 1.0 + (hip_k - 1.0) * 0.88 * hw + (waist_k - 1.0) * 0.92 * ww + (chest_k - 1.0) * 0.82 * cw
		out.x *= sx
		out.z = -0.012 + (out.z + 0.012) * sz

		if belly > 0.001 and p.y > 0.76 and p.y < 1.28:
			var bw := smoothstep(0.76, 0.95, p.y) * (1.0 - smoothstep(1.08, 1.28, p.y))
			bw *= (1.0 - smoothstep(0.145, 0.235, ax)) * smoothstep(-0.035, 0.075, p.z)
			out.z += belly * bw
			out.x *= 1.0 + belly * 0.85 * bw
			out.y -= belly * 0.10 * smoothstep(0.96, 0.78, p.y) * bw

	var sh_k: float = float(build.get("shoulder", 1.0))
	if absf(sh_k - 1.0) > 0.001 and p.y > 1.30 and p.y < 1.508:
		var sw := _bell(p.y, 1.425, 0.082) * smoothstep(0.08, 0.16, ax) * (1.0 - smoothstep(0.20, 0.285, ax))
		out.x += signf(p.x) * (sh_k - 1.0) * 0.048 * sw
		out.y += (sh_k - 1.0) * 0.016 * sw
	return out

static func apply(actor: CharPuppet, role: String, variant: int) -> void:
	var v_idx := posmod(variant, StaffProfiles.PORTRAIT_VARIANTS)
	var bspec := build_spec(role, v_idx)
	if actor.model:
		actor.model.scale = Vector3.ONE * float(bspec.get("height", 1.0))
	var surface := actor.model.find_child(surface_for(role, v_idx), true, false) as MeshInstance3D
	if not surface:
		surface = actor.model.find_child(SURFACES.get(role, ""), true, false) as MeshInstance3D
	if not surface:
		return
	var file := MESH_DIR + "%s-%d.res" % [role, v_idx]
	if ResourceLoader.exists(file):
		var shaped: ArrayMesh = _face_meshes.get(file)
		if shaped == null:
			shaped = load(file) as ArrayMesh
			_face_meshes[file] = shaped
		if shaped and shaped.get_surface_count() > 0:
			var orig_mats: Array[Material] = []
			for idx in surface.mesh.get_surface_count():
				orig_mats.append(surface.get_active_material(idx))
			surface.mesh = shaped
			for idx in shaped.get_surface_count():
				var baked_mat := shaped.surface_get_material(idx) as StandardMaterial3D
				var mat: StandardMaterial3D = null
				if baked_mat != null:
					mat = baked_mat.duplicate()
				elif idx < orig_mats.size() and orig_mats[idx] is StandardMaterial3D:
					mat = (orig_mats[idx] as StandardMaterial3D).duplicate()
				if mat != null:
					mat.metallic = 0.0
					mat.roughness = maxf(mat.roughness, 0.78)
					mat.metallic_specular = 0.18
					if shaped.surface_get_format(idx) & Mesh.ARRAY_FORMAT_COLOR:
						mat.vertex_color_use_as_albedo = true
					surface.set_surface_override_material(idx, mat)

	if role == "doctor":
		_apply_doctor_aux_build(actor, v_idx, bspec)

	if role == "handyman" and v_idx == 3:
		_spectacles(actor, role)
	if role == "dispatcher":
		_headset(actor, v_idx)

# Guests of honour wear the models of the staff: dark suits keep them from passing for a doctor or a receptionist.
static func dress_guest(actor: CharPuppet, role: String, variant: int) -> void:
	if role == "doctor":
		_recloth(actor, "TherapistReferenceSurface", {"albedo_texture": load(MESH_DIR + "guest_doctor.jpg")})
		_recloth(actor, "TherapistCoatPanels", {"albedo_texture": load(MESH_DIR + "guest_doctor_coat.png")})
		_recloth(actor, "TherapistTrousers", {"albedo_color": GUEST_TROUSERS})
		return
	var body := model_for(role, variant).get_file().trim_suffix("_v1")
	_recloth(actor, surface_for(role, variant), {"albedo_texture": load(MESH_DIR + "guest_%s_%s.jpg" % [role, body])})

static func _recloth(actor: CharPuppet, surface: String, look: Dictionary) -> void:
	var piece := actor.model.find_child(surface, true, false) as MeshInstance3D
	if piece == null: return
	for i in piece.mesh.get_surface_count():
		var material := piece.get_active_material(i) as StandardMaterial3D
		# the body comes before the grafted head; the soles have no picture
		if material == null or look.has("albedo_texture") and material.albedo_texture == null: continue
		material = material.duplicate()
		for property in look: material.set(property, look[property])
		piece.set_surface_override_material(i, material)
		return

static func _apply_doctor_aux_build(actor: CharPuppet, v_idx: int, bspec: Dictionary) -> void:
	for aux_name in ["TherapistCoatPanels", "TherapistTrousers", "TherapistStethoscope"]:
		var mi := actor.model.find_child(aux_name, true, false) as MeshInstance3D
		if mi == null or not (mi.mesh is ArrayMesh):
			continue
		var key := "doc_aux:%s:%d" % [aux_name, v_idx]
		if not _aux_meshes.has(key):
			_aux_meshes[key] = _sculpt_mesh(mi.mesh as ArrayMesh, bspec)
		var orig_overrides: Array[Material] = []
		for si in mi.mesh.get_surface_count():
			orig_overrides.append(mi.get_surface_override_material(si))
		mi.mesh = _aux_meshes[key]
		for si in orig_overrides.size():
			if orig_overrides[si] != null:
				mi.set_surface_override_material(si, orig_overrides[si])
		if aux_name == "TherapistTrousers":
			var tmat := mi.get_active_material(0) as StandardMaterial3D
			if tmat != null:
				var dt: StandardMaterial3D = tmat.duplicate()
				dt.albedo_color = DOCTOR_TROUSERS
				dt.vertex_color_use_as_albedo = false
				mi.set_surface_override_material(0, dt)

static func _sculpt_mesh(src: ArrayMesh, bspec: Dictionary) -> ArrayMesh:
	var dst := ArrayMesh.new()
	var lods_missing := false
	for s in src.get_surface_count():
		var arrays := src.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for i in verts.size():
			var p := verts[i]
			var wp := warp_body(p, bspec)
			verts[i] = wp
			if i < norms.size() and p.distance_squared_to(wp) > 1e-8:
				var dx := (warp_body(p + Vector3(0.002, 0, 0), bspec) - wp) * 500.0
				var dy := (warp_body(p + Vector3(0, 0.002, 0), bspec) - wp) * 500.0
				var dz := (warp_body(p + Vector3(0, 0, 0.002), bspec) - wp) * 500.0
				var jac := Basis(dx, dy, dz)
				if absf(jac.determinant()) > 0.02:
					norms[i] = (jac.inverse().transposed() * norms[i]).normalized()
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = norms
		var flags := src.surface_get_format(s) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		# the warp moves vertices without reordering them, so the importer's LODs still index correctly
		var lods := MeshLods.source_lods(src, s)
		lods_missing = lods_missing or lods.is_empty()
		dst.add_surface_from_arrays(src.surface_get_primitive_type(s), arrays, [], lods, flags)
		dst.surface_set_material(s, src.surface_get_material(s))
	if lods_missing and MeshLods.enabled(): return MeshLods.with_lods(dst)
	return dst

static func _spectacles(actor: CharPuppet, role: String) -> void:
	var eyes: Vector2 = {"nurse": Vector2(.154, .153), "receptionist": Vector2(.149, .153),
		"dispatcher": Vector2(.152, .155), "orderly": Vector2(.156, .145), "handyman": Vector2(.155, .142),
		"doctor": Vector2(.155, .146)}.get(role, Vector2(.154, .148))
	var frame := Node3D.new()
	var material := Geo.mat(Color("#3b4a4e"), .42, .25)
	var lens := TorusMesh.new()
	lens.inner_radius = .024
	lens.outer_radius = .0275
	lens.rings = 20
	lens.ring_segments = 8
	for side in [-1.0, 1.0]:
		var rim := Geo.mi(frame, lens, material, Vector3(side * .036, eyes.x, eyes.y))
		rim.rotation.x = PI * .5
		rim.scale.z = .80
		Geo.box(frame, Vector3(.006, .005, .094), material, Vector3(side * .064, eyes.x, eyes.y - .047), .002)
	Geo.box(frame, Vector3(.022, .006, .006), material, Vector3(0.0, eyes.x + .004, eyes.y), .002)
	actor.attach_prop("staff_spectacles", frame)

static func _headset(actor: CharPuppet, variant: int) -> void:
	var hs := Node3D.new()
	var band_mat := Geo.mat(Color("#1f2830"), 0.36, 0.38)
	var accent_mat := Geo.mat(Color("#2d8ea8") if variant % 2 == 0 else Color("#3b78b8"), 0.30, 0.25)
	# Sleek over-head band + right earcup + curved mic boom clear of cheek
	Geo.cyl(hs, 0.024, 0.024, 0.016, band_mat, Vector3(0.094, 0.136, 0.018), 14).rotation.z = PI * 0.5
	Geo.cyl(hs, 0.014, 0.014, 0.019, accent_mat, Vector3(0.098, 0.136, 0.018), 12).rotation.z = PI * 0.5
	var arch := TorusMesh.new()
	arch.inner_radius = 0.097
	arch.outer_radius = 0.103
	arch.rings = 24
	arch.ring_segments = 8
	var band := Geo.mi(hs, arch, band_mat, Vector3(0.0, 0.168, 0.014))
	band.scale = Vector3(1.00, 1.12, 0.42)
	var boom := Geo.box(hs, Vector3(0.005, 0.005, 0.112), band_mat, Vector3(0.082, 0.104, 0.072), 0.002)
	boom.rotation = Vector3(0.46, -0.26, 0.0)
	Geo.box(hs, Vector3(0.014, 0.011, 0.019), accent_mat, Vector3(0.064, 0.078, 0.128), 0.005)
	actor.attach_prop("staff_headset", hs)
