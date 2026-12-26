extends RefCounted
# The way of one stretcher through the hospital (AmbulanceView). A stretcher is 2.1 m long and a doorway .74 m wide: hung
# on the orderly like a bag it went through walls and beds for a quarter of the way. So it has a way of its own: the sim's
# route, with a straight run before and after each doorway, corners rounded, both axles on it. Out of a room it goes
# backwards, the orderly pulling, and is swung round in the corridor. What still touches a wall is pushed off it.
# Everything is measured from the middle of the stretcher; `yaw` is where its far end looks from the man at the handles.

const HALF_W := .31          # half its width
const HALF_L := 1.075        # and length
const GRIP := 1.40           # from its middle to the man at the handles
const AXLE := .72            # from its middle to each axle
const ROUND := 1.15          # m of free floor from a wall that it needs to swing round
const RUN_UP := 1.9          # and that it takes before a doorway where there is room
const SPIN := 2.0            # rad/s on the spot
const FASTEST := 3.3         # rad/s whatever happens
const STEP := .035           # s, the longest step
const SHOVE := 2.5           # m/s, how fast a wall pushes it off
const PACE := 1.7            # m/s, and faster by up to HURRY while he is behind
const HURRY := .8
const SLOW := 1.0            # m/s round a corner
const PULL := 2.2            # m/s², how fast it gets going
const TH := .24              # walls: WorldBuild.TH, on the outer edge of the room
const JAMB := .13            # each side of a doorway

var view
var way: Array[Vector3] = []
var reach: Array[float] = []  # metres along it to each point
var length := 0.0
var behind := 0.0            # metres of the way that were cut off behind it
var done := 0.0              # metres gone
var speed := 0.0
var gear := 1.0              # -1: he goes backwards, pulling
var swing_at := INF          # here he stops pulling and swings it round
var pos := Vector3.ZERO
var yaw := 0.0
var grip := GRIP
var end_yaw = null           # how it is to stand at the end
var square := .3             # m before the end where it is turned like that: before a lane between two beds, not in it
var _built = null
var _boxes := {}             # tile -> what a stretcher cannot go through there

func _init(world = null) -> void:
	view = world

# From where it stands, with its far end looking at `from_yaw`, by the points of the sim's route. `dock`: where and how to
# stand at the end (Vector3, yaw), else as far past the last point as there is floor.
func plan(from: Vector3, from_yaw: float, tiles: Array, dock = null, dock_yaw := 0.0, out_of_bed := false) -> void:
	var pulling := gear < 0.0      # told where to while he pulls it out of a room: he goes on pulling
	pos = from; yaw = from_yaw
	done = 0.0; speed = 0.0; gear = 1.0; swing_at = INF; behind = 0.0
	end_yaw = dock_yaw if dock != null else null
	square = .3
	var pts: Array[Vector3] = [from]
	var last_door := Vector3.INF
	if out_of_bed: pts.append(from - ahead(from_yaw) * 1.25)
	var prev := from
	var through := Vector3.ZERO     # straight on from the last doorway up to pts.back()
	for i in tiles.size():
		var t: Vector3 = tiles[i]
		var door := _doorway(t)
		if through != Vector3.ZERO and door.is_empty():
			var on: Vector3 = t - pts.back()
			if on.dot(through) < .4 and absf(on.dot(through.cross(Vector3.UP))) < 1.3:
				prev = t
				continue
			through = Vector3.ZERO
		if door.is_empty():
			pts.append(t)
			prev = t
			continue
		var dir: Vector3 = door.normal
		var along := (t - prev).dot(dir)
		if i + 1 < tiles.size() and absf((tiles[i + 1] - t).dot(dir)) > .5: along = (tiles[i + 1] - t).dot(dir)     # it may be half-way through already
		if along < 0.0: dir = -dir
		prev = t
		var mid: Vector3 = door.mid
		var before := mid - dir * _run(mid, -dir)
		var after := mid + dir * _run(mid, dir)
		# the points beside the wall just before the doorway would lead it round the door post
		while pts.size() > 1 and (pts.back() - mid).dot(dir) > -RUN_UP and absf((pts.back() - mid).dot(dir.cross(Vector3.UP))) < 1.3: pts.pop_back()
		var here: Vector3 = pts.back() - mid
		if here.dot(dir) < (before - mid).dot(dir) or here.dot(dir) < 0.0 and absf(here.dot(dir.cross(Vector3.UP))) > .2: pts.append(before)     # else it is in line with the doorway already
		pts.append(after)
		through = dir
		if last_door == Vector3.INF: last_door = after
	if dock != null:
		while pts.size() > 1 and pts.back().distance_to(dock) < 1.6 and _doorway(pts.back()).is_empty() and pts.back() != last_door: pts.pop_back()
		var before := _before(dock, dock_yaw)
		# from the doorway straight there if nothing stands in between
		while pts.size() > 2 and pts.back() != last_door and _clear(pts[-2], before): pts.pop_back()
		pts.append(before)
		pts.append(dock)
		square = before.distance_to(dock) + .8
	elif not tiles.is_empty() and pts.size() > 1:   # the man stops at the last point, the stretcher is ahead of him
		var on: Vector3 = (pts.back() - pts[-2]).normalized()
		var beyond := 0.0
		if through != Vector3.ZERO: beyond = -(pts.back() - tiles.back()).dot(through)
		var free := 0.0
		while free < GRIP + beyond + HALF_L + .1 and _hit(pts.back() + on * free, pts.back() + on * (free + .2)) >= 1.0: free += .2
		pts.append(pts.back() + on * clampf(free - HALF_L - .1, 0.0, maxf(0.0, GRIP + beyond)))
	pts = _thin(pts)
	var first := _heading(pts)
	if absf(angle_difference(from_yaw, first)) > (1.1 if pulling else 1.9) and last_door != Vector3.INF: gear = -1.0
	_round_off(pts, last_door if gear < 0.0 else Vector3.INF)
	if gear < 0.0:
		# pull it out of the doorway, clear of the wall, then swing round unless it is nearly there
		var out := _nearest_on(last_door)
		if length - out > 2.2 or end_yaw != null: swing_at = out

