extends SceneTree
## UI flow smoke test + screenshots. Drives the real scenes: main menu, setup
## and settings screens, Classic (ready, play, power-up, pause, level clear,
## game over), Arena with 7 AI opponents, landscape layout. Fails on any
## engine or script error.
##
##   xvfb-run -s "-screen 0 720x1280x24" godot --rendering-driver opengl3 \
##       -s tools/ui/ui_flow.gd -- --shots=docs/images/phase2
## Headless (no screenshots): godot --headless -s tools/ui/ui_flow.gd

class ErrorCounter extends Logger:
	var count := 0
	var last := ""

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtrace: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		count += 1
		last = "%s (%s:%d %s)" % [rationale if rationale != "" else code, file, line, function]
		printerr("UI_FLOW error: " + last)


var shots := ""
var errors := ErrorCounter.new()
var checks := 0
var failed := 0


func _initialize() -> void:
	OS.add_logger(errors)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	if shots != "" and DisplayServer.get_name() == "headless":
		shots = ""
	if shots != "":
		DirAccess.make_dir_recursive_absolute(shots)
	_run()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	if shots == "":
		return
	await _frames(2)
	var img := root.get_texture().get_image()
	img.save_png("%s/%s.png" % [shots, name])
	print("shot %s  draw_calls %d  objects %d" % [name, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.OBJECT_COUNT)])


