extends RefCounted

const MESS_LIMIT := 36
const STAFF_ROLES := ["doctor", "nurse", "receptionist", "dispatcher"]
const CLOSED_AT := 68

static func soil(room: Dictionary) -> int:
	return int(room.get("soil", CLOSED_AT if room.get("dirty") else 0))

static func use_toilet(sim, room: Dictionary, actor: Dictionary) -> void:
	var infectious := Sim.Enteric.sick(actor)
	var severe: bool = infectious or (actor.get("dis") == "diarrhea" and not actor.get("healed"))
	room.soil = 100 if infectious else mini(100, soil(room) + (70 if severe else 19))
	if infectious: room.enteric_dirt = true
	if room.soil < CLOSED_AT or room.get("dirty"): return
	room.dirty = true
	sim.S.wcDirty = int(sim.S.get("wcDirty", 0)) + 1
	var parent: int = room.par if room.get("par") else room.id
	sim.msg("Туалет закрыт на уборку. Посетители ищут другой.", false, "room", parent)

static func clean_toilet(room: Dictionary) -> void:
	room.dirty = false
	room.soil = 0
	room.erase("enteric_dirt")

static func toilet_for(sim, actor: Dictionary, limit := 25.0):
	var chosen = null
	var distance := INF
	var infectious := Sim.Enteric.sick(actor)
	for room in sim.S.rooms:
		if room.type != "toilet" or room.busy != null or room.get("dirty"): continue
		var reserved: bool = room.get("enteric_only", false)
		if reserved and not infectious: continue
		if sim.S.staff.any(func(worker):
			return worker.get("mop") and worker.get("task") and worker.task.k == "wc" and is_same(worker.task.o, room)): continue
		var spot = sim.wcCleanSpot(room)
		if not spot: continue
		var d := absf(float(actor.x) - spot.x) + absf(float(actor.y) - spot.y)
		var score := d + (0.0 if reserved or not infectious else 12.0)
		if d >= limit or score >= distance or sim.path(actor.x, actor.y, spot.x, spot.y) == null: continue
		chosen = room
		distance = score
	return chosen

static func spill(sim, actor: Dictionary, kind: int) -> bool:
	var tile := Vector2i(roundi(actor.x), roundi(actor.y))
	var infectious := kind > 0 and Sim.Enteric.sick(actor)
	if tile.y >= sim.S.h - 1 or not sim.walk(tile.x, tile.y) or (not infectious and sim.roomAt(tile.x, tile.y)): return false
	if kind == 0 and use_bin(sim, actor, 22.0): return true
	if sim.S.litter.size() >= MESS_LIMIT: return false
	var offset := Vector2.ZERO
	if actor.has("type"):
		var variant := posmod(hash([int(actor.id), floori(sim.S.t)]), 100)
		offset = Vector2(float(variant) / 99.0 - .5, float(variant % 10) / 9.0 - .5) * .36
	else:
		offset = Vector2(sim.rnd(-.18, .18), sim.rnd(-.18, .18))
	var entry := {"x": float(actor.x) + offset.x, "y": float(actor.y) + offset.y, "v": kind, "source": int(actor.id)}
	if infectious:
		entry.x = float(tile.x)
		entry.y = float(tile.y)
		entry.enteric = true
	sim.S.litter.append(entry)
	if kind == 2:
		if actor.has("pat"): actor.pat = maxf(0.0, float(actor.pat) - 9.0)
		else: actor.fat = minf(100.0, float(actor.fat) + 9.0)
		TraitBehaviors.set_bubble(actor, "Вот это конфуз…", sim.S.t, 2.0)
	return true

static func use_bin(sim, actor: Dictionary, amount: float) -> bool:
	for bin in sim.S.items:
		if bin.type != "bin" or float(bin.get("fill", 0.0)) >= 100: continue
		if absf(float(bin.x) - actor.x) + absf(float(bin.y) - actor.y) > 3.5: continue
		bin.fill = minf(100.0, float(bin.get("fill", 0.0)) + amount)
		return true
	return false

static func litter_weight(entry: Dictionary) -> float:
	var base := 1.0 if not entry.get("v") else (2.0 if int(entry.v) == 1 else 3.0)
	return base + (1.5 if entry.get("enteric") else 0.0)

static func nearby(sim, actor: Dictionary) -> float:
	var penalty := 0.0
	for entry in sim.S.litter:
		if absf(float(entry.x) - actor.x) + absf(float(entry.y) - actor.y) < 3.8: penalty += litter_weight(entry)
	return minf(penalty, 12.0)

static func tick(sim) -> void:
	if sim.S.t < float(sim.S.get("hygiene_next", 0.0)): return
	sim.S.hygiene_next = sim.S.t + 1.25
	var candidates: Array = sim.S.staff.filter(func(s):
		return s.type in STAFF_ROLES and s.state in ["idle", "goto", "torest", "tocoffee"])
	for actor in candidates:
		if sim.S.t < float(actor.get("hygiene_mess_cd", 0.0)) or actor.get("vs"): continue
		var roll := posmod(hash([int(actor.id), floori(sim.S.t / 1.25)]), 1000)
		var nausea: bool = sim.S.litter.size() > 2 and nearby(sim, actor) >= 5.0
		if nausea and roll < 26 and spill(sim, actor, 1):
			actor.hygiene_mess_cd = sim.S.t + 28.0
		elif roll >= 26 and roll < (68 if actor.get("trait") == "slob" else 35) and spill(sim, actor, 0):
			actor.hygiene_mess_cd = sim.S.t + 18.0

