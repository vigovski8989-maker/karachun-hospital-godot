class_name TeamCohesion
extends RefCounted

# Shift Synergy & Team Microclimate (Priority 4.3):
# Tracks pair familiarity ("team_bonds") between doctors and nurses sharing theatres,
# intake teams, multi-station rooms, and mentoring; rewards seasoned crews with cure/diag/speed/stamina bonuses
# while chronic overwork causes quarrels, fatigue friction, and medical errors.


static func _pair_key(id_a: int, id_b: int) -> String:
	return "%d:%d" % [mini(id_a, id_b), maxi(id_a, id_b)]


static func room_team(sim, r) -> Array:
	var out: Array = []
	if sim == null or r == null:
		return out
	var base = sim.room_by_id(r.get("par")) if r.get("par") != null else r
	if base == null:
		base = r
	var seen: Dictionary = {}
	var posts: Array = sim.v25Group(base) + Sim.Theatre.posts(sim, base)
	if str(base.get("type", "")) == "intake":
		var doc_post = sim.room_by_id(base.get("doctor_post"))
		if doc_post != null:
			posts.append(doc_post)
	for post in posts:
		var sid = post.get("staff")
		if sid == null:
			continue
		var st = sim.staff_by_id(sid)
		if st != null and not seen.has(int(st.id)):
			seen[int(st.id)] = true
			out.append(st)
		var lesson = st.get("coaching") if st != null else null
		if lesson is Dictionary and lesson.get("student") != null:
			var stud = sim.staff_by_id(lesson.student)
			if stud != null and not seen.has(int(stud.id)):
				seen[int(stud.id)] = true
				out.append(stud)
	return out


static func bond_of(sim, id_a: int, id_b: int) -> float:
	if sim == null or sim.S.is_empty() or id_a == id_b:
		return 0.0
	var bonds: Dictionary = sim.S.get("team_bonds", {})
	return float(bonds.get(_pair_key(id_a, id_b), 0.0))


static func record_case(sim, r, primary_staff = null) -> void:
	if sim == null or r == null:
		return
	var team: Array = room_team(sim, r)
	if primary_staff != null and not team.has(primary_staff):
		team.append(primary_staff)
	if team.size() < 2:
		return
	var bonds: Dictionary = sim.S.get_or_add("team_bonds", {})
	var now: float = float(sim.S.get("t", 0.0))
	var base_gain := 8.0 if (Sim.Theatre.is_operating(str(r.type)) or str(r.type) == "intake") else 5.0
	for i in team.size():
		for j in range(i + 1, team.size()):
			var a: Dictionary = team[i]
			var b: Dictionary = team[j]
			var key := _pair_key(int(a.id), int(b.id))
			var before: float = float(bonds.get(key, 0.0))
			var gain := base_gain
			if str(a.get("trait", "")) == "charmer" or str(b.get("trait", "")) == "charmer":
				gain *= 1.35
			if float(a.get("quarrel_until", 0.0)) > now or float(b.get("quarrel_until", 0.0)) > now:
				gain *= 0.4
			var after: float = minf(100.0, before + gain)
			bonds[key] = after
			if before < 20.0 and after >= 20.0:
				TraitBehaviors.set_bubble(a, "🤝 Сработались в смене!", now, 3.4)
				TraitBehaviors.set_bubble(b, "🤝 Отличное взаимопонимание!", now, 3.4)
			elif before < 55.0 and after >= 55.0:
				TraitBehaviors.set_bubble(a, "🌟 Золотая бригада!", now, 3.6)
				TraitBehaviors.set_bubble(b, "🌟 Работаем с полуслова!", now, 3.6)


static func synergy_for_room(sim, r) -> Dictionary:
	if sim == null or r == null or sim.S.is_empty():
		return {"tier": 0, "score": 0.0, "label": "Одиночный пост", "cure_add": 0.0, "diag_add": 0.0, "speed_mul": 1.0, "fat_mul": 1.0}
	var team: Array = room_team(sim, r)
	if team.size() < 2:
		return {"tier": 0, "score": 0.0, "label": "Одиночный пост", "cure_add": 0.0, "diag_add": 0.0, "speed_mul": 1.0, "fat_mul": 1.0}
	var sum_b := 0.0
	var pairs := 0
	for i in team.size():
		for j in range(i + 1, team.size()):
			sum_b += bond_of(sim, int(team[i].id), int(team[j].id))
			pairs += 1
	var avg: float = sum_b / float(maxi(1, pairs))
	if avg >= 55.0:
		return {"tier": 2, "score": avg, "label": "🌟 Золотая бригада", "cure_add": 0.08, "diag_add": 0.07, "speed_mul": 1.12, "fat_mul": 0.85}
	if avg >= 20.0:
		return {"tier": 1, "score": avg, "label": "🤝 Сработались", "cure_add": 0.04, "diag_add": 0.04, "speed_mul": 1.06, "fat_mul": 0.92}
	return {"tier": 0, "score": avg, "label": "Притирка смены (%d%%)" % roundi(avg / 20.0 * 100.0), "cure_add": 0.0, "diag_add": 0.0, "speed_mul": 1.0, "fat_mul": 1.0}


