# Static 3D micro-detailing enrichment for clinical machines, desks, lab benches, and beds.
# All added sub-meshes merge into WorldBuild's chunked ArrayMeshes (zero extra draw calls!).
class_name MachineDetail
extends RefCounted

static var _mats := {}
static var _bounds_cache := {}
static var _elchair_torus: TorusMesh

static func _m(name: String) -> StandardMaterial3D:
	if _mats.has(name): return _mats[name]
	var defs := {
		"brass":   [Color("#c99c4e"), 0.34, 0.68],
		"copper":  [Color("#b86d43"), 0.38, 0.62],
		"walnut":  [Color("#6e492e"), 0.62, 0.0],
		"oak":     [Color("#a8784c"), 0.60, 0.0],
		"ivory":   [Color("#d8c6aa"), 0.64, 0.0],
		"charcoal":[Color("#38312b"), 0.56, 0.18],
		"shade":   [Color("#497a56"), 0.48, 0.05],
		"folder_a":[Color("#cfa66e"), 0.84, 0.0],
		"folder_b":[Color("#b86b4b"), 0.84, 0.0],
		"blanket": [Color("#b8734e"), 0.88, 0.0],
		"blanket2":[Color("#cfa26b"), 0.88, 0.0],
		"mug":     [Color("#c46d4e"), 0.52, 0.0],
		"dial":    [Color("#ebd9bc"), 0.72, 0.0],
		"plinth":  [Color("#3b444a"), 0.54, 0.25],
		"haz_ylw": [Color("#e0a628"), 0.62, 0.0],
		"haz_blk": [Color("#292b2e"), 0.72, 0.0],
		"hose":    [Color("#566168"), 0.58, 0.22],
		"amber":   [Color(0.88, 0.60, 0.22, 0.82), 0.16, 0.0],
		"herbal":  [Color(0.36, 0.68, 0.46, 0.82), 0.16, 0.0],
		"glow_w":  [Color("#ffe3ad"), 0.28, 0.0],
		"chrome":       [Color("#c9d2d8"), 0.22, 0.85],
		"beacon_amber": [Color("#ffb038"), 0.22, 0.0],
		"plasma_cyan":  [Color("#6ce8ff"), 0.18, 0.0],
		"laser_teal":   [Color("#5ef2c2"), 0.18, 0.0],
		"crimson_hand": [Color("#b5372f"), 0.42, 0.12],
	}
	var d: Array = defs.get(name, [Color("#c99c4e"), 0.45, 0.2])
	var mat := Geo.mat(d[0], float(d[1]), float(d[2]))
	if (d[0] as Color).a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	match name:
		"glow_w":
			mat.emission_enabled = true
			mat.emission = Color("#ffc870")
			mat.emission_energy_multiplier = 0.75
		"beacon_amber":
			mat.emission_enabled = true
			mat.emission = Color("#ff9820")
			mat.emission_energy_multiplier = 0.25
		"plasma_cyan":
			mat.emission_enabled = true
			mat.emission = Color("#46d4ff")
			mat.emission_energy_multiplier = 0.45
		"laser_teal":
			mat.emission_enabled = true
			mat.emission = Color("#3ee8ae")
			mat.emission_energy_multiplier = 0.40
	_mats[name] = mat
	return mat

static func _b(p: Node3D, sz: Vector3, m: String, pos: Vector3, _r := 0.01) -> MeshInstance3D:
	return Geo.plain_box(p, sz, _m(m), pos, 0.0, false)

static func _c(p: Node3D, rt: float, rb: float, h: float, m: String, pos: Vector3, seg := 10) -> MeshInstance3D:
	var mi := Geo.cyl(p, rt, rb, h, _m(m), pos, seg)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

