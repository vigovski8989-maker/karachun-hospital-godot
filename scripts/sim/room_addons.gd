class_name RoomAddons
extends RefCounted

# Manual indoor room equipment & decor addons (Priority 3.1):
# Stored in base.it with custom = true so SaveStore and WorldBuild work seamlessly.

const ORDER: Array[String] = [
	"med_cabinet",
	"vitals_stand",
	"water_cooler",
	"wall_clock",
	"wall_diploma",
	"wall_poster",
	"indoor_plant",
	"extra_coffee",
	"extra_sofa",
]

const CATALOG := {
	"med_cabinet": {
		"name": "Шкаф медикаментов",
		"k": "med_cabinet",
		"cost": 450,
		"fp": [1, 1],
		"soft": false,
		"wall": false,
		"max_per_room": 2,
		"cat": "clinical",
		"icon": "items",
		"color": "#5b9a8b",
		"desc": "+4% к точности диагноза · +3% к шансу лечения",
		"diag": 0.04,
		"cure": 0.03,
	},
	"vitals_stand": {
		"name": "Монитор показателей",
		"k": "vitals_stand",
		"cost": 550,
		"fp": [1, 1],
		"soft": true,
		"wall": true,
		"max_per_room": 2,
		"cat": "clinical",
		"icon": "health",
		"color": "#4a89a8",
		"desc": "+4% к шансу излечения в кабинете (настенный)",
		"cure": 0.04,
	},
	"water_cooler": {
		"name": "Кулер с водой",
		"k": "water_cooler",
		"cost": 320,
		"fp": [1, 1],
		"soft": true,
		"wall": true,
		"max_per_room": 1,
		"cat": "staff",
		"icon": "items",
		"color": "#589ec9",
		"desc": "−15% усталость персонала в этом кабинете",
		"fat_red": 0.15,
	},
	"wall_clock": {
		"name": "Больничные часы",
		"k": "wall_clock",
		"cost": 220,
		"fp": [1, 1],
		"soft": true,
		"wall": true,
		"max_per_room": 1,
		"cat": "staff",
		"icon": "items",
		"color": "#6e8a99",
		"desc": "+4% к скорости приёма и процедур",
		"spd": 0.04,
	},
	"wall_diploma": {
		"name": "Дипломы и кубок",
		"k": "wall_diploma",
		"cost": 280,
		"fp": [1, 1],
		"soft": true,
		"wall": true,
		"max_per_room": 2,
		"cat": "comfort",
		"icon": "goals",
		"color": "#c79b4b",
		"desc": "+1.4 к уюту кабинета · +2% к точности осмотра",
		"comfort": 1.4,
		"diag": 0.02,
	},
	"wall_poster": {
		"name": "Анатомический плакат",
		"k": "wall_poster",
		"cost": 180,
		"fp": [1, 1],
		"soft": true,
		"wall": true,
		"max_per_room": 3,
		"cat": "comfort",
		"icon": "items",
		"color": "#b86b58",
		"desc": "+0.8 к уюту кабинета (снижает потерю терпения)",
		"comfort": 0.8,
	},
	"indoor_plant": {
		"name": "Фикус в кадке",
		"k": "plant",
		"cost": 160,
		"fp": [1, 1],
		"soft": true,
		"wall": false,
		"max_per_room": 3,
		"cat": "comfort",
		"icon": "plant",
		"color": "#5f9657",
		"desc": "+1.0 к уюту кабинета",
		"comfort": 1.0,
	},
	"extra_coffee": {
		"name": "Кофемашина для смены",
		"k": "coffee",
		"cost": 650,
		"fp": [1, 1],
		"soft": false,
		"wall": true,
		"max_per_room": 2,
		"cat": "staffroom",
		"icon": "items",
		"color": "#9c6b49",
		"desc": "+1 место варки кофе в ординаторской без очереди",
	},
	"extra_sofa": {
		"name": "Доп. диван отдыха",
		"k": "sofa",
		"cost": 500,
		"fp": [2, 1],
		"soft": false,
		"wall": false,
		"max_per_room": 2,
		"cat": "staffroom",
		"icon": "chair",
		"color": "#a86454",
		"desc": "+18% к скорости отдыха персонала в ординаторской",
		"rest": 0.18,
	},
}