static func overwork_cure_penalty(s) -> float:
	if s == null:
		return 0.0
	var fat: float = float(s.get("fat", 0.0))
	if fat >= 94.0:
		return -0.09
	if fat >= 85.0:
		return -0.05
	return 0.0


static func tick_microclimate(sim, dt: float) -> void:
	if sim == null or sim.S.is_empty() or sim.S.staff.size() < 2:
		return
	var acc: float = float(sim.S.get("_micro_t", 0.0)) + dt
	if acc < 16.0:
		sim.S._micro_t = acc
		return
	sim.S._micro_t = 0.0
	var now: float = float(sim.S.get("t", 0.0))
	var tired: Array = []
	for s in sim.S.staff:
		if float(s.get("fat", 0.0)) >= 82.0 and float(s.get("quarrel_until", 0.0)) <= now:
			tired.append(s)
	if tired.size() < 2:
		return
	var first: Dictionary = tired[0]
	var partner: Dictionary = tired[1]
	var sr = sim.first_room("staffroom")
	var chief = sim.chiefOf()
	if chief != null and absf(float(chief.x) - float(first.x)) + absf(float(chief.y) - float(first.y)) <= 6.0:
		TraitBehaviors.set_bubble(chief, "🌿 Коллеги, держим себя в руках — скоро сменщик!", now, 3.4)
		first.fat = maxf(0.0, float(first.fat) - 5.0)
		return
	if sr != null and RoomAddons.count_in_room(sim, sr, "water_cooler") > 0 and str(first.get("trait", "")) == "tireless":
		return
	first.quarrel_until = now + 9.0
	partner.quarrel_until = now + 9.0
	first.professional_rating = maxi(0, Sim.Duty.rating(first) - 2)
	partner.professional_rating = maxi(0, Sim.Duty.rating(partner) - 2)
	TraitBehaviors.set_bubble(first, "😤 Без отдыха с ног падаю!", now, 3.6)
	TraitBehaviors.set_bubble(partner, "😠 Хватит ворчать на весь этаж!", now, 3.6)
	sim.msg("💬 Переутомление в смене вызвало спор между %s и %s." % [str(first.name), str(partner.name)])


static func best_partner(sim, staff_id: int) -> Dictionary:
	if sim == null or sim.S.is_empty():
		return {}
	var best_s = null
	var best_val: float = 0.0
	for other in sim.S.staff:
		if int(other.id) == staff_id:
			continue
		var v: float = bond_of(sim, staff_id, int(other.id))
		if v > best_val:
			best_val = v
			best_s = other
	if best_s == null:
		return {}
	return {"staff": best_s, "bond": best_val}


static func climate_score(sim) -> int:
	if sim == null or sim.S.is_empty() or sim.S.staff.is_empty():
		return 100
	var now: float = float(sim.S.get("t", 0.0))
	var sum_f := 0.0
	var quarrels := 0
	for s in sim.S.staff:
		sum_f += float(s.get("fat", 0.0))
		if float(s.get("quarrel_until", 0.0)) > now:
			quarrels += 1
	var avg_f: float = sum_f / float(sim.S.staff.size())
	var bonus_b := 0.0
	var bonds: Dictionary = sim.S.get("team_bonds", {})
	for v in bonds.values():
		if float(v) >= 20.0:
			bonus_b += 3.5
	var raw: float = 96.0 - avg_f * 0.45 - float(quarrels) * 9.0 + minf(14.0, bonus_b)
	return clampi(roundi(raw), 10, 100)


static func climate_summary(sim) -> String:
	var sc: int = climate_score(sim)
	if sc >= 78:
		return "Отличный (%d%%) — коллектив работает слаженно" % sc
	if sc >= 52:
		return "Рабочий (%d%%) — следите за перерывами" % sc
	return "Напряжённый (%d%%) — срочно дайте смене отдохнуть!" % sc


static func boost_team_morale(sim) -> bool:
	var cost := 450
	if float(sim.S.money) < float(cost):
		sim.msg("Недостаточно денег ($%d)" % cost)
		sim.snd("bad")
		return false
	var last_d: int = int(sim.S.get("morale_boost_day", -99))
	if int(sim.S.day) - last_d < 5:
		sim.msg("☕ Премиальный кофе-брейк можно проводить раз в 5 дней.")
		return false
	sim.S.morale_boost_day = int(sim.S.day)
	sim.cash("service", -float(cost))
	var now: float = float(sim.S.get("t", 0.0))
	for s in sim.S.staff:
		s.fat = maxf(0.0, float(s.get("fat", 0.0)) - 22.0)
		s.erase("quarrel_until")
		s.professional_rating = mini(100, Sim.Duty.rating(s) + 4)
	sim.change_reputation(3.0, "missions")
	sim.snd("cash")
	sim.msg("☕ Проведён общий кофе-брейк! Усталость смен снижена (−22%), споры улажены.", true)
	if not sim.S.staff.is_empty():
		TraitBehaviors.set_bubble(sim.S.staff[0], "☕ Вот это забота о коллективе!", now, 3.6)
	return true
