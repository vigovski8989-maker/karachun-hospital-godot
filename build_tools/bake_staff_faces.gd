# Bake 36 genuinely distinct rigged 3D staff characters (6 roles x 6 variants):
# combines distinct hand-painted clinic heads and distinct anatomical body builds. The uniform is the same for everybody
# in a role: its colour is painted into the atlases by build_tools/paint_clothes.py (run it and import the project first).
extends SceneTree

const Faces = preload("res://scripts/view/staff_faces.gd")
const MeshLods = preload("res://scripts/view/mesh_lods.gd")

const RECIPES := {
	"doctor": [
		{"body": "clinic/therapist_reference", "head": "clinic/therapist_reference", "glasses": true},
		{"body": "clinic/therapist_reference", "head": "clinic/surgeon_v1", "glasses": false},
		{"body": "clinic/therapist_reference", "head": "clinic/pocketwinter_reference", "glasses": false},
		{"body": "clinic/therapist_reference", "head": "clinic/chief_v1", "glasses": false},
		{"body": "clinic/therapist_reference", "head": "clinic/nurse_reference", "glasses": false},
		{"body": "clinic/therapist_reference", "head": "clinic/hiccupclock_v1", "glasses": false},
	],
	"nurse": [
		{"body": "clinic/nurse_v1", "head": "clinic/nurse_v1"},
		{"body": "clinic/nurse_reference", "head": "clinic/nurse_reference"},
		{"body": "clinic/surgeon_v1", "head": "clinic/surgeon_v1"},
		{"body": "clinic/nurse_reference", "head": "clinic/hiccupclock_v1"},
		{"body": "clinic/nurse_reference", "head": "clinic/sneezykidney_v1"},
		{"body": "clinic/nurse_v1", "head": "clinic/receptionist_v1", "hair_tint": Color("#362a28")},
	],
	"receptionist": [
		{"body": "clinic/receptionist_v1", "head": "clinic/receptionist_v1"},
		{"body": "clinic/receptionist_v1", "head": "clinic/nurse_reference"},
		{"body": "clinic/receptionist_v1", "head": "clinic/rubberjoint_v1"},
		{"body": "clinic/receptionist_v1", "head": "clinic/hiccupclock_v1"},
		{"body": "clinic/handyman_v1", "head": "clinic/pocketwinter_reference"},
		{"body": "clinic/receptionist_v1", "head": "clinic/nurse_v1", "hair_tint": Color("#5e3f2d")},
	],
	"dispatcher": [
		{"body": "clinic/receptionist_v1", "head": "clinic/nurse_reference"},
		{"body": "clinic/receptionist_v1", "head": "clinic/sneezykidney_v1"},
		{"body": "clinic/handyman_v1", "head": "clinic/lowbattery_v1"},
		{"body": "clinic/receptionist_v1", "head": "clinic/hiccupclock_v1"},
		{"body": "clinic/handyman_v1", "head": "clinic/echo_v1"},
		{"body": "clinic/receptionist_v1", "head": "clinic/rubberjoint_v1"},
	],
	"handyman": [
		{"body": "clinic/handyman_v1", "head": "clinic/handyman_v1"},
		{"body": "clinic/handyman_v1", "head": "clinic/moonboots_v1"},
		{"body": "clinic/handyman_v1", "head": "clinic/pocketwinter_reference"},
		{"body": "clinic/handyman_v1", "head": "clinic/chief_v1"},
		{"body": "clinic/handyman_v1", "head": "clinic/echo_v1"},
		{"body": "clinic/handyman_v1", "head": "clinic/lowbattery_v1"},
	],
	"orderly": [
		{"body": "clinic/orderly_v1", "head": "clinic/orderly_v1"},
		{"body": "clinic/orderly_v1", "head": "clinic/lowbattery_v1"},
		{"body": "clinic/orderly_v1", "head": "clinic/pocketwinter_reference"},
		{"body": "clinic/orderly_v1", "head": "clinic/moonboots_v1"},
		{"body": "clinic/orderly_v1", "head": "clinic/echo_v1"},
		{"body": "clinic/orderly_v1", "head": "clinic/surgeon_v1"},
	],
}

