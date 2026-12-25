class_name StatusBubbles
extends RefCounted

# Crisp, emoji-font-independent 3D status icons for patients & staff + camera zoom LOD decluttering (Priority 3.3).

const ZOOM_WORK_MAX := 33.0
const ZOOM_MID_MAX := 42.0

const EXISTING_THOUGHT_ICONS := {
	"🚽": {"key": "wc_need", "file": "th_wc", "urgent": false},
	"😖": {"key": "wc_urgent", "file": "th_urgent", "urgent": true},
	"🤢": {"key": "wc_dirty", "file": "th_dirty", "urgent": true},
}

static var _cache: Dictionary = {}


# Shared read-only answers: every visible puppet asks three times a frame.
const _VIS_NEAR := {"status": true, "badge": true, "caption": true}
const _VIS_MID_URGENT := {"status": true, "badge": false, "caption": false}
const _VIS_OFF := {"status": false, "badge": false, "caption": false}
static func zoom_visibility(zoom: float, urgent: bool) -> Dictionary:
	if zoom <= ZOOM_WORK_MAX:
		return _VIS_NEAR
	if zoom <= ZOOM_MID_MAX:
		return _VIS_MID_URGENT if urgent else _VIS_OFF
	return _VIS_OFF


# Marks over heads keep about the same size on the screen: a third larger close up than from the working height.
# `short_side` is how many metres the shorter side of the screen shows (WorldView sets it every frame), so a wide
# window and an upright phone get the same marks. The answer is in metres, in steps: each new size rebuilds a quad.
static var short_side := 22.0
static func mark_width() -> float:
	return snappedf(clampf(38.0 - .72 * short_side, 17.0, 33.0) / 540.0 * short_side, .03)


# Lines said over heads: letters of 11-15 pixels (of 540 across the screen) at any height of the camera. They used to
# have a size in metres and were 2-5 pixels high from where the game is played. From higher up there is no room for them.
const CAPTION_SIDE_MAX := 26.0
const CAPTION_FONT := 28
static func caption_pixel() -> float:
	return clampf(16.0 - .2 * short_side, 11.0, 15.0) / 540.0 * short_side / CAPTION_FONT


# The picture of a disease on a white disc with a rim, in one texture: one quad a head, and it is not lost on any floor.
# Reading the picture back from video memory may hold a frame on a phone, so WorldView makes those of a level as it loads.
const BADGE_PX := 144
const PICTURE_PX := 96
static var _badges: Dictionary = {}
static var _discs: Dictionary = {}
const DISC := Color("#ffffff")
const DISC_FOR_PALE := Color("#4d8794")    # a cloud or a white spark was lost on white
static func badge(picture: Texture2D) -> Texture2D:
	if picture == null: return null
	if _badges.has(picture): return _badges[picture]
	var art := picture.get_image()
	if art == null or art.is_empty(): return picture   # no pixels to read without a renderer
	if art.is_compressed(): art.decompress()
	art.clear_mipmaps()
	art.convert(Image.FORMAT_RGBA8)
	if art.get_size() != Vector2i(PICTURE_PX, PICTURE_PX): art.resize(PICTURE_PX, PICTURE_PX, Image.INTERPOLATE_LANCZOS)
	var out: Image = _disc(DISC_FOR_PALE if is_pale(art) else DISC).duplicate()
	out.blend_rect(art, Rect2i(0, 0, PICTURE_PX, PICTURE_PX), Vector2i.ONE * ((BADGE_PX - PICTURE_PX) / 2))
	out.generate_mipmaps()
	_badges[picture] = ImageTexture.create_from_image(out)
	return _badges[picture]


static func _disc(fill: Color) -> Image:
	if _discs.has(fill): return _discs[fill]
	var disc := Image.create(BADGE_PX, BADGE_PX, false, Image.FORMAT_RGBA8)
	for y in BADGE_PX:
		for x in BADGE_PX:
			var d := Vector2(x + .5, y + .5).distance_to(Vector2.ONE * BADGE_PX * .5)
			var c := fill.lerp(Color("#1d6f78"), smoothstep(60.0, 62.0, d))
			c.a = 1.0 - smoothstep(69.5, 71.5, d)
			disc.set_pixel(x, y, c)
	_discs[fill] = disc
	return disc


# Hardly a tenth of the picture is darker than the white disc by a quarter.
static func is_pale(art: Image) -> bool:
	var small: Image = art.duplicate()
	if small.is_compressed(): small.decompress()
	small.resize(24, 24, Image.INTERPOLATE_BILINEAR)
	var dark := 0
	for y in 24:
		for x in 24:
			var c := small.get_pixel(x, y)
			dark += int((1.0 - c.get_luminance()) * c.a > .25)
	return dark < 24 * 24 * .11


