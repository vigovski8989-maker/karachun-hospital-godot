class_name LookPool
extends RefCounted
# 0.9.6: patient variety. A deterministic per-patient look (body, outfit palette, hair, age, build) rolled from the id.
# The 0.9.5 crowd was one bearded man in an orange shirt and blue trousers; now every patient draws from every body
# (male, female, child, elder, heavy, thin) with its own outfit colours and hair.
const HAIR_COLS := [Color(0.07, 0.07, 0.08), Color(0.2, 0.14, 0.1), Color(0.37, 0.26, 0.18), Color(0.5, 0.3, 0.16), Color(0.8, 0.65, 0.38), Color(0.55, 0.2, 0.1), Color(0.11, 0.1, 0.11), Color(0.3, 0.2, 0.13)]
const GREY := [Color(0.6, 0.6, 0.62), Color(0.85, 0.85, 0.88), Color(0.72, 0.72, 0.75)]
const SOFT := [Color(0.95, 0.55, 0.6), Color(0.55, 0.75, 0.95), Color(0.65, 0.9, 0.7), Color(0.95, 0.85, 0.45), Color(0.8, 0.65, 0.95), Color(0.95, 0.7, 0.45), Color(0.45, 0.8, 0.8), Color(0.9, 0.9, 0.92), Color(0.75, 0.55, 0.45), Color(0.55, 0.6, 0.7), Color(0.85, 0.4, 0.45), Color(0.5, 0.65, 0.45)]
const CLINIC_FABRIC := [
	Color("#6d806c"), Color("#965849"), Color("#486577"),
	Color("#9a793f"), Color("#695a76"), Color("#416c67"),
]
const CLINIC_TROUSERS := [
	Color("#393d40"), Color("#494c53"), Color("#696251"),
	Color("#434b56"), Color("#55544e"), Color("#53463e"),
]
# Width change across the cheekbone, width change at the jaw, nose projection (metres).
const FACES := [
	Vector3(-.09, -.15, .005), Vector3(.11, .16, -.003),
	Vector3(.035, -.05, .009), Vector3(-.035, .06, -.004),
]
const MODELS := ["patient_a", "receptionist", "patient_a", "nurse", "patient_a", "receptionist", "patient_a", "nurse"]
const SKIN_COLORS := [Color("#f0c5a9"), Color("#a77352"), Color("#d8a37c"), Color("#754b36"), Color("#ebc1a5"), Color("#bf8d63"), Color("#503227")]
# Samples of the face albedo of each base model, before lighting or tinting.
const FACE_ALBEDO := {"patient_a": Color("#9a664a"), "nurse": Color("#a46f4e"), "receptionist": Color("#a76e4c")}
const BUILDS := [
	{"shape": Vector3(.82, 1.0, .85), "height": 1.07, "abdomen": 0.0},
	{"shape": Vector3(1.02, 1.0, 1.10), "height": .94, "abdomen": .095},
	{"shape": Vector3(.99, 1.0, .99), "height": 1.0, "abdomen": 0.0},
	{"shape": Vector3(1.13, 1.0, 1.08), "height": 1.02, "abdomen": .055},
	{"shape": Vector3(.91, 1.0, 1.04), "height": .88, "abdomen": 0.0},
]

static var _body_meshes := {}
static var _gray_textures := {}

