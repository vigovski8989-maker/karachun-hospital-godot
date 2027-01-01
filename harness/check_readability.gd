# What the player sees without touching the camera: the frame a level opens with, and the marks over the patients.
#   godot --headless --path . -s res://harness/check_readability.gd
extends SceneTree

var failures := 0
var game
var labels_seen := 0
var sim

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.snd_node.on = false
	for i in 3: await process_frame
	for wide in [false, true]:
		root.size = Vector2i(1280, 720) if wide else Vector2i(540, 1200)
		for i in 3: await process_frame
		var view := "wide" if wide else "upright"
		for lv in [0, 1, 6]: _empty_level(lv, view)
		_first_days(view)
		await _marks(view)
		await _names(view)
	_made_beforehand()
	await _said()
	await _said_on_the_sofa()
	await _lab_stools()
	await _ambulance_plate()
	await _fine_is_shown()
	_date_and_day()
	await _pile()
	await _queue_label()
	game.queue_free()
	await process_frame
	print("READABILITY_CHECK: ", "OK" if failures == 0 else "%d errors" % failures)
	quit(0 if failures == 0 else 1)

func _check(condition: bool, description: String) -> void:
	if condition: return
	failures += 1
	printerr("FAIL: ", description)

func _on_map(x: float, y: float) -> bool:
	return game.hud.map_area().has_point(game.cam.unproject_position(Vector3(x, 0, y)))

# how much of the free part of the screen shows the ground in front of the hospital
func _street_share() -> float:
	var area: Rect2 = game.hud.map_area()
	var street := 0
	var all := 0
	for i in 20:
		for j in 20:
			var at := area.position + area.size * Vector2((i + .5) / 20.0, (j + .5) / 20.0)
			var from: Vector3 = game.cam.project_ray_origin(at)
			var ray: Vector3 = game.cam.project_ray_normal(at)
			all += 1
			street += int((from - ray * (from.y / ray.y)).z > float(sim.S.ent.y) + 1.0)
	return float(street) / all

func _empty_level(lv: int, view: String) -> void:
	game.start_level(lv, false)
	sim = game.sim
	_check(_on_map(sim.S.ent.x + .5, sim.S.ent.y), "%s, level %d opens with the entrance in sight" % [view, lv])
	_check(_street_share() < .4, "%s, level %d opens on the hall, not on the street (%.2f)" % [view, lv, _street_share()])

# a hospital that has been working for some days: the frame is on the people, near enough, not on the street
func _first_days(view: String) -> void:
	seed(7)
	game.start_level(1, false)
	sim = game.sim
	sim.rng.seed = 7
	var ap := AutoPlayer.new(sim)
	sim.speed = 4
	var n := 0
	var inside := []
	while n < 4000 and (sim.S.day < 8 or inside.size() < game.HOME_PEOPLE + 2):
		sim.step(.05)
		n += 1
		if n % 30 == 0: ap.tick()
		inside = (sim.S.staff + sim.S.pats).filter(func(e): return e.state not in ["shift_home", "shift_exit"] and float(e.y) < float(sim.S.ent.y))
	sim.events = []
	game.home_cam()
	var seen := inside.filter(func(e): return _on_map(float(e.x) + .5, float(e.y) + .5)).size()
	_check(inside.size() >= game.HOME_PEOPLE, "%s: there are people to look at on the eighth day (%d)" % [view, inside.size()])
	_check(seen * 2 >= inside.size(), "%s: the frame holds most of the people (%d of %d)" % [view, seen, inside.size()])
	_check(game.cam.zoom <= game.HOME_ZOOM * 1.4 + .01, "%s: people are looked at from near (%.1f)" % [view, game.cam.zoom])
	_check(_street_share() < .45, "%s: the street does not take half of the frame (%.2f)" % [view, _street_share()])
	game.cam.focus = Vector3(-50, 0, -50)
	game.cam.apply()
	game.toggle_high_cam()
	game.toggle_high_cam()
	var again := inside.filter(func(e): return _on_map(float(e.x) + .5, float(e.y) + .5)).size()
	_check(again == seen, "%s: the view from above comes back to the same frame" % view)