const LOWER_HAIR_HEADS := [
	"clinic/diarrhea_v1",
	"clinic/selfiesyndrome_v1",
	"clinic/pocketwinter_reference",
	"clinic/nurse_reference",
]

var _scene_cache: Dictionary = {}
var _image_cache: Dictionary = {}
var _skin_avg_cache: Dictionary = {}

func _initialize() -> void:
	_bake.call_deferred()

func _get_model_surface(glb_path: String) -> MeshInstance3D:
	if not _scene_cache.has(glb_path):
		var sc := load("res://assets/chars/%s.glb" % glb_path) as PackedScene
		_scene_cache[glb_path] = sc.instantiate()
	var inst: Node = _scene_cache[glb_path]
	for node in inst.find_children("*ReferenceSurface", "MeshInstance3D", true, false):
		return node as MeshInstance3D
	return null

# The atlas as it was before the clothes were painted: the one inside the .glb. Skin and hair are told by their colour,
# and pink or yellow cloth would pass for skin.
func _original_atlas(glb_path: String) -> Image:
	if not _image_cache.has(glb_path):
		var file := FileAccess.open("res://assets/chars/%s.glb" % glb_path, FileAccess.READ)
		file.seek(12)
		var json_length := file.get_32()
		file.seek(20)
		var doc: Dictionary = JSON.parse_string(file.get_buffer(json_length).get_string_from_utf8())
		var am := _get_model_surface(glb_path).mesh as ArrayMesh
		var wanted := am.surface_get_material(_main_surface_idx(am)).resource_name
		for m in doc.materials:
			if str(m.get("name", "")) != wanted:
				continue
			var texture: Dictionary = doc.textures[int(m.pbrMetallicRoughness.baseColorTexture.index)]
			var view: Dictionary = doc.bufferViews[int(doc.images[int(texture.source)].bufferView)]
			file.seek(28 + json_length + int(view.get("byteOffset", 0)))
			var img := Image.new()
			img.load_jpg_from_buffer(file.get_buffer(int(view.byteLength)))
			_image_cache[glb_path] = img
	return _image_cache[glb_path]

func _sample(img: Image, uv: Vector2) -> Color:
	return img.get_pixel(
		clampi(int(uv.x * img.get_width()), 0, img.get_width() - 1),
		clampi(int(uv.y * img.get_height()), 0, img.get_height() - 1)
	)

func _skin_weight(px: Color) -> float:
	return smoothstep(0.14, 0.44, px.r) * smoothstep(0.032, 0.125, px.r - px.b)

func _avg_face_skin(glb_path: String) -> Color:
	if _skin_avg_cache.has(glb_path):
		return _skin_avg_cache[glb_path]
	var mi := _get_model_surface(glb_path)
	var am := mi.mesh as ArrayMesh
	var main_s := _main_surface_idx(am)
	var arr := am.surface_get_arrays(main_s)
	var V: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var UV: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var img := _original_atlas(glb_path)
	var sum := Color(0, 0, 0, 1)
	var cnt := 0
	for i in V.size():
		var p := V[i]
		if p.y > 1.66 and p.y < 1.72 and absf(p.x) > 0.015 and absf(p.x) < 0.048 and p.z > 0.085:
			var px := _sample(img, UV[i])
			sum.r += px.r; sum.g += px.g; sum.b += px.b
			cnt += 1
	if cnt > 0:
		sum.r /= cnt; sum.g /= cnt; sum.b /= cnt
	else:
		sum = Color("#b58064")
	_skin_avg_cache[glb_path] = sum
	return sum

