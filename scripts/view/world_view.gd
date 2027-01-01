# 3D world built from the sim state: floors, walls (cutaway on the camera side), doors, furniture, corridor items,
# litter, characters. Static parts are merged per material (few draw calls); rebuilt only when the layout changes.
class_name WorldView
extends Node3D

const AmbulanceView = preload("res://scripts/view/ambulance_view.gd")
const StreetLifeView = preload("res://scripts/view/street_life.gd")

const WALL_H := 2.3
const WALL_LOW := 0.38
const WALL_T := 0.22

var sim
var static_root: Node3D
var dyn_root: Node3D
var geometry_root: Node3D
var fixtures_root: Node3D
var chars_root: Node3D
var doors = {}          # room id -> {leaf: Node3D, side}
var puppets = {}        # entity id -> CharPuppet (hidden ones are pooled off-screen, see _sync_one)
var puppet_keep_ms := 20000
var sig = ""
var _structure_sig := ""
var mats = {}
var litter_mm: MultiMeshInstance3D
var vomit_mm: MultiMeshInstance3D
var vomit2_mm: MultiMeshInstance3D
var poo_mm: MultiMeshInstance3D
var dirty_fx = {}
var cup_mm: MultiMeshInstance3D
var paper_mm: MultiMeshInstance3D
var _lit_seen = {}
var _lit_init = false
var _lit_sig = ""
var _was_mopping := false
var _lit_pushed := {}
var _lit_spin := {}
var _fx = []
var cam: Camera3D
var plates = {}     # room id -> its name
var machine_fx = {}
var wb: WorldBuild
const RoomStage = preload("res://scripts/view/room_stage_fx.gd")
var _room_fx_pending := {}
var _room_fx := {}
var _lamp_budget := 0
var _lamp_level := 1.0
var _lamp_focus := Vector3.INF
var _lamp_zoom := 0.0
var ambulance_view: Node3D
const Bedside = preload("res://scripts/view/bedside.gd")
var bedside := Bedside.new()
var street_life: Node3D
var patient_marker: MeshInstance3D
var door_marker: MeshInstance3D
var claw_marker: MeshInstance3D
var claw_id := -1
var claw_pos := Vector3.INF
var marked_patient := -1
var marked_room := -1
var marker_until := 0
var heatmap_mode := ""
var heatmap_mm: MultiMeshInstance3D
var _heat_t := 0.0
var _wear_t := 0.0
var wear_beacons := {}
var repair_nodes := {}
var ruin_nodes := {}
var ghost_nodes := {}
var tryst_node: Node3D
var projectiles: Array = []
static var _wear_mesh: SphereMesh
static var _wear_smoke_mat: StandardMaterial3D
static var _wear_spark_mat: StandardMaterial3D
static var _ghost_body_mesh: SphereMesh
static var _ghost_tail_mesh: CylinderMesh
static var _ghost_eye_mesh: SphereMesh
static var _ghost_mat: StandardMaterial3D
static var _ghost_eye_mat: StandardMaterial3D

func _exit_tree() -> void:
	# land the shadow proxies still building, so none of their meshes outlives the RenderingServer (quit right after a rebuild)
	WorldBuild.poll_shadow_proxies(true)

func _ready() -> void:
	static_root = Node3D.new(); static_root.name = "Static"; add_child(static_root)
	dyn_root = Node3D.new(); dyn_root.name = "Dyn"; add_child(dyn_root)
	geometry_root = Node3D.new(); geometry_root.name = "Geometry"; static_root.add_child(geometry_root)
	fixtures_root = Node3D.new(); fixtures_root.name = "Fixtures"; dyn_root.add_child(fixtures_root)
	chars_root = Node3D.new(); chars_root.name = "Chars"; add_child(chars_root)
	ambulance_view = AmbulanceView.new()
	bedside.view = self
	add_child(ambulance_view)
	street_life = StreetLifeView.new()
	add_child(street_life)
	patient_marker = _make_marker(.27, .37, Color("#7fe6ff"))
	door_marker = _make_marker(.37, .50, Color("#ffd46e"))
	claw_marker = _make_marker(.34, .48, Color("#52f2cf"))
	_mats()
	# 0.9.9: litter is a mix of sweet wrappers, paper cups and crumpled paper; vomit is a wet splat with chunks
	litter_mm = _mk_mm(Color.WHITE, Vector3(0.13, 0.008, 0.09), true)
	var cm = CylinderMesh.new(); cm.top_radius = 0.038; cm.bottom_radius = 0.03; cm.height = 0.1; cm.radial_segments = 10; cm.rings = 1
	cup_mm = _mk_mm(Color("#dfd0b8"), Vector3.ONE, false, cm)
	var sm = SphereMesh.new(); sm.radius = 0.045; sm.height = 0.07; sm.radial_segments = 7; sm.rings = 4
	paper_mm = _mk_mm(Color("#d8c7ad"), Vector3.ONE, false, sm)
	var vm = CylinderMesh.new(); vm.top_radius = 0.19; vm.bottom_radius = 0.2; vm.height = 0.005; vm.radial_segments = 14; vm.rings = 1
	vomit_mm = _mk_mm(Color(0.5, 0.5, 0.2), Vector3.ONE, false, vm)
	vomit_mm.material_override.roughness = 0.15
	var bm2 = SphereMesh.new(); bm2.radius = 0.055; bm2.height = 0.022; bm2.radial_segments = 8; bm2.rings = 3
	vomit2_mm = _mk_mm(Color(0.58, 0.44, 0.2), Vector3.ONE, false, bm2)
	vomit2_mm.material_override.roughness = 0.2
	var pm = CylinderMesh.new(); pm.top_radius = 0.17; pm.bottom_radius = 0.18; pm.height = 0.005; pm.radial_segments = 12; pm.rings = 1
	poo_mm = _mk_mm(Color(0.36, 0.22, 0.1), Vector3.ONE, false, pm)
	poo_mm.material_override.roughness = 0.25
	var hm_plane := PlaneMesh.new(); hm_plane.size = Vector2(0.90, 0.90)
	heatmap_mm = _mk_mm(Color.WHITE, Vector3.ONE, true, hm_plane)
	var hm_mat: StandardMaterial3D = heatmap_mm.material_override
	hm_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hm_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hm_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	heatmap_mm.visible = false

func _mk_mm(col: Color, size: Vector3, colors := false, mesh: Mesh = null) -> MultiMeshInstance3D:
	var mmi = MultiMeshInstance3D.new()
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colors
	if mesh == null:
		var bm = BoxMesh.new(); bm.size = size
		mesh = bm
	mm.mesh = mesh
	mmi.multimesh = mm
	mmi.material_override = Geo.mat(col, 0.8)
	if colors: mmi.material_override.vertex_color_use_as_albedo = true
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mmi

func _mats() -> void:
	var fl = ShaderMaterial.new(); fl.shader = load("res://shaders/floor.gdshader")
	fl.set_shader_parameter("tile", 1.0)
	mats.floor = fl
	mats.grass = WorldBuild.grass_mat()
	var pw = ShaderMaterial.new(); pw.shader = load("res://shaders/paint.gdshader")
	pw.set_shader_parameter("col", Vector3(0.87, 0.80, 0.70))
	mats.wall = pw
	mats.wall_top = Geo.mat(Color("#8c6d4e"), 0.62)
	mats.skirt = Geo.mat(Color("#6e5038"), 0.56)
	mats.door = Geo.mat(Color("#a6784e"), 0.54)
	mats.frame = Geo.mat(Color("#9c8366"), 0.48, 0.22)
	mats.lot = Geo.mat(Color(1.0, 0.88, 0.45, 0.22), 0.9)
	mats.lot.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mats.hole = Geo.mat(Color(0.25, 0.35, 0.22), 0.95)
	mats.outer = Geo.mat(Color(0.72, 0.66, 0.58), 0.8)

func structure_sig() -> String:
	var S: Dictionary = sim.S
	var cq: int = int(cam.quarter) if cam != null and "quarter" in cam else 0
	var b_id: String = str(ClinicBiomes.for_sim(sim).get("id", "meadow"))
	var w_id: String = ClinicBiomes.active_weather(sim)
	var s = str(S.lv, ":", S.w, "x", S.h, ":q", cq, ":b", b_id, ":", w_id, ":hn:", S.get("hosp_name", ""), ":")
	for r in S.rooms:
		var it_sig: String = ""
		var items_r: Array = r.get("it", [])
		for it_e in items_r:
			if it_e is Dictionary and bool(it_e.get("custom", false)):
				it_sig += "+%s@%d,%d,%d" % [str(it_e.get("k", "")), int(it_e.x), int(it_e.y), int(it_e.get("dir", 1))]
		s += str(r.id, ":", r.x, ",", r.y, ":", r.w, ",", r.h, ":", r.side, ":", int(r.get("tier", 0)), ":", r.get("paint", ""), ":", items_r.size(), it_sig, ";")
	for l in S.get("lots", []): s += ("1" if l.own else "0")
	return s

func sync(gdt: float) -> void:
	WorldBuild.poll_shadow_proxies()
	if sim == null or sim.S.is_empty(): return
	var buildings := structure_sig()
	var ns := buildings
	for i in sim.S.items: ns += str(":", i.type, ",", i.x, ",", i.y, ",", i.get("dir"))
	if ns != sig:
		sig = ns
		rebuild(buildings != _structure_sig)
		_structure_sig = buildings
		_tiles = {}
		_nav_grid = null
	_start_room_fx()
	_sync_interior_lamps()
	_sync_doors(gdt)
	_sync_dirty_wc(gdt)
	ambulance_view.move(sim, gdt, self)
	bedside.sync(sim, gdt)
	_sync_chars(gdt)
	_sync_ground_blobs()
	_sync_litter(gdt)
	_sync_heatmap(gdt)
	_sync_machine_wear(gdt)
	_sync_ruins(gdt)
	_sync_ghosts(gdt)
	_sync_tryst_scene(gdt)
	_tick_projectiles(maxf(gdt, 0.016))
	ambulance_view.sync(sim, gdt, self)
	if street_life: street_life.sync(sim, gdt, ambulance_view.van_x())
	_sync_markers()
	if gdt > 0.0: _anim_rooms(gdt)
	_tick_emotes(gdt)
	_sync_labels()

# Graphics "low" has no sun shadows: a soft round blob under every visible character keeps it on the floor.
# One MultiMesh for all of them (one draw call); it fades out as the body rises (beds, carried patients).
const GROUND_BLOB := preload("res://shaders/ground_blob.gdshader")
var ground_blobs := false
var _blob_mmi: MultiMeshInstance3D
func set_ground_blobs(on: bool) -> void:
	ground_blobs = on
	if _blob_mmi: _blob_mmi.visible = on

func _sync_ground_blobs() -> void:
	if not ground_blobs: return
	if _blob_mmi == null:
		var plane := PlaneMesh.new()
		plane.size = Vector2.ONE
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = plane
		_blob_mmi = MultiMeshInstance3D.new()
		_blob_mmi.name = "GroundBlobs"
		_blob_mmi.multimesh = mm
		_blob_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := ShaderMaterial.new()
		m.shader = GROUND_BLOB
		_blob_mmi.material_override = m
		add_child(_blob_mmi)
	var mm: MultiMesh = _blob_mmi.multimesh
	if mm.instance_count < puppets.size():
		mm.instance_count = puppets.size() + 16
	var n := 0
	for id in puppets:
		var pp = puppets[id]
		if not pp.visible: continue
		var p: Vector3 = pp.global_position
		# lying on a bed, hops and jumps lift the model inside the puppet, not the puppet itself
		var lift: float = p.y + (pp.model.position.y if pp.model else 0.0)
		var k := clampf(1.0 - lift / 0.45, 0.0, 1.0) * (1.0 - clampf(float(pp.lie_k), 0.0, 1.0))
		if k <= 0.0: continue
		var size: float = 0.8 * (pp.model.scale.x if pp.model else 1.0)
		mm.set_instance_transform(n, Transform3D(Basis.from_scale(Vector3(size, 1.0, size)), Vector3(p.x, 0.008, p.z)))   # above the wayfinding marks (0.004)
		mm.set_instance_custom_data(n, Color(0.55 * k, 0.0, 0.0, 0.0))
		n += 1
	mm.visible_instance_count = n

func set_interior_light_budget(count: int) -> void:
	_lamp_budget = count
	_lamp_focus = Vector3.INF
	_sync_interior_lamps()

func set_lamp_level(level: float) -> void:
	if level == _lamp_level: return
	_lamp_level = level
	_lamp_focus = Vector3.INF
	_sync_interior_lamps()

func _sync_interior_lamps() -> void:
	if wb == null or wb.interior_lights.is_empty() or cam == null: return
	var point: Vector3 = cam.get_focus()
	if _lamp_focus.distance_squared_to(point) < 1.0 and absf(_lamp_zoom - cam.size) < 2.0: return
	_lamp_focus = point
	_lamp_zoom = cam.size
	var lamps := wb.interior_lights.duplicate()
	lamps.sort_custom(func(a: SpotLight3D, b: SpotLight3D): return a.position.distance_squared_to(point) < b.position.distance_squared_to(point))
	for i in lamps.size():
		var lamp: SpotLight3D = lamps[i]
		if not lamp.has_meta("full"): lamp.set_meta("full", lamp.light_energy)
		lamp.light_energy = float(lamp.get_meta("full")) * _lamp_level
		lamp.visible = _lamp_level > 0.0 and i < _lamp_budget and lamp.position.distance_squared_to(point) < pow(cam.size + 6.0, 2)

func reset_level() -> void:
	_room_fx_pending.clear()
	for fx in _room_fx.values():
		if is_instance_valid(fx): fx.finish()
	_room_fx.clear()
	# Another save can reuse the same IDs for completely different people and rooms.
	for p in puppets.values(): p.queue_free()
	puppets.clear()
	_queue_prewarm()
	if ambulance_view: ambulance_view.clear_stretchers()
	bedside.clear()
	for em in emotes:
		if is_instance_valid(em.n): em.n.queue_free()
	emotes.clear()
	room_k.clear()
	room_kk.clear()
	anim_t = 0.0
	_lit_seen.clear()
	_lit_pushed.clear()
	_lit_spin.clear()
	_was_mopping = false
	_lit_init = false
	_lit_sig = ""
	for d_map in [wear_beacons, repair_nodes, ruin_nodes]:
		for dn in d_map.values():
			if is_instance_valid(dn): dn.queue_free()
		d_map.clear()
	marked_patient = -1
	marked_room = -1
	if street_life and street_life.has_method("reset"): street_life.reset()
	if wb: wb.clear_layout()
	_structure_sig = ""
	sig = ""

func stage_room(id: int, upgrade: bool) -> void:
	_room_fx_pending[id] = upgrade

func _start_room_fx() -> void:
	for id in _room_fx_pending:
		var room = sim.room_by_id(id)
		if not room: continue
		var old = _room_fx.get(id)
		if is_instance_valid(old): old.finish()
		var layers: Array[Node3D] = []
		for post in sim.v25Group(room): layers.append_array(wb.room_layers(int(post.id)))
		if layers.is_empty(): layers = wb.room_layers(id)
		var fx := RoomStage.new()
		add_child(fx)
		fx.prepare(room, layers, _room_fx_pending[id])
		_room_fx[id] = fx
		fx.tree_exited.connect(func():
			if _room_fx.get(id) == fx: _room_fx.erase(id))
	_room_fx_pending.clear()

func _make_marker(inner: float, outer: float, color: Color) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 20
	mesh.ring_segments = 8
	var material := Geo.mat(color)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var marker := Geo.mi(self, mesh, material, Vector3.ZERO, 0.0, false)
	marker.hide()
	return marker

func mark_patient(id: int) -> void:
	marked_patient = id
	var p = sim.pat_by_id(id)
	if p:
		var r = sim.room_by_id(p.room)
		if not r: r = sim.first_room(p.need)
		marked_room = int(r.id) if r else -1
	marker_until = Time.get_ticks_msec() + 4500

func mark_room(id: int) -> void:
	marked_room = id
	marker_until = Time.get_ticks_msec() + 4500

func _sync_markers() -> void:
	var active := Time.get_ticks_msec() < marker_until
	var patient: CharPuppet = puppets.get(marked_patient) if active else null
	patient_marker.visible = patient != null and patient.visible
	if patient_marker.visible:
		patient_marker.position = Vector3(patient.position.x, .03, patient.position.z)
	var room = sim.room_by_id(marked_room) if active else null
	door_marker.visible = room != null
	var door = sim.doorOut(room) if room else null
	if door:
		door_marker.position = Vector3(float(door.x) + .5, .03, float(door.y) + .5)
	claw_marker.visible = claw_id >= 0 and claw_pos.is_finite()
	if claw_marker.visible:
		claw_marker.position = Vector3(claw_pos.x, 0.035, claw_pos.z)
		var cp_c: CharPuppet = puppets.get(claw_id)
		if cp_c != null:
			cp_c.visible = true
			cp_c.position = Vector3(claw_pos.x, 0.52, claw_pos.z)

# tile -> room furniture item (for view-side "don't walk through furniture" and seat approach)
var _tiles = {}
var _tiles_n = -1
var _nav_grid: AStarGrid2D
var _nav_inside: AStarGrid2D   # the same without the apron
# 0.9.9: tiles a body may not stand in or cross (walls, holes, solid furniture, chairs). Seats are entered via vs.
func nav_blocked(x: int, y: int) -> bool:
	# Memoised per tile: the raw test walks every room (sim.roomAt) and puppets ask it dozens of
	# times a frame (line-of-sight rays, separation). The memo lives exactly as long as the
	# item table: a new _tiles dictionary (sig change, room/item count change, a load) drops it.
	# The apron rows below the map read S.ent and stay live.
	var w: int = sim.S.w
	var h: int = sim.S.h
	if x < 0 or y < 0 or x >= w or y >= h: return _nav_blocked_raw(x, y)
	item_at_tile(x, y)   # rebuilds _tiles first if the room/item counts moved
	if not is_same(_blocked_src, _tiles) or _blocked.size() != w * h:
		_blocked_src = _tiles
		_blocked = PackedByteArray()
		_blocked.resize(w * h)   # zero = not asked yet
	var i := y * w + x
	var c: int = _blocked[i]
	if c != 0: return c == 2
	var b := _nav_blocked_raw(x, y)
	_blocked[i] = 2 if b else 1
	return b

