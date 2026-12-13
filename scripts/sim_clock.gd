# Drives the sim from the frame loop (game_main, perf_probe and sim_hash all go through advance()).
#  - default: one sim.step per frame with the frame's game time, as before (update size follows the FPS and speed);
#  - SimClock.fixed: whole STEP updates from an accumulator, about 11 a second on x1 and 45 on x4 instead of one per
#    frame. Outcomes then no longer depend on the device's FPS. The view draws one update behind: between view_begin
#    and view_end the moving values of patients and staff (position, yaw, speed, timers), door opening, ghost positions
#    and a few global timers hold values interpolated between the last two updates; view_end puts the real ones back,
#    so nothing outside view.sync (input, HUD, saves, the sim itself) ever sees them. No key is ever added to sim data.
class_name SimClock
extends RefCounted

const STEP := 0.05
const JUMP2 := 0.09        # moved more than 0.3 m in one update (teleport, seat, transport): snap
const TIMER_JUMP := 0.25   # a timer that moved more than this in one update was reset: snap

static var fixed := false
static var interpolate := true   # fixed mode only; off only for tests

var acc := 0.0
var alpha := 1.0
var updates := 0             # whole STEP updates done in fixed mode
var _S = null                # the state dictionary the snapshot belongs to (new game / load: no interpolation)
var _prev := {}              # entity id -> values before the last update
var _prev_door := {}         # room id -> door opening (dop) before the last update
var _prev_ghost := {}        # ghost id -> [x, y] before the last update
var _g := []                 # global values before the last update
var _saved := []             # [dict, key, real value] triplets swapped in by view_begin

# game_dt: game seconds this frame (real dt x pace). Returns the number of sim updates done.
func advance(sim, game_dt: float) -> int:
	if not fixed:
		acc = 0.0
		alpha = 1.0
		sim.step(game_dt / maxf(1.0, float(sim.speed)))
		return 1
	if sim.S.is_empty() or sim.S.get("lost") or sim.speed <= 0: return 0   # paused: the leftover waits
	acc = minf(acc + game_dt, STEP * 6.0)
	var n := 0
	while acc >= STEP and sim.speed > 0 and not sim.S.get("lost"):
		_capture(sim)
		sim.update(STEP)
		acc -= STEP
		n += 1
		updates += 1
	alpha = clampf(acc / STEP, 0.0, 1.0)
	return n

func _capture(sim) -> void:
	var S: Dictionary = sim.S
	_S = S
	_prev.clear()   # rewritten below for every live entity: the gone ones drop out
	_prev_door.clear()
	_prev_ghost.clear()
	for r in S.rooms:
		var dop = r.get("dop")
		if dop != null: _prev_door[r.id] = dop
	var ghosts = S.get("ghosts")
	if ghosts is Array:
		for g in ghosts: _prev_ghost[g.get("id")] = [g.get("x"), g.get("y")]
	var amb = S.get("ambulance")
	var trip = S.get("partner_trip")
	_g = [S.get("t"), amb, amb.get("phase") if amb is Dictionary else null, amb.get("time") if amb is Dictionary else null,
		trip, trip.get("time") if trip is Dictionary else null]
	for list in [S.pats, S.staff]:
		for e in list:
			var vs = e.get("vs")
			var react = e.get("react")
			var oa = e.get("oa")
			var tr = e.get("transport")
			var cl = e.get("cl")
			_prev[e.id] = [e.get("state"), e.get("x"), e.get("y"), e.get("yaw"), e.get("v"), e.get("t"), e.get("crisis_time"),
				vs, vs.get("t") if vs is Dictionary else null,
				react, react.get("t") if react is Dictionary else null,
				oa, oa.get("t") if oa is Dictionary else null,
				tr, tr.get("unload") if tr is Dictionary else null,
				cl, cl.get("t") if cl is Dictionary else null]

# Call right before view.sync and view_end right after it.
func view_begin(sim) -> void:
	if not fixed or not interpolate or alpha >= 1.0 or not is_same(sim.S, _S) or _g.is_empty(): return
	var S: Dictionary = sim.S
	var a := alpha
	_lerp(S, "t", _g[0], a)
	var amb = S.get("ambulance")
	if amb is Dictionary and is_same(amb, _g[1]) and amb.get("phase") == _g[2]: _lerp(amb, "time", _g[3], a)
	var trip = S.get("partner_trip")
	if trip is Dictionary and is_same(trip, _g[4]): _lerp(trip, "time", _g[5], a)
	for r in S.rooms:
		if _prev_door.has(r.id): _lerp(r, "dop", _prev_door[r.id], a)
	var ghosts = S.get("ghosts")
	if ghosts is Array:
		for g in ghosts:
			var pg = _prev_ghost.get(g.get("id"))
			if pg != null: _lerp_xy(g, pg[0], pg[1], a)
	for list in [S.pats, S.staff]:
		for e in list:
			var p = _prev.get(e.id)
			if p == null or e.get("state") != p[0]: continue
			_lerp_xy(e, p[1], p[2], a)
			var cyaw = e.get("yaw")
			if cyaw != null and p[3] != null and cyaw != p[3]:
				_put(e, "yaw", float(p[3]) + wrapf(float(cyaw) - float(p[3]), -PI, PI) * a)
			_lerp(e, "v", p[4], a)
			_lerp(e, "t", p[5], a)
			_lerp(e, "crisis_time", p[6], a)
			_lerp_in(e, "vs", p[7], p[8], a)
			_lerp_in(e, "react", p[9], p[10], a)
			_lerp_in(e, "oa", p[11], p[12], a)
			_lerp_in(e, "transport", p[13], p[14], a, "unload")
			_lerp_in(e, "cl", p[15], p[16], a)

func view_end() -> void:
	var i := _saved.size() - 3
	while i >= 0:
		_saved[i][_saved[i + 1]] = _saved[i + 2]
		i -= 3
	_saved.clear()

func _lerp_xy(d: Dictionary, px, py, a: float) -> void:
	var cx = d.get("x")
	var cy = d.get("y")
	if cx == null or cy == null or px == null or py == null or (cx == px and cy == py): return
	var dx := float(cx) - float(px)
	var dy := float(cy) - float(py)
	if dx * dx + dy * dy > JUMP2: return
	_put(d, "x", lerpf(float(px), float(cx), a))
	_put(d, "y", lerpf(float(py), float(cy), a))

func _lerp_in(e: Dictionary, sub: String, ref, prev, a: float, key := "t") -> void:
	var d = e.get(sub)
	if d is Dictionary and is_same(d, ref): _lerp(d, key, prev, a)

func _lerp(d: Dictionary, key: String, prev, a: float) -> void:
	var cur = d.get(key)
	if cur == null or prev == null or cur == prev: return
	if not (cur is float or cur is int) or not (prev is float or prev is int): return
	if absf(float(cur) - float(prev)) > TIMER_JUMP: return
	_put(d, key, lerpf(float(prev), float(cur), a))

func _put(d: Dictionary, key: String, value: float) -> void:
	_saved.append(d)
	_saved.append(key)
	_saved.append(d[key])
	d[key] = value
