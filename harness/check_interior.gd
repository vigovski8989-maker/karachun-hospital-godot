# godot --headless --path . -s res://harness/check_interior.gd
extends SceneTree

var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_check_route()
	_check_build()
	await process_frame
	print("INTERIOR_CHECK: ", "OK" if failures == 0 else "%d errors" % failures)
	quit(0 if failures == 0 else 1)

func _check(condition: bool, description: String) -> void:
	if condition: return
	failures += 1
	printerr("FAIL: ", description)

func _check_route() -> void:
	var sim := Sim.new()
	sim.load_data()
	sim.newGame(0)
	var room := sim.makeRoom("reception", int(sim.S.ent.x) - 2, int(sim.S.h) - 9, 5, 5, 0)
	sim.S.rooms.append(room)
	var world := WorldBuild.new()
	world.sim = sim
	for y in range(room.y, room.y + room.h):
		for x in range(room.x, room.x + room.w): world._floor_rooms[y * sim.S.w + x] = room
	var before := sim.save_json()
	var path := world._circulation_route()
	_check(sim.save_json() == before, "painting the route does not mutate the level")
	_check(path.size() >= 3, "an open corridor gets a route")
	if path.size() < 3: return
	var door := sim.doorOut(room)
	var entry := Vector2i(sim.S.ent.x, sim.S.ent.y)
	_check(path.front() == entry and path.back() == Vector2i(door.x, door.y), "route connects the entrance to the outside of reception")
	var obstacle: Vector2i = path[path.size() / 2]
	sim.S.items.append({"type": "bin", "x": obstacle.x, "y": obstacle.y, "fp": [1, 1]})
	var detour := world._circulation_route()
	_check(not detour.is_empty() and obstacle not in detour, "markings reroute around corridor furniture")
	for step in detour:
		_check(not world._floor_rooms.has(step.y * int(sim.S.w) + step.x), "route stays outside rooms")
	for offset in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP]:
		var tile: Vector2i = entry + offset
		sim.S.items.append({"type": "bin", "x": tile.x, "y": tile.y, "fp": [1, 1]})
	_check(world._circulation_route().is_empty(), "blocked corridor draws no route")

func _check_build() -> void:
	var game := GameMain.new()
	root.add_child(game)
	game.set_process(false)
	game.sim.rng.seed = 45
	game.sim.newGame(0)
	game.sim.S.money = 250000
	var ap := AutoPlayer.new(game.sim)
	for type in ["reception", "gp", "diag", "lab", "pharmacy", "ward", "staffroom", "psych", "pump", "toilet"]:
		_check(ap.tryBuild(type), "build " + type)
		_check(WorldBuild.InteriorArt.floor_finish(type) != null, "finish " + type)
	game.center_cam()
	game.set_gfx("high", false)
	game.view.sync(0.0)
	var lights: Array[SpotLight3D] = game.view.wb.interior_lights
	_check(lights.size() >= 4, "decorated rooms have fittings")
	var visible := lights.filter(func(l): return l.visible).size()
	_check(visible >= 1 and visible <= 16, "high enables at most sixteen nearby fittings")
	game.set_gfx("medium", false)
	_check(lights.filter(func(l): return l.visible).size() <= 8, "medium limits local lights to eight")
	game.set_gfx("low", false)
	_check(not lights.any(func(l): return l.visible), "low has no dynamic fittings")
	var room: Dictionary = game.sim.first_room("gp")
	var existing: Node3D = game.view.wb.items_nodes[room.id][0].piv
	var route: Array[Vector2i] = game.view.wb._circulation_route()
	if route.size() > 3:
		var tile := route[route.size() / 2]
		if game.sim.placeItem("bin", tile.x, tile.y) is Dictionary:
			game.view.sync(0.0)
			_check(game.view.wb.items_nodes[room.id][0].piv == existing, "adding a bin keeps the existing room fixtures")
			_check(tile not in game.view.wb._circulation_route() and game.view.nav_blocked(tile.x, tile.y),
				"construction updates walkway markings and navigation together")
			game.sim.S.items.pop_back()
			game.sim.invBlk()
			game.view.sync(0.0)
			_check(not game.view.nav_blocked(tile.x, tile.y), "removing the bin clears navigation")
	game.queue_free()
