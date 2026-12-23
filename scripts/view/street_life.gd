# Animated Two Point-style boulevard life outside the hospital:
# retro sedans, city taxis, cozy loaf vans, and strolling townsfolk on the far park sidewalk.
# Purely visual (consumes zero Sim RNG and casts zero directional shadows for high mobile FPS).
class_name StreetLife
extends Node3D

const Expansion = preload("res://scripts/sim/hospital_expansion.gd")

var cars: Array[Dictionary] = []
var walkers: Array[Dictionary] = []
# Three townsfolk on the far sidewalk (z = H + 5.40 .. 6.85). What stands on it, from the entrance, m; world_build.gd
# puts it there: two benches along the hedge at H + 6.38, a lamp by the curb at H + 5.55.
const FAR_BENCHES := [-5.2, 5.8]
const FAR_LAMP := -8.5
const WALK_PACE := 0.92      # the same for everybody: nobody catches up, and opposite walkers always meet at one place
const WALK_BEYOND := 20.0    # m past the map's sides where they turn up and leave: out of sight at the default zoom
static var people := DisplayServer.get_name() != "headless"   # headless runs skip the models; checks switch it on
var _ent_x := 0.0
var _built_w := -1
var _built_h := -1
var _weather_mm: MultiMeshInstance3D
var _weather_kind := ""
var _weather_t := 0.0
var _weather_pts: Array[Dictionary] = []
var _mats := {}
static var _shadow_mat: StandardMaterial3D

func _ensure_mats() -> void:
	if not _mats.is_empty(): return
	_mats.tire = Geo.mat(Color("#2b2623"), 0.84)
	_mats.brass = Geo.mat(Color("#cfa358"), 0.34, 0.65)
	_mats.chrome = Geo.mat(Color("#c9bca6"), 0.32, 0.55)
	_mats.glass = Geo.mat(Color("#47585e"), 0.22, 0.15)
	_mats.cream = Geo.mat(Color("#dfd0b6"), 0.55)
	_mats.leather = Geo.mat(Color("#8a5836"), 0.72)
	_mats.taxi = Geo.mat(Color("#d99b38"), 0.48)
	_mats.sedan_red = Geo.mat(Color("#b0553f"), 0.48)
	_mats.van_sage = Geo.mat(Color("#66855c"), 0.52)
	_mats.sedan_olive = Geo.mat(Color("#7c8752"), 0.50)
	_mats.checker = Geo.mat(Color("#362e28"), 0.65)
	var head := Geo.mat(Color("#ffebc2"), 0.25)
	head.emission_enabled = true
	head.emission = Color("#ffd38a")
	head.emission_energy_multiplier = 0.85
	_mats.headlight = head
	var tail := Geo.mat(Color("#cc4438"), 0.35)
	tail.emission_enabled = true
	tail.emission = Color("#d9483b")
	tail.emission_energy_multiplier = 0.65
	_mats.taillight = tail
	var sign_m := Geo.mat(Color("#ffe29e"), 0.30)
	sign_m.emission_enabled = true
	sign_m.emission = Color("#ffc864")
	sign_m.emission_energy_multiplier = 0.95
	_mats.taxi_sign = sign_m

	if _shadow_mat == null:
		var grad := Gradient.new()
		grad.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
		grad.colors = PackedColorArray([Color(0.08, 0.06, 0.04, 0.36), Color(0.08, 0.06, 0.04, 0.18), Color(0.08, 0.06, 0.04, 0.0)])
		var tex := GradientTexture2D.new()
		tex.width = 48; tex.height = 48; tex.gradient = grad
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5); tex.fill_to = Vector2(1.0, 0.5)
		_shadow_mat = StandardMaterial3D.new()
		_shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shadow_mat.albedo_texture = tex
		_shadow_mat.render_priority = -2

func reset() -> void:
	for c in get_children(): c.queue_free()
	cars.clear()
	walkers.clear()
	_weather_mm = null
	_weather_kind = ""
	_weather_pts.clear()
	_built_w = -1
	_built_h = -1

