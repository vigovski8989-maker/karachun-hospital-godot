# Port of r3d.js buildStatic0 (45.x INTERIOR46): floors (FL46 finishes), walls (tall back / cut front, wainscot, windows),
# door leaves, reception portal/windows, furniture prefabs (furn46/*.scn exported from furn_i46.js) + decor46Room,
# plot fence; then merges static meshes by material and 12x12 m chunk (few draw calls, frustum culling still works).
class_name WorldBuild
extends RefCounted

const InteriorArt = preload("res://scripts/view/interior_art.gd")
const MachineDetail = preload("res://scripts/view/machine_detail.gd")
const WALL_SHADER := preload("res://shaders/wall_diorama.gdshader")
const HB := 1.92
const HF := 0.96
const TH := 0.24
const CHUNK := 12.0
const NFP := {"scanner": [1, 2], "bed": [1, 2]}
const NF2 := ["recdesk", "desk", "tubes", "sofa", "labbench", "morguefridge", "autopsy", "bookcase", "chiefdesk", "bench"]
const FL46 := {"gp": ["vinyl", 0xe3efdf], "paygp": ["wood", 0xfff6ee], "diag": ["vinyl", 0xe8e2f1], "lab": ["tile", 0xeef3f5], "pharmacy": ["tile", 0xf6eeee], "ward": ["vinyl", 0xdef0ec], "psych": ["wood", 0xf6e8da], "pump": ["vinyl", 0xdde9f2], "toilet": ["tile", 0xe8f0f5], "staffroom": ["wood", 0xffffff], "cardio": ["vinyl", 0xf3e2e8], "surgery": ["tile", 0xe3f3ee], "icu": ["vinyl", 0xe3eff5], "xray": ["vinyl", 0xe3e8ee], "genetics": ["vinyl", 0xeee3f3], "electro": ["vinyl", 0xf4efdc], "reboot": ["vinyl", 0xe0edf6], "inflate": ["vinyl", 0xf6e7e1], "derma": ["vinyl", 0xece3f4], "research": ["tile", 0xe9f4ec], "morgue": ["tile", 0xe1ebf0], "transplant": ["tile", 0xe0f3ee], "library": ["wood", 0xe8d2b8], "chief": ["wood", 0xe2c8aa]}
const DL46 := {
	"gp": [["sinkPoster", "posterHeart", "filing", "posterEye", "clockSan", "tallcab"], ["lowPlant", "radiator"]],
	"paygp": [["bookshelf", "posterArt", "filing", "trophy", "clockSan"], ["lowWood", "radiator"]],
	"diag": [["console", "posterBrain", "tallcab", "sinkPoster"], ["radiator", "lowBoxes"]],
	"lab": [["shelfwall", "sinkPoster", "posterDNA", "tallcab"], ["lowBoxes"]],
	"pharmacy": [["shelfwall", "posterPills", "tallcab", "counter"], ["lowBoxes", "radiator"]],
	"ward": [["vitals", "linen", "posterLogo", "tv", "vitals"], ["radiator", "lowPlant"]],
	"psych": [["bookshelf", "posterBrain", "plant", "posterArt"], ["lowWood", "lowBooks"]],
	"pump": [["posterLungs", "oxygen", "tallcab", "trolley"], ["radiator"]],
	"inflate": [["posterLungs", "tallcab", "oxygen", "trolley"], ["radiator"]],
	"toilet": [["mirror", "posterWash", "mirror"], ["radiator"]],
	"staffroom": [["kitchen", "fridge", "cooler", "whiteboard", "tv"], ["lowWood", "radiator"]],
	"cardio": [["vitals", "posterHeart", "defib", "trolley"], ["radiator", "lowBoxes"]],
	"surgery": [["sinkPoster", "oxygen", "vitals", "trolley", "tallcab"], ["lowBoxes"]],
	"icu": [["vitals", "oxygen", "vitals", "trolley", "defib"], ["radiator"]],
	"xray": [["lightbox", "posterSkel", "apron", "console"], ["radiator"]],
	"genetics": [["shelfwall", "posterDNA", "whiteboard", "counter"], ["lowBoxes"]],
	"electro": [["posterWarn", "tallcab", "console"], ["radiator"]],
	"reboot": [["console", "posterWarn", "tallcab"], ["radiator"]],
	"derma": [["sinkPoster", "posterSkin", "trolley", "tallcab"], ["radiator"]],
	"research": [["whiteboard", "shelfwall", "bookshelf", "posterDNA"], ["lowBoxes"]],
	"morgue": [["steelcab", "sinkPoster", "steelcab", "posterSkel"], ["lowBoxes"]],
	"transplant": [["sinkPoster", "vitals", "oxygen", "trolley", "tallcab"], ["lowBoxes"]],
	"library": [["bookshelf", "bookshelf", "clockSan", "bookshelf", "posterArt"], ["lowBooks"]],
	"chief": [["bookshelf", "posterArt", "trophy", "filing"], ["lowWood", "lowBooks"]],
	"classroom": [["whiteboard", "bookshelf", "clockSan", "posterBrain", "bookshelf"], ["lowBooks", "lowWood"]],
	"accounting": [["filing", "bookshelf", "clockSan", "trophy", "whiteboard"], ["lowWood", "lowBoxes"]],
	"intake": [["vitals", "sinkPoster", "oxygen", "trolley", "defib"], ["radiator", "lowPlant"]],
	"trauma": [["sinkPoster", "posterSkel", "oxygen", "trolley", "tallcab"], ["radiator", "lowBoxes"]],
	"epidemiology": [["shelfwall", "sinkPoster", "posterWash", "tallcab", "counter"], ["lowBoxes"]],
	"acoustics": [["bookshelf", "posterArt", "plant", "clockSan"], ["lowWood", "lowPlant"]],
	"neurosurgery": [["vitals", "posterBrain", "oxygen", "trolley", "tallcab"], ["lowBoxes"]],
	"sync": [["vitals", "console", "clockSan", "posterLogo"], ["radiator", "lowPlant"]],
	"crematorium": [["steelcab", "clockSan", "tallcab"], ["lowBoxes"]],
	"colors": [["shelfwall", "posterArt", "counter", "tallcab"], ["lowPlant", "radiator"]],
}

static var prefabs := {}
static var mats := {}

var sim
var cam_quarter: int = 0
var root: Node3D          # static merged meshes go here
var live: Node3D          # temp: all instanced geometry before merge
var dyn: Node3D           # kept dynamic nodes (door leaves, named parts)
var doors := {}           # room id -> leaf Node3D
var parts := {}           # room id (or "corr") -> {name: [MeshInstance3D]}
var items_nodes := {}     # room id -> [{t, piv}]
var interior_lights: Array[SpotLight3D] = []
var wall_v := PackedVector3Array()
var wall_n := PackedVector3Array()
var wall_c := PackedColorArray()
var wall_uv := PackedVector2Array()
var rwall_v := PackedVector3Array()
var rwall_n := PackedVector3Array()
var rwall_c := PackedColorArray()
var rwall_uv := PackedVector2Array()
var rec_wall := false
var contact_v := PackedVector3Array()
var contact_uv := PackedVector2Array()
var contact_c := PackedColorArray()
var _floor_rooms: Dictionary = {}
var _layers: Dictionary = {}

static func prefab(k: String) -> Node3D:
	if not prefabs.has(k):
		var p = "res://furn46/%s.scn" % k
		prefabs[k] = load(p) if ResourceLoader.exists(p) else null
	var ps: PackedScene = prefabs[k]
	if ps == null:
		if k != "cabinet": return prefab("cabinet")
		return Node3D.new()
	return ps.instantiate()

static func hexc(h: int) -> Color:
	return Color8((h >> 16) & 255, (h >> 8) & 255, h & 255)

static func mixw(c: Color, k: float) -> Color: return c.lerp(Color.WHITE, k)

static func room_accent(hex_color: String) -> Color:
	return Color(hex_color).lerp(Color("#24454e"), 0.26)

static func room_wall_height(room_type: String) -> float:
	if room_type == "reception": return 2.12
	if room_type == "staffroom": return 2.00
	if InteriorArt.clinical(room_type): return 2.04
	return HB

func zone_color(room_type: String, paint_key := "") -> Color:
	if paint_key != "" and Wave3Systems.PAINT_THEMES.has(paint_key):
		return Color(str(Wave3Systems.PAINT_THEMES[paint_key].accent))
	if InteriorArt.clinical(room_type): return InteriorArt.clinical_color(room_type, "accent")
	if room_type == "reception": return InteriorArt.circulation_color()
	return room_accent(sim.drm(room_type).get("color", "#70a8a0"))

static func vc_mat(key: String, rough: float, metal: float, tex: String = "") -> StandardMaterial3D:
	if mats.has(key): return mats[key]
	var m = StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = rough
	m.metallic = metal
	if tex != "":
		m.albedo_texture = load(tex)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mats[key] = m
	return m

static func dir_yaw(d) -> float:
	match int(d):
		0: return PI / 2
		1: return 0.0
		2: return -PI / 2
		3: return PI
	return 0.0

func build(s, parent_static: Node3D, parent_dyn: Node3D) -> void:
	sim = s
	root = parent_static
	dyn = parent_dyn
	var S: Dictionary = sim.S
	var biome_d: Dictionary = ClinicBiomes.for_sim(sim)
	var b_id: String = str(biome_d.get("id", "meadow"))
	var w_id: String = ClinicBiomes.active_weather(sim)
	var site_key := str(S.lv, ":", S.w, ":", S.h, ":", S.ent.x, ":", S.ent.y, ":", b_id, ":", w_id)
	var grid_key := site_key
	for lot in S.get("lots", []): grid_key += ":%d" % int(lot.own)
	_floor_rooms = {}
	var active := {"site": true, "shell": true, "floor": true, "route": true}
	var floor_key := grid_key
	var item_key := ""
	var item_tiles := {}
	parts.clear()
	parts["corr"] = {}
	items_nodes.clear()
	doors.clear()
	interior_lights.clear()
	for r in S.rooms:
		if not r.get("par"):
			floor_key += str(":", r.type, ":", r.x, ",", r.y, ":", r.w, ",", r.h, ":", r.side, ":", r.get("paint", ""))
			for y in range(r.y, r.y + r.h):
				for x in range(r.x, r.x + r.w):
					if not _floor_rooms.has(y * S.w + x): _floor_rooms[y * S.w + x] = r
		var key := "room:%d" % int(r.id)
		active[key] = true
		var fingerprint := hash([cam_quarter, r.type, r.x, r.y, r.w, r.h, r.side, r.get("par"), r.get("paint"), r.get("tier"), r.it, r.sp])
		var b := _layer(key, fingerprint)
		if b:
			b._walls_and_rooms([r])
			b._finish_layer()
		b = _layers[key].builder
		parts[r.id] = b.parts[r.id]
		items_nodes[r.id] = b.items_nodes[r.id]
		doors.merge(b.doors)
		interior_lights.append_array(b.interior_lights)
	for t in S.items:
		var key := str("item:", t.type, ":", t.x, ",", t.y, ":", t.get("dir"), ":", t.get("fp"))
		active[key] = true
		item_key += key
		var footprint = t.get("fp") if t.get("fp") else sim.fpOf(t.type)
		for cell in sim.tilesOf(t.x, t.y, footprint):
			item_tiles[int(cell[1]) * S.w + int(cell[0])] = true
		var b := _layer(key, key)
		if b:
			b.place_furn(t, null, "corr")
			b._finish_layer()
		b = _layers[key].builder
		for part in b.parts.corr:
			if not parts.corr.has(part): parts.corr[part] = []
			parts.corr[part].append_array(b.parts.corr[part])
	var site := _layer("site", site_key)
	if site:
		var horizon := PlaneMesh.new()
		horizon.size = Vector2(S.w + 500, S.h + 500)
		var g_col: Color = ClinicBiomes.ground_color(sim)
		var use_tint_ground: bool = (b_id in ["arctic_snow", "capital", "autumn_hills", "volcanic_ridge"]) or w_id == "snow"
		var h_mat: Material = Geo.mat(g_col, 0.94) if use_tint_ground else grass_mat()
		Geo.mi(site.root, horizon, h_mat, Vector3(S.w / 2., -.15, S.h / 2.), 0., false)
		site._site_edge()
		site._finish_layer()
	var intake = sim.first_room("intake")
	var shell_key := grid_key + ":" + str(intake.door.x if intake else -1)
	for y in S.h:
		for x in S.w:
			if sim.isHole(x, y): continue
			if y != 0 and x != 0 and not sim.isHole(x, y - 1) and not sim.isHole(x - 1, y): continue
			var cell: int = y * S.w + x
			shell_key += "r" if _floor_rooms.has(cell) else ("i" if item_tiles.has(cell) else ".")
	var shell := _layer("shell", shell_key)
	if shell:
		shell._floor_rooms = _floor_rooms
		shell._fence()
		shell._finish_layer()
	var floor_layer := _layer("floor", floor_key)
	if floor_layer:
		floor_layer._floor_rooms = _floor_rooms
		floor_layer._floors()
		floor_layer._finish_layer()
	var route := _layer("route", floor_key + item_key)
	if route:
		route._floor_rooms = _floor_rooms
		route._wayfinding()
		route._finish_layer()
	for key in _layers.keys():
		if not active.has(key): _discard_layer(key)

