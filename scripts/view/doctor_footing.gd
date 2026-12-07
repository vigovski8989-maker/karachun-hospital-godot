extends RefCounted

# Sample the exported leather outsoles in ankle space. Both the mesh and
# these points then follow exactly the same inverse bind and animation pose.
class Foot:
	var ankle: int
	var knee: int
	var hip: int
	var outline := PackedVector3Array()
	var up: Vector3
	var forward: Vector3
	var center: Vector3
	var shadow: MeshInstance3D
	var anchor := Vector3.INF

var feet: Array[Foot] = []
var model_y := 0.0
static var shadow_plane: PlaneMesh
static var diffuse_shadow: StandardMaterial3D
var body_shadow: MeshInstance3D

func _init(p: CharPuppet, shoes: MeshInstance3D) -> void:
	var surface := -1
	for i in shoes.mesh.get_surface_count():
		if shoes.mesh.surface_get_material(i).resource_name == "Outsole": surface = i; break
	assert(surface >= 0, "Therapist shoes require an Outsole surface")
	if surface < 0: return
	var arrays := shoes.mesh.surface_get_arrays(surface)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var stride := bones.size() / vertices.size()
	var bottom := INF
	for point in vertices: bottom = minf(bottom, point.y)
	for side in ["l", "r"]:
		var foot := Foot.new()
		var name := "foot_" + str(side)
		foot.ankle = p.skel.find_bone(name)
		foot.knee = p.skel.find_bone("calf_" + str(side))
		foot.hip = p.skel.find_bone("thigh_" + str(side))
		var points := PackedVector3Array()
		var bind := Transform3D.IDENTITY
		for i in vertices.size():
			var index := bones[i * stride]
			if vertices[i].y > bottom + .001 or shoes.skin.get_bind_name(index) != name: continue
			points.append(vertices[i])
			bind = shoes.skin.get_bind_pose(index)
		assert(not points.is_empty(), "No rigid sole vertices for " + name)
		if points.is_empty(): continue
		# Extreme points suffice on the convex, flat underside.
		for j in 12:
			var direction := Vector3(cos(TAU * j / 12.), 0., sin(TAU * j / 12.))
			var outer := points[0]
			for point in points:
				if point.dot(direction) > outer.dot(direction): outer = point
			foot.outline.append(bind * outer)
		var bounds := AABB(points[0], Vector3.ZERO)
		for point in points: bounds = bounds.expand(point)
		foot.center = bind * bounds.get_center()
		foot.up = (bind.basis * Vector3.UP).normalized()
		foot.forward = (bind.basis * Vector3.BACK).normalized()
		foot.shadow = _shadow(p)
		feet.append(foot)
	if feet.size() == 2:
		body_shadow = _shadow(p)
		if diffuse_shadow == null:
			diffuse_shadow = shadow_plane.material.duplicate()
			diffuse_shadow.albedo_color.a = .46
			diffuse_shadow.render_priority = -2
		body_shadow.material_override = diffuse_shadow
		body_shadow.scale = Vector3(3.15, 1., 1.65)

func _shadow(p: CharPuppet) -> MeshInstance3D:
	if shadow_plane == null:
		shadow_plane = PlaneMesh.new()
		shadow_plane.size = Vector2(.225, .39)
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0., .44, .83, 1.])
		gradient.colors = PackedColorArray([Color(.10,.07,.05,.49), Color(.10,.07,.05,.36),
			Color(.10,.07,.05,.05), Color(.10,.07,.05,0.)])
		var texture := GradientTexture2D.new()
		texture.width = 48; texture.height = 48; texture.gradient = gradient
		texture.fill = GradientTexture2D.FILL_RADIAL
		texture.fill_from = Vector2(.5,.5); texture.fill_to = Vector2(1.,.5)
		var material := StandardMaterial3D.new()
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_texture = texture
		shadow_plane.material = material
	var shadow := MeshInstance3D.new()
	shadow.mesh = shadow_plane
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.add_child(shadow)
	return shadow

func sole_y(p: CharPuppet, foot: Foot) -> float:
	var pose := p.skel.global_transform * p.skel.get_bone_global_pose(foot.ankle)
	var y := INF
	for point in foot.outline: y = minf(y, (pose * point).y)
	return y

func _level(p: CharPuppet, foot: Foot, weight: float) -> void:
	var basis := p.skel.get_bone_global_pose(foot.ankle).basis
	var normal := (basis * foot.up).normalized()
	var up := (p.skel.global_basis.inverse() * Vector3.UP).normalized()
	CharPuppet.rot_global(p.skel, foot.ankle, Quaternion.IDENTITY.slerp(Quaternion(normal, up), weight))

