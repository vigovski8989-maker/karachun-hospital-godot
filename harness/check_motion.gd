# godot --headless --path . -s res://harness/check_motion.gd
extends SceneTree

class Hall extends RefCounted:
	var passage := false

	func item_at_tile(_x: int, _y: int):
		return null

	func nav_blocked(x: int, y: int) -> bool:
		return x < 0 or x > 7 or y < 0 or y > 4 or (x == 3 and not (passage and y == 1))

	func nav_tiles(start: Vector2i, goal: Vector2i) -> Array[Vector2i]:
		var grid := AStarGrid2D.new()
		grid.region = Rect2i(0, 0, 8, 5)
		grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
		grid.update()
		for x in 8:
			for y in 5:
				if nav_blocked(x, y): grid.set_point_solid(Vector2i(x, y))
		return grid.get_id_path(start, goal)

const FRAME := 1.0 / 60.0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_corner(false)
	_corner(true)
	_closed_passage()
	_route_cache()
	_check_walker_index()
	_check_culled_actors()
	_check_pause()
	_check_bench_reservation()
	_check_delayed_seating()
	for fps in [30, 60]:
		for speed in [1, 2, 4]: _check_avoidance(speed, fps)
	await process_frame
	print("MOTION_CHECK: ", "OK" if failures == 0 else "%d errors" % failures)
	quit(0 if failures == 0 else 1)

func _check(condition: bool, description: String) -> void:
	if condition: return
	failures += 1
	printerr("FAIL: ", description)

func _sim() -> Sim:
	var sim := Sim.new()
	sim.rng.seed = 51690
	sim.load_data()
	sim.newGame(1)
	return sim

func _corner(staff: bool) -> void:
	var sim := _sim()
	var label := "staff" if staff else "patient"
	var e := {"id": 1000, "state": "seek", "x": 5.0, "y": 5.0, "dir": 0, "path": [
		{"x": 6, "y": 5}, {"x": 7, "y": 5}, {"x": 7, "y": 6}, {"x": 7, "y": 7}, {"x": 7, "y": 8}]}
	if not staff: e.dis = "pocketwinter"
	var before_corner := INF
	var after_braking := INF
	var worst_angle := 0.0
	var peak := 0.0
	for frame in 600:
		var previous := Vector2(e.x, e.y)
		sim.move(e, FRAME)
		var step := Vector2(e.x, e.y) - previous
		if e.y == 5 and e.x > 6.99 and e.x < 7: before_corner = e.v
		if previous.x < 7 and e.x == 7 and e.y == 5: after_braking = e.v
		peak = maxf(peak, e.v)
		if step.length() > .0001:
			worst_angle = maxf(worst_angle, absf(Sim.angd(atan2(step.x, step.y), e.yaw)))
		if e.path.is_empty(): break
	_check(e.path.is_empty() and Vector2(e.x, e.y) == Vector2(7, 8), label + " follows both legs of the route")
	_check(after_braking <= .001 and before_corner < peak * .4, label + " decelerates before reaching the corner")
	_check(worst_angle <= Sim.WALK_ANGLE + .001, label + " does not slide sideways while turning")

func _closed_passage() -> void:
	var p := CharPuppet.new()
	var hall := Hall.new()
	var a := Vector3(1.5, 0, 2.5)
	var b := Vector3(6.5, 0, 2.5)
	p.position = a
	_check(p._nav_plan(hall, a, b).is_empty(), "closed hall returns no route")
	for i in 80:
		p.position = p._nav(null, hall, b, FRAME)
	_check(p.position.is_equal_approx(a), "closed hall neither slides through the wall nor teleports")
	hall.passage = true
	for i in 160:
		p.position = p._nav(null, hall, b, FRAME)
		if p.position.x > 2.85: break
	_check(p.position.x > 2.85 and p.position.x < 3.0, "walker approaches a door on a cached route")
	hall.passage = false
	var entered_closed_door := false
	for i in 45:
		p.position = p._nav(null, hall, b, FRAME)
		entered_closed_door = entered_closed_door or p.position.x >= 3.0
	_check(not entered_closed_door, "closing a door invalidates the next step of an existing route")
	hall.passage = true
	var visited_door := false
	var crossed_wall := false
	for i in 420:
		p.position = p._nav(null, hall, b, FRAME)
		if floori(p.position.x) == 3:
			visited_door = visited_door or floori(p.position.z) == 1
			crossed_wall = crossed_wall or floori(p.position.z) != 1
	_check(visited_door and not crossed_wall and p.position.distance_to(b) < .04, "opening a passage restores a valid detour")
	p.free()

func _view(sim: Sim) -> WorldView:
	UIKit.theme()
	var view := WorldView.new()
	view.sim = sim
	view.audit_all = true
	root.add_child(view)
	return view

