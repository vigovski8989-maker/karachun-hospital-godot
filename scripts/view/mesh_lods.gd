extends RefCounted
# Level-of-detail for meshes built in code (baked staff bodies, sculpted doctor clothes, shoe-masked bodies).
# ArrayMesh.add_surface_from_arrays(..., lods = {}) drops the LODs the importer made, so every copy of a
# 37-69k triangle doctor was drawn at full detail even as a 20-pixel figure. ImporterMesh rebuilds them;
# vertex order and count are kept, so skin weights, vertex colours and materials stay as they were.

const MIN_TRIS := 3000          # small meshes gain nothing and cost build time
const NORMAL_MERGE_ANGLE := 25.0
const NORMAL_SPLIT_ANGLE := 60.0

# Nothing is drawn in headless runs (checks, probes without a window): skip the LOD work there.
static func enabled() -> bool:
	return DisplayServer.get_name() != "headless"

# The LODs the importer already built for surface `s` of `src`, in the form add_surface_from_arrays takes.
# Valid for a copy whose vertices were moved but not reordered (sculpted clothes, shoe-masked bodies);
# copying them takes a few ms, generating new ones 40-90 ms per mesh. Empty when `src` has none.
static func source_lods(src: ArrayMesh, s: int) -> Dictionary:
	var out := {}
	if not enabled(): return out
	var d: Dictionary = RenderingServer.mesh_get_surface(src.get_rid(), s)
	var lods: Array = d.get("lods", [])
	var count := int(d.get("index_count", 0))
	var vcount := int(d.get("vertex_count", 0))
	var ib: PackedByteArray = d.get("index_data", PackedByteArray())
	if lods.is_empty() or count <= 0 or ib.is_empty(): return out
	var wide := ib.size() >= count * 4
	for l in lods:
		var bytes: PackedByteArray = l.get("index_data", PackedByteArray())
		var idx := PackedInt32Array()
		if wide:
			idx = bytes.to_int32_array()
		else:
			idx.resize(bytes.size() / 2)
			for i in idx.size(): idx[i] = bytes.decode_u16(i * 2)
		if idx.size() < 3 or idx.size() % 3 != 0: continue
		var hi := 0
		for v in idx: hi = maxi(hi, v)
		if hi >= vcount: return {}
		out[float(l.get("edge_length", 0.0))] = idx
	return out

static func tri_count(am: ArrayMesh) -> int:
	var n := 0
	for s in am.get_surface_count():
		var a := am.surface_get_arrays(s)
		var idx = a[Mesh.ARRAY_INDEX]
		n += (idx.size() if idx != null else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return n

# Returns a copy of `am` with generated LODs, or `am` itself when it is too small or not indexed triangles.
# Costs 40-140 ms per heavy mesh: offline tools, or a runtime fallback when source_lods() has nothing.
# Saving the result needs a real renderer (run tools with a window, not --headless).
static func with_lods(am: ArrayMesh, min_tris := MIN_TRIS) -> ArrayMesh:
	if am == null or am.get_surface_count() == 0 or tri_count(am) < min_tris:
		return am
	var im := ImporterMesh.new()
	for bi in am.get_blend_shape_count():
		im.add_blend_shape(am.get_blend_shape_name(bi))
	im.set_blend_shape_mode(am.blend_shape_mode)
	for s in am.get_surface_count():
		if am.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			return am
		var arrays := am.surface_get_arrays(s)
		if arrays[Mesh.ARRAY_INDEX] == null:
			return am
		var flags := am.surface_get_format(s) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, am.surface_get_blend_shape_arrays(s), {},
			am.surface_get_material(s), am.surface_get_name(s), flags)
	im.generate_lods(NORMAL_MERGE_ANGLE, NORMAL_SPLIT_ANGLE, [])
	var out := im.get_mesh()
	if out == null or out.get_surface_count() != am.get_surface_count():
		return am
	return out
