# Final simulation class (top of the patch chain)
class_name Sim
extends SimBody

const ShiftContracts = preload("res://scripts/sim/shift_contracts.gd")
const Expansion = preload("res://scripts/sim/hospital_expansion.gd")
const Theatre = preload("res://scripts/sim/operating_team.gd")
const Dispatch = preload("res://scripts/sim/dispatch_desk.gd")
const Town = preload("res://scripts/sim/town_calendar.gd")
const Mentor = preload("res://scripts/sim/clinical_mentoring.gd")
const Followup = preload("res://scripts/sim/patient_followup.gd")
const Tycoon = preload("res://scripts/sim/tycoon_systems.gd")
const Wave3 = preload("res://scripts/sim/wave3_systems.gd")
const Challenges = preload("res://scripts/sim/sandbox_challenges.gd")
const Missions = preload("res://scripts/sim/level_missions.gd")
const Traits = preload("res://scripts/sim/trait_behaviors.gd")
const Beds = preload("res://scripts/sim/bed_booking.gd")
const Duty = preload("res://scripts/sim/hospital_duty.gd")
const City = preload("res://scripts/sim/city_program.gd")
const Hygiene = preload("res://scripts/sim/hospital_hygiene.gd")
const Enteric = preload("res://scripts/sim/enteric_outbreak.gd")

const COMPACT_SIDE_RECEPTION := {
	"items": [
		{"k": "recdesk", "c": 1, "r": 1},
		{"k": "chair_office", "c": 1, "r": 0, "soft": true, "dir": 1},
		{"k": "cabinet", "c": 4, "r": 0},
		{"k": "noticeboard", "c": 3, "r": 0, "soft": true, "dir": 1},
		{"k": "plant", "c": 4, "r": 2, "soft": true},
	],
	"spots": {
		"staff": {"c": 1, "r": 0, "pose": "sit", "dir": 1, "seat": "chair"},
		"patient": {"c": 2, "r": 2, "pose": "stand", "dir": 3},
	},
}
const SIDE_PHARMACY := {
	"items": [{"k": "recdesk", "c": 1, "r": 1}, {"k": "shelf", "c": 0, "r": 0}],
	"spots": {"staff": {"c": 1, "r": 0, "pose": "stand", "face": "patient"},
		"patient": {"c": 1, "r": 2, "pose": "stand", "dir": 3}},
}

func _init() -> void:
	super._init()

func checkEnd() -> void:
	ShiftContracts.advance(self)
	Missions.tick(self)
	super.checkEnd()
	Tycoon.update_stars(self)

func invBlk() -> void:
	super.invBlk()
	_lines.clear()

# fixed-step driver identical to 45.x loop: substeps of <= 0.05 s, total dt*speed
func step(real_dt: float) -> void:
	if S.is_empty() or S.lost or speed <= 0: return
	var tot = minf(real_dt, 0.1) * speed
	while tot > 1e-6:
		var d = minf(0.05, tot)
		update(d)
		tot -= d
		if speed <= 0: break

# ---------- 0.9.7 reception waiting (approved by the user) ----------
# Reception waiters take ANY free bench seat in the hospital (nearest to the reception door first, no 7-tile limit).
# When every seat is taken they stand in a single-file line leading away from the reception door, facing it;
# the line closes up as people are served, and a stander moves to a bench seat as soon as one frees up.
# Arrival rate, service time, patience and money are untouched (only where the waiters stand/sit changes).
func _free_bench_spot(r, p):
	var seat := _available_bench(p, doorOut(r), INF)
	return seat if not seat.is_empty() else null

var _lines := {}   # runtime cache only (never saved)
# the line stays INSIDE the hospital (never the entrance/sidewalk row, never a room, a bench or a tile in front of
# a bench or another room's door); it starts at the reception door and snakes through the hall, preferring to keep
# going straight but never walking into a dead end (flood-fill look-ahead). Overflow waits outside the entrance.
func _rec_ok(t: Vector2i, res: Dictionary) -> bool:
	return t.y < S.h - 1 and walk(t.x, t.y) and roomAt(t.x, t.y) == null and res.get(t, 0) != 1
func _rec_reserved(r) -> Dictionary:
	var res = {}
	for r2 in S.rooms:
		if r2 == r: continue
		var o2 = doorOut(r2); res[Vector2i(o2.x, o2.y)] = 1
	for i in S.items:
		if i.type != "bench": continue
		var bd = int(i.get("dir")) if i.get("dir") != null else 1
		var dv = FACING[bd]
		for k in 2:
			var bx = i.x + (0 if bd == 0 or bd == 2 else k); var by = i.y + (k if bd == 0 or bd == 2 else 0)
			var bt = Vector2i(bx + dv[0], by + dv[1])
			if not res.has(bt): res[bt] = 2   # in front of a bench: allowed, but avoided
	# keep the entrance lane clear
	for yy in range(S.h - 3, S.h): res[Vector2i(S.ent.x, yy)] = 1
	return res
func _rec_flood(start: Vector2i, used: Dictionary, res: Dictionary, cap: int) -> int:
	var seen = {start: true}; var q = [start]; var n = 0
	while q.size() and n < cap:
		var c = q.pop_front(); n += 1
		for d in DIRS:
			var nx = c + Vector2i(d[0], d[1])
			if seen.has(nx) or used.has(nx) or not _rec_ok(nx, res): continue
			seen[nx] = true; q.append(nx)
	return n
