extends Node3D

const Expansion = preload("res://scripts/sim/hospital_expansion.gd")

var plate: Node3D
var van := Node3D.new()
var beacons: Array[MeshInstance3D] = []
const PLATE_AT := Vector3(0, .1, 2.6)     # by the road: over the ramp it hid the stretcher and whoever lay on it
var painted_bay := Node3D.new()
var rear_doors: Array[Node3D] = []
var stretchers := {}

const Ride = preload("res://scripts/view/stretcher_ride.gd")
const Bedside = preload("res://scripts/view/bedside.gd")
# How a stretcher is drawn, per patient: {go, pos, yaw, lie, up, held, wait, plan, total}. `go` is its way (stretcher_ride),
# pos its middle and yaw where its far end looks from the man at the handles; `lie` is where the patient's feet point: he
# goes head first, so that he comes to a bed the right way round. It stands where it is until the orderly has walked round
# to the handles and taken them (CharPuppet sets `held`); then it goes by its own way at his pace, and he with it.
var rides := {}
const BODY := .25                   # the patient's hips from the middle of the stretcher, towards his head
const HANDLES := 1.04               # and each pair of handles
const EMPTY_STAYS := 1.6            # s an empty one stands where he was taken off it
var _empty := []
const GRIP_WAIT := 2.0              # s he may take to get to the handles before the stretcher comes to him

# The van stands with its back to the ramp, a stretcher's length from it, and stays for as long as somebody it has brought
# still lies outside: it used to drive away and leave the stretcher in the street.
const PARK := 3.9                   # m from the ramp to the middle of the van
var _here := false                  # the van is or was at the bay
var _away := 0.0                    # s since it closed its doors
var _bay := Vector3.ZERO
var _shift := PARK
var _lines := Node3D.new()

func _ready() -> void:
	add_child(painted_bay)
	add_child(van)
	var road := Geo.mat(Color("#596b69"), .95)
	var paint := Geo.mat(Color("#edd8a2"), .9)
	Geo.box(painted_bay, Vector3(10, .04, 2.8), road, Vector3(0, -.15, 0), .08)
	Geo.box(painted_bay, Vector3(1.45, .12, 1.95), road, Vector3(0, -.08, -1.7), .045)
	var marker := Geo.mat(Color("#83ded3"), .85)
	for x in [-.66, .66]:
		Geo.box(painted_bay, Vector3(.065, .028, 1.8), marker, Vector3(x, -.01, -1.7), 0)
	plate = WorldBuild.InteriorArt.room_plate(painted_bay, "", "Вход для скорой", Color("#b84b3e"), 0)
	plate.scale = Vector3.ONE * .4     # WorldView._place_plates() keeps it the size of the others
	plate.position = PLATE_AT
	painted_bay.add_child(_lines)
	for x in [-2.15, 2.15]:
		Geo.box(_lines, Vector3(.07, .014, 2.4), paint, Vector3(x, -.12, 0), 0)
	Geo.box(_lines, Vector3(4.3, .014, .07), paint, Vector3(0, -.12, 1.18), 0)
	var white := Geo.mat(Color("#dfd0b6"), .52)
	var red := Geo.mat(Color("#b84b3e"), .52)
	var glass := Geo.mat(Color("#324c5b"), .24, .12)
	var black := Geo.mat(Color("#303837"), .8)
	Geo.box(van, Vector3(3.85, .28, 1.6), black, Vector3(0, .35, 0), .10)
	Geo.box(van, Vector3(2.58, 1.62, 1.66), white, Vector3(-.66, 1.07, 0), .12)
	Geo.box(van, Vector3(1.33, 1.15, 1.55), white, Vector3(1.25, .85, 0), .13)
	Geo.box(van, Vector3(.07, .38, 1.18), glass, Vector3(1.91, 1.12, 0), .027)
	for side: float in [-1.0, 1.0]:
		Geo.box(van, Vector3(2.46, .20, .03), red, Vector3(-.66, .72, side * .835), .013)
		Geo.box(van, Vector3(.65, .34, .05), glass, Vector3(1.23, 1.13, side * .774), .025)
		Geo.box(van, Vector3(.64, .19, .026), red, Vector3(-.54, 1.34, side * .835), .01)
		Geo.box(van, Vector3(.19, .61, .026), red, Vector3(-.54, 1.34, side * .835), .01)
		for x: float in [-1.30, 1.25]:
			var tire := Geo.cyl(van, .32, .32, .24, black, Vector3(x, .29, side * .78), 16)
			tire.rotation.x = PI * .5
			var hub := Geo.cyl(van, .13, .13, .03, white, Vector3(x, .29, side * .91), 12)
			hub.rotation.x = PI * .5
	for z: float in [-.48, .48]:
		var light := Geo.mat(Color("#55b7ff"), .35)
		light.emission_enabled = true
		light.emission = Color("#46abff")
		beacons.append(Geo.box(van, Vector3(.34, .18, .44), light, Vector3(.52, 1.97, z), .04))
		Geo.box(van, Vector3(.055, .16, .31), white, Vector3(1.925, .68, z), .012)
	for side in [-1.0, 1.0]:
		var hinge := Node3D.new()
		hinge.position = Vector3(-1.99, 0, side * .79)
		van.add_child(hinge)
		Geo.box(hinge, Vector3(.065, 1.43, .77), white, Vector3(0, 1.07, -side * .39), .025)
		Geo.box(hinge, Vector3(.075, .39, .55), glass, Vector3(-.015, 1.43, -side * .39), .012)
		rear_doors.append(hinge)
	van.hide()

