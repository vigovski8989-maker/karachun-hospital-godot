extends RefCounted

static func decode(text: String, data: Dictionary, bare := false) -> Dictionary:
	var parser := JSON.new()
	if parser.parse(text) != OK: return {}
	var json = parser.data
	if not json is Dictionary: return {}
	var state = json.get("S", json if bare else null)
	if json.has("S") and json.get("v", 1) != 1: return {}
	return state if _valid_state(state, data) else {}

static func replace_text(path: String, text: String, backup := "") -> Error:
	var temp := "%s.%d.%d.tmp" % [path, OS.get_process_id(), Time.get_ticks_usec()]
	var err := _write(temp, text)
	if err == OK and not backup.is_empty():
		var backup_temp := temp + ".bak"
		err = _write(backup_temp, backup)
		if err == OK: err = DirAccess.rename_absolute(backup_temp, path + ".bak")
		if err != OK: DirAccess.remove_absolute(backup_temp)
	if err == OK: err = DirAccess.rename_absolute(temp, path)
	if err != OK: DirAccess.remove_absolute(temp)
	return err

static func _write(path: String, text: String) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null: return FileAccess.get_open_error()
	file.store_string(text)
	file.flush()
	var err := file.get_error()
	file.close()
	return err

static func _valid_state(s, data: Dictionary) -> bool:
	if not s is Dictionary or not _numbers(s, ["money", "rep", "t", "spawnT"]): return false
	if not _integers(s, ["lv", "w", "h", "nid", "day", "cured", "deaths"]): return false
	if s.lv < 0 or s.lv >= data.levels.size() or s.nid < 1 or s.day < 0: return false
	var level: Dictionary = data.levels[int(s.lv)]
	if s.w != level.w or s.h != level.h or not _cell(s.get("ent"), s): return false
	if not s.get("won") is bool or not s.get("lost") is bool or (s.won and s.lost): return false
	for field in ["rep_ledger", "last_rep_ledger", "dispatch_announced"]:
		if s.has(field) and (not s[field] is Dictionary or s[field].size() > 150): return false
	for key in ["rooms", "items", "staff", "pats", "litter"]:
		if not s.get(key) is Array: return false
	var ids := {}
	for room in s.rooms:
		if not _room(room, s, data) or not _unique_id(room, ids, int(s.nid)): return false
	for item in s.items:
		if not _cell(item, s) or not data.items.has(item.get("type")) or not _direction(item): return false
		if not _footprint(item, s): return false
	for st in s.staff:
		if not _staff(st, data) or not _unique_id(st, ids, int(s.nid)): return false
	for p in s.pats:
		if not _entity(p) or not _unique_id(p, ids, int(s.nid)): return false
		if not data.dis.has(p.get("dis")) or not data.rooms.has(p.get("need")): return false
		if not _numbers(p, ["health", "pat", "cert", "wait", "wcAt"]) or not p.get("known") is bool: return false
		if p.has("route_log") and not _valid_route(p.route_log): return false
		if p.state in ["stretcher", "ambulance_walkout"] or p.has("transport"):
			var transport = p.get("transport")
			if not _numbers(transport, ["unload", "wait"]) or not transport.get("moving") is bool or not transport.get("warned") is bool: return false
			if transport.get("carrier") != null and not _integer(transport.carrier): return false
	for litter in s.litter:
		if not _numbers(litter, ["x", "y"]): return false
	return (
		_valid_mechanics(s, data) and _valid_clinic_life(s) and Sim.ShiftContracts.valid_state(s)
		and TycoonSystems.valid_state(s) and Wave3Systems.valid_state(s) and Sim.Challenges.valid_state(s)
		and LevelMissions.valid_state(s)
		and Sim.Partner.valid_state(s)
		and Sim.Town.valid_state(s)
		and Sim.Duty.valid_state(s)
		and Sim.Followup.valid_state(s, data)
	)

static func _valid_route(history) -> bool:
	return (history is Array and history.size() <= Sim.Stories.JOURNAL_LIMIT
		and history.all(func(entry): return _integers(entry, ["day"]) and entry.get("text") is String))

static func _valid_clinic_life(s: Dictionary) -> bool:
	var story = s.get("postman_story")
	if story != null:
		if not _integers(story, ["due"]) or not story.get("name") is String or not _valid_route(story.get("first_route")): return false
		if story.get("phase") not in ["waiting_to_thank", "thanking", "waiting_for_colleagues", "colleagues", "complete"]: return false
	var team = s.get("reserve_team", {})
	if not team is Dictionary or not team.values().all(_integer): return false
	var mission = s.get("reserve_mission")
	if mission != null:
		if not _integers(mission, ["room"]) or not mission.get("name") is String or not mission.get("orders") is Array: return false
		for order in mission.orders:
			if not _integers(order, ["id", "target"]) or (order.get("home") != null and not _integer(order.home)): return false
	var scene = s.get("hospital_scene")
	return scene == null or (_numbers(scene, ["until"]) and scene.get("ids") is Array and scene.ids.all(_integer))

static func _room(r, s: Dictionary, data: Dictionary) -> bool:
	if not _rect(r, s) or not data.rooms.has(r.get("type")) or not _cell(r.get("door"), s): return false
	if not _integers(r, ["side"]) or r.side < 0 or r.side > 3: return false
	if r.w < 3 or r.h < 3 or not Rect2i(r.x, r.y, r.w, r.h).has_point(Vector2i(r.door.x, r.door.y)): return false
	for key in ["staff", "busy", "par", "bed_parent"]:
		if r.get(key) != null and not _integer(r[key]): return false
	if r.get("nS") != null and (not _integer(r.nS) or r.nS < 1 or r.nS > 3): return false
	if r.get("cond") != null and not _number(r.cond): return false
	if r.get("it") != null:
		if not r.it is Array: return false
		for item in r.it:
			if not _cell(item, s) or not item.get("k") is String or not _footprint(item, s): return false
	if r.get("sp") != null:
		if not r.sp is Dictionary: return false
		for key in r.sp:
			if r.sp[key] != null and not _spot(r.sp[key]): return false
	return true

