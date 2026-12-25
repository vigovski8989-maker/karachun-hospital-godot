# Studio portrait renderer for all 36 staff characters (6 roles x 6 variants) and the guests of honour in their own clothes:
# saves crisp WebP portraits to res://assets/ui/staff/{role}-{0..5}.webp and guest_{role}-{variant}.webp;
# with a folder as an argument also sheets to check.
# Needs a window: godot --path . -s res://build_tools/render_staff_portraits.gd [-- <folder>]
extends SceneTree

const Faces = preload("res://scripts/view/staff_faces.gd")
const ROLES := ["doctor", "nurse", "receptionist", "dispatcher", "handyman", "orderly"]

const BG_TINTS := {
	"doctor": Color("#cfe0e5"),
	"nurse": Color("#cde3dc"),
	"receptionist": Color("#dfd7e3"),
	"dispatcher": Color("#cbd9e6"),
	"handyman": Color("#dedbd0"),
	"orderly": Color("#cce0d8"),
}

func _initialize() -> void:
	_render.call_deferred()

func _render() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(440, 500)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	root.add_child(vp)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#d2dfe2")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#fff8f0")
	env.ambient_light_energy = 0.62
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)

	var key := DirectionalLight3D.new()
	key.light_color = Color("#fff4e4")
	key.light_energy = 1.05
	key.shadow_enabled = true
	key.rotation_degrees = Vector3(-22, 28, 0)
	vp.add_child(key)

	var fill := DirectionalLight3D.new()
	fill.light_color = Color("#d8e8f8")
	fill.light_energy = 0.46
	fill.rotation_degrees = Vector3(-10, -142, 0)
	vp.add_child(fill)

	var rim := DirectionalLight3D.new()
	rim.light_color = Color("#fff9ee")
	rim.light_energy = 0.32
	rim.rotation_degrees = Vector3(-28, 165, 0)
	vp.add_child(rim)

	var cam := Camera3D.new()
	cam.fov = 27.2
	vp.add_child(cam)

	var out_dir := ProjectSettings.globalize_path(Faces.PORTRAIT_DIR)
	DirAccess.make_dir_recursive_absolute(out_dir)

	var cell_w := 220
	var cell_h := 250
	var gap := 8
	var shots: Array = []   # role, variant, is it a guest
	for role in ROLES:
		for variant in StaffProfiles.PORTRAIT_VARIANTS: shots.append([role, variant, false])
	for persona in VipVisits.PERSONAS.values():
		for person in persona.people: shots.append([persona.role, person[1], true])
	var rows := ceili(shots.size() / 6.0)
	var sheet := Image.create(6 * cell_w + 7 * gap, rows * cell_h + (rows + 1) * gap, false, Image.FORMAT_RGBA8)
	sheet.fill(Color("#f4f6f5"))

	var yaw_angles := [-0.11, 0.10, -0.07, 0.08, -0.10, 0.09]

	for shot_i in shots.size():
		var role: String = shots[shot_i][0]
		var variant: int = shots[shot_i][1]
		var guest: bool = shots[shot_i][2]
		env.background_color = BG_TINTS.get(role, Color("#d2dfe2"))
		var p := CharPuppet.new()
		p.is_staff = true
		p.kind = "receptionist" if role == "dispatcher" else role
		vp.add_child(p)
		var h_sc := Faces.height_scale(role, variant)
		p.setup("res://assets/chars/%s.glb" % Faces.model_for(role, variant), null, h_sc)
		Faces.apply(p, role, variant)
		if guest: Faces.dress_guest(p, role, variant)
		p.rotation.y = yaw_angles[variant]
		p.play("Idle_Loop", 1.0, 0.0)
		p.ap.advance(0.18 + variant * 0.11)
		p._narrow_legs()
		if p.carried_chart:
			p.carried_chart.visible = false
		if p.carried_tray:
			p.carried_tray.visible = false

		await process_frame
		var head_y := p.head_world().y
		var focus_y := lerpf(1.58, head_y - 0.005, 0.76)
		cam.look_at_from_position(Vector3(0.0, focus_y + 0.040, 1.72), Vector3(0.0, focus_y - 0.020, 0.0), Vector3.UP)

		for f in 3:
			await process_frame

		var img := vp.get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		img.resize(cell_w, cell_h, Image.INTERPOLATE_LANCZOS)
		var webp_path := out_dir.path_join("%s%s-%d.webp" % ["guest_" if guest else "", role, variant])
		img.save_webp(webp_path, true, 0.92)

		var dst_pos := Vector2i(gap + shot_i % 6 * (cell_w + gap), gap + shot_i / 6 * (cell_h + gap))
		sheet.blit_rect(img, Rect2i(0, 0, cell_w, cell_h), dst_pos)

		p.free()

	if OS.get_cmdline_user_args().is_empty():
		quit(0)
		return
	var sheet_out := OS.get_cmdline_user_args()[0].path_join("staff_faces_sheet.png")
	sheet.save_png(sheet_out)
	print("SAVED_SHEET ", sheet_out)

	# Full-body lineup of all 6 Doctors + all 6 Nurses to verify body shapes & heights!
	vp.size = Vector2i(1920, 1080)
	env.background_color = Color("#dbe4e7")
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 4.55
	cam.look_at_from_position(Vector3(0.0, 1.02, 6.0), Vector3(0.0, 1.02, 0.0), Vector3.UP)

	var lineup_roles := ["doctor", "nurse"]
	var spawned: Array[Node] = []
	for row_i in lineup_roles.size():
		var lrole: String = lineup_roles[row_i]
		for v in 6:
			var p2 := CharPuppet.new()
			p2.is_staff = true
			p2.kind = lrole
			vp.add_child(p2)
			var sc2 := Faces.height_scale(lrole, v)
			p2.setup("res://assets/chars/%s.glb" % Faces.model_for(lrole, v), null, sc2)
			Faces.apply(p2, lrole, v)
			p2.position = Vector3((v - 2.5) * 0.92, (0.5 - row_i) * 2.15 - 0.98, -row_i * 0.4)
			p2.rotation.y = 0.08 if v % 2 == 0 else -0.08
			p2.play("Idle_Loop", 1.0, 0.0)
			p2.ap.advance(0.2 * v)
			p2._narrow_legs()
			spawned.append(p2)

	for f in 4:
		await process_frame
	var body_out := OS.get_cmdline_user_args()[0].path_join("staff_fullbody_lineup.png")
	vp.get_texture().get_image().save_png(body_out)
	print("SAVED_LINEUP ", body_out)
	for s in spawned:
		s.free()
	quit(0)