func _main_surface_idx(am: ArrayMesh) -> int:
	var best_s := 0
	var best_v := 0
	for s in am.get_surface_count():
		var vc := am.surface_get_array_len(s)
		if vc > best_v:
			best_v = vc
			best_s = s
	return best_s

func _find_bind(sk: Skin, bone_name: String) -> int:
	for i in sk.get_bind_count():
		if str(sk.get_bind_name(i)) == bone_name:
			return i
	return -1

func _build_bone_map(src_skin: Skin, dst_skin: Skin) -> PackedInt32Array:
	var mp := PackedInt32Array()
	mp.resize(src_skin.get_bind_count())
	for i in src_skin.get_bind_count():
		var nm := str(src_skin.get_bind_name(i))
		var target := _find_bind(dst_skin, nm)
		mp[i] = target if target >= 0 else 0
	return mp

func _bake() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Faces.MESH_DIR))
	for role in RECIPES:
		var variants: Array = RECIPES[role]
		for variant in variants.size():
			var target_base_mi := _get_model_surface(Faces.model_for(role, variant))
			if target_base_mi == null:
				printerr("Missing target surface for ", role, " variant ", variant)
				quit(1)
				return
			var target_skin: Skin = target_base_mi.skin
			var recipe: Dictionary = variants[variant]
			var bspec: Dictionary = Faces.build_spec(role, variant)
			var mesh := _compose_character(role, variant, recipe, bspec, target_skin)
			mesh = MeshLods.with_lods(mesh)   # heavy bodies get LODs (see build_tools/add_staff_face_lods.gd)
			var out_path := Faces.MESH_DIR + "%s-%d.res" % [role, variant]
			if ResourceSaver.save(mesh, out_path, ResourceSaver.FLAG_COMPRESS) != OK:
				printerr("Failed saving ", out_path)
				quit(1)
				return
	for k in _scene_cache:
		(_scene_cache[k] as Node).free()
	_scene_cache.clear()
	print("STAFF_FACE_ASSETS_OK")
	quit(0)

func _exposed_body_skin_mask(role: String, body_glb: String, p: Vector3, px: Color) -> float:
	var sw := _skin_weight(px)
	if sw <= 0.01:
		return 0.0
	var ax := absf(p.x)
	var hands := 0.0
	if body_glb == "clinic/nurse_reference":
		hands = smoothstep(0.20, 0.27, ax) if (p.y > 0.72 and p.y < 1.44) else 0.0
	elif role in ["nurse", "receptionist", "dispatcher", "orderly", "handyman"]:
		hands = smoothstep(0.24, 0.33, ax) if (p.y > 0.68 and p.y < 1.38) else 0.0
	else:
		hands = smoothstep(0.30, 0.38, ax) if (p.y > 0.68 and p.y < 1.24) else 0.0
	var neck := smoothstep(1.44, 1.52, p.y) * (1.0 - smoothstep(0.068, 0.105, ax))
	return sw * maxf(hands, neck)