func _route_cache() -> void:
	var sim := _sim()
	var route = sim.path(15, 16, 19, 16)
	_check(route is Array and route.size() == 4, "route cache fixture has a direct passage")
	if not route is Array or route.is_empty(): return
	route.pop_front()
	var fresh: Array = sim.path(15, 16, 19, 16)
	_check(fresh.size() == 4, "consuming one patient's path preserves the next route")
	var bin = sim.placeItem("bin", 17, 16)
	_check(bin != null, "route cache fixture puts a bin on the old route")
	var detour: Array = sim.path(15, 16, 19, 16)
	_check(not detour.any(func(step): return step.x == 17 and step.y == 16), "building invalidates the cached route")

func _check_walker_index() -> void:
	var sim := _sim()
	for i in 40:
		var actor: Dictionary = sim.spawnPatient()
		actor.x = 10.25 + float(i % 8) * .72
		actor.y = 10.0 + float(i / 8) * .57
		if i % 4 == 0: actor.path = [{"x": actor.x, "y": actor.y + 1}]
	_check(sim._index_walkers(), "crowded simulation indexes walkers")
	var same := true
	for actor in sim.S.pats:
		for yaw in [0.0, .7, 1.57, PI, -1.1]:
			sim._walkers_indexed = false
			var exhaustive := sim._blocked_ahead(actor, yaw)
			sim._walkers_indexed = true
			same = same and exhaustive == sim._blocked_ahead(actor, yaw)
	_check(same, "indexed movement preserves the original right-of-way checks")
	var walker: Dictionary = sim.S.pats[0]
	walker.x = 21.25
	sim._refresh_walker(walker)
	_check(sim._walker_location[walker.id] == Vector2i(21, floori(walker.y)), "moving into another cell refreshes the index")
	sim._forget_walker(walker)
	sim._refresh_walker(walker)
	_check(not sim._walker_location.has(walker.id), "a departing walker cannot be indexed again")

func _check_culled_actors() -> void:
	var sim := _sim()
	var near_patient: Dictionary = sim.spawnPatient()
	var far_patient: Dictionary = sim.spawnPatient()
	near_patient.x = 6; near_patient.y = 8
	far_patient.x = 33; far_patient.y = 24
	var camera := IsoCam.new()
	root.add_child(camera)
	camera.zoom = 6.0
	camera.focus = Vector3(6.5, 0.0, 8.5)
	camera.apply()
	var view := _view(sim)
	view.audit_all = false
	view.cam = camera
	view.sync(0.0)
	_check(view.puppets.has(near_patient.id) and not view.puppets.has(far_patient.id), "off-camera actors do not allocate models")
	camera.focus = Vector3(33.5, 0.0, 24.5)
	camera.apply()
	view.sync(0.0)
	var visible: CharPuppet = view.puppets.get(far_patient.id)
	var pooled: CharPuppet = view.puppets.get(near_patient.id)
	_check(visible != null and visible.position.distance_to(camera.focus) < .1 and pooled != null and not pooled.visible,
		"panning while paused builds the new model at its saved position and pools the old one hidden")
	near_patient.x = 9; near_patient.y = 12
	camera.focus = Vector3(9.5, 0.0, 12.5)
	camera.apply()
	view.sync(0.0)
	_check(view.puppets.get(near_patient.id) == pooled and pooled.visible and pooled.position.distance_to(camera.focus) < .1,
		"panning back re-shows the pooled model where its patient now is, without rebuilding it")
	view.puppet_keep_ms = -1
	camera.focus = Vector3(33.5, 0.0, 24.5)
	camera.apply()
	view.sync(0.0)
	view.sync(0.0)
	_check(not view.puppets.has(near_patient.id), "a model pooled past the keep time is released")
	view.queue_free()
	camera.queue_free()

func _check_pause() -> void:
	var sim := _sim()
	var view := _view(sim)
	var records: Array[Dictionary] = []
	for i in 3:
		var p: Dictionary = sim.spawnPatient()
		p.dis = ["pocketwinter", "receiptfall", "moonboots"][i]
		p.x = 18.25 + .13 * i
		p.y = 21.4
		records.append(p)
	var staff: Dictionary = sim.hire("orderly", 0)
	staff.x = 18.76; staff.y = 21.4
	records.append(staff)
	view.sync(FRAME)
	var before := {}
	for e in records:
		var p: CharPuppet = view.puppets[e.id]
		before[e.id] = [p.transform, p.model.transform, p.ap.current_animation_position]
	for i in 45: view.sync(0.0)
	for e in records:
		var p: CharPuppet = view.puppets[e.id]
		var pose: Array = before[e.id]
		_check(p.transform.is_equal_approx(pose[0]) and p.model.transform.is_equal_approx(pose[1]) and is_equal_approx(p.ap.current_animation_position, pose[2]), "pause freezes %s" % e.get("dis", e.get("type")))
	view.queue_free()

