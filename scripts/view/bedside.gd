extends RefCounted
# People round somebody who lies. At an operation the team stood wherever its posts are, a metre or two from the table, and
# the patient got up afterwards by himself. Now each has a place at the table and something to do there; and he is moved
# between a bed and a stretcher by those present, on "one, two, three".
# View only: it reads the sim and tells the figures where to stand and what their hands hold (CharPuppet: `posts`), and
# where the patient lies meanwhile (`lying`).

const Ride = preload("res://scripts/view/stretcher_ride.gd")
const Expansion = preload("res://scripts/sim/hospital_expansion.gd")

# The move, s: the stretcher rolls up, hands on the sheet, the count, up, across, down, hands off.
const ROLL := [.45, 1.25]
const HOLD := 1.5
const COUNT := [1.6, 1.95, 2.3]
const ACROSS := 2.45
const OVER := 3.1
const DOWN := 3.3
const LET_GO := 3.4
const END := 3.8
const RISE := .13           # m he is lifted
const WORDS := ["Раз…", "Раз, два…", "Раз, два, три!"]

const BED_H := .61          # mattress and pad of a stretcher, as CharPuppet lays him on them
const PAD_H := .79
const BY := .72             # m from the middle of a bed to whoever stands beside it
const CLOSE := .60          # who works on him with his hands
const OUTER := .54          # and from the middle of a stretcher
const FOOT := 1.38          # to whoever stands at the feet
const PARK := [2.15, 1.95, 1.75]     # m from the middle of the table along it to the stretcher that waits there

var view
var scenes := {}            # patient id -> scene
var posts := {}             # staff id -> {pos, look, l, r, w, lean, say, tool}
var lying := {}             # patient id -> {pos, h, yaw, sheet}
var cloths := {}            # patient id -> the draw sheet under him, a piece to each side

func clear() -> void:
	scenes.clear(); posts.clear(); lying.clear(); _aside.clear()
	for id in cloths.keys(): _drop_cloth(id)

func _drop_cloth(id) -> void:
	if not cloths.has(id): return
	for mi in cloths[id]: mi.queue_free()
	cloths.erase(id)

# the stretcher of this patient is here already although the sim has none for him yet
func keeps(id, state: String) -> bool:
	if not scenes.has(id) or not scenes[id].has("ride"): return false
	return scenes[id].kind == "off" if state != "treat" else scenes[id].kind in ["op", "out"]

func sync(sim, gdt: float) -> void:
	posts.clear()
	lying.clear()
	var current := {}
	for p in sim.S.pats:
		var kind := _kind(sim, p)
		if kind == "": continue
		current[p.id] = true
		var s = scenes.get(p.id)
		if s == null or s.kind != kind or s.place != p.get("room"):
			match kind:
				"op": s = _start_op(sim, p)
				"out": s = _start_out(sim, p)
				"off": s.off = float(s.get("off", 0.0))
				_: s = _start_in(sim, p)
			s.kind = kind
			s.place = p.get("room")
			scenes[p.id] = s
		if not s.has("bed"): continue
		match kind:
			"op": _operate(sim, p, s, gdt)
			"out": _to_stretcher(sim, p, s, gdt)
			"off": _get_off(sim, p, s, gdt)
			_: _bring_in(sim, p, s)
	for id in scenes.keys():
		if current.has(id): continue
		scenes.erase(id)
		_drop_cloth(id)
	_stand_aside(sim)

func _kind(sim, p: Dictionary) -> String:
	if p.state == "treat" and p.get("room") != null:
		var room = sim.room_by_id(p.room)
		if room and Sim.Theatre.is_operating(room.type): return "op"
		# whoever came on a stretcher goes on by one: he does not have to get up for it (Expansion.finish_triage)
		if room and room.type in ["intake", "icu"] and p.get("stretcher_case") \
				and (p.vs.ph == "up" if p.get("vs") else scenes.has(p.id) and scenes[p.id].get("kind") == "out"): return "out"
	elif p.state == "stretcher" and p.get("transport") and p.transport.get("slot") != null and p.transport.moving: return "in"
	elif p.state not in ["stretcher", "dead"] and not p.get("transport") and scenes.has(p.id) and scenes[p.id].has("ride") \
			and scenes[p.id].ride.get("on", false) and float(scenes[p.id].get("off", 0.0)) < OFF: return "off"
	return ""