func _compose_character(role: String, _variant: int, recipe: Dictionary, bspec: Dictionary, target_skin: Skin) -> ArrayMesh:
	var body_glb: String = str(recipe["body"])
	var head_glb: String = str(recipe["head"])
	var same_head := (body_glb == head_glb)

	var body_mi := _get_model_surface(body_glb)
	var body_am := body_mi.mesh as ArrayMesh
	var body_skin: Skin = body_mi.skin
	var body_to_target := _build_bone_map(body_skin, target_skin)
	var body_main_s := _main_surface_idx(body_am)

	var body_face_col := _avg_face_skin(body_glb).srgb_to_linear()
	var head_face_col := _avg_face_skin(head_glb).srgb_to_linear()
	var skin_gain := Color(
		clampf(head_face_col.r / maxf(body_face_col.r, 0.05), 0.52, 1.48),
		clampf(head_face_col.g / maxf(body_face_col.g, 0.05), 0.52, 1.48),
		clampf(head_face_col.b / maxf(body_face_col.b, 0.05), 0.52, 1.48),
		1.0
	)

	var result := ArrayMesh.new()
	var body_head_bi := _find_bind(body_skin, "Head")
	var body_neck_bi := _find_bind(body_skin, "neck_01")

	for s in body_am.get_surface_count():
		if role == "doctor" and s == 1 and not bool(recipe.get("glasses", false)):
			continue
		var is_main := (s == body_main_s)
		var cut_head := (not same_head) and is_main
		_append_filtered_surface(
			result, body_am, s, body_to_target, bspec,
			cut_head, false, false,
			body_head_bi, body_neck_bi,
			role, body_glb, cut_head, same_head, skin_gain
		)

	if not same_head or recipe.has("hair_tint"):
		if same_head and recipe.has("hair_tint"):
			# Handled below via hair_tint on donor head when grafted; for same_head we only use hair_tint on grafted/dispatcher variants
			pass
	if not same_head:
		var head_mi := _get_model_surface(head_glb)
		var head_am := head_mi.mesh as ArrayMesh
		var head_skin: Skin = head_mi.skin
		var head_to_target := _build_bone_map(head_skin, target_skin)
		var head_main_s := _main_surface_idx(head_am)
		var h_head_bi := _find_bind(head_skin, "Head")
		var h_neck_bi := _find_bind(head_skin, "neck_01")
		var allow_low_hair := head_glb in LOWER_HAIR_HEADS
		var h_tint = recipe.get("hair_tint")
		_append_filtered_surface(
			result, head_am, head_main_s, head_to_target, bspec,
			false, true, allow_low_hair,
			h_head_bi, h_neck_bi,
			role, head_glb, h_tint is Color, true, Color.WHITE, h_tint
		)
	elif recipe.has("hair_tint"):
		# Apply subtle hair tint on last surface if same_head (e.g. dispatcher-4)
		var h_col: Color = recipe["hair_tint"]
		var main_idx := result.get_surface_count() - 1
		_tint_hair_on_surface(result, main_idx, h_col, _original_atlas(body_glb))

	return result

func _tint_hair_on_surface(mesh: ArrayMesh, surf_idx: int, target_hair: Color, img: Image) -> void:
	var arr := mesh.surface_get_arrays(surf_idx)
	var V: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var UV: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var C = arr[Mesh.ARRAY_COLOR]
	var mat := mesh.surface_get_material(surf_idx) as StandardMaterial3D
	if img == null or UV.size() != V.size():
		return
	var cols: PackedColorArray
	if C is PackedColorArray and (C as PackedColorArray).size() == V.size():
		cols = C
	else:
		cols = PackedColorArray()
		cols.resize(V.size())
		cols.fill(Color.WHITE)
	var h_lin := target_hair.srgb_to_linear()
	for i in V.size():
		if V[i].y > 1.71:
			var px := _sample(img, UV[i])
			var hm := smoothstep(1.71, 1.79, V[i].y) * (1.0 - _skin_weight(px)) * (1.0 - smoothstep(0.48, 0.68, px.b))
			if hm > 0.01:
				var src_lin := px.srgb_to_linear()
				var gain := Color(
					clampf(h_lin.r / maxf(src_lin.r, 0.06), 0.25, 1.0),
					clampf(h_lin.g / maxf(src_lin.g, 0.06), 0.25, 1.0),
					clampf(h_lin.b / maxf(src_lin.b, 0.06), 0.25, 1.0),
					1.0
				)
				cols[i] = cols[i].lerp(gain, hm)
	arr[Mesh.ARRAY_COLOR] = cols
	var prim := mesh.surface_get_primitive_type(surf_idx)
	var flags := mesh.surface_get_format(surf_idx) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
	mat.vertex_color_use_as_albedo = true
	mesh.surface_remove(surf_idx)
	mesh.add_surface_from_arrays(prim, arr, [], {}, flags)
	mesh.surface_set_material(mesh.get_surface_count() - 1, mat)

