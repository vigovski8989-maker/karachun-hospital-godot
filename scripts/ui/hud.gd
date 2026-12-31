# Game HUD, management panels and campaign menus.
class_name Hud
extends Control

const NoticeToast = preload("res://scripts/ui/notice_toast.gd")
const ROOM_IMAGES := "res://assets/ui/rooms/"

var game   # GameMain
var sim
var top_money: Label
var top_rep: Label
var top_date: Label
var top_cured: Label
var top_name: Label
var top_context: Label
var contract_button: Button
var inbox_button: Button
var inbox_tool_btn: Button
var inbox_count_lbl: Label
var top_mark: PanelContainer
var compact_attention: Button
var attention_button: Button
var heatmap_btn: Button
var overview_btn: Button
var rot_btn: Button
var undo_btn: Button
var build_undo_btn: Button
var _inbox_modal_open := false
var _room_guide_open := false
var _guide_resume_speed := 0
var _inbox_fullscreen := false
var chips_box: HFlowContainer
var speed_btns = {}
var msg_box: VBoxContainer
var build_bar: PanelContainer
var build_vb: VBoxContainer
var top_pc: PanelContainer
var goals_pc: PanelContainer
var goals_star_lbl: Label
var safe_top := 0.0
var safe_bot := 0.0
var panel: PanelContainer
var panel_vb: VBoxContainer
var panel_scroll: ScrollContainer
var panel_title: Label
var panel_fold: Button
var modal_scroll: ScrollContainer
var nav_buttons := {}
var modal_bg: ColorRect
var modal_vb: VBoxContainer
var modal_panel: PanelContainer
var tut_lbl: Label
var tut_box: PanelContainer
var tutorial_arrow: PanelContainer
const TUTORIAL_NAV := ["rooms", "hire", "rooms", "hire", "rooms", "hire", "items"]
var bar: HBoxContainer
var menu_section := "game"
var panel_kind = ""
var panel_arg = null
var patient_details_id := -1
var patient_details_open := false
var refresh_t = 0.0
var shown_msgs = 0
var journal_start := 0
var ghost_info: Label
var ghost_budget: Label
var ghost_hint: Label
var ghost_warning: Label
var ghost_ok: Button
var item_rot_btn: Button
var hud_t = 0.0
var bottom_pc: PanelContainer
var _last_chips = ""
var _pending_notice: Dictionary = {}
var _pending_fines: Array[Dictionary] = []
var _notice_history: Dictionary = {}
var _notice_clock := 0.0
var _inbox_skin := ""
var _inbox_tool_skin := ""
var _last_speed := -1.0
var _last_heatmap := "uninitialized"
const QUEUE_MARKERS := 4
const ADVICE_DELAY := 12.0
var _advice_in := 0.0
var _queue_buttons: Array[Button] = []
var _queue_alerts: Array[Dictionary] = []
var _queue_refresh := 0.0
var _queue_lift := {}     # room id -> how far its marker is raised over the marks of the people waiting there, pixels

func _ready() -> void:
	theme = UIKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in QUEUE_MARKERS:
		var marker := btn("", func(): _focus_queue(i), "badge")
		marker.custom_minimum_size = Vector2(0, 44)
		marker.add_theme_font_size_override("font_size", 15)
		marker.clip_text = true
		marker.focus_mode = Control.FOCUS_NONE
		marker.hide()
		add_child(marker)
		_queue_buttons.append(marker)
	_build_top()
	_build_goals_dock()
	_build_msgs()
	_build_tut()
	_build_bottom()
	_build_buildbar()
	_build_panel()
	move_child(msg_box, get_child_count() - 1)
	_build_modal()
	get_viewport().size_changed.connect(apply_interface_scale)
	apply_interface_scale()

# ---------- layout ----------
func _build_top() -> void:
	top_pc = PanelContainer.new()
	top_pc.add_theme_stylebox_override("panel", UIKit.bar_style())
	top_pc.set_anchors_preset(Control.PRESET_TOP_LEFT)
	top_pc.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(top_pc)
	top_pc.resized.connect(func(): call_deferred("_position_notices"))
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 6)
	top_pc.add_child(content)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	content.add_child(header)
	var mark := PanelContainer.new()
	top_mark = mark
	mark.add_theme_stylebox_override("panel", UIKit.box(UIKit.ACCENT, 9, 6, 6))
	var cross := UIKit.Icon.new("cross", Color.WHITE, 19)
	mark.add_child(cross)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(mark)
	var heading := VBoxContainer.new()
	heading.add_theme_constant_override("separation", -2)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_name = UIKit.label("Карачун", 19, UIKit.TEXT, true)
	top_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	top_context = UIKit.label("", 13, UIKit.MUTED)
	top_context.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	heading.add_child(top_name)
	heading.add_child(top_context)
	header.add_child(heading)

	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", 2)
	header.add_child(controls)
	for speed in [0, 1, 2, 4]:
		var value: int = speed
		var title := "Пауза" if value == 0 else ("Скорость ×%d" % value)
		var b := _tool(title, "pause" if value == 0 else ("play" if value == 1 else ""), func(): game.set_speed(value))
		if value > 1: b.text = "%d×" % value
		controls.add_child(b)
		speed_btns[value] = b
	var divider := VSeparator.new()
	divider.add_theme_stylebox_override("separator", UIKit.box(UIKit.LINE, 1, 0, 0))
	controls.add_child(divider)
	heatmap_btn = _tool("Тепловая карта", "layers", func():
		if game.view:
			var mode: String = game.view.cycle_heatmap()
			sim.msg("Тепловая карта · " + WorldView.HEATMAP_TITLES.get(mode, "Выкл"))
			_hud())
	controls.add_child(heatmap_btn)
	inbox_tool_btn = _tool("Входящие письма и задачи больницы (I / M)", "letter", func(): show_inbox())
	inbox_count_lbl = UIKit.label("", 11, UIKit.ACCENT, true)
	inbox_count_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inbox_count_lbl.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	inbox_count_lbl.offset_left = -16.0
	inbox_count_lbl.offset_top = 1.0
	inbox_tool_btn.add_child(inbox_count_lbl)
	controls.add_child(inbox_tool_btn)
	overview_btn = _tool("Поднять камеру над всей больницей (V / Z / Колесо мыши)", "overview", func(): game.toggle_high_cam())
	controls.add_child(overview_btn)
	undo_btn = _tool("Отменить последнее действие (Ctrl+Z)", "undo", func(): game.undo_last_action())
	undo_btn.disabled = true
	controls.add_child(undo_btn)
	rot_btn = _tool("Повернуть камеру на 90° (Q / E)", "camera", func(): game.rotate_cam(1))
	controls.add_child(rot_btn)

	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 5)
	content.add_child(stats)
	top_money = _stat(stats, "Баланс")
	top_rep = _stat(stats, "Репутация")
	top_date = _stat(stats, "День / мес")

func _build_goals_dock() -> void:
	goals_pc = PanelContainer.new()
	goals_pc.add_theme_stylebox_override("panel", UIKit.bar_style())
	goals_pc.set_anchors_preset(Control.PRESET_TOP_LEFT)
	goals_pc.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(goals_pc)
	goals_pc.resized.connect(func(): call_deferred("_fit"))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	goals_pc.add_child(vb)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	vb.add_child(head)
	var badge := PanelContainer.new()
	badge.add_theme_stylebox_override("panel", UIKit.box(UIKit.WARNING_SOFT, 8, 7, 4, Color("#e6ce9e")))
	goals_star_lbl = UIKit.label("★ Цели", 15, UIKit.WARNING, true)
	badge.add_child(goals_star_lbl)
	head.add_child(badge)
	var cured_wrap := HBoxContainer.new()
	cured_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cured_wrap.alignment = BoxContainer.ALIGNMENT_END
	cured_wrap.add_theme_constant_override("separation", 6)
	cured_wrap.add_child(UIKit.label("Вылечено:", 14, UIKit.MUTED))
	top_cured = UIKit.label("0", 18, UIKit.TEXT, true)
	cured_wrap.add_child(top_cured)
	head.add_child(cured_wrap)
	compact_attention = btn("Сводка", show_attention, "teal")
	compact_attention.hide()
	head.add_child(compact_attention)

	chips_box = HFlowContainer.new()
	chips_box.add_theme_constant_override("h_separation", 5)
	chips_box.add_theme_constant_override("v_separation", 5)
	chips_box.hide()
	vb.add_child(chips_box)
	inbox_button = btn("", func(): show_inbox(), "teal")
	inbox_button.custom_minimum_size.y = 38
	inbox_button.clip_text = true
	inbox_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	inbox_button.hide()
	vb.add_child(inbox_button)
	contract_button = btn("", func():
		if panel.visible and panel_kind == "goals": close_panel()
		else: show_goals(), "teal")
	contract_button.custom_minimum_size.y = 38
	contract_button.clip_text = true
	contract_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	contract_button.hide()
	vb.add_child(contract_button)
	attention_button = btn("", show_attention, "red")
	attention_button.custom_minimum_size.y = 38
	attention_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	attention_button.hide()
	vb.add_child(attention_button)

func _tool(title: String, glyph: String, action: Callable) -> Button:
	var b := btn("", action, "tool")
	b.custom_minimum_size = Vector2(43, 46)
	b.tooltip_text = title
	if glyph != "":
		var icon := UIKit.Icon.new(glyph, UIKit.ACCENT, 21)
		icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		b.add_child(icon)
	return b

func _stat(parent: HBoxContainer, title: String) -> Label:
	var tile := PanelContainer.new()
	tile.add_theme_stylebox_override("panel", UIKit.box(UIKit.FIELD, 10, 9, 5))
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.custom_minimum_size.x = 97
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", -1)
	stack.add_child(UIKit.label(title, 14, UIKit.MUTED))
	var value := UIKit.label("—", 22, UIKit.TEXT, true)
	value.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	stack.add_child(value)
	tile.add_child(stack)
	parent.add_child(tile)
	return value

func _build_msgs() -> void:
	msg_box = VBoxContainer.new()
	msg_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(msg_box)
	msg_box.resized.connect(func(): call_deferred("_position_notices"))

func _compact_hud() -> bool:
	return size.x < 730.0

func _build_tut() -> void:
	tut_box = PanelContainer.new()
	tut_box.add_theme_stylebox_override("panel", UIKit.box(UIKit.WARNING_SOFT, 12, 12, 8, Color("#e8d3b1")))
	tut_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	tut_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	tut_box.add_child(line)
	var icon := UIKit.Icon.new("goals", UIKit.WARNING, 22)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(icon)
	tut_lbl = UIKit.label("", 17, UIKit.TEXT, true)
	tut_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.add_child(tut_lbl)
	tut_box.hide()
	add_child(tut_box)
	tut_box.resized.connect(func(): call_deferred("_position_notices"))
	tut_box.visibility_changed.connect(func(): call_deferred("_position_notices"))
	tutorial_arrow = PanelContainer.new()
	tutorial_arrow.add_theme_stylebox_override("panel", UIKit.box(UIKit.ACCENT, 9, 6, 1))
	tutorial_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tutorial_arrow.add_child(UIKit.label("▾", 20, Color.WHITE, true))
	tutorial_arrow.hide()
	add_child(tutorial_arrow)

func _build_bottom() -> void:
	bottom_pc = PanelContainer.new()
	bottom_pc.add_theme_stylebox_override("panel", UIKit.bar_style())
	bottom_pc.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_pc.resized.connect(func(): call_deferred("_fit"))
	bottom_pc.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom_pc.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bottom_pc)
	bar = HBoxContainer.new()
	bar.add_theme_constant_override("separation", 4)
	bottom_pc.add_child(bar)
	for entry in [
		["Кабинеты", show_rooms, "rooms"], ["Предметы", show_items, "items"],
		["Нанять", show_hire, "hire"], ["Персонал", show_staff, "staff"],
		["Цели", show_goals, "goals"], ["Меню", show_menu, "menu"],
	]:
		var action: Callable = entry[1]
		var key: String = entry[2]
		var b := btn("", func():
			if panel.visible and panel_kind == key: close_panel()
			else: action.call(), "nav")
		b.tooltip_text = entry[0]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 58)
		var content := VBoxContainer.new()
		content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		content.alignment = BoxContainer.ALIGNMENT_CENTER
		content.add_theme_constant_override("separation", 3)
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(UIKit.Icon.new(key, UIKit.ACCENT, 22))
		var caption := UIKit.label(entry[0], 16, UIKit.MUTED, true)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		content.add_child(caption)
		b.add_child(content)
		nav_buttons[key] = b
		bar.add_child(b)
	call_deferred("_fix_bottom")

func _update_nav() -> void:
	for key in nav_buttons:
		var b: Button = nav_buttons[key]
		var active: bool = panel.visible and _nav_section() == key
		if b.get_meta("active", false) == active: continue
		b.set_meta("active", active)
		UIKit.style_btn(b, "on" if active else "nav")
		b.get_child(0).get_child(1).add_theme_color_override("font_color", UIKit.ACCENT if active else UIKit.MUTED)

func _nav_section() -> String:
	match panel_kind:
		"room_overview", "wings", "lot": return "rooms"
		"reserve", "spec", "sel_staff": return "staff"
		"journal", "bank", "analytics", "social", "tech", "achievements": return "menu"
		_: return panel_kind

func _fix_bottom() -> void:
	bottom_pc.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE)
	_fit()
	if OS.get_cmdline_user_args().has("--dbgui"): print("HUD size ", size, " vp ", get_viewport_rect().size, " bottom ", bottom_pc.get_global_rect(), " top ", top_pc.get_global_rect())

func _build_buildbar() -> void:
	build_bar = PanelContainer.new()
	build_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	build_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	build_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	build_vb = VBoxContainer.new()
	build_vb.add_theme_constant_override("separation", 8)
	build_bar.add_child(build_vb)
	build_bar.minimum_size_changed.connect(func(): call_deferred("_fit"))
	build_bar.hide()
	add_child(build_bar)

func _build_panel() -> void:
	panel = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	panel.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	panel_title = UIKit.label("", 28, UIKit.TEXT, true)
	panel_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(panel_title)
	panel_fold = _tool("Свернуть карточку", "minimize", _toggle_panel_fold)
	panel_fold.hide()
	header.add_child(panel_fold)
	header.add_child(_tool("Закрыть", "close", close_panel))
	panel_scroll = ScrollContainer.new()
	panel_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel_scroll.scroll_deadzone = 8
	panel_scroll.follow_focus = true
	body.add_child(panel_scroll)
	panel_vb = VBoxContainer.new()
	panel_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel_vb.add_theme_constant_override("separation", 8)
	panel_scroll.add_child(panel_vb)
	panel.hide()

