extends RefCounted

const MIN_MENTOR := 65
const SKILL_GAP := 12
const CLINICAL := ["gp", "paygp", "diag", "lab", "pharmacy", "ward", "psych", "cardio", "trauma", "intake", "icu",
	"xray", "epidemiology", "acoustics", "derma", "electro", "reboot", "sync", "colors", "surgery", "neurosurgery", "transplant"]

static func trainees(sim, mentor: Dictionary) -> Array:
	if mentor.type not in ["doctor", "nurse"] or mentor.skill < MIN_MENTOR or mentor.get("coaching"): return []
	var post = sim.room_by_id(mentor.room)
	if not post or post.staff != mentor.id: return []
	if post.type not in CLINICAL and post.type != "intake_doctor" and not Sim.Theatre.POSTS.has(post.type): return []
	return sim.S.staff.filter(func(student):
		if student.type != mentor.type or student.room != null or student.state != "idle" or student.get("vs"): return false
		return student.skill <= mentor.skill - SKILL_GAP and not Sim.Reserve.waiting(sim, student))

static func start(sim, mentor_id: int, student_id: int) -> bool:
	var mentor = sim.staff_by_id(mentor_id)
	var student = sim.staff_by_id(student_id)
	if not mentor or not student or student not in trainees(sim, mentor): return false
	var post: Dictionary = sim.room_by_id(mentor.room)
	var spot := _study_spot(sim, post)
	if spot.is_empty() or not sim.goTo(student, spot.x, spot.y):
		sim.msg("Нужно свободное место для стажёра внутри кабинета.")
		return false
	mentor.coaching = {"student": student_id, "post": post.id, "until": int(sim.S.day) + 10, "sessions": 0, "in_room": false}
	student.state = "mentor_study"
	student.mentor_id = mentor_id
	student.dir = spot.dir
	student.study_spot = spot
	sim.msg("🎓 %s начинает учебную смену рядом с %s." % [student.name, mentor.name])
	return true

static func _study_spot(sim, room: Dictionary) -> Dictionary:
	var parent = sim.room_by_id(room.get("par"))
	if not parent: parent = room
	var forbidden := {}
	for post in sim.v25Group(parent) + Sim.Theatre.posts(sim, parent):
		for point in post.sp.values(): forbidden[Vector2i(point.x, point.y)] = true
	var duty = sim.room_by_id(parent.get("doctor_post"))
	if duty:
		var point: Dictionary = sim.spotStaff(duty)
		forbidden[Vector2i(point.x, point.y)] = true
	var patient: Dictionary = sim.spotPatient(parent)
	var nearest := INF
	var spot := {}
	for y in range(int(parent.y) + 1, int(parent.y + parent.h) - 1):
		for x in range(int(parent.x) + 1, int(parent.x + parent.w) - 1):
			if forbidden.has(Vector2i(x, y)) or not sim.walk(x, y) or sim.v42OnFurn(x, y): continue
			var dx := int(patient.x) - x
			var dy := int(patient.y) - y
			var distance := float(absi(dx) + absi(dy))
			if distance >= nearest: continue
			var direction := (0 if dx > 0 else 2) if absi(dx) > absi(dy) else (1 if dy > 0 else 3)
			spot = {"x": x, "y": y, "dir": direction}
			nearest = distance
	return spot

static func update_staff(sim, student: Dictionary, dt: float) -> bool:
	if student.state != "mentor_study": return false
	var mentor = sim.staff_by_id(student.get("mentor_id"))
	if not mentor or mentor.get("coaching", {}).get("student") != student.id:
		_release(student)
		return true
	if sim.move(student, dt):
		student.dir = student.study_spot.dir
		if not mentor.coaching.get("in_room", false):
			mentor.coaching.in_room = true
			mentor.coaching.until = int(sim.S.day) + 5
	return true

static func record_session(sim, worker, room: Dictionary) -> void:
	if not worker or not worker.get("coaching"): return
	var lesson: Dictionary = worker.coaching
	if worker.room != lesson.post: return
	var student = sim.staff_by_id(lesson.student)
	if not student or student.state != "mentor_study" or not student.path.is_empty(): return
	var gain := clampf(1.1 + (float(worker.skill) - float(student.skill)) / 24.0, 1.25, 3.2)
	sim.gainXp(student, gain)
	lesson.sessions += 1
	student.mentored_cases = int(student.get("mentored_cases", 0)) + 1
	student.fat = minf(100.0, float(student.fat) + 3.0)
	if student.skill >= worker.skill - 4.0 or lesson.sessions >= 8: stop(sim, int(worker.id))

static func efficiency(sim, worker: Dictionary) -> float:
	var lesson = worker.get("coaching")
	if not lesson or worker.room != lesson.post: return 1.0
	var student = sim.staff_by_id(lesson.student)
	return .86 if student and student.state == "mentor_study" and student.path.is_empty() else 1.0

static func check(sim) -> void:
	for worker in sim.S.staff:
		var lesson: Dictionary = worker.get("coaching", {})
		if lesson.is_empty(): continue
		var post = sim.room_by_id(lesson.post)
		var student = sim.staff_by_id(lesson.student)
		if not post or post.staff != worker.id or not student or student.state != "mentor_study" or sim.S.day >= lesson.until:
			stop(sim, int(worker.id))

static func stop(sim, mentor_id: int) -> void:
	var mentor = sim.staff_by_id(mentor_id)
	if not mentor or not mentor.get("coaching"): return
	var lesson: Dictionary = mentor.coaching
	mentor.erase("coaching")
	var student = sim.staff_by_id(lesson.student)
	if student and student.state == "mentor_study":
		_release(student)
		sim.msg("🎓 %s завершил(а) наставничество · практических случаев %d, навык %d." % [student.name, int(lesson.sessions), int(student.skill)])

static func _release(student: Dictionary) -> void:
	student.state = "idle"
	student.path = []
	student.erase("mentor_id")
	student.erase("study_spot")
