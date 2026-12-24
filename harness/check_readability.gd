# What the player sees without touching the camera: the frame a level opens with, and the marks over the patients.
#   godot --headless --path . -s res://harness/check_readability.gd
extends SceneTree

var failures := 0
var game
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
	_made_beforehand()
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

func _nearest_marks() -> float:
	var right: Vector3 = game.cam.global_basis.x
	var up: Vector3 = game.cam.global_basis.y
	var at := []
	for p: CharPuppet in game.view.puppets.values():
		if p.mark_on: at.append(Vector2(p.mark_at.dot(right), p.mark_at.dot(up)))
	var least := INF
	for i in at.size():
		for j in range(i + 1, at.size()): least = minf(least, at[i].distance_to(at[j]))
	return least / StatusBubbles.mark_width()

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
	await _crowd(places, "a long queue")

func _crowd(places: Array, who: String) -> void:
	_patients(places)
	game.cam.focus = Vector3(18, 0, 15)
	for zoom in [10.0, 16.0, 22.0]:
		game.cam.zoom = zoom
		game.cam.apply()
		await _settle(150)
		# the picture takes two thirds of the disc: from .7 on no picture is covered, even when somebody hops
		_check(_nearest_marks() > .7, "zoom %d: marks of %s do not cover one another (%.2f of a width apart)" % [zoom, who, _nearest_marks()])
		var before := {}
		for p: CharPuppet in game.view.puppets.values(): before[p] = p.mark_lift
		var moved := 0.0
		for i in 60:
			game.view.sync(1.0 / 60.0)
			for p in before: moved = maxf(moved, absf(p.mark_lift - before[p]))
		_check(moved < StatusBubbles.mark_width() * .35, "zoom %d: marks of %s keep their places while it stands (%.2f m)" % [zoom, who, moved])

func _queue_label() -> void:
	var hud = game.hud
	var marks: Array[Vector2] = [Vector2(200, 500), Vector2(230, 480), Vector2(215, 450)]
	var rect := Rect2(170, 470, 90, 44)
	var lift: float = hud._marker_lift(rect, marks, 13.0)
	rect.position.y -= lift
	_check(lift > 0.0 and marks.all(func(at): return not rect.has_point(at)), "the label of a queue goes up over the marks (%.0f px)" % lift)
	_check(hud._marker_lift(Rect2(400, 470, 90, 44), marks, 13.0) == 0.0, "with nobody there it stays at the door")
