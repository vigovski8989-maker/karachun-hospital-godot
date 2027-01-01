# Character puppet: follows a sim entity (position/yaw owned by the sim body model), picks animations from sim state.
# AnimationPlayer (cheaper than AnimationTree) with manual advance in GAME time; far/offscreen LOD advances less often.
class_name CharPuppet
extends Node3D

static var _lib: AnimationLibrary
const WALK_SPEED := 0.975   # m/s of Walk_Loop at scale 1 (1.3 m per 1.333 s)
const SEAT_T := {"sit": 1.2, "wc": .8, "lie": 2.6}

var model: Node3D
var ap: AnimationPlayer
var skel: Skeleton3D
var cur = ""
var cur_speed = 1.0
var eid = -1
var is_staff = false
var kind = ""
var acc = 0.0
var lod_every = 1
var frame_i = 0
# Periodic work (pose refresh of LOD'd puppets, status bubble, greeting scan) is phased by entity
# id, so a crowd with the same step never does it all on one frame. false = old lockstep (A/B).
static var spread_by_id := true
static var pose_refreshes := 0   # running count, read by harness/perf_probe.gd
# Walk and jog clips run at the speed the body really travels (all branches, not just the sim walk),
# scaled by the model's size: a 0.93-scale patient has 7 % shorter strides. false = the old per-branch
# constants (A/B in harness/perf_probe.gd --nogait=1).
static var gait_match := true
# Plan 1.8: the view walk keeps up with the sim body (its speed, not a fixed 1.5 m/s), and a hurrying body runs
# without breaking off: Jog_Fwd from 1.9 m/s, back to Walk below 1.6 m/s, held at least RUN_HOLD. false = the old
# follow, where the figure of a 2.2 m/s body fell behind and switched to Walk after about 18 frames.
static var follow_body := true
const RUN_ON := 1.9
const RUN_OFF := 1.6
const RUN_HOLD := 0.56   # game seconds, ~1 s at x1
var _running := false
var _run_t := 0.0
# Plan 1.9: a figure is never left behind its sim body. A spot beside furniture is picked among tiles that can be
# reached from the entrance, the loose group outside is offset only at its own waiting place, and a figure without a
# route for LOST_WAIT leaves the closed corner straight over the furniture. false = the old behaviour (A/B).
static var free_figures := true
const LOST_WAIT := 0.6   # game seconds, ~1 s at x1
var _lost_t := 0.0
var _nav_escape := false
var _nav_exit := Vector3.INF
# Plan 1.3: tiredness and age show in the walk itself, since the clip has to keep the pace of the body. Tired staff (68
# and up) lean further forward than when they stand, fully from 88; their arms, and the free arm of a stooped patient,
# swing less. false = the old way: the same slight lean on the move and at rest, arms of the clip (A/B).
static var tired_gait := true
const TIRED_FROM := 68.0
const TIRED_FULL := 88.0
const TIRED_ARMS := .5       # share of the arm swing taken away
const STOOP_ARMS := .35
var _walk_w := 0.0           # 0..1, eased: how much of the walking posture is on
const JOG_SPEED := 2.4     # m/s of Jog_Fwd at scale 1 with the leg swing cut to RUN_SWING (the clip itself covers 6.3)
const RUN_SWING := .42     # people here hurry at 2.2 m/s or so; the full swing at that speed is a slow-motion leap, feet sliding 3 m/s
static var run_swing := RUN_SWING
static var jog_speed := JOG_SPEED   # what the gait match divides by; harness/motion_reel.gd --jogspeed tries others
# Frame-rate independent smoothing: the share of the remaining gap to close in gdt seconds of game time.
# The old per-frame forms (minf(1, gdt * k + c)) turned faster at high frame rates and slower at 30 FPS;
# each rate below reproduces the old factor at 60 FPS and x1 (gdt = 1/60 * 0.56).
static func ease_k(gdt: float, rate: float) -> float:
	return 1.0 - exp(-rate * maxf(gdt, 0.0))
var props = {}
var lie_t = 0.0
var react_t = -1.0
var last_state = ""
var head_idx = -1
var hip_idx = -1
var footing: RefCounted
var carried_chart: MeshInstance3D
var chart_rest := 0.
var _duty_coat := {}
var _chart_grip := Vector3.ZERO
var _chart_fingers: Array[Vector2i] = []
var carried_tray: Node3D
var tray_rest := 0.
# The nurse's tray does not vanish from her hand and come back out of the air. At the pharmacy counter she puts it down,
# takes the medicine off it, and picks it up again when the patient has his (PickUp_Table, both times); at a patient's arm
# in the lab it stays in her left hand, and the test tube comes off it and goes back to it.
const DESK_TIME := .83       # s, the length of PickUp_Table
const DESK_TOUCH := .3       # s into it the hand is on the counter
const DESK_SPOT := Vector3(.38, .895, .31)   # the wrist over the counter, beside the keyboard and mouse (her own axes)
var desk_t := -1.0           # time into the gesture, -1 = none
var desk_done := 0           # 1 = the tray went down for this patient, 2 = and was picked up again
var desk_for := -1           # which patient
var tray_desk = null         # Transform3D of the tray on the counter
var draw_t := 0.0            # s since she began to take the tube off the tray
var draw_w := 0.0            # right hand at the tray
var nurse_shadow: MeshInstance3D
var ref_surface_mesh: MeshInstance3D
var ref_surface_mat: StandardMaterial3D

static func lib() -> AnimationLibrary:
	if _lib == null:
		var src: Node = load("res://assets/anim/UAL1_Standard.glb").instantiate()
		var a: AnimationPlayer = src.find_child("AnimationPlayer", true, false)
		_lib = a.get_animation_library("").duplicate(true)
		for n in _lib.get_animation_list():
			var an = _lib.get_animation(n)
			if n.ends_with("Loop") or n in ["Idle", "Walk", "Walk_Formal", "Idle_Talking", "Sitting_Idle", "Sitting_Talking", "Jog_Fwd", "Dance", "Push", "Crouch_Idle", "Driving"]:
				an.loop_mode = Animation.LOOP_LINEAR
			# strip root translation so the sim owns position (no double motion)
			for ti in range(an.get_track_count() - 1, -1, -1):
				var path = str(an.track_get_path(ti))
				if an.track_get_type(ti) == Animation.TYPE_POSITION_3D and (path.ends_with(":root")):
					an.remove_track(ti)
		src.free()
	return _lib

# Model scenes are kept once loaded: nothing else holds the PackedScene after instantiate(), so every new
# puppet used to read and parse its GLB scene again (tens of ms, ~7 MB for the doctor).
static var _scenes := {}
static func model_scene(glb: String) -> PackedScene:
	var ps: PackedScene = _scenes.get(glb)
	if ps == null:
		ps = load(glb) as PackedScene
		_scenes[glb] = ps
	return ps

func setup(glb: String, tint = null, scale_k := 1.0) -> void:
	model = model_scene(glb).instantiate()
	add_child(model)
	model.scale = Vector3.ONE * scale_k
	skel = model.find_child("Skeleton3D", true, false)
	ap = model.find_child("AnimationPlayer", true, false)
	if ap == null:
		ap = AnimationPlayer.new()
		model.add_child(ap)
	ap.root_node = ap.get_path_to(model)
	if ap.has_animation_library(""): ap.remove_animation_library("")
	ap.add_animation_library("", lib())
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	ap.playback_default_blend_time = 0.25
	if skel:
		head_idx = skel.find_bone("Head")
		hip_idx = skel.find_bone("pelvis")
		if hip_idx >= 0: pelvis_h = skel.get_bone_global_rest(hip_idx).origin.y * scale_k
		thigh_l = skel.find_bone("thigh_l"); thigh_r = skel.find_bone("thigh_r")
		for c in skel.get_children():
			if c is MeshInstance3D:
				c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				if (tint != null or cloth_tex != null) and str(c.name).to_lower().contains("cloth"):
					for si in c.mesh.get_surface_count():
						var mat = c.mesh.surface_get_material(si)
						if mat is StandardMaterial3D:
							var d: StandardMaterial3D = mat.duplicate()
							if tint != null: d.albedo_color = tint
							if cloth_tex != null: d.albedo_texture = cloth_tex
							c.set_surface_override_material(si, d)
	# glTF export left the skin at metallic=1 -> almost black diffuse ("smoked skin"); make it a normal dielectric
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		for si in mi.mesh.get_surface_count():
			var m = mi.get_surface_override_material(si)
			if m == null: m = mi.mesh.surface_get_material(si)
			if str(mi.name).ends_with("ReferenceSurface") and m is StandardMaterial3D:
				m.metallic_specular = .20
				if is_staff:
					var dm: StandardMaterial3D = m.duplicate()
					dm.albedo_color = Color("#f3e8d6")
					dm.roughness = maxf(dm.roughness, 0.78)
					dm.metallic_specular = .18
					mi.set_surface_override_material(si, dm)
					m = dm
				elif si == 0:
					ref_surface_mesh = mi
					ref_surface_mat = m
			if mi.name == &"TherapistTrousers" and m is StandardMaterial3D:
				m.vertex_color_use_as_albedo = true
			if m is StandardMaterial3D and m.metallic > 0.5:
				var d: StandardMaterial3D = m.duplicate()
				d.metallic = 0.0; d.roughness = 0.8; d.metallic_specular = 0.28
				skin_mats.append(d)
				mi.set_surface_override_material(si, d)
	# shoes are painted onto the foot geometry of every skinned single-surface mesh (body AND clothes: the UBC
	# outfits model the feet inside the trousers mesh, which used to get the shirt tint) -> skin_shoe.gdshader
	if model.find_child("*Shoes*", true, false) == null:
		for mi in model.find_children("*", "MeshInstance3D", true, false):
			if mi.skin == null or mi.mesh == null or mi.mesh.get_surface_count() != 1: continue
			var m = mi.get_surface_override_material(0)
			if m == null: m = mi.mesh.surface_get_material(0)
			if not m is StandardMaterial3D: continue
			var bm = _shoe_mesh(glb + ":" + str(mi.name), mi)
			if bm == null: continue
			mi.mesh = bm
			var sm = ShaderMaterial.new()
			sm.shader = SKIN_SHADER
			shoe_sms.append([sm, m])
			mi.set_surface_override_material(0, sm)
	_sync_body()
	var shoes := model.find_child("TherapistShoes", true, false) as MeshInstance3D
	if shoes: footing = preload("res://scripts/view/doctor_footing.gd").new(self, shoes)
	carried_chart = model.find_child("TherapistChart", true, false) as MeshInstance3D
	if carried_chart and carried_chart.skin:
		for bind in carried_chart.skin.get_bind_count():
			if carried_chart.skin.get_bind_name(bind) == &"hand_l":
				_chart_grip = carried_chart.skin.get_bind_pose(bind) * carried_chart.mesh.get_aabb().get_center()
				break
		for finger in ["index", "middle", "ring", "pinky"]:
			for joint in [1, 2]:
				var first := skel.find_bone("%s_%02d_l" % [finger, joint])
				var next := skel.find_bone("%s_%02d_l" % [finger, joint + 1])
				if first >= 0 and next >= 0: _chart_fingers.append(Vector2i(first, next))
	if is_staff and kind == "nurse":
		_setup_nurse_props()
	if footing == null:
		_ensure_unit_shadow()
	play("Idle_Loop")

static var _nurse_sh_mat: StandardMaterial3D
const DUTY_TROUSERS := {"chief": Color("#3b4658"), "surgeon": Color("#3d8f82")}   # to go with the coats
func set_duty_uniform(role: String) -> void:
	if footing == null: return
	var trousers := model.find_child("TherapistTrousers", true, false) as MeshInstance3D
	if trousers != null:
		var cloth: StandardMaterial3D = trousers.get_active_material(0)
		if not _duty_coat.has("trousers"):
			_duty_coat["trousers"] = cloth.albedo_color
			cloth = cloth.duplicate()
			trousers.set_surface_override_material(0, cloth)
		cloth.albedo_color = DUTY_TROUSERS.get(role, _duty_coat["trousers"])
	for suffix in ["upper", "coat"]:
		var mesh_name := "TherapistReferenceSurface" if suffix == "upper" else "TherapistCoatPanels"
		var piece := model.find_child(mesh_name, true, false) as MeshInstance3D
		if piece == null: continue
		var material: StandardMaterial3D = piece.get_active_material(0)
		if not _duty_coat.has(suffix):
			_duty_coat[suffix] = [material.albedo_texture, material.albedo_color, material.vertex_color_use_as_albedo]
			material = material.duplicate()
			piece.set_surface_override_material(0, material)
		if role in ["chief", "surgeon"]:
			material.albedo_texture = load("res://assets/chars/clinic/therapist_%s_%s.jpg" % [role, suffix])
			material.albedo_color = Color("#f3e8d6")
			material.vertex_color_use_as_albedo = false
		else:
			material.albedo_texture = _duty_coat[suffix][0]
			material.albedo_color = _duty_coat[suffix][1]
			material.vertex_color_use_as_albedo = bool(_duty_coat[suffix][2])

func _ensure_unit_shadow() -> void:
	if nurse_shadow != null: return
	if _nurse_sh_mat == null:
		var grad := Gradient.new()
		grad.offsets = PackedFloat32Array([0., .44, .83, 1.])
		grad.colors = PackedColorArray([Color(.10, .07, .05, .42), Color(.10, .07, .05, .28), Color(.10, .07, .05, .05), Color(.10, .07, .05, 0.)])
		var tex := GradientTexture2D.new()
		tex.width = 48; tex.height = 48; tex.gradient = grad
		tex.fill = GradientTexture2D.FILL_RADIAL; tex.fill_from = Vector2(.5, .5); tex.fill_to = Vector2(1., .5)
		_nurse_sh_mat = StandardMaterial3D.new()
		_nurse_sh_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_nurse_sh_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_nurse_sh_mat.albedo_texture = tex
		_nurse_sh_mat.render_priority = -2
	var pm := PlaneMesh.new(); pm.size = Vector2(.58, .48)
	nurse_shadow = Geo.mi(self, pm, _nurse_sh_mat, Vector3(0, .003, -.04), 0.0, false)

func _setup_nurse_props() -> void:
	carried_tray = Node3D.new()
	carried_tray.name = "NurseKidneyTray"
	var steel := Geo.mat(Color("#cfd6da"), .28, .72)
	var inner := Geo.mat(Color("#b6bfc5"), .34, .65)
	var amber := Geo.mat(Color("#7a3c1d"), .22, .05)
	var cap := Geo.mat(Color("#d8dde0"), .30, .75)
	var label := Geo.mat(Color("#f6f4ee"), .82, .0)
	Geo.box(carried_tray, Vector3(.20, .026, .11), steel, Vector3(0, .013, 0), .022)
	Geo.box(carried_tray, Vector3(.175, .018, .086), inner, Vector3(0, .016, 0), .016)
	for v in [Vector3(-.042, 0, -.01), Vector3(.008, 0, .012), Vector3(.048, 0, -.006)]:
		Geo.cyl(carried_tray, .013, .013, .048, amber, v + Vector3(0, .034, 0), 12)
		Geo.cyl(carried_tray, .0134, .0134, .020, label, v + Vector3(0, .031, 0), 12)
		Geo.cyl(carried_tray, .014, .014, .010, cap, v + Vector3(0, .059, 0), 12)
	for mi in carried_tray.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	PropBake.bake(carried_tray)
	add_child(carried_tray)

const SKIN_SHADER = preload("res://shaders/skin_shoe.gdshader")
const MeshLods = preload("res://scripts/view/mesh_lods.gd")
const PropBake = preload("res://scripts/view/prop_bake.gd")
var shoe_sms = []   # [ShaderMaterial, StandardMaterial3D proxy holding texture/tone/emission]
static var _shoe_meshes = {}
const FOOT_BONES := ["foot_l", "foot_r", "ball_l", "ball_r", "ball_leaf_l", "ball_leaf_r"]

# bake the shoe mask into vertex COLOR (r = shoe, g = sole, b = welt stripe) and puff the foot out a few mm so it reads as a shoe
static func _shoe_mesh(key: String, mi: MeshInstance3D) -> ArrayMesh:
	if _shoe_meshes.has(key): return _shoe_meshes[key]
	var src: ArrayMesh = mi.mesh
	var a = src.surface_get_arrays(0)
	var V: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var N: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var Bn = a[Mesh.ARRAY_BONES]
	var W = a[Mesh.ARRAY_WEIGHTS]
	if Bn == null or W == null or V.size() == 0:
		_shoe_meshes[key] = null; return null
	var per: int = Bn.size() / V.size()
	var foot = {}
	var calf = {}
	for i in mi.skin.get_bind_count():
		var nm = str(mi.skin.get_bind_name(i))
		if nm in FOOT_BONES: foot[i] = true
		if nm.begins_with("calf"): calf[i] = true
	var C = PackedColorArray(); C.resize(V.size())
	var V2 = V.duplicate()
	var mx = 0.0
	for vi in V.size():
		var wf = 0.0
		var wc = 0.0
		for j in per:
			var b = int(Bn[vi * per + j]); var w = float(W[vi * per + j])
			if foot.has(b): wf += w
			elif calf.has(b): wc += w
		var y = V[vi].y
		var mk = clampf((wf - 0.2) / 0.3, 0.0, 1.0)
		if y < 0.125 and (wf + wc) > 0.5: mk = maxf(mk, clampf((0.125 - y) / 0.02, 0.0, 1.0))   # ankle collar
		var sole = clampf((0.032 - y) / 0.012, 0.0, 1.0) * mk
		var welt = clampf(1.0 - absf(y - 0.042) / 0.008, 0.0, 1.0) * mk
		C[vi] = Color(mk, sole, welt, 1.0)
		mx = maxf(mx, mk)
		if mk > 0.0 and N.size() == V.size():
			var n = N[vi]
			n.y = maxf(n.y, -0.2) if y < 0.02 else n.y
			V2[vi] = V[vi] + n * 0.009 * mk
	if mx <= 0.0:
		_shoe_meshes[key] = null; return null
	a[Mesh.ARRAY_VERTEX] = V2
	a[Mesh.ARRAY_COLOR] = C
	for ci in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
		a[ci] = null
	var am = ArrayMesh.new()
	for bi in src.get_blend_shape_count(): am.add_blend_shape(src.get_blend_shape_name(bi))
	am.blend_shape_mode = src.blend_shape_mode
	var bsa = src.surface_get_blend_shape_arrays(0)
	var flags = src.surface_get_format(0) & (Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
	# keep the importer's LODs: the foot puff moves vertices but never reorders them
	var lods := MeshLods.source_lods(src, 0)
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, bsa, lods, flags)
	if am.get_surface_count() == 0:
		_shoe_meshes[key] = null; return null
	if lods.is_empty() and MeshLods.enabled(): am = MeshLods.with_lods(am)
	_shoe_meshes[key] = am
	return am

func _sync_body() -> void:
	for pr in shoe_sms:
		var sm: ShaderMaterial = pr[0]
		var px: StandardMaterial3D = pr[1]
		sm.set_shader_parameter("tex", px.albedo_texture)
		var tint := px.albedo_color.srgb_to_linear() if not is_staff and skin_mats.has(px) else px.albedo_color
		sm.set_shader_parameter("tone", Vector3(tint.r, tint.g, tint.b))
		sm.set_shader_parameter("has_nrm", px.normal_enabled and px.normal_texture != null)
		if px.normal_texture: sm.set_shader_parameter("nrm", px.normal_texture)
		var e = px.emission * px.emission_energy_multiplier if px.emission_enabled else Color.BLACK
		sm.set_shader_parameter("emis", Vector3(e.r, e.g, e.b))

var skin_mats = []
var healed_look = false
var badge: Sprite3D
var break_caption: Label3D
var caption_on := false         # there is a line to say and the camera is near enough
var caption_waits := false      # no room for it among the others' (WorldView._part_captions)
var caption_lift := 0.0         # m, over the others' lines and marks
var caption_lift_to := 0.0
var caption_lift_now := 0.0     # the lift it was drawn with
var caption_since := 0          # ms, when this line began
var caption_size := Vector2.ZERO     # of the text, in pixels of the font
# multipliers on the UBC tan skin texture (>1 = lighter): fair, light, light-olive, tan, brown, dark
const SKIN_TONES := [Color(1.45, 1.32, 1.2), Color(1.35, 1.2, 1.08), Color(1.22, 1.12, 0.98), Color(1.08, 1.0, 0.92), Color(0.82, 0.7, 0.6), Color(0.58, 0.47, 0.4), Color(1.4, 1.25, 1.15)]
static var _pat_tex = {}
const PAT_TINT := {"spotty": Color(1.0, 0.7, 0.7), "pixel": Color(0.85, 0.7, 1.0), "zebra": Color(0.75, 0.75, 0.75), "soapsneeze": Color(0.9, 0.97, 1.0)}

# per-person look: skin tone, shoes, and visible disease symptoms (view only)
var dis_k = ""
var cue_vs = null
var rot_saved := {}
var shape := Vector3.ONE   # per-person build (pelvis x/z scale)
var stoop := 0.0
var head_k := 1.0
var cloth_tex: Texture2D
var cue := {}   # DisCue state (0.9.6)
# Symptom clock: seconds as they run at x1, advanced by game time, so gestures stop on pause and run 4x as fast at x4
# like the clips; at x1 they keep the pace they had on the real clock.
const X1_PACE := 0.56   # GameMain.GAME_PACE: game seconds per real second at x1
var cue_t := 0.0
func set_look(tone: Color, shoe: Color, dis: String) -> void:
	dis_k = dis
	for m in skin_mats:
		m.albedo_color = tone
	if ref_surface_mesh != null and ref_surface_mat != null:
		if dis == "":
			ref_surface_mesh.set_surface_override_material(0, null)
		elif dis in ["monochrome", "glowskin", "bluescreen", "lowbattery", "grumpliver", "lazyheart", "fizzyblood", "drumheart", "lovesickheart", "spotty", "pixel", "zebra", "soapsneeze"]:
			var dm: StandardMaterial3D = ref_surface_mat.duplicate()
			if dis == "monochrome" and dm.albedo_texture != null and not dm.albedo_texture.resource_path.is_empty():
				dm.albedo_texture = LookPool.gray_texture(dm.albedo_texture.resource_path)
			elif dis in ["spotty", "pixel", "zebra", "soapsneeze"]:
				var pt2 := _pattern_tex(dis, dm.albedo_texture)
				if pt2 != null: dm.albedo_texture = pt2
				elif dis in PAT_TINT: dm.albedo_color = PAT_TINT[dis]
			match dis:
				"glowskin":
					dm.emission_enabled = true; dm.emission = Color(0.68, 1.0, 0.35); dm.emission_energy_multiplier = 0.42
					dm.albedo_color = Color(0.92, 1.0, 0.80)
				"bluescreen": dm.albedo_color = Color(0.68, 0.80, 1.0)
				"lowbattery": dm.albedo_color = Color(0.92, 0.94, 0.98)
				"grumpliver", "lazyheart": dm.albedo_color = Color(1.0, 0.96, 0.82)
				"fizzyblood", "drumheart", "lovesickheart": dm.albedo_color = Color(1.0, 0.92, 0.92)
			ref_surface_mesh.set_surface_override_material(0, dm)
	if dis != "":
		for m in skin_mats:
			var pt = _pattern_tex(dis, m.albedo_texture)
			if pt: m.albedo_texture = pt
			elif dis in PAT_TINT: m.albedo_color = tone * PAT_TINT[dis]
			match dis:
				"glowskin":
					m.emission_enabled = true; m.emission = Color(0.75, 1.0, 0.35); m.emission_energy_multiplier = 0.55
					m.albedo_color = Color(0.9, 1.0, 0.75)
				"bluescreen": m.albedo_color = Color(0.45, 0.62, 1.0)
				"lowbattery": m.albedo_color = tone.darkened(0.25) * Color(0.85, 0.9, 1.0)
				"grumpliver", "lazyheart": m.albedo_color = tone * Color(1.0, 0.95, 0.7)
				"fizzyblood", "drumheart", "lovesickheart": m.albedo_color = tone * Color(1.0, 0.86, 0.86)
	_sync_body()
	_shoes(shoe)
	if dis == "tail": _tail()
	if dis != "": DisCue.build(self, dis)

func _shoes(col: Color) -> void:
	var sole = Color(0.93, 0.92, 0.88) if col.v < 0.75 else Color(0.25, 0.24, 0.23)
	var lace = col.lerp(Color.WHITE, 0.55) if col.v < 0.75 else Color(0.55, 0.6, 0.68)
	for pr in shoe_sms:
		pr[0].set_shader_parameter("shoe", col)
		pr[0].set_shader_parameter("sole", sole)
		pr[0].set_shader_parameter("lace", lace)

func _attach_rest(nm: String, node: Node3D, bone: String, xf: Transform3D) -> void:
	if props.has(nm): return
	PropBake.bake(node)
	if node is MeshInstance3D:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ba = BoneAttachment3D.new()
	ba.bone_name = bone
	skel.add_child(ba)
	node.transform = xf
	ba.add_child(node)
	props[nm] = ba

func _tail() -> void:
	if skel == null: return
	var n = Node3D.new()
	var m = Geo.mat(Color(0.55, 0.38, 0.24), 0.8)
	for i in 5:
		var c = CylinderMesh.new(); c.top_radius = 0.035 - i * 0.004; c.bottom_radius = 0.04 - i * 0.004; c.height = 0.14; c.radial_segments = 8
		var mi = Geo.mi(n, c, m, Vector3(0, -0.02 - i * 0.07, -0.12 - i * 0.05), 0.0, false)
		mi.rotation.x = -0.6 - i * 0.15
	var P = skel.get_bone_global_rest(skel.find_bone("pelvis"))
	_attach_rest("tail", n, "pelvis", P.affine_inverse() * Transform3D(Basis(), P.origin))
	tail_node = n