func _rec_line(r) -> Array:
	var key = str(r.door.x, ",", r.door.y, ":", S.items.size(), ":", S.rooms.size(), ":", S.w, "x", S.h)
	if _lines.has(r.id) and _lines[r.id][0] == key: return _lines[r.id][1]
	var res = _rec_reserved(r)
	var d = DIRS[int(r.side)]
	var o = doorOut(r)
	var line = []
	var used = {}
	var cur = Vector2i(o.x, o.y)
	var dir = Vector2i(d[0], d[1])
	used[cur] = true
	var prv = cur
	if o.y >= S.h - 1:
		# the desk opens onto the street: one waits at the counter, the rest line up inside from the entrance
		line.append({"x": o.x, "y": o.y, "pose": "stand", "dir": (int(r.side) + 2) % 4})
		# first inside tile: next to (not in) the entrance lane, on the side of the desk
		var e0 = Vector2i(S.ent.x, S.h - 2)
		var st0 = null; var sd = 1e9
		for yy in range(S.h - 5, S.h - 1):
			for xx in range(S.ent.x - 3, S.ent.x + 4):
				var t0 = Vector2i(xx, yy)
				if not _rec_ok(t0, res) or res.get(t0, 0) == 2: continue
				var dd = absi(xx - e0.x) * 10 + absi(yy - e0.y) * 10 + (0 if signi(xx - e0.x) == signi(o.x - e0.x) else 5)
				if dd < sd: sd = dd; st0 = t0
		if st0 == null: cur = Vector2i(-99, -99)
		else:
			line.append({"x": st0.x, "y": st0.y, "pose": "stand", "dir": 1})
			cur = st0; dir = Vector2i(0, -1); used[cur] = true; prv = cur
	for n in 24:
		if cur.x < 0: break
		var best = null; var bsc = -1
		for c in [dir, Vector2i(-dir.y, dir.x), Vector2i(dir.y, -dir.x)]:
			var nx = cur + c
			if used.has(nx) or not _rec_ok(nx, res): continue
			# single file: never side by side with an earlier part of the line (a snake keeps an empty row between legs)
			# (legs of the snake keep two empty rows between them, so the line never reads as a crowd)
			var touch = false
			for u in used:
				if u == cur or u == prv: continue
				if absi(u.x - nx.x) + absi(u.y - nx.y) <= 2: touch = true; break
			if touch: continue
			used[nx] = true
			var room = _rec_flood(nx, used, res, 30)
			used.erase(nx)
			var sc = mini(room, 24 - n) * 4 + (2 if c == dir else 0) - (5 if res.get(nx, 0) == 2 else 0)
			if sc > bsc: bsc = sc; best = c
		if best == null: break
		var nx2 = cur + best
		used[nx2] = true
		var f = cur - nx2
		var fd = 1 if f.y > 0 else (3 if f.y < 0 else (0 if f.x > 0 else 2))
		line.append({"x": nx2.x, "y": nx2.y, "pose": "stand", "dir": fd})
		prv = cur; cur = nx2; dir = best
	# overflow: a loose group on the street either side of the entrance lane (two per tile, spread out by the view)
	var ov = []
	for k in [2, -2, 3, -3, 4, -4, 5, -5, 6, -6]:
		var x = S.ent.x + k
		if x < 0 or x >= S.w or not walk(x, S.h - 1): continue
		var near_counter = false
		for t in line:
			if t.y == S.h - 1 and absi(t.x - x) <= 1: near_counter = true
		if near_counter: continue
		for sl in 2: ov.append({"x": x, "y": S.h - 1, "pose": "stand", "dir": 3, "loose": true})
	_lines[r.id] = [key, line, ov]
	return line
func _rec_spot(r, idx: int) -> Dictionary:
	var line = _rec_line(r)
	if idx < line.size(): return line[idx]
	var ov = _lines[r.id][2]
	if ov.is_empty(): return line[line.size() - 1] if line.size() else {}
	return ov[mini(idx - line.size(), ov.size() - 1)]

func waitSpot(r, p) -> Dictionary:
	if r.type == "epidemiology":
		if Enteric.sick(p):
			for key in ["observe_a", "observe_b", "observe_c"]:
				if not r.sp.has(key): continue
				if S.pats.any(func(other): return other.id != p.id and other.room == r.id and other.state == "queue" and other.get("enteric_seat") == key): continue
				p.enteric_seat = key
				return r.sp[key]
		var outside = doorOut(r)
		return {"x": outside.x, "y": outside.y, "pose": "stand", "dir": (int(r.side) + 2) % 4}
	if p.dis == "pocketwinter":
		var door = doorOut(r)
		for item in S.items:
			if item.type != "radiator" or absf(item.x - door.x) + absf(item.y - door.y) > 5: continue
			var seat = _available_bench(p, item, 2.0)
			if not seat.is_empty(): return seat
	if r.type != "reception": return super.waitSpot(r, p)
	var s = _free_bench_spot(r, p)
	if s != null:
		p.wsp = null
		return s
	var idx = 0
	for id in r.queue:
		if id == p.id: break
		var q = pat_by_id(id)
		if q and q.get("wsp") != null and q.state == "queue": idx += 1
	var t = _rec_spot(r, idx)
	if t.is_empty(): return super.waitSpot(r, p)
	p.wsp = {"x": t.x, "y": t.y}
	return t

func _pat_queue(p, dt: float) -> void:
	if _dz_queue(p, dt): return
	var r = room_by_id(p.room)
	super._pat_queue(p, dt)
	if p.state == "queue" and r and r.type == Enteric.WING and Enteric.sick(p) and not p.get("enteric_seat") and p.path.is_empty() and S.t >= float(p.get("enteric_seat_retry", 0.0)):
		p.enteric_seat_retry = S.t + .65
		var spot := waitSpot(r, p)
		if p.get("enteric_seat"): _go_wait_spot(p, spot)
	if p.state == "queue" and r and _move_to_free_post(p, r): return
	if p.state != "queue" or p.vs or p.wantSeat: return
	if r == null or r.type != "reception" or p.get("wsp") == null: return
	if r.queue.size() and r.queue[0] == p.id and r.busy == null and staffReady(r): return
	p.rq_t = gnum(p, "rq_t", 0.0) + dt
	if p.rq_t < 0.5: return
	p.rq_t = 0.0
	# a seat freed up -> go and sit
	var s = _free_bench_spot(r, p)
	if s != null:
		p.wsp = null
		_go_wait_spot(p, s)
		return
	# close up the line
	var idx = 0
	for id in r.queue:
		if id == p.id: break
		var q = pat_by_id(id)
		if q and q.get("wsp") != null and q.state == "queue": idx += 1
	var t = _rec_spot(r, idx)
	if t.is_empty(): return
	if int(p.wsp.x) != int(t.x) or int(p.wsp.y) != int(t.y):
		p.wsp = {"x": t.x, "y": t.y}
		goTo(p, t.x, t.y)
	elif p.path.is_empty():
		p.dir = t.dir

func _move_to_free_post(p, room: Dictionary) -> bool:
	if p.need not in ["reception", "gp", "paygp", "pharmacy", "lab", "diag", "xray"]: return false
	if room.queue.is_empty() or room.queue[0] != p.id or p.get("dispatch_room"): return false
	if S.t - float(p.get("queued_since", S.t)) < 9.0 or S.t < float(p.get("queue_retry", 0.0)): return false
	p.queue_retry = S.t + 4.0
	for post in rooms_of(p.need):
		if post == room or post.busy != null or not post.queue.is_empty() or not staffReady(post): continue
		var spot := spotPatient(post)
		if path(p.x, p.y, spot.x, spot.y) == null: continue
		room.queue.erase(p.id)
		post.queue.append(p.id)
		p.room = post.id
		p.called_to_door = null
		_call_patient(p, post)
		return true
	return false

