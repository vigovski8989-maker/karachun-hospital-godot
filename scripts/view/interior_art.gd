extends RefCounted
## Shared warm finishes, wainscoting, architectural moldings, and exterior props for all hospital spaces.

const FINISH := preload("res://shaders/hospital_finish.gdshader")
const GLASS := preload("res://shaders/hospital_glass.gdshader")
const CONTACT := preload("res://shaders/hospital_contact.gdshader")
const TIMBER := preload("res://assets/tex/i46_wood.png")
const STONE := preload("res://assets/tex/rec7_stone.png")
const VINYL := preload("res://assets/tex/i46_vinyl.png")
const TERRAZZO := preload("res://assets/tex/i46_terrazzo.png")

const WOOD_FLOOR_ROOMS := ["staffroom", "psych", "library", "chief", "paygp", "accounting", "classroom", "acoustics"]
const STONE_FLOOR_ROOMS := ["reception", "toilet", "morgue", "crematorium", "intake"]

const CLINICAL := {
	"gp":           {"wall": 0xe2d5be, "panel": 0x4f856b, "floor": 0xa8764b, "accent": 0x3b785d},
	"paygp":        {"wall": 0xe5d6bc, "panel": 0xa47145, "floor": 0x99653c, "accent": 0x9e6d2c},
	"diag":         {"wall": 0xdcd3c2, "panel": 0x4f7a8f, "floor": 0x72828a, "accent": 0x3d6c85},
	"lab":          {"wall": 0xe0d4be, "panel": 0x758652, "floor": 0xbba988, "accent": 0x5f733c},
	"pharmacy":     {"wall": 0xe2d5bf, "panel": 0x4e8a77, "floor": 0xc2b092, "accent": 0x387563},
	"ward":         {"wall": 0xe5d5bc, "panel": 0xb8784e, "floor": 0xc4a684, "accent": 0xa66238},
	"psych":        {"wall": 0xe3d2b7, "panel": 0xa6794c, "floor": 0x94603a, "accent": 0x8c5e38},
	"pump":         {"wall": 0xdcd2be, "panel": 0x4b827e, "floor": 0x6c7d82, "accent": 0x39706e},
	"toilet":       {"wall": 0xdcd3c0, "panel": 0x5c8778, "floor": 0x8ea39d, "accent": 0x457366},
	"cardio":       {"wall": 0xe3d0be, "panel": 0xad5f54, "floor": 0xba9686, "accent": 0x99483f},
	"surgery":      {"wall": 0xded5c2, "panel": 0x46876f, "floor": 0x98b3a8, "accent": 0x32735c},
	"icu":          {"wall": 0xdfd4c0, "panel": 0x4c8285, "floor": 0x93aeb0, "accent": 0x386e73},
	"xray":         {"wall": 0xd8cebc, "panel": 0x636e70, "floor": 0x697276, "accent": 0x4d595c},
	"genetics":     {"wall": 0xe2d1bf, "panel": 0x8e6272, "floor": 0xb59b98, "accent": 0x78495b},
	"electro":      {"wall": 0xe4d3b6, "panel": 0xb8823c, "floor": 0x787066, "accent": 0x9e6b28},
	"reboot":       {"wall": 0xdcd2be, "panel": 0x4d7e85, "floor": 0x6b7c84, "accent": 0x3a6a70},
	"inflate":      {"wall": 0xe4d0ba, "panel": 0xb86846, "floor": 0x7a6d66, "accent": 0x9e5232},
	"derma":        {"wall": 0xe2d1bf, "panel": 0x946878, "floor": 0xbda19c, "accent": 0x7a4e60},
	"research":     {"wall": 0xdfd4be, "panel": 0x4e8564, "floor": 0xb3a588, "accent": 0x3b7050},
	"morgue":       {"wall": 0xd6ccb8, "panel": 0x62736a, "floor": 0x76807e, "accent": 0x4b5c54},
	"transplant":   {"wall": 0xded4c0, "panel": 0x45876c, "floor": 0x96b2a6, "accent": 0x337359},
	"library":      {"wall": 0xe3d0b4, "panel": 0x9c6c42, "floor": 0x8f5d38, "accent": 0x7d4f2b},
	"chief":        {"wall": 0xe5d2b6, "panel": 0x916038, "floor": 0x875430, "accent": 0x7c4c28},
	"classroom":    {"wall": 0xe0d2ba, "panel": 0x5c7c8a, "floor": 0xa6784c, "accent": 0x466675},
	"intake":       {"wall": 0xdfd4c0, "panel": 0x488776, "floor": 0x9bb3aa, "accent": 0x357362},
	"trauma":       {"wall": 0xe2d0b8, "panel": 0xb26d48, "floor": 0xb89c88, "accent": 0x995330},
	"accounting":   {"wall": 0xe3d2b8, "panel": 0x9c6e44, "floor": 0x9c6940, "accent": 0x805430},
	"epidemiology": {"wall": 0xded3b8, "panel": 0x6f854b, "floor": 0xb2a888, "accent": 0x586e36},
	"acoustics":    {"wall": 0xe2d0ba, "panel": 0x996b52, "floor": 0x9e6d49, "accent": 0x7a4e38},
	"neurosurgery": {"wall": 0xded2bd, "panel": 0x4d7b88, "floor": 0x90aab2, "accent": 0x396472},
	"sync":         {"wall": 0xdfd2bd, "panel": 0x62768c, "floor": 0x737e8a, "accent": 0x4c5f76},
	"crematorium":  {"wall": 0xd6c8b2, "panel": 0x82634e, "floor": 0x7a6e66, "accent": 0x664938},
	"colors":       {"wall": 0xe4d1ba, "panel": 0xb57052, "floor": 0xc2a288, "accent": 0x99553a},
}