# A stretcher beside a bed may stand where one of the staff has his place: he waits next to it until it has gone.
var _aside := {}            # staff id -> where
func _stand_aside(sim) -> void:
	var waits := {}
	var stand := []             # where one stands or passes: [middle, along it, taken away]
	for ride in view.ambulance_view.rides.values(): stand.append([ride.pos, Ride.ahead(ride.yaw), ride.held])
	for empty in view.ambulance_view.empties(): stand.append([empty.origin, empty.basis.z.normalized(), false])
	for one in stand:
		var room = sim.roomAt(floori(one[0].x), floori(one[0].z))
		if room == null: continue
		var team := _staff_of(sim, room)
		if Sim.Theatre.is_operating(room.type):
			for post in Sim.Theatre.posts(sim, room):
				var e = sim.staff_by_id(post.staff)
				if _works(e): team.append(e)
		var fwd: Vector3 = one[1]
		var side := Vector3(fwd.z, 0, -fwd.x)
		for e in team:
			if posts.has(e.id) or one[2] and not _aside.has(e.id): continue
			var home: Vector3 = Vector3(float(e.x) + .5, 0, float(e.y) + .5) - one[0]
			if absf(home.dot(fwd)) > 1.25 or absf(home.dot(side)) > .55: continue
			var spot = _aside.get(e.id)
			if spot == null: spot = _beside_it(sim, room, one[0], fwd, side, home, view.puppets.get(e.id))
			if spot == null: continue
			waits[e.id] = spot
			posts[e.id] = {"pos": spot, "look": one[0], "w": 0.0, "lean": 0.0, "say": null, "tool": "", "l": Vector3.INF, "r": Vector3.INF}
	_aside = waits

func _beside_it(sim, room, at: Vector3, fwd: Vector3, side: Vector3, home: Vector3, puppet) -> Variant:
	var here: Vector3 = puppet.position - at if puppet else home
	var near := signf(here.dot(side)) if here.dot(side) != 0.0 else 1.0
	for along: float in [clampf(here.dot(fwd), -.8, .8), -.4, .4, -.8, .8, 0.0]:
		for across: float in [.62 * near, -.62 * near]:
			var pos := at + fwd * along + side * across
			if not _free(sim, pos, room) or _aside.values().any(func(q): return q.distance_to(pos) < .5): continue
			return pos
	for end: float in [1.45, -1.45]:
		if _free(sim, at + fwd * end, room): return at + fwd * end
	return null

# ---------- places ----------
# across: to the side where the stretcher comes; along: towards his feet
static func _at(s: Dictionary, across: float, along: float) -> Vector3:
	return s.bed.C + s.bed.side * across + Ride.ahead(s.bed.yaw) * along

func _free(sim, pos: Vector3, room) -> bool:
	for off: Vector3 in [Vector3.ZERO, Vector3(.17, 0, 0), Vector3(-.17, 0, 0), Vector3(0, 0, .17), Vector3(0, 0, -.17)]:
		var t := CharPuppet._tile_at(pos + off)
		if view.nav_blocked(t.x, t.y): return false
	var tile := CharPuppet._tile_at(pos)
	var there = sim.roomAt(tile.x, tile.y)
	return there != null and is_same(there, sim.roomAt(int(room.x) + 1, int(room.y) + 1))

# the first of these places that is free and not next to somebody else's
func _choose(sim, s: Dictionary, room, wanted: Array, taken: Array) -> Variant:
	for w: Vector2 in wanted:
		var pos := _at(s, w.x, w.y)
		if taken.any(func(q): return q.distance_to(pos) < .5) or not _free(sim, pos, room): continue
		taken.append(pos)
		return w
	return null