func _build_modal() -> void:
	modal_bg = ColorRect.new()
	modal_bg.color = Color(0.06, 0.15, 0.13, 0.68)
	modal_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	modal_bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(modal_bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	modal_bg.add_child(center)
	modal_panel = PanelContainer.new()
	center.add_child(modal_panel)
	modal_scroll = ScrollContainer.new()
	modal_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	modal_scroll.follow_focus = true
	modal_panel.add_child(modal_scroll)
	modal_vb = VBoxContainer.new()
	modal_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	modal_vb.add_theme_constant_override("separation", 10)
	modal_scroll.add_child(modal_vb)
	modal_bg.hide()

func apply_interface_scale() -> void:
	var factor := float(game.interface_scale) / 100.0
	scale = Vector2.ONE * factor
	size = get_viewport_rect().size / factor
	_fit()

func _safe() -> void:
	# notch / gesture-bar insets (phones only; on desktop the safe area is the whole monitor, not our window)
	safe_top = 0.0; safe_bot = 0.0
	if not OS.has_feature("mobile"): return
	var ws = Vector2(DisplayServer.window_get_size())
	if ws.x <= 0 or ws.y <= 0: return
	var sa = DisplayServer.get_display_safe_area()
	var k = size.y / ws.y
	safe_top = maxf(0.0, sa.position.y) * k
	safe_bot = maxf(0.0, ws.y - sa.end.y) * k

func _fit() -> void:
	_safe()
	var viewport_size := size
	var wide := viewport_size.x >= 1020.0
	var margin := 12.0
	var bottom := safe_bot + margin
	var compact := _compact_hud()
	top_mark.visible = size.x >= 455.0
	heatmap_btn.visible = not compact
	overview_btn.visible = not compact
	if undo_btn:
		var has_undo: bool = game != null and game.can_undo()
		undo_btn.visible = (not compact) or has_undo
		undo_btn.custom_minimum_size.x = 35.0 if compact else 43.0
	for button: Button in speed_btns.values():
		button.custom_minimum_size.x = 35.0 if compact else 43.0
	rot_btn.custom_minimum_size.x = 35.0 if compact else 43.0
	inbox_tool_btn.custom_minimum_size.x = 38.0 if compact else 43.0

	for button in nav_buttons.values():
		var caption: Label = button.get_child(0).get_child(1)
		caption.add_theme_font_size_override("font_size", 14 if viewport_size.x < 540.0 else 15)
	var nav_height := bottom_pc.get_combined_minimum_size().y

	if wide:
		# Two Point-inspired corner HUD on widescreen:
		# Bottom-Left = 6 build/manage tabs; Bottom-Right = Treasury, Speed & Calendar; Top-Right = Star Goals & Alerts.
		# Center and entire top horizon remain 100% open to showcase the hospital diorama!
		var top_w := clampf(viewport_size.x * 0.36, 448.0, 512.0)
		var top_h := top_pc.get_combined_minimum_size().y
		top_pc.position = Vector2(viewport_size.x - top_w - margin, viewport_size.y - bottom - top_h)
		top_pc.size = Vector2(top_w, top_h)

		var goals_w := clampf(viewport_size.x * 0.25, 310.0, 368.0)
		var goals_h := goals_pc.get_combined_minimum_size().y
		goals_pc.position = Vector2(viewport_size.x - goals_w - margin, safe_top + margin)
		goals_pc.size = Vector2(goals_w, goals_h)

		var nav_w := minf(520.0, viewport_size.x - top_w - margin * 3.0)
		bottom_pc.offset_left = margin
		bottom_pc.offset_right = -(viewport_size.x - margin - nav_w)
		bottom_pc.offset_bottom = -bottom
		bottom_pc.offset_top = -bottom - nav_height

		var build_w := minf(548.0, viewport_size.x - top_w - margin * 3.0)
		build_bar.offset_left = margin
		build_bar.offset_right = -(viewport_size.x - margin - build_w)
		build_bar.offset_bottom = -bottom
		build_bar.offset_top = -bottom - build_bar.get_combined_minimum_size().y

		panel.offset_left = viewport_size.x - 556.0 - margin
		panel.offset_right = -margin
		var panel_bottom := bottom + top_h + 10.0
		panel.offset_bottom = -panel_bottom
		var top_limit := goals_pc.position.y + goals_h + 8.0
		var available := viewport_size.y - panel_bottom - top_limit - 74.0
		panel_scroll.custom_minimum_size.y = minf(panel_vb.get_combined_minimum_size().y, maxf(80.0, available * 0.86)) if panel_scroll.visible else 0
		panel.offset_top = -panel_bottom - panel.get_combined_minimum_size().y
	else:
		# Portrait phone / compact tablet layout
		var top_w_p := viewport_size.x - margin * 2.0
		var top_h_p := top_pc.get_combined_minimum_size().y
		top_pc.position = Vector2(margin, safe_top + margin)
		top_pc.size = Vector2(top_w_p, top_h_p)

		var goals_h_p := goals_pc.get_combined_minimum_size().y
		goals_pc.position = Vector2(margin, top_pc.position.y + top_h_p + 6.0)
		goals_pc.size = Vector2(top_w_p, goals_h_p)

		var nav_margin := maxf(margin, (viewport_size.x - 660.0) * 0.5)
		bottom_pc.offset_left = nav_margin
		bottom_pc.offset_right = -nav_margin
		bottom_pc.offset_bottom = -bottom
		bottom_pc.offset_top = -bottom - nav_height

		var build_margin := maxf(margin, (viewport_size.x - 640.0) * 0.5)
		build_bar.offset_left = build_margin
		build_bar.offset_right = -build_margin
		build_bar.offset_bottom = -bottom
		build_bar.offset_top = -bottom - build_bar.get_combined_minimum_size().y

		panel.offset_left = margin
		panel.offset_right = -margin
		var panel_bottom_p := bottom + nav_height + 8.0
		panel.offset_bottom = -panel_bottom_p
		var top_limit_p := goals_pc.position.y + goals_h_p + 8.0
		var available_p := viewport_size.y - panel_bottom_p - top_limit_p - 80.0
		panel_scroll.custom_minimum_size.y = minf(panel_vb.get_combined_minimum_size().y, maxf(80.0, available_p * 0.82)) if panel_scroll.visible else 0
		panel.offset_top = -panel_bottom_p - panel.get_combined_minimum_size().y

	var modal_center: Control = modal_panel.get_parent()
	modal_center.offset_top = safe_top
	modal_center.offset_bottom = -safe_bot
	modal_bg.color = Color(.06, .15, .13, .20 if _inbox_modal_open or _room_guide_open else .68)
	if _room_guide_open:
		var guide_w := minf(1060.0, viewport_size.x - margin * 2.0 - (86.0 if wide else 0.0))
		var guide_h := minf(modal_vb.get_combined_minimum_size().y, viewport_size.y - safe_top - safe_bot - (92.0 if wide else 54.0))
		modal_scroll.custom_minimum_size = Vector2(guide_w - 34.0, maxf(0.0, guide_h))
	elif _inbox_modal_open and _inbox_fullscreen:
		var fs_w := viewport_size.x - margin * 2.0
		var fs_h := viewport_size.y - safe_top - safe_bot - 52.0
		modal_scroll.custom_minimum_size = Vector2(fs_w - 34.0, maxf(0.0, fs_h))
	else:
		var modal_width := (860.0 if _inbox_modal_open else 712.0) if wide else viewport_size.x - margin * 2.0
		modal_scroll.custom_minimum_size = Vector2(modal_width - 34.0, minf(modal_vb.get_combined_minimum_size().y, viewport_size.y - safe_top - safe_bot - 64.0))
	_position_notices()

func _position_notices() -> void:
	var wide := size.x >= 1020.0
	var compact := _compact_hud()
	var margin := 12.0
	var nx := margin if wide else top_pc.position.x
	var ny := (safe_top + margin) if wide else (goals_pc.position.y + goals_pc.size.y + 8.0)
	var max_w := 430.0 if wide else clampf(top_pc.size.x, 220.0, 486.0)
	tut_lbl.custom_minimum_size.x = clampf(max_w - 58.0, 180.0, 410.0)
	tut_box.size.x = tut_box.get_combined_minimum_size().x
	tut_box.position = Vector2(nx, ny)
	var notice_width := minf(top_pc.size.x, 382.0) if compact else max_w
	msg_box.custom_minimum_size.x = notice_width
	msg_box.size = Vector2(notice_width, msg_box.get_combined_minimum_size().y)
	if compact: msg_box.position = Vector2((size.x - notice_width) * .5, bottom_pc.position.y - msg_box.size.y - 9.0)
	else: msg_box.position = Vector2(nx, ny + (tut_box.size.y + 7.0 if tut_box.visible else 0.0))

# ---------- frame update ----------
func tick(dt: float) -> void:
	if sim == null or sim.S.is_empty(): return
	hud_t -= dt
	if hud_t <= 0:
		hud_t = 0.25
		_hud()
	_msgs(dt)
	_tick_queue_markers(dt)
	if panel.visible and panel_scroll.visible and panel_kind in ["sel_room", "sel_pat", "sel_staff", "staff", "goals", "room_overview", "social", "tech", "analytics", "reserve", "patient_route", "attention", "payroll", "power", "town", "mentoring"]:
		refresh_t -= dt
		if refresh_t <= 0:
			refresh_t = 1.0
			_reopen()
	if build_bar.visible and game.ghost != null and ghost_info:
		var g: Dictionary = game.ghost
		var cost: int = game.ghost_cost(g)
		var department: String = sim.drm(g.type).name
		ghost_info.text = department + "  ·  " + sim.ghostLabel(g)
		if game.remodel_id > 0:
			ghost_ok.text = "Перестроить" + (("  $" + str(cost)) if cost > 0 else "")
		else:
			ghost_ok.text = "Построить  $" + str(cost)
		var slots: int = (0 if game.remodel_id > 0 else (sim.v25N(g.type, g.w, g.h, g.side) + int(g.type == "intake")))
		var machine_slots := slots if sim.drm(g.type).get("machine") else 0
		if game.remodel_id <= 0:
			if Sim.Theatre.is_operating(g.type): slots += Sim.Theatre.POSTS.size()
			elif g.type == "morgue": slots += 1
		var forecast: Dictionary = sim.payroll_forecast(0, slots, cost, machine_slots)
		ghost_budget.text = "Остаток после стройки и выплат  " + _money(roundi(forecast.reserve))
		ghost_budget.add_theme_color_override("font_color", UIKit.DANGER if forecast.reserve < 0 else UIKit.MUTED)
		var reason: String = game.ghost_problem
		ghost_ok.disabled = reason != ""
		ghost_hint.text = "Место подходит для строительства" if reason == "" else "Нельзя построить · " + reason
		if reason == "" and game.ghost_route_hint != "": ghost_hint.text += "\n" + game.ghost_route_hint
		ghost_hint.tooltip_text = ghost_hint.text
		ghost_hint.add_theme_color_override("font_color", UIKit.ACCENT if reason == "" else UIKit.DANGER)
	if build_bar.visible and ghost_warning:
		ghost_warning.text = game.ghost_detour
		ghost_warning.visible = game.ghost_detour != ""

func _hud() -> void:
	var S: Dictionary = sim.S
	var compact := _compact_hud()
	var clinic_name := Wave3Systems.hospital_name(sim)
	top_name.text = "Карачун" if compact and clinic_name == "Больница «Карачун»" else clinic_name
	top_name.tooltip_text = clinic_name
	var challenge: Dictionary = S.get("challenge", {})
	top_context.text = str(Sim.Challenges.MODES[challenge.mode].name) if not challenge.is_empty() else ("Песочница" if S.get("sandbox") else "Уровень %02d" % (int(S.lv) + 1))
	if not compact: top_context.text += "  ·  " + _part_of_day().to_lower()
	top_context.add_theme_color_override("font_color", Color("#536d9f") if Sim.Duty.night(sim) else UIKit.MUTED)
	top_money.text = _money(int(S.money))
	top_money.add_theme_color_override("font_color", UIKit.DANGER if S.money < 0 else UIKit.ACCENT)
	top_rep.text = str(int(round(S.rep)))
	var m = int(floor(S.day / float(sim.MONTH_DAYS)))
	var date := "%02d/%02d" % [int(S.day) % sim.MONTH_DAYS + 1, m + 1]
	# One round of the clock takes four dates (HospitalDuty.CYCLE), so hours next to a date looked broken: the date changed
	# at noon and by the evening once more. Here only the part of the day; the hours are where the shifts are set.
	top_date.text = date
	top_date.get_parent().get_child(0).text = _part_of_day() if compact else "День / мес"
	top_date.tooltip_text = "День %d · месяц %d · %s" % [int(S.day) % sim.MONTH_DAYS + 1, m + 1, _part_of_day().to_lower()]
	var target: int = int(sim.L().goals.cured) if challenge.is_empty() else int(Sim.Challenges.MODES[challenge.mode].goal)
	top_cured.text = str(int(S.cured)) if S.get("sandbox") and challenge.is_empty() else "%d / %d" % [int(S.cured), target]
	if goals_star_lbl:
		var st_now := int(S.get("stars", 0))
		goals_star_lbl.text = ("★".repeat(st_now) + "☆".repeat(maxi(0, 3 - st_now)) + " Цели") if not S.get("sandbox") else "🏝 Песочница"
	if inbox_button:
		var m_on: bool = LevelMissions.is_enabled(sim)
		var poach = S.get("poach_offer")
		inbox_button.visible = not compact and (m_on or poach != null)
		var unread_n: int = LevelMissions.unread_count(sim) + int(poach != null and not poach.get("seen"))
		inbox_count_lbl.text = str(unread_n) if unread_n > 0 else ("!" if poach else "")
		if m_on or poach:
			var total_in: int = LevelMissions.active_inbox_count(sim)
			var st_m: Dictionary = LevelMissions.state(sim)
			var in_arr: Array = st_m.get("inbox", [])
			if unread_n > 0:
				inbox_button.text = "✉ Входящие (%d нов.)  ·  открыть" % unread_n
			elif not in_arr.is_empty():
				var top_it: Dictionary = in_arr[0]
				inbox_button.text = "✉ %s  ·  %d/%d%s" % [str(top_it.get("title", "Входящие")), int(top_it.get("progress", 0)), int(top_it.get("target", 1)), str(top_it.get("unit", ""))]
			else:
				inbox_button.text = "✉ Входящие и архив (%d)" % total_in
		var inbox_skin := "grn" if unread_n > 0 else "teal"
		if _inbox_skin != inbox_skin:
			_inbox_skin = inbox_skin
			UIKit.style_btn(inbox_button, inbox_skin)
		var tool_skin := "on" if unread_n > 0 or poach else "tool"
		if _inbox_tool_skin != tool_skin:
			_inbox_tool_skin = tool_skin
			UIKit.style_btn(inbox_tool_btn, tool_skin)
	var contract := Sim.ShiftContracts.active_info(S)
	contract_button.visible = not compact and not contract.is_empty()
	if contract_button.visible:
		contract_button.text = "%s  ·  %d/%d%s" % [contract.title, contract.progress, contract.target, contract.unit]
	var ch: Array = [] if compact else sim.chips()
	var key = str(ch)
	if key != _last_chips:
		_last_chips = key
		for c in chips_box.get_children():
			chips_box.remove_child(c)
			c.queue_free()
		for c in ch:
			var pc = PanelContainer.new()
			var col := UIKit.ACCENT if str(c[1]) == "" else Color(str(c[1]))
			pc.add_theme_stylebox_override("panel", UIKit.chip_style(UIKit.SURFACE.lerp(col, 0.15)))
			pc.add_child(UIKit.label(c[0], 15, UIKit.TEXT, true))
			if str(c[0]).begins_with("🏆"):
				pc.mouse_filter = Control.MOUSE_FILTER_STOP
				pc.gui_input.connect(func(ev): if ev is InputEventMouseButton and ev.pressed: show_rank())
			elif str(c[0]).begins_with("📱"):
				pc.mouse_filter = Control.MOUSE_FILTER_STOP
				pc.gui_input.connect(func(ev): if ev is InputEventMouseButton and ev.pressed: show_social())
			elif str(c[0]).begins_with("🔬"):
				pc.mouse_filter = Control.MOUSE_FILTER_STOP
				pc.gui_input.connect(func(ev): if ev is InputEventMouseButton and ev.pressed: show_tech_tree())
			elif str(c[0]).begins_with("💼") or str(c[0]).begins_with("⭐") or str(c[0]).begins_with("💵") or str(c[0]).begins_with("👻") or str(c[0]).begins_with("⚡") or str(c[0]).begins_with("🌸") or str(c[0]).begins_with("☀") or str(c[0]).begins_with("🍂") or str(c[0]).begins_with("❄"):
				pc.mouse_filter = Control.MOUSE_FILTER_STOP
				pc.gui_input.connect(func(ev): if ev is InputEventMouseButton and ev.pressed: show_goals())
			elif str(c[0]).begins_with("🕵️"):
				pc.mouse_filter = Control.MOUSE_FILTER_STOP
				pc.gui_input.connect(func(ev): if ev is InputEventMouseButton and ev.pressed: show_staff())
			chips_box.add_child(pc)
	chips_box.visible = not compact and not ch.is_empty()
	if heatmap_btn and game and game.view:
		var hm: String = game.view.heatmap_mode
		if hm != _last_heatmap:
			_last_heatmap = hm
			heatmap_btn.tooltip_text = "Тепловая карта · " + WorldView.HEATMAP_TITLES.get(hm, "Выкл")
			UIKit.style_btn(heatmap_btn, "on" if hm != "" else "tool")
	if _last_speed != sim.speed:
		_last_speed = sim.speed
		for s in speed_btns:
			var b: Button = speed_btns[s]
			UIKit.style_btn(b, "on" if s == sim.speed else "tool")
	if undo_btn:
		var can_u: bool = game != null and game.can_undo()
		undo_btn.disabled = not can_u
		undo_btn.visible = (not compact) or can_u
		undo_btn.tooltip_text = ("Отменить: " + game.last_undo_label() + " (Ctrl+Z)") if can_u else "Отменить нечего (Ctrl+Z)"
		UIKit.style_btn(undo_btn, "teal" if can_u else "tool")
	if build_undo_btn and is_instance_valid(build_undo_btn):
		var can_bu: bool = game != null and game.can_undo()
		build_undo_btn.disabled = not can_bu
		build_undo_btn.text = "↩ Отменить" if not can_bu else "↩ Отменить"
	var ts: int = sim.tutStep() if not S.get("tutOff") else -1
	tut_box.visible = ts >= 0 and not panel.visible and not modal_bg.visible and not build_bar.visible
	if ts >= 0: tut_lbl.text = sim.TUT_TEXT[ts]
	_sync_tutorial_arrow(ts)

func _part_of_day() -> String:
	var hour: float = Sim.Duty.hour(sim)
	if Sim.Duty.night(sim): return "Ночь"
	return "Утро" if hour < 11.0 else ("День" if hour < 17.0 else "Вечер")

func _sync_tutorial_arrow(step: int) -> void:
	var available := step >= 0 and step < TUTORIAL_NAV.size() and not panel.visible and not modal_bg.visible and not build_bar.visible
	if not available:
		tutorial_arrow.hide()
		return
	var target: Button = nav_buttons.get(TUTORIAL_NAV[step])
	if not target or not target.is_visible_in_tree() or target.size.x < 10.0:
		tutorial_arrow.hide()
		return
	var target_point := target.get_global_rect().get_center()
	tutorial_arrow.global_position = Vector2(target_point.x - tutorial_arrow.size.x * .5, target.get_global_rect().position.y - tutorial_arrow.size.y + 4.0)
	tutorial_arrow.move_to_front()
	tutorial_arrow.show()

# The goal of a level in words, from its numbers: written into the introductions by hand, it went on naming the old goals.
func goal_line(goals: Dictionary) -> String:
	var line := "Цель: вылечено пациентов — %d, накоплено — %s, репутация — %d" % [int(goals.cured), _money(int(goals.money)), int(goals.rep)]
	if goals.get("value"): line += ", стоимость больницы — %s" % _money(int(goals.value))
	return line + "."

func _money(value: int) -> String:
	var digits := str(absi(value))
	var result := ""
	for i in digits.length():
		if i > 0 and (digits.length() - i) % 3 == 0: result += " "
		result += digits[i]
	return ("−$" if value < 0 else "$") + result

# A hospital saved with a maze of a hall is told about it once, after the notices of loading.
func _advise_detour(dt: float) -> void:
	if _advice_in <= 0.0 or modal_bg.visible or sim.S.is_empty(): return
	_advice_in -= dt
	if _advice_in > 0.0: return
	if _pending_notice.get("urgent") or not _pending_fines.is_empty():     # they would push it out
		_advice_in = 3.0
		return
	var detour: Dictionary = game.detours.worst(sim)
	if detour.is_empty(): return
	sim.msg("Пациенты ходят в обход: «%s» — %d кл. от входа вместо %d" %
		[sim.drm(sim.room_by_id(detour.id).type).name, detour.way, detour.straight], false, "detour")

func _msgs(dt := 0.0) -> void:
	_advise_detour(dt)
	_notice_clock += dt
	msg_box.visible = not modal_bg.visible
	var current := _active_notice()
	if current and msg_box.visible and not current.advance(dt):
		_clear(msg_box)
		current = null
	var count := clampi(sim.msg_serial - shown_msgs, 0, sim.msgs.size())
	shown_msgs = sim.msg_serial
	if count > 0:
		for m in sim.msgs.slice(sim.msgs.size() - count):
			if _is_fine(m.text):
				if _pending_fines.any(func(other): return other.text == m.text): continue     # five infected sent home at once
				_pending_fines.append(m.merged({"urgent": true}, true))     # stays as long as a warning and looks like one
				continue
			if not m.urgent and _pending_notice.get("urgent"): continue
			if float(_notice_history.get(_notice_key(m), -100.0)) + 22.0 > _notice_clock: continue
			_pending_notice = m
	if current and not _pending_fines.is_empty() and not _is_fine(current.notice_text): current = null     # not after nine seconds of a sneeze
	if current: return
	var m: Dictionary = _pending_notice if _pending_fines.is_empty() else _pending_fines.pop_front()
	if m.is_empty(): return
	if not _is_fine(m.text): _pending_notice = {}
	if _notice_history.size() > 64: _notice_history.clear()
	_notice_history[_notice_key(m)] = _notice_clock
	_clear(msg_box)
	var action: String = m.get("action", "")
	var id: int = m.get("room_id", -1)
	var notice := NoticeToast.new(m, _attention_caption(action))
	notice.dismissed.connect(func(): _clear(msg_box))
	notice.action_pressed.connect(func():
		_clear(msg_box)
		_open_attention_item(action, id))
	msg_box.add_child(notice)

# Money or reputation taken from the player: these are shown first and none of them gets lost. The inspector once took
# $13 500, and the message about it gave way to one more "sneezed in the queue".
static func _is_fine(text: String) -> bool:
	return "штраф −" in text or "ЧП провалено" in text

func _notice_key(message: Dictionary) -> String:
	var copy: String = message.text
	if copy.begins_with("⚠ Перегрузка") or copy.begins_with("Туалет закрыт"):
		return "%s:%d" % ["queue" if copy.begins_with("⚠") else "wc", int(message.get("room_id", -1))]
	return copy

func _active_notice() -> NoticeToast:
	return msg_box.get_child(0) as NoticeToast if msg_box.get_child_count() > 0 else null

func reset_msgs() -> void:
	shown_msgs = sim.msg_serial
	journal_start = shown_msgs
	_clear(msg_box)
	_pending_notice.clear()
	_pending_fines.clear()
	_notice_history.clear()
	_notice_clock = 0.0
	_queue_refresh = 0.0
	_queue_alerts.clear()
	_advice_in = ADVICE_DELAY

# ---------- panel builder ----------
func _clear(vb: VBoxContainer) -> void:
	for c in vb.get_children():
		vb.remove_child(c); c.queue_free()

func open_panel(kind: String, arg = null) -> void:
	if panel_kind != kind or panel_arg != arg: panel_scroll.scroll_vertical = 0
	panel_kind = kind; panel_arg = arg
	panel_scroll.show()
	panel_fold.visible = kind in ["sel_room", "sel_pat", "sel_staff", "patient_route"]
	_update_fold_button()
	panel_title.text = ""
	_clear(panel_vb)
	panel.visible = true
	if tutorial_arrow: tutorial_arrow.hide()
	refresh_t = 1.0
	_update_nav()

func close_panel() -> void:
	panel.visible = false
	panel_kind = ""
	_update_nav()

func _toggle_panel_fold() -> void:
	panel_scroll.visible = not panel_scroll.visible
	_update_fold_button()
	finish_panel()

func _update_fold_button() -> void:
	var icon := panel_fold.get_child(0) as UIKit.Icon
	icon.glyph = "minimize" if panel_scroll.visible else "expand"
	icon.queue_redraw()
	panel_fold.tooltip_text = "Свернуть карточку" if panel_scroll.visible else "Развернуть карточку"

func finish_panel() -> void:
	call_deferred("_fit_panel_after_layout")

func _fit_panel_after_layout() -> void:
	_fit()
	# Wrapped titles and rows settle once the scroll container receives its width.
	await get_tree().process_frame
	if panel.visible: _fit()

func _reopen() -> void:
	var sc = panel_scroll.scroll_vertical
	match panel_kind:
		"sel_room": show_sel({"k": "room", "id": panel_arg})
		"sel_pat": show_sel({"k": "pat", "id": panel_arg})
		"sel_staff": show_sel({"k": "staff", "id": panel_arg})
		"staff": show_staff()
		"goals": show_goals()
		"room_overview": show_room_overview()
		"social": show_social()
		"tech": show_tech_tree()
		"analytics": show_analytics()
		"reserve": show_reserve()
		"patient_route": show_patient_route(int(panel_arg))
		"attention": show_attention()
		"payroll": show_payroll()
		"power": show_power()
		"town": show_town()
		"mentoring": show_mentoring(int(panel_arg))
		"wings": show_wings()
	panel_scroll.set_deferred("scroll_vertical", sc)

func h3(t: String, vb: VBoxContainer = null) -> void:
	if not vb and panel_title.text == "":
		panel_title.text = t
		return
	var l := UIKit.label(t, 24, UIKit.TEXT, true)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	(vb if vb else panel_vb).add_child(l)

func h4(t: String, vb: VBoxContainer = null) -> void:
	var l := UIKit.label(t, 19, UIKit.ACCENT, true)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	(vb if vb else panel_vb).add_child(l)

func small(t: String, vb: VBoxContainer = null) -> void:
	var l := UIKit.label(t, 17, UIKit.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(200, 0)
	(vb if vb else panel_vb).add_child(l)

func btn(t: String, cb: Callable, kind := "", disabled := false) -> Button:
	var b = Button.new(); b.text = t
	b.custom_minimum_size = Vector2(42, UIKit.TOUCH_H)
	b.disabled = disabled
	b.pressed.connect(func(): game.click(); cb.call())
	UIKit.style_btn(b, kind)
	return b

# row: left title (bold optional) + optional small subtitle, right = String value or Array[Button]
func row(left: String, right = null, sub := "", vb: VBoxContainer = null, bold := false, right_col = null) -> HBoxContainer:
	var hb = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	var lv = VBoxContainer.new()
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv.add_theme_constant_override("separation", 0)
	var l := UIKit.label(left, 19, UIKit.TEXT, bold or right is Array or right is Control)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(128, 0)
	lv.add_child(l)
	if sub != "":
		var s := UIKit.label(sub, 16, UIKit.MUTED)
		s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		s.custom_minimum_size = Vector2(128, 0)
		lv.add_child(s)
	hb.add_child(lv)
	if right is String:
		var r := UIKit.label(right, 18, right_col if right_col != null else UIKit.ACCENT, true)
		r.custom_minimum_size.x = minf(225, UIKit.font_800.get_string_size(right, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x + 1.0)
		r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		r.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		hb.add_child(r)
	var under: HFlowContainer = null
	if right is Array and right.size() >= 2:
		under = HFlowContainer.new()
		under.add_theme_constant_override("h_separation", 8)
		under.add_theme_constant_override("v_separation", 8)
		for b in right:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			under.add_child(b)
	elif right is Array:
		for b in right:
			b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			hb.add_child(b)
	var cont = VBoxContainer.new()
	cont.add_theme_constant_override("separation", 6)
	cont.add_child(hb)
	if under: cont.add_child(under)
	if right is Control: cont.add_child(right)
	hb.custom_minimum_size.y = 32
	var line := ColorRect.new()
	line.color = UIKit.LINE
	line.custom_minimum_size.y = 1
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cont.add_child(line)
	(vb if vb else panel_vb).add_child(cont)
	return hb

# ---------- modal ----------
func open_modal() -> void:
	_clear(modal_vb)
	modal_scroll.scroll_vertical = 0
	modal_bg.visible = true

func close_modal() -> void:
	_inbox_modal_open = false
	modal_bg.visible = false
	if _room_guide_open:
		_room_guide_open = false
		LevelMissions.state(sim).erase("room_guides")
		game.set_speed(_guide_resume_speed)
	game.on_modal_closed()

func try_room_guide() -> void:
	if modal_bg.visible or sim.S.get("won") or sim.S.get("lost") or not LevelMissions.is_enabled(sim): return
	var queue: Array = LevelMissions.state(sim).get("room_guides", [])
	while not queue.is_empty() and not sim.D.rooms.has(queue.front()): queue.pop_front()
	if queue.is_empty(): return
	_guide_resume_speed = sim.speed
	_room_guide_open = true
	game.set_speed(mini(int(sim.speed), 1))
	close_panel()
	_render_room_guide()

func _render_room_guide() -> void:
	var queue: Array = LevelMissions.state(sim).get("room_guides", [])
	var key: String = queue.front()
	var d: Dictionary = sim.drm(key)
	open_modal()
	var wide := size.x >= 760.0
	var inset := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		inset.add_theme_constant_override("margin_" + side, 26 if wide else 10)
	modal_vb.add_child(inset)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 14)
	inset.add_child(page)
	page.add_child(UIKit.label("НОВОЕ ОТДЕЛЕНИЕ", 17, UIKit.ACCENT, true))
	var title := UIKit.label(d.name, 46 if wide else 34, UIKit.TEXT, true)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(title)
	var columns: BoxContainer = HBoxContainer.new() if wide else VBoxContainer.new()
	columns.add_theme_constant_override("separation", 22)
	page.add_child(columns)
	var path := ROOM_IMAGES + key + ".webp"
	if ResourceLoader.exists(path):
		var hero := TextureRect.new()
		hero.texture = load(path) as Texture2D
		hero.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		hero.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		hero.custom_minimum_size = Vector2(248, clampf(size.y * .45, 155, 330) if wide else 220)
		hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hero.size_flags_stretch_ratio = 1.18
		columns.add_child(hero)
	var sheet := PanelContainer.new()
	sheet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sheet.add_theme_stylebox_override("panel", UIKit.box(UIKit.FIELD, 14, 18, 16))
	columns.add_child(sheet)
	var details := VBoxContainer.new()
	details.add_theme_constant_override("separation", 14)
	sheet.add_child(details)
	var summary := UIKit.label(str(d.get("desc", "")), 23, UIKit.TEXT)
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.custom_minimum_size.x = 236
	details.add_child(summary)
	var role := "Дежурный врач, медсестра, санитар для носилок" if key == "intake" else (
		str(sim.D.staff[d.staff].name) if d.get("staff") else "Рабочее место не требуется")
	if Sim.Theatre.is_operating(key): role = "Два врача и две медсестры"
	row("Персонал", null, role, details, true)
	row("Базовая цена", _money(int(d.cost)), "Размер внутри от %d × %d" % [int(d.min[0]), int(d.min[1])], details, true)
	var diseases := PackedStringArray()
	for dz in sim.D.dis.values():
		if dz.cure == key: diseases.append(dz.name)
	if not diseases.is_empty(): row("Лечит", null, ", ".join(diseases), details, true)
	if key == "intake":
		row("Работа со скорой", null, "Санитар доставляет тяжёлых пациентов с носилок. До передачи бригаде их состояние ухудшается. После осмотра бригада направляет пациента на лечение или стабилизацию.", details, true)
	if d.get("machine"):
		row("Уход за аппаратом", null, "Завхоз обслуживает оборудование. Износ снижает надёжность, а бесперебойное питание сохраняет темп работы.", details, true)
	var research: int = ceili(sim.lockCost(key))
	if research > 0: row("Исследование", "%d очков" % research, "Накопите очки в лаборатории исследований.", details)
	var option := btn("Следующее отделение" if queue.size() > 1 else "Продолжить", func():
		queue.pop_front()
		if queue.is_empty(): close_modal()
		else: _render_room_guide(), "grn")
	var controls := HFlowContainer.new()
	controls.alignment = FlowContainer.ALIGNMENT_END
	controls.add_theme_constant_override("h_separation", 8)
	controls.add_theme_constant_override("v_separation", 8)
	controls.add_child(btn("Пропустить обзор", close_modal))
	controls.add_child(option)
	page.add_child(controls)
	modal_done()

func show_inbox(selected_id := -1, tab_mode := "inbox") -> void:
	game.cancel_modes()
	close_panel()
	_inbox_modal_open = true
	InboxModal.render(self, sim, selected_id, tab_mode)

func modal_title(t: String) -> void:
	var l := UIKit.label(t, 32, UIKit.TEXT, true)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	modal_vb.add_child(l)

func modal_text(t: String) -> void:
	var l := UIKit.label(t, 19, UIKit.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(300, 0)
	modal_vb.add_child(l)

func modal_buttons(bs: Array) -> void:
	var hf = HFlowContainer.new()
	hf.alignment = FlowContainer.ALIGNMENT_END
	hf.add_theme_constant_override("h_separation", 8)
	hf.add_theme_constant_override("v_separation", 8)
	for b in bs: hf.add_child(b)
	modal_vb.add_child(hf)

func modal_done() -> void:
	call_deferred("_fit")

# ---------- screens ----------
func _card(icon: String, title: String, price: String, sub: String, cb: Callable, disabled := false, tint := UIKit.ACCENT, room_key := "") -> Button:
	var image: Texture2D
	var image_path := ROOM_IMAGES + room_key + ".webp"
	if room_key != "" and ResourceLoader.exists(image_path):
		image = load(image_path) as Texture2D
	var card := btn("", cb, "card", disabled)
	# Let the scroll container see touches that begin on the card.
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.custom_minimum_size = Vector2(0, 236 if image else 132)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.tooltip_text = title + (" · " + sub if sub != "" else "")
	var stack := VBoxContainer.new()
	stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stack.offset_left = 12
	stack.offset_right = -12
	stack.offset_top = 11
	stack.offset_bottom = -11
	stack.add_theme_constant_override("separation", 5)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var amount := UIKit.label(price, 18, UIKit.MUTED if disabled else UIKit.ACCENT, true)
	amount.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if image:
		var preview := TextureRect.new()
		preview.texture = image
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		preview.custom_minimum_size.y = 128
		preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if disabled: preview.modulate = Color(0.88, 0.88, 0.88)
		stack.add_child(preview)
	else:
		stack.add_child(header)
		var tile := PanelContainer.new()
		tile.add_theme_stylebox_override("panel", UIKit.box(UIKit.SURFACE.lerp(tint, 0.19), 10, 8, 8))
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(UIKit.Icon.new(icon, UIKit.MUTED if disabled else tint.darkened(0.45), 22))
		header.add_child(tile)
		amount.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header.add_child(amount)
	var name := UIKit.label(title, 19, UIKit.MUTED if disabled else UIKit.TEXT, true)
	name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name.max_lines_visible = 2
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	stack.add_child(name)
	if sub != "" or image:
		var caption := UIKit.label(sub, 15, UIKit.MUTED)
		caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		caption.max_lines_visible = 2
		caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		if image:
			stack.add_child(header)
			caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			header.add_child(caption)
			header.add_child(amount)
		else:
			stack.add_child(caption)
	card.add_child(stack)
	return card

func _grid() -> GridContainer:
	var g = GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 10)
	g.add_theme_constant_override("v_separation", 10)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel_vb.add_child(g)
	return g

func show_rooms(initial_query := "") -> void:
	game.cancel_modes()
	open_panel("rooms")
	h3("Кабинеты")
	var top_actions := HFlowContainer.new()
	top_actions.add_theme_constant_override("h_separation", 6)
	top_actions.add_theme_constant_override("v_separation", 6)
	top_actions.add_child(btn("Сводка кабинетов", show_room_overview, "teal"))
	var unowned_wings: int = LevelMissions.unowned_lots_count(sim)
	if sim.S.get("lots", []).size() > 0:
		top_actions.add_child(btn(("🏗 Крылья корпуса (%d)" % unowned_wings) if unowned_wings > 0 else "🏗 Крылья корпуса (все открыты)", show_wings, "grn" if unowned_wings > 0 else "teal"))
	if LevelMissions.is_enabled(sim):
		top_actions.add_child(btn("✉ Входящие", func(): show_inbox(), "teal"))
	panel_vb.add_child(top_actions)
	var search := LineEdit.new()
	search.placeholder_text = "Найти кабинет"
	search.clear_button_enabled = true
	search.custom_minimum_size.y = UIKit.TOUCH_H
	search.text = initial_query
	panel_vb.add_child(search)
	var tabs := HFlowContainer.new()
	tabs.add_theme_constant_override("h_separation", 6)
	tabs.add_theme_constant_override("v_separation", 6)
	panel_vb.add_child(tabs)
	var message := UIKit.label("Кабинеты не найдены", 17, UIKit.MUTED)
	panel_vb.add_child(message)
	var grid := _grid()
	var first_levels := {}
	for i in sim.D.levels.size():
		for kind in sim.D.levels[i].rooms: first_levels.get_or_add(kind, i + 1)
	var current: Array = sim.L().rooms.duplicate()
	var available := current.filter(func(kind): return sim.lockCost(kind) == 0 and not LevelMissions.is_room_locked(sim, str(kind)))
	var mission_locked := current.filter(func(kind): return sim.lockCost(kind) == 0 and LevelMissions.is_room_locked(sim, str(kind)))
	var research := current.filter(func(kind): return sim.lockCost(kind) > 0)
	var future := first_levels.keys().filter(func(kind): return kind not in current)
	for kind in available + mission_locked + research + future:
		var room_key: String = kind
		var d: Dictionary = sim.drm(room_key)
		var staff := "Дежурный врач и медсестра" if room_key == "intake" else (str(sim.D.staff[d.staff].name) if d.get("staff") else "Без персонала")
		var caption := staff
		var price := _money(int(d.cost))
		var m_lock: bool = room_key in current and LevelMissions.is_room_locked(sim, room_key)
		var r_lock: bool = room_key in current and sim.lockCost(room_key) > 0
		var locked: bool = room_key not in current or m_lock or r_lock
		if room_key not in current:
			caption = "Откроется на уровне %d" % int(first_levels[room_key])
		elif m_lock:
			var m_info: Dictionary = LevelMissions.unlock_stage_for_room(sim, room_key)
			caption = "🔒 Этап %d/3 · %s" % [int(m_info.stage_num), str(m_info.title)]
			price = "Миссия"
		elif r_lock:
			caption = "Нужно исследование"
			price = "%d / %d" % [int(sim.S.get("rp", 0)), int(sim.lockCost(room_key))]
		var card := _card("lock" if locked else "department", d.name, price, caption,
			func(): game.start_room(room_key), locked or sim.S.money < d.cost, Color(d.color), room_key)
		card.set_meta("category", _room_category(room_key, d))
		card.set_meta("search", (str(d.name) + " " + staff).to_lower().replace("ё", "е"))
		grid.add_child(card)

	var selected := {"category": "Все"}
	var filter := func():
		var term := search.text.to_lower().replace("ё", "е").strip_edges()
		var count := 0
		for card in grid.get_children():
			var category_match: bool = selected.category == "Все" or card.get_meta("category") == selected.category
			var matches: bool = category_match and (term.is_empty() or term in str(card.get_meta("search")))
			card.visible = matches
			count += int(matches)
		message.visible = count == 0
		call_deferred("_fit")
	for category in ["Все", "Приём", "Диагностика", "Лечение", "Служебные"]:
		var name: String = category
		var tab := btn(name, func():
			selected.category = name
			for button in tabs.get_children():
				UIKit.style_btn(button, "on" if button.text == name else "")
			filter.call(), "on" if name == "Все" else "")
		tab.add_theme_font_size_override("font_size", 16)
		tab.custom_minimum_size.y = 48
		tabs.add_child(tab)
	search.text_changed.connect(func(_text): filter.call())
	filter.call()
	finish_panel()

func _room_category(kind: String, definition: Dictionary) -> String:
	if kind in ["reception", "intake", "gp", "paygp"]: return "Приём"
	if definition.get("diag"): return "Диагностика"
	if kind in ["toilet", "staffroom", "research", "morgue", "crematorium", "library", "chief", "classroom", "accounting", "dispatch"]: return "Служебные"
	return "Лечение"

func show_room_overview() -> void:
	open_panel("room_overview")
	h3("Кабинеты и очереди")
	var r_rooms: Array = sim.S.rooms.filter(func(r): return not r.get("par"))
	if r_rooms.is_empty(): small("Пока нет построенных кабинетов.")
	var missing := {}
	for p in sim.S.pats:
		if p.state == "seek" and sim.first_room(p.need) == null:
			missing[p.need] = missing.get(p.need, 0) + 1
	for type in missing:
		row(sim.drm(type).name, "Ждут: %d" % missing[type], "Кабинет не построен")
	for r in r_rooms:
		var slots: Array = sim.v25Group(r)
		slots.sort_custom(func(a, b): return int(a.get("slot", 0)) < int(b.get("slot", 0)))
		var queue := 0
		var statuses := PackedStringArray()
		var num := 0
		for slot in slots:
			num += 1
			var waiting := _waiting_count(slot)
			queue += waiting
			if slots.size() > 1:
				statuses.append("Место %d — %s · ждут %d" % [num, _room_status(slot), waiting])
			else:
				statuses.append(_room_status(slot))
		var id: int = r.id
		var status_text := "\n".join(statuses)
		row(sim.drm(r.type).name + (" · ждут %d" % queue if queue > 0 else ""),
			[btn("К кабинету", func(): game.focus_room(id))], status_text, null, true)
	finish_panel()

func _waiting_count(r: Dictionary) -> int:
	var count := 0
	for id in r.queue:
		if id == r.busy or id == r.get("sync_partner"): continue
		var patient = sim.pat_by_id(id)
		if patient and patient.state == "queue" and patient.room == r.id: count += 1
	return count

func _staff_delay(worker) -> String:
	match str(worker.state):
		"rest", "torest", "coffee", "tocoffee", "social_break": return "на перерыве"
		"class_study", "course", "mentor_study": return "на обучении"
		"goto": return "идёт на рабочее место"
		"shift_exit", "shift_home": return "вне смены"
		"round_visit": return "на обходе"
		"reserve_move": return "сменяет пост"
		"escort", "morgue_run", "crisis": return "занят вызовом"
		_: return "ещё не на рабочем месте"

func _room_status(r: Dictionary) -> String:
	var definition: Dictionary = sim.drm(r.type)
	if r.type == "intake":
		var post = sim.room_by_id(r.get("doctor_post"))
		if not post or sim.staff_by_id(post.staff) == null: return "нужен дежурный врач"
		if not sim.staffReady(post): return "дежурный врач " + _staff_delay(sim.staff_by_id(post.staff))
	if definition.get("machine") and r.cond <= 20: return "аппарат сломан"
	if r.type == "colors" and int(r.get("cartridges", Sim.Expansion.CARTRIDGES)) == 0: return "нет картриджей"
	if r.type == "toilet" and r.get("dirty"): return "нужна уборка"
	if definition.get("staff"):
		var worker = sim.treatment_staff(r)
		if worker == null: return "нет сотрудника"
		if Sim.Theatre.is_operating(r.type) and r.busy == null:
			if not sim.first_room("ward") and not sim.first_room("icu"): return "нет места для восстановления"
			if Sim.Theatre.posts(sim, r).any(func(post): return not sim.staffReady(post)): return "собирается бригада"
		if not sim.staffReady(r): return "сотрудник " + _staff_delay(worker)
	if r.type == "intake_doctor":
		var primary = sim.room_by_id(r.par)
		if primary and sim.v25Group(primary).any(func(slot): return slot.busy != null): return "на приёме"
		return "на посту"
	var patient = sim.pat_by_id(r.busy)
	if patient and patient.state == "enter": return "пациент подходит"
	if r.type in Sim.Beds.TYPES and r.busy == null and Sim.Beds.booked_for(sim, r): return "койка забронирована"
	return "идёт приём" if r.busy != null else "свободен"

func _focus_queue(index: int) -> void:
	_open_attention_item("room", int(_queue_buttons[index].get_meta("room_id", -1)))

func _collect_queue_alerts() -> void:
	_queue_alerts.clear()
	for room in sim.S.rooms:
		if room.get("par"): continue
		var waiting := 0
		var free_slots := 0
		var blocked := PackedStringArray()
		var critical := 0
		var delayed := 0
		for slot in sim.v25Group(room):
			waiting += _waiting_count(slot)
			var status := _room_status(slot)
			if status == "свободен": free_slots += 1
			elif status not in ["идёт приём", "пациент подходит"] and not blocked.has(status): blocked.append(status)
			if status in ["нет сотрудника", "аппарат сломан", "нет картриджей", "нужен дежурный врач", "сотрудник вне смены"]: critical += 1
			for id in slot.queue:
				var patient = sim.pat_by_id(id)
				if patient and patient.state == "queue" and patient.get("queued_since") != null and sim.S.t - patient.queued_since >= 24.0:
					delayed += 1
		if waiting == 0 or free_slots > 0 or (waiting == 1 and blocked.is_empty()): continue
		var reasons := ", ".join(blocked) if not blocked.is_empty() else "идёт приём"
		var severity := "critical" if critical == sim.v25Group(room).size() else ("delay" if delayed > 0 or waiting >= 5 else "queue")
		_queue_alerts.append({"id": room.id, "waiting": waiting, "blocked": not blocked.is_empty(),
			"label": reasons, "severity": severity, "priority": waiting + (30 if severity == "critical" else (12 if severity == "delay" else 0))})
	_queue_alerts.sort_custom(func(a, b): return a.priority > b.priority if a.priority != b.priority else a.id < b.id)

# The marker of a queue stands over the door, where the queue is: it goes up until it hides none of the people's marks.
func _marker_lift(rect: Rect2, marks: Array[Vector2], radius: float) -> float:
	var most := (WorldView.MARK_LIFT_MAX + 2.0) * radius * 2.0     # as high as their column may be
	var tried := rect.grow(radius * .9)
	var lift := 0.0
	while lift < most:
		var top := INF
		for at in marks:
			if tried.has_point(at): top = minf(top, at.y)
		if top == INF: break
		lift += tried.end.y - top + .5
		tried.position.y = rect.position.y - radius * .9 - lift
	return minf(lift, most)

# the part of the screen where the map is not covered by the panels
func _free_rect() -> Rect2:
	var wide_q := size.x >= 1020.0
	var top_edge := (safe_top + 12.0) if wide_q else (goals_pc.position.y + goals_pc.size.y)
	var bot_edge := minf(bottom_pc.position.y, top_pc.position.y if wide_q else bottom_pc.position.y)
	return Rect2(10, top_edge + 8., size.x - 20., maxf(60.0, bot_edge - top_edge - 16.))

# the same in the coordinates of the viewport; before the panels are laid out, about where they will leave it
func map_area() -> Rect2:
	var free := _free_rect()
	var screen := get_viewport().get_visible_rect()
	if free.size.y < screen.size.y * .4 or free.size.x < screen.size.x * .5:
		return Rect2(0, screen.size.y * .18, screen.size.x, screen.size.y * .74)
	return get_global_transform() * free

func _tick_queue_markers(dt: float) -> void:
	_queue_refresh -= dt
	if _queue_refresh <= 0.0:
		_queue_refresh = .65
		_collect_queue_alerts()
		var total := _attention_entries().size()
		var show_dispatch: bool = sim.first_room("dispatch") != null
		attention_button.visible = not _compact_hud() and (show_dispatch or total > 0 or not game.detours.worst(sim).is_empty())
		compact_attention.visible = _compact_hud()
		compact_attention.text = "Сводка %d" % total if total > 0 else "Сводка"
		attention_button.text = ("Диспетчерская" if show_dispatch else "Требует внимания") + ("  ·  %d" % total if total > 0 else "")
	if not game.in_game or not is_visible_in_tree() or modal_bg.visible or panel.visible or build_bar.visible or game.claw_id >= 0:
		for marker in _queue_buttons: marker.hide()
		return
	var occupied: Array[Rect2] = []
	var available := _free_rect()
	var inverse := get_global_transform().affine_inverse()
	var marks: Array[Vector2] = []
	var mark_r: float = StatusBubbles.mark_width() / maxf(1.0, StatusBubbles.short_side) * minf(size.x, size.y) * .5
	if not _queue_alerts.is_empty():
		for p: CharPuppet in game.view.puppets.values():
			if not p.visible or not p.mark_on: continue
			marks.append(inverse * game.cam.unproject_position(p.mark_at))
			if p.mark_pip: marks.append(inverse * game.cam.unproject_position(p.th_bubble.global_position))
		for plate: Node3D in game.view.plates.values():     # nor the names of rooms
			if not is_instance_valid(plate) or not plate.visible: continue
			var side: Vector3 = game.cam.global_basis.x * plate.scale.x * (plate.get_meta("size") as Vector2).x * .36
			for k in [-1, 0, 1]: marks.append(inverse * game.cam.unproject_position(plate.position + side * k))
	for alert in _queue_alerts:
		var room = sim.room_by_id(alert.id)
		if room == null: continue
		var door: Dictionary = sim.doorOut(room)
		var point: Vector2 = inverse * game.cam.unproject_position(Vector3(door.x + .5, 1.38, door.y + .5))
		if not available.has_point(point): continue
		var marker := _queue_buttons[occupied.size()]
		var badge := "badge_warn" if alert.severity == "critical" else ("badge_delay" if alert.severity == "delay" else "badge")
		if marker.get_meta("badge", "") != badge:     # half a millisecond each time
			marker.set_meta("badge", badge)
			UIKit.style_btn(marker, badge)
		var high_view: bool = game.cam != null and game.cam.zoom > 42.0
		marker.text = ("👥 %d" % int(alert.waiting)) if high_view else ("Ждут %d" % int(alert.waiting))
		marker.tooltip_text = sim.drm(room.type).name + " · Ждут %d · %s" % [int(alert.waiting), str(alert.label)]
		var width := marker.get_theme_font("font").get_string_size(marker.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 32.0
		var rect := Rect2(clampf(point.x - width * .5, available.position.x, available.end.x - width),
			point.y - 44., width, 44.)
		var lift := _marker_lift(rect, marks, mark_r)
		_queue_lift[alert.id] = lerpf(float(_queue_lift.get(alert.id, lift)), lift, 1.0 - exp(-6.0 * minf(dt, 1.0)))
		rect.position.y = maxf(available.position.y, rect.position.y - float(_queue_lift[alert.id]))
		if occupied.any(func(other): return other.grow(5.).intersects(rect)): continue
		if msg_box.visible and _active_notice() and msg_box.get_rect().grow(4.0).intersects(rect): continue
		if tut_box.visible and tut_box.get_rect().grow(4.0).intersects(rect): continue
		occupied.append(rect)
		marker.position = rect.position
		marker.size = rect.size
		marker.set_meta("room_id", alert.id)
		marker.show()
		if occupied.size() == QUEUE_MARKERS: break
	for i in range(occupied.size(), QUEUE_MARKERS): _queue_buttons[i].hide()

func _attention_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = Sim.Dispatch.incidents(sim)
	var state: Dictionary = sim.S
	var wave := Sim.Enteric.state(sim)
	if wave.get("phase") in ["warning", "active"]:
		var status := "Первые пациенты через %d дн. Подготовьте крыло и отдельный туалет." % maxi(0, int(wave.start_day) - int(state.day))
		if wave.phase == "active":
			var ill: Array = (state.pats + state.staff).filter(func(actor): return Sim.Enteric.contagious(actor))
			status = "Сейчас болеют %d · вылечено %d · %s" % [ill.size(), int(wave.cured), "Булькостоп готов" if wave.ready else "нужен Булькостоп"]
		entries.push_front({"action": "enteric", "title": "Турбобульк", "detail": status})
	if state.get("em") and not state.get("ambulance"):
		var remaining := maxi(0, int(state.em.until) - int(state.day))
		entries.append({"action": "intake", "title": "Вызов скорой",
			"detail": "Вылечено %d из %d · передано %d · осталось %d дн." %
				[int(state.em.cured), int(state.em.n), int(state.em.get("referred", 0)), remaining]})
	if int(state.day) % Sim.MONTH_DAYS >= Sim.MONTH_DAYS - 5:
		var forecast: Dictionary = sim.payroll_forecast()
		if forecast.reserve < 0:
			entries.append({"action": "payroll", "title": "Не хватает на выплаты",
				"detail": "Дефицит %s · до выплат %d дн." % [_money(ceili(-forecast.reserve)), Sim.MONTH_DAYS - int(state.day) % Sim.MONTH_DAYS]})
	return entries

func _attention_caption(action: String) -> String:
	match action:
		"poach": return "К предложению"
		"staff": return "К персоналу"
		"intake":
			if Sim.Expansion.preferred_intake(sim): return "К приёмному"
			return "Открыть приёмное" if "intake" in sim.L().rooms else "К вызову"
		"payroll": return "Посмотреть расчёт"
		"orderly": return "Нанять санитара"
		"dispatch": return "К диспетчерской"
		"town": return "Календарь города"
		"room": return "К очереди"
		"detour": return "Открыть совет"
		"enteric": return "К эпидкрылу"
		"power": return "К электросети"
		"inbox": return "Открыть письмо"
		"rooms": return "К кабинетам"
		_: return ""

func _open_attention_item(action: String, id := -1) -> void:
	game.cancel_modes()
	match action:
		"poach": show_inbox(InboxModal.POACH_ID)
		"staff": show_staff()
		"intake":
			var vehicle = sim.S.get("ambulance")
			var room = sim.room_by_id(vehicle.get("intake")) if vehicle else null
			if not room: room = Sim.Expansion.preferred_intake(sim)
			if room:
				_open_room(int(room.id))
			elif "intake" in sim.L().rooms:
				show_rooms(str(sim.drm("intake").name))
			else:
				show_goals()
		"payroll": show_payroll()
		"orderly": show_hire("orderly")
		"dispatch", "detour": show_attention()
		"town": show_town()
		"power": show_power()
		"inbox": show_inbox()
		"rooms": show_rooms()
		"enteric":
			var wing = sim.first_room(Sim.Enteric.WING)
			if wing: _open_room(int(wing.id))
			else: show_rooms(str(sim.drm(Sim.Enteric.WING).name))
		"room":
			if sim.room_by_id(id): _open_room(id)
			else: show_attention()

func _open_room(id: int) -> void:
	game.focus_room(id)
	show_sel({"k": "room", "id": id})

func show_attention() -> void:
	open_panel("attention")
	var desk = sim.first_room("dispatch")
	h3("Диспетчерская" if desk else "Требует внимания")
	if _compact_hud():
		row("Обзор больницы", [
			btn("Очереди", show_room_overview, "teal"),
			btn("Общий вид", func(): close_panel(); game.toggle_high_cam()),
			btn("Тепловая карта", func():
				var mode: String = game.view.cycle_heatmap()
				sim.msg("Тепловая карта · " + WorldView.HEATMAP_TITLES.get(mode, "Выкл"))
				close_panel())], str(Wave3Systems.season_info(sim).name))
	var free := 0
	var carrying := 0
	for worker in sim.S.staff:
		if Sim.Transport.available(sim, worker): free += 1
		if worker.get("transport_patient") != null: carrying += 1
	if "intake" in sim.L().rooms:
		row("Санитары на смене", [btn("Управление", show_transport_staff, "teal")],
			"Доступны для вызова %d · выполняют перевод %d" % [free, carrying])
	if desk:
		var worker = sim.staff_by_id(desk.staff)
		var name: String = str(worker.name) if worker else "Пост свободен"
		var duty := "На связи" if sim.staffReady(desk) else "Пост временно без связи"
		row(name, [btn("К посту", func(): _open_room(int(desk.id)))], duty)
	if sim.S.lv >= 1:
		panel_vb.add_child(btn("Календарь города", show_town, "teal"))
	panel_vb.add_child(btn("Разбор смены", show_duty_review, "teal"))
	var entries := _attention_entries()
	if entries.is_empty():
		small("Сейчас нерешённых проблем нет.")
		if desk and sim.S.get("last_dispatch"): small("Последнее объявление · " + str(sim.S.last_dispatch))
	for entry in entries:
		row(entry.title, _dispatch_actions(entry), entry.detail, null, int(entry.get("priority", 0)) >= 70)
	var detour: Dictionary = game.detours.worst(sim)     # advice, not a problem: the counter on the button leaves it out
	if not detour.is_empty():
		var room = sim.room_by_id(detour.id)
		h4("Совет")
		row("Долгий обход", [btn("К кабинету", func(): _open_room(int(room.id)), "teal")],
			"«%s»: от входа %d кл., напрямую — %d. Чем дольше пациенты идут, тем меньше больница лечит. %s" %
				[sim.drm(room.type).name, detour.way, detour.straight,
				"Короткий путь закрыли предметы в холле — их можно продать." if detour.furniture else
				"Оставляйте между кабинетами проход в две клетки; кабинет можно перестроить."])
	finish_panel()

func _dispatch_actions(entry: Dictionary) -> Array:
	var id: int = entry.get("target", entry.get("id", -1))
	match str(entry.get("kind", entry.get("action", ""))):
		"partner":
			return [btn("К пациенту", func(): game.focus_patient(id), "teal"),
				btn("Перевести +$%d" % Sim.Partner.FEE, func(): Sim.Partner.send(sim, id); show_attention(), "grn")]
		"partner_active": return [btn("К пациенту", func(): game.focus_patient(id), "teal")]
		"transport":
			var p = sim.pat_by_id(id)
			var actions := [btn("На карте", func(): game.focus_patient(id), "teal")]
			if not p or p.transport.carrier != null: return actions
			if not Sim.Transport.destination(sim, p):
				var kind: String = p.need
				var room = sim.first_room(kind)
				if room: actions.append(btn("К кабинету", func(): _open_room(room.id)))
				else: actions.append(btn("К строительству", func(): show_rooms(sim.drm(kind).name), "grn"))
			elif not sim.S.staff.any(func(s): return s.type == "orderly"):
				actions.append(btn("Нанять санитара", func(): show_hire("orderly"), "grn"))
			else:
				actions.append(btn("В приоритет", func(): Sim.Transport.prioritize(sim, id); show_attention(), "grn", p.transport.get("priority", false)))
			return actions
		"post":
			var post = sim.room_by_id(id)
			if not post: return []
			var parent: int = int(post.par) if post.get("par") else id
			var spare = sim.available_for_post(post)
			var actions := [btn("К кабинету", func(): _open_room(parent), "teal")]
			if spare:
				var worker_id: int = spare.id
				actions.append(btn("Направить %s" % str(spare.name).split(" ")[0], func():
					sim.assign_post(worker_id, id)
					show_attention(), "grn"))
			else:
				actions.append(btn("Нанять на пост", func(): show_hire(sim.drm(post.type).staff, id), "grn"))
			return actions
		"repair":
			return [btn("К аппарату", func(): _open_room(id), "teal"),
				btn("Срочный ремонт", func(): TycoonSystems.call_emergency_repair(sim, id); show_attention(), "grn")]
		"toilet_cleanup":
			return [btn("К туалету", func(): _open_room(id), "teal"),
				btn("Нанять завхоза", func(): show_hire("handyman"))]
		"hall_cleanup":
			return [btn("К месту", func():
				var columns: int = sim.S.w
				game.cam.focus = Vector3(posmod(id, columns) + .5, 0.0, floori(float(id) / columns) + .5)
				game.cam.apply()
				close_panel(), "teal"), btn("Нанять завхоза", func(): show_hire("handyman"))]
		"recovery": return [btn("К кабинету", func(): _open_room(id), "teal"),
			btn("Построить палату", func(): show_rooms(sim.drm("ward").name), "grn")]
		"queue": return [btn("К очереди", func(): _open_room(id), "teal")]
		"night_post": return [btn("К кабинету", func(): _open_room(id), "teal"), btn("График", show_roster, "grn")]
		"crisis": return [btn("К пациенту", func(): game.focus_patient(id), "teal")]
		"isolation": return [btn("К пациенту", func(): game.focus_patient(id), "teal"),
			btn("Вакцинация $200", func():
				var patient = sim.pat_by_id(id)
				if patient and patient.get("inf"): sim.vacc(id)
				show_attention(), "grn", sim.S.money < 200)]
		_:
			var action := str(entry.get("kind", entry.get("action", "")))
			return [btn(_attention_caption(action), func(): _open_attention_item(action, id), "teal")]

func show_transport_staff() -> void:
	open_panel("transport_staff")
	h3("Санитары")
	for worker in sim.S.staff:
		if worker.type != "orderly": continue
		var id: int = worker.id
		var dedicated: bool = worker.get("transport_duty", false)
		var active := _staff_delay(worker)
		if worker.get("transport_patient") != null: active = "Перевозит пациента"
		elif worker.state == "crisis" or worker.state == "escort": active = "Сопровождает пациента"
		elif worker.state == "morgue_run": active = "На маршруте морг — крематорий"
		elif worker.state == "clean": active = "Убирает отделение"
		elif worker.state in ["idle", "work"]: active = "Ожидает вызова"
		_staff_portrait_row(worker, "orderly", worker.name, [btn("Только перевозки" if dedicated else "Все обязанности", func():
			var selected = sim.staff_by_id(id)
			if selected: selected.transport_duty = not bool(selected.get("transport_duty", false))
			show_transport_staff(), "on" if dedicated else "")],
			"%s · навык %d · усталость %d%%" % [active, int(worker.skill), int(worker.fat)], panel_vb)
	panel_vb.add_child(btn("Нанять санитара", func(): show_hire("orderly"), "grn"))
	panel_vb.add_child(btn("К сводке", show_attention))
	finish_panel()

func show_payroll() -> void:
	open_panel("payroll")
	h3("Ближайшие выплаты")
	var forecast: Dictionary = sim.payroll_forecast()
	var days := Sim.MONTH_DAYS - int(sim.S.day) % Sim.MONTH_DAYS
	row("До выплат", "%d дн." % days)
	row("Текущий баланс", _money(int(sim.S.money)))
	row("Зарплаты", _money(int(forecast.wages)))
	row("Содержание", _money(int(forecast.maintenance)))
	row("Проценты", _money(int(forecast.interest)))
	row("Остаток после выплат", _money(roundi(forecast.reserve)), "", null, true, UIKit.DANGER if forecast.reserve < 0 else UIKit.ACCENT)
	if sim.L().get("loanMax"):
		panel_vb.add_child(btn("Банк", show_bank, "teal"))
	finish_panel()

func show_power() -> void:
	open_panel("power")
	h3("Электросеть")
	if sim.S.get("power_outage"):
		row("Авария электросети", [btn("Генератор за $350", func(): Wave3Systems.restore_power_paid(sim); show_power(), "grn", sim.S.money < 350)],
			"Завхоз может восстановить питание у щитка.")
	else:
		small("Питание в норме.")
	finish_panel()

func show_items(tab := "corridor") -> void:
	open_panel("items")
	h3("Предметы и оснащение")
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	tabs.add_child(btn("В коридор", func(): show_items("corridor"), "on" if tab == "corridor" else ""))
	tabs.add_child(btn("В кабинет", func(): show_items("addons"), "on" if tab == "addons" else ""))
	panel_vb.add_child(tabs)
	if tab == "addons":
		small("Выберите оборудование или декор и поставьте внутрь построенного кабинета.")
		var g_add := _grid()
		for aid in RoomAddons.ORDER:
			var ad: Dictionary = RoomAddons.CATALOG[aid]
			var addon_key: String = aid
			g_add.add_child(_card(str(ad.get("icon", "items")), str(ad.name), _money(int(ad.cost)), str(ad.desc), func(): game.pick_addon(addon_key), false, Color(str(ad.get("color", "#6e9b8f")))))
		finish_panel()
		return
	small("Выберите предмет и место в коридоре.")
	var g = _grid()
	for k in sim.D.items:
		var d: Dictionary = sim.D.items[k]
		var kk: String = k
		var icon: String = {"bench": "chair", "plant": "plant", "bin": "bin"}.get(k, "items")
		g.add_child(_card(icon, d.name, _money(int(d.cost)), "", func(): game.pick_item(kk), false, Color(d.get("color", "#90ae9e"))))
	finish_panel()

func show_room_addons(room_id: int) -> void:
	var room = sim.room_by_id(room_id)
	var base = RoomAddons.base_room(sim, room)
	if base == null:
		close_panel()
		return
	open_panel("room_addons", int(base.id))
	h3("🪴 Оснащение · " + str(sim.drm(str(base.type)).name))
	small("Предметы улучшают точность, уют, выносливость и не мешают проходу врачей.")
	var g_add := _grid()
	var bid: int = int(base.id)
	for aid in RoomAddons.ORDER:
		if not RoomAddons.allowed_in_room(aid, base):
			continue
		var ad: Dictionary = RoomAddons.CATALOG[aid]
		var cur_cnt: int = RoomAddons.count_in_room(sim, base, aid)
		var max_cnt: int = int(ad.get("max_per_room", 2))
		var full: bool = cur_cnt >= max_cnt or float(sim.S.money) < float(ad.cost)
		var sub_txt: String = "%s (%d/%d)" % [str(ad.desc), cur_cnt, max_cnt]
		var addon_key: String = aid
		g_add.add_child(_card(str(ad.get("icon", "items")), str(ad.name), _money(int(ad.cost)), sub_txt, func(): game.pick_addon(addon_key, bid), full, Color(str(ad.get("color", "#6e9b8f")))))
	panel_vb.add_child(btn("К кабинету", func(): show_sel({"k": "room", "id": bid})))
	finish_panel()

func show_hire(role := "", post_id := -1) -> void:
	open_panel("hire")
	h3("Наём персонала" if role == "" else str(sim.D.staff[role].name))
	var post = sim.room_by_id(post_id)
	var return_room: int = int(post.par) if post and post.get("par") else post_id
	if post: small("Назначение · " + str(sim.drm(post.type).name))
	var S: Dictionary = sim.S
	if not post:
		var filters := HFlowContainer.new()
		filters.add_theme_constant_override("h_separation", 5)
		filters.add_theme_constant_override("v_separation", 5)
		filters.add_child(btn("Все", func(): show_hire(), "on" if role.is_empty() else ""))
		for kind in sim.D.staff:
			var filter_role: String = kind
			filters.add_child(btn(str(sim.D.staff[kind].name), func(): show_hire(filter_role), "on" if kind == role else ""))
		panel_vb.add_child(filters)
	small("Репутация клиники  %d / 1000" % int(S.rep))
	for k in S.cands:
		if role != "" and k != role: continue
		h4(sim.D.staff[k].name)
		var arr: Array = S.cands[k]
		for i in arr.size():
			var c = arr[i]
			var kk: String = k
			var ii: int = i
			var estimate: Dictionary = sim.payroll_forecast(int(c.salary))
			var rank_lbl := StaffProfiles.rank_title(c, kk)
			var tr_lbl := TycoonSystems.trait_label(c)
			var tr_dsc := TycoonSystems.trait_desc(c)
			var detail := "%s · %s/мес\nПосле выплат %s" % [rank_lbl, _money(int(c.salary)), _money(roundi(estimate.reserve))]
			if tr_lbl != "": detail += "\n%s — %s" % [tr_lbl, tr_dsc]
			var requirement: int = sim.hire_reputation(kk, c)
			var eligible: bool = float(S.rep) >= requirement and (not post or sim.can_work_post(c, post, kk))
			if requirement > 0: detail += "\nТребуемая репутация %d из 1000" % requirement
			_skill_card(c, kk, c.name, [btn("Нанять" if eligible else "Пока недоступен", func():
				if post_id < 0:
					sim.hire(kk, ii)
					show_hire(role)
				elif sim.hire_for_post(post_id, ii):
					_open_room(return_room), "grn", not eligible)], detail)
	if post: panel_vb.add_child(btn("К кабинету", func(): _open_room(return_room)))
	finish_panel()

func _skill_txt(s) -> String:
	var x = int(floor(float(s.get("xp", 0.0)) * 100))
	return str(int(s.skill)) + (("  +" + str(x) + "%") if x > 0 else "")

func _skill_card(worker: Dictionary, role: String, title: String, actions: Array, description: String) -> void:
	var tile := PanelContainer.new()
	tile.add_theme_stylebox_override("panel", UIKit.box(UIKit.SURFACE, 13, 10, 9, UIKit.LINE))
	panel_vb.add_child(tile)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 7)
	tile.add_child(content)
	_staff_portrait_row(worker, role, title, actions, description, content)
	_skill_columns(worker, role, content)

func _staff_portrait_row(worker: Dictionary, role: String, title: String, actions: Array, description: String, parent: VBoxContainer) -> void:
	var texture := WorldView.StaffFaces.portrait(worker, role)
	if not texture:
		row(title, actions, description, parent, true)
		return
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 10)
	parent.add_child(heading)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UIKit.box(Color("#fbfaf5"), 9, 3, 3, UIKit.LINE))
	frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	heading.add_child(frame)
	var photo := TextureRect.new()
	photo.texture = texture
	photo.custom_minimum_size = Vector2(66, 76) if size.x < 510 else Vector2(78, 88)
	photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	photo.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	photo.set_meta("staff_portrait", true)
	frame.add_child(photo)
	var identity := VBoxContainer.new()
	identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(identity)
	var info := description.split("\n", false, 1)
	row(title, actions, info[0] if not info.is_empty() else "", identity, true)
	if info.size() > 1: small(info[1], parent)

