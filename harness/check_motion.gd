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
	Sim.smooth_corners = false
	_corner_stop(false)
	_corner_stop(true)
	Sim.smooth_corners = true
	for step in [FRAME * .56, .0373, .05]:
		for who in ["patient", "staff", "hurry"]: _corner_arc(who, step)
	_arc_interrupted()
	_closed_passage()
	_route_cache()
	_check_walker_index()
	_check_culled_actors()
	_check_pause()
	_check_symptom_clock()
	for speed in [1, 4]: _check_hurry_run(speed)
	_check_free_figures()
	_check_tired_gait()
	for level in [1, 11]: _check_townsfolk(level)
	_check_bench_reservation()
	_check_delayed_seating()
	_check_bed("ward", 1)
	_check_bed("ward", 1, true)
	_check_bed("diag", 4)
	_check_back_to_doctor()
	for moment in [["down", 1.3], ["sat", 0.0], ["up", 1.0]]: _check_bed_seen_late(moment[0], moment[1])
	for late in [false, true]: _check_blood_draw(late)
	for speed in [1, 4]:
		_check_stretcher(speed)
		_check_medicine(speed)
	_check_run_feet()
	_check_inside_routes()
	_check_way_behind_wall()
	for speed in [1, 4, 16]: _check_passing(speed)     # 16: x4 at 15 frames a second
	for speed in [1, 4]:
		_check_even_walk(speed)
		_check_in_line(speed)
		_check_doorway(speed)
		_check_couple(speed)
	for speed in [1, 4, 16]: _check_crowd_rests(speed)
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

# a route with a right angle, two corners in neighbouring tiles and a full turn back: the body never leaves the tiles
# of the route, keeps walking round the right angles and stops only where it has to turn back
func _corner_arc(who: String, dt: float) -> void:
	var sim := _sim()
	var label := "%s at %.4f s" % [who, dt]
	var route := [Vector2i(5, 5), Vector2i(6, 5), Vector2i(7, 5), Vector2i(8, 5), Vector2i(8, 6), Vector2i(8, 7), Vector2i(8, 8),
		Vector2i(9, 8), Vector2i(9, 9), Vector2i(10, 9), Vector2i(11, 9), Vector2i(12, 9), Vector2i(12, 8), Vector2i(12, 7)]
	var e := {"id": 1000, "state": "seek", "x": 5.0, "y": 5.0, "dir": 0, "yaw": PI / 2.0, "path": []}
	for q: Vector2i in route.slice(1): e.path.append({"x": q.x, "y": q.y})
	if who == "patient": e.dis = "pocketwinter"
	var slowest := INF
	var slip := 0.0
	var jump := 0.0
	var left_route := false
	var wall := INF
	var t := 0.0
	while not e.path.is_empty() and t < 60.0:
		var was := Vector2(e.x, e.y)
		sim.move(e, dt, 3.0 if who == "hurry" else 2.2)
		t += dt
		var now := Vector2(e.x, e.y)
		var step := now - was
		var tile := Vector2i(roundi(e.x), roundi(e.y))
		left_route = left_route or not route.has(tile)
		# distance to the nearest point of any tile off the route: a straight walk keeps half a metre
		for x in range(tile.x - 1, tile.x + 2):
			for y in range(tile.y - 1, tile.y + 2):
				if not route.has(Vector2i(x, y)):
					wall = minf(wall, (now - now.clamp(Vector2(x - .5, y - .5), Vector2(x + .5, y + .5))).length())
		jump = maxf(jump, step.length())
		if step.length() > .0001: slip = maxf(slip, absf(Sim.angd(atan2(step.x, step.y), e.yaw)))
		if now.distance_to(Vector2(5, 5)) > 1.5 and now.distance_to(Vector2(12, 7)) > 1.0: slowest = minf(slowest, e.v)
	_check(e.path.is_empty() and Vector2(e.x, e.y) == Vector2(12, 7), label + ": reaches the end of the route")
	_check(slowest > .7, label + ": keeps walking round the corners (slowest %.2f m/s)" % slowest)
	_check(not left_route and wall > .499, label + ": stays on the tiles of the route (%.3f m from the others)" % wall)
	_check(slip <= Sim.WALK_ANGLE + .001, label + ": does not slide sideways on the arc")
	_check(jump <= (2.2 if who == "hurry" else Sim.STAFF_VMAX) * dt + .0001, label + ": never jumps")

# the route changes in the middle of an arc, and a body starts with a right angle behind its back
func _arc_interrupted() -> void:
	var sim := _sim()
	for back in [false, true]:
		var e := {"id": 1000, "state": "seek", "x": 5.0, "y": 5.0, "dir": 0, "yaw": PI / 2.0, "dis": "pocketwinter", "path": [
			{"x": 6, "y": 5}, {"x": 7, "y": 5}, {"x": 7, "y": 6}, {"x": 7, "y": 7}]}
		var t := 0.0
		while t < 20.0 and not (e.x > 6.75 and e.y > 5.05):
			sim.move(e, .0373)
			t += .0373
		_check(t < 20.0 and e.yaw > .1 and e.yaw < PI / 2.0 - .1, "the body is in the middle of an arc")
		e.path = [{"x": 6, "y": 5}, {"x": 5, "y": 5}] if back else [{"x": 8, "y": 5}, {"x": 8, "y": 4}]
		var goal := Vector2(5, 5) if back else Vector2(8, 4)
		var off := 0.0
		t = 0.0
		while not e.path.is_empty() and t < 20.0:
			sim.move(e, .0373)
			t += .0373
			off = maxf(off, absf(e.y - 5.0) if back else (5.0 - e.y if e.x < 7.4 else 0.0))
		_check(Vector2(e.x, e.y) == goal and off < .25, "a route changed on an arc is followed from there (%s)" % ("back" if back else "on"))

func _corner_stop(staff: bool) -> void:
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

# Symptom gestures run on game time: the same frames give the same pose however long each real frame took, and x4
# runs the clock four times as fast.
func _symptom_run(delay_ms: int, pace: float, frames: int) -> Array:
	seed(4242)
	var sim := _sim()
	var view := _view(sim)
	var ids: Array = []
	for i in 4:
		var p: Dictionary = sim.spawnPatient()
		p.dis = ["giggles", "jellyspine", "drumheart", "squareeyes"][i]
		p.x = 18.25 + .6 * i
		p.y = 21.4
		ids.append(p.id)
	for f in frames:
		view.sync(FRAME * .56 * pace)
		if delay_ms > 0: OS.delay_msec(delay_ms)
	var out: Array = []
	for id in ids:
		var p: CharPuppet = view.puppets[id]
		var bones: Array = []
		for b in p.skel.get_bone_count(): bones.append(p.skel.get_bone_pose_rotation(b))
		out.append({"t": p.cue_t, "model": p.model.transform, "bones": bones})
	view.queue_free()
	return out