var _blocked := PackedByteArray()   # per tile: 0 unknown, 1 free, 2 blocked
var _blocked_src = null             # the _tiles dictionary the memo belongs to
func _nav_blocked_raw(x: int, y: int) -> bool:
	# The 3D reception overflow group can stand on the apron just outside the map.
	if y >= sim.S.h and y < sim.S.h + 2 and x >= 0 and x < sim.S.w:
		var from_entry := absi(x - int(sim.S.ent.x))
		if from_entry <= 7 and from_entry != 2 and sim.walk0(x, sim.S.h - 1): return false
	if not sim.walk0(x, y): return true
	var it = item_at_tile(x, y)
	if it == null: return false
	var k = str(it.k)
	if k == "plant" or k == "noticeboard": return false
	return not it.get("soft") or k in CharPuppet.CHAIRS

# Tiles a figure can walk to from the entrance, over the same grid as nav_tiles. Lives as long as the nav_blocked memo.
var _open := PackedByteArray()
var _open_src = null
func nav_open(x: int, y: int) -> bool:
	var w: int = sim.S.w
	var rows: int = int(sim.S.h) + 2
	if x < 0 or y < 0 or x >= w or y >= rows: return false
	item_at_tile(x, y)   # rebuilds _tiles first if the room/item counts moved
	if not is_same(_open_src, _tiles) or _open.size() != w * rows:
		_open_src = _tiles
		_open = PackedByteArray()
		_open.resize(w * rows)
		var q := PackedInt32Array([int(sim.S.ent.y) * w + int(sim.S.ent.x)])
		_open[q[0]] = 1
		var i := 0
		while i < q.size():
			var c := q[i]
			i += 1
			for o in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
				var nx: int = c % w + o.x
				var ny: int = c / w + o.y
				if nx < 0 or ny < 0 or nx >= w or ny >= rows: continue
				var n := ny * w + nx
				if _open[n] or nav_blocked(nx, ny): continue
				_open[n] = 1
				q.append(n)
	return _open[y * w + x] == 1

func nav_tiles(start: Vector2i, goal: Vector2i, keep_off := Vector2i.MIN) -> Array[Vector2i]:
	if _nav_grid == null:
		_nav_grid = _new_grid(int(sim.S.h) + 2)
		_nav_inside = _new_grid(int(sim.S.h))
	# The apron before the entrance is on the grid for those who wait there, but the front wall is between it and the hall:
	# whoever walks from one place inside to another does not go round by the street.
	var grid: AStarGrid2D = _nav_inside if start.y < int(sim.S.h) and goal.y < int(sim.S.h) else _nav_grid
	if not grid.region.has_point(start) or not grid.region.has_point(goal): return []
	# A model can start on its seat tile after loading or just standing up.
	# Allow exiting that tile without making it passable to anyone else.
	var was_solid := grid.is_point_solid(start)
	if was_solid: grid.set_point_solid(start, false)
	var shut := keep_off != start and grid.region.has_point(keep_off) and not grid.is_point_solid(keep_off)
	if shut: grid.set_point_solid(keep_off)
	var path := grid.get_id_path(start, goal)
	if shut: grid.set_point_solid(keep_off, false)
	if was_solid: grid.set_point_solid(start)
	return path

func _new_grid(rows: int) -> AStarGrid2D:
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(0, 0, sim.S.w, rows)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	grid.update()
	for y in rows:
		for x in grid.region.size.x:
			if nav_blocked(x, y): grid.set_point_solid(Vector2i(x, y))
	return grid

func item_at_tile(x: int, y: int):
	var tn = sim.S.rooms.size() * 100000 + sim.S.items.size()
	if _tiles.is_empty() or _tiles_n != tn:
		_tiles = {"_": true}; _tiles_n = tn
		for r in sim.S.rooms:
			for t in r.get("it", []):
				var fp = t.get("fp") if t.get("fp") else sim.fpOf(t.k)
				for tt in sim.tilesOf(t.x, t.y, fp): _tiles[tt[1] * 10000 + tt[0]] = t
		# 0.9.6: corridor items too (benches, bins, vending...) so walkers never step up onto a bench seat
		for i in sim.S.items:
			var fp2 = i.get("fp") if i.get("fp") != null else sim.fpOf(i.type)
			var w = {"k": str(i.type), "soft": false, "corr": true}
			for tt in sim.tilesOf(i.x, i.y, fp2): _tiles[tt[1] * 10000 + tt[0]] = w
	return _tiles.get(y * 10000 + x)

func rebuild(structure_changed: bool) -> void:
	if wb == null:
		wb = WorldBuild.new()
		WorldBuild.drawn.clear()
	wb.cam_quarter = int(cam.quarter) if cam != null and "quarter" in cam else 0
	wb.build(sim, geometry_root, fixtures_root)
	_stage.clear()
	if not structure_changed: return
	for c in dyn_root.get_children():
		if c != fixtures_root:
			c.hide()
			c.queue_free()
	doors.clear(); plates.clear(); machine_fx.clear()
	dirty_fx.clear(); _fx.clear(); ghost_nodes.clear(); projectiles.clear()
	tryst_node = null
	var S: Dictionary = sim.S
	var H: int = S.h
	_lamp_focus = Vector3.INF
	var lot_curb_mat := Geo.mat(Color("#c99d52"), 0.55, 0.12)
	var lot_post_mat := Geo.mat(Color("#2d5e59"), 0.52, 0.15)
	var lots_list: Array = S.get("lots", [])
	for li in lots_list.size():
		var l: Dictionary = lots_list[li]
		if not l.own:
			var lx: float = float(l.x)
			var ly: float = float(l.y)
			var lw: float = float(l.w)
			var lh: float = float(l.h)
			_flat(dyn_root, Rect2(lx, ly, lw, lh), mats.lot, 0.014)
			Geo.box(dyn_root, Vector3(lw - 0.12, 0.14, 0.10), lot_curb_mat, Vector3(lx + lw * 0.5, 0.07, ly + 0.08), 0.02, false)
			Geo.box(dyn_root, Vector3(lw - 0.12, 0.14, 0.10), lot_curb_mat, Vector3(lx + lw * 0.5, 0.07, ly + lh - 0.08), 0.02, false)
			Geo.box(dyn_root, Vector3(0.10, 0.14, lh - 0.12), lot_curb_mat, Vector3(lx + 0.08, 0.07, ly + lh * 0.5), 0.02, false)
			Geo.box(dyn_root, Vector3(0.10, 0.14, lh - 0.12), lot_curb_mat, Vector3(lx + lw - 0.08, 0.07, ly + lh * 0.5), 0.02, false)
			Geo.cyl(dyn_root, 0.06, 0.07, 0.58, lot_post_mat, Vector3(lx + lw * 0.5, 0.29, ly + lh * 0.5), 10)
			var lab = Label3D.new()
			lab.font = UIKit.font_800
			lab.text = "🏗 " + sim.lotTitle(li) + "\n$" + str(int(l.price)) + " · " + str(int(l.w * l.h)) + " кл."
			lab.font_size = 44; lab.pixel_size = 0.0085; lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			lab.modulate = Color("#fff3cf"); lab.outline_size = 10; lab.outline_modulate = Color("#1b3532")
			lab.position = Vector3(lx + lw * 0.5, 0.92, ly + lh * 0.5)
			dyn_root.add_child(lab)
	for r in S.rooms:
		if r.type == "lab": _lab_stool(r)     # every place of a big lab has its own patient sitting at it
		if r.get("par"): continue
		var room_data: Dictionary = sim.drm(r.type)
		var tier := int(r.get("tier", 0))
		plates[r.id] = WorldBuild.InteriorArt.room_plate(dyn_root, r.type, room_data.name, wb.zone_color(r.type), tier)
	_plates_for = Vector3.INF
	WorldBuild.InteriorArt.entry_sign(dyn_root, Vector3(S.ent.x + 4.8, -.11, H + 0.82), Wave3Systems.hospital_name(sim))

func _lab_stool(r) -> void:
	var sp = sim.spotPatient(r)
	var yw = CharPuppet.dir_yaw(sp.get("dir"))
	var f = Vector3(sin(yw), 0, cos(yw))
	var c = Vector3(float(sp.x) + .5, 0, float(sp.y) + .5) - f * 0.14
	var n = Node3D.new(); n.position = c
	n.set_meta("lab_stool", true)
	var mt = Geo.mat(Color(0.25, 0.27, 0.3), 0.4, 0.5)
	var seat = Geo.mat(Color(0.2, 0.45, 0.75), 0.55)
	var cy = CylinderMesh.new(); cy.top_radius = .19; cy.bottom_radius = .19; cy.height = .06; cy.radial_segments = 16
	Geo.mi(n, cy, seat, Vector3(0, .47, 0), 0.0)
	var lg = CylinderMesh.new(); lg.top_radius = .03; lg.bottom_radius = .03; lg.height = .44; lg.radial_segments = 8
	Geo.mi(n, lg, mt, Vector3(0, .23, 0), 0.0)
	var bs = CylinderMesh.new(); bs.top_radius = .17; bs.bottom_radius = .2; bs.height = .03; bs.radial_segments = 16
	Geo.mi(n, bs, mt, Vector3(0, .015, 0), 0.0)
	dyn_root.add_child(n)
	# a pad for the arm at the edge of the counter, and beside it the rack for the tubes with blood
	var right := Vector3(-f.z, 0, f.x) * CharPuppet.lab_side(self, sp)
	var P: Vector3 = c + f * .14
	var table := Node3D.new()
	table.position = P + f * .435 + right * .145
	table.rotation.y = yw
	dyn_root.add_child(table)
	Geo.box(table, Vector3(.17, .055, .53), Geo.mat(Color("#3b6f95"), .7), Vector3(0, .922, 0), .024)
	Geo.box(table, Vector3(.05, .05, .40), mt, Vector3(0, .875, .10), .01)
	var rack := Node3D.new()
	rack.position = P + f * .87 + right * .47 + Vector3(0, .925, 0)
	rack.rotation.y = yw
	dyn_root.add_child(rack)
	var wood := Geo.mat(Color("#e9e3d2"), .6)
	Geo.box(rack, Vector3(.24, .012, .06), wood, Vector3(0, .008, 0), .003)
	Geo.box(rack, Vector3(.24, .010, .06), wood, Vector3(0, .055, 0), .003)
	for x in [-.115, .115]: Geo.box(rack, Vector3(.012, .062, .06), wood, Vector3(x, .031, 0), .003)
	var tubes: Array[Node3D] = []
	for i in 4:
		var one := CharPuppet.blood_tube()
		one.position = Vector3(-.075 + i * .05, .014, 0)
		rack.add_child(one)
		one.visible = i < 1
		tubes.append(one)
	_racks[r.id] = {"node": rack, "tubes": tubes, "last": null}

var _racks := {}            # lab id -> the rack on its counter, its tubes and whose blood was put there last
# where the next tube goes, INF if there is no rack
func rack_slot(id) -> Vector3:
	var rack = _racks.get(id)
	if rack == null or not is_instance_valid(rack.node): return Vector3.INF
	for one: Node3D in rack.tubes:
		if not one.visible: return one.global_position
	for one: Node3D in rack.tubes: one.visible = false     # full: they went to the analyser
	return rack.tubes[0].global_position

func rack_put(id, who) -> void:
	var rack = _racks.get(id)
	if rack == null or not is_instance_valid(rack.node) or rack.last == who: return
	rack.last = who
	for one: Node3D in rack.tubes:
		if one.visible: continue
		one.visible = true
		return

# The line of light of a scanner lies on whoever goes under it: a decal at the mouth of the ring, on while it scans.
var _scan_lines := {}
func scan_line(piv: Node3D, k: float) -> void:
	var line: Decal = _scan_lines.get(piv)
	if line == null:
		var stripe := Image.create(64, 64, false, Image.FORMAT_RGBA8)
		for y in 64:
			var off := absf(y - 31.5) / 32.0
			var core := smoothstep(.34, .12, off)
			var c := Color(.02, .55, .50).lerp(Color(.75, 1, .97), core)
			c.a = maxf(core, .55 * smoothstep(1.0, .2, off))
			for x in 64: stripe.set_pixel(x, y, c)
		stripe.generate_mipmaps()
		line = Decal.new()
		line.texture_albedo = ImageTexture.create_from_image(stripe)
		line.texture_emission = line.texture_albedo
		line.size = Vector3(.62, .62, .07)
		line.position = Vector3(0, .90, -.36)
		line.upper_fade = .02; line.lower_fade = .02
		piv.add_child(line)
		_scan_lines[piv] = line
	line.set_meta("k", k)

func _sync_doors(_gdt: float) -> void:
	if wb == null: return
	for r in sim.S.rooms:
		var leaf = wb.doors.get(r.id)
		if leaf == null: continue
		# 0.9.6: swing ~100 deg AWAY from whoever is walking through (latched until closed) -> the leaf never cuts an arm
		var dop = minf(1.0, float(r.get("dop", 0.0)))
		var base = float(leaf.get_meta("base"))
		var sg = float(leaf.get_meta("sg", 0.0))
		if dop < 0.02: sg = 0.0
		elif sg == 0.0:
			var B0 = Basis(Vector3.UP, base)
			var C0 = leaf.position + B0 * Vector3(.37, 0, 0)
			var nrm = B0 * Vector3(0, 0, 1)
			var best = null; var bd = 9.0
			for e in sim.S.pats + sim.S.staff:
				var d = absf(float(e.x) + .5 - C0.x) + absf(float(e.y) + .5 - C0.z)
				if d < bd: bd = d; best = e
			sg = 1.0
			if best != null:
				var side = (Vector3(float(best.x) + .5, 0, float(best.y) + .5) - C0).dot(nrm)
				var tip = (Basis(Vector3.UP, base + 1.0) * Vector3(.74, 0, 0)).dot(nrm)
				sg = -1.0 if side * tip > 0 else 1.0
		leaf.set_meta("sg", sg)
		var t = ease(dop, 0.6) * 1.75
		leaf.rotation.y = base + (sg if sg != 0.0 else -1.0) * t

const WRAP_COLS := [Color(0.9, 0.2, 0.2), Color(0.95, 0.75, 0.1), Color(0.2, 0.5, 0.9), Color(0.3, 0.75, 0.3), Color(0.85, 0.4, 0.8)]
func _lit_h(l) -> int:
	return absi(int(float(l.x) * 1000.0) * 73856093 ^ int(float(l.y) * 1000.0) * 19349663)
func _push_debris_by_mop(key: int, base: Vector3, mp, gdt: float, radius := 0.045) -> Vector3:
	if mp == null:
		return base
	var cp: CharPuppet = mp.cp
	var tip: Vector3 = cp.mop_tip_world
	if tip == Vector3.INF:
		return base
	var off: Vector2 = _lit_pushed.get(key, Vector2.ZERO)
	# Gentle gather pull toward the mess centre so strokes herd debris without knocking it metres away
	off = off.move_toward(Vector2.ZERO, 0.28 * gdt)
	var pos2 := Vector2(base.x, base.z) + off
	var tip2 := Vector2(tip.x, tip.z)
	var hy := cp.mop_head_yaw
	var ax_r := Vector2(cos(hy), -sin(hy))
	var ax_f := Vector2(sin(hy), cos(hy))
	var rel := pos2 - tip2
	var lx := rel.dot(ax_r)
	var lz := rel.dot(ax_f)
	var hw := 0.175 + radius
	var hd := 0.065 + radius
	if absf(lx) < hw and absf(lz) < hd:
		var v2 := Vector2(cp.mop_vel_world.x, cp.mop_vel_world.z)
		var vr := v2.dot(ax_r)
		var vf := v2.dot(ax_f)
		var before := pos2
		if absf(vr) >= absf(vf) * 0.7 and absf(vr) > 0.03:
			lx = hw * (1.0 if vr > 0.0 else -1.0)
			lz = maxf(lz, 0.035)
		else:
			lz = hd
		pos2 = tip2 + ax_r * lx + ax_f * lz
		off = pos2 - Vector2(base.x, base.z)
		if off.length() > 0.36:
			off = off.normalized() * 0.36
			pos2 = Vector2(base.x, base.z) + off
		_lit_spin[key] = float(_lit_spin.get(key, 0.0)) + before.distance_to(pos2) * 18.0
	_lit_pushed[key] = off
	return Vector3(pos2.x, base.y, pos2.y)