# Who holds him from where: everybody stays on his own side and in the same order, from the head to the feet. On the side
# of the stretcher they stand behind it.
func _lifters(sim, s: Dictionary, room, team: Array, taken: Array) -> Dictionary:
	var out := {}
	var all := []
	for e in team:
		var puppet = view.puppets.get(e.id)
		var from: Vector3 = puppet.position if puppet else Vector3(float(e.x) + .5, 0, float(e.y) + .5)
		all.append([(from - s.bed.C).dot(Ride.ahead(s.bed.yaw)), (from - s.bed.C).dot(s.bed.side), e.id])
	all.sort()
	var beyond := [Vector2(-BY, -.35), Vector2(-BY, .2), Vector2(-BY, .7)]
	var outer := []
	for along: float in [-.35, .2, .7, 1.2]: outer.append(Vector2(_dock(s) + OUTER, along))
	var one_side := not all.any(func(w): return w[1] < 0.0)
	for w in all:
		var spots: Array = beyond + outer if w[1] < 0.0 else outer + beyond
		# somebody has to be on the far side if there is floor there
		if one_side and w == all[0] and all.size() > 1: spots = beyond + outer
		var spot = _choose(sim, s, room, spots, taken)
		if spot != null: out[w[2]] = spot
	return out

static func _dock(s: Dictionary) -> float:
	return (s.bed.dock - s.bed.C).dot(s.bed.side)

static func _works(e) -> bool:
	return e != null and e.state == "work" and not e.get("vs")

# ---------- an operation ----------
func _start_op(sim, p: Dictionary) -> Dictionary:
	var room = sim.room_by_id(p.room)
	var bed: Dictionary = view.ambulance_view.bed_of(sim, view, room)
	if bed.is_empty(): return {}
	var s := {"bed": bed, "t": -1.0, "rate": 1.0, "on": false, "age": -1.0, "work": {}, "lift": {}, "roles": {}, "foot": null, "lead": null, "park": 0.0}
	var lead = sim.treatment_staff(room)
	var team := {"surgeon": lead}
	for post in Sim.Theatre.posts(sim, room): team[post.type] = sim.staff_by_id(post.staff)
	# The stretcher waits beyond the feet, in the lane beside the table, if there is floor for it; else it comes when needed.
	var ride: Dictionary = view.ambulance_view.new_ride(view)
	ride.go.yaw = bed.yaw + PI
	for along: float in PARK:
		ride.go.pos = _at(s, _dock(s), along)
		if ride.go.depth() > .03: continue
		s.park = along
		break
	s.ride = ride
	var taken: Array = []
	# most tables stand along a wall: the surgeon at the side, the nurse with the instruments and the other doctor to his
	# left and right; opposite each other where both sides are free
	var wanted := {
		"surgeon": [Vector2(-BY, -.12), Vector2(BY, -.12)],
		"theatre_doctor": [Vector2(BY, -.12), Vector2(BY, .40), Vector2(-BY, .40)],
		"theatre_nurse": [Vector2(BY, -.64), Vector2(BY, .40), Vector2(-BY, -.64), Vector2(-BY, .40)],
		"theatre_assistant": [Vector2(0, FOOT), Vector2(-BY, .92), Vector2(BY, .92)]}
	for role in wanted:
		var e = team.get(role)
		if e == null: continue
		s.roles[e.id] = role
		var spot = _choose(sim, s, room, wanted[role], taken)
		if spot == null: continue
		s.work[e.id] = spot
		if role == "theatre_assistant" and spot.x == 0.0: s.foot = e.id
	s.lead = lead.id if lead else null
	return s

