# A room or a bench placed over the route of somebody who is already walking: nobody may pass through the new walls,
# and everybody still gets where he was going.
#   godot --headless --path . -s res://harness/check_build_over_walkers.gd
extends SceneTree

const STEP := 0.05
const START := Vector2i(24, 18)   # the far end of the hall from the office
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_rooms_over_a_patient()
	_staff_and_leavers()
	_goal_built_over()
	_sealed_pocket()
	_furniture()
	_moved_room()
	_probing_changes_nothing()
	_loaded_game()
	_played_level()
	await process_frame
	print("BUILD_OVER_WALKERS_CHECK: ", "OK" if failures == 0 else "%d errors" % failures)
	quit(0 if failures == 0 else 1)

func _check(condition: bool, description: String) -> void:
	if condition: return
	failures += 1
	printerr("FAIL: ", description)

# an empty hall of level 2 with one office, closed to new patients
func _sim() -> Sim:
	var sim := Sim.new()
	sim.rng.seed = 51690
	seed(51690)
	sim.load_data()
	sim.newGame(1)
	sim.S.money = 1000000
	_quiet(sim)
	return sim

func _quiet(sim: Sim) -> void:
	sim.S.spawnT = 1e9
	for k in sim.S.mt: sim.S.mt[k] = -1

func _office(sim: Sim) -> Dictionary:
	var plan := {"type": "gp", "x": 2, "y": 12, "w": 6, "h": 5, "side": 0}
	_check(sim.buildRoom(plan) == null, "the office is built")
	return sim.roomAt(2, 12)

func _lab(x: int, y: int, side: int) -> Dictionary:
	return {"type": "lab", "x": x, "y": y, "w": 5, "h": 5, "side": side}

# a free place for a lab across the route, some tiles ahead of the walker
func _lab_across(sim: Sim, route: Array, label: String) -> Dictionary:
	for i in range(route.size() / 3, route.size() - 3):
		for side in [1, 3, 0, 2]:
			var plan := _lab(int(route[i].x) - 2, int(route[i].y) - 2, side)
			if Rect2i(plan.x, plan.y, 5, 5).has_point(Vector2i(route[0].x, route[0].y)): continue
			if sim.validRoom(plan) == null: return plan
	_check(false, label + ": there is a place for a lab across the route")
	return _lab(0, 0, 0)

func _patient(sim: Sim, x: int, y: int) -> Dictionary:
	var p: Dictionary = sim.spawnPatient()
	sim.S.spawnT = 1e9
	p.x = float(x); p.y = float(y)
	p.dis = "pocketwinter"
	p.wcDone = true
	p.health = 100.0
	p.pat = 100.0
	return p

func _entering(sim: Sim, room: Dictionary, x: int, y: int) -> Dictionary:
	var p := _patient(sim, x, y)
	p.need = room.type
	p.room = room.id
	p.state = "enter"
	room.busy = p.id
	room.queue = [p.id]
	var spot := sim.spotPatient(room)
	_check(sim.goTo(p, spot.x, spot.y), "the patient has a route to the office")
	return p

func _on_wall(sim: Sim, e: Dictionary) -> bool:
	var x := roundi(e.x)
	var y := roundi(e.y)
	return sim.isHole(x, y) or sim.isWall(sim.roomAt(x, y), x, y)

# Runs the sim until done() and returns the seconds it took, INF if it never happened. The walker may not stand on a
# wall after any update.
func _walk(sim: Sim, e: Dictionary, done: Callable, label: String, limit := 120.0) -> float:
	var t := 0.0
	while t < limit:
		sim.update(STEP)
		t += STEP
		if _on_wall(sim, e):
			_check(false, "%s: never stands on a wall (%.1f, %.1f in state %s)" % [label, e.x, e.y, e.state])
			return INF
		if done.call(): return t
	_check(false, "%s: gets there (stopped at %.1f, %.1f in state %s)" % [label, e.x, e.y, e.state])
	return INF

func _crosses(route: Array, plan: Dictionary) -> bool:
	var area := Rect2i(plan.x, plan.y, plan.w, plan.h)
	return route.any(func(n): return area.has_point(Vector2i(n.x, n.y)))