const PALETTES := {
	"recdesk": {"2e566d": "4b6d6a", "437692": "5d8582", "6d95aa": "b88456", "527f98": "9c6d45",
		"9bb4be": "d1a97e", "f5f1e6": "dfd0b8", "eef0ec": "dccbb2"},
	"sofa": {"8c6442": "6e4e38", "6e5596": "8c5d46", "7f66a8": "a36f54", "9b80c2": "ba876a",
		"e8a05a": "d49252", "4f9c98": "5a8c7e"},
	"rec_cabinet": {"738d95": "6b7e76", "b9ccce": "cbbda8", "d5e0dc": "d8cab4", "4f798e": "638478"},
	"extra_receptionEntrance": {"eaf1ec": "8b6848", "5d8297": "6c897f", "b9c3cc": "c4b094"},
	"extra_receptionWindow": {"8fa6b0": "8f6745", "eaf0ec": "a87c52", "b3c7d0": "b8c4bc", "f4f0e5": "bfa078", "ffffff": "a87c52"},
	"decor_kitchen": {"e7dccb": "ab7e58", "8fa2ab": "636e64", "e6ebea": "c4b196", "e9e4d8": "cbb89c"},
	"decor_fridge": {"f4f6f4": "d1bd9e", "d5dde2": "bfa98c", "ffffff": "d1bd9e"},
	"desk": {"c79b6c": "ab7e54", "eef0ec": "d6c6ae", "b5bfc4": "8a7c6c", "7f8c94": "5e554b"},
	"chair_office": {"2f4b70": "5c685e", "9aa6ae": "8e8374"},
	"chair_plain": {"8c6442": "6b4d35", "d08e53": "b08256"},
	"chair": {"5d6a72": "5c554c", "5f86b5": "638278"},
	"bench": {"5d6a72": "59493a", "4f7cac": "9e724a", "426a94": "855d3b"},
	"bin": {"557a55": "637562", "45664a": "485948"},
	"cabinet": {"eef0ec": "dfd0b8", "8fa2ab": "877d6e", "4f798e": "5b7d70"},
	"shelf": {"eef0ec": "dfd0b8", "e9edeb": "cbbba4", "c79b6c": "9e734b"},
	"scanner": {"eef0ec": "dfd0b8", "8fa9b8": "8c8578", "5d8fb0": "5c8288", "9eb4c0": "a89c8a"},
	"tubes": {"eef0ec": "dfd0b8", "8fa2ab": "857c6e", "e5ebea": "d1c2ac"},
	"labbench": {"dfe5ea": "cbbba4", "e9eef0": "dfd0b8", "2f3742": "4a433c"},
	"bed": {"8f9aa2": "8a7f70", "8fc3e8": "c7986e", "7fa6bd": "ab7c56", "5b4636": "6e4f38", "eef0ec": "e3d5be"},
	"pumpmachine": {"d1d9e0": "d4c5ae", "6a8caf": "638682", "7fa0c0": "859c94", "4e6f90": "4b6d6c"},
	"decor_filing": {"8796a0": "8a7c6a", "9aa8b2": "a39480", "4f798e": "5a7a6d"},
	"decor_tallcab": {"8fa2ab": "877b6a", "eef0ec": "dfd0b8", "4f798e": "5c7d70"},
	"decor_counter": {"eef0ec": "dfd0b8", "8fa2ab": "6b7d6e", "e9e4d8": "d6c6ae"},
	"decor_shelfwall": {"eef0ec": "dfd0b8", "e6ebea": "cbbba4"},
	"decor_vitals": {"e9eef0": "dfd0b8", "dfe8ee": "cfc0aa"},
}

static var _mats: Dictionary = {}
static var _boxes: Dictionary = {}
static var _shrub: SphereMesh

static func styled(room_type: String) -> bool:
	return feature_room(room_type) or CLINICAL.has(room_type)

static func feature_room(room_type: String) -> bool:
	return room_type == "reception" or room_type == "staffroom"

static func clinical(room_type: String) -> bool:
	return CLINICAL.has(room_type)

static func clinical_color(room_type: String, part: String) -> Color:
	return Color.hex((int(CLINICAL[room_type][part]) << 8) | 255)

static func circulation_color() -> Color:
	return Color("#528c7c")