func _operate(sim, p: Dictionary, s: Dictionary, gdt: float) -> void:
	var puppet = view.puppets.get(p.id)
	var ph: String = p.vs.ph if p.get("vs") else "up"
	var down: float = puppet.lie_k if puppet != null else 0.0
	if not s.on: s.on = ph == "up" or (ph == "sat" and (float(p.vs.t) > 3.0 or down > .4))
	if not s.on: return
	if s.age < 0.0 and (ph == "up" or float(p.vs.t) > 3.0 or down > .99): s.age = 0.0
	if s.age < 0.0:
		_team_at_work(sim, s)
		return
	if ph != "up": view.set_room_k(p.room, 1.0, false)
	_to_stretcher(sim, p, s, gdt)

# The stretcher beside the bed he lies on, and over to it once he is to get up.
func _to_stretcher(sim, p: Dictionary, s: Dictionary, gdt: float) -> void:
	if not p.get("vs") or p.vs.ph == "up":
		if s.t < 0.0:
			s.t = 0.0
			var rest: float = CharPuppet.SEAT_T.lie - (float(p.vs.t) if p.get("vs") else CharPuppet.SEAT_T.lie) + float(p.t) / 2.2
			s.rate = maxf(1.0, END / maxf(1.0, rest - .1))
			var team := []
			for id in s.roles:
				if id != s.foot and _works(sim.staff_by_id(id)): team.append(sim.staff_by_id(id))
			s.lift = _lifters(sim, s, sim.room_by_id(p.room), team, [])
		else: s.t += gdt * s.rate
	s.age += gdt
	var ride: Dictionary = s.ride
	var rolled := CharPuppet.ease01((s.t - ROLL[0]) / (ROLL[1] - ROLL[0]))
	ride.pos = _at(s, _dock(s), lerpf(s.park, 0.0, rolled))
	ride.lie = s.bed.yaw
	ride.yaw = s.bed.yaw + PI
	ride.dock = true
	ride.dead = false
	ride.on = s.t >= OVER
	ride.outside = false
	ride.go.pos = ride.pos
	ride.go.yaw = ride.yaw
	if s.park > 0.0 or s.t > ROLL[1] - .4:
		ride.grow = clampf((s.age if s.park > 0.0 else s.t - ROLL[1] + .4) / .3, .01, 1.0)
		view.ambulance_view.rides[p.id] = ride
	if s.t < 0.0:
		lying[p.id] = {"pos": s.bed.C, "h": BED_H, "yaw": s.bed.yaw, "sheet": CharPuppet.ease01(s.age / .8)}
		_team_at_work(sim, s)
	else: _move_over(sim, p, s, s.bed.C, view.ambulance_view.lying_at(ride), BED_H, PAD_H, s.foot)

# The operation did not help: he was to be taken to a bed, and goes home instead. He gets off the stretcher on its free side.
const OFF := 1.9            # s
func _get_off(sim, p: Dictionary, s: Dictionary, gdt: float) -> void:
	s.off += gdt
	if s.off >= OFF: return
	var on: Vector3 = view.ambulance_view.lying_at(s.ride)
	view.ambulance_view.rides[p.id] = s.ride
	lying[p.id] = {"pos": on, "h": PAD_H, "yaw": s.ride.lie, "sheet": 0.0, "side": s.bed.side, "up": s.off / OFF}

func _start_out(sim, p: Dictionary) -> Dictionary:
	var room = sim.room_by_id(p.room)
	var bed: Dictionary = view.ambulance_view.bed_of(sim, view, room)
	if bed.is_empty(): return {}
	var s := {"bed": bed, "t": -1.0, "rate": 1.0, "age": 0.0, "lift": {}, "roles": {}, "foot": null, "lead": null, "park": 0.0, "ride": view.ambulance_view.new_ride(view)}
	for e in _staff_of(sim, room):
		s.roles[e.id] = "lift"
		if s.foot == null: s.foot = e.id
		s.lead = e.id
	return s

static func _staff_of(sim, room: Dictionary) -> Array:
	var team := []
	for post in [room, sim.room_by_id(room.get("par")), sim.room_by_id(room.get("bed_parent")), sim.room_by_id(room.get("doctor_post"))]:
		var e = sim.staff_by_id(post.staff) if post and post.get("staff") != null else null
		if _works(e) and not team.has(e): team.append(e)
	return team

