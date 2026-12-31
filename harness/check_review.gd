# godot --headless --path . -s res://harness/check_review.gd
extends SceneTree

const SaveStore = preload("res://scripts/save_store.gd")

class ReviewGame extends GameMain:
	var test_prefix := "user://review_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var test_settings := {}

	func slot_path(lv: int) -> String: return "%s_L%d.json" % [test_prefix, lv]
	func _settings() -> Dictionary: return test_settings.duplicate()
	func _write_settings(st: Dictionary) -> void: test_settings = st.duplicate()

var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game := ReviewGame.new()
	root.add_child(game)
	game.set_process(false)
	game.snd_node.on = false
	_check_saves(game)
	_check_clock(game)
	_check_benches(game.sim)
	_check_hud(game)
	for lv in [0, 11]:
		for seed_value in [71, 51690]:
			_check_finish_after_save(lv, seed_value)
	_check_backdrop_not_saved()
	_check_back_button(game)
	_check_restart_confirm(game)
	_check_sandbox_slot()
	game._delete_save(0)
	game.queue_free()
	await process_frame
	print("REVIEW_CHECK: ", "OK" if failures == 0 else "%d errors" % failures)
	quit(0 if failures == 0 else 1)

func _check(condition: bool, description: String) -> void:
	if condition: return
	failures += 1
	printerr("FAIL: ", description)

func _check_saves(game: ReviewGame) -> void:
	game.sim.S.money = 54000
	game.save_game(true)
	var path := game.slot_path(0)
	var original := FileAccess.get_file_as_string(path)
	_check(not original.is_empty(), "save slot can be created")
	var bad: Dictionary = game.sim.S.duplicate(true)
	bad.money = 1
	bad.rooms = [{}]
	_check(not game.import_text(JSON.stringify(bad)), "incomplete nested room is rejected")
	bad.rooms = []
	bad.pats = [{"dis": "unknown"}]
	_check(not game.import_text(JSON.stringify({"S": bad, "v": 1})), "incomplete nested patient is rejected")
	_check(game.sim.S.money == 54000 and FileAccess.get_file_as_string(path) == original, "rejected import preserves game and slot")
	var legacy: Dictionary = game.sim.S.duplicate(true)
	legacy.erase("cands")
	legacy.money = 55000
	_check(game.import_text(JSON.stringify(legacy)) and game.sim.S.money == 55000, "older bare states are imported")
	_check(FileAccess.get_file_as_string(path + ".bak") == original, "backup contains the prior valid slot")
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file:
		file.store_string("broken")
		file.close()
	_check(game.load_game(0) and game.sim.S.money == 54000, "loading recovers the last valid backup")
	game.save_game(true)
	_check(FileAccess.get_file_as_string(path + ".bak") == original, "saving after recovery keeps the valid backup")

# With no save for the last level in this slot, the fresh level 1 behind the level picker is not a game:
# neither autosave nor a pause save may write it over the real level-1 save (and then over its .bak).
func _check_backdrop_not_saved() -> void:
	var game := ReviewGame.new()
	game.test_settings = {"last": 2}
	var path := game.slot_path(0)
	var real := Sim.new()
	real.load_data()
	real.newGame(0)
	real.S.money = 77777
	var saved := real.save_json()
	SaveStore.replace_text(path, saved)
	root.add_child(game)
	game.set_process(false)
	game.snd_node.on = false
	_check(not game.in_game and game.hud.modal_bg.visible, "without a save for the last level the picker opens over a backdrop")
	_check(not game.go_back() and game.hud.modal_bg.visible, "Back on the picker with no game behind it is left to the app (quit)")
	game.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	game.autosave_t = 61.0
	game._process(0.016)
	_check(FileAccess.get_file_as_string(path) == saved and not FileAccess.file_exists(path + ".bak"),
		"the backdrop never overwrites the level-1 save")
	# Leaving the picker sideways (medals panel) must lead back to it, not into an unsaved level 1.
	var medals: Array = game.hud.modal_vb.find_children("*", "Button", true, false).filter(
		func(b): return b.text.begins_with("Медали "))
	_check(not medals.is_empty(), "button found: Медали")
	if not medals.is_empty(): medals[0].pressed.emit()
	game.set_speed(1)
	_check(game.sim.speed == 0, "game time stays stopped on the backdrop")
	game.hud.close_panel()
	game._process(0.016)
	_check(game.hud.modal_bg.visible and not game.in_game, "closing a panel over the backdrop brings the level picker back")
	_check(game.load_game(0) and game.sim.S.money == 77777 and game.in_game, "the level-1 save still loads and resumes")
	game._delete_save(0)
	game.start_level(1, false)
	_check(game.in_game and game.sim.S.lv == 1, "starting a level from the picker makes it a saved game")
	game._delete_save(1)
	game.queue_free()