func _skill_columns(worker: Dictionary, role: String, parent: VBoxContainer) -> void:
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 5)
	var defs := StaffProfiles.stat_defs(role)
	var values := StaffProfiles.stats_of(worker, role)
	for i in defs.size():
		var amount := clampf(float(values[i]), 0.0, 100.0)
		var tier := mini(4, floori(amount / 20.0))
		var title: String = defs[i][1]
		var ink: Color = [Color("#9c6a33"), Color("#8d6e35"), Color("#50797c"), Color("#287963"), Color("#265c83")][tier]
		var tile := PanelContainer.new()
		tile.add_theme_stylebox_override("panel", UIKit.box(UIKit.FIELD, 8, 6, 5))
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tile.custom_minimum_size.x = 68.0
		tile.tooltip_text = "%s · %d/100\n%s" % [title, int(amount), defs[i][2]]
		var content := VBoxContainer.new()
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_theme_constant_override("separation", 4)
		tile.add_child(content)
		var name := UIKit.label("%s %s" % [defs[i][0], title], 13, UIKit.TEXT, true)
		name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		name.custom_minimum_size.y = 33.0 if size.x < 530.0 else 20.0
		content.add_child(name)
		content.add_child(UIKit.SkillSegments.new(amount, ink))
		var rank := UIKit.label(["Основы", "Практика", "Уверенно", "Сильный навык", "Мастер"][tier], 12, ink, true)
		rank.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		content.add_child(rank)
		columns.add_child(tile)
	parent.add_child(columns)

