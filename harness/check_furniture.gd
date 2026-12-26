# godot --headless --path . -s res://harness/check_furniture.gd
# People and furniture, in metres, against the models themselves and not their tiles: whoever sits is on his chair and
# not in front of it or in its back, also while he sits down and gets up; whoever walks does not go through a table.
extends "res://harness/check_procedures.gd"

const BACK := {"pelvis": .12, "spine_02": .11, "spine_03": .12}                 # bone -> half the depth of the body there
const WALKER := {"pelvis": .10, "spine_03": .10, "calf_l": .05, "calf_r": .05}

var rests := {}      # kind of chair -> its back rest: front, rear, top, half its width
var tables := []     # [kind, room, box]

func _run() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.snd_node.on = false
	for i in 4: await process_frame
	_offices()
	print("FURNITURE_CHECK: ", "OK" if failures == 0 else "%d errors" % failures)
	quit(0 if failures == 0 else 1)

func _offices() -> void:
	_hospital(["gp", "psych", "reception"])
	sim.rng.seed = 7
	seed(7)
	var rooms := []
	var x := 2
	for type in [["gp", 0], ["psych", 0], ["reception", 2]]:
		var size: Array = sim.drm(type[0]).min
		var g := {"type": type[0], "x": x, "y": 3, "w": int(size[0]) + 2, "h": int(size[1]) + 2, "side": type[1]}
		_check(sim.buildRoom(g) == null, type[0] + " can be built")
		x += int(g.w) + 2
		rooms.append(sim.rooms_of(type[0])[-1])
		_staff(rooms[-1], str(sim.D.rooms[type[0]].staff))
	_tick(.03)
	_measure()
	_check(not tables.is_empty(), "there are tables to look at")
	var t := 0.0
	var next := 0.0
	var turn := 0
	var sat := {}            # who sits -> frames
	var off_chair := 0.0     # the farthest from the middle of his chair
	var off_who := ""
	var in_back := 0.0
	var back_who := ""
	var rose := {}
	var walked := 0
	var through := 0
	var through_who := ""
	while t < 56.0:
		if t >= next:
			next = t + 1.5
			turn += 1
			var r: Dictionary = rooms[turn % rooms.size()]
			if r.queue.size() < 3 and sim.S.pats.size() < 14: _patient(r)
		if absf(t - 8.0) < .04 or absf(t - 30.0) < .04:      # they go for a break: up from the desk, away and back
			for s in sim.S.staff: s.fat = 97.5
		_tick(2.0 / 30.0)
		t += 2.0 / 30.0
		for id in game.view.puppets:
			var pup: CharPuppet = game.view.puppets[id]
			var e = sim.staff_by_id(id)
			var who = e if e else sim.pat_by_id(id)
			if who == null or not pup.visible or pup.lie_k > .05: continue
			var name: String = "%s in %s" % [e.type if e else "patient", str(who.get("state"))]
			if who.get("vs") and pup._seat_w > .02:
				var chair := _chair(who.vs.sp)
				if chair == null: continue
				var yaw: float = CharPuppet.dir_yaw(who.vs.sp.get("dir"))
				var f := Vector3(sin(yaw), 0, cos(yaw))
				var rest := _rest(chair, f)
				if who.vs.ph == "up": rose[id] = true
				for part in BACK:
					var q := _bone(pup, part) - chair.global_position
					if q.y < .55 or q.y > rest.top or absf(q.dot(Vector3(f.z, 0, -f.x))) > rest.half: continue
					var deep: float = rest.front - (q.dot(f) - BACK[part])
					if q.dot(f) + BACK[part] > rest.rear and deep > in_back:
						in_back = deep
						back_who = "%s, %s, %s %.2f s" % [name, part, who.vs.ph, who.vs.t]
				if pup._seat_w >= 1.0 and who.vs.ph == "sat":
					sat[str(e.type) if e else "patient"] = sat.get(str(e.type) if e else "patient", 0) + 1
					var q := (_hips(pup) - chair.global_position) * Vector3(1, 0, 1)
					if q.length() > off_chair:
						off_chair = q.length()
						off_who = name
			elif pup._seat_w <= .02:
				walked += 1
				for part in WALKER:
					var q := _bone(pup, part)
					for one in tables:
						if not one[2].has_point(q): continue
						var box: AABB = one[2]
						var deep := minf(minf(q.x - box.position.x, box.end.x - q.x), minf(q.z - box.position.z, box.end.z - q.z)) + float(WALKER[part])
						if deep > .10:
							through += 1
							through_who = "%s, %s in the %s of %s at %.1f s" % [name, part, one[0], one[1], t]
	print("  on chairs: %s frames, %.2f m from the middle at most (%s), %.2f m in a back rest at most (%s); %d got up" % [sat, off_chair, off_who, in_back, back_who, rose.size()])
	print("  on foot: %d looks, %d of them in a table %s" % [walked, through, through_who])
	for who in ["doctor", "patient"]: _check(sat.get(who, 0) > 30, "a %s sits for a while" % who)
	_check(rose.size() >= 4, "some get up again (%d)" % rose.size())
	_check(off_chair < .12, "everybody sits in the middle of his chair (%.2f m, %s)" % [off_chair, off_who])
	_check(in_back < .05, "nobody is in the back of a chair (%.2f m, %s)" % [in_back, back_who])
	_check(through <= 2, "nobody walks through a table (%d frames, %s)" % [through, through_who])

static func _bone(pup: CharPuppet, bone: String) -> Vector3:
	return pup.skel.to_global(pup.skel.get_bone_global_pose(pup.skel.find_bone(bone)).origin)

func _chair(spot) -> Node3D:
	for rid in game.view.wb.items_nodes:
		for it in game.view.wb.items_nodes[rid]:
			if str(it.t.get("k", "")) in WorldBuild.CHAIRS and int(it.t.x) == int(spot.x) and int(it.t.y) == int(spot.y): return it.piv
	return null

func _rest(chair: Node3D, f: Vector3) -> Dictionary:
	var body: MeshInstance3D = chair.get_child(0)
	if rests.has(body.mesh): return rests[body.mesh]
	var side := Vector3(f.z, 0, -f.x)
	var out := {"front": -9.0, "rear": 9.0, "top": 0.0, "half": 0.0}
	for s in body.mesh.get_surface_count():
		for v: Vector3 in body.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
			var w := body.global_transform * v - chair.global_position
			if w.y < .62 or w.dot(f) > .02 or absf(w.dot(side)) > .16 and w.y < .8: continue      # the seat and the arm rests
			out.front = maxf(out.front, w.dot(f))
			out.rear = minf(out.rear, w.dot(f))
			out.top = maxf(out.top, w.y)
			out.half = maxf(out.half, absf(w.dot(side)))
	_check(out.top > 0.0, "the chair has a back")
	rests[body.mesh] = out
	return out

# The boxes of the tables where the models stand.
func _measure() -> void:
	for rid in game.view.wb.items_nodes:
		for it in game.view.wb.items_nodes[rid]:
			var k: String = str(it.t.get("k", ""))
			if not k in ["desk", "recdesk", "chiefdesk", "readdesk", "table"]: continue
			var stand := Node3D.new()
			root.add_child(stand)
			stand.global_transform = it.piv.global_transform
			var model: Node3D = WorldBuild.prefab(k)
			model.position = Vector3(-1.0, 0, -.5)      # they are all 2 x 1 (WorldBuild.NF2)
			stand.add_child(model)
			for m: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
				if m.mesh: tables.append([k, str(sim.room_by_id(rid).type), m.global_transform * m.get_aabb()])
			stand.queue_free()