var tail_node: Node3D

# skin pattern for skin diseases (spots / pixels / stripes), drawn once into a copy of the skin texture
func _pattern_tex(dis: String, base: Texture2D) -> Texture2D:
	if not dis in ["spotty", "pixel", "zebra", "soapsneeze"] or base == null: return null
	var source := base.resource_path if not base.resource_path.is_empty() else str(base.get_instance_id())
	var key := "%s:%s" % [dis, source]
	if _pat_tex.has(key): return _pat_tex[key]
	var img: Image = base.get_image()
	if img == null: return null
	if img.is_compressed(): img.decompress()
	if img.is_compressed(): return null   # no CPU decoder for this VRAM format in the export template -> tint fallback
	img.convert(Image.FORMAT_RGBA8)
	img.resize(512, 512, Image.INTERPOLATE_BILINEAR)
	var rng = RandomNumberGenerator.new(); rng.seed = hash(dis)
	match dis:
		"spotty":
			for i in 420:
				var cx = rng.randi_range(0, 511); var cy = rng.randi_range(0, 511); var r = rng.randi_range(4, 8)
				var c = Color(0.85, 0.08, 0.1)
				img.fill_rect(Rect2i(cx - r, cy - r / 2, r * 2, r), c)
				img.fill_rect(Rect2i(cx - r / 2, cy - r, r, r * 2), c)
		"pixel":
			var pal = [Color(0.55, 0.2, 0.85), Color(0.1, 0.75, 0.55), Color(0.95, 0.4, 0.7), Color(0.2, 0.45, 0.95)]
			for i in 700:
				var cx = rng.randi_range(0, 31) * 16; var cy = rng.randi_range(0, 31) * 16
				img.fill_rect(Rect2i(cx, cy, 14, 14), pal[i % pal.size()])
		"zebra":
			for y in range(0, 512, 26):
				img.fill_rect(Rect2i(0, y, 512, 11), Color(0.1, 0.09, 0.09))
		"soapsneeze":
			for i in 260:
				var cx = rng.randi_range(0, 511); var cy = rng.randi_range(0, 511)
				img.fill_rect(Rect2i(cx - 3, cy - 3, 7, 7), Color(0.75, 0.9, 1.0))
	var t = ImageTexture.create_from_image(img)
	_pat_tex[key] = t
	return t

func anim_name(n: String) -> String:
	if ap.has_animation(n): return n
	var alt = n.replace("_Loop", "")
	if ap.has_animation(alt): return alt
	return "Idle_Loop" if ap.has_animation("Idle_Loop") else "Idle"

func play(n: String, spd := 1.0, blend := 0.25) -> void:
	n = anim_name(n)
	cur_speed = spd
	if n == cur: return
	if blend > 0.0 and blend_by_pair: blend = blend_time(cur, n, blend)
	cur = n
	ap.play(n, blend, 1.0)
	# Standing idles start at a phase of their own (golden-ratio spread over the id): puppets made on the
	# same frame (a load, a burst of arrivals) would otherwise breathe and shift weight in lockstep.
	if idle_phase_by_id and (eid is int or eid is float) and eid >= 0 and (n == "Idle" or n == "Idle_Loop" or n == "Idle_Talking"):
		var length := ap.current_animation_length
		if length > 0.0: ap.seek(fposmod(float(eid) * 0.618034, 1.0) * length, false)

# Cross-fade per pair of clips instead of one 0.25 s for everything: a fall or a hit snaps in, sitting
# down or getting up eases over longer, starting and stopping a walk is a little crisper (feet glide
# between the two poses for as long as the blend lasts).
static var blend_by_pair := true
static var idle_phase_by_id := true
static func blend_time(from: String, to: String, fallback: float) -> float:
	if to.begins_with("Death") or to.begins_with("Hit_"): return 0.1   # recovering from one keeps the default
	if from.begins_with("Sitting") or to.begins_with("Sitting"): return 0.3
	var walk_from := from == "Walk" or from == "Jog_Fwd"
	var walk_to := to == "Walk" or to == "Jog_Fwd"
	if (walk_from and to.begins_with("Idle")) or (walk_to and from.begins_with("Idle")): return 0.18
	return fallback

func head_world() -> Vector3:
	if skel and head_idx >= 0:
		return skel.global_transform * skel.get_bone_global_pose(head_idx).origin
	return global_position + Vector3(0, 1.7, 0)

func attach_prop(name: String, node: Node3D, bone := "Head", offset := Vector3.ZERO, rot := Vector3.ZERO) -> void:
	if props.has(name) or skel == null: return
	PropBake.bake(node)
	if node is MeshInstance3D:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ba = BoneAttachment3D.new()
	ba.bone_name = bone
	skel.add_child(ba)
	node.position = offset
	node.rotation = rot
	ba.add_child(node)
	props[name] = ba

# A hat for the heads of assets/chars/clinic: eyes at .15 of the bone, top of the head at .26, tall hair up to .33.
# The brim lies on the forehead, a little higher in front; heads are longer than wide, so is the hat.
# check_staff_faces tries it on every head: place, tilt; big hair at the back has a seat of its own.
const HAT_SEAT := [Vector3(0, .21, .018), -.12]
const HAT_SEATS := {
	"receiptfall_v1": [Vector3(0, .225, -.03), 0.0],
	"thoughtknot_v1": [Vector3(0, .215, .02), 0.0],
}
func wear_hat(name: String, hat: Node3D) -> void:
	var seat: Array = HAT_SEATS.get(model.scene_file_path.get_file().get_basename(), HAT_SEAT)
	for part: Node3D in hat.get_children(): part.scale.z = 1.16
	attach_prop(name, hat, "Head", seat[0], Vector3(seat[1], 0, 0))

func add_uniform_detail(style: String, color: Color) -> void:
	var bone := "pelvis" if style in ["handyman", "satchel"] else "spine_02"
	var bi := skel.find_bone(bone) if skel else -1
	if bi < 0: return
	var garment := Node3D.new()
	var cloth := Geo.mat(color, .93)
	var seam := Geo.mat(color.darkened(.27), .93)
	match style:
		"handyman":
			Geo.box(garment, Vector3(.30, .06, .20), cloth, Vector3(0, 1.02, .01), .027)
			Geo.box(garment, Vector3(.13, .145, .10), seam, Vector3(.17, .96, .065), .023)
			Geo.box(garment, Vector3(.037, .17, .035), Geo.mat(Color("#bbbec0"), .5), Vector3(.17, 1.035, .115), .012)
		"orderly":
			Geo.box(garment, Vector3(.265, .33, .035), cloth, Vector3(0, 1.07, .147), .017)
			Geo.box(garment, Vector3(.14, .10, .028), seam, Vector3(.021, 1.04, .17), .013)
		"satchel":
			Geo.box(garment, Vector3(.25, .22, .12), cloth, Vector3(.17, .91, .13), .03)
			Geo.box(garment, Vector3(.25, .07, .04), seam, Vector3(.17, .975, .19), .017)
		"department":
			Geo.box(garment, Vector3(.22, .16, .026), cloth, Vector3(.065, 1.15, .166), .024)
			Geo.box(garment, Vector3(.135, .018, .008), Geo.mat(Color("#e2ede8")), Vector3(.07, 1.148, .183), .006)
	_attach_rest("detail_" + style, garment, bone, skel.get_bone_global_rest(bi).affine_inverse())

# ---------- pose layer (port of r3d.js poseOf + procFx/v43Give/mach46/hose semantics) ----------
const SLIDE := 0.5
const MATT_H := {"bed": 0.61, "scanner": 0.64, "autopsy": 0.9, "elchair": 0.5}
var lie_k = 0.0
var head_scale = 1.0
var pill: Node3D
var shock_t = 0.0
var sep_off = Vector3.ZERO
var sep_v := Vector3.ZERO     # m/s
var passed_by := false        # somebody who walks is near
var route = null              # the tiles ahead of him, as the sim has them
var at_work := false          # stands at his work
var _comes_back := false
var _steps := false           # moved while he stands: he takes steps
var _steps_back := false
var _leg_turn := 0.0          # rad, his legs go another way than he faces
var previous_visual_position := Vector3.ZERO
var previous_walk_position := Vector3.ZERO
const CHAIRS := ["chair_plain", "chair_office", "elchair", "chair", "sofa", "armchair"]
var loose_off = Vector3.ZERO
var seated = false
var greet_at = null
var shock_at = Vector3.ZERO
var ticket: Node3D
var mask: Node3D
var _isolation_gear := false

func set_isolation_gear(enabled: bool) -> void:
	if skel == null or _isolation_gear == enabled: return
	_isolation_gear = enabled
	if enabled and not props.has("isolation_head"):
		var cloth := Geo.mat(Color("#eabc57"), .86)
		var rim := Geo.mat(Color("#3b4658"), .7)
		var visor := Geo.mat(Color("#93b9c4"), .25, .1)
		var tag := Geo.mat(Color("#f3efda"), .85)
		var head := Node3D.new()
		var doctor: bool = kind == "doctor"
		var width := .277 if doctor else .213
		var top := .29 if doctor else .204
		var nose := .159 if doctor else .111
		Geo.box(head, Vector3(width, .096, width * .94), cloth, Vector3(0, top, -.01), .043)
		Geo.box(head, Vector3(width * .94, .044, .04), rim, Vector3(0, top * .48, nose - .017), .016)
		Geo.box(head, Vector3(width * .84, .028, .012), visor, Vector3(0, top * .48, nose + .009), .009)
		Geo.box(head, Vector3(width * .71, .068, .025), tag, Vector3(0, top * .16, nose), .012)
		attach_prop("isolation_head", head, "Head")
		var spine := skel.find_bone("spine_02")
		if spine >= 0:
			var apron := Node3D.new()
			Geo.box(apron, Vector3(.292, .28, .035), cloth, Vector3(0, 1.15, .161), .018)
			Geo.box(apron, Vector3(.265, .048, .031), rim, Vector3(0, 1.02, .17), .011)
			Geo.box(apron, Vector3(.119, .059, .012), tag, Vector3(.061, 1.16, .184), .011)
			Geo.box(apron, Vector3(.078, .012, .010), rim, Vector3(.061, 1.16, .193), .005)
			_attach_rest("isolation_apron", apron, "spine_02", skel.get_bone_global_rest(spine).affine_inverse())
	for key in ["isolation_head", "isolation_apron"]:
		if props.has(key): props[key].visible = enabled

func _mask() -> Node3D:
	if mask == null:
		mask = Node3D.new()
		var g = Geo.mat(Color("#5fae9a"), .8)
		if kind == "doctor":
			Geo.box(mask, Vector3(.18, .075, .029), g, Vector3(0, .058, .155), .012)
			Geo.box(mask, Vector3(.267, .085, .25), g, Vector3(0, .285, -.013), .040)
		else:
			Geo.box(mask, Vector3(.15, .07, .03), g, Vector3(0, .025, .1), .01)
			Geo.box(mask, Vector3(.2, .06, .21), g, Vector3(0, .19, -.01), .025)
		attach_prop("mask", mask, "Head", Vector3.ZERO)
		mask.visible = false
	return mask
func _ticket() -> Node3D:
	if ticket == null:
		ticket = Node3D.new()
		Geo.box(ticket, Vector3(.08, .005, .11), Geo.mat(Color("#fff7d6"), .8), Vector3.ZERO, .0)
		Geo.box(ticket, Vector3(.05, .006, .02), Geo.mat(Color("#2f7fd0"), .8), Vector3(0, 0, .03), .0)
		attach_prop("ticket", ticket, "hand_r", Vector3(0, .07, .04), Vector3(0, 0, PI / 2))
		ticket.visible = false
	return ticket
var clip_l: Node3D
var clip_r: Node3D
var clip_w = 0.0
func _clipboard(left: bool) -> Node3D:
	var c = clip_l if left else clip_r
	if c == null:
		c = Node3D.new()
		Geo.box(c, Vector3(.2, .012, .27), Geo.mat(Color("#426c6a"), .77), Vector3.ZERO, .0)
		Geo.box(c, Vector3(.17, .006, .22), Geo.mat(Color("#fafafa"), .8), Vector3(0, .009, -.01), .0)
		Geo.box(c, Vector3(.07, .02, .03), Geo.mat(Color("#b0b0b0"), .4, .6), Vector3(0, .012, .12), .0)
		attach_prop("clip_l" if left else "clip_r", c, "hand_l" if left else "hand_r", Vector3(0, .06, .06), Vector3(0.3, 0, PI / 2 * (1 if left else -1)))
		c.visible = false
		if left: clip_l = c
		else: clip_r = c
	return c
var hose: MeshInstance3D
# root offset in front of the seat tile centre so the pelvis lands ~0.10 m in front of the backrest face.
# Measured (harness/measure.gd): backrest face z -0.14 (chair/bench), -0.18 (office), -0.10 (sofa, elchair);
# UAL Sitting_Idle puts the pelvis 0.33 m behind the root.
const SIT_F := {"bench": .29, "chair": .04, "sofa": .33, "wc": .36, "elchair": .33, "chair_office": .25, "stool": .19}
const STAND_F := {"bench": .72, "chair": .72, "sofa": .78, "wc": .7, "elchair": .78, "chair_office": .7, "stool": .66}
const SEAT_H := {"sofa": .52, "bench": .46, "wc": .44, "elchair": .50, "chair": .50, "chair_office": .50, "stool": .5}
var _vs_ref = null
var _vs_from = Vector3.ZERO
var _seat_w = 0.0
var _seat_h = 0.5
var _gy = 0.0
var thigh_l = -1
var thigh_r = -1
var lab_sit = false
var _lab_arm := 1.0          # lab_side() of his stool
var _lab_known := false
static var _bed_sides = {}

# a body standing on a solid item tile (sofa / desk after getting up, or a path that ends on the item): move to the
# closest free floor tile in the same room (prefer where we came from)
# the figure's tile, or one beside it (a seat it has just left), is connected to the entrance
static func _can_get_out(view, at: Vector3) -> bool:
	var t := _tile_at(at)
	for o in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
		if view.nav_open(t.x + o.x, t.y + o.y): return true
	return false

# centre of the closest tile connected to the entrance, INF if there is none within four tiles; a tile of the same room
# goes first, so that nobody leaves a corner through the wall
static func _nearest_open(view, at: Vector3) -> Vector3:
	var t := _tile_at(at)
	var room = view.sim.roomAt(t.x, t.y)
	var best := Vector3.INF
	var bd := INF
	for z in range(t.y - 4, t.y + 5):
		for x in range(t.x - 4, t.x + 5):
			if not view.nav_open(x, z): continue
			var c := Vector3(x + .5, at.y, z + .5)
			var d := c.distance_squared_to(at)
			if not is_same(view.sim.roomAt(x, z), room): d += 1000.0
			if d < bd: bd = d; best = c
	return best

func _nearest_free(sim, view, pos: Vector3, prefer) -> Vector3:
	var r0 = sim.roomAt(int(floor(pos.x)), int(floor(pos.z)))
	var best = pos
	var bd = 1e9
	var cx = int(floor(pos.x)); var cz = int(floor(pos.z))
	var only_open: bool = free_figures and _can_get_out(view, nav_pos if nav_pos != null else position - sep_off)
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			var x = cx + dx; var z = cz + dz
			if not sim.walk(x, z): continue
			var it = view.item_at_tile(x, z)
			if it != null and not it.get("soft") and str(it.k) != "plant": continue
			if it != null and str(it.k) in CHAIRS: continue
			var c = Vector3(x + .5, 0, z + .5)
			# closest point of the tile to pos (stay near the item edge, not tile centre)
			var q = Vector3(clampf(pos.x, x + .3, x + .7), 0, clampf(pos.z, z + .3, z + .7))
			var d = q.distance_to(pos) + (0.0 if sim.roomAt(x, z) == r0 else 1.5)
			if prefer != null: d += 0.35 * q.distance_to(prefer)
			if only_open and not view.nav_open(x, z): d += 100.0   # a closed corner: only if there is nothing else
			if d < bd: bd = d; best = q
	return best
var _vs_pts = []
var _seat_entry_blocked := false
var _chair_k := 1.0
var _chair_pos := Vector3.ZERO
var _chair_stand = null
var _chair_retry := 0.0
var _chair_piv = null
var _chair_ref = null
# How far somebody working at a desk pulls the chair up to it: the layouts keep a whole tile between the middle of the
# chair and the middle of the desk, and he sat with his arms stretched out to reach it.
var _tuck := 0.0
const DESK_EDGE := {"desk": .47, "chiefdesk": .55, "readdesk": .45}   # m from its middle to the edge he sits at
const DESK_GAP := .30                                                  # m from the middle of the chair to that edge
static func _to_desk(view, A: Vector3, f: Vector3) -> float:
	if view == null: return 0.0
	var ahead := _tile_at(A + f)
	var it = view.item_at_tile(ahead.x, ahead.y)
	if it == null or not DESK_EDGE.has(str(it.k)) or it.get("corr"): return 0.0
	var fp = it.get("fp") if it.get("fp") else view.sim.fpOf(it.k)
	var gap := (Vector3(it.x + fp[0] * .5, 0, it.y + fp[1] * .5) - A).dot(f) - float(DESK_EDGE[str(it.k)])
	return clampf(gap - DESK_GAP, 0.0, .32)

func _chair_slide(view, vs, A: Vector3, f: Vector3, amt: float) -> void:
	if view == null or view.wb == null: return
	if not is_same(_chair_ref, vs) or _chair_piv != null and not is_instance_valid(_chair_piv):     # or the room was built anew: the camera turned
		_chair_ref = vs; _chair_piv = null
		for rid in view.wb.items_nodes:
			for it in view.wb.items_nodes[rid]:
				if int(it.t.x) == int(floor(A.x)) and int(it.t.y) == int(floor(A.z)) and str(it.t.get("k", "")) in ["chair_plain", "chair_office", "chair"]:
					_chair_piv = it.piv
		if _chair_piv and not _chair_piv.has_meta("p0"): _chair_piv.set_meta("p0", _chair_piv.position)
	if _chair_piv == null or not is_instance_valid(_chair_piv): return
	_put_chair(_chair_piv.get_meta("p0") - f * amt)
	_chair_piv.set_meta("by", eid)

# With a desk in front there is no room to stand between it and the chair: the chair is moved back first, if there is
# floor behind it, and drawn up again when he sits. How far, m; 0: it stays (a sofa, a bench, a wall behind).
const PULL := .45
var _pull := 0.0           # m the chair stands back now
func _pull_back(view, A: Vector3, f: Vector3) -> float:
	if view == null: return 0.0
	var here := _tile_at(A)
	var it = view.item_at_tile(here.x, here.y)
	if it == null or not str(it.get("k", "")) in WorldBuild.CHAIRS or it.get("corr"): return 0.0
	var ahead := _tile_at(A + f)
	var behind := _tile_at(A - f)
	if not view.nav_blocked(ahead.x, ahead.y) or view.nav_blocked(behind.x, behind.y): return 0.0
	return PULL if is_same(view.sim.roomAt(behind.x, behind.y), view.sim.roomAt(here.x, here.y)) else 0.0

func _put_chair(at: Vector3) -> void:
	_chair_piv.position = at
	var home: Vector3 = _chair_piv.get_meta("p0")
	var tile := Vector2i(floori(home.x), floori(home.z))
	if at.is_equal_approx(home): WorldBuild.drawn.erase(tile)
	else: WorldBuild.drawn[tile] = at - home

# He left without the usual getting up (called away, taken ill): the chair goes back to its place by itself.
func _chair_home(gdt: float) -> void:
	if is_instance_valid(_chair_piv) and _chair_piv.get_meta("by", null) == eid:
		var home: Vector3 = _chair_piv.get_meta("p0")
		if _pull > 0.0 and visible and position.distance_to(home) < .85: return     # he still stands before it
		_put_chair(_chair_piv.position.move_toward(home, .8 * gdt))
		if _chair_piv.position != home: return
	_pull = 0.0
	_chair_piv = null
	_chair_ref = null

func _chair_route(view, A: Vector3, M: Vector3, front: Vector3, f: Vector3) -> Array:
	if view == null: return [front]
	# The front can be occupied by a desk or another waiting bench. Only
	# the final sitting motion is allowed inside the actual seat's tile.
	var side := Vector3(-f.z, 0, f.x) * .75
	var near := A + side + f * .08
	var far := A - side + f * .08
	if _chair_pos.distance_squared_to(near) > _chair_pos.distance_squared_to(far):
		var swap := near; near = far; far = swap
	for goal: Vector3 in [front, near, far]:
		if not _nav_los(view, goal, M, _tile_at(A), 0.0): continue
		var path := _nav_plan(view, _chair_pos, goal)
		if path.is_empty() or not _nav_los(view, path.back(), M, _tile_at(A), 0.0): continue
		if footing and goal != front:
			# The office chair is narrower than its tile. Step around the
			# cushion to its front lip before backing onto it.
			var flank := (goal - A - f * .08).normalized()
			var lip := .40 if _pull_back(view, A, f) == 0.0 else .24     # the chair is moved back: he stands farther from the desk
			path.append(A + flank * .35 + f * (lip - .02))
			path.append(A + flank * .09 + f * lip)
		return path
	return []

static func dir_yaw(d) -> float:
	match int(d if d != null else 1):
		0: return PI / 2
		1: return 0.0
		2: return -PI / 2
		_: return PI

func _clip_len(n: String) -> float:
	var a = ap.get_animation(anim_name(n))
	return a.length if a else 1.0

static func _way_len(pts: Array) -> float:
	var sum := 0.0
	for i in range(1, pts.size()): sum += pts[i - 1].distance_to(pts[i])
	return sum

# the point `m` metres along a way
static func _along(pts: Array, m: float) -> Vector3:
	for i in range(1, pts.size()):
		var d: float = pts[i - 1].distance_to(pts[i])
		if m <= d: return pts[i - 1].lerp(pts[i], maxf(m, 0.0) / maxf(d, 1e-4))
		m -= d
	return pts.back()

func _seat_kind(sim, e: Dictionary, sp, pose: String) -> String:
	if pose == "wc" or sp.get("seat") == "wc": return "wc"
	if sp.get("bench") or sp.get("seat") == "bench": return "bench"
	var r = sim.room_by_id(e.get("room"))
	if r and r.get("it"):
		for t in r.it:
			if int(t.x) == int(sp.x) and int(t.y) == int(sp.y):
				var kk = str(t.get("k", ""))
				if "elchair" in kk: return "elchair"
				if "sofa" in kk: return "sofa"
				if "chair_office" in kk: return "chair_office"
				if "chair" in kk: return "chair"
	return str(sp.get("seat")) if sp.get("seat") else "chair"

# which side of the bed has two free tiles to stand on (45.x v43BedSide)
static func _bed_side(sim, b) -> int:
	var t = b.t
	var key = str(t.get_instance_id() if t is Object else hash(t))
	if _bed_sides.has(key): return _bed_sides[key]
	var r = null
	for rr in sim.S.rooms:
		if rr.get("it") and rr.it.has(t): r = rr; break
	var sd = 0
	if r:
		var fp = t.get("fp") if t.get("fp") else sim.fpOf(t.k)
		var I = sim.inner(r)
		var az = int(fp[1]) >= int(fp[0])
		var blk = {}
		for q in r.it:
			if q != t:
				for tt in sim.tilesOf(q.x, q.y, q.get("fp") if q.get("fp") else sim.fpOf(q.k)): blk[str(tt[0]) + "," + str(tt[1])] = true
		var ok = func(sg: int) -> bool:
			var ts = [[t.x - 1 if sg < 0 else t.x + fp[0], t.y], [t.x - 1 if sg < 0 else t.x + fp[0], t.y + fp[1] - 1]] if az else [[t.x, t.y - 1 if sg < 0 else t.y + fp[1]], [t.x + fp[0] - 1, t.y - 1 if sg < 0 else t.y + fp[1]]]
			for q in ts:
				if not (q[0] >= I.x and q[1] >= I.y and q[0] < I.x + I.w and q[1] < I.y + I.h) or blk.has(str(q[0]) + "," + str(q[1])): return false
			return true
		var cx = I.x + I.w / 2.0
		var cy = I.y + I.h / 2.0
		var pref = (1 if cx >= t.x + fp[0] / 2.0 else -1) if az else (1 if cy >= t.y + fp[1] / 2.0 else -1)
		sd = pref if ok.call(pref) else (-pref if ok.call(-pref) else 0)
	_bed_sides[key] = sd
	if OS.get_environment("DBG_BED") != "": print("BEDSIDE ", t.k, " ", t.x, ",", t.y, " fp ", t.get("fp") if t.get("fp") else sim.fpOf(t.k), " sd ", sd)
	return sd

var _bed_path := []       # the way in (to the bedside) or out (back to the spot)
var _bed_path_vs = null
var _bed_at := 0.0        # m walked along it
var _bed_edge := Vector3.ZERO   # where he turns his back to the mattress: the end of the way in
var _bed_k := 0.0         # 0 standing at the bedside, 1 lying
var _bed_out := false     # getting up and leaving
var _bed_clock := ["", 0.0]
const BED_PACE := 1.7     # m/s, what the walk clip still covers without sliding