# The stretchers go before the figures are placed: whoever lies on one or pushes it is drawn where it is now.
func move(sim, gdt: float, view) -> void:
	var a = _call(sim)
	if a:
		_bay = Vector3(float(a.gate_x) + .5, 0.0, float(sim.S.h) + 1.75)
		_shift = van_shift(sim, int(a.gate_x))
	elif not _here:
		var gate: int = Expansion.unload_x(sim)
		_bay = Vector3(float(gate) + .5, 0.0, float(sim.S.h) + 1.75)
		_shift = van_shift(sim, gate)
	var current := {}
	for p in sim.S.pats:
		if view and view.bedside.keeps(p.id, p.state):     # stands ready by the operating table
			current[p.id] = true
			continue
		# whoever dies on one stays on it
		if not rides_on(p) and not (p.state == "dead" and rides.has(p.id) and rides[p.id].get("on", true) and p.get("body") != "carry"): continue
		current[p.id] = true
		_ride(sim, p, gdt, view)
	for id in rides.keys():
		if not current.has(id): rides.erase(id)

# the middle of each stretcher that stands empty, its z along it
func empties() -> Array:
	return _empty.map(func(one) -> Transform3D: return one[0].transform.translated_local(Vector3(0, 0, BODY)))

static func rides_on(p: Dictionary) -> bool:
	if p.state in ["partner_wait", "partner_board"]: return p.get("board_on_stretcher", false)
	return p.get("transport") and p.state != "ambulance_walkout" and (p.state != "dead" or p.transport.moving)

static func _call(sim):
	var a = sim.S.get("ambulance")
	var partner = sim.S.get("partner_trip")
	if not a and partner and partner.phase != "queued": a = partner
	return a

func sync(sim, gdt := 0.0, _view = null) -> void:
	for id in rides:
		if not stretchers.has(id): stretchers[id] = _stretcher()
		var trolley: Node3D = stretchers[id]
		var ride: Dictionary = rides[id]
		trolley.get_node("Cover").visible = ride.dead
		trolley.position = lying_at(ride)
		trolley.rotation.y = ride.lie
		trolley.scale = Vector3.ONE * float(ride.get("grow", 1.0))
	for id in stretchers.keys():
		if rides.has(id): continue
		_empty.append([stretchers[id], EMPTY_STAYS])
		stretchers.erase(id)
	for i in range(_empty.size() - 1, -1, -1):
		var left: float = _empty[i][1] - gdt
		_empty[i][1] = left
		_empty[i][0].scale = Vector3.ONE * clampf(left / .3, .01, 1.0)
		if left > 0.0: continue
		_empty[i][0].queue_free()
		_empty.remove_at(i)
	var a = _call(sim)
	var left_outside := false
	for id in rides: left_outside = left_outside or rides[id].outside
	visible = a != null or _here or sim.first_room("intake") != null or not stretchers.is_empty()
	painted_bay.visible = visible and (a != null or _here or sim.first_room("intake") != null)
	painted_bay.position = _bay
	_lines.position.x = _shift
	_sync_van(sim, a, gdt, left_outside)