func _team_at_work(sim, s: Dictionary) -> void:
	var fwd := Ride.ahead(s.bed.yaw)
	var field: Vector3 = _at(s, 0.0, FIELD) + Vector3(0, .92, 0)
	var t := float(sim.S.t)
	# every few seconds the nurse hands him the next instrument
	var beat := fmod(t, 5.0)
	var hand_over := CharPuppet.ease01(beat / .5) * (1.0 - CharPuppet.ease01((beat - .95) / .5))
	var nurse = null
	var surgeon = null
	for id in s.work:
		if s.roles[id] == "theatre_nurse": nurse = s.work[id]
		if s.roles[id] == "surgeon": surgeon = s.work[id]
	var meet := Vector3.INF
	if nurse != null and surgeon != null:
		meet = _at(s, (nurse.x + surgeon.x) * .29, (nurse.y + surgeon.y) * .5) + Vector3(0, 1.10, 0)
	for id in s.work:
		if not _works(sim.staff_by_id(id)): continue
		var w: Vector2 = s.work[id]
		var pos := _at(s, w.x, w.y)
		var own: Vector3 = s.bed.side * signf(w.x)          # from the table to him
		if absf(w.x) < .1: own = fwd
		if absf(w.x) >= .1 and s.roles[id] in ["surgeon", "theatre_doctor"] and view.puppets.has(id):
			pos -= own * (BY - CLOSE) * view.puppets[id]._post_w      # right up to the table, once he is there
		var facing := -own
		var left := Vector3(facing.z, 0, -facing.x)         # his left hand
		var post := {"pos": pos, "look": field, "w": 1.0, "lean": .24, "say": null, "tool": "", "l": Vector3.INF, "r": Vector3.INF}
		var role: String = s.roles[id]
		if s.age < .5 and role != "theatre_assistant": post.w = 0.0       # the sheet first
		match role:
			"surgeon":
				post.r = field + own * .05 - left * .035 + Vector3(.022 * sin(t * 2.3), .035 + .012 * sin(t * 3.7), .022 * cos(t * 1.7))
				post.l = field + own * .11 + left * .10 + Vector3(0, .015, 0)
				if meet != Vector3.INF: post.r = post.r.lerp(meet, hand_over)
				post.tool = "scalpel"
			"theatre_doctor":
				# holds the edge of the opening
				var near: Vector3 = field + own * .13 + fwd * clampf(w.y - FIELD, -.10, .16)
				post.r = near - left * .07 + Vector3(0, .02 + .006 * sin(t * 1.3), 0)
				post.l = near + left * .07 + Vector3(0, .02, 0)
			"theatre_nurse":
				var rest := pos + facing * .30 - left * .10 + Vector3(0, 1.0, 0)
				post.r = rest.lerp(meet, hand_over) if meet != Vector3.INF else rest
				post.lean = .10
				post.tool = "tray"
			_:
				post.lean = 0.0
				post.w = 0.0
				post.tool = "clip"
		posts[id] = post

# ---------- the sheet over him ----------
# along him: m from the hips to the feet, height over the mattress of the sheet in the middle
const SHAPE := [[-.30, .245], [-.18, .27], [-.02, .27], [.12, .27], [.30, .275], [.50, .265], [.68, .255], [.80, .28], [.87, .30], [.93, .24], [.96, .12]]
const HALF := .49
const FIELD := -.02                    # where they operate, m along him
const WINDOW := [-.13, .09, .10]      # along from, till and half the width of the opening in the sheet
static var _drape_mesh: ArrayMesh

# the sheet over a dead man on a stretcher, his face too
const SHROUD := [[-1.04, .0], [-1.02, .14], [-.97, .33], [-.86, .39], [-.68, .37], [-.52, .31], [-.30, .31], [-.02, .30], [.12, .29], [.30, .285], [.50, .27], [.68, .275], [.78, .33], [.86, .39], [.95, .39], [1.01, .30], [1.05, .12], [1.07, .0]]
static var _shroud_mesh: ArrayMesh

