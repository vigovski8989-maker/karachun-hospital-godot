# Port of game.js (core of «Больница Карачун» 45.1.0). Later patch files (motion, mech, v11..v42)
# extend this class and override methods; super.f() == the captured previous function in the JS patch chains.
class_name SimCore
extends RefCounted

const T := 32
const DAY := 8.0
const MONTH_DAYS := 30
const CONSULTATION_FEE := 350
const SAVE_KEY := "hohotun_trial45_save_v1"
const DIRS := [[0, 1], [1, 0], [0, -1], [-1, 0]]
const FACING := [[1, 0], [0, 1], [-1, 0], [0, -1]]
const FIRST := ["Анна", "Борис", "Вера", "Глеб", "Дина", "Егор", "Жанна", "Илья", "Кира", "Лев", "Мила", "Олег", "Пётр", "Рита", "Семён", "Таня", "Фёдор", "Юля", "Ян", "Зоя"]
const LAST := ["Пилюлькин", "Градусов", "Бинтов", "Шприцев", "Таблеткин", "Сиропов", "Компрессов", "Йодов", "Ваткин", "Пульсов", "Микстуров", "Клизмин"]
const FEM := ["Анна", "Вера", "Дина", "Жанна", "Кира", "Мила", "Рита", "Таня", "Юля", "Зоя"]

var D: Dictionary = {}
var S: Dictionary = {}
var speed: float = 1.0
var dstat = {}   # harness-only death stats (not saved)
var rng = RandomNumberGenerator.new()
var msgs: Array = []          # [{t, text}]
var events: Array = []        # sound/view events: [name, arg]
var errors: Array = []
var ui: Dictionary = {"mode": null, "ghost": null, "sel": null}
var _blk_cache = null

func _init() -> void:
	rng.randomize()

# ---------- helpers (JS semantics) ----------
func rnd(a: float, b: float) -> float: return a + rng.randf() * (b - a)
func ri(a: int, b: int) -> int: return int(floor(rnd(a, b + 1)))
func pick(a: Array): return a[int(floor(rng.randf() * a.size()))]
func rand() -> float: return rng.randf()
# A chance asked at every update. `p` is that of one update of 0.05 s, the longest there is and the one the levels were
# balanced on; shorter updates (more frames a second, a slower game) come more often and get their share of it.
const CHANCE_STEP := .05
func by_chance(p: float, dt: float) -> bool: return rng.randf() < p * (dt / CHANCE_STEP)
func pname() -> String:
	var f: String = pick(FIRST)
	return f + " " + pick(LAST) + ("а" if FEM.has(f) else "")
func L() -> Dictionary: return D.levels[S.lv]
func gnum(o, k: String, def = 0) -> Variant:
	if o is Dictionary and o.has(k) and o[k] != null: return o[k]
	return def
# id → array-index hints. Every hit is re-checked against the live array, so a stale hint
# (an entity added, removed or reordered, or a whole new S after a load) only costs the old
# linear scan. Ids come from S.nid and are unique, so the checked hint is the first match.
var _room_ix := {}
var _staff_ix := {}
var _pat_ix := {}
func room_by_id(id) -> Variant:
	if id == null: return null
	var a: Array = S.rooms
	var numeric := typeof(id) == TYPE_INT or typeof(id) == TYPE_FLOAT
	if numeric:
		var i: int = _room_ix.get(int(id), -1)
		if i >= 0 and i < a.size() and a[i].id == id: return a[i]
	for j in a.size():
		if a[j].id == id:
			if numeric: _room_ix[int(id)] = j
			return a[j]
	return null
func staff_by_id(id) -> Variant:
	if id == null: return null
	var a: Array = S.staff
	var numeric := typeof(id) == TYPE_INT or typeof(id) == TYPE_FLOAT
	if numeric:
		var i: int = _staff_ix.get(int(id), -1)
		if i >= 0 and i < a.size() and a[i].id == id: return a[i]
	for j in a.size():
		if a[j].id == id:
			if numeric: _staff_ix[int(id)] = j
			return a[j]
	return null
func pat_by_id(id) -> Variant:
	if id == null: return null
	var a: Array = S.pats
	var numeric := typeof(id) == TYPE_INT or typeof(id) == TYPE_FLOAT
	if numeric:
		var i: int = _pat_ix.get(int(id), -1)
		if i >= 0 and i < a.size() and a[i].id == id: return a[i]
	for j in a.size():
		if a[j].id == id:
			if numeric:
				if _pat_ix.size() > 4096: _pat_ix.clear()
				_pat_ix[int(id)] = j
			return a[j]
	return null
func rooms_of(t: String) -> Array:
	var o = []
	for r in S.rooms:
		if r.type == t: o.append(r)
	return o
func first_room(t: String) -> Variant:
	for r in S.rooms:
		if r.type == t: return r
	return null
var _re_f0: RegEx
var msg_serial := 0
func msg(t: String, urgent := false, ui_action := "", room_id := -1) -> void:
	if _re_f0 == null:
		_re_f0 = RegEx.new(); _re_f0.compile("(\\d)\\.0(?!\\d)")
	t = _re_f0.sub(t, "$1", true)
	var notice := {"t": S.get("t", 0.0), "text": t, "urgent": urgent}
	if ui_action != "":
		notice.action = ui_action
		notice.room_id = room_id
	msgs.append(notice)
	msg_serial += 1
	if msgs.size() > 200: msgs.pop_front()
func snd(n: String) -> void: events.append(["snd", n])
func cash(category: String, amount: float) -> void:
	S.money += amount
	if not S.has("ledger"): S.ledger = {}
	S.ledger[category] = S.ledger.get(category, 0.0) + amount

func change_reputation(delta: float, reason: String) -> void:
	if is_zero_approx(delta): return
	var before: float = S.rep
	S.rep = clampf(before + delta, 0.0, 1000.0)
	var ledger: Dictionary = S.get_or_add("rep_ledger", {})
	ledger[reason] = float(ledger.get(reason, 0.0)) + float(S.rep) - before

func drm(t: String) -> Dictionary: return D.rooms[t]
func hyp(a: float, b: float) -> float: return sqrt(a * a + b * b)

func load_data(path := "res://data/effective_data.json") -> void:
	var f = FileAccess.open(path, FileAccess.READ)
	var j = JSON.parse_string(f.get_as_text())
	D = j.D
	D.dis = {}
	for d in D.diseases: D.dis[d.id] = d
	consts_loaded(j.consts)

func consts_loaded(_c: Dictionary) -> void: pass

func newGame(li := 0, _quiet := true) -> void:
	var Lv: Dictionary = D.levels[li]
	S = {"lv": li, "w": int(Lv.w), "h": int(Lv.h), "money": Lv.money, "rep": Lv.rep, "t": 0.0, "day": 0, "rooms": [], "items": [], "staff": [], "pats": [], "litter": [], "nid": 1, "spawnT": 8.0, "cured": 0, "deaths": 0, "sent": 0, "won": false, "lost": false, "cands": null, "lastMonth": 0, "earn": 0}
	S.ent = {"x": int(Lv.entX) if Lv.get("entX") != null else int(floor(Lv.w / 2.0)), "y": int(Lv.h) - 1}
	mechInit()
	genCands()
	invBlk()
	msg(Lv.name)

# ---------- grid ----------
func roomAt(x, y) -> Variant:
	for r in S.rooms:
		if x >= r.x and y >= r.y and x < r.x + r.w and y < r.y + r.h: return r
	return null
func isWall(r, x, y) -> bool:
	if r == null: return false
	var edge: bool = x == r.x or y == r.y or x == r.x + r.w - 1 or y == r.y + r.h - 1
	return edge and not (x == r.door.x and y == r.door.y)
func isHole(x, y) -> bool:
	if inLot(x, y): return true
	var hs = L().get("holes")
	if hs == null: return false
	for h in hs:
		if x >= h[0] and y >= h[1] and x < h[0] + h[2] and y < h[1] + h[3]: return true
	return false
func inLot(_x, _y) -> bool: return false
func invBlk() -> void:
	_way_out.clear()
	_blk_cache = null
	_rgrid_sig = ""
	_paths.clear()
	_layout_changed = true
func blk() -> Dictionary:
	if _blk_cache != null and _blk_cache.n == S.nid and _blk_cache.r == S.rooms.size() and _blk_cache.i == S.items.size() and _blk_cache.S == S:
		return _blk_cache.s
	var s = {}
	for r in S.rooms:
		roomLay(r)
		for t in r.it:
			if not t.get("soft", false):
				for tt in tilesOf(t.x, t.y, t.fp): s[int(tt[1]) * S.w + int(tt[0])] = true
	for i in S.items:
		if i.get("fp") == null: i.fp = fpOf(i.type)
		for tt in tilesOf(i.x, i.y, i.fp): s[int(tt[1]) * S.w + int(tt[0])] = true
	_blk_cache = {"s": s, "S": S, "n": S.nid, "r": S.rooms.size(), "i": S.items.size()}
	return s
func walk0(x, y) -> bool:
	if x < 0 or y < 0 or x >= S.w or y >= S.h or isHole(x, y): return false
	return not isWall(roomAt(x, y), x, y)
func walk(x, y) -> bool:
	return walk0(x, y) and not blk().has(int(y) * S.w + int(x))

