extends Node3D

const DURATION := 1.25
var _age := 0.0
var _layers: Array[Node3D] = []
var _dust: Array[MeshInstance3D] = []
var _rays: Array[Vector3] = []
var _envelope: Node3D
var _finish_mat: StandardMaterial3D
var _upgrade: bool

func prepare(room: Dictionary, layers: Array[Node3D], upgrade: bool) -> void:
	_layers = layers
	_upgrade = upgrade
	position = Vector3(room.x + room.w * .5, 0.0, room.y + room.h * .5)
	_envelope = Node3D.new()
	add_child(_envelope)
	var accent := Color("#dfb965") if upgrade else Color("#77e2be")
	_finish_mat = Geo.mat(Color(accent, .82), .6)
	_finish_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_finish_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var w := float(room.w)
	var d := float(room.h)
	for sign in [-1.0, 1.0]:
		Geo.box(_envelope, Vector3(w, .04, .064), _finish_mat, Vector3(0, 0, sign * d * .5), .022, false)
		Geo.box(_envelope, Vector3(.064, .04, d), _finish_mat, Vector3(sign * w * .5, 0, 0), .022, false)
	var spark := BoxMesh.new()
	spark.size = Vector3.ONE * (.095 if upgrade else .12)
	for i in 12:
		var point := TAU * i / 12.0
		_rays.append(Vector3(cos(point) * w * .46, 0, sin(point) * d * .46))
		var mote := MeshInstance3D.new()
		mote.mesh = spark
		mote.material_override = _finish_mat
		mote.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mote)
		_dust.append(mote)
	_apply(0.0)

func _process(delta: float) -> void:
	_age = minf(DURATION, _age + delta)
	_apply(_age / DURATION)
	if _age >= DURATION: finish()

func _apply(progress: float) -> void:
	var rise := smoothstep(0.07, .80, progress)
	if not _upgrade:
		for layer in _layers:
			if is_instance_valid(layer): layer.scale.y = lerpf(.04, 1.0, rise)
	_envelope.position.y = rise * (.2 if _upgrade else 2.35)
	_finish_mat.albedo_color.a = .82 * (1.0 - smoothstep(.56, 1.0, progress))
	for i in _dust.size():
		var stagger := clampf(progress * 1.35 - float(i % 4) * .12, 0, 1)
		_dust[i].position = _rays[i] * (1.0 + .12 * stagger) + Vector3(0, sin(PI * stagger) * .65, 0)
		_dust[i].rotation = Vector3(stagger, stagger * 3.0, stagger * 2.0)

func finish() -> void:
	set_process(false)
	for layer in _layers:
		if is_instance_valid(layer): layer.scale.y = 1.0
	queue_free()
