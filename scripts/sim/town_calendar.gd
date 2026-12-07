extends RefCounted

const EVENTS := {
	"marathon": {"title": "Марафон «Ни шагу пешком»", "room": "trauma", "disease": "finish_fever", "reward": 1550,
		"detail": "Бегуны махнули мимо финиша. Подготовьте травматолога и примите троих, кто всё-таки остановился."},
	"fair": {"title": "Ярмарка лечебных сиропов", "room": "pharmacy", "disease": "soapsneeze", "reward": 900,
		"detail": "Город ждёт дегустацию сиропов. Подготовьте аптеку к трём посетителям с мыльным чихом."},
}

static func register(sim) -> void:
	var illness := {"id": "finish_fever", "name": "Финишная лихорадка", "cure": "trauma", "fee": 1350,
		"diff": .37, "color": "#e4814a", "icon": "🏃", "desc": "Ноги продолжают бежать после финиша. Травматолог возвращает им обычный ритм."}
	sim.D.dis[illness.id] = illness
	sim.D.diseases.append(illness)

static func on_day(sim) -> void:
	if sim.S.lv < 1 or sim.S.get("sandbox") or sim.S.has("challenge") or sim.S.cured < 6: return
	var state: Dictionary = sim.S.get_or_add("town_events", {"next": 22, "serial": 0, "history": []})
	var current: Dictionary = state.get("current", {})
	if not current.is_empty():
		if sim.S.day >= current.due:
			close(sim, current, current.cured >= 2)
		return
	if sim.S.day < state.next: return
	var kind := "marathon" if sim.S.lv >= 2 and (int(state.serial) + int(sim.S.lv)) % 2 == 0 and not sim.roomLocked("trauma") else "fair"
	state.serial += 1
	state.current = {"id": int(state.serial), "kind": kind, "start": int(sim.S.day) + 5, "due": int(sim.S.day) + 25,
		"accepted": false, "arrived": 0, "cured": 0, "next_arrival": 0.0}
	sim.msg("📅 Городской календарь · «%s» через 5 дней." % EVENTS[kind].title, true, "town")

static func accept(sim, id: int, value := true) -> bool:
	var current: Dictionary = sim.S.get("town_events", {}).get("current", {})
	if current.is_empty() or current.id != id or sim.S.day >= current.start: return false
	current.accepted = value
	return true

static func tick(sim) -> void:
	var current: Dictionary = sim.S.get("town_events", {}).get("current", {})
	if current.is_empty() or not current.accepted or sim.S.day < current.start or current.arrived >= 3: return
	if sim.S.t < float(current.next_arrival): return
	var info: Dictionary = EVENTS[current.kind]
	var p: Dictionary = sim.spawn_special_patient()
	p.dis = info.disease
	p.look_case = p.dis
	p.erase("masked_orig")
	p.erase("masked_into")
	p.need = info.room
	p.known = true
	p.cert = .93
	p.town_event = int(current.id)
	p.wcDone = true
	p.health = 91.0
	if current.kind == "marathon": p.story_line = "Где финиш? Я его уже три раза пробежал."
	current.arrived += 1
	current.next_arrival = sim.S.t + 10.0
	if current.arrived == 1:
		sim.msg("📻 Участники события «%s» подходят к больнице." % info.title, true, "town")
		var desk = sim.first_room("dispatch")
		if desk and sim.staffReady(desk):
			sim.events.append(["voice_pa", {"key": "town:%d" % current.id, "priority": 65, "clip": "town"}])

static func on_cured(sim, p: Dictionary) -> void:
	if not p.has("town_event"): return
	var current: Dictionary = sim.S.get("town_events", {}).get("current", {})
	if current.get("id") != p.town_event: return
	current.cured += 1
	if current.cured == 3: close(sim, current, true)

static func close(sim, record: Dictionary, successful: bool) -> void:
	var state: Dictionary = sim.S.town_events
	var info: Dictionary = EVENTS[record.kind]
	var status := "Выполнен" if successful else ("Завершён без премии" if record.accepted else "Клиника пропустила")
	state.history.push_front({"kind": record.kind, "day": int(sim.S.day), "cured": int(record.cured), "status": status})
	if state.history.size() > 5: state.history.resize(5)
	state.erase("current")
	state.next = int(sim.S.day) + 24
	if successful:
		sim.cash("town_contracts", int(info.reward))
		sim.S.earn += int(info.reward)
		sim.change_reputation(8.0, "town")
		sim.msg("📅 Городская смена завершена. Вылечено %d из 3, премия +$%d." % [record.cured, info.reward], true, "town")

static func valid_state(state: Dictionary) -> bool:
	var calendar = state.get("town_events")
	if calendar == null: return true
	if not calendar is Dictionary or not calendar.get("history") is Array or calendar.history.size() > 5: return false
	for entry in calendar.history:
		if not entry is Dictionary or not EVENTS.has(entry.get("kind")) or not entry.get("status") is String: return false
	var record = calendar.get("current")
	if record == null: return true
	if not record is Dictionary or not EVENTS.has(record.get("kind")) or not record.get("accepted") is bool: return false
	for key in ["id", "start", "due", "arrived", "cured", "next_arrival"]:
		var val = record.get(key)
		if not (val is float or val is int) or not is_finite(float(val)): return false
	return record.arrived >= 0 and record.arrived <= 3 and record.cured >= 0 and record.cured <= record.arrived