func clear_layout() -> void:
	for key in _layers.keys(): _discard_layer(key)

func room_layers(id: int) -> Array[Node3D]:
	var layer: Dictionary = _layers.get("room:%d" % id, {})
	if layer.is_empty(): return []
	return [layer.builder.root, layer.builder.dyn]

func _discard_layer(key: String) -> void:
	var previous: WorldBuild = _layers[key].builder
	previous.root.hide()
	previous.dyn.hide()
	previous.root.queue_free()
	previous.dyn.queue_free()
	_layers.erase(key)

func _layer(key: String, fingerprint: Variant) -> WorldBuild:
	if _layers.has(key):
		if _layers[key].fingerprint == fingerprint: return null
		_discard_layer(key)
	var b := WorldBuild.new()
	b.sim = sim
	b.cam_quarter = cam_quarter
	b.root = Node3D.new()
	b.dyn = Node3D.new()
	root.add_child(b.root)
	dyn.add_child(b.dyn)
	b.live = Node3D.new()
	b.root.add_child(b.live)
	_layers[key] = {"fingerprint": fingerprint, "builder": b}
	return b

func _finish_layer() -> void:
	_flush_walls()
	var up := PackedVector3Array()
	up.resize(contact_v.size())
	up.fill(Vector3.UP)
	_add_mesh(root, contact_v, up, contact_c, contact_uv, InteriorArt.contact_finish(), false)
	if live.get_child_count() > 0: _merge()
	_build_shadow_proxies()
	live.queue_free()
	# fresh arrays, not clear(): packed arrays are shared by reference and a proxy job may still be reading these
	wall_v = PackedVector3Array(); wall_n = PackedVector3Array(); wall_c.clear(); wall_uv.clear()
	rwall_v = PackedVector3Array(); rwall_n = PackedVector3Array(); rwall_c.clear(); rwall_uv.clear()
	contact_v.clear(); contact_c.clear(); contact_uv.clear()
	_floor_rooms = {}

# ---------- floors ----------
static func grass_mat() -> ShaderMaterial:
	if not mats.has("fl_grass"):
		var m := ShaderMaterial.new()
		m.shader = preload("res://shaders/grass.gdshader")
		mats.fl_grass = m
	return mats.fl_grass

func _floors() -> void:
	var S = sim.S
	var W: int = S.w
	var H: int = S.h
	var groups = {}   # kind -> [V, C, UV]
	for v in range(-8, H + 8):
		for u in range(-8, W + 8):
			var in_map = u >= 0 and v >= 0 and u < W and v < H and not sim.isHole(u, v)
			var kind: String
			var col: Color
			if not in_map:
				continue
			else:
				var r = _floor_rooms.get(v * W + u)
				if r and InteriorArt.styled(r.type):
					kind = str(r.type); col = Color.WHITE
				elif r:
					var f = FL46.get(r.type)
					if f: kind = f[0]; col = hexc(f[1]).lerp(Color("#b0bfb9"), .35)
					else: kind = "vinyl"; col = Color(sim.drm(r.type).get("color", "#cccccc")).lerp(Color("#b0bfb9"), .4)
				else:
					kind = "terr" if v == H - 1 else "corridor"
					col = hexc(0xc3cdc6) if kind == "terr" else Color.WHITE
			if not groups.has(kind): groups[kind] = [PackedVector3Array(), PackedColorArray(), PackedVector2Array()]
			var g = groups[kind]
			# Godot front face = clockwise seen from above (+Y): (u,v),(u+1,v),(u+1,v+1)
			for q in [[u, v, 0, 0], [u + 1, v, 1, 0], [u + 1, v + 1, 1, 1], [u, v, 0, 0], [u + 1, v + 1, 1, 1], [u, v + 1, 0, 1]]:
				g[0].append(Vector3(q[0], 0, q[1])); g[1].append(col); g[2].append(Vector2(q[2], q[3]))
	for kind in groups:
		var g = groups[kind]
		var m := InteriorArt.floor_finish(kind)
		if m == null:
			match kind:
				"terr": m = vc_mat("fl_terr", 0.8, 0.0, "res://assets/tex/i46_terrazzo.png")
				"wood": m = vc_mat("fl_wood", 0.62, 0.0, "res://assets/tex/i46_wood.png")
				"tile": m = vc_mat("fl_tile", 0.42, 0.0, "res://assets/tex/i46_tile4.png")
				_: m = vc_mat("fl_vinyl", 0.5, 0.0, "res://assets/tex/i46_vinyl.png")
		var N = PackedVector3Array(); N.resize(g[0].size()); N.fill(Vector3.UP)
		_add_mesh(root, g[0], N, g[1], g[2], m, false)

func _wayfinding() -> void:
	# Flat, batched markings: the room's accent colour is visible before you read its sign.
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	for r in sim.S.rooms:
		if r.get("par"): continue
		var door_tile := Vector2(float(r.door.x) + 0.5, float(r.door.y) + 0.5)
		var d: Array = sim.DIRS[int(r.side)]
		var out := Vector2(d[0], d[1])
		var accent := zone_color(r.type, str(r.get("paint", ""))).lerp(Color("#ccb694"), 0.34)
		for i in 2:
			var center := door_tile + out * (0.51 + i * 0.18)
			var stripe_width := 0.12 if i == 0 else 0.045
			var length := 0.74 - i * 0.16
			var size := Vector2(stripe_width, length) if d[0] != 0 else Vector2(length, stripe_width)
			_mark_rect(vertices, colors, center, size, accent)
	var route := _circulation_route()
	var route_color := InteriorArt.circulation_color().lerp(Color("#cfb896"), .46)
	for i in range(1, route.size()):
		var start := Vector2(route[i - 1]) + Vector2(0.5, 0.5)
		var d := Vector2(route[i] - route[i - 1])
		var size := Vector2(0.60, 0.082) if d.x != 0.0 else Vector2(0.082, 0.60)
		_mark_rect(vertices, colors, start + d * .50, size, route_color)
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(Vector3.UP)
	_add_mesh(root, vertices, normals, colors, null, vc_mat("wayfinding", 0.72, 0.0), false)

func _mark_rect(vertices: PackedVector3Array, colors: PackedColorArray, center: Vector2, extent: Vector2, color: Color) -> void:
	var p := center - extent * 0.5
	var q := center + extent * 0.5
	for pt in [p, Vector2(q.x, p.y), q, p, q, Vector2(p.x, q.y)]:
		vertices.append(Vector3(pt.x, 0.004, pt.y))
		colors.append(color)

func _circulation_route() -> Array[Vector2i]:
	# Visual-only route to the nearest reachable reception. Never route through rooms
	# or newly placed corridor furniture, even when the sim can route inside a room.
	var s: Dictionary = sim.S
	var w: int = s.w
	var h: int = s.h
	var blocked := _floor_rooms.duplicate()
	for t in s.items:
		var fp = t.get("fp") if t.get("fp") else sim.fpOf(t.type)
		for tile in sim.tilesOf(t.x, t.y, fp):
			blocked[int(tile[1]) * w + int(tile[0])] = true
	var targets := {}
	for r in s.rooms:
		if r.type != "reception" or r.get("par"): continue
		var door: Dictionary = sim.doorOut(r)
		if door.x >= 0 and door.y >= 0 and door.x < w and door.y < h:
			targets[int(door.y) * w + int(door.x)] = true
	var start: int = int(s.ent.y) * w + int(s.ent.x)
	if targets.is_empty() or start < 0 or start >= w * h or blocked.has(start): return []
	var prev := PackedInt32Array()
	prev.resize(w * h)
	prev.fill(-1)
	prev[start] = start
	var q := PackedInt32Array([start])
	var head := 0
	while head < q.size():
		var cur := q[head]
		head += 1
		if targets.has(cur):
			var route: Array[Vector2i] = []
			while cur != start:
				route.append(Vector2i(cur % w, cur / w))
				cur = prev[cur]
			route.append(Vector2i(start % w, start / w))
			route.reverse()
			return route
		var x := cur % w
		var y := cur / w
		for d in sim.DIRS:
			var nx: int = x + d[0]
			var ny: int = y + d[1]
			if nx < 0 or ny < 0 or nx >= w or ny >= h: continue
			var idx := ny * w + nx
			if prev[idx] >= 0 or blocked.has(idx) or sim.isHole(nx, ny): continue
			prev[idx] = cur
			q.append(idx)
	return []

func _add_mesh(parent: Node3D, V, N, C, UV, m: Material, shadow := true, UV2 = null) -> MeshInstance3D:
	if V.size() == 0: return null
	var a = []; a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = V; a[Mesh.ARRAY_NORMAL] = N
	if C != null and C.size(): a[Mesh.ARRAY_COLOR] = C
	if UV != null and UV.size(): a[Mesh.ARRAY_TEX_UV] = UV
	if UV2 != null and UV2.size() == V.size(): a[Mesh.ARRAY_TEX_UV2] = UV2
	var am = ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var mi = MeshInstance3D.new(); mi.mesh = am; mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

# ---------- walls ----------
# JS box(w,h,d,x,y,z,col): axis-aligned box from (x,y,z) to (x+w,y+h,z+d)
func box(w: float, h: float, d: float, x: float, y: float, z: float, col: Color) -> void:
	var V = rwall_v if rec_wall else wall_v
	var N = rwall_n if rec_wall else wall_n
	var C = rwall_c if rec_wall else wall_c
	var U = rwall_uv if rec_wall else wall_uv
	var x1 = x + w
	var y1 = y + h
	var z1 = z + d
	# 6 faces, each clockwise when viewed from outside (Godot front face)
	var faces = [
		[Vector3(1, 0, 0), [Vector3(x1, y, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z), Vector3(x1, y, z)]],
		[Vector3(-1, 0, 0), [Vector3(x, y, z), Vector3(x, y1, z), Vector3(x, y1, z1), Vector3(x, y, z1)]],
		[Vector3(0, 1, 0), [Vector3(x, y1, z), Vector3(x1, y1, z), Vector3(x1, y1, z1), Vector3(x, y1, z1)]],
		[Vector3(0, -1, 0), [Vector3(x, y, z1), Vector3(x1, y, z1), Vector3(x1, y, z), Vector3(x, y, z)]],
		[Vector3(0, 0, 1), [Vector3(x, y, z1), Vector3(x, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y, z1)]],
		[Vector3(0, 0, -1), [Vector3(x1, y, z), Vector3(x1, y1, z), Vector3(x, y1, z), Vector3(x, y, z)]],
	]
	for f in faces:
		var n: Vector3 = f[0]
		var q: Array = f[1]
		for i in [0, 1, 2, 0, 2, 3]:
			var p: Vector3 = q[i]
			V.append(p); N.append(n); C.append(col)
			# world-space planar uv (plaster texture repeats every 0.5 m)
			U.append(Vector2(p.x + p.z, p.y) * 2.0 if absf(n.y) < .5 else Vector2(p.x, p.z) * 2.0)

