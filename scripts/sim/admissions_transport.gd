extends RefCounted

const UNLOAD_TIME := 1.5
const WORK_STATES := ["stretcher_pickup", "stretcher_carry", "stretcher_handoff"]

static func unload(p: Dictionary, stretcher := true) -> void:
	p.state = "stretcher" if stretcher else "ambulance_walkout"
	p.stretcher_case = stretcher
	p.transport = {"unload": 0.0, "wait": 0.0, "carrier": null, "moving": false, "warned": false, "outside": true}
	p.thought = "🚑"

static func request(sim, p: Dictionary, need: String, deceased := false) -> void:
	if not deceased: Sim.Expansion.route(sim, p, need)
	sim.clearSeat(p)
	p.v = 0.0
	p.state = "dead" if deceased else "stretcher"
	p.need = need
	p.transport = {"unload": UNLOAD_TIME, "wait": 0.0, "carrier": null, "moving": false, "warned": false, "outside": false}
	if deceased: p.body = "wait"
	else:
		p.stretcher_case = true
		p.thought = "🚑"

static func update_patient(sim, p: Dictionary, dt: float) -> bool:
	if p.state == "ambulance_walkout":
		p.transport.unload += dt
		if p.transport.unload >= UNLOAD_TIME:
			p.erase("transport")
			Sim.Expansion.route(sim, p, p.need)
		return true
	if not p.get("transport"): return false
	var ride: Dictionary = p.transport
	if ride.unload < UNLOAD_TIME:
		ride.unload = minf(UNLOAD_TIME, float(ride.unload) + dt)
		return true
	var carrier = sim.staff_by_id(ride.carrier)
	if not carrier or carrier.get("transport_patient") != p.id or carrier.state not in WORK_STATES:
		ride.carrier = null
		ride.moving = false
	if p.state == "dead":
		ride.wait += dt
		if not ride.moving and ride.wait >= 18.0 and not ride.warned:
			ride.warned = true
			sim.msg("Санитар нужен для перевозки в морг.", true, "orderly")
		# Preserve the body while a morgue can accept it. Otherwise the city collects it.
		if not carrier and ride.wait > 160.0 and (not sim.first_room("morgue") or sim.morgueFree() <= 0):
			p.erase("transport")
			p.body = null
			p.t = 0.0
			sim.msg("Умершего забрала городская служба.")
		return true
	if not ride.moving:
		ride.wait += dt
		if ride.wait >= 18.0 and not ride.warned:
			ride.warned = true
			sim.change_reputation(-3.0, "transfer")
			sim.msg("🚑 %s ждёт перевода в «%s». Нужен свободный санитар." % [p.name, sim.drm(p.need).name], true, "orderly")
	var outside: bool = ride.get("outside", true)
	var decay := (0.16 if ride.moving else 0.57) if outside else (0.05 if ride.moving else 0.19)
	p.health -= dt * decay * TycoonSystems.decay_mul(sim)
	if p.health <= 0:
		p.erase("transport")
		sim.die(p, "stretcher_delay" if outside else "internal_transfer")
		if outside:
			sim.cash("fines", -350.0)
			sim.msg("🚑 Пациент скончался до передачи врачу. Больница оплачивает $350 за сорванный вызов.", true, "payroll")
	return true

static func dispatch(sim) -> void:
	if sim.S.t < float(sim.S.get("stretcher_dispatch_at", 0)): return
	sim.S.stretcher_dispatch_at = sim.S.t + 0.65
	var requests: Array = sim.S.pats.filter(func(p):
		return p.get("transport") and p.state != "ambulance_walkout" and p.transport.unload >= UNLOAD_TIME and p.transport.carrier == null)
	requests.sort_custom(func(a, b):
		var urgency_a := 1000.0 if a.state == "dead" else float(a.health) - (24.0 if a.transport.get("priority") else 0.0)
		var urgency_b := 1000.0 if b.state == "dead" else float(b.health) - (24.0 if b.transport.get("priority") else 0.0)
		return urgency_a < urgency_b if urgency_a != urgency_b else int(a.id) < int(b.id))
	for p in requests:
		if p.get("postop"):
			var bed = Sim.Beds.resolve_transport(sim, p)
			if bed: p.need = bed.type
		_assign(sim, p)

static func prioritize(sim, id: int) -> bool:
	var p = sim.pat_by_id(id)
	if not p or not p.get("transport") or p.state == "ambulance_walkout" or p.transport.carrier != null: return false
	p.transport.priority = true
	if p.transport.unload >= UNLOAD_TIME and _assign(sim, p):
		sim.msg("Санитар идёт к %s." % p.name)
	else:
		sim.msg("Перевозка «%s» поставлена в приоритет." % p.name)
	return true

static func available(sim, s: Dictionary) -> bool:
	if s.type != "orderly" or s.state not in ["idle", "work", "clean"] or s.get("vs") or s.get("body"): return false
	var post = sim.room_by_id(s.room)
	return post == null or post.busy == null

static func _assign(sim, p: Dictionary) -> bool:
	var orderlies: Array = sim.S.staff.filter(func(worker): return available(sim, worker))
	if orderlies.is_empty(): return false
	var room = destination(sim, p)
	if room == null: return false
	if _handoff_path(sim, p, room) == null: return false
	var selected = null
	var best := INF
	var chosen: Array = []
	for s in orderlies:
		var route = sim.path(s.x, s.y, p.x, p.y)
		if route == null: continue
		var eta := float(route.size()) / clampf(float(sim.eff(s)), .6, 1.3) + (0.0 if s.get("transport_duty") else 1.5)
		if eta >= best: continue
		selected = s
		chosen = route
		best = eta
	if selected == null: return false
	selected.path = chosen
	selected.task = null
	selected.cl = null
	selected.mop = false
	selected.state = "stretcher_pickup"
	selected.transport_patient = p.id
	p.transport.carrier = selected.id
	return true