func _sync_litter(gdt := 0.0) -> void:
	var lit: Array = sim.S.litter
	_tick_fx()
	var active_mops := {}
	for s in sim.S.staff:
		if not s.get("mop"): continue
		var t = s.get("cl") if s.get("cl") else s.get("task")
		if t == null or t.get("k") != "clean": continue
		var o = t.get("o")
		if not (o is Dictionary and o.has("x")): continue
		var cp: CharPuppet = puppets.get(s.id)
		if cp == null or not cp.visible or cp.mop_tip_world == Vector3.INF: continue
		var rem_t := -1.0
		var max_t := 4.5 if o.get("v") else 2.0
		if s.get("cl") is Dictionary and s.cl.has("t"):
			rem_t = float(s.cl.t)
			max_t = 4.5 if o.get("v") else 3.5
		elif s.has("t"):
			rem_t = float(s.t)
		var prog: float = clampf(1.0 - rem_t / max_t, 0.0, 0.90) if rem_t >= 0.0 else clampf(cp.mop_phase / max_t, 0.0, 0.90)
		active_mops[_lit_h(o)] = {"cp": cp, "prog": prog}
	var mopping_now: bool = not active_mops.is_empty()
	var sg = str(lit.size())
	for l in lit: sg += "," + str(_lit_h(l))
	if sg == _lit_sig and not mopping_now and not _was_mopping: return
	_lit_sig = sg
	_was_mopping = mopping_now
	if OS.get_environment("DBG_LIT") != "": print("LIT n ", lit.size(), " ", lit.slice(0, 3))
	var wr = []; var cu = []; var pa = []; var vo = []; var po = []
	var now = {}
	for l in lit:
		var h = _lit_h(l)
		now[h] = true
		if l.get("v") == 2: po.append(l)
		elif l.get("v"): vo.append(l)
		elif l.get("receipt"): pa.append(l)
		elif h % 3 == 0: wr.append(l)
		elif h % 3 == 1: cu.append(l)
		else: pa.append(l)
		if _lit_init and not _lit_seen.has(h): _on_new_mess(l)
	for old_k in _lit_pushed.keys():
		if not now.has(old_k) and not now.has(int(old_k) / 8):
			_lit_pushed.erase(old_k)
			_lit_spin.erase(old_k)
	_lit_seen = now; _lit_init = true
	var step_dt: float = gdt if gdt > 0.0 else 0.016
	var mm = litter_mm.multimesh
	mm.instance_count = wr.size()
	for i in wr.size():
		var l = wr[i]; var h = _lit_h(wr[i])
		var mp = active_mops.get(h)
		var p_wr := _push_debris_by_mop(h, Vector3(float(l.x) + 0.5, 0.006, float(l.y) + 0.5), mp, step_dt, 0.05)
		var spin := float(_lit_spin.get(h, 0.0))
		var sc := lerpf(1.0, 0.72, float(mp.prog)) if mp != null else 1.0
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, float(h % 628) / 100.0 + spin * 0.35).rotated(Vector3(1, 0, 0), 0.05).scaled(Vector3.ONE * sc), p_wr))
		mm.set_instance_color(i, WRAP_COLS[(h / 3) % WRAP_COLS.size()])
	mm = cup_mm.multimesh
	mm.instance_count = cu.size()
	for i in cu.size():
		var l = cu[i]; var h = _lit_h(cu[i])
		var mp = active_mops.get(h)
		var p_cu := _push_debris_by_mop(h, Vector3(float(l.x) + 0.5, 0.034, float(l.y) + 0.5), mp, step_dt, 0.05)
		var spin := float(_lit_spin.get(h, 0.0))
		var b = Basis(Vector3(0, 0, 1), PI * 0.5).rotated(Vector3(1, 0, 0), spin).rotated(Vector3.UP, float(h % 628) / 100.0 + spin * 0.22)
		mm.set_instance_transform(i, Transform3D(b, p_cu))
	mm = paper_mm.multimesh
	mm.instance_count = pa.size()
	for i in pa.size():
		var l = pa[i]; var h = _lit_h(pa[i])
		var mp = active_mops.get(h)
		var p_pa := _push_debris_by_mop(h, Vector3(float(l.x) + 0.5, 0.028, float(l.y) + 0.5), mp, step_dt, 0.048)
		var spin := float(_lit_spin.get(h, 0.0))
		mm.set_instance_transform(i, Transform3D(Basis(Vector3(0.3, 1, 0.1).normalized(), float(h % 628) / 100.0 + spin), p_pa))
	mm = vomit_mm.multimesh
	var mm2 = vomit2_mm.multimesh
	mm.instance_count = vo.size(); mm2.instance_count = vo.size() * 3
	for i in vo.size():
		var l = vo[i]; var h = _lit_h(vo[i])
		var mp = active_mops.get(h)
		var c := Vector3(float(l.x) + 0.5, 0.0035, float(l.y) + 0.5)
		var rot := float(h % 628) / 100.0
		var wipe := lerpf(1.0, 0.20, float(mp.prog)) if mp != null else 1.0
		var smear := Vector3.ZERO
		if mp != null:
			var cp_v: CharPuppet = mp.cp
			smear = Vector3(cp_v.mop_tip_world.x - c.x, 0.0, cp_v.mop_tip_world.z - c.z).limit_length(0.055) * 0.55
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, rot).scaled(Vector3((1.0 + float(h % 5) * 0.1) * wipe, 1.0, (0.7 + float(h % 3) * 0.1) * wipe)), c + smear))
		for j in 3:
			var a := rot + j * 2.1 + float((h >> (j * 3)) % 7) * 0.2
			var rr := 0.12 + float((h >> (j * 4)) % 5) * 0.03
			var ch_base: Vector3 = c + Vector3(cos(a) * rr, 0.004, sin(a) * rr)
			var ch_pos: Vector3 = _push_debris_by_mop(h * 8 + j + 1, ch_base, mp, step_dt, 0.035)
			var ch_sc: float = (0.55 + 0.18 * j) * (lerpf(1.0, 0.06, clampf(float(mp.prog) * 1.4, 0.0, 1.0)) if mp != null else 1.0)
			mm2.set_instance_transform(i * 3 + j, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * ch_sc), ch_pos))

	mm = poo_mm.multimesh
	mm.instance_count = po.size()
	for i in po.size():
		var l = po[i]; var h = _lit_h(po[i])
		var mp = active_mops.get(h)
		var wipe_p := lerpf(1.0, 0.20, float(mp.prog)) if mp != null else 1.0
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, float(h % 628) / 100.0).scaled(Vector3(1.1 * wipe_p, 1.0, 0.75 * wipe_p)), Vector3(float(l.x) + 0.5, 0.004, float(l.y) + 0.5)))

# 0.9.9: whoever made the mess is shown making it: a sick patient doubles over and retches, a litterer drops it
func _on_new_mess(l) -> void:
	var at = Vector3(float(l.x) + 0.5, 0, float(l.y) + 0.5)
	var best = null; var bd = 1.3
	if l.get("source") != null:
		best = puppets.get(int(l.source))
		if not best or not best.visible or best.position.distance_to(at) > 1.8: return
	for id in puppets:
		if l.get("source") != null: break
		var p: CharPuppet = puppets[id]
		if p.is_staff or not p.visible: continue
		var d = Vector2(p.position.x - at.x, p.position.z - at.z).length()
		if d < bd: bd = d; best = p
	if best == null: return
	if int(l.get("v", 0)) == 1:
		best.retch_t = 1.4
		var gm = get_tree().current_scene
		if cam and cam.is_position_in_frustum(at) and gm and gm.has_method("snd"): gm.snd("retch")
		var mt = Geo.mat(Color(0.5, 0.5, 0.2), 0.2)
		var sm = SphereMesh.new(); sm.radius = 0.025; sm.height = 0.05; sm.radial_segments = 6; sm.rings = 3
		for k in 7:
			var mi = MeshInstance3D.new(); mi.mesh = sm; mi.material_override = mt
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			dyn_root.add_child(mi)
			var f = best.global_basis * Vector3(0, 0, 1)
			mi.global_position = best.position + Vector3(0, 1.25, 0) + f * 0.25
			_fx.append({"n": mi, "t": -k * 0.05, "v": f * randf_range(0.2, 0.5) + Vector3(randf_range(-.15, .15), 0.3, randf_range(-.15, .15)), "life": 1.0})

func _tick_fx() -> void:
	var dt = get_process_delta_time()
	for i in range(_fx.size() - 1, -1, -1):
		var q = _fx[i]
		q.t += dt
		if q.t < 0.0: continue
		if not is_instance_valid(q.n) or q.t > q.life:
			if is_instance_valid(q.n): q.n.queue_free()
			_fx.remove_at(i); continue
		if not q.get("float_up"):
			q.v.y -= 6.0 * dt
		q.n.position += q.v * dt
		if q.n.position.y < 0.02: q.n.position.y = 0.02; q.v = Vector3.ZERO

func _fill_mm(mmi: MultiMeshInstance3D, arr: Array) -> void:
	var mm = mmi.multimesh
	if mm.instance_count != arr.size(): mm.instance_count = arr.size()
	for i in arr.size():
		var l = arr[i]
		var h = float(hash(str(i))) 
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, fmod(float(l.x) * 7.3 + float(l.y) * 3.1, TAU)), Vector3(float(l.x) + 0.5, 0.012, float(l.y) + 0.5)))

const BIG := ["balloonhead", "cloudhead", "statichair", "flathead"]
const StaffFaces = preload("res://scripts/view/staff_faces.gd")
const INV := ["lostshadow"]
# 45.x drew these skin diseases with a bandaged "mummy" body (looked like an untextured mannequin);
# 0.9.2 shows them as a normal patient with the symptom painted on the skin instead
const MUM := []
const SHOES := [Color(0.13, 0.11, 0.1), Color(0.36, 0.22, 0.13), Color(0.93, 0.93, 0.92), Color(0.18, 0.3, 0.55), Color(0.55, 0.12, 0.12), Color(0.5, 0.45, 0.4)]
const ROCK := ["echo", "giggles", "drumheart", "looping", "bagpipelungs", "hiccupclock"]
const STAFF_TINT := {}
const PATIENT_GLB := {
	"pocketwinter": "clinic/pocketwinter_reference",
	"receiptfall": "clinic/receiptfall_v1",
	"moonboots": "clinic/moonboots_v1",
	"diarrhea": "clinic/diarrhea_v1",
	"rubberjoint": "clinic/rubberjoint_v1",
	"echo": "clinic/echo_v1",
	"sneezykidney": "clinic/sneezykidney_v1",
	"lowbattery": "clinic/lowbattery_v1",
	"thoughtknot": "clinic/thoughtknot_v1",
	"drumheart": "clinic/drumheart_v1",
	"hiccupclock": "clinic/hiccupclock_v1",
	"selfiesyndrome": "clinic/selfiesyndrome_v1",
}
const CLINIC_PATIENT_POOL_F := [
	"clinic/receiptfall_v1",
	"clinic/echo_v1",
	"clinic/sneezykidney_v1",
	"clinic/selfiesyndrome_v1",
]
const CLINIC_PATIENT_POOL_M := [
	"clinic/pocketwinter_reference",
	"clinic/moonboots_v1",
	"clinic/diarrhea_v1",
	"clinic/rubberjoint_v1",
	"clinic/lowbattery_v1",
	"clinic/thoughtknot_v1",
	"clinic/drumheart_v1",
	"clinic/hiccupclock_v1",
]
const CLINIC_SCALE := {
	"clinic/pocketwinter_reference": 1.02,
	"clinic/receiptfall_v1": 0.95,
	"clinic/moonboots_v1": 0.98,
	"clinic/diarrhea_v1": 0.95,
	"clinic/rubberjoint_v1": 0.96,
	"clinic/echo_v1": 1.00,
	"clinic/sneezykidney_v1": 0.92,
	"clinic/lowbattery_v1": 1.04,
	"clinic/thoughtknot_v1": 0.95,
	"clinic/drumheart_v1": 1.01,
	"clinic/hiccupclock_v1": 0.96,
	"clinic/selfiesyndrome_v1": 0.94,
	"clinic/chief_v1": 1.01,
}

func _staff_vis_role(e: Dictionary) -> String:
	if e.type == "dispatcher": return "receptionist"
	if str(e.get("type", "")) == "doctor":
		var r = sim.room_by_id(e.get("room")) if sim != null else null
		if r != null and r.type == "chief":
			return "chief"
		if r != null and r.type in ["surgery", "transplant", "trauma", "neurosurgery", "theatre_doctor"]:
			return "surgeon"
	return str(e.get("type", "doctor"))

func _staff_department(p: CharPuppet, e: Dictionary) -> void:
	var room = sim.room_by_id(e.get("room"))
	var type := str(room.type) if room and e.state == "work" else ""
	if p.get_meta("uniform_department", "") == type: return
	p.set_meta("uniform_department", type)
	var old = p.props.get("detail_department")
	if is_instance_valid(old): old.queue_free()
	p.props.erase("detail_department")
	var colors := {"intake": "#2f8e8a", "intake_doctor": "#2f8e8a", "icu": "#287ab0", "ward": "#7775aa",
		"pharmacy": "#738846", "lab": "#883e57", "cardio": "#a94d53", "psych": "#947047", "epidemiology": "#e2af40",
		"morgue_pathology": "#635d78", "dispatch": "#345d71"}
	var marked: String = "#317867" if Sim.Theatre.is_operating(type) or Sim.Theatre.POSTS.has(type) else colors.get(type, "")
	if not marked.is_empty(): p.add_uniform_detail("department", Color(marked))

func make_portrait_puppet(e: Dictionary, parent_node: Node) -> CharPuppet:
	return _make_puppet_into(e, false, parent_node)

func _make_puppet(e: Dictionary, staff: bool) -> CharPuppet:
	return _make_puppet_into(e, staff, chars_root)

func _make_puppet_into(e: Dictionary, staff: bool, target_parent: Node) -> CharPuppet:
	var p = CharPuppet.new()
	target_parent.add_child(p)
	var glb = "patient_a"
	var tint = null
	var dis_look = ""
	var scale_k := 1.0
	var L: Dictionary = {}
	var is_vip := not staff and bool(e.get("vip", false))
	var vip_role: String = str(e.get("vip_look_role", "")) if is_vip else ""
	var vip_variant := int(e.get("vip_look_variant", 0))
	if staff:
		var vrole := _staff_vis_role(e)
		p.set_meta("vis_role", vrole)
		var p_var := StaffProfiles.portrait_variant(e)
		glb = StaffFaces.model_for(e.type, p_var)
		tint = STAFF_TINT.get(e.type)
		p.kind = "receptionist" if e.type == "dispatcher" else e.type
		scale_k = StaffFaces.height_scale(e.type, p_var)
	else:
		var diagnosis := str(e.get("dis", ""))
		var look_case: String = e.get_or_add("look_case", diagnosis)
		var dis: String = "" if e.get("healed") else diagnosis
		dis_look = dis
		if is_vip and OS.get_environment("LOOK_GLB").is_empty():
			dis_look = ""
			glb = StaffFaces.model_for(vip_role, vip_variant) if vip_role != "" else "clinic/chief_v1"
			scale_k = StaffFaces.height_scale(vip_role, vip_variant) if vip_role != "" else 1.02
		elif look_case != "" and look_case != "lostshadow" and OS.get_environment("LOOK_GLB").is_empty():
			if PATIENT_GLB.has(look_case):
				glb = PATIENT_GLB[look_case]
				scale_k = float(CLINIC_SCALE.get(glb, 1.0))
			else:
				var pool: Array = CLINIC_PATIENT_POOL_F if StaffProfiles.is_female(e) else CLINIC_PATIENT_POOL_M
				glb = pool[posmod(int(e.get("look_id", e.id)), pool.size())]
				var meta := LookPool.roll(e, "", false)
				scale_k = float(CLINIC_SCALE.get(glb, 1.0)) * clampf(float(meta.scale), 0.76, 1.06)
				p.stoop = float(meta.stoop)
				p.head_k = float(meta.head_k)
			if dis == "balloonhead":
				p.head_k = 1.8
		else:
			L = LookPool.roll(e, dis, is_vip)
			glb = L.glb; tint = L.tint
			scale_k = float(L.scale)
			if L.tex != "":
				p.cloth_tex = LookPool.gray_texture(L.tex) if dis == "monochrome" else load(L.tex)
		p.kind = "patient"
	p.is_staff = staff
	p.eid = e.id
	p.setup("res://assets/chars/%s.glb" % glb, tint, scale_k)
	if not L.is_empty(): LookPool.apply(p, L)
	var hsh: int = absi(hash(int(e.get("look_id", e.id)) * 7919 + 13))
	var tone: Color = CharPuppet.SKIN_TONES[hsh % CharPuppet.SKIN_TONES.size()] if staff else L.get("skin_tint", Color.WHITE)
	var shoe: Color = SHOES[(hsh / 7) % SHOES.size()]
	if staff:
		shoe = Color(0.95, 0.95, 0.95) if e.type == "nurse" else (Color(0.1, 0.1, 0.1) if e.type in ["doctor", "receptionist"] else Color(0.2, 0.2, 0.22))
	p.set_look(tone, shoe, dis_look)
	if staff: StaffFaces.apply(p, e.type, StaffProfiles.portrait_variant(e))
	if vip_role != "" and OS.get_environment("LOOK_GLB").is_empty():
		StaffFaces.apply(p, vip_role, vip_variant)
		StaffFaces.dress_guest(p, vip_role, vip_variant)
	if staff: _staff_department(p, e)
	if staff and e.type == "doctor" and p.get_meta("vis_role") != "doctor":
		p.set_duty_uniform(str(p.get_meta("vis_role")))
	p.healed_look = (e.get("healed") == true)
	if not staff and p.healed_look and e.get("dis") == "selfiesyndrome": DisCue.attach_phone(p)
	if not staff and p.healed_look and e.get("dis") == "moonboots": p.stoop = maxf(p.stoop, 0.14)
	var dis_icon := DisCue.icon(dis_look) if not staff and not dis_look.is_empty() else null
	if dis_icon != null:
		# 0.9.5 used emoji text: some phones draw missing glyphs as white rectangles -> bundled icon textures
		var bl = Sprite3D.new()
		bl.texture = StatusBubbles.badge(dis_icon)
		bl.pixel_size = StatusBubbles.mark_width() / float(bl.texture.get_width())
		bl.render_priority = 4    # over the names of rooms
		bl.no_depth_test = true   # a sign for the player, not a thing in the room: door frames and walls do not cut it
		bl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		bl.shaded = false; bl.double_sided = true; bl.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		bl.position = Vector3(0, 2.0, 0)
		p.add_child(bl)
		p.badge = bl
	if dis_look == "lostshadow":
		for mi in p.find_children("*", "MeshInstance3D", true, false):
			var mn = str(mi.name)
			if not ("Clothes" in mn or mn.begins_with("Uniform_")): mi.visible = false
		p.attach_prop("hat", _hat(), "Head", Vector3(0, 0.16, 0))
		p.attach_prop("glasses", _glasses(), "Head", Vector3(0, 0.09, 0.105))
	if staff and e.type == "receptionist" and glb == "receptionist":
		p.attach_prop("glasses", _glasses(), "Head", Vector3(0, 0.09, 0.105))
	if staff and e.type in ["orderly", "handyman"] and glb == "orderly":
		p.add_uniform_detail(e.type, Color("#39896a") if e.type == "orderly" else Color("#8a5f35"))
	if is_vip and OS.get_environment("LOOK_GLB").is_empty():
		var top_hat := Node3D.new()
		var felt := Geo.mat(Color(0.12, 0.12, 0.14), 0.7)
		Geo.cyl(top_hat, 0.18, 0.18, 0.012, felt, Vector3.ZERO, 28)
		Geo.cyl(top_hat, 0.126, 0.126, 0.14, felt, Vector3(0, 0.075, 0), 28)   # tall hair goes inside
		p.wear_hat("vip_hat", top_hat)
	if e.get("postman"): p.add_uniform_detail("satchel", Color("#93633a"))
	return p