# patients standing where they are told; the simulation does not run
func _patients(at: Array) -> Array:
	game.start_level(6, false)
	sim = game.sim
	sim.rng.seed = 11
	game.view.audit_all = true
	var out := []
	for place: Vector2 in at:
		var p = sim.spawnPatient()
		p.x = place.x
		p.y = place.y
		p.state = "seek"
		out.append(p)
	return out

func _settle(frames := 90) -> void:
	for i in frames:
		game.view.sync(1.0 / 60.0)
		if i % 10 == 0: await process_frame

func _mark_px(p: CharPuppet) -> float:
	var sprite: Sprite3D = p.badge if p.badge.visible else p.th_bubble
	return sprite.pixel_size * sprite.texture.get_width() / StatusBubbles.short_side * 540.0

# the pictures of the level's diseases are ready before the first patient walks in (needs a window: without a renderer
# there are no pixels to read, and nothing is checked here)
func _made_beforehand() -> void:
	game.start_level(6, false)
	sim = game.sim
	var read := 0
	for dis in sim.L().diseases:
		var picture: Texture2D = DisCue.icon(dis)
		if picture and picture.get_image() and not picture.get_image().is_empty():
			read += 1
			_check(StatusBubbles._badges.has(picture), "the mark of %s is made while the level loads" % dis)
	print("pictures checked: ", read)
	if read == 0: return
	for dis in sim.D.dis:
		var picture: Texture2D = DisCue.icon(dis)
		if picture: _check(_stands_out(StatusBubbles.badge(picture).get_image(), picture.get_image()) > .15, "the picture of %s stands out on its mark" % dis)

# the share of the inside of the mark that differs in colour from the disc under the picture
func _stands_out(mark: Image, picture: Image) -> float:
	var disc := StatusBubbles.DISC_FOR_PALE if StatusBubbles.is_pale(picture) else StatusBubbles.DISC
	var middle := mark.get_width() * .5
	var seen := 0
	var all := 0
	for y in range(0, mark.get_height(), 2):
		for x in range(0, mark.get_width(), 2):
			if Vector2(x - middle, y - middle).length() > 57.0: continue
			var c := mark.get_pixel(x, y)
			all += 1
			seen += int(Vector3(c.r - disc.r, c.g - disc.g, c.b - disc.b).length() > .35)
	return float(seen) / all

# lines over heads: letters big enough to read, two of them never one over another
func _said() -> void:
	root.size = Vector2i(540, 1200)
	for i in 3: await process_frame
	var pats := _patients([Vector2(16, 11), Vector2(17, 11), Vector2(18, 12), Vector2(24, 14)])
	for p in pats: p.story_line = "Меня к вам отправили по рекомендации."
	game.cam.focus = Vector3(19, 0, 12)
	for zoom in [8.0, 14.0, 22.0, 32.0]:
		game.cam.zoom = zoom
		game.cam.apply()
		await _settle(30)
		var said := _lines_apart("zoom %d" % zoom)
		_check(said == 0 if zoom > StatusBubbles.CAPTION_SIDE_MAX else said >= 2, "zoom %d: lines said %d" % [zoom, said])
	# two of the staff talk to each other: the question and the answer are both seen
	for beside: Vector2 in [Vector2(1, 0), Vector2(0, 1), Vector2(1, 1), Vector2(2, 0)]:
		game.start_level(6, false)
		sim = game.sim
		sim.S.money = 1000000
		sim.S.staff = []
		for i in 2:
			sim.hire("nurse", 0)
			sim.S.staff[i].merge({"x": 17.0 + beside.x * i, "y": 13.0 + beside.y * i, "state": "idle", "path": [], "break_line": ["После смены расскажешь?", "Буду ждать у выхода."][i]}, true)
		game.view.audit_all = true
		game.cam.focus = Vector3(18, 0, 13)
		for zoom in [10.0, 16.0, 22.0]:
			game.cam.zoom = zoom
			game.cam.apply()
			await _settle(150)
			var least := INF
			var most := -INF
			for i in 90:
				game.view.sync(1.0 / 30.0)
				var to: float = game.view.puppets[sim.S.staff[1].id].caption_lift_to
				least = minf(least, to)
				most = maxf(most, to)
			_check(most - least < .3, "zoom %d, %s apart: a line keeps its place while they nod (%.2f m)" % [zoom, beside, most - least])
			await _settle(150)
			var heard := _lines_apart("zoom %d, a talk" % zoom)
			_check(heard == 2, "zoom %d, %s apart: both lines of a talk are seen (%d)" % [zoom, beside, heard])
			if heard < 2: continue
			var asks: CharPuppet = game.view.puppets[sim.S.staff[0].id]
			var answers: CharPuppet = game.view.puppets[sim.S.staff[1].id]
			var foot: Vector2 = game.cam.unproject_position(answers.break_caption.global_position)
			_check(game.cam.unproject_position(asks.break_caption.global_position).y < foot.y or absf(game.cam.unproject_position(asks.global_position).x - foot.x) > 60.0, "zoom %d, %s apart: the answer stands under the question" % [zoom, beside])
			var line := answers.caption_size * answers.break_caption.pixel_size * root.size.x / StatusBubbles.short_side
			_check(not Rect2(foot - Vector2(line.x * .5, line.y), line).has_point(game.cam.unproject_position(asks.head_world())), "zoom %d, %s apart: no line over the face of the other" % [zoom, beside])