# The way between the spot and the bedside, its corners rounded where there is room.
func _bed_way(view, from: Vector3, to: Vector3) -> Array:
	var way := [from]
	if view: way.append_array(_nav_plan(view, from, to))
	else: way.append(to)
	if way.size() < 2: return []
	var out := [from]
	for i in range(1, way.size() - 1):
		var c: Vector3 = way[i]
		var a := c.move_toward(way[i - 1], minf(.45, c.distance_to(way[i - 1]) * .5))
		var b := c.move_toward(way[i + 1], minf(.45, c.distance_to(way[i + 1]) * .5))
		if view and not _nav_los(view, a, b, _tile_at(from)):
			out.append(c)
			continue
		for k in 6: out.append(a.lerp(c, k / 5.0).lerp(c.lerp(b, k / 5.0), k / 5.0))
	out.append(way.back())
	return out

# What is left of the way to his chair or bed.
func seat_way() -> Array:
	if not is_same(_bed_path_vs, cue_vs) or _bed_path.is_empty(): return _vs_pts
	return range(5).map(func(i: int) -> Vector3: return _along(_bed_path, _bed_at + i * .5))

# Lying down and getting up: walk to the bed side looking ahead, turn the back to the mattress at the edge, sit, turn along
# the bed on the seat with the legs coming up on to it and the hands behind for support, and only then lie back. It used to
# be one turn through the air from sitting to lying. The walk goes at walking pace, not by the sim's 2.6 s: the body may lie down up to a second later than the sim has
# it, and somebody who has to get up at once first finishes lying down if the time to get up allows.
func _bed_pose(sim, b, sp, view, gdt: float, rest := 0.0) -> Dictionary:
	var t = b.t
	var fp = t.get("fp") if t.get("fp") else sim.fpOf(t.k)
	var az = int(fp[1]) >= int(fp[0])
	var sd = _bed_side(sim, b)
	var C = Vector3(t.x + fp[0] / 2.0, 0, t.y + fp[1] / 2.0)
	var sv = Vector3(sd, 0, 0) if az else Vector3(0, 0, sd)
	var Y0 = b.piv.rotation.y
	var foot = Vector3(sin(Y0), 0, cos(Y0))          # +Z of the bed = foot end (headboard / scanner ring at -Z)
	var P0 = Vector3(float(sp.x) + .5, 0, float(sp.y) + .5)
	var Ss = C + sv * .92 + foot * .2
	var E = C + sv * .42 + foot * .2
	var yaw_out = atan2(sv.x, sv.z)
	var T: float = SEAT_T.lie
	var bed_t := T * .6
	var ph: String = _vs_ref.ph
	var clock := float(_vs_ref.t)
	if not is_same(_bed_path_vs, _vs_ref) or clock - (_bed_clock[1] if ph == _bed_clock[0] else 0.0) > .5:
		# first seen, or not drawn for a while: only a walk that has just begun is walked, else take the pose the clock is at
		var fresh := ph == "down" and clock < .5 and not is_same(_bed_path_vs, _vs_ref)
		_bed_path_vs = _vs_ref
		_bed_out = ph == "up"
		_bed_path = _bed_way(view, _vs_from if fresh else P0, Ss)
		_seat_entry_blocked = _bed_path.is_empty() and ph == "down"
		var left := T - clock if ph == "up" else (clock if ph == "down" else T)
		_bed_k = clampf((left - T * .4) / bed_t, 0.0, 1.0)
		_bed_at = 0.0 if fresh or _bed_out else _way_len(_bed_path)
		_bed_edge = Ss if _bed_path.is_empty() else _bed_path.back()
		if _bed_out: _bed_path = _bed_way(view, _bed_edge, P0)
	Ss = _bed_edge
	_bed_clock = [ph, clock]
	var o = {"pos": Ss, "yaw": yaw_out, "anim": "Idle", "spd": 1.0, "lie": 0.0, "w": 0.0}
	if _seat_entry_blocked:
		o.pos = _vs_from
		return o
	if _bed_path.is_empty(): _bed_path = [Ss, Ss]
	if ph == "up" and not _bed_out and (_bed_k <= 0.0 or _bed_left(clock, rest) <= (_bed_k - 1.0) * BED_UP) and (_bed_k < .85 or _bed_k >= 1.0):   # almost down: down first
		_bed_out = true
		_bed_path = _bed_way(view, _along(_bed_path, _bed_at), P0)
		if _bed_path.is_empty(): _bed_path = [Ss, Ss]
		_bed_at = 0.0
	if _bed_out and _bed_k > 0.0: _bed_k = maxf(0.0, _bed_k - gdt / BED_UP)
	elif _bed_out or _bed_k <= 0.0:
		var length := _way_len(_bed_path)
		var left := length - _bed_at
		var here := _along(_bed_path, _bed_at)
		var ahead: Vector3 = _along(_bed_path, _bed_at + .1) - here
		var goal := atan2(ahead.x, ahead.z) if left > .02 else rotation.y
		if not _bed_out and left < .15: goal = yaw_out
		o.yaw = rotate_toward(rotation.y, goal, Sim.TURN_W * gdt)
		var off := absf(Sim.angd(goal, o.yaw))
		if left > 0.0:
			var further: Vector3 = _along(_bed_path, _bed_at + .45) - _along(_bed_path, _bed_at + .35)
			var bend := absf(Sim.angd(atan2(further.x, further.z), goal)) if left > .45 else 0.0
			var pace := .5 if left < .15 else clampf(1.4 - off * 1.3, 0.0, 1.0) * clampf(1.0 - bend * .4, .5, 1.0)
			_bed_at = minf(length, _bed_at + BED_PACE * pace * gdt)
		o.pos = _along(_bed_path, _bed_at)
		if left > 0.0 or off > .01: o.anim = "Walk"
		if _bed_out or left > 0.0 or off > .05: return o
		_bed_k = 1e-4
	else: _bed_k = minf(1.0, _bed_k + gdt / (BED_DOWN if t.k != "scanner" else BED_DOWN * .82))
	return _on_the_edge(_bed_k, _bed_out, o, Ss, E, C, yaw_out, Y0)

# Between standing at S, sitting on the edge at E with his back to the bed and lying at C with his feet along yaw Y0.
func _on_the_edge(k: float, out: bool, o: Dictionary, Ss: Vector3, E: Vector3, C: Vector3, yaw_out: float, Y0: float) -> Dictionary:
	if k < BED_SIT:
		o.w = ease01(k / BED_SIT)
		o.pos = Ss.lerp(E, o.w)
		o.anim = "Sitting_Exit" if out else "Sitting_Enter"
		o.spd = 1.4
	else:
		var turn := clampf((k - BED_SIT) / (BED_TURNED - BED_SIT), 0.0, 1.0)
		var back := ease01((k - BED_TURNED) / (1.0 - BED_TURNED))
		var u := ease01(turn)
		o.pos = E.lerp(C, u)
		o.yaw = lerp_angle(yaw_out, Y0, u)
		o.w = 1.0
		o.lie = lerpf(BED_LEAN * u, 1.0, back)
		_bed_on = u
		_bed_knee = ease01(turn * 1.5)
		_bed_lift = .16 * sin(turn * PI)
		_bed_prop = ease01(turn * 2.2) * (1.0 - ease01(back * 1.5))
		o.anim = "Sitting_Idle"; o.spd = 0.5
	return o
const BED_DOWN := 2.2       # s from standing at the bedside to lying
const BED_UP := 1.75        # and back
# How long he may go on lying after the sim has told him to get up: its own time for that is 2.6 s, and what remains of the
# treatment (`rest`, run down at up to twice the pace) he would only stand and wait by the bed.
static func _bed_left(clock: float, rest: float) -> float:
	if rest > SEAT_T.lie + .1: rest = 0.0      # sent away before he was done
	return maxf(SEAT_T.lie - clock - .2, SEAT_T.lie - clock + rest * .5 - .95) - BED_UP
const BED_SIT := .28        # of it: he sits on the edge
const BED_TURNED := .72     # he sits along the bed, legs on it
const BED_LEAN := .24       # leaning back on his hands, of a right angle
var _bed_on := -1.0         # his hips: 0 on the edge, 1 where he lies; -1 he is not on a bed
var _bed_knee := 0.0        # knees: 0 as he sits, 1 straight
var _bed_lift := 0.0        # his legs are lifted over the edge
var _bed_prop := 0.0        # his hands are on the mattress behind him
var pelvis_h = 0.95
var lie_direct = false
var _last_free = null
# 0.9.7: some staff idles stand with feet far apart -> bring each foot to ~11 cm from the body centre line
func _narrow_legs() -> void:
	DisCue._undo(self)
	var sk = skel
	var tl = sk.find_bone("thigh_l"); var tr = sk.find_bone("thigh_r")
	var fl = sk.find_bone("foot_l"); var fr = sk.find_bone("foot_r")
	if tl < 0 or tr < 0 or fl < 0 or fr < 0: return
	var fwd: Vector3 = (sk.global_basis.inverse() * global_basis * Vector3(0, 0, 1)).normalized()
	var side: Vector3 = Vector3.UP.cross(fwd).normalized()
	var mid = (sk.get_bone_global_pose(tl).origin + sk.get_bone_global_pose(tr).origin) * 0.5
	for pr in [[tl, fl], [tr, fr]]:
		var hip = sk.get_bone_global_pose(pr[0]).origin
		var before = (sk.get_bone_global_pose(pr[1]).origin - mid).dot(side)
		var L = maxf(0.3, hip.distance_to(sk.get_bone_global_pose(pr[1]).origin))
		var want = 0.11 * signf(before)
		if absf(before) <= 0.13: continue
		var ang = clampf(atan((absf(before) - absf(want)) / L), 0.0, 0.3)
		DisCue._rot(self, sk.get_bone_name(pr[0]), fwd, ang)
		var after = (sk.get_bone_global_pose(pr[1]).origin - mid).dot(side)
		if absf(after) > absf(before): DisCue._rot(self, sk.get_bone_name(pr[0]), fwd, -2.0 * ang)

const MARK_SMALL := .7
const MARK_PIP := .56
const MARK_PIP_AT := Vector2(.46, .38)   # of the small one from the middle of the disease, in widths
static var _dbg_anim = OS.get_environment("DBGANIM") != ""
# The mark over a head. Over a patient: what is wrong with them, all the time. From 0.9.7 on it came and went (2.6 s of every 7) and was
# 5 pixels wide from the working height; who is ill with what could not be seen. Something urgent (toilet, out of patience)
# takes its place while it lasts, anything else sits small on its rim. Staff have no disease: over them it is the status alone.
var mark_top := 0.0     # how high above the head the mark reaches, metres; the caption stands on it
var mark_on := false
var mark_size := 1.0    # of the full width of a mark
var mark_pip := false   # with a small one on the rim
var mark_at := Vector3.ZERO     # where the mark is now
var mark_lift := -1.0           # raised over the marks of the neighbours, metres on the screen (WorldView._spread_marks); -1: just appeared
var mark_lift_to := 0.0
var mark_row := 0.0             # its height on the screen by which the marks are put in order
var mark_head := Vector3.ZERO   # where the head usually is from the body: the mark does not hop with a hiccup or a nod
func badge_tick(alive: bool, zoom := 24.0, dt := 0.0) -> void:
	mark_top = 0.0
	mark_on = false
	var bubble := th_bubble != null and th_bubble.visible and th_bubble.texture != null
	var shown: bool = badge != null and alive and not (bubble and th_urgent) and bool(StatusBubbles.zoom_visibility(zoom, false).get("badge", true))
	if badge: badge.visible = shown
	if not shown and not bubble:
		mark_lift = -1.0
		return
	mark_on = true
	var w := StatusBubbles.mark_width()
	# seen from above at about 48 degrees a metre up is .7 of a metre on the screen
	var lift := maxf(0.0, mark_lift)
	var head := head_world() - global_position
	var aside := Vector2(head.x, head.z)
	aside -= aside.limit_length(.4)     # nor does it follow somebody leaning: it goes aside only with one who lies
	head = Vector3(aside.x, head.y, aside.y)
	mark_head = head if mark_lift < 0.0 or mark_head.distance_to(head) > 1.2 else mark_head.lerp(head, 1.0 - exp(-1.5 * dt))
	var at := global_position + mark_head + Vector3(0, (w * .5 + .14 * head_scale * head_k + lift) / .7, 0)
	mark_at = at
	mark_top = (w + .14 + lift) / .7
	if shown:
		_mark(badge, w)
		badge.global_position = at
	mark_size = 1.0 if shown or th_urgent else MARK_SMALL
	mark_pip = shown and bubble
	if bubble:
		_mark(th_bubble, w * (MARK_PIP if mark_pip else mark_size))
		var cam := get_viewport().get_camera_3d() if mark_pip else null
		th_bubble.global_position = at + (cam.global_basis * Vector3(MARK_PIP_AT.x, MARK_PIP_AT.y, 0) * w if cam else Vector3.ZERO)

func mark_sprite() -> Sprite3D: return badge if badge and badge.visible else th_bubble

func _mark(sprite: Sprite3D, width: float) -> void:
	var px := width / float(sprite.texture.get_width())
	if not is_equal_approx(sprite.pixel_size, px): sprite.pixel_size = px

# its waiting place is in the row outside the entrance and it is there (or moving up by one place), not walking past
static func _waits_outside(sim, e: Dictionary) -> bool:
	return float(e.wsp.y) >= float(sim.S.h - 1) - 0.01 and Vector2(float(e.x) - float(e.wsp.x), float(e.y) - float(e.wsp.y)).length() < 1.6

# Run clip for a walking body at sim speed v (m/s of game time), with the on / off gap and the hold of plan 1.8
func _run_on(v: float, gdt: float) -> bool:
	if not follow_body: return v > RUN_ON
	if not _running:
		if v > RUN_ON:
			_running = true
			_run_t = 0.0
	else:
		_run_t += gdt
		if v < RUN_OFF and _run_t >= RUN_HOLD: _running = false
	return _running

func is_fixed() -> bool:
	return pushing or at_handles or _post_on or (seated or lab_sit) and (_seat_w > 0.3 or lie_k > 0.05)

# An orderly with a stretcher (AmbulanceView.rides): he walks round to the handles, takes them, and from then on the
# stretcher goes with his body. He turns slower, others step aside for him, and he walks at any speed: the run clip swings
# the arms and needs a longer stride than there is room for behind the wheels.
var pushing := false
var at_handles := false      # there already, waiting to go
var _run_w := 0.0            # the run clip is on
var push_w := 0.0            # hands on the handles, leaning into them
var _rounds_bed := false     # on the way round to the handles: not through the stretcher
var _grips: Array[Vector3] = []   # where his hands are on it
var _to_gate := false
const PUSH_TURN := 3.0       # rad/s
const PUSH_LEAN := .09       # rad, each of two joints of the spine
const BED_DETOUR := 6        # tiles more than straight past the stretcher
const AMBULANCE = preload("res://scripts/view/ambulance_view.gd")
const Bedside = preload("res://scripts/view/bedside.gd")
# view-only walk (lab nurse goes round the counter): sim position stays at the staff spot
var vw_pos = null
var vw_pts = []
var vw_goal = ""
var vw_planned_pv = false
const VW_PACE := 1.6        # m/s
var vw_pace := VW_PACE
var _draw_from := 0.0       # how much of the blood test was over when she came to his arm
var vw_home = Vector3.ZERO
var vw_arrived = false
var vw_arr_t = 0.0
var vw_home_pts = []

# ---------- 0.9.9 visual navigation (view-only; the sim position is untouched) ----------
var nav_pos = null
var retch_t = 0.0
var mop_node: Node3D
var mop_shaft_piv: Node3D
var mop_target = null
var mop_phase := 0.0
var mop_stand := Vector3.INF
var mop_face := Vector3.INF
var mop_yaw := 0.0
var mop_tip_world := Vector3.INF
var mop_vel_world := Vector3.ZERO
var mop_head_yaw := 0.0
var talk_sit_w := 0.0
var rush_vis = false
static var _dbg_thru = OS.get_environment("DBG_THRU") != ""
var vel = Vector3.ZERO
var pace := 0.0      # m/s he walks at, without the dips of a moment at corners and between two tiles
var _gait_v := -1.0   # smoothed body travel speed while a walk or jog clip plays (-1 = not walking)
var _vis_prev := Vector3.INF   # where the body was drawn the frame before last (see body_v in sync)
var _tgt_travel_prev := 0.0     # the target's planar travel last frame, m
var _prev_tgt = Vector3.INF
var nav_pts = []
var nav_goal = Vector2i(-9999, -9999)
var hidden_at_ms := 0   # when the view last culled this puppet (pooled while off-screen)

# Pooled puppet coming back on screen after its entity moved away: drop every view-only route and
# start from the sim position, as a freshly built puppet would. Pose, look and props are kept.
func teleport(pos: Vector3, yaw: float) -> void:
	position = pos
	rotation.y = yaw
	nav_pos = null
	nav_pts.clear()
	nav_goal = Vector2i(-9999, -9999)
	sep_off = Vector3.ZERO
	sep_v = Vector3.ZERO
	_prev_tgt = Vector3.INF
	vw_pos = null
	vw_pts.clear()
	vw_goal = ""
	vw_arrived = false
	_keep_off = Vector2i.MIN
var nav_replan = 0.0
var _nav_yaw := INF
var _nav_turning := false

static func _tile_at(pos: Vector3) -> Vector2i:
	return Vector2i(floori(pos.x), floori(pos.z))

# The tile where the patient of this errand sits: no route or straight line of the worker crosses it (the walls and the
# furniture are kept at a margin, he only by his tile: the nurse has to stand right beside him).
var _keep_off := Vector2i.MIN

func _nav_segment_clear(view, a: Vector3, b: Vector3, skip: Vector2i, shut := Vector2i.MIN) -> bool:
	var tile := _tile_at(a)
	var end := _tile_at(b)
	if tile != skip and view.nav_blocked(tile.x, tile.y): return false
	var dir := Vector2i(signi(end.x - tile.x), signi(end.y - tile.y))
	while tile != end:
		# Compare the ray's crossing times at the next X and Z grid lines.
		# Ignore axes that have already reached the final tile.
		var dx := (tile.x + maxi(dir.x, 0) - a.x) / (b.x - a.x) if tile.x != end.x else INF
		var dz := (tile.y + maxi(dir.y, 0) - a.z) / (b.z - a.z) if tile.y != end.y else INF
		if dx < dz:
			tile.x += dir.x
		elif dz < dx:
			tile.y += dir.y
		else:
			if view.nav_blocked(tile.x + dir.x, tile.y) or view.nav_blocked(tile.x, tile.y + dir.y): return false
			tile += dir
		if tile != skip and (tile == shut or view.nav_blocked(tile.x, tile.y)): return false
	return true

func _nav_los(view, a: Vector3, b: Vector3, skip: Vector2i, margin := .2) -> bool:
	if not _nav_segment_clear(view, a, b, skip, _keep_off): return false
	if margin <= 0.0: return true
	for o: Vector3 in [Vector3(margin, 0, 0), Vector3(-margin, 0, 0), Vector3(0, 0, margin), Vector3(0, 0, -margin)]:
		if not _nav_segment_clear(view, a + o, b + o, skip):
			return false
	return true
func _nav_plan(view, a: Vector3, b: Vector3) -> Array:
	var st := _tile_at(a)
	var gl := _tile_at(b)
	if view.nav_blocked(gl.x, gl.y): return []
	if _nav_los(view, a, b, st): return [b]
	var tiles: Array[Vector2i] = view.nav_tiles(st, gl) if _keep_off == Vector2i.MIN else view.nav_tiles(st, gl, _keep_off)
	if tiles.is_empty(): return []
	var gc := Vector3(gl.x + .5, b.y, gl.y + .5)
	var pts = [gc]
	if _nav_los(view, gc, b, gl): pts.append(b)
	for i in range(tiles.size() - 2, 0, -1):
		var k := tiles[i]
		pts.push_front(Vector3(k.x + .5, 0, k.y + .5))
	# string-pull
	var out = []; var cur = a; var j = 0
	while j < pts.size():
		var far := -1
		for m in range(pts.size() - 1, j - 1, -1):
			if _nav_los(view, cur, pts[m], st): far = m; break
		if far < 0:
			# Re-centre in a valid start tile when just outside normal wall clearance.
			# A centreline check still forbids entering blocked tiles.
			if not _nav_los(view, cur, pts[j], st, 0.0): return []
			far = j
		out.append(pts[far]); cur = pts[far]; j = far + 1
	return out

# Where the body goes when it is ahead of its sim position and that will come past within its next 2 m (somebody who has
# just left a bed): slowly on along the same route, up to LEAD ahead and not into another room, until the sim is level
# with it. Without this it went back to meet the sim and turned round on the move. INF: it just follows the sim.
const LEAD := 1.3
const LEAD_PACE := .6
static func _ahead_of_sim(sim, e, at: Vector3) -> Vector3:
	var start := Vector3(float(e.x) + .5, at.y, float(e.y) + .5)
	var off := at.distance_to(start)
	if e.get("path") == null or off < .015: return Vector3.INF
	var route := [start]
	var gone := 0.0
	var mine := -1.0   # m along the route to the body
	for t in e.path:
		var from: Vector3 = route.back()
		var to := Vector3(float(t.x) + .5, at.y, float(t.y) + .5)
		route.append(to)
		if mine < 0.0:
			var near := Geometry3D.get_closest_point_to_segment(at, from, to)
			var m := gone + from.distance_to(near)
			if m > 2.0: break
			if near.distance_to(at) < minf(.35, off) and m > .015: mine = m     # further than the sim itself: he is behind it
		gone += from.distance_to(to)
		if gone > 2.0: break
	if mine < 0.0: return Vector3.INF
	if mine >= LEAD: return at
	var goal := _along(route, minf(mine + .4, LEAD))
	var here := _tile_at(at)
	var there := _tile_at(goal)
	if here == there: return goal
	var room = sim.roomAt(there.x, there.y)
	var door: bool = room != null and there.x == int(room.door.x) and there.y == int(room.door.y)
	return at if door or not is_same(room, sim.roomAt(here.x, here.y)) else goal

func _nav(sim, view, desired: Vector3, gdt: float, face_travel := false, body_v := 0.0, pace := 0.0) -> Vector3:
	var gt := _tile_at(desired)
	if sim != null and view.item_at_tile(gt.x, gt.y) != null and view.nav_blocked(gt.x, gt.y):
		var dy = desired.y
		desired = _nearest_free(sim, view, desired, _last_free); desired.y = dy
		gt = _tile_at(desired)
	if nav_pos == null:
		nav_pos = position - sep_off; nav_pos.y = desired.y
		nav_replan = 0.0
		_nav_escape = false
		_lost_t = 0.0
	_nav_yaw = INF
	_nav_turning = false
	if gdt <= 0.0: return nav_pos
	# Settled: already standing on the same target as last frame, with the clear line of sight to
	# it checked against this nav table. The full pass would re-check it and pop the same
	# one-point route, so go straight to its result.
	if _nav_rest_ok and desired == _nav_rest and nav_pos == _nav_rest_pos and nav_pts.is_empty() and is_same(view.get("_tiles"), _nav_rest_tiles):
		nav_goal = gt
		nav_replan -= gdt
		return nav_pos
	_nav_rest_ok = false
	if _nav_escape:
		var out := Vector3(_nav_exit.x - nav_pos.x, 0, _nav_exit.z - nav_pos.z)
		var stride_out := minf(out.length(), 1.5 * gdt)
		if out.length() > .0001:
			if face_travel: _nav_yaw = rotate_toward(rotation.y, atan2(out.x, out.z), (PUSH_TURN if pushing else Sim.TURN_W) * gdt)
			nav_pos += out.normalized() * stride_out
		if out.length() - stride_out < .001:
			_nav_escape = false
			nav_pts.clear()
			nav_replan = 0.0
		nav_pos.y = desired.y
		return nav_pos
	var d: float = nav_pos.distance_to(desired)
	var here := _tile_at(nav_pos)
	nav_replan -= gdt
	if not view.nav_blocked(gt.x, gt.y) and _nav_los(view, nav_pos, desired, here):
		nav_pts = [desired]
		nav_goal = gt
	elif gt != nav_goal or nav_replan <= 0.0:
		nav_pts = _nav_plan(view, nav_pos, desired); nav_goal = gt; nav_replan = 0.4
	if free_figures and sim != null:
		_lost_t = _lost_t + gdt if nav_pts.is_empty() and d > .6 and view.nav_open(gt.x, gt.y) else 0.0
		if _lost_t > LOST_WAIT:
			_lost_t = 0.0
			_nav_exit = _nearest_open(view, nav_pos)
			if not _nav_exit.is_finite(): _nav_exit = desired
			_nav_escape = true
	var left = (pace if pace > 0.0 else maxf(1.5, body_v) + clampf(d - 0.4, 0.0, 1.5)) * gdt
	while left > 0.0 and not nav_pts.is_empty():
		var nx: Vector3 = nav_pts[0]
		var dv: Vector3 = nx - nav_pos
		var dd := dv.length()
		if dd < .0001:
			nav_pts.pop_front()
			continue
		if face_travel and Vector2(dv.x, dv.z).length() > .012:
			var wanted := atan2(dv.x, dv.z)
			if is_inf(_nav_yaw): _nav_yaw = rotate_toward(rotation.y, wanted, (PUSH_TURN if pushing else Sim.TURN_W) * gdt)
			if absf(Sim.angd(wanted, _nav_yaw)) > Sim.WALK_ANGLE:
				_nav_turning = true
				break
		var stride := minf(dd, left)
		var next: Vector3 = nav_pos + dv * (stride / dd)
		# A route can become invalid when furniture is placed mid-step.
		if not _nav_los(view, nav_pos, next, _tile_at(nav_pos), 0.0):
			nav_pts.clear()
			nav_replan = 0.0
			break
		nav_pos = next
		left -= stride
		if dd <= stride: nav_pts.pop_front()
	nav_pos.y = desired.y
	var tiles = view.get("_tiles")
	if tiles != null and nav_pts.is_empty() and not _nav_turning and nav_pos.distance_squared_to(desired) < 1e-8 and not view.nav_blocked(gt.x, gt.y) and _nav_los(view, nav_pos, desired, _tile_at(nav_pos)):
		_nav_rest_ok = true; _nav_rest = desired; _nav_rest_pos = nav_pos; _nav_rest_tiles = tiles
	return nav_pos
