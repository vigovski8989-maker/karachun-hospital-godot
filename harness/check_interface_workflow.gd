extends "res://harness/check_expansion.gd"

func _run() -> void:
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.start_level(0, false)
	var hud := game.hud
	var sim := game.sim

	await _check_touch_room_catalog(game)

	hud.show_rooms("приемное")
	var cards := _visible_cards(hud)
	check(cards.size() == 1 and cards[0].disabled and _has_label(cards[0], "Откроется на уровне 3"),
		"search ignores the letter ё and shows the actual unlock level")
	var search: LineEdit
	for child in hud.panel_vb.get_children():
		if child is LineEdit: search = child
	if search:
		search.text = ""
		search.text_changed.emit("")
		var category := _button(hud.panel_vb, "Диагностика")
		if category: category.pressed.emit()
		cards = _visible_cards(hud)
		check(not cards.is_empty() and cards.all(func(card): return card.get_meta("category") == "Диагностика"),
			"category selection filters the illustrated cards")

	sim.S.money = 50000
	var plan := {"type": "gp", "x": 3, "y": 4, "w": 10, "h": 5, "side": 1}
	check(sim.buildRoom(plan) == null, "a therapy room with several posts is available")
	var room: Dictionary = sim.first_room("gp")
	game._events()
	game.view.sync(0.0)
	check(game.view._room_fx.has(room.id), "new construction starts an effect after the room is built")
	var visual_layers := game.view.wb.room_layers(int(room.id))
	check(not visual_layers.is_empty() and visual_layers[0].scale.y < .1, "construction reveals the room from floor level")
	game.view._room_fx[room.id].finish()
	check(visual_layers[0].scale.y == 1.0, "finishing the reveal restores the full room")
	var tier_cost := TycoonSystems.room_upgrade_cost(sim, room)
	var tier_balance: float = sim.S.money
	check(TycoonSystems.upgrade_room(sim, int(room.id)), "room improvements can be purchased")
	game._events()
	game.view.sync(0.0)
	var upgrade_fx = game.view._room_fx.get(room.id)
	check(upgrade_fx and upgrade_fx._upgrade and int(room.tier) == 1 and sim.S.money == tier_balance - tier_cost,
		"upgrading charges its price and starts the improvement effect")
	var slots: Array = sim.v25Group(room)
	check(slots.size() > 1, "the fixture has independent work stations")
	var worker := assign(sim, slots[0], "doctor")
	worker.state = "goto"
	var first: Dictionary = sim.spawnPatient()
	var second: Dictionary = sim.spawnPatient()
	for patient in [first, second]:
		patient.state = "queue"
		patient.need = "gp"
		patient.room = slots[1].id
	slots[1].queue = [first.id, second.id]
	hud.show_sel({"k": "room", "id": room.id})
	check(_has_label(hud.panel_vb, "идёт на рабочее место"), "the room card shows which station is still waiting for its doctor")
	var hire := _button(hud.panel_vb, "Нанять врача")
	check(hire != null, "the empty station has a hire shortcut")
	if hire:
		hire.pressed.emit()
		check(hud.panel_title.text == sim.D.staff.doctor.name, "the shortcut filters candidates by role")
		var candidate := _button(hud.panel_vb, "Нанять")
		if candidate: candidate.pressed.emit()
		check(slots[1].staff != null and slots[0].staff == worker.id and hud.panel_arg == room.id,
			"the chosen candidate takes the vacant station and the room card reopens")
	var stage := hud._patient_stage(second, slots[1])
	check("место 2 в очереди" in stage.title and sim.drm("gp").name in stage.detail, "patient stage shows the actual destination and position")
	hud.show_sel({"k": "pat", "id": second.id})
	await process_frame
	hud.panel_fold.pressed.emit()
	await process_frame
	check(hud.panel.visible and not hud.panel_scroll.visible and hud.panel_arg == second.id,
		"collapsing the card retains the selected patient")
	hud.panel_fold.pressed.emit()
	check(hud.panel_scroll.visible and hud.panel_arg == second.id, "the same card can be reopened")

	hud.reset_msgs()
	sim.S.day = Sim.MONTH_DAYS - 3
	sim.S.money = -100
	sim.msg("📆 Скоро выплаты.", true, "payroll")
	hud._msgs()
	var notice := hud._active_notice()
	check(notice != null and notice.action_button != null, "a payroll notice includes the calculation shortcut")
	if notice and notice.action_button: notice.action_button.pressed.emit()
	check(hud.panel_kind == "payroll", "the notice takes the player directly to the cost breakdown")
	hud.show_attention()
	check(_has_label(hud.panel_vb, "Не хватает на выплаты"), "dismissal does not clear an unresolved financial issue")
	sim.S.money = 50000
	hud.show_attention()
	check(not _has_label(hud.panel_vb, "Не хватает на выплаты"), "replenishing funds resolves the issue")

	game.set_interface_scale(110)
	check(is_equal_approx(hud.scale.x, 1.1) and game._settings().get("interface_scale") == 110,
		"the new interface size takes effect and is saved")
	game.start_room("gp")
	game.ghost.x = -1
	game._sync_ghost()
	hud.tick(.2)
	check(hud.ghost_ok.disabled and "Нельзя построить" in hud.ghost_hint.text,
		"an invalid placement shows its reason and disables the construction button")
	game.ghost_cancel()

	LevelMissions.enable(sim)
	build(sim, "reception")
	build(sim, "pharmacy")
	sim.S.cured = 2
	LevelMissions.tick(sim)
	var guides: Array = LevelMissions.state(sim).get("room_guides", [])
	check(guides == ["lab", "ward"], "mission completion queues each newly unlocked room once")
	if guides.size() == 2:
		var decoded := SaveStore.decode(sim.save_json(), sim.D)
		check(decoded.get("missions_v1", {}).get("room_guides", []) == guides, "unread department guides survive a save")
		game.set_speed(2)
		hud.try_room_guide()
		check(hud.modal_bg.visible and sim.speed == 1 and _has_label(hud.modal_vb, sim.drm("lab").name),
			"the department guide keeps the hospital moving at reading speed")
		var image := hud.modal_vb.find_children("*", "TextureRect", true, false)
		check(not image.is_empty() and image[0].stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED, "guide images are never cropped")
		var forward := _button(hud.modal_vb, "Следующее отделение")
		if forward: forward.pressed.emit()
		check(_has_label(hud.modal_vb, sim.drm("ward").name) and sim.speed == 1, "the next new room has its own guide")
		hud.close_modal()
		hud.try_room_guide()
		check(not hud.modal_bg.visible and sim.speed == 2, "the overview resumes the selected speed and stays closed")

	game.start_level(2, false)
	sim.S.money = 50000
	var intake := build(sim, "intake")
	build(sim, "trauma")
	hud.reset_msgs()
	Sim.Expansion.book_ambulance(sim)
	hud._msgs()
	notice = hud._active_notice()
	check(notice and notice.action_button and notice.action_button.text == "К приёмному",
		"the arrival notice generated by the simulation offers the admissions shortcut")
	if notice and notice.action_button: notice.action_button.pressed.emit()
	check(hud.panel_kind == "sel_room" and hud.panel_arg == intake.id, "the arrival notice opens the correct admissions room")
	game.queue_free()
	await process_frame
	print("INTERFACE_WORKFLOW_CHECK: ", "OK" if failures == 0 else "%d failures" % failures)
	quit(0 if failures == 0 else 1)