static func _wall_diorama_mat(key: String, use_tex: bool) -> ShaderMaterial:
	if mats.has(key): return mats[key]
	var sm := ShaderMaterial.new()
	sm.shader = WALL_SHADER
	sm.set_shader_parameter("use_tex", 1.0 if use_tex else 0.0)
	sm.set_shader_parameter("rough", 0.84 if use_tex else 0.80)
	if use_tex:
		sm.set_shader_parameter("plaster_tex", load("res://assets/tex/wall_plaster.png"))
	mats[key] = sm
	return sm

func _flush_walls() -> void:
	# walls cast through the layer's shadow proxy (wall_diorama is opaque, back-culled, no vertex displacement)
	for w in [_add_mesh(root, wall_v, wall_n, wall_c, wall_uv, _wall_diorama_mat("wall_dio", true)),
			_add_mesh(root, rwall_v, rwall_n, rwall_c, rwall_uv, _wall_diorama_mat("rwall_dio", false))]:
		if w != null: w.set_meta("interim_cast", true)
	_shadow_add("walls", wall_v, wall_n, false)
	_shadow_add("walls", rwall_v, rwall_n, false)

func _contact(center: Vector2, extent: Vector2, strength: float, strip := false) -> void:
	var p := center - extent * 0.5
	var q := center + extent * 0.5
	var points := [p, Vector2(q.x, p.y), q, Vector2(p.x, q.y)]
	var uvs := [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]
	for i in [0, 1, 2, 0, 2, 3]:
		var v: Vector2 = points[i]
		contact_v.append(Vector3(v.x, 0.002, v.y))
		contact_uv.append(uvs[i])
		contact_c.append(Color(clampf(extent.x / 4.0, 0.0, 1.0), clampf(extent.y / 4.0, 0.0, 1.0), 0.0 if strip else 1.0, strength))   # rg: size, b: 0 = one tile of a wall strip (see hospital_contact)

func _walls_and_rooms(rooms: Array) -> void:
	for r in rooms:
		parts[r.id] = {}
		items_nodes[r.id] = []
		var dressed := InteriorArt.styled(r.type)
		var clinic := InteriorArt.clinical(r.type)
		if not r.get("par"):
			rec_wall = r.type == "reception"
			var rcol = Color(sim.drm(r.type).get("color", "#d8c8b0"))
			var p_key := str(r.get("paint", ""))
			var wc = hexc(0xdfd0ba) if dressed else rcol.lerp(Color("#dccab2"), .58)
			var RH := room_wall_height(r.type)
			var RC = hexc(0x8f6d4d) if dressed else hexc(0x94795d).lerp(rcol, .20)
			if clinic:
				wc = InteriorArt.clinical_color(r.type, "wall")
				RC = wc.lerp(Color("#7a5c3f"), .48)
			if p_key != "" and Wave3Systems.PAINT_THEMES.has(p_key):
				wc = Color(str(Wave3Systems.PAINT_THEMES[p_key].wall))
				RC = wc.lerp(Color(str(Wave3Systems.PAINT_THEMES[p_key].accent)), 0.40)
			var wain = rcol.lerp(hexc(0xc4ab8c), .45)
			var rail = hexc(0xb5895e)
			var skirt = hexc(0x4f3b2b)
			wc = wc.darkened(0.08)
			var cap_ivory := Color("#f8efe0")
			var cap_cream_rail := Color("#f4e9d6")
			var bumper_c := Color("#d97232").lerp(zone_color(r.type, p_key), 0.22)
			skirt.a = 1.0
			var light_x: float = -1.0
			var room_mid_x: float = r.x + r.w * .5
			for y in range(r.y, r.y + r.h):
				for x in range(r.x, r.x + r.w):
					var is_door = x == r.door.x and y == r.door.y
					if not sim.isWall(r, x, y) and not is_door: continue
					var sT = y == r.y
					var sL = x == r.x
					var sB = y == r.y + r.h - 1
					var sR = x == r.x + r.w - 1
					if is_door:
						_door(r, x, y, RH, wc)
						continue
					if cam_quarter != 0:
						# Dynamic 90-degree cutaway walls when camera is rotated from default quadrant 0:
						# tall walls on the two sides away from camera, diorama box HF walls on the two sides facing camera.
						var tall_t: bool = cam_quarter in [0, 3]
						var tall_b: bool = cam_quarter in [1, 2]
						var tall_l: bool = cam_quarter in [0, 1]
						var tall_r: bool = cam_quarter in [2, 3]
						if sT:
							var ht := RH if tall_t else HF
							box(1, ht, TH, x, 0, y, wc)
							box(1, .024, TH + .02, x, ht, y - .01, RC)
							box(1, .046, TH + .044, x, ht + .024, y - .022, cap_ivory)
						if sB:
							var hb2 := RH if tall_b else HF
							box(1, hb2, TH, x, 0, y + 1 - TH, wc)
							box(1, .024, TH + .02, x, hb2, y + 1 - TH - .01, RC)
							box(1, .046, TH + .044, x, hb2 + .024, y + 1 - TH - .022, cap_ivory)
						if sL:
							var hl := RH if tall_l else HF
							box(TH, hl, 1, x, 0, y, wc)
							box(TH + .02, .024, 1, x - .01, hl, y, RC)
							box(TH + .044, .046, 1, x - .022, hl + .024, y, cap_ivory)
						if sR:
							var hr := RH if tall_r else HF
							box(TH, hr, 1, x + 1 - TH, 0, y, wc)
							box(TH + .02, .024, 1, x + 1 - TH - .01, hr, y, RC)
							box(TH + .044, .046, 1, x + 1 - TH - .022, hr + .024, y, cap_ivory)
						continue
					if sT or sL:
						if sT and sL:
							box(TH, RH, 1, x, 0, y, wc)
							box(TH + .02, .024, 1, x - .01, RH, y, RC)
							box(TH + .044, .048, 1, x - .022, RH + .024, y, cap_ivory)
							if dressed: InteriorArt.wall_panel(live, r.type, false, Vector3(x, 0, y), TH, .83 if clinic else RH - 0.025)
						var top = sT
						var wk = 2 if rec_wall else 3
						var has_win = (not sB and (x + y) % wk == 0) if not sT else (not sL and not sR and (x + y) % wk == 0)
						if has_win:
							var wy = .55 if dressed else .58
							var wh = RH - wy - .22
							if top:
								box(.09, RH, TH, x, 0, y, wc); box(.09, RH, TH, x + .91, 0, y, wc); box(.82, wy, TH, x + .09, 0, y, wc); box(.82, RH - wy - wh, TH, x + .09, wy + wh, y, wc)
								box(.88, .042, TH + .05, x + .06, wy - .02, y - .025, cap_cream_rail)
								box(.88, .042, TH + .05, x + .06, wy + wh, y - .025, cap_cream_rail)
							else:
								box(TH, RH, .09, x, 0, y, wc); box(TH, RH, .09, x, 0, y + .91, wc); box(TH, wy, .82, x, 0, y + .09, wc); box(TH, RH - wy - wh, .82, x, wy + wh, y + .09, wc)
								box(TH + .05, .042, .88, x - .025, wy - .02, y + .06, cap_cream_rail)
								box(TH + .05, .042, .88, x - .025, wy + wh, y + .06, cap_cream_rail)
							var win = prefab("extra_receptionWindow")
							InteriorArt.refinish(win, "extra_receptionWindow")
							_fit_window(win, wh)
							if top: win.position = Vector3(x + .5, wy, y + TH)
							else:
								win.position = Vector3(x + TH, wy, y + .5); win.rotation.y = PI / 2
							live.add_child(win)
						elif top: box(1, RH, TH, x, 0, y, wc)
						else: box(TH, RH, 1, x, 0, y, wc)
						if dressed:
							var panel_height := .53 if has_win else (.83 if clinic else RH - .025)
							InteriorArt.wall_panel(live, r.type, top, Vector3(x, 0, y), TH, panel_height)
							if top:
								box(1, .076, .026, x, 0, y + TH, RC)
								if clinic: box(1, .032, .036, x, panel_height - .014, y + TH, zone_color(r.type))
								_contact(Vector2(x + .5, y + TH + .08), Vector2(1.5, .72), .34, true)
								if y > 0 and not _floor_rooms.has((y - 1) * int(sim.S.w) + x):
									box(1, .085, .026, x, 0, y - .026, skirt)
									box(1, .11, .028, x, .20, y - .028, bumper_c)
									box(1, .026, .032, x, .31, y - .030, cap_cream_rail)
									_contact(Vector2(x + .5, y - .12), Vector2(1.5, .52), .28, true)
								if not has_win and (light_x < 0.0 or absf(x + .5 - room_mid_x) < absf(light_x - room_mid_x)):
									light_x = x + .5
							else:
								box(.026, .076, 1, x + TH, 0, y, RC)
								if clinic: box(.036, .032, 1, x + TH, panel_height - .014, y, zone_color(r.type))
								_contact(Vector2(x + TH + .08, y + .5), Vector2(.72, 1.5), .34, true)
								if x > 0 and not _floor_rooms.has(y * int(sim.S.w) + (x - 1)):
									box(.026, .085, 1, x - .026, 0, y, skirt)
									box(.028, .11, 1, x - .028, .20, y, bumper_c)
									box(.032, .026, 1, x - .030, .31, y, cap_cream_rail)
									_contact(Vector2(x - .12, y + .5), Vector2(.52, 1.5), .28, true)
						else:
							if top:
								box(1, .55, .012, x, 0, y + TH, wain); box(1, .032, .024, x, .55, y + TH, rail); box(1, .08, .026, x, 0, y + TH, skirt)
							else:
								box(.012, .55, 1, x + TH, 0, y, wain); box(.024, .032, 1, x + TH, .55, y, rail); box(.026, .08, 1, x + TH, 0, y, skirt)
						if top:
							box(1, .024, TH + .02, x, RH, y - .01, RC)
							box(1, .048, TH + .046, x, RH + .024, y - .023, cap_ivory)
						else:
							box(TH + .02, .024, 1, x - .01, RH, y, RC)
							box(TH + .046, .048, 1, x - .023, RH + .024, y, cap_ivory)
					if sB:
						var is_feat_b: bool = InteriorArt.feature_room(str(r.type)) and x > int(r.x) and x < mini(int(r.x) + 3, int(r.x) + int(r.w) - 1)
						var has_fwin_b: bool = (not is_feat_b) and x > int(r.x) and x < int(r.x) + int(r.w) - 1 and ((x + y) % 2 == 0 or (int(r.w) >= 5 and x == int(r.x) + 1))
						if is_feat_b:
							box(1, 0.42, TH, x, 0, y + 1 - TH, wc)
							box(1, .038, TH + .04, x, 0.42, y + 1 - TH - .02, cap_ivory)
							InteriorArt.glass_bay(live, Vector3(x + .5, 0.45, y + 1 - TH * .5), 0.0)
						elif has_fwin_b:
							box(.11, HF, TH, x, 0, y + 1 - TH, wc)
							box(.11, HF, TH, x + .89, 0, y + 1 - TH, wc)
							box(.78, .44, TH, x + .11, 0, y + 1 - TH, wc)
							box(.78, .08, TH, x + .11, HF - .08, y + 1 - TH, wc)
							InteriorArt.front_window(live, Vector3(x + .5, .44, y + 1 - TH * .5), .76, HF - .52, 0.0)
							box(1, .024, TH + .02, x, HF, y + 1 - TH - .01, RC)
							box(1, .052, TH + .052, x, HF + .024, y + 1 - TH - .026, cap_ivory)
						else:
							box(1, HF, TH, x, 0, y + 1 - TH, wc)
							box(1, .024, TH + .02, x, HF, y + 1 - TH - .01, RC)
							box(1, .052, TH + .052, x, HF + .024, y + 1 - TH - .026, cap_ivory)
						box(1, .09, .028, x, 0, y + 1.0, skirt)
						box(1, .075, .022, x, 0, y + 1 - TH - .022, skirt)
						if y + 1 < int(sim.S.h) and not _floor_rooms.has((y + 1) * int(sim.S.w) + x):
							box(1, .145, .030, x, .21, y + 1.0, bumper_c)
							box(1, .030, .034, x, .355, y + 1.0, cap_cream_rail)
							box(1, .026, .032, x, .185, y + 1.0, cap_cream_rail)
						_contact(Vector2(x + .5, y + 1 - TH * .5), Vector2(1.5, .68), .34, true)
					if sR:
						var is_feat_r: bool = InteriorArt.feature_room(str(r.type)) and y > int(r.y) and y < mini(int(r.y) + 3, int(r.y) + int(r.h) - 1)
						var has_fwin_r: bool = (not is_feat_r) and y > int(r.y) and y < int(r.y) + int(r.h) - 1 and ((x + y) % 2 == 1 or (int(r.h) >= 5 and y == int(r.y) + 1))
						if is_feat_r:
							box(TH, 0.42, 1, x + 1 - TH, 0, y, wc)
							box(TH + .04, .038, 1, x + 1 - TH - .02, 0.42, y, cap_ivory)
							InteriorArt.glass_bay(live, Vector3(x + 1 - TH * .5, 0.45, y + .5), PI / 2)
						elif has_fwin_r:
							box(TH, HF, .11, x + 1 - TH, 0, y, wc)
							box(TH, HF, .11, x + 1 - TH, 0, y + .89, wc)
							box(TH, .44, .78, x + 1 - TH, 0, y + .11, wc)
							box(TH, .08, .78, x + 1 - TH, HF - .08, y + .11, wc)
							InteriorArt.front_window(live, Vector3(x + 1 - TH * .5, .44, y + .5), .76, HF - .52, PI / 2)
							box(TH + .02, .024, 1, x + 1 - TH - .01, HF, y, RC)
							box(TH + .052, .052, 1, x + 1 - TH - .026, HF + .024, y, cap_ivory)
						else:
							box(TH, HF, 1, x + 1 - TH, 0, y, wc)
							box(TH + .02, .024, 1, x + 1 - TH - .01, HF, y, RC)
							box(TH + .052, .052, 1, x + 1 - TH - .026, HF + .024, y, cap_ivory)
						box(.028, .09, 1, x + 1.0, 0, y, skirt)
						box(.022, .075, 1, x + 1 - TH - .022, 0, y, skirt)
						if x + 1 < int(sim.S.w) and not _floor_rooms.has(y * int(sim.S.w) + (x + 1)):
							box(.030, .145, 1, x + 1.0, .21, y, bumper_c)
							box(.034, .030, 1, x + 1.0, .355, y, cap_cream_rail)
							box(.032, .026, 1, x + 1.0, .185, y, cap_cream_rail)
						_contact(Vector2(x + 1 - TH * .5, y + .5), Vector2(.68, 1.5), .34, true)
			if dressed and light_x >= 0.0:
				var lamp_pos := Vector3(light_x, RH - .49, r.y + TH + .075)
				var sp_lamp: SpotLight3D = InteriorArt.sconce(live, dyn, lamp_pos, r.type)
				var r_tier := int(r.get("tier", 0))
				if r_tier == 1:
					sp_lamp.light_energy *= 1.14
				elif r_tier >= 2:
					sp_lamp.light_energy *= 1.28
					sp_lamp.light_color = Color("#ffe2b0")
				interior_lights.append(sp_lamp)
		# furniture
		var lay = r.get("it")
		if lay == null or lay.is_empty():
			var L = sim.layout(r)
			if L: lay = L.items
		for t in (lay if lay else []): place_furn(t, r, r.id)
		if not r.get("par") and r.type != "reception": decor46_room(r)
		if not r.get("par") and int(r.get("tier", 0)) > 0: _prestige_details(r)
	rec_wall = false

