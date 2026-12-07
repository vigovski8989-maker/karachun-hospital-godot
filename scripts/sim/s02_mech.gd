# mech.js: lots, research, emergencies, epidemics, VIP, quakes, loans, hospital value
class_name SimMech
extends SimMotion

func mechInit() -> void:
	var l = L()
	S.lots = []
	for a in l.get("lots", []): S.lots.append({"x": int(a[0]), "y": int(a[1]), "w": int(a[2]), "h": int(a[3]), "price": a[4], "own": false})
	S.rp = 0.0
	S.unl = {}
	S.loan = 0
	S.em = null; S.epi = null; S.vip = null; S.quake = null
	S.mt = {"em": ri(6, 10) if l.get("emerg") else -1, "epi": ri(10, 16) if l.get("epid") else -1, "vip": ri(8, 14) if l.get("vip") else -1, "quake": ri(12, 20) if l.get("quake") else -1}

func lotAt(x, y) -> Variant:
	if S.is_empty() or S.get("lots") == null: return null
	for l in S.lots:
		if not l.own and x >= l.x and y >= l.y and x < l.x + l.w and y < l.y + l.h: return l
	return null
func inLot(x, y) -> bool: return lotAt(x, y) != null

func lotTitle(i: int) -> String:
	var lots_arr = S.get("lots", [])
	if i < 0 or i >= lots_arr.size(): return "Крыло корпуса"
	var l: Dictionary = lots_arr[i]
	var cx: float = float(l.x) + float(l.w) * 0.5
	var cy: float = float(l.y) + float(l.h) * 0.5
	var west: bool = cx < float(S.w) * 0.42
	var east: bool = cx > float(S.w) * 0.58
	var north: bool = cy < float(S.h) * 0.34
	var south: bool = cy > float(S.h) * 0.66
	if north and west: return "Северо-западное крыло"
	if north and east: return "Северо-восточное крыло"
	if south and west: return "Юго-западный павильон"
	if south and east: return "Юго-восточный павильон"
	if west: return "Западное крыло"
	if east: return "Восточное крыло"
	if north: return "Северное крыло"
	return "Крыло корпуса №" + str(i + 1)

func buyLot(i: int) -> bool:
	if i < 0 or i >= S.lots.size(): return false
	var l = S.lots[i]
	if l.own: return false
	if S.money < l.price:
		msg("Недостаточно денег для расширения здания"); snd("bad"); return false
	cash("building", -l.price)
	l.own = true
	invBlk(); _rgrid_sig = ""
	snd("build")
	msg("🏗 Открыто «" + lotTitle(i) + "»: +" + str(l.w * l.h) + " клеток в здании")
	LevelMissions.tick(self)
	return true

func hospValue() -> float:
	var v = 0.0
	for r in S.rooms:
		if not r.get("par"): v += gnum(r, "cost", drm(r.type).cost)
	for i in S.items: v += D.items[i.type].cost
	for l in S.get("lots", []):
		if l.own: v += round(l.price * 1.5)
	return v + maxf(0, S.money) - gnum(S, "loan", 0)

func roomLocked(k) -> bool: return lockCost(k) > 0 or LevelMissions.is_room_locked(self, str(k))
func lockCost(k) -> float:
	var lk = L().get("locked")
	if lk and lk.get(k) and not (S.get("unl") and S.unl.get(k)): return lk[k]
	return 0

func mechTick(dt: float) -> void:
	var lk = L().get("locked")
	if lk:
		for r in S.rooms:
			if r.type == "research" and staffReady(r):
				var s = staff_by_id(r.staff)
				S.rp += dt * 0.9 * eff(s) * v24Spd(rCap(r)) * ClinicBiomes.research_mul(self)
		for k in lk:
			if not S.unl.get(k) and S.rp >= lk[k]:
				S.unl[k] = 1
				msg("🔬 Исследование завершено: можно строить «" + drm(k).name + "»")
				snd("win")
	if S.get("quake") and S.quake.t > 0:
		S.quake.t -= dt
		if S.quake.t <= 0: S.quake = null