func _check_bench_reservation() -> void:
	var sim := _sim()
	var bench = sim.placeItem("bench", 18, 16, 3)
	var bin = sim.placeItem("bin", 19, 15)
	var side = sim.placeItem("bin", 20, 16)
	_check(bench != null and bin != null and side != null, "bench reservation test furniture is in place")
	if bench == null or bin == null or side == null: return
	var other: Dictionary = sim.spawnPatient()
	var p: Dictionary = sim.spawnPatient()
	p.x = 19; p.y = 18
	bench.occ[0] = other.id
	var seat := sim._available_bench(p, {"x": 19, "y": 16}, 7.0)
	_check(seat.is_empty() and bench.occ[1] == 0, "a free cushion with no front or side access is not reserved")
	sim.S.items.erase(bin)
	sim.invBlk()
	seat = sim._available_bench(p, {"x": 19, "y": 16}, 7.0)
	_check(not seat.is_empty(), "the bench can be reserved again after clearing its approach")
	if not seat.is_empty():
		sim._go_wait_spot(p, seat)
		_check(not p.path.is_empty() and p.path.back() == {"x": 19, "y": 15} and Vector2(p.x, p.y) == Vector2(19, 18), "the patient walks to the open approach rather than jumping to the seat")

func _check_delayed_seating() -> void:
	var sim := _sim()
	sim.placeItem("bench", 19, 16)
	sim.placeItem("bin", 17, 16)
	var view := _view(sim)
	var e: Dictionary = sim.spawnPatient()
	e.x = 14; e.y = 16; e.state = "queue"; e.yaw = PI / 2.0
	view.sync(0.0)
	_check(view.nav_blocked(19, 16) and view.nav_blocked(17, 16), "seat test furniture is in place")
	var p: CharPuppet = view.puppets[e.id]
	sim.takeSeat(e, {"x": 19, "y": 16, "pose": "sit", "dir": 1, "seat": "bench", "bench": true})
	var entered_tile_early := false
	var snapped := false
	var delayed := false
	for frame in 360:
		var before := p.position
		sim.tickVs(e, FRAME)
		view.sync(FRAME)
		var tile := CharPuppet._tile_at(p.position)
		if view.nav_blocked(tile.x, tile.y) and (tile != Vector2i(19, 16) or p._seat_w <= 0.0):
			entered_tile_early = true
		if p.position.distance_to(before) > .07: snapped = true
		if e.vs.ph == "sat" and p._seat_w < .05: delayed = true
	_check(delayed and p._seat_w == 1.0, "a delayed bench approach finishes after the sim seat timer")
	_check(not snapped and not entered_tile_early, "bench approach detours and doesn't teleport into furniture")
	view.queue_free()

func _check_avoidance(speed: int, fps: int) -> void:
	var sim := _sim()
	var view := _view(sim)
	var p: Dictionary = sim.spawnPatient()
	p.x = 14.0; p.y = 16.45; p.yaw = PI / 2; p.dir = 0
	p.path = [{"x": 20.0, "y": 16.45}]
	var staff: Dictionary = sim.hire("doctor", 0)
	staff.x = 20.0; staff.y = 16.45; staff.yaw = -PI / 2; staff.dir = 2
	staff.path = [{"x": 14.0, "y": 16.45}]
	var gdt: float = float(speed) / fps
	view.sync(0.0)
	var puppets := [view.puppets[p.id], view.puppets[staff.id]]
	var max_steer := 0.0
	var max_over_base := 0.0
	var min_distance := INF
	for frame in int(6.0 / gdt):
		var prev: Array = puppets.map(func(obj): return obj.position)
		var walk: Array = puppets.map(func(obj): return obj._prev_tgt)
		var remaining := gdt
		while remaining > .00001:
			var sub := minf(remaining, .05)
			sim.move(p, sub)
			sim.move(staff, sub)
			remaining -= sub
		view.sync(gdt)
		for i in puppets.size():
			var obj: CharPuppet = puppets[i]
			max_steer = maxf(max_steer, obj.sep_off.length())
			max_over_base = maxf(max_over_base, obj.position.distance_to(prev[i]) - obj._prev_tgt.distance_to(walk[i]))
		min_distance = minf(min_distance, puppets[0].position.distance_to(puppets[1].position))
	var at := " at x%d / %d FPS" % [speed, fps]
	_check(max_steer > .05 and min_distance >= .38, "head-on walkers sidestep without intersecting" + at)
	_check(max_over_base <= WorldView.SEP_SPEED * gdt + .001, "sidestep stays within the per-frame speed limit" + at)
	view.queue_free()