func _check_symptom_clock() -> void:
	var a := _symptom_run(0, 1.0, 240)
	var b := _symptom_run(7, 1.0, 240)
	var same := true
	for i in a.size():
		same = same and a[i].model.is_equal_approx(b[i].model)
		for k in a[i].bones.size(): same = same and a[i].bones[k].is_equal_approx(b[i].bones[k])
	_check(same, "symptom poses do not depend on how long real frames take")
	_check(absf(a[0].t - 4.0) < 1e-6, "symptom clock runs at real speed at x1 (%.4f s after 240 frames)" % a[0].t)
	var fast := _symptom_run(0, 4.0, 60)
	_check(absf(fast[0].t - 4.0) < 1e-6, "symptom clock runs four times as fast at x4 (%.4f s after 60 frames)" % fast[0].t)

# A hurrying body (2.2 m/s) along the hall: the drawn figure keeps up with it and runs the whole way instead of
# breaking off into a walk (plan 1.8). The old follow is checked to break off, so the test does see the difference.
func _hurry_run(speed: int) -> Dictionary:
	var sim := _sim()
	var view := _view(sim)
	var e: Dictionary = sim.hire("doctor", 0)
	e.x = 12.0; e.y = 16.45; e.yaw = PI / 2; e.dir = 0
	e.path = [{"x": 22.0, "y": 16.45}]
	view.sync(0.0)
	var p: CharPuppet = view.puppets[e.id]
	var gdt: float = FRAME * .56 * speed
	var r := {"fast": 0, "jog": 0, "breaks": 0, "lag": 0.0}
	var was_jog := false
	while not e.path.is_empty() and r.fast < 100000:
		var remaining := gdt
		while remaining > .00001:
			var sub := minf(remaining, .05)
			sim.move(e, sub, 3.0)
			remaining -= sub
		view.sync(gdt)
		var jog: bool = p.cur == p.anim_name("Jog_Fwd")
		if float(e.v) > CharPuppet.RUN_ON:
			r.fast += 1
			if jog: r.jog += 1
			var drawn: Vector3 = p.position - p.sep_off
			r.lag = maxf(r.lag, Vector2(drawn.x - e.x - .5, drawn.z - e.y - .5).length())
		if was_jog and not jog and float(e.v) > CharPuppet.RUN_OFF: r.breaks += 1
		was_jog = jog
	view.queue_free()
	return r

func _check_hurry_run(speed: int) -> void:
	var at := " at x%d" % speed
	var r := _hurry_run(speed)
	_check(r.fast > 0 and r.jog == r.fast and r.breaks == 0, "a hurrying body runs all the way (%d of %d frames, %d breaks)%s" % [r.jog, r.fast, r.breaks, at])
	_check(r.lag < .3, "the drawn figure keeps up with a hurrying body (%.2f m behind)%s" % [r.lag, at])
	CharPuppet.follow_body = false
	var old := _hurry_run(speed)
	CharPuppet.follow_body = true
	_check(old.jog < old.fast / 2 and old.lag > .3, "the old follow breaks off the run (%d of %d frames, %.2f m behind)%s" % [old.jog, old.fast, old.lag, at])

# The figure must not be left behind its body (plan 1.9). Someone in a queue who walks along the front of the building to
# a place in the hall is not one of the group waiting outside and is not drawn at their distance from the facade: that
# spot can be off the walkable strip. Returns the largest distance between figure and body, m.
func _passer_by() -> float:
	var sim := _sim()
	var view := _view(sim)
	var row: int = int(sim.S.h) - 1
	var x0: int = int(sim.S.ent.x) - 3
	var x1: int = x0
	while x1 > 2 and sim.walk0(x1 - 1, row): x1 -= 1
	_check(x0 - x1 > 8, "there is a walk along the front (%d tiles)" % (x0 - x1))
	var e: Dictionary = sim.spawnPatient()
	e.state = "queue"; e.x = float(x0); e.y = float(row); e.yaw = -PI / 2; e.dir = 2
	e.wsp = {"x": x1, "y": row - 8}
	e.path = [{"x": x1, "y": row}]
	view.sync(0.0)
	var p: CharPuppet = view.puppets[e.id]
	var lag := 0.0
	var t := 0.0
	while not e.path.is_empty() and t < 60.0:
		sim.move(e, FRAME * .56)
		view.sync(FRAME * .56)
		t += FRAME * .56
		lag = maxf(lag, Vector2(p.position.x - e.x - .5, p.position.z - e.y - .5).length())
	view.queue_free()
	return lag

# A figure in a corner closed by bins while its body is already in the hall: seconds until it is back with the body, INF
# if it never comes; and the fastest it moved, m/s (it walks out, it does not jump).
func _from_closed_corner() -> Array:
	var sim := _sim()
	sim.S.money = 1000000
	for y in [12, 18]:
		_check(sim.buildRoom({"type": "lab", "x": 8, "y": y, "w": 5, "h": 5, "side": 3}) == null, "a lab is built")
	_check(sim.placeItem("bin", 8, 17, 1) != null and sim.placeItem("bin", 12, 17, 1) != null, "bins close the passage")
	var view := _view(sim)
	var e: Dictionary = sim.hire("nurse", 0)
	e.state = "idle"; e.path = []; e.x = 10.0; e.y = 17.0
	view.sync(0.0)
	view.sync(FRAME * .56)
	_check(view.nav_open(5, 17) and not view.nav_open(10, 17), "the view knows which tiles are closed off")
	e.x = 5.0
	var p: CharPuppet = view.puppets[e.id]
	var t := 0.0
	var fastest := 0.0
	while t < 20.0:
		var was := p.position
		view.sync(FRAME * .56)
		t += FRAME * .56
		fastest = maxf(fastest, p.position.distance_to(was) / (FRAME * .56))
		if Vector2(p.position.x - 5.5, p.position.z - 17.5).length() < .1: break
	view.queue_free()
	return [t if t < 20.0 else INF, fastest]

func _check_free_figures() -> void:
	var lag := _passer_by()
	_check(lag < .6, "a figure walking along the front keeps up with its body (%.2f m behind)" % lag)
	var out := _from_closed_corner()
	_check(out[0] < 8.0, "a figure leaves a closed corner and joins its body (%.1f s)" % out[0])
	_check(out[1] < 3.1, "it walks out, without a jump (%.1f m/s)" % out[1])
	CharPuppet.free_figures = false
	var old_lag := _passer_by()
	var old_out := _from_closed_corner()
	CharPuppet.free_figures = true
	_check(old_lag > 1.5 and old_out[0] == INF, "the old way leaves both behind (%.2f m, %.1f s)" % [old_lag, old_out[0]])

