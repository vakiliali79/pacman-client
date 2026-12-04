extends SceneTree
## Deterministic screenshots of Classic and the Small Arena for the 3.4b
## "unchanged" check (design §7.2): the same captures are taken with the
## code before 3.4b (a git worktree) and with the current code, then
## compared pixel for pixel.
##
##   xvfb-run -s "-screen 0 1600x1600x24" godot --rendering-driver opengl3 \
##       --fixed-fps 60 -s tools/phase3/classic_small_capture.gd -- --out=DIR
##
## --fixed-fps makes every frame 1/60 s, so animations and interpolation do
## not depend on wall-clock time; the cosmetic particle RNGs are seeded here
## (tool only). Uses only APIs that exist before and after 3.4b. Writes
## DIR/<case>.png and DIR/layout.json (view position, size, tile size).

var out := ""
var layout := {}
## --over: also capture the game-over / results panel of each case.
var over := false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		if a == "--over":
			over = true
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	GameSettings.load_settings()
	GameSettings.show_fps = false
	GameSettings.sound = false
	GameSettings.controls = GameSettings.CONTROLS_SWIPE_DPAD
	var cases := [["classic_solo", GameSetup.classic(Difficulty.NORMAL)], ["classic_3_rivals", GameSetup.classic(Difficulty.NORMAL, 3)],
			["small_arena_1v7", GameSetup.arena(Difficulty.NORMAL, 7)]]
	for win: Vector2i in [Vector2i(720, 1600), Vector2i(1600, 720), Vector2i(720, 1280)]:
		root.get_window().size = win
		await _frames(4)
		for c in cases:
			var name := "%s_%dx%d" % [c[0], win.x, win.y]
			var setup: GameSetup = (c[1] as GameSetup).duplicate_setup()
			setup.seed = 31
			setup.autopilot = true
			for ch in root.get_children():
				ch.queue_free()
			await _frames(2)
			var gs: GameScreen = load("res://scenes/game.tscn").instantiate()
			gs.setup = setup
			root.add_child(gs)
			gs.view.fx._rng.seed = 7
			gs.touch_fx._rng.seed = 7
			await _frames(30)    # READY banner
			await _save(name + "_ready", gs)
			await _frames(240)   # play: actors, items, effects, HUD
			await _save(name + "_play", gs)
			# game over / results panel (3.5): Classic with an idle player
			# (loses its lives), Small Arena on autopilot (ends by its rules)
			if over:
				for ch in root.get_children():
					ch.queue_free()
				await _frames(2)
				var s2: GameSetup = (c[1] as GameSetup).duplicate_setup()
				s2.seed = 31
				s2.autopilot = s2.mode != MatchConfig.MODE_CLASSIC
				gs = load("res://scenes/game.tscn").instantiate()
				gs.setup = s2
				root.add_child(gs)
				gs.view.fx._rng.seed = 7
				gs.touch_fx._rng.seed = 7
				await _frames(3)
				gs.session.advance(GameSession.READY_SECONDS + 0.01)
				var guard := 0
				while gs.session.phase != GameSession.Phase.GAME_OVER and guard < 40000:
					if gs.session.phase == GameSession.Phase.PLAYING:
						gs.session.step_once()
					else:
						gs.session.advance(1.0 / 30.0)
					guard += 1
				await _frames(30)
				await _save(name + "_over", gs)
	print("CAPTURE done: %d images" % layout.size())
	var f := FileAccess.open(out + "/layout.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(layout, "  ", true) + "\n")
	quit()


func _save(name: String, gs: GameScreen) -> void:
	await _frames(1)
	root.get_texture().get_image().save_png("%s/%s.png" % [out, name])
	layout[name] = {"view_position": [gs.view.position.x, gs.view.position.y], "view_size": [gs.view.size.x, gs.view.size.y],
			"cell": gs.view.cell, "tick": gs.session.sim.state.tick, "hash": gs.session.sim.state.hash_hex()}