static func resolve(sim, e: Dictionary, is_staff: bool) -> Dictionary:
	var st: String = str(e.get("state", ""))
	if st in ["dead", "gone", "leave"]:
		return {"key": "", "urgent": false}
	if is_staff:
		if bool(e.get("raise_wanted", false)):
			return {"key": "raise", "urgent": true}
		if st in ["tocoffee", "coffee"]:
			return {"key": "coffee", "urgent": false}
		var fat: float = float(e.get("fat", 0.0))
		if fat >= 78.0 and st not in ["rest", "torest"]:
			return {"key": "tired", "urgent": fat >= 90.0}
		if TraitBehaviors.has_coffee_boost(sim, e) and st in ["work", "goto"] and float(e.get("fat", 0.0)) < 40.0:
			if str(e.get("trait", "")) == "coffee_addict":
				return {"key": "coffee", "urgent": false}
		return {"key": "", "urgent": false}

	# Patients
	var thought: String = str(e.get("thought")) if e.get("thought") != null else ""
	if EXISTING_THOUGHT_ICONS.has(thought) and st in ["queue", "wc1", "seek", "enter"]:
		var info: Dictionary = EXISTING_THOUGHT_ICONS[thought]
		return {"key": str(info.key), "urgent": bool(info.urgent)}
	if st == "queue" and float(e.get("pat", 100.0)) < 28.0:
		return {"key": "angry", "urgent": true}
	if bool(e.get("_cold_now", false)):
		return {"key": "cold", "urgent": false}
	if thought == "🥤" or (str(e.get("pat_trait", "")) == "thirsty" and st == "queue" and not bool(e.get("drank_soda", false)) and float(e.get("pat", 100.0)) < 68.0):
		return {"key": "thirsty", "urgent": false}
	if thought == "🔍" and st in ["seek", "queue"]:
		return {"key": "search", "urgent": false}
	return {"key": "", "urgent": false}


static func icon(key: String) -> Texture2D:
	if key == "":
		return null
	if _cache.has(key):
		return _cache[key]
	for entry in EXISTING_THOUGHT_ICONS.values():
		if str(entry.key) == key:
			var path := "res://assets/icons/%s.png" % str(entry.file)
			var tex: Texture2D = load(path) if ResourceLoader.exists(path) else null
			_cache[key] = tex
			return tex
	var created: ImageTexture = _build_icon(key)
	_cache[key] = created
	return created


