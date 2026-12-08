# Adds generated LODs to the baked staff meshes in assets/chars/staff_faces/ without re-running the bake.
# Only heavy meshes (the doctor bodies) are rewritten; each result is checked against the original first:
# same surfaces, vertex counts, vertex format (COLOR is what StaffFaces.apply branches on), skin data
# and materials. Run: godot --headless --path . -s res://build_tools/add_staff_face_lods.gd
extends SceneTree

const Faces = preload("res://scripts/view/staff_faces.gd")
const MeshLods = preload("res://scripts/view/mesh_lods.gd")
const FORMAT_MASK := Mesh.ARRAY_FORMAT_VERTEX | Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_TANGENT \
	| Mesh.ARRAY_FORMAT_COLOR | Mesh.ARRAY_FORMAT_TEX_UV | Mesh.ARRAY_FORMAT_TEX_UV2 \
	| Mesh.ARRAY_FORMAT_BONES | Mesh.ARRAY_FORMAT_WEIGHTS | Mesh.ARRAY_FORMAT_INDEX

func _initialize() -> void:
	var failed := false
	var done := 0
	for file in DirAccess.get_files_at(Faces.MESH_DIR):
		if not file.ends_with(".res"): continue
		var path := Faces.MESH_DIR + file
		var src := load(path) as ArrayMesh
		if src == null:
			printerr("not an ArrayMesh: ", path); failed = true; continue
		if _has_lods(src) or MeshLods.tri_count(src) < MeshLods.MIN_TRIS: continue
		var out := MeshLods.with_lods(src)
		var problem := _compare(src, out)
		if problem != "":
			printerr(path, ": ", problem); failed = true; continue
		if ResourceSaver.save(out, path, ResourceSaver.FLAG_COMPRESS) != OK:
			printerr("failed saving ", path); failed = true; continue
		done += 1
		print("LODS ", file, " tris ", MeshLods.tri_count(src))
	print("STAFF_FACE_LODS_OK " + str(done) if not failed else "STAFF_FACE_LODS_FAILED")
	quit(1 if failed else 0)

static func _has_lods(am: ArrayMesh) -> bool:
	var d: Dictionary = RenderingServer.mesh_get_surface(am.get_rid(), 0)
	return not (d.get("lods", []) as Array).is_empty()

static func _compare(a: ArrayMesh, b: ArrayMesh) -> String:
	if b == a: return "no LODs were generated"
	if a.get_surface_count() != b.get_surface_count(): return "surface count changed"
	for s in a.get_surface_count():
		if (a.surface_get_format(s) & FORMAT_MASK) != (b.surface_get_format(s) & FORMAT_MASK):
			return "vertex format changed on surface %d" % s
		if a.surface_get_material(s) != b.surface_get_material(s): return "material changed on surface %d" % s
		var aa := a.surface_get_arrays(s)
		var ba := b.surface_get_arrays(s)
		for k in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_COLOR, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_INDEX]:
			var x = aa[k]; var y = ba[k]
			if (x == null) != (y == null): return "array %d appeared or vanished on surface %d" % [k, s]
			if x != null and x != y: return "array %d differs on surface %d" % [k, s]
	return ""
