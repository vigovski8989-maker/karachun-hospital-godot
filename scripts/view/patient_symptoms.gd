extends RefCounted
## Props and treatment beats for the first patient pack. Never writes to simulation state.

const CLINIC := {"pocketwinter": "ward", "receiptfall": "pharmacy", "moonboots": "pump"}

static var _materials := {}
static var _paper: StandardMaterial3D
static var _receipt_sheet: QuadMesh
static var _collar: TorusMesh
static var _pulse: TorusMesh
static var _snow: SphereMesh

static func handles(dis: String) -> bool:
	return CLINIC.has(dis)

static func _mat(hex: String, roughness := 0.72) -> StandardMaterial3D:
	var key := "%s:%s" % [hex, roughness]
	if not _materials.has(key): _materials[key] = Geo.mat(Color(hex), roughness)
	return _materials[key]

static func build(p, dis: String) -> void:
	p.cue.story_time = 0.0
	p.cue.story_alive = true
	p.cue.story_q = -1.0
	match dis:
		"pocketwinter":
			var scarf := Node3D.new()
			var cloth := _mat(["#a32943", "#953d36", "#9e4164"][posmod(int(p.eid), 3)])
			var trim := _mat("#efbe88")
			if _collar == null:
				_collar = TorusMesh.new()
				_collar.inner_radius = .071
				_collar.outer_radius = .166
				_collar.rings = 16
				_collar.ring_segments = 8
			for i in 2:
				Geo.mi(scarf, _collar, cloth if i == 0 else trim, Vector3(0, -.014 * i, 0), 0, false).scale.y = .75 if i == 0 else .42
			var flap := Geo.box(scarf, Vector3(.142, .33, .034), cloth, Vector3(-.09, -.19, .112), .012)
			flap.rotation.z = -.21
			for i in 2:
				Geo.box(scarf, Vector3(.14, .027, .039), trim, Vector3(-.124 - i * .004, -.29 - i * .035, .116), .005).rotation.z = -.21
			p.attach_prop("winter_scarf", scarf, "Head", Vector3(0, -.066, 0))
		"receiptfall":
			var ribbon := MeshInstance3D.new()
			ribbon.name = "ReceiptRibbon"
			ribbon.mesh = ImmediateMesh.new()
			ribbon.material_override = _paper_material()
			ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			p.add_child(ribbon)
			p.cue.story_paper = ribbon
			if _receipt_sheet == null:
				_receipt_sheet = QuadMesh.new()
				_receipt_sheet.size = Vector2(.139, .236)
			var loose := Geo.mi(p, _receipt_sheet, _paper_material(), Vector3.ZERO, 0., false)
			loose.name = "LooseReceipt"
			loose.hide()
			p.cue.loose_receipt = loose
		"moonboots":
			p.cue.story_lift = .23
			for bone in ["foot_l", "foot_r"]:
				var idx: int = p.skel.find_bone(bone)
				if idx < 0: continue
				var boot := Node3D.new()
				var sole := _mat("#2b4650")
				var shell := _mat("#9acecb", .43)
				var band := _mat("#4dd8c4", .42)
				Geo.box(boot, Vector3(.186, .103, .294), sole, Vector3(0, -.028, .07), .024)
				Geo.box(boot, Vector3(.174, .143, .246), shell, Vector3(0, .038, .077), .025)
				Geo.box(boot, Vector3(.18, .024, .26), band, Vector3(0, -.013, .077), .008)
				var rest: Transform3D = p.skel.get_bone_global_rest(idx)
				p._attach_rest("moon_" + bone, boot, bone, rest.affine_inverse() * Transform3D(Basis.IDENTITY, rest.origin + Vector3(0, -.011, 0)))