static func _shirt_hue(h: float) -> float:
	# skip skin-like browns/oranges so a shirt never reads as a bare torso
	return fmod(h + 160.0, 360.0) if h > 8.0 and h < 50.0 else h

func _glasses() -> Node3D:
	var n = Node3D.new()
	var fm = Geo.mat(Color(0.08, 0.08, 0.1), 0.3, 0.4)
	var gl = Geo.mat(Color(0.8, 0.9, 1.0, 0.35), 0.05)
	gl.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for sx in [-1, 1]:
		var t = TorusMesh.new(); t.inner_radius = 0.028; t.outer_radius = 0.036; t.rings = 16; t.ring_segments = 6
		var r = Geo.mi(n, t, fm, Vector3(sx * 0.045, 0, 0), 0.0, false)
		r.rotation.x = PI / 2
		var lens = CylinderMesh.new(); lens.top_radius = 0.03; lens.bottom_radius = 0.03; lens.height = 0.004; lens.radial_segments = 14
		var l = Geo.mi(n, lens, gl, Vector3(sx * 0.045, 0, 0), 0.0, false)
		l.rotation.x = PI / 2
	Geo.box(n, Vector3(0.025, 0.006, 0.006), fm, Vector3(0, 0.005, 0), 0.002)
	for sx in [-1, 1]:
		Geo.box(n, Vector3(0.006, 0.006, 0.11), fm, Vector3(sx * 0.08, 0.005, -0.055), 0.002)
	return n

func _hat() -> Node3D:
	var n = Node3D.new()
	var m = Geo.mat(Color(0.12, 0.12, 0.14), 0.7)
	Geo.cyl(n, 0.16, 0.16, 0.012, m, Vector3.ZERO, 20)
	Geo.cyl(n, 0.095, 0.1, 0.13, m, Vector3(0, 0.07, 0), 18)
	return n

# Build-and-drop one throwaway puppet per staff look (and per patient) right after a level loads, one per
# frame, while the intro or resume screen is usually up. It fills the model, baked-body and doctor-clothes
# caches, so the first time each look walks into view later costs a normal build instead of 70-270 ms.
# A newly hired look is queued the same way, so its first build happens while the hiring panel is open.
var _prewarm: Array = []
var _warmed_looks := {}     # staff type:variant whose caches are filled (they stay filled across levels)
var _staff_count_seen := -1
func _queue_prewarm() -> void:
	_prewarm.clear()
	if sim == null or sim.S.is_empty(): return
	_queue_staff_looks()
	_models_ahead = PATIENT_GLB.values() if load_ahead else []
	for e in sim.S.pats:
		_prewarm.append([e, false])
	for dis in sim.L().diseases: StatusBubbles.badge(DisCue.icon(dis))

# The twelve patient models are read from storage by a background thread, one after another, once the level is up.
# Met for the first time in the middle of play, each of them used to stop the picture for 25-130 ms.
var load_ahead := DisplayServer.get_name() != "headless"
var _models_ahead: Array = []
var _model_coming := ""
func _load_models_ahead() -> void:
	if _model_coming != "":
		if ResourceLoader.load_threaded_get_status(_model_coming) == ResourceLoader.THREAD_LOAD_IN_PROGRESS: return
		var scene := ResourceLoader.load_threaded_get(_model_coming) as PackedScene
		if scene != null and not CharPuppet._scenes.has(_model_coming): CharPuppet._scenes[_model_coming] = scene
		_model_coming = ""
	while not _models_ahead.is_empty():
		var path := "res://assets/chars/%s.glb" % _models_ahead.pop_front()
		if CharPuppet._scenes.has(path): continue
		if ResourceLoader.load_threaded_request(path) == OK: _model_coming = path
		return

func _queue_staff_looks() -> void:
	_staff_count_seen = sim.S.staff.size()
	for e in sim.S.staff:
		var key := str(e.type, ":", StaffProfiles.portrait_variant(e))
		if not _warmed_looks.has(key):
			_warmed_looks[key] = true
			_prewarm.append([e, true])

func _prewarm_step() -> void:
	while not _prewarm.is_empty():
		var job: Array = _prewarm.pop_back()
		var e: Dictionary = job[0]
		if puppets.has(e.get("id", -1)): continue
		if not (sim.S.staff.has(e) or sim.S.pats.has(e)): continue
		var p := _make_puppet(e, job[1])
		p.hide()
		p.queue_free()
		return

func _sync_chars(gdt: float) -> void:
	if not audit_all:
		if sim.S.staff.size() != _staff_count_seen: _queue_staff_looks()
		if not _prewarm.is_empty(): _prewarm_step()
		elif _model_coming != "" or not _models_ahead.is_empty(): _load_models_ahead()
	var seen = {}
	var focus = Vector3.ZERO
	if cam and cam.has_method("get_focus"): focus = cam.get_focus()
	var zoom: float = cam.size if cam else 20.0
	var vs = get_viewport().get_visible_rect().size
	StatusBubbles.short_side = zoom * minf(1.0, vs.y / maxf(vs.x, 1.0))
	var camera_space := Transform3D.IDENTITY
	var half_view := Vector2(INF, INF)
	if cam and vs.x > 0.0 and vs.y > 0.0 and not audit_all:
		camera_space = cam.get_camera_transform().affine_inverse()
		var aspect := float(vs.x / vs.y)
		var perspective_pad := 1.22 if cam.projection == Camera3D.PROJECTION_PERSPECTIVE else 1.0
		if cam.keep_aspect == Camera3D.KEEP_WIDTH:
			half_view = Vector2(1.0, 1.0 / aspect) * (zoom * .5 * perspective_pad)
		else:
			half_view = Vector2(aspect, 1.0) * (zoom * .5 * perspective_pad)
	_place_plates(zoom)
	_update_pose_cadence(zoom, vs)
	for e in sim.S.pats:
		_sync_one(e, false, gdt, seen, focus, zoom, camera_space, half_view)
	for e in sim.S.staff:
		if e.state == "shift_home": continue
		_sync_one(e, true, gdt, seen, focus, zoom, camera_space, half_view)
	for id in puppets.keys():
		if not seen.has(id):
			puppets[id].queue_free()
			puppets.erase(id)
	_separate(gdt)
	_spread_marks()
	_part_captions()

# Marks of people standing close together (or on one tile, in a queue) are put one above another instead of on top of
# each other. Places are worked out on the screen plane about ten times a second, the marks glide to them.
const MARK_LIFT_MAX := 8.0     # in widths of a mark
var _marks_wait := 0
func _spread_marks() -> void:
	if cam == null: return
	var ease := 1.0 - exp(-8.0 * clampf(get_process_delta_time(), .004, .1))
	var marked: Array[CharPuppet] = []
	for p: CharPuppet in puppets.values():
		if not p.visible or not p.mark_on: continue
		p.mark_at = p.mark_sprite().global_position     # _separate() has moved the body since badge_tick()
		marked.append(p)
	_marks_wait -= 1
	if _marks_wait <= 0:
		_marks_wait = 6
		_look_through_cam()
		var w := StatusBubbles.mark_width()
		var queue := []
		for p in marked:
			var own := p.mark_at - Vector3(0, maxf(0.0, p.mark_lift) / .7, 0)
			var spot := _seen_at(own)
			spot.x = _seen_at(own + Vector3(0, p.mark_lift_to / .7, 0)).x
			# from the lowest up; the order changes only when somebody has really moved, or neighbours would keep swapping
			if p.mark_lift < 0.0 or absf(spot.y - p.mark_row) > w * .25: p.mark_row = spot.y
			queue.append([p.mark_row, p.eid, spot, p, own])
		queue.sort_custom(func(a, b): return a[0] < b[0] if a[0] != b[0] else a[1] < b[1])
		var placed: Array[Vector3] = []     # discs already there: the middle and the radius
		for row in queue:
			var own := Vector2(row[2].x, row[2].y)
			var p: CharPuppet = row[3]
			var wide: float = w * row[2].z
			var discs: Array[Vector3] = [Vector3(0, 0, wide * .47 * p.mark_size)]
			if p.mark_pip: discs.append(Vector3(CharPuppet.MARK_PIP_AT.x, CharPuppet.MARK_PIP_AT.y, CharPuppet.MARK_PIP * .47) * wide)
			var lift := minf(_clear_lift(own, 0.0, discs, placed), wide * MARK_LIFT_MAX)
			# a mark keeps the place it has while nobody took it and the free one is not much lower
			var now := _seen_at(row[4] + Vector3(0, p.mark_lift_to / .7, 0)).y - own.y
			if p.mark_lift >= 0.0 and absf(now - lift) < wide * .6 and _clear_lift(own, now, discs, placed) < now + wide * .04: lift = now
			for d in discs: placed.append(Vector3(own.x + d.x, own.y + lift + d.y, d.z))
			p.mark_lift_to = maxf(0.0, _up_to(row[4], own.y + lift)) * .7
			if p.mark_lift < 0.0: p.mark_lift = p.mark_lift_to
	for p in marked:
		if p.mark_lift >= 0.0: p.mark_lift = lerpf(p.mark_lift, p.mark_lift_to, ease)

# The camera is not a parallel one: close up, and the more so near the edge of the screen, places measured along its axes
# would not be where they are seen. So they are taken as it sees them: across and up from the middle, in metres at the
# distance it looks at. z: how much larger than there a metre is drawn at this place.
var _cam_space := Transform3D.IDENTITY
var _cam_far := 0.0     # 0: a parallel camera
func _look_through_cam() -> void:
	_cam_space = cam.global_transform.affine_inverse()
	_cam_far = cam.size * .5 / tan(deg_to_rad(cam.fov * .5)) if cam.projection == Camera3D.PROJECTION_PERSPECTIVE else 0.0

func _seen_at(at: Vector3) -> Vector3:
	var c := _cam_space * at
	var large := _cam_far / maxf(.5, -c.z) if _cam_far > 0.0 else 1.0
	return Vector3(c.x * large, c.y * large, large)

# how many metres this place has to go up in the world to be seen at the height `y`
func _up_to(at: Vector3, y: float) -> float:
	var c := _cam_space * at
	var up := _cam_space.basis.y
	return (y - c.y) / up.y if _cam_far <= 0.0 else (-y * c.z - c.y * _cam_far) / (up.y * _cam_far + y * up.z)

# Lines said over heads are big enough to read, so two people talking side by side would have one line over the other. They
# stand as in a chat, the answer under the question, and cover neither the heads of the talkers nor anybody's mark. A line
# that would have to go too far from its head (a dense queue) is not shown. Places are worked out together with those of
# the marks, the lines glide to them.
const CAPTION_RISE_MAX := 7.0     # in letters
func _part_captions() -> void:
	if cam == null: return
	var ease := 1.0 - exp(-8.0 * clampf(get_process_delta_time(), .004, .1))
	var said: Array[CharPuppet] = []
	for p: CharPuppet in puppets.values():
		if not p.visible or not p.caption_on: continue
		p.caption_lift = lerpf(p.caption_lift, p.caption_lift_to, ease)
		said.append(p)
	if said.is_empty() or _marks_wait != 6: return
	said.sort_custom(func(a, b): return a.caption_since > b.caption_since if a.caption_since != b.caption_since else a.eid > b.eid)
	var w := StatusBubbles.mark_width()
	var marks := []
	for p: CharPuppet in puppets.values():
		if not p.visible or not p.mark_on: continue
		var mark := _seen_at(p.mark_at)
		marks.append([p, Rect2(mark.x - w * .4 * mark.z, mark.y - w * .4 * mark.z, w * .8 * mark.z, w * .8 * mark.z)])
	for p in said:
		var head := _seen_at(p.head_world())
		marks.append([p, Rect2(head.x - .16 * head.z, head.y - .1 * head.z, .32 * head.z, .3 * head.z)])
	var letter := StatusBubbles.caption_pixel() * StatusBubbles.CAPTION_FONT
	var taken: Array[Rect2] = []
	for p in said:
		var own: Vector3 = p.break_caption.global_position - Vector3(0, p.caption_lift_now, 0)
		var foot := _seen_at(own)
		var drawn := _seen_at(own + Vector3(0, p.caption_lift_to, 0))
		var size := p.caption_size * p.break_caption.pixel_size * drawn.z
		var rect := Rect2(drawn.x - size.x * .5, foot.y, size.x, size.y).grow(letter * .15)
		var others: Array[Rect2] = taken.duplicate()
		for row in marks:
			if row[0] != p: others.append(row[1])
		var most := letter * CAPTION_RISE_MAX * (.8 if p.caption_waits else 1.0)     # not in and out while somebody walks by
		var rise := _clear_rise(rect, others, most)
		# it keeps the place it has until there is plenty of room lower down, or a nod would send it up and down
		var now := drawn.y - foot.y
		if not p.caption_waits and rise < now and _clear_rise(Rect2(rect.position + Vector2(0, now), rect.size).grow(-letter * .2), others, most) == 0.0 \
			and _clear_rise(rect.grow(letter * .5), others, most) > rise + letter: rise = now
		var waited := p.caption_waits
		p.caption_waits = rise > most
		if p.caption_waits: continue
		p.caption_lift_to = _up_to(own, foot.y + rise)     # it goes up in the world, and the camera sees that from above
		if waited: p.caption_lift = p.caption_lift_to
		rect.position.y += rise
		taken.append(rect)

# How far this rectangle has to go up to be clear of the others; INF when that is more than `most`.
func _clear_rise(rect: Rect2, others: Array[Rect2], most: float) -> float:
	var from := rect.position.y
	var blocked := true
	while blocked:
		blocked = false
		for other in others:
			if not other.intersects(rect): continue
			rect.position.y = other.end.y + .01
			blocked = true
		if rect.position.y - from > most: return INF
	return rect.position.y - from

# How far these discs have to go up, from `lift` on, to touch none of those already placed.
func _clear_lift(own: Vector2, lift: float, discs: Array[Vector3], placed: Array[Vector3]) -> float:
	for turn in 12:
		var was := lift
		for d in discs:
			var x := own.x + d.x
			for o in placed:
				var r := o.z + d.z
				var dx := absf(o.x - x)
				if dx >= r: continue
				var half := sqrt(r * r - dx * dx)
				if absf(o.y - own.y - lift - d.y) < half - .001: lift = o.y + half - own.y - d.y
		if lift == was: break
	return lift

