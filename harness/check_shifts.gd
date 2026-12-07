# godot --headless --path . -s res://harness/check_shifts.gd
extends SceneTree

var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_test_contracts()
	_test_game()
	await process_frame
	print("SHIFT_CHECK: ", "OK" if failures == 0 else "%d errors" % failures)
	quit(0 if failures == 0 else 1)

func _check(condition: bool, description: String) -> void:
	if condition: return
	failures += 1
	printerr("FAIL: ", description)

func _test_contracts() -> void:
	var sim := Sim.new()
	sim.load_data()
	sim.newGame(0)
	var money: float = sim.S.money
	_day(sim, 1)
	_check(Sim.ShiftContracts.active_info(sim.S).is_empty(), "no quest before day 3 in the calendar")
	_day(sim, 2)
	var comfort := Sim.ShiftContracts.active_info(sim.S)
	_check(comfort.get("days_left") == 12 and comfort.get("progress") == 0, "comfort quest starts with a deadline")
	sim.S.items = [{"type": "bench"}, {"type": "bin"}]
	_day(sim, 3)
	_check(sim.S.money == money + 200, "both corridor items earn a single grant")
	sim.checkEnd()
	_check(sim.S.money == money + 200, "subsequent ticks do not repeat a grant")

	sim.S.items.clear()
	sim.S.cured = 11
	_day(sim, 8)
	sim.S.cured += 2
	sim.checkEnd()
	var roundtrip: Dictionary = JSON.parse_string(sim.save_json())
	var loaded := Sim.new()
	loaded.load_data()
	loaded.load_state(roundtrip.S)
	_check(Sim.ShiftContracts.active_info(loaded.S).get("progress") == 2, "active contract progress survives save/load")
	_check(Sim.ShiftContracts.history(loaded.S).size() == 1, "contract history survives save/load")
	var treated := Sim.new()
	treated.load_data()
	treated.load_state(roundtrip.S.duplicate(true))
	treated.S.cured += 3
	treated.checkEnd()
	_check(treated.S.money == money + 550, "only new treatments count and completing the target earns a grant")
	_day(loaded, 26)
	_check(loaded.S.money == money + 200 and loaded.S.rep == sim.S.rep, "expiry has no penalty")
	_day(loaded, 27)
	_check(Sim.ShiftContracts.active_info(loaded.S).get("target") == 3, "sanitation is offered after expiry")
	loaded.S.staff.append({"type": "handyman"})
	loaded.checkEnd()
	_day(loaded, 28)
	_check(Sim.ShiftContracts.active_info(loaded.S).get("progress") == 1, "sanitation counts one day at a time")
	loaded.S.rooms.append({"type": "toilet", "dirty": true})
	loaded.checkEnd()
	_check(Sim.ShiftContracts.active_info(loaded.S).get("progress") == 0, "a dirty toilet resets the sanitation streak")
	loaded.S.rooms.clear()
	loaded.checkEnd()
	_day(loaded, 29)
	_day(loaded, 30)
	_day(loaded, 31)
	_check(loaded.S.money == money + 450, "three clean days earn the sanitation grant")
	_check(Sim.ShiftContracts.history(loaded.S).size() == 3, "finished and expired contracts are recorded")
	loaded.newGame(1)
	_check(Sim.ShiftContracts.history(loaded.S).is_empty(), "starting another level resets contract history")

func _day(sim: Sim, day: int) -> void:
	sim.S.day = day
	sim.S.t = day * Sim.DAY
	sim.checkEnd()

func _test_game() -> void:
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.sim.newGame(0)
	var previous := game.sim.S
	_check(not game._load_text('{"S":{}}') and is_same(game.sim.S, previous), "incomplete save is rejected without replacing the session")
	_check(game._load_text(game.sim.save_json()), "a v1 save without contracts still loads")
	game.hud.close_modal()
	game.hud.reset_msgs()
	for i in 205: game.sim.msg("Message %d" % i)
	game.hud._msgs()
	game.sim.msg("Message after history cap")
	game.hud._msgs(6.0)
	var latest := game.hud._active_notice()
	_check(latest and latest.notice_text == "Message after history cap", "HUD still displays new messages once the history is full")
	_day(game.sim, 2)
	game.hud._hud()
	_check(game.hud.contract_button.visible and game.hud.contract_button.text.contains("0/2"), "HUD surfaces an active contract")
	game.hud.contract_button.pressed.emit()
	_check(game.hud.panel_kind == "goals", "contract shortcut opens the goals panel")
	game.queue_free()
