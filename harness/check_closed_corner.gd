# Furniture may close off a corner of the hall. Whoever stands on that furniture (a janitor at a plant, an orderly at a
# bin, a patient on a bench) must step back to the side he came from: nobody can return from the closed one.
#   godot --headless --path . -s res://harness/check_closed_corner.gd
extends SceneTree

const STEP := 0.05
const HALL := Vector2i(5, 17)      # in front of the passage
const LEFT := Vector2i(8, 17)      # its two ends, both under furniture
const RIGHT := Vector2i(12, 17)
const INSIDE := Vector2i(10, 17)
const FAR := Vector2i(3, 20)       # litter in the open hall, farther from LEFT than INSIDE is
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_routes()
	_locked_in_already()
	_plan_changes()
	for role in ["handyman", "orderly"]:
		for job in ["water", "bin", "litter"]: _cleaning(role, job)
	_wandering()
	_rooms()
	_played_level()
	await process_frame
	print("CLOSED_CORNER_CHECK: ", "OK" if failures == 0 else "%d errors" % failures)
	quit(0 if failures == 0 else 1)

func _check(condition: bool, description: String) -> void:
	if condition: return
	failures += 1
	printerr("FAIL: ", description)

func _hall(level := 1) -> Sim:
	var sim := Sim.new()
	sim.rng.seed = 51690
	seed(51690)
	sim.load_data()
	sim.newGame(level)
	sim.S.money = 1000000
	sim.S.spawnT = 1e9
	for k in sim.S.mt: sim.S.mt[k] = -1
	return sim

# two labs on level 2 with a passage between them, closed by furniture at both ends
func _passage(left := "plant", right := "bin") -> Sim:
	var sim := _hall()
	for y in [12, 18]:
		_check(sim.buildRoom({"type": "lab", "x": 8, "y": y, "w": 5, "h": 5, "side": 3}) == null, "a lab is built")
	_check(sim.placeItem(left, LEFT.x, LEFT.y, 1) != null and sim.placeItem(right, RIGHT.x, RIGHT.y, 1) != null, "both ends of the passage are taken")
	_check(_route(sim, HALL, INSIDE) == null and sim.walk(INSIDE.x, INSIDE.y), "the passage is closed")
	return sim

func _route(sim: Sim, from: Vector2i, to: Vector2i) -> Variant:
	return sim.path(from.x, from.y, to.x, to.y)

func _way_out(sim: Sim, e: Dictionary) -> bool:
	return sim.path(e.x, e.y, sim.S.ent.x, sim.S.ent.y) != null

func _routes() -> void:
	var sim := _passage()
	var entrance := Vector2i(sim.S.ent.x, sim.S.ent.y)
	for end in [LEFT, RIGHT]:
		_check(_route(sim, HALL, end) != null, "furniture at %s is a legal goal from the hall" % end)
		for x in range(LEFT.x + 1, RIGHT.x):
			_check(_route(sim, end, Vector2i(x, LEFT.y)) == null, "no route from the furniture at %s to the closed tile %d" % [end, x])
		_check(_route(sim, end, entrance) != null, "the way back from %s to the entrance is there" % end)
	for ends in [[LEFT, RIGHT], [RIGHT, LEFT]]:
		var route = _route(sim, ends[0], ends[1])
		_check(route != null and not route.any(func(n): return n.y == LEFT.y and n.x > LEFT.x and n.x < RIGHT.x), "from one end to the other people walk round, not through the passage")
	# a second plant right behind the first one is just as closed
	_check(sim.placeItem("plant", LEFT.x + 1, LEFT.y, 1) != null, "a plant is placed inside")
	_check(_route(sim, LEFT, LEFT + Vector2i(1, 0)) == null, "the plant behind the plant is no goal either")

# Somebody who is behind the furniture anyway keeps moving there as before: the rule is about getting in.
func _locked_in_already() -> void:
	var sim := _passage()
	_check(sim.placeItem("plant", INSIDE.x, INSIDE.y, 1) != null, "a plant is placed inside")
	_check(_route(sim, INSIDE, INSIDE + Vector2i(1, 0)) != null and _route(sim, INSIDE + Vector2i(1, 0), INSIDE) != null, "inside the passage one may walk from tile to tile")

# The answer follows the plan: the passage opens when one end is cleared and closes again.
func _plan_changes() -> void:
	var sim := _passage()
	_check(_route(sim, LEFT, INSIDE) == null, "closed")
	var bin: Dictionary = sim.S.items.pop_back()
	sim.invBlk()
	_check(_route(sim, LEFT, INSIDE) != null and _route(sim, HALL, INSIDE) != null, "open after the bin is taken away")
	sim.S.items.append(bin)
	sim.invBlk()
	_check(_route(sim, LEFT, INSIDE) == null, "closed again")