func _add_staff_progress(worker: Dictionary) -> void:
	var skills := HBoxContainer.new()
	_skill_progress_tile(skills, "Опыт до повышения", float(worker.get("xp", 0.0)) * 100.0, Color("#527d9a"), int(worker.skill) >= 100)
	_skill_progress_tile(skills, "Силы на смену", 100.0 - float(worker.fat), UIKit.ACCENT, false)
	panel_vb.add_child(skills)

func _skill_progress_tile(parent: HBoxContainer, caption: String, value: float, ink: Color, maximum: bool) -> void:
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(UIKit.label("Навык полностью освоен" if maximum else caption, 14, UIKit.MUTED, true))
	var bar := ProgressBar.new()
	bar.custom_minimum_size.y = 7.0
	bar.show_percentage = false
	bar.value = 100.0 if maximum else clampf(value, 0.0, 100.0)
	bar.add_theme_stylebox_override("background", UIKit.box(UIKit.LINE, 3, 0, 0))
	bar.add_theme_stylebox_override("fill", UIKit.box(ink, 3, 0, 0))
	content.add_child(bar)
	parent.add_child(content)

func show_staff() -> void:
	sim.v17Init()
	var S: Dictionary = sim.S
	open_panel("staff")
	h3("Персонал (" + str(S.staff.size()) + ((" + " + str(S.away.size()) + " на курсах") if S.get("away") and S.away.size() else "") + ")")
	panel_vb.add_child(btn("График дежурств", show_roster, "teal"))
	panel_vb.add_child(btn("Резервная бригада", show_reserve, "teal"))
	var boost_ready := int(S.day) - int(S.get("morale_boost_day", -99)) >= 5
	row("🌡 Микроклимат коллектива", [btn("☕ Кофе-брейк $450", func(): TeamCohesion.boost_team_morale(sim); show_staff(), "grn", S.money < 450 or not boost_ready)], TeamCohesion.climate_summary(sim))
	var poach = S.get("poach_offer")
	if poach is Dictionary and not poach.is_empty():
		var left_p := maxi(0, int(poach.due) - int(S.day))
		row("🕵️ Переманивают: " + str(poach.staff_name), [
			btn("💼 Удержать $%d" % int(poach.cost), func(): TycoonSystems.retain_poached_staff(sim); show_staff(), "grn", S.money < int(poach.cost)),
			btn("Отпустить +$%d" % int(poach.comp), func(): TycoonSystems.release_poached_staff(sim); show_staff(), "red"),
		], "«%s» ждёт ответа (%d дн.)" % [str(poach.rival), left_p], null, true)
	var list: Array = S.staff.duplicate()
	list.sort_custom(func(a, b): return int(a.get("room") != null or a.type == "handyman") < int(b.get("room") != null or b.type == "handyman"))
	for s in list:
		var r = sim.room_by_id(s.get("room"))
		var c: Array = sim.COURSE[s.type]
		var where = ""
		if s.get("transport_patient") != null: where = "перевозит пациента"
		elif s.type == "orderly" and s.get("transport_duty"): where = "дежурит на перевозках"
		elif s.state in Sim.Duty.STATES: where = "вне смены"
		elif s.state == "staff_wc": where = "санитарный перерыв"
		elif s.state == "round_visit": where = "на обходе"
		elif r: where = "👔 Главврач" if r.type == "chief" else (("🔄 подменяет: " if s.get("cover") else "") + sim.drm(r.type).name)
		elif s.state == "class_study": where = "🎓 в Учебном классе"
		elif s.state == "read": where = "📚 в библиотеке"
		elif s.type in ["handyman", "orderly"]: where = "обход"
		elif s.id in sim.S.get("reserve_team", {}).values(): where = "резервная бригада"
		else: where = "свободен для назначения"
		var bs = []
		var sid: int = s.id
		bs.append(btn("✋", func(): game.start_claw(sid), "teal"))
		if s.get("raise_wanted"):
			bs.append(btn("👑 +$120", func(): TycoonSystems.grant_raise(sim, sid); show_staff(), "grn"))
		if s.skill < 100 and sim.first_room("classroom") != null and s.state != "class_study":
			bs.append(btn("Класс $650", func(): Wave3Systems.enroll_in_classroom(sim, sid); show_staff(), "grn", S.money < 650 or sim.staff_engaged(s)))
		elif s.skill < 100:
			bs.append(btn("🎓 $" + str(int(c[0])), func(): sim.sendCourse(sid); show_staff(), "", S.money < c[0]))
		if s.type in ["doctor", "nurse"]: bs.append(btn("Профиль", func(): show_spec(sid)))
		bs.append(btn("✖", func(): sim.fire(sid); show_staff(), "red"))
		var tr_s := TycoonSystems.trait_label(s)
		var rank_s := StaffProfiles.rank_title(s)
		var record := PackedStringArray()
		if s.has("cases_cured") or s.has("cases_failed"):
			record.append("Вылечено %d, неудач %d" % [int(s.get("cases_cured", 0)), int(s.get("cases_failed", 0))])
		if s.type == "orderly": record.append("Перевозок %d" % int(s.get("transfers", 0)))
		if s.type == "dispatcher": record.append("Вызовов %d · Перенаправлено %d" % [int(s.get("calls", 0)), int(s.get("redirected", 0))])
		var cof_s := (" · ☕ Кофе +" + ("38%" if str(s.get("trait", "")) == "coffee_addict" else "20%")) if TraitBehaviors.has_coffee_boost(sim, s) else ""
		var rom_s := " · 💘 Свидание" if TraitBehaviors.is_in_romance_lock(sim, s) else ""
		var insp := " · ❤️ Окрылён (+25%)" if float(s.get("inspired_until", 0.0)) > float(S.get("t", 0.0)) else ""
		var summary := "%s · %s/мес\n%s%s%s%s" % [rank_s, _money(int(s.salary)), where, cof_s, rom_s, insp]
		if not record.is_empty(): summary += "\n" + " · ".join(record)
		_skill_card(s, s.type, StaffProfiles.staff_type_title(s, s.type, sim) + " " + s.name + ((" · " + sim.SPEC[s.spec].n) if s.get("spec") else "") + ((" · " + tr_s) if tr_s != "" else ""), bs, summary)
	for a in S.get("away", []):
		row("🎓 " + a.s.name, null, "На курсах до дня " + str(int(a.back)) + " · +" + str(int(a.gain)) + " навыка" + ((" · " + sim.SPEC[a.spec].n) if a.get("spec") else ""))
	small("Курсы повышают навык. В разделе «Профиль» врачи и медсёстры выбирают специализацию.")
	finish_panel()

func show_reserve() -> void:
	open_panel("reserve")
	h3("Резервная бригада")
	var team := Sim.Reserve.members(sim)
	var job: Dictionary = sim.S.get("reserve_mission", {})
	if not job.is_empty():
		var team_room = sim.room_by_id(job.room)
		var buttons := [btn("Отозвать", func(): Sim.Reserve.recall(sim); show_reserve(), "teal")]
		if team_room:
			var id: int = team_room.id
			buttons.append(btn("На карте", func(): game.focus_room(id)))
		row("Подмена · " + str(job.name), buttons, "Бригада завершает начатый приём перед возвращением.")
	else:
		small("Назначьте врача и медсестру. Свободные сотрудники резерва ждут распоряжения. Перевод с рабочего поста возможен между приёмами.")
	for role in Sim.Reserve.ROLES:
		var current = sim.staff_by_id(team.get(role))
		var key: String = role
		h4(sim.D.staff[key].name)
		if current:
			_staff_portrait_row(current, current.type, current.name, [btn("Снять", func(): Sim.Reserve.choose(sim, key, -1); show_reserve(), "", not job.is_empty())],
				"В резервной бригаде", panel_vb)
		if job.is_empty():
			var any_candidate := false
			for worker in sim.S.staff:
				if worker.type != role or worker.id == team.get(role): continue
				any_candidate = true
				var id: int = worker.id
				var room = sim.room_by_id(worker.room)
				_staff_portrait_row(worker, worker.type, worker.name, [btn("Выбрать", func(): Sim.Reserve.choose(sim, key, id); show_reserve())],
					str(sim.drm(room.type).name) if room else "Свободный сотрудник", panel_vb)
			if not any_candidate and not current: small("Наймите сотрудника этой специальности.")
	if job.is_empty():
		h4("Куда отправить")
		var options := Sim.Reserve.options(sim)
		if options.is_empty(): small("Подмена доступна в приёмном и терапии, когда есть свободное рабочее место и проход к нему.")
		for option in options:
			var room: Dictionary = sim.room_by_id(option.id)
			var id: int = room.id
			var title: String = sim.drm(room.type).name
			if int(room.get("nS", 1)) > 1: title += " · место %d" % (int(room.slot) + 1)
			row(title, [btn("Направить", func(): Sim.Reserve.deploy(sim, id); show_reserve(), "grn")],
				"Ждут %d · клетка %d, %d" % [int(option.queued), int(room.x), int(room.y)])
	panel_vb.add_child(btn("К персоналу", show_staff))
	finish_panel()

func show_spec(id) -> void:
	var s = sim.staff_by_id(id)
	if s == null: return
	var c: Array = sim.COURSE[s.type]
	open_panel("spec", id)
	h3("⚕ Специализация: " + s.name)
	_staff_portrait_row(s, s.type, s.name, [], StaffProfiles.rank_title(s), panel_vb)
	small("Курс стоит $" + str(int(c[0] * 2)) + " и длится " + str(int(c[1] + 3)) + " дн. После выпуска сотрудник занимает посты своей специальности.")
	for k in sim.SPEC:
		var kk: String = k
		if sim.SPEC[k].role != s.type: continue
		var names: Array = sim.SPEC[k].rooms.map(func(t): return sim.drm(t).name)
		var required: int = sim.SPEC[k].skill
		var available: bool = sim.course_price(s, kk) >= 0 and not sim.staff_engaged(s)
		var choices := [btn("Выездной курс", func(): sim.specCourse(id, kk); show_staff(), "grn", not available or sim.S.money < c[0] * 2)]
		if sim.first_room("classroom"):
			choices.append(btn("В классе за $1400", func(): Wave3Systems.enroll_in_classroom(sim, int(id), -1, kk); show_staff(),
				"teal", not available or sim.S.money < 1400))
		row(sim.SPEC[k].n, choices,
			"Навык от %d · %s" % [required, ", ".join(names)], null, true)
	finish_panel()

func show_goals() -> void:
	var S: Dictionary = sim.S
	if S.has("challenge"):
		show_challenge_goals()
		return
	var g: Dictionary = sim.L().goals
	var l: Dictionary = sim.L().lose
	var ok = func(a, b): return "✅ " if a >= b else "⬜ "
	open_panel("goals")
	if LevelMissions.is_enabled(sim):
		var in_cnt: int = LevelMissions.active_inbox_count(sim)
		var st_m2: Dictionary = LevelMissions.state(sim)
		var stg_n: int = mini(3, int(st_m2.get("stage", 0)) + 1)
		var stg_txt: String = "Все этапы пройдены (3/3)" if int(st_m2.get("stage", 0)) >= 3 else ("Этап клиники %d/3 · Активных писем: %d" % [stg_n, in_cnt])
		row("✉ Задания и миссии уровня", [
			btn("⛶ На весь экран", func(): _inbox_fullscreen = true; show_inbox(-1, "inbox"), "grn"),
			btn("🗺 Все этапы", func(): _inbox_fullscreen = true; show_inbox(-1, "stages"), "teal"),
			btn("🏗 Крылья", show_wings, "teal"),
		], stg_txt, null, true)
	_show_stars_block(S)
	if S.get("power_outage") != null:
		row("⚡ Авария электросети!", [btn("⚡ Дизель-генератор $350", func(): Wave3Systems.restore_power_paid(sim); show_goals(), "grn", S.money < 350)], "Свет мигает, аппараты замедлены! Пошлите завхоза к щитку или включите резерв", null, true)
	var inf_cnt: int = S.pats.filter(func(p): return p.get("inf") and p.state != "dead").size()
	if S.get("epi") != null or inf_cnt > 0:
		var v_cost := mini(900, maxi(150, inf_cnt * 150))
		row("🦠 Эпидемия: заражённых %d" % inf_cnt, [btn("💉 Вакцинация $%d" % v_cost, func(): Wave3Systems.mass_vaccinate(sim); show_goals(), "grn", inf_cnt == 0 or S.money < v_cost)], "Заразные чихают и передают инфекцию очереди!", null, true)
	var ghosts_g: Array = S.get("ghosts", [])
	if not ghosts_g.is_empty():
		row("👻 Призраков в коридоре: %d" % ghosts_g.size(), [btn("Экзорцизм $150", func(): TycoonSystems.exorcise_all_ghosts(sim); show_goals(), "teal", S.money < 150)], "Санитары и завхозы ловят их бесплатно (+$250)", null, true)
	var poach_g = S.get("poach_offer")
	if poach_g is Dictionary and not poach_g.is_empty():
		row("🕵️ Переманивают: " + str(poach_g.staff_name), [btn("💼 Удержать $%d" % int(poach_g.cost), func(): TycoonSystems.retain_poached_staff(sim); show_goals(), "grn", S.money < int(poach_g.cost))], "Конкурент: «%s»" % str(poach_g.rival), null, true)
	var sea := Wave3Systems.season_info(sim)
	row("%s Сезон: %s" % [str(sea.icon), str(sea.name)], [btn("🌡 Климат", func(): if game and game.view: game.view.set_heatmap("temp"); _hud(); close_panel(), "blue")], str(sea.desc))
	var bio: Dictionary = ClinicBiomes.for_sim(sim)
	row("🗺 Регион: %s" % str(bio.get("badge", "")), "Климат %+.1f°C" % ClinicBiomes.temp_offset(sim), "Наука ×%.2f · Доплата за ЧП +$%d" % [ClinicBiomes.research_mul(sim), ClinicBiomes.emergency_bonus(sim)])
	var vip_cool := int(S.day) - int(S.get("vip_invite_day", -99)) >= 10
	var last_rep = S.get("last_vip_report")
	var vip_btns := []
	vip_btns.append(btn("🎩 Пригласить VIP", func(): VipVisits.invite_vip(sim); show_goals(), "teal", S.get("vip") != null or S.rooms.size() < 2 or not vip_cool))
	if last_rep is Dictionary and not last_rep.is_empty():
		vip_btns.append(btn("📋 Отчёт (%d/100)" % int(last_rep.get("score", 0)), func(): show_vip_report(last_rep), "blue"))
	var vip_hint: String = "Идёт инспекция — наблюдайте за гостем в клинике" if S.get("vip") != null else ("Прошлый визит: %d/100" % int(last_rep.get("score", 0)) if last_rep is Dictionary and not last_rep.is_empty() else "Пригласите инспектора, мэра или звезду на обход кабинетов")
	row("🎩 Комиссия и VIP-визит", vip_btns, vip_hint)
	_show_contracts(S)
	if int(S.lv) >= 1 and not S.get("sandbox") and not S.has("challenge"):
		row("Городские дежурства", [btn("Открыть календарь", show_town, "teal")], "Заявки от организаторов городских событий")
	_show_shady_deals(S)
	row("📱 Карачун-Грам и радио", [btn("📱 Лента и эфир", show_social, "teal"), btn("🧬 Наука", show_tech_tree, "blue")], "Соцсети, громкоговорящее радио и дерево технологий")
	var ach_n := _unlocked_ach_set().size()
	row("📊 Отчёты и награды", [btn("📊 Графики", show_analytics), btn("🏅 Медали %d/%d" % [ach_n, Wave3Systems.ACHIEVEMENTS.size()], show_achievements), btn("🏆 Премии", func(): show_awards())], "Помесячная аналитика, достижения и «Золотой шприц»")
	h3("🎯 Цели: " + sim.L().name)
	row(ok.call(S.cured, g.cured) + "Вылечить пациентов", str(int(S.cured)) + "/" + str(int(g.cured)))
	row(ok.call(sim.netCash(), g.money) + "Баланс" + (" (за вычетом кредита)" if sim.gnum(S, "loan", 0) else ""), "$" + str(int(sim.netCash())) + "/$" + str(int(g.money)))
	row("Репутация %d / %d" % [roundi(S.rep), int(g.rep)], [btn("Что повлияло", show_reputation, "teal")])
	if g.get("value"): row(ok.call(sim.hospValue(), g.value) + "Стоимость больницы", "$" + str(int(sim.hospValue())) + "/$" + str(int(g.value)))
	var forecast: Dictionary = sim.payroll_forecast()
	var days := Sim.MONTH_DAYS - int(S.day) % Sim.MONTH_DAYS
	row("После ближайших выплат", "$%d" % roundi(forecast.reserve), "До выплат %d дн. · прогноз по текущему балансу" % days, null, false,
		UIKit.DANGER if forecast.reserve < 0 else null)
	if sim.gnum(S, "loan", 0): row("Кредит", "$" + str(int(S.loan)))
	if S.get("em"): _ambulance_rows()
	if S.get("epi"): row("🦠 Заражённых", str(S.pats.filter(func(p): return p.get("inf")).size()))
	if sim.L().get("locked"): row("🔬 Очки исследований", str(int(floor(S.get("rp", 0)))))
	h4("Поражение если")
	small("Смертей ≥ " + str(int(l.deaths)) + " (сейчас " + str(int(S.deaths)) + ") · репутация < " + str(int(l.rep)) + " · 2 месяца подряд долг больше $10 000")
	sim.v18Init()
	row("😠 Ушли не дождавшись", str(int(S.v18.left)) + " (−$" + str(int(S.v18.lost)) + ")")
	small("Терпение падает от длинных очередей и долгого ожидания; лавки, растения, батареи, автомат с напитками и высокий рейтинг его сохраняют.")
	row("🏆 Рейтинг больниц: " + str(sim.myRank()) + " место из 5", [btn("Таблица", show_rank)])
	finish_panel()