# The floors tell a room from the hall: the hall is calm and cool, warm floors are a little warmer than their own colour.
static func _warm(c: Color) -> Color:
	return Color(minf(1.0, c.r * 1.07), c.g * 1.01, c.b * .93) if c.r > c.b else c

static func floor_finish(room_type: String) -> Material:
	match room_type:
		"reception": return _finish("reception_floor", 1, _warm(Color("#d4bf9d")), STONE)
		"staffroom": return _finish("lounge_floor", 0, _warm(Color("#a46f43")), TIMBER)
		"corridor": return _finish("corridor_floor", 5, Color("#95a8aa"), TERRAZZO)
		"terr": return _finish("entry_terr", 1, Color("#ccb594"), STONE)
		"entry_walk": return _finish("entry_walk", 1, Color("#c4ae8c"), STONE)
	if clinical(room_type):
		if room_type in WOOD_FLOOR_ROOMS:
			return _finish(room_type + "_floor", 0, _warm(clinical_color(room_type, "floor")), TIMBER)
		if room_type in STONE_FLOOR_ROOMS:
			return _finish(room_type + "_floor", 1, _warm(clinical_color(room_type, "floor")), STONE)
		return _finish(room_type + "_floor", 4, _warm(clinical_color(room_type, "floor")), VINYL)
	return null

static func _finish(key: String, style: int, tint: Color, tex: Texture2D) -> Material:
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = FINISH
		m.set_shader_parameter("finish", style)
		m.set_shader_parameter("tint", tint)
		m.set_shader_parameter("grain_tex", tex)
		_mats[key] = m
	return _mats[key]

static func _shader_mat(key: String, shader: Shader) -> Material:
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = shader
		_mats[key] = m
	return _mats[key]

static func _metal() -> StandardMaterial3D:
	if not _mats.has("frames"): _mats.frames = Geo.mat(Color("#8c7a65"), 0.52, 0.22)
	return _mats.frames

static func _wood_trim() -> StandardMaterial3D:
	if not _mats.has("wood_trim"): _mats.wood_trim = Geo.mat(Color("#8f6542"), 0.64, 0.0)
	return _mats.wood_trim

static func _brass() -> StandardMaterial3D:
	if not _mats.has("brass"): _mats.brass = Geo.mat(Color("#c99d52"), 0.36, 0.65)
	return _mats.brass

static func _emitter(warm: bool) -> StandardMaterial3D:
	var key := "warm_emitter" if warm else "neutral_emitter"
	if not _mats.has(key):
		var m := Geo.mat(Color("#ffe0b2") if warm else Color("#f7e7cc"), 0.34)
		m.emission_enabled = true
		m.emission = Color("#ffbd74") if warm else Color("#f2d5a8")
		m.emission_energy_multiplier = 1.25 if warm else 0.85
		_mats[key] = m
	return _mats[key]

static func _box(parent: Node3D, size: Vector3, mat: Material, pos: Vector3, yaw := 0.0) -> void:
	if not _boxes.has(size):
		var mesh := BoxMesh.new()
		mesh.size = size
		_boxes[size] = mesh
	Geo.mi(parent, _boxes[size], mat, pos, yaw)

static func wall_panel(parent: Node3D, room_type: String, top: bool, edge: Vector3, thickness: float, height: float) -> void:
	var wood_room := room_type in WOOD_FLOOR_ROOMS
	var m: Material
	if room_type == "staffroom":
		m = _finish("oak_wall", 2, Color("#b88a62"), TIMBER) if top else _finish("slate_wall", 3, Color("#9e9684"), STONE)
	elif wood_room and clinical(room_type):
		m = _finish(room_type + "_wood_wall", 2, clinical_color(room_type, "panel"), TIMBER)
	elif clinical(room_type):
		m = _finish(room_type + "_lower_wall", 3, clinical_color(room_type, "panel"), STONE)
	else:
		m = _finish("oak_wall", 2, Color("#b88a62"), TIMBER)
	var center := edge + (Vector3(0.5, height * 0.5, thickness + 0.009) if top \
		else Vector3(thickness + 0.009, height * 0.5, 0.5))
	Geo.quad(parent, Vector2(1.0, height), m, center, 0.0 if top else PI / 2.0)

static func corridor_dado(parent: Node3D, at: Vector3, top_wall: bool, height := 0.62) -> void:
	var m := _finish("corr_dado", 2, Color("#b58c64"), TIMBER)
	var center := at + (Vector3(0.5, height * 0.5, 0.009) if top_wall else Vector3(0.009, height * 0.5, 0.5))
	Geo.quad(parent, Vector2(1.0, height), m, center, 0.0 if top_wall else PI / 2.0)
	if top_wall:
		_box(parent, Vector3(1.0, 0.036, 0.032), _wood_trim(), at + Vector3(0.5, height, 0.016))
		_box(parent, Vector3(1.0, 0.065, 0.026), _wood_trim(), at + Vector3(0.5, 0.032, 0.013))
	else:
		_box(parent, Vector3(0.032, 0.036, 1.0), _wood_trim(), at + Vector3(0.016, height, 0.5))
		_box(parent, Vector3(0.026, 0.065, 1.0), _wood_trim(), at + Vector3(0.013, 0.032, 0.5))