func _advance_waiting(p, room, dt: float) -> bool:
	var next: bool = (
		room != null and room.type in ["reception", "gp", "paygp"] and room.busy != null
		and room.queue.size() > 1 and room.queue[0] == room.busy and room.queue[1] == p.id
		and staffReady(room)
	)
	if not next:
		p.called_to_door = null
		return false
	if int(room.get("nS", 1)) > 1:
		for other in v25Group(room):
			if other == room or other.busy == null or other.queue.size() < 2 or not staffReady(other): continue
			if other.queue[1] < p.id: return false
	if p.vs:
		if p.vs.ph == "sat": leaveSeat(p)
		return true
	var door = doorOut(room)
	var destination = p.path.back() if not p.path.is_empty() else {"x": roundi(p.x), "y": roundi(p.y)}
	if p.get("called_to_door") != room.id or destination != door:
		if not goTo(p, door.x, door.y): return false
		releaseBench(p)
		p.wantSeat = null
		p.wsp = door
		p.called_to_door = room.id
	move(p, dt)
	if p.path.is_empty(): p.dir = (int(room.side) + 2) % 4
	return true


# ---------- 1.0.0 «Понос» (diarrhea; sim change approved by the user) ----------
# A pharmacy disease on levels 2-12. While waiting, the patient periodically RUNS to the nearest clean free toilet
# and leaves it dirty. Nobody uses a dirty toilet until a janitor (handyman/orderly) cleans it, and they clean
# toilets before ordinary litter. If the clean toilet is only occupied the patient waits (-0.2 patience/s); if every
# toilet is dirty (or there is none) they get annoyed (-0.5/s) and after 30 s have an accident (brown litter, -8). Other patients skip dirty toilets and grumble while every toilet is dirty.
const DIARRHEA := {"id": "diarrhea", "name": "Понос", "desc": "Живот бурлит и крутит — до туалета приходится бежать бегом. После такого визита туалет нужно мыть.", "cure": "pharmacy", "fee": 1000, "diff": 0.4, "color": "#a0682a", "icon": "💩"}
const PATIENT_PACK := [
	{"id": "pocketwinter", "name": "Карманная зима", "desc": "В карманах вечный январь. Пациент кутается в шарф и согревается под одеялом в палате.", "cure": "ward", "fee": 1550, "diff": 0.48, "color": "#77b9df", "icon": "❄️", "first_level": 1},
	{"id": "receiptfall", "name": "Чекопад", "desc": "Из рукава непрерывно печатается чек. В аптеке дают «Античек»: бумага сворачивается, и счёт наконец закрывается.", "cure": "pharmacy", "fee": 1000, "diff": 0.34, "color": "#d9b67e", "icon": "🧾", "first_level": 1},
	{"id": "moonboots", "name": "Лунные ботинки", "desc": "Обувь больше не признаёт гравитацию. В насосной ботинки утяжеляют, пока подошвы не коснутся пола.", "cure": "pump", "fee": 2450, "diff": 0.60, "color": "#53c8c3", "icon": "🥾", "first_level": 2},
]

func load_data(path := "res://data/effective_data.json") -> void:
	super.load_data(path)
	D.rooms.gp.desc += " За первый приём больница получает $%d." % CONSULTATION_FEE
	Expansion.register(self)
	Enteric.register(self)
	Theatre.register(self)
	Dispatch.register(self)
	Partner.register(self)
	Town.register(self)
	Tycoon.register_diseases(self)
	Wave3.register_defs(self)
	if OS.get_environment("KH_NO_DIARRHEA") == "": _register_disease(DIARRHEA, 2)
	for d in PATIENT_PACK: _register_disease(d, int(d.first_level))

func _register_disease(definition: Dictionary, first_level: int) -> void:
	var id: String = definition.id
	if not D.dis.has(id):
		var d := definition.duplicate(true)
		D.diseases.append(d)
		D.dis[id] = d
	for i in range(first_level - 1, D.levels.size()):
		var lv: Dictionary = D.levels[i]
		if lv.rooms.has(definition.cure) and not lv.diseases.has(id): lv.diseases.append(id)

func _dz_queue(p, dt: float) -> bool:
	var r = room_by_id(p.room)
	var outbreak := Enteric.sick(p)
	if (r == null and not outbreak) or p.get("healed"): return false
	var severe: bool = p.dis == "diarrhea" or outbreak
	if severe and p.get("dzInit") == null:
		p.dzInit = true; p.wc = 0.0; p.wcAt = rnd(12, 28)
	if severe and p.get("dzBack"):
		p.dzBack = false; p.wc = 0.0; p.wcAt = rnd(11, 19) if outbreak else rnd(35, 60)
		if p.thought == "😖": p.thought = null
	if p.wcDone and not severe: return false
	p.wc = gnum(p, "wc", 0.0) + dt
	if float(p.wc) < float(p.wcAt): return false
	if r and r.queue.size() and r.queue[0] == p.id and r.busy == null and staffReady(r) and not Enteric.waiting_for_medicine(self, p): return false
	if p.vs and p.vs.ph != "sat": return false
	if S.t < float(p.get("wc_retry", 0.0)): return false
	p.wc_retry = S.t + 1.0
	var tr = Hygiene.toilet_for(self, p, 40.0 if severe else 25.0)
	if tr:
		tr.busy = p.id
		p.wcRoom = tr.id
		if r: r.queue.erase(p.id)
		p.room = null
		releaseBench(p)
		p.wantSeat = null
		p.wsp = null
		p.thought = "🚽"
		p.state = "wc1"
		p.wcGo = false
		p.rush = severe
		p.erase("wc_urge_since")
		return true
	var waiting: float = S.t - float(p.get_or_add("wc_urge_since", S.t))
	p.thought = "😖" if waiting > 5.0 else "🚽"
	p.pat -= .6 if severe else .3
	if waiting >= (6.0 if outbreak else (13.0 if severe else 23.0)) and Hygiene.spill(self, p, 2):
		if severe: S.dzAcc = int(S.get("dzAcc", 0)) + 1
		p.wc = 0.0
		p.wcAt = rnd(11, 19) if outbreak else rnd(35, 60)
		p.wcDone = not severe
		p.thought = null
		p.erase("wc_urge_since")
	return false