func _show_contracts(S: Dictionary) -> void:
	h4("📋 Задания больницы")
	var active := Sim.ShiftContracts.active_info(S)
	var history := Sim.ShiftContracts.history(S)
	if active.is_empty():
		small("Сейчас нет активного задания. Задания необязательны и не влияют на условия победы.")
	else:
		var card := PanelContainer.new()
		var style := UIKit.chip_style(UIKit.ACCENT_SOFT)
		style.content_margin_left = 12; style.content_margin_right = 12
		style.content_margin_top = 10; style.content_margin_bottom = 10
		card.add_theme_stylebox_override("panel", style)
		panel_vb.add_child(card)
		var content := VBoxContainer.new()
		card.add_child(content)
		h4(active.title, content)
		small(active.description, content)
		var meter := ProgressBar.new()
		meter.max_value = active.target
		meter.value = active.progress
		meter.show_percentage = false
		meter.custom_minimum_size.y = 8
		meter.add_theme_stylebox_override("background", UIKit.chip_style(UIKit.FIELD))
		meter.add_theme_stylebox_override("fill", UIKit.chip_style(Color("#50baac")))
		content.add_child(meter)
		small("%d/%d%s  ·  осталось %d дн.  ·  грант $%d" % [active.progress, active.target, active.unit, active.days_left, active.reward], content)
	for item in history:
		small(("✓  " + item.title + "  ·  +$" + str(item.reward)) if item.completed else ("—  " + item.title + "  ·  срок истёк"))

func _show_stars_block(S: Dictionary) -> void:
	var cur_stars := int(S.get("stars", 0))
	h4("⭐ Звёздный рейтинг: " + TycoonSystems.stars_badge(cur_stars))
	var targets := TycoonSystems.star_targets(sim)
	var upg := TycoonSystems.upgraded_rooms_count(sim)
	for t in targets:
		var sn: int = int(t.star)
		var done := cur_stars >= sn
		var req := "Вылечить %d · Баланс $%d · Реп. %d" % [int(t.cured), int(t.money), int(t.rep)]
		if int(t.upgraded) > 0:
			req += " · Кабинетов Ур. II+: %d/%d" % [upg, int(t.upgraded)]
		row(("✅ " if done else "⭐ ") + "%d звезда" % sn, "Получена" if done else "В процессе", req)

func _show_shady_deals(S: Dictionary) -> void:
	h4("💼 Коммерческие и серые сделки")
	var active = S.get("shady_active")
	if active is Dictionary and not active.is_empty():
		var left := maxi(0, int(active.due) - int(S.day))
		row(str(active.title), "%d/%d · %d дн." % [int(active.progress), int(active.target), left], "Бонус по завершении: +$%d" % int(active.reward), null, true)
		return
	var deals := TycoonSystems.available_shady_deals(sim)
	if deals.is_empty():
		var wait_d := maxi(1, int(S.get("shady_cd_day", 0)) - int(S.day))
		small("Новые неофициальные предложения поступят через %d дн." % wait_d)
		return
	for d in deals:
		var did := str(d.id)
		row(str(d.title), [btn("Подписать", func(): TycoonSystems.accept_shady_deal(sim, did); show_goals(), "grn")], str(d.desc))

func show_town() -> void:
	open_panel("town")
	h3("Городской календарь")
	if sim.S.lv >= 1: panel_vb.add_child(btn("Карта города и специализация", show_city_map, "teal"))
	var calendar: Dictionary = sim.S.get("town_events", {})
	var event: Dictionary = calendar.get("current", {})
	if event.is_empty():
		small("Город пришлёт приглашение, когда у больницы будет опыт хотя бы шести выписок." if sim.S.cured < 6
			else "Новых городских дежурств пока нет.")
	else:
		var info: Dictionary = Sim.Town.EVENTS[event.kind]
		var id: int = event.id
		h4(str(info.title))
		small(str(info.detail))
		row("Старт", "День %d" % (int(event.start) + 1))
		row("Итоги", "День %d" % (int(event.due) + 1), "Премия $%d за лечение как минимум двух участников." % int(info.reward))
		var room = sim.first_room(info.room)
		var category: String = sim.drm(info.room).name
		row("Подготовка", [btn("К кабинету" if room else "К строительству", func():
			if room: _open_room(int(room.id))
			else: show_rooms(category), "teal")],
			"Нужен рабочий кабинет · " + category)
		if sim.S.day < event.start:
			panel_vb.add_child(btn("Отменить участие" if event.accepted else "Взять дежурство", func():
				Sim.Town.accept(sim, id, not event.accepted)
				show_town(), "on" if event.accepted else "grn"))
		elif event.accepted:
			row("Ход дежурства", "%d / 3 вылечено" % int(event.cured), "Прибыло %d из 3" % int(event.arrived))
		else:
			small("Приём заявок на это дежурство завершён.")
	if not calendar.get("history", []).is_empty():
		h4("Прошедшие дежурства")
		for entry in calendar.history:
			row(Sim.Town.EVENTS[entry.kind].title, str(entry.status),
				"День %d · вылечено %d из 3" % [int(entry.day) + 1, int(entry.cured)])
	finish_panel()

func show_city_map() -> void:
	open_panel("city_map")
	h3("Карта города")
	var profile: String = sim.S.get("city_profile", "")
	var cooldown := maxi(0, int(sim.S.get("city_change_at", 0)) - int(sim.S.day))
	var map := GridContainer.new()
	var locations := {}
	map.columns = 2
	map.add_theme_constant_override("h_separation", 8)
	map.add_theme_constant_override("v_separation", 8)
	panel_vb.add_child(map)
	for entry in [["diagnostics", "Северная поликлиника"], ["trauma", "Городской стадион"], ["home", "Больница «Карачун»"], ["planned", "Театр «Занавес»"]]:
		var id: String = entry[0]
		var marker := btn(str(entry[1]), func():
			if id == "home":
				game.home_cam()
				close_panel()
			else:
				panel_scroll.ensure_control_visible(locations[id]), "on" if id == profile else "teal")
		marker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		map.add_child(marker)
	small("Партнёры направляют пациентов при репутации от 420, когда профильный кабинет работает и очередь короткая.")
	if cooldown > 0: small("Сменить профиль можно через %d дн." % cooldown)
	for kind in Sim.City.PROGRAMS:
		var info: Array = Sim.City.PROGRAMS[kind]
		var id: String = kind
		var desc := "%s · нужен кабинет «%s»" % [info[1], sim.drm(info[2]).name]
		if id == "planned" and sim.S.get("troupe"):
			desc += " · следующий визит труппы %d из 3" % (int(sim.S.troupe.episode) + 1)
		locations[id] = row(info[0], [btn("Текущий профиль" if profile == id else "Выбрать", func():
			Sim.City.select(sim, id)
			show_city_map(), "on" if profile == id else "grn",
			profile == id or cooldown > 0 or sim.S.has("challenge"))], desc)
	finish_panel()

func show_roster() -> void:
	open_panel("roster")
	h3("График дежурств")
	var active := Sim.Duty.enabled(sim)
	row("Сейчас %s" % Sim.Duty.clock_text(sim), [btn("Смены включены" if active else "Включить смены", func():
		sim.S.use_roster = not active
		sim.S.erase("roster_next")
		show_roster(), "on" if active else "grn", sim.S.has("challenge"))],
		"Ночная смена 22:00–06:00 · обход 06:00–14:00. Автографик в первую очередь оставляет персонал в приёмном, реанимации и палатах.")
	for s in sim.S.staff:
		if s.type not in Sim.Duty.ROLES: continue
		var sid: int = s.id
		var r = sim.room_by_id(s.room)
		var coverage := str(sim.drm(r.type).name) if r else "Свободный сотрудник"
		match s.state:
			"shift_exit": coverage += " · уходит домой"
			"shift_home": coverage += " · дома"
			"round_visit": coverage += " · на обходе"
		_staff_portrait_row(s, s.type, s.name, [
			btn(Sim.Duty.mode_title(s), func():
				var worker = sim.staff_by_id(sid)
				if worker: Sim.Duty.cycle_mode(sim, worker)
				show_roster(), "teal"),
			btn("Карточка", func(): show_sel({"k": "staff", "id": sid}))], coverage, panel_vb)
	finish_panel()

func show_duty_review() -> void:
	open_panel("duty_review")
	h3("Разбор смены")
	var review: Dictionary = sim.S.get("duty_review", {})
	var previous: Array = review.get("last", [])
	var current: Array = review.get("active", [])
	var findings: Array = previous if not previous.is_empty() else current
	if findings.is_empty(): small("Заметных задержек и сбоев за смену пока нет.")
	else: h4("Прошлая смена" if not previous.is_empty() else "Текущая смена")
	for item in findings:
		var id: int = item.target
		var patient: bool = item.kind in ["transport", "crisis"]
		var entity = sim.pat_by_id(id) if patient else sim.room_by_id(id)
		var actions: Array = []
		if entity:
			actions.append(btn("К пациенту" if patient else "К кабинету", func():
				if patient: game.focus_patient(id)
				else: _open_room(id)))
		elif not item.get("route", []).is_empty():
			actions.append(btn("Пройденный маршрут", func():
				open_panel("duty_route")
				h3(str(item.title))
				for visit in item.route: row("День %d" % int(visit.day), null, str(visit.text))
				panel_vb.add_child(btn("К разбору смены", show_duty_review))
				finish_panel()))
		row(str(item.title), actions, str(item.detail))
	finish_panel()

func show_mentoring(id: int) -> void:
	var mentor = sim.staff_by_id(id)
	if not mentor: return
	open_panel("mentoring", id)
	h3("Учебная смена")
	_staff_portrait_row(mentor, mentor.type, str(mentor.name), [], "Наставник · " + StaffProfiles.rank_title(mentor), panel_vb)
	var lesson: Dictionary = mentor.get("coaching", {})
	if not lesson.is_empty():
		var student = sim.staff_by_id(lesson.student)
		var progress := "Разобрано случаев %d из 8 · до дня %d" % [int(lesson.sessions), int(lesson.until) + 1]
		if student and not lesson.get("in_room", false): progress = "Идёт в кабинет наставника"
		if student:
			_staff_portrait_row(student, student.type, str(student.name), [btn("Завершить", func(): Sim.Mentor.stop(sim, id); show_mentoring(id))], progress, panel_vb)
		else:
			row("Стажёр", [btn("Завершить", func(): Sim.Mentor.stop(sim, id); show_mentoring(id))], progress)
	else:
		var candidates := Sim.Mentor.trainees(sim, mentor)
		small("Стажёр присутствует на приёмах и получает опыт за каждый завершённый случай. Во время обучения наставник работает на 14% медленнее.")
		if candidates.is_empty(): small("Нужен свободный сотрудник той же профессии с навыком на 12 пунктов ниже.")
		for worker in candidates:
			var sid: int = worker.id
			_staff_portrait_row(worker, worker.type, worker.name, [btn("Начать смену", func(): Sim.Mentor.start(sim, id, sid); show_mentoring(id), "grn")],
				"Навык %d · %s" % [int(worker.skill), StaffProfiles.rank_title(worker)], panel_vb)
	panel_vb.add_child(btn("К карточке сотрудника", func(): show_sel({"k": "staff", "id": id})))
	finish_panel()

func show_social() -> void:
	var S: Dictionary = sim.S
	open_panel("social")
	h3("📱 Карачун-Грам и PR-служба")
	var pr_active := float(S.get("pr_until", 0.0)) > float(S.get("t", 0.0))
	var pr_days := ceili((float(S.get("pr_until", 0.0)) - float(S.get("t", 0.0))) / sim.DAY) if pr_active else 0
	var feed: Array = S.get("social_feed", [])
	var has_bad := feed.any(func(p): return bool(p.get("bad", false)))
	row("🧹 Удалить скандальный пост", [btn("Зачистить $800", func(): TycoonSystems.pr_scrub_scandal(sim); show_social(), "grn", S.money < 800 or not has_bad)], "+10 к репутации · убирает свежий негатив из ленты")
	row("📣 Рекламная кампания", [btn("Запустить $1500" if not pr_active else ("Идёт (%d дн.)" % pr_days), func(): TycoonSystems.pr_ad_campaign(sim); show_social(), "teal", S.money < 1500 or pr_active)], "+25% притока пациентов на 10 дней и +8 репутации")
	var pa_ready := int(S.day) - int(S.get("pa_boost_day", -99)) >= 2
	var last_rad := str(S.get("last_radio", "Эфир спокоен: играет мягкий больничный лаунж."))
	row("📻 Громкая связь больницы", [btn("📻 Бодрящий эфир", func(): Wave3Systems.broadcast_pa_boost(sim); show_social(), "grn", not pa_ready)], last_rad)
	var vip_ready := int(S.day) - int(S.get("vip_invite_day", -99)) >= 10
	var rep_soc = S.get("last_vip_report")
	var soc_vbtns := [btn("🎩 Пригласить VIP", func(): VipVisits.invite_vip(sim); show_social(), "teal", S.get("vip") != null or S.rooms.size() < 2 or not vip_ready)]
	if rep_soc is Dictionary and not rep_soc.is_empty():
		soc_vbtns.append(btn("📋 Итоги %d/100" % int(rep_soc.get("score", 0)), func(): show_vip_report(rep_soc), "blue"))
	row("🎩 Ревизия и звёздный обход", soc_vbtns, "Высокая оценка (60+) приносит грант и всплеск популярности")
	h4("Свежие посты посетителей")
	if feed.is_empty():
		small("Пока тихо: пациенты ещё не начали фотографировать коридоры. Держите чистоту и уют!")
	for post in feed:
		var delta := int(post.get("rep", 0))
		var tag := ("%+d реп." % delta) if delta != 0 else ""
		var col = UIKit.DANGER if post.get("bad") else UIKit.ACCENT
		row("📸 " + str(post.get("author", "Пациент")), tag, str(post.get("text", "")), null, false, col)
	finish_panel()

func show_rank() -> void:
	var a: Array = sim.ranking()
	var rk = 0
	for i in a.size():
		if a[i].get("me"): rk = i
	open_panel("rank")
	h3("🏆 Рейтинг больниц")
	for i in a.size():
		var hb = row(str(i + 1) + ". " + a[i].name, str(int(a[i].v)))
		if a[i].get("me"): hb.get_child(0).get_child(0).add_theme_color_override("font_color", UIKit.ACCENT)
	small("Индекс = репутация, вылеченные и стоимость больницы. Место " + str(rk + 1) + " → поток пациентов ×" + ("%.2f" % sim.RANK_MUL[rk]) + ". Чем выше место, тем больше пациентов и состоятельных клиентов.")
	finish_panel()

func show_menu() -> void:
	open_panel("menu")
	h3("Меню")
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	for entry in [["game", "Игра"], ["clinic", "Клиника"], ["settings", "Настройки"]]:
		var section: String = entry[0]
		var tab := btn(entry[1], func():
			menu_section = section
			show_menu()
			panel_scroll.set_deferred("scroll_vertical", 0), "on" if menu_section == section else "")
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tabs.add_child(tab)
	panel_vb.add_child(tabs)
	match menu_section:
		"clinic": _menu_clinic()
		"settings": _menu_settings()
		_: _menu_game()
	finish_panel()

func _menu_game() -> void:
	var S: Dictionary = sim.S
	row("Карта Карачуна", [btn("Открыть", func(): close_panel(); game.show_levels(), "grn")], "Кампания, песочница и испытания")
	var sl_btns := []
	for si in 3:
		var slot_idx: int = si
		var has_sl: bool = game.has_save_in_slot(int(S.lv), slot_idx)
		var lbl_sl := "Слот %d%s" % [slot_idx + 1, " ●" if has_sl else ""]
		sl_btns.append(btn(lbl_sl, func(): game.set_save_slot(slot_idx); show_menu(), "on" if game.active_slot == slot_idx else ""))
	row("Слот сохранения", sl_btns, "● — в слоте есть сохранение текущего уровня")
	row("Сохранения", [btn("Сохранить", func(): game.save_game(false); close_panel(), "grn"), btn("Загрузить", func(): game.load_game(); close_panel())])
	row("Сохранения в JSON", [btn("Импорт", func(): game.import_clipboard(); close_panel()), btn("Экспорт", func(): game.export_clipboard())])
	row("Журнал событий", [btn("Открыть", show_journal)])
	row("Требует внимания", [btn("Проверить", show_attention)])

func _menu_clinic() -> void:
	var S: Dictionary = sim.S
	var hn_box := HBoxContainer.new()
	hn_box.add_theme_constant_override("separation", 6)
	var hn_ed := LineEdit.new()
	hn_ed.text = Wave3Systems.hospital_name(sim)
	hn_ed.max_length = 32
	hn_ed.custom_minimum_size = Vector2(240, 46)
	hn_ed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hn_box.add_child(hn_ed)
	hn_box.add_child(btn("Вывеска", func(): Wave3Systems.set_hospital_name(sim, hn_ed.text); show_menu(), "teal"))
	row("Название клиники", hn_box, "Отображается на уличной стеле перед входом")
	if sim.L().get("loanMax"): row("Банк / кредит", [btn("🏦", show_bank)])
	var mc: float = 0.6 if S.get("minCh") == null else float(S.minCh)
	var bs = []
	for v in [0.4, 0.6, 0.75]:
		var vv: float = v
		bs.append(btn(str(int(v * 100)) + "%", func(): S.minCh = vv; show_menu(), "on" if absf(mc - v) < 0.001 else ""))
	row("Лечить при шансе ≥", bs)
	var pk := TycoonSystems.price_mul(sim)
	var pbs := []
	for pol in TycoonSystems.PRICE_POLICIES:
		var kv := float(pol.k)
		var lbl := ("−20%" if kv < 0.9 else ("100%" if kv < 1.1 else ("+25%" if kv < 1.35 else "+50%")))
		pbs.append(btn(lbl, func(): TycoonSystems.set_price_policy(sim, kv); show_menu(), "on" if absf(pk - kv) < 0.02 else ""))
	row("Цены на лечение", pbs)
	var cur_diff := TycoonSystems.diff_mode(sim)
	var dbs := []
	for dk in TycoonSystems.DIFF_ORDER:
		var mode_k: String = dk
		dbs.append(btn(str(TycoonSystems.DIFFICULTIES[mode_k].label), func(): TycoonSystems.set_difficulty(sim, mode_k); show_menu(), "on" if cur_diff == mode_k else ""))
	row("Сложность", dbs, str(TycoonSystems.DIFFICULTIES[cur_diff].desc))
	row("Карачун-Грам и PR", [btn("📱 Лента", show_social), btn("📊 Аналитика", show_analytics), btn("🏅 Медали", show_achievements)])

func _menu_settings() -> void:
	var scale_buttons := []
	for value in [90, 100, 110]:
		var percent: int = value
		scale_buttons.append(btn("%d%%" % percent, func(): game.set_interface_scale(percent); show_menu(), "on" if game.interface_scale == percent else ""))
	row("Масштаб интерфейса", scale_buttons, "Меняет размер текста, кнопок и панелей.")
	var gq: String = game.gfx
	row("Графика", [btn("Авто", func(): game.enable_auto_graphics(); show_menu(), "on" if not game.gfx_user else ""),
		btn("Низкая", func(): game.set_gfx("low"); show_menu(), "on" if game.gfx_user and gq == "low" else ""),
		btn("Средняя", func(): game.set_gfx("medium"); show_menu(), "on" if game.gfx_user and gq == "medium" else ""),
		btn("Высокая", func(): game.set_gfx("high"); show_menu(), "on" if game.gfx_user and gq == "high" else "")],
		"В режиме «Авто» игра облегчает тени и дальние анимации при падении частоты кадров.")
	row("Частота кадров", [btn("60 кадров", func(): game.set_battery_saver(false); show_menu(), "" if game.battery_saver else "on"),
		btn("30 · экономия", func(): game.set_battery_saver(true); show_menu(), "on" if game.battery_saver else "")],
		"30 кадров в секунду бережёт батарею и меньше греет телефон.")
	row("Расчёт мира", [btn("Каждый кадр", func(): game.set_sim_fixed(false); show_menu(), "" if SimClock.fixed else "on"),
		btn("Ровный шаг · тест", func(): game.set_sim_fixed(true); show_menu(), "on" if SimClock.fixed else "")],
		"Тестовый режим: мир считается реже, ровными шагами, а движения между ними дорисовываются. Меньше нагрузка на процессор; ход партии может немного отличаться.")
	row("Замеры на экране", [btn("Выкл", func(): game.set_perf_overlay(false); show_menu(), "" if game.perf_overlay_on else "on"),
		btn("Вкл", func(): game.set_perf_overlay(true); show_menu(), "on" if game.perf_overlay_on else "")],
		"Табличка с частотой кадров и нагрузкой для проверки на телефоне. Нажатие на неё обнуляет счёт за сессию.")
	row("День и ночь", [btn("Живой свет" if game.day_night_on else "Только день", func(): game.toggle_day_night(); show_menu(), "on" if game.day_night_on else "")], "Настройка света. Состав ночной смены задаётся в разделе «Персонал».")
	if game and game.view:
		var hm_cur: String = game.view.heatmap_mode
		var hbs := []
		for hm_k in WorldView.HEATMAP_MODES:
			var mk: String = hm_k
			hbs.append(btn(WorldView.HEATMAP_TITLES[mk], func(): game.view.set_heatmap(mk); _hud(); show_menu(), "on" if hm_cur == mk else ""))
		row("Тепловая карта", hbs)
	var sfx_btns := [
		btn("🔊 Вкл" if game.sound_on else "🔇 Выкл", func(): game.toggle_sound(); show_menu(), "on" if game.sound_on else ""),
		btn("Тихо", func(): game.set_sfx_vol(0.40); show_menu(), "on" if absf(game.sfx_vol - 0.40) < 0.1 else ""),
		btn("Норм", func(): game.set_sfx_vol(0.85); show_menu(), "on" if absf(game.sfx_vol - 0.85) < 0.1 else ""),
		btn("Громко", func(): game.set_sfx_vol(1.0); show_menu(), "on" if game.sfx_vol > 0.95 else ""),
	]
	row("Звуковые эффекты", sfx_btns)
	var mus_btns := [
		btn("🎵 Вкл" if game.music_on else "🔇 Выкл", func(): game.toggle_music(); show_menu(), "on" if game.music_on else ""),
		btn("Тихо", func(): game.set_music_vol(0.22); show_menu(), "on" if absf(game.music_vol - 0.22) < 0.08 else ""),
		btn("Норм", func(): game.set_music_vol(0.42); show_menu(), "on" if absf(game.music_vol - 0.42) < 0.08 else ""),
		btn("Громко", func(): game.set_music_vol(0.70); show_menu(), "on" if game.music_vol > 0.58 else ""),
	]
	row("Фоновая музыка", mus_btns, "Уютный босса-лаунж и тревожная тема при ЧП")
	row("Камера", [btn("🔭 Над больницей", func(): game.toggle_high_cam(); close_panel(), "teal"), btn("🎯 В центр", func(): game.home_cam()), btn("🔄 Поворот 90°", func(): game.rotate_cam(1))])
	small("Управление ПК: WASD / Стрелки — перемещение · Колесо мыши / Z, X / PageUp, PageDown — подъём и приближение камеры · V — обзор всей больницы сверху · Q / E / R — вращение 90° · Пробел, 1–3 — скорость · H — теплокарта.")

