extends RefCounted
## Optional contracts. Only the mutable state belongs to the level save.

const KEY := "shift_contracts_v1"
const OFFERS := [
	{"title": "Комфортная приёмная", "day": 2, "duration": 12, "reward": 200},
	{"title": "Доступная помощь", "day": 8, "duration": 18, "reward": 350},
	{"title": "Чистая смена", "day": 18, "duration": 10, "reward": 250},
]

static func valid_state(s: Dictionary) -> bool:
	if not s.has(KEY): return true
	var book = s[KEY]
	if not book is Dictionary or not book.get("active") is Dictionary or not book.get("history") is Array: return false
	return _number(book.get("next")) and book.next >= 0 and book.next <= OFFERS.size() \
		and _valid_active(book.active) and book.history.all(func(record):
			return record is Dictionary and _offer(record.get("offer")) and record.get("completed") is bool)

static func _valid_active(active: Dictionary) -> bool:
	if active.is_empty(): return true
	return _offer(active.get("offer")) \
		and ["due", "offered_day", "initial_cured", "progress"].all(func(key): return _number(active.get(key))) \
		and (active.get("clean_since") == null or _number(active.clean_since))

static func _offer(n) -> bool:
	return _number(n) and n == floor(float(n)) and n >= 0 and n < OFFERS.size()

static func _number(n) -> bool:
	return (n is int or n is float) and is_finite(float(n))

static func advance(sim) -> void:
	var s: Dictionary = sim.S
	if s.won or s.lost or int(s.day) < OFFERS[0].day: return
	var book: Dictionary = s.get(KEY, {"next": 0, "active": {}, "history": []})
	if not s.has(KEY): s[KEY] = book
	var active: Dictionary = book.active
	var day: int = s.day
	if active.is_empty():
		var i := int(book.next)
		if i >= OFFERS.size() or day < OFFERS[i].day: return
		var offer: Dictionary = OFFERS[i]
		book.next = i + 1
		active = {"offer": i, "due": day + offer.duration, "initial_cured": int(s.cured),
			"progress": 0, "offered_day": day, "clean_since": s.t if i == 2 and _clean_shift(s) else null}
		book.active = active
		sim.msg("📋 Новое задание: " + offer.title)
		return

	var i := int(active.offer)
	var offer: Dictionary = OFFERS[i]
	var target := _target(i, int(s.lv))
	var expired := day >= int(active.due)
	if not expired:
		match i:
			0:
				var bench: bool = s.items.any(func(it): return it.type == "bench")
				var bin: bool = s.items.any(func(it): return it.type == "bin")
				active.progress = int(bench) + int(bin)
			1:
				active.progress = int(s.cured) - int(active.initial_cured)
			2:
				if not _clean_shift(s):
					active.clean_since = null
					active.progress = 0
				else:
					if active.clean_since == null: active.clean_since = s.t
					active.progress = int(floor((float(s.t) - float(active.clean_since)) / sim.DAY))
	var completed := not expired and int(active.progress) >= target
	# A pre-equipped hospital still sees the first offer on the day it arrives.
	if i == 0 and day == int(active.offered_day): completed = false
	if not completed and not expired: return
	book.history.append({"offer": i, "completed": completed})
	book.active = {}
	if completed:
		sim.cash("grants", offer.reward)
		s.earn = sim.gnum(s, "earn", 0) + offer.reward
		sim.msg("✓ " + offer.title + ": грант +$" + str(offer.reward))
	else:
		sim.msg("Срок задания истёк: " + offer.title)

static func _clean_shift(s: Dictionary) -> bool:
	return s.litter.size() <= 2 \
		and s.staff.any(func(st): return st.type in ["handyman", "orderly"]) \
		and not s.rooms.any(func(r): return r.type == "toilet" and r.get("dirty", false))

static func _target(i: int, level: int) -> int:
	match i:
		0: return 2
		1: return mini(8, 5 + int(level / 3.0))
		2: return 3
	return 0

static func active_info(s: Dictionary) -> Dictionary:
	var book: Dictionary = s.get(KEY, {})
	var active: Dictionary = book.get("active", {})
	if active.is_empty() or s.won or s.lost: return {}
	var i := int(active.offer)
	var target := _target(i, int(s.lv))
	var descriptions := [
		"Поставьте в коридоре скамейку и урну. Уже установленные предметы засчитываются.",
		"Вылечите %d пациентов после появления этого задания." % target,
		"Наймите уборщика, держите не больше двух пятен или предметов мусора на полу и не оставляйте грязных туалетов три игровых дня подряд.",
	]
	var due := int(active.due)
	return {"title": OFFERS[i].title, "description": descriptions[i], "target": target,
		"progress": clampi(int(active.progress), 0, target), "reward": OFFERS[i].reward,
		"days_left": maxi(0, due - int(s.day)), "unit": ["", "", " дн."][i]}

static func history(s: Dictionary) -> Array:
	var rows := []
	var book: Dictionary = s.get(KEY, {})
	for record in book.get("history", []):
		var offer: Dictionary = OFFERS[int(record.offer)]
		rows.append({"title": offer.title, "completed": record.completed, "reward": offer.reward})
	return rows