# The same 9 m walk with a given tiredness (staff) or stoop (patient). Over its steady part: how far the trunk (pelvis to
# neck) leans forward, degrees; how far each hand swings fore and aft, m; the speed of the walk clip.
func _walk_look(who: String, fat: float, stoop: float) -> Dictionary:
	var sim := _sim()
	var view := _view(sim)
	var e: Dictionary = sim.hire(who, 0) if who != "patient" else sim.spawnPatient()
	if who == "patient": e.state = "leave"
	e.x = 12.0; e.y = 16.45; e.yaw = PI / 2; e.dir = 0
	e.path = [{"x": 21.0, "y": 16.45}]
	view.sync(0.0)
	var p: CharPuppet = view.puppets[e.id]
	p.stoop = stoop
	var lean := 0.0
	var clip := 0.0
	var n := 0
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	while not e.path.is_empty():
		if who != "patient": e.fat = fat
		elif not p.cue.is_empty():   # no gesture on the way: it needs the arm, and the calmer swing gives way to it
			p.cue.t = 99.0; p.cue.u = -1.0
		sim.move(e, FRAME * .56, 1.7)
		view.sync(FRAME * .56)
		if e.x < 14.0 or e.x > 19.5: continue
		var at := func(bone: String) -> Vector3: return p.to_local(p.skel.to_global(p.skel.get_bone_global_pose(p.skel.find_bone(bone)).origin))
		var trunk: Vector3 = at.call("neck_01") - at.call("pelvis")
		var hands := Vector2(at.call("hand_l").z, at.call("hand_r").z)
		lean += rad_to_deg(atan2(trunk.z, trunk.y))
		clip += p.cur_speed
		lo = lo.min(hands); hi = hi.max(hands)
		n += 1
	view.queue_free()
	return {"lean": lean / maxi(n, 1), "left": hi.x - lo.x, "right": hi.y - lo.y, "clip": clip / maxi(n, 1), "n": n}

func _check_tired_gait() -> void:
	for who in ["doctor", "nurse", "handyman"]:
		var fresh := _walk_look(who, 0.0, 0.0)
		var tired := _walk_look(who, 90.0, 0.0)
		var more: float = tired.lean - fresh.lean
		print("  %s fresh -> tired: lean %.1f -> %.1f deg, hands %.2f/%.2f -> %.2f/%.2f m, clip x%.2f -> x%.2f" % [who, fresh.lean, tired.lean, fresh.left, fresh.right, tired.left, tired.right, fresh.clip, tired.clip])
		_check(fresh.n > 100 and more > 5.0 and more < 11.0, "a tired %s leans forward on the walk (%.1f deg more)" % [who, more])
		_check(tired.right < fresh.right * .75 and tired.right > fresh.right * .3, "the arms of a tired %s swing less (%.2f m, fresh %.2f m)" % [who, tired.right, fresh.right])
		_check(absf(tired.clip - fresh.clip) < .02, "a tired %s keeps the pace of the body (clip %.2f, fresh %.2f)" % [who, tired.clip, fresh.clip])
	var bent := _walk_look("patient", 0.0, .2)
	CharPuppet.tired_gait = false
	var bent_old := _walk_look("patient", 0.0, .2)
	var fresh_old := _walk_look("doctor", 0.0, 0.0)
	var tired_old := _walk_look("doctor", 90.0, 0.0)
	CharPuppet.tired_gait = true
	print("  stooped patient, old -> new: lean %.1f -> %.1f deg, hands %.2f/%.2f -> %.2f/%.2f m; doctor the old way: %.1f deg more" % [bent_old.lean, bent.lean, bent_old.left, bent_old.right, bent.left, bent.right, tired_old.lean - fresh_old.lean])
	_check(bent.left < bent_old.left * .85, "the free arm of a stooped patient swings less (%.2f m, was %.2f m)" % [bent.left, bent_old.left])
	_check(absf(tired_old.right - fresh_old.right) < .06, "the old way leaves the swing as it was (%.2f m, %.2f m)" % [tired_old.right, fresh_old.right])

# Two laps of the three walkers on the far sidewalk: they stay on it, clear of the benches, the lamp and each other, turn
# up again without a jump in between, and the foot on the ground does not slide.
func _check_townsfolk(level: int) -> void:
	StreetLife.people = true
	var sim := Sim.new()
	sim.load_data()
	sim.newGame(level)
	var stage := SubViewport.new()   # without a camera: poses are worked out only for those on screen
	root.add_child(stage)
	var street := StreetLife.new()
	stage.add_child(street)
	street.sync(sim, .001)
	_check(street.walkers.size() == 3, "three people walk along the street")
	var front := float(sim.S.h)
	var lap := float(sim.S.w) + StreetLife.WALK_BEYOND * 2.0
	var nearest := INF
	var solid := INF
	var off := 0
	var jumps := 0
	var was := {}
	var gdt := FRAME * .56 * 4.0
	for i in int(lap * 2.0 / (StreetLife.WALK_PACE * gdt)):
		street.sync(sim, gdt)
		var at: Array[Vector2] = []
		for w in street.walkers: at.append(Vector2(w.node.position.x, w.node.position.z - front))
		for k in at.size():
			if at[k].y < 5.55 or at[k].y > 6.6: off += 1
			solid = minf(solid, at[k].distance_to(Vector2(sim.S.ent.x + StreetLife.FAR_LAMP, 5.55)) - .15)
			for bench in StreetLife.FAR_BENCHES:
				var d := Vector2(absf(at[k].x - sim.S.ent.x - bench) - .66, absf(at[k].y - 6.38) - .24)
				solid = minf(solid, d.max(Vector2.ZERO).length())
			for m in k: nearest = minf(nearest, at[k].distance_to(at[m]))
			if was.has(k) and at[k].distance_to(was[k]) > .1: jumps += 1
			was[k] = at[k]
	_check(nearest > .5, "level %d: walkers pass each other at %.2f m" % [level + 1, nearest])
	_check(solid > .22, "level %d: walkers keep %.2f m from the benches and the lamp" % [level + 1, solid])
	_check(off == 0, "level %d: walkers stay on the sidewalk (%d frames off)" % [level + 1, off])
	_check(jumps >= 5 and jumps <= 7, "level %d: they only jump from one end to the other (%d)" % [level + 1, jumps])
	var slide := 0.0
	var n := 0
	var foot := {}
	for i in 400:
		street.sync(sim, FRAME * .56)
		for k in street.walkers.size():
			var w: Dictionary = street.walkers[k]
			var sk: Skeleton3D = w.node.find_children("*", "Skeleton3D", true, false)[0]
			_check(w.ap.current_animation == "Walk", "a walker plays the walk clip")
			var low := Vector3(0, INF, 0)
			var name := ""
			for bone in ["ball_l", "ball_r"]:
				var p: Vector3 = sk.to_global(sk.get_bone_global_pose(sk.find_bone(bone)).origin)
				if p.y < low.y: low = p; name = bone
			if foot.has(k) and foot[k][0] == name:
				slide += (low.x - foot[k][1].x) * w.dir / (FRAME * .56)
				n += 1
			foot[k] = [name, low]
	print("  street, level %d: nearest pass %.2f m, solid things %.2f m, stance foot %.3f m/s" % [level + 1, nearest, solid, slide / n])
	_check(absf(slide / n) < .06, "level %d: the standing foot of a walker does not slide (%.3f m/s)" % [level + 1, slide / n])
	stage.queue_free()
	StreetLife.people = DisplayServer.get_name() != "headless"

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

