extends Node3D

const Expansion = preload("res://scripts/sim/hospital_expansion.gd")

var van := Node3D.new()
var beacons: Array[MeshInstance3D] = []
var painted_bay := Node3D.new()
var rear_doors: Array[Node3D] = []
var stretchers := {}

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
	var sign := Label3D.new()
	sign.text = "ВХОД ДЛЯ СКОРОЙ"
	sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sign.font_size = 32
	sign.outline_size = 8
	sign.pixel_size = .0095
	sign.modulate = Color("#c9fff9")
	sign.position = Vector3(0, .75, -1.8)
	painted_bay.add_child(sign)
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

func sync(sim) -> void:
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
		trolley.position = patient_position(sim, p)
		trolley.rotation.y = patient_yaw(p)
	for id in stretchers.keys():
		if current.has(id): continue
		stretchers[id].queue_free()
		stretchers.erase(id)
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

func clear_stretchers() -> void:
	for trolley in stretchers.values(): trolley.queue_free()
	stretchers.clear()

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
		return center + Vector3(sin(yaw), 0, cos(yaw)) * 1.02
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