static func _local_xf(n: Node3D, stop: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != stop:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf

static func _prefab_aabb(g: Node3D, mk: String) -> AABB:
	if _bounds_cache.has(mk): return _bounds_cache[mk]
	var first := true
	var box := AABB()
	for node in g.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null: continue
		var lb := mi.mesh.get_aabb()
		var xf := _local_xf(mi, g)
		for cx in [0.0, 1.0]:
			for cy in [0.0, 1.0]:
				for cz in [0.0, 1.0]:
					var pt := xf * (lb.position + lb.size * Vector3(cx, cy, cz))
					if first:
						box = AABB(pt, Vector3.ZERO)
						first = false
					else:
						box = box.expand(pt)
	if first:
		box = AABB(Vector3(0, 0, 0), Vector3(1, 1, 1))
	_bounds_cache[mk] = box
	return box

static func _banker_lamp(p: Node3D, at: Vector3) -> void:
	_c(p, 0.065, 0.075, 0.022, "brass", at + Vector3(0, 0.011, 0), 10)
	_c(p, 0.012, 0.014, 0.24, "brass", at + Vector3(0, 0.13, -0.02), 8)
	_b(p, Vector3(0.17, 0.065, 0.11), "shade", at + Vector3(0, 0.25, 0.01), 0.02)
	_b(p, Vector3(0.13, 0.018, 0.07), "glow_w", at + Vector3(0, 0.222, 0.01), 0.005)

static func _machine_plinth(p: Node3D, bb: AABB, hazard_front := true) -> void:
	var cx := bb.position.x + bb.size.x * 0.5
	var cz := bb.position.z + bb.size.z * 0.5
	var pw := bb.size.x + 0.18
	var pd := bb.size.z + 0.18
	_b(p, Vector3(pw, 0.042, pd), "plinth", Vector3(cx, 0.021, cz))
	_b(p, Vector3(pw + 0.04, 0.016, pd + 0.04), "charcoal", Vector3(cx, 0.008, cz))
	if hazard_front:
		var hz_w := minf(pw * 0.82, 0.96)
		var hz_z := bb.end.z + 0.16
		_b(p, Vector3(hz_w, 0.012, 0.20), "haz_blk", Vector3(cx, 0.006, hz_z))
		var n_stripes := maxi(3, int(round(hz_w / 0.16)))
		var sw := (hz_w - 0.04) / float(n_stripes)
		for si in n_stripes:
			if si % 2 == 0:
				_b(p, Vector3(sw * 0.82, 0.015, 0.16), "haz_ylw", Vector3(cx - hz_w * 0.5 + 0.02 + sw * (float(si) + 0.5), 0.008, hz_z))

static func _floor_conduit(p: Node3D, from_pt: Vector3, to_pt: Vector3) -> void:
	var mid := (from_pt + to_pt) * 0.5
	var d := to_pt - from_pt
	d.y = 0.0
	var len := d.length()
	if len < 0.08: return
	var pipe := _c(p, 0.032, 0.032, len, "hose", Vector3(mid.x, 0.032, mid.z), 8)
	pipe.rotation.z = PI * 0.5
	pipe.rotation.y = atan2(d.x, d.z) + PI * 0.5

static func _part(mi: MeshInstance3D, part_name: String) -> MeshInstance3D:
	mi.set_meta("part", part_name)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

static func _dial_gauge(p: Node3D, at: Vector3, face_z := true, with_needle := false) -> void:
	var rim := _c(p, 0.075, 0.075, 0.028, "brass", at, 12)
	var face := _c(p, 0.060, 0.060, 0.032, "dial", at, 12)
	if face_z:
		rim.rotation.x = PI * 0.5
		face.rotation.x = PI * 0.5
		if with_needle:
			_part(_b(p, Vector3(0.010, 0.048, 0.008), "crimson_hand", at + Vector3(0.0, 0.012, 0.020), 0.002), "needle")
	else:
		rim.rotation.z = PI * 0.5
		face.rotation.z = PI * 0.5
		if with_needle:
			_part(_b(p, Vector3(0.008, 0.048, 0.010), "crimson_hand", at + Vector3(0.020, 0.012, 0.0), 0.002), "needle")

static func enrich(g: Node3D, mk: String, room_type := "") -> void:
	var bb := _prefab_aabb(g, mk)
	var cx := bb.position.x + bb.size.x * 0.5
	var cz := bb.position.z + bb.size.z * 0.5
	var top_y := bb.end.y

	match mk:
		"desk", "chiefdesk":
			var desk_y := clampf(bb.position.y + 0.76, 0.72, 0.82)
			_banker_lamp(g, Vector3(bb.end.x - 0.24, desk_y, cz - 0.12))
			_b(g, Vector3(0.24, 0.022, 0.18), "folder_a", Vector3(bb.position.x + 0.30, desk_y + 0.012, cz + 0.06), 0.004)
			_b(g, Vector3(0.21, 0.018, 0.16), "folder_b", Vector3(bb.position.x + 0.32, desk_y + 0.030, cz + 0.04), 0.004)
			_c(g, 0.036, 0.032, 0.085, "mug", Vector3(cx + 0.22, desk_y + 0.043, cz + 0.12), 10)
		"recdesk":
			var counter_y := clampf(top_y - 0.02, 0.96, 1.12)
			# Brass reception call bell + warm flyer stand
			_c(g, 0.052, 0.058, 0.016, "walnut", Vector3(cx + 0.36, counter_y + 0.008, bb.end.z - 0.16), 10)
			var bell := Geo.sphere(g, 0.044, _m("brass"), Vector3(cx + 0.36, counter_y + 0.032, bb.end.z - 0.16), 0.75)
			bell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_b(g, Vector3(0.16, 0.14, 0.08), "oak", Vector3(bb.position.x + 0.26, counter_y + 0.07, bb.end.z - 0.16), 0.01)
			_b(g, Vector3(0.13, 0.16, 0.02), "folder_a", Vector3(bb.position.x + 0.26, counter_y + 0.10, bb.end.z - 0.15), 0.004)
		"readdesk":
			var ry := clampf(bb.position.y + 0.75, 0.72, 0.80)
			_banker_lamp(g, Vector3(cx - 0.22, ry, cz - 0.12))
			_b(g, Vector3(0.24, 0.045, 0.18), "folder_b", Vector3(cx + 0.16, ry + 0.024, cz + 0.04), 0.006)
		"scanner":
			_machine_plinth(g, bb, true)
			# Brass trim bezel on scanner housing + copper side manifold & analog gauge (the line of light: WorldView.scan_line)
			_b(g, Vector3(bb.size.x * 0.92, 0.045, 0.38), "walnut", Vector3(cx, 0.052, bb.position.z + 0.26), 0.01)
			_c(g, 0.055, 0.055, 0.68, "copper", Vector3(bb.end.x - 0.06, 0.56, bb.position.z + 0.34), 10)
			_dial_gauge(g, Vector3(bb.end.x - 0.05, 1.02, bb.position.z + 0.44), false, true)
			var b_sc := Geo.sphere(g, 0.045, _m("beacon_amber"), Vector3(cx, top_y + 0.03, bb.position.z + 0.30), 0.85)
			_part(b_sc, "beacon")
		"pumpmachine", "inflator":
			_machine_plinth(g, bb, true)
			_floor_conduit(g, Vector3(bb.position.x - 0.05, 0, cz), Vector3(bb.end.x + 0.14, 0, cz + 0.18))
			# Twin copper pressure cylinder + brass barometer dial, reciprocating piston, lever & beacon
			_c(g, 0.11, 0.11, 0.68, "copper", Vector3(bb.end.x - 0.10, 0.50, cz), 12)
			_c(g, 0.035, 0.035, 0.16, "brass", Vector3(bb.end.x - 0.10, 0.90, cz), 8)
			_part(_c(g, 0.048, 0.048, 0.24, "chrome", Vector3(bb.end.x - 0.10, 1.06, cz), 10), "piston")
			_part(_b(g, Vector3(0.034, 0.22, 0.034), "brass", Vector3(bb.position.x + 0.14, 1.04, bb.end.z - 0.06), 0.008), "lever")
			_dial_gauge(g, Vector3(cx, clampf(top_y - 0.26, 0.75, 1.28), bb.end.z + 0.01), true, true)
			var b_pm := Geo.sphere(g, 0.048, _m("beacon_amber"), Vector3(cx, top_y + 0.04, cz), 0.85)
			_part(b_pm, "beacon")
		"xray":
			_machine_plinth(g, bb, true)
			# Brass overhead trim, warm radiograph viewer box, moving emitter arm & amber beacon
			_b(g, Vector3(0.38, 0.28, 0.045), "walnut", Vector3(bb.position.x + 0.24, 1.34, bb.position.z + 0.10), 0.01)
			_b(g, Vector3(0.32, 0.22, 0.02), "glow_w", Vector3(bb.position.x + 0.24, 1.34, bb.position.z + 0.122), 0.004)
			_dial_gauge(g, Vector3(bb.end.x - 0.12, 1.08, cz + 0.08), true, true)
			_part(_b(g, Vector3(0.24, 0.095, 0.22), "chrome", Vector3(cx, clampf(top_y - 0.42, 0.95, 1.40), cz + 0.06), 0.012), "xray_arm")
			var b_xr := Geo.sphere(g, 0.044, _m("beacon_amber"), Vector3(bb.end.x - 0.10, top_y + 0.03, bb.position.z + 0.16), 0.85)
			_part(b_xr, "beacon")
		"dnaseq":
			_machine_plinth(g, bb, false)
			# Brass-rimmed elixir vials & copper cooling coils + spinning centrifuge rotor
			_b(g, Vector3(0.36, 0.035, 0.14), "walnut", Vector3(cx, 0.94, bb.end.z - 0.08), 0.008)
			for vi in 4:
				_c(g, 0.024, 0.024, 0.13, "amber" if vi % 2 == 0 else "herbal", Vector3(cx - 0.11 + vi * 0.074, 1.01, bb.end.z - 0.08), 8)
			_part(_b(g, Vector3(0.18, 0.028, 0.042), "chrome", Vector3(cx, top_y + 0.04, cz), 0.006), "centrifuge")
			_part(_b(g, Vector3(0.042, 0.028, 0.18), "chrome", Vector3(cx, top_y + 0.04, cz), 0.006), "centrifuge")
		"elchair":
			_machine_plinth(g, bb, true)
			# Copper induction halo, glowing Tesla orbs & mahogany/brass voltmeter console
			if _elchair_torus == null:
				_elchair_torus = TorusMesh.new()
				_elchair_torus.inner_radius = 0.16; _elchair_torus.outer_radius = 0.21; _elchair_torus.rings = 14; _elchair_torus.ring_segments = 6
			var halo_y := clampf(top_y - 0.05, 1.25, 1.62)
			var tmi := Geo.mi(g, _elchair_torus, _m("copper"), Vector3(cx, halo_y, cz - 0.06), 0.0, false)
			_part(tmi, "halo_bob")
			for sx in [-1.0, 1.0]:
				var orb := Geo.sphere(g, 0.048, _m("plasma_cyan"), Vector3(cx + sx * 0.23, halo_y + 0.04, cz - 0.06), 0.85)
				_part(orb, "tesla_orb")
			_b(g, Vector3(0.24, 0.38, 0.24), "walnut", Vector3(bb.end.x + 0.10, 0.58, cz), 0.01)
			_floor_conduit(g, Vector3(cx, 0, cz), Vector3(bb.end.x + 0.10, 0, cz))
			_dial_gauge(g, Vector3(bb.end.x + 0.10, 0.68, cz + 0.13), true, true)
		"rebootpod":
			_machine_plinth(g, bb, true)
			# Brass collar rings, warm wood step platform & vertical sweeping plasma ring
			_b(g, Vector3(0.66, 0.055, 0.26), "oak", Vector3(cx, 0.048, bb.end.z + 0.10), 0.01)
			_c(g, 0.44, 0.45, 0.055, "brass", Vector3(cx, 0.14, cz), 18)
			_dial_gauge(g, Vector3(bb.end.x - 0.02, 1.18, cz + 0.12), false, true)
			_part(_c(g, 0.43, 0.43, 0.032, "plasma_cyan", Vector3(cx, 0.42, cz), 18), "pod_ring")
		"tubes", "labbench":
			var ly := clampf(bb.position.y + 0.92, 0.86, 0.98)
			_b(g, Vector3(0.32, 0.05, 0.11), "oak", Vector3(cx - 0.24, ly + 0.025, cz + 0.06), 0.006)
			for fi in 2:
				_c(g, 0.018, 0.052, 0.14, "amber" if fi == 0 else "herbal", Vector3(cx + 0.12 + fi * 0.15, ly + 0.07, cz + 0.05), 10)
			# Brass microscope silhouette + spinning mini-centrifuge rotor
			_b(g, Vector3(0.11, 0.025, 0.13), "charcoal", Vector3(bb.end.x - 0.22, ly + 0.013, cz), 0.005)
			_c(g, 0.018, 0.022, 0.21, "brass", Vector3(bb.end.x - 0.22, ly + 0.12, cz - 0.02), 8)
			_c(g, 0.092, 0.098, 0.035, "plinth", Vector3(cx - 0.06, ly + 0.018, cz - 0.05), 10)
			_part(_b(g, Vector3(0.14, 0.024, 0.032), "chrome", Vector3(cx - 0.06, ly + 0.048, cz - 0.05), 0.004), "centrifuge")
			_part(_b(g, Vector3(0.032, 0.024, 0.14), "chrome", Vector3(cx - 0.06, ly + 0.048, cz - 0.05), 0.004), "centrifuge")
		"bed":
			# Folded warm terracotta-ochre blanket at foot of bed + wooden patient chart on footboard
			var mat_y := clampf(bb.position.y + 0.62, 0.54, 0.68)
			_b(g, Vector3(bb.size.x * 0.84, 0.042, 0.34), "blanket", Vector3(cx, mat_y + 0.02, bb.end.z - 0.26), 0.012)
			_b(g, Vector3(bb.size.x * 0.82, 0.022, 0.09), "blanket2", Vector3(cx, mat_y + 0.042, bb.end.z - 0.40), 0.006)
			_b(g, Vector3(0.20, 0.25, 0.022), "oak", Vector3(cx, mat_y + 0.06, bb.end.z + 0.015), 0.004)
			_b(g, Vector3(0.16, 0.20, 0.010), "dial", Vector3(cx, mat_y + 0.06, bb.end.z + 0.026), 0.002)
			if room_type in ["surgery", "neurosurgery", "transplant"]:
				# the lamp on a post behind the head: beside the table is where they stand and where the stretcher comes
				_c(g, 0.028, 0.034, 1.72, "chrome", Vector3(cx, 0.86, bb.position.z + 0.03), 8)
				_b(g, Vector3(0.042, 0.036, cz - 0.10 - bb.position.z), "chrome", Vector3(cx, 1.72, (bb.position.z + cz - 0.10) * 0.5), 0.006)
				_part(_c(g, 0.20, 0.24, 0.055, "glow_w", Vector3(cx, 1.66, cz - 0.14), 14), "surg_lamp")
		"shelf":
			if room_type == "colors":
				_c(g, 0.18, 0.20, 0.05, "brass", Vector3(cx, top_y + 0.025, cz), 12)
				_part(_b(g, Vector3(0.21, 0.21, 0.21), "plasma_cyan", Vector3(cx, top_y + 0.18, cz), 0.02), "prism_spin")
		"soda":
			_machine_plinth(g, bb, false)
			# Warm brass crown trim + illuminated marquee header on soda vending machine
			_b(g, Vector3(bb.size.x * 0.98, 0.06, bb.size.z * 0.96), "brass", Vector3(cx, top_y + 0.02, cz), 0.012)
			_b(g, Vector3(bb.size.x * 0.80, 0.16, 0.03), "glow_w", Vector3(cx, top_y - 0.16, bb.end.z + 0.012), 0.004)
		"morguefridge", "organfridge":
			_dial_gauge(g, Vector3(bb.end.x - 0.14, clampf(top_y - 0.22, 0.95, 1.65), bb.end.z + 0.01), true)