const SKIP_WALL_DECOR_KEYS := ["vitals_stand", "water_cooler", "wall_clock", "wall_diploma", "wall_poster", "coffee"]


static func addon_def(addon_id: String) -> Dictionary:
	return CATALOG.get(addon_id, {})


static func base_room(sim, r):
	if sim == null or r == null:
		return null
	if r.get("par") != null:
		var par_r = sim.room_by_id(r.get("par"))
		if par_r != null:
			return par_r
	return r


static func allowed_in_room(addon_id: String, r) -> bool:
	if r == null or not CATALOG.has(addon_id):
		return false
	var d: Dictionary = CATALOG[addon_id]
	var rt: String = str(r.get("type", ""))
	var cat: String = str(d.get("cat", "comfort"))
	if cat == "staffroom":
		return rt == "staffroom"
	if rt == "intake_doctor":
		return false
	if cat == "clinical":
		return rt not in ["toilet", "staffroom", "morgue", "crematorium", "library", "chief", "classroom", "accounting", "dispatch", "reception"]
	if addon_id in ["water_cooler", "wall_diploma"]:
		return rt not in ["toilet", "morgue", "crematorium"]
	if rt == "toilet" and addon_id in ["indoor_plant"]:
		return false
	return true


static func fp_for_dir(addon_id: String, dir: int) -> Array:
	var d: Dictionary = CATALOG.get(addon_id, {})
	var base_fp: Array = d.get("fp", [1, 1])
	var w: int = int(base_fp[0])
	var h: int = int(base_fp[1])
	if dir == 0 or dir == 2:
		return [h, w]
	return [w, h]


static func _approach_offset(dir: int) -> Vector2i:
	match posmod(dir, 4):
		0: return Vector2i(1, 0)
		1: return Vector2i(0, 1)
		2: return Vector2i(-1, 0)
		_: return Vector2i(0, -1)


static func custom_items(r) -> Array:
	var out: Array = []
	if r == null:
		return out
	for it in r.get("it", []):
		if it is Dictionary and bool(it.get("custom", false)):
			out.append(it)
	return out


static func count_in_room(sim, r, addon_id: String) -> int:
	var base = base_room(sim, r)
	if base == null:
		return 0
	var count := 0
	for it in base.get("it", []):
		if it is Dictionary and bool(it.get("custom", false)) and str(it.get("addon", "")) == addon_id:
			count += 1
	return count


static func wall_dir_at(sim, base: Dictionary, x: int, y: int, fp: Array) -> int:
	var inner: Dictionary = sim.inner(base)
	var ix: int = int(inner.x)
	var iy: int = int(inner.y)
	var iw: int = int(inner.w)
	var ih: int = int(inner.h)
	var fw: int = int(fp[0])
	var fh: int = int(fp[1])
	var door_in: Dictionary = sim.doorInner(base)
	var dx: int = int(door_in.x)
	var dy: int = int(door_in.y)
	# Back walls (-Z top, -X left) are taller and visually clearest first; skip door tile side
	if y == iy and not (dy == iy and x <= dx and dx < x + fw):
		return 1
	if x == ix and not (dx == ix and y <= dy and dy < y + fh):
		return 0
	if y + fh == iy + ih and not (dy == iy + ih - 1 and x <= dx and dx < x + fw):
		return 3
	if x + fw == ix + iw and not (dx == ix + iw - 1 and y <= dy and dy < y + fh):
		return 2
	return -1