func _append_filtered_surface(
	dst: ArrayMesh,
	src: ArrayMesh,
	s: int,
	bone_map: PackedInt32Array,
	bspec: Dictionary,
	remove_body_head: bool,
	keep_only_donor_head: bool,
	allow_low_hair: bool,
	head_bi: int,
	neck_bi: int,
	role: String,
	glb_id: String,
	apply_recolor: bool,
	same_head: bool,
	skin_gain: Color,
	donor_hair_tint = null
) -> void:
	var arr := src.surface_get_arrays(s)
	var V: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var N: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var T = arr[Mesh.ARRAY_TANGENT]
	var UV = arr[Mesh.ARRAY_TEX_UV]
	var B: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var W: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var IDX = arr[Mesh.ARRAY_INDEX]

	var has_uv := UV is PackedVector2Array and (UV as PackedVector2Array).size() == V.size()
	var has_tan := T is PackedFloat32Array and (T as PackedFloat32Array).size() == V.size() * 4
	var has_bw := B.size() > 0 and W.size() == B.size()
	var per: int = (B.size() / V.size()) if has_bw else 0

	var orig_mat := src.surface_get_material(s) as StandardMaterial3D
	var img := _original_atlas(glb_id) if has_uv and orig_mat != null and orig_mat.albedo_texture != null else null

	# Precompute per-vertex head & neck weights
	var v_wh := PackedFloat32Array()
	var v_wn := PackedFloat32Array()
	v_wh.resize(V.size())
	v_wn.resize(V.size())
	if has_bw:
		for i in V.size():
			var wh := 0.0
			var wn := 0.0
			for j in per:
				var bi := B[i * per + j]
				var w := W[i * per + j]
				if bi == head_bi: wh += w
				elif bi == neck_bi: wn += w
			v_wh[i] = wh
			v_wn[i] = wn

	var src_indices: PackedInt32Array
	if IDX is PackedInt32Array and (IDX as PackedInt32Array).size() > 0:
		src_indices = IDX
	else:
		src_indices = PackedInt32Array()
		src_indices.resize(V.size())
		for i in V.size():
			src_indices[i] = i

	var kept_tris := PackedInt32Array()
	var tri_count: int = src_indices.size() / 3
	for ti in tri_count:
		var i0 := src_indices[ti * 3]
		var i1 := src_indices[ti * 3 + 1]
		var i2 := src_indices[ti * 3 + 2]
		var c := (V[i0] + V[i1] + V[i2]) / 3.0
		var wh := (v_wh[i0] + v_wh[i1] + v_wh[i2]) / 3.0
		var wn := (v_wn[i0] + v_wn[i1] + v_wn[i2]) / 3.0

		var px := Color.WHITE
		if img != null:
			var uvc: Vector2 = ((UV as PackedVector2Array)[i0] + (UV as PackedVector2Array)[i1] + (UV as PackedVector2Array)[i2]) / 3.0
			px = _sample(img, uvc)
		var is_skin := _skin_weight(px) > 0.25

		var r_neck := Vector2(c.x, c.z + 0.024).length()
		if remove_body_head:
			var drop := false
			if c.y > 1.614:
				drop = true
			elif wh >= 0.58 and c.y > 1.594:
				drop = true
			elif is_skin and c.y > 1.596 and (r_neck < 0.070 or c.z > 0.01):
				drop = true
			if drop:
				continue
		elif keep_only_donor_head:
			var is_dark_hair := (px.r < 0.36 and px.g < 0.30 and px.b < 0.28)
			var is_ginger_hair := (glb_id == "clinic/pocketwinter_reference" and px.r > 0.28 and (px.r - px.b) > 0.14 and c.y >= 1.615)
			var is_beard_zone := (glb_id in ["clinic/surgeon_v1", "clinic/echo_v1", "clinic/lowbattery_v1"] and c.z > -0.015 and absf(c.x) < 0.058 and c.y >= 1.552)
			var take := false
			if c.y >= 1.636:
				take = true
			elif c.y >= 1.608 and (is_skin or is_dark_hair or is_ginger_hair or is_beard_zone) and absf(c.x) < 0.068:
				take = true
			elif c.y >= 1.568 and c.z > 0.008 and absf(c.x) < 0.062 and wh >= 0.28 and (is_skin or is_beard_zone):
				take = true
			elif c.y >= 1.522 and r_neck < 0.061 and (wh + wn) >= 0.42:
				take = true
			elif allow_low_hair and c.y >= 1.542 and wh >= 0.44 and is_dark_hair and c.z < 0.042:
				take = true
			# Strip any outer collar tips on short-haired donor models below earlobes, while always preserving the central neck shaft
			if not allow_low_hair and c.y < 1.634 and r_neck >= 0.059 and not is_skin and not is_beard_zone:
				take = false
			if not take:
				continue

		kept_tris.append(i0)
		kept_tris.append(i1)
		kept_tris.append(i2)

	if kept_tris.is_empty():
		return

	var remap := PackedInt32Array()
	remap.resize(V.size())
	remap.fill(-1)

	var out_v := PackedVector3Array()
	var out_n := PackedVector3Array()
	var out_t := PackedFloat32Array()
	var out_uv := PackedVector2Array()
	var out_b := PackedInt32Array()
	var out_w := PackedFloat32Array()
	var out_idx := PackedInt32Array()
	var gains: Array[Color] = []

	var peak_r := 1.0
	var peak_g := 1.0
	var peak_b := 1.0

	for k in kept_tris.size():
		var oi := kept_tris[k]
		var ni := remap[oi]
		if ni < 0:
			ni = out_v.size()
			remap[oi] = ni
			var p := V[oi]
			var wp := p
			if not keep_only_donor_head:
				wp = Faces.warp_body(p, bspec)
				# Tuck upper rim of kept lower neck slightly inside donor neck cylinder
				if remove_body_head and p.y > 1.545 and p.y <= 1.600 and Vector2(p.x, p.z + 0.024).length() < 0.062 and (v_wh[oi] + v_wn[oi]) > 0.42:
					var tuck := 0.050 * smoothstep(1.545, 1.585, p.y)
					wp.x *= (1.0 - tuck)
					wp.z = -0.024 + (wp.z + 0.024) * (1.0 - tuck)
			out_v.append(wp)

			if oi < N.size():
				var nrm := N[oi]
				if not keep_only_donor_head and p.distance_squared_to(wp) > 1e-8:
					var dx := (Faces.warp_body(p + Vector3(0.002, 0, 0), bspec) - wp) * 500.0
					var dy := (Faces.warp_body(p + Vector3(0, 0.002, 0), bspec) - wp) * 500.0
					var dz := (Faces.warp_body(p + Vector3(0, 0, 0.002), bspec) - wp) * 500.0
					var jac := Basis(dx, dy, dz)
					if absf(jac.determinant()) > 0.02:
						nrm = (jac.inverse().transposed() * nrm).normalized()
				out_n.append(nrm)

			if has_tan:
				var ta := T as PackedFloat32Array
				for tc in 4:
					out_t.append(ta[oi * 4 + tc])
			if has_uv:
				out_uv.append((UV as PackedVector2Array)[oi])
			if has_bw:
				for j in per:
					var old_b := B[oi * per + j]
					out_b.append(bone_map[old_b] if old_b >= 0 and old_b < bone_map.size() else 0)
					out_w.append(W[oi * per + j])

			if apply_recolor and img != null:
				var uv_i: Vector2 = (UV as PackedVector2Array)[oi]
				var px_i := _sample(img, uv_i)
				var g_col := Color.WHITE
				if keep_only_donor_head and donor_hair_tint is Color and p.y > 1.71:
					var hm := smoothstep(1.71, 1.79, p.y) * (1.0 - _skin_weight(px_i)) * (1.0 - smoothstep(0.48, 0.68, px_i.b))
					if hm > 0.01:
						var h_lin := (donor_hair_tint as Color).srgb_to_linear()
						var s_lin := px_i.srgb_to_linear()
						var h_gain := Color(
							clampf(h_lin.r / maxf(s_lin.r, 0.06), 0.22, 1.15),
							clampf(h_lin.g / maxf(s_lin.g, 0.06), 0.22, 1.15),
							clampf(h_lin.b / maxf(s_lin.b, 0.06), 0.22, 1.15),
							1.0
						)
						g_col = g_col.lerp(h_gain, hm)
				elif not same_head:
					var sm := _exposed_body_skin_mask(role, glb_id, p, px_i)
					if sm > 0.001:
						g_col = g_col.lerp(skin_gain, sm)
				peak_r = maxf(peak_r, g_col.r)
				peak_g = maxf(peak_g, g_col.g)
				peak_b = maxf(peak_b, g_col.b)
				gains.append(g_col)

		out_idx.append(ni)

	var new_arr := []
	new_arr.resize(Mesh.ARRAY_MAX)
	new_arr[Mesh.ARRAY_VERTEX] = out_v
	if out_n.size() == out_v.size():
		new_arr[Mesh.ARRAY_NORMAL] = out_n
	if has_tan:
		new_arr[Mesh.ARRAY_TANGENT] = out_t
	if has_uv:
		new_arr[Mesh.ARRAY_TEX_UV] = out_uv
	if has_bw:
		new_arr[Mesh.ARRAY_BONES] = out_b
		new_arr[Mesh.ARRAY_WEIGHTS] = out_w
	new_arr[Mesh.ARRAY_INDEX] = out_idx

	# the doctor's atlas already has the cream in it: that leaves the coat white
	var base_tint := Color.WHITE if role == "doctor" and not keep_only_donor_head else Color("#f3e8d6")
	var out_mat: StandardMaterial3D = orig_mat.duplicate() if orig_mat != null else StandardMaterial3D.new()
	out_mat.metallic = 0.0
	out_mat.roughness = maxf(out_mat.roughness, 0.78)
	out_mat.metallic_specular = 0.18
	if img != null and not keep_only_donor_head and Faces.CLOTHES.has("%s:%s" % [role, glb_id]):
		out_mat.albedo_texture = load(Faces.CLOTHES["%s:%s" % [role, glb_id]])

	if apply_recolor and not gains.is_empty():
		var out_c := PackedColorArray()
		out_c.resize(gains.size())
		for i in gains.size():
			var gc := gains[i]
			out_c[i] = Color(
				clampf(gc.r / peak_r, 0.0, 1.0),
				clampf(gc.g / peak_g, 0.0, 1.0),
				clampf(gc.b / peak_b, 0.0, 1.0),
				1.0
			)
		new_arr[Mesh.ARRAY_COLOR] = out_c
		out_mat.vertex_color_use_as_albedo = true
		var lin_tint := base_tint.srgb_to_linear()
		var scaled_albedo := Color(lin_tint.r * peak_r, lin_tint.g * peak_g, lin_tint.b * peak_b, 1.0).linear_to_srgb()
		out_mat.albedo_color = scaled_albedo
	else:
		out_mat.vertex_color_use_as_albedo = false
		if img != null:
			out_mat.albedo_color = base_tint

	var surf_idx := dst.get_surface_count()
	var flags := src.surface_get_format(s) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
	dst.add_surface_from_arrays(src.surface_get_primitive_type(s), new_arr, [], {}, flags)
	dst.surface_set_material(surf_idx, out_mat)