var _nav_rest_ok := false
var _nav_rest := Vector3.INF
var _nav_rest_pos := Vector3.INF
var _nav_rest_tiles = null

func _tile_pts(sim, from: Vector3, gx: int, gy: int) -> Array:
	var pth = sim.path(int(floor(from.x)), int(floor(from.z)), gx, gy)
	if pth == null: return []
	var o = []
	for q in pth: o.append(Vector3(float(q.x) + .5, 0, float(q.y) + .5))
	return o

func _los(sim, a: Vector3, b: Vector3) -> bool:
	var n = int(ceil(a.distance_to(b) / 0.2))
	for i in range(1, n):
		var q = a.lerp(b, float(i) / n)
		for o in [Vector3.ZERO, Vector3(.28, 0, 0), Vector3(-.28, 0, 0), Vector3(0, 0, .28), Vector3(0, 0, -.28)]:
			if not sim.walk(int(floor(q.x + o.x)), int(floor(q.z + o.z))): return false
	return true

func _smooth(sim, pts: Array) -> Array:
	if pts.size() < 3: return pts
	var o = [pts[0]]
	var i = 0
	while i < pts.size() - 1:
		var j = pts.size() - 1
		while j > i + 1 and not _los(sim, pts[i], pts[j]): j -= 1
		o.append(pts[j]); i = j
	return o

# Where she can stand beside somebody on the stool at P who looks along f: side 1 on his right.
static func _beside(view, P: Vector3, f: Vector3, side: float) -> Array:
	var out := []
	var room = view.sim.roomAt(floori(P.x), floori(P.z))
	if room == null: return out
	var post: Dictionary = view.sim.spotStaff(room)
	for ahead: float in [.45, .3, .2, .1]:
		var goal := P + Vector3(-f.z, 0, f.x) * (.58 * side) + f * ahead
		if view.sim.roomAt(floori(goal.x), floori(goal.z)) != room or _tile_at(goal) == _tile_at(P): continue
		if [Vector3.ZERO, Vector3(.2, 0, 0), Vector3(-.2, 0, 0), Vector3(0, 0, .2), Vector3(0, 0, -.2)].all(func(o: Vector3) -> bool:
			var t := _tile_at(goal + o)
			return not view.nav_blocked(t.x, t.y)) and not view.nav_tiles(Vector2i(int(post.x), int(post.y)), _tile_at(goal), _tile_at(P)).is_empty(): out.append(goal)
	return out

# Which arm he lays on the counter: 1 the right one, -1 the left one if there is a wall or a cupboard on his right.
static func lab_side(view, sp: Dictionary) -> float:
	var P := Vector3(float(sp.x) + .5, 0, float(sp.y) + .5)
	var py := dir_yaw(sp.get("dir"))
	var f := Vector3(sin(py), 0, cos(py))
	return -1.0 if _beside(view, P, f, 1.0).is_empty() and not _beside(view, P, f, -1.0).is_empty() else 1.0

# The lab nurse goes round to the patient q and stands beside him, by the arm on the counter: his right side, else the
# left. While he is still walking in (vw_planned_pv false) she only comes as near as leaves his way to the stool free,
# and waits there.
func _vw_go_patient(sim, home: Vector3, q: Dictionary, r, view) -> void:
	vw_goal = "pat"; vw_arrived = false; vw_arr_t = 0.0
	vw_planned_pv = q.state == "treat"
	if vw_pos == null: vw_pos = home; vw_home = home
	var sp = q if vw_planned_pv else sim.spotPatient(r)
	var P := Vector3(float(sp.x) + .5, 0, float(sp.y) + .5)
	var py := dir_yaw(sp.get("dir"))
	var f := Vector3(sin(py), 0, cos(py))
	_keep_off = _tile_at(P)
	var best := []
	var arm := lab_side(view, sp)
	for side: float in [arm, -arm]:
		for goal in _beside(view, P, f, side):
			if best.is_empty(): best = _nav_plan(view, vw_pos, goal)
	if not vw_planned_pv:
		var way := [Vector3(float(q.x) + .5, 0, float(q.y) + .5)]
		for t in q.path: way.append(Vector3(float(t.x) + .5, 0, float(t.y) + .5))
		way.append(P)
		best = _stop_short(vw_pos, best, way, .85)
	elif best.is_empty():   # nowhere to stand by him: a step his way
		var nearby: Vector3 = vw_pos + (P - vw_pos).normalized() * .3
		if _nav_los(view, vw_pos, nearby, _tile_at(vw_pos), 0.0): best = [nearby]
	vw_pts = best
	var far := 0.0
	for i in best.size(): far += best[i].distance_to(best[i - 1] if i else vw_pos)
	vw_pace = clampf(far / 1.2, VW_PACE, 2.4)      # a long way round: quicker, he is waiting
	vw_home_pts = best.duplicate(); vw_home_pts.reverse(); vw_home_pts.append(vw_home)

# the least distance between two straight legs on the floor
static func _legs_apart(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> float:
	var near := Geometry2D.get_closest_points_between_segments(Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z), Vector2(d.x, d.z))
	return near[0].distance_to(near[1])

# the part of a route that keeps `gap` from somebody else's way
static func _stop_short(from: Vector3, route: Array, way: Array, gap: float) -> Array:
	var out := []
	for to: Vector3 in route:
		var n := maxi(1, ceili(from.distance_to(to) / .1))
		for i in range(1, n + 1):
			var at := from.lerp(to, float(i) / n)
			for k in range(1, way.size()):
				if _legs_apart(at, at, way[k - 1], way[k]) < gap:
					if i > 1: out.append(from.lerp(to, float(i - 1) / n))
					return out
		out.append(to)
		from = to
	return out

var vw_face = Vector3.INF
# 0.9.5: scanner operator stands beside the gantry panel (view-only walk from the staff spot)
func _vw_go_scanner(sim, view, home: Vector3, r) -> bool:
	var m = view.machine_of(r.id, ["scanner"]) if view else null
	if m == null: return false
	var piv: Node3D = m.piv
	var T: Transform3D = piv.global_transform
	var room_rect = sim.roomAt(int(floor(home.x)), int(floor(home.z)))
	for sgn in [1.0, -1.0]:
		var g: Vector3 = T * Vector3(.95 * sgn, 0, -.3)
		var gx = int(floor(g.x)); var gz = int(floor(g.z))
		if not sim.walk(gx, gz) or sim.roomAt(gx, gz) != room_rect: continue
		var it = view.item_at_tile(gx, gz)
		if it != null and not it.get("soft"): continue
		var pts = _tile_pts(sim, home, gx, gz)
		if pts.is_empty() and (gx != int(floor(home.x)) or gz != int(floor(home.z))): continue
		pts.push_front(home); pts.append(Vector3(g.x, 0, g.z))
		pts = _smooth(sim, pts); pts.pop_front()
		vw_goal = "pat"; vw_arrived = false; vw_arr_t = 0.0; vw_planned_pv = true
		vw_pts = pts
		vw_face = T * Vector3(0, 0, -.1)
		if vw_pos == null: vw_pos = home; vw_home = home
		vw_home_pts = pts.duplicate(); vw_home_pts.reverse(); vw_home_pts.append(vw_home)
		return true
	return false

func _vw_go_home(_sim, home: Vector3, view = null) -> void:
	vw_goal = "home"; vw_arrived = false; vw_pace = VW_PACE
	if view and vw_pos != null and _post_exit != Vector3.INF:     # round the stretcher first
		vw_pts = [_post_exit]
		vw_pts.append_array(_nav_plan(view, _post_exit, home))
		_post_exit = Vector3.INF
		return
	# 0.9.9: re-plan the way back from where the body really is (the staff spot may have moved): never through a counter
	if view and vw_pos != null:
		vw_pts = _nav_plan(view, vw_pos, home)
		return
	vw_pts = vw_home_pts.duplicate() if not vw_home_pts.is_empty() else [home]
	if vw_pts.size() > 0: vw_pts[vw_pts.size() - 1] = home

func _vw_step(gdt: float, view) -> Vector3:
	var before: Vector3 = vw_pos
	var left = vw_pace * gdt
	while left > 0.0 and not vw_pts.is_empty():
		var nx: Vector3 = vw_pts[0]
		var d: float = vw_pos.distance_to(nx)
		var step := minf(d, left)
		var next: Vector3 = vw_pos.move_toward(nx, step)
		if view and not _nav_los(view, vw_pos, next, _tile_at(vw_pos), 0.0):
			vw_pts.clear()
			return vw_pos - before
		vw_pos = next
		left -= step
		if d <= step: vw_pts.pop_front()
	if vw_pts.is_empty(): vw_arrived = true
	return vw_pos - before
var _lie_h = 0.61
const LEG_BONES := ["thigh_l", "thigh_r", "calf_l", "calf_r", "foot_l", "foot_r"]
var _leg_idx = []

# lying: legs go straight (blend leg bones to the rest pose) in sync with the tilt -> no "legs in the air"
func _straighten_legs(u: float, knee: float) -> void:
	if skel == null: return
	if _leg_idx.is_empty():
		for n in LEG_BONES: _leg_idx.append(skel.find_bone(n))
	for i in _leg_idx:
		if i < 0: continue
		var q: Quaternion = skel.get_bone_pose_rotation(i)
		var by := u if skel.get_bone_name(i).begins_with("thigh") else knee
		skel.set_bone_pose_rotation(i, q.slerp(skel.get_bone_rest(i).basis.get_rotation_quaternion(), clampf(by, 0, 1)))

# sitting up on the bed he leans on his hands
func _prop_up(w: float) -> void:
	var hips := to_local(skel.to_global(skel.get_bone_global_pose(hip_idx).origin))
	var to_rig := skel.global_transform.affine_inverse() * global_transform
	for side in [1.0, -1.0]:
		var end := "l" if side > 0.0 else "r"
		_ik2("upperarm_" + end, "hand_" + end, to_rig * Vector3(hips.x + side * .27, _lie_h + .06, hips.z - .36), w, to_rig.basis * Vector3(side * .4, .1, -1))

# lying: put the pelvis on the mattress centre (measured from the current pose, any clip / model scale)
func _place_lying() -> void:
	if skel == null or hip_idx < 0: return
	var n: Node = skel
	var chain = Transform3D()
	while n != model and n != null:
		chain = (n as Node3D).transform * chain if n is Node3D else chain
		n = n.get_parent()
	var pl: Vector3 = chain * skel.get_bone_global_pose(hip_idx).origin
	var R = Basis(Vector3(1, 0, 0), -lie_k * PI / 2.0) * Basis.from_scale(model.scale)
	var d_sit = Basis.from_scale(model.scale) * pl + Vector3(0, _gy, 0)
	var d_lie = Vector3(0, _lie_h + 0.085, 0)
	model.position = d_sit.lerp(d_lie, lie_k if _bed_on < 0.0 else _bed_on) - R * pl
var death_hold = false
var slide = 0.0
var sat0 = -1.0

static func ease01(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)

static func procQ(p) -> float:
	if p == null or p.state != "treat": return -1.0
	var T: float = p.get("tT") if p.get("tT") else maxf(0.001, float(p.get("t", 1.0)))
	return clampf(1.0 - float(p.t) / T, 0.0, 1.0)

# 0.9.9+: janitor's mop: dense floor-contact brush head, curved push stroke, and closed two-hand grip around the shaft
func _mop() -> Node3D:
	if mop_node == null:
		mop_node = Node3D.new()
		_ensure_unit_shadow()
		if _nurse_sh_mat != null:
			var spm := PlaneMesh.new(); spm.size = Vector2(0.48, 0.22)
			Geo.mi(mop_node, spm, _nurse_sh_mat, Vector3(0, -0.004, 0), 0.0, false)
		var bristle_mat = Geo.mat(Color("#dedcd2"), 0.95)
		var sole_mat = Geo.mat(Color("#cbc8bc"), 0.96)
		# Wide bottom contact pad + dense tufts sitting strictly above y=0 so bristles press on the floor, never under it
		Geo.box(mop_node, Vector3(0.34, 0.012, 0.118), sole_mat, Vector3(0, 0.008, 0), 0.003).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for i in 13:
			Geo.box(mop_node, Vector3(0.028, 0.034, 0.126), bristle_mat, Vector3(-0.156 + i * 0.026, 0.022, 0.006 * (i % 2 - 0.5)), 0.005).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Geo.box(mop_node, Vector3(0.354, 0.016, 0.124), Geo.mat(Color("#2b3138"), 0.65), Vector3(0, 0.041, 0), 0.004).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Geo.box(mop_node, Vector3(0.336, 0.032, 0.108), Geo.mat(Color("#2b5b94"), 0.46), Vector3(0, 0.058, 0), 0.007).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Geo.cyl(mop_node, 0.019, 0.024, 0.030, Geo.mat(Color("#414850"), 0.52), Vector3(0, 0.080, 0), 8).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mop_shaft_piv = Node3D.new()
		mop_shaft_piv.position = Vector3(0, 0.082, 0)
		mop_node.add_child(mop_shaft_piv)
		Geo.cyl(mop_shaft_piv, 0.0135, 0.0135, 1.30, Geo.mat(Color("#8c6239"), 0.58), Vector3(0, 0.65, 0), 8)
		Geo.cyl(mop_shaft_piv, 0.016, 0.016, 0.17, Geo.mat(Color("#2d3339"), 0.72), Vector3(0, 1.22, 0), 8)
		mop_node.top_level = true
		PropBake.bake(mop_node)
		add_child(mop_node)
	return mop_node
func _mop_spot(_sim, e):
	var t = e.get("cl") if e.get("cl") else e.get("task")
	if t == null: return null
	var o = t.get("o")
	if t.get("k") == "clean" and o is Dictionary and o.has("x"):
		return Vector3(float(o.x) + 0.5, 0, float(o.y) + 0.5)
	if t.get("k") == "wc" and o is Dictionary and o.get("sp") and o.sp.get("patient"):
		return Vector3(float(o.sp.patient.x) + 0.5, 0, float(o.sp.patient.y) + 0.5)
	return null
func _mop_place(gdt := 0.016) -> void:
	if skel == null or mop_node == null or mop_shaft_piv == null: return
	var fwd_sk: Vector3 = (skel.global_basis.inverse() * global_basis * Vector3(0, 0, 1)).normalized()
	var side_sk: Vector3 = Vector3.UP.cross(fwd_sk).normalized()
	var ph := mop_phase * 4.1
	var sweep := sin(ph)
	var vel_lat := cos(ph)
	# Curved crescent sweeping stroke: presses forward through the centre of the mess and arcs at turnarounds
	var arc_fwd := 0.055 * (1.0 - sweep * sweep) - 0.035 + 0.032 * sin(ph * 2.0)
	DisCue._rot(self, "spine_01", side_sk, 0.11)
	DisCue._rot(self, "spine_02", side_sk, 0.17)
	DisCue._rot(self, "spine_03", side_sk, 0.13)
	DisCue._rot(self, "spine_03", Vector3.UP, -0.12 * sweep)
	DisCue._rot(self, "Head", side_sk, 0.25)
	DisCue._rot(self, "Head", Vector3.UP, -0.09 * sweep)
	var fwd: Vector3 = global_basis * Vector3(0, 0, 1)
	var rgt: Vector3 = -global_basis.x
	var center_tip: Vector3 = global_position + fwd * 0.52
	if mop_target != null:
		var to_m: Vector3 = mop_target - global_position
		to_m.y = 0.0
		var f_dist := to_m.dot(fwd)
		var r_dist := to_m.dot(rgt)
		if f_dist > 0.18 and to_m.length() < 1.08:
			center_tip = global_position + fwd * clampf(f_dist - 0.055, 0.34, 0.62) + rgt * clampf(r_dist, -0.22, 0.22)
	var tip: Vector3 = center_tip + rgt * (0.20 * sweep) + fwd * arc_fwd
	tip.y = 0.007 + 0.005 * pow(absf(sweep), 4.0)
	if mop_tip_world != Vector3.INF and gdt > 0.0005:
		mop_vel_world = (tip - mop_tip_world) / gdt
	else:
		mop_vel_world = rgt * (0.86 * vel_lat)
	mop_tip_world = tip
	mop_head_yaw = rotation.y - 0.24 * sweep
	var head_basis := Basis(Vector3.UP, mop_head_yaw) * Basis(Vector3.FORWARD, -0.09 * vel_lat) * Basis(Vector3.RIGHT, 0.05)
	mop_node.global_transform = Transform3D(head_basis, tip)
	var s0: Vector3 = mop_shaft_piv.global_position
	var top_anchor: Vector3 = global_transform * Vector3(0.05 - 0.04 * sweep, 1.20, 0.24)
	var dir_up: Vector3 = (top_anchor - s0).normalized()
	var sx: Vector3 = dir_up.cross(fwd).normalized()
	if sx.length() < 0.01: sx = rgt
	var sz: Vector3 = sx.cross(dir_up).normalized()
	mop_shaft_piv.global_transform = Transform3D(Basis(sx, dir_up, sz), s0)
	var inv_sk := skel.global_transform.affine_inverse()
	var shaft_l: Vector3 = s0 + dir_up * 1.18
	var shaft_r: Vector3 = s0 + dir_up * 0.97
	# Offset wrists slightly behind/outside the handle and aim hand -> middle_03 across the wood so palms wrap the shaft
	var wrist_l: Vector3 = shaft_l + global_basis.x * 0.036 - fwd * 0.024
	var wrist_r: Vector3 = shaft_r - global_basis.x * 0.036 - fwd * 0.024
	var pole_l: Vector3 = skel.global_basis.inverse() * (global_basis * Vector3(0.65, -0.14, -0.45))
	var pole_r: Vector3 = skel.global_basis.inverse() * (global_basis * Vector3(-0.72, 0.04, -0.38))
	_ik2("upperarm_l", "hand_l", inv_sk * wrist_l, 1.0, pole_l)
	_ik2("upperarm_r", "hand_r", inv_sk * wrist_r, 1.0, pole_r)
	var hl_i := skel.find_bone("hand_l"); var ml_i := skel.find_bone("middle_03_l")
	if hl_i >= 0 and ml_i >= 0:
		var wrap_l: Vector3 = shaft_l - global_basis.x * 0.042 + fwd * 0.042 - dir_up * 0.022
		_aim(hl_i, ml_i, inv_sk * wrap_l, 1.0)
	var hr_i := skel.find_bone("hand_r"); var mr_i := skel.find_bone("middle_03_r")
	if hr_i >= 0 and mr_i >= 0:
		var wrap_r: Vector3 = shaft_r + global_basis.x * 0.042 + fwd * 0.042 - dir_up * 0.022
		_aim(hr_i, mr_i, inv_sk * wrap_r, 1.0)

func _pill() -> Node3D:
	if pill == null:
		pill = Node3D.new()
		Geo.box(pill, Vector3(.09, .06, .05), Geo.mat(Color.WHITE, .6), Vector3.ZERO, .005)
		Geo.box(pill, Vector3(.092, .018, .052), Geo.mat(Color("#e23a3a"), .6), Vector3(0, .02, 0), .002)
		attach_prop("pill", pill, "hand_r", Vector3(0, .08, .03))
		pill.visible = false
	return pill

# returns {node, t, r} of the bed/scanner item the seat spot belongs to
static func _bed_of(view, sp):
	if sp == null or sp.get("at") == null or view == null or view.wb == null: return null
	for rid in view.wb.items_nodes:
		for it in view.wb.items_nodes[rid]:
			var t = it.t
			if int(t.x) == int(sp.at.x) and int(t.y) == int(sp.at.y) and str(t.get("k", "")) in ["bed", "scanner", "autopsy"]:
				return it
	return null

func _bathroom_fixture(view, room_id, key: String) -> Node3D:
	if view == null or view.wb == null: return null
	for it in view.wb.items_nodes.get(room_id, []):
		if it.t.k == key: return it.piv
	return null

func _align_plain_chair(cushion: Vector3, weight: float) -> void:
	if skel == null or thigh_l < 0: return
	var right := skel.find_bone("thigh_r")
	if right < 0: return
	var hips := (skel.get_bone_global_pose(thigh_l).origin + skel.get_bone_global_pose(right).origin) * .5
	var adjustment := to_local(cushion) - to_local(skel.to_global(hips))
	adjustment.y = 0.0
	model.position += adjustment.limit_length(.24) * weight

# which way he is going, for those who are led along a way of their own
func _way_yaw(to: Vector3) -> float:
	var step: Vector3 = to - position + sep_off
	return atan2(step.x, step.z) if Vector2(step.x, step.z).length() > .002 else rotation.y

# Round a stretcher in the street to its far end, over the pavement: past it on the side of the road.
func _gate_step(view, ride: Dictionary, to: Vector3, gdt: float) -> Vector3:
	var here: Vector3 = (nav_pos if nav_pos != null else position - sep_off) * Vector3(1, 0, 1)
	_to_gate = true
	var fwd := AMBULANCE.Ride.ahead(ride.yaw)
	var side := Vector3(fwd.z, 0, -fwd.x)
	if side.z < 0.0: side = -side
	var from: Vector3 = here - ride.pos
	var goal := to
	if from.dot(fwd) > -1.0:
		var gate: Vector3 = view.ambulance_view.gate()
		if here.z < gate.z - .1: goal = gate if absf(here.x - gate.x) < .12 else Vector3(gate.x, 0, minf(here.z, gate.z - .9))
		elif from.dot(side) < .62: goal = ride.pos + fwd * maxf(from.dot(fwd), .4) + side * .72
		else: goal = ride.pos - fwd * 1.15 + side * .72
	return here.move_toward(goal, 1.5 * gdt)

# ---------- a place by a bed (Bedside) ----------
var _post_on := false       # he has got to it
const POST_NEAR := 1.7      # m he goes without turning away from the patient
var _post_goal := Vector3.INF
var _post_w := 0.0
var _post_l := Vector3.INF  # what his hands hold
var _post_r := Vector3.INF
var _post_lean := 0.0       # rad
var _post_exit := Vector3.INF   # where he goes first when he leaves
var _post_back := false     # a step backwards

func _go_to_post(pos: Vector3, home: Vector3, view) -> void:
	if vw_pos == null:
		vw_pos = (nav_pos if nav_pos != null else position - sep_off) * Vector3(1, 0, 1)
		vw_home = home
	if vw_goal == "post" and (_post_goal.distance_to(pos) < .35 or vw_arrived and vw_pos.distance_to(pos) < POST_NEAR): return
	vw_goal = "post"; vw_arrived = false; vw_arr_t = 0.0
	_post_goal = pos
	_keep_off = Vector2i.MIN
	vw_pts = _nav_plan(view, vw_pos, pos)
	vw_home_pts = []

# carried or asleep: arms along the body
func _arms_down() -> void:
	var to_rig := skel.global_transform.affine_inverse() * global_transform
	for side: float in [1.0, -1.0]:
		var end := "l" if side > 0.0 else "r"
		_ik2("upperarm_" + end, "hand_" + end, to_rig * Vector3(.25 * side, _lie_h + .07, .07), lie_k, to_rig.basis * Vector3(side, .1, 0))

func _hold_post() -> void:
	var fwd: Vector3 = (skel.global_basis.inverse() * global_basis * Vector3(0, 0, 1)).normalized()
	var side := Vector3.UP.cross(fwd).normalized()
	var lean := _post_lean * _post_w
	for part in [["spine_01", .35], ["spine_02", .35], ["spine_03", .3], ["Head", .9]]: DisCue._rot(self, part[0], side, lean * part[1])
	if _post_r == Vector3.INF: return
	if _post_lean > .2: _lean_to({"l": _post_l, "r": _post_r}, _post_w, .32)
	var to_rig := skel.global_transform.affine_inverse()
	for end in ["l", "r"]:
		var goal: Vector3 = _post_l if end == "l" else _post_r
		if goal == Vector3.INF: continue      # the tray is in it
		var shoulder := hand_world("upperarm_" + end)
		goal += (shoulder - goal).normalized() * FINGERS       # the wrist stops short, the fingers are there
		_ik2("upperarm_" + end, "hand_" + end, to_rig * goal, _post_w, (to_rig.basis * global_basis * Vector3(.55 if end == "l" else -.55, -.8, -.3)).normalized())