func _build_for_map(W: int, H: int, ent_x: float) -> void:
	reset()
	_ent_x = ent_x
	_ensure_mats()
	_built_w = W
	_built_h = H
	var span_min := -15.0
	var span_max := float(W) + 15.0

	# 3 charming retro cars:
	# 0: Honey-amber Taxi (westbound far lane z = H + 4.30)
	# 1: Terracotta-red Retro Sedan with luggage rack (eastbound near lane z = H + 2.45)
	# 2: Sage-and-cream Cozy Loaf Van (westbound far lane z = H + 4.30, offset)
	var specs := [
		{"style": "taxi", "dir": -1.0, "z": float(H) + 4.30, "x": float(W) * 0.58, "spd": 3.45},
		{"style": "sedan", "dir": 1.0, "z": float(H) + 2.45, "x": float(W) * 0.22, "spd": 3.15},
		{"style": "van", "dir": -1.0, "z": float(H) + 4.30, "x": float(W) * 0.10 - 6.0, "spd": 2.95},
		{"style": "olive", "dir": 1.0, "z": float(H) + 2.45, "x": -9.0, "spd": 3.05},
	]
	for i in specs.size():
		var sp: Dictionary = specs[i]
		var car_data := _make_car(str(sp.style), float(sp.dir))
		var root_n: Node3D = car_data.node
		root_n.position = Vector3(float(sp.x), -0.145, float(sp.z))
		add_child(root_n)
		cars.append({
			"node": root_n,
			"body": car_data.body,
			"wheels": car_data.wheels,
			"dir": float(sp.dir),
			"z": float(sp.z),
			"x": float(sp.x),
			"spd": float(sp.spd),
			"cur_spd": float(sp.spd),
			"min_x": span_min,
			"max_x": span_max,
			"phase": float(i) * 1.9,
		})

	if not people: return
	# Start places, m from the entrance. With one pace for all, the two eastbound walkers meet the westbound one at the
	# middle between the start places (+0.3 and +12) and half a lap from there: always clear of the benches and the lamp.
	for ws in [["drumheart_v1", 1.0, -19.4], ["diarrhea_v1", 1.0, 4.0], ["echo_v1", -1.0, 20.0]]:
		var w := _make_walker("res://assets/chars/clinic/%s.glb" % ws[0], .45 * walkers.size())
		w.dir = float(ws[1])
		w.x = _ent_x + float(ws[2])
		add_child(w.node)
		walkers.append(w)
		_place_walker(w)

# The line of a walker: eastbound by the curb, westbound by the hedge, each stepping aside for what stands on it.
func lane_z(x: float, dir_x: float) -> float:
	var aside := 0.0
	for at in ([FAR_LAMP] if dir_x > 0.0 else FAR_BENCHES):
		aside = maxf(aside, 1.0 - smoothstep(0.9, 2.8, absf(x - _ent_x - at)))
	return float(_built_h) + (lerpf(5.68, 6.02, aside) if dir_x > 0.0 else lerpf(6.22, 5.86, aside))

func _place_walker(w: Dictionary) -> void:
	var z := lane_z(w.x, w.dir)
	w.node.position = Vector3(w.x, -0.11, z)
	w.node.rotation.y = atan2(w.dir * .5, lane_z(w.x + w.dir * .5, w.dir) - z)

