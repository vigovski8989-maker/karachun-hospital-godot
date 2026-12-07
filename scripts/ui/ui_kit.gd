class_name UIKit
extends RefCounted

const TEXT := Color("#172e2c")
const MUTED := Color("#4e6661")
const ACCENT := Color("#135c51")
const ACCENT_SOFT := Color("#d9eee4")
const DANGER := Color("#9a342d")
const DANGER_SOFT := Color("#f8e5df")
const WARNING := Color("#85501c")
const WARNING_SOFT := Color("#fbedd6")
const SURFACE := Color("#fcfaf4")
const FIELD := Color("#f1f0e7")
const LINE := Color("#d9dfd4")

const TOUCH_H := 52
const BUILD_H := 62

static var _theme: Theme
static var font_600: Font
static var font_800: Font
static var _buttons := {}

static func _font(latin: FontFile, cyrillic: FontFile, emoji: FontFile) -> FontFile:
	var face := latin.duplicate() as FontFile
	face.fallbacks = [cyrillic, emoji, ThemeDB.fallback_font]
	return face

static func theme() -> Theme:
	if _theme: return _theme
	var emoji := preload("res://assets/fonts/TwemojiMozilla.ttf")
	font_600 = _font(preload("res://assets/fonts/nunito-latin-600.woff2"), preload("res://assets/fonts/nunito-cyrillic-600.woff2"), emoji)
	font_800 = _font(preload("res://assets/fonts/nunito-latin-800.woff2"), preload("res://assets/fonts/nunito-cyrillic-800.woff2"), emoji)
	var t := Theme.new()
	t.default_font = font_600
	t.default_font_size = 19
	t.set_color("font_color", "Label", TEXT)
	t.set_font("font", "Button", font_800)
	for state in _button_styles(""):
		t.set_stylebox(state, "Button", _buttons[""][state])
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		t.set_color(state, "Button", TEXT)
	t.set_color("font_disabled_color", "Button", MUTED)
	t.set_stylebox("panel", "PanelContainer", surface_style())
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_font("bold_font", "RichTextLabel", font_800)
	t.set_font("normal_font", "RichTextLabel", font_600)
	t.set_font_size("normal_font_size", "RichTextLabel", 19)
	t.set_font_size("bold_font_size", "RichTextLabel", 19)
	var scroll := box(Color("#b2c4b9"), 5, 4, 1)
	t.set_stylebox("grabber", "VScrollBar", scroll)
	t.set_stylebox("grabber_highlight", "VScrollBar", scroll)
	t.set_stylebox("grabber_pressed", "VScrollBar", scroll)
	t.set_stylebox("scroll", "VScrollBar", box(Color.TRANSPARENT, 5, 4, 1))
	t.set_stylebox("normal", "LineEdit", box(Color.WHITE, 12, 12, 10, LINE))
	t.set_stylebox("focus", "LineEdit", _buttons[""].focus)
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", MUTED)
	t.set_color("caret_color", "LineEdit", ACCENT)
	t.set_color("selection_color", "LineEdit", ACCENT)
	_theme = t
	return t

static func box(col: Color, radius: int, margin_x: int, margin_y: int, border := Color.TRANSPARENT) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	if border.a > 0:
		sb.set_border_width_all(1)
		sb.border_color = border
	sb.content_margin_left = margin_x
	sb.content_margin_right = margin_x
	sb.content_margin_top = margin_y
	sb.content_margin_bottom = margin_y
	return sb

static func surface_style() -> StyleBoxFlat:
	var sb := box(SURFACE, 22, 16, 14, LINE)
	sb.shadow_color = Color(0.05, 0.14, 0.12, 0.20)
	sb.shadow_size = 12
	sb.shadow_offset = Vector2(0, 5)
	return sb

static func _button_styles(kind: String) -> Dictionary:
	if _buttons.has(kind): return _buttons[kind]
	var base := FIELD
	var border := LINE
	var margin := 12
	match kind:
		"grn": base = ACCENT; border = Color.TRANSPARENT
		"teal", "on": base = ACCENT_SOFT; border = Color("#afd1c4")
		"red": base = DANGER_SOFT; border = Color("#ecc8bd")
		"nav", "tool": base = Color.TRANSPARENT; border = Color.TRANSPARENT; margin = 4
		"card": base = Color.WHITE; border = LINE
		"badge": base = Color("#1b6d7a"); border = Color("#fcfaf4"); margin = 13
		"badge_delay": base = Color("#805224"); border = Color("#fcfaf4"); margin = 13
		"badge_warn": base = Color("#bf4938"); border = Color("#fcfaf4"); margin = 13
	var hover := Color("#e9efe7") if base.a == 0 else base.lerp(ACCENT, 0.09)
	var badge := kind.begins_with("badge")
	if kind == "grn" or badge: hover = base.lightened(0.10)
	var rad := 22 if badge else 12
	var focus := box(Color.TRANSPARENT, rad, 0, 0)
	focus.set_border_width_all(2)
	focus.border_color = Color("#518c7c")
	var mk_b := func(c: Color) -> StyleBoxFlat:
		var sb := box(c, rad, margin, 7 if badge else 8, border)
		if badge:
			sb.set_border_width_all(2)
			sb.shadow_color = Color(0.04, 0.12, 0.12, 0.34)
			sb.shadow_size = 8
			sb.shadow_offset = Vector2(0, 3)
		return sb
	_buttons[kind] = {
		"normal": mk_b.call(base),
		"hover": mk_b.call(hover),
		"pressed": mk_b.call(hover.darkened(0.06)),
		"disabled": box(Color("#ebece4"), rad, margin, 8, LINE),
		"focus": focus,
	}
	return _buttons[kind]