static func door_mat(parent: Node3D, center: Vector3, horiz: bool, accent: Color) -> void:
	var key_b := "mat_b_" + accent.to_html()
	if not _mats.has(key_b):
		_mats[key_b] = Geo.mat(accent.lerp(Color("#8c6244"), 0.45), 0.92)
	if not _mats.has("mat_in"):
		_mats.mat_in = Geo.mat(Color("#b58c63"), 0.94)
	var sz_out := Vector3(0.76, 0.010, 0.44) if horiz else Vector3(0.44, 0.010, 0.76)
	var sz_in := Vector3(0.64, 0.013, 0.33) if horiz else Vector3(0.33, 0.013, 0.64)
	_box(parent, sz_out, _mats[key_b], Vector3(center.x, 0.005, center.z))
	_box(parent, sz_in, _mats.mat_in, Vector3(center.x, 0.007, center.z))

static func _cream_trim() -> StandardMaterial3D:
	if not _mats.has("cream_trim"): _mats.cream_trim = Geo.mat(Color("#f2e6cf"), 0.52, 0.0)
	return _mats.cream_trim

static func _frosted_glass() -> StandardMaterial3D:
	if not _mats.has("frosted_glass"):
		var fg := Geo.mat(Color(0.34, 0.52, 0.55, 0.78), 0.22, 0.08)
		fg.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mats.frosted_glass = fg
	return _mats.frosted_glass

static func front_window(parent: Node3D, center: Vector3, width: float, height: float, yaw: float) -> void:
	var tr := Basis(Vector3.UP, yaw)
	var cw := _cream_trim()
	var wd := _wood_trim()
	# Chunky ivory outer frame + warm oak sill + frosted clinical glass + center mullion
	_box(parent, Vector3(width + 0.11, 0.052, 0.27), cw, center + Vector3(0, height + 0.018, 0), yaw)
	_box(parent, Vector3(width + 0.13, 0.046, 0.29), wd, center + Vector3(0, -0.012, 0), yaw)
	for sx in [-1.0, 1.0]:
		_box(parent, Vector3(0.062, height + 0.02, 0.26), cw, center + tr * Vector3(float(sx) * (width * 0.5 + 0.022), height * 0.5, 0), yaw)
	_box(parent, Vector3(0.038, height - 0.02, 0.24), cw, center + Vector3(0, height * 0.5, 0), yaw)
	var pane := Geo.plain_box(parent, Vector3(width - 0.04, height - 0.03, 0.045), _frosted_glass(), center + Vector3(0, height * 0.5, 0), yaw, false)
	pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func entrance_portico(parent: Node3D, at: Vector3) -> void:
	if not _mats.has("portico_stone"):
		_mats.portico_stone = Geo.mat(Color("#d8c3a0"), 0.72)
		_mats.portico_base = Geo.mat(Color("#9e7956"), 0.78)
		_mats.portico_cap = Geo.mat(Color("#f3e7d0"), 0.54)
		_mats.portico_cross = Geo.mat(Color("#2d7f6e"), 0.46)
	var root_p := Node3D.new()
	root_p.position = at
	parent.add_child(root_p)
	var st_m: Material = _mats.portico_stone
	var bs_m: Material = _mats.portico_base
	var cp_m: Material = _mats.portico_cap
	for sx in [-1.0, 1.0]:
		var px: float = float(sx) * 1.72
		_box(root_p, Vector3(0.62, 0.34, 0.68), bs_m, Vector3(px, 0.03, 0.08))
		_box(root_p, Vector3(0.52, 2.28, 0.56), st_m, Vector3(px, 1.32, 0.08))
		_box(root_p, Vector3(0.24, 2.10, 0.62), cp_m, Vector3(px, 1.30, 0.08))
		_box(root_p, Vector3(0.64, 0.14, 0.68), cp_m, Vector3(px, 2.50, 0.08))
		# Warm brass carriage lantern on each pier
		_box(root_p, Vector3(0.11, 0.06, 0.18), _brass(), Vector3(px, 1.72, 0.42))
		var lantern := Geo.sphere(root_p, 0.11, _emitter(true), Vector3(px, 1.62, 0.46), 1.15, 10, 5)
		lantern.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Grand classical lintel, stepped entablature & medical emblem
	_box(root_p, Vector3(4.24, 0.30, 0.66), st_m, Vector3(0.0, 2.72, 0.08))
	_box(root_p, Vector3(4.46, 0.12, 0.76), cp_m, Vector3(0.0, 2.93, 0.08))
	_box(root_p, Vector3(2.36, 0.28, 0.58), st_m, Vector3(0.0, 3.12, 0.10))
	_box(root_p, Vector3(2.54, 0.09, 0.66), cp_m, Vector3(0.0, 3.29, 0.10))
	# Emblem shield + teal cross
	_box(root_p, Vector3(0.54, 0.54, 0.08), cp_m, Vector3(0.0, 2.95, 0.43))
	_box(root_p, Vector3(0.34, 0.12, 0.09), _mats.portico_cross, Vector3(0.0, 2.95, 0.45))
	_box(root_p, Vector3(0.12, 0.34, 0.09), _mats.portico_cross, Vector3(0.0, 2.95, 0.45))