static func _paper_material() -> StandardMaterial3D:
	if _paper != null: return _paper
	var img := Image.create(32, 128, false, Image.FORMAT_RGBA8)
	img.fill(Color("#fff3d8"))
	var ink := Color("#7e7468")
	img.fill_rect(Rect2i(4, 8, 20, 5), Color("#57736a"))
	for i in 9:
		img.fill_rect(Rect2i(4, 22 + i * 9, 11 + (i * 3) % 8, 2), ink)
		img.fill_rect(Rect2i(23, 22 + i * 9, 5, 2), ink)
	img.fill_rect(Rect2i(4, 108, 24, 2), ink)
	for i in 11:
		img.fill_rect(Rect2i(4 + i * 2, 114, 1 + i % 2, 9), ink)
	img.generate_mipmaps()
	_paper = Geo.mat(Color.WHITE, .85)
	_paper.albedo_texture = ImageTexture.create_from_image(img)
	_paper.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_paper.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _paper

static func advance(p, e: Dictionary, gdt: float, proc: float) -> void:
	var c: Dictionary = p.cue
	var dis: String = c.d
	c.story_time += gdt
	c.story_alive = e.state != "dead"
	c.story_q = proc if e.get("need") == CLINIC[dis] else -1.0
	if dis != "moonboots": return
	var hover: bool = c.story_alive and p.cue_vs == null and p.lie_k < .05 and not p.lab_sit and not e.get("oa") and not e.get("wash")
	var q: float = c.story_q
	var landing := smoothstep(.20, .75, q) if q >= 0.0 else 0.0
	var target := (.24 + .046 * sin(c.story_time * 5.4 + c.ph)) * (1.0 - landing) if hover else 0.0
	c.story_lift = lerpf(c.story_lift, target, clampf(gdt * 11.0, 0.0, 1.0))
	if hover:
		p.model.position.y += c.story_lift
	else:
		c.story_lift = 0.0

static func after_pose(p) -> void:
	var c: Dictionary = p.cue
	match c.d:
		"pocketwinter": _ward_blanket(p)
		"receiptfall": _receipt(p)

static func _ward_blanket(p) -> void:
	var c: Dictionary = p.cue
	var blanket: Node3D = c.get("story_blanket")
	var show: bool = p.visible and c.story_alive and c.story_q >= 0.05 and p.lie_k > .86
	if blanket == null:
		if not show: return
		blanket = Node3D.new()
		blanket.name = "WinterBlanket"
		Geo.box(blanket, Vector3(.57, .065, .96), _mat("#789d9c"), Vector3.ZERO, .026)
		for z in [-.36, -.29]:
			Geo.box(blanket, Vector3(.555, .01, .038), _mat("#c1d9cc"), Vector3(0, .034, z), .004)
		CharPuppet.PropBake.bake(blanket)
		p.add_child(blanket)
		c.story_blanket = blanket
	blanket.visible = show
	if show:
		var pelvis: Vector3 = p.skel.global_transform * p.skel.get_bone_global_pose(p.hip_idx).origin
		var k: float = p.model.scale.y
		blanket.position = p.to_local(pelvis) + Vector3(0, .162, .275) * k
		blanket.scale = Vector3(maxf(.86, p.model.scale.x), 1, k)

static func _receipt(p) -> void:
	var c: Dictionary = p.cue
	var ribbon: MeshInstance3D = c.story_paper
	var loose: MeshInstance3D = c.loose_receipt
	ribbon.visible = p.visible and c.story_alive and p.lie_k < .25
	loose.visible = ribbon.visible and c.story_q < 0. and not p.seated and c.get("pose_live", false) and float(c.u) >= .16
	if not ribbon.visible: return
	var q: float = c.story_q
	var retract := smoothstep(.65, .94, q) if q >= 0.0 else 0.0
	var from: Vector3 = p.to_local(p.hand_world("hand_r")) + Vector3(0, .062, -.04)
	var drift: Vector3 = p.vel
	var end := Vector3(-absf(from.x) * .72 - .32, .067, -.78 if drift.length_squared() > .025 else .28)
	if p.seated: end = Vector3(-absf(from.x) - .12, .15, .20)
	var time: float = c.story_time
	if loose.visible:
		var phase := clampf((float(c.u) - .16) / .74, 0., 1.)
		var palm: Vector3 = p.to_local(p.hand_world("hand_l"))
		var flutter := Vector3(.18 + .21 * phase, -.28 + .05 * sin(TAU * phase), .24)
		var catch_up := smoothstep(.36, .93, phase)
		loose.position = (from + flutter * sin(phase * PI)).lerp(palm + Vector3(0., .02, .02), catch_up)
		loose.rotation = Vector3(-.11 + phase * 2.1, .75 + sin(TAU * phase) * .63, phase * 2.)
		loose.scale = Vector3.ONE * (1. - smoothstep(.88, 1., phase))
	var amount := 1.0 - retract * .88
	if q < 0.0: amount *= 1.0 - .32 * float(c.env)
	var mesh := ribbon.mesh as ImmediateMesh
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in 10:
		var u := i / 9.0
		var t := u * amount
		var center := from.lerp(end, t)
		center.y = lerpf(from.y, end.y, sin(t * PI * .5)) + sin(t * PI) * .12
		center.x += sin(t * 7.0 - time * 5.2) * .083 * sin(t * PI)
		center.y += sin(t * 9.0 + time * 5.8) * .04 * sin(t * PI)
		var edge := Vector3(.112, .018 * sin(t * 7.0 + time), 0)
		mesh.surface_set_normal(Vector3.UP)
		mesh.surface_set_uv(Vector2(0, u)); mesh.surface_add_vertex(center - edge)
		mesh.surface_set_normal(Vector3.UP)
		mesh.surface_set_uv(Vector2(1, u)); mesh.surface_add_vertex(center + edge)
	mesh.surface_end()