static func destination(sim, p: Dictionary):
	if p.need == Sim.Partner.NEED: return Sim.Partner.destination(sim, p)
	if p.get("postop"): return Sim.Beds.reserved(sim, p)
	if p.state == "dead" and sim.morgueFree() <= 0: return null
	if p.need == "intake":
		var intake = sim.room_by_id(p.get("intake_room"))
		if intake and intake.type == "intake": return intake
		var preferred = Sim.Expansion.preferred_intake(sim)
		return preferred if preferred else sim.first_room("gp")
	var need: String = p.need
	var selected = null
	var best := INF
	for room in sim.rooms_of(need):
		if room.get("par") and need not in Sim.Beds.TYPES: continue
		var score := absf(float(p.x) - float(room.door.x)) + absf(float(p.y) - float(room.door.y))
		score += 3.0 * room.queue.size()
		if room.busy != null or Sim.Beds.booked_for(sim, room): score += 20.0
		if p.state != "dead" and not sim.staffReady(room): score += 25.0
		if score < best:
			selected = room
			best = score
	return selected

static func _handoff_path(sim, from: Dictionary, room):
	if room.type == Sim.Partner.NEED: return sim.path(from.x, from.y, room.gate_x, sim.S.h - 1)
	var door: Dictionary = room.door
	var exit: Dictionary = sim.doorOut(room)
	var inside := Vector2i(2 * int(door.x) - int(exit.x), 2 * int(door.y) - int(exit.y))
	for cell in [inside, Vector2i(door.x, door.y)]:
		if not sim.walk(cell.x, cell.y): continue
		var route = sim.path(from.x, from.y, cell.x, cell.y)
		if route != null: return route
	return null

static func update_staff(sim, s: Dictionary, dt: float) -> bool:
	if s.state not in WORK_STATES: return false
	var p = sim.pat_by_id(s.get("transport_patient"))
	if not p or not p.get("transport") or p.transport.carrier != s.id:
		_release(sim, s)
		return true
	var room = destination(sim, p) if s.state == "stretcher_pickup" or p.need == Sim.Partner.NEED else sim.room_by_id(p.transport.get("target"))
	if not room or (p.state == "dead" and sim.morgueFree() <= 0):
		p.transport.carrier = null
		p.transport.moving = false
		_release(sim, s)
		return true
	if s.state == "stretcher_pickup":
		if not sim.move(s, dt): return true
		var route = _handoff_path(sim, s, room)
		if route == null:
			p.transport.carrier = null
			_release(sim, s)
			return true
		s.path = route
		s.state = "stretcher_carry"
		p.transport.moving = true
		p.transport.target = room.id
		return true
	if s.state == "stretcher_carry":
		var pace := clampf(float(sim.eff(s)), 0.65, 1.45)
		var arrived: bool = sim.move(s, dt, 1.7 * pace)
		p.x = s.x
		p.y = s.y
		p.dir = s.dir
		p.yaw = s.yaw
		if arrived:
			s.state = "stretcher_handoff"
			s.transfer_until = sim.S.t + .85
			if p.state != "dead" and room.type != Sim.Partner.NEED: _notify_receiving_team(sim, room, p)
		return true
	if sim.S.t >= float(s.get("transfer_until", 0.0)):
		var outside: bool = p.transport.get("outside", true)
		p.erase("transport")
		if p.state == "dead":
			sim.store_in_morgue(p)
		elif room.type == Sim.Partner.NEED:
			Sim.Partner.at_gate(sim, p)
		else:
			p.stretcher_case = true
			p.intake_room = room.id if room.type == "intake" else null
			Sim.Expansion.route(sim, p, str(room.type))
			if outside: sim.S.stretcher_delivered = int(sim.S.get("stretcher_delivered", 0)) + 1
			else: sim.S.internal_transfers = int(sim.S.get("internal_transfers", 0)) + 1
			sim.msg("🚑 %s доставлен(а) в «%s»." % [p.name, sim.drm(room.type).name])
			Sim.Stories.note(sim, p, "Передан бригаде · %s" % sim.drm(room.type).name)
		s.transfers = int(s.get("transfers", 0)) + 1
		s.fat = minf(100.0, float(s.fat) + 3.0)
		sim.gainXp(s, .7)
		_release(sim, s)
	return true

static func _notify_receiving_team(sim, room: Dictionary, p: Dictionary) -> void:
	if room.busy != null: return
	for post in [room, sim.room_by_id(room.get("doctor_post"))]:
		if not post: continue
		var staff = sim.staff_by_id(post.staff)
		if staff and staff.state == "work" and not staff.get("vs"):
			staff.receive_patient = p.id
			staff.receive_until = sim.S.t + .85

static func _release(sim, s: Dictionary) -> void:
	s.erase("transport_patient")
	s.erase("transfer_until")
	s.path = []
	s.state = "idle"
	sim.v42Back(s)

static func restore(sim) -> void:
	for s in sim.S.staff:
		if s.state in WORK_STATES: _release(sim, s)
	for p in sim.S.pats:
		if p.get("transport"):
			p.transport.carrier = null
			p.transport.moving = false
