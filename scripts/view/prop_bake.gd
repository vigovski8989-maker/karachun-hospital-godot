extends RefCounted
## Collapses a procedural prop (Geo boxes, cylinders, spheres under one Node3D) into one mesh per pivot.
## Opaque plain StandardMaterial3D surfaces share vertex_pbr (colour in COLOR, roughness/metallic in UV2,
## same as the static world merge); other opaque materials stay as their own surfaces (same material
## instance, so code that recolours them keeps working). Transparent and special leaves are left as is.
## Non-mesh Node3D children (pivots) keep their transforms and are baked separately, so code that
## animates a pivot still moves its parts. Code must not keep references to the individual leaves.

static var enabled := true   # perf_probe --nobake turns it off for before/after screenshots
static var _cache := {}   # signature -> ArrayMesh, only for all-plain props (shared by every puppet)

static func bake(root: Node3D) -> void:
	if root != null and enabled: _bake_pivot(root)

static func _mergeable(mi: MeshInstance3D) -> bool:
	if mi.get_child_count() > 0 or mi.mesh == null or mi.skin != null or mi.top_level or not mi.visible: return false
	if mi.mesh is ImmediateMesh or mi.material_overlay != null or mi.transparency > 0.0: return false
	if mi.visibility_range_end > 0.0 or mi.visibility_range_begin > 0.0: return false
	for si in mi.mesh.get_surface_count():
		if mi.mesh is PointMesh or mi.mesh is ArrayMesh and (mi.mesh as ArrayMesh).surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES: return false
		var m := mi.get_active_material(si)
		if not m is StandardMaterial3D: return false
		var s: StandardMaterial3D = m
		if s.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or s.normal_enabled or s.uv1_triplanar or s.uv2_triplanar: return false
		if s.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED or s.grow or s.use_point_size: return false
	return true

static func _plain(s: StandardMaterial3D) -> bool:
	return s.albedo_texture == null and not s.emission_enabled and s.shading_mode == BaseMaterial3D.SHADING_MODE_PER_PIXEL \
		and s.cull_mode in [BaseMaterial3D.CULL_BACK, BaseMaterial3D.CULL_DISABLED] and not s.vertex_color_use_as_albedo

static func _bake_pivot(piv: Node3D) -> void:
	var leaves: Array[MeshInstance3D] = []
	for c in piv.get_children():
		if c is MeshInstance3D and _mergeable(c): leaves.append(c)
		elif c is Node3D and not c is MeshInstance3D: _bake_pivot(c)
	if leaves.size() < 2: return
	# split by shadow casting: the baked node can only carry one setting
	var by_shadow := {}
	for mi in leaves:
		var sh := mi.cast_shadow
		if not by_shadow.has(sh): by_shadow[sh] = []
		by_shadow[sh].append(mi)
	for sh in by_shadow:
		var part: Array = by_shadow[sh]
		if part.size() < 2: continue
		var mesh := _build(part)
		if mesh == null: continue
		var out := MeshInstance3D.new()
		out.name = "Baked"
		out.mesh = mesh
		out.cast_shadow = sh
		for mi in part:
			piv.remove_child(mi)
			mi.free()
		piv.add_child(out)

static func _build(part: Array) -> ArrayMesh:
	var sig := PackedStringArray()
	var all_plain := true
	for mi: MeshInstance3D in part:
		for si in mi.mesh.get_surface_count():
			var s: StandardMaterial3D = mi.get_active_material(si)
			var mk := ""
			if _plain(s): mk = "%s|%.3f|%.3f|%d" % [s.albedo_color.to_html(true), s.roughness, s.metallic, s.cull_mode]
			else:
				all_plain = false
				mk = str(s.get_instance_id())
			sig.append("%d:%d:%s:%s" % [mi.mesh.get_instance_id(), si, var_to_str(mi.transform), mk])
	var key := "\n".join(sig)
	if all_plain and _cache.has(key):
		var hit = _cache[key].get_ref()
		if hit != null: return hit
	var groups := {}   # material key -> {m, v, n, c, uv, uv2}
	var order := []
	for mi: MeshInstance3D in part:
		var xf := mi.transform
		var nxf := Transform3D(xf.basis.inverse().transposed(), Vector3.ZERO)
		var flip := xf.basis.determinant() < 0.0
		for si in mi.mesh.get_surface_count():
			var s: StandardMaterial3D = mi.get_active_material(si)
			var plain := _plain(s)
			var gm: Material = WorldBuild.pbr_mat(s.cull_mode == BaseMaterial3D.CULL_DISABLED) if plain else s
			var gk := gm.get_instance_id()
			if not groups.has(gk):
				groups[gk] = {"m": gm, "plain": plain, "v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(),
					"uv": PackedVector2Array(), "uv2": PackedVector2Array()}
				order.append(gk)
			var G: Dictionary = groups[gk]
			var e: Dictionary = WorldBuild._src_arrays(mi.mesh, si)
			if flip: e = WorldBuild._flipped(e)
			var cnt: int = e.v.size()
			if cnt == 0: return null   # no CPU-side arrays (should not happen): leave the prop unbaked
			G.v.append_array(xf * e.v)
			G.n.append_array(nxf * e.n)
			if plain:
				var cf := PackedColorArray()   # the source material ignored mesh colours: flat albedo
				cf.resize(cnt)
				cf.fill(s.albedo_color)
				G.c.append_array(cf)
				var fill := PackedVector2Array()
				fill.resize(cnt)
				fill.fill(Vector2(s.roughness, s.metallic))
				G.uv2.append_array(fill)
			else:
				G.c.append_array(WorldBuild._colors(e, Color.WHITE))
				G.uv.append_array(e.uv)
	var am := ArrayMesh.new()
	for gk in order:
		var G: Dictionary = groups[gk]
		if G.v.is_empty(): continue
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = G.v
		arr[Mesh.ARRAY_NORMAL] = G.n
		arr[Mesh.ARRAY_COLOR] = G.c
		if G.plain: arr[Mesh.ARRAY_TEX_UV2] = G.uv2
		else: arr[Mesh.ARRAY_TEX_UV] = G.uv
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_material(am.get_surface_count() - 1, G.m)
	if am.get_surface_count() == 0: return null
	if all_plain:
		if _cache.size() > 512: _cache.clear()
		_cache[key] = weakref(am)
	return am