func _wc_all_dirty() -> bool:
	var toilets := rooms_of("toilet")
	return not toilets.is_empty() and toilets.all(func(room): return room.get("dirty", false))

const Stories = preload("res://scripts/sim/clinic_stories.gd")
const Reserve = preload("res://scripts/sim/reserve_team.gd")
const Transport = preload("res://scripts/sim/admissions_transport.gd")
const Partner = preload("res://scripts/sim/partner_transfer.gd")

func updPatient(p, dt: float) -> void:
	if p.state == "story_visit":
		Stories.visit_tick(self, p, dt)
	else:
		_update_patient(p, dt)
	Stories.observe(self, p)

func _update_patient(p, dt: float) -> void:
	if p.state == "queue": p.get_or_add("queued_since", S.t)
	else:
		p.erase("queued_since")
		p.erase("enteric_seat")
	if Partner.update_patient(self, p, dt): return
	if Transport.update_patient(self, p, dt): return
	if p.state == "treat" and p.need in Beds.TYPES:
		var bed = room_by_id(p.room)
		if bed:
			Duty.observe_recovery(self, p, bed)
			if p.get("round_wait") and Duty.hold_for_round(self, p, bed): return
	if Expansion.pair_tick(self, p, dt): return
	if Expansion.crisis_patient(self, p, dt): return
	if Enteric.sick(p):
		Enteric.prepare_patient(self, p)
		if p.state == "seek" and not first_room(Enteric.WING) and _dz_queue(p, dt): return
	else:
		Expansion.prepare_patient(self, p)
	var st0 = p.state
	super.updPatient(p, dt)
	Expansion.symptoms(self, p, dt)
	Tycoon.tick_patient_satire(self, p, dt)
	Traits.tick_patient(self, p, dt)
	if st0 == "wc2" and p.state == "wcF":
		var tr = room_by_id(p.get("wcRoom"))
		if tr: Hygiene.use_toilet(self, tr, p)
		if (p.dis == "diarrhea" or Enteric.sick(p)) and not p.get("healed"): p.dzBack = true
	if st0 == "wc1" and p.state != "wc1": p.rush = false
	if _dbg_wc and st0 != "wc2" and p.state == "wc2":
		var tq = room_by_id(p.get("wcRoom"))
		print("WCUSE ", p.dis, " dirty ", tq != null and tq.get("dirty") == true)

var _dbg_wc := OS.get_environment("DBG_WC") != ""

func move(e, dt: float, sp := 2.2) -> bool:
	if e.get("rush") and e.get("state") == "wc1": sp *= 1.6
	if e.get("dis") == "moonboots" and not e.get("healed"): sp *= .9
	if e.has("type"): sp *= Traits.coffee_walk_mul(self, e)
	return super.move(e, dt, sp)

func spawnPatient() -> Variant:
	var p = super.spawnPatient()
	S.spawnT /= Tycoon.arrival_policy_mul(self)
	if Duty.enabled(self) and Duty.night(self): S.spawnT *= 1.55
	if p:
		Expansion.pick_case(self, p)
		Tycoon.pick_extra_disease(self, p)
		StaffProfiles.sync_patient_gender(p)
		Traits.ensure_patient_trait(p)
		Tycoon.setup_masked_case(self, p)
		if p.dis == "diarrhea": S.dzN = gnum(S, "dzN", 0) + 1
	return p

func spawn_special_patient() -> Dictionary:
	var scheduled: float = S.spawnT
	var p: Dictionary = spawnPatient()
	S.spawnT = scheduled
	return p

func leave(p, why, rep := 0.0) -> void:
	p.erase("post_booking")
	if p.state not in ["dead", "leave"] and not p.get("healed") and why in ["😠", "🏠"]:
		Followup.remember(self, p, null, false)
	super.leave(p, why, rep)

func die(p, why := "x") -> void:
	if p.state == "dead": return
	p.erase("post_booking")
	Tycoon.on_patient_lost_or_left(self, p, true)
	var gx := float(p.x); var gy := float(p.y); var gname := str(p.name)
	super.die(p, why)
	if "morgue" in L().rooms or first_room("morgue"):
		Transport.request(self, p, "morgue", true)
	Tycoon.spawn_ghost(self, gx, gy, gname, false)

func startEmergency() -> void:
	if S.has("challenge"): return
	if S.get("partner_trip"):
		S.mt.em = S.day + 1
		return
	if not L().rooms.has("intake") or (not L().get("emerg") and not S.get("first_trauma") and not _first_ambulance_ready()):
		S.mt.em = -1
		return
	var intake = Expansion.preferred_intake(self)
	if not intake or not staffReady(intake) or intake.queue.size() > 2:
		S.mt.em = S.day + 4
		return
	if not Dispatch.accepts_ambulance(self):
		S.mt.em = S.day + 5
		return
	Expansion.book_ambulance(self, "", true)

func _first_ambulance_ready() -> bool:
	var intake = Expansion.preferred_intake(self)
	return intake != null and staffReady(intake) and rooms_of("trauma").any(func(r): return staffReady(r))

func mechDay() -> void:
	if not S.has("challenge") and L().rooms.has("intake") and S.mt.em < 0 and not S.em and not S.get("ambulance") and not S.get("first_trauma") and _first_ambulance_ready():
		S.mt.em = S.day
	super.mechDay()

func v25Slot(type) -> bool:
	return not type in ["accounting", "crematorium", "intake", "intake_doctor", "dispatch"] and not Theatre.is_operating(type) and not Theatre.POSTS.has(type) and super.v25Slot(type)

func isNoCover(type) -> bool:
	return type in ["intake", "intake_doctor", "dispatch"] or Theatre.is_operating(type) or Theatre.POSTS.has(type) or super.isNoCover(type)

func mechTick(dt: float) -> void:
	super.mechTick(dt)
	Duty.tick(self)
	Hygiene.tick(self)
	Enteric.tick(self)
	Expansion.ambulance_tick(self, dt)
	Partner.tick(self, dt)
	Transport.dispatch(self)
	Expansion.staff_break(self)
	Tycoon.tick_staff_quirks(self, dt)
	Traits.tick_romance_and_tryst(self, dt)
	Tycoon.tick_social_media(self, dt)
	Tycoon.tick_queue_brawls(self, dt)
	Tycoon.tick_ghosts(self, dt)
	Wave3.tick_radio(self, dt)
	Dispatch.tick(self)
	Wave3.tick_climate_sales(self, dt)
	Wave3.tick_classroom_and_tech(self, dt)
	Wave3.tick_emergencies(self, dt)
	TeamCohesion.tick_microclimate(self, dt)
	Stories.scene_tick(self)
	Town.tick(self)
	Challenges.tick(self)