func _make_car(style: String, dir_x: float) -> Dictionary:
	var root_n := Node3D.new()
	root_n.rotation.y = 0.0 if dir_x > 0.0 else PI
	var sh_pm := PlaneMesh.new()
	sh_pm.size = Vector2(3.45, 1.72)
	Geo.mi(root_n, sh_pm, _shadow_mat, Vector3(0, 0.012, 0), 0.0, false)

	var body := Node3D.new()
	root_n.add_child(body)
	var wheels: Array[Node3D] = []

	if style == "van":
		# Cozy retro two-tone loaf van ("Буханка")
		_nb(body, Vector3(2.96, 0.56, 1.38), _mats.van_sage, Vector3(0, 0.48, 0), 0.08)
		_nb(body, Vector3(2.82, 0.62, 1.30), _mats.cream, Vector3(0.02, 1.02, 0), 0.10)
		_nb(body, Vector3(0.06, 0.40, 1.08), _mats.glass, Vector3(1.41, 1.02, 0), 0.02)
		for side in [-1.0, 1.0]:
			for wx in [-0.72, 0.15, 0.92]:
				_nb(body, Vector3(0.52, 0.34, 0.04), _mats.glass, Vector3(wx, 1.03, side * 0.64), 0.02)
			_nb(body, Vector3(2.86, 0.055, 0.03), _mats.brass, Vector3(0, 0.74, side * 0.69), 0.01)
		_bumpers_and_lights(body, 1.48, 0.66)
	else:
		var main_m: Material = _mats.taxi if style == "taxi" else (_mats.sedan_olive if style == "olive" else _mats.sedan_red)
		# Lower fenders & hood/trunk
		_nb(body, Vector3(3.26, 0.48, 1.38), main_m, Vector3(0, 0.44, 0), 0.09)
		# Rounded greenhouse cabin
		_nb(body, Vector3(1.74, 0.48, 1.24), _mats.cream, Vector3(-0.08, 0.88, 0), 0.09)
		# Front & rear windshields
		_nb(body, Vector3(0.08, 0.34, 1.06), _mats.glass, Vector3(0.77, 0.86, 0), 0.02)
		_nb(body, Vector3(0.08, 0.32, 1.02), _mats.glass, Vector3(-0.93, 0.86, 0), 0.02)
		for side in [-1.0, 1.0]:
			_nb(body, Vector3(1.36, 0.31, 0.04), _mats.glass, Vector3(-0.08, 0.87, side * 0.61), 0.02)
			if style == "taxi":
				for ck in 5:
					_nb(body, Vector3(0.18, 0.07, 0.03), _mats.checker, Vector3(-0.56 + ck * 0.28, 0.56, side * 0.69), 0.005)
			else:
				_nb(body, Vector3(3.05, 0.04, 0.03), _mats.chrome, Vector3(0, 0.52, side * 0.69), 0.008)
		if style == "taxi":
			_nb(body, Vector3(0.36, 0.14, 0.52), _mats.taxi_sign, Vector3(0.05, 1.18, 0), 0.03)
		else:
			# Vintage brass roof rack + leather suitcase
			_nb(body, Vector3(1.05, 0.04, 0.92), _mats.brass, Vector3(-0.12, 1.14, 0), 0.01)
			_nb(body, Vector3(0.62, 0.17, 0.48), _mats.leather, Vector3(-0.14, 1.24, 0.04), 0.03)
		_bumpers_and_lights(body, 1.63, 0.66)

	for wx in [-0.96, 0.98]:
		for side in [-1.0, 1.0]:
			var wpiv := Node3D.new()
			wpiv.position = Vector3(wx, 0.26, side * 0.66)
			root_n.add_child(wpiv)
			var tire := Geo.cyl(wpiv, 0.26, 0.26, 0.20, _mats.tire, Vector3.ZERO, 14)
			tire.rotation.x = PI * 0.5
			tire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var hub := Geo.cyl(wpiv, 0.12, 0.12, 0.22, _mats.brass, Vector3.ZERO, 10)
			hub.rotation.x = PI * 0.5
			hub.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			wheels.append(wpiv)

	for mi in body.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return {"node": root_n, "body": body, "wheels": wheels}

func _nb(p: Node3D, sz: Vector3, mat: Material, pos: Vector3, r := 0.02) -> MeshInstance3D:
	var mi := Geo.box(p, sz, mat, pos, r)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

func _bumpers_and_lights(body: Node3D, half_l: float, half_w: float) -> void:
	_nb(body, Vector3(0.11, 0.11, half_w * 2.04), _mats.chrome, Vector3(half_l + 0.03, 0.27, 0), 0.03)
	_nb(body, Vector3(0.11, 0.11, half_w * 2.04), _mats.chrome, Vector3(-half_l - 0.03, 0.27, 0), 0.03)
	_nb(body, Vector3(0.05, 0.18, 0.72), _mats.brass, Vector3(half_l + 0.01, 0.43, 0), 0.01)
	for sz in [-0.46, 0.46]:
		var hl := Geo.cyl(body, 0.09, 0.09, 0.06, _mats.headlight, Vector3(half_l + 0.01, 0.46, sz), 10)
		hl.rotation.z = PI * 0.5
		hl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_nb(body, Vector3(0.05, 0.12, 0.18), _mats.taillight, Vector3(-half_l - 0.01, 0.44, sz), 0.02)