# Esc / Android "Back" closes the topmost thing and opens the menu in play; with a game behind it never quits.
func _check_back_button(game: ReviewGame) -> void:
	game.start_level(0, false)
	game.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	_check(game.hud.panel.visible and game.hud.panel_kind == "menu", "Back during play opens the menu")
	game.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	_check(not game.hud.panel.visible and not game.hud.modal_bg.visible, "Back closes the menu")
	game.show_levels()
	game.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	_check(not game.hud.modal_bg.visible and game.in_game and game.sim.speed == 1, "Back on the level map returns to the game")

# "Заново" on a level with a save asks first; "Отмена" keeps the save, confirming keeps it in .bak.
func _check_restart_confirm(game: ReviewGame) -> void:
	game.start_level(0, false)
	game.sim.S.money = 4321
	game.save_game(true)
	var path := game.slot_path(0)
	var saved := FileAccess.get_file_as_string(path)
	game.show_levels()
	_press_in_row(game.hud.modal_vb, "01 ", "Заново")
	_check(_has_text(game.hud.modal_vb, "Начать уровень заново?"), "restarting a saved level asks for confirmation")
	_press(game.hud.modal_vb, "Отмена")
	_check(_has_text(game.hud.modal_vb, "Карта Карачуна") and game.sim.S.money == 4321 and FileAccess.get_file_as_string(path) == saved,
		"cancelling keeps the level map, the game and its save")
	_press_in_row(game.hud.modal_vb, "01 ", "Заново")
	_press(game.hud.modal_vb, "Начать заново")
	game.save_game(true)
	var backup := SaveStore.decode(FileAccess.get_file_as_string(path + ".bak"), game.sim.D)
	_check(game.in_game and game.sim.S.money != 4321 and backup.get("money") == 4321, "confirmed restart starts over and keeps the old run in .bak")

# The sandbox (built on the level-12 map) has its own save file; old sandbox saves leave the level-12 slot.
func _check_sandbox_slot() -> void:
	var game := ReviewGame.new()
	root.add_child(game)
	game.set_process(false)
	game.snd_node.on = false
	var dir: String = game.test_prefix + "_store/"
	game._set_storage_dir(dir)
	var lv: int = game.sim.D.levels.size() - 1
	var sandbox := Sim.new()
	sandbox.load_data()
	TycoonSystems.setup_sandbox(sandbox)
	sandbox.S.money = 123456
	var campaign := Sim.new()
	campaign.load_data()
	campaign.newGame(lv)
	campaign.S.money = 654321
	var legacy := game.slot_path_for(lv, 0)
	SaveStore.replace_text(legacy, sandbox.save_json(), campaign.save_json())
	game._migrate_sandbox_saves()
	var moved := SaveStore.decode(FileAccess.get_file_as_string(game.sandbox_path_for(0)), game.sim.D)
	var left := SaveStore.decode(FileAccess.get_file_as_string(legacy), game.sim.D)
	_check(moved.get("money") == 123456 and left.get("money") == 654321 and not left.get("sandbox", false),
		"an old sandbox save moves out of the level-12 slot and the level-12 campaign comes back from .bak")
	_check(game.load_sandbox() and game.sim.S.money == 123456 and game.in_game, "the moved sandbox loads")
	game.sim.S.money = 111111
	game.save_game(true)
	_check(SaveStore.decode(FileAccess.get_file_as_string(legacy), game.sim.D).get("money") == 654321
		and SaveStore.decode(FileAccess.get_file_as_string(game.sandbox_path_for(0)), game.sim.D).get("money") == 111111,
		"saving the sandbox no longer touches the level-12 save")
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir + name)
	DirAccess.remove_absolute(dir)
	game.queue_free()