static func _staff(st, data: Dictionary) -> bool:
	return _entity(st) and data.staff.has(st.get("type")) and _numbers(st, ["skill", "salary", "fat"]) and StaffProfiles.valid_stats_field(st)

static func _entity(e) -> bool:
	if not _numbers(e, ["x", "y", "t"]) or not e.get("name") is String or not e.get("state") is String: return false
	if e.get("room") != null and not _integer(e.room): return false
	if not _direction(e): return false
	var pose = e.get("vs")
	return pose == null or (_numbers(pose, ["t"]) and pose.get("pose") is String \
		and pose.get("ph") in ["down", "sat", "up"] and _spot(pose.get("sp")))

static func _valid_mechanics(s: Dictionary, data: Dictionary) -> bool:
	if s.get("mt") != null and not _numbers(s.mt, ["em", "epi", "vip", "quake"]): return false
	for key in ["loan", "rp", "earn", "sent", "lastMonth"]:
		if s.has(key) and not _number(s[key]): return false
	if s.get("lots") != null:
		if not s.lots is Array: return false
		for lot in s.lots:
			if not _rect(lot, s) or not _number(lot.get("price")) or not lot.get("own") is bool: return false
	for key in ["unl", "v17", "v18", "cands", "dl", "lvw"]:
		if s.get(key) != null and not s[key] is Dictionary: return false
	if s.get("v17") != null and not _numbers(s.v17, ["covers", "courses", "read"]): return false
	if s.get("v18") != null and not _numbers(s.v18, ["left", "lost", "moved"]): return false
	if s.get("rivals") != null:
		if not s.rivals is Array: return false
		for rival in s.rivals:
			if not _numbers(rival, ["f"]) or not rival.get("name") is String: return false
	if s.get("cands") != null:
		for group in s.cands.values():
			if not group is Array or group.is_empty(): return false
			for c in group:
				if not _numbers(c, ["skill", "salary"]) or not c.get("name") is String: return false
	if s.get("away") != null:
		if not s.away is Array: return false
		for course in s.away:
			if not _numbers(course, ["back", "gain"]) or not _staff(course.get("s"), data): return false
			if course.get("spec") != null and not Sim.SPEC.has(course.spec): return false
	if s.get("em") != null:
		if not _numbers(s.em, ["until", "cured", "n", "bonus"]) or not data.dis.has(s.em.get("dis")) or not s.em.get("ids") is Array: return false
	if s.get("epi") != null and not _numbers(s.epi, ["until"]): return false
	if s.get("vip") != null and not _numbers(s.vip, ["n", "litter", "id", "deaths0"]): return false
	if s.get("quake") != null and not _numbers(s.quake, ["t"]): return false
	var ambulance = s.get("ambulance")
	if ambulance != null:
		if not _numbers(ambulance, ["time"]) or not _integers(ambulance, ["remaining"]): return false
		if not s.get("em") or ambulance.get("phase") not in ["approach", "unload", "departure"]: return false
		if not data.dis.has(ambulance.get("disease")) or ambulance.remaining < 0 or ambulance.remaining > 3: return false
		if ambulance.remaining + s.em.ids.size() != 3: return false
		if ambulance.has("gate_x") and (not _integer(ambulance.gate_x) or ambulance.gate_x < 0 or ambulance.gate_x >= s.w): return false
	for key in ["ledger", "last_ledger"]:
		if s.has(key) and (not s[key] is Dictionary or not s[key].values().all(func(value): return _number(value))): return false
	var scene = s.get("break_scene")
	if scene != null and (not _integers(scene, ["first", "second"]) or not _numbers(scene, ["until"])): return false
	return true

static func _spot(sp) -> bool:
	return _numbers(sp, ["x", "y"]) and (sp.get("pose") == null or sp.pose is String) and _direction(sp) \
		and (sp.get("at") == null or _numbers(sp.at, ["x", "y"]))

static func _direction(o: Dictionary) -> bool:
	return o.get("dir") == null or (_integer(o.dir) and o.dir >= 0 and o.dir < 4)

static func _footprint(o: Dictionary, s: Dictionary) -> bool:
	var fp = o.get("fp")
	return fp == null or (fp is Array and fp.size() == 2 and fp.all(func(n): return _integer(n) and n > 0) \
		and o.x + fp[0] <= s.w and o.y + fp[1] <= s.h)

static func _cell(o, s: Dictionary) -> bool:
	return _integers(o, ["x", "y"]) and o.x >= 0 and o.y >= 0 and o.x < s.w and o.y < s.h

static func _rect(o, s: Dictionary) -> bool:
	return _cell(o, s) and _integers(o, ["w", "h"]) and o.w > 0 and o.h > 0 and o.x + o.w <= s.w and o.y + o.h <= s.h

static func _unique_id(o: Dictionary, ids: Dictionary, next_id: int) -> bool:
	var id = o.get("id")
	if not _integer(id) or id < 1 or id >= next_id or ids.has(int(id)): return false
	ids[int(id)] = true
	return true

static func _number(n) -> bool:
	return (n is int or n is float) and is_finite(float(n))

static func _integer(n) -> bool:
	return _number(n) and n == floor(float(n))

static func _numbers(o, keys: Array) -> bool:
	return o is Dictionary and keys.all(func(k): return _number(o.get(k)))

static func _integers(o, keys: Array) -> bool:
	return o is Dictionary and keys.all(func(k): return _integer(o.get(k)))
