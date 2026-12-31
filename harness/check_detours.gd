# Advice about long ways round the rooms: given when rooms or furniture close the short way, silent when passages are
# left, never in the way of building, and without any effect on the game.
#   godot --headless --path . -s res://harness/check_detours.gd
extends SceneTree

const Detours = preload("res://scripts/view/detours.gd")
const LAST := {"type": "gp", "x": 34, "y": 28, "w": 6, "h": 5, "side": 0}      # closes the front row of level 5 but for its end
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	_same_as_the_walk(game)
	_wall_to_wall(game)
	_with_passage(game)
	_far_door(game)
	_furniture(game)
	_after_loading(game)
	game.queue_free()
	await process_frame
	print("DETOURS_CHECK: ", "OK" if failures == 0 else "%d errors" % failures)
	quit(0 if failures == 0 else 1)

func _check(condition: bool, description: String) -> void:
	if condition: return
	failures += 1
	printerr("FAIL: ", description)

# level 5: a pharmacy at the back and a front row of rooms at the given columns
func _hospital(game: GameMain, columns: Array) -> Sim:
	game.start_level(4, false)
	game.set_speed(0)
	var sim: Sim = game.sim
	sim.S.money = 1000000
	var plans: Array = [{"type": "pharmacy", "x": 11, "y": 20, "w": 6, "h": 5, "side": 0}]
	for x in columns: plans.append({"type": "gp", "x": x, "y": 28, "w": 6, "h": 5, "side": 0})
	for plan in plans: _check(sim.buildRoom(plan) == null, "a %s is built at %d" % [plan.type, plan.x])
	return sim

func _door(plan: Dictionary) -> Vector2i:
	return Vector2i(int(plan.x) + int(plan.w) / 2, int(plan.y) + int(plan.h) - 1)

func _way(sim: Sim, room: Dictionary) -> int:
	var out: Dictionary = sim.doorOut(room)
	var way = sim.path(sim.S.ent.x, sim.S.ent.y, out.x, out.y)
	return way.size() if way != null else -1

func _same_as_the_walk(game: GameMain) -> void:
	var sim := _hospital(game, [10, 16, 22, 28, 34])
	_check(sim.S.lots.any(func(lot): return not lot.own), "there are plots not bought yet")
	_check(sim.placeItem("plant", 41, 30, 1) != null, "a plant leaves one tile of the way free")
	var steps := Detours.steps(sim)
	for room in sim.S.rooms:
		if room.get("par"): continue
		var out: Dictionary = sim.doorOut(room)
		_check(steps[int(out.y) * int(sim.S.w) + int(out.x)] == _way(sim, room), "the way to %s is the one people walk" % room.type)

func _wall_to_wall(game: GameMain) -> void:
	var sim := _hospital(game, [10, 16, 22, 28])
	_check(game.detours.worst(sim).is_empty(), "a wide passage at the end of the row is no detour")
	var state := var_to_str(sim.S)
	var chance: int = sim.rng.state
	game.detours.on_room(sim, LAST, _door(LAST))
	game.detours.on_item(sim, Rect2i(40, 30, 1, 1))
	game.detours.worst(sim)
	_check(var_to_str(sim.S) == state and sim.rng.state == chance, "looking for detours leaves the game as it was")
	game.start_room("gp")
	game.ghost.merge(LAST, true)
	game._sync_ghost()
	game.hud.tick(.2)
	var pharmacy: Dictionary = sim.first_room("pharmacy")
	_check(game.hud.ghost_warning.visible and "«Аптека»" in game.hud.ghost_warning.text and str(_way(sim, pharmacy)) in game.hud.ghost_warning.text,
		"a room that closes the short way names the room that suffers")
	_check(not game.hud.ghost_ok.disabled and "Место подходит" in game.hud.ghost_hint.text, "the advice does not forbid building")
	game.ghost.y = 1
	game.ghost.x = 24
	game._sync_ghost()
	game.hud.tick(.2)
	_check(not game.hud.ghost_warning.visible, "the advice goes when the room is moved out of the way")
	game.ghost_cancel()
	game.hud.show_attention()
	_check(not _has_label(game.hud.panel_vb, "Долгий обход"), "no advice while there is no detour")

	_check(sim.buildRoom(LAST.duplicate()) == null, "the row is closed")
	var problems := game.hud._attention_entries().size()
	var worst := game.detours.worst(sim)
	_check(worst.get("id") == pharmacy.id and worst.way == _way(sim, pharmacy) and not worst.furniture, "the longest detour is found after building")
	game.hud.show_attention()
	_check(_has_label(game.hud.panel_vb, "Долгий обход") and _has_label(game.hud.panel_vb, "проход в две клетки"), "the summary gives the advice")
	_check(game.hud._attention_entries().size() == problems and not game.hud._attention_entries().any(func(entry): return "обход" in str(entry.title)),
		"the advice is not counted as a problem")
	var last: Dictionary = sim.S.rooms.filter(func(room): return room.x == LAST.x and room.y == LAST.y)[0]
	var away := {"type": "gp", "x": 24, "y": 1, "w": 6, "h": 5, "side": 0}
	_check(game.detours.on_room(sim, away, _door(away), int(last.id)) == "", "moving the room away gives no warning")
	_check(Detours.steps(sim, Rect2i(24, 1, 6, 5), int(last.id))[25 * int(sim.S.w) + 14] < worst.way, "a room being moved no longer stands in the way")
	game.hud.close_panel()