# the place in front of a dock where it is turned the right way: clear of the beds if there is so much floor
func _before(dock: Vector3, dock_yaw: float) -> Vector3:
	var here := pos
	var was := yaw
	yaw = dock_yaw
	var best := 1.25
	for back: float in [2.3, 2.1, 1.9, 1.7, 1.5]:
		pos = dock - ahead(dock_yaw) * back
		if depth() > .03: continue
		best = back
		break
	pos = here
	yaw = was
	return dock - ahead(dock_yaw) * best

func _clear(a: Vector3, b: Vector3) -> bool:
	var side: Vector3 = (b - a).normalized().cross(Vector3.UP) * HALF_W
	return _hit(a, b) >= 1.0 and _hit(a + side, b + side) >= 1.0 and _hit(a - side, b - side) >= 1.0

# the first metres of the way
static func _heading(pts: Array[Vector3]) -> float:
	for i in range(1, pts.size()):
		var d := pts[i] - pts[0]
		if d.length() > .5: return atan2(d.x, d.z)
	return 0.0

static func ahead(a: float) -> Vector3:
	return Vector3(sin(a), 0, cos(a))

# how far to go straight on this side of a doorway: as far as leaves room to swing round, RUN_UP at most
func _run(mid: Vector3, dir: Vector3) -> float:
	var free := 0.0
	while free < RUN_UP + ROUND:
		var q := mid + dir * (free + .2)
		if _hit(q - dir * .2, q) < 1.0 and free > .3: break
		free += .2
	return clampf(free - ROUND, minf(ROUND, free * .55), RUN_UP)

# points in a line and points on the same spot are left out
static func _thin(pts: Array[Vector3]) -> Array[Vector3]:
	var out: Array[Vector3] = [pts[0]]
	for i in range(1, pts.size()):
		var p := pts[i]
		if p.distance_to(out.back()) < .15: continue
		if out.size() > 1:
			var a: Vector3 = (out.back() - out[-2]).normalized()
			var b: Vector3 = (p - out.back()).normalized()
			if a.dot(b) > .999: out.pop_back()
		out.append(p)
	return out