static func on_day(sim) -> void:
	if sim.S.has("challenge"): return
	var backlog := 0.0
	for entry in sim.S.litter: backlog += litter_weight(entry)
	var dirty: Array = sim.S.rooms.filter(func(room): return room.type == "toilet" and room.get("dirty"))
	var level := backlog + dirty.size() * 3.0
	if level < 8.0:
		sim.S.erase("hygiene_backlog_days")
		return
	sim.S.hygiene_backlog_days = int(sim.S.get("hygiene_backlog_days", 0)) + 1
	if sim.S.hygiene_backlog_days < 3 or sim.S.day % 3 != 0: return
	sim.change_reputation(-clampf(level * .18, 2.0, 6.0), "cleanliness")

static func _can_leave(sim, staff: Dictionary) -> bool:
	var available: bool = staff.state in ["idle", "work", "goto", "rest", "torest"] and (not staff.get("vs") or staff.vs.ph == "sat")
	return available and not sim.staff_engaged(staff) and not TraitBehaviors.is_in_romance_lock(sim, staff)

static func staff_update(sim, staff: Dictionary, dt: float) -> bool:
	if staff.state == "staff_wc":
		_staff_visit(sim, staff, dt)
		return true
	if staff.type not in STAFF_ROLES or sim.S.has("challenge") or sim.S.day < 5 or sim.S.cured < 2: return false
	if staff.state in ["idle", "work", "goto", "rest", "torest"]:
		staff.wc_pressure = float(staff.get("wc_pressure", 0.0)) + dt
	var due := 185.0 + float(int(staff.id) % 7) * 19.0
	if float(staff.get("wc_pressure", 0.0)) < due or not _can_leave(sim, staff): return false
	if sim.S.t < float(staff.get("wc_retry", 0.0)): return false
	staff.wc_retry = sim.S.t + 1.5
	var room = toilet_for(sim, staff)
	if room:
		var spot: Dictionary = sim.wcCleanSpot(room)
		if not sim.goTo(staff, spot.x, spot.y): return false
		sim.clearSeat(staff)
		staff.oa = null
		staff.restKey = null
		staff.state = "staff_wc"
		staff.wcRoom = room.id
		staff.wc_phase = "wc1"
		room.busy = staff.id
		return true
	if float(staff.wc_pressure) < due + 24.0: return false
	if spill(sim, staff, 2):
		staff.wc_pressure = 0.0
	else:
		var post = sim.roomAt(roundi(staff.x), roundi(staff.y))
		if post:
			var exit: Dictionary = sim.doorOut(post)
			if sim.goTo(staff, exit.x, exit.y):
				sim.clearSeat(staff)
				staff.state = "staff_wc"
				staff.wc_phase = "accident"
				return true
	return false

static func _staff_visit(sim, staff: Dictionary, dt: float) -> void:
	if staff.get("wc_phase") == "accident":
		if sim.move(staff, dt, 3.0):
			spill(sim, staff, 2)
			_return_staff(sim, staff)
		return
	var room = sim.room_by_id(staff.get("wcRoom"))
	if not room or room.busy != staff.id:
		_return_staff(sim, staff)
		return
	match staff.wc_phase:
		"wc1":
			if sim.move(staff, dt, 3.0):
				sim.takeSeat(staff, sim.spotPatient(room))
				staff.wc_phase = "wc2"
				staff.wc_time = 4.5
		"wc2":
			if staff.get("vs") and staff.vs.ph == "down": return
			staff.wc_time -= dt
			if staff.wc_time > 0.0: return
			if staff.get("vs"):
				sim.leaveSeat(staff)
				return
			use_toilet(sim, room, staff)
			var spot: Dictionary = room.sp.wash
			if not sim.goTo(staff, spot.x, spot.y):
				_return_staff(sim, staff)
				return
			staff.wc_phase = "wc3"
		"wc3":
			if sim.move(staff, dt):
				staff.wash = true
				staff.t = 3.2
				staff.wc_phase = "wc4"
		"wc4":
			staff.t -= dt
			if staff.t <= 0.0: _return_staff(sim, staff)
		_: _return_staff(sim, staff)

static func _return_staff(sim, staff: Dictionary) -> void:
	var room = sim.room_by_id(staff.get("wcRoom"))
	if room and room.busy == staff.id: room.busy = null
	sim.clearSeat(staff)
	staff.erase("wcRoom")
	staff.erase("wc_phase")
	staff.erase("wc_time")
	staff.wc_pressure = 0.0
	TraitBehaviors._return_to_post(sim, staff)

static func restore(sim) -> void:
	for staff in sim.S.staff:
		if staff.state == "staff_wc": _return_staff(sim, staff)