static func roll(e: Dictionary, dis: String, vip: bool) -> Dictionary:
	var id := int(e.get("look_id", e.id))
	var rng = RandomNumberGenerator.new()
	rng.seed = absi(hash(id * 2654435 + 977))
	var L := {"glb": "patient_a", "tex": "", "tint": null, "scale": 1.0, "shape": Vector3.ONE, "stoop": 0.0, "head_k": 1.0,
		"hair": -1, "hcol": Color.WHITE, "bald": false, "beard": false, "age": "adult", "female": false, "blouse": null, "trous": null}
	var ar = rng.randf()
	L.age = "kid" if ar < 0.10 else ("elder" if ar < 0.30 else "adult")
	# Different cycle lengths keep successive arrivals varied without tying build or skin to a model.
	L.glb = MODELS[posmod(id, MODELS.size())]
	if OS.get_environment("LOOK_GLB") != "": L.glb = OS.get_environment("LOOK_GLB")
	L.female = L.glb in ["nurse", "receptionist"]
	L.face = posmod(id * 5 + int(id / 4.0), FACES.size())
	var fabric := posmod(id, CLINIC_FABRIC.size())
	if vip and L.glb == "patient_a": fabric = 4
	var base: Color = FACE_ALBEDO.get(L.glb, FACE_ALBEDO.patient_a)
	var target: Color = SKIN_COLORS[posmod(id, SKIN_COLORS.size())]
	var source := base.srgb_to_linear()
	var dest := target.srgb_to_linear()
	L.skin_tint = Color(dest.r / source.r, dest.g / source.g, dest.b / source.b).linear_to_srgb()
	# outfit
	match L.glb:
		"patient_a", "nurse":
			L.tex = "res://assets/chars/clinic/%s_%d.jpg" % [L.glb, fabric]
		"rocker": L.tint = SOFT[rng.randi() % SOFT.size()].lerp(Color.WHITE, 0.45)
		"orderly": L.tex = "res://assets/chars/var/od_%02d.jpg" % (rng.randi() % 8)
		"receptionist":
			L.blouse = CLINIC_FABRIC[fabric]; L.trous = CLINIC_TROUSERS[fabric]
	# hair
	var hc: Color = HAIR_COLS[rng.randi() % HAIR_COLS.size()]
	if L.age == "elder": hc = GREY[rng.randi() % GREY.size()]
	L.hcol = hc
	if L.glb == "patient_a":
		var hr = rng.randf()
		L.bald = hr < (0.34 if L.age == "elder" else 0.18)
		L.beard = (not L.bald) and hr > (0.82 if L.age != "kid" else 2.0)
	if L.glb == "receptionist": L.hair = rng.randi() % 3
	if OS.get_environment("LOOK_GLB") != "": L.hair = id % 3; L.age = "adult"
	# build
	L.build = posmod(id, BUILDS.size())
	var build: Dictionary = BUILDS[L.build]
	var sc = build.height * rng.randf_range(.97, 1.03)
	if L.female: sc *= 0.96
	match L.age:
		"kid": sc = 0.70 + rng.randf() * 0.1; L.head_k = 1.22
		"elder": sc *= 0.96; L.stoop = 0.12 + rng.randf() * 0.14
	L.scale = sc
	if dis == "balloonhead": L.head_k = 1.8
	if L.age != "kid": L.shape = build.shape
	L.outfit = fabric % 3
	if dis == "monochrome":
		if L.blouse != null:
			L.blouse = Color("#b0b0b0")
			L.trous = Color("#767676")
	return L

static func gray_texture(path: String) -> Texture2D:
	if not _gray_textures.has(path):
		var image: Image = load(path).get_image()
		if image.is_compressed(): image.decompress()
		image.convert(Image.FORMAT_L8)
		image.generate_mipmaps()
		_gray_textures[path] = ImageTexture.create_from_image(image)
	return _gray_textures[path]

static func apply(p: CharPuppet, L: Dictionary) -> void:
	p.shape = L.shape; p.stoop = L.stoop; p.head_k = L.head_k
	if p.model == null: return
	p.model.scale = Vector3(L.shape.x * L.scale, L.scale, L.shape.z * L.scale)
	for mi in p.model.find_children("*", "MeshInstance3D", true, false):
		var n = str(mi.name)
		var garment := n == "Clothes" or n.begins_with("Uniform_Blouse")
		var sweater := float(L.outfit == 0 and garment) * .04
		var shape_depth: float = BUILDS[L.build].abdomen if L.age != "kid" else 0.0
		var face := -1 if n.begins_with("Hair_") and n != "Hair_Beard" else int(L.face)
		_apply_body_shape(mi, str(L.glb), shape_depth + sweater, face, bool(L.female))
		if n.begins_with("Reception_Badge") and not p.is_staff: mi.visible = false
		if L.glb == "patient_a":
			if n == "Hair_Beard": mi.visible = (not L.bald) and L.beard
			elif n == "Hair_Buzzed": mi.visible = (not L.bald) and not L.beard
		if n.begins_with("Hair_") or n == "Eyebrows":
			if L.glb == "receptionist" and n.begins_with("Hair_Neat"):
				mi.visible = _recep_hair_vis(n, L.hair)
			_tint_mat(mi, L.hcol if n != "Eyebrows" else L.hcol.lerp(Color(0.4, 0.4, 0.4), 0.5))
		if L.glb == "receptionist" and L.blouse != null: _tint_by_mat(mi, {"Reception_Blouse": L.blouse, "Reception_Collar": L.blouse.lightened(0.35), "Reception_Navy": L.trous, "Reception_Teal": L.trous.lightened(0.15)})

