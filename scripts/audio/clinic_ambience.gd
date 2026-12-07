extends Node3D

const VOICES := 4
const RANGE := 13.0
const ROOM_CUES := {
	"xray": "scanner", "diag": "scanner", "genetics": "scanner",
	"pump": "pump", "inflate": "pump", "cardio": "monitor", "icu": "monitor",
	"surgery": "monitor", "transplant": "monitor", "neurosurgery": "monitor",
	"lab": "lab", "colors": "lab", "epidemiology": "lab",
	"gp": "consult", "paygp": "consult", "psych": "consult", "intake": "consult",
}
const TONES := {
	"scanner": [[105, .79, "warm", .045, .06, 1.16], [760, .16, "sine", .04, .4, 1.05], [505, .45, "warm", .04, 1.20, .77]],
	"pump": [[84, .77, "sawtooth", .05, .05, 1.28], [140, .40, "warm", .11, .52, .76], [105, .50, "triangle", .06, 1.04, 1.3]],
	"monitor": [[590, .106, "sine", .13, .20, 0], [590, .106, "sine", .13, 1.03, 0]],
	"lab": [[335, .122, "bell", .08, .22, 0], [268, .12, "bell", .09, .77, 0], [82, .47, "warm", .055, 1.08, .9]],
	"consult": [[158, .23, "warm", .065, .14, 1.27], [179, .32, "warm", .06, .30, .86], [130, .25, "triangle", .06, .71, 1.08], [120, .35, "warm", .055, .91, .83]],
	"coffee": [[112, .66, "sawtooth", .06, .03, 1.37], [200, .40, "warm", .07, .61, .62], [361, .17, "bell", .075, 1.18, 0]],
}

var _listener: AudioListener3D
var _emitters: Array[AudioStreamPlayer3D] = []
var _streams: Dictionary = {}
var _assigned: Dictionary = {}
var _scan_remaining := 0.0

static func nearby(sim, focus: Vector3) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for room in sim.S.rooms:
		if room.type not in ROOM_CUES or room.busy == null: continue
		var patient = sim.pat_by_id(room.busy)
		if not patient or patient.state != "treat" or not sim.staffReady(room): continue
		_add_source(out, int(room.id), str(ROOM_CUES[room.type]), Vector3(patient.x + .5, .9, patient.y + .5), focus)
	for staff in sim.S.staff:
		if staff.state == "coffee":
			_add_source(out, -int(staff.id), "coffee", Vector3(staff.x + .5, .9, staff.y + .5), focus)
	out.sort_custom(func(a, b): return a.distance < b.distance)
	return out.slice(0, VOICES)

static func _add_source(out: Array[Dictionary], key: int, cue: String, at: Vector3, focus: Vector3) -> void:
	var dist := Vector2(at.x - focus.x, at.z - focus.z).length_squared()
	if dist <= RANGE * RANGE: out.append({"key": key, "cue": cue, "at": at, "distance": dist})

func configure(render: Callable) -> void:
	_listener = AudioListener3D.new()
	add_child(_listener)
	_listener.make_current()
	for cue in TONES:
		var clip: AudioStreamWAV = render.call(TONES[cue])
		clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
		clip.loop_end = clip.data.size() / 2
		_streams[cue] = clip
	for i in VOICES:
		var emitter := AudioStreamPlayer3D.new()
		emitter.max_distance = RANGE + 4.0
		emitter.unit_size = 3.0
		emitter.volume_db = -80.0
		add_child(emitter)
		_emitters.append(emitter)

func reset() -> void:
	_assigned.clear()
	_scan_remaining = 0.0
	for emitter in _emitters: emitter.stop()

func sync(sim, camera: Camera3D, focus: Vector3, enabled: bool, mix: float, dt: float) -> void:
	if not _listener: return
	if not enabled:
		if not _assigned.is_empty(): reset()
		return
	_listener.global_transform = Transform3D(camera.global_transform.basis, focus + Vector3.UP * 2.6)
	_scan_remaining -= dt
	if _scan_remaining > 0.0: return
	_scan_remaining = .22
	var sources := nearby(sim, focus)
	var wanted := {}
	for source in sources: wanted[source.key] = true
	for key in _assigned.keys():
		if wanted.has(key): continue
		_assigned[key].stop()
		_assigned.erase(key)
	for source in sources:
		var emitter := _assigned.get(source.key) as AudioStreamPlayer3D
		if emitter == null:
			for spare in _emitters:
				if not spare.playing:
					emitter = spare
					break
			if emitter == null: continue
			_assigned[source.key] = emitter
			emitter.stream = _streams[source.cue]
			emitter.global_position = source.at
			emitter.play()
		emitter.global_position = source.at
		emitter.volume_db = linear_to_db(maxf(.001, mix)) - 12.0