# room id grid cache for BFS speed
var _rgrid: PackedInt32Array
var _walls: PackedByteArray
var _rgrid_sig = ""
var _paths := {}
func _room_grid() -> PackedInt32Array:
	var sig = str(S.w, "x", S.h, ":", S.rooms.size())
	if sig == _rgrid_sig and _rgrid.size() == S.w * S.h: return _rgrid
	_rgrid = PackedInt32Array(); _rgrid.resize(S.w * S.h); _rgrid.fill(-1)
	for k in S.rooms.size():
		var r = S.rooms[k]
		for y in range(r.y, r.y + r.h):
			for x in range(r.x, r.x + r.w):
				if x >= 0 and y >= 0 and x < S.w and y < S.h and _rgrid[y * S.w + x] < 0: _rgrid[y * S.w + x] = k
	_walls.resize(S.w * S.h)
	var width: int = S.w
	for i in _rgrid.size():
		var x := i % width
		var y := i / width
		var room = S.rooms[_rgrid[i]] if _rgrid[i] >= 0 else null
		_walls[i] = int(isHole(x, y) or isWall(room, x, y))
	_rgrid_sig = sig
	return _rgrid

# Where a walk from the entrance can end: 1 = free tile, 2 = furniture beside one, 0 = no way there. The same steps as
# in path(), over the whole map; worked out when first needed after the grid has changed.
var _way_out := PackedByteArray()
func _way_out_grid() -> PackedByteArray:
	var rg := _room_grid()
	if _way_out.size() == rg.size(): return _way_out
	var W: int = S.w
	var taken := blk()
	_way_out.resize(rg.size()); _way_out.fill(0)
	var q := PackedInt32Array([int(S.ent.y) * W + int(S.ent.x)])
	_way_out[q[0]] = 1
	var i := 0
	while i < q.size():
		var c: int = q[i]; i += 1
		var x: int = c % W
		var y: int = c / W
		for d in DIRS:
			var nx: int = x + d[0]
			var ny: int = y + d[1]
			if nx < 0 or ny < 0 or nx >= W or ny >= S.h: continue
			var n: int = ny * W + nx
			if _way_out[n] or _walls[n]: continue
			if rg[c] != rg[n]:
				var ra = S.rooms[rg[c]] if rg[c] >= 0 else null
				var rb = S.rooms[rg[n]] if rg[n] >= 0 else null
				if not ((ra != null and ra.door.x == x and ra.door.y == y) or (rb != null and rb.door.x == nx and rb.door.y == ny)): continue
			_way_out[n] = 2 if taken.has(n) else 1
			if _way_out[n] == 1: q.append(n)
	return _way_out

# People stand on furniture to water a plant, empty a bin or sit, and furniture can close off a corner of the hall. A
# route that starts on it goes back only to the side with a way to the entrance: nobody could return from the other one.
func path(sx, sy, tx, ty, avoid := Rect2i()) -> Variant:
	sx = int(round(sx)); sy = int(round(sy)); tx = int(tx); ty = int(ty)
	if sx == tx and sy == ty: return []
	var W: int = S.w
	var H: int = S.h
	if sx < 0 or sy < 0 or sx >= W or sy >= H or tx < 0 or ty < 0 or tx >= W or ty >= H: return null
	var key: int = (sy * W + sx) * W * H + ty * W + tx
	var cacheable := not avoid.has_area()
	if cacheable and _paths.has(key):
		var cached = _paths[key]
		return cached.duplicate() if cached != null else null
	if cacheable and _paths.size() >= 256: _paths.clear()
	var rg = _room_grid()
	var prev = PackedInt32Array(); prev.resize(W * H); prev.fill(-1)
	var q = PackedInt32Array([sy * W + sx])
	prev[q[0]] = q[0]
	var B = blk()
	var back := PackedByteArray()   # only for a start on furniture that can be reached from the entrance
	if B.has(q[0]) and _way_out_grid()[q[0]]: back = _way_out
	var i = 0
	while i < q.size():
		var c: int = q[i]; i += 1
		var x: int = c % W
		var y: int = c / W
		if x == tx and y == ty:
			var p = []
			var k = c
			while k != q[0]:
				p.append({"x": k % W, "y": k / W})
				k = prev[k]
			p.reverse()
			if cacheable: _paths[key] = p.duplicate()
			return p
		for d in DIRS:
			var nx: int = x + d[0]
			var ny: int = y + d[1]
			if nx < 0 or ny < 0 or nx >= W or ny >= H: continue
			var n: int = ny * W + nx
			if prev[n] >= 0: continue
			if not cacheable and avoid.has_point(Vector2i(nx, ny)): continue
			if _walls[n] or ((nx != tx or ny != ty) and B.has(n)): continue
			if i == 1 and not back.is_empty() and back[n] == 0: continue
			var ia: int = rg[c]
			var ib: int = rg[n]
			if ia != ib:
				var ra = S.rooms[ia] if ia >= 0 else null
				var rb = S.rooms[ib] if ib >= 0 else null
				if not ((ra != null and ra.door.x == x and ra.door.y == y) or (rb != null and rb.door.x == nx and rb.door.y == ny)): continue
			prev[n] = c
			q.append(n)
	if cacheable: _paths[key] = null
	return null

func doorOut(r) -> Dictionary:
	var d = DIRS[int(r.side)]
	return {"x": r.door.x + d[0], "y": r.door.y + d[1]}

func makeRoom(type: String, x: int, y: int, w: int, h: int, side: int) -> Dictionary:
	var r = {"id": S.nid, "type": type, "x": x, "y": y, "w": w, "h": h, "side": side, "staff": null, "queue": [], "busy": null, "cond": 100, "uses": 0}
	S.nid += 1
	placeDoor(r)
	var l = layout(r)
	r.bad = l == null
	r.it = l.items if l != null else []
	r.sp = l.sp if l != null else {}
	return r

func placeDoor(r) -> void:
	var mx: int = r.x + int(floor(r.w / 2.0))
	var my: int = r.y + int(floor(r.h / 2.0))
	r.door = [{"x": mx, "y": r.y + r.h - 1}, {"x": r.x + r.w - 1, "y": my}, {"x": mx, "y": r.y}, {"x": r.x, "y": my}][int(r.side)]

func inner(r) -> Dictionary: return {"x": r.x + 1, "y": r.y + 1, "w": r.w - 2, "h": r.h - 2}

func items_cover(x, y) -> bool:
	for i in S.items:
		for t in tilesOf(i.x, i.y, i.fp if i.get("fp") != null else fpOf(i.type)):
			if t[0] == x and t[1] == y: return true
	return false

func validRoom(g: Dictionary) -> Variant:
	if g.x < 0 or g.y < 0 or g.x + g.w > S.w or g.y + g.h > S.h - 1: return "За пределами"
	for y in range(g.y, g.y + g.h):
		for x in range(g.x, g.x + g.w):
			if isHole(x, y): return "Нельзя строить здесь"
			if roomAt(x, y): return "Пересечение"
			if items_cover(x, y): return "Мешают предметы"
	var t = makeRoom(g.type, g.x, g.y, g.w, g.h, g.side)
	S.nid -= 1
	if t.bad: return "Мебель не помещается"
	var o = doorOut(t)
	if not walk(o.x, o.y) or roomAt(o.x, o.y): return "Дверь упирается"
	S.rooms.append(t); invBlk()
	var ok = true
	for r in S.rooms:
		var d = doorOut(r)
		if path(S.ent.x, S.ent.y, d.x, d.y) == null and not (d.x == S.ent.x and d.y == S.ent.y): ok = false
	S.rooms.pop_back(); invBlk()
	return null if ok else "Перекрывает проход"

# ---------- staff ----------
func cand_new(k: String, idx := -1) -> Dictionary:
	var slot_idx: int = idx if idx >= 0 else (S.cands[k].size() if S.get("cands") and S.cands.has(k) else 0)
	var sk: int = ri(18, 58) if k in ["doctor", "nurse"] and slot_idx == 0 else ri(24, 94)
	var variant: int = StaffProfiles.next_portrait(self, k, slot_idx)
	var ident: Dictionary = StaffProfiles.roll_staff_identity(self, k, variant)
	var c := {"name": str(ident.name), "sex": str(ident.sex), "portrait": variant, "skill": sk, "salary": int(round(D.staff[k].base * (0.6 + sk / 100.0) / 10.0)) * 10}
	TycoonSystems.decorate_candidate(self, k, slot_idx, c)
	StaffProfiles.ensure_stats(c, k, slot_idx)
	return c
func genCands() -> void:
	S.cands = {}
	for k in D.staff:
		S.cands[k] = []
		for i in 3: S.cands[k].append(cand_new(k, i))

func hire(type: String, i: int) -> Variant:
	if i < 0 or i >= S.cands.get(type, []).size(): return null
	var c = S.cands[type][i]
	if S.rep < hire_reputation(type, c):
		msg("Кандидат ждёт рейтинг клиники не ниже %d." % hire_reputation(type, c))
		return null
	var s = {"id": S.nid, "type": type, "name": c.name, "sex": str(c.get("sex", StaffProfiles.role_sex(type))), "skill": c.skill, "salary": c.salary, "x": float(S.ent.x), "y": float(S.ent.y), "path": [], "state": "idle", "room": null, "fat": 0.0, "task": null, "t": 0.0, "dir": 1, "vs": null, "oa": null}
	s.portrait = StaffProfiles.portrait_variant(c)
	TycoonSystems.apply_hire_trait(s, c)
	if c.get("stats") is Array and c.stats.size() == 3:
		s.stats = c.stats.duplicate()
		s.stats_base_sk = int(c.get("stats_base_sk", c.skill))
	else:
		StaffProfiles.ensure_stats(s, type, i)
	S.nid += 1
	S.staff.append(s)
	S.cands[type][i] = cand_new(type, i)
	var tr_lbl := TycoonSystems.trait_label(s)
	msg(StaffProfiles.staff_type_title(s, type, self) + " " + s.name + ((" (" + tr_lbl + ")") if tr_lbl != "" else "") + " " + StaffProfiles.verb(s, "принят", "принята") + " на работу")
	snd("click")
	return s

