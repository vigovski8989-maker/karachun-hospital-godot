extends PanelContainer

signal dismissed
signal action_pressed

const TOPICS := {
	"🚑": ["Скорая помощь", "ambulance"],
	"⚡": ["Электросеть", "bolt"],
	"📆": ["Финансы", "calendar"],
	"📻": ["Радио больницы", "radio"],
	"🦠": ["Эпидемиология", "health"],
	"✉": ["История пациента", "letter"],
	"🏆": ["Достижение", "goals"],
	"🏅": ["Достижение", "goals"],
	"⚠": ["Внимание", "alert"],
}

var notice_text: String
var urgent: bool
var time_left: float
var duration: float
var close_button: Button
var action_button: Button
var action_caption: String
var _timer: ProgressBar

func _init(message: Dictionary, caption := "") -> void:
	notice_text = str(message.text)
	urgent = bool(message.urgent)
	duration = 9.0 if urgent else 5.8
	time_left = duration
	action_caption = caption

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var heading := "Внимание" if urgent else ""
	var icon := "alert" if urgent else "bell"
	var text := notice_text
	for prefix in TOPICS:
		if not text.begins_with(prefix): continue
		heading = "Почта больницы" if (prefix == "✉" and ("Входящ" in notice_text)) else TOPICS[prefix][0]
		icon = TOPICS[prefix][1]
		text = text.trim_prefix(prefix).trim_prefix("\uFE0F").strip_edges()
		break

	var accent := UIKit.WARNING if urgent else UIKit.ACCENT
	var tint := UIKit.WARNING_SOFT if urgent else UIKit.ACCENT_SOFT
	if icon == "radio":
		accent = Color("#595280")
		tint = Color("#eee9f5")
	elif icon == "goals":
		accent = Color("#776023")
		tint = Color("#f6f0d7")
	var surface := UIKit.box(UIKit.SURFACE.lerp(tint, 0.38), 15, 12, 9, UIKit.LINE.lerp(accent, 0.22))
	surface.border_width_left = 4
	surface.border_color = tint.lerp(accent, 0.65)
	surface.shadow_color = Color(0.06, 0.16, 0.13, 0.24)
	surface.shadow_size = 8
	surface.shadow_offset = Vector2(0, 3)
	add_theme_stylebox_override("panel", surface)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 6)
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layout)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(row)

	var emblem := PanelContainer.new()
	emblem.add_theme_stylebox_override("panel", UIKit.box(tint, 10, 8, 8))
	emblem.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	emblem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	emblem.add_child(UIKit.Icon.new(icon, accent, 23))
	row.add_child(emblem)

	var copy := VBoxContainer.new()
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	copy.add_theme_constant_override("separation", 1)
	copy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(copy)
	if heading != "": copy.add_child(UIKit.label(heading, 16, accent, true))
	var body := UIKit.label(text, 17, UIKit.TEXT)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.max_lines_visible = 3
	body.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	copy.add_child(body)

	close_button = Button.new()
	close_button.custom_minimum_size = Vector2(42, 42)
	close_button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close_button.tooltip_text = "Закрыть уведомление"
	close_button.pressed.connect(func(): dismissed.emit())
	UIKit.style_btn(close_button, "tool")
	row.add_child(close_button)
	var cross := UIKit.Icon.new("close", accent, 18)
	cross.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	close_button.add_child(cross)
	if action_caption != "":
		action_button = Button.new()
		action_button.text = action_caption
		action_button.custom_minimum_size.y = 48
		action_button.size_flags_horizontal = Control.SIZE_SHRINK_END
		action_button.add_theme_font_size_override("font_size", 16)
		UIKit.style_btn(action_button, "teal")
		action_button.pressed.connect(func(): action_pressed.emit())
		layout.add_child(action_button)

	_timer = ProgressBar.new()
	_timer.show_percentage = false
	_timer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_timer.max_value = duration
	_timer.step = 0.0
	_timer.value = duration
	_timer.custom_minimum_size.y = 3.0
	_timer.add_theme_stylebox_override("background", UIKit.box(tint, 2, 0, 0))
	_timer.add_theme_stylebox_override("fill", UIKit.box(accent, 2, 0, 0))
	layout.add_child(_timer)
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func advance(delta: float) -> bool:
	time_left = maxf(0.0, time_left - delta)
	_timer.value = time_left
	if time_left < 0.32: modulate.a = time_left / 0.32
	return time_left > 0.0