func _with_passage(game: GameMain) -> void:
	var sim := _hospital(game, [10, 16, 24, 30])
	var closing := {"type": "gp", "x": 36, "y": 28, "w": 6, "h": 5, "side": 0}
	_check(game.detours.on_room(sim, closing, _door(closing)) == "", "a row with a passage of two tiles gives no warning")
	_check(sim.buildRoom(closing) == null and game.detours.worst(sim).is_empty(), "and no advice afterwards")

# a big room alone, its door on the far side from the entrance: walking round one room is no maze
func _far_door(game: GameMain) -> void:
	var sim := _hospital(game, [])
	for width in [8, 12, 16]:
		var plan := {"type": "gp", "x": 26 - width / 2, "y": 22, "w": width, "h": 12, "side": 2}
		_check(sim.validRoom(plan) == null, "a room %d wide fits" % width)
		_check(game.detours.on_room(sim, plan, Vector2i(26, 22)) == "", "the far door of a room %d wide is no detour" % width)

func _furniture(game: GameMain) -> void:
	var sim := _hospital(game, [10, 16, 24, 30, 36])
	_check(sim.placeItem("plant", 22, 30, 1) != null, "one plant fits into the passage")
	_check(game.detours.worst(sim).is_empty(), "one tile of the passage is enough")
	# the other end of the row is opened, otherwise nothing may be put into the last way
	var last: Dictionary = sim.S.rooms.filter(func(room): return room.x == 36)[0]
	sim.S.rooms = sim.S.rooms.filter(func(room): return room.id != last.id and room.get("par") != last.id)
	sim.invBlk()
	_check(sim.buildRoom({"type": "toilet", "x": 36, "y": 28, "w": 5, "h": 5, "side": 0}) == null, "a narrower room leaves a way at the end")
	game.pick_item("plant")
	game.ig = Vector2i(23, 30)
	game._sync_ghost()
	game.hud.tick(.2)
	_check(game.hud.ghost_warning.visible and "поперёк прохода" in game.hud.ghost_warning.text, "a thing that closes the passage is warned about")
	game._sync_ghost()
	game.hud.tick(.2)
	_check(game.hud.ghost_warning.visible, "and the warning stays")
	game.item_done()
	game._sync_ghost()
	_check(game.ghost_detour == "", "leaving the placement forgets it")
	_check(sim.placeItem("plant", 23, 30, 1) != null, "the passage is closed by furniture")
	_check(game.detours.worst(sim).get("furniture", false), "furniture is named as the reason")
	game.hud.show_attention()
	_check(_has_label(game.hud.panel_vb, "предметы в холле"), "the summary speaks of furniture, not of rooms")
	game.hud.close_panel()
	_check(game.sell_corridor_item(sim.S.items.size() - 1) and game.detours.worst(sim).is_empty(), "selling it opens the way again")

func _after_loading(game: GameMain) -> void:
	var sim := _hospital(game, [10, 16, 22, 28, 34])
	var saved: String = sim.save_json()
	game.start_level(0, false)
	_check(game._load_text(saved), "the hospital loads")
	var told := 0
	for i in 400:
		game.hud.tick(.1)
		var notice := game.hud._active_notice()
		if notice and "в обход" in notice.notice_text:
			told += 1
			_check(notice.action_button != null, "the notice leads to the advice")
			notice.action_button.pressed.emit()
			_check(game.hud.panel_kind == "attention" and _has_label(game.hud.panel_vb, "Долгий обход"), "its button opens the summary")
			game.hud.close_panel()
	_check(told == 1, "a loaded hospital is told about its detour once, not %d times" % told)
	game.start_level(0, false)
	for i in 200:
		game.hud.tick(.1)
		var notice := game.hud._active_notice()
		_check(notice == null or not "в обход" in notice.notice_text, "a new hospital is not")

func _has_label(node: Node, text: String) -> bool:
	if node is Label and text in node.text: return true
	return node.get_children().any(func(child): return _has_label(child, text))