func sync(sim, e: Dictionary, gdt: float, view) -> void:
	cue_t += maxf(gdt, 0.0) / X1_PACE
	var tgt = Vector3(float(e.x) + 0.5, 0.0, float(e.y) + 0.5)
	var yaw: float = e.get("yaw", 0.0)
	var anim = "Idle"
	var spd = 1.0
	var st: String = e.state
	if st == "staff_wc": st = str(e.get("wc_phase", st))
	var v: float = e.get("v", 0.0)
	var vs = e.get("vs")
	if _chair_piv != null and not is_same(_chair_ref, vs): _chair_home(gdt)
	cue_vs = vs
	var moving = e.get("path") != null and e.path.size() > 0 and v > 0.03 and not e.get("turning", false)
	route = e.get("path")
	at_work = is_staff and not moving and st == "work"
	if not moving and not e.get("turning", false): _running = false   # a stop ends the run (turning on the spot keeps it)
	var want_lie = 0.0
	_bed_on = -1.0
	var lie_h = 0.61
	var hs_target = 1.0
	var show_pill = false
	var show_ticket = false
	var want_mask = false
	var hose_to = null
	var moon_stomp := 0.0
	var recovery_time := -1.0
	var show_tube = false
	var want_mop = false
	var want_wrench = false
	var want_scalpel = false
	var drape_k := 0.0         # how far the sheet is spread over him, from the feet up
	var chair_cushion := Vector3.INF
	var fixture: Node3D
	var wc_gesture := st in ["wcL", "wcF", "wcD", "wc4"]
	var wash_second_hand := Vector3.INF
	rush_vis = e.get("rush") == true and st == "wc1"
	var cam_zoom: float = float(view.cam.size) if (view != null and view.cam != null) else 24.0
	# Status bubble at ~15 Hz, staggered by id; at once on a state change and when frames were
	# skipped (first sight, re-shown from the pool, several syncs in one frame in tests).
	var process_frame := Engine.get_process_frames()
	var phase := int(eid) if spread_by_id else 0
	if not spread_by_id or process_frame != _sync_frame + 1 or st != _thought_st or posmod(frame_i + phase, 4) == 0:
		_thought_st = st
		_sync_thought(sim, e, cam_zoom)
	_sync_frame = process_frame
	retch_t = maxf(0.0, retch_t - gdt)
	reach_r = Vector3.INF; reach_world = Vector3.INF; reach_w = 0.0; reach_left = false; clip_w = 0.0
	draw_w = 0.0
	var drawing := false
	seated = vs != null
	lab_sit = false
	if st != "treat": _lab_known = false
	shock_t = maxf(0.0, shock_t - gdt)
	var post = view.bedside.posts.get(e.id) if view and is_staff else null       # his place by a bed (Bedside)
	var laid = view.bedside.lying.get(e.id) if view and not is_staff else null   # on the operating table, or carried over
	if laid != null:
		tgt = laid.pos
		yaw = laid.yaw
		want_lie = 1.0
		lie_h = laid.h
		lie_direct = true
		drape_k = laid.sheet
		spd = .2
		_seat_w = 0.0
		if laid.has("up"):     # he sits up, his legs go over the side and he gets off
			var side: Vector3 = laid.side
			var edge: Vector3 = laid.pos + side * .30 + Vector3(sin(yaw), 0, cos(yaw)) * .2
			var r := _on_the_edge(1.0 - laid.up, true, {"yaw": atan2(side.x, side.z), "lie": 0.0}, edge + side * .45, edge, laid.pos, atan2(side.x, side.z), laid.yaw)
			tgt = r.pos; yaw = r.yaw; anim = r.anim; spd = r.spd; want_lie = r.lie
			_seat_w = r.w; _seat_h = lie_h - .05
			seated = true
	elif st == "dead" and not e.get("transport", {}).get("moving", false) and not (view and view.ambulance_view.rides.has(e.id)):
		anim = "Death01"
		if e.get("body") == "carry": tgt.y = 0.95
		if cur == anim_name("Death01") and ap.current_animation_position >= ap.current_animation_length - 0.08: spd = 0.0
	elif st == "stretcher" or (st in ["partner_wait", "partner_board"] and e.get("board_on_stretcher")) or st == "dead":
		var bed = view.ambulance_view.rides.get(e.id)
		if bed:
			tgt = AMBULANCE.lying_at(bed)
			yaw = bed.lie
		want_lie = 1.0
		lie_h = 0.79
		lie_direct = true
		spd = .2
		_seat_w = 0.0
	elif st == "ambulance_walkout":
		tgt = view.ambulance_view.walker_position(sim, e)
		yaw = _way_yaw(tgt)
		anim = "Walk"
		spd = .75
		_seat_w = 0.0
	elif st == "partner_board":
		tgt = view.ambulance_view.walker_position(sim, e)
		yaw = _way_yaw(tgt)
		anim = "Walk"
		spd = .88
	elif not is_staff and st == "queue" and e.dis == "finish_fever" and vs == null and not moving:
		anim = "Jog_Fwd"
		spd = .84
	elif vs:
		var pose: String = vs.pose
		var T: float = SEAT_T.get(pose, 0.9)
		var k: float = clampf(float(vs.t) / T, 0.0, 1.0)
		var sp = vs.get("sp")
		var first_seen := false
		if not is_same(vs, _vs_ref):
			first_seen = vs.ph == "sat"
			_tuck = 0.0
			_vs_ref = vs; _vs_from = position - sep_off
			_seat_entry_blocked = false
			_chair_pos = _vs_from; _chair_stand = null; _chair_retry = 0.0
			_chair_k = 0.0 if vs.ph == "down" else 1.0
			_vs_pts.clear()
		if pose == "lie":
			var b = _bed_of(view, sp)
			var lk = 1.0 if vs.ph == "sat" else (k if vs.ph == "down" else 1.0 - k)
			var bk = str(b.t.get("k")) if b else ""
			if b and (bk.begins_with("bed") or bk == "scanner") and _bed_side(sim, b) != 0:
				# v43 bed: walk to the bed side, sit on the edge (back to the bed), swing in and lie down; reverse to get up
				var r = _bed_pose(sim, b, sp, view, gdt, float(e.t) if st == "treat" else 0.0)
				tgt = r.pos; yaw = r.yaw; anim = r.anim; spd = r.spd; want_lie = r.lie; lie_h = MATT_H.get(bk, .61)
				_seat_w = r.w; _seat_h = lie_h - .05
				lie_direct = true
				if bk == "scanner":
					# CT table slides into the gantry with the patient (procFx sc46), only while fully lying
					var fwd = Vector3(sin(b.piv.rotation.y), 0, cos(b.piv.rotation.y))
					if st == "treat" and vs.ph != "down" and want_lie >= 1.0:
						if sat0 < 0: sat0 = 0.0
						sat0 += gdt
						var left: float = _bed_left(float(vs.t), float(e.t)) if vs.ph == "up" else _bed_left(0.0, SEAT_T.lie) + maxf(0.0, float(e.t) - SEAT_T.lie) * .6
						var passed := clampf((sat0 - .4) / maxf(.1, sat0 + left - .9), 0.0, 1.0)
						var kk = (.4 * ease01(sat0 / .45) + .6 * passed) * ease01(left / .5)
						tgt -= fwd * SLIDE * kk
						view.set_room_k(e.get("room"), kk, true)
						view.scan_line(b.piv, ease01((kk - .3) / .1))
					else:
						sat0 = -1.0
						view.set_room_k(e.get("room"), 0.0, true)
			elif b:
				lie_h = MATT_H.get(bk, 0.61)
				var bc = b.piv.position
				var byaw = b.piv.rotation.y
				var fwd = Vector3(sin(byaw), 0, cos(byaw))
				if bk == "scanner": bc += fwd * 0.1
				tgt = tgt.lerp(bc, ease01(lk * 1.6))
				yaw = lerp_angle(yaw, byaw, ease01(lk * 1.4))
				# CT table slides into the gantry with the patient (procFx sc46)
				if bk == "scanner" and st == "treat" and vs.ph == "sat":
					if sat0 < 0: sat0 = 0.0
					sat0 += gdt
					var kk = ease01(sat0 / 0.9) * ease01((float(e.t) - SEAT_T.lie) / 0.9)
					tgt -= fwd * SLIDE * kk
					view.set_room_k(e.get("room"), kk, true)
				else: sat0 = -1.0
				# 45.x: straight lie-back onto the table from standing (never "sitting on air" beside it)
				want_lie = ease01(lk * 1.4)
				anim = "Idle"; spd = 0.35
				_seat_w = 0.0
			else:
				_seat_w = 0.0
				want_lie = ease01(lk * 1.4); anim = "Idle"; spd = 0.35
		else:
			# v43 natural sitting: walk to a point in front of the seat, turn, lower onto the cushion (and back)
			var sk = _seat_kind(sim, e, sp, pose)
			var syaw = dir_yaw(sp.get("dir") if sp.get("dir") != null else e.get("dir"))
			var f = Vector3(sin(syaw), 0, cos(syaw))
			var A = Vector3(float(sp.x) + .5, 0, float(sp.y) + .5)
			var M = A + f * float(SIT_F.get(sk, .2))
			if sk == "chair" and (is_staff or st == "treat"): chair_cushion = M + f * _tuck
			var SD = float(STAND_F.get(sk, .65))
			var Sx = A + f * SD
			_seat_h = float(SEAT_H.get(sk, .5))
			if _chair_k < 1.0 and vs.ph == "up":
				_chair_k = move_toward(_chair_k, 0.0, gdt / maxf(.2, T * .58))
				_seat_w = ease01(_chair_k)
				tgt = _chair_pos.lerp(M, _seat_w); yaw = rotation.y
				anim = "Sitting_Exit" if _seat_w > 0.0 else "Idle"
			elif _chair_k < 1.0:
				# The simulation's seat clock can finish while the model is
				# detouring. Finish walking before entering the sit animation.
				_chair_retry -= gdt
				if _chair_stand == null and _chair_retry <= 0.0:
					_vs_pts = _chair_route(view, A, M, Sx, f)
					_chair_retry = .4
					_seat_entry_blocked = _vs_pts.is_empty()
					if not _seat_entry_blocked: _chair_stand = _vs_pts.back()
				while not _vs_pts.is_empty() and _chair_pos.distance_squared_to(_vs_pts[0]) < .000001:
					_vs_pts.pop_front()
				tgt = _chair_pos; yaw = rotation.y; _seat_w = 0.0
				var back := _pull_back(view, A, f)
				if back > 0.0 and _chair_k <= 0.0 and _chair_stand != null and _chair_pos.distance_to(A) < 1.4:
					_pull = move_toward(_pull, back, 1.4 * gdt)
					_chair_slide(view, vs, A, f, _pull)
				if not _vs_pts.is_empty():
					var delta: Vector3 = _vs_pts[0] - _chair_pos
					var goal_yaw := atan2(delta.x, delta.z)
					yaw = rotate_toward(rotation.y, goal_yaw, Sim.TURN_W * gdt)
					anim = "Walk"; spd = .5
					if absf(Sim.angd(goal_yaw, yaw)) <= Sim.WALK_ANGLE:
						var next := _chair_pos.move_toward(_vs_pts[0], 2.2 * gdt)
						var pass_tile := _tile_at(A) if footing and _tile_at(_vs_pts[0]) == _tile_at(A) else _tile_at(_chair_pos)
						if view == null or _nav_los(view, _chair_pos, next, pass_tile, 0.0):
							_chair_pos = next; tgt = next; spd = 1.4
						else:
							_chair_stand = null; _vs_pts.clear()
				elif _chair_stand != null:
					yaw = rotate_toward(rotation.y, syaw, Sim.TURN_W * gdt)
					if absf(Sim.angd(syaw, yaw)) <= Sim.WALK_ANGLE:
						_chair_k = move_toward(_chair_k, 1.0, gdt / maxf(.2, T * .58))
					var b2 := ease01(_chair_k)
					tgt = _chair_pos.lerp(M, b2)
					anim = "Sitting_Enter" if _chair_k > 0.0 else "Walk"
					spd = _clip_len("Sitting_Enter") / maxf(.2, T * .58) if _chair_k > 0.0 else .5
					_seat_w = b2
					_chair_slide(view, vs, A, f, _pull * (1.0 - b2) if back > 0.0 else 0.2 * sin(PI * b2))
			elif vs.ph == "up":
				yaw = syaw
				if _chair_stand == null:
					_chair_pos = M
					var exit_route := _chair_route(view, A, M, Sx, f)
					_chair_stand = exit_route.back() if not exit_route.is_empty() else M
				anim = "Sitting_Exit"; spd = _clip_len("Sitting_Exit") / maxf(.2, T * .8)
				_tuck = move_toward(_tuck, 0.0, gdt * 1.2)
				M += f * _tuck
				tgt = M if k < .3 else M.lerp(_chair_stand, ease01((k - .3) / .45))
				_seat_w = 1.0 - ease01(k / .75)
				# 0.9.9: the chair slides back as the patient rises, so they step out in front of it, then it is pushed back in
				var room_back := _pull_back(view, A, f)
				if room_back > 0.0:
					_pull = room_back * ease01(k / .5)
					_chair_slide(view, vs, A, f, _pull - _tuck)
				else: _chair_slide(view, vs, A, f, 0.26 * (ease01(k / .35) if k < .6 else 1.0 - ease01((k - .6) / .4)) - _tuck)
			else:
				if is_staff:
					var up_to := _to_desk(view, A, f)
					_tuck = up_to if first_seen else move_toward(_tuck, up_to, gdt * .5)
					if _tuck > 0.0:
						_chair_slide(view, vs, A, f, -_tuck)
						M += f * _tuck
				tgt = M; yaw = syaw; _seat_w = 1.0
				anim = _sitting_clip(sim, e, view)
	elif wc_gesture:
		anim = "Idle"
		fixture = _bathroom_fixture(view, e.get("wcRoom"), "sink" if st == "wc4" else "wc")
		if fixture:
			var oa: Dictionary = e.oa if e.get("oa") else {}
			var progress := 1.0 - clampf(float(e.t) / 3.2, 0.0, 1.0) if st == "wc4" else clampf(float(oa.get("t", 0.0)) / maxf(.05, float(oa.get("T", 1.0))), 0.0, 1.0)
			var weight := ease01(progress / .20) * (1.0 - ease01((progress - .79) / .21))
			var point := Vector3(.0, .55, .20)
			var base := Vector3(0, 0, .69)
			if st == "wcF":
				base = Vector3(.49, 0, .29)
				point = Vector3(.02, .876, -.32)
			elif st == "wc4":
				base = Vector3(0, 0, .69)
				var rub := sin(progress * TAU * 5.0) * .04
				point = Vector3(-.06, .93, -.12 + rub)
				wash_second_hand = fixture.to_global(Vector3(.055, .941, -.14 - rub))
			else:
				var arc := sin(progress * PI * .76)
				if st == "wcD": arc = sin((1.0 - progress) * PI * .76)
				point = Vector3(.0, .55 + arc * .32, .21 - arc * .32)
			tgt = tgt.lerp(fixture.to_global(base), ease01(progress / .22))
			reach_world = fixture.to_global(point)
			reach_w = weight
			yaw = atan2(reach_world.x - tgt.x, reach_world.z - tgt.z)
	elif e.get("oa") or e.get("wash"):
		anim = "Interact"
	elif moving:
		anim = "Jog_Fwd" if _run_on(v, gdt) and not pushing else "Walk"
		spd = clampf(v / (WALK_SPEED if anim != "Jog_Fwd" else jog_speed), 0.35, 1.8)
	elif e.get("turning"):
		anim = "Walk"; spd = 0.5
	elif is_staff and e.get("mop"):
		anim = "Idle"; spd = 0.85; want_mop = true
		mop_phase += gdt
		# Stand next to the mess on the approach side and keep facing it without turning away to step back
		var M = _mop_spot(sim, e)
		var pos_clean: Vector3 = position - sep_off
		pos_clean.y = 0.0
		if M != null:
			if mop_face == Vector3.INF or mop_face.distance_to(M) > 0.25 or mop_stand == Vector3.INF:
				mop_face = M
				var away: Vector3 = pos_clean - M
				away.y = 0.0
				if away.length() > 0.18:
					away = away.normalized()
				else:
					away = -Vector3(sin(rotation.y), 0, cos(rotation.y))
				var B: Vector3 = M + away * 0.56
				if view:
					var angles := [0.0, PI / 4.0, -PI / 4.0, PI / 2.0, -PI / 2.0, 3.0 * PI / 4.0, -3.0 * PI / 4.0, PI]
					for ang in angles:
						var c: Vector3 = M + away.rotated(Vector3.UP, ang) * 0.56
						if not view.nav_blocked(floori(c.x), floori(c.z)):
							B = c
							break
				mop_stand = B
				var tk = e.get("cl") if e.get("cl") else e.get("task")
				mop_target = M + (B - M).normalized() * 0.28 if (tk and tk.get("k") == "wc") else M
				var fm: Vector3 = mop_target - B
				mop_yaw = atan2(fm.x, fm.z) if Vector2(fm.x, fm.z).length() > 0.05 else rotation.y
			tgt = pos_clean.move_toward(mop_stand, 1.35 * gdt)
			yaw = mop_yaw
		else:
			mop_target = null
			tgt = pos_clean
			yaw = rotation.y
	elif is_staff and e.type == "handyman" and (st == "do" or st == "fix"):
		anim = "Fixing_Kneeling"
		var tk_h = e.get("task")
		if (tk_h is Dictionary and str(tk_h.get("k", "")) == "fix") or st == "fix":
			want_wrench = true
			if view != null and tk_h is Dictionary and tk_h.get("o") != null:
				var m_fix = view.machine_of(int(tk_h.get("o", -1)), ["pumpmachine", "inflator", "elchair", "scanner", "xray", "dnaseq", "rebootpod", "cabinet"])
				if m_fix != null and is_instance_valid(m_fix.piv):
					var d_fix: Vector3 = m_fix.piv.global_position - tgt
					if Vector2(d_fix.x, d_fix.z).length() > 0.12:
						yaw = atan2(d_fix.x, d_fix.z)
	elif is_staff and e.type == "orderly" and st == "pick":
		anim = "Crouch_Idle"
	elif is_staff and st == "stretcher_handoff":
		anim = "Idle"
	elif is_staff and st == "work":
		var duty = sim.room_by_id(e.get("room"))
		var r = duty
		if duty and (duty.type == "intake_doctor" or Sim.Theatre.POSTS.has(duty.type)):
			r = sim.room_by_id(duty.par)
			if r:
				for slot in sim.v25Group(r):
					if slot.busy != null:
						r = slot
						break
		var p = null
		if r:
			for q in sim.S.pats:
				if q.get("room") == r.id and q.state == "treat": p = q; break
			if p == null and r.type == "lab":
				for q in sim.S.pats:
					if q.get("room") == r.id and q.state == "enter":
						if vw_arrived and vw_goal == "pat": vw_arr_t += gdt
						# and nearer as he leaves the way free behind him
						if vw_goal != "pat" or vw_arr_t > .25: _vw_go_patient(sim, tgt, q, r, view)
						if vw_pts.is_empty(): yaw = lerp_angle(rotation.y, atan2(float(q.x) + .5 - vw_pos.x, float(q.y) + .5 - vw_pos.z), ease_k(gdt, 12.0))
						break
		var transfer = sim.pat_by_id(e.get("receive_patient")) if float(e.get("receive_until", 0.0)) > sim.S.t else null
		if p == null and transfer and transfer.get("transport"):
			var bed = view.ambulance_view.rides.get(transfer.id)
			var incoming: Vector3 = bed.pos if bed else Vector3(float(transfer.x) + .5, 0, float(transfer.y) + .5)
			var toward: Vector3 = incoming - tgt
			anim = "Interact" if e.type == "nurse" else "Idle_Talking"
			if Vector2(toward.x, toward.z).length() > .1: yaw = atan2(toward.x, toward.z)
		if p:
			var qq = procQ(p)
			# face the patient (lying patients: their body centre on the bed/table)
			var pv = view.puppets.get(p.id) if view else null
			var pp = pv.position if pv else Vector3(float(p.x) + .5, 0, float(p.y) + .5)
			var dpp = pp - tgt
			if Vector2(dpp.x, dpp.z).length() > 0.15: yaw = lerp_angle(rotation.y, atan2(dpp.x, dpp.z), ease_k(gdt, 10.9))
			match r.type:
				"pharmacy":
					anim = "Interact" if qq > .4 and qq < .86 else "Idle_Talking"
					var desk := _desk_yaw(view, tgt) if carried_tray else INF
					if is_inf(desk):
						show_pill = qq > .3 and qq < .8
					else:
						_serve(p.id, qq, absf(Sim.angd(desk, rotation.y)) < .12)
						# to the counter while the tray goes down or comes up, wherever the patient stands
						if desk_t >= 0.0 or (desk_done == 0 and qq > .14) or (desk_done == 1 and qq > .83): yaw = lerp_angle(rotation.y, desk, ease_k(gdt, 10.9))
						show_pill = tray_desk != null and desk_done == 1 and qq > .24 and qq < .8
				"surgery", "neurosurgery", "transplant":
					var role_window := Vector2(.18, .83)
					match duty.type:
						"theatre_doctor": role_window = Vector2(.28, .67)
						"theatre_nurse": role_window = Vector2(.06, .44)
						"theatre_assistant": role_window = Vector2(.55, .93)
					anim = "Interact" if qq > role_window.x and qq < role_window.y else "Idle"
					spd = .8 if e.type == "doctor" else .65
					want_mask = true
					want_scalpel = (e.type == "doctor" and anim == "Interact")
				"psych":
					anim = "Idle_Talking"
					if not seated:
						clip_w = 0.85
				"inflate", "pump":
					# 0.9.7: doctor walks to the machine's other side, faces the patient across it and works the panel
					anim = "Idle"
					spd = 0.7
					var stg2 = view.machine_stage(r.id, ["pumpmachine", "inflator"]) if view else null
					if stg2 and qq < .9:
						if vw_goal != "pat":
							if vw_pos == null: vw_pos = tgt; vw_home = tgt
							var pts = _tile_pts(sim, vw_pos, int(floor(stg2.doc.x)), int(floor(stg2.doc.z)))
							pts.push_front(vw_pos); pts.append(stg2.doc)
							pts = _smooth(sim, pts); pts.pop_front()
							vw_pts = pts; vw_goal = "pat"; vw_arrived = false; vw_arr_t = 0.0
							vw_home_pts = pts.duplicate(); vw_home_pts.reverse(); vw_home_pts.append(vw_home)
						if vw_goal == "pat" and vw_pts.is_empty():
							vw_arrived = true; vw_arr_t += gdt
							# face between the patient and the camera, so the face and the panel hand read from the default view
							var dfp = stg2.pat - vw_pos
							var ty2 = lerp_angle(atan2(dfp.x, dfp.z), PI / 4.0, 0.45)
							yaw = lerp_angle(rotation.y, ty2, ease_k(gdt, 12.0))
							if Vector3(stg2.panel.x, 0, stg2.panel.z).distance_to(vw_pos) < 1.0:
								reach_world = stg2.panel
								var lp = (Basis(Vector3.UP, yaw).inverse() * (stg2.panel - vw_pos))
								reach_left = lp.x > 0.0
								reach_w = ease01(vw_arr_t / .4) * ease01((qq - .16) / .08) * (1.0 - ease01((qq - .78) / .06))
							clip_w = ease01(vw_arr_t / .4)
					elif vw_goal == "pat": _vw_go_home(sim, tgt, view)
				"diag", "xray", "cardio", "electro", "reboot", "genetics":
					# explain -> operate the console/machine -> report back
					anim = "Interact" if qq > .18 and qq < .82 else "Idle_Talking"
					spd = 0.7
					if r.type == "diag" and view:
						# 0.9.5: the operator walks over to the gantry panel while the patient is being scanned
						if qq < .86:
							if vw_goal != "pat": _vw_go_scanner(sim, view, vw_pos if vw_pos != null else tgt, r)
							if vw_goal == "pat" and vw_arrived and vw_face != Vector3.INF:
								var df = vw_face - (vw_pos if vw_pos != null else tgt)
								yaw = lerp_angle(rotation.y, atan2(df.x, df.z), ease_k(gdt, 12.0))
								# a hand on the panel while the table goes in, then he watches
								vw_arr_t += gdt
								var gantry = view.machine_of(r.id, ["scanner"])
								if gantry and vw_pos != null:
									anim = "Idle"
									var by: Vector3 = gantry.piv.global_transform.affine_inverse() * vw_pos
									reach_world = gantry.piv.global_transform * Vector3(signf(by.x) * .53, 1.02, -.49)
									reach_left = (Basis(Vector3.UP, yaw).inverse() * (reach_world - vw_pos)).x > 0.0
									reach_w = ease01(vw_arr_t / .4) * (1.0 - ease01((qq - .55) / .05))
						elif vw_goal == "pat": _vw_go_home(sim, tgt, view)
				"lab":
					# 0.9.4: the nurse walks round the counter to the patient's right side, draws blood there, walks back
					anim = "Idle_Talking"
					spd = 0.6
					if pv and qq < .84:
						if vw_goal != "pat" or (not vw_planned_pv and pv._seat_w > .5): _vw_go_patient(sim, tgt, p, r, view)
						if vw_goal == "pat" and vw_arrived and vw_planned_pv:
							if vw_arr_t == 0.0: _draw_from = clampf(qq, .16, .60)
							vw_arr_t += gdt
							var hurry := .68 / (.84 - _draw_from)       # she came late: the same in the time that is left
							if _draw_from > .16: qq = .84 - (.84 - qq) * hurry
							if qq > .1: draw_t += gdt * hurry
							drawing = true
							anim = "Idle"
							var vein: Vector3 = pv.vein()
							var rack: Vector3 = view.rack_slot(r.id)
							# to the arm; for the last part to the rack
							var by_rack := ease01((qq - .60) / .09) if rack != Vector3.INF else 0.0
							var dh: Vector3 = vein.lerp(rack, by_rack * .5) - (vw_pos if vw_pos != null else tgt) if by_rack > 0.0 else vein - (vw_pos if vw_pos != null else tgt)
							yaw = lerp_angle(rotation.y, atan2(dh.x, dh.z), ease_k(gdt, 12.0))
							var tray_at: Vector3 = carried_tray.global_position + Vector3(0, .05, 0) if carried_tray else to_global(Vector3(-.15, .95, .2))
							var there := ease01((draw_t - .26) / .5)
							var along: Vector3 = pv.forearm()
							tube_axis = Vector3.UP.lerp((along * .92 + Vector3.UP * .42).normalized(), there * (1.0 - by_rack)).normalized()
							tube_tip = tray_at.lerp(vein, there) + Vector3(0, .07 * sin(there * PI), 0)
							if by_rack > 0.0: tube_tip = vein.lerp(rack + Vector3(0, .09 * (1.0 - ease01((qq - .69) / .03)), 0), by_rack) + Vector3(0, .08 * sin(by_rack * PI), 0)
							tube_fill = clampf((qq - .30) / .27, 0.0, 1.0)
							show_tube = draw_t > .24 and qq < (.73 if rack != Vector3.INF else .81)
							if rack != Vector3.INF and qq >= .73 and qq < .81 and draw_t > .8: view.rack_put(r.id, p.id)
							var back := ease01((qq - .735) / .06)
							var grip: Vector3 = tube_tip + tube_axis * TUBE_GRIP
							var shoulder: Vector3 = hand_world("upperarm_r")
							reach_world = grip + (shoulder - grip).normalized() * FINGERS
							reach_w = ease01((draw_t - .2) / .2) * (1.0 - back)
							draw_w = ease01(draw_t / .22) * (1.0 - reach_w) * (1.0 - ease01((qq - .81) / .03))
					elif vw_goal == "pat": _vw_go_home(sim, tgt, view)
				"ward", "icu", "derma":
					anim = "Interact" if fmod(qq * 3.0, 1.0) < .35 else "Idle"
				_:
					anim = "Idle_Talking" if e.type == "doctor" else "Interact"
	elif st == "treat" and not is_staff:
		var r2 = sim.room_by_id(e.get("room"))
		var q2 = procQ(e)
		anim = "Idle_Talking"
		if r2:
			var k_room: float = ease01(q2 / .12) * (1.0 - ease01((q2 - .88) / .12))
			view.set_room_k(r2.par if r2.get("par") else r2.id, k_room, false)
			match r2.type:
				"pharmacy":
					if q2 > .6 and q2 < .92: anim = "Interact"
					show_pill = q2 >= .8
				"pump", "inflate":
					# 0.9.7: step up beside the machine, side-on to it; hose on the head; head visibly swells / shrinks
					anim = "Idle"
					var mach = view.machine_of(r2.id, ["pumpmachine", "inflator"])
					var stg = view.machine_stage(r2.id, ["pumpmachine", "inflator"])
					if stg:
						var spot = tgt
						var kin = clampf(q2 / .12, 0, 1) if q2 < .5 else clampf((1.0 - q2) / .1, 0, 1)
						var dv = stg.pat - spot
						tgt = spot.lerp(stg.pat, ease01(kin))
						if kin > 0.0 and kin < 1.0 and dv.length() > 0.05:
							anim = "Walk"; spd = 0.75
							yaw = atan2(dv.x, dv.z) if q2 < .5 else atan2(-dv.x, -dv.z)
						else:
							# half-turned to the camera so face, hose and swelling head read from the default view
							var dc = stg.c - stg.pat
							var ty = lerp_angle(atan2(dc.x, dc.z), PI / 4.0, 0.72)
							yaw = lerp_angle(rotation.y, ty, ease_k(gdt, 12.0))
					var on = q2 > .16 and q2 < .86
					if mach and on: hose_to = mach
					var u = clampf((q2 - .18) / .62, 0, 1)
					if dis_k == "moonboots":
						pass # The hose goes to a boot, not the head.
					elif r2.type == "inflate" or not str(e.get("dis")) in ["balloonhead", "cloudhead"]:
						hs_target = 1.0 + .9 * sin(u * PI) + .06 * sin(u * 40.0) * float(on)
					else: hs_target = lerpf(1.0, 1.0 / maxf(1.0, head_k), ease01(u)) + .05 * sin(u * 40.0) * float(on)
				"xray", "reboot":
					var mk = "xray" if r2.type == "xray" else "rebootpod"
					var m2 = view.machine_of(r2.id, [mk])
					if m2:
						var c = m2.piv.position
						var spot = tgt
						var kin = clampf(q2 / .15, 0, 1) if q2 < .5 else clampf((1.0 - q2) / .15, 0, 1)
						tgt = spot.lerp(c, kin)
						var dv = (c - spot)
						if kin > 0.0 and kin < 1.0 and dv.length() > 0.05:
							# real steps in/out: walk clip at matching speed, facing the travel direction
							anim = "Walk"; spd = 0.75
							yaw = atan2(dv.x, dv.z) if q2 < .5 else atan2(-dv.x, -dv.z)
						else:
							anim = "Idle"
							if kin >= 1.0: yaw = atan2(-dv.x, -dv.z) if dv.length() > 0.05 else m2.piv.rotation.y
				"electro":
					anim = "Hit_Chest" if fmod(float(e.t), 1.2) < 0.33 else "Idle"
				"psych":
					anim = "Idle_Talking"
				"colors":
					anim = "Idle"
					if q2 > 0.18 and q2 < 0.86:
						yaw = fmod(float(e.t) * 2.4, TAU)
				"lab":
					# blood draw: sit on the stool, lay the right arm on the counter, nurse takes blood from the vein
					lab_sit = true; _seat_h = .5
					var fl = Vector3(sin(yaw), 0, cos(yaw))
					if q2 < .12:
						_seat_w = ease01(q2 / .12); anim = "Sitting_Enter"; spd = 1.3
					elif q2 > .9:
						_seat_w = 1.0 - ease01((q2 - .9) / .1); anim = "Sitting_Exit"; spd = 1.3
					else:
						_seat_w = 1.0; anim = "Sitting_Idle"
						if view and not _lab_known: _lab_arm = lab_side(view, e); _lab_known = true
						reach_left = _lab_arm < 0.0
						reach_r = Vector3(-.1 * _lab_arm, 0.92, 0.62); reach_w = ease01((q2 - .14) / .08) * (1.0 - ease01((q2 - .82) / .06))
					tgt += fl * (float(SIT_F.stool) * _seat_w)
				"reception":
					# ticket hand-off: reach over the counter at q .45-.7, ticket in hand afterwards
					if q2 > .45 and q2 < .7: anim = "Interact"
					show_ticket = q2 >= .6
	elif st == "leave" and e.get("react") and float(e.react.get("t", 9)) < 2.75:
		var rt = float(e.react.t)
		if healed_look and DisCue.QUIET_RECOVERY.has(e.dis):
			recovery_time = rt
		else:
			anim = "Idle_Talking" if rt < 1.0 else ("Dance" if rt < 2.3 else "Idle")
		if e.dis == "moonboots" and rt < .73:
			anim = "Idle"
			var step_phase := fmod(rt, .32) / .32
			moon_stomp = .065 * sin(step_phase * PI)
	elif st == "crisis" and not moving:
		anim = "Idle_Talking"
		if not is_staff:
			var time := fmod(maxf(0.0, float(e.crisis_time) - 3.0), 3.5)
			if float(e.crisis_time) >= 3.0 and time < .55:
				anim = "Interact"
				moon_stomp = .075 * sin(PI * time / .55)
	elif shock_t > 0.0 and not moving:
		anim = "Hit_Head" if shock_t > 1.15 else "Idle"
		var d = shock_at - tgt
		if d.length() > 0.2: yaw = atan2(d.x, d.z)
	elif is_staff and st == "work" and _patient_in_room(sim, e):
		anim = "Idle_Talking"
	elif is_staff and not moving and kind in ["nurse", "doctor", "receptionist"]:
		# friendly staff: turn to a patient passing close by and say hello
		if posmod(frame_i + phase, 12) == 0:
			greet_at = null
			for q in sim.S.pats:
				if q.state == "dead" or q.get("vs"): continue
				var dq = Vector2(float(q.x) - float(e.x), float(q.y) - float(e.y))
				if dq.length() < 1.4: greet_at = Vector3(float(q.x) + .5, 0, float(q.y) + .5); break
		if greet_at != null:
			anim = "Idle_Talking"
			var dg = greet_at - tgt
			if dg.length() > 0.2: yaw = lerp_angle(rotation.y, atan2(dg.x, dg.z), ease_k(gdt, 6.2))
	# lie blend: rotate the whole model around X onto the mattress (no lie clip in UAL1); pelvis over bed centre
	if lie_direct: lie_k = want_lie
	else: lie_k = want_lie if absf(want_lie - lie_k) < 0.02 else lerpf(lie_k, want_lie, ease_k(gdt, 6.2))
	lie_direct = false
	if not seated and not lab_sit: _seat_w = 0.0
	# seat height (45.x legs()): lift/lower the body so the hips land on the real cushion height
	var gy_want = 0.0
	if _seat_w > 0.001 and thigh_l >= 0:
		var ty = (skel.get_bone_global_pose(thigh_l).origin.y + skel.get_bone_global_pose(thigh_r).origin.y) * 0.5 * model.scale.y
		gy_want = clampf((_seat_h + .08 - ty) * _seat_w, -.3, .3)
	_gy = lerpf(_gy, gy_want, ease_k(gdt, 12.7))
	_lie_h = lie_h
	if lie_k > 0.001 or _bed_on > 0.0:
		model.rotation.x = -lie_k * PI / 2.0
		_place_lying()
	else:
		model.rotation.x = 0.0
		model.position = Vector3(0, _gy, 0)
	if dis_k == "rubberknee" and moving and lie_k < .05: model.position.y += absf(sin(cue_t * 9.0)) * .1
	if dis_k == "jellyspine" and lie_k < .05: model.rotation.z = sin(cue_t * 6.0) * .07
	model.position.y += moon_stomp
	# 0.9.7: people standing in the reception line face the desk
	if not is_staff and vs == null and st == "queue" and not moving and e.get("wsp") != null and e.get("dir") != null:
		yaw = lerp_angle(rotation.y, dir_yaw(e.dir), ease_k(gdt, 12.0))
	var idle_in_line: bool = not is_staff and vs == null and st == "queue" and not moving and e.path.is_empty()
	var wait_style := posmod(hash(eid + 379), 5) if idle_in_line else -1
	var wait_cycle := fmod(float(sim.S.t) + float(eid % 23), 12.0 + maxf(0.0, wait_style))
	var wait_weight := sin(PI * clampf((wait_cycle - 8.0) / 2.05, 0.0, 1.0))
	if wait_style == 4 and wait_weight > .01 and not cue.get("active", false):
		var room = sim.room_by_id(e.room)
		if room:
			var door = sim.doorOut(room)
			var line := Vector2(float(door.x) - float(e.x), float(door.y) - float(e.y))
			if line.length_squared() > .1:
				yaw = lerp_angle(yaw, atan2(line.x, line.y), wait_weight * .4)
	var bubble_only = e.get("bubble_line")
	var speech = e.get("story_line") if e.get("story_line") else (bubble_only if bubble_only else e.get("break_line"))
	if not is_staff and bool(e.get("vip", false)) and st == "vip":
		clip_w = maxf(clip_w, 0.92 if float(e.get("vip_pause", 0.0)) > 0.0 else 0.42)
	if speech and not moving and st not in ["enter", "treat", "dead", "escort", "crisis"]:
		if vs == null: anim = "Idle_Talking"
		elif vs.ph == "sat" and vs.pose == "sit": anim = "Sitting_Talking"
	var ride = view.ambulance_view.ride_of(e) if view and is_staff and st.begins_with("stretcher_") else null
	if post != null: ride = null
	pushing = ride != null and ride.held and st != "stretcher_pickup"
	at_handles = false
	if pushing:
		tgt = view.ambulance_view.behind(ride)
		yaw = ride.yaw
		anim = "Walk" if absf(ride.go.speed) > .02 or absf(angle_difference(rotation.y, yaw)) > .01 else "Idle"
	var to_handles: bool = ride != null and not pushing and (st != "stretcher_pickup" or e.path.size() <= 3)
	if to_handles:
		tgt = view.ambulance_view.behind(ride)
		if not _rounds_bed:
			# round the stretcher; past it in a passage one tile wide, where the only way round is through the whole hospital
			var bed_tile := _tile_at(ride.pos)
			var past: int = view.nav_tiles(_tile_at(position), _tile_at(tgt)).size()
			var way_round: int = view.nav_tiles(_tile_at(position), _tile_at(tgt), bed_tile).size()
			_keep_off = bed_tile if way_round > 0 and way_round <= past + BED_DETOUR else Vector2i.MIN
			_rounds_bed = true
	elif _rounds_bed:   # taken, or the transfer was called off on the way
		_keep_off = Vector2i.MIN
		_rounds_bed = false
	if not to_handles: _to_gate = false
	# view-side: a walking body stops at the edge of solid furniture instead of walking through it
	if vs == null and lie_k < 0.05 and vw_pos == null and view and not pushing and not _to_gate and st not in ["dead", "ambulance_walkout", "stretcher"]:
		var tx = int(floor(tgt.x)); var tz = int(floor(tgt.z))
		var it = view.item_at_tile(tx, tz)
		var bad = it != null and not it.get("soft") and str(it.k) != "plant"
		# 0.9.8.1: soft chairs are walkable in the sim (a seat spot sits on them) but nobody may stand or walk inside one
		if it != null and str(it.k) in CHAIRS and not seated: bad = true
		if bad:
			tgt = _nearest_free(sim, view, tgt, _last_free)
			if anim == "Walk" or anim == "Walk_Formal": anim = "Idle"
		else:
			_last_free = tgt
	if post != null: _go_to_post(post.pos, tgt, view)
	elif vw_goal == "post": _vw_go_home(sim, tgt, view)
	if vw_pos != null:
		if vw_goal == "pat" and not (is_staff and (st == "work" or st == "idle")): _vw_go_home(sim, tgt, view)
		var mv = _vw_step(gdt, view)
		if mv.length() > 0.0005:
			anim = "Walk"; spd = 0.95
			yaw = lerp_angle(rotation.y, atan2(mv.x, mv.z), ease_k(gdt, 23.0))
			reach_w = 0.0; show_tube = false
		elif vw_goal == "home":
			# Resume regular navigation from the last safe point, not from the
			# duty spot. A blocked route home must never turn into a teleport.
			nav_pos = vw_pos
			nav_pts.clear()
			nav_replan = 0.0
			vw_pos = null; vw_goal = ""
			_keep_off = Vector2i.MIN
		if vw_pos != null: tgt = vw_pos
	_post_back = false
	_post_on = post != null and vw_goal == "post" and vw_arrived and vw_pos.distance_to(post.pos) < POST_NEAR
	if _post_on:
		# there: small steps with him, eyes on what he does
		var last: Vector3 = vw_pos
		vw_pos = vw_pos.move_toward(post.pos, 1.6 * gdt)
		tgt = vw_pos
		var see: Vector3 = post.look - tgt
		yaw = lerp_angle(rotation.y, atan2(see.x, see.z), ease_k(gdt, 12.0))
		anim = "Walk" if last.distance_to(vw_pos) > .25 * gdt else "Idle"
		_post_back = (vw_pos - last).dot(Vector3(sin(yaw), 0, cos(yaw))) < -.3 * gdt
		reach_w = 0.0
		clip_w = 1.0 if post.tool == "clip" else 0.0
		if post.r != Vector3.INF: _post_l = post.l; _post_r = post.r
		_post_lean = post.lean
		_post_exit = post.get("exit", Vector3.INF)
		want_scalpel = post.tool in ["scalpel", "tray"]
	elif post != null: want_scalpel = false
	_post_w = move_toward(_post_w, float(post.w) if _post_on else 0.0, gdt * 3.5)
	# 0.9.7: reception overflow waits outside the entrance as a loose group, not a row on the facade line
	var lw = Vector3.ZERO
	if not is_staff and vs == null and st == "queue" and e.get("wsp") != null and float(e.y) >= float(sim.S.h - 1) - 0.01 \
			and (not free_figures or _waits_outside(sim, e)):
		var hsh = (eid * 2654435761) % 1000
		lw = Vector3((float(hsh % 10) / 9.0 - 0.5) * 0.7, 0, 0.5 + float(hsh / 10 % 10) / 9.0 * 1.6)
		if absi(floori(tgt.x) - int(sim.S.ent.x)) == 2: lw.z = .25 # stop before the entrance planters
	loose_off = loose_off.lerp(lw, ease_k(gdt, 1.5))
	if free_figures and view:
		var loose_t := _tile_at(tgt + loose_off)
		if not view.nav_blocked(loose_t.x, loose_t.y): tgt += loose_off
	else:
		tgt += loose_off
	if not want_mop and mop_face != Vector3.INF:
		mop_face = Vector3.INF
		mop_stand = Vector3.INF
		mop_target = null
		mop_tip_world = Vector3.INF
		mop_vel_world = Vector3.ZERO
		mop_phase = 0.0
	# 0.9.9: shared visual collision layer: the body follows the sim position but never cuts through furniture
	if want_mop:
		_nav_escape = false
		nav_pos = tgt
		nav_pts.clear()
		nav_replan = 0.0
	elif pushing:
		nav_pos = tgt
		nav_pts.clear()
		nav_replan = 0.0
	elif to_handles and view.nav_blocked(floori(tgt.x), floori(tgt.z)) and (_to_gate or _tile_at(position).distance_to(_tile_at(ride.pos)) < 3.2):
		# he takes it in the street, where there is no floor to walk on: out through the gate and round it
		tgt = _gate_step(view, ride, tgt, gdt)
		if tgt.distance_to(view.ambulance_view.behind(ride)) < .06:
			yaw = ride.yaw
			anim = "Walk" if absf(angle_difference(rotation.y, yaw)) > .08 else "Idle"
			at_handles = anim == "Idle"
		else:
			yaw = _way_yaw(tgt)
			anim = "Walk"; spd = 1.0
		if st != "stretcher_pickup":
			ride.wait += gdt
			if at_handles or ride.wait > AMBULANCE.GRIP_WAIT: AMBULANCE.grab(ride)
		nav_pos = tgt
		nav_pts.clear()
		nav_replan = 0.0
	elif vs == null and not wc_gesture and lie_k < 0.05 and vw_pos == null and st not in ["dead", "ambulance_walkout", "stretcher", "partner_board"] and view and e.get("body") == null:
		var from: Vector3 = nav_pos if nav_pos != null else position - sep_off
		# off the couch, back to where the doctor talks to him: he looks where he goes, and at the doctor when he is there
		_comes_back = st == "treat" and Vector2(tgt.x - from.x, tgt.z - from.z).length() > (.05 if _comes_back else .5)
		var normal_walk: bool = (st != "treat" or _comes_back) and not e.get("oa") and not e.get("wash")
		var ahead := _ahead_of_sim(sim, e, from) if ride == null else Vector3.INF
		var leads := ahead.is_finite()
		var pace := LEAD_PACE if leads else 0.0
		var np = _nav(sim, view, ahead if leads else tgt, gdt, normal_walk, v if follow_body and moving else 0.0, pace)
		var step: float = Vector2(np.x - from.x, np.z - from.z).length()
		if normal_walk and not is_inf(_nav_yaw):
			yaw = _nav_yaw
			if _nav_turning and step < .001:
				anim = "Walk"; spd = .5
			elif (step > .003 or (leads and step > 0.0)) and (np.distance_to(tgt) > .12 or not moving):
				if follow_body and moving and _running and not pushing:
					anim = "Jog_Fwd"
					spd = clampf(step / maxf(.001, gdt * jog_speed), .5, 1.6)
				else:
					anim = "Walk"
					spd = clampf(step / maxf(.001, gdt * WALK_SPEED), .35, 1.8)
		elif normal_walk and leads and step < .001 and absf(Sim.angd(yaw, rotation.y)) > .05:
			anim = "Walk"; spd = .5
		elif normal_walk and moving and step < .001:
			anim = "Idle"
		if to_handles:
			var there: bool = Vector2(np.x - tgt.x, np.z - tgt.z).length() < .06
			if there:
				yaw = rotate_toward(rotation.y, ride.yaw, Sim.TURN_W * gdt)
				anim = "Walk" if absf(Sim.angd(ride.yaw, yaw)) > .08 else "Idle"
				spd = .5 if anim == "Walk" else 1.0
			if st != "stretcher_pickup": ride.wait += gdt
			if st != "stretcher_pickup" and there and anim == "Idle" or ride.wait > AMBULANCE.GRIP_WAIT: AMBULANCE.grab(ride)
			at_handles = there and anim == "Idle"
		tgt = np
	else:
		nav_pos = null; nav_pts = []
		_nav_escape = false
		_comes_back = false
	if gdt > 0.0001: vel = vel.lerp((tgt - _prev_tgt) / gdt, ease_k(gdt, 8.3)) if _prev_tgt != Vector3.INF else Vector3.ZERO
	pace = maxf(Vector2(vel.x, vel.z).length(), pace - .2 * gdt)
	# Body travel speed for the walk clip, m/s of game time; -1 = unknown (first pose, re-shown, a jump).
	# This frame's target travel (no lag at a start or a stop) plus what world_view._separate added on
	# top of the target last frame (sidesteps and their catch-up): `position` still holds where the
	# body was drawn, and the target alone under-reads a body that is being pushed along.
	var body_v := -1.0
	var stride := sep_v
	if _prev_tgt != Vector3.INF and gdt > 0.0001:
		stride += (tgt - _prev_tgt) / gdt
		var travel := Vector2(tgt.x - _prev_tgt.x, tgt.z - _prev_tgt.z).length()
		var pushed := 0.0
		if _vis_prev != Vector3.INF:
			pushed = maxf(0.0, Vector2(position.x - _vis_prev.x, position.z - _vis_prev.z).length() - _tgt_travel_prev)
		if travel + pushed < .35: body_v = (travel + pushed) / gdt
		_tgt_travel_prev = travel
		_vis_prev = position
	else:
		_vis_prev = Vector3.INF   # first pose or back from the pool: `position` is stale
	var has_previous_pose: bool = _prev_tgt != Vector3.INF
	_prev_tgt = tgt
	position = tgt
	if _dbg_thru and view and ((vs == null and lie_k < 0.05 and _seat_w < 0.05) or (vs != null and anim.begins_with("Walk"))) and st != "dead" and e.get("body") == null:
		var bx = int(floor(tgt.x)); var bz = int(floor(tgt.z))
		if view.nav_blocked(bx, bz):
			var bi = view.item_at_tile(bx, bz)
			print("THRU ", kind, " ", st, " ", bi.k if bi else "wall", " vw ", vw_pos != null, " vs ", vs.pose + ":" + vs.ph if vs else "-")
			if OS.get_environment("DBG_THRU") == "2": print("  THRUD id ", eid, " tgt ", tgt, " e ", e.x, ",", e.y, " navpts ", nav_pts, " anim ", anim, " lie ", lie_k, " sw ", _seat_w, " path ", e.get("path"))
	if vs == null and st != "dead" and has_previous_pose:
		yaw = rotate_toward(rotation.y, yaw, (PUSH_TURN if pushing else Sim.TURN_W) * gdt)
	rotation.y = yaw
	if show_pill or pill: _pill().visible = show_pill
	if want_mop or mop_node: _mop().visible = want_mop
	if show_tube or tube: _tube().visible = show_tube
	if want_wrench or wrench_prop != null: _wrench().visible = want_wrench
	if want_scalpel or scalpel_prop != null: _scalpel().visible = want_scalpel
	if drape_k > .01 or surg_drape_node != null:
		var dr_n: Node3D = _surg_drape()
		dr_n.visible = drape_k > .01 and lie_k > 0.5
		if dr_n.visible: Bedside.spread(dr_n, drape_k, _lie_h, model.scale.y)
	if drape_k > .5 or sleep_mask != null: _sleep_mask().visible = drape_k > .5
	if is_staff:
		set_isolation_gear(Sim.Enteric.protected_worker(sim, e))
		var duty = sim.room_by_id(e.get("room"))
		if duty and st == "work":
			want_mask = want_mask or Sim.Theatre.is_operating(duty.type) or Sim.Theatre.POSTS.has(duty.type) or duty.type == "epidemiology"
	if want_mask or mask: _mask().visible = want_mask and not _isolation_gear
	if clip_w > 0.01 or clip_l or clip_r:
		var cl = clip_w > 0.01 and not reach_left
		var cr = clip_w > 0.01 and reach_left
		if cl or clip_l: _clipboard(true).visible = cl
		if cr or clip_r: _clipboard(false).visible = cr
	if show_ticket or ticket: _ticket().visible = show_ticket or (ticket != null and ticket.visible and st != "treat" and st != "dead" and st != "leave" and vs == null)
	if not cue.is_empty():
		if cue.has("story_time"): DisCue.StorySymptoms.advance(self, e, gdt, procQ(e))
		spd = DisCue.speed(self, spd, anim.begins_with("Walk"))
		var free_to_gesture: bool = not st.begins_with("wc") and st not in ["dead", "crisis", "treat", "sync_partner"] and e.get("body") == null
		DisCue.tick(self, gdt, anim.begins_with("Walk") or anim.begins_with("Jog"), free_to_gesture)
	if is_staff and not moving and not seated and st in ["work", "idle"] and float(e.get("_polish_until", 0.0)) > float(sim.S.t):
		anim = "Interact"
		spd = 0.92
	# Tired staff and stooped patients step slower. With gait_match this holds only while stepping in
	# place: a travelling body gets the clip speed of its real travel below (slower steps there = skating).
	if anim.begins_with("Walk"):
		if is_staff and float(e.get("fat", 0.0)) >= 68.0:
			var fat_k: float = clampf((float(e.get("fat", 0.0)) - 68.0) / 30.0, 0.0, 1.0)
			spd *= lerpf(1.0, 0.84, fat_k)
		elif not is_staff and stoop >= 0.12:
			spd *= 0.85
	if _dbg_anim and is_staff and st == "work" and frame_i % 20 == 0: print("DBGANIM ", e.type, " ", anim, " cur ", cur, " spd ", snappedf(spd, .01), " vw ", vw_goal, " ", vw_pts.size(), " sep ", sep_off)
	anim = _step_with(anim, stride if body_v >= 0.0 else Vector3.ZERO, gdt)
	if gait_match:
		if anim == "Walk" or anim == "Jog_Fwd":
			if body_v >= 0.0: _gait_v = body_v if _gait_v < 0.0 else lerpf(_gait_v, body_v, ease_k(gdt, 50.0))
			# Below ~0.1 m/s it is a turn on the spot or a blocked step: keep the branch's own pace.
			if _gait_v > .1:
				var size_k: float = model.scale.x if model else 1.0
				if anim == "Walk": spd = clampf(_gait_v / (WALK_SPEED * size_k), .35, 2.3)
				else: spd = clampf(_gait_v / (jog_speed * size_k), .5, 1.6)
		else:
			_gait_v = -1.0
	if carried_tray: anim = _desk_step(anim, gdt, moving or st != "work" or vs != null)
	if desk_t >= 0.0: spd = 1.0
	if not drawing: draw_t = 0.0
	if _post_back or _steps_back and anim == "Walk" or pushing and ride.go.gear < 0.0 and anim == "Walk": spd = -spd    # backwards, pulling it after him
	play(anim, spd, .25 if has_previous_pose else 0.)
	push_w = move_toward(push_w, 1.0 if pushing or at_handles else 0.0, gdt * 5.0)
	_run_w = move_toward(_run_w, 1.0 if cur == "Jog_Fwd" else 0.0, gdt * 5.0)
	_walk_w = move_toward(_walk_w, 1.0 if cur == "Walk" and body_v > .1 and not cue.get("active", false) else 0.0, gdt * 3.0)
	if carried_chart:
		chart_rest = move_toward(chart_rest, 1. if cur in ["Idle", "Idle_Loop"] and not seated and not want_mop else 0., gdt * 3.)
	if carried_tray:
		var on_break: bool = st in ["torest", "rest", "tocoffee", "coffee"]
		var tray_ok: bool = not on_break and not seated and not lab_sit and not want_mop and lie_k < .05 and not want_mask and not show_pill and not show_tube and clip_w <= .01 and reach_w <= .01 and _post_w <= .01 and (cur in [anim_name("Walk"), anim_name("Idle"), anim_name("Idle_Loop"), anim_name("Idle_Talking")])
		if tray_desk != null: tray_ok = false
		elif drawing or desk_t >= 0.0 or _post_on and post.tool == "tray": tray_ok = true
		tray_rest = move_toward(tray_rest, 1. if tray_ok else 0., gdt * 4.5)
	var is_sit_talk: bool = seated and _seat_w > 0.6 and cur == anim_name("Sitting_Talking")
	talk_sit_w = move_toward(talk_sit_w, 1.0 if is_sit_talk else 0.0, gdt * 4.5)
	frame_i += 1
	acc += gdt * cur_speed
	var refresh_pose := not has_previous_pose or lod_every <= 1 or posmod(frame_i + phase, lod_every) == 0
	if refresh_pose:
		pose_refreshes += 1
		ap.advance(acc)
		acc = 0.0
		if not rot_saved.is_empty() or not cue.is_empty() or stoop != 0.0 or shape != Vector3.ONE or head_k != 1.0 or retch_t > 0.0:
			DisCue.pose(self)
		if _bed_on >= 0.0:
			_straighten_legs(maxf(0.0, lie_k - _bed_lift), _bed_knee)
			_place_lying()
			if _bed_prop > .01: _prop_up(_bed_prop)
		elif lie_k > 0.001:
			_straighten_legs(lie_k, lie_k)
			if laid != null and not laid.has("up") or st in ["stretcher", "dead"]: _arms_down()
		elif _seat_w > 0.6 and cur in [anim_name("Sitting_Idle"), anim_name("Sitting_Talking")] and reach_w < 0.01:
			_sit_tweak(ease01((_seat_w - 0.6) / 0.4), sim, e, view)
		if footing and cur in [anim_name("Sitting_Idle"), anim_name("Sitting_Talking")] and _seat_w >= .98:
			# Consultation posture: subtle breathing, head nods, and attentive shifts.
			var t := float(sim.S.t) + float(eid % 17)
			var k_talk := 1.45 if cur == anim_name("Sitting_Talking") else 1.0
			DisCue._rot(self, "spine_03", Vector3.RIGHT, .025 * sin(t * 1.67) * k_talk)
			DisCue._rot(self, "Head", Vector3.RIGHT, .055 * sin(t * 2.05) * k_talk)
			DisCue._rot(self, "Head", Vector3.UP, .09 * sin(t * .85) * k_talk)
		if wait_style >= 0 and anim == "Idle" and not cue.get("active", false):
			_wait_pose(wait_style, wait_weight)
		if recovery_time >= 0.0: DisCue.recover(self, str(e.dis), recovery_time)
		if (is_staff or ref_surface_mesh != null) and not moving and not seated and lie_k < 0.01 and cur in [anim_name("Idle"), anim_name("Idle_Talking")]: _narrow_legs()
		_apply_gait_and_posture(sim, e, st, anim.begins_with("Walk") or anim.begins_with("Jog"))
		if mop_node and mop_node.visible: _mop_place(gdt)
		if chart_rest > .01 and reach_w <= .01:
			# The left palm holds the chart against the side. Let the other
			# arm hang from the shoulder, with slack at the elbow.
			var local_to_rig := skel.global_transform.affine_inverse() * global_transform
			_ik2("upperarm_l", "hand_l", local_to_rig * Vector3(.275,.927,.105), chart_rest * .75,
				local_to_rig.basis * Vector3(.55,-.4,-.68))
			_ik2("upperarm_r", "hand_r", local_to_rig * Vector3(-.256,.867,.02), chart_rest * .70,
				local_to_rig.basis * Vector3(-.52,-.45,-.64))
			_grip_chart(chart_rest)
		if tray_rest > .01 and (reach_w <= .01 or drawing):
			var local_to_rig2 := skel.global_transform.affine_inverse() * global_transform
			_ik2("upperarm_l", "hand_l", local_to_rig2 * Vector3(.175, .975, .185), tray_rest * .88,
				local_to_rig2.basis * Vector3(.18, -.55, -.65))
			if not moving and _post_w < .5 and cur in [anim_name("Idle"), anim_name("Idle_Loop")]:
				_ik2("upperarm_r", "hand_r", local_to_rig2 * Vector3(-.215, .855, .03), tray_rest * .68,
					local_to_rig2.basis * Vector3(-.48, -.45, -.64))
		if desk_t >= 0.0 or draw_w > .01:
			var to_rig := skel.global_transform.affine_inverse() * global_transform
			if desk_t >= 0.0:
				var down := ease01((desk_t - .08) / (DESK_TOUCH - .1)) * (1.0 - ease01((desk_t - DESK_TOUCH - .04) / .3))
				_ik2("upperarm_l", "hand_l", to_rig * DESK_SPOT, down, to_rig.basis * Vector3(.4, -.5, -.5))
				# the other hand takes the medicine off the tray, or hangs: the clip throws it behind her back
				var other := Vector3(-.215, .87, .06)
				if desk_done == 1: other = (DESK_SPOT + Vector3(-.19, .07, .02)).lerp(Vector3(-.17, 1.02, .27), ease01((desk_t - DESK_TOUCH - .04) / .24))
				_ik2("upperarm_r", "hand_r", to_rig * other, ease01(desk_t / .2) * (1.0 - ease01((desk_t - .6) / (DESK_TIME - .6))), to_rig.basis * Vector3(-.5, -.5, -.4))
			if draw_w > .01: _ik2("upperarm_r", "hand_r", to_rig * (carried_tray.position + Vector3(-.10, .06, .02)), draw_w, to_rig.basis * Vector3(-.5, -.5, -.4))
		if _post_w > .01: _hold_post()
		if push_w > .01:
			if ride and (pushing or at_handles): _grips = AMBULANCE.handles(ride)
			if _grips.size() == 2:
				_reach("upperarm_l", "hand_l", _grips[0], push_w)
				_reach("upperarm_r", "hand_r", _grips[1], push_w)
		if reach_w > 0.01:
			var tw = reach_world if reach_world != Vector3.INF else (global_transform * reach_r if reach_r != Vector3.INF else Vector3.INF)
			if tw != Vector3.INF:
				if drawing: _lean_to({"r": tw}, reach_w, .6)
				if reach_left: _reach("upperarm_l", "hand_l", tw, reach_w)
				else: _reach("upperarm_r", "hand_r", tw, reach_w)
			if wash_second_hand != Vector3.INF:
				_reach("upperarm_l", "hand_l", wash_second_hand, reach_w)
		if clip_w > 0.01:
			# the free hand holds a clipboard in front of the chest
			var o = "r" if reach_left else "l"
			var sgn = -1.0 if o == "r" else 1.0
			var cw = global_transform * Vector3(sgn * 0.1, 1.08, 0.3)
			var fwd2 = global_basis * Vector3(0, 0, 1)
			var side2 = global_basis * Vector3(sgn, 0, 0)
			var pole = skel.global_basis.inverse() * (Vector3(0, -1, 0) - fwd2 * 0.4 + side2 * 0.5)
			_ik2("upperarm_" + o, "hand_" + o, skel.global_transform.affine_inverse() * cw, clip_w, pole)
	if tube and tube.visible: _hold_tube()
	if lie_k > 0.001 or _bed_on > 0.0: _place_lying()
	if chair_cushion != Vector3.INF and _seat_w > .45:     # from half-way down: later his back would go into the chair's
		_align_plain_chair(chair_cushion, ease01((_seat_w - .45) / .35))
	if footing: footing.place(self, refresh_pose, gdt)
	if carried_chart:
		carried_chart.visible = not seated and not want_mop and not want_mask and clip_w <= .01 and reach_w <= .01 and _post_w <= .01 and cur in ["Walk", "Idle", "Idle_Loop"]
	if carried_tray:
		carried_tray.visible = tray_rest > .45 or tray_desk != null
		if tray_desk != null: carried_tray.global_transform = tray_desk
		elif carried_tray.visible:
			carried_tray.position = to_local(hand_world("hand_l")) + Vector3(-.015, .010, .018)
			carried_tray.rotation = Vector3(0, .14, 0)
	if nurse_shadow:
		nurse_shadow.visible = lie_k <= .02 and not cur.begins_with("Death")
	if elder_cane and (seated or lab_sit or lie_k >= 0.05 or st in ["dead", "treat", "stretcher"]):
		elder_cane.visible = false
	# head scale (pump/inflate): applied after the animation pose
	head_scale = lerpf(head_scale, hs_target, ease_k(gdt, 4.1))
	if skel and head_idx >= 0 and absf(head_scale - 1.0) > 0.005:
		var hk2 = head_k * head_scale
		skel.set_bone_pose_scale(head_idx, Vector3(hk2 / shape.x, hk2, hk2 / shape.z))
	if cue.has("story_time") and refresh_pose: DisCue.StorySymptoms.after_pose(self)
	badge_tick(st != "dead", cam_zoom, gdt)
	var show_cap = post.say if post != null else bubble_only if (bubble_only and st != "dead") else (speech if st not in ["enter", "treat", "dead", "escort", "crisis"] else null)
	_sync_break_caption(null if st == "tryst" else show_cap, cam_zoom)
	_hose(hose_to, dis_k == "moonboots")

