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