func _make_walker(glb_path: String, phase: float) -> Dictionary:
	var root_n := Node3D.new()
	var sh_pm := PlaneMesh.new()
	sh_pm.size = Vector2(0.56, 0.48)
	Geo.mi(root_n, sh_pm, _shadow_mat, Vector3(0, 0.008, 0), 0.0, false)

	var mdl: Node3D = CharPuppet.model_scene(glb_path).instantiate()
	root_n.add_child(mdl)
	var ap: AnimationPlayer = mdl.find_child("AnimationPlayer", true, false)
	if ap == null:
		ap = AnimationPlayer.new()
		mdl.add_child(ap)
	ap.root_node = ap.get_path_to(mdl)
	if ap.has_animation_library(""): ap.remove_animation_library("")
	ap.add_animation_library("", CharPuppet.lib())
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	ap.play("Walk")
	ap.advance(phase)

	for node in mdl.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.mesh == null: continue
		for si in mi.mesh.get_surface_count():
			var m0 := mi.mesh.surface_get_material(si) as StandardMaterial3D
			if m0 == null: continue
			var d := m0.duplicate() as StandardMaterial3D
			d.metallic = 0.0
			d.roughness = maxf(d.roughness, 0.78)
			mi.set_surface_override_material(si, d)
	return {"node": root_n, "ap": ap}

func sync(sim, gdt: float) -> void:
	if sim == null or sim.S.is_empty(): return
	var W := int(sim.S.w)
	var H := int(sim.S.h)
	if W != _built_w or H != _built_h:
		_build_for_map(W, H, float(sim.S.ent.x))
	var step_dt := clampf(gdt, 0.0, 0.12)
	if step_dt <= 0.0: return

	var ent_x := float(sim.S.ent.x)
	var cross_busy := false
	for p in sim.S.pats:
		if float(p.y) >= float(H) - 1.2 and absf(float(p.x) - ent_x) <= 2.4:
			cross_busy = true
			break
	var ambulance = sim.S.get("ambulance")
	var partner = sim.S.get("partner_trip")
	if not ambulance and partner and partner.phase != "queued": ambulance = partner
	var amb_active: bool = ambulance != null
	var amb_x := float(ambulance.get("gate_x", Expansion.unload_x(sim))) + 0.5 if amb_active else -999.0

	for c in cars:
		var dir_x: float = float(c.dir)
		var cx: float = float(c.x)
		var target_spd: float = float(c.spd)
		# Yield smoothly before crosswalk when patients are arriving/leaving
		if cross_busy:
			if dir_x > 0.0 and cx > ent_x - 6.2 and cx < ent_x - 2.3:
				target_spd = 0.0
			elif dir_x < 0.0 and cx < ent_x + 6.8 and cx > ent_x + 2.9:
				target_spd = 0.0
		# Eastbound near lane yields behind ambulance when ambulance is active
		if amb_active and dir_x > 0.0 and cx > amb_x - 9.5 and cx < amb_x + 3.5:
			target_spd = 0.0
		# Keep safe spacing between same-lane cars
		for other in cars:
			if other == c or absf(float(other.z) - float(c.z)) > 0.5: continue
			var gap := (float(other.x) - cx) * dir_x
			if gap > 0.0 and gap < 6.5:
				target_spd = minf(target_spd, float(other.cur_spd) * 0.85)

		c.cur_spd = move_toward(float(c.cur_spd), target_spd, step_dt * 5.5)
		var dx: float = float(c.cur_spd) * dir_x * step_dt
		cx += dx
		if dir_x > 0.0 and cx > float(c.max_x): cx = float(c.min_x)
		elif dir_x < 0.0 and cx < float(c.min_x): cx = float(c.max_x)
		c.x = cx
		c.phase = float(c.phase) + step_dt * (1.0 + float(c.cur_spd) * 0.8)
		var n: Node3D = c.node
		n.position.x = cx
		var body: Node3D = c.body
		body.position.y = sin(float(c.phase) * 9.0) * 0.007 * clampf(float(c.cur_spd) / 3.0, 0.2, 1.0)
		var spin := absf(dx) / 0.26
		for w in c.wheels:
			(w as Node3D).rotation.z -= spin

	var lap := float(W) + WALK_BEYOND * 2.0
	var view_planes: Array[Plane] = []
	var cam := get_viewport().get_camera_3d() if is_inside_tree() and not walkers.is_empty() else null
	if cam: view_planes = cam.get_frustum()
	for w in walkers:
		w.x = fposmod(w.x + w.dir * WALK_PACE * step_dt + WALK_BEYOND, lap) - WALK_BEYOND
		var was: Vector3 = w.node.position
		_place_walker(w)
		# off screen nobody needs new poses
		var body: Vector3 = to_global(w.node.position)
		if view_planes.any(func(p: Plane) -> bool: return p.distance_to(body) > 2.0): continue
		var step: float = was.distance_to(w.node.position)
		if step < 1.0: w.ap.advance(step / CharPuppet.WALK_SPEED)   # the models stand at scale 1
	_sync_weather(sim, step_dt, float(W), float(H))