func _sync_van(sim, a, gdt: float, left_outside: bool) -> void:
	var there := 0.0      # m from its place by the ramp
	var open := 1.0
	if a and a.phase == "approach" and not (_here and _away <= 0.0):
		there = -27.0 * (1.0 - smoothstep(0.0, Expansion.AMBULANCE_APPROACH, float(a.time)))
		open = 0.0
		_here = false
		if there > -.01: _here = true
		_away = 0.0
	elif a and a.phase != "departure":
		_here = true
		_away = 0.0
		if a.phase == "unload" and int(a.remaining) == 3: open = smoothstep(0.0, .7, float(a.time))
	elif left_outside:
		_here = true
		_away = 0.0
	elif _here or a:
		_away = maxf(_away, float(a.time)) if a and not _here else _away + gdt
		_here = true
		open = 1.0 - smoothstep(.2, .9, _away)
		there = 27.0 * smoothstep(1.0, Expansion.AMBULANCE_DEPARTURE + 1.0, _away)
		if _away >= Expansion.AMBULANCE_DEPARTURE + 1.0:
			_here = false
			_away = 0.0
			if a: there = INF
	van.visible = (_here or a != null) and there < INF
	if not van.visible: return
	van.position = _bay + Vector3(_shift + there, -.1, 0.0)
	for i in rear_doors.size(): rear_doors[i].rotation.y = open * (1.48 if i == 0 else -1.48)
	for i in beacons.size():
		var light := beacons[i].material_override as StandardMaterial3D
		light.emission_energy_multiplier = 1.35 if int(sim.S.t * 7 + i) % 2 == 0 else .12

# where the van is or is about to stop, for the cars of the street; INF when there is none
func van_x() -> float:
	return _bay.x + _shift if van.visible else INF

# From the ramp to the van: its back a stretcher's length from the ramp, but never in front of the main entrance.
static func van_shift(sim, gate: int) -> float:
	var entrance := float(sim.S.ent.x) - float(gate)
	return PARK if entrance < 0.0 else clampf(entrance - 3.55, 0.0, PARK)

# Letters of this height, in metres. The plate comes 5 m nearer to the eye and gets smaller by as much: on the screen it
# is the same, and the cars of the street do not drive over it.
func place_plate(eye: Vector3, letter: float) -> void:
	var at := painted_bay.global_transform * PLATE_AT
	var near := clampf(5.0 / maxf(1.0, at.distance_to(eye)), 0.0, .5)
	plate.global_position = at.lerp(eye, near)
	plate.scale = Vector3.ONE * letter * (1.0 - near)

func clear_stretchers() -> void:
	for trolley in stretchers.values(): trolley.queue_free()
	stretchers.clear()
	rides.clear()

# the middle of the gate in the fence
func gate() -> Vector3:
	return _bay + Vector3(0, 0, -1.65)

# the ride of this orderly's patient, null if there is no stretcher yet
func ride_of(e: Dictionary):
	return rides.get(e.get("transport_patient"))

# where the patient's hips are on it
static func lying_at(ride: Dictionary) -> Vector3:
	return ride.pos - Ride.ahead(ride.lie) * BODY

# where the orderly stands to push
static func behind(ride: Dictionary) -> Vector3:
	return ride.go.man() * Vector3(1, 0, 1)

# his handles, left and right as he stands behind them
static func handles(ride: Dictionary) -> Array[Vector3]:
	var back: Vector3 = ride.pos - Ride.ahead(ride.yaw) * HANDLES
	var left := Vector3(cos(ride.yaw), 0, -sin(ride.yaw)) * .29
	var up := Vector3(0, .95, 0)
	return [back + left + up, back - left + up]

# the orderly takes the handles: from here it goes with him
static func grab(ride: Dictionary) -> void:
	ride.held = true

static func new_ride(view) -> Dictionary:
	return {"go": Ride.new(view), "pos": Vector3.ZERO, "yaw": 0.0, "lie": 0.0, "held": false, "wait": 0.0, "plan": null, "total": 0.0, "up": 0.0}