# Close up, where the camera is not at all a parallel one: two talk on the sofa, and one of them gets up in the middle of it.
func _said_on_the_sofa() -> void:
	root.size = Vector2i(540, 1200)
	for i in 3: await process_frame
	for zoom in [6.0, 8.0, 14.0]:
		game.start_level(0, false)
		sim = game.sim
		sim.S.money = 500000
		sim.S.staff = []
		sim.S.pats = []
		var built := false
		for y in range(2, int(sim.S.h) - 6):
			for x in range(2, int(sim.S.w) - 6):
				if not built: built = sim.buildRoom({"type": "staffroom", "x": x, "y": y, "w": 5, "h": 5, "side": 0}) == null
		_check(built, "the staff room is built")
		if not built: return
		var lounge: Dictionary = sim.first_room("staffroom")
		var two := []
		for i in 2:
			var who: Dictionary = sim.hire("nurse", 0)
			who.merge({"portrait": 0, "trait": "", "fat": 60.0, "x": lounge.x + 1.0 + i, "y": lounge.y + 2.0, "path": []}, true)
			var seat: Dictionary = sim.restSpot(lounge, who)
			sim.goTo(who, seat.x, seat.y)
			who.state = "torest"
			two.append(who)
		game.view.audit_all = true
		game.cam.focus = Vector3(lounge.x + 2.5, 0, lounge.y + 2.5)
		game.cam.zoom = zoom
		game.cam.apply()
		var gdt := .56 / 30.0
		var on := func() -> void:
			for who in two:
				sim.updStaff(who, gdt)
				if who.get("vs"): sim.tickVs(who, gdt)
			sim.S.t += gdt
			game.view.sync(gdt)
		for i in 700:
			if two.all(func(who): return who.get("vs") and who.vs.ph == "sat"): break
			for who in two: who.fat = 60.0
			on.call()
		_check(two.all(func(who): return who.get("vs") and who.vs.ph == "sat"), "both sit on the sofa")
		two[0].break_line = "Ночью опять был полный коридор."     # two rows each
		two[1].break_line = "Бывало и хуже, зато нам доверяют."
		for i in 170:
			if i == 30:
				sim.leaveSeat(two[1])
				two[1].fat = 0.0
			two[0].fat = 60.0
			on.call()
			if i % 10 == 0: await process_frame
			if i > 10 and i % 5 == 0: _lines_apart("zoom %d, on the sofa" % zoom)
		_check(_lines_apart("zoom %d, on the sofa" % zoom) == 2, "zoom %d: both lines on the sofa are seen" % zoom)

# how many lines are said over heads; they can be read, and cover neither one another nor the marks of others
func _lines_apart(at: String) -> int:
	var rects: Array[Rect2] = []
	var metre := root.size.x / StatusBubbles.short_side
	for pp: CharPuppet in game.view.puppets.values():
		if pp.break_caption == null or not pp.break_caption.visible: continue
		var letters := pp.break_caption.font_size * pp.break_caption.pixel_size * metre
		_check(letters >= 10.5 and letters <= 16.0, "%s: a line can be read (%.1f px)" % [at, letters])
		var size := pp.caption_size * pp.break_caption.pixel_size * metre
		var foot: Vector2 = game.cam.unproject_position(pp.break_caption.global_position)
		var rect := Rect2(foot - Vector2(size.x * .5, size.y), size)
		_check(not rects.any(func(other: Rect2): return other.grow(-2.0).intersects(rect.grow(-2.0))), "%s: no line runs into another" % at)
		for other: CharPuppet in game.view.puppets.values():
			if other != pp and other.mark_on: _check(not rect.has_point(game.cam.unproject_position(other.mark_at)), "%s: a line covers the mark of another" % at)
		rects.append(rect)
	return rects.size()