func show_journal() -> void:
	open_panel("journal")
	h3("Журнал событий")
	var count := clampi(sim.msg_serial - journal_start, 0, sim.msgs.size())
	if count == 0: small("Событий пока нет.")
	for i in range(sim.msgs.size() - 1, sim.msgs.size() - count - 1, -1):
		var m: Dictionary = sim.msgs[i]
		var day := int(m.t / sim.DAY)
		var date := "Мес %d, день %d" % [floori(float(day) / sim.MONTH_DAYS) + 1, day % sim.MONTH_DAYS + 1]
		row(m.text, null, date, null, m.urgent)
	finish_panel()

func show_bank() -> void:
	var S: Dictionary = sim.S
	var mx: float = sim.L().get("loanMax", 40000)
	open_panel("bank")
	h3("🏦 Банк")
	row("Долг", "$" + str(int(sim.gnum(S, "loan", 0))))
	row("Лимит", "$" + str(int(mx)))
	small("Процент " + str(int(round(float(sim.L().get("loanRate", 0.03)) * 100))) + "% в месяц")
	row("Взять $10 000", [btn("Взять", func(): sim.takeLoan(); show_bank(), "", sim.gnum(S, "loan", 0) + 10000 > mx)])
	row("Вернуть $10 000", [btn("Вернуть", func(): sim.repayLoan(); show_bank(), "", sim.gnum(S, "loan", 0) < 10000 or S.money < 10000)])
	finish_panel()

func _ambulance_rows() -> void:
	var call = sim.S.get("em")
	if not call: return
	var vehicle = sim.S.get("ambulance")
	if vehicle and vehicle.phase == "approach":
		row("🚑 Скорая в пути", "%d с" % ceili(Sim.Expansion.AMBULANCE_APPROACH - float(vehicle.time)),
			"%d пациента · «%s»" % [call.n, sim.D.dis[call.dis].name])
	else:
		row("🚑 Вызов скорой", "%d/%d" % [call.cured, call.n],
			"Вылечены до дня %d включительно" % int(call.until))

func _ledger_rows() -> void:
	var pk := TycoonSystems.price_mul(sim)
	var pbs := []
	for pol in TycoonSystems.PRICE_POLICIES:
		var kv := float(pol.k)
		var lbl := ("−20%" if kv < 0.9 else ("100%" if kv < 1.1 else ("+25%" if kv < 1.35 else "+50%")))
		pbs.append(btn(lbl, func(): TycoonSystems.set_price_policy(sim, kv); _reopen(), "on" if absf(pk - kv) < 0.02 else ""))
	row("💵 Наценка клиники", pbs, "Влияет на выручку, поток и терпение очередей")
	row("📱 Соцсети и PR", [btn("Открыть Карачун-Грам", show_social, "teal")])
	var current: Dictionary = sim.S.get("ledger", {})
	var last: Dictionary = sim.S.get("last_ledger", {})
	h4("Движение денег")
	small("Текущий месяц / предыдущий месяц")
	for category in [["patients", "Регистрация, приёмы и лечение"], ["grants", "Премии и страхование"], ["surgical_support", "Оплата послеоперационного ухода"], ["care_transfer", "Компенсации за переводы"], ["town_contracts", "Городские дежурства"], ["sales", "Продажи напитков"], ["salary", "Зарплаты"], ["maintenance", "Содержание"], ["supplies", "Лекарства и расходники"], ["interest", "Проценты по кредиту"], ["building", "Стройка и оборудование"], ["service", "Обслуживание"], ["courses", "Курсы"], ["fines", "Штрафы"], ["loans", "Кредиты"]]:
		var key: String = category[0]
		row(category[1], "$%+d / $%+d" % [roundi(float(current.get(key, 0))), roundi(float(last.get(key, 0)))])
	var estimate: Dictionary = sim.payroll_forecast()
	row("Отзывы пациентов", "%+d%% к потоку" % roundi(sim.care_demand_bonus() * 100.0), "Исход лечения и комфорт ожидания влияют на обращения.")
	h4("Резерв на следующий месяц")
	row("Зарплаты, содержание и проценты", "$%d" % (estimate.wages + estimate.maintenance + estimate.interest))
	row("Остаток после оплаты", "$%d" % roundi(estimate.reserve), "", null, false, UIKit.DANGER if estimate.reserve < 0 else null)
	_add_analytics_chart(panel_vb)

func _chief_rows() -> void:
	h4("Нагрузка и подмены")
	var overloaded: Array = sim.S.rooms.filter(func(r): return r.queue.size() > 1 or (r.queue.size() > 0 and not sim.staffReady(r)))
	overloaded.sort_custom(func(a, b): return a.queue.size() > b.queue.size())
	if overloaded.is_empty(): small("Сейчас перегруженных кабинетов нет.")
	for r in overloaded.slice(0, 4):
		var id: int = r.id
		row(sim.drm(r.type).name, [btn("На карте", func(): game.focus_room(id))], "%d в очереди · %s" % [r.queue.size(), _room_status(r)])
	var suggestion: Dictionary = sim.cover_suggestion()
	if sim.chiefOf() and not suggestion.is_empty():
		var rid: int = suggestion.room.id
		var sid: int = suggestion.staff.id
		row(suggestion.staff.name, [btn("Назначить подмену", func(): sim.apply_cover(rid, sid); _reopen(), "grn")],
			sim.drm(suggestion.room.type).name)
	var courses: Array = sim.S.get("away", [])
	h4("Повышение квалификации")
	if courses.is_empty(): small("Сейчас сотрудников на курсах нет.")
	for course in courses: row(course.s.name, "День %d" % (int(course.back) + 1), "Возврат с курса")

func _station_row(room: Dictionary, title: String, selection: Dictionary) -> void:
	var role: String = sim.drm(room.type).staff
	var worker = sim.treatment_staff(room)
	var patient = sim.pat_by_id(room.busy)
	var detail := _room_status(room)
	if room.type == "intake" and worker and not sim.staffReady(room):
		detail = "Медсестра " + _staff_delay(worker) if worker.state != "work" else "Медсестра на посту · " + detail
	if room.type != "intake_doctor": detail += " · ждут %d" % _waiting_count(room)
	if patient: detail += " · " + str(patient.name)
	if room.get("bed_parent"):
		var owner = Sim.Beds.booked_for(sim, room)
		if owner and not patient: detail += " · " + str(owner.name)
		row(title, str(worker.name) if worker else "Нужна медсестра", detail)
		return
	var name: String = str(worker.name) if worker else "Нет сотрудника"
	var label := title + " · " + name
	var options := []
	var id: int = room.id
	options.append(btn("Назначить", func(): show_post_staff(id, int(selection.id)), "grn", room.busy != null or (worker != null and sim.staff_engaged(worker))))
	if not worker:
		var hire_caption: String = {"doctor": "Нанять врача", "nurse": "Нанять медсестру"}.get(role, "Нанять")
		options.append(btn(hire_caption, func(): show_hire(role, id), "teal"))
	if sim.drm(room.type).get("machine") and room.cond <= 20 and int(room.get("nS", 1)) > 1:
		options.append(btn("Ремонт", func(): TycoonSystems.call_emergency_repair(sim, id); show_sel(selection)))
	row(label, options, detail, null, true)

func show_post_staff(post_id: int, parent_id: int) -> void:
	var post = sim.room_by_id(post_id)
	if not post: return
	open_panel("post_staff", post_id)
	h3("Назначение · " + sim.drm(post.type).name)
	var found := false
	for worker in sim.S.staff:
		if not sim.can_work_post(worker, post): continue
		found = true
		var id: int = worker.id
		var old = sim.room_by_id(worker.room)
		var profile: Dictionary = sim.SPEC.get(worker.get("spec", ""), {})
		var detail := "%s · %s" % [profile.get("n", StaffProfiles.rank_title(worker)), sim.drm(old.type).name if old else "Свободен"]
		var issue: String = sim.assignment_issue(worker, post)
		if not issue.is_empty(): detail += "\n" + issue
		_skill_card(worker, worker.type, worker.name, [btn("Назначить", func():
			if sim.assign_post(id, post_id): _open_room(parent_id), "grn",
			not issue.is_empty())], detail)
	if not found: small("В штате пока нет сотрудника подходящего профиля.")
	panel_vb.add_child(btn("К кабинету", func(): _open_room(parent_id)))
	finish_panel()

func _enteric_research_rows(sel: Dictionary) -> void:
	var wave := Sim.Enteric.state(sim)
	if wave.is_empty() or wave.phase == "warning":
		row("Разработка Булькостопа", "Ждём образцы", "Во время вспышки медсестра берёт образцы у больных Турбобульком.")
		return
	if wave.ready:
		row("Булькостоп", "Готов", "Медсёстры лечат больных в эпидкрыле. Вылечено %d." % int(wave.cured))
		return
	if wave.funded:
		var percent := floori(float(wave.progress) / Sim.Enteric.RESEARCH_TIME * 100.0)
		row("Разработка Булькостопа", "%d%%" % percent,
			"Исследование идёт, пока медсестра на посту. Работающая анализная ускоряет разработку.")
		return
	var samples := int(wave.samples)
	row("Образцы для Булькостопа", "%d / %d" % [mini(samples, Sim.Enteric.SAMPLES), Sim.Enteric.SAMPLES], "Каждый образец берут у отдельного пациента.")
	row("Исследование", [btn("Начать за $%d" % Sim.Enteric.RESEARCH_COST, func():
		Sim.Enteric.fund(sim)
		show_sel(sel), "teal", samples < Sim.Enteric.SAMPLES or sim.S.money < Sim.Enteric.RESEARCH_COST)])

func show_sel(sel: Dictionary) -> void:
	var S: Dictionary = sim.S
	if sel.k == "room":
		var r = sim.room_by_id(sel.id)
		if r == null: close_panel(); return
		var d: Dictionary = sim.drm(r.type)
		var st = sim.staff_by_id(r.get("staff"))
		var grp: Array = sim.v25Group(r)
		grp.sort_custom(func(a, b): return int(a.get("slot", 0)) < int(b.get("slot", 0)))
		open_panel("sel_room", sel.id)
		h3(d.name)
		if r.type == Sim.Enteric.WING: _enteric_research_rows(sel)
		small(str(d.get("desc", "")))
		if r.type == "dispatch" and st:
			row("Работа смены", "%d объявлений" % int(st.get("calls", 0)),
				"Перенаправлено пациентов %d · навык %d" % [int(st.get("redirected", 0)), int(st.skill)])
			if S.get("last_radio"): small(str(S.last_radio))
		if Sim.Theatre.is_operating(r.type) and not sim.first_room("ward") and not sim.first_room("icu"):
			small("Для начала операций постройте палату или реанимацию для восстановления пациентов.")
		if d.get("staff") and not r.get("par"):
			var rid: int = r.id
			var quiet: bool = r.get("quiet_breaks", false)
			row("Перерывы", [btn("После очереди" if quiet else "По усталости", func():
				var room = sim.room_by_id(rid)
				if room: room.quiet_breaks = not bool(room.get("quiet_breaks", false))
				show_sel(sel), "on" if quiet else "")],
				"При критической усталости сотрудник всё равно отдыхает." if quiet else "Сотрудник отдыхает после завершения текущего приёма.")
		if Sim.Theatre.is_operating(r.type):
			_surgery_preflight(r)
		var waiting := 0
		for slot in grp: waiting += _waiting_count(slot)
		row("Ждут приёма", str(waiting))
		if d.get("staff"):
			for i in grp.size():
				var slot: Dictionary = grp[i]
				var title := ("Койка %d" if r.type in Sim.Beds.TYPES else "Место %d") % (i + 1) if grp.size() > 1 else str(sim.D.staff[d.staff].name)
				_station_row(slot, title, sel)
			if r.type == "intake":
				var duty = sim.room_by_id(r.get("doctor_post"))
				if duty: _station_row(duty, "Дежурный врач", sel)
			for post in Sim.Theatre.posts(sim, r):
				_station_row(post, sim.drm(post.type).name, sel)
		else:
			row("Состояние", _room_status(r))
		var cap = int(sim.rCap(r))
		var nS = int(r.get("nS", 1))
		var szs = ["S", "M", "L"]
		row("Размер / мест", str(int(r.w) - 2) + "×" + str(int(r.h) - 2) + " · " + ((szs[nS - 1] + " · " + str(nS) + " места") if nS > 1 else (szs[clampi(cap - 1, 0, 2)] + ((" (комфорт ×" + ("%.1f" % (1 + .3 * (cap - 1))) + ")") if cap > 1 else ""))))
		var team_r: Array = TeamCohesion.room_team(sim, r)
		if team_r.size() >= 2 or Sim.Theatre.is_operating(str(r.type)) or str(r.type) == "intake":
			var syn: Dictionary = TeamCohesion.synergy_for_room(sim, r)
			var syn_desc: String = "Бонус: +%d%% лечение · +%d%% диагностика · ×%.2f скорость · −%d%% усталость" % [
				roundi(float(syn.cure_add) * 100.0),
				roundi(float(syn.diag_add) * 100.0),
				float(syn.speed_mul),
				roundi((1.0 - float(syn.fat_mul)) * 100.0),
			]
			row("🤝 Сыгранность смены", str(syn.label), syn_desc, null, false, UIKit.ACCENT if int(syn.tier) > 0 else UIKit.TEXT)
		if d.get("machine") and grp.size() == 1:
			var r_fix_id: int = r.id
			var fix_btns := []
			if float(r.cond) < 95.0:
				fix_btns.append(btn("🔧 Вызвать мастера", func(): TycoonSystems.call_emergency_repair(sim, r_fix_id); show_sel(sel)))
			row("Состояние аппарата: " + str(int(r.cond)) + "%", fix_btns if not fix_btns.is_empty() else null, "При 0% произойдёт взрыв!")
		var base_r: Dictionary = sim.room_by_id(r.par) if r.get("par") else r
		if base_r != null and base_r.type != "intake_doctor":
			var base_id0: int = base_r.id
			row("🏗 Планировка", [
				btn("🏗 Перестроить", func(): game.start_remodel_room(base_id0), "teal"),
				btn("📋 Шаблон", func(): game.clone_room(base_id0), "blue"),
			], "Перенос, размер и поворот двери без потери звёзд престижа и персонала")
			var installed := RoomAddons.summary_lines(sim, base_r)
			var inst_sub: String = "\n".join(installed) if not installed.is_empty() else "Шкафы, мониторы, кулер, растения, вторая кофемашина..."
			row("🪴 Оснащение и декор", [btn("➕ Добавить", func(): show_room_addons(base_id0), "teal")], inst_sub, null, true)
			var it_arr: Array = base_r.get("it", [])
			for idx_it in it_arr.size():
				var it_d = it_arr[idx_it]
				if not (it_d is Dictionary) or not bool(it_d.get("custom", false)):
					continue
				var aid_d: String = str(it_d.get("addon", ""))
				var ad_d: Dictionary = RoomAddons.addon_def(aid_d)
				var ref_val: int = roundi(float(it_d.get("cost", ad_d.get("cost", 0))) * 0.5)
				var rm_idx: int = idx_it
				row("  · " + str(ad_d.get("name", "Предмет")), [btn("Продать +$%d" % ref_val, func():
					game.sell_room_addon(base_id0, rm_idx)
					show_sel(sel), "red")])
			var cur_paint := str(base_r.get("paint", ""))
			var p_btns := []
			for pk in Wave3Systems.PAINT_ORDER:
				var pk_s: String = pk
				p_btns.append(btn(str(Wave3Systems.PAINT_THEMES[pk_s].label), func(): Wave3Systems.set_room_paint(sim, base_id0, pk_s); show_sel(sel), "on" if cur_paint == pk_s else ""))
			row("🎨 Оформление стен", p_btns)
		if base_r != null and not base_r.type in ["toilet", "morgue", "crematorium", "accounting", "intake_doctor"]:
			var tier := TycoonSystems.room_tier(base_r)
			var up_btns := []
			if TycoonSystems.can_upgrade_room(base_r):
				var ucost := TycoonSystems.room_upgrade_cost(sim, base_r)
				var base_id: int = base_r.id
				up_btns.append(btn("⭐ Улучшить $" + str(ucost), func(): TycoonSystems.upgrade_room(sim, base_id); show_sel(sel), "grn", S.money < ucost))
			row("Престиж: " + TycoonSystems.PRESTIGE_NAMES[tier], up_btns if not up_btns.is_empty() else "Максимум", "Повышает чек лечения, точность и снижает износ")
		match r.type:
			"toilet":
				var dirty := 0
				var highest := 0
				for stall in grp:
					highest = maxi(highest, Sim.Hygiene.soil(stall))
					if stall.get("dirty"): dirty += 1
				row("Загрязнение", "%d%%" % highest,
					"Закрыто кабинок %d из %d. При заполнении нужна уборка." % [dirty, grp.size()])
				if sim.first_room(Sim.Enteric.WING) or not Sim.Enteric.state(sim).is_empty():
					var reserved: bool = r.get("enteric_only", false)
					row("Доступ", [btn("Открыть для всех" if reserved else "Выделить эпидкрылу", func():
						for stall in grp: stall.enteric_only = not reserved
						show_sel(sel), "teal")], "Только для больных Турбобульком" if reserved else "Общий туалет")
			"intake":
				_ambulance_rows()
				var beds := grp.filter(func(slot): return slot.busy == null and sim.staffReady(slot)).size()
				row("Мест для приёма", "%d/%d" % [beds, grp.size()])
			"accounting":
				_ledger_rows()
			"morgue":
				row("Свободных ячеек", "%d/%d" % [Sim.MORGUE_CAP - S.get("morgue", []).size(), Sim.MORGUE_CAP])
			"crematorium":
				row("Передано из морга", str(int(S.get("cremations", 0))))
				row("Обслуживание", "$%d за перевозку" % Sim.Expansion.CREMATION_COST)
			"colors":
				var cartridges := int(r.get("cartridges", Sim.Expansion.CARTRIDGES))
				var stock_id: int = r.id
				row("Картриджи %d/%d" % [cartridges, Sim.Expansion.CARTRIDGES],
					[btn("Пополнить $%d" % Sim.Expansion.REFILL, func(): sim.refill_colors(stock_id); show_sel(sel),
						"grn", cartridges >= Sim.Expansion.CARTRIDGES or S.money < Sim.Expansion.REFILL)])
			"sync":
				row("Парный сеанс", [btn("Включён" if r.get("paired") else "Выключен", func(): r.paired = not r.get("paired", false); show_sel(sel))])
			"research":
				row("🔬 Очки науки", str(int(floor(S.get("rp", 0.0)))), "Копятся для открытия кабинетов и дерева технологий")
				row("🧬 Дерево технологий", [btn("Открыть технологии", show_tech_tree, "teal")], "Ускорение аппаратов, чистые сыворотки, защита от износа и экто-сеть")
			"classroom":
				var cls_id: int = r.id
				var studying: Array = S.staff.filter(func(o): return o.state == "class_study" and int(o.get("class_id", -1)) == cls_id)
				row("🎓 Практикум сейчас", "%d сотр." % studying.size(), "Выпущено специалистов: %d" % int(S.get("graduates", 0)))
				for tr_s in studying:
					var pct := clampi(roundi(float(tr_s.get("class_t", 0.0)) / 14.0 * 100.0), 0, 99)
					small("📖 %s — прогресс %d%%" % [str(tr_s.name), pct])
				h4("Зачислить сотрудника на практикум")
				var elig: Array = S.staff.filter(func(o): return o.state != "class_study" and int(o.skill) < 100)
				if elig.is_empty(): small("Нет свободных сотрудников для повышения навыка.")
				for o in elig.slice(0, 6):
					var oid2: int = o.id
					var cbs := [btn("🎓 +12 навыка ($400)", func(): Wave3Systems.enroll_in_classroom(sim, oid2, cls_id); show_sel(sel), "grn", S.money < 400)]
					if o.type == "doctor" and not o.get("spec") and int(o.skill) >= 45:
						cbs.append(btn("⚕ Спец. ($900)", func(): show_class_spec(oid2, cls_id), "teal", S.money < 900))
					row(sim.D.staff[o.type].name + " " + o.name + " · " + str(int(o.skill)), cbs)
		# v17 extras
		if r.type == "chief":
			var c = sim.chiefOf()
			row("Главврач", (c.name + " (" + str(int(c.skill)) + ")") if c else "не назначен")
			if c:
				small("Бонусы: −усталость персонала, рост навыков, экономия 8% зарплат ×" + ("%.2f" % sim.chiefK()) + (", +исследования" if sim.L().get("locked") else ""))
				row("Снять с должности", [btn("Снять", func(): sim.dismissChief(); show_sel(sel), "red")])
			_chief_rows()
			h4("Назначить")
			var cand: Array = S.staff.filter(func(o): return (o.type == "doctor" or o.type == "nurse") and not is_same(o, c))
			cand.sort_custom(func(a, b): return a.skill > b.skill)
			for o in cand.slice(0, 6):
				var oid: int = o.id
				row(sim.D.staff[o.type].name + " " + o.name + " · " + str(int(o.skill)), [btn("👔", func(): sim.appointChief(oid); show_sel(sel), "grn")])
		elif r.type == "library":
			var rd: Array = S.staff.filter(func(o): return o.state == "read")
			row("Читают сейчас", str(rd.size()))
			for o in rd: small("📚 " + o.name + " · " + _skill_txt(o))
		elif r.type == "paygp":
			row("Доход с приёмов", "$" + str(int(S.v17.get("pay", 0))))
			small("💎 Сюда автоматически переводится самый опытный врач. Пациенты платят $" + str(sim.PAY_FEE) + " за приём.")
		elif st and st.get("cover"):
			row("🔄 Подмена", sim.D.staff[st.type].name + " " + st.name)
		var rid: int = r.id
		if d.get("machine"):
			row("Профилактика", [btn("По графику" if r.get("planned_service") else "Назначить", func():
				r.planned_service = not r.get("planned_service", false)
				show_sel(sel), "on" if r.get("planned_service") else "teal")],
				"Завхоз обслужит аппарат при износе от 10% в паузе между пациентами.")
		if r.type in Sim.Beds.TYPES:
			var owner = Sim.Beds.booked_for(sim, r)
			if owner: row("Койка забронирована", str(owner.name))
		row("Продать (+$" + str(int(round(float(r.get("cost", d.cost)) / 2.0))) + ")", [btn("Продать", func(): game.sell_room(rid), "red")])
		finish_panel()
	elif sel.k == "corr_item":
		var item_idx: int = int(sel.id)
		if item_idx < 0 or item_idx >= sim.S.items.size():
			close_panel(); return
		var cit: Dictionary = sim.S.items[item_idx]
		var ctype: String = str(cit.get("type", ""))
		var cdef: Dictionary = sim.D.items.get(ctype, {})
		var c_refund: int = roundi(float(cdef.get("cost", 0)) * 0.5)
		open_panel("sel_item", item_idx)
		h3(str(cdef.get("name", "Предмет")))
		row("Позиция", "Клетка %d, %d" % [int(cit.x), int(cit.y)])
		if ctype == "bin":
			row("Заполнение урны", "%d%%" % roundi(float(cit.get("fill", 0.0))))
		elif ctype == "radiator":
			row("Обогрев коридора", "Согревает мерзляков поблизости")
		row("Действия", [
			btn("Повернуть ↻", func(): game.rotate_corridor_item(item_idx); show_sel(sel), "teal"),
			btn("Продать +$%d" % c_refund, func(): game.sell_corridor_item(item_idx); close_panel(), "red"),
		])
		finish_panel()
	elif sel.k == "ruin":
		var ruin = TycoonSystems.ruin_by_id(sim, int(sel.id))
		if ruin == null: close_panel(); return
		var rid_r: int = int(ruin.id)
		var rdef: Dictionary = sim.drm(str(ruin.type))
		var rcost: int = int(ruin.get("rebuild_cost", rdef.get("cost", 1000)))
		var rtier: int = clampi(int(ruin.get("tier", 0)), 0, 2)
		open_panel("sel_ruin", rid_r)
		h3("💥 Разрушено: " + str(rdef.get("name", "")))
		row("Размер / престиж", "%d×%d · %s" % [maxi(1, int(ruin.w) - 2), maxi(1, int(ruin.h) - 2), TycoonSystems.PRESTIGE_NAMES[rtier]])
		row("Восстановление в 1 клик", [btn("🔧 Восстановить за $%d" % rcost, func():
			var rebuilt: Dictionary = TycoonSystems.rebuild_ruin(sim, rid_r)
			if not rebuilt.is_empty():
				show_sel({"k": "room", "id": int(rebuilt.id)})
			else:
				show_sel(sel), "grn", S.money < rcost)],
			"Скидка 35% от цены нового кабинета. Сохраняет престиж и отделку стен.", null, true)
		row("Расчистка участка", [btn("🧹 Убрать завалы", func():
			TycoonSystems.clear_ruin(sim, rid_r)
			close_panel(), "red")],
			"Освободит место под другой кабинет.")
		finish_panel()
	elif sel.k == "pat":
		var p = sim.pat_by_id(sel.id)
		if p == null or p.state == "gone": close_panel(); return
		var dz: Dictionary = sim.D.dis[p.dis]
		open_panel("sel_pat", sel.id)
		game.view.mark_patient(sel.id)
		var pid: int = p.id
		var pat_head := HBoxContainer.new()
		pat_head.add_theme_constant_override("separation", 10)
		panel_vb.add_child(pat_head)
		pat_head.add_child(PatientPortraitBox.new(game.view if game else null, p, size.x < 510))
		var pat_info := VBoxContainer.new()
		pat_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pat_info.add_theme_constant_override("separation", 4)
		pat_head.add_child(pat_info)
		h3(str(p.name), pat_info)
		var dz_nm: String = str(dz.get("name", ""))
		var cured_line: String = "✅ " + StaffProfiles.verb(p, "Вылечен и здоров", "Вылечена и здорова")
		var cond_tag: String = cured_line if bool(p.get("healed", false)) else ("⭐ VIP-гость · " + (dz_nm if bool(p.get("known", false)) else "Осмотр") if bool(p.get("vip", false)) else ("🤒 " + (dz_nm if bool(p.get("known", false)) else "Симптомы уточняются")))
		var cond_lbl := UIKit.label(cond_tag, 15, UIKit.ACCENT if p.get("healed") else UIKit.MUTED, true)
		cond_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		pat_info.add_child(cond_lbl)
		if p.get("story_guest"):
			row("Повторный визит", [btn("Маршрут", func(): show_patient_route(pid), "teal")])
			finish_panel()
			return
		var target = sim.room_by_id(p.room)
		var destination = target if target else sim.first_room(p.need)
		var stage := _patient_stage(p, target)
		var bed = Sim.Beds.reserved(sim, p)
		if bed: row("Койка после операции", str(sim.drm(bed.type).name),
			"Ждёт утреннего осмотра" if p.has("round_due") and not p.get("round_done") else "")
		var actions := []
		if destination and p.state not in ["dead", "leave"]:
			var room_id: int = destination.id
			actions.append(btn("На карте", func(): game.focus_room(room_id)))
		row(stage.title, actions, stage.detail, null, true)
		row(dz.name if p.known else "Диагноз уточняется", [btn("Маршрут", func(): show_patient_route(pid), "teal")])
		if p.get("followup"):
			var recommended: String = str(p.get("recommended_by", ""))
			var welcome := "Повторный визит" if recommended.is_empty() else "По рекомендации · " + recommended
			row(welcome, null, ("Просит прежнего специалиста · " + str(p.preferred_staff)) if p.get("preferred_staff") else "")
		var pt_lbl: String = TraitBehaviors.patient_trait_label(p)
		if pt_lbl != "":
			row("Характер", pt_lbl, TraitBehaviors.patient_trait_desc(p))
		var vitals := HBoxContainer.new()
		vitals.add_theme_constant_override("separation", 8)
		_patient_meter(vitals, "Здоровье", float(p.health))
		_patient_meter(vitals, "Терпение", float(p.pat))
		panel_vb.add_child(vitals)
		var no = sim.needOrgan(p)
		var referral := Sim.Partner.quote(sim, p)
		if not referral.is_empty():
			var enabled: bool = referral.reason == ""
			row("Межбольничный перевод", [btn("Согласовать +$%d" % int(referral.fee), func():
				Sim.Partner.send(sim, pid)
				show_sel(sel), "teal", not enabled)],
				str(referral.clinic) if enabled else str(referral.reason))
		if no and p.known:
			var org: Array = sim.ORG[no]
			row(org[0] + " Нужен орган: " + org[1] + ((" — есть (" + str(int(round(p.organ.q * 100))) + "%)") if p.get("organ") else " — ждёт донора"), [] if p.get("organ") else [btn("Купить $" + str(sim.ORGAN_PRICE), func(): sim.buyOrgan(pid); show_sel(sel), "grn")])
		if Sim.Enteric.sick(p):
			row("🦠 Турбобульк", "Заразен", "Лечение в эпидкрыле · Булькостоп")
		elif p.get("inf"): row("🦠 Заразен!", [btn("💉 Вакцина $200", func(): sim.vacc(pid); close_panel(), "grn")])
		if p.state not in ["dead", "leave"] and not p.get("vip") and not Sim.Expansion.in_triage(p):
			var hb := HFlowContainer.new()
			hb.add_theme_constant_override("h_separation", 8)
			hb.add_theme_constant_override("v_separation", 8)
			hb.add_child(btn("Лечить сейчас", func(): sim.treatNow(pid); show_sel(sel), "grn"))
			hb.add_child(btn("Дообследовать", func(): sim.moreDiag(pid); show_sel(sel)))
			panel_vb.add_child(hb)
		if patient_details_id != pid:
			patient_details_id = pid
			patient_details_open = false
		panel_vb.add_child(btn("Скрыть подробности" if patient_details_open else "Подробности диагноза", func():
			patient_details_open = not patient_details_open
			show_sel(sel)))
		if patient_details_open:
			if p.known: small(str(dz.get("desc", "")))
			row("Уверенность диагноза", str(int(round(p.cert * 100))) + "%")
			if not p.get("vip") and not Sim.Expansion.in_triage(p):
				var chance: float = sim.cureChance(p)
				row("Шанс излечения", "%d%%" % roundi(chance * 100), "", null, false, UIKit.DANGER if chance < .6 else UIKit.ACCENT)
			var factors = p.get("_pf")
			if factors:
				small("Терпение · уют ×%.2f · очередь ×%.2f · ожидание ×%.2f · рейтинг ×%.2f%s" %
					[factors.c, factors.q, factors.t, factors.rk, " · автомат рядом" if factors.soda < 1 else ""])
		if p.state not in ["dead", "leave"]:
			if p.state not in ["stretcher", "ambulance_walkout", "partner_wait", "partner_board"]:
				row("Отправить домой", [btn("Домой", func(): sim.leavePat(pid); close_panel(), "red")])
		finish_panel()
	else:
		var st = sim.staff_by_id(sel.id)
		if st == null: close_panel(); return
		open_panel("sel_staff", sel.id)
		h3(StaffProfiles.staff_type_title(st, st.type, sim) + " " + st.name)
		var rank := StaffProfiles.rank_title(st)
		if st.get("spec"): rank += "\n" + str(sim.SPEC[st.spec].n)
		_staff_portrait_row(st, st.type, "Звание", [], rank, panel_vb)
		_skill_columns(st, st.type, panel_vb)
		_add_staff_progress(st)
		if st.get("enteric_sick"): row("Турбобульк", "Работает медленнее", "Булькостоп ускорит выздоровление.")
		var tr_st := TycoonSystems.trait_label(st)
		if tr_st != "":
			row("Характер", tr_st, TycoonSystems.trait_desc(st))
		if TraitBehaviors.has_coffee_boost(sim, st):
			var c_pct: int = 38 if str(st.get("trait", "")) == "coffee_addict" else 20
			var c_left: int = maxi(1, ceili((float(st.get("coffee_boost", 0.0)) - float(S.get("t", 0.0))) / sim.DAY))
			row("Бодрость от кофе", "☕ +%d%% к скорости (%d дн.)" % [c_pct, c_left])
		if TraitBehaviors.is_in_romance_lock(sim, st):
			row("Сейчас", "💘 Служебный флирт / уединение в ординаторской")
		if float(st.get("inspired_until", 0.0)) > float(S.get("t", 0.0)):
			row("Настроение", "❤️ Окрылён (+25% к скорости)")
		var bp: Dictionary = TeamCohesion.best_partner(sim, int(st.id))
		if not bp.is_empty():
			var pst: Dictionary = bp.staff
			var bval: int = roundi(float(bp.bond))
			row("🤝 Напарник по смене", "%s (%d%%)" % [str(pst.get("name", "")), bval], "Совместная работа повышает точность, скорость и устойчивость к усталости")
		if float(st.get("quarrel_until", 0.0)) > float(S.get("t", 0.0)):
			row("⚠ Микроклимат", "😤 Спор в смене (−12% к работе)", "Дайте сотруднику отдохнуть в ординаторской или проведите кофе-брейк", null, false, UIKit.DANGER)
		if st.type in ["doctor", "nurse"] and int(st.skill) >= Sim.Mentor.MIN_MENTOR:
			row("Наставничество", [btn("Учебная смена", func(): show_mentoring(int(st.id)), "teal")],
				"Практическая работа со стажёром")
		var experienced: int = int(st.get("mentored_cases", 0))
		if experienced > 0: row("Практика с наставником", "%d случаев" % experienced)
		if st.state == "mentor_study":
			var mentor = sim.staff_by_id(st.get("mentor_id"))
			if mentor: row("Наставник", str(mentor.name))
		row("Зарплата", "$" + str(int(st.salary)))
		var sid: int = st.id
		if st.type in Sim.Duty.ROLES:
			row("Профессиональная репутация", "%d / 100" % Sim.Duty.rating(st), "Влияет на предложения от других больниц.")
			if st.get("misconduct"):
				var violation: Array = Sim.Duty.INCIDENTS[st.misconduct.kind]
				var deduction := mini(int(violation[2]), maxi(0, int(st.salary) / 3 - int(st.get("pay_deduction", 0))))
				row(str(violation[0]), [btn("Удержать $%d" % deduction, func():
					Sim.Duty.fine(sim, st)
					show_sel(sel), "red", deduction <= 0)], "Удержание при ближайшей выплате.", null, true)
			if int(st.get("pay_deduction", 0)) > 0:
				row("К удержанию", "$%d" % int(st.pay_deduction))
		var act_bs := [btn("✋ Перенести «клешнёй»", func(): game.start_claw(sid), "teal", st.state in Sim.Duty.STATES or sim.staff_engaged(st))]
		if sim.first_room("classroom") != null and int(st.skill) < 100 and st.state != "class_study":
			act_bs.append(btn("🎓 В класс ($650)", func(): Wave3Systems.enroll_in_classroom(sim, sid); close_panel(), "grn", S.money < 650 or st.state == "mentor_study"))
		row("Действия", act_bs, "Перетащите сотрудника на кабинет, сломанный аппарат, мусор или призрака")
		if st.get("raise_wanted"):
			row("👑 Требует прибавку!", [btn("Повысить +$120/мес", func(): TycoonSystems.grant_raise(sim, sid); show_sel(sel), "grn")], "Без прибавки работает вполсилы (−15%)")
		row("Усталость", str(int(round(st.fat))) + "%")
		row("Уволить", [btn("Уволить", func(): sim.fire(sid); close_panel(), "red")])
		finish_panel()

