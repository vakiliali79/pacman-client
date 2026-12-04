extends SceneTree
## Phase 3.5 media: the complete Large Arena flow on the real scenes, in
## portrait and landscape. Main menu, Arena setup (Large), READY, gameplay
## (timer, leaderboard, minimap, camera, ITEMS), the last 10 seconds, the
## TIME! banner, the results screen, and the Small Arena setup for contrast.
## The human is on autopilot so the match is a real one.
##
##   xvfb-run -s "-screen 0 1600x1600x24" godot --rendering-driver opengl3 \
##       --fixed-fps 60 -s tools/phase3/large_flow_capture.gd -- --out=DIR

var out := ""
var count := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _save(name: String) -> void:
	await _frames(2)
	root.get_texture().get_image().save_png("%s/%s.png" % [out, name])
	count += 1


func _clear() -> void:
	for c in root.get_children():
		c.queue_free()
	await _frames(3)


func _skip_to(gs: GameScreen, tick: int) -> void:
	var s := gs.session
	if s.phase == GameSession.Phase.READY:
		s.advance(GameSession.READY_SECONDS + 0.01)
	while s.phase == GameSession.Phase.PLAYING and s.sim.state.tick < tick:
		s.step_once()


func _run() -> void:
	GameSettings.load_settings()
	GameSettings.show_fps = false
	GameSettings.sound = false
	GameSettings.controls = GameSettings.CONTROLS_SWIPE_DPAD
	GameSettings.difficulty = Difficulty.NORMAL
	GameSettings.arena_bots = 7
	for win: Vector2i in [Vector2i(720, 1600), Vector2i(1600, 720)]:
		var tag := "portrait" if win.y > win.x else "landscape"
		root.get_window().size = win
		await _clear()
		var menu: Control = load("res://scenes/main_menu.tscn").instantiate()
		root.add_child(menu)
		await _frames(400)   # title animation done
		await _save("3_5_%s_01_main_menu" % tag)
		GameSettings.arena_map = GameSettings.ARENA_SMALL
		menu._show_arena()
		await _frames(4)
		await _save("3_5_%s_02_setup_small" % tag)
		GameSettings.arena_map = GameSettings.ARENA_LARGE
		menu._show_arena()
		await _frames(4)
		await _save("3_5_%s_03_setup_large" % tag)
		await _clear()
		var setup := GameSettings.arena_setup()
		setup.seed = 3505
		setup.autopilot = true
		var gs: GameScreen = load("res://scenes/game.tscn").instantiate()
		gs.setup = setup
		root.add_child(gs)
		await _frames(30)
		await _save("3_5_%s_04_ready" % tag)
		_skip_to(gs, 1800)            # 1:00 played
		await _frames(90)
		await _save("3_5_%s_05_gameplay" % tag)
		_skip_to(gs, 5400 - 7 * Simulation.HZ)
		await _frames(30)
		await _save("3_5_%s_06_last_seconds" % tag)
		_skip_to(gs, 5400)
		await _frames(20)
		await _save("3_5_%s_07_time_up" % tag)
		await _frames(int(GameScreen.TIME_UP_SECONDS * 60) + 10)
		await _save("3_5_%s_08_results" % tag)
		print("CAPTURE %s: result %s" % [tag, JSON.stringify(gs.session.result.rows.map(func(r: Dictionary) -> Array: return [r["slot"], r["rank"], r["score"], r["items"]]))])
	GameSettings.save_settings()
	print("CAPTURE done: %d images" % count)
	quit()
