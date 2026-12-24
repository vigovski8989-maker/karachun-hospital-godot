# Isometric orthographic camera: drag pans, pinch / wheel zooms, short press = tap. Emits world-independent screen events.
class_name IsoCam
extends Camera3D

signal tapped(pos: Vector2)
signal dragged(pos: Vector2)
signal drag_started(pos: Vector2)
signal drag_ended(pos: Vector2)
signal quarter_changed(q: int)

const BASE_DIR := Vector3(1.0, 1.76, 1.0)
const DIORAMA_FOV := 22.0
var focus = Vector3(10, 0, 10)
var zoom = 24.0
var dir = BASE_DIR.normalized()
var cam_dist: float = 60.0
var custom_dir := false
var pitch_offset_deg: float = 0.0
var quarter: int = 0
var _cur_yaw: float = 0.0
var _target_yaw: float = 0.0
var map_size = Vector2(40, 28)
var touches = {}
var pinch_d = 0.0
var min_zoom = 6.0
var max_zoom = 92.0
var press_pos = Vector2.ZERO
var moved = false
var pressing = false
var ghost_drag = false
var hud
var drag_start_cb: Callable
var shake_t = 0.0

func _ready() -> void:
	projection = PROJECTION_PERSPECTIVE
	fov = DIORAMA_FOV
	# portrait phones & desktop widescreen: keep horizontal world span proportional to zoom
	keep_aspect = Camera3D.KEEP_WIDTH
	near = 2.0
	far = 450.0
	apply()

func get_focus() -> Vector3: return focus

func max_allowed_zoom() -> float:
	return maxf(max_zoom, (map_size.x + map_size.y) * 1.30 + 18.0)

func _update_dir_for_altitude() -> void:
	if custom_dir: return
	# Smoothly steepen pitch from ~48 deg close-up to ~62 deg high above the hospital roof!
	var high_t := clampf((zoom - 16.0) / 42.0, 0.0, 1.0)
	var pitch_deg := clampf(lerpf(48.0, 62.0, high_t) + pitch_offset_deg, 36.0, 74.0)
	var pr := deg_to_rad(pitch_deg)
	var base_h := Vector3(1.0, 0.0, 1.0).normalized().rotated(Vector3.UP, _cur_yaw)
	dir = (base_h * cos(pr) + Vector3.UP * sin(pr)).normalized()

func apply() -> void:
	zoom = clampf(zoom, min_zoom, max_allowed_zoom())
	var pan_pad := lerpf(3.0, 14.0, clampf((zoom - 18.0) / 40.0, 0.0, 1.0))
	focus.x = clampf(focus.x, -pan_pad, map_size.x + pan_pad)
	focus.z = clampf(focus.z, -pan_pad, map_size.y + pan_pad)
	_update_dir_for_altitude()
	size = zoom
	var sh = Vector3.ZERO
	if shake_t > 0:
		var t = Time.get_ticks_msec() / 1000.0
		sh = Vector3(sin(t * 33.0), 0, cos(t * 43.0)) * 0.12 * shake_t
	var dist := 60.0
	if projection == PROJECTION_PERSPECTIVE:
		dist = (zoom * 0.5) / maxf(0.05, tan(deg_to_rad(fov * 0.5)))
		near = clampf(dist - zoom * 1.45, 1.2, 80.0)
		far = dist + maxf(260.0, zoom * 3.4)
	cam_dist = dist
	global_position = focus + sh + dir * dist
	look_at(focus + sh, Vector3.UP)

func shake(t: float) -> void: shake_t = maxf(shake_t, t)

func rotate_step(step := 1) -> int:
	quarter = posmod(quarter + step, 4)
	_target_yaw += float(step) * (PI * 0.5)
	quarter_changed.emit(quarter)
	return quarter

func _process(delta: float) -> void:
	var dirty := false
	if absf(_target_yaw - _cur_yaw) > 0.001:
		_cur_yaw = lerpf(_cur_yaw, _target_yaw, minf(1.0, delta * 9.0))
		if absf(_target_yaw - _cur_yaw) <= 0.002:
			_cur_yaw = _target_yaw
		_update_dir_for_altitude()
		dirty = true
	if shake_t > 0:
		shake_t = maxf(0, shake_t - delta)
		dirty = true
	if dirty:
		apply()

func _pan(rel: Vector2) -> void:
	var vp = get_viewport().get_visible_rect().size
	var wpp = size / vp.x
	var right = global_transform.basis.x
	var fwd = Vector3(-dir.x, 0, -dir.z).normalized()
	var pitch_k = 1.0 / dir.y * dir.length() if false else 1.0 / sin(asin(dir.y))
	focus -= right * rel.x * wpp + fwd * (-rel.y) * wpp * pitch_k
	apply()

# Moves the view so that this point of the ground is seen at this place of the screen.
func place(point: Vector3, at: Vector2) -> void:
	focus = point
	apply()
	for i in 2: _pan(at - unproject_position(point))   # the second pass takes away what perspective left

func _blocked(pos: Vector2) -> bool:
	return hud != null and hud.is_blocking(pos)

func _press(pos: Vector2) -> void:
	pressing = true
	moved = false
	press_pos = pos
	ghost_drag = drag_start_cb.is_valid() and drag_start_cb.call(pos)

func _move(pos: Vector2, rel: Vector2) -> void:
	if not pressing: return
	if not moved and pos.distance_to(press_pos) > 10.0: moved = true
	if not moved: return
	if ghost_drag: dragged.emit(pos)
	else: _pan(rel)

func _release(pos: Vector2) -> void:
	if pressing and not moved: tapped.emit(pos)
	elif pressing and moved and ghost_drag: drag_ended.emit(pos)
	pressing = false
	ghost_drag = false

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed:
			if _blocked(e.position): return
			touches[e.index] = e.position
			if touches.size() == 1: _press(e.position)
			else:
				pressing = false
				var k = touches.keys()
				pinch_d = touches[k[0]].distance_to(touches[k[1]])
		else:
			if touches.has(e.index):
				touches.erase(e.index)
				if touches.is_empty(): _release(e.position)
	elif e is InputEventScreenDrag:
		if not touches.has(e.index): return
		touches[e.index] = e.position
		if touches.size() == 1:
			_move(e.position, e.relative)
		elif touches.size() >= 2:
			var k = touches.keys()
			var d: float = touches[k[0]].distance_to(touches[k[1]])
			if pinch_d > 1.0 and d > 1.0:
				zoom = clampf(zoom * pinch_d / d, min_zoom, max_allowed_zoom())
			pinch_d = d
			apply()
	elif e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				if _blocked(e.position): return
				_press(e.position)
			else: _release(e.position)
		elif e.pressed and e.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = clampf(zoom * 0.88, min_zoom, max_allowed_zoom()); apply()
		elif e.pressed and e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = clampf(zoom * 1.13, min_zoom, max_allowed_zoom()); apply()
	elif e is InputEventMouseMotion:
		if e.button_mask & MOUSE_BUTTON_MASK_LEFT: _move(e.position, e.relative)
		elif e.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE): _pan(e.relative)
	elif e is InputEventMagnifyGesture:
		zoom = clampf(zoom / e.factor, min_zoom, max_allowed_zoom()); apply()
	elif e is InputEventPanGesture:
		_pan(-e.delta * 8.0)
