# Body layer (replaces the render-coupled gait gates of r3d.js 45.x with a headless model, so the harness covers it):
# - bodies have yaw + speed; they accelerate/decelerate, round corners on an arc and turn in place for U-turns (no sliding)
# - arrival gate: sitting/lying starts only after the body has turned to the seat direction
# - courtesy wait: a walker yields to a body standing right in front of it (limited time, avoids deadlocks)
# - waiting spots never stack two standing patients on one tile
# - cured patients celebrate for REACT_T seconds before walking out (45.x REACT46)
class_name SimBody
extends Sim42

const TURN_W := 5.5          # rad/s turning speed
const CORNER_DOT := 0.57     # corners sharper than ~55° require a stop
const WALK_ANGLE := 0.32     # no forward travel while still turning into the path
const ACC := 2.4
const DEC := 3.0
const PAT_VMAX := 1.45
const STAFF_VMAX := 1.7
const REACT_T := 2.75
const PERSONAL := 0.62       # metres
# Corners of 18°..100° are walked on an arc. It starts and ends CORNER_T before and after the corner point, so it never
# leaves the corner tile. smooth_corners = false is the old way: stop on the point, turn on the spot, start again.
const CORNER_T := 0.4
const CORNER_MIN_COS := -0.17
const CORNER_ACC := 1.6      # sideways m/s² on the arc: 0.8 m/s round a right angle
static var smooth_corners := true

const WALKER_CELL := 1.0
var _walker_cells := {}
var _walker_location := {}
var _walkers_indexed := false

static func dirYaw(d) -> float:
	match int(d if d != null else 1):
		0: return PI / 2
		1: return 0.0
		2: return -PI / 2
		_: return PI
static func angd(a: float, b: float) -> float:
	return wrapf(a - b, -PI, PI)

func body_init(e) -> void:
	if e.get("yaw") == null: e.yaw = dirYaw(e.get("dir"))
	if e.get("v") == null: e.v = 0.0

func is_pat(e) -> bool: return e.has("dis")

func move(e, dt: float, sp := 2.2) -> bool:
	if e.path.is_empty():
		e.v = 0.0
		return true
	body_init(e)
	var vmax: float = minf(sp, PAT_VMAX if is_pat(e) else STAFF_VMAX)
	if sp > 2.5: vmax = minf(sp, 2.2)  # orderly fetch hurry
	var n = e.path[0]
	var dx: float = n.x - e.x
	var dy: float = n.y - e.y
	var d = hyp(dx, dy)
	if d < 1e-5:
		e.x = float(n.x); e.y = float(n.y)
		e.path.pop_front()
		return _arrived(e)
	if smooth_corners and d <= CORNER_T + 1e-4 and _round_corner(e, n, vmax, dt): return false
	var goal = atan2(dx, dy)
	var err = angd(goal, e.yaw)
	e.dir = (0 if dx > 0 else 2) if absf(dx) >= absf(dy) else (1 if dy > 0 else 3)
	# Brake towards the next sharp corner, not just the end of the whole route.
	var sharp_corner := false
	var arc_speed := 0.0   # > 0: the corner ahead will be rounded at this speed
	if e.path.size() > 1:
		var nx: float = e.path[1].x - n.x
		var ny: float = e.path[1].y - n.y
		var span := hyp(nx, ny)
		if span > 1e-5:
			var bend: float = (dx * nx + dy * ny) / (d * span)
			sharp_corner = bend < CORNER_DOT
			if smooth_corners and d > CORNER_T + 1e-4 and span >= CORNER_T and bend >= CORNER_MIN_COS and bend < cos(WALK_ANGLE):
				sharp_corner = false
				arc_speed = _arc_speed(CORNER_T / tan(acos(bend) * .5), vmax)
	var rem = d
	if not sharp_corner:
		var last = n
		for i in range(1, mini(e.path.size(), 6)):
			var q = e.path[i]
			rem += hyp(q.x - last.x, q.y - last.y)
			last = q
		if e.path.size() > 6: rem += 10.0
	var turn = clampf(err, -TURN_W * dt, TURN_W * dt)
	e.yaw = wrapf(e.yaw + turn, -PI, PI)
	var aerr = absf(angd(goal, e.yaw))
	e.turning = aerr > WALK_ANGLE
	if e.turning:
		e.v = move_toward(e.v, 0.0, DEC * dt)
		return false
	var target = maxf(0.12, minf(vmax, sqrt(2.0 * DEC * rem)))
	if arc_speed > 0.0: target = minf(vmax, sqrt(arc_speed * arc_speed + 2.0 * DEC * (d - CORNER_T)))
	# courtesy wait: someone standing right ahead
	if target > 0 and _blocked_ahead(e, goal):
		e.yw = gnum(e, "yw", 0.0) + dt
		if e.yw < 1.6: target = 0.0
	else:
		e.yw = 0.0
	if e.v < target: e.v = minf(target, e.v + ACC * dt)
	else: e.v = maxf(target, e.v - DEC * 1.6 * dt)
	var st: float = e.v * dt
	if st <= 0.0: return false
	if arc_speed > 0.0 and st >= d - CORNER_T:
		e.x += dx / d * (d - CORNER_T)
		e.y += dy / d * (d - CORNER_T)
		_round_corner(e, n, vmax, dt, st - (d - CORNER_T))
		return false
	if d <= st:
		e.x = float(n.x); e.y = float(n.y)
		e.path.pop_front()
		if sharp_corner or e.path.is_empty(): e.v = 0.0
		return _arrived(e)
	e.x += dx / d * st
	e.y += dy / d * st
	return false

