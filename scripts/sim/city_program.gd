extends RefCounted

const PROGRAMS := {
	"trauma": ["Травматологический центр", "Городской стадион", "trauma", "finish_fever"],
	"diagnostics": ["Центр диагностики", "Северная поликлиника", "xray", "squareeyes"],
	"planned": ["Плановое лечение", "Театр «Занавес»", "pharmacy", "soapsneeze"],
}

static func select(sim, kind: String) -> bool:
	if not PROGRAMS.has(kind) or sim.S.has("challenge") or sim.S.lv < 1: return false
	if kind == sim.S.get("city_profile"): return false
	if sim.S.day < int(sim.S.get("city_change_at", 0)): return false
	sim.S.city_profile = kind
	sim.S.city_change_at = int(sim.S.day) + 18
	sim.S.city_referral_at = maxi(int(sim.S.get("city_referral_at", 0)), int(sim.S.day) + 4)
	if kind != "planned": sim.S.erase("troupe")
	return true

static func tick(sim) -> void:
	if sim.S.has("challenge") or not PROGRAMS.has(sim.S.get("city_profile")): return
	if sim.S.day < int(sim.S.get("city_referral_at", 0)): return
	sim.S.city_referral_at = int(sim.S.day) + 4
	if sim.S.rep < 420 or sim.S.pats.size() >= int(sim.L().get("maxP", 26)): return
	var program: Array = PROGRAMS[sim.S.city_profile]
	var ready: Array = sim.rooms_of(program[2]).filter(func(r): return sim.staffReady(r) and r.queue.size() < 2)
	if ready.is_empty() or sim.S.pats.any(func(p): return p.get("city_guest") and p.state not in ["leave", "dead"]): return
	var troupe: Dictionary = sim.S.get("troupe", {})
	var episode := int(troupe.get("episode", 0))
	if sim.S.city_profile == "planned" and episode > 0 and int(troupe.get("due", 0)) > sim.S.day: return
	var p: Dictionary = sim.spawn_special_patient()
	if p.is_empty(): return
	var illness: String = program[3]
	if not sim.D.dis.has(illness):
		for definition in sim.D.diseases:
			if definition.cure == program[2]:
				illness = definition.id
				break
	if not sim.D.dis.has(illness): illness = p.dis
	p.dis = illness
	p.look_case = illness
	p.erase("masked_orig")
	p.erase("masked_into")
	p.city_guest = sim.S.city_profile
	p.need = str(sim.D.dis[illness].cure)
	p.known = true
	p.cert = .94
	if sim.S.city_profile == "diagnostics":
		p.need = "xray"
		p.known = false
		p.cert = .48
	p.wcDone = true
	p.health = maxf(82, float(p.health))
	sim.S.city_referral_at = int(sim.S.day) + (8 if sim.S.city_profile == "planned" else 12)
	if sim.S.city_profile == "planned":
		p.troupe_episode = episode
		p.story_line = ["Режиссёр пришёл вернуть голос до премьеры.", "Актёр перепутал сироп с театральным дымом.", "На бис вышел суфлёр. Теперь после каждой реплики пузыри."][episode]
		Sim.Stories.note(sim, p, str(p.story_line))
	sim.msg("🏙 %s направляет пациента %s." % [program[1], p.name], true, "town")

static func on_cured(sim, p: Dictionary) -> void:
	if not PROGRAMS.has(p.get("city_guest")): return
	sim.cash("city_referrals", 120)
	if not p.has("troupe_episode"): return
	var next := int(p.troupe_episode) + 1
	if next < 3:
		sim.S.troupe = {"episode": next, "due": int(sim.S.day) + 8}
	else:
		sim.S.erase("troupe")
		sim.S.city_referral_at = int(sim.S.day) + 24
		sim.cash("city_referrals", 460)
		sim.msg("🎭 Премьера состоялась. Труппа перечислила $460 на развитие клиники.", true, "town")

static func review(sim, active: Array) -> void:
	var index := Sim.Duty.cycle(sim)
	var snapshot: Dictionary = sim.S.get_or_add("duty_review", {"cycle": index, "active": [], "last": []})
	if snapshot.cycle != index:
		snapshot.last = snapshot.active
		snapshot.active = []
		snapshot.cycle = index
	for issue in active:
		if issue.kind not in ["post", "night_post", "queue", "transport", "recovery", "repair", "crisis", "toilet_cleanup"] or int(issue.priority) < 42: continue
		if not snapshot.active.any(func(item): return item.key == issue.key):
			var entry: Dictionary = issue.duplicate()
			var patient = sim.pat_by_id(issue.target) if issue.kind in ["transport", "crisis"] else null
			if patient: entry.route = patient.get("route_log", []).duplicate(true)
			snapshot.active.append(entry)
	snapshot.active.sort_custom(func(a, b): return int(a.priority) > int(b.priority))
	if snapshot.active.size() > 3: snapshot.active.resize(3)