func _wait_pose(style: int, weight: float) -> void:
	var height := model.scale.y
	if weight > .01:
		match style:
			0:
				DisCue._reach_s(self, "upperarm_l", "hand_l", to_global(Vector3(.04, 1.13 * height, .24)), weight * .75)
				DisCue._rot(self, "Head", Vector3.RIGHT, .16 * weight)
			1:
				DisCue._reach_s(self, "upperarm_r", "hand_r", to_global(Vector3(.077, 1.02 * height, .20)), weight * .72)
				DisCue._reach_s(self, "upperarm_l", "hand_l", to_global(Vector3(.095, .99 * height, .24)), weight * .50)
				DisCue._rot(self, "Head", Vector3.RIGHT, .13 * weight)
			2:
				DisCue._rot(self, "spine_03", Vector3.FORWARD, .09 * weight)
				DisCue._rot(self, "Head", Vector3.FORWARD, -.07 * weight)
			3:
				DisCue._rot(self, "Head", Vector3.UP, .28 * weight)
				DisCue._rot(self, "spine_03", Vector3.UP, .13 * weight)
		if style < 2: return
	for side in ["l", "r"]:
		var x := .18 if side == "l" else -.18
		DisCue._reach_s(self, "upperarm_" + side, "hand_" + side, to_global(Vector3(x, .84 * height, .11)), .23)