static func cure_effect(parent: Node3D, p) -> Dictionary:
	var dis: String = p.dis_k
	if not handles(dis): return {}
	var n := Node3D.new()
	parent.add_child(n)
	n.global_position = p.global_position
	match dis:
		"pocketwinter":
			if _snow == null:
				_snow = SphereMesh.new()
				_snow.radius = .085
				_snow.height = .17
				_snow.radial_segments = 10
				_snow.rings = 6
			Geo.mi(n, _snow, _mat("#d8ecfa"), Vector3.ZERO, 0, false)
			n.global_position += p.global_basis * Vector3(.26, .77, .12)
		"receiptfall":
			var stamp := Label3D.new()
			stamp.text = "ОПЛАЧЕНО"
			stamp.font = UIKit.font_800
			stamp.font_size = 42
			stamp.pixel_size = .0047
			stamp.modulate = Color("#bcf4d0")
			stamp.outline_modulate = Color("#264a45")
			stamp.outline_size = 8
			stamp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			n.add_child(stamp)
			n.global_position += Vector3(0, 1.58, 0)
		"moonboots":
			if _pulse == null:
				_pulse = TorusMesh.new()
				_pulse.inner_radius = .123
				_pulse.outer_radius = .16
				_pulse.rings = 16
				_pulse.ring_segments = 6
			for i in 2:
				Geo.mi(n, _pulse, _mat("#a1e5d6"), Vector3((i * 2 - 1) * .14, .025, 0), 0, false).scale = Vector3.ZERO
			n.rotation.y = p.rotation.y
	return {"n": n, "origin": n.global_position, "t": 0.0, "story": dis}

static func tick_effect(effect: Dictionary, dt: float) -> bool:
	effect.t += dt
	var t: float = effect.t
	var n: Node3D = effect.n
	var origin: Vector3 = effect.origin
	match effect.story:
		"pocketwinter":
			var y := maxf(.09, origin.y - 4.6 * t * t) if t < .39 else .09 + .16 * sin(clampf((t - .39) / .34, 0, 1) * PI)
			n.global_position = Vector3(origin.x + t * .26, y, origin.z)
			n.scale = Vector3.ONE * (1.0 - smoothstep(.67, 1.15, t))
			return t < 1.15
		"receiptfall":
			n.global_position.y = origin.y + t * .29
			var stamp := n.get_child(0) as Label3D
			var fade := 1.0 - smoothstep(.85, 1.55, t)
			stamp.modulate.a = fade
			stamp.outline_modulate.a = fade
			return t < 1.55
		"moonboots":
			for i in 2:
				var s := clampf((t - .12 - i * .28) / .52, 0.0, 1.0)
				var ring := n.get_child(i) as Node3D
				var k := sin(s * PI)
				ring.scale = Vector3((.6 + s) * k, .28 * k, (.6 + s) * k)
			return t < 1.0
	return false