# Visual-only personal space: anticipate encounters and ease nearby bodies apart without changing sim positions.
const MIN_SEP := 0.7
const LOOK_SEP := 2.25
const SEP_SPEED := 0.88
const SEP_ACC := 5.0         # m/s2: a sidestep starts and ends softly
const SEP_EASE := .12        # s
const SEP_MOST := .5         # m off his line
const SEP_FADE := .25        # m further on the push is gone; cut off at once, three on one tile would sway for ever
const SEP_LEAST := .08       # m nobody lifts a foot for
const SEP_CROWD := .2        # ... and in a standing crowd, or five on one tile would shuffle for ever
const SEP_STAYS := .4        # m a standing person does not bother to step back
func _separate(gdt: float) -> void:
	if gdt <= 0.0: return
	var arr = []
	var buckets := {}
	var cells: Array[Vector2i] = []
	var fixed: Array[bool] = []
	for id in puppets:
		var p: CharPuppet = puppets[id]
		if not p.visible or p.lie_k >= 0.05 or p.cur.begins_with("Death"):
			p.sep_off = Vector3.ZERO
			p.sep_v = Vector3.ZERO
			continue
		var cell := Vector2i(floori(p.position.x / LOOK_SEP), floori(p.position.z / LOOK_SEP))
		if not buckets.has(cell): buckets[cell] = []
		buckets[cell].append(arr.size())
		cells.append(cell)
		fixed.append(p.is_fixed())
		arr.append(p)
	var push = {}
	_ways.clear()
	for i in arr.size():
		var a: CharPuppet = arr[i]
		var cell := cells[i]
		for y in range(cell.y - 1, cell.y + 2):
			for x in range(cell.x - 1, cell.x + 2):
				var bucket = buckets.get(Vector2i(x, y))
				if bucket == null: continue
				for j in bucket:
					if j <= i or (fixed[i] and fixed[j]): continue
					_keep_apart(a, arr[j], fixed[i], fixed[j], push)
	for ride in ambulance_view.rides.values():
		if ride.held: _clear_way(ride, arr, fixed, push)
	for p in arr:
		var base: Vector3 = p.position
		var max_shift := SEP_SPEED * gdt
		if p._nav_escape:   # leaving a closed corner over the furniture: the wall checks below would hold it back
			p.sep_off = Vector3.ZERO
			p.sep_v = Vector3.ZERO
			continue
		if p.is_fixed():
			p.sep_v = Vector3.ZERO
			p.sep_off = p.sep_off.move_toward(Vector3.ZERO, max_shift)
			p.position = base + p.sep_off
			continue
		var tgt: Vector3 = push.get(p, Vector3.ZERO)
		if tgt.is_zero_approx() and p.sep_off.is_zero_approx() and p.previous_visual_position.is_equal_approx(base):
			p.sep_v = Vector3.ZERO
			continue
		# Who has stepped aside stays there while it is nobody's way, and is back on his line when he next walks.
		if not p.at_work and not _walks(p) and p.sep_off.length() < SEP_STAYS and tgt.dot(p.sep_off) >= 0.0 and tgt.length() < p.sep_off.length():
			tgt = p.sep_off
		if not _walks(p):
			var rests: bool = p.sep_v.length_squared() < .01
			var least := SEP_LEAST if rests else 0.0
			if not p.passed_by: least = SEP_CROWD if rests else SEP_LEAST
			if tgt.distance_to(p.sep_off) < least: tgt = p.sep_off
		p.passed_by = false
		tgt = _free_push(base, tgt.limit_length(SEP_MOST))
		if not tgt.is_zero_approx() and p.vel.length_squared() > .1:     # half a step on there may be a corner of a counter
			var soon: Vector3 = base + Vector3(p.vel.x, 0, p.vel.z).normalized() * .55
			if not _shut(soon.x, soon.z, Vector2.ZERO): tgt = _body_clear(soon, tgt)
		p.sep_v = p.sep_v.move_toward(((tgt - p.sep_off) / maxf(SEP_EASE, gdt)).limit_length(SEP_SPEED), SEP_ACC * gdt)
		var offset: Vector3 = p.sep_off + p.sep_v * gdt
		var final_pos: Vector3 = base + _free_push(base, offset)
		# Even if an existing sidestep is invalidated by a doorway or by the bed he goes to, don't
		# snap the offset away. Retreat onto the existing safe walking path.
		var prev: Vector3 = p.previous_visual_position
		var raw_old: Vector3 = p.previous_walk_position
		var budget := raw_old.distance_to(base) + max_shift
		final_pos = prev.move_toward(final_pos, budget)
		if p.cue_vs == null:
			var tile := CharPuppet._tile_at(prev)
			if not p._nav_los(self, prev, final_pos, tile, 0.0):
				final_pos = prev.move_toward(raw_old, budget)
				if not p._nav_los(self, prev, final_pos, tile, 0.0):
					final_pos = prev
		p.position = final_pos
		p.sep_v = (final_pos - base - p.sep_off).limit_length(max_shift) / gdt
		p.sep_off = final_pos - base
	if _dbg_ov: _overlap_stat(arr)

# a stretcher on the move: those beside it and just ahead of it step aside, across its way
const BED_FRONT := 1.10      # m from the middle of the stretcher (AmbulanceView._stretcher)
const BED_BACK := -1.65      # and past the man who pushes it
const BED_CLEAR := .62       # half its width and half a person
const BED_LOOK := 1.6        # m ahead of its front
func _clear_way(ride: Dictionary, arr: Array, fixed: Array[bool], push: Dictionary) -> void:
	var ahead := Vector3(sin(ride.yaw), 0, cos(ride.yaw))
	var side := Vector3(ahead.z, 0, -ahead.x)
	for i in arr.size():
		if fixed[i]: continue
		var from: Vector3 = arr[i].position - ride.pos
		var along := from.dot(ahead)
		var off := from.dot(side)
		if along < BED_BACK or along > BED_FRONT + BED_LOOK or absf(off) >= BED_CLEAR: continue
		if along > BED_FRONT and not arr[i]._nav_segment_clear(self, arr[i].position, ride.pos, CharPuppet._tile_at(ride.pos)): continue   # behind a wall
		var near := clampf((BED_FRONT + BED_LOOK - along) / (BED_LOOK * .5), 0.0, 1.0)
		# once he has begun to step to one side he keeps to it: he stands on the very line it comes along
		var begun: float = arr[i].sep_off.dot(side)
		var way := signf(begun) if absf(begun) > .02 else (signf(off) if absf(off) > .02 else (1.0 if arr[i].eid % 2 == 0 else -1.0))
		push[arr[i]] = push.get(arr[i], Vector3.ZERO) + side * (way * BED_CLEAR - off) * near
		arr[i].passed_by = true

# Two people near each other. What counts is where they are drawn: whoever has begun to pass on one side stays on it. By
# their places on the route alone, both were often sent to the same side and went through each other.
func _keep_apart(a: CharPuppet, b: CharPuppet, fa: bool, fb: bool, push: Dictionary) -> void:
	var tryst = sim.S.get("tryst_scene") if sim != null else null
	if tryst is Dictionary and tryst.get("phase") == "active":     # on the way there they are two people like any others
		var two := [int(tryst.get("a", -1)), int(tryst.get("b", -1))]
		if int(a.eid) in two and int(b.eid) in two: return
	var base := (b.position - a.position) * Vector3(1, 0, 1)
	var drawn: Vector3 = base + b.sep_off - a.sep_off
	var d := drawn.length()
	if d >= LOOK_SEP: return
	var n := drawn / d if d > .02 else Vector3.RIGHT.rotated(Vector3.UP, float(a.eid * 7 + b.eid))
	var sa := 0.0 if fa else _yields(a)
	var sb := 0.0 if fb else _yields(b)
	if sa + sb <= 0.0: return
	var all := sa + sb
	var out := Vector3.ZERO     # b goes this way, a the other
	if (_walks(a) or _walks(b)) and not (a.pushing or b.pushing):   # _clear_way sees to those in front of a stretcher
		_foresee(a, b)
		if _meet_in > .05 and _meet_at.length() < (minf(MIN_SEP, base.length() - MEETS) if a.vel.dot(b.vel) > 0.0 else MIN_SEP):
			var side := Vector3(-_meet_way.z, 0, _meet_way.x)
			var apart := _meet_at.dot(side)
			var miss := apart + (b.sep_off - a.sep_off).dot(side)
			if absf(apart) > SIDE_HELD and _meet_in > SIDE_LATE: miss = apart     # their ways decide, and there is time
			if absf(miss) < SIDE_HELD:
				var turn := _turn_past(a, b, side) - _turn_past(b, a, side)
				if absf(turn) > .2: miss = -turn
			if miss < -.02 or (miss <= .02 and a.eid < b.eid): side = -side
			out = side * clampf(MIN_SEP - _meet_at.dot(side), 0.0, 1.0) * clampf((LOOK_SEP - d) / (LOOK_SEP - 1.0), 0.0, 1.0)
			n -= side * n.dot(side)
	out += n * clampf(MIN_SEP - base.dot(n), 0.0, 1.0) * clampf((MIN_SEP + SEP_FADE - d) / SEP_FADE, 0.0, 1.0)
	if out.is_zero_approx(): return
	if _walks(a): b.passed_by = true
	if _walks(b): a.passed_by = true
	var ga := out * (-sa / all)
	var gb := out * (sb / all)
	# what a wall leaves no room for, the other one takes over
	var la := _free_push(a.position, ga) - ga
	var lb := _free_push(b.position, gb) - gb
	if sb > 0.0: gb += la
	if sa > 0.0: ga += lb
	push[a] = push.get(a, Vector3.ZERO) + ga
	push[b] = push.get(b, Vector3.ZERO) + gb

func _walks(p: CharPuppet) -> bool: return p.vel.length_squared() > .09

# Where the two come nearest to each other if both go on along their routes: b from a, in how many seconds, and the way b
# goes as a sees it. Their speeds of this moment do not tell: one who slows down at a corner is not being overtaken, and
# one who is about to turn off is not in the way.
const FORESEE := 8           # steps ...
const FORESEE_STEP := .2     # ... of so many s
const MEETS := .15           # m nearer than now, or two who go the same way are not meeting: at the same pace one stays behind the other
const SIDE_LATE := .5        # s before they meet: too late to change sides
const CRUISE := 1.4          # m/s: who walks slower than this is at a corner and will be up to it again
var _ways := {}              # CharPuppet -> his places at every step, worked out once a frame
var _meet_at := Vector3.ZERO
var _meet_in := 0.0
var _meet_way := Vector3.RIGHT
func _foresee(a: CharPuppet, b: CharPuppet) -> void:
	var wa := _way_on(a)
	var wb := _way_on(b)
	var from := wb[0] - wa[0]
	_meet_at = from
	_meet_in = 0.0
	var best := from.length_squared()
	for i in FORESEE:
		var to := wb[i + 1] - wa[i + 1]
		var go := to - from
		var run := go.length_squared()
		if run > .000001:
			var k := clampf(-from.dot(go) / run, 0.0, 1.0)
			var at := from + go * k
			if at.length_squared() < best - .0001:
				best = at.length_squared()
				_meet_at = at
				_meet_in = (i + k) * FORESEE_STEP
				_meet_way = go / sqrt(run)
		from = to

func _way_on(p: CharPuppet) -> PackedVector3Array:
	if _ways.has(p): return _ways[p]
	var way := PackedVector3Array()
	var at := Vector3(p.position.x, 0, p.position.z)
	if not _walks(p):
		way.resize(FORESEE + 1)
		way.fill(at)
		_ways[p] = way
		return way
	way.append(at)
	var points: Array = p.seat_way() if p.cue_vs != null else (p.route if p.route != null else [])
	var stride := maxf(p.pace, CRUISE) * FORESEE_STEP
	var next := 0
	for i in FORESEE:
		if points.is_empty():
			at += Vector3(p.vel.x, 0, p.vel.z) * FORESEE_STEP
		else:
			var left := stride
			while left > .0001 and next < points.size():
				var goal: Vector3 = points[next] if points[next] is Vector3 else Vector3(float(points[next].x) + .5, 0, float(points[next].y) + .5)
				var go := Vector3(goal.x - at.x, 0, goal.z - at.z)
				var far := go.length()
				if far <= left:
					at = Vector3(goal.x, 0, goal.z)
					left -= far
					next += 1
				else:
					at += go * (left / far)
					left = 0.0
		way.append(at)
	_ways[p] = way
	return way

# those on their way walk round those who stand
const STAND_SHARE := .3
func _yields(p: CharPuppet) -> float: return 1.0 if _walks(p) else STAND_SHARE

# Where his way goes once he is past the other: to that side he passes him. 0: straight on, or he stands himself.
const SIDE_HELD := .3      # m to one side: passing there already
func _turn_past(p: CharPuppet, other: CharPuppet, side: Vector3) -> float:
	if not _walks(p): return 0.0
	if other.route != null and not other.route.is_empty(): return 0.0     # he is about to go himself
	var points: Array = p.seat_way() if p.cue_vs != null else (p.route if p.route != null else [])
	var near := 9.0
	var past := Vector3.INF
	var next := Vector3.INF
	for i in mini(points.size(), 5):
		var at: Vector3 = points[i] if points[i] is Vector3 else Vector3(float(points[i].x) + .5, 0, float(points[i].y) + .5)
		var gap := Vector2(at.x - other.position.x, at.z - other.position.z).length()
		if gap < near:
			near = gap
			past = at
			next = Vector3.INF
		elif next == Vector3.INF: next = at
	if near > 1.0 or next == Vector3.INF: return 0.0
	return (next - other.position).dot(side)

var _dbg_ov = OS.get_environment("DBG_OVERLAP") != ""
var _ov_n = 0
var _ov_f = 0
var _ov_walk = 0
func _overlap_stat(arr: Array) -> void:
	_ov_f += 1
	for i in arr.size():
		var a: CharPuppet = arr[i]
		if a.is_fixed(): continue
		for j in range(i + 1, arr.size()):
			var b: CharPuppet = arr[j]
			if b.is_fixed(): continue
			var d = Vector2(b.position.x - a.position.x, b.position.z - a.position.z).length()
			if d < 0.4:
				_ov_n += 1
				if a.vel.length() > 0.3 or b.vel.length() > 0.3: _ov_walk += 1
				if _ov_n % 50 == 1: print("OVP f ", _ov_f, " ", a.kind, "/", b.kind, " ", a.position, " d ", snappedf(d, .01), " v ", snappedf(a.vel.length(), .1), ",", snappedf(b.vel.length(), .1), " sw ", snappedf(a._seat_w, .1), ",", snappedf(b._seat_w, .1), " vs ", a.cue_vs != null, b.cue_vs != null)
	if _ov_f % 600 == 0: print("OVERLAP frames ", _ov_f, " pairs<0.4m ", _ov_n, " moving ", _ov_walk, " bodies ", arr.size())

# Never push a body through a wall or into solid furniture. Walls take up whole tiles, so a doorway is as good as the floor
# on either side of it.
func _free_push(pos: Vector3, off: Vector3) -> Vector3:
	if off.length() < 0.001: return off
	var here := Vector2i(floori(pos.x), floori(pos.z))
	for o: Vector3 in [off, Vector3(off.x, 0, 0), Vector3(0, 0, off.z), off * 0.5]:
		var q := pos + o
		var there := Vector2i(floori(q.x), floori(q.z))
		if there == here: return _body_clear(pos, o)
		if not nav_blocked(there.x, there.y):
			var mid: Vector3 = (pos + q) * .5
			if not nav_blocked(floori(mid.x), floori(mid.z)): return _body_clear(pos, o)
	return Vector3.ZERO

# ... and not half of it either: a sidestep ends BODY short of a table, a bed or a wall. Who is nearer already (his way
# leads there) is pushed no closer.
const BODY := .24
func _body_clear(pos: Vector3, off: Vector3) -> Vector3:
	var q := pos + off
	if off.x > 0.0 and _shut(q.x + BODY, q.z, Vector2(0, .22)): q.x = maxf(pos.x, floorf(q.x + BODY) - BODY)
	elif off.x < 0.0 and _shut(q.x - BODY, q.z, Vector2(0, .22)): q.x = minf(pos.x, floorf(q.x - BODY) + 1.0 + BODY)
	if off.z > 0.0 and _shut(q.x, q.z + BODY, Vector2(.22, 0)): q.z = maxf(pos.z, floorf(q.z + BODY) - BODY)
	elif off.z < 0.0 and _shut(q.x, q.z - BODY, Vector2(.22, 0)): q.z = minf(pos.z, floorf(q.z - BODY) + 1.0 + BODY)
	return q - pos
func _shut(x: float, z: float, half: Vector2) -> bool:     # half: to his shoulders, for the corners
	for k in [0.0, 1.0, -1.0]:
		if nav_blocked(floori(x + half.x * k), floori(z + half.y * k)): return true
	return false

var audit_all = false   # debug audit: every puppet visible + full-rate animation
var distant_animation_step := 3
var cpu_relief := false   # adaptive quality is CPU-bound: the coarse distant step may go below the floor
# Pose refresh cadence (in frames), from the target frame rate (Engine.max_fps; 60 where uncapped).
# Not the measured one: a slow device would then get shorter steps, i.e. more work per frame.
#  _pose_floor_step  keeps every pose at 15 Hz or more (60 FPS: every 4th frame, 30 FPS: every 2nd);
#  _pose_size_step   lets small characters refresh less often: between two pose refreshes the body
#                    still moves every frame, and a walk (1.5 m/s) may drift at most ~0.5 px (viewport
#                    pixels, 540 wide in portrait) against the held pose. Phone default zoom 22: every
#                    frame; zoom 31: every 2nd; zoom 60: every 3rd (at 60 FPS).
var _pose_floor_step := 4
var _pose_size_step := 1
var pose_cadence := true   # false = the old distance-only steps (A/B in harness/perf_probe.gd)
var pose_step_min := 1      # probe knob: every puppet refreshes its pose at most every N frames
func _update_pose_cadence(zoom: float, view_px: Vector2) -> void:
	if not pose_cadence:
		_pose_floor_step = 1 << 20; _pose_size_step = 1
		return
	var fps := float(Engine.max_fps) if Engine.max_fps > 0 else 60.0
	fps = clampf(fps, 15.0, 240.0)
	_pose_floor_step = maxi(1, int(fps / 15.0))
	var px_per_m := 0.0
	if cam and view_px.x > 0.0 and view_px.y > 0.0:
		px_per_m = (view_px.x if cam.keep_aspect == Camera3D.KEEP_WIDTH else view_px.y) / maxf(zoom, 0.01)
	# drift per frame = 1.5 / fps m = 1.5 * px_per_m / fps px; allow (step - 1) frames of it within 0.5 px
	_pose_size_step = 1 + int(fps / (3.0 * px_per_m)) if px_per_m > 0.0 else 1
# Names of rooms keep about the same size on the screen and stand over the corner farthest from the camera, in the middle
# of the room as it is seen. From high above they are no wider than the room.
var _plates_for := Vector3.INF     # the height and the side they were placed for
func _place_plates(zoom: float) -> void:
	if cam == null: return
	var short := StatusBubbles.short_side
	var letter := clampf(18.5 - .25 * short, 10.0, 16.0) / 540.0 * short
	if ambulance_view: ambulance_view.place_plate(cam.global_position, letter)
	var away := -cam.global_basis.z
	var key := Vector3(snappedf(zoom, .1), signf(away.x), signf(away.z))
	if key == _plates_for: return
	_plates_for = key
	for r in sim.S.rooms:
		var plate: Node3D = plates.get(r.id)
		if not is_instance_valid(plate): continue
		var size: Vector2 = plate.get_meta("size")
		var k := minf(letter, (float(r.w) + float(r.h)) * .7 / size.x)
		plate.visible = k / short * 540.0 > 6.0
		plate.scale = Vector3.ONE * k
		plate.position = Vector3(r.x + (r.w if away.x > 0.0 else 0), WorldBuild.room_wall_height(r.type) + size.y * k * .45, r.y + (r.h if away.z > 0.0 else 0))

