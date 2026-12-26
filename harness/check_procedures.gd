# godot --headless --path . -s res://harness/check_procedures.gd [-- surgery|failure|intake|trips|desk|lab|scanner ...]
# What the staff do with a patient, in metres: the surgeon's hands are at the opening in the sheet, the tube at the vein
# and then in the rack, the line of the scanner on a body and never in the air, the doctor at his desk, the van with those
# it has brought, whoever is carried over from a bed to a stretcher or back goes there without a leap, and stretchers on
# their way through the hospital stay out of walls, furniture and people.
extends SceneTree

const AFTER := 6.0      # s to watch after an operation: until everybody is back in his place

var failures := 0
var game
var sim

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var parts := OS.get_cmdline_user_args()
	if parts.is_empty(): parts = PackedStringArray(["surgery", "failure", "intake", "trips", "desk", "lab", "scanner"])
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.snd_node.on = false
	for i in 4: await process_frame
	var to_bed: bool = Sim.Transport.to_bed      # as the game has it
	for part in parts:
		Sim.Transport.to_bed = to_bed
		match part:
			"surgery":
				_operation("surgery", 0, 1)
				_operation("surgery", 2, 1)
				_operation("neurosurgery", 1, 4)
			"failure":
				for dies in [false, true]: _failed(dies)
			"intake":
				_ambulance(false)
				_ambulance(true)
			"trips":
				_trips(4, false)
				_trips(4, true)
			"desk":
				for type in ["gp", "paygp"]: _desk(type)
			"lab":
				for side in 4: _blood(side)
			"scanner": _scanner()
	Sim.Transport.to_bed = to_bed
	print("PROCEDURES_CHECK: ", "OK" if failures == 0 else "%d errors" % failures)
	quit(0 if failures == 0 else 1)

func _check(condition: bool, description: String) -> void:
	if condition: return
	failures += 1
	printerr("FAIL: ", description)

# ---------- a hospital with one room in it ----------
func _hospital(types: Array) -> void:
	seed(5)
	if game.sim: game.sim.rng.seed = 5
	game.start_level(6, false)
	sim = game.sim
	game.view.audit_all = true      # also what the camera does not see
	sim.S.sandbox = true
	sim.S.money = 900000
	sim.rng.seed = 5
	seed(5)
	sim.S.spawnT = 1e6
	sim.S.mt = {"em": -1, "epi": -1, "vip": -1, "quake": -1}
	sim.S.pats = []
	sim.S.staff = []
	for type in types:
		if not sim.L().rooms.has(type): sim.L().rooms.append(type)

func _build(type: String, side := 0) -> Dictionary:
	var size: Array = sim.drm(type).min
	var w: int = int(size[side % 2]) + 2
	var h: int = int(size[1 - side % 2]) + 2
	for y in range(3, int(sim.S.h) - h - 1):
		for x in range(3, int(sim.S.w) - w - 1):
			var g := {"type": type, "x": x, "y": y, "w": w, "h": h, "side": side}
			if type == "intake": g.y = int(sim.S.h) - h - 1
			if sim.validRoom(g) == null and sim.buildRoom(g) == null:
				return sim.rooms_of(type).filter(func(r): return not r.get("par") and not r.get("bed_parent"))[-1]
	_check(false, type + " can be built")
	return {}

func _staff(room: Dictionary, type: String) -> Dictionary:
	var s: Dictionary = sim.hire(type, 0)
	var spot: Dictionary = sim.spotStaff(room)
	s.merge({"x": float(spot.x), "y": float(spot.y), "room": room.id, "state": "work", "skill": 92, "path": []}, true)
	room.staff = s.id
	if spot.get("pose") == "sit":
		sim.takeSeat(s, spot)
		s.vs.ph = "sat"
	return s

func _patient(room: Dictionary) -> Dictionary:
	var p: Dictionary = sim.spawnPatient()
	var out: Dictionary = sim.doorOut(room)
	p.merge({"dis": "echo", "x": float(out.x), "y": float(out.y), "need": room.type, "state": "seek", "known": true, "health": 90.0, "path": [], "wcDone": true, "vs": null}, true)
	p.erase("vip")
	p.erase("inf")
	return p

