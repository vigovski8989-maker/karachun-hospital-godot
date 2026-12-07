class_name PatientPortraitBox
extends PanelContainer

# Studio 3D portrait widget for the selected patient card:
# shows the exact patient (face, build, outfit, and live disease symptom BEFORE treatment,
# or healthy cured look AFTER treatment), rendered once into a tiny SubViewport (0 ms steady cost).

var vp: SubViewport = null
var _frames_left: int = 3
var _view: WorldView = null
var _patient: Dictionary = {}
var _box_sz: Vector2 = Vector2(86, 98)
var _healed: bool = false
var _is_vip: bool = false

func _init(view: WorldView, patient: Dictionary, compact := false) -> void:
	_view = view
	_patient = patient
	_healed = bool(patient.get("healed", false))
	_is_vip = bool(patient.get("vip", false))
	_box_sz = Vector2(72, 82) if compact else Vector2(86, 98)
	var border_col: Color = Color("#7ec4a8") if _healed else (Color("#d9b45b") if _is_vip else UIKit.LINE)
	add_theme_stylebox_override("panel", UIKit.box(Color("#fbfaf5"), 10, 3, 3, border_col))
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_meta("patient_portrait", true)
	set_meta("patient_healed", _healed)
	set_meta("patient_dis", "" if _healed else str(patient.get("dis", "")))

	if DisplayServer.get_name() == "headless" or view == null:
		var placeholder := ColorRect.new()
		placeholder.custom_minimum_size = _box_sz
		placeholder.color = Color("#d8eee5") if _healed else Color("#dce6ea")
		placeholder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(placeholder)
		set_process(false)

func _ready() -> void:
	if DisplayServer.get_name() == "headless" or _view == null:
		return
	var svc := SubViewportContainer.new()
	svc.custom_minimum_size = _box_sz
	svc.stretch = true
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(svc)

	vp = SubViewport.new()
	vp.size = Vector2i(int(_box_sz.x * 2.0), int(_box_sz.y * 2.0))
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	svc.add_child(vp)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#cfe8de") if _healed else (Color("#ebe2cb") if _is_vip else Color("#d2dfe5"))
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#fff8f0")
	env.ambient_light_energy = 0.64
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)

	var key := DirectionalLight3D.new()
	key.light_color = Color("#fff4e4")
	key.light_energy = 1.06
	key.rotation_degrees = Vector3(-22, 28, 0)
	vp.add_child(key)

	var fill := DirectionalLight3D.new()
	fill.light_color = Color("#d8e8f8")
	fill.light_energy = 0.48
	fill.rotation_degrees = Vector3(-10, -140, 0)
	vp.add_child(fill)

	var rim := DirectionalLight3D.new()
	rim.light_color = Color("#fff9ee")
	rim.light_energy = 0.30
	rim.rotation_degrees = Vector3(-26, 165, 0)
	vp.add_child(rim)

	var puppet: CharPuppet = _view.make_portrait_puppet(_patient, vp)
	puppet.rotation.y = 0.11 if int(_patient.get("id", 0)) % 2 == 0 else -0.11
	puppet.play("Idle_Loop", 1.0, 0.0)
	puppet.ap.advance(0.22)
	DisCue.pose(puppet)
	puppet._narrow_legs()
	if puppet.badge:
		puppet.badge.visible = false

	var cam := Camera3D.new()
	cam.fov = 22.2
	vp.add_child(cam)

	var head_y: float = puppet.head_world().y
	var is_big: bool = (not _healed) and str(_patient.get("dis", "")) in ["balloonhead", "cloudhead", "statichair", "flathead"]
	var dist_z: float = 2.18 if is_big else 1.56
	var focus_y: float = head_y + (0.045 if is_big else -0.015)
	cam.look_at_from_position(Vector3(0.0, focus_y + 0.030, dist_z), Vector3(0.0, focus_y - 0.018, 0.0), Vector3.UP)

func _process(_delta: float) -> void:
	if vp == null:
		set_process(false)
		return
	_frames_left -= 1
	if _frames_left <= 0:
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		set_process(false)