static func boxwood_hedge(parent: Node3D, at: Vector3, length: float, yaw := 0.0) -> void:
	_ensure_garden_mats()
	if not _mats.has("hedge_body"):
		_mats.hedge_body = Geo.mat(Color("#356834"), 0.88)
		_mats.hedge_top = Geo.mat(Color("#498241"), 0.85)
	var h_root := Node3D.new()
	h_root.position = at
	h_root.rotation.y = yaw
	parent.add_child(h_root)
	Geo.box(h_root, Vector3(length, 0.54, 0.48), _mats.hedge_body, Vector3(0, 0.27, 0), 0.09)
	Geo.box(h_root, Vector3(length - 0.06, 0.12, 0.40), _mats.hedge_top, Vector3(0, 0.53, 0), 0.05)

static func town_cottage(parent: Node3D, at: Vector3, style := 0, yaw := 0.0) -> void:
	if not _mats.has("cot_wall_0"):
		_mats.cot_wall_0 = Geo.mat(Color("#d9be8d"), 0.80)
		_mats.cot_wall_1 = Geo.mat(Color("#cfa682"), 0.80)
		_mats.cot_wall_2 = Geo.mat(Color("#b8c4ae"), 0.80)
		_mats.cot_roof_0 = Geo.mat(Color("#b55e3d"), 0.72)
		_mats.cot_roof_1 = Geo.mat(Color("#546268"), 0.68)
		_mats.cot_win = Geo.mat(Color("#475b63"), 0.32, 0.15)
	var wall_m: Material = [_mats.cot_wall_0, _mats.cot_wall_1, _mats.cot_wall_2][posmod(style, 3)]
	var roof_m: Material = _mats.cot_roof_0 if style % 2 == 0 else _mats.cot_roof_1
	var c_root := Node3D.new()
	c_root.position = at
	c_root.rotation.y = yaw
	parent.add_child(c_root)
	_box(c_root, Vector3(4.4, 0.34, 3.6), _mats.planter_wall if _mats.has("planter_wall") else _wood_trim(), Vector3(0, 0.17, 0))
	_box(c_root, Vector3(4.2, 2.65, 3.4), wall_m, Vector3(0, 1.66, 0))
	_box(c_root, Vector3(4.44, 0.12, 3.64), _cream_trim(), Vector3(0, 3.02, 0))
	# Stepped mansard/hipped diorama roof + chimney
	_box(c_root, Vector3(4.52, 0.42, 3.72), roof_m, Vector3(0, 3.28, 0))
	_box(c_root, Vector3(3.76, 0.42, 2.96), roof_m, Vector3(0, 3.68, 0))
	_box(c_root, Vector3(2.88, 0.36, 2.08), roof_m, Vector3(0, 4.04, 0))
	_box(c_root, Vector3(0.46, 0.85, 0.46), _mats.cot_roof_0, Vector3(1.15, 4.18, -0.55))
	for row_y in [1.05, 2.18]:
		for wx in [-1.18, 0.0, 1.18]:
			_box(c_root, Vector3(0.64, 0.72, 0.08), _cream_trim(), Vector3(float(wx), float(row_y), -1.72))
			_box(c_root, Vector3(0.48, 0.56, 0.10), _mats.cot_win, Vector3(float(wx), float(row_y), -1.73))

static func glass_bay(parent: Node3D, center: Vector3, yaw: float) -> void:
	var m := _wood_trim()
	var tr := Basis(Vector3.UP, yaw)
	for x in [-0.47, 0.0, 0.47]:
		_box(parent, Vector3(0.046, 1.13, 0.075), m, center + tr * Vector3(x, 0.565, 0), yaw)
	for y in [0.025, 1.12]:
		_box(parent, Vector3(0.98, 0.052, 0.075), m, center + Vector3(0, y, 0), yaw)
	var pane := Geo.quad(parent, Vector2(0.94, 1.06), _shader_mat("glass", GLASS), center + Vector3(0, .568, 0), yaw)
	pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func sconce(parent: Node3D, lights: Node3D, at: Vector3, room_type: String) -> SpotLight3D:
	var warm := true
	var long_fitting := clinical(room_type) and not (room_type in WOOD_FLOOR_ROOMS)
	_box(parent, Vector3(0.62 if long_fitting else 0.36, 0.095, 0.17), _brass() if not long_fitting else _metal(), at)
	_box(parent, Vector3(0.56 if long_fitting else 0.30, 0.024, 0.145), _emitter(warm), at + Vector3(0, -0.052, 0.015))
	var lamp := SpotLight3D.new()
	lamp.light_color = Color("#ffddb0")
	lamp.light_energy = 1.55 if long_fitting else 2.10
	lamp.light_specular = 0.22
	lamp.spot_range = 5.4 if long_fitting else 6.2
	lamp.spot_attenuation = 0.90
	lamp.spot_angle = 68.0
	lamp.spot_angle_attenuation = 1.15
	lamp.visible = false
	lights.add_child(lamp)
	lamp.position = at + Vector3(0, -0.081, 0.17)
	lamp.rotation_degrees.x = -69.0
	lamp.rotation_degrees.y = 180.0
	return lamp