# a room with a patient at its door and its nurse on duty, nobody else about
func _room_with(type: String) -> Array:
	var sim := _sim()
	var room: Dictionary = sim.makeRoom(type, 8, 8, 7, 7, 0)
	sim.S.rooms.append(room)
	sim.invBlk()
	sim.S.money = 1e5
	var nurse: Dictionary = sim.hire("nurse", 0)
	var post: Dictionary = sim.spotStaff(room)
	nurse.merge({"x": float(post.x), "y": float(post.y), "room": room.id, "state": "work", "path": [], "vs": null, "yaw": 0.0}, true)
	var p: Dictionary = sim.spawnPatient()
	var door: Dictionary = sim.doorOut(room)
	p.merge({"x": float(door.x), "y": float(door.y), "room": room.id, "need": type, "state": "enter", "yaw": 0.0}, true)
	room.busy = p.id
	var spot: Dictionary = sim.spotPatient(room)
	_check(sim.goTo(p, spot.x, spot.y), type + ": the patient can walk to his place")
	return [sim, p, nurse, spot, _view(sim)]

# the sim's side of a stay in bed: in from the door, down, up again after `hold` s, back to the door; true at the door
func _bed_stay(sim: Sim, p: Dictionary, spot: Dictionary, gdt: float, hold := 0.0) -> bool:
	if p.state == "enter":
		if sim.move(p, gdt):
			p.state = "treat"; p.dir = spot.dir
			sim.takeSeat(p, spot)
	elif p.state == "treat":
		sim.tickVs(p, gdt)
		if p.vs and p.vs.ph == "sat":
			p.held = float(p.get("held", 0.0)) + gdt
			if p.held > hold:
				p.t = CharPuppet.SEAT_T.lie     # as the sim does it: what is left of the treatment is for getting up
				sim.leaveSeat(p)
		elif not p.vs: p.t -= gdt * 1.5
		if not p.vs and p.t <= 0.0:
			p.state = "leave"
			var door: Dictionary = sim.doorOut(sim.room_by_id(p.room))
			sim.goTo(p, door.x, door.y)
	else: return sim.move(p, gdt)
	return false

# To a bed and back, the nurse standing in the way: the body looks where it goes, its back turns to the mattress only at
# the edge, nothing jumps, it lies down even when the sim wants it up again at once, and afterwards it does not stand by
# the bed for long: it is with its sim before that reaches the door.
func _check_bed(type: String, speed: int, alone := false) -> void:
	var set_up := _room_with(type)
	var sim: Sim = set_up[0]
	var p: Dictionary = set_up[1]
	var view: WorldView = set_up[4]
	var label := "%s at x%d%s: " % [type, speed, " without a nurse" if alone else ""]
	if alone: sim.S.staff.erase(set_up[2])
	var gdt := FRAME * .56 * speed
	view.sync(0.0)
	var pp: CharPuppet = view.puppets[p.id]
	p.t = 60.0; p.tT = 60.0
	var travel := 0.0
	var ahead := 0.0
	var backwards := 0.0
	var jump := 0.0
	var spin := 0.0
	var lay := 0.0
	var stood := 0.0
	var slid := 0.0
	var feet := INF
	var out := false
	for frame in int(40.0 / gdt):
		out = _bed_stay(sim, p, set_up[3], gdt)
		if out: break
		var was := pp.position
		var yaw := pp.rotation.y
		var shifted: Vector3 = pp.sep_off
		view.sync(gdt)
		var step := (pp.position - was) * Vector3(1, 0, 1)
		jump = maxf(jump, step.length() / gdt)
		spin = maxf(spin, absf(angle_difference(yaw, pp.rotation.y)) / gdt)
		lay = maxf(lay, pp.lie_k)
		if pp.lie_k > .3 and type != "diag":   # leaning back: his hips are on the mattress to stay, his legs lie on it
			var bed: Node3D = pp._bed_of(view, set_up[3]).piv
			var hips: Vector3 = pp.skel.to_global(pp.skel.get_bone_global_pose(pp.skel.find_bone("pelvis")).origin) - bed.global_position
			slid = maxf(slid, maxf(Vector2(hips.x, hips.z).length(), absf(hips.y - pp._lie_h - .085)))
			for bone in ["foot_l", "foot_r"]:
				feet = minf(feet, pp.skel.to_global(pp.skel.get_bone_global_pose(pp.skel.find_bone(bone)).origin).y - pp._lie_h)
		if p.state == "enter" or pp._seat_w > .0 or pp.lie_k > .0: continue
		step -= pp.sep_off - shifted   # what the nurse pushes him aside is not his walk
		if step.length() < .2 * gdt:
			if p.state == "leave": stood += gdt
			continue
		var look := step.normalized().dot(Vector3(sin(pp.rotation.y), 0, cos(pp.rotation.y)))
		travel += step.length()
		ahead += look * step.length()
		if look < -.5: backwards += step.length()
	var gap := Vector2(pp.position.x - float(p.x) - .5, pp.position.z - float(p.y) - .5).length()
	print("  %swalked %.2f m, %.2f of it ahead, %.2f m backwards, top speed %.1f m/s, turns %.1f rad/s; stands %.1f s after the bed, %.2f m from his sim at the door" % [
		label, travel, ahead / maxf(travel, .01), backwards, jump, spin, stood, gap])
	_check(out and gap < .4, label + "he leaves the room with his sim (%.2f m apart)" % gap)
	_check(stood < .9, label + "he does not stand by the bed for long (%.1f s)" % stood)
	_check(lay == 1.0, label + "he lies down before he gets up again (%.2f)" % lay)
	_check(p.state == "leave" and pp.lie_k == 0.0, label + "he is up and leaving")
	_check(slid < .06 and feet > -.02, label + "he lies back with his hips and legs on the mattress (%.2f m off it, feet %.2f m above it)" % [slid, feet])
	_check(travel > 2.0 and ahead / travel > .85 and backwards < .1, label + "the body looks where it walks (%.2f ahead, %.2f m backwards)" % [ahead / maxf(travel, .01), backwards])
	_check(jump < 3.6 and spin < Sim.TURN_W * 1.3, label + "no jump or snap on the way (%.1f m/s, %.1f rad/s)" % [jump, spin])
	view.queue_free()