static func style_btn(b: Button, kind: String) -> void:
	var styles := _button_styles(kind)
	for state in styles: b.add_theme_stylebox_override(state, styles[state])
	var ink := TEXT
	match kind:
		"grn", "badge", "badge_warn", "badge_delay": ink = Color.WHITE
		"red": ink = DANGER
		"teal", "on": ink = ACCENT
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(state, ink)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not b.disabled else Control.CURSOR_ARROW

static func bar_style() -> StyleBoxFlat:
	var sb := surface_style()
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb

static func chip_style(col: Color) -> StyleBoxFlat:
	return box(col, 8, 9, 4)

static func label(value: String, font_size: int, ink := TEXT, strong := false) -> Label:
	var l := Label.new()
	l.text = value
	l.add_theme_color_override("font_color", ink)
	l.add_theme_font_size_override("font_size", font_size)
	if strong: l.add_theme_font_override("font", font_800)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

# Native line icons share the same geometry on both platforms.
class SkillSegments extends Control:
	var amount: float
	var ink: Color

	func _init(value: float, fill: Color) -> void:
		amount = value
		ink = fill
		custom_minimum_size.y = 6.0
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var width := maxf(0.0, (size.x - 12.0) / 5.0)
		for step in 5:
			var origin := Vector2(step * (width + 3.0), 0.0)
			draw_rect(Rect2(origin, Vector2(width, size.y)), UIKit.LINE)
			var filled := width * clampf((amount - 20.0 * step) / 20.0, 0.0, 1.0)
			if filled > 0.0: draw_rect(Rect2(origin, Vector2(filled, size.y)), ink)