func _check_touch_room_catalog(game: GameMain) -> void:
	var was_emulating := Input.emulate_touch_from_mouse
	var was_emulating_mouse := Input.emulate_mouse_from_touch
	Input.emulate_touch_from_mouse = true
	Input.emulate_mouse_from_touch = true
	var hud := game.hud
	hud.show_rooms()
	for frame in 5: await process_frame
	var card: Button = _visible_cards(hud)[0]
	var scroll := hud.panel_scroll
	var hit := card.get_global_rect().intersection(scroll.get_global_rect())
	var start := hit.get_center()
	var movement := Vector2(0, -minf(55.0, hit.size.y * .28))
	_send_touch(start, true)
	var swipe := InputEventScreenDrag.new()
	swipe.position = root.get_final_transform() * (start + movement)
	swipe.relative = root.get_final_transform().basis_xform(movement)
	Input.parse_input_event(swipe)
	Input.flush_buffered_events()
	_send_touch(start + movement, false)
	check(scroll.scroll_vertical > 0 and hud.panel_kind == "rooms" and game.ghost == null,
		"an Android-style swipe starting on a room card scrolls the catalog without selecting it")

	hud.show_rooms()
	scroll.scroll_vertical = 0
	for frame in 4: await process_frame
	card = _visible_cards(hud)[0]
	start = card.get_global_rect().intersection(scroll.get_global_rect()).get_center()
	_send_touch(start, true)
	_send_touch(start, false)
	check(game.ghost != null and game.ghost.type == "reception" and hud.panel_kind != "rooms",
		"a tap in the same card starts placing that room")
	game.ghost_cancel()
	Input.emulate_touch_from_mouse = was_emulating
	Input.emulate_mouse_from_touch = was_emulating_mouse

func _send_touch(at: Vector2, down: bool) -> void:
	var touch := InputEventScreenTouch.new()
	touch.position = root.get_final_transform() * at
	touch.pressed = down
	Input.parse_input_event(touch)
	Input.flush_buffered_events()

func _visible_cards(hud: Hud) -> Array:
	for child in hud.panel_vb.get_children():
		if child is GridContainer: return child.get_children().filter(func(card): return card.visible)
	return []

func _has_label(node: Node, text: String) -> bool:
	if node is Label and text in node.text: return true
	return node.get_children().any(func(child): return _has_label(child, text))

func _button(node: Node, text: String) -> Button:
	if node is Button and node.text == text: return node
	for child in node.get_children():
		var button := _button(child, text)
		if button: return button
	return null