func _sync_one(e: Dictionary, staff: bool, gdt: float, seen: Dictionary, focus: Vector3, zoom: float, camera_space: Transform3D, half_view: Vector2) -> void:
	var id: int = e.id
	var p: CharPuppet = puppets.get(id)
	var position_on_map := Vector3(float(e.x) + .5, 0.0, float(e.y) + .5)
	var local := camera_space * position_on_map
	# Show actors 2.5 tiles beyond the edge, hide them 4.5 tiles beyond it (hysteresis against flicker).
	# A hidden puppet stays pooled for puppet_keep_ms: panning back and forth re-shows it instead of
	# rebuilding the model (3-67 ms each, more for a doctor variant seen for the first time).
	var pooled := p != null and not p.visible
	var margin := 2.5 if p == null or pooled else 4.5
	if absf(local.x) > half_view.x + margin or absf(local.y) > half_view.y + margin:
		if p != null:
			if p.visible:
				p.hide()
				p.hidden_at_ms = Time.get_ticks_msec()
			if Time.get_ticks_msec() - p.hidden_at_ms <= puppet_keep_ms: seen[id] = true
		return
	seen[id] = true
	var new_puppet := p == null
	if pooled:
		var yaw_now := float(e.yaw) if e.get("yaw") != null else CharPuppet.dir_yaw(e.get("dir"))
		var drift := Vector2(p.position.x - p.sep_off.x - position_on_map.x, p.position.z - p.sep_off.z - position_on_map.z)
		if drift.length() > 1.5: p.teleport(position_on_map, yaw_now)
	if staff and p != null:
		_staff_department(p, e)
		var duty := _staff_vis_role(e)
		if p.get_meta("vis_role", "") != duty:
			p.set_meta("vis_role", duty)
			p.set_duty_uniform(duty)
	var symptom: String = "" if e.get("healed") or (e.get("vip") and OS.get_environment("LOOK_GLB").is_empty()) else str(e.get("dis", ""))
	var look_changed: bool = not staff and p != null and (p.dis_k != symptom or (e.get("healed") == true) != p.healed_look)
	if p != null and look_changed:
		e.erase("appearance_dirty")
		# healed or mutated/unmasked: rebuild puppet in-place
		var pos = p.position; var ry = p.rotation.y
		var old := p
		old.hide(); old.queue_free()
		p = _make_puppet(e, staff); puppets[id] = p
		p.position = pos; p.rotation.y = ry
		p.nav_pos = old.nav_pos
		p.sep_off = old.sep_off
		p._prev_tgt = old._prev_tgt
		new_puppet = true

	if p == null:
		p = _make_puppet(e, staff)
		puppets[id] = p
		p.position = position_on_map
		p.rotation.y = float(e.yaw) if e.get("yaw") != null else CharPuppet.dir_yaw(e.get("dir"))
	var moved_by_claw := int(e.get("drop_revision", 0))
	if staff and int(p.get_meta("drop_revision", 0)) != moved_by_claw:
		p.set_meta("drop_revision", moved_by_claw)
		p.position = position_on_map
		p.nav_pos = null
		p.nav_pts.clear()
		p.sep_off = Vector3.ZERO
		p._prev_tgt = Vector3.INF
	var d := Vector2(position_on_map.x - focus.x, position_on_map.z - focus.z).length()
	p.visible = true
	if audit_all:
		p.lod_every = 1
	else:
		if d < zoom * .62:
			p.lod_every = 1
		elif d < zoom * .91 or (distant_animation_step == 3 and puppets.size() <= 22):
			p.lod_every = 2
		else:
			p.lod_every = distant_animation_step
		p.lod_every = maxi(p.lod_every, maxi(_pose_size_step, pose_step_min))
		if not cpu_relief: p.lod_every = mini(p.lod_every, _pose_floor_step)
	# Camera culling and new entities still work on pause; existing poses,
	# route progress and separation offsets do not advance.
	if gdt > 0.0 or new_puppet or pooled:
		p.previous_visual_position = p.position
		p.previous_walk_position = p._prev_tgt if p._prev_tgt.is_finite() else p.position - p.sep_off
		p.sync(sim, e, gdt, self)

func _sync_labels() -> void:
	pass

const HEATMAP_MODES := ["", "comfort", "hygiene", "queues", "temp"]
const HEATMAP_TITLES := {"": "Выкл", "comfort": "Уют", "hygiene": "Чистота", "queues": "Очереди", "temp": "Темп."}

func cycle_heatmap() -> String:
	var idx := HEATMAP_MODES.find(heatmap_mode)
	set_heatmap(HEATMAP_MODES[(idx + 1) % HEATMAP_MODES.size()])
	return heatmap_mode

func set_heatmap(mode: String) -> void:
	heatmap_mode = mode if HEATMAP_TITLES.has(mode) else ""
	_heat_t = 0.0
	if heatmap_mode == "" and heatmap_mm:
		heatmap_mm.visible = false
		heatmap_mm.multimesh.instance_count = 0
	else:
		_rebuild_heatmap()

func _sync_heatmap(gdt: float) -> void:
	if heatmap_mm == null: return
	if heatmap_mode == "":
		if heatmap_mm.visible: heatmap_mm.visible = false
		return
	_heat_t -= maxf(gdt, 0.016)
	if _heat_t <= 0.0:
		_heat_t = 0.35
		_rebuild_heatmap()

func _rebuild_heatmap() -> void:
	if sim == null or sim.S.is_empty() or heatmap_mm == null: return
	var W: int = sim.S.w
	var H: int = sim.S.h
	var cells: Array = []
	for y in range(0, H - 1):
		for x in range(0, W):
			if sim.isHole(x, y): continue
			var r = sim.roomAt(x, y)
			if r != null and sim.isWall(r, x, y): continue
			var col := Color(0, 0, 0, 0)
			match heatmap_mode:
				"comfort":
					if r != null:
						var tier := int(r.get("tier", 0))
						var k_rm := clampf(0.35 + tier * 0.32, 0.0, 1.0)
						col = Color(0.86, 0.36, 0.24, 0.34).lerp(Color(0.18, 0.86, 0.46, 0.40), k_rm)
					else:
						var c_val: float = sim.comfortAt(x, y)
						var kc := clampf(c_val / 6.0, 0.0, 1.0)
						col = Color(0.90, 0.26, 0.22, 0.38).lerp(Color(0.16, 0.85, 0.44, 0.40), kc)
				"hygiene":
					var dirt := 0.0
					if r != null and r.type == "toilet" and r.get("dirty"):
						dirt = 1.0
					for l in sim.S.litter:
						var dl := absf(float(l.x) - float(x)) + absf(float(l.y) - float(y))
						if dl <= 2.5: dirt = maxf(dirt, (1.0 - dl / 3.0) * (1.0 if l.get("v") else 0.75))
					for it in sim.S.items:
						if it.type == "bin" and float(it.get("fill", 0)) >= 60.0 and absi(int(it.x) - x) + absi(int(it.y) - y) <= 2:
							dirt = maxf(dirt, 0.65)
					col = Color(0.18, 0.82, 0.45, 0.30).lerp(Color(0.95, 0.20, 0.16, 0.54), clampf(dirt, 0.0, 1.0))
				"queues":
					var load_v := 0.0
					if r != null:
						load_v = float(r.queue.size()) / maxf(1.0, sim.rCap(r))
					else:
						for rm in sim.S.rooms:
							var dr: Dictionary = sim.doorOut(rm)
							var dd := absi(int(dr.x) - x) + absi(int(dr.y) - y)
							if dd <= 3:
								load_v = maxf(load_v, float(rm.queue.size()) / maxf(1.0, sim.rCap(rm)) * (1.0 - dd * 0.2))
					var kq := clampf(load_v / 6.0, 0.0, 1.0)
					col = Color(0.20, 0.80, 0.48, 0.28).lerp(Color(0.96, 0.22, 0.18, 0.54), kq)
				"temp":
					var tc := Wave3Systems.temp_at(sim, x, y)
					if tc < 20.5:
						var kt := clampf((20.5 - tc) / 6.5, 0.0, 1.0)
						col = Color(0.20, 0.82, 0.48, 0.28).lerp(Color(0.22, 0.58, 0.96, 0.48), kt)
					else:
						var kh := clampf((tc - 21.5) / 8.0, 0.0, 1.0)
						col = Color(0.20, 0.82, 0.48, 0.28).lerp(Color(0.96, 0.36, 0.16, 0.50), kh)
			if col.a > 0.01:
				cells.append([Vector3(float(x) + 0.5, 0.028, float(y) + 0.5), col])
	var mm: MultiMesh = heatmap_mm.multimesh
	mm.instance_count = cells.size()
	for i in cells.size():
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, cells[i][0]))
		mm.set_instance_color(i, cells[i][1])
	heatmap_mm.visible = not cells.is_empty()

func _machine_anchor(r: Dictionary) -> Vector3:
	var m_info = machine_of(r.id, ["pumpmachine", "inflator", "elchair", "scanner", "xray", "dnaseq", "rebootpod", "shelf"])
	if m_info != null and is_instance_valid(m_info.piv):
		return Vector3(m_info.piv.global_position.x, 0.0, m_info.piv.global_position.z)
	return Vector3(float(r.x) + float(r.w) * 0.5, 0.0, float(r.y) + float(r.h) * 0.5)

func _sync_machine_wear(gdt: float) -> void:
	if sim == null or sim.S.is_empty(): return
	if _wear_mesh == null:
		_wear_mesh = SphereMesh.new(); _wear_mesh.radius = 0.055; _wear_mesh.height = 0.10; _wear_mesh.radial_segments = 6; _wear_mesh.rings = 3
		_wear_smoke_mat = Geo.mat(Color(0.28, 0.28, 0.30, 0.65), 0.85); _wear_smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_wear_spark_mat = Geo.mat(Color(0.98, 0.52, 0.14, 0.88), 0.35); _wear_spark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_wear_spark_mat.emission_enabled = true; _wear_spark_mat.emission = Color(1.0, 0.48, 0.10); _wear_spark_mat.emission_energy_multiplier = 1.4

	var live_beacons := {}
	var live_repairs := {}
	var fixing_rids := {}
	for h in sim.S.staff:
		if str(h.get("type", "")) == "handyman" and str(h.get("state", "")) in ["do", "fix"]:
			var tk = h.get("task")
			if tk is Dictionary and (str(tk.get("k", "")) == "fix" or str(h.get("state", "")) == "fix") and tk.get("o") != null:
				fixing_rids[int(tk.get("o", -1))] = h

	var t_now: float = Time.get_ticks_msec() / 1000.0
	for r in sim.S.rooms:
		if r.get("par") or not sim.drm(r.type).get("machine"): continue
		var rid: int = int(r.id)
		var cond: float = float(r.get("cond", 100.0))
		var anchor: Vector3 = _machine_anchor(r)
		if cond < 40.0:
			live_beacons[rid] = true
			var bnode: Node3D = wear_beacons.get(rid)
			if bnode == null or not is_instance_valid(bnode):
				bnode = Node3D.new()
				var bmat := Geo.mat(Color("#ff3b24"), 0.2)
				bmat.emission_enabled = true; bmat.emission = Color("#ff3b24"); bmat.emission_energy_multiplier = 1.6
				var bm := Geo.sphere(bnode, 0.085, bmat, Vector3(0.0, 1.78, 0.0), 0.9)
				bm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				bnode.set_meta("bm", bmat)
				dyn_root.add_child(bnode)
				wear_beacons[rid] = bnode
			bnode.position = anchor
			var bscale: float = 1.48 if (cam != null and cam.size > 40.0) else 1.0
			bnode.scale = Vector3.ONE * bscale
			var bm_mat: StandardMaterial3D = bnode.get_meta("bm")
			var blink_hz: float = 11.0 if cond <= 20.0 else 5.2
			var pulse: float = 0.4 + 1.9 * absf(sin(t_now * blink_hz + float(rid)))
			bm_mat.emission = Color("#ff2a1a") if cond <= 20.0 else Color("#ff9d2e")
			bm_mat.albedo_color = bm_mat.emission
			bm_mat.emission_energy_multiplier = pulse
		if fixing_rids.has(rid):
			live_repairs[rid] = true
			var rnode: Node3D = repair_nodes.get(rid)
			if rnode == null or not is_instance_valid(rnode):
				rnode = Node3D.new()
				var panel_m := Geo.mat(Color("#9aa8b2"), 0.35, 0.72)
				var inner_m := Geo.mat(Color("#253038"), 0.65)
				var box_red := Geo.mat(Color("#c94132"), 0.52)
				var grip_m := Geo.mat(Color("#22252a"), 0.75)
				# Open hinged service hatch + red toolbox next to the machine
				Geo.box(rnode, Vector3(0.36, 0.36, 0.04), inner_m, Vector3(0.0, 0.62, 0.46), 0.005, false)
				var door_h := Geo.box(rnode, Vector3(0.34, 0.34, 0.03), panel_m, Vector3(-0.22, 0.62, 0.62), 0.005, false)
				door_h.rotation.y = -0.95
				Geo.box(rnode, Vector3(0.34, 0.16, 0.20), box_red, Vector3(0.46, 0.08, 0.48), 0.015, false)
				Geo.box(rnode, Vector3(0.18, 0.04, 0.04), grip_m, Vector3(0.46, 0.18, 0.48), 0.008, false)
				for mi_r in rnode.find_children("*", "MeshInstance3D", true, false):
					mi_r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				dyn_root.add_child(rnode)
				repair_nodes[rid] = rnode
			rnode.position = anchor

	for k_b in wear_beacons.keys():
		if not live_beacons.has(k_b):
			if is_instance_valid(wear_beacons[k_b]): wear_beacons[k_b].queue_free()
			wear_beacons.erase(k_b)
	for k_r in repair_nodes.keys():
		if not live_repairs.has(k_r):
			if is_instance_valid(repair_nodes[k_r]): repair_nodes[k_r].queue_free()
			repair_nodes.erase(k_r)

	if gdt <= 0.0: return
	_wear_t -= gdt
	if _wear_t > 0.0: return
	_wear_t = 0.42
	for r in sim.S.rooms:
		if r.get("par") or not sim.drm(r.type).get("machine"): continue
		var cond: float = float(r.get("cond", 100.0))
		if cond > 45.0: continue
		var anchor2: Vector3 = _machine_anchor(r)
		var is_spark: bool = (cond <= 25.0 and randf() < 0.55) or (fixing_rids.has(int(r.id)) and randf() < 0.45)
		var mi := MeshInstance3D.new(); mi.mesh = _wear_mesh
		mi.material_override = _wear_spark_mat if is_spark else _wear_smoke_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dyn_root.add_child(mi)
		mi.global_position = anchor2 + Vector3(randf_range(-0.24, 0.24), 1.12, randf_range(-0.24, 0.24))
		_fx.append({"n": mi, "t": 0.0, "v": Vector3(randf_range(-0.65, 0.65), 2.05, randf_range(-0.65, 0.65)), "life": 0.72})

func _sync_ruins(gdt: float) -> void:
	if sim == null or sim.S.is_empty(): return
	var ruins: Array = sim.S.get("ruins", [])
	var live := {}
	for rn in ruins:
		var rid: int = int(rn.get("id", -1))
		live[rid] = true
		var node: Node3D = ruin_nodes.get(rid)
		if node == null or not is_instance_valid(node):
			node = Node3D.new()
			var rw: float = float(rn.get("w", 3))
			var rh: float = float(rn.get("h", 3))
			var cx: float = float(rn.get("x", 0)) + rw * 0.5
			var cz: float = float(rn.get("y", 0)) + rh * 0.5
			var scorch_m := Geo.mat(Color(0.18, 0.17, 0.16, 0.88), 0.95)
			scorch_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			var char_m := Geo.mat(Color("#2d2c2e"), 0.85, 0.25)
			var ylw_m := Geo.mat(Color("#e8a928"), 0.55)
			var blk_m := Geo.mat(Color("#242428"), 0.75)
			# Scorched slab on floor + knocked-over charred chassis + 4 corner safety cones
			Geo.box(node, Vector3(maxf(1.4, rw - 1.3), 0.024, maxf(1.4, rh - 1.3)), scorch_m, Vector3(0.0, 0.014, 0.0), 0.008, false)
			var hull := Geo.box(node, Vector3(0.86, 0.52, 0.72), char_m, Vector3(0.0, 0.28, 0.0), 0.04, false)
			hull.rotation = Vector3(0.16, 0.38, -0.22)
			var drum := Geo.cyl(node, 0.16, 0.18, 0.56, char_m, Vector3(-0.48, 0.20, 0.26), 10)
			drum.rotation = Vector3(1.15, 0.4, 0.3)
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					var bx: float = sx * (rw * 0.5 - 0.85)
					var bz: float = sz * (rh * 0.5 - 0.85)
					Geo.cyl(node, 0.055, 0.085, 0.42, ylw_m, Vector3(bx, 0.21, bz), 8)
					Geo.cyl(node, 0.068, 0.074, 0.10, blk_m, Vector3(bx, 0.10, bz), 8)
			var lbl := Label3D.new()
			lbl.font = UIKit.font_800
			lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			lbl.font_size = 34
			lbl.pixel_size = 0.0046
			lbl.outline_size = 10
			lbl.outline_modulate = Color("#241210")
			lbl.modulate = Color("#ffd5a6")
			var rname: String = str(sim.drm(str(rn.get("type", ""))).get("name", "Кабинет"))
			lbl.text = "💥 %s\nВосстановить: $%d" % [rname, int(rn.get("rebuild_cost", 500))]
			lbl.position = Vector3(0.0, 1.25, 0.0)
			node.set_meta("lbl", lbl)
			node.add_child(lbl)
			for mi_z in node.find_children("*", "MeshInstance3D", true, false):
				mi_z.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.position = Vector3(cx, 0.0, cz)
			dyn_root.add_child(node)
			ruin_nodes[rid] = node
		var rl_lbl = node.get_meta("lbl", null)
		if rl_lbl is Label3D:
			var rzoom: float = float(cam.size) if cam != null else 24.0
			rl_lbl.pixel_size = clampf(0.0046 + maxf(0.0, rzoom - 30.0) * 0.00024, 0.0046, 0.0092)
		if gdt > 0.0 and randf() < gdt * 2.2 and _wear_mesh != null:
			var sm_mi := MeshInstance3D.new(); sm_mi.mesh = _wear_mesh
			sm_mi.material_override = _wear_smoke_mat
			sm_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			dyn_root.add_child(sm_mi)
			sm_mi.global_position = node.position + Vector3(randf_range(-0.35, 0.35), 0.45, randf_range(-0.35, 0.35))
			_fx.append({"n": sm_mi, "t": 0.0, "v": Vector3(randf_range(-0.18, 0.18), 1.35, randf_range(-0.18, 0.18)), "life": 0.95, "float_up": true})
	for old_id in ruin_nodes.keys():
		if not live.has(old_id):
			if is_instance_valid(ruin_nodes[old_id]): ruin_nodes[old_id].queue_free()
			ruin_nodes.erase(old_id)