static func auto_dir(sim, addon_id: String, x: int, y: int) -> int:
	var r = sim.roomAt(x, y)
	var base = base_room(sim, r)
	if base == null:
		return 1
	var d: Dictionary = CATALOG.get(addon_id, {})
	var base_fp: Array = d.get("fp", [1, 1])
	var wd := wall_dir_at(sim, base, x, y, base_fp)
	if wd >= 0:
		return wd
	var inner: Dictionary = sim.inner(base)
	if y == int(inner.y):
		return 1
	if x == int(inner.x):
		return 0
	if y + int(base_fp[1]) == int(inner.y) + int(inner.h):
		return 3
	if x + int(base_fp[0]) == int(inner.x) + int(inner.w):
		return 2
	return 1


static func placement_problem(sim, addon_id: String, x: int, y: int, dir_in = null) -> Variant:
	if not CATALOG.has(addon_id):
		return "неизвестный предмет"
	var raw_r = sim.roomAt(x, y)
	var base = base_room(sim, raw_r)
	if base == null:
		return "наведите внутрь кабинета"
	if not allowed_in_room(addon_id, base):
		return "не подходит для этого кабинета"
	var d: Dictionary = CATALOG[addon_id]
	var limit: int = int(d.get("max_per_room", 2))
	if count_in_room(sim, base, addon_id) >= limit:
		return "максимум %d в кабинете" % limit

	var dir_val: int = int(dir_in) if dir_in != null else auto_dir(sim, addon_id, x, y)
	var fp: Array = fp_for_dir(addon_id, dir_val)
	var inner: Dictionary = sim.inner(base)
	var ix: int = int(inner.x)
	var iy: int = int(inner.y)
	var iw: int = int(inner.w)
	var ih: int = int(inner.h)
	var door_in: Dictionary = sim.doorInner(base)
	var di_x: int = int(door_in.x)
	var di_y: int = int(door_in.y)

	var new_tiles: Dictionary = {}
	for tt in sim.tilesOf(x, y, fp):
		var tx: int = int(tt[0])
		var ty: int = int(tt[1])
		if tx < ix or ty < iy or tx >= ix + iw or ty >= iy + ih:
			return "упирается в стену или снаружи"
		if tx == di_x and ty == di_y:
			return "перекроет вход у двери"
		new_tiles[ty * 1000 + tx] = true

	if bool(d.get("wall", false)):
		var wd := wall_dir_at(sim, base, x, y, fp)
		if wd < 0:
			return "нужно придвинуть к стене"
		# Check orientation: if player rotated, still check back aligns with a boundary wall
		var off := _approach_offset(dir_val)
		var back_x: int = x - off.x
		var back_y: int = y - off.y
		var back_on_wall: bool = (back_x < ix or back_y < iy or back_x >= ix + iw or back_y >= iy + ih)
		if not back_on_wall and dir_in == null:
			pass
		elif not back_on_wall:
			return "поверните спинкой к стене"

	var group: Array = sim.v25Group(base)
	var occupied: Dictionary = {}
	var solid_blk: Dictionary = {}
	for slot in group:
		sim.roomLay(slot)
		for it in slot.get("it", []):
			var ifp: Array = it.get("fp") if it.get("fp") != null else sim.fpOf(str(it.get("k", "")))
			var is_soft: bool = bool(it.get("soft", false))
			for cell in sim.tilesOf(int(it.x), int(it.y), ifp):
				var key: int = int(cell[1]) * 1000 + int(cell[0])
				occupied[key] = true
				if not is_soft:
					solid_blk[key] = true
		for sp in slot.get("sp", {}).values():
			if sp is Dictionary:
				var sx: int = int(sp.get("x", -1))
				var sy: int = int(sp.get("y", -1))
				if sx >= 0 and sy >= 0:
					occupied[sy * 1000 + sx] = true

	for k in new_tiles:
		if occupied.has(k):
			return "клетка уже занята"

	var soft_new: bool = bool(d.get("soft", false))
	if not soft_new:
		for k in new_tiles:
			solid_blk[k] = true
		for pat in sim.S.get("pats", []):
			var pk := roundi(float(pat.y)) * 1000 + roundi(float(pat.x))
			if new_tiles.has(pk) and sim.room_by_id(pat.get("room")) != null:
				return "рядом находится пациент"
		for st in sim.S.get("staff", []):
			var sk := roundi(float(st.y)) * 1000 + roundi(float(st.x))
			if new_tiles.has(sk) and st.get("room") != null:
				return "рядом находится сотрудник"

	# BFS reachability from doorInner to all required spots in every slot
	var door_key := di_y * 1000 + di_x
	if solid_blk.has(door_key):
		return "блокирует вход"
	var seen: Dictionary = {door_key: true}
	var queue: Array[Vector2i] = [Vector2i(di_x, di_y)]
	var qi := 0
	while qi < queue.size():
		var cur: Vector2i = queue[qi]
		qi += 1
		for dir_v in sim.DIRS:
			var nx: int = cur.x + int(dir_v[0])
			var ny: int = cur.y + int(dir_v[1])
			if nx < ix or ny < iy or nx >= ix + iw or ny >= iy + ih:
				continue
			var nk: int = ny * 1000 + nx
			if solid_blk.has(nk) or seen.has(nk):
				continue
			seen[nk] = true
			queue.append(Vector2i(nx, ny))

	for slot in group:
		for sp in slot.get("sp", {}).values():
			if not (sp is Dictionary):
				continue
			var sp_x: int = int(sp.get("x", -1))
			var sp_y: int = int(sp.get("y", -1))
			var sp_key := sp_y * 1000 + sp_x
			if seen.has(sp_key):
				continue
			if bool(sp.get("onItem", false)):
				var adj := false
				for dir_v in sim.DIRS:
					var ak := (sp_y + int(dir_v[1])) * 1000 + (sp_x + int(dir_v[0]))
					if seen.has(ak):
						adj = true
						break
				if adj:
					continue
			return "перекроет проход к рабочему месту"

	if addon_id == "extra_coffee":
		var ap_off := _approach_offset(dir_val)
		var ax: int = x + ap_off.x
		var ay: int = y + ap_off.y
		if ax < ix or ay < iy or ax >= ix + iw or ay >= iy + ih:
			return "нет места перед кофемашиной"
		var ak := ay * 1000 + ax
		if solid_blk.has(ak) or not seen.has(ak):
			return "к кофемашине не подойти"

	return null