func onDay() -> void:
	super.onDay()
	Hygiene.on_day(self)
	Enteric.on_day(self)
	if not S.has("use_roster") and S.lv >= 2 and S.cured >= 10 and (first_room("icu") or first_room("ward")) and not S.has("challenge"):
		S.use_roster = true
		msg("🌙 Открыт график дежурств. Настройте состав ночной смены в разделе «Персонал».", true, "staff")
	City.tick(self)
	Expansion.postman_visit(self)
	Stories.postman_day(self)
	Tycoon.on_day(self)
	Wave3.on_day(self)
	Missions.on_day(self)
	Town.on_day(self)
	Mentor.check(self)
	Followup.on_day(self)
	if S.day % MONTH_DAYS == MONTH_DAYS - 5:
		var shortfall := ceili(-payroll_forecast().reserve)
		if shortfall > 0:
			msg("📆 До выплат пять дней. По текущему балансу не хватает $%d на зарплаты, содержание и проценты." % shortfall, true, "payroll")
	if S.day % MONTH_DAYS == 0:
		S.last_ledger = S.get("ledger", {}).duplicate()
		S.ledger = {}
		S.last_rep_ledger = S.get("rep_ledger", {}).duplicate()
		S.rep_ledger = {}

func buildRoom(g: Dictionary) -> Variant:
	var result = super.buildRoom(g)
	if result == null:
		var ruins: Array = S.get("ruins", [])
		for ri_idx in range(ruins.size() - 1, -1, -1):
			var rn: Dictionary = ruins[ri_idx]
			if int(rn.x) < int(g.x) + int(g.w) and int(rn.x) + int(rn.w) > int(g.x) and int(rn.y) < int(g.y) + int(g.h) and int(rn.y) + int(rn.h) > int(g.y):
				ruins.remove_at(ri_idx)
		var room = roomAt(g.x, g.y)
		if room: events.append(["room_stage", [int(room.id), false]])
		if g.type == "intake": Expansion.ensure_intake_posts(self)
		if Theatre.is_operating(g.type) or g.type == "morgue": Theatre.prepare(self)
		if room and g.type in Beds.TYPES:
			for station in v25Group(room): Beds.add_beds(self, station)
			invBlk()
	return result

func canStartRoom(type) -> bool:
	if type == "intake" and not L().rooms.has(type):
		msg("Приёмное отделение откроется на третьем уровне.")
		return false
	return super.canStartRoom(type)

func validRoom(g: Dictionary) -> Variant:
	if g.type == "intake":
		if not L().rooms.has(g.type): return "Откроется на третьем уровне"
		if g.side != 0 or g.y + g.h != S.h - 1:
			return "Дверь приёмного должна выходить к переднему фасаду"
		if absi(int(g.x + g.w / 2) - int(S.ent.x)) < 4:
			return "Оставьте отдельный подъезд для скорой в стороне от главного входа"
	return super.validRoom(g)

func room_template(room) -> Variant:
	if room.type == "reception" and int(room.h) == int(drm("reception").min[1]) + 2 and int(room.side) % 2 == 1:
		return COMPACT_SIDE_RECEPTION
	if room.type == "pharmacy" and int(room.side) == 3: return SIDE_PHARMACY
	return super.room_template(room)

func patient_rooms(p) -> Array:
	if p.need in Beds.TYPES:
		var booked = Beds.reserved(self, p)
		if booked: return [booked]
		var beds: Array = super.patient_rooms(p)
		var open := beds.filter(func(room): return Beds.booked_for(self, room) == null)
		return open if not open.is_empty() else beds
	var directed = room_by_id(p.get("dispatch_room"))
	if directed and directed.type == p.need and staffReady(directed): return [directed]
	if p.need == "intake":
		var target = room_by_id(p.get("intake_room"))
		if target and target.type == "intake": return v25Group(target)
	return super.patient_rooms(p)

func _call_patient(p, room) -> bool:
	if Transport.to_bed and room.busy == null and Transport.expected(self, room, p): return false
	if room.type == Enteric.WING and Enteric.sick(p) and not Enteric.state(self).get("ready", false):
		if Enteric.waiting_for_medicine(self, p): return false
		if room.queue.size() > 1 and room.queue[0] != p.id:
			var first = pat_by_id(room.queue[0])
			if first and Enteric.waiting_for_medicine(self, first):
				room.queue.erase(p.id)
				room.queue.push_front(p.id)
	if room.type in Beds.TYPES:
		var owner = Beds.booked_for(self, room)
		if owner and owner.id != p.id: return false
	if not Theatre.is_operating(room.type) or not room.queue.has(p.id) or room.queue[0] != p.id or room.busy != null:
		return super._call_patient(p, room)
	var bed = Beds.reserved(self, p)
	if not bed: bed = Beds.available(self, room, float(p.health))
	if not bed: return false
	var result := super._call_patient(p, room)
	if p.state == "enter": p.post_booking = bed.id
	return result

func r_dur(p) -> float:
	var base := 0.0
	match p.need:
		"intake": base = 5.0
		"icu": base = 9.0
		"epidemiology": base = 5.0 if Enteric.sick(p) else super.r_dur(p)
		"trauma": base = 10.0
		"neurosurgery": base = 18.0
		"sync":
			var room = room_by_id(p.room)
			base = 9.0 if room and Expansion.start_pair(self, room, p) else 11.0
		_:
			base = super.r_dur(p)
	var mul := Wave3.speed_mul(self)
	if S.get("power_outage") != null and D.rooms.has(p.need) and drm(p.need).get("machine"):
		mul *= 0.65
	return base / maxf(0.25, mul)