func _prestige_details(r: Dictionary) -> void:
	var tier := int(r.tier)
	var is_lux := tier >= 2
	var accent_c := Color("#cfa44c") if is_lux else Color("#468985")
	var accent_mat := Geo.mat(accent_c, .34 if is_lux else .44, .58 if is_lux else .18)
	var badge := "ЛЮКС  ★★★" if is_lux else "КОМФОРТ+  ★★"
	var inset := .32
	var width := float(r.w)
	var depth := float(r.h)

	# 1. Plush Prestige Floor Carpet / Border Runner (Tier II: teal & cream; Tier III: framed burgundy & gold carpet)
	var carpet_col := Color("#872d39") if is_lux else Color("#3c746e")
	var border_col := Color("#d9b157") if is_lux else Color("#e4d5bc")
	var carpet_m := Geo.mat(carpet_col, 0.90)
	var border_m := Geo.mat(border_col, 0.72, 0.25 if is_lux else 0.05)
	var rug_w := clampf(width - 2.35, 1.30, 2.55)
	var rug_d := clampf(depth - 2.35, 1.30, 2.55)
	if is_lux:
		Geo.box(live, Vector3(rug_w + 0.16, .012, rug_d + 0.16), border_m, Vector3(r.x + width * .5, .008, r.y + depth * .5), .004, false)
		Geo.box(live, Vector3(rug_w, .014, rug_d), carpet_m, Vector3(r.x + width * .5, .011, r.y + depth * .5), .004, false)
	else:
		var di: Dictionary = sim.doorInner(r)
		Geo.box(live, Vector3(0.92, .012, 0.62), border_m, Vector3(float(di.x) + 0.5, .009, float(di.y) + 0.5), .004, false)
		Geo.box(live, Vector3(0.78, .014, 0.48), carpet_m, Vector3(float(di.x) + 0.5, .011, float(di.y) + 0.5), .004, false)
	for z in [float(r.y) + inset, float(r.y) + depth - inset]:
		Geo.box(live, Vector3(width - 2.0 * inset, .014, .11), accent_mat, Vector3(r.x + width * .5, .022, z), .004, false)
	for x in [float(r.x) + inset, float(r.x) + width - inset]:
		Geo.box(live, Vector3(.11, .014, depth - 2.0 * inset), accent_mat, Vector3(x, .022, r.y + depth * .5), .004, false)

	# 2. Corridor-Facing Doorway Crown & Exterior Star Plaque (visible directly from hallways!)
	var r_side := int(r.get("side", 0))
	var dr: Dictionary = r.get("door", {"x": int(r.x + 1), "y": int(r.y + r.h - 1)})
	var door_h := room_wall_height(r.type) if r_side >= 2 else HF
	var crown_w := 1.04 if is_lux else 0.90
	var ext_pos := Vector3(float(dr.x) + 0.5, door_h - 0.14, float(dr.y) + 1.0 + 0.04)
	var ext_yaw := 0.0
	var crown_sz := Vector3(crown_w, 0.075, 0.06)
	match r_side:
		1:
			ext_pos = Vector3(float(dr.x) + 1.0 + 0.04, door_h - 0.14, float(dr.y) + 0.5)
			ext_yaw = PI * 0.5
			crown_sz = Vector3(0.06, 0.075, crown_w)
		2:
			ext_pos = Vector3(float(dr.x) + 0.5, door_h - 0.14, float(dr.y) - 0.04)
			ext_yaw = PI
		3:
			ext_pos = Vector3(float(dr.x) - 0.04, door_h - 0.14, float(dr.y) + 0.5)
			ext_yaw = -PI * 0.5
			crown_sz = Vector3(0.06, 0.075, crown_w)
	Geo.box(live, crown_sz, accent_mat, ext_pos + Vector3(0, 0.10, 0), 0.0, false)
	var badge_short := "★★★" if is_lux else "★★"
	InteriorArt.room_sign(dyn, badge_short, ext_pos, accent_c, 0.58 if is_lux else 0.46, 0.18, ext_yaw)
	if is_lux:
		var glow_m := Geo.mat(Color("#ffe4a8"), 0.25)
		glow_m.emission_enabled = true; glow_m.emission = Color("#ffc668"); glow_m.emission_energy_multiplier = 1.35
		var d_basis := Basis(Vector3.UP, ext_yaw)
		for sx_d in [-0.52, 0.52]:
			var l_at: Vector3 = Vector3(ext_pos.x, maxf(0.55, door_h - 0.26), ext_pos.z) + d_basis * Vector3(float(sx_d), 0.0, 0.03)
			var orb := Geo.sphere(live, 0.055, glow_m, l_at, 1.0, 8, 5)
			orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 3. Interior Gold/Teal Wainscot Trim Rail & Luxury Corner Trophy
	var left_visible := cam_quarter in [0, 1]
	var back_visible := cam_quarter in [0, 3]
	if back_visible:
		var z := float(r.y) + TH + .018
		Geo.box(live, Vector3(float(r.w) - .66, .048, .05), accent_mat, Vector3(r.x + r.w * .5, .86, z), .008)
	elif left_visible:
		var x := float(r.x) + TH + .018
		Geo.box(live, Vector3(.05, .048, float(r.h) - .66), accent_mat, Vector3(x, .86, r.y + r.h * .5), .008)
	else:
		var z := float(r.y + r.h) - TH - .018
		Geo.box(live, Vector3(float(r.w) - .66, .048, .05), accent_mat, Vector3(r.x + r.w * .5, .86, z), .008)
	if is_lux:
		# Golden Excellence Pedestal + Trophy in safe inner corner
		var ped_x := float(r.x) + float(r.w) - 0.52
		var ped_z := float(r.y) + 0.56
		if absf(ped_x - float(dr.x) - 0.5) > 0.7 or absf(ped_z - float(dr.y) - 0.5) > 0.7:
			Geo.cyl(live, 0.14, 0.17, 0.52, InteriorArt._wood_trim(), Vector3(ped_x, 0.26, ped_z), 10)
			Geo.cyl(live, 0.11, 0.06, 0.22, accent_mat, Vector3(ped_x, 0.63, ped_z), 10)

# receptionWindow(w=.82,h) was exported with the default h=1.15; scale vertically to the real opening
func _fit_window(win: Node3D, wh: float) -> void:
	win.scale = Vector3(1, wh / 1.15, 1)