# Labs on every free place that covers a part of the route or the patient himself: the walls ahead of him, next to him
# and on top of him, corners, the door and the furniture inside.
func _rooms_over_a_patient() -> void:
	var sim := _sim()
	var p := _under_way(sim)
	var here := Vector2i(roundi(p.x), roundi(p.y))
	var plans := []
	for side in 4:
		for x in range(6, 24):
			for y in range(11, 24):
				var plan := _lab(x, y, side)
				if (x + 2 * y + side) % (2 if absi(x + 2 - here.x) < 4 else 5) == 0 and (_crosses(p.path, plan) or Rect2i(x, y, 5, 5).has_point(here)) and sim.validRoom(plan) == null:
					plans.append(plan)
	var on_top := 0
	var hops := 0
	for plan in plans:
		sim = _sim()
		p = _under_way(sim)
		var label := "lab at %d,%d side %d" % [plan.x, plan.y, plan.side]
		var before := Vector2(p.x, p.y)
		_check(sim.buildRoom(plan) == null, label + ": is built although the patient is there")
		var caught := _on_wall(sim, p)
		on_top += int(Rect2i(plan.x, plan.y, 5, 5).has_point(here))
		hops += int(caught)
		sim.update(STEP)
		_check(not _on_wall(sim, p), label + ": the patient is out of the wall after the next update")
		if caught or sim.roomAt(here.x, here.y) == null:
			_check(Vector2(p.x, p.y).distance_to(before) < (1.7 if caught else .1), label + ": moved no farther than the next tile")
		_walk(sim, p, func(): return p.state == "treat", label)
		var spot := sim.spotPatient(sim.room_by_id(p.room))
		_check(Vector2(p.x, p.y).distance_to(Vector2(spot.x, spot.y)) < .6, label + ": the visit starts in the office")
	_check(plans.size() >= 30 and on_top >= 12 and hops >= 8 and hops < on_top,
		"the labs cover the way ahead, the patient and his own tile (%d, %d, %d)" % [plans.size(), on_top, hops])

func _under_way(sim: Sim) -> Dictionary:
	var p := _entering(sim, _office(sim), START.x, START.y)
	for i in 90: sim.update(STEP)   # between two tiles
	return p

func _staff_and_leavers() -> void:
	# a doctor on the way to his post
	var sim := _sim()
	var office := _office(sim)
	var doctor: Dictionary = sim.hire("doctor", 0)
	doctor.x = float(START.x); doctor.y = float(START.y)
	doctor.room = office.id
	doctor.state = "goto"
	office.staff = doctor.id
	var post := sim.spotStaff(office)
	_check(sim.goTo(doctor, post.x, post.y), "the doctor has a route")
	_build_across(sim, doctor.path, "doctor")
	_walk(sim, doctor, func(): return doctor.state == "work", "doctor")
	_check(sim.staff_at_work_spot(doctor, office, post), "the doctor starts work at his own post")
	# a patient who goes home, first directly, then celebrating: his route waits in react.path
	for healed in [false, true]:
		var label := "cured patient" if healed else "leaving patient"
		sim = _sim()
		_office(sim)
		var p := _patient(sim, 20, 9)
		sim.leave(p, "😊" if healed else "🏠")
		if healed:
			p.healed = true
			for i in 10: sim.update(STEP)
			_check(p.path.is_empty() and not p.react.path.is_empty(), "the cured patient celebrates before walking out")
		_build_across(sim, p.react.path if healed else p.path, label)
		_walk(sim, p, func(): return not sim.S.pats.has(p), label)
		_check(Vector2(p.x, p.y).distance_to(Vector2(sim.S.ent.x, sim.S.ent.y)) < .6, label + ": leaves through the entrance, not from the middle of the hall")

func _build_across(sim: Sim, route: Array, label: String) -> Dictionary:
	var plan := _lab_across(sim, route, label)
	_check(_crosses(route, plan), label + ": the route runs through the building site")
	var problem = sim.buildRoom(plan)
	_check(problem == null, "%s: the lab is built (%s)" % [label, problem])
	return plan

