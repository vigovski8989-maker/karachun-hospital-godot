extends RefCounted

const NEED := "partner_transfer"
const FEE := 180
const MIN_HEALTH := 24.0
const BOARD_TIME := 2.0

static func register(sim) -> void:
	sim.D.rooms[NEED] = {"name": "Межбольничный перевод", "staff": null, "cost": 0, "min": [1, 1], "passive": true, "color": "#d5f4ef"}

static func quote(sim, p: Dictionary) -> Dictionary:
	if not sim.first_room("intake") or sim.S.has("challenge"): return {}
	if not p.known or p.get("healed") or p.get("inf") or p.get("vip") or p.get("postop") or p.get("story_guest"): return {}
	if str(p.state) not in ["seek", "queue", "stretcher"] or float(p.cert) < .5 or p.need in ["intake", "icu", "epidemiology", NEED]: return {}
	if p.get("transport") and p.transport.carrier != null: return {}
	var cure: String = sim.D.dis[p.dis].cure
	var capacity: Array = sim.rooms_of(cure).filter(func(room):
		return (sim.staffReady(room) and room.queue.size() < 4 and
			(not Sim.Theatre.is_operating(cure) or Sim.Beds.available(sim, room, float(p.health)) != null)))
	if not capacity.is_empty() and not (cure == "transplant" and not p.get("organ") and not sim.freeOrgan(sim.needOrgan(p))): return {}
	var clinic := _clinic(cure)
	var occupied: bool = sim.S.get("partner_trip") != null
	var reason := "Уже выполняется перевод" if occupied else ("Сначала стабилизируйте пациента" if p.health < MIN_HEALTH else "")
	return {"clinic": clinic, "type": cure, "fee": FEE, "reason": reason}

static func _clinic(cure: String) -> String:
	if Sim.Theatre.is_operating(cure) or cure in ["trauma", "cardio"]: return "Городской хирургический центр"
	if cure in ["psych", "acoustics"]: return "Клиника «Тихий этаж»"
	return "Городская многопрофильная больница"

static func send(sim, id: int) -> bool:
	var p = sim.pat_by_id(id)
	if not p: return false
	var offer := quote(sim, p)
	if offer.is_empty() or not str(offer.reason).is_empty(): return false
	var intake = Sim.Expansion.preferred_intake(sim)
	var gate := Sim.Expansion.gate_for_room(sim, intake)
	var floor_y := int(sim.S.h) - 1
	if sim.path(p.x, p.y, gate, floor_y) == null: return false
	var original: String = p.need
	var stretcher: bool = p.get("stretcher_case", false) or p.health < 56.0
	sim.S.partner_trip = {"patient": id, "clinic": offer.clinic, "return_need": original,
		"phase": "queued", "time": 0.0, "gate_x": gate, "intake": int(intake.id), "until": sim.S.t + 144.0}
	if stretcher:
		Sim.Transport.request(sim, p, NEED)
	else:
		Sim.Expansion.route(sim, p, NEED)
		sim.clearSeat(p)
		sim.goTo(p, gate, floor_y)
		p.state = "partner_wait"
	Sim.Stories.note(sim, p, "Согласован перевод · " + str(offer.clinic))
	sim.msg("🚑 %s: согласован перевод в «%s»." % [p.name, offer.clinic], true, "dispatch")
	return true

static func destination(sim, p: Dictionary):
	var trip = sim.S.get("partner_trip")
	if not trip or trip.patient != p.id: return null
	return {"id": -1, "type": NEED, "gate_x": trip.gate_x}

static func at_gate(sim, p: Dictionary) -> void:
	var trip = sim.S.get("partner_trip")
	if not trip or trip.patient != p.id: return
	p.x = float(trip.gate_x)
	p.y = float(sim.S.h - 1)
	p.board_on_stretcher = p.get("stretcher_case", false) or p.health < 56.0
	p.state = "partner_wait"
	p.path = []
	p.thought = "🚑"
	trip.at_gate = true