func _door(r, x: int, y: int, RH: float, wc: Color) -> void:
	var side = int(r.side)
	var back = side >= 2
	var hz = side == 0 or side == 2
	if r.type == "reception" and not back:
		var ox = x + 1 - TH if side == 1 else x
		var oz = y + 1 - TH if side == 0 else y
		var portal = prefab("extra_receptionEntrance")
		InteriorArt.refinish(portal, "extra_receptionEntrance")
		if hz: portal.position = Vector3(x, 0, oz + TH / 2)
		else:
			portal.position = Vector3(ox + TH / 2, 0, y + 1); portal.rotation.y = PI / 2
		live.add_child(portal)
		return
	var H = RH if back else HF
	var trim_c := hexc(0x7c5738)
	var jamb_ivory := Color("#f2e6cf")
	var ox2 = x if side == 3 else (x + 1 - TH if side == 1 else x)
	var oz2 = y if side == 2 else (y + 1 - TH if side == 0 else y)
	if hz:
		box(.13, H + .04, TH + .05, x, 0, oz2 - .025, jamb_ivory)
		box(.13, H + .04, TH + .05, x + .87, 0, oz2 - .025, jamb_ivory)
		box(.04, H + .03, TH + .06, x + .09, 0, oz2 - .03, trim_c)
		box(.04, H + .03, TH + .06, x + .87, 0, oz2 - .03, trim_c)
		if back:
			if RH > 1.92: box(1, RH - 1.90, TH, x, 1.90, oz2, wc)
			box(1, .048, TH + .048, x, RH + .024, oz2 - .024, jamb_ivory)
	else:
		box(TH + .05, H + .04, .13, ox2 - .025, 0, y, jamb_ivory)
		box(TH + .05, H + .04, .13, ox2 - .025, 0, y + .87, jamb_ivory)
		box(TH + .06, H + .03, .04, ox2 - .03, 0, y + .09, trim_c)
		box(TH + .06, H + .03, .04, ox2 - .03, 0, y + .87, trim_c)
		if back:
			if RH > 1.92: box(TH, RH - 1.90, 1, ox2, 1.90, y, wc)
			box(TH + .048, .048, 1, ox2 - .024, RH + .024, y, jamb_ivory)
	var d_out: Dictionary = sim.doorOut(r)
	if d_out.x >= 0 and d_out.y >= 0 and d_out.x < int(sim.S.w) and d_out.y < int(sim.S.h) and not sim.roomAt(d_out.x, d_out.y):
		InteriorArt.door_mat(live, Vector3(float(d_out.x) + 0.5, 0.0, float(d_out.y) + 0.5), hz, zone_color(r.type, str(r.get("paint", ""))))
	# Swinging diorama hospital door leaf on ALL 4 room sides (full height on back walls, waist-high porthole leaf on front walls!)
	var leaf := Node3D.new()
	var leaf_h := minf(1.88, RH - .04) if back else (HF + .04)
	var door_col := zone_color(r.type, str(r.get("paint", ""))).lerp(Color("#4d695e"), .26) if InteriorArt.styled(r.type) else hexc(0x8e6b48)
	Geo.box(leaf, Vector3(.74, leaf_h, .06), Geo.mat(door_col, 0.52), Vector3(.37, leaf_h * 0.5, 0), 0.014)
	# Cream raised panel border + brass kickplate + frosted porthole window + brass lever handle
	Geo.plain_box(leaf, Vector3(.76, .036, .068), InteriorArt._cream_trim(), Vector3(.37, leaf_h - .018, 0), 0.0, false)
	Geo.plain_box(leaf, Vector3(.72, .16, .068), InteriorArt._brass(), Vector3(.37, .09, 0), 0.0, false)
	var port_y := leaf_h * 0.72 if back else leaf_h * 0.68
	var port_r := 0.135 if back else 0.115
	var ring := Geo.cyl(leaf, port_r + 0.024, port_r + 0.024, 0.072, InteriorArt._brass(), Vector3(.37, port_y, 0), 14)
	ring.rotation.x = PI * 0.5
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var glass_p := Geo.cyl(leaf, port_r, port_r, 0.078, InteriorArt._frosted_glass(), Vector3(.37, port_y, 0), 14)
	glass_p.rotation.x = PI * 0.5
	glass_p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var hd := Geo.sphere(leaf, .042, InteriorArt._brass(), Vector3(.65, minf(0.96, leaf_h * 0.56), .048), 1.0, 10, 5)
	hd.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if hz:
		leaf.position = Vector3(x + .13, 0, oz2 + TH / 2)
	else:
		leaf.position = Vector3(ox2 + TH / 2, 0, y + .87)
		leaf.rotation.y = PI / 2
	leaf.set_meta("base", leaf.rotation.y)
	dyn.add_child(leaf)
	doors[r.id] = leaf

func _fence() -> void:
	# Enclose the playable hospital footprint inside a sculpted Two Point-style sandstone & limestone edifice:
	# tall windowed exterior walls with flowerboxes on (-X, -Z), rustic ashlar stone perimeter with buttress pilasters on (+X, +Z),
	# and a grand neo-classical portico over the main hospital entrance.
	var S: Dictionary = sim.S
	var W: int = S.w
	var H: int = S.h
	var ext_wall := Color("#d8c29e")
	var ext_stone := Color("#c9ae84")
	var ext_plinth := Color("#997350")
	var ext_cap := Color("#f2e6cf")
	var ext_trim := Color("#825f3f")
	var shell_h := 2.08
	var cut_h := 0.78
	var intake_r = sim.first_room("intake")
	var intake_door_x := int(intake_r.door.x) if intake_r != null and intake_r.get("door") != null else -999
	var corr_posters := ["decor_clockSan", "decor_posterHeart", "decor_posterLogo", "decor_whiteboard"]

	for v in range(H):
		for u in range(W):
			if sim.isHole(u, v): continue
			var has_room := _floor_rooms.has(v * W + u)
			if (v == 0 or sim.isHole(u, v - 1)) and not has_room:
				var cur_h_n: float = shell_h if v == 0 else (cut_h + 0.14)
				var has_win: bool = v == 0 and (u + v) % 3 == 1 and u > 0 and u < W - 1 and not sim.isHole(u - 1, v) and not sim.isHole(u + 1, v)
				if has_win:
					box(.10, cur_h_n, TH, u, 0, v - TH, ext_wall)
					box(.10, cur_h_n, TH, u + .90, 0, v - TH, ext_wall)
					box(.80, .56, TH, u + .10, 0, v - TH, ext_wall)
					box(.80, .22, TH, u + .10, cur_h_n - .22, v - TH, ext_wall)
					box(.88, .045, TH + .05, u + .06, .54, v - TH - .025, ext_cap)
					box(.88, .045, TH + .05, u + .06, cur_h_n - .22, v - TH - .025, ext_cap)
					var win := prefab("extra_receptionWindow")
					InteriorArt.refinish(win, "extra_receptionWindow")
					_fit_window(win, cur_h_n - .78)
					win.position = Vector3(u + .5, .56, v)
					live.add_child(win)
					InteriorArt.window_flowerbox(live, Vector3(u + .5, .44, v - TH - .09), 0.0)
				else:
					box(1.0, cur_h_n, TH, u, 0, v - TH, ext_wall if v == 0 else ext_stone)
					if v == 0 and (u + v) % 5 == 2 and not sim.items_cover(u, v):
						var cp := prefab(corr_posters[(u + v) % corr_posters.size()])
						InteriorArt.refinish(cp, "decor_poster")
						cp.position = Vector3(u, 0, v)
						live.add_child(cp)
				if v == 0:
					InteriorArt.corridor_dado(live, Vector3(u, 0, v), true, 0.60)
				box(1.0, .32, .06, u, -.15, v - TH - .04, ext_plinth)
				box(1.0, .026, TH + .03, u, cur_h_n, v - TH - .015, ext_trim)
				box(1.0, .055, TH + .07, u, cur_h_n + .026, v - TH - .035, ext_cap)
				if u % 4 == 0:
					box(.30, cur_h_n + .18, .10, u - .15, -.15, v - TH - .08, ext_stone)
					box(.36, .06, .14, u - .18, cur_h_n + .03, v - TH - .10, ext_cap)
				_contact(Vector2(u + .5, v + .18), Vector2(1.5, .58), .34, true)
			if (u == 0 or sim.isHole(u - 1, v)) and not has_room:
				var cur_h_w: float = shell_h if u == 0 else (cut_h + 0.14)
				var has_win_w: bool = u == 0 and (u + v) % 3 == 1 and v > 0 and v < H - 1 and not sim.isHole(u, v - 1) and not sim.isHole(u, v + 1)
				if has_win_w:
					box(TH, cur_h_w, .10, u - TH, 0, v, ext_wall)
					box(TH, cur_h_w, .10, u - TH, 0, v + .90, ext_wall)
					box(TH, .56, .80, u - TH, 0, v + .10, ext_wall)
					box(TH, .22, .80, u - TH, cur_h_w - .22, v + .10, ext_wall)
					box(TH + .05, .045, .88, u - TH - .025, .54, v + .06, ext_cap)
					box(TH + .05, .045, .88, u - TH - .025, cur_h_w - .22, v + .06, ext_cap)
					var win2 := prefab("extra_receptionWindow")
					InteriorArt.refinish(win2, "extra_receptionWindow")
					_fit_window(win2, cur_h_w - .78)
					win2.position = Vector3(u, .56, v + .5)
					win2.rotation.y = PI / 2
					live.add_child(win2)
					InteriorArt.window_flowerbox(live, Vector3(u - TH - .09, .44, v + .5), PI / 2)
				else:
					box(TH, cur_h_w, 1.0, u - TH, 0, v, ext_wall if u == 0 else ext_stone)
					if u == 0 and (u + v) % 5 == 3 and not sim.items_cover(u, v):
						var cp2 := prefab(corr_posters[(u + v) % corr_posters.size()])
						InteriorArt.refinish(cp2, "decor_poster")
						cp2.position = Vector3(u, 0, v + 1)
						cp2.rotation.y = PI / 2
						live.add_child(cp2)
				if u == 0:
					InteriorArt.corridor_dado(live, Vector3(u, 0, v), false, 0.60)
				box(.06, .32, 1.0, u - TH - .04, -.15, v, ext_plinth)
				box(TH + .03, .026, 1.0, u - TH - .015, cur_h_w, v, ext_trim)
				box(TH + .07, .055, 1.0, u - TH - .035, cur_h_w + .026, v, ext_cap)
				if v % 4 == 0:
					box(.10, cur_h_w + .18, .30, u - TH - .08, -.15, v - .15, ext_stone)
					box(.14, .06, .36, u - TH - .10, cur_h_w + .03, v - .18, ext_cap)
				_contact(Vector2(u + .18, v + .5), Vector2(.58, 1.5), .34, true)
			if v == H - 1 or sim.isHole(u, v + 1):
				var is_main_ent := (v == H - 1 and absi(u - int(S.ent.x)) <= 1)
				var is_amb_ent := (v == H - 1 and absi(u - intake_door_x) <= 1)     # a stretcher swings round here: the way along the wall is 1 m wide
				if not is_main_ent and not is_amb_ent:
					box(1.0, .28, .30, u, -.15, v + .96, ext_plinth)
					box(1.0, cut_h, .24, u, .08, v + .97, ext_stone)
					box(1.0, .028, .28, u, cut_h + .08, v + .95, ext_trim)
					box(1.0, .062, .33, u, cut_h + .108, v + .925, ext_cap)
					if u % 4 == 2:
						box(.32, cut_h + .26, .12, u + .34, -.15, v + 1.20, ext_wall)
						box(.38, .065, .16, u + .31, cut_h + .11, v + 1.19, ext_cap)
					_contact(Vector2(u + .5, v + 1.05), Vector2(1.5, .68), .36, true)
			if u == W - 1 or sim.isHole(u + 1, v):
				box(.30, .28, 1.0, u + .96, -.15, v, ext_plinth)
				box(.24, cut_h, 1.0, u + .97, .08, v, ext_stone)
				box(.28, .028, 1.0, u + .95, cut_h + .08, v, ext_trim)
				box(.33, .062, 1.0, u + .925, cut_h + .108, v, ext_cap)
				if v % 4 == 2:
					box(.12, cut_h + .26, .32, u + 1.20, -.15, v + .34, ext_wall)
					box(.16, .065, .38, u + 1.19, cut_h + .11, v + .31, ext_cap)
				_contact(Vector2(u + 1.05, v + .5), Vector2(.68, 1.5), .36, true)

	InteriorArt.entrance_portico(live, Vector3(float(S.ent.x) + 0.5, -.15, float(H)))
	# Dress any inner courtyard garden holes with sculpted park trees & benches!
	for v_h in range(2, H - 2):
		for u_h in range(2, W - 2):
			if sim.isHole(u_h, v_h) and sim.isHole(u_h - 1, v_h) and sim.isHole(u_h + 1, v_h) and sim.isHole(u_h, v_h - 1) and sim.isHole(u_h, v_h + 1):
				if (u_h * 7 + v_h * 13) % 19 == 0:
					InteriorArt.park_tree(live, Vector3(float(u_h) + 0.5, -.14, float(v_h) + 0.5), 0.90, u_h + v_h)
					_contact(Vector2(float(u_h) + 0.5, float(v_h) + 0.5), Vector2(1.65, 1.65), .35)
				elif (u_h * 11 + v_h * 5) % 29 == 0:
					InteriorArt.entry_planter(live, Vector3(float(u_h) + 0.5, -.14, float(v_h) + 0.5))