func _tick(dt: float) -> void:
	sim.update(dt)
	game.view.sync(dt)
	sim.events = []

static func _hips(puppet: CharPuppet) -> Vector3:
	return puppet.skel.to_global(puppet.skel.get_bone_global_pose(puppet.skel.find_bone("pelvis")).origin)

static func _fingers(puppet: CharPuppet, side: String) -> Vector3:
	var wrist := puppet.hand_world("hand_" + side)
	return wrist + (wrist - puppet.hand_world("lowerarm_" + side)).normalized() * CharPuppet.FINGERS

static func _part(values: Array, share: float) -> float:
	if values.is_empty(): return INF
	values.sort()
	return values[mini(values.size() - 1, int(values.size() * share))]

# how many of these people stand where a stretcher stands
func _in_stretchers(ids: Array) -> int:
	var stand := []
	for ride in game.view.ambulance_view.rides.values():
		if not ride.held: stand.append([ride.pos, Vector3(sin(ride.yaw), 0, cos(ride.yaw))])
	for empty in game.view.ambulance_view.empties(): stand.append([empty.origin, empty.basis.z.normalized()])
	var n := 0
	for id in ids:
		var one = game.view.puppets.get(id)
		if one == null: continue
		for at in stand:
			var on: Vector3 = one.position - at[0]
			var fwd: Vector3 = at[1]
			n += int(absf(on.dot(fwd)) < .95 and absf(on.dot(Vector3(fwd.z, 0, -fwd.x))) < .3)
	return n

# ---------- an operation ----------
func _theatre(type: String, side: int) -> Dictionary:
	_hospital([type, "ward"])
	var ward := _build("ward")
	var room := _build(type, side)
	if room.is_empty(): return {}
	if ward: _staff(ward, "nurse")
	_staff(room, str(sim.drm(type).staff))
	for post in sim.S.rooms:
		if post.get("par") == room.id and post.type != type and sim.D.rooms[post.type].get("staff"): _staff(post, str(sim.D.rooms[post.type].staff))
	return _patient(room)

# It did not help: he gets off the stretcher he was moved on to, or stays on it if he is dead. Before, he was back on the
# table in one frame, on his feet, and the dead man fell to the floor from there.
func _failed(dies: bool) -> void:
	var label := "an operation that fails, he %s: " % ("dies" if dies else "goes home")
	var p := _theatre("surgery", 0)
	if p.is_empty(): return
	sim.L()["failDeath"] = 1.0 if dies else 0.0
	var dt := 1.0 / 30.0
	var t := 0.0
	var after := 0.0
	var leap := 0.0
	var lying := 0
	var team := []
	var in_stretcher := 0
	var was = null
	while t < 60.0 and after < AFTER:
		if p.state == "treat" and p.t < 1.0: p.merge({"cert": -99.0, "known": false}, true)
		_tick(dt)
		t += dt
		var pp = game.view.puppets.get(p.id)
		if pp == null: continue
		var hips := _hips(pp)
		var scene = game.view.bedside.scenes.get(p.id)
		if scene and scene.kind == "op": team = scene.roles.keys()
		if after > 0.0 or p.state in ["leave", "dead"]:
			after += dt
			in_stretcher += _in_stretchers(team)
			leap = maxf(leap, hips.distance_to(was) / dt)
			lying += int(pp.lie_k == 1.0 and absf(pp._lie_h - game.view.bedside.PAD_H) < .01)
		was = hips
	print("  %shis hips move at %.1f m/s at most, %d of %d frames on the stretcher, staff in it for %d" % [label, leap, lying, int(after / dt), in_stretcher])
	_check(after > AFTER - .1 and p.state == ("dead" if dies else "leave"), label + "the operation is over (%s)" % p.state)
	_check(leap < 7.0, label + "he does not leap (%.1f m/s)" % leap)
	_check(in_stretcher < 3, label + "nobody stands in the stretcher (%d frames)" % in_stretcher)
	if dies: _check(lying > after / dt - 6.0, label + "he stays on the stretcher (%d frames)" % lying)

