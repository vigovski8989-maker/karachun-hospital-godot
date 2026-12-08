# Render catalog images using the construction rules and the game's room meshes.
# Run with a graphical Godot build and --script res://harness/preview_room_catalog.gd.
extends SceneTree

const OUTPUT := "res://assets/ui/rooms/"
const RESOLUTION := Vector2i(576, 296)
const FLOOR_TEXTURES := {
	"wood": "res://assets/tex/i46_wood.png",
	"tile": "res://assets/tex/i46_tile4.png",
	"vinyl": "res://assets/tex/i46_vinyl.png",
}

var studio: SubViewport
var cam: Camera3D
var room_model: Node3D
var ground: StandardMaterial3D
var sim := Sim.new()

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("A graphics renderer is required for room thumbnails.")
		quit(1)
		return
	sim.load_data()
	_setup_studio()
	var rooms := {}
	for level in sim.D.levels:
		for kind in level.rooms: rooms[kind] = true
	var selection := OS.get_cmdline_user_args()
	for kind in rooms:
		if not selection.is_empty() and kind not in selection: continue
		var room := _make_room(kind)
		if room.is_empty():
			printerr("No available footprint for ", kind)
			quit(1)
			return
		_stage_room(room)
		await process_frame
		await RenderingServer.frame_post_draw
		var image := studio.get_texture().get_image()
		var error := image.save_webp(OUTPUT + kind + ".webp", true, 0.9)
		if error != OK:
			printerr("Cannot save image for ", kind, " · ", error)
			quit(1)
			return
		print("ROOM_IMAGE ", kind, " ", image.get_size())
		room_model.queue_free()
		await process_frame
	print("ROOM_CATALOG_PREVIEW_OK ", rooms.size())
	quit()

func _make_room(kind: String) -> Dictionary:
	TycoonSystems.setup_sandbox(sim)
	var minimum: Array = sim.drm(kind).min
	var width := int(minimum[0]) + 2
	var height := int(minimum[1]) + 2
	var rows := [int(sim.S.h) - height - 1] if kind == "intake" else [4, 8, 12]
	for y in rows:
		for x in range(3, int(sim.S.w) - width - 1):
			var plan := {"type": kind, "x": x, "y": y, "w": width, "h": height, "side": 0}
			if sim.validRoom(plan) == null and sim.buildRoom(plan) == null:
				return sim.first_room(kind)
	return {}

func _setup_studio() -> void:
	studio = SubViewport.new()
	studio.size = RESOLUTION
	studio.world_3d = World3D.new()
	studio.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	studio.msaa_3d = Viewport.MSAA_4X
	root.add_child(studio)

	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("#e7f0f2")
	environment.environment.ambient_light_energy = 0.70
	studio.add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color("#fff1de")
	sun.light_energy = 1.16
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 35
	studio.add_child(sun)
	sun.rotation_degrees = Vector3(-58, -35, 0)

	ground = StandardMaterial3D.new()
	ground.roughness = 0.93
	var table := PlaneMesh.new()
	table.size = Vector2(250, 250)
	var ground_mesh := MeshInstance3D.new()
	ground_mesh.mesh = table
	ground_mesh.material_override = ground
	ground_mesh.position = Vector3(0, -.26, 0)
	studio.add_child(ground_mesh)
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	studio.add_child(cam)

func _stage_room(room: Dictionary) -> void:
	room_model = Node3D.new()
	studio.add_child(room_model)
	var tint := Color(sim.drm(room.type).color)
	ground.albedo_color = Color("#879a91").lerp(tint.darkened(0.25), 0.36)
	var center := Vector3(float(room.x) + room.w * 0.5, 0, float(room.y) + room.h * 0.5)
	var builder := WorldBuild.new()
	builder.sim = sim
	builder.root = room_model
	builder.dyn = Node3D.new()
	builder.live = Node3D.new()
	room_model.add_child(builder.dyn)
	room_model.add_child(builder.live)
	builder._walls_and_rooms(sim.S.rooms)
	builder._finish_layer()
	WorldBuild.poll_shadow_proxies(true)   # land the shadow proxies (built off the main thread in a window)
	_floor(builder, room, center)

	var focus := center + Vector3(0, 0.85, 0)
	var axis := Vector3(0.78, 1.16, 1.0).normalized()
	cam.position = focus + axis * 21
	cam.look_at(focus)
	var span := Rect2(Vector2.ZERO, Vector2.ZERO)
	for x in [room.x, room.x + room.w]:
		for y in [-0.25, WorldBuild.room_wall_height(room.type) + 0.12]:
			for z in [room.y, room.y + room.h]:
				var point := Vector3(x, y, z) - focus
				span = span.expand(Vector2(point.dot(cam.transform.basis.x), point.dot(cam.transform.basis.y)))
	cam.position += cam.transform.basis.x * span.get_center().x + cam.transform.basis.y * span.get_center().y
	cam.size = maxf(span.size.x, span.size.y * float(RESOLUTION.x) / RESOLUTION.y) * 1.08

func _floor(builder: WorldBuild, room: Dictionary, center: Vector3) -> void:
	var base := BoxMesh.new()
	base.size = Vector3(room.w, .24, room.h)
	var foundation := StandardMaterial3D.new()
	foundation.albedo_color = Color("#a8b2a3")
	Geo.mi(room_model, base, foundation, center - Vector3(0, .124, 0))
	var floor_material := WorldBuild.InteriorArt.floor_finish(room.type)
	var palette: Array = WorldBuild.FL46.get(room.type, ["vinyl", 0xd8ded3])
	if floor_material == null:
		floor_material = WorldBuild.vc_mat("catalog_" + palette[0], 0.83, 0.0, FLOOR_TEXTURES[palette[0]])
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var uv := PackedVector2Array()
	var normals := PackedVector3Array()
	for x in range(room.x, room.x + room.w):
		for y in range(room.y, room.y + room.h):
			for corner in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.ZERO, Vector2.ONE, Vector2.DOWN]:
				vertices.append(Vector3(x + corner.x, 0, y + corner.y))
				normals.append(Vector3.UP)
				uv.append(corner)
				colors.append(WorldBuild.hexc(palette[1]))
	builder._add_mesh(room_model, vertices, normals, colors, uv, floor_material)