static func room_sign(parent: Node3D, title: String, at: Vector3, accent: Color, width := 1.85, height := 0.24, yaw := 0.0) -> void:
	if not _mats.has("sign"): _mats.sign = Geo.mat(Color("#544335"), .68)
	var band_id := "sign_" + accent.to_html()
	if not _mats.has(band_id): _mats[band_id] = Geo.mat(accent, .53)
	var frame := Basis(Vector3.UP, yaw)
	_box(parent, Vector3(width + .04, height + .035, .036), _brass(), at - frame * Vector3(0, 0, .006), yaw)
	_box(parent, Vector3(width, height, .045), _mats.sign, at, yaw)
	_box(parent, Vector3(.078, height - .034, .006), _mats[band_id], at + frame * Vector3(-width * .5 + .075, 0, .025), yaw)
	if UIKit.font_800 == null: UIKit.theme()
	var l := Label3D.new()
	l.text = title
	l.font = UIKit.font_800
	l.font_size = 46
	var text_width := maxf(1.0, l.font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, l.font_size).x)
	l.pixel_size = minf(height / 52.0, (width - .26) / text_width)
	l.outline_size = 1
	l.modulate = Color("#fae6c8")
	l.position = at + frame * Vector3(.048, 0, .027)
	l.rotation.y = yaw
	parent.add_child(l)

# The name of a room on a plate that faces the camera. A sign on the wall was 8 pixels high from the working height and
# lay at a slant. The letters are one metre high here: WorldView._place_plates() scales the node to a size on the screen.
const PLATE := preload("res://shaders/room_plate.gdshader")
const SHORT_NAMES := {"gp": "Терапевт", "paygp": "Платный приём", "chief": "Главврач", "diag": "Сканер", "staffroom": "Отдых",
	"surgery": "Операционная", "research": "Исследования", "epidemiology": "Эпидемиология", "sync": "Синхронизация",
	"acoustics": "Акустика", "colors": "Возврат цвета", "intake": "Приёмное", "partner_transfer": "Перевод"}
static var _plate_quad: QuadMesh
static func room_plate(parent: Node3D, room_type: String, title: String, accent: Color, tier: int) -> Node3D:
	if UIKit.font_800 == null: UIKit.theme()
	if _plate_quad == null: _plate_quad = QuadMesh.new()
	var plate := Node3D.new()
	var l := Label3D.new()
	l.text = str(SHORT_NAMES.get(room_type, title))
	l.font = UIKit.font_800
	l.font_size = 40
	l.pixel_size = 1.0 / 40.0
	l.outline_size = 0
	l.modulate = Color("#fdeed3")
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.render_priority = 2
	var width := l.font.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.font_size).x / l.font_size
	var size := Vector2(width + 1.35, 1.55)
	l.offset = Vector2(.2, .02) * l.font_size
	var m := ShaderMaterial.new()
	m.shader = PLATE
	m.render_priority = 1
	m.set_shader_parameter("size", size)
	m.set_shader_parameter("fill", Color("#4a3a2d"))
	m.set_shader_parameter("rim", Color("#d9a942") if tier >= 2 else (Color("#c9d3d4") if tier == 1 else Color("#2c2119")))
	m.set_shader_parameter("band", accent)
	var back := MeshInstance3D.new()
	back.mesh = _plate_quad
	back.material_override = m
	back.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	back.custom_aabb = AABB(Vector3(-size.x, -size.x, -size.x) * .5, Vector3.ONE * size.x)
	plate.add_child(back)
	plate.add_child(l)
	plate.set_meta("size", size)
	parent.add_child(plate)
	return plate

static func entry_sign(parent: Node3D, at: Vector3, title := "Больница «Карачун»") -> void:
	var base := Node3D.new()
	base.position = at
	base.rotation.y = PI / 6.0
	parent.add_child(base)
	if not _mats.has("sign_plinth"): _mats.sign_plinth = Geo.mat(Color("#b59b7c"), .76)
	_box(base, Vector3(3.48, .16, .48), _mats.sign_plinth, Vector3(0, .08, 0))
	_box(base, Vector3(3.26, .65, .28), _wood_trim(), Vector3(0, .45, 0))
	room_sign(base, title, Vector3(0, .45, .136), circulation_color(), 3.24, .45)