func _arc_speed(r: float, vmax: float) -> float:
	return minf(vmax, minf(sqrt(CORNER_ACC * r), TURN_W * r))

# One update on the arc round the corner n. The circle that touches both the heading ray and the outgoing leg is the same
# from every point of the arc, so it is worked out from the pose each time: nothing to store in saves, nothing to clean up
# when the route changes halfway. Returns false if the body is not set for an arc (the caller then walks to the point).
func _round_corner(e, n, vmax: float, dt: float, st := -1.0) -> bool:
	if e.path.size() < 2: return false
	var wx: float = e.path[1].x - n.x
	var wy: float = e.path[1].y - n.y
	var span: float = hyp(wx, wy)
	if span < CORNER_T: return false
	wx /= span
	wy /= span
	var out := atan2(wx, wy)
	var yaw: float = e.yaw
	var left := angd(out, yaw)
	if absf(left) < 1e-3 or cos(left) < CORNER_MIN_COS: return false
	var hx := sin(yaw)
	var hy := cos(yaw)
	var px: float = n.x - e.x
	var py: float = n.y - e.y
	var cross := hx * wy - hy * wx
	var ahead := (px * wy - py * wx) / cross   # along the heading to the outgoing line
	var past := (px * hy - py * hx) / cross    # from the corner point to that crossing
	if ahead < 1e-4 or past < -1e-4 or ahead + past > CORNER_T + 2e-4: return false
	var r := ahead / tan(absf(left) * .5)
	e.turning = false
	if st < 0.0:
		var target := _arc_speed(r, vmax)
		if _blocked_ahead(e, yaw):
			e.yw = gnum(e, "yw", 0.0) + dt
			if e.yw < 1.6: target = 0.0
		else:
			e.yw = 0.0
		if e.v < target: e.v = minf(target, e.v + ACC * dt)
		else: e.v = maxf(target, e.v - DEC * 1.6 * dt)
		st = e.v * dt
	var bent := st / r
	if bent >= absf(left) - .01:
		var on := ahead + past + maxf(0.0, st - r * absf(left))
		e.x = n.x + wx * on
		e.y = n.y + wy * on
		e.yaw = out
		e.path.pop_front()
	else:
		var signed_r := r * signf(left)
		var to := yaw + bent * signf(left)
		e.x += signed_r * (cos(yaw) - cos(to))
		e.y += signed_r * (sin(to) - sin(yaw))
		e.yaw = wrapf(to, -PI, PI)
		wx = sin(to)
		wy = cos(to)
	e.dir = (0 if wx > 0 else 2) if absf(wx) >= absf(wy) else (1 if wy > 0 else 3)
	return true

func _arrived(e) -> bool:
	return e.path.is_empty()

func _blocked_ahead(e, yaw: float) -> bool:
	var fx = sin(yaw)
	var fy = cos(yaw)
	if _walkers_indexed:
		var cell := _walker_cell(e)
		for y in range(cell.y - 1, cell.y + 2):
			for x in range(cell.x - 1, cell.x + 2):
				var bucket = _walker_cells.get(Vector2i(x, y))
				if bucket == null: continue
				for o in bucket:
					if _blocks(e, o, fx, fy): return true
		return false
	for o in S.pats:
		if _blocks(e, o, fx, fy): return true
	for o in S.staff:
		if _blocks(e, o, fx, fy): return true
	return false

func _walker_cell(e) -> Vector2i:
	return Vector2i(floori(e.x / WALKER_CELL), floori(e.y / WALKER_CELL))

func _index_walkers() -> bool:
	_walkers_indexed = S.pats.size() + S.staff.size() >= 32
	_walker_cells.clear()
	_walker_location.clear()
	if not _walkers_indexed: return false
	for e in S.pats: _add_walker(e, _walker_cell(e))
	for e in S.staff: _add_walker(e, _walker_cell(e))
	return true