func cureChance(p, s = null) -> float:
	var c_add := 0.0
	if s is Dictionary and Traits.has_coffee_boost(self, s):
		c_add = 0.04 if str(s.get("trait", "")) == "coffee_addict" else 0.02
	var room = room_by_id(p.get("room"))
	if room and Theatre.is_operating(room.type):
		for post in Theatre.posts(self, room):
			var specialist = staff_by_id(post.staff)
			if specialist and staffReady(post):
				c_add += .013 * float(specialist.skill) / 100.0
				if not str(specialist.get("spec", "")).is_empty(): c_add += .012
	var r_tgt = room_by_id(p.get("room"))
	if r_tgt == null:
		r_tgt = first_room(str(D.dis[p.dis].cure))
	var syn: Dictionary = TeamCohesion.synergy_for_room(self, r_tgt)
	var fat_pen: float = TeamCohesion.overwork_cure_penalty(s)
	return clampf(super.cureChance(p, s) + Wave3.cure_bonus(self) + c_add + float(syn.cure_add) + fat_pen, 0.05, 0.98)

func finish(p, r, s) -> void:
	if r.type == Enteric.WING and Enteric.sick(p):
		if s: Mentor.record_session(self, s, r)
		unqueue(p)
		Enteric.finish_visit(self, p, r, s)
		return
	if Duty.hold_for_round(self, p, r): return
	p.erase("round_due")
	p.erase("round_done")
	p.erase("round_wait")
	p.erase("dispatch_room")
	if p.state == "treat":
		Mentor.record_session(self, s, r)
		TeamCohesion.record_case(self, r, s)
		if r.type == "intake":
			var post = room_by_id(r.get("doctor_post"))
			if post: Mentor.record_session(self, staff_by_id(post.staff), post)
		elif Theatre.is_operating(r.type):
			for post in Theatre.posts(self, r): Mentor.record_session(self, staff_by_id(post.staff), post)
	if p.get("postop") and r.type in ["ward", "icu"]:
		var operation: Dictionary = p.postop
		p.erase("postop")
		p.health = maxf(float(p.health), 87.0)
		complete_treatment(p, operation, staff_by_id(operation.get("doctor")))
		cash("surgical_support", 350.0)
		S.earn += 350.0
		msg("Восстановление завершено. Страховая доплата +$350.")
		return
	if Expansion.finish_triage(self, p, r): return
	if r.type == "xray" and p.get("neuro_scan"):
		p.neuro_scan = false
		p.cert = 1.0
		Expansion.route(self, p, "neurosurgery")
		return
	if r.type == "colors":
		r.cartridges = maxi(0, int(r.get("cartridges", Expansion.CARTRIDGES)) - 1)
	var companion = Expansion.end_pair(self, r) if r.type == "sync" else null
	super.finish(p, r, s)
	if companion: super.finish(companion, r, s)
	Stories.treatment_done(self, p)
	if p.dis == "thoughtknot" and p.need == "neurosurgery" and r.type != "neurosurgery" and first_room("xray"):
		p.neuro_scan = true
		p.need = "xray"

func complete_treatment(p, room, doctor) -> void:
	var newly_treated: bool = not p.get("healed")
	super.complete_treatment(p, room, doctor)
	if newly_treated:
		Town.on_cured(self, p)
		City.on_cured(self, p)
		Followup.remember(self, p, doctor, true)

func start_recovery(p, room, doctor) -> bool:
	if not Theatre.is_operating(room.type): return false
	p.postop = {"type": room.type, "tier": room.get("tier", 0), "doctor": doctor.id if doctor else null}
	var bed = Beds.resolve_transport(self, p)
	var recovery: String = bed.type if bed else ("icu" if p.health < 65.0 else "ward")
	Transport.request(self, p, recovery)
	return true

func patRate(p, comfort, dt) -> float:
	var rate: float = super.patRate(p, comfort, dt) * Traits.patient_patience_mul(self, p) * Dispatch.patience_factor(self, p)
	if not S.litter.is_empty(): rate *= 1.0 + Hygiene.nearby(self, p) * .047
	if p.dis == "pocketwinter" and Expansion.warmth(self, p): return rate * .66
	if p.dis == "choruswhisper" and p.state == "queue" and p.need == "acoustics" and p.get("vs"): return rate * .72
	return rate * Wave3.temp_patience_mul(self, p)

func staffReady(r) -> bool:
	if r.get("bed_parent"):
		var station = room_by_id(r.bed_parent)
		return station != null and staffReady(station)
	if r.busy == null and r.get("planned_service") and service_in_progress(r): return false
	if r.type == "colors" and int(r.get("cartridges", Expansion.CARTRIDGES)) <= 0: return false
	if r.type == "intake":
		var post = room_by_id(r.get("doctor_post"))
		if not post or not super.staffReady(post): return false
		if r.busy == null and v25Group(r).any(func(slot): return slot.busy != null): return false
	if Theatre.is_operating(r.type):
		if r.busy == null and not first_room("ward") and not first_room("icu"): return false
		if r.busy == null and v25Group(r).any(func(other): return other.busy != null): return false
		var team := Theatre.posts(self, r)
		if team.size() != Theatre.POSTS.size() or not team.all(func(post): return staffReady(post)): return false
	return super.staffReady(r)

func service_in_progress(r: Dictionary) -> bool:
	for h in S.staff:
		if h.type == "handyman" and h.state in ["goto", "do"] and h.get("task") and h.task.get("planned") and h.task.o == r.id:
			return true
	return false

func staff_engaged(s) -> bool:
	if s.state in ["round_visit", "staff_wc"]: return true
	var post = room_by_id(s.room)
	if post and post.type in Beds.TYPES:
		for bed in v25Group(post):
			if bed.get("bed_parent") != post.id: continue
			if bed.busy != null or Beds.booked_for(self, bed): return true
	if post and (Theatre.POSTS.has(post.type) or post.type == "intake_doctor"):
		var theatre = room_by_id(post.par)
		if theatre and v25Group(theatre).any(func(slot): return slot.busy != null): return true
	return super.staff_engaged(s)

func treatment_staff(room):
	if room.get("bed_parent"):
		var station = room_by_id(room.bed_parent)
		if station: return staff_by_id(station.staff)
	return super.treatment_staff(room)

func can_work_post(s: Dictionary, post: Dictionary, role := "") -> bool:
	return not post.get("bed_parent") and super.can_work_post(s, post, role)

func eff(s) -> float:
	return super.eff(s) * Mentor.efficiency(self, s) * (.62 if s and s.get("enteric_sick") else 1.0)

func may_take_break(s, post, threshold: float) -> bool:
	if not super.may_take_break(s, post, threshold): return false
	if s.fat >= 97.0: return true
	var dept = room_by_id(post.get("par"))
	if not dept: dept = post
	if not dept.get("quiet_breaks"): return true
	for slot in v25Group(dept):
		if not slot.queue.is_empty(): return false
	for p in S.pats:
		if p.state == "stretcher" and p.need == dept.type: return false
	return true

