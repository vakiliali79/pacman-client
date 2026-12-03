extends SceneTree
## Screenshots for the Phase 2 stabilisation report (run under Xvfb):
##   xvfb-run -a -s "-screen 0 1280x1400x24" godot --rendering-driver opengl3 \
##     --resolution 720x1280 -s tools/ui/stabilization_shots.gd -- --shots=DIR
## 1. Arena 1+7 Hard, seed 2, tick 300 with the Phase 2 bots: three AI pacs
##    shuttling across (8,17) at the bottom of the maze.
## 2. The same game with the fixed bots at tick 150 (they clear every item
##    by tick 171; the Phase 2 bots still had 20 left at tick 300).
## 3. The Performance test result screen (short runs).

var shots := ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await _frames(3)
	root.get_texture().get_image().save_png("%s/%s.png" % [shots, name])
	print("shot ", name)


func _clear() -> void:
	for c in root.get_children():
		c.queue_free()
	await _frames(2)


func _arena(legacy: bool, ticks: int) -> GameScreen:
	await _clear()
	var setup := GameSetup.arena(Difficulty.HARD, 7)
	setup.seed = 2
	setup.autopilot = true
	var gs: GameScreen = load("res://scenes/game.tscn").instantiate()
	gs.setup = setup
	root.add_child(gs)
	await _frames(2)
	for c in gs.session.controllers:
		(c as SimpleBot).stable_nav = not legacy
	gs.session.advance(GameSession.READY_SECONDS + 0.01)
	var shuttling := 0
	for t in ticks:
		gs.session.step_once()
	for p in gs.session.sim.state.pacs:
		if p.alive and p.ty == 17 and p.tx >= 6 and p.tx <= 9:
			shuttling += 1
	print("%s: tick %d, AI pacs in the bottom pocket (6..9,17): %d, items left %d" % [
		"phase2 bots" if legacy else "fixed bots", gs.session.sim.state.tick, shuttling, gs.session.sim.state.items_left])
	await _frames(4)
	return gs


func _run() -> void:
	await _arena(true, 300)
	await _shot("14_npc_shuttle_phase2_bots")
	await _arena(false, 150)   # the fixed bots clear the maze at tick 171
	await _shot("15_npc_fixed_bots_tick150")
	await _clear()
	var perf: Control = load("res://scenes/perf_test.tscn").instantiate()
	perf.set("_runs", [
		{"name": "classic_solo", "mode": "classic", "ai": 0, "seconds": 4.0, "inject": false},
		{"name": "arena_1v7", "mode": "arena", "ai": 7, "seconds": 4.0, "inject": false},
		{"name": "input_classic", "mode": "classic", "ai": 0, "seconds": 5.0, "inject": true},
		{"name": "input_arena", "mode": "arena", "ai": 7, "seconds": 5.0, "inject": true},
	])
	root.add_child(perf)
	for i in 3000:
		await _frames(1)
		if perf.get("_index") >= 4:
			break
	await _frames(10)
	await _shot("16_perf_test_results")
	quit()