func hire_reputation(role: String, candidate: Dictionary) -> int:
	if role not in ["doctor", "nurse"]: return 0
	if candidate.skill >= 85: return 740
	if candidate.skill >= 72: return 600
	if candidate.skill >= 62: return 450
	return 0

func can_work_post(s: Dictionary, post: Dictionary, role := "") -> bool:
	return drm(post.type).get("staff") == (str(s.get("type", "")) if role.is_empty() else role)

func staff_engaged(s) -> bool:
	var room = room_by_id(s.room)
	return (room != null and room.busy != null) or s.get("transport_patient") != null

func may_take_break(s, _post, threshold: float) -> bool:
	return s.fat >= threshold and not staff_engaged(s)

func staff_work_spot_open(spot: Dictionary) -> bool:
	return walk(spot.x, spot.y) or spot.get("pose") == "sit" and walk0(spot.x, spot.y)

func fire(id) -> void:
	var s = staff_by_id(id)
	if s == null: return
	if staff_engaged(s):
		msg("Сотрудник занят пациентом. Дождитесь передачи или окончания лечения.")
		return
	var r = room_by_id(s.room)
	if r: r.staff = null
	clearSeat(s)
	S.staff.erase(s)
	msg(s.name + " " + StaffProfiles.verb(s, "уволен", "уволена"))

func staffReady(r) -> bool:
	if not drm(r.type).get("staff"): return true
	var s = staff_by_id(r.staff)
	if s and not can_work_post(s, r) and not s.get("cover"): return false
	if drm(r.type).get("machine") and r.cond <= 20: return false
	if s == null or s.room != r.id or s.state != "work" or not s.path.is_empty(): return false
	if s.vs and s.vs.ph != "sat": return false
	return staff_at_work_spot(s, r, spotStaff(r))

func staff_at_work_spot(s, room, spot: Dictionary) -> bool:
	var tolerance := .1 if room.type == "pharmacy" else 1.0
	return absf(s.x - spot.x) + absf(s.y - spot.y) <= tolerance

func eff(s) -> float:
	return (0.5 + s.skill / 100.0) * (1.0 - s.fat / 250.0) * TycoonSystems.staff_eff_mul(self, s)

# ---------- movement ----------
func goTo(e, x, y) -> bool:
	var p = path(e.x, e.y, x, y)
	if p == null:
		e.path = []
		return false
	e.path = p
	return true

func move(e, dt: float, sp := 2.2) -> bool:
	if e.path.is_empty(): return true
	var n = e.path[0]
	var dx: float = n.x - e.x
	var dy: float = n.y - e.y
	var d = hyp(dx, dy)
	var st = sp * dt
	if absf(dx) + absf(dy) > .001: e.dir = (0 if dx > 0 else 2) if absf(dx) >= absf(dy) else (1 if dy > 0 else 3)
	if d <= st:
		e.x = float(n.x); e.y = float(n.y)
		e.path.pop_front()
		return e.path.is_empty()
	e.x += dx / d * st
	e.y += dy / d * st
	return false

# A route is planned once, so a room or a bench placed over it would be walked through. invBlk() marks every change of
# the grid and the next update() compares everybody with it:
# - a route that is blocked now is planned again to the same goal from where the walker stands;
# - a body under a new wall or bench, or closed off from the entrance by them, steps to the nearest open tile.
# Nothing else is touched: no random numbers, no new keys, and a route is never just emptied, because an empty path
# means "arrived" (a patient would be treated across the hall, a leaving one would vanish).
var _layout_changed := false
var _settled_blk := {}        # blk() at the last check: what is missing here has been placed since
var _reach: PackedByteArray   # from the entrance: 1 = free tile, 2 = furniture beside one, 0 = no way there

func _settle_walkers() -> void:
	_layout_changed = false
	_flood_from_entrance()
	for e in S.pats + S.staff:
		var caught: bool = not e.get("vs") and _no_place(roundi(e.x), roundi(e.y))
		if caught: _step_to_open(e)
		if caught or _route_blocked(e.path): e.path = _plan_again(e, e.path)
		# a cured patient keeps the way out here while celebrating
		if e.get("react") and not e.get("reactDone") and (caught or _route_blocked(e.react.path)):
			e.react.path = _plan_again(e, e.react.path)
	_settled_blk = blk()

# the same steps as in path(), over the whole map
func _flood_from_entrance() -> void:
	var rg := _room_grid()
	var taken := blk()
	var W: int = S.w
	_reach = PackedByteArray(); _reach.resize(rg.size())
	var q := PackedInt32Array([int(S.ent.y) * W + int(S.ent.x)])
	_reach[q[0]] = 1
	var i := 0
	while i < q.size():
		var c: int = q[i]; i += 1
		var x: int = c % W
		var y: int = c / W
		for d in DIRS:
			var nx: int = x + d[0]
			var ny: int = y + d[1]
			if nx < 0 or ny < 0 or nx >= W or ny >= S.h: continue
			var n: int = ny * W + nx
			if _reach[n] or _walls[n]: continue
			if rg[c] != rg[n] and not (_is_door(rg[c], x, y) or _is_door(rg[n], nx, ny)): continue
			_reach[n] = 2 if taken.has(n) else 1
			if _reach[n] == 1: q.append(n)

func _is_door(room_index: int, x: int, y: int) -> bool:
	return room_index >= 0 and S.rooms[room_index].door.x == x and S.rooms[room_index].door.y == y