func _sync_break_caption(line, zoom := 24.0) -> void:
	var zv: Dictionary = StatusBubbles.zoom_visibility(zoom, false)
	var allow_cap: bool = line != null and bool(zv.get("caption", true)) and StatusBubbles.short_side <= StatusBubbles.CAPTION_SIDE_MAX
	caption_on = allow_cap
	if not allow_cap:
		caption_since = 0
		if break_caption != null: break_caption.visible = false
		return
	if break_caption == null:
		break_caption = Label3D.new()
		break_caption.font = UIKit.font_800
		break_caption.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		break_caption.font_size = StatusBubbles.CAPTION_FONT
		break_caption.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		break_caption.outline_size = 9
		break_caption.outline_modulate = Color("#162c29")
		break_caption.render_priority = 7
		break_caption.outline_render_priority = 6
		break_caption.no_depth_test = true   # goes with the mark it stands on
		break_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		break_caption.width = 340.0
		break_caption.line_spacing = -2.0
		break_caption.modulate = Color("#fff2d1")
		add_child(break_caption)
	var caption := str(line)
	if break_caption.text != caption or caption_since == 0:
		break_caption.text = caption
		caption_size = break_caption.font.get_multiline_string_size(caption, HORIZONTAL_ALIGNMENT_CENTER, break_caption.width, break_caption.font_size)
		caption_since = Time.get_ticks_msec()
		caption_waits = true     # until WorldView has found room for it, a tenth of a second at most
	break_caption.visible = not caption_waits
	var px := StatusBubbles.caption_pixel()
	if not is_equal_approx(break_caption.pixel_size, px): break_caption.pixel_size = px
	caption_lift_now = caption_lift
	break_caption.global_position = head_world() + Vector3(0, maxf(.35, mark_top + .08) + caption_lift, 0)

var elder_cane: Node3D = null

func _ensure_elder_cane() -> Node3D:
	if elder_cane != null and is_instance_valid(elder_cane):
		return elder_cane
	elder_cane = Node3D.new()
	elder_cane.name = "ElderWalkingCane"
	var wood_mat: StandardMaterial3D = Geo.mat(Color("#6a4228"), 0.52)
	var handle_mat: StandardMaterial3D = Geo.mat(Color("#472a17"), 0.42)
	var brass_mat: StandardMaterial3D = Geo.mat(Color("#d4af5a"), 0.32, 0.55)
	var tip_mat: StandardMaterial3D = Geo.mat(Color("#232326"), 0.80)
	Geo.cyl(elder_cane, 0.013, 0.011, 0.96, wood_mat, Vector3(0.0, -0.50, 0.0), 8)
	Geo.cyl(elder_cane, 0.0155, 0.0155, 0.032, brass_mat, Vector3(0.0, -0.055, 0.0), 8)
	var grip: MeshInstance3D = Geo.box(elder_cane, Vector3(0.026, 0.028, 0.125), handle_mat, Vector3(0.0, 0.0, -0.035), 0.011)
	grip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var hook: MeshInstance3D = Geo.box(elder_cane, Vector3(0.024, 0.048, 0.026), handle_mat, Vector3(0.0, -0.020, -0.088), 0.010)
	hook.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Geo.cyl(elder_cane, 0.016, 0.018, 0.045, tip_mat, Vector3(0.0, -0.985, 0.0), 8)
	for mi in elder_cane.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elder_cane.top_level = true
	PropBake.bake(elder_cane)
	add_child(elder_cane)
	return elder_cane

func _sync_elder_cane(sim, e: Dictionary, st: String, moving: bool) -> void:
	var wants_cane: bool = (not is_staff) and ((stoop >= 0.12 and dis_k not in ["squareeyes", "moonboots"]) or (healed_look and str(e.get("dis", "")) == "moonboots"))
	if not wants_cane:
		if elder_cane != null and is_instance_valid(elder_cane):
			elder_cane.visible = false
		return
	var allow_show: bool = visible and not seated and not lab_sit and lie_k < 0.05 and st not in ["dead", "treat", "stretcher", "wc2", "wc3", "wc4", "wcL", "wcF", "wcD"] and e.get("oa") == null and e.get("wash") == null and reach_w <= 0.01
	var cane_node: Node3D = _ensure_elder_cane()
	cane_node.visible = allow_show
	if not allow_show or skel == null:
		return
	var use_left: bool = props.has("c_phone")
	var hand_bone: String = "hand_l" if use_left else "hand_r"
	var upper_bone: String = "upperarm_l" if use_left else "upperarm_r"
	var side_sgn: float = -1.0 if use_left else 1.0
	var gfwd: Vector3 = global_basis * Vector3(0.0, 0.0, 1.0)
	var gright: Vector3 = -global_basis.x
	var h_scale: float = model.scale.y if model != null else 1.0
	var grip_target: Vector3 = global_position + Vector3(0.0, 0.80 * h_scale, 0.0) + gfwd * 0.24 + gright * (0.17 * side_sgn)
	DisCue._reach_s(self, upper_bone, hand_bone, grip_target, 0.86)
	var hi: int = skel.find_bone(hand_bone)
	if hi < 0:
		return
	var hand_pos: Vector3 = skel.global_transform * skel.get_bone_global_pose(hi).origin
	var sim_t: float = float(sim.S.t)
	var ph: float = sim_t * 4.6 + float(eid % 19) * 0.47
	var stride: float = sin(ph) if moving else 0.0
	var lift: float = maxf(0.0, cos(ph)) * 0.045 if moving else 0.0
	var tip: Vector3 = global_position + gfwd * (0.28 + stride * 0.16) + gright * (0.20 * side_sgn)
	tip.y = 0.018 + lift
	var vec: Vector3 = hand_pos - tip
	var cane_len: float = clampf(vec.length(), 0.62, 1.16)
	var y_ax: Vector3 = vec.normalized()
	var x_ax: Vector3 = y_ax.cross(gfwd)
	if x_ax.length_squared() < 0.0004:
		x_ax = y_ax.cross(gright)
	x_ax = x_ax.normalized()
	var z_ax: Vector3 = x_ax.cross(y_ax).normalized()
	cane_node.global_transform = Transform3D(Basis(x_ax, y_ax * cane_len, z_ax), hand_pos)

# Nobody glides over the floor: whoever is moved while he stands (WorldView._separate) takes steps, with his legs turned the
# way he goes and his face where it was, and one who swerves on his way sets his feet to the side.
func _step_with(anim: String, stride: Vector3, gdt: float) -> String:
	var turn := 0.0
	var v := Vector2(stride.x, stride.z).length()
	var stands: bool = (anim.begins_with("Idle") or anim == "Interact") and _seat_w < .05 and lie_k < .05 and not is_fixed()
	_steps = stands and v > (.06 if _steps else .15)
	if _steps:
		turn = Sim.angd(atan2(stride.x, stride.z), rotation.y)
		_steps_back = absf(turn) > (1.4 if _steps_back else 1.75)
		if _steps_back: turn = wrapf(turn + PI, -PI, PI)
		anim = "Walk"
	else:
		_steps_back = false
		if anim == "Walk" and not pushing and sep_v.length_squared() > .01:
			var fwd := Vector3(sin(rotation.y), 0, cos(rotation.y))
			turn = clampf(atan2(sep_v.dot(Vector3(fwd.z, 0, -fwd.x)), maxf(.4, stride.dot(fwd))), -.7, .7)
	_leg_turn = lerpf(_leg_turn, clampf(turn, -1.3, 1.3), ease_k(gdt, 14.0))
	return anim

func _apply_gait_and_posture(sim, e: Dictionary, st: String, moving: bool) -> void:
	if _run_w > .01 and run_swing < 1.0: _shorten_stride((1.0 - run_swing) * _run_w)
	if skel == null or st == "dead":
		return
	_sync_elder_cane(sim, e, st, moving)
	if seated or lab_sit or lie_k >= 0.05:
		return
	if absf(_leg_turn) > .02:
		DisCue._rot(self, "pelvis", Vector3.UP, _leg_turn)
		DisCue._rot(self, "spine_01", Vector3.UP, -_leg_turn)
	var sim_t: float = float(sim.S.t)
	var fwd: Vector3 = (skel.global_basis.inverse() * global_basis * Vector3(0.0, 0.0, 1.0)).normalized()
	var side: Vector3 = Vector3.UP.cross(fwd).normalized()
	var gfwd: Vector3 = global_basis * Vector3(0.0, 0.0, 1.0)
	var gright: Vector3 = -global_basis.x
	var h_scale: float = model.scale.y if model != null else 1.0

	if is_staff:
		if push_w > .01:
			DisCue._rot(self, "spine_01", side, PUSH_LEAN * push_w)
			DisCue._rot(self, "spine_02", side, PUSH_LEAN * push_w)
			DisCue._rot(self, "neck_01", side, -PUSH_LEAN * push_w)
		var fat_val: float = float(e.get("fat", 0.0))
		if fat_val >= 68.0:
			var tired_w: float = clampf((fat_val - 68.0) / 30.0, 0.0, 1.0)
			if tired_gait and _walk_w > 0.0:
				tired_w = lerpf(tired_w, clampf((fat_val - TIRED_FROM) / (TIRED_FULL - TIRED_FROM), 0.0, 1.0), _walk_w)
				DisCue._rot(self, "spine_01", side, 0.03 * tired_w * _walk_w)
				_calm_arm("l", TIRED_ARMS * tired_w * _walk_w)
				_calm_arm("r", TIRED_ARMS * tired_w * _walk_w)
			DisCue._rot(self, "spine_01", side, 0.06 * tired_w)
			DisCue._rot(self, "spine_02", side, 0.13 * tired_w)
			DisCue._rot(self, "neck_01", side, 0.11 * tired_w)
			DisCue._rot(self, "Head", side, 0.08 * tired_w)
			if moving:
				DisCue._rot(self, "spine_03", fwd, 0.045 * tired_w * sin(sim_t * 3.1 + float(eid)))
		elif TraitBehaviors.has_coffee_boost(sim, e) or float(e.get("inspired_until", 0.0)) > sim_t:
			DisCue._rot(self, "spine_02", side, -0.035)
			DisCue._rot(self, "spine_03", side, -0.045)
			DisCue._rot(self, "Head", side, -0.025)
		if float(e.get("_prima_until", 0.0)) > sim_t and not moving and reach_w <= 0.01:
			DisCue._rot(self, "spine_03", side, -0.075)
			DisCue._rot(self, "Head", side, -0.065)
			DisCue._rot(self, "Head", Vector3.UP, 0.14 * sin(sim_t * 2.4 + float(eid)))
		return

	if tired_gait and stoop >= 0.12 and _walk_w > 0.0:
		var cane_arm := "" if elder_cane == null or not elder_cane.visible else ("l" if props.has("c_phone") else "r")
		for arm in ["l", "r"]:
			if arm != cane_arm: _calm_arm(arm, STOOP_ARMS * _walk_w)

	if not healed_look:
		if moving and dis_k in ["rubberjoint", "puffytoes"]:
			var limp_ph: float = sim_t * 5.6 + float(eid % 13) * 0.5
			var dip: float = maxf(0.0, sin(limp_ph))
			DisCue._rot(self, "spine_01", side, 0.09 * dip)
			DisCue._rot(self, "spine_02", fwd, 0.12 * dip)
			DisCue._rot(self, "Head", fwd, -0.06 * dip)
		if (dis_k in ["diarrhea", "turbogurgle"] or Sim.Enteric.sick(e)) and reach_w <= 0.01 and not bool(cue.get("active", false)):
			DisCue._rot(self, "spine_02", side, 0.11)
			var belly_pt: Vector3 = global_position + Vector3(0.0, 0.96 * h_scale, 0.0) + gfwd * 0.21 - gright * 0.04
			DisCue._reach_s(self, "upperarm_l", "hand_l", belly_pt, 0.72)

	if float(e.get("_warm_hands_until", 0.0)) > sim_t and not moving and reach_w <= 0.01 and not bool(cue.get("active", false)):
		var rub: float = 0.024 * sin(sim_t * 6.5 + float(eid))
		var warm_base: Vector3 = global_position + Vector3(0.0, 1.02 * h_scale, 0.0) + gfwd * 0.30
		DisCue._rot(self, "spine_02", side, 0.07)
		DisCue._reach_s(self, "upperarm_l", "hand_l", warm_base - gright * 0.08 + Vector3(0.0, rub, 0.0), 0.78)
		if elder_cane == null or not elder_cane.visible:
			DisCue._reach_s(self, "upperarm_r", "hand_r", warm_base + gright * 0.08 - Vector3(0.0, rub, 0.0), 0.78)
	elif bool(e.get("_cold_now", false)) and not healed_look and reach_w <= 0.01 and not bool(cue.get("active", false)):
		var shiv: float = sin(sim_t * 26.0 + float(eid))
		DisCue._rot(self, "spine_02", side, 0.08)
		DisCue._rot(self, "spine_03", fwd, 0.032 * shiv)
		if not moving:
			var chest_pt: Vector3 = global_position + Vector3(0.0, 1.12 * h_scale, 0.0) + gfwd * 0.19
			DisCue._reach_s(self, "upperarm_l", "hand_l", chest_pt - gright * 0.07, 0.65)