# corners are cut round, but not where it is swung round on the spot
func _round_off(pts: Array[Vector3], swing: Vector3) -> void:
	way = [pts[0]]
	for i in range(1, pts.size() - 1):
		var c := pts[i]
		if c.distance_to(swing) < .2:
			way.append(c)
			continue
		var a: Vector3 = c.move_toward(pts[i - 1], minf(1.0, c.distance_to(pts[i - 1]) * .5))
		var b: Vector3 = c.move_toward(pts[i + 1], minf(1.0, c.distance_to(pts[i + 1]) * .5))
		for k in 9: way.append(a.lerp(c, k / 8.0).lerp(c.lerp(b, k / 8.0), k / 8.0))
	if pts.size() > 1: way.append(pts.back())
	_measure()

func _measure() -> void:
	reach = [0.0]
	for i in range(1, way.size()): reach.append(reach.back() + way[i].distance_to(way[i - 1]))
	length = reach.back()

# It has been swung round here: the way begins at this point, straight on.
func _begin_here() -> void:
	var rest: Array[Vector3] = [at(done)]
	for i in way.size():
		if reach[i] > done + .05: rest.append(way[i])
	if rest.size() < 2: return
	behind += done
	way = rest
	_measure()
	done = 0.0
	swing_at = INF

func _nearest_on(p: Vector3) -> float:
	var best := 0.0
	var gap := INF
	for i in range(1, way.size()):
		var q := Geometry3D.get_closest_point_to_segment(p, way[i - 1], way[i])
		var d := q.distance_to(p)
		if d < gap: gap = d; best = reach[i - 1] + q.distance_to(way[i - 1])
	return best

# the point `m` metres along the way, straight on past either end
func at(m: float) -> Vector3:
	if way.size() < 2: return way[0] if way.size() == 1 else pos
	if m <= 0.0: return way[0] + (way[0] - _inner(0)).normalized() * -m
	if m >= length: return way.back() + (way.back() - _inner(way.size() - 1)).normalized() * (m - length)
	var i := reach.bsearch(m)
	return way[i - 1].lerp(way[i], (m - reach[i - 1]) / maxf(1e-4, reach[i] - reach[i - 1]))

func _inner(i: int) -> Vector3:
	var step := 1 if i == 0 else -1
	var k := i + step
	while k > 0 and k < way.size() - 1 and way[k].distance_to(way[i]) < .05: k += step
	return way[k]

# One step: `share` of the way is where the sim has the orderly, 1 at the end of it.
func advance(dt: float, share: float) -> void:
	if dt <= 0.0 or way.is_empty(): return
	var steps := clampi(ceili(dt / STEP), 1, 8)      # at x4 one step would take it through a corner
	dt /= steps
	for i in steps:
		var was := yaw
		_go(dt, share)
		yaw = wrapf(was + clampf(angle_difference(was, yaw), -FASTEST * dt, FASTEST * dt), -PI, PI)

func _go(dt: float, share: float) -> void:
	if way.size() < 2:
		pos = way[0]
		return
	var rear := at(done - AXLE)
	var front := at(done + AXLE)
	var want := atan2(front.x - rear.x, front.z - rear.z) + (PI if gear < 0.0 else 0.0)
	if end_yaw != null and gear > 0.0 and length - done < square: want = end_yaw
	var off := angle_difference(yaw, want)
	if absf(off) > .5:    # on the spot, before he sets off or where he stops pulling
		speed = 0.0
		yaw = wrapf(yaw + clampf(off, -SPIN * dt, SPIN * dt), -PI, PI)
		pos = pos.move_toward(at(done), .8 * dt)
		_off_walls(false)
		return
	var goal := maxf(0.0, (length + behind) * share - behind)
	if gear < 0.0: goal = minf(goal, swing_at)
	var left := maxf(0.0, goal - done)
	var bend := absf(angle_difference(_course(done), _course(done + .9)))
	var pace := minf(PACE + clampf((left - .5) * .3, 0.0, HURRY), lerpf(PACE + HURRY, SLOW, clampf(bend / 1.1, 0.0, 1.0)))
	speed = minf(move_toward(speed, pace, PULL * (2.0 if speed > pace else 1.0) * dt), sqrt(2.0 * PULL * left) + .02)
	done = minf(goal, done + speed * dt) if goal > done else done
	if gear < 0.0 and swing_at < length and done >= swing_at - .02:
		gear = 1.0
		_begin_here()
	rear = at(done - AXLE)
	front = at(done + AXLE)
	want = atan2(front.x - rear.x, front.z - rear.z) + (PI if gear < 0.0 else 0.0)
	var squared: bool = end_yaw != null and gear > 0.0 and length - done < square
	if squared: want = end_yaw
	yaw = wrapf(yaw + clampf(angle_difference(yaw, want), -SPIN * 1.5 * dt, SPIN * 1.5 * dt), -PI, PI)
	var middle := (rear + front) * .5 if length - done > AXLE and done > AXLE and not squared else at(done)
	pos = pos.move_toward(middle, (speed + 1.0) * dt)
	var here := pos
	_off_walls()
	pos = here.move_toward(pos, SHOVE * dt)      # not all at once