func _sync_weather(sim, step_dt: float, mw: float, mh: float) -> void:
	var kind: String = ClinicBiomes.active_weather(sim)
	if kind == "none":
		if _weather_mm != null and is_instance_valid(_weather_mm):
			_weather_mm.visible = false
		return
	if _weather_mm == null or not is_instance_valid(_weather_mm) or kind != _weather_kind:
		_weather_kind = kind
		if _weather_mm != null and is_instance_valid(_weather_mm):
			_weather_mm.queue_free()
		_weather_mm = MultiMeshInstance3D.new()
		_weather_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		var box_m := BoxMesh.new()
		if kind == "leaves":
			box_m.size = Vector3(0.24, 0.05, 0.16)
		elif kind == "steam":
			box_m.size = Vector3(0.42, 0.36, 0.42)
		else:
			box_m.size = Vector3(0.14, 0.14, 0.14)
		var wmat := StandardMaterial3D.new()
		wmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		wmat.vertex_color_use_as_albedo = true
		wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		box_m.material = wmat
		mm.mesh = box_m
		mm.instance_count = 72
		_weather_mm.multimesh = mm
		add_child(_weather_mm)
		_weather_pts.clear()
		for i in 72:
			var fx: float = fmod(float(i * 73 + 17) * 0.618, 1.0)
			var fz: float = fmod(float(i * 41 + 29) * 0.618, 1.0)
			var fy: float = fmod(float(i * 19 + 7) * 0.618, 1.0)
			_weather_pts.append({
				"fx": fx, "fz": fz, "y": fy * 9.0,
				"spd": 1.6 + float(i % 5) * 0.35,
				"sway": float(i) * 0.85,
			})
	_weather_mm.visible = true
	_weather_t += step_dt
	var mm2: MultiMesh = _weather_mm.multimesh
	var span_w: float = mw + 18.0
	var span_h: float = mh + 16.0
	for i in _weather_pts.size():
		var pt: Dictionary = _weather_pts[i]
		var py: float = float(pt.y)
		if kind == "steam":
			py += float(pt.spd) * step_dt * 0.85
			if py > 9.0: py -= 9.0
		else:
			py -= float(pt.spd) * step_dt
			if py < 0.0: py += 9.0
		pt.y = py
		var wx: float = -8.0 + float(pt.fx) * span_w + sin(_weather_t * 1.8 + float(pt.sway)) * (0.9 if kind == "leaves" else 0.45)
		var wz: float = -4.0 + float(pt.fz) * span_h + cos(_weather_t * 1.4 + float(pt.sway)) * 0.35
		if kind == "steam":
			wz = mh + 4.5 + float(pt.fz) * 9.5
		var xf := Transform3D(Basis.IDENTITY.rotated(Vector3.UP, _weather_t + float(pt.sway)), Vector3(wx, py, wz))
		mm2.set_instance_transform(i, xf)
		var col: Color
		if kind == "leaves":
			col = [Color("#e07c2c"), Color("#c94e2a"), Color("#eba834")][i % 3]
		elif kind == "steam":
			var a_st: float = clampf(1.0 - py / 9.0, 0.12, 0.52)
			col = Color(0.84, 0.87, 0.90, a_st)
		else:
			col = Color(0.95, 0.98, 1.0, 0.88)
		mm2.set_instance_color(i, col)
