extends PanelContainer
class_name PerfOverlay
# On-screen measurements for phone testing (Menu > Settings > "Замеры на экране", or --perf for one launch).
# Line 1-4: the last second. Line 5: settings that explain the numbers. Lines 6-7: the session since the overlay
# was switched on, a level was started or the plate was tapped (tap = start counting again). Session counters
# only run while a level is being played, so the level picker and loading do not count.
# FPS per minute shows a slow drop when the phone heats up and throttles.

var game: Node
var _label: Label
var _refresh := 0.0

# the last second
var _w_time := 0.0
var _w_frames := 0
var _w_max := 0.0
var _w_proc := 0.0   # game logic of the frame: every _process callback (GameMain.t_logic_us, main thread)
var _w_rcpu := 0.0   # render CPU (can run on its own thread, so it does not add up with _w_proc)
var _w_gpu := 0.0
var _w_sim := 0.0
var _w_view := 0.0
var _last := {}

# the session
var _s_time := 0.0
var _s_frames := 0
var _s_over33 := 0
var _s_over50 := 0
var _s_worst := 0.0
var _hist := PackedInt32Array()   # frame time in 1 ms buckets, 0..199 ms (199 = longer)
var _minute_t := 0.0
var _minute_frames := 0
var _minutes := PackedFloat32Array()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", UIKit.box(Color(0.06, 0.07, 0.08, 0.72), 8, 8, 6))
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 13)
	_label.add_theme_color_override("font_color", Color("#f4f1ea"))
	_label.add_theme_constant_override("line_spacing", -1)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)
	gui_input.connect(_on_input)
	reset_session()

func _on_input(e: InputEvent) -> void:
	if (e is InputEventMouseButton or e is InputEventScreenTouch) and e.pressed:
		reset_session()
		accept_event()

func reset_session() -> void:
	_s_time = 0.0; _s_frames = 0; _s_over33 = 0; _s_over50 = 0; _s_worst = 0.0
	_hist.resize(200); _hist.fill(0)
	_minute_t = 0.0; _minute_frames = 0
	_minutes.clear()

func _process(delta: float) -> void:
	var ms := delta * 1000.0
	_w_time += delta; _w_frames += 1
	_w_max = maxf(_w_max, ms)
	_w_proc += float(game.t_logic_us) / 1000.0
	var vrid := get_viewport().get_viewport_rid()
	_w_rcpu += RenderingServer.viewport_get_measured_render_time_cpu(vrid)
	_w_gpu += game._frame_gpu_ms()
	_w_sim += float(game.t_sim_us) / 1000.0
	_w_view += float(game.t_view_us) / 1000.0
	if (game.in_game or game.auto_play) and not game.sim.S.is_empty():
		_s_time += delta; _s_frames += 1
		if ms > 33.4: _s_over33 += 1
		if ms > 50.0: _s_over50 += 1
		_s_worst = maxf(_s_worst, ms)
		_hist[mini(int(ms), 199)] += 1
		_minute_t += delta; _minute_frames += 1
		if _minute_t >= 60.0:
			_minutes.append(float(_minute_frames) / _minute_t)
			_minute_t = 0.0; _minute_frames = 0
	if _w_time >= 1.0:
		var n := float(_w_frames)
		_last = {"fps": n / _w_time, "frame": _w_time * 1000.0 / n, "max": _w_max, "proc": _w_proc / n, "rcpu": _w_rcpu / n, "gpu": _w_gpu / n,
			"sim": _w_sim / n, "view": _w_view / n}
		_w_time = 0.0; _w_frames = 0; _w_max = 0.0; _w_proc = 0.0; _w_rcpu = 0.0; _w_gpu = 0.0; _w_sim = 0.0; _w_view = 0.0
	_refresh -= delta
	if _refresh <= 0.0:
		_refresh = 0.5
		_place()
		_label.text = _text()

func _p95() -> float:
	var want := int(ceil(_s_frames * 0.95))
	var acc := 0
	for i in _hist.size():
		acc += _hist[i]
		if acc >= want: return float(i + 1)
	return 200.0

func _text() -> String:
	var lines := PackedStringArray()
	if _last.is_empty():
		lines.append("замеры: первая секунда…")
	else:
		lines.append("FPS %d · кадр %.1f мс · макс %d" % [roundi(_last.fps), _last.frame, roundi(_last.max)])
		var gpu: String = ("%.1f" % _last.gpu) if _last.gpu > 0.0 else "н/д"
		lines.append("логика %.1f (мир %.1f · вид %.1f) мс" % [_last.proc, _last.sim, _last.view])
		lines.append("рендер ЦП %.1f · ГП %s мс" % [_last.rcpu, gpu])
	var draws := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var tris := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	var ram := OS.get_static_memory_usage() / 1048576     # release builds do not count it
	var vram := int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1048576
	lines.append("вызовы %d · треуг. %dк · ОЗУ %s · видео %d МБ" % [draws, tris / 1000, str(ram) if ram > 0 else "н/д", vram])
	var vp := get_viewport()
	var px := Vector2i(vp.get_visible_rect().size * vp.get_final_transform().get_scale()) if vp else Vector2i.ZERO
	var people: int = game.view.puppets.size() if game.view else 0
	var gfx_txt: String = str(game.gfx) + ("" if game.gfx_user else " авто") + (" · упор в ЦП" if game.adaptive_quality.cpu_bound else "")
	lines.append("%s · %d×%d ×%.2f · лимит %d · ×%d · люди %d%s" % [gfx_txt, px.x, px.y, vp.scaling_3d_scale if vp else 1.0,
		Engine.max_fps, int(game.sim.speed), people, " · ровный шаг" if SimClock.fixed else ""])
	if _s_frames > 0:
		var mins := int(_s_time) / 60
		var secs := int(_s_time) % 60
		lines.append("сессия %d:%02d · ср. %.0f FPS · 95%% кадров ≤ %d мс" % [mins, secs, _s_frames / maxf(_s_time, 0.001), roundi(_p95())])
		var trend := ""
		var from := maxi(0, _minutes.size() - 8)
		for i in range(from, _minutes.size()): trend += " %d" % roundi(_minutes[i])
		lines.append("рывки >33 мс: %d · >50: %d · худший %d мс%s" % [_s_over33, _s_over50, roundi(_s_worst),
			("\nFPS по минутам:" + trend) if trend != "" else ""])
	else:
		lines.append("сессия: считается во время игры · нажмите, чтобы сбросить")
	return "\n".join(lines)

# over the map on the left, at 40 % of the height: the space under the top bar belongs to tutorial hints and
# notices, the space above the bottom bar to toasts
func _place() -> void:
	var hud: Control = get_parent()
	size = get_combined_minimum_size()
	position = Vector2(8.0, clampf(hud.size.y * 0.40, hud.safe_top + 8.0, maxf(hud.safe_top + 8.0, hud.size.y - size.y - 140.0)))