func spawn_explosion_fx(cx: float, cz: float) -> void:
	if _wear_mesh == null:
		_wear_mesh = SphereMesh.new(); _wear_mesh.radius = 0.055; _wear_mesh.height = 0.10; _wear_mesh.radial_segments = 6; _wear_mesh.rings = 3
		_wear_smoke_mat = Geo.mat(Color(0.28, 0.28, 0.30, 0.65), 0.85); _wear_smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var blast_m := Geo.mat(Color("#ff7426"), 0.3)
	blast_m.emission_enabled = true; blast_m.emission = Color("#ff5210"); blast_m.emission_energy_multiplier = 2.0
	for i in 14:
		var mi := MeshInstance3D.new(); mi.mesh = _wear_mesh
		mi.material_override = blast_m if i < 8 else _wear_smoke_mat
		mi.scale = Vector3.ONE * (2.1 if i < 6 else 1.4)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dyn_root.add_child(mi)
		mi.global_position = Vector3(cx + randf_range(-0.35, 0.35), 0.75, cz + randf_range(-0.35, 0.35))
		var ang := TAU * float(i) / 14.0
		_fx.append({"n": mi, "t": 0.0, "v": Vector3(cos(ang) * randf_range(1.2, 2.6), randf_range(2.2, 4.2), sin(ang) * randf_range(1.2, 2.6)), "life": 0.95})

func _sync_ghosts(_gdt: float) -> void:
	if sim == null or sim.S.is_empty(): return
	var ghosts: Array = sim.S.get("ghosts", [])
	if ghosts.is_empty() and ghost_nodes.is_empty(): return
	if _ghost_body_mesh == null:
		_ghost_body_mesh = SphereMesh.new(); _ghost_body_mesh.radius = 0.26; _ghost_body_mesh.height = 0.62; _ghost_body_mesh.radial_segments = 12; _ghost_body_mesh.rings = 6
		_ghost_tail_mesh = CylinderMesh.new(); _ghost_tail_mesh.top_radius = 0.24; _ghost_tail_mesh.bottom_radius = 0.05; _ghost_tail_mesh.height = 0.46; _ghost_tail_mesh.radial_segments = 10; _ghost_tail_mesh.rings = 1
		_ghost_eye_mesh = SphereMesh.new(); _ghost_eye_mesh.radius = 0.035; _ghost_eye_mesh.height = 0.07; _ghost_eye_mesh.radial_segments = 6; _ghost_eye_mesh.rings = 3
		_ghost_mat = Geo.mat(Color(0.56, 0.96, 1.0, 0.58), 0.25)
		_ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ghost_mat.emission_enabled = true; _ghost_mat.emission = Color(0.32, 0.88, 0.96); _ghost_mat.emission_energy_multiplier = 1.15
		_ghost_eye_mat = Geo.mat(Color(0.05, 0.12, 0.16), 0.2)
	var live := {}
	var t_sec := Time.get_ticks_msec() / 1000.0
	for g in ghosts:
		var gid: int = int(g.id)
		live[gid] = true
		var node: Node3D = ghost_nodes.get(gid)
		if node == null or not is_instance_valid(node):
			node = Node3D.new()
			var head_mi := MeshInstance3D.new(); head_mi.mesh = _ghost_body_mesh; head_mi.material_override = _ghost_mat; head_mi.position = Vector3(0, 1.12, 0); head_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var tail_mi := MeshInstance3D.new(); tail_mi.mesh = _ghost_tail_mesh; tail_mi.material_override = _ghost_mat; tail_mi.position = Vector3(0, 0.72, 0); tail_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.add_child(head_mi); node.add_child(tail_mi)
			for sx in [-1.0, 1.0]:
				var eye := MeshInstance3D.new(); eye.mesh = _ghost_eye_mesh; eye.material_override = _ghost_eye_mat
				eye.position = Vector3(sx * 0.085, 1.18, 0.22); eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				node.add_child(eye)
			dyn_root.add_child(node)
			ghost_nodes[gid] = node
		var bob := sin(t_sec * 3.4 + float(gid)) * 0.11
		node.position = Vector3(float(g.x) + 0.5, 0.14 + bob, float(g.y) + 0.5)
		var dx := float(g.tx) - float(g.x); var dy := float(g.ty) - float(g.y)
		if absf(dx) + absf(dy) > 0.05:
			node.rotation.y = atan2(dx, dy)
	for gid in ghost_nodes.keys():
		if not live.has(gid):
			if is_instance_valid(ghost_nodes[gid]): ghost_nodes[gid].queue_free()
			ghost_nodes.erase(gid)

# ---------- room machine animation (port of r3d animRooms) ----------
var room_k = {}       # room id -> target k this frame (from patients in treatment)
var room_kk = {}      # smoothed
var anim_t = 0.0
func set_room_k(rid, k: float, direct: bool) -> void:
	if rid == null: return
	room_k[rid] = {"k": k, "d": direct}

var emotes = []
func _emote(pos: Vector3, txt: String) -> void:
	var key = {"💀": "x_skull", "💚": "x_heart_green"}.get(txt, "x_sparkle")
	var l = Sprite3D.new()
	l.texture = load("res://assets/icons/%s.png" % key)
	l.pixel_size = 0.005
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.shaded = false; l.no_depth_test = true
	l.position = pos + Vector3(0, 2.0, 0)
	add_child(l)
	emotes.append({"n": l, "t": 0.0})


func _tick_emotes(gdt: float) -> void:
	for i in range(emotes.size() - 1, -1, -1):
		var m = emotes[i]
		if not is_instance_valid(m.n):
			emotes.remove_at(i); continue
		if m.has("story"):
			if not DisCue.StorySymptoms.tick_effect(m, gdt):
				m.n.queue_free(); emotes.remove_at(i)
			continue
		m.t += gdt
		m.n.position.y += gdt * 0.5
		m.n.modulate.a = clampf(2.0 - m.t, 0.0, 1.0)
		if m.t > 2.0:
			m.n.queue_free(); emotes.remove_at(i)

func on_died(id) -> void:
	if not puppets.has(id) or not puppets[id].visible: return
	var body: Node3D = puppets[id]
	_emote(body.position, "💀")
	for k in puppets:
		if k == id: continue
		var q = puppets[k]
		if q.visible and q.position.distance_to(body.position) < 4.5:
			q.shock_t = 1.6
			q.shock_at = body.position

func on_healed(id) -> void:
	if not puppets.has(id) or not puppets[id].visible: return
	var p: CharPuppet = puppets[id]
	var effect := DisCue.StorySymptoms.cure_effect(self, p)
	if effect.is_empty(): _emote(p.position, "💚")
	else: emotes.append(effect)
	spawn_confetti(p.position)

func spawn_confetti(at: Vector3) -> void:
	if _wear_mesh == null:
		_wear_mesh = SphereMesh.new(); _wear_mesh.radius = 0.045; _wear_mesh.height = 0.08; _wear_mesh.radial_segments = 6; _wear_mesh.rings = 3
	var cols := [Color("#54d990"), Color("#ffd15c"), Color("#5ec4ff"), Color("#ff85a2")]
	for i in 10:
		var mi := MeshInstance3D.new(); mi.mesh = _wear_mesh
		mi.material_override = Geo.mat(cols[i % cols.size()], 0.45)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dyn_root.add_child(mi)
		mi.global_position = at + Vector3(0, 1.65, 0)
		var ang := TAU * float(i) / 10.0
		_fx.append({"n": mi, "t": 0.0, "v": Vector3(cos(ang) * 1.1, randf_range(1.6, 2.8), sin(ang) * 1.1), "life": 0.95})

func spawn_sneeze_fx(x: float, y: float) -> void:
	if _wear_mesh == null:
		_wear_mesh = SphereMesh.new(); _wear_mesh.radius = 0.055; _wear_mesh.height = 0.10; _wear_mesh.radial_segments = 6; _wear_mesh.rings = 3
	var sneeze_mat := Geo.mat(Color(0.46, 0.88, 0.26, 0.72), 0.65)
	sneeze_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for i in 8:
		var mi := MeshInstance3D.new(); mi.mesh = _wear_mesh
		mi.material_override = sneeze_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dyn_root.add_child(mi)
		mi.global_position = Vector3(x + 0.5, 1.45, y + 0.5)
		var ang := TAU * float(i) / 8.0
		_fx.append({"n": mi, "t": 0.0, "v": Vector3(cos(ang) * 0.95, randf_range(0.4, 1.1), sin(ang) * 0.95), "life": 0.85})

func spawn_hearts_fx(x: float, y: float, count := 5) -> void:
	var cols := [Color("#ff527b"), Color("#ff82a9"), Color("#ff2e63"), Color("#ffa8c5")]
	var hm := SphereMesh.new(); hm.radius = 0.068; hm.height = 0.12; hm.radial_segments = 8; hm.rings = 4
	for i in count:
		var mi := MeshInstance3D.new(); mi.mesh = hm
		var mat := Geo.mat(cols[i % cols.size()], 0.35)
		mat.emission_enabled = true; mat.emission = cols[i % cols.size()] * 0.65
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dyn_root.add_child(mi)
		var ang := TAU * float(i) / float(maxi(1, count))
		mi.global_position = Vector3(x + 0.5 + cos(ang) * 0.22, 1.55 + float(i % 3) * 0.12, y + 0.5 + sin(ang) * 0.22)
		_fx.append({"n": mi, "t": -float(i) * 0.07, "v": Vector3(cos(ang) * 0.35, 2.35 + float(i % 2) * 0.4, sin(ang) * 0.35), "life": 0.95, "float_up": true})

func _sync_tryst_scene(_gdt: float) -> void:
	if sim == null or sim.S.is_empty(): return
	var tr = sim.S.get("tryst_scene")
	if not (tr is Dictionary) or tr.get("phase") != "active":
		if tryst_node != null and is_instance_valid(tryst_node):
			tryst_node.queue_free()
		tryst_node = null
		return
	var a = sim.staff_by_id(tr.get("a"))
	var b = sim.staff_by_id(tr.get("b"))
	var sr = sim.room_by_id(tr.get("room"))
	if a == null or b == null or sr == null:
		if tryst_node != null and is_instance_valid(tryst_node): tryst_node.queue_free()
		tryst_node = null
		return
	var inside: bool = sim.roomAt(roundi(float(a.x)), roundi(float(a.y))) == sr and sim.roomAt(roundi(float(b.x)), roundi(float(b.y))) == sr
	if not inside:
		if tryst_node != null and is_instance_valid(tryst_node): tryst_node.visible = false
		return
	if tryst_node == null or not is_instance_valid(tryst_node):
		tryst_node = Node3D.new()
		var frame_m := Geo.mat(Color("#7a5234"), 0.55)
		var cloth_a := Geo.mat(Color("#f7d6de"), 0.72)
		var cloth_b := Geo.mat(Color("#fff5eb"), 0.72)
		# Cute 3-panel folding medical privacy screen shaking in front of the couple!
		for pi in 3:
			var px: float = (float(pi) - 1.0) * 0.42
			var panel_n := Node3D.new()
			panel_n.position = Vector3(px, 0.0, 0.36 + (0.06 if pi == 1 else 0.0))
			panel_n.rotation.y = (float(pi) - 1.0) * -0.26
			Geo.box(panel_n, Vector3(0.40, 1.24, 0.04), frame_m, Vector3(0, 0.66, 0), 0.01, false)
			Geo.box(panel_n, Vector3(0.34, 1.08, 0.05), cloth_a if pi % 2 == 0 else cloth_b, Vector3(0, 0.68, 0), 0.008, false)
			tryst_node.add_child(panel_n)
		var sign_l := Label3D.new()
		sign_l.font = UIKit.font_800
		sign_l.text = "ЗАНЯТО"
		sign_l.font_size = 44
		sign_l.pixel_size = 0.0075
		sign_l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sign_l.modulate = Color("#ffd9e4")
		sign_l.outline_size = 12
		sign_l.outline_modulate = Color("#4a1525")
		sign_l.position = Vector3(0, 2.15, 0.25)
		tryst_node.add_child(sign_l)
		dyn_root.add_child(tryst_node)
	tryst_node.visible = true
	var t_ms: float = Time.get_ticks_msec() / 1000.0
	var cx: float = (float(a.x) + float(b.x)) * 0.5 + 0.5
	var cz: float = (float(a.y) + float(b.y)) * 0.5 + 0.5
	var shake_x: float = sin(t_ms * 26.0) * 0.045
	tryst_node.position = Vector3(cx + shake_x, 0.0, cz)
	tryst_node.rotation.z = sin(t_ms * 22.0) * 0.055

func spawn_thrown_prop(sx: float, sy: float, tx: float, ty: float, prop_kind: String, victim_id: int) -> void:
	var n := Node3D.new()
	match prop_kind:
		"boot":
			var bm := Geo.mat(Color("#5c361e"), 0.55)
			var sole_m := Geo.mat(Color("#221b18"), 0.75)
			Geo.box(n, Vector3(0.16, 0.28, 0.16), bm, Vector3(0, 0.08, 0), 0.02, false)
			Geo.box(n, Vector3(0.17, 0.12, 0.30), bm, Vector3(0, -0.04, 0.07), 0.02, false)
			Geo.box(n, Vector3(0.18, 0.04, 0.32), sole_m, Vector3(0, -0.11, 0.07), 0.01, false)
		"mug":
			var cm := Geo.mat(Color("#f7f4ec"), 0.3)
			var cof := Geo.mat(Color("#4a2916"), 0.25)
			Geo.cyl(n, 0.10, 0.09, 0.22, cm, Vector3.ZERO, 12)
			Geo.cyl(n, 0.085, 0.085, 0.03, cof, Vector3(0, 0.10, 0), 10)
			Geo.box(n, Vector3(0.04, 0.14, 0.07), cm, Vector3(0.11, 0.0, 0), 0.01, false)
		"pillow":
			var pm := Geo.mat(Color("#fff5f8"), 0.78)
			Geo.box(n, Vector3(0.36, 0.14, 0.28), pm, Vector3.ZERO, 0.05, false)
		"wrench":
			var wm := Geo.mat(Color("#9aa8b2"), 0.28, 0.75)
			Geo.box(n, Vector3(0.07, 0.36, 0.04), wm, Vector3.ZERO, 0.01, false)
			Geo.box(n, Vector3(0.16, 0.10, 0.05), wm, Vector3(0, 0.17, 0), 0.01, false)
		_:
			var slm := Geo.mat(Color("#e85d75"), 0.6)
			Geo.box(n, Vector3(0.15, 0.08, 0.30), slm, Vector3.ZERO, 0.03, false)
	dyn_root.add_child(n)
	var p0 := Vector3(sx + 0.5, 1.25, sy + 0.5)
	var p1 := Vector3(tx + 0.5, 1.32, ty + 0.5)
	n.global_position = p0
	projectiles.append({
		"n": n,
		"p0": p0,
		"p1": p1,
		"t": 0.0,
		"dur": 0.44,
		"victim": victim_id,
	})

func _tick_projectiles(gdt: float) -> void:
	for i in range(projectiles.size() - 1, -1, -1):
		var pr: Dictionary = projectiles[i]
		var node: Node3D = pr.get("n")
		if node == null or not is_instance_valid(node):
			projectiles.remove_at(i)
			continue
		pr.t = float(pr.t) + gdt
		var dur: float = maxf(0.15, float(pr.dur))
		var u: float = clampf(float(pr.t) / dur, 0.0, 1.0)
		var p0: Vector3 = pr.p0
		var p1: Vector3 = pr.p1
		var vid: int = int(pr.get("victim", -1))
		if puppets.has(vid) and is_instance_valid(puppets[vid]) and puppets[vid].visible:
			p1 = puppets[vid].global_position + Vector3(0, 1.28, 0)
		var cur: Vector3 = p0.lerp(p1, u) + Vector3(0, sin(u * PI) * 1.15, 0)
		node.global_position = cur
		node.rotation = Vector3(u * 14.0, u * 7.5, u * 9.0)
		if u >= 1.0:
			if puppets.has(vid) and is_instance_valid(puppets[vid]):
				var vp: CharPuppet = puppets[vid]
				vp.shock_t = 1.45
				vp.shock_at = p0
			# Comic star burst on impact!
			var star_mat := Geo.mat(Color("#ffd644"), 0.35)
			star_mat.emission_enabled = true; star_mat.emission = Color("#ffaa22") * 0.8
			var sm := SphereMesh.new(); sm.radius = 0.055; sm.height = 0.10; sm.radial_segments = 6; sm.rings = 3
			for k in 8:
				var mi := MeshInstance3D.new(); mi.mesh = sm; mi.material_override = star_mat
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				dyn_root.add_child(mi)
				mi.global_position = p1
				var ang := TAU * float(k) / 8.0
				_fx.append({"n": mi, "t": 0.0, "v": Vector3(cos(ang) * 1.6, randf_range(0.8, 2.2), sin(ang) * 1.6), "life": 0.55})
			node.queue_free()
			projectiles.remove_at(i)