func _check(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		failed += 1
		printerr("UI_FLOW check failed: " + what)


## Viewport (canvas) position -> window position, as a real touch reports it.
func _win(gs: Control, p: Vector2) -> Vector2:
	return gs.get_viewport().get_final_transform() * p


func _touch_swipe(at: Vector2, v: Vector2) -> void:
	var down := InputEventScreenTouch.new()
	down.index = 0
	down.position = at
	down.pressed = true
	Input.parse_input_event(down)
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.position = at + v
	drag.relative = v
	Input.parse_input_event(drag)
	var up := InputEventScreenTouch.new()
	up.index = 0
	up.position = at + v
	up.pressed = false
	Input.parse_input_event(up)


func _clear_root() -> void:
	for c in root.get_children():
		c.queue_free()
	await _frames(2)


func _game(setup: GameSetup) -> GameScreen:
	await _clear_root()
	var gs: GameScreen = load("res://scenes/game.tscn").instantiate()
	gs.setup = setup
	root.add_child(gs)
	await _frames(3)
	return gs


## Fast-forwards the simulation (no rendering in between), then lets the view
## catch up for a few frames.
func _skip(gs: GameScreen, ticks: int, until: Callable = Callable()) -> void:
	var s := gs.session
	if s.phase == GameSession.Phase.READY:
		s.advance(GameSession.READY_SECONDS + 0.01)
	for i in ticks:
		if s.phase != GameSession.Phase.PLAYING:
			break
		var ev := s.step_once()
		if until.is_valid() and until.call(ev):
			break
	await _frames(4)


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	GameSettings.load_settings()
	GameSettings.show_fps = false
	GameSettings.controls = GameSettings.CONTROLS_SWIPE_DPAD
	GameSettings.sound = true
	# --- menus
	var menu: Control = load("res://scenes/main_menu.tscn").instantiate()
	root.add_child(menu)
	await _frames(10)
	await _shot("01_main_menu")
	menu._show_classic()
	await _frames(4)
	await _shot("02_classic_setup")
	menu._show_settings()
	await _frames(4)
	await _shot("03_settings")
	menu._show_arena()
	await _frames(4)
	menu._show_main()
	await _frames(2)
	# --- classic: ready, play, power-up, intent arrow, pause
	var setup := GameSetup.classic(Difficulty.NORMAL)
	setup.seed = 4242
	var gs := await _game(setup)
	_check(gs.session.phase == GameSession.Phase.READY, "starts in READY")
	await _shot("04_classic_ready")
	gs.session.setup.autopilot = false
	await _skip(gs, 1)
	# real touch events through the whole input path (Input -> SwipeInput -> session)
	var at := gs.get_viewport_rect().size * Vector2(0.5, 0.45)
	var swipes := [Dir.LEFT, Dir.UP, Dir.RIGHT, Dir.DOWN]
	for d: int in swipes:
		var before := gs.session.inputs_applied
		_touch_swipe(_win(gs, at), _win(gs, at + Vector2(Dir.DX[d], Dir.DY[d]) * gs.swipe.threshold_px() * 1.6) - _win(gs, at))
		await _frames(1)
		_check(gs.session.requested_dir() == d, "swipe %d registered before the tick" % d)
		gs.session.step_once()
		_check(gs.session.inputs_applied == before + 1, "swipe %d applied on the next tick" % d)
	var dp := _win(gs, gs.dpad.global_position + gs.dpad.size * Vector2(0.5, 0.12))
	var press := InputEventScreenTouch.new()
	press.index = 1
	press.position = dp
	press.pressed = true
	Input.parse_input_event(press)
	await _frames(1)
	_check(gs.dpad.dir == Dir.UP and gs.session.requested_dir() == Dir.UP, "D-pad press held")
	press = press.duplicate()
	press.pressed = false
	Input.parse_input_event(press)
	await _frames(1)
	_check(gs.dpad.dir == Dir.NONE, "D-pad release")
	# pausing with the D-pad held lets go of it, and the D-pad ignores touches
	# while a menu is open (menu buttons over the pad must get them)
	press = press.duplicate()
	press.pressed = true
	Input.parse_input_event(press)
	await _frames(1)
	gs._toggle_pause()
	await _frames(1)
	_check(gs.dpad.dir == Dir.NONE and gs.session._held == Dir.NONE, "pause releases the held D-pad")
	var up := press.duplicate()
	up.pressed = false
	Input.parse_input_event(up)
	Input.parse_input_event(press)
	await _frames(1)
	_check(gs.dpad.dir == Dir.NONE, "D-pad ignores touches under the pause menu")
	Input.parse_input_event(up)
	gs._toggle_pause()
	await _frames(1)
	_check(gs.session.phase != GameSession.Phase.PAUSED and gs.dpad.enabled, "D-pad active again after resume")
	var power := func(ev: Array[SimEvent]) -> bool:
		for e in ev:
			if e.type == SimEvent.Type.POWER_EATEN:
				return true
		return false
	gs.session.controllers[0] = SimpleBot.with_skill(Difficulty.HARD, 9)
	await _skip(gs, 1800, power)
	await _skip(gs, 12)
	await _shot("05_classic_power_up")
	await _skip(gs, 150)
	for k in 40:
		if gs.session.human().alive and gs.session.human().shield_ticks == 0:
			break
		await _skip(gs, 10)
	gs.session.controllers[0] = null
	gs.session.push_dir(Dir.opposite(gs.session.human().dir) if gs.session.human().dir != Dir.NONE else Dir.UP)
	await _frames(1)
	await _shot("06_classic_play_intent")
	_check(gs.session.sim.state.tick > 100, "simulation advanced")
	gs._toggle_pause()
	await _frames(3)
	_check(gs.session.phase == GameSession.Phase.PAUSED and gs.overlay.menu_open(), "pause menu open")
	var tick := gs.session.sim.state.tick
	await _frames(20)
	_check(gs.session.sim.state.tick == tick, "no ticks while paused")
	await _shot("07_pause_menu")
	gs._toggle_pause()
	await _frames(10)
	_check(gs.session.phase == GameSession.Phase.PLAYING and gs.session.sim.state.tick > tick, "resumed")
	gs._restart()
	await _frames(3)
	_check(gs.session.sim.state.tick == 0 and gs.session.phase == GameSession.Phase.READY, "restart")
	# --- level clear (test level set with few items)
	var mini := GameSetup.classic(Difficulty.EASY)
	mini.level_ref = LevelCatalog.CLASSIC_MINI
	mini.autopilot = true
	mini.seed = 3
	gs = await _game(mini)
	var cleared := func(ev: Array[SimEvent]) -> bool:
		for e in ev:
			if e.type == SimEvent.Type.LEVEL_CLEARED:
				return true
		return false
	await _skip(gs, 3000, cleared)
	_check(gs.session.phase == GameSession.Phase.LEVEL_CLEAR, "level clear screen")
	await _frames(8)
	await _shot("08_level_clear")
	await _frames(int(GameSession.LEVEL_CLEAR_SECONDS * 60) + 10)
	_check(gs.session.phase == GameSession.Phase.PLAYING and gs.session.sim.state.level_index == 1, "next level")
	await _skip(gs, 40)
	await _shot("09_level_2_maze_b")
	# --- game over (idle player on Hard)
	var idle := GameSetup.classic(Difficulty.HARD)
	idle.seed = 21
	gs = await _game(idle)
	await _skip(gs, 20000)
	await _frames(6)
	_check(gs.session.phase == GameSession.Phase.GAME_OVER and gs.overlay.menu_open(), "game over screen")
	await _shot("10_game_over")
	gs._restart()
	await _frames(3)
	_check(gs.session.phase == GameSession.Phase.READY, "play again")
	# --- arena with 7 AI opponents, FPS overlay on
	GameSettings.show_fps = true
	var arena := GameSetup.arena(Difficulty.NORMAL, 7)
	arena.seed = 77
	arena.autopilot = true
	gs = await _game(arena)
	await _skip(gs, 900)
	await _frames(40)
	await _shot("11_arena_1v7_fps_overlay")
	await _skip(gs, 6000)
	await _frames(4)
	_check(gs.session.phase == GameSession.Phase.GAME_OVER, "arena match over")
	await _shot("12_arena_results")
	GameSettings.show_fps = false
	_check(gs.leaderboard == null, "Small Arena: no live leaderboard")
	# --- Large Arena session (Phase 3.4): timer, live leaderboard, TIME!
	# banner, then the match-over panel from the result snapshot
	var large := GameSetup.arena_large(Difficulty.NORMAL, 7)
	large.seed = 34
	large.autopilot = true
	gs = await _game(large)
	var ended := [0]
	gs.session.match_ended.connect(func(_r: MatchResult) -> void: ended[0] += 1)
	_check(gs.leaderboard != null and gs.hud._mid.text == "3:00", "Large: leaderboard present, TIME 3:00 at READY (%s)" % gs.hud._mid.text)
	await _skip(gs, 300)
	await _frames(20)
	_check(gs.hud._mid.text == "2:50", "Large: TIME counts down (%s)" % gs.hud._mid.text)
	var shown: Array = gs.leaderboard.shown_rows.map(func(r: Dictionary) -> int: return r["slot"])
	_check(shown.size() >= 3 and 0 in shown, "Large: leaderboard shows the top 3 and you (%s)" % str(shown))
	await _shot("17_large_timer_leaderboard")
	await _skip(gs, 5400 - 150 - gs.session.sim.state.tick)
	await _frames(2)
	_check(gs.hud._mid.text == "0:05" and gs.hud._mid.get_theme_color("font_color") == Palette.GOLD, "Large: last 10 s in gold (%s)" % gs.hud._mid.text)
	await _skip(gs, 400)
	_check(gs.session.phase == GameSession.Phase.GAME_OVER and gs.session.sim.state.tick == 5400 and ended[0] == 1, "Large: ends at tick 5400, match_ended once")
	_check(not gs.overlay.menu_open(), "Large: TIME! banner first")
	await create_timer(GameScreen.TIME_UP_SECONDS + 0.3).timeout
	await _frames(3)
	_check(gs.overlay.menu_open(), "Large: match-over panel after the banner")
	await _shot("18_large_match_over")
	# --- performance test, both modes, at the Xiaomi's window size (1220 x
	# 2712, wider than the 720 canvas; OS-level injection broke there).
	# Frame-rate runs inject nothing; input runs inject swipes that are all
	# recognised and applied, without any mouse click or visible ripple.
	var old_size := root.get_window().size
	root.get_window().size = Vector2i(1220, 2712)   # Xiaomi 2312DRA50G
	await _frames(3)
	print("UI_FLOW bench window %s, canvas->window scale %.3f" % [root.get_window().size, root.get_final_transform().get_scale().x])
	for bench: GameSetup in [GameSetup.classic(Difficulty.NORMAL), GameSetup.arena(Difficulty.NORMAL, 7)]:
		var mode_name := "classic" if bench.mode == MatchConfig.MODE_CLASSIC else "arena"
		for inject: bool in [false, true]:
			var b := bench.duplicate_setup()
			b.seed = 5
			await _clear_root()
			gs = load("res://scenes/game.tscn").instantiate()
			gs.setup = b
			gs.bench_seconds = 600.0
			gs.bench_inject = inject
			root.add_child(gs)
			gs.session.advance(GameSession.READY_SECONDS + 0.01)
			var ripple := false
			var frames := 0
			for k in 3000:
				await _frames(1)
				frames += 1
				ripple = ripple or gs.touch_fx.active()
				if (inject and gs.swipes_injected >= 6) or (not inject and frames >= 150):
					break
			await _frames(3)
			if inject:
				_check(gs.swipes_injected >= 6 and gs.swipes_recognized == gs.swipes_injected and gs.session.inputs_applied == gs.swipes_recognized,
						"perf input run (%s): swipes all recognised and applied (%d injected, %d recognised, %d applied)" % [mode_name, gs.swipes_injected, gs.swipes_recognized, gs.session.inputs_applied])
				_check(gs.mouse_clicks_seen == 0 and not ripple,
						"perf input run (%s): no mouse clicks (%d) and no visible ripple" % [mode_name, gs.mouse_clicks_seen])
			else:
				_check(gs.swipes_injected == 0 and gs.swipes_recognized == 0 and gs.mouse_clicks_seen == 0 and gs.session.inputs_applied == 0,
						"perf frame-rate run (%s): no input injected" % mode_name)
	root.get_window().size = old_size
	await _frames(3)
	# --- landscape
	if shots != "":
		root.get_window().size = Vector2i(1280, 720)
		await _frames(4)
		var land := GameSetup.classic(Difficulty.NORMAL, 3)
		land.seed = 9
		land.autopilot = true
		gs = await _game(land)
		await _skip(gs, 500)
		await _frames(10)
		await _shot("13_landscape_classic_3_rivals")
		var vp := gs.get_viewport_rect().size
		_check(vp.x > vp.y and gs.view.position.x >= 260 and gs.view.position.y + gs.view.size.y <= vp.y and gs.view.position.x + gs.view.size.x <= gs.dpad.position.x, "landscape layout: HUD left, maze centre, D-pad right")
	await _clear_root()
	print("UI_FLOW %s: %d checks, %d failed, %d errors, %d ms" % [
		"PASS" if failed == 0 and errors.count == 0 else "FAIL", checks, failed, errors.count, Time.get_ticks_msec() - t0])
	quit(0 if failed == 0 and errors.count == 0 else 1)