func _site_edge() -> void:
	# Surrounding Two Point-style campus diorama: sculpted boxwood hedge courtyards, sandstone plaza,
	# tiered park trees with crisp shadows, and charming neighboring spa-town rowhouses across the avenue.
	var s: Dictionary = sim.S
	var W: int = s.w
	var H: int = s.h
	var sidewalk := Color("#cbb695")
	var curb := Color("#9e8666")
	var road := Color("#484644")
	var stripe := Color("#e8d6b3")
	var step_stone := Color("#dfd0b4")

	box(W + 18.0, .04, 1.65, -9.0, -.148, float(H), sidewalk)
	var sw_quad := MeshInstance3D.new()
	var sw_pm := PlaneMesh.new()
	sw_pm.size = Vector2(W + 18.0, 1.56)
	sw_quad.mesh = sw_pm
	sw_quad.material_override = InteriorArt.floor_finish("entry_walk")
	sw_quad.position = Vector3(-9.0 + (W + 18.0) * 0.5, -.106, float(H) + 0.78)
	sw_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(sw_quad)
	box(W + 18.0, .065, .12, -9.0, -.145, float(H) + 1.58, curb)
	box(1.95, .04, H + 3.0, -2.15, -.148, -2.0, sidewalk)

	# Courtyard stone plaza aprons flanking the entrance
	box(4.2, .08, 1.45, s.ent.x - 1.6, -.14, float(H), step_stone)
	box(3.4, .05, .75, s.ent.x - 1.2, -.06, float(H), step_stone)
	# Warm terracotta-and-gold woven welcome runner inside main entrance
	box(2.5, .011, .84, s.ent.x - 0.75, .003, float(H) - .84, Color("#9e5d40"))
	box(2.26, .014, .64, s.ent.x - 0.63, .005, float(H) - .74, Color("#c49360"))

	var verge := 82
	box(W + verge * 2.0, .03, 3.60, -verge, -.152, float(H) + 1.68, road)
	box(W + verge * 2.0, .055, .12, -verge, -.146, float(H) + 5.28, curb)
	box(W + verge * 2.0, .038, 1.45, -verge, -.149, float(H) + 5.40, sidewalk)

	var cx0: float = float(s.ent.x) - 0.7
	for lx in range(-verge + 1, W + verge - 1, 3):
		if lx >= int(cx0) - 2 and lx <= int(cx0) + 4: continue
		box(1.35, .008, .10, float(lx), -.120, float(H) + 3.45, stripe)
	for zi in 5:
		box(2.4, .009, .36, cx0, -.119, float(H) + 1.98 + zi * 0.64, stripe)

	# Sculpted boxwood topiary hedges enclosing campus gardens & walkways
	InteriorArt.boxwood_hedge(live, Vector3(-2.45, -.14, 4.2), 6.2, PI * 0.5)
	InteriorArt.boxwood_hedge(live, Vector3(-2.45, -.14, 15.2), 6.8, PI * 0.5)
	InteriorArt.boxwood_hedge(live, Vector3(float(W) + 2.25, -.14, 5.5), 6.8, PI * 0.5)
	InteriorArt.boxwood_hedge(live, Vector3(float(W) + 2.25, -.14, 15.5), 6.8, PI * 0.5)
	InteriorArt.boxwood_hedge(live, Vector3(s.ent.x - 6.2, -.14, float(H) + 7.05), 5.6, 0.0)
	InteriorArt.boxwood_hedge(live, Vector3(s.ent.x + 8.2, -.14, float(H) + 7.05), 5.8, 0.0)

	for side in [-1.0, 1.0]:
		InteriorArt.entry_planter(live, Vector3(s.ent.x + .5 + side * 2.55, -.11, H + 0.85))
	InteriorArt.entry_planter(live, Vector3(-1.25, -.11, 5.5))
	InteriorArt.entry_planter(live, Vector3(-1.25, -.11, 13.5))
	InteriorArt.park_bench(live, Vector3(s.ent.x - 4.1, -.11, float(H) + 0.78), 0.0)
	InteriorArt.park_bench(live, Vector3(s.ent.x + 9.8, -.11, float(H) + 0.78), 0.0)
	InteriorArt.park_bench(live, Vector3(-1.35, -.11, 9.5), PI / 2)
	for bench_x in StreetLife.FAR_BENCHES: InteriorArt.park_bench(live, Vector3(s.ent.x + bench_x, -.11, float(H) + 6.38), PI)
	for lx2 in [s.ent.x - 5.4, s.ent.x + 8.0, 2.0, float(W) - 3.0]:
		InteriorArt.street_lamp(live, Vector3(lx2, -.11, float(H) + 1.22))
	InteriorArt.street_lamp(live, Vector3(s.ent.x + StreetLife.FAR_LAMP, -.11, float(H) + 5.55))
	var tree_spots := [
		Vector3(-4.4, -.14, 3.0), Vector3(-5.8, -.14, 8.8), Vector3(-4.2, -.14, 14.5),
		Vector3(-6.2, -.14, 20.5), Vector3(-4.0, -.14, float(H) - 1.8),
		Vector3(-9.5, -.14, 6.0), Vector3(-10.2, -.14, 16.5),
		Vector3(s.ent.x - 9.4, -.14, float(H) + 7.6), Vector3(s.ent.x + 11.8, -.14, float(H) + 7.6),
		Vector3(float(W) + 4.0, -.14, 4.5), Vector3(float(W) + 4.6, -.14, 11.2), Vector3(float(W) + 4.0, -.14, 18.0),
		Vector3(float(W) + 8.8, -.14, 7.8), Vector3(float(W) + 9.2, -.14, 15.8),
		Vector3(4.5, -.14, -3.6), Vector3(13.5, -.14, -4.0), Vector3(float(W) - 5.5, -.14, -3.6),
		Vector3(8.5, -.14, -7.8), Vector3(float(W) - 9.5, -.14, -8.2),
	]
	for ti in tree_spots.size():
		InteriorArt.park_tree(live, tree_spots[ti], 0.94 + float(ti % 3) * 0.14, ti)
		_contact(Vector2(tree_spots[ti].x, tree_spots[ti].z), Vector2(1.85, 1.85), .38)

	# Charming low-poly spa-town rowhouses across the street & beyond the park hedge
	InteriorArt.town_cottage(live, Vector3(s.ent.x - 13.8, -.15, float(H) + 9.8), 0, 0.0)
	InteriorArt.town_cottage(live, Vector3(s.ent.x - 9.2, -.15, float(H) + 10.1), 1, 0.0)
	InteriorArt.town_cottage(live, Vector3(s.ent.x + 15.6, -.15, float(H) + 9.9), 2, 0.0)
	_build_biome_props(s, W, H)

func _build_biome_props(s: Dictionary, W: int, H: int) -> void:
	var b: Dictionary = ClinicBiomes.for_sim(sim)
	var is_snow: bool = bool(b.get("snowbanks", false)) or ClinicBiomes.active_weather(sim) == "snow"
	if is_snow:
		var snow_c := Color("#eef5fc")
		for sx in range(-6, W + 8, 5):
			box(2.4, 0.24, 1.15, float(sx), -0.11, float(H) + 6.95, snow_c)
			box(2.1, 0.22, 1.05, float(sx) + 1.1, -0.11, -2.9, snow_c)
		for sz in range(2, H - 1, 5):
			box(1.15, 0.24, 2.3, -2.85, -0.11, float(sz), snow_c)
			box(1.15, 0.24, 2.3, float(W) + 2.35, -0.11, float(sz), snow_c)
		for cx in [s.ent.x - 13.8, s.ent.x - 9.2, s.ent.x + 15.6]:
			box(3.4, 0.16, 2.8, float(cx) - 1.7, 2.58, float(H) + 8.5, snow_c)
	if bool(b.get("waterfront", false)):
		_sea(W, H)
		if bool(b.get("resort_umbrellas", false)):
			var u_cols := [Color("#e05a47"), Color("#3e9bc2"), Color("#e8b035")]
			for ui in 4:
				var ux: float = float(s.ent.x) - 6.0 + float(ui) * 5.2
				var uz: float = float(H) + 8.8
				box(0.10, 1.85, 0.10, ux, -0.10, uz, Color("#d8c29e"))
				box(1.75, 0.22, 1.75, ux - 0.85, 1.62, uz - 0.85, u_cols[ui % u_cols.size()])
				box(1.30, 0.18, 0.65, ux + 0.35, -0.04, uz - 0.30, Color("#f2ede1"))
	if bool(b.get("industrial", false)):
		for fi in 2:
			var fx: float = float(s.ent.x) + (14.5 if fi == 0 else -16.5)
			var fz: float = float(H) + 11.8
			box(3.8, 3.2, 2.8, fx - 1.9, -0.15, fz - 1.4, Color("#6b594d"))
			box(0.85, 5.4, 0.85, fx - 0.4, -0.15, fz - 0.4, Color("#8c4d3e"))
			box(1.05, 0.26, 1.05, fx - 0.5, 4.45, fz - 0.5, Color("#d9d1c5"))
	if bool(b.get("rocks", false)):
		for ri in 6:
			var rx: float = -4.2 if ri < 3 else float(W) + 3.2
			var rz: float = 3.0 + float(ri % 3) * 7.5
			box(1.45, 0.95, 1.35, rx, -0.14, rz, Color("#5f5a55"))
			box(0.95, 0.55, 0.90, rx + 0.65, -0.14, rz + 0.55, Color("#494542"))
	if bool(b.get("autumn_trees", false)):
		for ai in range(-2, W + 3, 6):
			box(1.3, 0.06, 1.1, float(ai), -0.12, -2.8, [Color("#d97828"), Color("#c44b2d"), Color("#e0a636")][posmod(ai, 3)])
	if bool(b.get("science_towers", false)):
		box(1.8, 4.4, 1.8, float(W) + 5.8, -0.15, float(H) + 9.2, Color("#cbd9de"))
		box(2.4, 0.45, 2.4, float(W) + 5.5, 4.15, float(H) + 8.9, Color("#5aa5b5"))
	if bool(b.get("star_bollards", false)):
		for si in range(-6, W + 6, 4):
			if absi(si - int(s.ent.x)) <= 2: continue
			box(0.28, 0.62, 0.28, float(si), -0.12, float(H) + 1.45, Color("#d6a542"))

# The beach and the open sea behind it, wider and deeper than the camera ever sees: it has no far bank and no ends.
const BEACH := 6.86        # m from the front of the grounds to the sand, just past the pavement over the road
const SHORE := 14.0        # and to the water's edge
const SEA := Vector2(720, 320)
func _sea(W: int, H: int) -> void:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/sea.gdshader")
	m.set_shader_parameter("shore", float(H) + SHORE)
	var quad := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = SEA
	quad.mesh = plane
	quad.material_override = m
	quad.position = Vector3(W * .5, -.128, float(H) + BEACH + SEA.y * .5)
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(quad)

# ---------- furniture ----------
func place_yaw(t, r) -> float:
	var k = t.get("k", t.get("type"))
	var fp = t.get("fp") if t.get("fp") else sim.fpOf(k)
	if t.get("dir") != null: return dir_yaw(t.dir)
	if r and r.type == "toilet" and k in ["wc", "sink"]: return 0.0
	if r and k in ["desk", "recdesk", "chiefdesk"] and r.get("sp") and r.sp.get("staff"):
		var st = r.sp.staff
		var du = (t.x + fp[0] / 2.0) - (st.x + .5)
		var dv = (t.y + fp[1] / 2.0) - (st.y + .5)
		if absf(du) > absf(dv): return PI / 2 if du > 0 else -PI / 2
		return 0.0 if dv > 0 else PI
	var nfp = NFP.get(k)
	if nfp == null: nfp = sim.D.furn[k].fp if sim.D.furn.has(k) else fp
	if r == null: return 0.0
	var cx = t.x + fp[0] / 2.0
	var cy = t.y + fp[1] / 2.0
	var rx = r.x + r.w / 2.0
	var ry = r.y + r.h / 2.0
	var dsd = [[0, 1], [1, 0], [0, -1], [-1, 0]][int(r.get("side", 0))]
	var same = int(fp[0]) == int(nfp[0]) and int(fp[1]) == int(nfp[1])
	var sq = int(fp[0]) == int(fp[1])
	if sq:
		var du = rx - cx
		var dv = ry - cy
		if absf(du) < .01 and absf(dv) < .01: return atan2(dsd[0], dsd[1])
		if absf(du) > absf(dv): return PI / 2 if du > 0 else -PI / 2
		return 0.0 if dv > 0 else PI
	if same:
		var dv2 = ry - cy
		if absf(dv2) < .01: return PI if dsd[1] < 0 else 0.0
		return 0.0 if dv2 > 0 else PI
	var du2 = rx - cx
	if absf(du2) < .01: return -PI / 2 if dsd[0] < 0 else PI / 2
	return PI / 2 if du2 > 0 else -PI / 2