# Several people on one tile and more around them part and then stand still: nobody shuffles for ever.
func _check_crowd_rests(speed: int) -> void:
	var sim := _sim()
	var view := _view(sim)
	for at: Vector2 in [Vector2(17, 16), Vector2(17, 16), Vector2(17, 16), Vector2(17, 16), Vector2(18, 16), Vector2(18, 16), Vector2(16, 16), Vector2(17, 15)]:
		sim.spawnPatient().merge({"x": at.x, "y": at.y, "path": []}, true)
	var gdt := FRAME * .56 * speed
	view.sync(0.0)
	for frame in ceili(2.0 / gdt): view.sync(gdt)
	var were := view.puppets.values().map(func(p: CharPuppet) -> Vector3: return p.position)
	var most := 0.0
	for frame in ceili(1.0 / gdt):
		view.sync(gdt)
		var now := view.puppets.values().map(func(p: CharPuppet) -> Vector3: return p.position)
		for i in now.size(): most = maxf(most, now[i].distance_to(were[i]))
	var least := INF
	for i in were.size():
		for j in i: least = minf(least, were[i].distance_to(were[j]))
	print("  x%d a crowd at rest: moves %.3f m, %.2f m apart at least" % [speed, most, least])
	_check(most < .01, "a standing crowd comes to rest (%.3f m, x%d)" % [most, speed])
	_check(least > .3, "nobody in a crowd stands in somebody else (%.2f m, x%d)" % [least, speed])
	view.queue_free()

# The sim has the patient by the doctor again while his body is still at the couch: he walks there looking ahead and only then
# turns to the doctor. He used to glide there backwards.
func _check_back_to_doctor() -> void:
	var set_up := _room_with("diag")
	var p: Dictionary = set_up[1]
	var view: WorldView = set_up[4]
	p.merge({"state": "treat", "path": [], "t": 60.0, "tT": 60.0}, true)
	view.sync(0.0)
	var pp: CharPuppet = view.puppets[p.id]
	p.x = float(set_up[3].x); p.y = float(set_up[3].y)
	p.yaw = pp.rotation.y + PI
	var gdt := FRAME * .56
	var travel := 0.0
	var ahead := 0.0
	var spin := 0.0
	for frame in int(6.0 / gdt):
		var was: Vector3 = pp.position - pp.sep_off
		var yaw := pp.rotation.y
		view.sync(gdt)
		var step: Vector3 = pp.position - pp.sep_off - was
		spin = maxf(spin, absf(angle_difference(yaw, pp.rotation.y)) / gdt)
		if step.length() < .2 * gdt: continue
		travel += step.length()
		ahead += step.dot(Vector3(sin(pp.rotation.y), 0, cos(pp.rotation.y)))
	var gap := Vector2(pp.nav_pos.x - float(p.x) - .5, pp.nav_pos.z - float(p.y) - .5).length()
	print("  back to the doctor: %.2f m, %.2f of it ahead, turns %.1f rad/s, %.2f m from his place" % [travel, ahead / maxf(travel, .01), spin, gap])
	_check(travel > 1.0 and ahead / travel > .9 and gap < .1, "a patient goes back to the doctor looking ahead (%.2f of %.2f m)" % [ahead / maxf(travel, .01), travel])
	view.queue_free()

# The camera comes to the ward in the middle of it: he is drawn by his bed or on it, does not walk in from the door again,
# and from there it all goes on without a jump.
func _check_bed_seen_late(ph: String, clock: float) -> void:
	var set_up := _room_with("ward")
	var sim: Sim = set_up[0]
	var p: Dictionary = set_up[1]
	var view: WorldView = set_up[4]
	var label := "bed first seen at %s %.1f s: " % [ph, clock]
	var gdt := FRAME * .56
	p.t = 60.0; p.tT = 60.0
	while not (p.vs and p.vs.ph == ph and p.vs.t >= clock): _bed_stay(sim, p, set_up[3], gdt, .5)
	view.sync(0.0)
	var pp: CharPuppet = view.puppets[p.id]
	view.sync(gdt)
	var bed = pp._bed_of(view, p.vs.sp).piv.position
	var from_bed := Vector2(pp.position.x - bed.x, pp.position.z - bed.z).length()
	var lie: float = pp.lie_k
	var jump := 0.0
	var out := false
	for frame in int(20.0 / gdt):
		out = _bed_stay(sim, p, set_up[3], gdt, .5)
		if out: break
		var was := pp.position
		view.sync(gdt)
		jump = maxf(jump, ((pp.position - was) * Vector3(1, 0, 1)).length() / gdt)
	var gap := Vector2(pp.position.x - float(p.x) - .5, pp.position.z - float(p.y) - .5).length()
	print("  %sdrawn %.2f m from the middle of the bed, lying %.2f, top speed %.1f m/s, %.2f m from his sim at the door" % [label, from_bed, lie, jump, gap])
	_check(from_bed < 1.2 and (ph != "sat" or lie == 1.0), label + "he is drawn by the bed or on it (%.2f m, lying %.2f)" % [from_bed, lie])
	_check(jump < 3.6, label + "no jump afterwards (%.1f m/s)" % jump)
	_check(out and gap < .4, label + "he leaves the room with his sim (%.2f m apart)" % gap)
	view.queue_free()

# The lab nurse goes round the patient, not through him; while he is still walking in she waits clear of his way.
func _check_blood_draw(late: bool) -> void:
	var set_up := _room_with("lab")
	var sim: Sim = set_up[0]
	var p: Dictionary = set_up[1]
	var nurse: Dictionary = set_up[2]
	var spot: Dictionary = set_up[3]
	var view: WorldView = set_up[4]
	var label := "blood draw, %s: " % ("he is already seated" if late else "from the door")
	var gdt := FRAME * .56
	p.tT = 7.0; p.t = 7.0
	if late:
		p.x = float(spot.x); p.y = float(spot.y); p.path = []
		p.state = "treat"; p.dir = spot.dir; p.yaw = sim.dirYaw(spot.dir); p.t = 5.6
		sim.S.staff.erase(nurse)
		for i in 60: view.sync(gdt)   # the camera comes to the lab in the middle of it: his arm is on the counter
		sim.S.staff.append(nurse)
	view.sync(0.0)
	var pp: CharPuppet = view.puppets[p.id]
	var np: CharPuppet = view.puppets[nurse.id]
	var nearest := INF
	var pushed := 0.0
	var at_arm := INF
	var tray_seen := false
	var tray_gone := 0
	var tube_from := -1.0
	while p.t > 0.0:
		if p.state == "enter":
			if sim.move(p, gdt): p.state = "treat"; p.dir = spot.dir
		else:
			p.t -= gdt
			sim.body_tick(p, gdt)
		view.sync(gdt)
		pushed = maxf(pushed, pp.sep_off.length())
		tray_seen = tray_seen or np.carried_tray.visible
		if tray_seen and not np.carried_tray.visible: tray_gone += 1
		if tube_from < 0.0 and np.tube and np.tube.visible: tube_from = np.hand_world("hand_r").distance_to(np.carried_tray.global_position)
		if pp._seat_w < .5: continue
		var n: Vector3 = np.skel.to_global(np.skel.get_bone_global_pose(np.skel.find_bone("pelvis")).origin)
		for bone in ["pelvis", "calf_l", "calf_r"]:
			var b: Vector3 = pp.skel.to_global(pp.skel.get_bone_global_pose(pp.skel.find_bone(bone)).origin)
			nearest = minf(nearest, Vector2(n.x - b.x, n.z - b.z).length())
		if np.vw_arrived and np.vw_goal == "pat":
			var hand: Vector3 = pp.hand_world("hand_r")
			at_arm = minf(at_arm, Vector2(np.position.x - hand.x, np.position.z - hand.z).length())
	print("  %snurse no nearer than %.2f m, %.2f m from his hand, he is pushed %.2f m" % [label, nearest, at_arm, pushed])
	_check(nearest > .45, label + "the nurse stays clear of his body (%.2f m)" % nearest)
	_check(at_arm < 1.0, label + "she gets to his arm (%.2f m)" % at_arm)
	_check(pushed < .15, label + "nobody pushes him off the stool (%.2f m)" % pushed)
	_check(tray_seen and tray_gone == 0, label + "the tray stays in her hand (gone for %d frames)" % tray_gone)
	_check(tube_from >= 0.0 and tube_from < .25, label + "she takes the test tube off the tray (%.2f m from it)" % tube_from)
	view.queue_free()