func updStaff(s, dt: float) -> void:
	if Duty.update_staff(self, s, dt): return
	if Hygiene.staff_update(self, s, dt): return
	if Mentor.update_staff(self, s, dt): return
	if Transport.update_staff(self, s, dt): return
	if s.type == "orderly" and s.get("transport_duty") and s.state in ["idle", "work", "clean"]:
		var old_post = room_by_id(s.room)
		if old_post and old_post.staff == s.id: old_post.staff = null
		s.room = null
		s.erase("fixed_post")
		s.task = null
		s.cl = null
		s.mop = false
		s.state = "idle"
		s.path = []
		s.fat = maxf(0.0, float(s.fat) - dt * 1.2)
		return
	if Reserve.update_worker(self, s): return
	if s.state == "class_study": return
	if Tycoon.tick_ghost_hunter(self, s, dt): return
	if Expansion.crisis_staff(self, s, dt): return
	if Expansion.morgue_transfer(self, s, dt): return
	if Traits.tick_staff_individual(self, s, dt): return
	var fat0 := float(s.get("fat", 0.0))
	super.updStaff(s, dt)
	var df := float(s.get("fat", 0.0)) - fat0
	if df > 0.0:
		s.fat = fat0 + df * Wave3.fatigue_mul(self)

func after_load() -> void:
	super.after_load()
	for room in S.rooms.duplicate(): Beds.add_beds(self, room)
	invBlk()
	Expansion.restore(self)
	Theatre.prepare(self)
	Tycoon.restore(self)
	Wave3.restore(self)
	Stories.restore(self)
	Traits.restore(self)
	Hygiene.restore(self)
	Transport.restore(self)
	_clear_legacy_pharmacy_doorways()
	S.erase("roster_next")
	for p in S.pats:
		var round_doctor = staff_by_id(p.get("round_doctor"))
		if p.has("round_doctor") and (not round_doctor or round_doctor.state != "round_visit"): p.erase("round_doctor")
	Mentor.check(self)
	if not S.cands.has("dispatcher"):
		S.cands.dispatcher = []
		for i in 3: S.cands.dispatcher.append(cand_new("dispatcher", i))
	for s in S.staff:
		var post = room_by_id(s.room)
		if post and post.type == "pharmacy" and post.staff == s.id and s.state in ["work", "goto"] and not walk(roundi(s.x), roundi(s.y)):
			var tile := doorOut(post)
			var spot := spotStaff(post)
			var route = _staff_route(tile.x, tile.y, spot) if walk(tile.x, tile.y) else null
			if route != null:
				clearSeat(s)
				s.path = route; s.v = 0.0
				s.x = float(tile.x); s.y = float(tile.y); s.state = "goto"
		if s.state in ["fetch", "pick", "carry"]:
			s.erase("body")
			s.state = "idle"
			v42Back(s)
	for p in S.pats:
		if p.state == "dead" and p.get("body") and not p.get("transport"):
			Transport.request(self, p, "morgue", true)

func _clear_legacy_pharmacy_doorways() -> void:
	var blocked := {}
	for room in rooms_of("pharmacy"):
		var outside := doorOut(room)
		if not walk(outside.x, outside.y): blocked[Vector2i(outside.x, outside.y)] = room.id
	if blocked.is_empty(): return
	for item in S.items.duplicate():
		var footprint: Array = item.get("fp", fpOf(item.type))
		var cells := tilesOf(item.x, item.y, footprint)
		if not cells.any(func(cell): return blocked.has(Vector2i(cell[0], cell[1]))): continue
		_relocate_entrance_item(item, footprint)
	for cell: Vector2i in blocked:
		if walk(cell.x, cell.y):
			msg("Освобождён вход в аптеку. Предмет перед дверью перенесён в коридор.", false, "room", int(blocked[cell]))
		else:
			msg("Вход в аптеку перекрыт. Освободите клетку перед дверью.", true, "room", int(blocked[cell]))

func _relocate_entrance_item(item: Dictionary, footprint: Array) -> void:
	var origin := Vector2i(item.x, item.y)
	var index: int = S.items.find(item)
	S.items.remove_at(index)
	invBlk()
	var keep_open: Array = S.rooms.filter(room_entrance_open)
	for distance in range(1, 7):
		for dy in range(-distance, distance + 1):
			var dx: int = distance - absi(dy)
			for offset in ([0] if dx == 0 else [-dx, dx]):
				var target := origin + Vector2i(offset, dy)
				var cells := tilesOf(target.x, target.y, footprint)
				if not cells.all(func(cell): return cell[1] < S.h - 1 and roomAt(cell[0], cell[1]) == null and walk(cell[0], cell[1])): continue
				item.x = target.x; item.y = target.y
				S.items.insert(index, item)
				invBlk()
				if keep_open.all(room_entrance_open): return
				S.items.remove_at(index)
				invBlk()
	item.x = origin.x; item.y = origin.y
	S.items.insert(index, item)
	invBlk()

func treatNow(id) -> void:
	var p = pat_by_id(id)
	if p and Expansion.in_triage(p): return
	super.treatNow(id)

func moreDiag(id) -> void:
	var p = pat_by_id(id)
	if p and Expansion.in_triage(p): return
	super.moreDiag(id)

func payroll_forecast(extra_salary := 0, extra_slots := 0, spend := 0, machine_slots := 0) -> Dictionary:
	var salaries := extra_salary
	for s in S.staff: salaries += int(s.salary)
	var wages := salaries - roundi(salaries * .08 * chiefK())
	var maintenance := monthly_maintenance(extra_slots) + machine_slots * 35
	var interest := roundi(float(S.loan) * float(L().get("loanRate", .03)))
	return {"wages": wages, "maintenance": maintenance, "interest": interest,
		"reserve": S.money - spend - wages - maintenance - interest}

func cover_suggestion() -> Dictionary:
	var target = null
	var person = null
	for r in S.rooms:
		if r.get("bed_parent") or r.staff != null or r.queue.is_empty(): continue
		if target and target.queue.size() >= r.queue.size(): continue
		for s in S.staff:
			if Reserve.waiting(self, s): continue
			if s.state != "idle" or s.room != null or s.get("vs") or not canCover(s, r.type): continue
			target = r
			person = s
			break
	return {"room": target, "staff": person} if target else {}