func place_furn(t, r, key) -> Node3D:
	var k = str(t.get("k", t.get("type")))
	var fp = t.get("fp") if t.get("fp") else sim.fpOf(k)
	var mk = k
	if r and r.type == "reception":
		if k == "cabinet": mk = "rec_cabinet"
		elif k == "noticeboard": mk = "rec_noticeboard"
		elif k == "plant": mk = "rec_plant"
		elif k == "chair_office": mk = "chair_office_v45"
	var g: Node3D
	const CUSTOM_PROCEDURAL := ["ac_unit", "med_cabinet", "vitals_stand", "water_cooler", "wall_diploma", "wall_poster", "wall_clock"]
	var is_custom_proc: bool = mk in CUSTOM_PROCEDURAL
	if is_custom_proc:
		g = Node3D.new()
		Furn.build_local(g, mk, float(fp[0]), float(fp[1]))
	else:
		g = prefab(mk)
		InteriorArt.refinish(g, mk)
		MachineDetail.enrich(g, mk, str(r.type) if r != null else "")
	_contact(Vector2(t.x + fp[0] * .5, t.y + fp[1] * .5), Vector2(fp[0] + .34, fp[1] + .28), .22)
	var nf = NFP.get(k)
	if nf == null: nf = fp if int(fp[0]) == int(fp[1]) else null
	if nf == null: nf = [2, 1] if k in NF2 else fp
	var piv = Node3D.new()
	piv.position = Vector3(t.x + fp[0] / 2.0, 0, t.y + fp[1] / 2.0)
	piv.rotation.y = place_yaw(t, r)
	g.position = Vector3.ZERO if is_custom_proc else Vector3(-nf[0] / 2.0, 0, -nf[1] / 2.0)
	piv.add_child(g)
	if r != null and k in CHAIRS: piv.set_meta("chair", "%s %s" % [mk, r.type])
	live.add_child(piv)
	# named animated parts stay dynamic (moved out of the merge set later)
	if not parts.has(key): parts[key] = {}
	for mi in g.find_children("*", "MeshInstance3D", true, false):
		if mi.has_meta("part"):
			var pn = str(mi.get_meta("part"))
			if not parts[key].has(pn): parts[key][pn] = []
			parts[key][pn].append(mi)
			mi.set_meta("keep", true)
	if items_nodes.has(key): items_nodes[key].append({"t": t, "piv": piv})
	return piv

# A chair is drawn up to the desk and pushed back when somebody gets up (CharPuppet._chair_slide), so it cannot be a part
# of the still mesh of the room: it gets a body of its own under its marker. One mesh for all chairs of a kind.
const CHAIRS := ["chair_plain", "chair_office", "chair"]
static var _chair_mesh := {}
static var drawn := {}     # tile -> how far its chair is drawn up or pushed back now: kept when the room is built anew (the camera turned)

func _own_body(piv: Node3D, marker: Node3D, tile: Vector2i) -> void:
	var kind: String = piv.get_meta("chair")
	if not _chair_mesh.has(kind):
		var here: Transform3D = (piv.global_transform if piv.is_inside_tree() else _gx(piv)).affine_inverse()
		var groups := {}
		for mi in piv.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null or mi.has_meta("keep"): continue
			var xf: Transform3D = here * (mi.global_transform if mi.is_inside_tree() else _gx(mi))
			var nxf := Transform3D(xf.basis.inverse().transposed(), Vector3.ZERO)
			for si in mi.mesh.get_surface_count():
				if mi.mesh is ArrayMesh and (mi.mesh as ArrayMesh).surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES: continue
				var m: Material = mi.get_active_material(si)
				if m == null: m = Geo.mat(Color(0.8, 0.8, 0.8))
				var plain: bool = _plain(m)
				var gm: Material = pbr_mat(m.cull_mode == BaseMaterial3D.CULL_DISABLED) if plain else m
				var e := _src_arrays(mi.mesh, si)
				if xf.basis.determinant() < 0: e = _flipped(e)
				if e.v.size() == 0: continue
				if not groups.has(gm): groups[gm] = [PackedVector3Array(), PackedVector3Array(), PackedColorArray(), PackedVector2Array(), PackedVector2Array()]
				var G: Array = groups[gm]
				G[0].append_array(xf * (e.v as PackedVector3Array))
				G[1].append_array(nxf * (e.n as PackedVector3Array))
				G[2].append_array(_colors(e, m.albedo_color if plain else Color.WHITE))
				G[3].append_array(e.uv)
				var rough := PackedVector2Array()
				rough.resize(e.v.size())
				rough.fill(Vector2(snappedf(m.roughness, .05), snappedf(m.metallic, .1)) if plain else Vector2.ZERO)
				G[4].append_array(rough)
		var mesh := ArrayMesh.new()
		for gm in groups:
			var a := []
			a.resize(Mesh.ARRAY_MAX)
			a[Mesh.ARRAY_VERTEX] = groups[gm][0]
			a[Mesh.ARRAY_NORMAL] = groups[gm][1]
			a[Mesh.ARRAY_COLOR] = groups[gm][2]
			a[Mesh.ARRAY_TEX_UV] = groups[gm][3]
			a[Mesh.ARRAY_TEX_UV2] = groups[gm][4]
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
			mesh.surface_set_material(mesh.get_surface_count() - 1, gm)
		_chair_mesh[kind] = mesh
	var body := MeshInstance3D.new()
	body.name = "Chair"
	body.mesh = _chair_mesh[kind]
	marker.add_child(body)
	if drawn.has(tile):
		marker.set_meta("p0", marker.position)
		marker.position += drawn[tile]
	piv.get_parent().remove_child(piv)
	piv.queue_free()

func decor46_room(r) -> void:
	var L = DL46.get(r.type)
	if L == null: return
	var ti = 0
	var li = 0
	var dr = r.get("door") if r.get("door") else {"x": -9, "y": -9}
	var put = func(x: int, y: int, left: bool, win: bool, cnt: Array):
		var k = L[1][cnt[1] % L[1].size()] if win else L[0][cnt[0] % L[0].size()]
		if win: cnt[1] += 1
		else: cnt[0] += 1
		var g = prefab("decor_" + k)
		InteriorArt.refinish(g, "decor_" + k)
		if left:
			g.position = Vector3(x, 0, y + 1); g.rotation.y = PI / 2
		else:
			g.position = Vector3(x, 0, y)
		live.add_child(g)
	var cnt = [0, 0]   # arrays are shared by reference inside lambdas
	var wall_busy: Dictionary = {}
	for it_c in r.get("it", []):
		if it_c is Dictionary and bool(it_c.get("custom", false)) and str(it_c.get("k", "")) in RoomAddons.SKIP_WALL_DECOR_KEYS:
			wall_busy[int(it_c.y) * 1000 + int(it_c.x)] = true
	for x in range(r.x + 1, r.x + r.w - 1):
		var y = r.y
		if dr.y == y and absi(dr.x - x) <= 1: continue
		if wall_busy.has((y + 1) * 1000 + x): continue
		put.call(x, y, false, (x + y) % 3 == 0, cnt)
	for y in range(r.y + 1, r.y + r.h - 1):
		var x = r.x
		if dr.x == x and absi(dr.y - y) <= 1: continue
		if wall_busy.has(y * 1000 + (x + 1)): continue
		put.call(x, y, true, (x + y) % 3 == 0, cnt)
	var pl = prefab("rec_plant")
	InteriorArt.refinish(pl, "rec_plant")
	pl.scale = Vector3.ONE * .8
	pl.position = Vector3(r.x + .4 - .4, 0, r.y + .4 - .4)
	live.add_child(pl)
	if r.type == Sim.Enteric.WING: _isolation_decor(r)

func _isolation_decor(room: Dictionary) -> void:
	var entry: Dictionary = sim.doorInner(room)
	var center := Vector3(float(entry.x) + .5, .009, float(entry.y) + .5)
	var guard := Node3D.new()
	live.add_child(guard)
	guard.position = center
	guard.rotation.y = float(room.side) * PI * .5
	var gold := Geo.mat(Color("#e6ba55"), .85)
	var ink := Geo.mat(Color("#465269"), .91)
	for i in 6:
		Geo.box(guard, Vector3(.88 / 6.0, .006, .15), gold if i % 2 == 0 else ink, Vector3((i - 2.5) * .88 / 6.0, 0.0, .22))
	var so := Vector3(room.x + room.w - 1.24, .008, room.y + 1.24)
	Geo.box(live, Vector3(.58, .011, .52), ink, so)
	Geo.box(live, Vector3(.45, .011, .38), gold, so + Vector3(0, .007, 0))

# ---------- merge ----------
func _plain(m: Material) -> bool:
	if not m is StandardMaterial3D: return false
	var s: StandardMaterial3D = m
	return s.albedo_texture == null and s.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and not s.emission_enabled \
		and s.cull_mode in [BaseMaterial3D.CULL_BACK, BaseMaterial3D.CULL_DISABLED] and s.shading_mode == BaseMaterial3D.SHADING_MODE_PER_PIXEL

# Plain surfaces used to merge per (roughness, metallic) pair, one StandardMaterial3D each: ~20 draws per room.
# vertex_pbr.gdshader reads both from UV2, so all of a room's plain surfaces share one material per cull mode.
static var _pbr_mats := {}
static func pbr_mat(double_sided: bool) -> ShaderMaterial:
	if not _pbr_mats.has(double_sided):
		var base: Shader = preload("res://shaders/vertex_pbr.gdshader")
		var sh := base
		if double_sided:
			sh = Shader.new()
			sh.code = base.code.replace("cull_back", "cull_disabled")
		var m := ShaderMaterial.new()
		m.shader = sh
		_pbr_mats[double_sided] = m
	return _pbr_mats[double_sided]

# Shadow casting of merged static surfaces: 0 = casts nothing (alpha blend, no depth), 1 = plain opaque
# geometry, drawn into the shadow map by one SHADOWS_ONLY proxy per layer chunk, 2 = shape depends on the
# material (alpha scissor, vertex displacement, front culling): keeps casting from its own visual mesh.
static var _shadow_kinds := {}
static var _vertex_write := RegEx.create_from_string("\\bVERTEX\\s*[-+*/]?=(?!=)")
static func shadow_kind(m: Material) -> int:
	if m is BaseMaterial3D:
		var b: BaseMaterial3D = m
		if b.no_depth_test or b.depth_draw_mode == BaseMaterial3D.DEPTH_DRAW_DISABLED: return 0
		match b.transparency:
			BaseMaterial3D.TRANSPARENCY_ALPHA: return 0
			BaseMaterial3D.TRANSPARENCY_DISABLED: pass
			_: return 2
		if b.cull_mode == BaseMaterial3D.CULL_FRONT or b.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED or b.grow \
			or b.heightmap_enabled or b.use_point_size: return 2
		return 1
	if m is ShaderMaterial and (m as ShaderMaterial).shader != null:
		var sh: Shader = (m as ShaderMaterial).shader
		var sid := sh.get_instance_id()
		if _shadow_kinds.has(sid): return _shadow_kinds[sid]
		var code := sh.code
		var k := 1
		if "ALPHA_SCISSOR" in code or "depth_prepass_alpha" in code or "cull_front" in code or _vertex_write.search(code) != null \
			or "skip_vertex_transform" in code or "world_vertex_coords" in code: k = 2
		elif "ALPHA" in code or "depth_draw_never" in code or "depth_test_disabled" in code: k = 0
		_shadow_kinds[sid] = k
		return k
	return 2

static func _double_sided(m: Material) -> bool:
	if m is BaseMaterial3D: return (m as BaseMaterial3D).cull_mode == BaseMaterial3D.CULL_DISABLED
	if m is ShaderMaterial and (m as ShaderMaterial).shader != null: return "cull_disabled" in (m as ShaderMaterial).shader.code
	return false

static var _proxy_mat: StandardMaterial3D
static func _shadow_proxy_mat() -> StandardMaterial3D:
	if _proxy_mat == null:
		_proxy_mat = StandardMaterial3D.new()
		_proxy_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return _proxy_mat