func _add_walker(e, cell: Vector2i) -> void:
	if not _walker_cells.has(cell): _walker_cells[cell] = []
	_walker_cells[cell].append(e)
	_walker_location[e.id] = cell

func _forget_walker(e) -> void:
	if not _walkers_indexed or not _walker_location.has(e.id): return
	var cell: Vector2i = _walker_location[e.id]
	var bucket: Array = _walker_cells[cell]
	bucket.erase(e)
	if bucket.is_empty(): _walker_cells.erase(cell)
	_walker_location.erase(e.id)

func _refresh_walker(e) -> void:
	if not _walker_location.has(e.id): return
	var cell := _walker_cell(e)
	if _walker_location[e.id] == cell: return
	_forget_walker(e)
	_add_walker(e, cell)

func _blocks(e, o, fx: float, fy: float) -> bool:
	if is_same(o, e) or o.get("vs") or o.state in ["dead", "shift_home"]: return false
	var ox: float = o.x - e.x
	var oy: float = o.y - e.y
	var ahead = ox * fx + oy * fy
	if ahead <= 0.05 or ahead > PERSONAL: return false
	var side = absf(ox * fy - oy * fx)
	if side > 0.38: return false
	# only yield to bodies that stand still or walk towards us; never inside rooms on a final approach
	if gnum(o, "v", 0.0) > 0.3:
		var oyaw: float = o.get("yaw", 0.0)
		if sin(oyaw) * fx + cos(oyaw) * fy > 0.3: return false
	# the other one yields to us if it has lower id (break symmetry)
	if not o.path.is_empty() and o.id < e.id: return false
	return true

# arrival gate for seats: the down phase starts after the body faces the seat direction
func tickVs(e, dt: float) -> void:
	var v = e.get("vs")
	if v and v.ph == "down" and v.t == 0.0:
		body_init(e)
		var want = dirYaw(e.dir)
		var err = angd(want, e.yaw)
		if absf(err) > 0.06:
			e.yaw = wrapf(e.yaw + clampf(err, -TURN_W * dt, TURN_W * dt), -PI, PI)
			e.turning = true
			return
		e.turning = false
	super.tickVs(e, dt)

func body_tick(e, dt: float) -> void:
	# idle bodies turn to their dir (in place) when standing still
	body_init(e)
	if e.path.is_empty() and not e.get("vs"):
		e.v = 0.0
		var want = dirYaw(e.get("dir"))
		var err = angd(want, e.yaw)
		e.turning = absf(err) > 0.05
		if e.turning: e.yaw = wrapf(e.yaw + clampf(err, -TURN_W * dt, TURN_W * dt), -PI, PI)

func update(dt: float) -> void:
	super.update(dt)
	_walkers_indexed = false
	for e in S.pats: body_tick(e, dt)
	for e in S.staff: body_tick(e, dt)

# cured celebration hold before leaving
func updPatient(p, dt: float) -> void:
	if p.state == "leave" and p.get("healed") and not p.get("angry") and not p.get("vs") and not p.get("reactDone"):
		if p.get("react") == null: p.react = {"t": 0.0, "path": p.path}
		if p.react.t < REACT_T:
			p.react.t += dt
			p.path = []
			return
		p.path = p.react.path
		p.reactDone = true
	super.updPatient(p, dt)

# no two standing patients on one waiting tile
func waitSpot(r, p) -> Dictionary:
	var s = super.waitSpot(r, p)
	if s.get("pose") == "stand":
		var taken = {}
		for q in S.pats:
			if is_same(q, p): continue
			var t = q.get("wsp")
			if t and q.state == "queue": taken[str(t.x, ",", t.y)] = true
			if q.path.is_empty() and q.state == "queue": taken[str(int(round(q.x)), ",", int(round(q.y)))] = true
		if taken.has(str(s.x, ",", s.y)):
			var o = doorOut(r)
			var best = null
			var bd = 1e9
			for dy in range(-3, 4):
				for dx in range(-3, 4):
					var x: int = o.x + dx
					var y: int = o.y + dy
					if taken.has(str(x, ",", y)) or not walk(x, y) or roomAt(x, y): continue
					if x == o.x and y == o.y: continue
					var d = absi(dx) + absi(dy) + rand() * 0.5
					if d < bd:
						bd = d; best = {"x": x, "y": y, "pose": "stand", "dir": (1 if o.y > y else (3 if o.y < y else (0 if o.x > x else 2)))}
			if best: s = best
		p.wsp = {"x": s.x, "y": s.y}
	else:
		p.wsp = null
	return s