func _press_in_row(node: Node, row_prefix: String, title: String) -> void:
	for label in node.find_children("*", "Label", true, false):
		if not label.text.begins_with(row_prefix): continue
		var holder: Node = label.get_parent()
		while holder != null and holder != node:
			for button in holder.find_children("*", "Button", true, false):
				if button.text == title:
					button.pressed.emit()
					return
			holder = holder.get_parent()
	_check(false, "button found in row %s: %s" % [row_prefix, title])

func _check_clock(game: ReviewGame) -> void:
	game.start_level(0)
	_check(game.hud.modal_bg.visible and game.sim.speed == 0, "intro opens with game time paused")
	var texts := game.hud.modal_vb.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	_check(texts.any(func(t: String) -> bool: return game.hud.goal_line(game.sim.L().goals) in t), "the intro names the goal of the level")
	for level: Dictionary in game.sim.D.levels:
		var line: String = game.hud.goal_line(level.goals)
		_check("Цель" not in level.intro and str(int(level.goals.cured)) in line and (not level.goals.get("value") or "стоимость" in line),
			"level %d: the goal is written once, from its numbers" % int(level.id))
	for i in 200: game.sim.step(.05)
	_check(game.sim.S.t == 0 and game.sim.S.pats.is_empty(), "no patients arrive during the intro")
	_press(game.hud.modal_vb, "OK")
	_check(game.sim.speed == 1 and not game.hud.modal_bg.visible, "accepting the intro starts the level")
	game.sim.S.rep = 0
	game.sim.step(.05)
	game._events()
	_check(game.sim.S.lost and game.hud.modal_bg.visible, "the level shows the loss window")
	_press(game.hud.modal_vb, "К выбору уровня")
	_press(game.hud.modal_vb, "Закрыть")
	var before: float = game.sim.S.t
	game.set_speed(4)
	game.sim.step(.05)
	_check(game.sim.S.t == before and game.sim.speed == 0 and game.hud.modal_bg.visible, "closing the level screen returns to the paused loss window")

func _check_benches(sim: Sim) -> void:
	for dir in 4:
		sim.newGame(0)
		var item = sim.placeItem("bench", 18, 16, dir)
		_check(item != null, "test bench is placed for rotation %d" % dir)
		var front: Vector2i = [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP][dir]
		var lengthwise := Vector2i.DOWN if front.x != 0 else Vector2i.RIGHT
		var origin := Vector2i(18, 16)
		var reserved := sim._rec_reserved({})
		_check(reserved.get(origin + front) == 2 and reserved.get(origin + lengthwise + front) == 2,
			"queue avoids both front cells for rotation %d" % dir)