static func _ensure_garden_mats() -> void:
	if _shrub != null: return
	_shrub = SphereMesh.new()
	_shrub.radius = 0.27
	_shrub.height = 0.46
	_shrub.radial_segments = 10
	_shrub.rings = 5
	_mats.planter_wall = Geo.mat(Color("#b57c58"), .78)
	_mats.planter_rim = Geo.mat(Color("#cbb292"), .74)
	_mats.planter_soil = Geo.mat(Color("#4d3b2c"), .95)
	_mats.leaf_dark = Geo.mat(Color("#4b6c43"), .86)
	_mats.leaf_light = Geo.mat(Color("#6f8d52"), .87)
	_mats.flw_gold = Geo.mat(Color("#e39d3b"), .72)
	_mats.flw_coral = Geo.mat(Color("#cf6b49"), .72)
	_mats.flw_cream = Geo.mat(Color("#ebd8b2"), .74)
	_mats.bench_wood = Geo.mat(Color("#a87446"), .68)
	_mats.bench_iron = Geo.mat(Color("#473d35"), .52, 0.35)

static func entry_planter(parent: Node3D, at: Vector3) -> void:
	_ensure_garden_mats()
	_box(parent, Vector3(.62, .22, 1.62), _mats.planter_wall, at + Vector3(0, .11, 0))
	_box(parent, Vector3(.68, .04, 1.68), _mats.planter_rim, at + Vector3(0, .23, 0))
	_box(parent, Vector3(.52, .015, 1.52), _mats.planter_soil, at + Vector3(0, .24, 0))
	var flw_mats := [_mats.flw_gold, _mats.flw_coral, _mats.flw_cream]
	for i in 5:
		var x := .09 if i % 2 == 0 else -.08
		var pos := at + Vector3(x, .32 + (i % 3) * .04, -.58 + i * .29)
		var leaf := Geo.mi(parent, _shrub, _mats.leaf_light if i % 2 == 0 else _mats.leaf_dark, pos, i * .63)
		leaf.scale = Vector3(.78, .82 + (i % 2) * .22, .72)
		var bl := Geo.sphere(parent, 0.065, flw_mats[i % 3], pos + Vector3(0.06, 0.17, 0.05), 0.85)
		bl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func window_flowerbox(parent: Node3D, at: Vector3, yaw := 0.0) -> void:
	_ensure_garden_mats()
	var tr := Basis(Vector3.UP, yaw)
	_box(parent, Vector3(0.76, 0.14, 0.18), _mats.planter_wall, at, yaw)
	_box(parent, Vector3(0.80, 0.03, 0.21), _mats.planter_rim, at + Vector3(0, 0.075, 0), yaw)
	var flw_mats := [_mats.flw_gold, _mats.flw_coral, _mats.flw_cream]
	for i in 3:
		var off := tr * Vector3(-0.23 + i * 0.23, 0.13, 0.0)
		var sh := Geo.mi(parent, _shrub, _mats.leaf_light if i % 2 == 0 else _mats.leaf_dark, at + off, yaw)
		sh.scale = Vector3(0.42, 0.38, 0.36)
		sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var bl := Geo.sphere(parent, 0.048, flw_mats[i % 3], at + off + Vector3(0, 0.09, 0), 0.85)
		bl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func park_bench(parent: Node3D, at: Vector3, yaw := 0.0) -> void:
	_ensure_garden_mats()
	var root_b := Node3D.new()
	root_b.position = at
	root_b.rotation.y = yaw
	parent.add_child(root_b)
	for sx in [-0.58, 0.58]:
		_box(root_b, Vector3(0.06, 0.42, 0.46), _mats.bench_iron, Vector3(sx, 0.21, 0))
		_box(root_b, Vector3(0.06, 0.36, 0.06), _mats.bench_iron, Vector3(sx, 0.56, -0.20))
		_box(root_b, Vector3(0.07, 0.04, 0.48), _mats.bench_wood, Vector3(sx, 0.56, 0.0))
	for si in 3:
		_box(root_b, Vector3(1.32, 0.038, 0.12), _mats.bench_wood, Vector3(0, 0.43, -0.13 + si * 0.14))
	for bi in 2:
		_box(root_b, Vector3(1.32, 0.11, 0.036), _mats.bench_wood, Vector3(0, 0.60 + bi * 0.14, -0.21))

