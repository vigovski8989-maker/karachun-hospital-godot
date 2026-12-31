# Port of review/build46/ap.js (45.x autoplayer): only the game's own build/hire/item/vacc/buyOrgan paths, real costs, no stat injection.
class_name AutoPlayer
extends RefCounted

var sim: Sim
var st = {"log": [], "built": {}, "fails": {}}
var placement_key := ""
var failed_placements := {}
var compact := false
# Leave two tiles between rooms where there is space, as a person does. Off, rooms stand wall to wall, the way to the lab
# is 2.6 times the straight line and levels 5-12 are lost for want of money, not because of their goals.
var corridors := false

func _init(s: Sim) -> void: sim = s

func RES() -> int:
	var forecast := sim.payroll_forecast()
	var payroll := int(forecast.wages + forecast.maintenance + forecast.interest)
	return 3000 + (payroll * 2 if compact else payroll)
func count(t: String) -> int: return sim.rooms_of(t).filter(func(r): return not r.get("par")).size()

func tryBuild(t: String, big := false, reserve := -1, bign := 1) -> bool:
	var S = sim.S
	if sim.roomLocked(t): return false
	var d = sim.drm(t)
	if not sim.canStartRoom(t): return false
	var w: int = d.min[0] + 2
	var h: int = d.min[1] + 2
	if big:
		var g0 = {"type": t, "w": w, "h": h, "side": 0}
		sim.v24Pre(g0, bign)
		w = g0.w; h = g0.h
	var cost = sim.roomBuildCost({"type": t, "w": w, "h": h, "side": 0})
	if S.money < cost + (RES() if reserve < 0 else reserve): return false
	var layout_key := str(S.rooms.map(func(room): return room.id), S.items.size(), S.lots.map(func(lot): return lot.own))
	if layout_key != placement_key:
		placement_key = layout_key
		failed_placements.clear()
	var attempt := "%s:%dx%d" % [t, w, h]
	if failed_placements.has(attempt): return false
	var cands = []
	for y in range(1, S.h - h):
		for x in range(1, S.w - w):
			var dist: float = absf(x + w / 2.0 - S.ent.x) + absf(y + h / 2.0 - S.ent.y) * 1.2
			cands.append([dist, x, y])
	cands.sort_custom(func(a, b): return a[0] < b[0])
	for gap: int in ([2, 1, 0] if corridors else [0]):
		var n = 0
		for c in cands:
			var x: int = c[1]
			var y: int = c[2]
			if x <= S.ent.x and S.ent.x < x + w: continue
			if gap > 0 and _crowded(Rect2i(x, y, w, h).grow(gap)): continue
			for side in [0, 1, 2, 3]:
				var g = {"type": t, "x": x, "y": y, "w": w, "h": h, "side": side}
				if sim.validRoom(g) != null: continue
				var m0 = S.money
				if sim.buildRoom(g) == null and S.money < m0:
					st.built[t] = st.built.get(t, 0) + 1
					st.log.append([S.day, "build", t, x, y])
					return true
			n += 1
			if n > 4000: break
	st.fails[t] = st.fails.get(t, 0) + 1
	failed_placements[attempt] = true
	return false

func _crowded(area: Rect2i) -> bool:
	return sim.S.rooms.any(func(r): return area.intersects(Rect2i(r.x, r.y, r.w, r.h)))