func _built(plan: Dictionary) -> Dictionary:
	while sim.validRoom(plan) != null and plan.x < sim.S.w: plan.x += 1
	_check(sim.buildRoom(plan) == null, "%s is built" % plan.type)
	return sim.rooms_of(plan.type).filter(func(r): return not r.get("par") and not r.get("bed_parent"))[-1]

# a big lab has several places, and there is a stool under the patient at each of them
func _lab_stools() -> void:
	game.start_level(6, false)
	sim = game.sim
	sim.S.money = 1000000
	var places: Array = sim.v25Group(_built({"type": "lab", "x": 3, "y": 3, "w": 11, "h": 7, "side": 0}))
	await _settle(12)
	_check(places.size() >= 3, "a big lab has several places (%d)" % places.size())
	var stools: Array = game.view.find_children("*", "", true, false).filter(func(n): return n.has_meta("lab_stool"))
	for r in places:
		var spot: Dictionary = sim.spotPatient(r)
		_check(stools.any(func(n): return Vector2(n.global_position.x - spot.x - .5, n.global_position.z - spot.y - .5).length() < .45), "a stool at the place %d:%d of the lab" % [spot.x, spot.y])
	_check(stools.size() == places.size(), "one stool for a place (%d for %d)" % [stools.size(), places.size()])

# the name of the ambulance entrance is seen from every side and hides neither the stretcher at it nor its patient
func _ambulance_plate() -> void:
	game.start_level(6, false)
	sim = game.sim
	sim.S.money = 1000000
	_built({"type": "intake", "x": 2, "y": int(sim.S.h) - 7, "w": 8, "h": 6, "side": 0})
	var x: int = Sim.Expansion.unload_x(sim)
	var p: Dictionary = sim.spawnPatient()
	p.merge({"x": float(x), "y": float(sim.S.h) - .1, "need": "intake", "state": "stretcher", "path": [],
		"transport": {"unload": 9.0, "wait": 0.0, "carrier": null, "moving": false, "warned": false, "outside": true}}, true)
	game.view.audit_all = true
	game.cam.focus = Vector3(x, 0, sim.S.h)
	for turn in 4:
		for zoom in [8.0, 16.0, 22.0, 30.0]:
			game.cam.zoom = zoom
			game.cam.apply()
			await _settle(20)
			var plate: Node3D = game.view.ambulance_view.plate
			var size: Vector2 = (plate.get_meta("size") as Vector2) * plate.scale.x
			var middle: Vector2 = game.cam.unproject_position(plate.global_position)
			var pixels: float = game.cam.unproject_position(plate.global_position + game.cam.global_basis.x).distance_to(middle)
			var rect := Rect2(middle - size * pixels * .5, size * pixels)
			_check(plate.scale.x * pixels > 9.0, "turn %d, zoom %d: the name of the entrance can be read" % [turn, zoom])
			var trolley: Node3D = game.view.ambulance_view.stretchers[p.id]
			var hidden := 0
			for along in [-.8, 0.0, .8]:
				for up in [.5, .9]: hidden += int(rect.grow(4.0).has_point(game.cam.unproject_position(trolley.to_global(Vector3(0, up, along)))))
			_check(hidden == 0, "turn %d, zoom %d: the name of the entrance hides the stretcher (%d)" % [turn, zoom, hidden])
			var pp: CharPuppet = game.view.puppets[p.id]
			_check(not pp.mark_on or not rect.has_point(game.cam.unproject_position(pp.mark_at)), "turn %d, zoom %d: nor the mark of the patient" % [turn, zoom])
		game.rotate_cam()
		for i in 60: game.cam._process(.1)     # all the way round, however fast the frames go