static func place(sim, addon_id: String, x: int, y: int, dir_in = null) -> Variant:
	var err = placement_problem(sim, addon_id, x, y, dir_in)
	if err != null:
		sim.msg("Нельзя поставить: " + str(err))
		sim.snd("bad")
		return str(err)
	var d: Dictionary = CATALOG[addon_id]
	var cost: int = int(d.get("cost", 200))
	if float(sim.S.money) < float(cost):
		sim.msg("Недостаточно денег ($%d)" % cost)
		sim.snd("bad")
		return "недостаточно денег"
	var base: Dictionary = base_room(sim, sim.roomAt(x, y))
	sim.roomLay(base)
	var dir_val: int = int(dir_in) if dir_in != null else auto_dir(sim, addon_id, x, y)
	if bool(d.get("wall", false)):
		var off := _approach_offset(dir_val)
		var inner: Dictionary = sim.inner(base)
		var bx: int = x - off.x
		var by: int = y - off.y
		if bx >= int(inner.x) and by >= int(inner.y) and bx < int(inner.x) + int(inner.w) and by < int(inner.y) + int(inner.h):
			dir_val = auto_dir(sim, addon_id, x, y)
	var fp: Array = fp_for_dir(addon_id, dir_val)
	var entry := {
		"k": str(d.k),
		"x": x,
		"y": y,
		"fp": [int(fp[0]), int(fp[1])],
		"soft": bool(d.get("soft", false)),
		"dir": dir_val,
		"custom": true,
		"addon": addon_id,
		"cost": cost,
	}
	base.it.append(entry)
	sim.cash("building", -float(cost))
	base.cost = float(base.get("cost", sim.drm(str(base.type)).cost)) + float(cost)
	sim.S.nid = int(sim.S.get("nid", 1)) + 1
	sim.invBlk()
	sim.snd("build")
	sim.msg("🪴 В «%s» добавлено: %s (−$%d)" % [str(sim.drm(str(base.type)).name), str(d.name), cost])
	return entry