func _plant_step(p: CharPuppet, foot: Foot, walking: bool) -> void:
	var ankle := p.skel.global_transform * p.skel.get_bone_global_pose(foot.ankle)
	var flatness := (ankle.basis * foot.up).normalized().dot(Vector3.UP)
	var gap := sole_y(p, foot) - p.global_position.y
	if not walking or flatness < .91 or gap > .036:
		foot.anchor = Vector3.INF
		return
	var horizontal := Vector3(ankle.origin.x, 0., ankle.origin.z)
	if not foot.anchor.is_finite() or foot.anchor.distance_to(horizontal) > .13:
		foot.anchor = horizontal
		return
	# Lock the flat part of a stride and ease out during heel/toe roll.
	var weight := smoothstep(.91, .978, flatness) * (1.0 - smoothstep(.014, .036, gap))
	if weight < .01: return
	var goal := Vector3(foot.anchor.x, ankle.origin.y, foot.anchor.z)
	var forward := p.skel.global_basis.inverse() * p.global_basis.z
	p._solve_chain(foot.hip, foot.knee, foot.ankle, p.skel.to_local(goal), weight, forward)
	var new_ankle := p.skel.global_transform * p.skel.get_bone_global_pose(foot.ankle)
	var correction := (ankle.basis.orthonormalized() * new_ankle.basis.orthonormalized().inverse()).get_rotation_quaternion()
	var rig_basis := p.skel.global_basis.orthonormalized()
	CharPuppet.rot_global(p.skel, foot.ankle, (rig_basis.inverse() * Basis(correction) * rig_basis).get_rotation_quaternion())

func place(p: CharPuppet, animated: bool, dt: float) -> void:
	if feet.size() != 2: return
	var active := p.lie_k <= .001 and not p.cur.begins_with("Death")
	if not active:
		for foot in feet:
			foot.shadow.hide()
			foot.anchor = Vector3.INF
		body_shadow.hide()
		return
	if animated:
		var seated := smoothstep(.55, 1., p._seat_w)
		var stationary: bool = p.cur in ["Idle", "Idle_Loop", "Idle_Talking", "Sitting_Idle", "Sitting_Talking"]
		if stationary or seated > 0.:
			for foot in feet: _level(p, foot, 1. if stationary else seated)
		var floor_y := p.global_position.y
		var gap := minf(sole_y(p, feet[0]), sole_y(p, feet[1])) - floor_y
		# Preserve the airborne phase of a jog. In walking clips one foot
		# always bears weight. On a chair the cushion carries the torso.
		var ground := p.model.position.y - (minf(gap, 0.) if p.cur.begins_with("Jog") else gap)
		var hips := (p.hand_world("thigh_l").y + p.hand_world("thigh_r").y) * .5
		var cushion: float = p.model.position.y + floor_y + p._seat_h + .08 - hips
		p.model.position.y = lerpf(ground, cushion, seated)
		var walking: bool = p.cur.begins_with("Walk") and not p.seated and p.vel.length_squared() > .09 and dt < .085
		for foot in feet: _plant_step(p, foot, walking)
		if walking:
			p.model.position.y -= minf(sole_y(p, feet[0]), sole_y(p, feet[1])) - floor_y
		for foot in feet:
			if seated <= .01: continue
			var ankle := p.skel.to_global(p.skel.get_bone_global_pose(foot.ankle).origin)
			ankle.y += floor_y - sole_y(p, foot)
			var forward := p.skel.global_basis.inverse() * p.global_basis.z
			p._solve_chain(foot.hip, foot.knee, foot.ankle, p.skel.to_local(ankle), seated, forward)
			_level(p, foot, seated)
		model_y = p.model.position.y
	else:
		p.model.position.y = model_y
	for foot in feet:
		var pose := p.global_transform.affine_inverse() * p.skel.global_transform * p.skel.get_bone_global_pose(foot.ankle)
		var middle := pose * foot.center
		var direction := pose.basis * foot.forward
		var low := middle
		for point in foot.outline:
			var corner := pose * point
			if corner.y < low.y: low = corner
		# On heel strike or toe-off the shoe centre is in the air. Put
		# the small contact shadow under the part that still bears weight.
		var roll := smoothstep(.012, .070, middle.y - low.y)
		middle = middle.lerp(low, roll * .80)
		foot.shadow.position = Vector3(middle.x, .004, middle.z)
		foot.shadow.rotation.y = atan2(direction.x, direction.z)
		foot.shadow.scale = Vector3(.96, 1., 1. - .43 * roll) * (1. - .8 * smoothstep(.025, .14, low.y))
		foot.shadow.visible = low.y < .14
	body_shadow.visible = true
	var center := (feet[0].shadow.position + feet[1].shadow.position) * .5
	body_shadow.position = Vector3(center.x, .003, center.z - .065)