func machine_of(rid, keys: Array):
	if wb == null or not wb.items_nodes.has(rid): return null
	for it in wb.items_nodes[rid]:
		if str(it.t.get("k", "")) in keys: return it
	return null

# 0.9.7: pump / inflate staging: patient right beside the machine (sideways to it), doctor on the other side facing
# the patient and the panel. View-only; cached per machine node.
var _stage := {}
func machine_stage(rid, keys: Array):
	var m = machine_of(rid, keys)
	if m == null: return null
	var kid = m.piv.get_instance_id()
	if _stage.has(kid): return _stage[kid]
	var T: Transform3D = m.piv.global_transform
	var c = T * Vector3.ZERO
	var r0 = sim.roomAt(int(floor(c.x)), int(floor(c.z)))
	var ok = func(v: Vector3) -> bool:
		var tx = int(floor(v.x)); var tz = int(floor(v.z))
		if not sim.walk(tx, tz) or sim.roomAt(tx, tz) != r0: return false
		var it = item_at_tile(tx, tz)
		return it == null or it.get("soft") or is_same(it, m.t)
	var res = null
	# prefer the patient on the camera-near side (bigger x+z) so the treatment reads from the default camera
	var sides = [1.0, -1.0]
	var sx = T.basis.x
	if sx.x + sx.z < 0: sides = [-1.0, 1.0]
	for sg in sides:
		var pp = T * Vector3(.62 * sg, 0, .22)
		if not ok.call(pp): continue
		var dd = T * Vector3(-.58 * sg, 0, .58)
		if not ok.call(dd): dd = T * Vector3(-.62 * sg, 0, .3)
		if not ok.call(dd): dd = T * Vector3(-.3 * sg, 0, .8)
		if not ok.call(dd): dd = T * Vector3(.3 * sg, 0, .95)
		res = {"pat": Vector3(pp.x, 0, pp.z), "doc": Vector3(dd.x, 0, dd.z), "c": Vector3(c.x, 0, c.z), "panel": T * Vector3(-.1 * sg, 1.12, .36), "T": T}
		break
	if res == null:
		var pp2 = T * Vector3(0, 0, .7); var dd2 = T * Vector3(.75, 0, .7)
		res = {"pat": Vector3(pp2.x, 0, pp2.z), "doc": Vector3(dd2.x, 0, dd2.z), "c": Vector3(c.x, 0, c.z), "panel": T * Vector3(.25, 1.05, .32), "T": T}
	_stage[kid] = res
	return res

# The light under the lamp of an operating table while they work: a cone of it, seen in the air.
func _lamp_light(lamp: MeshInstance3D, k: float) -> void:
	var cone: MeshInstance3D = lamp.get_node_or_null("light")
	if cone == null:
		if k <= .01: return
		cone = MeshInstance3D.new()
		cone.name = "light"
		var shape := CylinderMesh.new()
		shape.top_radius = .20; shape.bottom_radius = .40; shape.height = .74
		shape.radial_segments = 20; shape.rings = 1; shape.cap_top = false; shape.cap_bottom = false
		cone.mesh = shape
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		var fade := GradientTexture2D.new()
		fade.gradient = Gradient.new()
		fade.gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, .45), Color(1, 1, 1, 0)])
		fade.gradient.offsets = PackedFloat32Array([0.0, .5, 1.0])
		fade.width = 4; fade.height = 64
		fade.fill_from = Vector2.ZERO; fade.fill_to = Vector2(0, .5)     # the side of a cylinder has the upper half of the picture
		m.albedo_texture = fade
		cone.material_override = m
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lamp.add_child(cone)
		cone.position = Vector3(0, -.39, 0)
	cone.visible = k > .01
	cone.material_override.albedo_color = Color(1.0, .95, .78, .17 * k)

func _anim_rooms(gdt: float) -> void:
	if wb == null: return
	anim_t += gdt
	for rid in wb.parts:
		var P: Dictionary = wb.parts[rid]
		if P.is_empty(): continue
		var a = room_k.get(rid)
		var k: float = float(a.k) if a != null else 0.0
		var kk: float = k if (a != null and bool(a.d)) else lerpf(float(room_kk.get(rid, 0.0)), k, minf(1.0, gdt * 4.0))
		room_kk[rid] = kk
		var act: bool = a != null and kk > 0.02
		var now_ms: float = anim_t * 1000.0
		for part_nm in P:
			for mi in P[part_nm]:
				if not is_instance_valid(mi): continue
				var base: Transform3D = mi.get_meta("base_xf")
				match str(part_nm):
					"slide":
						mi.global_transform = Transform3D(base.basis, base.origin - base.basis.z.normalized() * CharPuppet.SLIDE * kk)
					"glow", "uv", "xglow":
						var m = _own_mat(mi)
						if m:
							var e: float = .4 + ((.6 + .6 * sin(now_ms / 120.0)) if act else 0.0)
							if part_nm == "uv": e = 1.6 if act else .3
							if part_nm == "xglow": e = (.8 + .4 * sin(now_ms / 90.0)) if act else .2
							m.emission_energy_multiplier = e
					"needle":
						mi.global_transform = base * Transform3D(Basis(Vector3(0, 0, 1), sin(now_ms / 200.0) * .9 * kk if act else 0.0), Vector3.ZERO)
					"piston":
						mi.global_transform = Transform3D(base.basis, base.origin + Vector3(0.0, sin(anim_t * 9.5) * 0.085 * kk, 0.0))
					"lever":
						mi.global_transform = base * Transform3D(Basis(Vector3.RIGHT, sin(anim_t * 4.8) * 0.42 * kk), Vector3.ZERO)
					"beacon":
						var mb = _own_mat(mi)
						if mb:
							mb.emission_energy_multiplier = (0.75 + 1.55 * absf(sin(anim_t * 6.8))) if act else 0.10
					"halo_bob":
						var tilt: float = sin(anim_t * 4.4) * 0.06 * kk
						mi.global_transform = Transform3D(base.basis.rotated(Vector3.RIGHT, tilt), base.origin + Vector3(0.0, sin(anim_t * 8.0) * 0.055 * kk, 0.0))
					"tesla_orb":
						var mo = _own_mat(mi)
						if mo:
							mo.emission_energy_multiplier = (0.55 + 2.35 * absf(sin(anim_t * 15.0 + float(mi.get_index())))) if act else 0.14
					"xray_arm":
						mi.global_transform = Transform3D(base.basis, base.origin + Vector3(0.0, sin(anim_t * 3.2) * 0.16 * kk, 0.0))
					"centrifuge":
						mi.global_transform = base * Transform3D(Basis(Vector3.UP, anim_t * 13.0 if act else 0.0), Vector3.ZERO)
					"pod_ring":
						mi.global_transform = Transform3D(base.basis, base.origin + Vector3(0.0, (0.42 + 0.42 * sin(anim_t * 3.6)) * kk, 0.0))
						var mp = _own_mat(mi)
						if mp: mp.emission_energy_multiplier = 1.95 if act else 0.18
					"surg_lamp":
						var ml = _own_mat(mi)
						if ml: ml.emission_energy_multiplier = 2.15 if act else 0.42
						_lamp_light(mi, kk if act else 0.0)
					"prism_spin":
						var rot_b: Basis = Basis(Vector3.UP, anim_t * 2.8 if act else 0.0) * Basis(Vector3.RIGHT, sin(anim_t * 1.9) * 0.35 if act else 0.0)
						mi.global_transform = Transform3D(base.basis * rot_b, base.origin + Vector3(0.0, 0.04 * absf(sin(anim_t * 3.0)) * kk, 0.0))
						var mpr = _own_mat(mi)
						if mpr:
							mpr.emission = Color.from_hsv(fmod(anim_t * 0.55, 1.0), 0.78, 1.0) if act else Color("#46d4ff")
							mpr.emission_energy_multiplier = 2.1 if act else 0.25
					"spark":
						mi.visible = (not act) or randf() < .6
					"podglass":
						var m2 = _own_mat(mi)
						if m2: m2.albedo_color.a = .25 + (.35 * absf(sin(now_ms / 300.0)) if act else 0.0)
					"fish":
						mi.global_transform = Transform3D(base.basis, base.origin + base.basis.x.normalized() * sin(now_ms / 900.0 + mi.get_index() * 2) * .12)
		if act and gdt > 0.0 and rid is int and int(floor(anim_t * 2.0)) != int(floor((anim_t - gdt) * 2.0)):
			var rm_obj = sim.room_by_id(rid)
			if rm_obj != null:
				_emit_treatment_fx(rm_obj)
	room_k.clear()
	for piv in _scan_lines.keys():
		if not is_instance_valid(piv):
			_scan_lines.erase(piv)
			continue
		var line: Decal = _scan_lines[piv]
		var k: float = line.get_meta("k", 0.0)
		line.visible = k > .02
		line.emission_energy = k * (2.6 + .5 * sin(anim_t * 9.0))
		line.set_meta("k", 0.0)

func _emit_treatment_fx(r: Dictionary) -> void:
	if not str(r.type) in ["pump", "inflate", "colors", "electro"]: return
	if _wear_mesh == null:
		_wear_mesh = SphereMesh.new(); _wear_mesh.radius = 0.055; _wear_mesh.height = 0.10; _wear_mesh.radial_segments = 6; _wear_mesh.rings = 3
	var m_info = machine_of(r.id, ["pumpmachine", "inflator", "elchair", "shelf"])
	var org: Vector3 = (m_info.piv.global_position if m_info != null and is_instance_valid(m_info.piv) else Vector3(float(r.x) + float(r.w) * 0.5, 0.0, float(r.y) + float(r.h) * 0.5))
	var col := Color(0.95, 0.97, 1.0, 0.72)
	if r.type == "colors":
		col = Color.from_hsv(fmod(anim_t * 0.73, 1.0), 0.75, 1.0)
		col.a = 0.85
	elif r.type == "electro":
		col = Color(0.45, 0.88, 1.0, 0.85)
	var mat := Geo.mat(col, 0.4)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = Color(col.r, col.g, col.b) * 0.7
	var mi := MeshInstance3D.new()
	mi.mesh = _wear_mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dyn_root.add_child(mi)
	mi.global_position = org + Vector3(randf_range(-0.22, 0.22), 1.38, randf_range(-0.22, 0.22))
	_fx.append({"n": mi, "t": 0.0, "v": Vector3(randf_range(-0.35, 0.35), 1.45, randf_range(-0.35, 0.35)), "life": 0.65, "float_up": true})

func _own_mat(mi: MeshInstance3D) -> StandardMaterial3D:
	if mi.has_meta("own_mat"): return mi.get_meta("own_mat")
	var m = mi.mesh.surface_get_material(0)
	if m == null: return null
	var d: StandardMaterial3D = m.duplicate()
	mi.set_surface_override_material(0, d)
	mi.set_meta("own_mat", d)
	return d

func puppet_at_screen(screen_pos: Vector2, max_px := 40.0):
	if cam == null: return null
	var best = null
	var bd = max_px
	for id in puppets:
		var p: CharPuppet = puppets[id]
		if not p.visible: continue
		var sp = cam.unproject_position(p.global_position + Vector3(0, 0.9, 0))
		var dd = sp.distance_to(screen_pos)
		if dd < bd:
			bd = dd; best = id
	return best
func _flat(parent: Node3D, rc: Rect2, m: Material, y: float) -> void:
	var mi = MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = rc.size
	mi.mesh = pm; mi.material_override = m; mi.position = Vector3(rc.position.x + rc.size.x / 2.0, y, rc.position.y + rc.size.y / 2.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)



# 1.0.0: a toilet left dirty by a diarrhea patient: brown smears on and around the bowl, flies, stink lines
func _wc_node(r):
	if wb == null or not wb.items_nodes.has(r.id): return null
	for it in wb.items_nodes[r.id]:
		if str(it.t.get("k", "")) == "wc": return it.piv
	return null
func _sync_dirty_wc(gdt: float) -> void:
	var T = Time.get_ticks_msec() / 1000.0
	var live = {}
	for r in sim.S.rooms:
		if r.type != "toilet" or not r.get("dirty"): continue
		live[r.id] = true
		var fx = dirty_fx.get(r.id)
		if fx == null or not is_instance_valid(fx.n):
			var piv = _wc_node(r)
			if piv == null or r.get("sp") == null or r.sp.get("patient") == null: continue
			fx = _mk_dirty(piv, Vector3(float(r.sp.patient.x) + 0.5, 0, float(r.sp.patient.y) + 0.5))
			if OS.get_environment("DBG_WC") != "": print("WC dirty room ", r.id, " t ", snappedf(sim.S.t, 0.1), " frame ", Engine.get_process_frames())
			dirty_fx[r.id] = fx
		for i in fx.flies.size():
			var f: Node3D = fx.flies[i]
			var a = T * (2.6 + i * 0.7) + i * 2.1
			f.position = fx.c + Vector3(cos(a) * (0.22 + 0.05 * sin(T * 3.0 + i)), 0.55 + 0.12 * sin(T * 4.3 + i * 1.7), sin(a * 1.3) * 0.2)
		for i in fx.stink.size():
			var sl: Node3D = fx.stink[i]
			var u = fmod(T * 0.5 + i / 3.0, 1.0)
			sl.position = fx.c + Vector3(-0.12 + i * 0.12, 0.55 + u * 0.5, 0.05)
			sl.get_meta("m").albedo_color.a = sin(u * PI) * 0.85
	for id in dirty_fx.keys():
		if not live.has(id):
			if is_instance_valid(dirty_fx[id].n): dirty_fx[id].n.queue_free()
			dirty_fx.erase(id)
			if OS.get_environment("DBG_WC") != "": print("WC clean room ", id, " t ", snappedf(sim.S.t, 0.1), " frame ", Engine.get_process_frames())
func _mk_dirty(piv: Node3D, c: Vector3) -> Dictionary:
	var n = Node3D.new(); dyn_root.add_child(n)
	var fwd: Vector3 = Vector3(0, 0, 1)   # the bowl faces the tile in front of it (+y in the sim), like its visitor
	var br = Geo.mat(Color(0.24, 0.13, 0.05), 0.3)
	var br2 = Geo.mat(Color(0.3, 0.18, 0.07), 0.35)
	var rng = RandomNumberGenerator.new(); rng.seed = int(c.x * 100 + c.z * 7)
	# smears on the rim / seat and running down the front of the bowl
	for i in 6:
		var a = rng.randf_range(-1.2, 1.2)
		var pos = c + fwd * (0.1 + rng.randf_range(0, 0.14)) + fwd.cross(Vector3.UP) * sin(a) * 0.15 + Vector3(0, 0.47 + rng.randf_range(-0.01, 0.02), 0)
		var mi = MeshInstance3D.new(); var sm = SphereMesh.new(); sm.radius = rng.randf_range(0.03, 0.05); sm.height = sm.radius * 0.7
		mi.mesh = sm; mi.material_override = br if i % 2 == 0 else br2; n.add_child(mi); mi.global_position = pos
	for i in 3:
		var mi = MeshInstance3D.new(); var bm = BoxMesh.new(); bm.size = Vector3(0.03, rng.randf_range(0.12, 0.22), 0.012)
		mi.mesh = bm; mi.material_override = br; n.add_child(mi)
		mi.global_position = c + fwd * 0.27 + fwd.cross(Vector3.UP) * (-0.08 + i * 0.08) + Vector3(0, 0.3, 0)
	# splats on the floor round the bowl
	for i in 5:
		var mi = MeshInstance3D.new(); var cm = CylinderMesh.new(); var rr = rng.randf_range(0.04, 0.1)
		cm.top_radius = rr; cm.bottom_radius = rr; cm.height = 0.008; cm.radial_segments = 9; cm.rings = 1
		mi.mesh = cm; mi.material_override = br if i % 2 else br2; n.add_child(mi)
		mi.scale = Vector3(rng.randf_range(0.6, 1.3), 1, rng.randf_range(0.5, 1.0)); mi.rotation.y = rng.randf_range(0, TAU)
		var a = rng.randf_range(-1.6, 1.6)
		mi.global_position = c + fwd * (0.32 + rng.randf_range(0, 0.3)) + fwd.cross(Vector3.UP) * sin(a) * 0.35 + Vector3(0, 0.005, 0)
	var flies = []
	var fm = Geo.mat(Color(0.05, 0.05, 0.05), 0.4)
	for i in 4:
		var f = MeshInstance3D.new(); var fs = SphereMesh.new(); fs.radius = 0.014; fs.height = 0.024; fs.radial_segments = 5; fs.rings = 2
		f.mesh = fs; f.material_override = fm; n.add_child(f); flies.append(f)
	var stink = []
	for i in 3:
		var l = Node3D.new()
		var sm2 = Geo.mat(Color(0.5, 0.62, 0.18, 0.8), 0.6); sm2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		for k in 4:
			var b = MeshInstance3D.new(); var bx = BoxMesh.new(); bx.size = Vector3(0.012, 0.07, 0.012)
			b.mesh = bx; b.material_override = sm2; b.position = Vector3(0.02 * (1 if k % 2 == 0 else -1), k * 0.06, 0); b.rotation.z = 0.5 * (1 if k % 2 == 0 else -1)
			b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			l.add_child(b)
		l.set_meta("m", sm2)
		n.add_child(l); stink.append(l)
	n.position = Vector3.ZERO
	return {"n": n, "c": c, "flies": flies, "stink": stink}