# Furniture counts only in the hall and only when it is new: a janitor stands on the tile of the bin he empties, and
# the spots of a room may lie on its own beds and chairs.
func _no_place(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= S.w or y >= S.h: return false
	var k: int = y * S.w + x
	if _rgrid[k] >= 0: return _walls[k] != 0
	return _reach[k] == 0 or (_reach[k] == 2 and not _settled_blk.has(k))

func _route_blocked(route: Array) -> bool:
	for i in route.size():
		var n = route[i]
		if _no_place(n.x, n.y) or (i < route.size() - 1 and blk().has(int(n.y) * S.w + int(n.x))): return true
	return false

func _plan_again(e, route: Array) -> Array:
	if route.is_empty(): return route
	var goal: Dictionary = route.back()
	if _no_place(goal.x, goal.y): goal = _nearest_open(goal.x, goal.y)
	var found = path(e.x, e.y, goal.x, goal.y)
	return found if found != null else route

func _step_to_open(e) -> void:
	var spot := _nearest_open(e.x, e.y)
	e.x = float(spot.x); e.y = float(spot.y)
	e.v = 0.0

# the nearest free tile with a way to the entrance, the hall first if it is as near as the inside of a room
func _nearest_open(x: float, y: float) -> Dictionary:
	var best := []
	for k in _reach.size():
		if _reach[k] != 1: continue
		var tx: int = k % int(S.w)
		var ty: int = k / int(S.w)
		var spot := [hyp(tx - x, ty - y), int(_rgrid[k] >= 0), tx, ty]
		if best.is_empty() or spot < best: best = spot
	return {"x": best[2], "y": best[3]}

# ---------- patients ----------
func spawnPatient() -> Variant:
	var ds0: Array = L().diseases
	var ds1 = []
	for z in ds0:
		if not roomLocked(D.dis[z].cure): ds1.append(z)
	var ds: Array = ds1 if ds1.size() else ds0
	# A working service attracts referrals. The general pool still brings
	# patients who need new departments, including recently unlocked ones.
	var staffed := {}
	for r in S.rooms:
		if staffReady(r): staffed[r.type] = true
	var referrals := ds.filter(func(id): return staffed.has(D.dis[id].cure))
	var dz = pick_arrival_disease(referrals if not referrals.is_empty() and rand() < .65 else ds)
	var ident: Dictionary = StaffProfiles.roll_patient_identity(self, str(dz), int(S.nid))
	var p = {"id": S.nid, "name": str(ident.name), "sex": str(ident.sex), "dis": dz, "x": float(S.ent.x), "y": float(S.ent.y), "path": [], "state": "seek", "need": "reception", "health": 100.0, "pat": 100.0, "cert": 0.0, "known": false, "wait": 0.0, "room": null, "t": 0.0, "thought": null, "hue": ri(0, 360), "wcDone": rand() < .55, "wcAt": rnd(45, 120), "dir": 1, "vs": null, "oa": null, "wantSeat": null}
	S.nid += 1
	S.pats.append(p)
	snd("arrive")
	return p

func pick_arrival_disease(candidates: Array, current_id := -1) -> String:
	var recent: Array[String] = []
	for index in range(S.pats.size() - 1, -1, -1):
		var patient: Dictionary = S.pats[index]
		if patient.id == current_id: continue
		recent.append(str(patient.dis))
		if recent.size() == 2: break
	var varied := candidates.filter(func(id): return not recent.has(id))
	return str(pick(varied if not varied.is_empty() else candidates))

func comfortAt(x, y) -> float:
	var c = 0.0
	for i in S.items:
		if absf(i.x - x) + absf(i.y - y) <= 3:
			var d = D.items[i.type]
			c += gnum(d, "comfort") * (0 if i.type == "plant" and gnum(i, "water", 100) < 30 else 1) + gnum(d, "warm")
	if first_room("toilet") != null: c += 2
	c += TycoonSystems.lighthead_comfort_bonus(self, float(x), float(y))
	return minf(c, 8)

func leave(p, why, rep := 0.0) -> void:
	if p.state not in ["leave", "dead"] and not p.get("story_guest"):
		if p.get("healed") and not p.get("care_reviewed"):
			p.care_reviewed = true
			_record_care_feedback(clampf(float(p.pat) / 100.0, .15, 1.0))
		elif rep > 0.0:
			_record_care_feedback(-.65 if why == "🏠" else -1.0)
	unqueue(p)
	p.wash = false
	p.state = "leave"
	p.thought = why
	if S.get("lvw") == null: S.lvw = {}
	var kk := str(why) + ":" + str(p.get("need"))
	S.lvw[kk] = gnum(S.lvw, kk, 0) + 1
	change_reputation(-rep, "treatment" if why == "😞" else "waiting")
	goTo(p, S.ent.x, S.ent.y)

func unqueue(p) -> void:
	for q in S.rooms:
		if q.type == "toilet" and q.busy == p.id: q.busy = null
	p.wantSeat = null
	releaseBench(p)
	var r = room_by_id(p.room)
	if r:
		r.queue.erase(p.id)
		if r.busy == p.id: r.busy = null
	p.room = null

func _available_bench(p, origin, max_dist: float) -> Dictionary:
	var benches = []
	for b in S.items:
		if b.type == "bench" and absf(b.x - origin.x) + absf(b.y - origin.y) <= max_dist: benches.append(b)
	benches.sort_custom(func(a, b): return absf(a.x - origin.x) + absf(a.y - origin.y) < absf(b.x - origin.x) + absf(b.y - origin.y))
	for b in benches:
		if b.get("occ") == null: b.occ = [0, 0]
		for k in b.occ.size():
			if b.occ[k] and pat_by_id(b.occ[k]) != null: continue
			var dir := int(b.dir) if b.get("dir") != null else 1
			var front := Vector2i(FACING[dir][0], FACING[dir][1])
			var side := Vector2i(-front.y, front.x)
			var seat := Vector2i(int(b.x), int(b.y)) + (Vector2i(0, k) if front.x != 0 else Vector2i(k, 0))
			for delta: Vector2i in [front, side, -side]:
				var entry := seat + delta
				if not walk(entry.x, entry.y) or roomAt(entry.x, entry.y) != null: continue
				var approach = path(p.x, p.y, entry.x, entry.y)
				if approach == null: continue
				b.occ[k] = p.id
				return {"x": seat.x, "y": seat.y, "pose": "sit", "dir": dir, "seat": "bench", "bench": true, "slot": k, "_approach": approach}
	return {}

func _go_wait_spot(p, w: Dictionary) -> void:
	if w.has("_approach"):
		p.path = w._approach
		w.erase("_approach")
		p.wantSeat = w
	else:
		var reachable := goTo(p, w.x, w.y)
		p.wantSeat = w if reachable and w.pose != "stand" else null
		if not reachable and w.get("bench"): releaseBench(p)

func waitSpot(r, p) -> Dictionary:
	var o = doorOut(r)
	var seat := _available_bench(p, o, 7.0)
	if not seat.is_empty(): return seat
	for k in 20:
		var x: int = o.x + ri(-2, 2)
		var y: int = o.y + ri(-2, 2)
		if walk(x, y) and not roomAt(x, y): return {"x": x, "y": y, "pose": "stand", "dir": ri(0, 3)}
	return {"x": o.x, "y": o.y, "pose": "stand", "dir": 1}

func rCap(_r) -> float: return 1.0
func updPatient(p, dt: float) -> void:
	var dz = D.dis[p.dis]
	if p.state == "dead":
		p.t += dt
		return
	if p.state == "vip":
		updVip(p, dt)
		return
	if p.get("inf") and p.need != "epidemiology" and S.get("epi") and rand() < dt * .05:
		for q in S.pats:
			if not q.get("inf") and q.need != "epidemiology" and not q.get("immune") and not q.get("vip") and q.state != "dead" and absf(q.x - p.x) + absf(q.y - p.y) < 1.6:
				q.inf = true
				break
	if p.state != "leave":
		p.health -= dt * 0.12 * (0.5 + dz.diff) * gnum(L(), "decay", 1) * TycoonSystems.decay_mul(self) * (0.65 if icuOn() else 1.0)
		if p.health <= 0:
			die(p, "decay")
			return
	if rand() < dt * .004:
		Sim.Hygiene.spill(self, p, 0)
	if p.state == "seek" or p.state == "queue":
		var c = comfortAt(round(p.x), round(p.y))
		p.pat -= dt * patRate(p, c, dt)
		if p.pat <= 0:
			patLeave(p)
			return
		if rand() < dt * 0.003 and S.items.any(func(i): return i.type == "soda"):
			cash("sales", 15); S.earn += 15
	if p.vs:
		if p.vs.ph == "up": return
		if not ["queue", "treat", "wc2"].has(p.state):
			if p.vs.ph == "sat": leaveSeat(p)
			return
	match p.state:
		"seek": _pat_seek(p, dt)
		"queue": _pat_queue(p, dt)
		"enter":
			var r = room_by_id(p.room)
			if r == null:
				p.state = "seek"; return
			if move(p, dt):
				p.state = "treat"
				p.t = r_dur(p)
				p.tT = p.t
				var sp = spotPatient(r)
				p.dir = sp.dir if sp.get("dir") != null else p.dir
				takeSeat(p, sp)
		"treat":
			var r = room_by_id(p.room)
			if r == null:
				clearSeat(p); p.state = "seek"; return
			if not staffReady(r): return
			var s = treatment_staff(r)
			if p.t > 0: p.t -= dt * (eff(s) if s else 1.0)
			if p.vs and p.vs.ph == "sat" and p.t <= seatT(p.vs.pose, .9): leaveSeat(p)
			if p.t <= 0:
				if p.vs: return
				finish(p, r, s)
		"wc1":
			var tr = room_by_id(p.get("wcRoom"))
			if tr == null:
				p.state = "seek"; p.thought = null; return
			var sp = tr.sp.patient
			if not p.get("wcGo"):
				if not goTo(p, sp.x, sp.y + 1) and not goTo(p, sp.x, sp.y):
					tr.busy = null; p.wcDone = true; p.state = "seek"; return
				p.wcGo = true
			if move(p, dt):
				p.dir = 3
				p.oa = {"act": "lid", "d": 3, "t": 0.0, "T": 1.0}
				p.state = "wcL"
		"wcL", "wcF", "wcD":
			var tr = room_by_id(p.get("wcRoom"))
			var wc = roomItem(tr.sp.patient, "wc") if tr else null
			if tr == null or p.oa == null:
				p.oa = null; p.state = "seek"; return
			var o = p.oa
			o.t += dt
			var q = minf(1.0, o.t / o.T)
			if wc:
				if p.state == "wcL": wc.lid = 0.0 if q < .4 else minf(3, (q - .4) / .6 * 3)
				elif p.state == "wcD": wc.lid = 0.0 if q > .6 else maxf(0, 3 - q / .6 * 3)
			if q < 1: return
			p.oa = null
			if p.state == "wcL":
				p.state = "wc2"
				p.t = 5 + rnd(0, 2)
				takeSeat(p, tr.sp.patient)
			elif p.state == "wcF":
				p.oa = {"act": "lid", "d": 3, "t": 0.0, "T": 1.0, "rev": true}
				p.state = "wcD"
			else:
				var w = tr.sp.get("wash") if tr.sp.get("wash") else tr.sp.patient
				if goTo(p, w.x, w.y):
					p.state = "wc3"
				else:
					tr.busy = null
					p.wcDone = true
					p.state = "seek"
		"wc2":
			var tr = room_by_id(p.get("wcRoom"))
			if tr == null:
				clearSeat(p); p.state = "seek"; return
			if p.vs and p.vs.ph == "down": return
			p.t -= dt
			if p.t <= 0:
				if p.vs:
					if p.vs.ph == "sat": leaveSeat(p)
					return
				var sp = tr.sp.patient
				p.x = float(sp.x); p.y = float(sp.y + 1)
				p.dir = 3
				p.oa = {"act": "flush", "d": 3, "t": 0.0, "T": .9}
				p.state = "wcF"
		"wc3":
			var tr = room_by_id(p.get("wcRoom"))
			if tr == null:
				p.state = "seek"; return
			if move(p, dt):
				var w = tr.sp.get("wash") if tr.sp.get("wash") else tr.sp.patient
				p.dir = w.dir if w.get("dir") != null else 3
				p.wash = true
				p.state = "wc4"
				p.t = 3.2
		"wc4":
			p.t -= dt
			if p.t <= 0:
				var tr = room_by_id(p.get("wcRoom"))
				if tr: tr.busy = null
				p.wash = false
				p.wcDone = true
				p.pat = minf(100, p.pat + 25)
				p.thought = null
				p.state = "seek"
		"leave":
			if move(p, dt):
				_forget_walker(p)
				S.pats.erase(p)

func patient_rooms(p) -> Array: return rooms_of(p.need)

func treatment_staff(room):
	return staff_by_id(room.staff)

func _pat_seek(p, dt: float) -> void:
	var rs := patient_rooms(p)
	if rs.is_empty():
		p.thought = "❓"
		p.wait += dt
		move(p, dt)
		if p.path.is_empty() and by_chance(.02, dt):
			var x = ri(1, S.w - 2)
			var y = ri(S.h - 6, S.h - 2)
			if walk(x, y) and not roomAt(x, y): goTo(p, x, y)
		if p.wait > (60 if p.known else 40):
			msg(p.name + ": нет кабинета «" + drm(p.need).name + "» — " + StaffProfiles.verb(p, "отправлен", "отправлена") + " домой")
			S.sent += 1
			leave(p, "🏠", 3)
		return
	var r = rs[0]
	var best := INF
	for option in rs:
		var door = doorOut(option)
		var travel: float = (absf(door.x - p.x) + absf(door.y - p.y)) / 8.0
		var delay := 0.0 if staffReady(option) else (3.0 if option.staff != null else 10.0)
		var score: float = option.queue.size() / rCap(option) + travel + delay
		if score < best:
			r = option
			best = score
	if p.get("emg"):
		var k: int = r.queue.size()
		while k > 1:
			var q = pat_by_id(r.queue[k - 1])
			if q and q.get("emg"): break
			k -= 1
		r.queue.insert(maxi(mini(1, r.queue.size()), k), p.id)
	else: r.queue.append(p.id)
	p.room = r.id
	p.thought = null
	p.wait = 0.0
	p.state = "queue"
	if not _call_patient(p, r):
		_go_wait_spot(p, waitSpot(r, p))
	if p.get("dir") == null: p.dir = 1

func _call_patient(p, room) -> bool:
	if room.queue.is_empty() or room.queue[0] != p.id or room.busy != null or not staffReady(room): return false
	p.wantSeat = null
	if p.vs:
		if p.vs.ph == "sat": leaveSeat(p)
		return true
	var spot := spotPatient(room)
	if not goTo(p, spot.x, spot.y): return false
	releaseBench(p)
	p.wsp = null
	room.busy = p.id
	p.state = "enter"
	return true

func _take_shared_slot(_p, _room) -> bool: return false
func _advance_waiting(_p, _room, _dt: float) -> bool: return false

func _pat_queue(p, dt: float) -> void:
	var r = room_by_id(p.room)
	if r == null:
		clearSeat(p); p.state = "seek"; return
	if _call_patient(p, r): return
	if _take_shared_slot(p, r): return
	if _advance_waiting(p, r, dt): return
	if not p.vs:
		if p.path.size(): move(p, dt)
		elif p.wantSeat:
			# Old saves or a layout edit can leave a seat reservation with no
			# path. A seat transition starts only once the walker is nearby.
			if absf(p.x - p.wantSeat.x) + absf(p.y - p.wantSeat.y) <= 1.05:
				takeSeat(p, p.wantSeat)
			else:
				releaseBench(p)
			p.wantSeat = null
const R_DUR := {"reception": 3, "gp": 6, "diag": 10, "lab": 7, "pharmacy": 6, "ward": 16, "psych": 12, "pump": 12, "cardio": 13, "surgery": 18, "xray": 9, "genetics": 14, "electro": 11, "reboot": 10, "inflate": 12, "derma": 13}
func r_dur(p) -> float: return float(R_DUR.get(p.need, 8))

func icuOn() -> bool:
	for r in S.rooms:
		if r.type == "icu" and staffReady(r): return true
	return false

func queue_len_of(t: String) -> int:
	var n = 0
	for r in S.rooms:
		if r.type == t: n += r.queue.size()
	return n

func finish(p, r, s) -> void:
	r.busy = null
	r.queue.erase(p.id)
	p.room = null
	var dz = D.dis[p.dis]
	var sk: float = s.skill if s else 50.0
	if p.need == "reception":
		if not p.get("registration_paid"):
			p.registration_paid = true
			var fee := roundi(85.0 * TycoonSystems.price_mul(self))
			cash("patients", fee)
			S.earn += fee
		p.need = "gp"; p.state = "seek"; return
	if p.need == "gp" or drm(p.need).get("diag"):
		if p.need == "gp":
			p.cert += 0.35 + sk / 250.0 - dz.diff * 0.15
			if not p.get("consultation_paid") and r.type == "gp":
				p.consultation_paid = true
				var cfee := roundi(float(CONSULTATION_FEE) * TycoonSystems.price_mul(self))
				cash("patients", cfee)
				S.earn += cfee
		else:
			p.cert += drm(p.need).diag + sk / 400.0 + StaffProfiles.diag_bonus(s)
			var dfee := roundi(100.0 * TycoonSystems.room_fee_mul(self, r))
			cash("patients", dfee); S.earn += dfee
			cash("supplies", -25.0)
		p.cert += RoomAddons.diag_bonus(self, r) + float(TeamCohesion.synergy_for_room(self, r).diag_add)
		if TycoonSystems.room_tier(r) >= 1:
			p.cert += 0.06 * float(TycoonSystems.room_tier(r))
		if s != null:
			var phit := float(TycoonSystems.trait_of(s).get("pat_hit", 0.0))
			if phit > 0.0: p.pat = maxf(5.0, float(p.pat) - phit)
			if TraitBehaviors.has_coffee_boost(self, s):
				p.cert += 0.06 if str(s.get("trait", "")) == "coffee_addict" else 0.03
		p.cert = minf(1.0, p.cert)
		TycoonSystems.check_unmask_diagnosis(self, p, r)
		dz = D.dis[p.dis]
		if p.cert >= 0.8:
			p.known = true
			p.need = dz.cure
			msg(p.name + ": диагноз — " + dz.name)
			lowChanceCheck(p)
		elif p.need != "gp":
			p.need = "gp"
		else:
			var dr := diagRooms()
			if dr.size():
				p.need = dr[0]
			elif p.cert >= 0.5:
				p.known = true; p.need = dz.cure; lowChanceCheck(p)
			else: p.cert += 0.15
		p.state = "seek"
		return
	if drm(r.type).get("machine"):
		var c0: float = r.cond
		r.cond -= maxf(2.0, round(float(ri(8, 15)) * TycoonSystems.room_wear_mul(r, self)))
		if c0 <= 20 and r.cond <= 0: r.cond = 1
		r.uses += 1
		if r.cond <= 0:
			explode(r); return
	var ch = cureChance(p, s)
	cash("supplies", -roundf(float(dz.fee) * (.10 if drm(r.type).get("machine") else .065)))
	if rand() < ch:
		if not start_recovery(p, r, s): complete_treatment(p, r, s)
		return
	if s: s.cases_failed = int(s.get("cases_failed", 0)) + 1
	if TycoonSystems.try_botched_mutation(self, p, r): return
	if rand() < gnum(L(), "failDeath", .5) and not (icuOn() and rand() < .5):
		msg("💀 Лечение «" + dz.name + "» не удалось: " + p.name + " " + StaffProfiles.verb(p, "не выжил", "не выжила"))
		die(p, "fail")
	else:
		msg("Лечение не помогло: " + p.name + " уходит " + StaffProfiles.verb(p, "недовольным", "недовольной"))
		leave(p, "😞", 6)

func start_recovery(_p, _room, _staff) -> bool: return false

func complete_treatment(p, r, s) -> void:
	if p.get("healed"): return
	if s: s.cases_cured = int(s.get("cases_cured", 0)) + 1
	p.healed = true
	var dz: Dictionary = D.dis[p.dis]
	var fee_paid := roundi(float(dz.fee) * TycoonSystems.room_fee_mul(self, r))
	cash("patients", fee_paid)
	S.earn += fee_paid
	S.cured += 1
	if p.get("emg") and S.get("em"): S.em.cured += 1
	p.inf = false
	var rep_gain := 5 if TycoonSystems.price_mul(self) < .95 else (4 + TycoonSystems.room_tier(r))
	if S.rep < 500.0 and p.pat >= 48.0: rep_gain += 1
	change_reputation(rep_gain, "treatment")
	snd("cash")
	var tip_bonus: int = TraitBehaviors.on_patient_cured_bonus(self, p)
	msg(p.name + " " + StaffProfiles.verb(p, "вылечен", "вылечена") + " от «" + dz.name + "» +$" + str(fee_paid + tip_bonus))
	TycoonSystems.on_shady_cure(self, p, r)
	events.append(["healed", p.id])
	leave(p, "😊")

func die(p, why := "x") -> void:
	if p.state == "dead": return
	if not p.get("story_guest"): _record_care_feedback(-1.4)
	clearSeat(p)
	p.path = []
	if S.get("dl") == null: S.dl = {}
	S.dl[why] = gnum(S.dl, why, 0) + 1
	dstat[str(why) + ":" + str(p.get("need")) + ":" + str(p.get("state"))] = dstat.get(str(why) + ":" + str(p.get("need")) + ":" + str(p.get("state")), 0) + 1
	unqueue(p)
	p.state = "dead"
	p.t = 0.0
	S.deaths += 1
	change_reputation(-15, "losses")
	snd("bad")
	events.append(["died", p.id])
	msg("☠ " + p.name + " " + StaffProfiles.verb(p, "скончался", "скончалась") + "… Репутация падает")

func explode(r) -> void:
	snd("boom")
	var orig_cost: float = gnum(r, "cost", drm(r.type).cost)
	var rebuild_cost: int = maxi(500, int(round(orig_cost * 0.65 / 50.0)) * 50)
	var ruin := {
		"id": int(r.id),
		"type": str(r.type),
		"x": int(r.x),
		"y": int(r.y),
		"w": int(r.w),
		"h": int(r.h),
		"side": int(r.side),
		"tier": int(r.get("tier", 0)),
		"paint": str(r.get("paint", "")),
		"planned_service": bool(r.get("planned_service", false)),
		"rebuild_cost": rebuild_cost,
	}
	var ruins: Array = S.get_or_add("ruins", [])
	for ri_idx in range(ruins.size() - 1, -1, -1):
		var old_r: Dictionary = ruins[ri_idx]
		if int(old_r.x) < int(r.x) + int(r.w) and int(old_r.x) + int(old_r.w) > int(r.x) and int(old_r.y) < int(r.y) + int(r.h) and int(old_r.y) + int(old_r.h) > int(r.y):
			ruins.remove_at(ri_idx)
	ruins.append(ruin)
	events.append(["explode", r.id])
	events.append(["explode_at", [float(r.x) + float(r.w) * 0.5, float(r.y) + float(r.h) * 0.5, int(r.id)]])
	msg("💥 Аппарат в «" + drm(r.type).name + "» взорвался! Завалы можно восстановить в 1 клик.")
	change_reputation(-25, "equipment")
	var rf = int(round(orig_cost * .3))
	cash("grants", rf)
	msg("Страховка: +$" + str(rf) + ". Пациенты эвакуированы")
	TycoonSystems.spawn_ghost(self, float(r.x + r.w * 0.5), float(r.y + r.h * 0.5), drm(r.type).name, true)
	for p in S.pats:
		if p.room == r.id:
			clearSeat(p); unqueue(p); p.vs = null; p.state = "seek"
	var s = staff_by_id(r.staff)
	if s:
		clearSeat(s); s.room = null; s.state = "idle"
	S.rooms.erase(r)
	invBlk()

# ---------- staff AI ----------
func updStaff(s, dt: float) -> void:
	if s.type == "handyman":
		updHandy(s, dt); return
	if s.vs and s.vs.ph == "up": return
	var r = room_by_id(s.room)
	if r == null and s.room != null:
		clearSeat(s); s.room = null; s.state = "idle"
	if s.vs and s.state == "idle":
		if s.vs.ph == "sat": leaveSeat(s)
		return
	match s.state:
		"idle":
			var cand = []
			for q in S.rooms:
				if q.staff == null and can_work_post(s, q) and not (q.type == "research" and resDone()): cand.append(q)
			if cand.size():
				cand.sort_custom(func(a, b): return hyp(a.x - s.x, a.y - s.y) < hyp(b.x - s.x, b.y - s.y))
				for post in cand:
					var p := spotStaff(post)
					if not staff_work_spot_open(p) or not goTo(s, p.x, p.y): continue
					r = post
					r.staff = s.id
					s.room = r.id
					s.state = "goto"
					break
			else:
				move(s, dt)
				if not s.path.is_empty(): return
				var occupied = roomAt(roundi(s.x), roundi(s.y))
				if occupied and occupied.type != "staffroom":
					var outside := doorOut(occupied)
					goTo(s, outside.x, outside.y)
				elif by_chance(.01, dt):
					var x = ri(1, S.w - 2)
					var y = ri(1, S.h - 2)
					if walk(x, y) and not roomAt(x, y): goTo(s, x, y)
		"goto":
			if r and s.path.is_empty():
				var target := spotStaff(r)
				if not staff_at_work_spot(s, r, target) and not goTo(s, target.x, target.y):
					if r.staff == s.id: r.staff = null
					s.room = null
					s.state = "idle"
					return
			if move(s, dt):
				s.state = "work"
				var rr = r if r else room_by_id(s.room)
				var p = spotStaff(rr) if rr else {"x": s.x, "y": s.y, "dir": 1, "pose": "stand"}
				s.dir = p.dir if p.get("dir") != null else 1
				takeSeat(s, p)
		"work":
			if r and r.staff == s.id and not s.vs and s.path.is_empty():
				var target := spotStaff(r)
				if not staff_at_work_spot(s, r, target):
					if goTo(s, target.x, target.y): s.state = "goto"
					else:
						r.staff = null
						s.room = null
						s.state = "idle"
					return
				if target.get("pose") == "sit" and (s.fat < 90 or first_room("staffroom") == null or r.busy != null):
					takeSeat(s, target)
			var clinical_load := .50 if r and r.busy != null else .15
			if r and r.type in ["reception", "gp", "paygp", "pharmacy", "diag", "lab"]: clinical_load *= .58
			s.fat = minf(100, s.fat + dt * clinical_load * TycoonSystems.staff_fat_mul(s) * RoomAddons.fatigue_mul(self, r) * float(TeamCohesion.synergy_for_room(self, r).fat_mul))
			var sr = first_room("staffroom")
			var fat_lim := 82.0 if str(s.get("trait", "")) == "coffee_addict" else 90.0
			var service_waiting: bool = r != null and r.type in ["reception", "gp", "paygp", "pharmacy", "diag", "lab"] and not r.queue.is_empty()
			if sr and r and may_take_break(s, r, fat_lim) and (not service_waiting or s.fat >= 97.0):
				if s.vs:
					if s.vs.ph == "sat": leaveSeat(s)
					return
				var cspot: Dictionary = RoomAddons.pick_free_coffee_spot(self, sr, s)
				handOver(s, r)
				if not cspot.is_empty() and goTo(s, int(cspot.x), int(cspot.y)):
					s.coffee_tx = int(cspot.x)
					s.coffee_ty = int(cspot.y)
					s.coffee_dir = int(cspot.face_dir)
					s.state = "tocoffee"
				else:
					var p = restSpot(sr, s)
					goTo(s, p.x, p.y)
					s.state = "torest"
		"tocoffee":
			var sr = first_room("staffroom")
			if sr == null:
				s.erase("coffee_tx"); s.erase("coffee_ty"); s.erase("coffee_dir")
				s.state = "idle"; return
			if move(s, dt):
				var cdir: int = int(s.get("coffee_dir", 3))
				s.dir = cdir
				s.oa = {"act": "coffee", "d": cdir, "t": 0.0, "T": 3.2}
				s.state = "coffee"
		"coffee":
			var sr = first_room("staffroom")
			var cdir2: int = int(s.get("coffee_dir", 3))
			if s.oa == null: s.oa = {"act": "coffee", "d": cdir2, "t": 0.0, "T": 3.2}
			s.oa.t += dt
			s.fat = maxf(0, s.fat - dt * 4)
			if sr == null:
				s.oa = null; s.erase("coffee_tx"); s.erase("coffee_ty"); s.erase("coffee_dir")
				s.state = "idle"; return
			if s.oa.t >= s.oa.T:
				s.oa = null
				s.erase("coffee_tx"); s.erase("coffee_ty"); s.erase("coffee_dir")
				if TraitBehaviors.on_coffee_finished(self, s):
					return
				var p = restSpot(sr, s)
				goTo(s, p.x, p.y)
				s.state = "torest"
		"torest":
			var sr = first_room("staffroom")
			if sr == null:
				s.state = "idle"; return
			if move(s, dt):
				s.state = "rest"
				s.t = 0.0
				takeSeat(s, restSpot(sr, s))
		"rest":
			if s.vs and s.vs.ph == "down": return
			var rest_mul: float = (1.40 if str(s.get("trait", "")) == "tireless" else 1.0) * RoomAddons.rest_speed_mul(self, first_room("staffroom"))
			s.fat = maxf(0, s.fat - dt * 8 * rest_mul * v24Spd(rCap(first_room("staffroom"))))
			if s.fat <= 0:
				if s.vs:
					if s.vs.ph == "sat": leaveSeat(s)
					return
				s.restKey = null
				if r:
					var p = spotStaff(r)
					goTo(s, p.x, p.y)
					s.state = "goto"
				else: s.state = "idle"

# 1.0.0: where a janitor stands to clean a toilet (the tile in front of the bowl, like a visitor)
func wcCleanSpot(r) -> Variant:
	var sp = r.get("sp").get("patient") if r.get("sp") else null
	if sp == null: return null
	if walk(sp.x, sp.y + 1): return {"x": int(sp.x), "y": int(sp.y) + 1}
	return {"x": int(sp.x), "y": int(sp.y)}

func task_taken(o) -> bool:
	for h in S.staff:
		if h.get("task") and is_same(h.task.o, o): return true
	return false

func updHandy(s, dt: float) -> void:
	match s.state:
		"tocoffee":
			var sr_h = first_room("staffroom")
			if sr_h == null:
				s.state = "idle"; return
			if move(s, dt):
				s.dir = 3
				s.oa = {"act": "coffee", "d": 3, "t": 0.0, "T": 3.0}
				s.state = "coffee"
		"coffee":
			var sr_h2 = first_room("staffroom")
			if s.oa == null: s.oa = {"act": "coffee", "d": 3, "t": 0.0, "T": 3.0}
			s.oa.t += dt
			s.fat = maxf(0, s.fat - dt * 5)
			if sr_h2 == null:
				s.oa = null; s.state = "idle"; return
			if s.oa.t >= s.oa.T:
				s.oa = null
				TraitBehaviors.on_coffee_finished(self, s)
				s.state = "idle"
		"idle":
			# lambdas capture locals by value in GDScript -> keep the running best in a shared dict
			var acc = {"best": null, "bd": 1e9}
			var cons = func(x, y, k, o):
				var d: float = hyp(x - s.x, y - s.y) + (-80.0 if k == "fix" else (-40.0 if k == "wc" else 0.0))
				if k == "clean": d -= (Sim.Hygiene.litter_weight(o) - 1.0) * 8.0
				if d < acc.bd:
					if path(s.x, s.y, x, y) == null: return
					acc.bd = d; acc.best = {"k": k, "o": o, "x": x, "y": y}
			for r in S.rooms:
				var planned: bool = r.get("planned_service", false) and r.cond < 90 and r.cond >= 70 and r.busy == null and r.queue.is_empty()
				if drm(r.type).get("machine") and (r.cond < 70 or planned) and not S.staff.any(func(h): return h.get("task") and h.task.k == "fix" and h.task.o == r.id):
					var q = spotStaff(r)
					cons.call(q.x, q.y, "planned" if planned else "fix", r.id)
			for l in S.litter:
				if not task_taken(l): cons.call(int(round(l.x)), int(round(l.y)), "clean", l)
			# 1.0.0: a dirty toilet (after a diarrhea patient) is cleaned before ordinary litter
			for r in S.rooms:
				if r.type == "toilet" and r.get("dirty") and r.busy == null and not task_taken(r):
					var wq = wcCleanSpot(r)
					if wq: cons.call(wq.x, wq.y, "wc", r)
			for it in S.items:
				if it.type == "bin" and gnum(it, "fill", 0) >= 80 and not task_taken(it):
					for direction in DIRS:
						var bx: int = int(it.x) + direction[0]
						var by: int = int(it.y) + direction[1]
						if walk(bx, by): cons.call(bx, by, "bin", it)
				if it.type == "plant" and gnum(it, "water", 100) < 50 and not task_taken(it): cons.call(it.x, it.y, "water", it)
			var best = acc.best
			if best and goTo(s, best.x, best.y):
				if best.k == "planned":
					best.k = "fix"
					best.planned = true
				s.task = best
				s.state = "goto"
			else:
				move(s, dt)
				if s.path.is_empty() and by_chance(.01, dt):
					var x = ri(1, S.w - 2)
					var y = ri(1, S.h - 2)
					if walk(x, y) and not roomAt(x, y): goTo(s, x, y)
		"goto":
			if move(s, dt):
				s.state = "do"
				s.t = 4.0 if s.task.k == "fix" else (4.5 if s.task.k == "wc" else 1.5)
				if s.task.k == "clean": s.t += Sim.Hygiene.litter_weight(s.task.o) - 1.0
		"do":
			s.t -= dt * eff(s)
			if s.t <= 0:
				var k = s.task
				if k.k == "fix":
					var r = room_by_id(k.o)
					if r: r.cond = 100
				elif k.k == "clean": S.litter.erase(k.o)
				elif k.k == "wc": Sim.Hygiene.clean_toilet(k.o)
				elif k.k == "bin": k.o.fill = 0.0
				else: k.o.water = 100.0
				s.task = null
				s.state = "idle"
				s.fat = minf(100, s.fat + 3)

# ---------- world loop ----------
func _index_walkers() -> bool: return false
func _refresh_walker(_entity) -> void: pass
func _forget_walker(_entity) -> void: pass

func update(dt: float) -> void:
	if _layout_changed: _settle_walkers()
	S.t += dt
	var nd = int(floor(S.t / DAY))
	if nd != S.day:
		S.day = nd
		onDay()
	S.spawnT -= dt
	if S.spawnT <= 0:
		if may_admit_walk_in():
			S.spawnT = L().spawnEvery / arrival_rate_factor() * rnd(.87, 1.13)
			spawnPatient()
		else:
			S.spawnT = 3.0
	for it in S.items:
		if it.type == "plant": it.water = maxf(0, gnum(it, "water", 100) - dt * 0.15)
	var indexed := _index_walkers()
	for p in S.pats.duplicate():
		updPatient(p, dt)
		if indexed: _refresh_walker(p)
	S.pats = S.pats.filter(func(p): return not (p.state == "dead" and p.t > 3))
	for s in S.staff.duplicate():
		updStaff(s, dt)
		if indexed: _refresh_walker(s)
	for e in S.pats: tickVs(e, dt)
	for e in S.staff: tickVs(e, dt)
	tickDoors(dt)
	mechTick(dt)
	checkEnd()

func onDay() -> void:
	mechDay()
	v11Day()
	v11Day2()
	v12Day()
	if S.day % MONTH_DAYS == 0:
		var payroll := 0
		for s in S.staff:
			payroll += int(s.salary) - clampi(int(s.get("pay_deduction", 0)), 0, int(s.salary))
			s.erase("pay_deduction")
		var maintenance := monthly_maintenance()
		cash("salary", -payroll)
		cash("maintenance", -maintenance)
		var sal := payroll + maintenance
		msg("📆 Новый месяц: зарплаты и содержание −$" + str(sal), true)
		snd("pa")
		genCands()
		events.append(["autosave", null])

func monthly_maintenance(extra_slots := 0) -> int:
	var cost: int = (S.rooms.size() + extra_slots) * 50
	for r in S.rooms:
		if r.get("bed_parent"):
			cost -= 50
			continue
		if drm(r.type).get("machine"): cost += 35
		cost += 20 * TycoonSystems.room_tier(r)
	return cost

func _record_care_feedback(outcome: float) -> void:
	S.care_feedback = clampf(gnum(S, "care_feedback") * .92 + outcome * .08, -1.0, 1.0)

func care_demand_bonus() -> float:
	return clampf(gnum(S, "care_feedback"), -1.0, 1.0) * .12

func arrival_rate_factor() -> float:
	var opening := lerpf(.38, 1.0, smoothstep(0.0, 24.0, float(S.day)))
	var trust := lerpf(.32, 1.38, smoothstep(150.0, 850.0, float(S.rep)))
	return opening * trust * (1.0 + care_demand_bonus())

func may_admit_walk_in() -> bool:
	if S.has("challenge") or S.get("sandbox"): return true
	var elapsed := float(S.day)
	var opening := smoothstep(0.0, 32.0, elapsed)
	var capacity := roundi(lerpf(3.0, 8.0, opening)) if int(S.lv) == 0 else roundi(lerpf(4.0, 10.0, opening))
	var intake := 0
	var backlog := 0
	for room in S.rooms:
		if room.type not in ["reception", "gp", "pharmacy", "lab"]: continue
		if staffReady(room): intake += 1
		backlog += maxi(0, room.queue.size() - int(room.busy != null))
	capacity += mini(12, maxi(0, intake - 3) * 2)
	var active := 0
	for p in S.pats:
		if p.state not in ["leave", "dead", "gone"]: active += 1
	return active < capacity and backlog < maxi(3, capacity - 2)

func checkEnd() -> void:
	if S.won or S.lost: return
	if S.get("sandbox"): return
	var g = L().goals
	var l = L().lose
	if S.cured >= g.cured and netCash() >= g.money and S.rep >= g.rep and (not g.get("value") or hospValue() >= g.value):
		S.won = true
		speed = 0
		snd("win")
		events.append(["won", S.lv])
	elif gnum(S, "bk", 0) >= MONTH_DAYS * 2 or S.deaths >= l.deaths or S.rep < l.rep:
		S.lost = true
		speed = 0
		snd("bad")
		events.append(["lost", loss_reason()])

func loss_reason() -> String:
	if gnum(S, "bk", 0) >= MONTH_DAYS * 2: return "Больница обанкротилась: 2 месяца с долгом больше $10 000."
	if S.deaths >= L().lose.deaths: return "Слишком много смертей."
	return "Репутация упала ниже плинтуса."

# ---------- hooks implemented by patch layers ----------
func mechInit() -> void: pass
func mechTick(_dt: float) -> void: pass
func mechDay() -> void: pass
func v11Day() -> void: pass
func v11Day2() -> void: pass
func v12Day() -> void: pass
func roomLocked(_t) -> bool: return false
func resDone() -> bool: return false
func hospValue() -> float: return 0.0
func netCash() -> float: return S.money
func updVip(_p, _dt: float) -> void: pass
func patRate(_p, c, _dt) -> float: return 0.35 * (1 - c / 12.0)
func patLeave(p) -> void:
	msg(p.name + " " + StaffProfiles.verb(p, "ушёл", "ушла") + ", не дождавшись"); leave(p, "😠", 5); snd("bad")
func lowChanceCheck(_p) -> void: pass
func cureChance(_p, _s = null) -> float: return 0.8
func diagRooms() -> Array: return []
func handOver(_s, _r) -> void: pass
func v24Spd(_c) -> float: return 1.0
func seatT(pose, def: float) -> float: return def
func roomLay(r) -> Variant: return r
func layout(_r) -> Variant: return {"items": [], "sp": {}}
func tilesOf(x, y, fp) -> Array:
	var o = []
	var w: int = fp[0] if fp else 1
	var h: int = fp[1] if fp else 1
	for dy in h:
		for dx in w: o.append([int(x) + dx, int(y) + dy])
	return o
func fpOf(_t) -> Array: return [1, 1]
func spotPatient(r) -> Dictionary: return {"x": r.door.x, "y": r.door.y, "pose": "stand", "dir": 1}
func spotStaff(r) -> Dictionary: return {"x": r.door.x, "y": r.door.y, "pose": "stand", "dir": 1}
func restSpot(sr, _me) -> Dictionary: return spotStaff(sr)
func takeSeat(_e, _sp) -> void: pass
func leaveSeat(_e) -> void: pass
func clearSeat(_e) -> void: pass
func releaseBench(_p) -> void: pass
func roomItem(_sp, _k) -> Variant: return null
func tickVs(_e, _dt: float) -> void: pass
func tickDoors(_dt: float) -> void: pass

# ---------- player actions (UI layer calls these) ----------
func roomBuildCost(g: Dictionary) -> int:
	var d = drm(g.type)
	return int(d.cost + (g.w * g.h - (d.min[0] + 2) * (d.min[1] + 2)) * 30)

func gsz_clamp(g: Dictionary, dw: int, dh: int) -> void:
	var m = drm(g.type).min
	g.w = maxi(m[0] + 2, mini(12, g.w + dw))
	g.h = maxi(m[1] + 2, mini(12, g.h + dh))

# gok(): returns null on success or error string
func buildRoom(g: Dictionary) -> Variant:
	var bad = ("откроется по миссии во «Входящих»" if LevelMissions.is_room_locked(self, str(g.type)) else ("не исследовано" if roomLocked(g.type) else validRoom(g)))
	if bad:
		msg("Нельзя: " + bad); snd("bad"); return bad
	var cost = roomBuildCost(g)
	if S.money < cost:
		msg("Недостаточно денег"); return "Недостаточно денег"
	cash("building", -cost)
	var nr = makeRoom(g.type, g.x, g.y, g.w, g.h, g.side)
	nr.cost = cost
	S.rooms.append(nr)
	invBlk()
	snd("build")
	var d = drm(g.type)
	msg("Построено: " + d.name + ((" — наймите: " + D.staff[d.staff].name) if d.get("staff") else ""))
	for p in S.pats:
		if p.state == "queue" or p.state == "seek": p.path = []
	after_build(nr)
	LevelMissions.tick(self)
	return null

func after_build(_r) -> void: pass

func room_entrance_open(room) -> bool:
	var outside := doorOut(room)
	# Pathfinding allows a blocked last tile for actions such as using furniture.
	return walk(outside.x, outside.y) and path(S.ent.x, S.ent.y, outside.x, outside.y) != null

func paths_ok() -> bool:
	return S.rooms.all(room_entrance_open)

func placeItem(type: String, x: int, y: int, _dir = null) -> Variant:
	var d = D.items[type]
	var fp = fpOf(type)
	for t in tilesOf(x, y, fp):
		var tx: int = t[0]; var ty: int = t[1]
		if tx < 0 or ty < 0 or tx >= S.w or ty >= S.h - 1 or isHole(tx, ty) or roomAt(tx, ty) or blk().has(ty * S.w + tx):
			msg("Сюда нельзя"); snd("bad"); return null
	if S.money < d.cost:
		msg("Недостаточно денег"); return null
	var it = {"type": type, "x": x, "y": y, "fp": fp, "water": 100.0}
	if type == "bench": it.occ = [0, 0]
	S.items.append(it)
	invBlk()
	if not paths_ok():
		S.items.pop_back(); invBlk()
		msg("Это перекроет проход"); snd("bad"); return null
	cash("building", -d.cost)
	snd("build")
	return it

func sellRoom(id) -> void:
	var r = room_by_id(id)
	if r == null: return
	var o = doorOut(r)
	for p in S.pats:
		if p.room == r.id or p.get("wcRoom") == r.id:
			clearSeat(p); unqueue(p); p.state = "seek"
			p.x = float(o.x); p.y = float(o.y); p.path = []
	var s = staff_by_id(r.staff)
	if s:
		clearSeat(s); s.room = null; s.state = "idle"
		s.x = float(o.x); s.y = float(o.y); s.path = []
	for s2 in S.staff:
		if roomAt(int(round(s2.x)), int(round(s2.y))) == r:
			clearSeat(s2)
			s2.x = float(o.x); s2.y = float(o.y); s2.path = []
			if ["rest", "torest", "coffee", "tocoffee"].has(s2.state):
				s2.oa = null; s2.state = "idle"
	if not r.get("par") or room_by_id(r.par) == null: cash("building", round(gnum(r, "cost", drm(r.type).cost) / 2.0))
	S.rooms.erase(r)
	invBlk()
	msg("Кабинет продан")

func leavePat(id) -> void:
	var p = pat_by_id(id)
	if p:
		if p.state in ["stretcher", "ambulance_walkout", "partner_wait", "partner_board"]: return
		if p.get("inf") and S.get("epi"):
			cash("fines", -1500)
			change_reputation(-8, "infection")
			msg("🦠 Заразного отправили домой: штраф −$1500"); snd("bad")
		S.sent += 1
		leave(p, "🏠", 2)

func vacc(id) -> void:
	var p = pat_by_id(id)
	if p == null: return
	if S.money < 200:
		msg("Недостаточно денег"); return
	cash("service", -200)
	p.inf = false; p.immune = true
	msg("💉 " + p.name + " вакцинирован(а)")

# ---------- save/load (JSON compatible with 45.x {S, v:1}) ----------
func save_json() -> String:
	return JSON.stringify({"S": S, "v": 1})

func load_state(st: Dictionary) -> void:
	S = st
	fix_ints()
	if S.get("mt") == null:
		mechInit()
	else:
		S.merge({"lots": [], "unl": {}, "rp": 0.0, "loan": 0, "em": null, "epi": null, "vip": null, "quake": null})
	S.merge({"sent": 0, "earn": 0, "lastMonth": 0})
	if not S.get("cands"):
		genCands()
	else:
		for type in D.staff:
			if not S.cands.has(type): S.cands[type] = [cand_new(type, 0), cand_new(type, 1), cand_new(type, 2)]
			else:
				for ci in S.cands[type].size():
					S.cands[type][ci].get_or_add("portrait", StaffProfiles.portrait_variant(S.cands[type][ci]))
					TycoonSystems.decorate_candidate(self, type, ci, S.cands[type][ci])
	invBlk()
	for r in S.rooms:
		r.merge({"staff": null, "busy": null, "cond": 100, "uses": 0})
		if r.get("sp") == null or r.get("it") == null:
			var l = layout(r)
			r.it = l.items if l != null else []
			r.sp = l.sp if l != null else {}
	var treatments := {}
	for p in S.pats:
		p.merge({"dir": 1, "room": null, "vs": null, "oa": null, "wcDone": false, "thought": null})
		p.path = []; p.wash = false; p.wantSeat = null
		var r = room_by_id(p.room) if p.state == "treat" else null
		if r and r.type == p.need and (r.busy == null or r.busy == p.id) and not treatments.has(r.id):
			treatments[r.id] = p.id
			continue
		p.vs = null
		if p.state in ["queue", "enter", "treat", "wc1", "wc2", "wc3", "wc4", "wcL", "wcF", "wcD"]:
			p.oa = null; p.state = "seek"; p.room = null
		elif p.state == "leave":
			goTo(p, S.ent.x, S.ent.y)
	for b in S.items:
		if b.get("occ") != null: b.occ = [0, 0]
	for r in S.rooms:
		r.busy = treatments.get(r.id)
		r.queue = [r.busy] if r.busy != null else []
	for s in S.staff:
		s.merge({"dir": 1, "room": null, "vs": null, "oa": null})
		s.path = []; s.wash = false
		var r = room_by_id(s.room)
		if s.state == "work" and r and r.staff == s.id and treatments.has(r.id): continue
		s.vs = null
		if s.state == "coffee" or s.state == "tocoffee": s.oa = null
		if ["work", "goto", "torest", "rest", "coffee", "tocoffee"].has(s.state):
			s.state = "goto"; s.restKey = null
		if r and s.type != "handyman":
			var p = spotStaff(r)
			goTo(s, p.x, p.y)
		if s.type == "handyman":
			s.task = null; s.state = "idle"
	after_load()
	_settled_blk = blk()   # furniture that came with the save is not new: a patient gets up from his bench as usual
	msg("📂 Игра загружена")

func after_load() -> void: pass

const INT_KEYS := ["id", "lv", "w", "h", "x", "y", "nid", "day", "side", "room", "staff", "busy", "cured", "deaths", "sent", "dir", "wcRoom", "slot", "par", "bed_parent", "nS", "tier", "stars", "vip_id"]
# JSON numbers come back as float; ids/coords must be int for == and dictionary keys
func fix_ints(o = null) -> void:
	if o == null: o = S
	if o is Dictionary:
		for k in o.keys():
			var v = o[k]
			if v is float and INT_KEYS.has(k) and v == floor(v): o[k] = int(v)
			elif v is Dictionary or v is Array: fix_ints(v)
			if k == "queue" and v is Array:
				for i in v.size():
					if v[i] is float: v[i] = int(v[i])
			if k == "occ" and v is Array:
				for i in v.size():
					if v[i] is float: v[i] = int(v[i])
	elif o is Array:
		for v in o:
			if v is Dictionary or v is Array: fix_ints(v)