func _operation(type: String, side: int, speed: int) -> void:
	var label := "%s, side %d, x%d: " % [type, side, speed]
	var p := _theatre(type, side)
	if p.is_empty(): return
	var dt := speed / 30.0
	var t := 0.0
	var surgeon = null
	var hands := []
	var team := []
	var leap := 0.0
	var up := 0.0
	var was = null
	var at_work := 0.0
	var laid := false
	var in_stretcher := 0
	var team_ids := []
	var after := 0.0
	while t < 90.0 and after < AFTER:
		if p.state == "treat" and p.t < 1.0: p.merge({"cert": 1.0, "known": true, "health": 100.0}, true)
		sim.L()["failDeath"] = 0.0
		_tick(dt)
		t += dt
		var pp = game.view.puppets.get(p.id)
		if pp == null: continue
		var scene = game.view.bedside.scenes.get(p.id)
		if scene and scene.kind == "op": team_ids = scene.roles.keys()
		if laid and (scene == null or scene.kind != "op" or scene.t > 1.3): in_stretcher += _in_stretchers(team_ids)     # it stands beside the table
		if laid and p.state != "treat": after += dt
		if game.view.bedside.lying.has(p.id) and scene.kind == "op":
			laid = true
			var hips := _hips(pp)
			if was != null: leap = maxf(leap, hips.distance_to(was) / dt)
			was = hips
			surgeon = game.view.puppets.get(scene.lead)
			if scene.t < 0.0 and surgeon and surgeon._post_w > .95:
				at_work += dt
				var field: Vector3 = pp.to_global(Vector3(0, pp._lie_h + .32, game.view.bedside.FIELD))
				hands.append(minf(_fingers(surgeon, "l").distance_to(field), _fingers(surgeon, "r").distance_to(field)))
				var near := 0
				for id in scene.roles:
					var one = game.view.puppets.get(id)
					if one and Vector2(one.position.x - pp.position.x, one.position.z - pp.position.z).length() < 1.6: near += 1
				team.append(near)
			elif scene.t > 0.0:
				up = maxf(up, hips.y)
		elif laid and p.state == "stretcher" and was != null:
			leap = maxf(leap, _hips(pp).distance_to(was) / dt)
			was = null
	var most := _part(team, .5)
	print("  %s%.1f s at work, his hands %.2f m from the opening (90%%: %.2f), %d round the table; carried over at %.1f m/s at most, lifted to %.2f m; staff in the stretcher for %d frames" % [label, at_work, _part(hands, .5), _part(hands, .9), most, leap, up, in_stretcher])
	_check(laid and at_work > 2.0, label + "they operate (%.1f s)" % at_work)
	_check(_part(hands, .9) < .20, label + "the surgeon's hands are at the opening (%.2f m)" % _part(hands, .9))
	_check(most >= 4, label + "the whole team is at the table (%d)" % most)
	_check(leap < 3.5 * maxf(1.0, speed * .6), label + "he is carried over without a leap (%.1f m/s)" % leap)
	_check(in_stretcher < 3, label + "nobody stands in the stretcher (%d frames)" % in_stretcher)

