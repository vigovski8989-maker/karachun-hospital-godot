extends RefCounted

static func show(parent: Node3D, sim, plan: Dictionary, door: Vector2i) -> String:
	var blocked := Rect2i(plan.x, plan.y, plan.w, plan.h)
	var direction: Array = sim.DIRS[int(plan.side)]
	var outer := Vector2i(door.x + int(direction[0]), door.y + int(direction[1]))
	var start := Vector2i(sim.S.ent.x, sim.S.ent.y)
	if plan.type == "intake":
		start = Vector2i(door.x, int(sim.S.h) - 1)
	elif not Sim.Theatre.is_operating(plan.type) and sim.drm(plan.type).get("passive"):
		return ""
	var text := PackedStringArray()
	var inbound = sim.path(start.x, start.y, outer.x, outer.y, blocked)
	if inbound != null:
		_draw(parent, start, inbound, Color("#51dacd"), .18)
		text.append("От входа %d кл." % inbound.size())
	else:
		text.append("Проверьте проход от входа")
	if Sim.Theatre.is_operating(plan.type):
		var nearest := _recovery_route(sim, outer, blocked)
		if nearest.is_empty():
			text.append("Для перевода нужна доступная палата или реанимация")
		else:
			_draw(parent, outer, nearest.route, Color("#f3be5c"), -.18)
			text.append("На носилках до «%s» %d кл. (~%d с)" %
				[sim.drm(nearest.type).name, nearest.route.size(), ceili(float(nearest.route.size()) / 1.5 + 2.0)])
	return " · ".join(text)

static func _recovery_route(sim, start: Vector2i, blocked: Rect2i) -> Dictionary:
	var best := {}
	var length := INF
	for room in sim.rooms_of("ward") + sim.rooms_of("icu"):
		if room.get("par"): continue
		var exit: Dictionary = sim.doorOut(room)
		var route = sim.path(start.x, start.y, exit.x, exit.y, blocked)
		if route == null or route.size() >= length: continue
		length = route.size()
		best = {"route": route, "type": room.type}
	return best

static func _draw(parent: Node3D, start: Vector2i, path: Array, color: Color, offset: float) -> void:
	if path.is_empty(): return
	var material := Geo.mat(color, .75)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var marker := BoxMesh.new()
	marker.size = Vector3(.65, .022, .105)
	var line := MultiMesh.new()
	line.transform_format = MultiMesh.TRANSFORM_3D
	line.mesh = marker
	line.instance_count = path.size()
	var from := start
	for i in path.size():
		var to := Vector2i(path[i].x, path[i].y)
		var step := to - from
		var midpoint := (Vector2(from) + Vector2(to)) * .5 + Vector2(.5 + offset, .5 + offset)
		var yaw := 0.0 if step.x != 0 else PI * .5
		line.set_instance_transform(i, Transform3D(Basis(Vector3.UP, yaw), Vector3(midpoint.x, .06, midpoint.y)))
		from = to
	var trace := MultiMeshInstance3D.new()
	trace.multimesh = line
	trace.material_override = material
	trace.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(trace)