# money taken as a fine is told about, whatever else happens that second
func _fine_is_shown() -> void:
	game.start_level(1, false)
	sim = game.sim
	var hud = game.hud
	hud._msgs(60.0)
	hud._msgs(60.0)
	var sneeze := "🤧 Заразный пациент %s чихнул в очереди и заразил Родиона! Нужна вакцинация!"
	sim.msg(sneeze % "Ульяна", true)
	hud._msgs(.1)
	sim.msg("🦠 Инспектор нашёл 9 заражённых: штраф −$13500")
	sim.msg(sneeze % "Евгения", true)
	hud._msgs(.1)
	await process_frame
	var notice = hud._active_notice()
	_check(notice != null and "13500" in notice.notice_text, "the fine is shown at once: %s" % (notice.notice_text if notice else "nothing"))
	hud._msgs(6.5)
	_check(hud._active_notice() == notice, "and stays as long as a warning")
	sim.msg("🚑 ЧП провалено: спасено 1/3 — репутация −20")
	sim.msg("🦠 Инспектор нашёл 2 заражённых: штраф −$3000")
	var told := []
	for i in 30:
		hud._msgs(1.0)
		await process_frame
		var shown = hud._active_notice()
		if shown and shown.notice_text not in told: told.append(shown.notice_text)
	var all := " | ".join(told)
	for i in 5: sim.msg("🦠 Заразного отправили домой: штраф −$1500")
	hud._msgs(.1)
	_check(hud._pending_fines.is_empty(), "the same words do not stand in the queue five times")
	_check("ЧП провалено" in all and "$3000" in all, "two losses in a row are both told about: %s" % all)

# the box with the date never shows hours: one round of the clock takes four dates
func _date_and_day() -> void:
	var hud = game.hud
	var parts := {}
	for i in 64:
		sim.S.t = i * .5
		hud._hud()
		_check(":" not in hud.top_date.text and ":" not in hud.top_context.text, "no hours by the date: %s, %s" % [hud.top_date.text, hud.top_context.text])
		parts[hud._part_of_day()] = true
	_check(parts.size() == 4, "all four parts of the day come round (%s)" % ", ".join(parts.keys()))

func _marks(view: String) -> void:
	var places := []
	for i in 14: places.append(Vector2(6 + (i % 7) * 4, 8 + (i / 7) * 6))
	var pats := _patients(places)
	game.cam.focus = Vector3(19, 0, 11)
	for zoom in [7.0, 16.0, 22.0, 32.0]:
		game.cam.zoom = zoom
		game.cam.apply()
		await _settle(12)
		var shown := 0
		for e in pats:
			var p: CharPuppet = game.view.puppets[e.id]
			if p.badge == null or not p.badge.visible: continue
			shown += 1
			_check(_mark_px(p) > 12.0 and _mark_px(p) < 36.0, "%s, zoom %d: a mark is neither lost nor larger than the head needs (%.0f px)" % [view, zoom, _mark_px(p)])
		_check(shown == pats.size(), "%s, zoom %d: every patient carries a mark at the same moment (%d of %d)" % [view, zoom, shown, pats.size()])
	game.cam.zoom = 40.0
	game.cam.apply()
	await _settle(12)
	_check(pats.all(func(e): return not game.view.puppets[e.id].badge.visible), "%s: from high above there are no marks" % view)
	game.cam.zoom = 16.0
	game.cam.apply()
	pats[0].state = "dead"
	pats[1].healed = true
	pats[2].state = "queue"
	pats[2].thought = "😖"
	pats[3]._cold_now = true
	await _settle(12)
	var dead: CharPuppet = game.view.puppets[pats[0].id]
	var healed: CharPuppet = game.view.puppets[pats[1].id]
	var urgent: CharPuppet = game.view.puppets[pats[2].id]
	var cold: CharPuppet = game.view.puppets[pats[3].id]
	_check(not dead.badge.visible and not dead.mark_on, "%s: the dead carry no mark" % view)
	_check(healed.badge == null and not healed.mark_on, "%s: the healed carry no mark" % view)
	_check(urgent.th_bubble.visible and not urgent.badge.visible, "%s: something urgent takes the place of the disease" % view)
	_check(cold.th_bubble.visible and cold.badge.visible and cold.th_bubble.global_position.distance_to(cold.badge.global_position) > .3,
		"%s: something minor stays at the side of the disease" % view)