static func _apply_body_shape(mi: MeshInstance3D, base: String, depth: float, face: int, female: bool) -> void:
	if mi.skin == null or not mi.mesh is ArrayMesh: return
	var src := mi.mesh as ArrayMesh
	var bounds := src.get_aabb()
	if src.get_blend_shape_count() != 0: return
	if bounds.position.y >= 1.28 or bounds.end.y <= .82: depth = 0.0
	if bounds.end.y < 1.53 or bounds.position.y > 1.74: face = -1
	if depth == 0.0 and face < 0: return
	var key := "%s:%s:%.3f:%d" % [base, mi.name, depth, face]
	if not _body_meshes.has(key):
		_body_meshes[key] = _shape_body(src, depth, FACES[face] if face >= 0 else Vector3.ZERO, 1.663 if female else 1.705)
	var variant: ArrayMesh = _body_meshes[key]
	if variant.get_surface_count() != src.get_surface_count(): return
	var overrides := []
	for i in src.get_surface_count(): overrides.append(mi.get_surface_override_material(i))
	mi.mesh = variant
	for i in overrides.size(): mi.set_surface_override_material(i, overrides[i])

static func _shape_body(src: ArrayMesh, depth: float, face: Vector3, eye_y: float) -> ArrayMesh:
	var body := ArrayMesh.new()
	for surface in src.get_surface_count():
		var arrays := src.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in vertices.size():
			var v := vertices[i]
			# Shape shirt and skin in the same rest coordinates. The falloff keeps arms and hip joints clear.
			if depth > 0.0 and v.y > .82 and v.y < 1.28:
				var waist := smoothstep(.82, 1.0, v.y) * (1.0 - smoothstep(1.10, 1.28, v.y))
				waist *= 1.0 - smoothstep(.17, .32, absf(v.x))
				v.x *= 1.0 + depth * 1.55 * waist
				v.z += depth * waist * smoothstep(-.03, .10, v.z)
			if face != Vector3.ZERO and v.y > eye_y - .135 and v.y < eye_y + .06:
				var front := smoothstep(-.035, .057, v.z)
				var cheek := 1.0 - smoothstep(.005, .062, absf(v.y - eye_y + .016))
				var jaw := 1.0 - smoothstep(.012, .058, absf(v.y - eye_y + .077))
				v.x *= 1.0 + (face.x * cheek + face.y * jaw) * front
				var nose := (1.0 - smoothstep(.002, .031, absf(v.x))) * (1.0 - smoothstep(.005, .038, absf(v.y - eye_y + .031)))
				v.z += face.z * nose * front
			vertices[i] = v
		arrays[Mesh.ARRAY_VERTEX] = vertices
		# The character materials use the standard streams and the shoe mask in vertex COLOR.
		for channel in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
			arrays[channel] = null
		var flags := src.surface_get_format(surface) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		body.add_surface_from_arrays(src.surface_get_primitive_type(surface), arrays, [], {}, flags)
		if body.get_surface_count() != surface + 1: return src
		body.surface_set_material(surface, src.surface_get_material(surface))
	return body

static func _tint_by_mat(mi: MeshInstance3D, mp: Dictionary) -> void:
	for si in mi.mesh.get_surface_count():
		var m = mi.get_surface_override_material(si)
		if m == null: m = mi.mesh.surface_get_material(si)
		if m is StandardMaterial3D and mp.has(m.resource_name):
			var d: StandardMaterial3D = m.duplicate()
			d.albedo_color = mp[m.resource_name]
			mi.set_surface_override_material(si, d)

static func _recep_hair_vis(n: String, v: int) -> bool:
	match v:
		0: return n in ["Hair_NeatBun", "Hair_NeatBunWrap_-1", "Hair_NeatBunWrap_0", "Hair_NeatBunWrap_1", "Hair_NeatForelock"]
		1: return n in ["Hair_NeatCap", "Hair_NeatForelock"]
	return n in ["Hair_NeatCap"]

static func _tint_mat(mi: MeshInstance3D, col: Color) -> void:
	for si in mi.mesh.get_surface_count():
		var m = mi.get_surface_override_material(si)
		if m == null: m = mi.mesh.surface_get_material(si)
		if m is StandardMaterial3D:
			var d: StandardMaterial3D = m.duplicate()
			d.albedo_color = col
			mi.set_surface_override_material(si, d)