# where it looks with both axles on the way
func _course(m: float) -> float:
	var on := at(m + AXLE) - at(m - AXLE)
	return atan2(on.x, on.z)

func arrived() -> bool:
	return way.size() < 2 or (length - done < .04 and (end_yaw == null or absf(angle_difference(yaw, end_yaw)) < .06))

# where the man stands: at the handles, or closer when there is a wall behind him
func man() -> Vector3:
	return pos - ahead(yaw) * grip

# Pushed off what it touches: how much room there is to each side of its long axis at a few places along it says how far
# to move and to turn.
func _off_walls(turning := true) -> void:
	for pass_no in 3:
		var side := Vector3(cos(yaw), 0, -sin(yaw))
		var fwd := ahead(yaw)
		var sum := 0.0; var moment := 0.0; var n := 0; var arms := 0.0
		for z: float in [-HALF_L, -.6, 0.0, .6, HALF_L]:
			var c := pos + fwd * z
			var right := HALF_W * (1.0 - _hit(c, c + side * HALF_W))
			var left := HALF_W * (1.0 - _hit(c, c - side * HALF_W))
			if right <= .0 and left <= .0: continue
			var push := left - right     # touched on the left: to the right
			sum += push; moment += push * z; arms += z * z; n += 1
		if n == 0: break
		var shift := sum / n
		var turn := moment / maxf(.35, arms) if n < 5 else 0.0
		pos += side * clampf(shift, -.12, .12)
		if turning: yaw = wrapf(yaw + clampf(turn, -.10, .10), -PI, PI)
	var back := -ahead(yaw)
	var free := _hit(pos + back * HALF_L, pos + back * (GRIP + .28)) * (GRIP + .28 - HALF_L)
	grip = clampf(HALF_L + free - .28, HALF_L - .1, GRIP)

# Share of the way from a to b before it runs into something, 1 = free.
func _hit(a: Vector3, b: Vector3) -> float:
	var best := 1.0
	var tiles := [Vector2i(floori(a.x), floori(a.z))]
	var other := Vector2i(floori(b.x), floori(b.z))
	if other != tiles[0]: tiles.append(other)
	for t: Vector2i in tiles:
		for box: Rect2 in _solid(t): best = minf(best, _enter(Vector2(a.x, a.z), Vector2(b.x, b.z), box))
	return best

static func _enter(a: Vector2, b: Vector2, box: Rect2) -> float:
	var d := b - a
	var t0 := 0.0
	var t1 := 1.0
	for i in 2:
		if absf(d[i]) < 1e-6:
			if a[i] <= box.position[i] or a[i] >= box.end[i]: return 1.0
			continue
		var p := (box.position[i] - a[i]) / d[i]
		var q := (box.end[i] - a[i]) / d[i]
		t0 = maxf(t0, minf(p, q))
		t1 = minf(t1, maxf(p, q))
	return t0 if t0 < t1 else 1.0