# Takes the share k of the walk clip's swing out of one arm: its joints move towards their mean pose over the cycle.
func _calm_arm(arm: String, k: float) -> void:
	if k <= .001: return
	for part in ["upperarm_", "lowerarm_"]:
		var bone: int = skel.find_bone(part + arm)
		var mean = walk_mean(part + arm)
		if bone < 0 or mean == null: continue
		var base: Quaternion = rot_saved[bone][0] if rot_saved.has(bone) else skel.get_bone_pose_rotation(bone)
		skel.set_bone_pose_rotation(bone, skel.get_bone_pose_rotation(bone).slerp(mean, k))
		rot_saved[bone] = [base, skel.get_bone_pose_rotation(bone)]

# Takes the share k of the run clip's swing out of the legs, as _calm_arm does for the arms.
func _shorten_stride(k: float) -> void:
	for part in ["thigh_l", "calf_l", "thigh_r", "calf_r"]:
		var bone: int = skel.find_bone(part)
		var mean = walk_mean(part, "Jog_Fwd")
		if bone < 0 or mean == null: continue
		var base: Quaternion = rot_saved[bone][0] if rot_saved.has(bone) else skel.get_bone_pose_rotation(bone)
		skel.set_bone_pose_rotation(bone, skel.get_bone_pose_rotation(bone).slerp(mean, k))
		rot_saved[bone] = [base, skel.get_bone_pose_rotation(bone)]

static var _walk_mean := {}
static func walk_mean(bone: String, of := "Walk") -> Variant:
	var key := bone if of == "Walk" else of + ":" + bone
	if _walk_mean.has(key): return _walk_mean[key]
	var out = null
	var clip: Animation = lib().get_animation(of) if lib().has_animation(of) else null
	for ti in (clip.get_track_count() if clip else 0):
		if clip.track_get_type(ti) != Animation.TYPE_ROTATION_3D or not str(clip.track_get_path(ti)).ends_with(":" + bone): continue
		var first := clip.rotation_track_interpolate(ti, 0.0)
		var sum := Vector4.ZERO
		for i in 24:
			var q := clip.rotation_track_interpolate(ti, clip.length * i / 24.0)
			if q.dot(first) < 0.0: q = -q
			sum += Vector4(q.x, q.y, q.z, q.w)
		out = Quaternion(sum.x, sum.y, sum.z, sum.w).normalized()
		break
	_walk_mean[key] = out
	return out

func _hose(mach, to_boot := false) -> void:
	if mach == null:
		if hose: hose.visible = false
		return
	if hose == null:
		hose = MeshInstance3D.new()
		hose.mesh = ImmediateMesh.new()
		hose.material_override = Geo.mat(Color("#3a6ea5"), 0.5)
		hose.top_level = true
		add_child(hose)
	hose.visible = true
	var A = mach.piv.global_transform * Vector3(0, 1.15, .4)
	var B = head_world() + Vector3(0, 0.2 * head_scale * head_k, 0)
	if to_boot: B = hand_world("foot_l") + global_basis * Vector3(-.03, .046, .11)
	var M = A.lerp(B, .5); M.y = maxf(A.y, B.y) + .08
	var im: ImmediateMesh = hose.mesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var N = 12
	var prev = []
	for i in N + 1:
		var t = float(i) / N
		var p = A.lerp(M, t).lerp(M.lerp(B, t), t)
		var ring = []
		for j in 6:
			var an = TAU * j / 6.0
			ring.append(p + Vector3(cos(an) * .03, sin(an) * .03, 0).rotated(Vector3.UP, 0.0) + Vector3(0, 0, sin(an) * .03))
		if i > 0:
			for j in 6:
				var a0 = prev[j]; var a1 = prev[(j + 1) % 6]; var b0 = ring[j]; var b1 = ring[(j + 1) % 6]
				for q in [a0, b0, a1, a1, b0, b1]: im.surface_add_vertex(q)
		prev = ring
	im.surface_end()

var reach_r = Vector3.INF
var reach_world = Vector3.INF
var reach_w = 0.0
var reach_left = false
var tube: Node3D
var wrench_prop: Node3D = null
var scalpel_prop: Node3D = null
var surg_drape_node: Node3D = null

func _wrench() -> Node3D:
	if wrench_prop == null:
		wrench_prop = Node3D.new()
		var metal := Geo.mat(Color("#b6c0c8"), 0.25, 0.85)
		var grip := Geo.mat(Color("#c94b3b"), 0.55)
		Geo.box(wrench_prop, Vector3(0.030, 0.22, 0.018), grip, Vector3(0.0, 0.05, 0.0), 0.005)
		Geo.box(wrench_prop, Vector3(0.026, 0.14, 0.015), metal, Vector3(0.0, 0.21, 0.0), 0.004)
		Geo.box(wrench_prop, Vector3(0.088, 0.055, 0.022), metal, Vector3(0.0, 0.28, 0.0), 0.006)
		attach_prop("wrench", wrench_prop, "hand_r", Vector3(0.0, 0.06, 0.03), Vector3(0.55, 0.0, 0.0))
		wrench_prop.visible = false
	return wrench_prop

func _scalpel() -> Node3D:
	if scalpel_prop == null:
		scalpel_prop = Node3D.new()
		var handle_m := Geo.mat(Color("#9aa8b4"), 0.25, 0.85)
		var blade_m := Geo.mat(Color("#eef6fb"), 0.12, 0.95)
		Geo.box(scalpel_prop, Vector3(0.014, 0.12, 0.012), handle_m, Vector3(0.0, 0.04, 0.0), 0.003)
		Geo.box(scalpel_prop, Vector3(0.006, 0.055, 0.016), blade_m, Vector3(0.0, 0.125, 0.0), 0.001)
		attach_prop("scalpel", scalpel_prop, "hand_r", Vector3(0.0, 0.06, 0.025), Vector3(0.42, 0.0, 0.0))
		scalpel_prop.visible = false
	return scalpel_prop

func _surg_drape() -> Node3D:
	if surg_drape_node == null:
		surg_drape_node = Bedside.drape()
		add_child(surg_drape_node)
		surg_drape_node.visible = false
	return surg_drape_node
# the mask he breathes through while he sleeps
func _sleep_mask() -> Node3D:
	if sleep_mask == null:
		sleep_mask = Node3D.new()
		var clear := Geo.mat(Color("#bfe6ec"), .25)
		var rim := Geo.mat(Color("#4aa7b5"), .6)
		Geo.box(sleep_mask, Vector3(.10, .095, .05), clear, Vector3(0, .055, .125), .024)
		Geo.box(sleep_mask, Vector3(.115, .11, .016), rim, Vector3(0, .055, .102), .008)
		Geo.box(sleep_mask, Vector3(.032, .032, .05), rim, Vector3(0, .045, .165), .010)
		Geo.box(sleep_mask, Vector3(.205, .014, .13), rim, Vector3(0, .062, .04), .006)
		attach_prop("sleep_mask", sleep_mask, "Head", Vector3.ZERO)
	return sleep_mask
var sleep_mask: Node3D
# which way the counter is from her place, INF if there is none beside it
func _desk_yaw(view, at: Vector3) -> float:
	if view == null: return INF
	for i in 4:
		var face := i * PI * .5
		var it = view.item_at_tile(floori(at.x + sin(face)), floori(at.z + cos(face)))
		if it != null and str(it.k) == "recdesk": return face
	return INF

func _serve(patient: int, q: float, faces_it: bool) -> void:
	if desk_for != patient:
		desk_for = patient
		desk_done = 1 if tray_desk != null else 0
	if desk_t >= 0.0: return
	if desk_done == 0 and q > .22 and (faces_it or q > .34):
		desk_done = 1
		if q < .34: desk_t = 0.0
		else: tray_desk = _tray_place()   # first seen in the middle of it
	elif desk_done == 1 and q > .87 and tray_desk != null and faces_it:
		desk_done = 2
		desk_t = 0.0

func _tray_place() -> Transform3D:
	return global_transform * Transform3D(Basis(Vector3.UP, .14), DESK_SPOT + Vector3(-.015, -.03, .018))

func _desk_step(anim: String, gdt: float, leaves: bool) -> String:
	if leaves or (desk_t < 0.0 and tray_desk != null and desk_done == 1 and anim == "Idle"):   # called away, or the patient is gone
		desk_t = -1.0
		if tray_desk != null and not leaves:
			desk_done = 2
			desk_t = 0.0
		else: tray_desk = null
	if desk_t < 0.0: return anim
	var was := desk_t
	desk_t += gdt
	if was < DESK_TOUCH and desk_t >= DESK_TOUCH:
		if desk_done == 1: tray_desk = _tray_place()
		else:
			tray_desk = null
			tray_rest = 1.0
	if desk_t >= DESK_TIME:
		desk_t = -1.0
		return anim
	return "PickUp_Table"

# The test tube stands on its own tip at the vein, then in the rack; the hand goes to it, not it with the hand.
const TUBE_GRIP := .085      # m from its tip to where she holds it
const FINGERS := .065        # m from the wrist to her fingertips
var tube_tip := Vector3.ZERO
var tube_axis := Vector3.UP
var tube_fill := 0.0
func _tube() -> Node3D:
	if tube == null:
		tube = blood_tube(true)
		tube.top_level = true
		add_child(tube)
		tube.visible = false
	return tube

static func blood_tube(needle := false) -> Node3D:
	var n := Node3D.new()
	var glass := Geo.cyl(n, .012, .012, .085, Geo.mat(Color("#e8f1f2"), .15), Vector3(0, .058, 0), 8)
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var blood := Geo.cyl(n, .0135, .0135, .062, Geo.mat(Color("#b3121f"), .25), Vector3(0, .05, 0), 8)
	blood.name = "Blood"
	Geo.cyl(n, .016, .016, .024, Geo.mat(Color("#7a2be0"), .5), Vector3(0, .108, 0), 8)
	if needle: Geo.cyl(n, .003, .003, .02, Geo.mat(Color("#c9d2d6"), .2, .8), Vector3(0, .006, 0), 6).name = "Needle"
	return n

# held by the fingers: where they really are, whatever the arm could reach
func _hold_tube() -> void:
	var wrist := hand_world("hand_r")
	var fingers := wrist + (wrist - hand_world("lowerarm_r")).normalized() * FINGERS
	var side := tube_axis.cross(Vector3.FORWARD if absf(tube_axis.z) < .9 else Vector3.RIGHT).normalized()
	tube.global_transform = Transform3D(Basis(side, tube_axis, side.cross(tube_axis)), fingers - tube_axis * TUBE_GRIP)
	var blood: Node3D = tube.get_node("Blood")
	blood.visible = tube_fill > .03
	blood.scale.y = maxf(.03, tube_fill)
	blood.position.y = .019 + .031 * tube_fill

# the inside of his elbow, on the counter, and which way the forearm points
func vein() -> Vector3:
	return hand_world("lowerarm" + _lab_hand()).lerp(hand_world("hand" + _lab_hand()), .3) + Vector3(0, .035, 0)

func forearm() -> Vector3:
	return (hand_world("hand" + _lab_hand()) - hand_world("lowerarm" + _lab_hand())).normalized()

func _lab_hand() -> String: return "_r" if _lab_arm > 0.0 else "_l"

func hand_world(b: String) -> Vector3:
	var i = skel.find_bone(b) if skel else -1
	if i < 0: return global_position + Vector3(0, 1.0, 0)
	return skel.global_transform * skel.get_bone_global_pose(i).origin

# As far as his arms are too short for what his hands are to do, he bends down to it; at most by `most` rad.
func _lean_to(goals: Dictionary, w: float, most: float) -> void:
	var bent := 0.0
	for turn in 3:
		var short := 0.0
		var dir := Vector3.ZERO
		for end: String in goals:
			var shoulder := hand_world("upperarm_" + end)
			var elbow := hand_world("lowerarm_" + end)
			var arm := shoulder.distance_to(elbow) + elbow.distance_to(hand_world("hand_" + end))
			var goal: Vector3 = goals[end]
			var lacks := shoulder.distance_to(goal) - arm * .985
			if goal == Vector3.INF or lacks <= short: continue
			short = lacks
			dir = (goal - shoulder) * Vector3(1, 0, 1)
		if short < .004 or dir.length() < .05: return
		var up := maxf(.25, hand_world("upperarm_r").y - hand_world("spine_01").y)
		var more := minf(short / up, most - bent)
		if more <= 0.0: return
		bent += more
		var axis := (skel.global_basis.inverse() * Vector3.UP.cross(dir.normalized())).normalized()
		for part in [["spine_01", .35], ["spine_02", .35], ["spine_03", .3]]: DisCue._rot(self, part[0], axis, more * part[1] * w)

# two-step aim: upper arm, then forearm, point at a world target (weight w) -> arm reaches out straight
func _reach(upper: String, hand: String, target: Vector3, w: float) -> void:
	if skel == null: return
	var ui = skel.find_bone(upper)
	var li = skel.find_bone(upper.replace("upperarm", "lowerarm"))
	var hi = skel.find_bone(hand)
	if ui < 0 or li < 0 or hi < 0: return
	var T = skel.global_transform.affine_inverse() * target
	_aim(ui, li, T, w)
	_aim(li, hi, T, w)

# two-bone arm IK: hand bone origin to target T (skeleton space), elbow bends towards `pole` (skeleton-space direction)
func _ik2(upper: String, hand: String, T: Vector3, w: float, pole: Vector3) -> void:
	var ui = skel.find_bone(upper)
	var li = skel.find_bone(upper.replace("upperarm", "lowerarm"))
	var hi = skel.find_bone(hand)
	if ui < 0 or li < 0 or hi < 0: return
	_solve_chain(ui, li, hi, T, w, pole)

func _grip_chart(weight: float) -> void:
	var hand := skel.find_bone("hand_l")
	if hand < 0: return
	var target := skel.get_bone_global_pose(hand) * _chart_grip
	for pair in _chart_fingers:
		var joint := skel.get_bone_global_pose(pair.x).origin
		var direction := skel.get_bone_global_pose(pair.y).origin - joint
		var inward := target - joint
		if direction.length_squared() < .000001 or inward.length_squared() < .000001: continue
		var rotation_to_board := Quaternion(direction.normalized(), inward.normalized())
		var angle := minf(.42 * weight, rotation_to_board.get_angle())
		if angle > .002: DisCue._rot(self, skel.get_bone_name(pair.x), rotation_to_board.get_axis(), angle)

func _solve_chain(ui: int, li: int, hi: int, T: Vector3, w: float, pole: Vector3) -> void:
	var S: Vector3 = skel.get_bone_global_pose(ui).origin
	var E: Vector3 = skel.get_bone_global_pose(li).origin
	var W: Vector3 = skel.get_bone_global_pose(hi).origin
	var L1 = S.distance_to(E); var L2 = E.distance_to(W)
	var dv = T - S
	var d = clampf(dv.length(), absf(L1 - L2) + 0.02, L1 + L2 - 0.01)
	if dv.length() < 1e-4: return
	var a = dv.normalized()
	var a1 = (L1 * L1 - L2 * L2 + d * d) / (2.0 * d)
	var h = sqrt(maxf(L1 * L1 - a1 * a1, 0.0))
	var pp = pole - a * pole.dot(a)
	if pp.length() < 1e-4: return
	var Ep = S + a * a1 + pp.normalized() * h
	var Tt = S + a * d
	_aim(ui, li, Ep, w)
	# the forearm bone now starts at the (moved) elbow: aim at the target
	_aim(li, hi, Tt, w)

# seated posture: knees closer together; staff at desks rest hands/gestures visibly above the desktop (never buried in coat/desk)
func _sit_tweak(w: float, sim = null, e = null, view = null) -> void:
	if skel == null: return
	var ti_l = skel.find_bone("thigh_l"); var ti_r = skel.find_bone("thigh_r")
	var ca_l = skel.find_bone("calf_l"); var ca_r = skel.find_bone("calf_r")
	var fo_l = skel.find_bone("foot_l"); var fo_r = skel.find_bone("foot_r")
	if ti_l < 0 or ti_r < 0 or ca_l < 0 or ca_r < 0 or fo_l < 0 or fo_r < 0: return
	var hl = skel.get_bone_global_pose(ti_l).origin; var hr = skel.get_bone_global_pose(ti_r).origin
	var lat = (hl - hr); if lat.length() < 1e-4: return
	var hip_w = lat.length(); lat = lat.normalized()
	var C = (hl + hr) * 0.5
	for pair in [[ti_l, ca_l, fo_l, 1.0], [ti_r, ca_r, fo_r, -1.0]]:
		var K: Vector3 = skel.get_bone_global_pose(pair[1]).origin
		var F: Vector3 = skel.get_bone_global_pose(pair[2]).origin
		var off = (K - C).dot(lat) * pair[3]
		var want = hip_w * 0.5 * 1.1
		if off <= want: continue
		var dk = lat * (off - want) * pair[3]
		_aim(pair[0], pair[1], K - dk * w, 1.0)
		var K2: Vector3 = skel.get_bone_global_pose(pair[1]).origin
		_aim(pair[1], pair[2], F + (K2 - K), 1.0)
	var at_desk := false
	if is_staff and sim != null and e != null:
		var r_sit = sim.room_by_id(e.get("room"))
		if r_sit and r_sit.type == "intake_doctor": r_sit = sim.room_by_id(r_sit.par)
		if r_sit != null and r_sit.type in ["gp", "paygp", "chief"]:
			at_desk = true
		elif view != null:
			var fwd_chk: Vector3 = global_basis * Vector3(0, 0, 0.8)
			var it_front = view.item_at_tile(floori(global_position.x + fwd_chk.x), floori(global_position.z + fwd_chk.z))
			if it_front != null and ("desk" in str(it_front.k) or "counter" in str(it_front.k)):
				at_desk = true
	var t_sit: float = (float(sim.S.t) if sim != null else 0.0) + float(eid % 17)
	if at_desk:
		var fwd_sk: Vector3 = (skel.global_basis.inverse() * global_basis * Vector3(0, 0, 1)).normalized()
		var side_sk: Vector3 = Vector3.UP.cross(fwd_sk).normalized()
		DisCue._rot(self, "spine_01", side_sk, 0.08 * w)
		DisCue._rot(self, "spine_02", side_sk, 0.15 * w)
		DisCue._rot(self, "spine_03", side_sk, 0.10 * w)
		var local_to_rig := skel.global_transform.affine_inverse() * global_transform
		var idle_l := Vector3(0.180, 0.805, 0.365 + 0.010 * sin(t_sit * 1.3))
		var idle_r := Vector3(-0.160 + 0.016 * sin(t_sit * 2.5), 0.808 + 0.007 * absf(sin(t_sit * 3.9)), 0.375 + 0.014 * cos(t_sit * 2.1))
		var talk_l := Vector3(0.190 + 0.026 * sin(t_sit * 2.6), 0.848 + 0.025 * sin(t_sit * 3.9 + 1.1), 0.355 + 0.022 * cos(t_sit * 2.3))
		var talk_r := Vector3(-0.145 + 0.042 * sin(t_sit * 3.4), 0.888 + 0.038 * sin(t_sit * 5.1), 0.375 + 0.028 * cos(t_sit * 3.8))
		var tl: Vector3 = idle_l.lerp(talk_l, talk_sit_w)
		var tr: Vector3 = idle_r.lerp(talk_r, talk_sit_w)
		_ik2("upperarm_l", "hand_l", local_to_rig * tl, w, local_to_rig.basis * Vector3(0.46, -0.28, -0.52))
		_ik2("upperarm_r", "hand_r", local_to_rig * tr, w, local_to_rig.basis * Vector3(-0.46, -0.28, -0.52))
		return
	if kind == "doctor":
		# White lab coat covers the lap up to y ~ 0.77m: rest/gesture hands cleanly above the coat skirt
		var local_to_rig_doc := skel.global_transform.affine_inverse() * global_transform
		var lap_l := Vector3(0.165, 0.792, 0.145).lerp(Vector3(0.185 + 0.02 * sin(t_sit * 2.5), 0.835 + 0.02 * sin(t_sit * 3.8), 0.205), talk_sit_w)
		var lap_r := Vector3(-0.165, 0.792, 0.145).lerp(Vector3(-0.155 + 0.032 * sin(t_sit * 3.3), 0.865 + 0.03 * sin(t_sit * 4.9), 0.225), talk_sit_w)
		_ik2("upperarm_l", "hand_l", local_to_rig_doc * lap_l, w * 0.94, local_to_rig_doc.basis * Vector3(0.44, -0.35, -0.55))
		_ik2("upperarm_r", "hand_r", local_to_rig_doc * lap_r, w * 0.94, local_to_rig_doc.basis * Vector3(-0.44, -0.35, -0.55))
		return
	if cur != anim_name("Sitting_Idle"):
		return
	# hands on the thighs for non-coat characters during quiet sitting
	var back_x = skel.global_transform.basis.inverse() * (global_transform.basis * Vector3(0, 0, -1))
	for side in [["upperarm_l", "hand_l", ca_l, 1.0], ["upperarm_r", "hand_r", ca_r, -1.0]]:
		var Kn: Vector3 = skel.get_bone_global_pose(side[2]).origin
		var Hp: Vector3 = skel.get_bone_global_pose(ti_l if side[3] > 0 else ti_r).origin
		var tgt = Hp.lerp(Kn, 0.62) + (skel.global_transform.basis.inverse() * Vector3(0, 0.1, 0))
		_ik2(side[0], side[1], tgt, w, lat * side[3] + back_x * 0.6 + (skel.global_transform.basis.inverse() * Vector3(0, -0.4, 0)))

func _aim(bi: int, ci: int, T: Vector3, w: float) -> void:
	var g: Transform3D = skel.get_bone_global_pose(bi)
	var c: Transform3D = skel.get_bone_global_pose(ci)
	var v1 = c.origin - g.origin
	var v2 = T - g.origin
	if v1.length() < 1e-4 or v2.length() < 1e-4: return
	var q = Quaternion.IDENTITY.slerp(Quaternion(v1.normalized(), v2.normalized()), clampf(w, 0, 1))
	rot_global(skel, bi, q)

# 0.9.8.1: apply a skeleton-space rotation to a bone by changing ONLY its local rotation.
# set_bone_global_pose() re-decomposed the (parent-scaled) basis every frame; the error went into the bone's pose SCALE,
# which the animation never rewrites, so arm bones grew without bound (seated patients' arms reached 1e17 m:
# the long "wing" planks seen on Adreno phones). Rotation-only keeps scale untouched and normalised.
static func rot_global(sk: Skeleton3D, bi: int, q: Quaternion) -> void:
	if not q.is_finite(): return
	var par = sk.get_bone_parent(bi)
	var P: Basis = sk.get_bone_global_pose(par).basis.orthonormalized() if par >= 0 else Basis()
	var ql = Quaternion(P.inverse() * Basis(q.normalized()) * P)
	var nr = (ql * sk.get_bone_pose_rotation(bi)).normalized()
	if nr.is_finite(): sk.set_bone_pose_rotation(bi, nr)

func _patient_in_room(sim, s: Dictionary) -> bool:
	var r = sim.room_by_id(s.get("room"))
	if r and (r.type == "intake_doctor" or Sim.Theatre.POSTS.has(r.type)): r = sim.room_by_id(r.par)
	if not r or r.busy == null: return false
	var patient = sim.pat_by_id(r.busy)
	return patient != null and patient.state == "treat" and patient.room == r.id


func _sitting_clip(sim, actor: Dictionary, view) -> String:
	var fallback := "Sitting_Idle"
	if actor.state != ("work" if is_staff else "treat"): return fallback
	var room = sim.room_by_id(actor.room)
	if room == null or room.type not in ["gp", "paygp"]:
		return "Sitting_Talking" if not is_staff or _patient_in_room(sim, actor) else fallback
	var patient = sim.pat_by_id(room.busy)
	if patient == null or patient.state != "treat" or patient.room != room.id: return fallback
	var partner_id = patient.id if is_staff else room.staff
	var partner: CharPuppet = view.puppets.get(partner_id) if view != null else null
	if partner == null or partner._seat_w < .95: return fallback
	# Give each speaker time to settle and let the other person listen between turns.
	var progress := procQ(patient)
	var speaks := (progress > .45 and progress < .81) if is_staff else (progress > .11 and progress < .40)
	return "Sitting_Talking" if speaks else fallback


# 1.0.0 + 2.1.0 P3.3: crisp procedural status bubbles for patients & staff with zoom LOD decluttering
var th_bubble: Sprite3D = null
var th_key := ""
var th_urgent := false
var _thought_st := ""
var _sync_frame := -2
func _sync_thought(sim, e, zoom := 24.0) -> void:
	var info: Dictionary = StatusBubbles.resolve(sim, e, is_staff)
	var k: String = str(info.get("key", ""))
	var urgent: bool = bool(info.get("urgent", false))
	var zv: Dictionary = StatusBubbles.zoom_visibility(zoom, urgent)
	if not bool(zv.get("status", true)):
		k = ""
	if k == "":
		th_key = ""
		if th_bubble: th_bubble.visible = false
		return
	if th_bubble == null:
		th_bubble = Sprite3D.new()
		th_bubble.pixel_size = 0.0052
		th_bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		th_bubble.shaded = false; th_bubble.double_sided = true; th_bubble.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		th_bubble.no_depth_test = true
		th_bubble.position = Vector3(0.46, 2.08, 0)
		th_bubble.render_priority = 5
		add_child(th_bubble)
	th_urgent = urgent
	if k != th_key:
		th_key = k
		th_bubble.texture = StatusBubbles.icon(k)
	th_bubble.visible = th_bubble.texture != null   # badge_tick() sets the size and the place
