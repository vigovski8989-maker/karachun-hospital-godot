extends RefCounted
# The way round the rooms. Rooms standing wall to wall turn the hall into a maze, and a hospital lets in a fixed number of
# people at once: the longer each of them walks, the fewer it cures. This only gives advice, the game does not depend on it.

# How much longer than straight the way from the entrance has to be. With passages of two tiles it was up to 14 tiles
# longer in the hospitals measured, wall to wall every one of them had a room at 28 or more.
const EXTRA := 21
const RATIO := 1.75
const GROWTH := 10      # tiles a new room adds to the way to another one
const STAFF_ONLY := ["staffroom", "research", "library", "classroom", "chief", "accounting", "dispatch", "morgue", "crematorium",
	"intake"]           # nobody walks there from the entrance to be treated (ambulances have a door of their own)

var _layout := 0
var _now: PackedInt32Array
var _empty: PackedInt32Array      # without furniture in the hall
var _open: PackedInt32Array       # without rooms either

# Steps from the entrance to every tile of the hall, -1 where there is no way. As in Sim.path(), furniture can be the end
# of a way but not a part of it. `added` is something not built yet, `moved` a room about to leave its place.
static func steps(sim, added := Rect2i(), moved := -1, rooms := true, furniture := true) -> PackedInt32Array:
	var w: int = sim.S.w
	var h: int = sim.S.h
	var closed := PackedByteArray(); closed.resize(w * h)      # 1 = no way in, 2 = in, but no farther
	if furniture:
		for item in sim.S.items:
			for tile in sim.tilesOf(item.x, item.y, item.fp if item.get("fp") != null else sim.fpOf(item.type)):
				closed[int(tile[1]) * w + int(tile[0])] = 2
	var areas: Array[Rect2i] = [added]
	var holes = sim.L().get("holes")
	for hole in (holes if holes else []): areas.append(Rect2i(hole[0], hole[1], hole[2], hole[3]))
	for lot in sim.S.get("lots", []):
		if not lot.own: areas.append(Rect2i(lot.x, lot.y, lot.w, lot.h))      # plots not bought yet
	if rooms:
		for room in sim.S.rooms:
			if moved >= 0 and (int(room.id) == moved or room.get("par") == moved): continue
			areas.append(Rect2i(room.x, room.y, room.w, room.h))
	for area in areas:
		area = area.intersection(Rect2i(0, 0, w, h))
		for y in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x): closed[y * w + x] = 1
	var far := PackedInt32Array(); far.resize(w * h); far.fill(-1)
	var queue := PackedInt32Array([int(sim.S.ent.y) * w + int(sim.S.ent.x)])
	far[queue[0]] = 0
	var i := 0
	while i < queue.size():
		var tile := queue[i]
		i += 1
		if closed[tile] == 2 and i > 1: continue
		var x := tile % w
		var next := far[tile] + 1
		if x > 0 and far[tile - 1] < 0 and closed[tile - 1] != 1: far[tile - 1] = next; queue.append(tile - 1)
		if x < w - 1 and far[tile + 1] < 0 and closed[tile + 1] != 1: far[tile + 1] = next; queue.append(tile + 1)
		if tile >= w and far[tile - w] < 0 and closed[tile - w] != 1: far[tile - w] = next; queue.append(tile - w)
		if tile + w < far.size() and far[tile + w] < 0 and closed[tile + w] != 1: far[tile + w] = next; queue.append(tile + w)
	return far

# The room of the longest detour: {} when there is none, otherwise its id, the way there and the straight way. `furniture`
# tells that the rooms leave a way and things standing in it close it.
func worst(sim) -> Dictionary:
	_refresh(sim)
	var found := {}
	var extra := 0
	for room in _treating(sim):
		var tile := _doorstep(sim, room)
		if not _long(_now[tile], _open[tile]) or _now[tile] - _open[tile] <= extra: continue
		extra = _now[tile] - _open[tile]
		found = {"id": int(room.id), "way": _now[tile], "straight": _open[tile], "furniture": not _long(_empty[tile], _open[tile])}
	return found

# What is wrong with a room about to be built at `door` (or moved there, `moved` is its id), "" when nothing is.
func on_room(sim, plan: Dictionary, door: Vector2i, moved := -1) -> String:
	_refresh(sim)
	var after := steps(sim, Rect2i(plan.x, plan.y, plan.w, plan.h), moved)
	var side: Array = sim.DIRS[int(plan.side)]
	var own: int = (door.y + int(side[1])) * int(sim.S.w) + door.x + int(side[0])
	var extra := after[own] - _open[own] if plan.type not in STAFF_ONLY and _long(after[own], _open[own]) else 0
	var other := _lengthened(sim, after, moved)
	if not other.is_empty() and other.growth > extra: return other.text + " Оставьте проход в две клетки."
	return "Далёкий обход: напрямую было бы %d кл. Поверните дверь или оставьте проход между кабинетами." % _open[own] if extra else ""

# The same for a thing about to be put in the hall, `area` is what it covers.
func on_item(sim, area: Rect2i) -> String:
	_refresh(sim)
	var other := _lengthened(sim, steps(sim, area))
	return "" if other.is_empty() else other.text + " Не ставьте предметы поперёк прохода."

# The room whose way from the entrance grows most, if it becomes a long detour.
func _lengthened(sim, after: PackedInt32Array, moved := -1) -> Dictionary:
	var found := {}
	for room in _treating(sim):
		var tile := _doorstep(sim, room)
		var growth := after[tile] - _now[tile]
		if int(room.id) == moved or growth < maxi(GROWTH, found.get("growth", 0) + 1) or not _long(after[tile], _open[tile]): continue
		found = {"growth": growth, "text": "«%s»: дорога от входа вырастет с %d до %d кл." % [sim.drm(room.type).name, _now[tile], after[tile]]}
	return found

static func _long(way: int, straight: int) -> bool:
	return way - straight >= EXTRA and way >= straight * RATIO

static func _treating(sim) -> Array:
	return sim.S.rooms.filter(func(room): return not room.get("par") and room.type not in STAFF_ONLY)

static func _doorstep(sim, room: Dictionary) -> int:
	var tile: Dictionary = sim.doorOut(room)
	return int(tile.y) * int(sim.S.w) + int(tile.x)

func _refresh(sim) -> void:
	var state: Array = [sim.S.lv, sim.S.w, sim.S.h, sim.S.ent.x, sim.S.ent.y]
	for room in sim.S.rooms: state.append_array([room.x, room.y, room.w, room.h, room.side])
	for item in sim.S.items: state.append_array([item.type, item.x, item.y, item.get("dir")])
	for lot in sim.S.get("lots", []): state.append(lot.own)
	var layout := hash(state)
	if layout == _layout and not _now.is_empty(): return
	_layout = layout
	_now = steps(sim)
	_empty = steps(sim, Rect2i(), -1, true, false)
	_open = steps(sim, Rect2i(), -1, false, false)
