extends RefCounted

const ROLES := ["doctor", "nurse"]

static func members(sim) -> Dictionary:
	return sim.S.get("reserve_team", {})

static func choose(sim, role: String, id: int) -> void:
	if not role in ROLES or not sim.S.get("reserve_mission", {}).is_empty(): return
	var team: Dictionary = sim.S.get_or_add("reserve_team", {})
	if id < 0:
		team.erase(role)
		return
	var worker = sim.staff_by_id(id)
	if not worker or worker.type != role: return
	team[role] = id
	if worker.state == "idle" and worker.room == null:
		worker.path = []
		worker.v = 0.0
		worker.turning = false

static func waiting(sim, worker: Dictionary) -> bool:
	return worker.state == "idle" and worker.room == null and worker.id in members(sim).values()

static func _eligible(sim, worker) -> bool:
	if not worker or not worker.state in ["work", "idle"]: return false
	if sim.staff_engaged(worker): return false
	var origin = sim.room_by_id(worker.room)
	return not origin or (origin.staff == worker.id and origin.type != "intake_doctor" and origin.busy == null)

static func options(sim) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for room in sim.S.rooms:
		if room.type not in ["gp", "paygp", "intake"]: continue
		var posts := [room]
		if room.type == "intake":
			var post = sim.room_by_id(room.get("doctor_post"))
			if not post: continue
			posts.append(post)
		var orders: Array[Dictionary] = []
		var valid := true
		for post in posts:
			if post.staff != null: continue
			var role: String = sim.drm(post.type).staff
			var worker = sim.staff_by_id(members(sim).get(role))
			if not _eligible(sim, worker) or not sim.can_work_post(worker, post): valid = false; break
			var spot: Dictionary = sim.spotStaff(post)
			if sim.path(worker.x, worker.y, spot.x, spot.y) == null: valid = false; break
			orders.append({"id": worker.id, "home": worker.room, "target": post.id})
		if valid and not orders.is_empty():
			result.append({"id": room.id, "orders": orders, "queued": room.queue.size() - int(room.queue.has(room.busy))})
	result.sort_custom(func(a, b): return a.queued > b.queued)
	return result

static func deploy(sim, id: int) -> void:
	if not sim.S.get("reserve_mission", {}).is_empty(): return
	for option in options(sim):
		if option.id != id: continue
		var room = sim.room_by_id(id)
		sim.S.reserve_mission = {"room": id, "name": str(sim.drm(room.type).name), "orders": option.orders}
		for order in option.orders:
			_transfer(sim, sim.staff_by_id(order.id), sim.room_by_id(order.target))
		sim.msg("🔄 Резервная бригада идёт в «%s»." % sim.drm(room.type).name, true)
		return
	sim.msg("Подмена недоступна: проверьте приём, проход и свободные места.")

static func recall(sim) -> void:
	var mission: Dictionary = sim.S.get("reserve_mission", {})
	if mission.is_empty(): return
	for order in mission.orders:
		var worker = sim.staff_by_id(order.id)
		var target = sim.room_by_id(order.target)
		if worker and worker.room == order.target and target and target.busy != null:
			sim.msg("Бригада закончит текущий приём, затем её можно отозвать.")
			return
	var admissions = sim.room_by_id(mission.room)
	if admissions and admissions.type == "intake" and admissions.busy != null:
		sim.msg("Дождитесь окончания осмотра в приёмном.")
		return
	for order in mission.orders:
		var worker = sim.staff_by_id(order.id)
		if not worker or worker.room != order.target: continue
		var home = sim.room_by_id(order.home)
		_transfer(sim, worker, home if home and home.staff == null else null)
	sim.S.erase("reserve_mission")
	sim.msg("🔄 Подмена завершена. Освободившиеся сотрудники возвращаются на прежние посты.")

static func _transfer(sim, worker: Dictionary, target) -> void:
	var origin = sim.room_by_id(worker.room)
	if origin and origin.staff == worker.id: origin.staff = null
	worker.state = "reserve_move"
	worker.cover = false
	worker.path = []
	worker.room = target.id if target else null
	if target: target.staff = worker.id
	if worker.vs and worker.vs.ph == "sat": sim.leaveSeat(worker)

static func update_worker(sim, worker: Dictionary) -> bool:
	if worker.state != "reserve_move": return waiting(sim, worker)
	if worker.vs:
		if worker.vs.ph == "sat": sim.leaveSeat(worker)
		return true
	var target = sim.room_by_id(worker.room)
	if target and target.staff == worker.id:
		var spot: Dictionary = sim.spotStaff(target)
		if sim.goTo(worker, spot.x, spot.y):
			worker.state = "goto"
			return true
		target.staff = null
		sim.msg("Нет прохода для бригады в «%s»." % sim.drm(target.type).name)
	worker.room = null
	worker.state = "idle"
	return true