class Icon extends Control:
	var glyph: String
	var ink: Color
	var extent: float

	func _init(key: String, tint := ACCENT, pixels := 24.0) -> void:
		glyph = key
		ink = tint
		extent = pixels
		custom_minimum_size = Vector2.ONE * pixels
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _line(points: Array) -> void:
		draw_polyline(PackedVector2Array(points), ink, 1.7, true)

	func _rect(x: float, y: float, w: float, h: float) -> void:
		draw_rect(Rect2(x, y, w, h), ink, false, 1.7, true)

	func _ring(x: float, y: float, r: float) -> void:
		draw_arc(Vector2(x, y), r, 0, TAU, 32, ink, 1.7, true)

	func _draw() -> void:
		var edge := minf(extent, minf(size.x, size.y))
		draw_set_transform((size - Vector2.ONE * edge) * 0.5, 0.0, Vector2.ONE * (edge / 24.0))
		match glyph:
			"rooms":
				_rect(4, 4, 16, 16)
				_line([Vector2(12, 4), Vector2(12, 10), Vector2(20, 10)])
				_line([Vector2(4, 15), Vector2(10, 15), Vector2(10, 20)])
			"items":
				_line([Vector2(4, 8), Vector2(12, 4), Vector2(20, 8), Vector2(20, 16), Vector2(12, 20), Vector2(4, 16), Vector2(4, 8), Vector2(12, 12), Vector2(20, 8)])
				_line([Vector2(12, 12), Vector2(12, 20)])
			"staff", "hire":
				_ring(9, 7, 3)
				draw_arc(Vector2(9, 19), 6.5, PI, TAU, 24, ink, 1.7, true)
				if glyph == "hire":
					_line([Vector2(15, 11), Vector2(22, 11)])
					_line([Vector2(18.5, 7.5), Vector2(18.5, 14.5)])
				else:
					draw_arc(Vector2(17, 8), 2.6, -1.95, 1.4, 18, ink, 1.7, true)
					draw_arc(Vector2(16, 19), 5.2, 4.8, TAU, 18, ink, 1.7, true)
			"goals":
				_ring(12, 12, 8)
				_ring(12, 12, 4)
				draw_circle(Vector2(12, 12), 1.25, ink, true, -1.0, true)
			"menu":
				for y in [6, 12, 18]:
					_line([Vector2(5, y), Vector2(19, y)])
			"pause":
				for x in [9, 15]: _line([Vector2(x, 6), Vector2(x, 18)])
			"play":
				draw_colored_polygon(PackedVector2Array([Vector2(8, 5), Vector2(19, 12), Vector2(8, 19)]), ink)
			"camera":
				draw_arc(Vector2(12, 12), 7.6, -0.62, TAU - 1.38, 32, ink, 1.7, true)
				_line([Vector2(20, 4), Vector2(20, 9), Vector2(15, 9)])
			"overview":
				_line([Vector2(4, 9), Vector2(4, 4), Vector2(9, 4)])
				_line([Vector2(15, 4), Vector2(20, 4), Vector2(20, 9)])
				_line([Vector2(20, 15), Vector2(20, 20), Vector2(15, 20)])
				_line([Vector2(9, 20), Vector2(4, 20), Vector2(4, 15)])
				_rect(9.5, 9.5, 5, 5)
			"layers":
				_line([Vector2(3, 9), Vector2(12, 4), Vector2(21, 9), Vector2(12, 14), Vector2(3, 9)])
				_line([Vector2(3, 13), Vector2(12, 18), Vector2(21, 13)])
			"health":
				_line([Vector2(4, 12), Vector2(8, 12), Vector2(10, 6), Vector2(13, 18), Vector2(15, 12), Vector2(20, 12)])
			"cross":
				draw_rect(Rect2(10, 4, 4, 16), ink)
				draw_rect(Rect2(4, 10, 16, 4), ink)
			"lock":
				draw_arc(Vector2(12, 10), 4.5, PI, TAU, 24, ink, 1.7, true)
				_rect(6, 10, 12, 10)
				_line([Vector2(12, 14), Vector2(12, 16.5)])
			"chair":
				_line([Vector2(6, 5), Vector2(6, 19)])
				_line([Vector2(6, 12), Vector2(18, 12), Vector2(18, 19)])
				_line([Vector2(6, 15), Vector2(18, 15)])
			"plant":
				_line([Vector2(7, 14), Vector2(17, 14), Vector2(15, 20), Vector2(9, 20), Vector2(7, 14)])
				_line([Vector2(12, 14), Vector2(12, 8), Vector2(17, 4), Vector2(18, 8), Vector2(12, 11), Vector2(7, 9), Vector2(6, 5), Vector2(12, 8)])
			"bin":
				_line([Vector2(5, 7), Vector2(19, 7)])
				_line([Vector2(9, 7), Vector2(9, 4), Vector2(15, 4), Vector2(15, 7)])
				_line([Vector2(7, 10), Vector2(8, 20), Vector2(16, 20), Vector2(17, 10)])
			"close":
				_line([Vector2(6, 6), Vector2(18, 18)])
				_line([Vector2(18, 6), Vector2(6, 18)])
			"minimize":
				_line([Vector2(6, 12), Vector2(18, 12)])
			"expand":
				_line([Vector2(6, 14), Vector2(12, 8), Vector2(18, 14)])
			"bell":
				draw_arc(Vector2(12, 9), 4.5, PI, TAU, 20, ink, 1.7, true)
				_line([Vector2(7.5, 9), Vector2(7.5, 13), Vector2(5, 16), Vector2(19, 16), Vector2(16.5, 13), Vector2(16.5, 9)])
				draw_arc(Vector2(12, 18), 2.2, 0, PI, 16, ink, 1.7, true)
			"alert":
				_ring(12, 12, 8.5)
				_line([Vector2(12, 7.5), Vector2(12, 13)])
				draw_circle(Vector2(12, 16.4), 1.0, ink, true, -1.0, true)
			"ambulance":
				_line([Vector2(5, 17), Vector2(3, 17), Vector2(3, 7), Vector2(15, 7), Vector2(20, 11), Vector2(21, 17), Vector2(19, 17)])
				_line([Vector2(9, 17), Vector2(15, 17)])
				_ring(7, 17, 2)
				_ring(17, 17, 2)
				_line([Vector2(6, 11), Vector2(12, 11)])
				_line([Vector2(9, 8.5), Vector2(9, 13.5)])
			"bolt":
				_line([Vector2(13, 3), Vector2(5, 13), Vector2(11, 13), Vector2(10, 21), Vector2(19, 10), Vector2(13, 10), Vector2(13, 3)])
			"calendar":
				_rect(5, 6, 14, 14)
				_line([Vector2(5, 10), Vector2(19, 10)])
				_line([Vector2(9, 4), Vector2(9, 8)])
				_line([Vector2(15, 4), Vector2(15, 8)])
			"radio":
				_rect(4, 9, 16, 10)
				_line([Vector2(6, 9), Vector2(18, 4)])
				_line([Vector2(12, 12), Vector2(17, 12)])
				_ring(9, 14.5, 2)
			"letter":
				_rect(4, 6, 16, 12)
				_line([Vector2(4, 7), Vector2(12, 13), Vector2(20, 7)])
			"undo":
				_line([Vector2(9, 5), Vector2(4, 10), Vector2(9, 15)])
				draw_arc(Vector2(13, 14), 5.0, -PI * 0.5, PI * 0.5, 18, ink, 1.7, true)
				_line([Vector2(4, 10), Vector2(13, 10)])
				_line([Vector2(8, 19), Vector2(13, 19)])
			_:
				_rect(5, 5, 14, 14)
				_line([Vector2(8, 12), Vector2(16, 12)])
				_line([Vector2(12, 8), Vector2(12, 16)])