func _check_hud(game: ReviewGame) -> void:
	game.start_level(0, false)
	var sim := game.sim
	var auto := AutoPlayer.new(sim)
	_check(auto.tryBuild("reception"), "overview test reception is built")
	var room: Dictionary = sim.first_room("reception")
	_check(game.hud._room_status(room) == "нет сотрудника", "overview shows missing staff")
	game.hud.show_room_overview()
	_press(game.hud.panel_vb, "К кабинету")
	_check(is_equal_approx(game.cam.focus.x, room.x + room.w * .5) and not game.hud.panel.visible, "overview button focuses the room")
	var visitor: Dictionary = sim.spawnPatient()
	visitor.room = room.id
	visitor.need = room.type
	visitor.state = "queue"
	room.queue = [visitor.id]
	game.hud._tick_queue_markers(.5)
	var marker := game.hud._queue_buttons[0]
	_check(marker.visible and "нет сотрудника" in marker.tooltip_text and marker.text == "Ждут 1",
		"a compact queue marker keeps the full reason in its details")
	if marker.visible:
		marker.pressed.emit()
		_check(game.hud.panel_kind == "sel_room" and game.hud.panel_arg == room.id,
			"clicking the queue marker focuses and opens its room")
		game.hud.close_panel()
	_check(auto.tryBuild("pump"), "queue status test has a machine room")
	var machine: Dictionary = sim.first_room("pump")
	machine.cond = 20
	_check(game.hud._room_status(machine) == "аппарат сломан", "low machine condition explains the hold")
	sim.msg("Важное уведомление", true)
	sim.msg("Обычное событие")
	game.hud._msgs()
	var notice := game.hud._active_notice()
	_check(notice and notice.notice_text == "Важное уведомление" and notice.urgent, "one important notice is shown")
	game.hud.show_journal()
	_check(_has_text(game.hud.panel_vb, "Обычное событие"), "ordinary notices remain in the journal")
	if notice: notice.close_button.pressed.emit()
	_check(game.hud._active_notice() == null, "dismissing a notice removes it")
	sim.msg("Обычное уведомление")
	game.hud._msgs()
	notice = game.hud._active_notice()
	game.hud.show_info("Пауза", "Тест диалога.")
	game.hud._msgs(12.0)
	_check(notice and notice.time_left == notice.duration, "modal dialogs pause notification timing")
	game.hud.close_modal()
	game.hud._msgs(12.0)
	_check(game.hud._active_notice() == null, "notifications expire once visible")

func _check_finish_after_save(lv: int, seed_value: int) -> void:
	var sim := Sim.new()
	sim.load_data()
	sim.rng.seed = seed_value
	sim.newGame(lv)
	var auto := AutoPlayer.new(sim)
	if not auto.tryBuild("ward"):
		_check(false, "test ward built on level %d" % (lv + 1))
		return
	var r: Dictionary = sim.first_room("ward")
	var nurse: Dictionary = sim.hire("nurse", 0)
	var staff_spot := sim.spotStaff(r)
	nurse.x = staff_spot.x; nurse.y = staff_spot.y
	nurse.room = r.id; nurse.state = "work"; nurse.skill = 100
	r.staff = nurse.id
	var patient: Dictionary = sim.spawnPatient()
	patient.dis = "pocketwinter"; patient.need = "ward"; patient.cert = 1.0; patient.known = true
	patient.state = "treat"; patient.room = r.id; patient.t = .5; patient.tT = sim.r_dur(patient)
	sim.takeSeat(patient, sim.spotPatient(r))
	patient.vs.ph = "sat"
	r.busy = patient.id; r.queue = [patient.id]
	var goals: Dictionary = sim.L().goals
	sim.S.cured = int(goals.cured) - 1
	sim.S.money = maxf(goals.money, goals.get("value", 0)) + 1000
	sim.S.rep = goals.rep
	var state := SaveStore.decode(sim.save_json(), sim.D)
	var label := "level %d / seed %d" % [lv + 1, seed_value]
	if state.is_empty():
		_check(false, "live ward save decodes on " + label)
		return
	var loaded := Sim.new()
	loaded.load_data()
	loaded.rng.seed = seed_value
	loaded.load_state(state)
	var restored: Dictionary = loaded.pat_by_id(patient.id)
	_check(restored.state == "treat" and restored.t == .5 and restored.vs.ph == "sat" and loaded.room_by_id(r.id).busy == patient.id,
		"treatment pose, remaining timer and room occupancy survive on " + label)
	for i in 160:
		loaded.step(.05)
		if loaded.S.won: break
	var fee: float = sim.D.dis.pocketwinter.fee
	_check(loaded.S.won and loaded.S.cured == goals.cured and loaded.S.money == sim.S.money + fee - roundf(fee * .065),
		"resumed treatment reaches the win state and pays once on " + label)

func _press(node: Node, title: String) -> void:
	for button in node.find_children("*", "Button", true, false):
		if button.text != title: continue
		button.pressed.emit()
		return
	_check(false, "button found: " + title)

func _has_text(node: Node, title: String) -> bool:
	return node.find_children("*", "Label", true, false).any(func(l): return l.text == title)