# over the body, down beside it to `low` over the mattress (the rails of a stretcher), over the edge at `edge` and down
static func _over(across: float, along: float, top: float, edge: float, slope: float, low: float) -> Vector3:
	var a := absf(across)
	var x := minf(a, edge + .005 + .012 * sin(along * 17.0))
	low = minf(low, top)
	var y := lerpf(top, low, smoothstep(edge - .02 - slope, edge - .02, a)) + .025
	if a > edge: y = low + .02 - (a - edge) * 2.6 + .012 * sin(along * 23.0)
	return Vector3(x * signf(across), y, along)

static func _sheet(shape: Array, half: float, edge: float, slope: float, low: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nx := 22
	for j in shape.size() - 1:
		for i in nx:
			for c in [[0, 0], [1, 0], [1, 1], [0, 0], [1, 1], [0, 1]]:
				var row: Array = shape[j + c[1]]
				var side := signf((i + c[0]) * 2.0 - nx) * pow(absf((i + c[0]) * 2.0 / nx - 1.0), .9)
				st.add_vertex(_over(side * half, row[0], row[1], edge, slope, low))
	st.index()
	st.generate_normals()
	return st.commit()

static func shroud(parent: Node3D) -> MeshInstance3D:
	if _shroud_mesh == null: _shroud_mesh = _sheet(SHROUD, .43, .335, .08, .14)
	var cloth := Geo.mat(Color("#e6e9e6"), .9).duplicate() as StandardMaterial3D
	cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	return Geo.mi(parent, _shroud_mesh, cloth, Vector3(0, PAD_H, 0), 0.0, false)

static func drape() -> Node3D:
	if _drape_mesh == null: _drape_mesh = _sheet(SHAPE, HALF, .42, .16, 0.0)
	var node := Node3D.new()
	var cloth := Geo.mat(Color("#4ca088"), .85).duplicate() as StandardMaterial3D
	cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	Geo.mi(node, _drape_mesh, cloth, Vector3.ZERO, 0.0, false)
	var mid: float = (WINDOW[0] + WINDOW[1]) * .5
	var long: float = WINDOW[1] - WINDOW[0]
	Geo.box(node, Vector3(WINDOW[2] * 2.0 + .05, .012, long + .05), Geo.mat(Color("#2e7360"), .8), Vector3(0, .291, mid), .005)
	Geo.box(node, Vector3(WINDOW[2] * 2.0, .012, long), Geo.mat(Color("#e3a987"), .6), Vector3(0, .296, mid), .005)
	Geo.box(node, Vector3(.012, .008, long * .62), Geo.mat(Color("#b8483f"), .4), Vector3(0, .302, mid), .003)
	for part in node.get_children(): part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node

# unrolled from his feet up to his chest
static func spread(node: Node3D, k: float, mattress: float, size: float) -> void:
	var feet: float = SHAPE[-1][0] * size
	node.scale = Vector3(1.0, lerpf(.6, 1.0, k) * size, maxf(.03, k) * size)
	node.position = Vector3(0.0, mattress, feet * (1.0 - maxf(.03, k)))

# ---------- from a stretcher to a bed ----------
func _start_in(sim, p: Dictionary) -> Dictionary:
	var slot = sim.room_by_id(p.transport.slot)
	var bed: Dictionary = view.ambulance_view.bed_of(sim, view, slot) if slot else {}
	if bed.is_empty(): return {}
	return {"bed": bed, "t": -1.0, "slot": slot, "lift": null, "foot": p.transport.carrier, "lead": p.transport.carrier}

func _bring_in(sim, p: Dictionary, s: Dictionary) -> void:
	var ride = view.ambulance_view.rides.get(p.id)
	var man = sim.staff_by_id(p.transport.carrier)
	if ride == null or man == null: return
	if s.lift == null:
		# the staff of the room come up as he is wheeled in
		if not ride.held or ride.go.length - ride.go.done > 3.2: return
		s.lift = _lifters(sim, s, s.slot, _staff_of(sim, s.slot), [])
		# out of its way until it stands beside the bed
		var taken: Array = []
		s.wait = {}
		var order: Array = s.lift.keys()
		order.sort_custom(func(a, b): return s.lift[a].y < s.lift[b].y)     # who goes in deepest waits nearest
		for id in order:
			if s.lift[id].x < 0.0: continue
			var spot = _choose(sim, s, s.slot, [Vector2(1.95, 1.45), Vector2(2.45, 1.45), Vector2(-.2, 1.45), Vector2(-.7, 1.45), Vector2(1.95, 1.95), Vector2(2.45, 1.95)], taken)
			if spot != null: s.wait[id] = spot
	if man.state == "stretcher_handoff":
		s.t = END - (float(man.transfer_until) - float(sim.S.t))
		var up := CharPuppet.ease01((s.t - .7) / .5)      # late: the last of the way at once
		ride.pos = ride.pos.lerp(s.bed.dock, up)
		ride.yaw = lerp_angle(ride.yaw, s.bed.yaw + PI, up)
		ride.lie = ride.yaw + PI
		_move_over(sim, p, s, view.ambulance_view.lying_at(ride), s.bed.C, PAD_H, BED_H, s.foot if s.t > 1.05 else null)
		return
	for id in s.lift: posts[id] = _ready(s, s.wait.get(id, s.lift[id]))

# standing by, looking at him
func _ready(s: Dictionary, spot: Vector2) -> Dictionary:
	return {"pos": _at(s, spot.x, spot.y), "look": _at(s, _dock(s) * .5, 0.0), "w": 0.0, "lean": 0.0, "say": null, "tool": "", "l": Vector3.INF, "r": Vector3.INF}

# ---------- one, two, three ----------
func _move_over(sim, p: Dictionary, s: Dictionary, from: Vector3, to: Vector3, h0: float, h1: float, foot) -> void:
	var t: float = s.t
	var k := CharPuppet.ease01((t - ACROSS) / (OVER - ACROSS))
	var rise := RISE * CharPuppet.ease01((t - COUNT[2]) / .22) * (1.0 - CharPuppet.ease01((t - OVER) / (DOWN - OVER)))
	var hips := from.lerp(to, k)
	var h := lerpf(h0, h1, k) + rise
	lying[p.id] = {"pos": hips, "h": h, "yaw": s.bed.yaw, "sheet": 1.0 - CharPuppet.ease01(t / .6) if s.kind == "op" else 0.0}
	if t >= END:
		_drop_cloth(p.id)
		return
	var fwd := Ride.ahead(s.bed.yaw)
	var hold := CharPuppet.ease01((t - HOLD + .3) / .3) * (1.0 - CharPuppet.ease01((t - LET_GO) / .25))
	var bend := .34 * hold - .20 * rise / RISE
	var said = null
	for i in COUNT.size():
		if t >= COUNT[i] - .1 and t < COUNT[2] + .75: said = WORDS[i]
	var ends := {1.0: [], -1.0: []}           # what is held of the sheet, to each side
	var ride_in: bool = s.kind != "in" or view.ambulance_view.rides[p.id].go.arrived()
	for id in s.lift:
		if not _works(sim.staff_by_id(id)): continue
		var spot: Vector2 = s.lift[id]
		var post := _ready(s, spot)
		var way := 1.0 if spot.x > _dock(s) * .5 else -1.0
		var own: Vector3 = s.bed.side * way
		var left := Vector3(-own.z, 0, own.x)
		var gap: float = (post.pos - hips).dot(own) - .24
		if spot.y < 1.0:
			post.look = hips
			post.w = hold
			post.lean = maxf(0.0, bend)
			var reach := clampf(gap, .26, .50)
			var mid: Vector3 = post.pos - own * reach + fwd * (clampf(spot.y * .8, -.4, .5) - spot.y)
			mid.y = lerpf(h + .05, .93, smoothstep(.45, .8, gap)) + rise * .3
			post.l = mid + left * .17
			post.r = mid - left * .17
			ends[way].append(mid)
		if id == s.lead: post.say = said
		if s.has("wait") and t < 1.05 and not ride_in: post = _ready(s, s.wait.get(id, spot))
		elif way > 0.0: _round_it(sim, s, id, spot, post)
		posts[id] = post
	_stretch_cloth(p.id, hips + Vector3(0, h + .03, 0), s, ends, hold)
	if foot == null or sim.staff_by_id(foot) == null: return
	var post := {"pos": hips + fwd * FOOT, "look": hips, "w": hold, "lean": maxf(0.0, bend), "say": said if foot == s.lead else null, "tool": ""}
	var left := Vector3(-fwd.z, 0, fwd.x)
	post.l = hips + fwd * .84 + left * .10 + Vector3(0, h + .07, 0)
	post.r = hips + fwd * .84 - left * .10 + Vector3(0, h + .07, 0)
	if s.kind == "op" and t < ROLL[1] + .1:
		# first she fetches the stretcher: along with it by its side, a hand on the rail
		var roll := CharPuppet.ease01((t - ROLL[0]) / (ROLL[1] - ROLL[0]))
		var along := lerpf(minf(1.8, maxf(FOOT, s.park - .1)), FOOT, roll)
		post.pos = _at(s, lerpf(.08, 0.0, roll), along)
		post.look = s.ride.pos
		post.lean = .06
		if s.park > 0.0:
			post.w = 1.0
			var rail: Vector3 = _at(s, _dock(s) - .31, minf(along, lerpf(s.park, 0.0, roll) + .95)) + Vector3(0, .88, 0)
			post.l = rail - fwd * .14
			post.r = rail + fwd * .14
	posts[foot] = post

# To the place behind the stretcher and away from there round the foot of it.
func _round_it(sim, s: Dictionary, id, spot: Vector2, post: Dictionary) -> void:
	var puppet = view.puppets.get(id)
	if puppet == null: return
	var rel: Vector3 = puppet.position - s.bed.C
	var across := rel.dot(s.bed.side)
	var along := rel.dot(Ride.ahead(s.bed.yaw))
	if s.kind != "op" and absf(across - spot.x) > .15 and along > 1.15: post.pos = _at(s, spot.x, LANE)
	var e = sim.staff_by_id(id)
	var home: Vector3 = Vector3(float(e.x) + .5, 0, float(e.y) + .5) - s.bed.C
	if home.dot(s.bed.side) < _dock(s) + .35 or home.dot(Ride.ahead(s.bed.yaw)) > 1.2: post.exit = _at(s, spot.x, LANE + .1)
const LANE := 1.42          # m along: here the stretcher ends

# The sheet under him that they pull by: from his back to their hands on both sides
func _stretch_cloth(id, under: Vector3, s: Dictionary, ends: Dictionary, k: float) -> void:
	if k < .05 or (ends[1.0].is_empty() and ends[-1.0].is_empty()):
		_drop_cloth(id)
		return
	if not cloths.has(id):
		cloths[id] = []
		for i in 2: cloths[id].append(Geo.plain_box(view, Vector3.ONE, Geo.mat(Color("#eef2f0"), .9), Vector3.ZERO, 0.0, false))
	var fwd := Ride.ahead(s.bed.yaw)
	for i in 2:
		var way := 1.0 if i == 0 else -1.0
		var held: Array = ends[way]
		var own: Vector3 = s.bed.side * way
		var tip := own * .27
		if not held.is_empty():
			var mid := Vector3.ZERO
			for e in held: mid += e
			mid /= held.size()
			tip = own * maxf(.27, (mid - under).dot(own)) + Vector3(0, mid.y - under.y - .02, 0)
		tip = (own * .27).lerp(tip, k)
		var mi: MeshInstance3D = cloths[id][i]
		mi.transform = Transform3D(Basis(tip, Vector3(0, .012, 0), fwd * .95), under + tip * .5)