# The orderly takes the stretcher by its handles and it goes with him: no leap at the start, no spin, hands on the
# handles all the way, and someone standing in the way steps aside.
func _check_stretcher(speed: int) -> void:
	var set_up := _room_with("ward")
	var sim: Sim = set_up[0]
	var p: Dictionary = set_up[1]
	var view: WorldView = set_up[4]
	var label := "stretcher at x%d: " % speed
	var gdt := FRAME * .56 * speed
	var ward: Dictionary = sim.room_by_id(p.room)
	ward.busy = null
	var man: Dictionary = sim.hire("orderly", 0)
	man.merge({"x": 25.0, "y": 18.0, "yaw": -PI / 2, "state": "idle", "path": [], "vs": null}, true)
	p.merge({"x": 21.0, "y": 16.0, "path": []}, true)
	Sim.Transport.request(sim, p, "ward")
	var other: Dictionary = sim.spawnPatient()
	var way: Array = Sim.Transport._handoff_path(sim, p, ward)
	other.merge({"x": float(way[way.size() / 2].x), "y": float(way[way.size() / 2].y), "path": [], "state": "queue"}, true)   # in the way
	view.sync(0.0)
	var fastest := 0.0
	var spin := 0.0
	var off := []
	var beside := INF
	var was = null
	var under_way := false
	var deep := 0
	var t := 0.0
	while p.get("transport") and t < 60.0:
		t += gdt
		sim.S.t += gdt
		Sim.Transport.update_patient(sim, p, gdt)
		Sim.Transport.dispatch(sim)
		Sim.Transport.update_staff(sim, man, gdt)
		if not p.get("transport"): break
		view.sync(gdt)
		var bed: Node3D = view.ambulance_view.stretchers[p.id]
		if was != null:
			var moved: float = (bed.position - was.origin).length()
			fastest = maxf(fastest, moved / gdt)
			spin = maxf(spin, absf(Sim.angd(bed.rotation.y, was.basis.get_euler().y)) / gdt)
			under_way = under_way or (man.state == "stretcher_carry" and moved > .001)
		was = bed.transform
		if not under_way: continue
		var by: CharPuppet = view.puppets[man.id]
		var ride: Dictionary = view.ambulance_view.rides[p.id]
		var handles: Array[Vector3] = view.ambulance_view.handles(ride)
		for i in 2: off.append(by.hand_world(["hand_l", "hand_r"][i]).distance_to(handles[i]))
		deep += int(ride.go.depth() > .12)
		var q: Vector3 = bed.to_local(view.puppets[other.id].position)
		if q.z > -1.3 and q.z < .83: beside = minf(beside, absf(q.x))     # beside the stretcher itself, from end to end
	off.sort()
	var half: float = off[off.size() / 2] if off.size() else INF
	var most: float = off[int(off.size() * .95)] if off.size() else INF
	print("  %s%.1f s, at most %.1f m/s and %.1f rad/s, hands %.2f m off the handles (95%%: %.2f), passes a man at %.2f m" % [label, t, fastest, spin, half, most, beside])
	_check(t < 60.0 and off.size() > 60 / speed, label + "it gets there")
	_check(fastest < 8.0, label + "it does not leap (%.1f m/s)" % fastest)
	_check(spin < 3.6, label + "it does not spin (%.1f rad/s)" % spin)
	_check(half < .12 and most < .22, label + "his hands are on the handles (%.2f m, 95%%: %.2f)" % [half, most])
	_check(beside > .4, label + "a man in the way steps aside (%.2f m)" % beside)
	_check(deep * 40 <= off.size(), label + "it does not go through walls and furniture (%d of %d frames)" % [deep, off.size() / 2])
	view.queue_free()

# At the pharmacy counter the tray is put down and picked up again, never gone or thrown, and the medicine comes off it.
func _check_medicine(speed: int) -> void:
	var set_up := _room_with("pharmacy")
	var sim: Sim = set_up[0]
	var p: Dictionary = set_up[1]
	var view: WorldView = set_up[4]
	var label := "medicine at x%d: " % speed
	var gdt := FRAME * .56 * speed
	p.tT = 6.0; p.t = 6.0
	view.sync(0.0)
	var np: CharPuppet = view.puppets[set_up[2].id]
	var gone := 0
	var seen := false
	var fastest := 0.0
	var was := Vector3.INF
	var from := -1.0
	var gestures := 0
	var clip := ""
	var on_desk := 0
	var after := 0.0
	while after < 1.0:
		if p.state == "enter":
			if sim.move(p, gdt): p.state = "treat"; p.dir = set_up[3].dir
		elif p.state == "treat":
			p.t -= gdt
			if p.t <= 0.0: p.state = "seek"; p.room = null
		else: after += gdt
		view.sync(gdt)
		var tray: Node3D = np.carried_tray
		seen = seen or tray.visible
		if seen and not tray.visible: gone += 1
		if tray.visible and was.is_finite(): fastest = maxf(fastest, tray.global_position.distance_to(was) / gdt)
		was = tray.global_position if tray.visible else Vector3.INF
		if from < 0.0 and np.pill and np.pill.visible: from = np.hand_world("hand_r").distance_to(tray.global_position)
		if tray.visible and tray.global_position.distance_to(np.hand_world("hand_l")) > .15: on_desk += 1
		if np.cur != clip:
			clip = np.cur
			if clip == "PickUp_Table": gestures += 1
	print("  %stray gone for %d frames, at most %.1f m/s, %d frames on the counter; medicine %.2f m from it; %d gestures" % [label, gone, fastest, on_desk, from, gestures])
	_check(gone == 0, label + "the tray does not vanish (%d frames)" % gone)
	_check(fastest < 8.0, label + "the tray is not thrown about (%.1f m/s)" % fastest)
	_check(on_desk * gdt > 2.0, label + "it stands on the counter meanwhile (%.1f s)" % (on_desk * gdt))
	_check(from >= 0.0 and from < .45, label + "the medicine comes off the tray (%.2f m)" % from)
	_check(gestures == 2, label + "she puts it down and picks it up (%d gestures)" % gestures)
	view.queue_free()