static func _build_icon(key: String) -> ImageTexture:
	var sz := 64
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var bg := Color("#f9f6ee")
	var rim := Color("#2c5a52")
	match key:
		"angry":
			bg = Color("#fff0ec")
			rim = Color("#d1382c")
		"cold":
			bg = Color("#edf7ff")
			rim = Color("#2c7fc9")
		"thirsty":
			bg = Color("#eefcf9")
			rim = Color("#249688")
		"coffee":
			bg = Color("#fcf4e8")
			rim = Color("#87522c")
		"tired":
			bg = Color("#f2effb")
			rim = Color("#654aa8")
		"raise":
			bg = Color("#fff8e3")
			rim = Color("#d48e1f")
		"search":
			bg = Color("#eff7fc")
			rim = Color("#31739c")

	var c := Vector2(31.5, 30.0)
	for y in sz:
		for x in sz:
			var p := Vector2(float(x), float(y))
			var d := p.distance_to(c)
			if d <= 24.5:
				img.set_pixel(x, y, rim if d >= 20.5 else bg)
			elif y >= 50 and y <= 59 and absf(float(x) - 31.5) <= (59.0 - float(y)) * 0.65:
				img.set_pixel(x, y, rim if y >= 56 or absf(float(x) - 31.5) >= (59.0 - float(y)) * 0.65 - 2.0 else bg)

	match key:
		"thirsty":
			_fill_rect(img, 24, 24, 16, 20, Color("#49a8c9"))
			_fill_rect(img, 26, 22, 12, 4, Color("#e8f4f8"))
			_fill_line(img, 32, 24, 38, 14, 2.2, Color("#d9483b"))
			_fill_rect(img, 27, 29, 10, 6, Color("#ffffff"))
		"cold":
			var snow := Color("#2384d6")
			_fill_line(img, 31.5, 16, 31.5, 44, 2.4, snow)
			_fill_line(img, 19.5, 23, 43.5, 37, 2.2, snow)
			_fill_line(img, 19.5, 37, 43.5, 23, 2.2, snow)
			_dot(img, 31.5, 30.0, 4.2, Color("#73c5ff"))
		"angry":
			var rd := Color("#d92b24")
			_fill_rect(img, 29, 16, 5, 18, rd)
			_dot(img, 31.5, 40.5, 3.2, rd)
			_fill_line(img, 19, 19, 25, 22, 2.0, Color("#2a1614"))
			_fill_line(img, 44, 19, 38, 22, 2.0, Color("#2a1614"))
		"coffee":
			_fill_rect(img, 22, 26, 17, 14, Color("#7a4626"))
			_fill_rect(img, 20, 40, 22, 3, Color("#c79b6b"))
			_fill_rect(img, 39, 29, 4, 8, Color("#7a4626"))
			_fill_line(img, 27, 23, 25, 16, 1.8, Color("#b88e68"))
			_fill_line(img, 33, 23, 35, 15, 1.8, Color("#b88e68"))
		"tired":
			_dot(img, 29.0, 32.0, 9.5, Color("#6e52b8"))
			_dot(img, 33.5, 29.5, 8.2, bg)
			_fill_line(img, 34, 18, 42, 18, 1.8, Color("#49318c"))
			_fill_line(img, 42, 18, 34, 26, 1.8, Color("#49318c"))
			_fill_line(img, 34, 26, 42, 26, 1.8, Color("#49318c"))
		"raise":
			var gold := Color("#e09b1d")
			_fill_rect(img, 21, 33, 21, 7, gold)
			_fill_line(img, 21, 33, 21, 21, 2.6, gold)
			_fill_line(img, 21, 21, 28, 29, 2.4, gold)
			_fill_line(img, 28, 29, 31.5, 19, 2.6, gold)
			_fill_line(img, 31.5, 19, 35, 29, 2.4, gold)
			_fill_line(img, 35, 29, 42, 21, 2.4, gold)
			_fill_line(img, 42, 21, 42, 33, 2.6, gold)
			_dot(img, 31.5, 18.0, 2.5, Color("#e84635"))
		"search":
			var b := Color("#2a6f99")
			for yy in range(16, 39):
				for xx in range(18, 41):
					var dd := Vector2(float(xx), float(yy)).distance_to(Vector2(29.0, 27.0))
					if dd <= 10.0 and dd >= 7.0:
						img.set_pixel(xx, yy, b)
			_fill_line(img, 36, 34, 44, 42, 3.2, b)

	img.generate_mipmaps()   # it is drawn at a third of its size
	return ImageTexture.create_from_image(img)


static func _fill_rect(img: Image, x0: int, y0: int, w: int, h: int, col: Color) -> void:
	for y in range(maxi(0, y0), mini(img.get_height(), y0 + h)):
		for x in range(maxi(0, x0), mini(img.get_width(), x0 + w)):
			img.set_pixel(x, y, col)


static func _dot(img: Image, cx: float, cy: float, r: float, col: Color) -> void:
	for y in range(maxi(0, floori(cy - r - 1.0)), mini(img.get_height(), ceili(cy + r + 1.0))):
		for x in range(maxi(0, floori(cx - r - 1.0)), mini(img.get_width(), ceili(cx + r + 1.0))):
			if Vector2(float(x), float(y)).distance_to(Vector2(cx, cy)) <= r:
				img.set_pixel(x, y, col)


static func _fill_line(img: Image, x0: float, y0: float, x1: float, y1: float, r: float, col: Color) -> void:
	var a := Vector2(x0, y0)
	var b := Vector2(x1, y1)
	var ab := b - a
	var len_sq := ab.length_squared()
	if len_sq < 0.001:
		_dot(img, x0, y0, r, col)
		return
	var minx: int = maxi(0, floori(minf(x0, x1) - r - 1.0))
	var maxx: int = mini(img.get_width() - 1, ceili(maxf(x0, x1) + r + 1.0))
	var miny: int = maxi(0, floori(minf(y0, y1) - r - 1.0))
	var maxy: int = mini(img.get_height() - 1, ceili(maxf(y0, y1) + r + 1.0))
	for y in range(miny, maxy + 1):
		for x in range(minx, maxx + 1):
			var t := clampf((Vector2(float(x), float(y)) - a).dot(ab) / len_sq, 0.0, 1.0)
			if Vector2(float(x), float(y)).distance_to(a + ab * t) <= r:
				img.set_pixel(x, y, col)
