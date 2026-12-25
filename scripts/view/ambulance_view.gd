extends Node3D

const Expansion = preload("res://scripts/sim/hospital_expansion.gd")

var plate: Node3D
var van := Node3D.new()
var beacons: Array[MeshInstance3D] = []
const PLATE_AT := Vector3(0, .1, 2.6)     # by the road: over the ramp it hid the stretcher and whoever lay on it
var painted_bay := Node3D.new()
var rear_doors: Array[Node3D] = []
var stretchers := {}

# How a stretcher is drawn, per patient: {pos, yaw, held, wait, k, from_pos, from_yaw}. It stands where it is until the
# orderly has walked round to the handles and taken them (CharPuppet sets `held`), then it goes with his body. Before, it
# followed his sim position: it leapt 1 m ahead and swung round by itself while he was still on his way to it.
var rides := {}
const GRIP_GAP := 1.12              # m from the middle of the stretcher back to the man at the handles
const HANDLE := Vector3(.29, .95, -.79)   # the grip in the stretcher's own axes, the other one at -x
const GRIP_WAIT := 2.0              # s he may take to get to the handles before the stretcher comes to him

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
	for x in [-2.15, 2.15]:
		Geo.box(painted_bay, Vector3(.07, .014, 2.4), paint, Vector3(x, -.12, 0), 0)
	Geo.box(painted_bay, Vector3(4.3, .014, .07), paint, Vector3(0, -.12, 1.18), 0)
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

func sync(sim, gdt := 0.0, view = null) -> void:
	var a = sim.S.get("ambulance")
	var partner = sim.S.get("partner_trip")
	if not a and partner and partner.phase != "queued": a = partner
	var current := {}
	for p in sim.S.pats:
		var boarded: bool = p.state in ["partner_wait", "partner_board"] and p.get("board_on_stretcher", false)
		if not boarded and (not p.get("transport") or p.state == "ambulance_walkout" or (p.state == "dead" and not p.transport.moving)): continue
		current[p.id] = true
		if not stretchers.has(p.id): stretchers[p.id] = _stretcher()
		var trolley: Node3D = stretchers[p.id]
		trolley.get_node("Cover").visible = p.state == "dead"
		var ride := _ride(sim, p, gdt, view)
		trolley.position = ride.pos
		trolley.rotation.y = ride.yaw
		var lying = view.puppets.get(p.id) if view else null
		if lying and lying.visible:   # placed before the orderly this frame: keep him on the stretcher
			lying.position.x = ride.pos.x
			lying.position.z = ride.pos.z
			lying.rotation.y = ride.yaw
	for id in stretchers.keys():
		if current.has(id): continue
		stretchers[id].queue_free()
		stretchers.erase(id)
		rides.erase(id)
	visible = a != null or sim.first_room("intake") != null or not stretchers.is_empty()
	painted_bay.visible = a != null or sim.first_room("intake") != null
	van.visible = a != null
	if not visible: return
	var bay_x: int = int(a.gate_x) if a else Expansion.unload_x(sim)
	var bay := Vector3(float(bay_x) + .5, 0.0, float(sim.S.h) + 1.75)
	painted_bay.position = bay
	if not a: return
	var approach := -27.0 * (1.0 - smoothstep(0.0, Expansion.AMBULANCE_APPROACH, float(a.time))) if a.phase == "approach" else 0.0
	var departure := 27.0 * smoothstep(1.0, Expansion.AMBULANCE_DEPARTURE + 1.0, float(a.time)) if a.phase == "departure" else 0.0
	van.position = bay + Vector3(approach + departure, -.1, 0.0)
	var open := 0.0
	if a.phase == "unload": open = smoothstep(0.0, .7, float(a.time)) if int(a.remaining) == 3 else 1.0
	elif a.phase == "boarding": open = 1.0
	elif a.phase == "departure": open = 1.0 - smoothstep(.65, 1.0, float(a.time))
	for i in rear_doors.size(): rear_doors[i].rotation.y = open * (1.48 if i == 0 else -1.48)
	for i in beacons.size():
		var light := beacons[i].material_override as StandardMaterial3D
		light.emission_energy_multiplier = 1.35 if int(sim.S.t * 7 + i) % 2 == 0 else .12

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

# the ride of this orderly's patient, null if there is no stretcher yet
func ride_of(e: Dictionary):
	return rides.get(e.get("transport_patient"))

static func _ahead(yaw: float) -> Vector3:
	return Vector3(sin(yaw), 0, cos(yaw))

# where the orderly stands to push
static func behind(ride: Dictionary) -> Vector3:
	return Vector3(ride.pos.x, 0, ride.pos.z) - _ahead(ride.yaw) * GRIP_GAP

# the orderly takes the handles: from here the stretcher eases over to where his hands hold it
static func grab(ride: Dictionary) -> void:
	ride.merge({"held": true, "k": 0.0, "from_pos": ride.pos, "from_yaw": ride.yaw}, true)