# ---------- off the ambulance ----------
func _ambulance(to_bed: bool) -> void:
	_hospital(["intake", "trauma"])
	Sim.Transport.to_bed = to_bed
	var label := "ambulance, %s: " % ("to the bed" if to_bed else "to the door")
	var room := _build("intake")
	var next := _build("trauma")
	_staff(room, "nurse")
	_staff(next, "doctor")
	var post = sim.room_by_id(room.get("doctor_post"))
	if post: _staff(post, "doctor")
	for i in 2:
		var o: Dictionary = sim.hire("orderly", 0)
		o.merge({"x": float(room.x + 2 + i), "y": float(room.y - 2), "state": "idle", "room": null, "path": []}, true)
	Sim.Expansion.book_ambulance(sim)
	var dt := 1.0 / 30.0
	var t := 0.0
	var alone := 0
	var outside := 0
	var leap := 0.0
	var was := {}
	var said := {}
	var moved := 0
	var backs := 0
	while t < 75.0:
		_tick(dt)
		t += dt
		var lying: Dictionary = game.view.bedside.lying
		for p in sim.S.pats:
			var ride = game.view.ambulance_view.rides.get(p.id)
			if ride and ride.outside and not ride.held and p.state == "stretcher":
				outside += 1
				if not game.view.ambulance_view.van.visible or absf(game.view.ambulance_view.van_x() - ride.pos.x) > 6.0: alone += 1
			if not lying.has(p.id):
				was.erase(p.id)
				continue
			var hips := _hips(game.view.puppets[p.id])
			if was.has(p.id): leap = maxf(leap, hips.distance_to(was[p.id]) / dt)
			else:
				if game.view.bedside.scenes[p.id].kind == "in": moved += 1
				else: backs += 1
			was[p.id] = hips
		for post_of in game.view.bedside.posts.values():
			if post_of.say != null: said[post_of.say] = true
	print("  %s%d frames outside, %d of them without the van; %d carried to a bed, %d back on to a stretcher, at %.1f m/s at most; said: %s" % [label, outside, alone, moved, backs, leap, said.keys()])
	_check(outside > 10 and alone == 0, label + "the van stands by whoever waits in the street (%d of %d frames without it)" % [alone, outside])
	_check(leap < 3.5, label + "nobody leaps from the stretcher to the bed (%.1f m/s)" % leap)
	_check(backs > 0 and said.size() == 3, label + "they count to three")
	if to_bed: _check(moved > 0, label + "he is carried to the bed")

# ---------- stretchers on their way ----------
# Two at a time from any room to any other: into and out of doorways, past beds, round corners.
func _trips(speed: int, to_bed: bool, draw := 5) -> void:
	var label := "trips %d, x%d, %s: " % [draw, speed, "to the bed" if to_bed else "to the door"]
	Sim.Transport.to_bed = to_bed
	var types := ["intake", "trauma", "ward", "icu", "surgery", "gp"]
	_hospital(types)
	var rooms := []
	for type in types:
		var room := _build(type)
		if room.is_empty(): continue
		rooms.append(room)
		_staff(room, str(sim.drm(type).staff))
	for i in 3:
		var o: Dictionary = sim.hire("orderly", 0)
		o.merge({"x": float(rooms[0].x + 2 + i), "y": float(rooms[0].y - 2), "state": "idle", "room": null, "path": []}, true)
	var rng := RandomNumberGenerator.new()
	rng.seed = draw
	var dt := speed / 30.0
	var t := 0.0
	var trips := 0
	var frames := 0
	var bad := 0
	var deepest := 0.0
	while t < 90.0:
		if sim.S.pats.filter(func(q): return q.get("transport")).size() < 2:
			var from: Dictionary = rooms[rng.randi() % rooms.size()]
			var to: Dictionary = rooms[rng.randi() % rooms.size()]
			if from != to:
				var p := _patient(from)
				p.merge({"x": float(from.sp.patient.x), "y": float(from.sp.patient.y), "health": 95.0}, true)
				sim.S.pats = sim.S.pats.filter(func(q): return q == p or q.get("transport"))
				for room in rooms:
					room.queue = []
					if not sim.S.pats.any(func(q): return q.id == room.busy): room.busy = null
				Sim.Transport.request(sim, p, str(to.type))
				trips += 1
		_tick(dt)
		t += dt
		for id in game.view.ambulance_view.rides:
			var ride = game.view.ambulance_view.rides[id]
			var p = sim.pat_by_id(id)
			if p == null or not p.get("transport") or not p.transport.moving or not ride.held: continue
			frames += 1
			var deep: float = ride.go.depth()
			deepest = maxf(deepest, deep)
			bad += int(deep > .12)
	print("  %s%d trips, %d frames on the way, %d of them deeper than .12 m in a wall or a bed, %.2f m at most" % [label, trips, frames, bad, deepest])
	_check(trips > 2 and frames > 300 / speed, label + "stretchers are on their way (%d trips, %d frames)" % [trips, frames])
	_check(bad * 66 <= frames, label + "they do not go through walls and beds (%d of %d frames)" % [bad, frames])