func _ride(sim, p: Dictionary, gdt: float, view) -> void:
	var transport: Dictionary = p.get("transport") if p.get("transport") else {}
	var on_way: bool = transport.get("moving", false)
	var ride: Dictionary = rides.get(p.id, {})
	if ride.is_empty():
		ride = new_ride(view)
		rides[p.id] = ride
		_stand(sim, p, ride, view)
	ride.dead = p.state == "dead"
	ride.outside = transport.get("outside", false) and not on_way
	if p.state == "partner_board":
		_board(sim, p, ride)
		return
	if not transport.is_empty() and float(transport.unload) < Sim.Transport.UNLOAD_TIME:
		_unload(sim, ride, float(transport.unload))
		return
	ride.up = 0.0
	var man = sim.staff_by_id(transport.get("carrier"))
	if man == null or p.state == "partner_wait":
		if ride.plan != null and not on_way:   # let go half-way: it stays there, but not far from where the sim has him
			ride.plan = null
			ride.held = false
		ride.wait = 0.0
		var place := Vector3(float(p.x) + .5, 0, float(p.y) + .5)
		if not ride.outside and place.distance_to(ride.pos) > 2.4:
			ride.go.pos = ride.pos.move_toward(place, 1.2 * gdt)
			ride.go._off_walls()
			ride.pos = ride.go.pos
		return
	var leg := [man.id, transport.get("slot")]
	if ride.plan != leg: _plan(sim, p, man, on_way, ride, view)
	ride.plan = leg
	var puppet = view.puppets.get(man.id) if view else null
	if on_way:
		var rest := _left(man)
		if ride.total <= 0.0: ride.total = maxf(.5, rest)
		if puppet == null or not puppet.visible: grab(ride)   # off the screen: nobody to take the handles
		if ride.held: ride.go.advance(gdt, 1.0 if man.state == "stretcher_handoff" else clampf(1.0 - rest / ride.total, 0.0, 1.0))
	ride.pos = ride.go.pos
	ride.yaw = ride.go.yaw
	ride.lie = ride.yaw + PI

static func _left(man: Dictionary) -> float:
	var at := Vector2(man.x, man.y)
	var sum := 0.0
	for q in man.path:
		sum += at.distance_to(Vector2(q.x, q.y))
		at = Vector2(q.x, q.y)
	return sum

# The way it will go: as soon as an orderly has been sent for it, so that he goes to the right end of it.
func _plan(sim, p: Dictionary, man: Dictionary, on_way: bool, ride: Dictionary, view) -> void:
	var room = sim.room_by_id(p.transport.get("target")) if on_way and p.need != Sim.Partner.NEED else Sim.Transport.destination(sim, p)
	var path = man.path if on_way else (Sim.Transport._handoff_path(sim, p, room, p.state == "dead") if room else null)
	var tiles := []
	if path:
		for q in path: tiles.append(Vector3(float(q.x) + .5, 0, float(q.y) + .5))
	var from_bed: bool = ride.get("dock", false) and not ride.held
	var heading: float = ride.lie + PI
	var slot = sim.room_by_id(p.transport.get("slot"))
	var bed := bed_of(sim, view, slot) if slot else {}
	if ride.held:      # already going: the points it has passed are behind it
		# the sim's orderly may be out of the room when it is not: what is left of the old way up to where the new one begins
		if on_way: tiles.push_front(Vector3(roundf(man.x) + .5, 0, roundf(man.y) + .5))     # he may be waiting in the doorway
		var old: Array = ride.get("tiles", [])
		if not old.is_empty() and not tiles.is_empty():
			var here := _nearest(old, ride.pos)
			var join := _nearest(old, tiles[0])
			if here < join: tiles = old.slice(here, join) + tiles
		var next := 0
		if not tiles.is_empty(): next = _nearest(tiles, ride.pos)
		var onward: Vector3 = Ride.ahead(ride.yaw) * ride.go.gear
		# a doorway is behind it when all of the stretcher is through
		if next < tiles.size() and (tiles[next] - ride.pos).dot(onward) < (.5 if ride.go._doorway(tiles[next]).is_empty() else -1.3): next += 1
		elif next > 0 and not ride.go._doorway(tiles[next - 1]).is_empty() and (tiles[next - 1] - ride.pos).dot(onward) > -1.3: next -= 1
		tiles = tiles.slice(next)
	elif ride.get("street", false):
		tiles.push_front(Vector3(_bay.x, 0, float(sim.S.h) - .5))
		tiles.push_front(Vector3(_bay.x, 0, float(sim.S.h) + (1.25 if _shift > 3.0 else .62)))
	elif not from_bed and not tiles.is_empty():
		var to: Vector3 = tiles.back() - ride.pos if tiles.size() < 3 else tiles[2] - ride.pos
		if absf(angle_difference(heading, atan2(to.x, to.z))) > PI * .5: heading += PI    # nobody lies to one side for good: he is taken from the end he can go on from
	ride.bed = bed
	ride.tiles = tiles
	if bed.is_empty(): ride.go.plan(ride.pos, heading, tiles, null, 0.0, from_bed)
	else: ride.go.plan(ride.pos, heading, tiles, bed.dock, bed.yaw + PI, from_bed)
	ride.yaw = heading
	ride.total = 0.0
	ride.wait = 0.0