# The end of the route itself disappears under a wall: the walker stops at the nearest free tile.
func _goal_built_over() -> void:
	var sim := _sim()
	_office(sim)
	var p := _visitor(sim, START.x, START.y)
	_check(sim.goTo(p, 14, 16), "the visitor has a route")
	_check(sim.buildRoom(_lab(12, 16, 1)) == null and sim.isWall(sim.roomAt(14, 16), 14, 16), "his goal is in the wall of the lab now")
	_walk(sim, p, func(): return p.path.is_empty(), "visitor")
	_check(Vector2(p.x, p.y).distance_to(Vector2(14, 16)) < 1.1, "he stops next to the wall")

# Two labs close off the right column of the upper hall while somebody is in it: he is let out and goes on.
func _sealed_pocket() -> void:
	var sim := _sim()
	var p := _entering(sim, _office(sim), 21, 0)
	_check(sim.buildRoom(_lab(16, 0, 3)) == null, "the first lab leaves a gap of one tile")
	sim.update(STEP)
	_check(sim.path(p.x, p.y, sim.S.ent.x, sim.S.ent.y) != null, "the gap is open at the bottom")
	_check(sim.buildRoom(_lab(17, 5, 3)) == null and sim.path(p.x, p.y, sim.S.ent.x, sim.S.ent.y) == null, "the second lab closes it")
	_walk(sim, p, func(): return p.state == "treat", "patient in the closed gap")
	# a janitor who only stands or walks inside a gap that two benches close: his route is free, the way out is not
	for walking in [false, true]:
		sim = _sim()
		_check(sim.buildRoom(_lab(8, 12, 3)) == null and sim.buildRoom(_lab(8, 18, 3)) == null, "two labs with a passage between them")
		var janitor: Dictionary = sim.hire("handyman", 0)
		janitor.x = 9.0; janitor.y = 17.0
		if walking: _check(sim.goTo(janitor, 11, 17), "he walks inside the passage")
		for x in [8, 12]: _check(sim.placeItem("bin", x, 17, 1) != null, "bins are placed at both ends")
		_check(sim.path(janitor.x, janitor.y, sim.S.ent.x, sim.S.ent.y) == null, "the passage is closed")
		sim.update(STEP)
		_check(sim.path(janitor.x, janitor.y, sim.S.ent.x, sim.S.ent.y) != null and not _on_wall(sim, janitor), "the janitor is let out of the passage")

func _visitor(sim: Sim, x: int, y: int) -> Dictionary:
	var p := _patient(sim, x, y)
	p.state = "story_visit"
	p.visit_left = 1e6
	return p

func _furniture() -> void:
	# a bench across the way
	var sim := _sim()
	var p := _entering(sim, _office(sim), START.x, START.y)
	var node: Dictionary = p.path[6]
	_check(sim.placeItem("bench", node.x, node.y, 1) != null, "a bench is placed on the route")
	var taken := {}
	for t in sim.tilesOf(node.x, node.y, sim.S.items[0].fp): taken[Vector2i(t[0], t[1])] = true
	var through := [false]
	_walk(sim, p, func():
		through[0] = through[0] or taken.has(Vector2i(roundi(p.x), roundi(p.y)))
		return p.state == "treat", "patient and the bench")
	_check(not through[0], "the patient walks round the new bench")
	# a bin placed on someone who stands in the hall and on the goal of someone else
	sim = _sim()
	_office(sim)
	var standing := _visitor(sim, 15, 18)
	var coming := _visitor(sim, START.x, START.y)
	_check(sim.goTo(coming, 15, 18) and sim.placeItem("bin", 15, 18, 1) != null, "a bin is placed")
	_walk(sim, coming, func(): return coming.path.is_empty(), "visitor and the bin")
	for e in [standing, coming]:
		_check(sim.walk(roundi(e.x), roundi(e.y)) and Vector2(e.x, e.y).distance_to(Vector2(15, 18)) < 1.1, "nobody stands in the new bin")
	# the tile of a bin stays a valid goal for the person who empties it
	var orderly: Dictionary = sim.hire("orderly", 0)
	orderly.x = float(START.x); orderly.y = float(START.y)
	sim.S.items[0].fill = 100.0
	sim.update(STEP)
	_check(orderly.get("cl") != null and orderly.cl.k == "bin" and not orderly.path.is_empty() and orderly.path.back().x == 15 and orderly.path.back().y == 18, "the orderly goes to the bin")
	var route: Array = orderly.path
	sim._settle_walkers()
	_check(is_same(orderly.path, route), "and keeps his route when the grid is checked again")
	_walk(sim, orderly, func(): return sim.S.items[0].fill < 100.0, "orderly")