func _surgery_preflight(room: Dictionary) -> void:
	var posts: Array = [room] + Sim.Theatre.posts(sim, room)
	var staffed := 0
	for post in posts:
		if sim.staff_by_id(post.staff) != null: staffed += 1
	var recovery: Array = sim.rooms_of("ward") + sim.rooms_of("icu")
	var staffed_recovery := recovery.filter(func(post):
		return sim.staffReady(post) and post.busy == null and post.queue.is_empty() and Sim.Beds.booked_for(sim, post) == null).size()
	var orderlies: Array = sim.S.staff.filter(func(worker): return worker.type == "orderly")
	var free := orderlies.filter(func(worker): return Sim.Transport.available(sim, worker)).size()
	h4("Готовность к операции")
	row("Состав бригады", "%d из 4" % staffed)
	row("Восстановление", "%d коек доступны для брони" % staffed_recovery,
		"Палата и реанимация" if not recovery.is_empty() else "Нужно построить палату или реанимацию.")
	row("Перевозка после операции", [btn("К санитарам", show_transport_staff, "teal")],
		"Доступны для вызова %d из %d" % [free, orderlies.size()])

func _patient_stage(patient: Dictionary, room) -> Dictionary:
	var title := "Направлен в кабинет"
	var department: String = str(sim.drm(patient.need).name)
	var detail := "Назначение · " + department
	match str(patient.state):
		"partner_wait", "partner_board":
			title = "Машина принимает пациента" if patient.state == "partner_board" else "Ожидает отправки"
			detail = str(sim.S.get("partner_trip", {}).get("clinic", "Перевод к партнёру"))
		"stretcher":
			title = "Санитар везёт пациента" if patient.transport.moving else "Ждёт санитара на носилках"
			detail = "Маршрут · " + department
		"ambulance_walkout":
			title = "Выходит из машины скорой"
			detail = "Маршрут · приёмное отделение"
		"queue":
			title = "Ждёт приёма"
			if room:
				var position := 0
				for id in room.queue:
					if id == room.busy or id == room.get("sync_partner"): continue
					var next = sim.pat_by_id(id)
					if not next or next.state != "queue" or next.room != room.id: continue
					position += 1
					if id == patient.id:
						title += " · место %d в очереди" % position
						break
				detail = "%s · %s" % [department, _room_status(room)]
		"enter": title = "Подходит к рабочему месту"
		"treat", "sync_partner":
			title = "Идёт приём"
			detail = "Сейчас · " + department
			if patient.need == "reception": detail += " · затем терапия"
			elif patient.known and patient.need != sim.D.dis[patient.dis].cure:
				detail += " · лечение в «%s»" % sim.drm(sim.D.dis[patient.dis].cure).name
		"crisis", "escort":
			title = "Пациенту нужен санитар"
			detail = "Осмотр продолжится после сопровождения."
		"leave":
			title = "Выписан после лечения" if patient.get("healed") else "Уходит из больницы"
			detail = ""
		"dead":
			title = "Лечение завершилось неудачно"
			detail = ""
		"seek":
			if not sim.first_room(patient.need):
				title = "Ждёт открытия кабинета"
		_:
			if str(patient.state).begins_with("wc"):
				title = "Посещает туалет"
				detail = "После этого · " + department
	return {"title": title, "detail": detail}

func _patient_meter(parent: HBoxContainer, title: String, amount: float) -> void:
	var value := clampi(roundi(amount), 0, 100)
	var ink := UIKit.ACCENT if value > 60 else (UIKit.WARNING if value > 30 else UIKit.DANGER)
	var tile := PanelContainer.new()
	tile.add_theme_stylebox_override("panel", UIKit.box(UIKit.FIELD, 12, 10, 8))
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var stack := VBoxContainer.new()
	tile.add_child(stack)
	var heading := HBoxContainer.new()
	stack.add_child(heading)
	var caption := UIKit.label(title, 16, UIKit.MUTED, true)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(caption)
	heading.add_child(UIKit.label("%d%%" % value, 17, ink, true))
	var meter := ProgressBar.new()
	meter.custom_minimum_size.y = 6
	meter.show_percentage = false
	meter.value = value
	meter.add_theme_stylebox_override("fill", UIKit.box(ink, 3, 0, 0))
	meter.add_theme_stylebox_override("background", UIKit.box(UIKit.LINE, 3, 0, 0))
	stack.add_child(meter)
	parent.add_child(tile)

func show_patient_route(id: int) -> void:
	var patient = sim.pat_by_id(id)
	if not patient:
		close_panel()
		return
	open_panel("patient_route", id)
	h3("Маршрут · " + str(patient.name))
	var visits: Array = patient.get("route_log", [])
	if visits.is_empty(): small("Записи появятся при первом направлении.")
	for visit in visits:
		row("День %d" % int(visit.day), null, str(visit.text))
	panel_vb.add_child(btn("К пациенту", func(): show_sel({"k": "pat", "id": id})))
	finish_panel()

func show_lot(i: int) -> void:
	var l = sim.S.lots[i]
	var w_title: String = sim.lotTitle(i)
	open_panel("lot", i)
	h3("🏗 " + w_title)
	small("Докупите это крыло здания (%d×%d = +%d клеток), чтобы разместить новые отделения и кабинеты." % [int(l.w), int(l.h), int(l.w * l.h)])
	row("Стоимость расширения: " + _money(int(l.price)), [
		btn("🏗 Купить крыло", func(): if sim.buyLot(i): game.snd("build"); close_panel(), "grn", sim.S.money < l.price),
		btn("Все крылья", show_wings, "teal"),
	])
	finish_panel()

func show_wings() -> void:
	open_panel("wings")
	h3("🏗 Расширение здания")
	var lots_arr: Array = sim.S.get("lots", [])
	if lots_arr.is_empty():
		small("На этом уровне дополнительные крылья отсутствуют.")
		finish_panel()
		return
	small("Докупите закрытые крылья корпуса, чтобы увеличить полезную площадь клиники под новые отделения. Также можно нажать прямо на размеченное крыло в 3D-мире.")
	for idx in lots_arr.size():
		var li: int = idx
		var lot: Dictionary = lots_arr[li]
		var title: String = sim.lotTitle(li)
		var cells: int = int(lot.w) * int(lot.h)
		var sub := "Размер %d×%d (+%d клеток)" % [int(lot.w), int(lot.h), cells]
		if bool(lot.get("own", false)):
			row("✅ " + title, "Открыто", sub)
		else:
			var bs := [
				btn("На карте", func():
					game.cam.focus = Vector3(float(lot.x) + float(lot.w) * 0.5, 0.0, float(lot.y) + float(lot.h) * 0.5)
					game.cam.apply(), "teal"),
				btn("Купить " + _money(int(lot.price)), func():
					if sim.buyLot(li):
						game.snd("build")
						show_wings(), "grn", sim.S.money < int(lot.price)),
			]
			row("🏗 " + title, bs, sub + " · Цена " + _money(int(lot.price)), null, true)
	panel_vb.add_child(btn("К кабинетам", func(): show_rooms()))
	finish_panel()

# ---------- build bars (big bottom sheet, replaces the nav bar) ----------
func _bbtn(t: String, cb: Callable, kind := "", h := UIKit.BUILD_H, fs := 26) -> Button:
	var b = btn(t, cb, kind)
	b.custom_minimum_size = Vector2(46, h)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", fs)
	return b

func _brow() -> HBoxContainer:
	var hb = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	build_vb.add_child(hb)
	return hb

func _bar_open() -> void:
	_clear_bar()
	close_panel()
	build_bar.visible = true
	bottom_pc.visible = false
	call_deferred("_fit")

func show_build_bar_room() -> void:
	_bar_open()
	ghost_info = UIKit.label("", 25, UIKit.TEXT, true)
	ghost_info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	build_vb.add_child(ghost_info)
	ghost_budget = UIKit.label("", 16, UIKit.MUTED)
	ghost_budget.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	build_vb.add_child(ghost_budget)
	ghost_hint = UIKit.label("Перетащите рамку или потяните за круглые угловые ручки для размера.", 16, UIKit.MUTED, true)
	ghost_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ghost_hint.custom_minimum_size.x = 270
	build_vb.add_child(ghost_hint)
	_add_ghost_warning()
	var r1 = _brow()
	for n in 3:
		var nn: int = n
		var preset := _bbtn(["S", "M", "L"][n], func(): game.ghost_preset(nn), "", 48, 21)
		preset.tooltip_text = ["Малый кабинет", "Средний кабинет", "Большой кабинет"][n]
		r1.add_child(preset)
	r1.add_child(_bbtn("Дверь ↻", func(): game.ghost_door(), "teal", 48, 18))
	var r2 = _brow()
	for axis in [Vector2i.RIGHT, Vector2i.DOWN]:
		var direction: Vector2i = axis
		var pair := HBoxContainer.new()
		pair.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var label := UIKit.label("Ширина" if direction.x else "Глубина", 16, UIKit.MUTED, true)
		label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pair.add_child(label)
		pair.add_child(_bbtn("−", func(): game.ghost_size(-direction.x, -direction.y), "", 48, 20))
		pair.add_child(_bbtn("+", func(): game.ghost_size(direction.x, direction.y), "", 48, 20))
		r2.add_child(pair)
	var r3 = _brow()
	var cx = _bbtn("Отмена", func(): game.ghost_cancel(), "", UIKit.BUILD_H, 19)
	cx.size_flags_stretch_ratio = 0.7
	r3.add_child(cx)
	ghost_ok = _bbtn("Построить", func(): game.ghost_ok(), "grn", UIKit.BUILD_H, 21)
	r3.add_child(ghost_ok)

func _add_ghost_warning() -> void:
	ghost_warning = UIKit.label("", 16, UIKit.WARNING, true)
	ghost_warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ghost_warning.custom_minimum_size.x = 270
	ghost_warning.hide()
	build_vb.add_child(ghost_warning)