static func sell_custom_item(sim, room_id: int, item_index: int) -> bool:
	var base: Dictionary = base_room(sim, sim.room_by_id(room_id))
	if base == null:
		return false
	var items: Array = base.get("it", [])
	if item_index < 0 or item_index >= items.size():
		return false
	var it = items[item_index]
	if not (it is Dictionary) or not bool(it.get("custom", false)):
		return false
	var aid: String = str(it.get("addon", ""))
	var cost: int = int(it.get("cost", CATALOG.get(aid, {}).get("cost", 0)))
	var refund: int = roundi(float(cost) * 0.5)
	items.remove_at(item_index)
	if refund > 0:
		sim.cash("building", float(refund))
	base.cost = maxf(float(sim.drm(str(base.type)).cost) * 0.5, float(base.get("cost", 0.0)) - float(cost))
	sim.S.nid = int(sim.S.get("nid", 1)) + 1
	sim.invBlk()
	sim.snd("cash")
	var label: String = str(CATALOG.get(aid, {}).get("name", "Предмет"))
	sim.msg("♻ Продан предмет «%s» (+$%d)" % [label, refund])
	return true


static func _sum_attr(sim, r, attr: String) -> float:
	var base = base_room(sim, r)
	if base == null:
		return 0.0
	var total := 0.0
	for it in base.get("it", []):
		if it is Dictionary and bool(it.get("custom", false)):
			var d: Dictionary = CATALOG.get(str(it.get("addon", "")), {})
			total += float(d.get(attr, 0.0))
	return total


static func diag_bonus(sim, r) -> float:
	return minf(0.16, _sum_attr(sim, r, "diag"))


static func cure_bonus(sim, r) -> float:
	return minf(0.14, _sum_attr(sim, r, "cure"))


static func speed_mul(sim, r) -> float:
	return 1.0 + minf(0.20, _sum_attr(sim, r, "spd"))


static func fatigue_mul(sim, r) -> float:
	return maxf(0.70, 1.0 - _sum_attr(sim, r, "fat_red"))


static func comfort_bonus(sim, r) -> float:
	return _sum_attr(sim, r, "comfort")


static func rest_speed_mul(sim, sr) -> float:
	return 1.0 + minf(0.50, _sum_attr(sim, sr, "rest"))