# "Перестроить" moves an office into the way.
func _moved_room() -> void:
	var sim := _sim()
	var office := _office(sim)
	_check(sim.buildRoom(_lab(8, 23, 1)) == null, "a lab is built away from the route")
	var lab: Dictionary = sim.roomAt(8, 23)
	var p := _entering(sim, office, START.x, START.y)
	_check(not _crosses(p.path, lab), "the old place is beside the route")
	var plan := _lab_across(sim, p.path, "moved lab")
	_check(Sim.Wave3.remodel_room(sim, lab.id, plan) == null and _crosses(p.path, plan), "the lab is moved across the route")
	_walk(sim, p, func(): return p.state == "treat", "patient and the moved lab")

# The build ghost tries a room on every mouse move: without a finished building nobody's route may change.
func _probing_changes_nothing() -> void:
	var sim := _sim()
	var p := _entering(sim, _office(sim), START.x, START.y)
	sim.update(STEP)
	var route: Array = p.path
	var plan := _lab_across(sim, route, "ghost")
	var drawn: int = sim.rng.state
	for i in 3:
		_check(sim.validRoom(plan) == null, "the lab would fit")
		sim.v42ItemCheck("bench", route[5].x, route[5].y, 1)
		sim._settle_walkers()
	_check(is_same(p.path, route) and sim.rng.state == drawn, "trying a place leaves routes and random numbers alone")
	_check(not _crosses(route, _lab(8, 23, 1)) and sim.buildRoom(_lab(8, 23, 1)) == null, "a lab is built beside the route")
	drawn = sim.rng.state
	sim._settle_walkers()
	_check(is_same(p.path, route) and sim.rng.state == drawn, "a room beside the route changes nothing either")

# A save made right after building can hold a body inside a wall. Benches of the save are not new.
func _loaded_game() -> void:
	var sim := _sim()
	_office(sim)
	_check(sim.placeItem("bench", 20, 22, 1) != null, "a bench is placed")
	sim.update(STEP)
	var seated := _visitor(sim, 20, 22)
	var walled := _visitor(sim, 12, 18)
	_check(sim.buildRoom(_lab(12, 16, 1)) == null and _on_wall(sim, walled), "a wall is built on a visitor")
	var copy := Sim.new()
	copy.load_data()
	copy.load_state(JSON.parse_string(sim.save_json()).S)
	var a: Dictionary = copy.pat_by_id(seated.id)
	var b: Dictionary = copy.pat_by_id(walled.id)
	copy._settle_walkers()
	_check(not _on_wall(copy, b), "he is out of the wall after loading")
	_check(a.x == 20.0 and a.y == 22.0, "a person on the tile of an old bench is left where he is")

# The case from the report: level 5 built by AutoPlayer.
func _played_level() -> void:
	var sim := Sim.new()
	seed(7 + 4)
	sim.rng.seed = 7919 + 4
	sim.load_data()
	sim.newGame(4)
	var ap := AutoPlayer.new(sim)
	var n := 0
	var seen := {}
	while sim.S.day < 41 and not sim.S.won and not sim.S.lost:
		sim.speed = 4
		sim.step(STEP / 4.0)
		n += 1
		for e in sim.S.pats + sim.S.staff:
			if not e.get("vs") and not seen.has(e.id) and _on_wall(sim, e):
				seen[e.id] = "%s %s" % ["patient" if e.has("dis") else e.type, e.state]
		if n % 120 == 0: ap.tick()
	_check(sim.S.rooms.size() > 10, "AutoPlayer has built a hospital")
	_check(seen.is_empty(), "level 5, 41 days: nobody walks through a wall (%s)" % seen)