# The run clip is cut down to the speed people run at: the foot on the ground stays about where it is.
func _check_run_feet() -> void:
	var sim := _sim()
	var view := _view(sim)
	var e: Dictionary = sim.hire("nurse", 0)
	e.merge({"x": 12.0, "y": 16.45, "yaw": PI / 2, "dir": 0, "path": [{"x": 22.0, "y": 16.45}]}, true)
	view.sync(0.0)
	var p: CharPuppet = view.puppets[e.id]
	var gdt := FRAME * .56
	var was := {}
	var slides := []
	while not e.path.is_empty():
		sim.move(e, gdt, 3.0)
		view.sync(gdt)
		if p.cur != "Jog_Fwd" or e.x < 14.0: continue
		for side in ["l", "r"]:
			var ball: Vector3 = p.skel.to_global(p.skel.get_bone_global_pose(p.skel.find_bone("ball_" + side)).origin)
			var phase := fposmod(p.ap.current_animation_position / p.ap.current_animation_length - (.5 if side == "r" else 0.0), 1.0)
			if was.has(side) and phase > .04 and phase < .19: slides.append((ball - was[side]).slide(Vector3.UP).length() / gdt)   # when the clip has it on the ground
			was[side] = ball
	slides.sort()
	var slide: float = slides[slides.size() / 2] if slides.size() else INF
	print("  running, the foot on the ground slides at %.2f m/s" % slide)
	_check(slide < .8, "a running foot holds the ground (%.2f m/s)" % slide)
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

# Two people meet. Who is a little to one side already passes on that side; one who stands is walked round and what he gives
# way he steps, not slides; between two counters there is just room for both.
func _check_passing(speed: int) -> void:
	for case: Array in [["straight", 0.0, true, false], ["to the left", -.25, true, false], ["to the right", .25, true, false],
			["past one who stands", 0.0, false, false], ["past one who stands, left", -.2, false, false],
			["past one who stands, right", .2, false, false], ["between counters", 0.0, true, true]]:
		var aside: float = case[1]
		var sim := _sim()
		if case[3]:
			for x in range(12, 23):
				for y in [15, 17]: sim.S.items.append({"type": "bin", "x": x, "y": y, "fp": [1, 1]})
		var view := _view(sim)
		var a: Dictionary = sim.spawnPatient()
		a.merge({"x": 13.0, "y": 16.0, "yaw": PI / 2, "dir": 0, "path": [{"x": 21.0, "y": 16.0}]}, true)
		var b: Dictionary = sim.spawnPatient()
		b.merge({"x": 21.0 if case[2] else 17.0, "y": 16.0 + aside, "yaw": -PI / 2, "dir": 2, "path": [{"x": 13.0, "y": 16.0 + aside}] if case[2] else []}, true)
		var gdt := FRAME * .56 * speed
		view.sync(0.0)
		var pa: CharPuppet = view.puppets[a.id]
		var pb: CharPuppet = view.puppets[b.id]
		var least := INF
		var crossed := 0
		var slid := 0.0
		var was := pb.position
		while not a.path.is_empty():
			var left := gdt
			while left > .00001:
				var part := minf(left, .05)
				sim.move(a, part)
				if case[2]: sim.move(b, part)
				left -= part
			view.sync(gdt)
			var gap := pb.position - pa.position
			least = minf(least, Vector2(gap.x, gap.z).length())
			if aside != 0.0 and gap.z * aside < 0.0: crossed += 1
			var gone := pb.position.distance_to(was)
			if not case[2] and pb.cur.begins_with("Idle") and gone > .2 * gdt: slid += gone
			was = pb.position
		print("  x%d %s: %.2f m apart, %.2f m slid" % [speed, case[0], least, slid])
		_check(least >= (.45 if case[3] else .5), "two people pass each other %s, not through each other (%.2f m, x%d)" % [case[0], least, speed])
		_check(crossed == 0, "who is on one side already stays on it: %s (%d frames, x%d)" % [case[0], crossed, speed])
		_check(slid < maxf(.06, WorldView.SEP_SPEED * gdt), "one who gives way takes steps: %s (%.2f m slid, x%d)" % [case[0], slid, speed])
		view.queue_free()

# The body goes exactly as the sim does: it used to take every tile for a place it had run ahead to, and hung back at each.
func _check_even_walk(speed: int) -> void:
	var sim := _sim()
	var who: Dictionary = sim.hire("doctor", 0)
	who.merge({"x": 8.0, "y": 16.0, "yaw": PI / 2, "dir": 0, "state": "idle", "trait": "", "path": sim.path(8, 16, 20, 16)}, true)
	var view := _view(sim)
	var gdt := .56 / 30.0 * speed
	view.sync(0.0)
	var body: CharPuppet = view.puppets[who.id]
	var hung := 0
	var seen := 0
	var lag := 0.0
	while not who.path.is_empty():
		var was := Vector2(body.position.x, who.x)
		_walk_on(sim, [who], gdt)
		view.sync(gdt)
		if who.x < 10.0 or who.x > 17.0: continue
		seen += 1
		hung += int(body.position.x - was.x < (who.x - was.y) * .8)
		lag = maxf(lag, who.x + .5 - body.position.x)
	_check(seen > 20 and hung == 0, "a walker is drawn at the pace he goes at (%d frames of %d much slower, x%d)" % [hung, seen, speed])
	_check(lag < .12, "a walker is drawn where he is (%.2f m behind, x%d)" % [lag, speed])
	view.queue_free()

func _walk_on(sim: Sim, people: Array, gdt: float) -> void:
	var left := gdt
	while left > .00001:
		var part := minf(left, .05)
		for who in people: sim.move(who, part)
		left -= part