static func pick_free_coffee_spot(sim, sr, me: Dictionary) -> Dictionary:
	if sim == null or sr == null:
		return {}
	sim.roomLay(sr)
	var inner: Dictionary = sim.inner(sr)
	var machines: Array = []
	for t in sr.get("it", []):
		if t is Dictionary and str(t.get("k", "")) == "coffee":
			machines.append(t)
	if machines.is_empty():
		return {}
	var busy_spots: Dictionary = {}
	for st in sim.S.get("staff", []):
		if st == me:
			continue
		if str(st.get("state", "")) in ["tocoffee", "coffee"]:
			var cx: int = int(st.get("coffee_tx", -1))
			var cy: int = int(st.get("coffee_ty", -1))
			if cx >= 0 and cy >= 0:
				busy_spots[cy * 1000 + cx] = true
			else:
				var cm0: Dictionary = machines[0]
				var d0_v = cm0.get("dir")
				var d0: int = int(d0_v) if d0_v != null else 1
				var o0 := _approach_offset(d0)
				busy_spots[(int(cm0.y) + o0.y) * 1000 + (int(cm0.x) + o0.x)] = true
	for cm in machines:
		var mdir_v = cm.get("dir")
		var mdir: int = int(mdir_v) if mdir_v != null else 1
		var off := _approach_offset(mdir)
		var ax: int = int(cm.x) + off.x
		var ay: int = int(cm.y) + off.y
		if ax < int(inner.x) or ay < int(inner.y) or ax >= int(inner.x) + int(inner.w) or ay >= int(inner.y) + int(inner.h):
			ax = int(cm.x)
			ay = int(cm.y) + 1
		var key := ay * 1000 + ax
		if busy_spots.has(key):
			continue
		if not sim.walk(ax, ay):
			continue
		return {"x": ax, "y": ay, "face_dir": posmod(mdir + 2, 4)}
	return {}


static func transfer_on_remodel(sim, old_custom: Array, new_base: Dictionary) -> int:
	if old_custom.is_empty():
		return 0
	var refunded := 0
	var inner: Dictionary = sim.inner(new_base)
	var ix: int = int(inner.x)
	var iy: int = int(inner.y)
	var iw: int = int(inner.w)
	var ih: int = int(inner.h)
	for raw in old_custom:
		if not (raw is Dictionary):
			continue
		var aid: String = str(raw.get("addon", ""))
		if not CATALOG.has(aid):
			continue
		var d: Dictionary = CATALOG[aid]
		var placed := false
		var pd_v = raw.get("dir")
		var pref_dir: int = int(pd_v) if pd_v != null else 1
		var try_coords: Array[Vector2i] = [Vector2i(int(raw.get("x", ix)), int(raw.get("y", iy)))]
		for yy in range(iy, iy + ih):
			for xx in range(ix, ix + iw):
				try_coords.append(Vector2i(xx, yy))
		for pos in try_coords:
			var err = placement_problem(sim, aid, pos.x, pos.y, pref_dir)
			if err != null:
				err = placement_problem(sim, aid, pos.x, pos.y, null)
			if err == null:
				var fdir: int = auto_dir(sim, aid, pos.x, pos.y) if placement_problem(sim, aid, pos.x, pos.y, pref_dir) != null else pref_dir
				var fp: Array = fp_for_dir(aid, fdir)
				new_base.it.append({
					"k": str(d.k),
					"x": pos.x,
					"y": pos.y,
					"fp": [int(fp[0]), int(fp[1])],
					"soft": bool(d.get("soft", false)),
					"dir": fdir,
					"custom": true,
					"addon": aid,
					"cost": int(raw.get("cost", d.cost)),
				})
				new_base.cost = float(new_base.get("cost", 0.0)) + float(raw.get("cost", d.cost))
				sim.invBlk()
				placed = true
				break
		if not placed:
			var ret: int = int(raw.get("cost", d.cost))
			refunded += ret
			sim.cash("building", float(ret))
	if refunded > 0:
		sim.msg("↩ Не влезший при перестройке декор скомпенсирован: +$%d" % refunded)
	sim.S.nid = int(sim.S.get("nid", 1)) + 1
	sim.invBlk()
	return refunded


static func summary_lines(sim, r) -> PackedStringArray:
	var out := PackedStringArray()
	var base = base_room(sim, r)
	if base == null:
		return out
	var counts: Dictionary = {}
	for it in custom_items(base):
		var aid: String = str(it.get("addon", ""))
		counts[aid] = int(counts.get(aid, 0)) + 1
	for aid in ORDER:
		var c: int = int(counts.get(aid, 0))
		if c > 0:
			var d: Dictionary = CATALOG[aid]
			out.append("• %s ×%d (%s)" % [str(d.name), c, str(d.desc)])
	return out