func show_build_bar_item(k: String, is_addon := false) -> void:
	_bar_open()
	ghost_info = null
	var d_item: Dictionary = RoomAddons.addon_def(k) if is_addon else sim.D.items[k]
	var title_txt: String = str(d_item.get("name", k)) + "  ·  " + _money(int(d_item.get("cost", 0)))
	var l := UIKit.label(title_txt, 24, UIKit.TEXT, true)
	build_vb.add_child(l)
	var hint_txt: String = ("Перетащите внутрь подходящего кабинета. " + str(d_item.get("desc", ""))) if is_addon else "Перетащите предмет на пол коридора."
	var hint := UIKit.label(hint_txt, 16, UIKit.MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	build_vb.add_child(hint)
	_add_ghost_warning()
	var r1 = _brow()
	item_rot_btn = _bbtn(sim.v41RotLbl(), func(): game.item_rotate(); item_rot_btn.text = sim.v41RotLbl(), "", 52, 19)
	r1.add_child(item_rot_btn)
	r1.add_child(_bbtn("Другой предмет", func(): game.item_done(); show_items("addons" if is_addon else "corridor"), "", 52, 19))
	var r2 = _brow()
	var dn = _bbtn("Готово", func(): game.item_done(), "", UIKit.BUILD_H, 19)
	dn.size_flags_stretch_ratio = 0.65
	r2.add_child(dn)
	build_undo_btn = _bbtn("↩ Отменить", func(): game.undo_last_action(), "", UIKit.BUILD_H, 18)
	build_undo_btn.size_flags_stretch_ratio = 0.85
	build_undo_btn.disabled = game == null or not game.can_undo()
	r2.add_child(build_undo_btn)
	r2.add_child(_bbtn("Поставить", func(): game.item_confirm(), "grn", UIKit.BUILD_H, 21))

func _clear_bar() -> void:
	ghost_warning = null
	for c in build_vb.get_children():
		build_vb.remove_child(c); c.queue_free()

func hide_build_bar() -> void:
	build_bar.visible = false
	bottom_pc.visible = true
	_clear_bar()
	ghost_info = null
	ghost_budget = null
	build_undo_btn = null
	call_deferred("_fit")

# ---------- level select / win / lose ----------
func show_levels() -> void:
	var prog: Dictionary = game.progress()
	open_modal()
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	var heading := VBoxContainer.new()
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(UIKit.label("Карта Карачуна", 32, UIKit.TEXT, true))
	heading.add_child(UIKit.label("Кампания · %d/%d клиник · Слот %d" % [prog.done.size(), sim.D.levels.size(), game.active_slot + 1], 16, UIKit.MUTED))
	header.add_child(heading)
	if game.in_game: header.add_child(btn("Закрыть", game.resume_level))
	modal_vb.add_child(header)
	var cmap := CityMapWidget.new()
	cmap.setup(self, prog)
	modal_vb.add_child(cmap)
	var ach_cnt := _unlocked_ach_set().size()
	var sandbox_btns := []
	if game.has_sandbox_save():
		sandbox_btns.append(btn("Продолжить", game.load_sandbox, "grn"))
		sandbox_btns.append(btn("Заново", func(): confirm("Новая песочница",
			"Сохранённая песочница в слоте %d будет заменена новой." % (game.active_slot + 1), "Начать заново",
			game.start_sandbox, show_levels)))
	else:
		sandbox_btns.append(btn("Свободная игра", game.start_sandbox, "grn"))
	sandbox_btns.append(btn("Испытания", show_challenges, "teal"))
	row("Курортная песочница", sandbox_btns, "Карта 64×46 · $500 000 · все кабинеты открыты", modal_vb, true)
	var section_header := HBoxContainer.new()
	var levels := UIKit.label("Клиники", 24, UIKit.TEXT, true)
	levels.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	levels.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	section_header.add_child(levels)
	section_header.add_child(btn("Медали %d/%d" % [ach_cnt, Wave3Systems.ACHIEVEMENTS.size()], func(): close_modal(); show_achievements()))
	modal_vb.add_child(section_header)
	for i in sim.D.levels.size():
		var l: Dictionary = sim.D.levels[i]
		var ok: bool = i == 0 or (i - 1) in prog.done
		var dn: bool = i in prog.done
		var has: bool = game.has_save(i)
		var bs = []
		var ii: int = i
		if ok and has:
			bs.append(btn("Продолжить", func(): if game.load_game(ii): game.resume_level(), "grn"))
			bs.append(btn("Заново", func(): confirm("Начать уровень заново?",
				"Сохранённый прогресс уровня %02d в слоте %d будет заменён новой игрой." % [ii + 1, game.active_slot + 1],
				"Начать заново", func(): game.start_level(ii), show_levels)))
		else:
			bs.append(btn("Играть" if ok else "Закрыто", func(): game.start_level(ii), "", not ok))
		var st_cnt := int(prog.stars.get(str(i), int(dn)))
		var st_txt := (" " + TycoonSystems.stars_badge(st_cnt)) if (dn or st_cnt > 0) else ""
		var bio_lv: Dictionary = ClinicBiomes.for_level(i)
		row("%02d  %s%s" % [int(l.id), l.name, st_txt], bs, "%s · Вылечить %d · %s · репутация %d" % [str(bio_lv.get("badge", "")), int(l.goals.cured), _money(int(l.goals.money)), int(l.goals.rep)], modal_vb, true)
	modal_done()

func show_challenges() -> void:
	game.set_speed(0)
	open_modal()
	modal_title("Испытания в песочнице")
	var medals: Dictionary = game.progress().challenge_medals
	for mode in Sim.Challenges.MODES:
		var key: String = mode
		var def: Dictionary = Sim.Challenges.MODES[key]
		var has_save: bool = game.has_challenge_save(key)
		var badge: String = Sim.Challenges.MEDALS[clampi(int(medals.get(key, 0)), 0, 3)]
		var buttons := []
		if has_save:
			buttons.append(btn("Продолжить", func(): game.load_challenge(key), "grn"))
			buttons.append(btn("Заново", func(): confirm("Начать испытание заново?",
				"Сохранённый забег «%s» в слоте %d будет заменён новым." % [str(def.name), game.active_slot + 1],
				"Начать заново", func(): game.start_challenge(key), show_challenges)))
		else:
			buttons.append(btn("Играть", func(): game.start_challenge(key)))
		var info := "%s\nЛимит %d дн.%s" % [str(def.objective), int(def.days), (" · " + badge) if badge != "" else ""]
		row(str(def.name), buttons, info, modal_vb, true)
	modal_buttons([btn("К карте города", game.show_levels)])
	modal_done()

func show_challenge_goals() -> void:
	var run: Dictionary = sim.S.challenge
	var def: Dictionary = Sim.Challenges.MODES[run.mode]
	open_panel("goals")
	h3(str(def.name))
	small(str(def.objective))
	row("Вылечено", "%d из %d" % [int(sim.S.cured), int(def.total)])
	row("До конца", "%d дн." % maxi(0, int(def.days) - int(sim.S.day)))
	if run.mode == "ambulances":
		row("Вызовы скорой", "%d из 2" % int(run.arrivals))
	else:
		row("Персонал в смене", "%d из 2" % int(run.peak_staff), "Учитывается максимальное число сотрудников за испытание.")
		if run.get("over_staff"): small("Состав бригады нарушен.")
	if run.has("medal"):
		row("Результат", Sim.Challenges.MEDALS[int(run.medal)] if run.medal else "Цель не достигнута")
	finish_panel()

func show_challenge_result() -> void:
	var run: Dictionary = sim.S.challenge
	var def: Dictionary = Sim.Challenges.MODES[run.mode]
	var medal := int(run.medal)
	game.set_speed(0)
	open_modal()
	modal_title(str(def.name))
	modal_text(Sim.Challenges.MEDALS[medal] if medal > 0 else "Цель не достигнута")
	modal_text("Вылечено %d из %d пациентов." % [int(sim.S.cured), int(def.total)])
	if run.get("over_staff"):
		modal_text("Для медали допустимы один врач и одна медсестра.")
	modal_buttons([btn("К испытаниям", show_challenges), btn("В больницу", game.resume_level, "grn")])
	modal_done()

func show_win() -> void:
	var S: Dictionary = sim.S
	open_modal()
	var st_w := maxi(1, int(S.get("stars", 1)))
	modal_title("🏆 Уровень пройден! " + TycoonSystems.stars_badge(st_w))
	modal_text("Вылечено: " + str(int(S.cured)) + ". Баланс $" + str(int(S.money)) + ". Репутация " + str(int(round(S.rep))) + ". Потери: " + str(int(S.deaths)) + ".\nМожете перейти дальше или продолжить развивать больницу до 3⭐!")
	var bs = []
	if S.lv + 1 < sim.D.levels.size():
		var nx: int = S.lv + 1
		# An earlier run of the next level is continued, not started over (a fresh start would autosave over it).
		bs.append(btn("Следующий уровень ▶", func():
			if game.has_save(nx) and game.load_game(nx): game.resume_level()
			else: game.start_level(nx), "grn"))
	else:
		modal_text("Это последний уровень текущей версии!")
	bs.append(btn("Продолжить играть", func(): close_modal(); game.set_speed(1)))
	bs.append(btn("К выбору уровня", func(): show_levels()))
	modal_buttons(bs)
	modal_done()

func show_lose(why: String) -> void:
	open_modal()
	modal_title("😵 Вы уволены!")
	modal_text(why)
	var lv: int = sim.S.lv
	modal_buttons([btn("Начать заново", func(): game.start_level(lv)), btn("К выбору уровня", func(): show_levels())])
	modal_done()

# Two-button question for actions that throw away progress; "Отмена" runs on_cancel (usually reopens the caller).
func confirm(title: String, text: String, ok_label: String, on_ok: Callable, on_cancel: Callable) -> void:
	open_modal()
	modal_title(title)
	modal_text(text)
	modal_buttons([btn("Отмена", on_cancel), btn(ok_label, on_ok, "red")])
	modal_done()

func show_info(title: String, text: String, on_ok := Callable()) -> void:
	open_modal()
	modal_title(title)
	modal_text(text)
	modal_buttons([btn("OK", func():
		close_modal()
		if on_ok.is_valid(): on_ok.call())])
	modal_done()

func is_blocking(pos: Vector2) -> bool:
	if modal_bg.visible: return true
	for c in [panel, build_bar, top_pc, bottom_pc, goals_pc]:
		if c and c.visible and c.get_global_rect().has_point(pos): return true
	var notice := _active_notice()
	if notice and notice.is_visible_in_tree():
		if notice.close_button.get_global_rect().has_point(pos): return true
		if notice.action_button and notice.action_button.get_global_rect().has_point(pos): return true
	for marker in _queue_buttons:
		if marker.is_visible_in_tree() and marker.get_global_rect().has_point(pos): return true
	return false

# ---------- Wave 3 Screens & Illustrated Widgets ----------

func _unlocked_ach_set() -> Dictionary:
	var out := {}
	if game:
		var pr: Dictionary = game.progress()
		for a in pr.get("ach", []):
			out[str(a)] = true
	if sim and not sim.S.is_empty() and sim.S.get("ach") is Dictionary:
		for k in sim.S.ach:
			out[str(k)] = true
	return out

func show_tech_tree() -> void:
	var S: Dictionary = sim.S
	open_panel("tech")
	var rp := int(floor(float(S.get("rp", 0.0))))
	h3("🧬 Дерево технологий лаборатории (🔬 %d)" % rp)
	small("Лаборатория исследований вырабатывает очки науки (🔬) даже после открытия всех сюжетных кабинетов.")
	for t in Wave3Systems.TECH_TREE:
		var tid := str(t.id)
		var cur := Wave3Systems.tech_level(sim, tid)
		var max_lv := int(t.max_lv)
		var done := cur >= max_lv
		var bs := []
		if not done:
			var cost: int = int(t.costs[cur])
			bs.append(btn("Изучить %d🔬" % cost, func():
				if Wave3Systems.unlock_tech(sim, tid):
					Wave3Systems.evaluate_achievements(sim)
					if game: game._events()
				show_tech_tree(), "grn", rp < cost))
		var badge := "✅ Макс (%d/%d)" % [cur, max_lv] if done else ("Ур. %d/%d" % [cur, max_lv])
		row(str(t.name) + " · " + badge, bs if not bs.is_empty() else "Изучено", str(t.desc), null, true)
	finish_panel()

func show_class_spec(staff_id: int, class_room_id: int) -> void:
	var s = sim.staff_by_id(staff_id)
	if s == null: return
	open_panel("class_spec", staff_id)
	h3("🎓 Профильный практикум: " + str(s.name))
	_staff_portrait_row(s, s.type, str(s.name), [], StaffProfiles.rank_title(s), panel_vb)
	small("Сотрудник пройдёт ускоренное обучение прямо в больнице ($900): +12 к навыку и выбранная специализация.")
	for k in sim.SPEC:
		var sp_k: String = k
		var rnames: Array = sim.SPEC[k].rooms.map(func(rt): return sim.drm(rt).name)
		row(str(sim.SPEC[k].n), [btn("Начать $900", func():
			Wave3Systems.enroll_in_classroom(sim, staff_id, class_room_id, sp_k)
			close_panel(), "grn", sim.S.money < 900)], ", ".join(rnames), null, true)
	finish_panel()

func show_achievements() -> void:
	Wave3Systems.evaluate_achievements(sim)
	if game: game._events()
	var unlocked := _unlocked_ach_set()
	open_panel("achievements")
	h3("🏅 Достижения Главврача (%d/%d)" % [unlocked.size(), Wave3Systems.ACHIEVEMENTS.size()])
	for def in Wave3Systems.ACHIEVEMENTS:
		var aid := str(def.id)
		var ok: bool = unlocked.has(aid)
		row(("%s %s" % [str(def.icon), str(def.title)]) if ok else ("⬜ " + str(def.title)),
			"Открыто!" if ok else "Впереди", str(def.desc), null, ok, UIKit.ACCENT if ok else UIKit.MUTED)
	finish_panel()

func show_awards(summary = null) -> void:
	var sum_d: Dictionary = summary if (summary is Dictionary and not summary.is_empty()) else (sim.S.get("last_awards") if sim.S.get("last_awards") is Dictionary else {})
	open_modal()
	if sum_d.is_empty():
		modal_title("🏆 Премия «Золотой шприц Карачуна»")
		modal_text("Ежегодная церемония Минздрава проходит каждые 3 игровых месяца (день 90, 180, 270…).\nНоминации присуждаются за высокую выживаемость пациентов, образцовую чистоту коридоров и устойчивый профицит бюджета!")
		modal_buttons([btn("Понятно", close_modal, "grn")])
		modal_done()
		return
	modal_title("🏆 Премия «Золотой шприц» — Год %d" % int(sum_d.get("year", 1)))
	modal_text("Ежегодная комиссия Минздрава подвела итоги работы вашей больницы:")
	for a in sum_d.get("awards", []):
		row(str(a.icon) + " " + str(a.title), null, str(a.bonus), modal_vb, true)
	var gr := int(sum_d.get("grant", 0))
	var rp := int(sum_d.get("rep", 0))
	if gr > 0 or rp > 0:
		modal_text("Итоговый грант: +$%d%s" % [gr, (" · +%d к репутации" % rp) if rp > 0 else ""])
	modal_buttons([btn("Принять награды! 🎉", func():
		close_modal()
		if game and game.in_game and sim.speed == 0 and not sim.S.won and not sim.S.lost:
			game.set_speed(1), "grn")])
	modal_done()

func show_analytics() -> void:
	open_panel("analytics")
	h3("📊 Аналитика и динамика клиники")
	_add_analytics_chart(panel_vb)
	var hist := Wave3Systems.analytics_months(sim)
	row("Текущий баланс", "$%d" % roundi(float(sim.S.money)), "Стоимость клиники: $%d" % roundi(float(sim.hospValue())), null, true)
	row("Вылечено / Потери", "%d / %d" % [int(sim.S.cured), int(sim.S.deaths)], "Репутация: %d" % roundi(float(sim.S.rep)))
	panel_vb.add_child(btn("Изменения репутации", show_reputation, "teal"))
	if not hist.is_empty():
		h4("Помесячный архив")
		for i in range(hist.size() - 1, maxi(-1, hist.size() - 7), -1):
			var h: Dictionary = hist[i]
			var pf := int(h.get("profit", 0))
			var treated := str(h.get("cured_month", "—"))
			row("Месяц %d" % int(h.m), "$%+d" % pf, "Баланс $%d · Вылечено %s · Реп. %d" % [int(h.get("money", 0)), treated, int(h.get("rep", 0))], null, false, UIKit.ACCENT if pf >= 0 else UIKit.DANGER)
	finish_panel()

func show_reputation() -> void:
	open_panel("reputation")
	h3("Репутация больницы")
	var reputation := roundi(float(sim.S.rep))
	row("Текущий рейтинг", "%d / 1000" % reputation)
	var period := int(sim.S.day / Sim.MONTH_DAYS) + 1
	row("Поток плановых пациентов", "%d%%" % roundi(100 * sim.arrival_rate_factor() * TycoonSystems.arrival_policy_mul(sim)),
		"От базового потока уровня. Учитываются дни после открытия, отзывы и цены.")
	if "intake" in sim.L().rooms:
		row("Доверие службы скорой", "%d%%" % roundi(100 * Sim.Dispatch.ambulance_trust(sim)),
			"Вероятность получить плановый вызов при свободных постах и подходящем отделении.")
		row("Доверие больниц-партнёров", "%d / 100" % int(sim.S.get("transfer_trust", 50)),
			"Завершено переводов %d" % int(sim.S.get("partner_completed", 0)))
	row("Следующий порог найма", "%s" % ("Доступны все кандидаты" if reputation >= 740 else str(450 if reputation < 450 else (600 if reputation < 600 else 740))))
	h4("Изменения за месяц %d" % period)
	var labels := {"treatment": "Исходы лечения", "waiting": "Уход из очереди и отказы", "losses": "Смерти",
		"ambulance": "Вызовы скорой", "transfer": "Задержки перевозок", "infection": "Инфекции", "inspection": "Визиты и проверки",
		"cleanliness": "Чистота", "missions": "Задания", "reviews": "Отзывы пациентов", "equipment": "Поломки",
		"mortuary": "Перевозки в морг", "press": "Публикации в прессе", "town": "Городские дежурства"}
	var current: Dictionary = sim.S.get("rep_ledger", {})
	var previous: Dictionary = sim.S.get("last_rep_ledger", {})
	var reasons: Array = labels.keys().filter(func(key): return current.has(key) or previous.has(key))
	reasons.sort_custom(func(a, b): return absf(float(current.get(a, 0))) > absf(float(current.get(b, 0))))
	if reasons.is_empty(): small("Изменения за этот период ещё не зарегистрированы.")
	for reason in reasons:
		var change := roundi(float(current.get(reason, 0)))
		row(labels[reason], "%+d" % change, "Прошлый месяц %+d" % roundi(float(previous.get(reason, 0))), null, false,
			UIKit.DANGER if change < 0 else UIKit.ACCENT)
	small("При рейтинге ниже 500 выписка довольного пациента приносит дополнительное очко репутации.")
	finish_panel()

func show_vip_report(report: Dictionary) -> void:
	if report.is_empty():
		return
	open_modal()
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	var portrait := InboxModal.PolaroidPortrait.new(
		"guest_" + str(report.get("role", "doctor")),   # a guest wears the model of the role, but not its uniform
		str(report.get("name", "vip")),
		1.0,
		int(report.get("variant", 1))
	)
	top.add_child(portrait)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 6)
	var who := UIKit.label("%s · %s" % [str(report.get("title", "VIP")), str(report.get("name", ""))], 24, UIKit.TEXT, true)
	who.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART   # without it the longest line sets the width of the window
	info.add_child(who)
	var sc: int = int(report.get("score", 0))
	var sc_col: Color = UIKit.ACCENT if sc >= 70 else (UIKit.DANGER if sc < 50 else UIKit.TEXT)
	var mark := UIKit.label("Итоговая оценка: %d / 100  (день %d)" % [sc, int(report.get("day", 1))], 22, sc_col, true)
	mark.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(mark)
	var quote_lbl := UIKit.label("«%s»" % str(report.get("quote", "")), 16, UIKit.MUTED)
	quote_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(quote_lbl)
	top.add_child(info)
	modal_vb.add_child(top)
	var rw_parts: Array[String] = []
	var bonus: int = int(report.get("bonus", 0))
	var fine: int = int(report.get("fine", 0))
	var pr_d: int = int(report.get("pr_days", 0))
	if bonus > 0:
		rw_parts.append("Грант +%s" % _money(bonus))
	if fine > 0:
		rw_parts.append("Штраф −%s" % _money(fine))
	if pr_d > 0:
		rw_parts.append("PR-всплеск на %d дн." % pr_d)
	if rw_parts.is_empty():
		rw_parts.append("Репутационный эффект")
	row("Итог инспекции", " · ".join(rw_parts), "", modal_vb, true, sc_col)
	h4("Заметки по маршруту", modal_vb)
	var notes: Array = report.get("notes", [])
	if notes.is_empty():
		small("Гость прошёл холл без подробных остановок.", modal_vb)
	for note_v in notes:
		if not (note_v is Dictionary):
			continue
		var dlt: int = int(note_v.get("delta", 0))
		var ncol: Color = UIKit.ACCENT if dlt > 0 else (UIKit.DANGER if dlt < 0 else UIKit.MUTED)
		row(str(note_v.get("room", "Кабинет")), "%+d" % dlt, str(note_v.get("text", "")), modal_vb, false, ncol)
	var close_b := btn("Закрыть отчёт", close_modal, "grn")
	modal_vb.add_child(close_b)
	modal_done()

func _add_analytics_chart(vb: VBoxContainer) -> void:
	h4("📈 График прибыли и вылеченных по месяцам", vb)
	var chart := AnalyticsChart.new()
	var months := Wave3Systems.analytics_months(sim, true)
	chart.points = months.slice(maxi(0, months.size() - 9))
	vb.add_child(chart)


class AnalyticsChart extends Control:
	var points: Array = []

	func _init() -> void:
		custom_minimum_size = Vector2(0, 178)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		if r.size.x < 80.0 or r.size.y < 80.0: return
		draw_style_box(UIKit.box(UIKit.FIELD, 12, 0, 0, UIKit.LINE), r)
		var pad_l := 18.0
		var pad_r := 18.0
		var pad_t := 28.0
		var pad_b := 28.0
		var plot := Rect2(pad_l, pad_t, r.size.x - pad_l - pad_r, r.size.y - pad_t - pad_b)
		var fnt: Font = UIKit.font_800
		draw_string(fnt, Vector2(pad_l, 19), "🟩 Прибыль ($)    🟦 Вылечено (чел.)", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UIKit.TEXT)
		if points.is_empty(): return
		var max_pf := 2000.0
		var max_cu := 10.0
		for p in points:
			max_pf = maxf(max_pf, absf(float(p.get("profit", 0))))
			max_cu = maxf(max_cu, float(p.get("cured_month", 0)))
		var mid_y := plot.position.y + plot.size.y * 0.65
		draw_line(Vector2(plot.position.x, mid_y), Vector2(plot.end.x, mid_y), UIKit.LINE, 1.0)
		var n := points.size()
		var slot_w := plot.size.x / float(maxi(1, n))
		var bw := clampf(slot_w * 0.28, 8.0, 26.0)
		for i in n:
			var p: Dictionary = points[i]
			var cx := plot.position.x + slot_w * (float(i) + 0.5)
			var pf := float(p.get("profit", 0))
			var ph := clampf(absf(pf) / max_pf, 0.04, 1.0) * (plot.size.y * (0.58 if pf >= 0 else 0.30))
			var p_col := UIKit.ACCENT if pf >= 0 else UIKit.DANGER
			var py := (mid_y - ph) if pf >= 0 else mid_y
			if pf != 0.: draw_rect(Rect2(cx - bw - 2.0, py, bw, ph), p_col, true)
			var cu := float(p.get("cured_month", 0))
			var ch := clampf(cu / max_cu, 0.04, 1.0) * (plot.size.y * 0.58)
			if cu > 0.: draw_rect(Rect2(cx + 2.0, mid_y - ch, bw, ch), Color("#78a8ae"), true)
			var lbl := ("М%d*" % int(p.get("m", i + 1))) if p.get("live") else ("М%d" % int(p.get("m", i + 1)))
			draw_string(fnt, Vector2(cx - 16.0, r.size.y - 8.0), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UIKit.MUTED)


class CityMapWidget extends Control:
	var hud_ref
	var prog: Dictionary = {}
	var pins: Array = []
	var hover_idx := -2

	func setup(h, p: Dictionary) -> void:
		hud_ref = h
		prog = p
		clip_contents = true
		custom_minimum_size = Vector2(0, 258)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _build_pins(sz: Vector2) -> void:
		pins.clear()
		if hud_ref == null or hud_ref.sim == null: return
		var n: int = hud_ref.sim.D.levels.size()
		var coords := [
			Vector2(0.09, 0.76),
			Vector2(0.20, 0.58),
			Vector2(0.31, 0.78),
			Vector2(0.38, 0.42),
			Vector2(0.49, 0.66),
			Vector2(0.56, 0.30),
			Vector2(0.65, 0.56),
			Vector2(0.73, 0.26),
			Vector2(0.78, 0.74),
			Vector2(0.85, 0.48),
			Vector2(0.91, 0.76),
			Vector2(0.92, 0.24),
		]
		for i in n:
			var uv: Vector2 = coords[i] if i < coords.size() else Vector2(0.10 + 0.80 * float(i) / float(maxi(1, n - 1)), 0.50)
			pins.append({"idx": i, "pos": Vector2(uv.x * sz.x, uv.y * sz.y)})
		pins.append({"idx": -1, "pos": Vector2(0.16 * sz.x, 0.22 * sz.y)}) # Sandbox island

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var nh := -2
			for p in pins:
				if _hit(p, event.position):
					nh = int(p.idx); break
			if nh != hover_idx:
				hover_idx = nh
				queue_redraw()
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			for p in pins:
				if _hit(p, event.position):
					var idx: int = int(p.idx)
					hud_ref.game.click()
					if idx == -1:
						if hud_ref.game.has_sandbox_save(): hud_ref.game.load_sandbox()
						else: hud_ref.game.start_sandbox()
					elif hud_ref.game.unlocked(idx):
						if hud_ref.game.has_save(idx):
							if hud_ref.game.load_game(idx): hud_ref.game.resume_level()
						else:
							hud_ref.game.start_level(idx)
					return

	func _hit(pin: Dictionary, point: Vector2) -> bool:
		var delta: Vector2 = point - pin.pos
		if pin.idx == -1: return absf(delta.x) <= 56.0 and absf(delta.y) <= 20.0
		return delta.length() <= 23.0

	func _river_point(t: float, sz: Vector2) -> Vector2:
		return Vector2(t * sz.x, (0.53 + sin(t * TAU - 0.7) * 0.14) * sz.y)

	func _draw() -> void:
		var sz := size
		if sz.x < 100.0 or sz.y < 100.0: return
		_build_pins(sz)
		draw_style_box(UIKit.box(Color("#e6eadc"), 16, 0, 0, UIKit.LINE), Rect2(Vector2.ZERO, sz))

		# The grid and small blocks give the pins a recognizable city backdrop.
		for col in 12:
			for row in 6:
				var origin := Vector2(14 + col * (sz.x - 20) / 12, 14 + row * (sz.y - 20) / 6)
				draw_rect(Rect2(origin, Vector2((sz.x - 20) / 12 - 7, (sz.y - 20) / 6 - 7)), Color("#dae2d2") if (col + row * 3) % 5 < 3 else Color("#d3e1ce"))
				draw_rect(Rect2(origin + Vector2(4, 4), Vector2((sz.x - 20) / 12 - 15, (sz.y - 20) / 6 - 16)), Color("#e9eddf"))
		var river := PackedVector2Array()
		for i in range(-2, 35): river.append(_river_point(i / 32.0, sz))
		draw_polyline(river, Color("#f9f7eb"), 31.0, true)
		draw_polyline(river, Color("#a4c9c5"), 25.0, true)
		draw_polyline(river, Color("#b6d8d0"), 13.0, true)

		var route := PackedVector2Array()
		for pin in pins:
			if pin.idx >= 0: route.append(pin.pos)
		if route.size() >= 2:
			draw_polyline(route, Color("#fcfaf4"), 7.0, true)
			draw_polyline(route, Color("#9aafa2"), 2.0, true)
		var done: Array = prog.get("done", [])
		var stars: Dictionary = prog.get("stars", {})
		var face := UIKit.font_800
		for pin in pins:
			var idx: int = pin.idx
			var pt: Vector2 = pin.pos
			if idx == -1:
				var width := 112.0
				var tag := Rect2(pt - Vector2(width * 0.5, 16), Vector2(width, 32))
				draw_style_box(UIKit.box(UIKit.ACCENT if hover_idx == idx else Color("#d5e9db"), 16, 0, 0, Color("#a5c1af")), tag)
				draw_string(face, tag.position + Vector2(10, 22), "Песочница", HORIZONTAL_ALIGNMENT_CENTER, 92, 15, Color.WHITE if hover_idx == idx else UIKit.ACCENT)
				continue
			var open := idx == 0 or (idx - 1) in done
			var complete := idx in done
			var radius := 17.0 if open else 14.0
			var fill := UIKit.ACCENT if open else Color("#eff1e9")
			if complete: fill = Color("#2b7464")
			if hover_idx == idx and open: fill = fill.lightened(0.17)
			draw_circle(pt, radius + 3, UIKit.SURFACE, true, -1.0, true)
			draw_circle(pt, radius, fill, true, -1.0, true)
			if open and not complete:
				draw_arc(pt, radius + 4.0, 0, TAU, 32, UIKit.ACCENT, 1.4, true)
			draw_string(face, pt + Vector2(-radius, 5), str(idx + 1), HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, 15, Color.WHITE if open else UIKit.MUTED)
			var score := int(stars.get(str(idx), int(complete)))
			if score > 0:
				draw_string(face, pt + Vector2(-25, -radius - 5), "★".repeat(score), HORIZONTAL_ALIGNMENT_CENTER, 50, 13, UIKit.WARNING)