func wanted() -> Array:
	var l = sim.L()
	var rooms: Array = l.rooms
	var cures = []
	var freq = {}
	for z in l.diseases:
		var c = sim.D.dis[z].cure
		freq[c] = freq.get(c, 0) + 1
		if not cures.has(c) and rooms.has(c) and sim.D.rooms.has(c): cures.append(c)
	var cheap = cures.duplicate()
	cheap.sort_custom(func(a, b): return sim.drm(a).cost < sim.drm(b).cost)
	# most common cures first, cheaper first on ties
	cures.sort_custom(func(a, b): return freq[a] > freq[b] or (freq[a] == freq[b] and sim.drm(a).cost < sim.drm(b).cost))
	var dg = []
	if rooms.has("lab"): dg.append("lab")
	var out = ["reception", "gp", cheap[0] if cheap.size() else "pharmacy", "toilet", "staffroom"]
	if dg.size(): out.append(dg[0])
	if sim.S.day >= 15 and l.get("locked") and rooms.has("research"): out.append("research")
	if l.get("emerg") and sim.S.day >= 12: out.append("intake")
	# other cure rooms: built on demand (demand()), or ahead of time only when cash is comfortable
	var rich = not compact and sim.S.day > 30 and sim.S.money > 60000 + sim.S.staff.size() * 900
	if rich:
		for c in cures:
			if not out.has(c): out.append(c)
	if rooms.has("icu") and sim.S.day > 25 and sim.S.money > RES() + 22000: out.append("icu")
	if sim.S.day >= 15 and sim.queue_len_of("lab") >= 4 and sim.S.money > RES() + 8000: out.append("diag")
	if rooms.has("morgue") and sim.S.day > 40 and sim.S.litter.size() > 4: out.append("morgue")
	return out.filter(func(t): return t != null and sim.D.rooms.has(t))

func hireNeeds() -> void:
	var S = sim.S
	var need = {}
	for r in S.rooms:
		var t = sim.drm(r.type).get("staff")
		if t and r.type != "morgue_pathology" and not (r.type == "research" and sim.resDone()): need[t] = need.get(t, 0) + 1
	var mach = S.rooms.filter(func(r): return sim.drm(r.type).get("machine")).size()
	need.handyman = 1 + mach / 3 + mini(2, S.litter.size() / 8)
	if S.litter.size() > 6 and sim.D.staff.has("orderly") and sim.L().rooms.has("morgue"): need.orderly = maxi(need.get("orderly", 0), 1 + S.litter.size() / 10)
	if sim.first_room("intake"): need.orderly = maxi(int(need.get("orderly", 0)), 1)
	if S.rooms.any(func(r): return Sim.Theatre.is_operating(r.type)) and S.day >= 35:
		need.orderly = maxi(2, int(need.get("orderly", 0)))
	for t in need:
		var have = S.staff.filter(func(s): return s.type == t).size()
		for a in S.get("away", []):
			if a.s.type == t: have += 1
		while have < need[t] and S.cands.get(t) and S.cands[t].size() and S.money > 2000:
			var bi := -1
			var cs: Array = S.cands[t]
			for i in cs.size():
				if sim.hire_reputation(t, cs[i]) > S.rep: continue
				if bi < 0 or cs[i].skill - cs[i].salary / salk() > cs[bi].skill - cs[bi].salary / salk(): bi = i
			if bi < 0 or not sim.hire(t, bi): break
			have += 1
			st.log.append([S.day, "hire", t])
	if compact and sim.first_room("intake") and not S.staff.any(func(s): return s.type == "orderly" and s.get("transport_duty")):
		for worker in S.staff:
			if worker.type == "orderly" and worker.room == null:
				worker.transport_duty = true
				break

func items() -> void:
	var S = sim.S
	if S.money < RES() + 3000: return
	var benches = S.items.filter(func(i): return i.type == "bench").size()
	var want = mini(14, 2 + S.rooms.size())
	if benches < want: tryPlace("bench")
	if S.items.filter(func(i): return i.type == "bin").size() < mini(12, 2 + S.rooms.size() / 2): tryPlace("bin")
	if S.items.filter(func(i): return i.type == "plant").size() < mini(6, S.rooms.size() / 3): tryPlace("plant")

func tryPlace(type: String) -> bool:
	var S = sim.S
	var rs: Array = S.rooms.duplicate()
	rs.shuffle()
	for r in rs:
		var o = sim.doorOut(r)
		for k in 12:
			var x: int = o.x + sim.ri(0, 6) - 3
			var y: int = o.y + sim.ri(0, 6) - 3
			if absi(x - S.ent.x) <= 1: continue
			if absi(x - o.x) + absi(y - o.y) <= 1: continue
			var n = S.items.size()
			var m0 = S.money
			var nm = sim.msgs.size()
			sim.placeItem(type, x, y)
			while sim.msgs.size() > nm: sim.msgs.pop_back()
			if S.items.size() > n and S.money < m0:
				st.log.append([S.day, "item", type])
				return true
	return false

