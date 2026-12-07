extends RefCounted

const ROOMS := ["surgery", "neurosurgery", "transplant"]
const POSTS := {"theatre_doctor": "doctor", "theatre_nurse": "nurse", "theatre_assistant": "nurse"}
const TITLES := {"theatre_doctor": "Врач-ассистент", "theatre_nurse": "Операционная медсестра", "theatre_assistant": "Медсестра-ассистент"}

static func is_operating(type: String) -> bool:
	return type in ROOMS

static func register(sim) -> void:
	for type in POSTS:
		sim.D.rooms[type] = {"name": TITLES[type], "staff": POSTS[type], "cost": 0, "min": [4, 4], "passive": true, "color": "#cce7e1"}
	for type in ROOMS:
		sim.D.rooms[type].desc += " Для операции нужны ведущий врач, врач-ассистент и две медсестры. После операции санитар перевозит пациента в реанимацию или палату, если они построены."
	sim.D.rooms.morgue_pathology = {"name": "Патологоанатом", "staff": "doctor", "cost": 0, "min": [4, 4], "passive": true, "color": "#e1ddd8"}

static func posts(sim, room) -> Array:
	var primary = sim.room_by_id(room.get("par"))
	var station_id: int = int(primary.id) if primary and primary.type == room.type else int(room.id)
	var result := []
	for post in sim.S.rooms:
		if post.get("par") == station_id and (POSTS.has(post.type) or post.type == "morgue_pathology"): result.append(post)
	return result

static func prepare(sim) -> void:
	for room in sim.S.rooms.duplicate():
		if room.get("par") or (not is_operating(room.type) and room.type != "morgue"): continue
		var team := posts(sim, room)
		var kinds: Array = ["morgue_pathology"] if room.type == "morgue" else POSTS.keys()
		for type in kinds:
			if team.any(func(post): return post.type == type): continue
			var spot := _find_spot(sim, room, team)
			if spot.is_empty(): continue
			var post := {"id": int(sim.S.nid), "type": type, "x": room.x, "y": room.y,
				"w": room.w, "h": room.h, "side": room.side, "door": room.door.duplicate(), "par": room.id,
				"staff": null, "busy": null, "queue": [], "it": [], "sp": {"staff": spot},
				"cost": 0, "cap": 1, "cond": 100, "uses": 0}
			sim.S.nid += 1
			sim.S.rooms.append(post)
			team.append(post)

static func _find_spot(sim, room, team: Array) -> Dictionary:
	var reserved := {}
	for station in sim.v25Group(room) + team:
		for spot in station.sp.values():
			reserved[Vector2i(spot.x, spot.y)] = true
	var exit: Dictionary = sim.doorOut(room)
	reserved[Vector2i(2 * int(room.door.x) - int(exit.x), 2 * int(room.door.y) - int(exit.y))] = true
	var patient: Dictionary = sim.spotPatient(room)
	var best := {}
	var distance := INF
	for y in range(int(room.y) + 1, int(room.y + room.h) - 1):
		for x in range(int(room.x) + 1, int(room.x + room.w) - 1):
			if reserved.has(Vector2i(x, y)) or not sim.walk(x, y): continue
			var dist := absf(float(patient.x) - x) + absf(float(patient.y) - y)
			if dist >= distance or sim.path(exit.x, exit.y, x, y) == null: continue
			var dx := float(patient.x) - x
			var dy := float(patient.y) - y
			var dir := (0 if dx > 0 else 2) if absf(dx) > absf(dy) else (1 if dy > 0 else 3)
			best = {"x": x, "y": y, "dir": dir, "pose": "stand"}
			distance = dist
	return best
