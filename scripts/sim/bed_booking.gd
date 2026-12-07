extends RefCounted

const TYPES := ["ward", "icu"]

static func add_beds(sim, room: Dictionary) -> void:
	if room.type not in TYPES or room.get("bed_parent"): return
	var main_spot: Dictionary = sim.spotPatient(room)
	var primary = main_spot.get("at")
	if primary == null: return
	for item in room.it:
		if item.k != "bed" or (item.x == primary.x and item.y == primary.y): continue
		var exists: bool = sim.S.rooms.any(func(slot):
			var anchor = slot.get("sp", {}).get("patient", {}).get("at")
			return slot.get("bed_parent") == room.id and anchor and anchor.x == item.x and anchor.y == item.y)
		if exists: continue
		var foot_y := int(item.y) + int(item.fp[1])
		var inner: Dictionary = sim.inner(room)
		var area := Rect2i(inner.x, inner.y, inner.w, inner.h)
		if not area.has_point(Vector2i(item.x, foot_y)) or not sim.walk(item.x, foot_y):
			var approach := _side_approach(sim, item, area)
			if approach == Vector2i(-1, -1): continue
			_add_slot(sim, room, item, approach)
		else:
			_add_slot(sim, room, item, Vector2i(item.x, foot_y))

static func _side_approach(sim, item: Dictionary, area: Rect2i) -> Vector2i:
	for x in [int(item.x) + int(item.fp[0]), int(item.x) - 1]:
		var cell := Vector2i(x, int(item.y) + int(item.fp[1]) - 1)
		if area.has_point(cell) and sim.walk(cell.x, cell.y): return cell
	return Vector2i(-1, -1)

static func _add_slot(sim, room: Dictionary, item: Dictionary, approach: Vector2i) -> void:
	var spot: Dictionary = {"x": approach.x, "y": approach.y, "pose": "lie", "dir": 3,
		"at": {"x": item.x, "y": item.y}}
	var child: Dictionary = {
		"id": sim.S.nid, "type": room.type, "x": room.x, "y": room.y, "w": room.w, "h": room.h,
		"side": room.side, "door": room.door.duplicate(), "staff": null, "busy": null, "queue": [], "cost": 0,
		"cond": 100, "uses": 0, "it": [], "sp": {"patient": spot, "staff": room.sp.staff.duplicate()},
		"par": room.par if room.get("par") else room.id, "bed_parent": room.id, "slot": 3 + int(room.get("slot", 0)),
		"tier": int(room.get("tier", 0)),
	}
	sim.S.nid += 1
	sim.S.rooms.append(child)

static func booked_for(sim, bed: Dictionary):
	for p in sim.S.pats:
		if p.get("post_booking") == bed.id and p.state not in ["leave", "dead"]: return p
	return null

static func reserved(sim, p: Dictionary):
	var bed = sim.room_by_id(p.get("post_booking"))
	return bed if bed and bed.type in TYPES else null

static func available(sim, origin: Dictionary, health: float):
	var order := ["icu", "ward"] if health < 65.0 else TYPES
	for kind in order:
		if kind == "ward" and health < 48.0: continue
		var best = null
		var shortest := INF
		for bed in sim.rooms_of(kind):
			if bed.busy != null or not bed.queue.is_empty() or booked_for(sim, bed) or not sim.staffReady(bed): continue
			var door: Dictionary = sim.doorOut(bed)
			var distance := absf(float(origin.x) - door.x) + absf(float(origin.y) - door.y)
			if distance < shortest:
				best = bed
				shortest = distance
		if best: return best
	return null

static func resolve_transport(sim, p: Dictionary):
	if not p.get("postop"): return null
	var bed = reserved(sim, p)
	if bed: return bed
	p.erase("post_booking")
	bed = available(sim, p, float(p.health))
	if bed: p.post_booking = bed.id
	return bed