func _ride(sim, p: Dictionary, gdt: float, view) -> Dictionary:
	var on_way: bool = p.get("transport", {}).get("moving", false)
	var ride: Dictionary = rides.get(p.id, {})
	if ride.is_empty():
		ride = {"pos": patient_position(sim, p), "yaw": patient_yaw(p), "held": on_way and p.state != "dead", "wait": 0.0, "k": 1.0, "from_pos": Vector3.ZERO, "from_yaw": 0.0}
		if p.state == "dead": ride.pos = Vector3(float(p.x) + .5, 0.0, float(p.y) + .5)
		if not ride.held and p.get("transport") and p.transport.unload >= Sim.Transport.UNLOAD_TIME: ride.yaw = _free_yaw(view, ride.pos)
		rides[p.id] = ride
	if not on_way:
		var rest := patient_position(sim, p)
		if ride.held:
			grab(ride)
			ride.held = false
		ride.wait = 0.0
		# left half-way: it stays where it was let go; handed over at the gate or still coming out of the van: along with that
		if not p.get("transport") or p.transport.unload < Sim.Transport.UNLOAD_TIME or rest.distance_to(ride.pos) > 1.8:
			ride.k = minf(1.0, ride.k + gdt / .8)
			var on := smoothstep(0.0, 1.0, ride.k)
			ride.pos = rest if on >= 1.0 else ride.from_pos.lerp(rest, on)
			ride.yaw = patient_yaw(p) if on >= 1.0 else lerp_angle(ride.from_yaw, patient_yaw(p), on)
		return ride
	var man = view.puppets.get(p.transport.carrier) if view else null
	if man == null or not man.visible:   # off the screen: where the sim has it
		ride.merge({"pos": patient_position(sim, p), "yaw": patient_yaw(p), "held": true, "k": 1.0}, true)
		return ride
	if not ride.held: return ride
	var yaw: float = man.rotation.y
	var at := Vector3(man.position.x, 0, man.position.z) + _ahead(yaw) * GRIP_GAP
	ride.k = minf(1.0, ride.k + gdt / .4)
	var k := smoothstep(0.0, 1.0, ride.k)
	ride.pos = at if k >= 1.0 else ride.from_pos.lerp(at, k)
	ride.yaw = yaw if k >= 1.0 else lerp_angle(ride.from_yaw, yaw, k)
	return ride

# how to stand a stretcher at this place: with free floor under it and room for the orderly behind it
static func _free_yaw(view, at: Vector3) -> float:
	if view == null: return 0.0
	for yaw: float in [0.0, PI, PI * .5, -PI * .5]:
		var clear := true
		for m: float in [-GRIP_GAP, 1.0]:
			var q := at + _ahead(yaw) * m
			clear = clear and not view.nav_blocked(floori(q.x), floori(q.z))
		if clear: return yaw
	return 0.0

static func patient_yaw(p: Dictionary) -> float:
	return float(p.get("yaw", CharPuppet.dir_yaw(p.dir))) if p.get("transport", {}).get("moving", false) else 0.0

static func patient_position(sim, p: Dictionary) -> Vector3:
	var center := Vector3(float(p.x) + .5, 0.0, float(p.y) + .5)
	if p.state == "partner_wait": return center
	if p.state == "partner_board":
		var trip: Dictionary = sim.S.get("partner_trip", {})
		var back := Vector3(center.x - 1.95, .28, float(sim.S.h) + 1.53)
		return center.lerp(back, smoothstep(0.0, Sim.Partner.BOARD_TIME, float(trip.get("time", 0.0))))
	if p.transport.moving:
		var yaw := patient_yaw(p)
		return center + _ahead(yaw) * GRIP_GAP
	var unload := float(p.transport.unload)
	if unload < Sim.Transport.UNLOAD_TIME:
		var rear := Vector3(center.x - 1.95, 0.28, float(sim.S.h) + 1.53)
		center = rear.lerp(center, smoothstep(0.0, Sim.Transport.UNLOAD_TIME, unload))
	return center

func _stretcher() -> Node3D:
	var frame := Geo.mat(Color("#a8bac0"), .26, .60)
	var pad := Geo.mat(Color("#327d7d"), .75)
	var rubber := Geo.mat(Color("#292f35"), .89)
	var trolley := Node3D.new()
	add_child(trolley)
	Geo.box(trolley, Vector3(.72, .13, 2.15), frame, Vector3(0, .65, .25), .045)
	Geo.box(trolley, Vector3(.63, .13, 1.98), pad, Vector3(0, .75, .25), .07)
	var cover := Geo.box(trolley, Vector3(.61, .21, 1.91), Geo.mat(Color("#d9e1de")), Vector3(0, .97, .24), .086)
	cover.name = "Cover"
	cover.hide()
	for x in [-.29, .29]:
		Geo.box(trolley, Vector3(.04, .08, 1.65), frame, Vector3(x, .87, .25), .018)
		Geo.box(trolley, Vector3(.07, .06, .26), rubber, Vector3(x, .92, -.79), .025)
		for z in [-.47, .97]:
			Geo.box(trolley, Vector3(.045, .49, .045), frame, Vector3(x, .35, z), .01)
			var wheel := Geo.cyl(trolley, .11, .11, .06, rubber, Vector3(x, .11, z), 12)
			wheel.rotation.z = PI / 2
	return trolley