# ---------- at the desk ----------
func _desk(type: String) -> void:
	_hospital([type])
	var room := _build(type)
	if room.is_empty(): return
	var doctor := _staff(room, str(sim.drm(type).staff))
	var p := _patient(room)
	var gaps := []
	var t := 0.0
	while t < 40.0 and p.state in ["seek", "queue", "enter", "treat"]:
		_tick(1.0 / 30.0)
		t += 1.0 / 30.0
		var dp = game.view.puppets.get(doctor.id)
		if p.state != "treat" or dp == null or dp._seat_w < .98: continue
		var at: Vector3 = dp.position
		for item in room.it:
			if not CharPuppet.DESK_EDGE.has(str(item.k)): continue
			var fp: Array = item.get("fp") if item.get("fp") else sim.fpOf(item.k)
			var gap := Vector3(item.x + fp[0] * .5, 0, item.y + fp[1] * .5) - at
			var look := Vector3(sin(dp.rotation.y), 0, cos(dp.rotation.y))
			if gap.dot(look) > .3: gaps.append(gap.dot(look) - float(CharPuppet.DESK_EDGE[str(item.k)]))
	print("  %s: he sits %.2f m from the edge of his desk" % [type, _part(gaps, .5)])
	_check(_part(gaps, .5) < .40, type + ": the doctor sits at his desk (%.2f m from it)" % _part(gaps, .5))

# ---------- a blood test ----------
func _blood(side: int) -> void:
	_hospital(["lab"])
	var label := "lab, side %d: " % side
	var room := _build("lab", side)
	if room.is_empty(): return
	var nurse := _staff(room, "nurse")
	var p := _patient(room)
	var at_vein := []
	var stuck := 0
	var racked := false
	var t := 0.0
	while t < 40.0 and p.state in ["seek", "queue", "enter", "treat"]:
		_tick(1.0 / 60.0)
		t += 1.0 / 60.0
		var np = game.view.puppets.get(nurse.id)
		var pp = game.view.puppets.get(p.id)
		if p.state != "treat" or np == null or pp == null: continue
		var q := CharPuppet.procQ(p)
		var held: bool = np.tube != null and np.tube.visible
		if held and np.tube_fill > .05 and q < .58: at_vein.append(np.tube.global_position.distance_to(pp.vein()))
		if held and q > .76: stuck += 1
		var rack = game.view._racks.get(room.id)
		racked = racked or (rack != null and rack.last == p.id)
	print("  %sthe tube %.3f m from the vein (90%%: %.3f), in the rack: %s, %d frames in her hand after that" % [label, _part(at_vein, .5), _part(at_vein, .9), racked, stuck])
	_check(_part(at_vein, .9) < .06, label + "the tube is at the vein (%.3f m)" % _part(at_vein, .9))
	_check(racked and stuck == 0, label + "it goes into the rack and does not stick to her hand")

# ---------- the scanner ----------
func _scanner() -> void:
	_hospital(["diag"])
	var room := _build("diag")
	if room.is_empty(): return
	_staff(room, str(sim.drm("diag").staff))
	var p := _patient(room)
	var lit := 0
	var in_the_air := 0
	var t := 0.0
	while t < 40.0 and p.state in ["seek", "queue", "enter", "treat"]:
		_tick(1.0 / 30.0)
		t += 1.0 / 30.0
		var pp = game.view.puppets.get(p.id)
		for piv in game.view._scan_lines:
			var line: Decal = game.view._scan_lines[piv]
			if not line.visible or line.emission_energy < .1: continue
			lit += 1
			var body: Vector3 = _hips(pp) if pp else Vector3.INF
			if pp == null or pp.lie_k < .9 or Vector2(line.global_position.x - body.x, line.global_position.z - body.z).length() > 1.0: in_the_air += 1
	print("  scanner: the line is on for %d frames, %d of them with nobody under it" % [lit, in_the_air])
	_check(lit > 15, "scanner: it scans (%d frames)" % lit)
	_check(in_the_air == 0, "scanner: the light falls on a body (%d frames in the air)" % in_the_air)