static func _nearest(points: Array, at: Vector3) -> int:
	var best := 0
	for i in points.size():
		if points[i].distance_squared_to(at) < points[best].distance_squared_to(at): best = i
	return best

# Where it stands while it waits: outside by the back of the van, along the bed he was on, or with free floor around it.
func _stand(sim, p: Dictionary, ride: Dictionary, view) -> void:
	var tile := Vector3(float(p.x) + .5, 0, float(p.y) + .5)
	ride.pos = tile
	if p.get("transport") and p.transport.get("outside", false) and not p.transport.moving:
		ride.street = true
		_unload(sim, ride, Sim.Transport.UNLOAD_TIME)
	else:
		var bed := bed_by(sim, view, int(p.x), int(p.y))
		if not bed.is_empty() and not p.get("transport", {}).get("moving", false):
			ride.dock = true
			ride.pos = bed.dock
			ride.lie = bed.yaw
		else:
			ride.lie = _free_yaw(view, tile)
			ride.go.pos = tile
			ride.go.yaw = ride.lie + PI
			var spot: Dictionary = ride.go.place_by(tile, 2.3) if ride.go.depth() > .05 else {}
			if not spot.is_empty():      # beside a desk there is no room for it
				ride.pos = spot.pos
				ride.lie = spot.yaw
	ride.yaw = ride.lie + PI
	ride.go.pos = ride.pos
	ride.go.yaw = ride.yaw

# Out of the van feet first, then along the fence, clear of the gate.
func _unload(_sim, ride: Dictionary, t: float) -> void:
	var k := clampf(t / Sim.Transport.UNLOAD_TIME, 0.0, 1.0)
	var inside := _bay + Vector3(_shift - 1.0, .28, -.05)
	var out := _bay + Vector3(_shift - 3.35, 0, -.05)
	var rest := _bay + Vector3(-1.45, 0, -1.10)
	if _shift < 3.0: out = _bay + Vector3(_shift - 3.35, 0, -.6)
	ride.pos = inside.lerp(out, smoothstep(0.0, 1.0, k / .6)) if k < .6 else out.lerp(rest, smoothstep(0.0, 1.0, (k - .6) / .4))
	ride.pos.y = .28 * (1.0 - smoothstep(.35, .6, k))
	ride.lie = -PI * .5
	ride.yaw = PI * .5
	ride.go.pos = ride.pos * Vector3(1, 0, 1)
	ride.go.yaw = ride.yaw

# and into it: out through the gate, round to its back, in head first
func _board(sim, p: Dictionary, ride: Dictionary) -> void:
	if not ride.has("board"): ride.board = [ride.pos, ride.lie]
	var trip: Dictionary = sim.S.get("partner_trip", {})
	var k := clampf(float(trip.get("time", 0.0)) / Sim.Partner.BOARD_TIME, 0.0, 1.0)
	var ramp := _bay + Vector3(0, 0, -.4)
	var inside := _bay + Vector3(_shift - 1.0, .28, -.05)
	ride.pos = ride.board[0].lerp(ramp, smoothstep(0.0, 1.0, k / .45)) if k < .45 else ramp.lerp(inside, smoothstep(0.0, 1.0, (k - .45) / .55))
	ride.pos.y = .28 * smoothstep(.55, .8, k)
	ride.lie = lerp_angle(ride.board[1], -PI * .5, smoothstep(.1, .6, k))
	ride.yaw = ride.lie + PI