# a player builds the room the moment patients are waiting for one that does not exist yet
func demand() -> void:
	var S = sim.S
	var want = {}
	for p in S.pats:
		if p.state == "seek" and sim.rooms_of(p.need).is_empty() and sim.D.rooms.has(p.need) and sim.L().rooms.has(p.need):
			want[p.need] = want.get(p.need, 0) + 1
	var requested := want.keys()
	requested.sort_custom(func(a, b): return want[a] > want[b])
	for t in requested:
		if sim.roomLocked(t): continue
		if compact and Sim.Theatre.is_operating(t) and S.money < RES() + sim.drm(t).cost + 12500: continue
		if want[t] == 1 and S.money < RES() + sim.drm(t).cost * 2: continue
		if tryBuild(t): return

# triage like a player: a patient about to die in a queue is sent home (rep -2) instead of dying (rep -15)
func triage() -> void:
	var S = sim.S
	for p in S.pats.duplicate():
		if p.state in ["queue", "seek", "walk", "wait"] and p.health < 9.0 and not p.get("vip"):
			sim.leavePat(p.id)
			st.log.append([S.day, "home", p.need])

func events() -> void:
	var S = sim.S
	for p in S.pats.duplicate():
		if p.get("inf") and not p.get("immune") and S.money > 500: sim.vacc(p.id)
		var o = sim.needOrgan(p)
		if o and not p.get("organ") and p.known and S.money > RES() + 15000 and not sim.freeOrgan(o): sim.buyOrgan(p.id)

func expand() -> void:
	var S = sim.S
	var qs = {}
	var cn = {}
	for r in S.rooms:
		qs[r.type] = qs.get(r.type, 0) + r.queue.size()
		if not r.get("par"): cn[r.type] = cn.get(r.type, 0) + 1
		else: cn[r.type] = cn.get(r.type, 0) + 1
	var arr = []
	for t in qs:
		if sim.drm(t).get("staff") or t == "toilet": arr.append([float(qs[t]) / cn[t], t])
	arr.sort_custom(func(a, b): return a[0] > b[0])
	for a in arr:
		var t: String = a[1]
		var thr: float = 4.5 if compact else (3.0 if (t == "reception" or t == "gp") else 2.5)
		# caps: gp is the funnel (every patient, plus re-checks), reception rarely needs >2, everything else 3
		var cap = int(OS.get_environment("AP_CAP")) if OS.get_environment("AP_CAP") != "" else 3
		if compact and t not in ["gp", "reception", "pharmacy", "ward"]: cap = 2
		if t in ["icu", "intake", "epidemiology", "research"]: cap = 1
		var staffed := sim.rooms_of(t).all(func(r): return r.staff != null)
		if a[0] >= thr and cn[t] < cap and staffed and tryBuild(t): return

func lots() -> void:
	var S = sim.S
	for i in S.lots.size():
		var l = S.lots[i]
		if not l.own and not failed_placements.is_empty() and S.money > l.price + RES() + 20000:
			sim.buyLot(i); return

func loans() -> void:
	var S = sim.S
	if S.money < 3000 and S.loan + 10000 <= sim.loanMax() and S.day < 300: sim.takeLoan()
	elif S.loan > 0 and S.money > RES() + 28000: sim.repayLoan()

func tick() -> void:
	var S = sim.S
	if S.is_empty() or S.won or S.lost: return
	if LevelMissions.is_enabled(sim):
		for lt in LevelMissions.state(sim).get("inbox", []).duplicate():
			if str(lt.get("status", "")) == "pending_accept":
				LevelMissions.accept_letter(sim, int(lt.get("id", -1)))
	# player setting from the ☰ menu: only treat at >=75% chance (more diagnosis first, fewer fatal failures)
	S.minCh = float(OS.get_environment("AP_MINCH")) if OS.get_environment("AP_MINCH") != "" else 0.75
	var seen = {}
	for t in wanted():
		seen[t] = seen.get(t, 0) + 1
		if count(t) < seen[t]:
			if sim.roomLocked(t): continue   # waits for research; don't stall the rest of the plan
			if not tryBuild(t): break
	hireNeeds()
	demand()
	events()
	triage()
	expand()
	items()
	lots()
	loans()
	sim.v12Bot()

func salk() -> float:
	return float(OS.get_environment("AP_SALK")) if OS.get_environment("AP_SALK") != "" else 40.0