func mechDay() -> void:
	var l = L()
	var d: int = S.day
	if S.loan > 0 and d % MONTH_DAYS == 0:
		var i = int(round(S.loan * gnum(l, "loanRate", .03)))
		cash("interest", -i)
		msg("🏦 Проценты по кредиту −$" + str(i))
	if S.em and d >= S.em.until:
		var left = []
		for id in S.em.ids:
			var p = pat_by_id(id)
			if p and p.state != "leave" and p.state != "dead": left.append(id)
		var ok: int = S.em.cured
		var referred := int(S.em.get("referred", 0))
		var covered := ok + referred
		if covered >= S.em.n * 0.6:
			var reward := roundi(float(S.em.bonus) * float(ok) / maxi(1, covered))
			if reward > 0:
				cash("grants", reward)
				S.earn += reward
			change_reputation(20.0 if referred == 0 else 12.0, "ambulance")
			msg("🚑 Вызов завершён. Вылечено %d · передано партнёрам %d · премия $%d." % [ok, referred, reward])
		else:
			var penalty := 4 * maxi(1, int(S.em.n) - covered)
			change_reputation(-penalty, "ambulance")
			msg("🚑 ЧП провалено: спасено %d/%d — репутация −%d" % [ok, int(S.em.n), penalty])
		for id in left:
			var p = pat_by_id(id)
			if p: p.emg = false
		S.em = null
		S.mt.em = d + ri(10, 16)
	elif not S.em and S.mt.em >= 0 and d >= S.mt.em:
		startEmergency()
	if S.epi and d >= S.epi.until:
		var inf = 0
		for p in S.pats:
			if p.get("inf") and p.state != "leave" and p.state != "dead": inf += 1
		if inf == 0:
			cash("grants", 3000)
			change_reputation(15, "infection")
			msg("🦠 Инспектор доволен: эпидемия остановлена, +$3000")
		else:
			var f = inf * 1500
			cash("fines", -f)
			change_reputation(-inf * 8, "infection")
			msg("🦠 Инспектор нашёл " + str(inf) + " заражённых: штраф −$" + str(f))
		for p in S.pats: p.inf = false
		S.epi = null
		S.mt.epi = d + ri(14, 22)
	elif not S.epi and S.mt.epi >= 0 and d >= S.mt.epi and S.pats.size() > 3:
		var c = S.pats.filter(func(p): return not p.get("immune") and p.state != "dead" and p.state != "leave")
		if c.size():
			var p = pick(c)
			p.inf = true
			S.epi = {"until": d + 6, "dis": p.dis}
			msg("🦠 Эпидемия! Заразный пациент " + p.name + ". Вакцинируйте больных (нажмите на пациента) до прихода инспектора через 6 дней", true)
			snd("pa")
	if not S.vip and S.mt.vip >= 0 and d >= S.mt.vip: spawnVip()
	if S.mt.quake >= 0 and d == S.mt.quake - 1: msg("🌋 Сейсмологи предупреждают: завтра возможно землетрясение! Отремонтируйте аппараты", true)
	if S.mt.quake >= 0 and d >= S.mt.quake:
		quakeHit()
		S.mt.quake = d + ri(18, 26)

func startEmergency() -> void:
	var ok = []
	for z in L().diseases:
		if D.dis[z].cure != "transplant" and first_room(D.dis[z].cure) != null: ok.append(z)
	if ok.is_empty():
		S.mt.em = S.day + 4; return
	var dz = ClinicBiomes.pick_emergency_disease(self, ok)
	var n = ri(3, 5) + (2 if S.lv > 8 else 0)
	var reg_bonus: int = ClinicBiomes.emergency_bonus(self) * n
	S.em = {"dis": dz, "ids": [], "n": n, "cured": 0, "until": S.day + 20, "bonus": n * D.dis[dz].fee + reg_bonus}
	for i in n:
		var p = spawnPatient()
		p.dis = dz; p.known = false; p.cert = .45; p.need = "reception"; p.emg = true
		p.health = maxf(p.health, 100); p.wcDone = true
		S.em.ids.append(p.id)
		p.x = float(S.ent.x + ri(-1, 1))
	var em_tag: String = ClinicBiomes.emergency_prefix(self)
	var em_head: String = (em_tag + "! ") if em_tag != "" else "🚑 ЧП! "
	msg(em_head + str(n) + " пациентов с «" + D.dis[dz].name + "». Пройдут регистрацию и диагностику без очереди. Вылечите ≥60% за 20 дней — премия $" + str(S.em.bonus), true)
	snd("pa")

func spawnVip() -> void:
	VipVisits.spawn(self)

func updVip(p, dt: float) -> void:
	VipVisits.update(self, p, dt)

func vipVerdict() -> void:
	VipVisits.finish_tour(self)

func quakeHit() -> void:
	S.quake = {"t": 4.0}
	snd("boom")
	var n = 0
	for r in S.rooms.duplicate():
		if drm(r.type).get("machine"):
			r.cond = maxf(5, r.cond - ri(15, 40)); n += 1
	msg("🌋 Землетрясение! Повреждено аппаратов: " + str(n) + ". Аппараты с износом ≤20% закрыты до ремонта — нужен разнорабочий")
	events.append(["quake", null])

func loanMax() -> int: return int(gnum(L(), "loanMax", 40000))
func takeLoan() -> bool:
	if S.loan + 10000 > loanMax(): return false
	S.loan += 10000; cash("loans", 10000); return true
func repayLoan() -> bool:
	if S.loan < 10000 or S.money < 10000: return false
	S.loan -= 10000; cash("loans", -10000); return true