# How near two marks are, in widths; from .7 on no picture is covered. A small one on a rim may come nearer: it is smaller.
func _nearest_marks() -> float:
	var right: Vector3 = game.cam.global_basis.x * StatusBubbles.mark_width()
	var at := []     # the middle on the screen, the width there, whose
	for p: CharPuppet in game.view.puppets.values():
		if not p.mark_on: continue
		var mark := p.mark_sprite().global_position
		var here: Vector2 = game.cam.unproject_position(mark)
		var wide: float = here.distance_to(game.cam.unproject_position(mark + right))
		at.append([here, p.mark_size * wide, p])
		var pip := p.th_bubble.global_position if p.mark_pip else Vector3.ZERO
		if p.mark_pip: at.append([game.cam.unproject_position(pip), CharPuppet.MARK_PIP * wide, p])
	var least := INF
	for i in at.size():
		for j in range(i + 1, at.size()):
			if at[i][2] != at[j][2]: least = minf(least, at[i][0].distance_to(at[j][0]) / (at[i][1] + at[j][1]) * 2.0)
	return least

# Every mark can be read, and they stop moving: five people on one tile with a tight row next to them, and a queue of
# thirteen as it stands at the laboratory, several to a tile.
func _pile() -> void:
	root.size = Vector2i(540, 1200)
	for i in 3: await process_frame
	var places := []
	for i in 5: places.append(Vector2(17, 14))
	for i in 7: places.append(Vector2(18 + i * .7, 15))
	await _crowd(places, "a crowd")
	places = []
	for x in [17, 17, 17, 17, 18, 18, 19, 19, 20, 20, 21, 21, 16]: places.append(Vector2(x, 15))
	await _crowd(places, "a long queue", true)

func _crowd(places: Array, who: String, queue := false) -> void:
	var pats := _patients(places)
	if queue:     # some are cold as well, a nurse goes along it, and there is a room it waits for
		for i in range(0, pats.size(), 3): pats[i]._cold_now = true
		var nurse: Dictionary = sim.S.staff[0] if not sim.S.staff.is_empty() else _somebody()
		nurse.x = 18.0
		nurse.y = 15.0
		nurse.fat = 85.0
		_check(sim.buildRoom({"type": "gp", "x": 15, "y": 9, "w": 6, "h": 5, "side": 0}) == null, "the office of the queue is built")
	game.cam.focus = Vector3(18, 0, 15)
	for zoom in [7.0, 10.0, 16.0, 22.0]:
		game.cam.zoom = zoom
		game.cam.apply()
		await _settle(150)
		if queue: _label_over(zoom)
		for i in range(0, pats.size(), 4): pats[i].story_line = "Меня к вам отправили по рекомендации."
		await _settle(40)
		_lines_apart("zoom %d, %s" % [zoom, who])
		# the picture takes two thirds of the disc: from .7 on no picture is covered, even when somebody hops
		_check(_nearest_marks() > .7, "zoom %d: marks of %s do not cover one another (%.2f of a width apart)" % [zoom, who, _nearest_marks()])
		var before := {}
		for p: CharPuppet in game.view.puppets.values(): before[p] = p.mark_lift
		var moved := 0.0
		for i in 60:
			game.view.sync(1.0 / 60.0)
			for p in before: moved = maxf(moved, absf(p.mark_lift - before[p]))
		_check(moved < StatusBubbles.mark_width() * .35, "zoom %d: marks of %s keep their places while it stands (%.2f m)" % [zoom, who, moved])

# Names of rooms: large enough to read, over the corner that is farthest from the camera, whichever way it looks.
func _names(view: String) -> void:
	labels_seen = 0
	game.start_level(6, false)
	sim = game.sim
	sim.S.money = 1000000
	for plan in [{"type": "gp", "x": 15, "y": 9, "w": 6, "h": 5, "side": 0}, {"type": "lab", "x": 15, "y": 16, "w": 5, "h": 5, "side": 0}]:
		while sim.validRoom(plan) != null and plan.x < 40: plan.x += 1
		_check(sim.buildRoom(plan) == null, "%s is built" % plan.type)
	game.cam.focus = Vector3(18, 0, 15)
	for turn in 4:
		for zoom in [8.0, 16.0, 22.0, 32.0]:
			game.cam.zoom = zoom
			game.cam.apply()
			await _settle(12)
			var seen := 0
			for r in sim.S.rooms:
				var plate: Node3D = game.view.plates.get(r.id)
				if plate == null: continue
				seen += 1
				var letter: float = plate.scale.x / StatusBubbles.short_side * 540.0
				_check(plate.visible and letter >= 9.0 and letter <= 17.0, "%s, zoom %d: the name of %s can be read (letters %.1f px)" % [view, zoom, r.type, letter])
			_check(seen == 2, "%s: both rooms have names (%d)" % [view, seen])
			_labels_off_names("%s, turn %d, zoom %d" % [view, turn, zoom])
		_far_corners(view, turn)
		game.rotate_cam()     # and with the same height of the camera, for a new height places them anew anyway
		await _settle(60)
		_far_corners(view, turn + 1)
	_check(labels_seen >= 8, "%s: labels of queues stand by the names (%d)" % [view, labels_seen])