# One who walks behind another at the same pace stays behind: he does not set out to overtake at every tile.
func _check_in_line(speed: int) -> void:
	var sim := _sim()
	var two := []
	for i in 2:
		var who: Dictionary = sim.hire("doctor", 0)
		who.merge({"x": 8.0 + i * .75, "y": 16.0, "yaw": PI / 2, "dir": 0, "state": "idle", "trait": "", "path": [{"x": 20.0 + i * 3.0, "y": 16.0}]}, true)
		two.append(who)
	var view := _view(sim)
	var gdt := .56 / 30.0 * speed
	view.sync(0.0)
	var aside := 0.0
	while two[1].x < 19.5:
		_walk_on(sim, two, gdt)
		view.sync(gdt)
		for who in two: aside = maxf(aside, absf(view.puppets[who.id].sep_off.z))
	_check(aside < .06, "two who walk one behind the other do not weave (%.2f m aside, x%d)" % [aside, speed])
	view.queue_free()

# A couple leaves the staff room while somebody else comes in: three in one doorway, none through another.
func _check_doorway(speed: int) -> void:
	var nearest := INF
	for case: Array in [[0.0, -2.4], [0.0, -1.2], [1.2, -1.2], [1.2, -.4], [1.2, 0.0]]:     # the second one leaves, the third one comes: s later
		var sim := _sim()
		sim.S.money = 500000
		_check(sim.buildRoom({"type": "staffroom", "x": 8, "y": 2, "w": 5, "h": 5, "side": 1}) == null, "the staff room is built")
		var people := []
		for i in 3:
			var who: Dictionary = sim.hire(["doctor", "nurse", "orderly"][i], 0)
			var x: float = [9.22, 9.78, 18.0][i]
			who.merge({"portrait": 0, "trait": "", "state": "idle", "x": x, "y": 4.0, "path": sim.path(roundi(x), 4, 18 if i < 2 else 9, 4)}, true)
			people.append(who)
		var start := [2.4, 2.4 + case[0], 2.4 + case[1]]
		var view := _view(sim)
		var gdt := .56 / 30.0 * speed
		view.sync(0.0)
		var least := INF
		var t := 0.0
		while t < 14.0 and not people.all(func(who): return who.path.is_empty()):
			_walk_on(sim, range(3).filter(func(i): return t >= start[i]).map(func(i): return people[i]), gdt)
			t += gdt
			view.sync(gdt)
			for pair in [[0, 1], [0, 2], [1, 2]]: least = minf(least, _apart(view, people[pair[0]], people[pair[1]]))
		_check(t < 14.0, "all three get through the door")
		_check(least > .4, "three in a doorway do not walk through each other (%.2f m, %s, x%d)" % [least, case, speed])
		nearest = minf(nearest, least)
		view.queue_free()
	print("  x%d three in a doorway: %.2f m apart" % [speed, nearest])

func _apart(view: WorldView, a: Dictionary, b: Dictionary) -> float:
	var gap: Vector3 = view.puppets[a.id].position - view.puppets[b.id].position
	return Vector2(gap.x, gap.z).length()

# The scene in the staff room: the two come close, and never into each other, from the first step to the last.
func _check_couple(speed: int) -> void:
	for from: Array in [[1, -1], [-1, 1]]:
		var sim := _sim()
		sim.S.money = 500000
		_check(sim.buildRoom({"type": "staffroom", "x": 8, "y": 2, "w": 5, "h": 5, "side": 1}) == null, "the staff room is built")
		var two := []
		for i in 2:
			var who: Dictionary = sim.hire(["doctor", "nurse"][i], 0)
			who.merge({"portrait": 0, "sex": "mf"[i], "trait": "", "state": "idle", "x": 10.0 + from[i], "y": 4.0, "path": []}, true)
			two.append(who)
		var view := _view(sim)
		var gdt := .56 / 30.0 * speed
		view.sync(0.0)
		_check(Sim.Traits._begin_staffroom_tryst(sim, sim.first_room("staffroom"), two[0], two[1]), "the scene begins")
		var least := INF
		var met := false
		var facing := true
		var t := 0.0
		while sim.S.get("tryst_scene") != null and t < 40.0:
			var left := gdt
			while left > .00001:
				var part := minf(left, .05)
				sim.S.t += part
				for who in two: Sim.Traits.tick_staff_individual(sim, who, part)
				Sim.Traits.tick_romance_and_tryst(sim, part)
				left -= part
			t += gdt
			view.sync(gdt)
			least = minf(least, _apart(view, two[0], two[1]))
			var scene = sim.S.get("tryst_scene")
			if scene == null or scene.phase != "active" or sim.S.t < float(scene.until) - 1.0: continue
			met = met or _apart(view, two[0], two[1]) < .7
			facing = facing and (two[0].dir == 0) == (two[0].x < two[1].x) and two[0].dir != two[1].dir
		_check(met and facing, "the two stand close, face to face (x%d)" % speed)
		_check(least > .45, "the two are never one in the other (%.2f m, x%d)" % [least, speed])
		view.queue_free()

# The front wall has no tile of its own: the way from one place in the hall to another must not lead over the apron outside,
# even where it is the shorter one.
func _check_inside_routes() -> void:
	var sim := _sim()
	var last: int = int(sim.S.h) - 1
	var x: int = int(sim.S.ent.x) + 5
	for y in range(last - 3, last + 1): sim.S.items.append({"type": "bin", "x": x, "y": y, "fp": [1, 1]})   # a row from the front wall inwards
	var view := _view(sim)
	var shut := range(last - 3, last + 1).all(func(y: int) -> bool: return view.nav_blocked(x, y))
	var way: Array[Vector2i] = view.nav_tiles(Vector2i(x - 1, last), Vector2i(x + 1, last))
	_check(shut and not way.is_empty() and not way.any(func(q: Vector2i) -> bool: return q.y > last), "the way inside does not go round by the street (%s)" % [way])
	way = view.nav_tiles(Vector2i(x - 1, last), Vector2i(x - 1, last + 1))
	_check(not way.is_empty(), "the apron can still be walked to")

# A man in the way of a stretcher steps aside when he can see it, not when it comes towards the wall he stands behind.
func _check_way_behind_wall() -> void:
	var set_up := _room_with("ward")
	var man: Dictionary = set_up[2]
	var view: WorldView = set_up[4]
	view.sync(0.0)
	var puppet: CharPuppet = view.puppets[man.id]
	var tried := 0
	for y in range(9, 14):   # the room's left wall is x = 8
		if [7, 6, 5, 9].any(func(x: int) -> bool: return view.nav_blocked(x, y)) or not view.nav_blocked(8, y): continue
		tried += 1
		for case: Array in [[9.5, 7.5, false, "behind the wall"], [7.5, 5.5, true, "in the hall"]]:
			puppet.position = Vector3(case[0], 0, y + .5)
			puppet.sep_off = Vector3.ZERO
			var push := {}
			view._clear_way({"pos": Vector3(case[1], 0, y + .5), "yaw": PI * .5}, [puppet], [false] as Array[bool], push)
			_check(push.has(puppet) == case[2], "a stretcher comes at a man %s: he %s (row %d)" % [case[3], "steps aside" if case[2] else "stays", y])
	_check(tried > 0, "there is a wall to try it at")