func apply_cover(room_id: int, staff_id: int) -> void:
	var r = room_by_id(room_id)
	var s = staff_by_id(staff_id)
	if not chiefOf() or not r or r.get("bed_parent") or r.staff != null or not s or s.state != "idle" or s.room != null or s.get("vs") or not canCover(s, r.type):
		msg("Подмена уже не требуется или сотрудник занят.")
		return
	var sp = spotStaff(r)
	if not goTo(s, sp.x, sp.y):
		msg("Нет прохода к кабинету для подмены.")
		return
	r.staff = s.id
	s.room = r.id
	s.cover = s.type != drm(r.type).staff
	s.state = "goto"
	S.v17.covers += 1
	msg("%s идёт подменять в «%s»." % [s.name, drm(r.type).name])

func hire_for_post(id: int, index: int) -> bool:
	var room = room_by_id(id)
	if not room or staff_by_id(room.staff):
		msg("На этом посту уже есть сотрудник.")
		return false
	var role: String = drm(room.type).get("staff", "")
	var candidates: Array = S.cands.get(role, [])
	if index < 0 or index >= candidates.size() or not can_work_post(candidates[index], room, role): return false
	var spot := spotStaff(room)
	if _staff_route(S.ent.x, S.ent.y, spot) == null:
		msg("Нет прохода от входа к рабочему месту.")
		return false
	var worker = hire(role, index)
	if not worker: return false
	goTo(worker, spot.x, spot.y)
	room.staff = worker.id
	worker.room = room.id
	worker.state = "goto"
	worker.fixed_post = true
	return true

func _staff_route(x: float, y: float, spot: Dictionary) -> Variant:
	if not staff_work_spot_open(spot): return null
	return path(x, y, spot.x, spot.y)

func assignment_issue(staff: Dictionary, post: Dictionary) -> String:
	if not can_work_post(staff, post): return "Для этого поста нужна другая специальность."
	if not Duty.on_duty(self, staff): return "Сотрудник вне смены. Назначьте ночное дежурство или дождитесь утра."
	if staff_engaged(staff) or post.busy != null: return "Дождитесь завершения приёма пациента."
	if staff.state not in ["idle", "work", "goto", "rest", "torest", "coffee", "tocoffee"] or Traits.is_in_romance_lock(self, staff):
		return "Сотрудник сейчас занят."
	var incumbent = staff_by_id(post.staff)
	if incumbent and incumbent != staff and staff_engaged(incumbent): return "Дождитесь освобождения поста."
	return ""

func assign_post(staff_id: int, post_id: int, from_drop := false) -> bool:
	var staff = staff_by_id(staff_id)
	var post = room_by_id(post_id)
	if not staff or not post: return false
	var problem := assignment_issue(staff, post)
	if not problem.is_empty():
		if not from_drop: msg(problem)
		return false
	var incumbent = staff_by_id(post.staff)
	var spot := spotStaff(post)
	var start := Vector2(staff.x, staff.y)
	if from_drop or not walk(roundi(start.x), roundi(start.y)) and not staff.get("vs"):
		var entry := doorOut(post)
		if not walk(entry.x, entry.y): return false
		start = Vector2(entry.x, entry.y)
	var route = _staff_route(start.x, start.y, spot)
	if route == null:
		if not from_drop: msg("Нет свободного прохода к рабочему месту.")
		return false
	if incumbent and incumbent != staff: releaseCover(incumbent, post)
	releaseCover(staff, room_by_id(staff.room))
	staff.x = start.x; staff.y = start.y
	if from_drop: staff.drop_revision = int(staff.get("drop_revision", 0)) + 1
	staff.oa = null; staff.restKey = null; staff.v = 0.0
	staff.path = route
	staff.state = "goto"
	staff.room = post.id
	staff.fixed_post = true
	post.staff = staff.id
	msg("%s направлен(а) в «%s»." % [staff.name, drm(post.type).name])
	return true

func available_for_post(post: Dictionary):
	var employee = null
	var best := -INF
	for worker in S.staff:
		if worker.room != null or worker.state != "idle" or not can_work_post(worker, post): continue
		var score := float(worker.skill) - float(worker.fat) * .5
		if score <= best: continue
		var spot := spotStaff(post)
		if path(worker.x, worker.y, spot.x, spot.y) == null: continue
		employee = worker
		best = score
	return employee

func refill_colors(id: int) -> void:
	var r = room_by_id(id)
	if not r or r.type != "colors" or S.money < Expansion.REFILL or int(r.get("cartridges", Expansion.CARTRIDGES)) >= Expansion.CARTRIDGES: return
	cash("service", -Expansion.REFILL)
	r.cartridges = Expansion.CARTRIDGES
	msg("Картриджи в кабинете цветовосстановления пополнены.")

func chips() -> Array:
	var h := super.chips()
	var st_n := int(S.get("stars", 0))
	if st_n > 0:
		h.append([Tycoon.stars_badge(st_n), "#6b5418"])
	var pk := Tycoon.price_mul(self)
	if absf(pk - 1.0) > 0.01:
		var pct := roundi((pk - 1.0) * 100.0)
		h.append(["💵 %+d%%" % pct, "#7a3b2e" if pct > 0 else "#2a606c"])
	var shady = S.get("shady_active")
	if shady is Dictionary and not shady.is_empty():
		h.append(["💼 %d/%d" % [int(shady.progress), int(shady.target)], "#5e366e"])
	var feed: Array = S.get("social_feed", [])
	if not feed.is_empty():
		var bad := bool(feed[0].get("bad", false))
		h.append(["📱 %d" % feed.size(), "#8c3333" if bad else "#2d5d6e"])
	var ghosts: Array = S.get("ghosts", [])
	if not ghosts.is_empty():
		h.append(["👻 %d" % ghosts.size(), "#2b6e78"])
	if S.get("poach_offer") != null:
		h.append(["🕵️ Оффер!", "#8a4820"])
	if (not L().get("locked") or resDone()) and (first_room("research") != null or gnum(S, "rp", 0) >= 1.0):
		h.append(["🔬 %d" % int(floor(gnum(S, "rp", 0))), "#2b5b70"])
	if S.get("power_outage") != null:
		h.append(["⚡ Сбой сети!", "#9c3824"])
	var sea := Wave3.season_info(self)
	h.append(["%s %s" % [str(sea.icon), str(sea.name)], "#2f5768"])
	if S.get("sandbox"):
		h.append(["🏖 Песочница", "#2f6846"])
	return h