static func update_patient(sim, p: Dictionary, dt: float) -> bool:
	if p.state not in ["partner_wait", "partner_board"]: return false
	var trip = sim.S.get("partner_trip")
	if not trip or trip.patient != p.id:
		Sim.Expansion.route(sim, p, str(sim.D.dis[p.dis].cure))
		return true
	if p.state == "partner_wait":
		p.health -= .13 * dt * TycoonSystems.decay_mul(sim)
		if p.health <= 0.0:
			sim.die(p, "transfer_wait")
		elif not trip.get("at_gate") and sim.move(p, dt):
			at_gate(sim, p)
	return true

static func tick(sim, dt: float) -> void:
	var trip = sim.S.get("partner_trip")
	if not trip: return
	trip.time += dt
	if trip.phase == "departure":
		if trip.time >= Sim.Expansion.AMBULANCE_DEPARTURE + 1.0: sim.S.erase("partner_trip")
		return
	var p = sim.pat_by_id(trip.patient)
	if not p or p.state == "dead" or sim.S.t > trip.until:
		_cancel(sim, trip, p)
		return
	match str(trip.phase):
		"queued":
			if sim.S.get("ambulance"): return
			trip.phase = "approach"
			trip.time = 0.0
			sim.snd("siren")
		"approach":
			if trip.time < Sim.Expansion.AMBULANCE_APPROACH: return
			trip.phase = "boarding"
			trip.time = 0.0
		"boarding":
			if not trip.get("at_gate"): return
			if p.state == "partner_wait":
				p.state = "partner_board"
				trip.time = 0.0
			elif trip.time >= BOARD_TIME:
				_complete(sim, trip, p)

static func _cancel(sim, trip: Dictionary, p) -> void:
	if p and p.state != "dead":
		p.erase("board_on_stretcher")
		p.erase("transport")
		if p.get("stretcher_case") or p.health < 56.0:
			Sim.Transport.request(sim, p, str(trip.return_need))
		else:
			Sim.Expansion.route(sim, p, str(trip.return_need))
	sim.S.transfer_trust = maxi(0, int(sim.S.get("transfer_trust", 50)) - 7)
	sim.msg("Перевозка в соседнюю больницу сорвалась. Бригада уезжает.", true, "dispatch")
	if trip.phase == "queued":
		sim.S.erase("partner_trip")
	else:
		trip.phase = "departure"
		trip.time = 0.0

static func _complete(sim, trip: Dictionary, p: Dictionary) -> void:
	if p.get("emg") and sim.S.get("em") and sim.S.em.ids.any(func(id): return int(id) == int(p.id)):
		sim.S.em.referred = int(sim.S.em.get("referred", 0)) + 1
	sim._forget_walker(p)
	sim.S.pats.erase(p)
	sim.S.partner_completed = int(sim.S.get("partner_completed", 0)) + 1
	sim.S.transfer_trust = mini(100, int(sim.S.get("transfer_trust", 50)) + 8)
	sim.cash("care_transfer", FEE)
	sim.S.earn += FEE
	sim.change_reputation(3.0, "transfer")
	trip.phase = "departure"
	trip.time = 0.0
	sim.msg("🚑 %s принят(а) партнёром. Компенсация за подготовку +$%d." % [p.name, FEE], true, "dispatch")

static func valid_state(state: Dictionary) -> bool:
	var trip = state.get("partner_trip")
	if trip == null: return true
	if not trip is Dictionary or trip.get("phase") not in ["queued", "approach", "boarding", "departure"]: return false
	for key in ["time", "gate_x", "patient", "intake", "until"]:
		var value = trip.get(key)
		if not (value is float or value is int) or not is_finite(float(value)): return false
	return trip.get("clinic") is String and trip.get("return_need") is String and float(trip.gate_x) >= 0 and float(trip.gate_x) < float(state.w)