# The job on the furniture is done, the litter behind it is left alone, and the litter in the open hall is not forgotten.
func _cleaning(role: String, job: String) -> void:
	var label := "%s, %s" % [role, job]
	var sim := _passage("bin" if job == "bin" else "plant", "plant" if job == "bin" else "bin")
	var item: Dictionary = sim.S.items[0]
	var here := {"x": float(LEFT.x), "y": float(LEFT.y), "v": 0}
	var far := {"x": float(FAR.x), "y": float(FAR.y), "v": 0}
	match job:
		"water": item.water = 0.0
		"bin": item.fill = 100.0
		"litter": sim.S.litter.append(here)
	sim.S.litter.append({"x": float(INSIDE.x), "y": float(INSIDE.y), "v": 0})
	sim.S.litter.append(far)
	var worker: Dictionary = sim.hire(role, 0)
	worker.x = float(HALL.x); worker.y = float(HALL.y)
	var lost := false
	for i in roundi(90.0 / STEP):
		sim.update(STEP)
		lost = lost or not _way_out(sim, worker)
	_check(not lost, label + ": never gets where there is no way to the entrance (ends at %.1f, %.1f)" % [worker.x, worker.y])
	match job:
		"water": _check(item.water > 50.0, label + ": the plant is watered")
		"bin": _check(item.fill < 50.0, label + ": the bin is emptied")
		"litter": _check(not sim.litter_has(here), label + ": the litter under the plant is gone")
	_check(not sim.litter_has(far), label + ": the litter in the open hall is cleaned as well")

# Idle staff and patients who wait for a room pick random tiles of the hall, also right after getting up.
func _wandering() -> void:
	var sim := _passage("bench", "bench")
	for e in [sim.hire("handyman", 0), sim.hire("orderly", 0), sim.spawnPatient()]:
		e.x = float(LEFT.x); e.y = float(LEFT.y)
		for x in range(LEFT.x + 2, RIGHT.x):
			_check(not sim.goTo(e, x, LEFT.y), "nobody gets up from the bench to tile %d behind it" % x)
		_check(sim.goTo(e, HALL.x, HALL.y), "everybody gets up from the bench to the hall")

# Every spot of every room can still be left, also the beds and chairs people sit on.
func _rooms() -> void:
	var seen := 0
	for type in _hall().D.rooms:
		for side in 4:
			var sim := _hall(11)
			var smallest: Array = sim.drm(type).min
			var plan := {"type": type, "x": 6, "y": 6, "w": int(smallest[0]) + 2, "h": int(smallest[1]) + 2, "side": side}
			if sim.buildRoom(plan) != null: continue
			seen += 1
			for room in sim.S.rooms: _free_spots(sim, room, "%s, side %d" % [type, side])
	_check(seen > 40, "most rooms fit (%d)" % seen)

func _free_spots(sim: Sim, room: Dictionary, label: String) -> void:
	var out := sim.doorOut(room)
	sim.roomLay(room)
	for name in room.sp:
		var spot: Dictionary = room.sp[name]
		if sim.path(out.x, out.y, spot.x, spot.y) == null: continue
		_check(sim.path(spot.x, spot.y, out.x, out.y) != null, "%s: from the spot «%s» back to the door" % [label, name])
		for other in room.sp:
			var next: Dictionary = room.sp[other]
			if sim.path(out.x, out.y, next.x, next.y) == null: continue
			_check(sim.path(spot.x, spot.y, next.x, next.y) != null, "%s: from «%s» to «%s»" % [label, name, other])

# A hospital that AutoPlayer has built and furnished. With this seed the janitor used to step from one plant to another
# closed off behind it on day 58 and stayed there for 42 days.
func _played_level() -> void:
	var sim := Sim.new()
	seed(1007)
	sim.rng.seed = 1307628
	sim.load_data()
	sim.newGame(0)
	LevelMissions.enable(sim)
	var ap := AutoPlayer.new(sim)
	var n := 0
	var locked := {}
	while sim.S.day < 61 and not sim.S.won and not sim.S.lost:
		sim.speed = 4
		sim.step(STEP / 4.0)
		n += 1
		if n % 120 == 0: ap.tick()
		if n % 40 == 0:
			for s in sim.S.staff:
				if not locked.has(s.id) and not _way_out(sim, s): locked[s.id] = "%s at %.1f, %.1f on day %d" % [s.type, s.x, s.y, sim.S.day]
	_check(sim.S.day == 61, "the level is played to day 61")
	_check(locked.is_empty(), "nobody of the staff locks himself in: %s" % [locked.values()])
	# the rule itself: one step off a piece of furniture leads only to tiles that have a way to the entrance
	var steps := 0
	var wrong := []
	for k in sim.blk():
		var tile := Vector2i(int(k) % int(sim.S.w), int(k) / int(sim.S.w))
		if sim.path(sim.S.ent.x, sim.S.ent.y, tile.x, tile.y) == null: continue
		for d in sim.DIRS:
			var next: Vector2i = tile + Vector2i(d[0], d[1])
			if not sim.walk(next.x, next.y) or sim.path(tile.x, tile.y, next.x, next.y) == null: continue
			steps += 1
			if sim.path(next.x, next.y, sim.S.ent.x, sim.S.ent.y) == null: wrong.append([tile, next])
	_check(steps > 30, "there is furniture to step off (%d)" % steps)
	_check(wrong.is_empty(), "no step off the furniture leads to a closed corner %s" % [wrong])