static var _src_cache := {}

static func _src_arrays(mesh: Mesh, si: int) -> Dictionary:
	var key := str(mesh.get_instance_id(), ":", si)
	var e = _src_cache.get(key)
	if e != null and e.ref.get_ref() != null: return e
	var st := SurfaceTool.new()
	st.create_from(mesh, si)
	st.deindex()
	var arr: Array = st.commit_to_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX] if arr[Mesh.ARRAY_VERTEX] is PackedVector3Array else PackedVector3Array()
	var cnt := v.size()
	var nn = arr[Mesh.ARRAY_NORMAL]
	var uu = arr[Mesh.ARRAY_TEX_UV]
	var cc = arr[Mesh.ARRAY_COLOR]
	var n: PackedVector3Array
	if nn is PackedVector3Array and nn.size() == cnt: n = nn
	else:
		n = PackedVector3Array(); n.resize(cnt); n.fill(Vector3.UP)
	var uv: PackedVector2Array
	if uu is PackedVector2Array and uu.size() == cnt: uv = uu
	else:
		uv = PackedVector2Array(); uv.resize(cnt)
	var c = cc if (cc is PackedColorArray and cc.size() == cnt) else null
	var ne := {"ref": weakref(mesh), "v": v, "n": n, "uv": uv, "c": c, "flip": null, "col": {}}
	_src_cache[key] = ne
	return ne

static func _flipped(e: Dictionary) -> Dictionary:
	if e.flip != null: return e.flip
	var v: PackedVector3Array = e.v.duplicate()
	var n: PackedVector3Array = e.n.duplicate()
	var uv: PackedVector2Array = e.uv.duplicate()
	var c = e.c.duplicate() if e.c != null else null
	for t in range(0, v.size() - 2, 3):
		var tv := v[t + 1]; v[t + 1] = v[t + 2]; v[t + 2] = tv
		var tn := n[t + 1]; n[t + 1] = n[t + 2]; n[t + 2] = tn
		var tu := uv[t + 1]; uv[t + 1] = uv[t + 2]; uv[t + 2] = tu
		if c != null:
			var tc: Color = c[t + 1]; c[t + 1] = c[t + 2]; c[t + 2] = tc
	e.flip = {"ref": e.ref, "v": v, "n": n, "uv": uv, "c": c, "flip": null, "col": {}}
	return e.flip

static func _colors(e: Dictionary, col: Color) -> PackedColorArray:
	var k := col.to_html(true)
	if e.col.has(k): return e.col[k]
	var out := PackedColorArray()
	if e.c != null:
		out = e.c.duplicate()
		if col != Color.WHITE:
			for i in out.size(): out[i] = out[i] * col
	else:
		out.resize(e.v.size()); out.fill(col)
	e.col[k] = out
	return out

func _merge() -> void:
	if _src_cache.size() > 4000:
		for ck in _src_cache.keys():
			if _src_cache[ck].ref.get_ref() == null: _src_cache.erase(ck)
	# freeze item pivots into plain transform markers (pivot nodes are freed by merging)
	for rid in items_nodes:
		for it in items_nodes[rid]:
			var mk = Node3D.new()
			dyn.add_child(mk)
			mk.global_transform = it.piv.global_transform
			if it.piv.has_meta("chair"): _own_body(it.piv, mk, Vector2i(int(it.t.x), int(it.t.y)))
			it.piv = mk
	var groups = {}
	var keep = []
	for mi in live.find_children("*", "MeshInstance3D", true, false):
		if mi.has_meta("keep"):
			keep.append(mi); continue
		if mi.mesh == null: continue
		var xf: Transform3D = mi.global_transform if mi.is_inside_tree() else _gx(mi)
		var nxf := Transform3D(xf.basis.inverse().transposed(), Vector3.ZERO)
		var flip = xf.basis.determinant() < 0
		var c = xf.origin
		var chunk = str(int(floor(c.x / CHUNK)), ":", int(floor(c.z / CHUNK)))
		for si in mi.mesh.get_surface_count():
			if mi.mesh is ArrayMesh and (mi.mesh as ArrayMesh).surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES: continue
			var m: Material = mi.get_active_material(si)
			if m == null: m = Geo.mat(Color(0.8, 0.8, 0.8))
			var plain = _plain(m)
			var gm: Material = m
			var col = Color.WHITE
			var rm := Vector2.ZERO
			if plain:
				var s: StandardMaterial3D = m
				col = s.albedo_color
				rm = Vector2(snappedf(s.roughness, .05), snappedf(s.metallic, .1))
				gm = pbr_mat(s.cull_mode == BaseMaterial3D.CULL_DISABLED)
			var casts: int = shadow_kind(m) if mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON else (2 if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF else 0)
			var shadow: bool = casts == 2
			var key = str(gm.get_instance_id(), "|", chunk, "|", casts)   # casts 0 and 1 apart: 1 casts until its proxy lands
			if not groups.has(key): groups[key] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "uv": PackedVector2Array(), "c": PackedColorArray(), "m": gm, "shadow": shadow, "interim": false, "uv2": PackedVector2Array() if plain else null}
			var G = groups[key]
			var e := _src_arrays(mi.mesh, si)
			if flip: e = _flipped(e)
			if e.v.size() == 0: continue
			var wv: PackedVector3Array = xf * e.v
			var wn: PackedVector3Array = nxf * e.n
			G.v.append_array(wv)
			G.n.append_array(wn)
			G.uv.append_array(e.uv)
			if casts == 1:
				_shadow_add(chunk, wv, wn, _double_sided(m))
				G.interim = true
			G.c.append_array(_colors(e, col))
			if G.uv2 != null:
				var fill := PackedVector2Array()
				fill.resize(e.v.size())
				fill.fill(rm)
				G.uv2.append_array(fill)
	for k in groups:
		var G = groups[k]
		var vis := _add_mesh(root, G.v, G.n, G.c, G.uv, G.m, G.shadow or G.interim, G.uv2)
		if vis != null and G.interim and not G.shadow: vis.set_meta("interim_cast", true)   # until the proxy lands
	# re-parent kept dynamic parts to dyn with their world transform
	for mi in keep:
		var xf = mi.global_transform if mi.is_inside_tree() else _gx(mi)
		mi.get_parent().remove_child(mi)
		dyn.add_child(mi)
		mi.global_transform = xf
		mi.set_meta("base_xf", xf)

# Static shadow casters of this layer: key (12 m chunk, or "walls") -> [[v, n, double_sided], ...] in world space.
# _build_shadow_proxies turns them into SHADOWS_ONLY meshes under root, so RoomStage scaling moves the shadow too.
# Only references are kept here (the arrays are not changed afterwards); the worker concatenates them.
var _shadow_v := {}

func _shadow_add(key: String, v: PackedVector3Array, n: PackedVector3Array, double_sided: bool) -> void:
	if v.is_empty(): return
	if not _shadow_v.has(key): _shadow_v[key] = []
	_shadow_v[key].append([v, n, double_sided])

func _build_shadow_proxies() -> void:
	var keys := _shadow_v.keys()
	if keys.size() > 1 and keys.size() <= 4:   # a room or an item: one shadow draw for the whole layer
		var all := []
		for k in keys: all.append_array(_shadow_v[k])
		_shadow_v = {"layer": all}
	# Building a proxy mesh costs ~0.1 ms per 1 000 vertices (≈0.4 s for a whole level), so it runs off the main
	# thread: the jobs are queued and started together after the build (poll_shadow_proxies), on one worker, so
	# the build itself does not share the CPU with them. Until a layer's proxies land, its visual meshes cast as before.
	if _shadow_v.is_empty(): return
	var root_id := root.get_instance_id()
	_proxy_pending[root_id] = int(_proxy_pending.get(root_id, 0)) + _shadow_v.size()
	for k in _shadow_v:
		var smi := MeshInstance3D.new()
		smi.name = "ShadowProxy"
		smi.material_override = _shadow_proxy_mat()
		smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		root.add_child(smi)
		var job := {"parts": _shadow_v[k], "mesh": null, "smi": smi.get_instance_id(), "root": root_id}
		if _proxy_threads(): _proxy_queue.append(job)
		else:
			_proxy_task(job)
			_proxy_land(job)
	_shadow_v = {}

static var _proxy_queue: Array = []     # jobs of the current build, not started yet
static var _proxy_batches: Array = []   # [{task, jobs}] running on the WorkerThreadPool
static var _proxy_pending := {}         # layer root instance id -> proxies still to land
static var _threads := -1

# Meshes are created on a worker thread, as threaded resource loading does: checked on Windows with Vulkan (Mobile)
# and OpenGL 3 (Compatibility, the Android fallback). The headless dummy renderer's mesh storage is not thread-safe
# (RID errors under load), and it casts no shadows anyway, so there the proxies are built at once.
static func _proxy_threads() -> bool:
	if _threads < 0: _threads = 0 if DisplayServer.get_name() == "headless" else 1   # --headless runs the dummy renderer
	return _threads == 1

static func _proxy_batch(jobs: Array) -> void:
	for job in jobs: _proxy_task(job)

# worker thread: only builds the resource (allowed off the main thread, like threaded resource loading)
static func _proxy_task(job: Dictionary) -> void:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	for p in job.parts:
		v.append_array(p[0])
		n.append_array(p[1])
		if p[2]: _append_reversed(v, n, p[0], p[1])
	var sa := []; sa.resize(Mesh.ARRAY_MAX)
	sa[Mesh.ARRAY_VERTEX] = v; sa[Mesh.ARRAY_NORMAL] = n
	# not welded: SurfaceTool.index() saves ~57% of the vertices but costs about twice the build time
	var sm := ArrayMesh.new()
	sm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sa, [], {}, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
	job.mesh = sm

# main thread, every view sync: start the queued jobs, attach finished proxies (wait = block until all are done)
static func poll_shadow_proxies(wait := false) -> void:
	if not _proxy_queue.is_empty():
		var jobs := _proxy_queue
		_proxy_queue = []
		_proxy_batches.append({"task": WorkerThreadPool.add_task(_proxy_batch.bind(jobs), false, "shadow proxies"), "jobs": jobs})
	if _proxy_batches.is_empty(): return
	var left: Array = []
	for b in _proxy_batches:
		if not wait and not WorkerThreadPool.is_task_completed(b.task):
			left.append(b); continue
		WorkerThreadPool.wait_for_task_completion(b.task)
		for job in b.jobs: _proxy_land(job)
	_proxy_batches = left

# when a layer has all its proxies, its visuals stop casting
static func _proxy_land(job: Dictionary) -> void:
	var smi = instance_from_id(job.smi)
	if is_instance_valid(smi): smi.mesh = job.mesh
	var rid: int = job.root
	var n: int = int(_proxy_pending.get(rid, 1)) - 1
	if n > 0:
		_proxy_pending[rid] = n
		return
	_proxy_pending.erase(rid)
	var layer_root = instance_from_id(rid)
	if not is_instance_valid(layer_root): return
	for c in layer_root.get_children():
		if c is GeometryInstance3D and c.has_meta("interim_cast"):
			c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			c.remove_meta("interim_cast")

# back faces of a double-sided surface, so the single back-culled proxy also casts from them
static func _append_reversed(out_v: PackedVector3Array, out_n: PackedVector3Array, v: PackedVector3Array, n: PackedVector3Array) -> void:
	var cnt := v.size() - v.size() % 3
	var rv := PackedVector3Array(); rv.resize(cnt)
	var rn := PackedVector3Array(); rn.resize(cnt)
	for t in range(0, cnt, 3):
		rv[t] = v[t]; rv[t + 1] = v[t + 2]; rv[t + 2] = v[t + 1]
		rn[t] = -n[t]; rn[t + 1] = -n[t + 2]; rn[t + 2] = -n[t + 1]
	out_v.append_array(rv)
	out_n.append_array(rn)

func _gx(n: Node3D) -> Transform3D:
	var t = n.transform
	var p = n.get_parent()
	while p is Node3D:
		t = p.transform * t
		p = p.get_parent()
	return t