static func refinish(instance: Node3D, key: String) -> void:
	var palette = PALETTES.get(key)
	for node in instance.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.has_meta("part") or mi.mesh == null: continue
		for i in mi.mesh.get_surface_count():
			var source := mi.mesh.surface_get_material(i) as StandardMaterial3D
			if source == null: continue
			var hex := source.albedo_color.to_html(false)
			if palette != null and palette.has(hex):
				var material_key := "%s:%s:%s" % [key, hex, source.get_instance_id()]
				if not _mats.has(material_key):
					var next := source.duplicate() as StandardMaterial3D
					next.albedo_color = Color(Color(str(palette[hex])), source.albedo_color.a)
					next.roughness = maxf(next.roughness, 0.66)
					_mats[material_key] = next
				mi.set_surface_override_material(i, _mats[material_key])
			else:
				var c0 := source.albedo_color
				var is_stark_white := c0.v > 0.68 and c0.s < 0.24
				var is_cool_grey := c0.v > 0.45 and c0.s < 0.32 and c0.b > c0.r * 1.03
				var is_vivid := c0.s > 0.65 or c0.v > 0.86 or source.emission_enabled
				if is_stark_white or is_cool_grey or is_vivid:
					var warm_key := "warm:%s:%s" % [hex, source.get_instance_id()]
					if not _mats.has(warm_key):
						var softened := source.duplicate() as StandardMaterial3D
						var c := softened.albedo_color
						if is_stark_white:
							var ivory := Color("#d4c0a1") if c.v > 0.80 else Color("#c2af92")
							c = c.lerp(ivory, 0.80)
							c.v = minf(c.v, 0.79)
						elif is_cool_grey:
							c = c.lerp(Color("#a3927a"), 0.52)
						else:
							c = c.lerp(Color("#dfc8a8"), 0.18)
							c.s = minf(c.s, 0.58)
							c.v = clampf(c.v * 0.90, 0.18, 0.80)
						softened.albedo_color = Color(c.r, c.g, c.b, c0.a)
						softened.roughness = maxf(softened.roughness, 0.62)
						if softened.emission_enabled:
							softened.emission = softened.emission.lerp(Color("#ffd9a0"), 0.35)
							softened.emission_energy_multiplier = minf(softened.emission_energy_multiplier, 0.38)
						_mats[warm_key] = softened
					mi.set_surface_override_material(i, _mats[warm_key])

static func park_tree(parent: Node3D, at: Vector3, scale_k := 1.0, variant := 0) -> void:
	if not _mats.has("tree_trunk"):
		_mats.tree_trunk = Geo.mat(Color("#6b4a31"), 0.90)
		_mats.tree_c0 = Geo.mat(Color("#366d34"), 0.84)
		_mats.tree_c1 = Geo.mat(Color("#47803c"), 0.84)
		_mats.tree_c2 = Geo.mat(Color("#5b9444"), 0.84)
		_mats.lamp_post = Geo.mat(Color("#473b31"), 0.48, 0.40)
		var bulb := Geo.mat(Color("#ffebc2"), 0.28)
		bulb.emission_enabled = true
		bulb.emission = Color("#ffc878")
		bulb.emission_energy_multiplier = 0.78
		_mats.lamp_bulb = bulb
	var root_n := Node3D.new()
	root_n.position = at
	root_n.scale = Vector3.ONE * scale_k
	parent.add_child(root_n)
	var trunk := Geo.cyl(root_n, 0.12, 0.18, 1.10, _mats.tree_trunk, Vector3(0, 0.55, 0), 8)
	trunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var mats_c := [_mats.tree_c0, _mats.tree_c1, _mats.tree_c2]
	if variant % 2 == 0:
		# Sculpted Two Point-style tiered conical park tree (casts crisp iconic diorama shadows!)
		var tiers := [
			[0.18, 0.86, 1.15, 1.38, 0],
			[0.12, 0.70, 1.02, 2.02, 1],
			[0.04, 0.50, 0.88, 2.58, 2],
		]
		for tr in tiers:
			var cone := Geo.cyl(root_n, float(tr[0]), float(tr[1]), float(tr[2]), mats_c[(int(tr[4]) + variant) % 3], Vector3(0, float(tr[3]), 0), 12)
			cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	else:
		var puffs := [
			[Vector3(0, 1.56, 0), Vector3(1.22, 1.12, 1.22), 0],
			[Vector3(0.36, 1.34, 0.22), Vector3(0.86, 0.82, 0.86), 1],
			[Vector3(-0.34, 1.38, -0.20), Vector3(0.90, 0.84, 0.90), 2],
			[Vector3(0.06, 1.96, -0.08), Vector3(0.80, 0.76, 0.80), 1],
		]
		for pf in puffs:
			var sp := Geo.sphere(root_n, 0.58, mats_c[(int(pf[2]) + variant) % 3], pf[0], 1.0)
			sp.scale = pf[1]
			sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

static func street_lamp(parent: Node3D, at: Vector3) -> void:
	if not _mats.has("lamp_post"):
		park_tree(parent, Vector3(0, -999, 0), 0.01, 0)
	var base := Geo.cyl(parent, 0.11, 0.15, 0.24, _mats.lamp_post, at + Vector3(0, 0.12, 0), 10)
	base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pole := Geo.cyl(parent, 0.045, 0.068, 2.35, _mats.lamp_post, at + Vector3(0, 1.24, 0), 8)
	pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var cap_ring := Geo.cyl(parent, 0.21, 0.08, 0.07, _brass(), at + Vector3(0, 2.58, 0), 10)
	cap_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var globe := Geo.sphere(parent, 0.16, _mats.lamp_bulb, at + Vector3(0, 2.45, 0), 1.05)
	globe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func contact_finish() -> Material:
	return _shader_mat("contact", CONTACT)