# "Ждут N" at the door of either room hides no name; in some of the turns the door is right under one.
func _labels_off_names(at: String) -> void:
	var hud = game.hud
	hud.msg_box.visible = false
	hud._queue_refresh = 1e9
	var metre := minf(root.size.x, root.size.y) / StatusBubbles.short_side
	for r in sim.S.rooms:
		if not game.view.plates.has(r.id): continue
		hud._queue_alerts.assign([{"id": r.id, "waiting": 5, "blocked": false, "label": "", "severity": "delay", "priority": 5}])
		hud._queue_lift.clear()
		hud._tick_queue_markers(.016)
		var label: Button = hud._queue_buttons[0]
		if not label.visible: continue     # the door is off the screen or under a panel
		labels_seen += 1
		for plate: Node3D in game.view.plates.values():
			var size: Vector2 = (plate.get_meta("size") as Vector2) * plate.scale.x * metre
			var name_rect := Rect2(game.cam.unproject_position(plate.position) - size * .5, size)
			_check(not label.get_global_rect().intersects(name_rect), "%s: the label at the door of %s hides no name" % [at, r.type])

func _far_corners(view: String, turn: int) -> void:
	for r in sim.S.rooms:
		var plate: Node3D = game.view.plates.get(r.id)
		if plate == null: continue
		var far := -INF
		for k: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN, Vector2.ONE]:
			far = maxf(far, -game.cam.global_basis.z.dot(Vector3(r.x + r.w * k.x, plate.position.y, r.y + r.h * k.y)))
		_check(absf(-game.cam.global_basis.z.dot(plate.position) - far) < .01, "%s, turn %d: the name of %s stands over the far corner" % [view, turn, r.type])

func _somebody() -> Dictionary:
	sim.S.money = 1000000
	sim.hire("nurse", 0)
	return sim.S.staff[0]

# the real label of that room, with these people at the door
func _label_over(zoom: float) -> void:
	var hud = game.hud
	hud.msg_box.visible = false
	hud._queue_alerts.assign([{"id": sim.roomAt(16, 10).id, "waiting": 13, "blocked": false, "label": "", "severity": "delay", "priority": 13}])
	hud._queue_refresh = 1e9
	hud._queue_lift.clear()
	hud._tick_queue_markers(.016)
	var label: Button = hud._queue_buttons[0]
	_check(label.visible, "zoom %d: the long queue has its label" % zoom)
	var width: float = StatusBubbles.mark_width() / StatusBubbles.short_side * root.size.x
	var hidden := 0
	for p: CharPuppet in game.view.puppets.values():
		if not p.mark_on: continue
		hidden += int(label.get_global_rect().grow(width * .3).has_point(game.cam.unproject_position(p.mark_at)))
		if p.mark_pip: hidden += int(label.get_global_rect().grow(width * .15).has_point(game.cam.unproject_position(p.th_bubble.global_position)))
	_check(hidden == 0, "zoom %d: the label of the long queue hides no mark (%d)" % [zoom, hidden])

func _queue_label() -> void:
	var hud = game.hud
	var marks: Array[Vector2] = [Vector2(200, 500), Vector2(230, 480), Vector2(215, 450)]
	var rect := Rect2(170, 470, 90, 44)
	var lift: float = hud._marker_lift(rect, marks, 13.0)
	rect.position.y -= lift
	_check(lift > 0.0 and marks.all(func(at): return not rect.has_point(at)), "the label of a queue goes up over the marks (%.0f px)" % lift)
	_check(hud._marker_lift(Rect2(400, 470, 90, 44), marks, 13.0) == 0.0, "with nobody there it stays at the door")