# The bed whose place for a patient is on this tile: {room, C, yaw (feet), side, dock}; {} if there is none or no floor
# beside it.
static func bed_by(sim, view, x: int, y: int) -> Dictionary:
	if view == null: return {}
	for room in sim.S.rooms:
		var spot = room.get("sp", {}).get("patient")
		if spot and int(spot.x) == x and int(spot.y) == y and spot.get("pose") == "lie":
			return bed_of(sim, view, room)
	return {}

static func bed_of(sim, view, room: Dictionary) -> Dictionary:
	var spot = room.get("sp", {}).get("patient")
	if view == null or spot == null or spot.get("pose") != "lie": return {}
	var bed = CharPuppet._bed_of(view, spot)
	if bed == null or not str(bed.t.get("k", "")).begins_with("bed"): return {}
	var side := CharPuppet._bed_side(sim, bed)
	if side == 0: return {}
	var fp = bed.t.get("fp") if bed.t.get("fp") else sim.fpOf(bed.t.k)
	var middle := Vector3(bed.t.x + fp[0] / 2.0, 0, bed.t.y + fp[1] / 2.0)
	var out := Vector3(side, 0, 0) if int(fp[1]) >= int(fp[0]) else Vector3(0, 0, side)
	return {"room": room, "C": middle, "yaw": bed.piv.rotation.y, "side": out, "dock": middle + out * DOCK}
const DOCK := .77           # m from the middle of a bed to a stretcher right beside it

# how to stand a stretcher at this place: with free floor under it and room for the orderly behind it
static func _free_yaw(view, at: Vector3) -> float:
	if view == null: return 0.0
	var trial := Ride.new(view)
	var best := 0.0
	var least := INF
	for i in 8:
		trial.pos = at
		trial.yaw = i * PI * .25
		var bad := trial.depth() * 4.0 + (1.0 - trial._hit(at, trial.man())) + (.05 if i % 2 else 0.0) + i * .002
		if bad >= least: continue
		least = bad
		best = trial.yaw
	return best + PI

# those who come out of the van on their own feet, and go back into it
func walker_position(sim, p: Dictionary) -> Vector3:
	var center := Vector3(float(p.x) + .5, 0.0, float(p.y) + .5)
	var ramp := _bay + Vector3(.15, 0, -.7)
	var back := _bay + Vector3(_shift - 2.1, 0, 0)
	if p.state == "partner_board":
		var k := clampf(float(sim.S.get("partner_trip", {}).get("time", 0.0)) / Sim.Partner.BOARD_TIME, 0.0, 1.0)
		return center.lerp(ramp, k / .45) if k < .45 else ramp.lerp(back + Vector3(0, .28 * smoothstep(.8, 1.0, k), 0), (k - .45) / .55)
	var t := clampf(float(p.transport.unload) / Sim.Transport.UNLOAD_TIME, 0.0, 1.0)
	return back.lerp(ramp, t / .6) if t < .6 else ramp.lerp(center, (t - .6) / .4)

func _stretcher() -> Node3D:
	var frame := Geo.mat(Color("#a8bac0"), .26, .60)
	var pad := Geo.mat(Color("#327d7d"), .75)
	var rubber := Geo.mat(Color("#292f35"), .89)
	var trolley := Node3D.new()
	add_child(trolley)
	Geo.box(trolley, Vector3(.62, .13, 2.15), frame, Vector3(0, .65, .25), .045)
	Geo.box(trolley, Vector3(.56, .13, 1.98), pad, Vector3(0, .75, .25), .07)
	var cover := Bedside.shroud(trolley)
	cover.name = "Cover"
	cover.hide()
	for x in [-.29, .29]:
		Geo.box(trolley, Vector3(.04, .08, 1.65), frame, Vector3(x, .87, .25), .018)
		for z in [BODY - HANDLES, BODY + HANDLES]: Geo.box(trolley, Vector3(.07, .06, .26), rubber, Vector3(x, .92, z), .025)
		for z in [-.47, .97]:
			Geo.box(trolley, Vector3(.045, .49, .045), frame, Vector3(x, .35, z), .01)
			var wheel := Geo.cyl(trolley, .11, .11, .06, rubber, Vector3(x, .11, z), 12)
			wheel.rotation.z = PI / 2
	return trolley