# What stands on a tile: furniture fills it, walls are thin and stand on the outer edge of their room.
func _solid(t: Vector2i) -> Array:
	if view != null and not is_same(_built, view.get("_tiles")):    # something was built or taken away
		_built = view.get("_tiles")
		_boxes.clear()
	if _boxes.has(t): return _boxes[t]
	var out := []
	_boxes[t] = out
	if view == null: return out
	var sim = view.sim
	var at_tile := Vector2(t)
	var w := int(sim.S.w)
	var h := int(sim.S.h)
	if t.y == h - 1 or t.y == h:     # the stone fence along the street and its two gates
		if absi(t.x - int(sim.S.ent.x)) > 1 and absi(t.x - _ambulance_gate(sim)) > 1: out.append(Rect2(t.x, h - .03, 1, TH))
		if t.y == h: return out
	if t.y == h + 1:     # the kerb
		out.append(Rect2(t.x, h + 1.4, 1, .6))
		return out
	if t.x < 0 or t.y < 0 or t.x >= w or t.y >= h:
		out.append(Rect2(at_tile, Vector2.ONE))
		return out
	var room = sim.roomAt(t.x, t.y)
	if room == null:
		if view.nav_blocked(t.x, t.y): out.append(Rect2(at_tile, Vector2.ONE).grow(-.06))
		return out
	var door: bool = t.x == int(room.door.x) and t.y == int(room.door.y)
	var sides := {0: t.y == int(room.y + room.h) - 1, 1: t.x == int(room.x + room.w) - 1, 2: t.y == int(room.y), 3: t.x == int(room.x)}
	var edge := false
	for side: int in sides:
		if not sides[side]: continue
		edge = true
		var slab := Rect2(at_tile, Vector2(1, TH) if side in [0, 2] else Vector2(TH, 1))
		if side == 0: slab.position.y += 1.0 - TH
		elif side == 1: slab.position.x += 1.0 - TH
		if door and side == int(room.side):
			var post := Vector2(JAMB, TH) if side in [0, 2] else Vector2(TH, JAMB)
			out.append(Rect2(slab.position, post))
			out.append(Rect2(slab.end - post, post))
		else: out.append(slab)
	if not edge and view.nav_blocked(t.x, t.y): out.append(Rect2(at_tile, Vector2.ONE).grow(-.06))
	return out

static func _ambulance_gate(sim) -> int:
	var intake = sim.first_room("intake")
	return int(intake.door.x) if intake != null and intake.get("door") != null else -999

# The doorway on this tile: its middle in the thickness of the wall and which way leads in; {} if there is none.
func _doorway(p: Vector3) -> Dictionary:
	if view == null: return {}
	var t := Vector2i(floori(p.x), floori(p.z))
	var room = view.sim.roomAt(t.x, t.y)
	if room == null or t.x != int(room.door.x) or t.y != int(room.door.y): return {}
	var dirs := [Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(-1, 0, 0)]
	var outward: Vector3 = dirs[int(room.side)]
	return {"mid": Vector3(t.x + .5, 0, t.y + .5) + outward * (.5 - TH * .5), "normal": -outward}

# Where it can stand near somebody who is not in a bed: across the doorway of his room if that is close, from there it
# goes straight out, else the nearest place where it touches nothing. {} if there is none within `most` metres.
func place_by(tile: Vector3, most: float) -> Dictionary:
	var was := [pos, yaw]
	var found := {}
	var room = view.sim.roomAt(floori(tile.x), floori(tile.z)) if view != null else null
	var tries := []
	if room != null:
		var door := _doorway(Vector3(room.door.x + .5, 0, room.door.y + .5))
		if not door.is_empty():
			var away := HALF_L + .15
			while away < 4.0:
				tries.append([door.mid + door.normal * away, atan2(door.normal.x, door.normal.z)])
				away += .25
	tries.sort_custom(func(a, b): return a[0].distance_squared_to(tile) < b[0].distance_squared_to(tile))
	var around := []
	for z in range(-4, 5):
		for x in range(-4, 5): around.append(Vector3(x, 0, z) * .5)
	around.sort_custom(func(a, b): return a.length_squared() < b.length_squared())
	for off: Vector3 in around:
		for k in 4: tries.append([tile + off, k * PI * .25])
	for one in tries:
		if one[0].distance_to(tile) > most: continue
		if room != null and not is_same(room, view.sim.roomAt(floori(one[0].x), floori(one[0].z))): continue
		pos = one[0]
		yaw = one[1]
		if depth() > .02: continue
		found = {"pos": pos, "yaw": yaw}
		break
	pos = was[0]
	yaw = was[1]
	return found

# how deep it is in walls and furniture, metres (for the checks)
func depth() -> float:
	var side := Vector3(cos(yaw), 0, -sin(yaw))
	var worst := 0.0
	for z: float in [-HALF_L, -.7, -.35, 0.0, .35, .7, HALF_L]:
		var c := pos + ahead(yaw) * z
		for x: float in [-1.0, 1.0]: worst = maxf(worst, HALF_W * (1.0 - _hit(c, c + side * HALF_W * x)))
	return worst
