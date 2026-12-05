class_name GameScreen
extends Control
## The game screen: playfield, HUD, touch controls, overlays, sound and the
## optional FPS overlay around one GameSession. Portrait is the primary
## layout (HUD on top, D-pad below); landscape puts HUD and D-pad at the sides.
##
## bench_seconds > 0 turns it into a performance run: the player's slot is
## on autopilot, game overs restart at once, and `finished` reports the
## frame statistics after that many measured seconds. Frame-rate runs inject
## no input at all; with bench_inject the run instead measures the swipe
## pipeline with synthetic swipes (see _synthetic_swipe).

signal finished(result: Dictionary)

const MENU_SCENE := "res://scenes/main_menu.tscn"

## Set by the menu before changing to this scene.
static var next_setup: GameSetup

var setup: GameSetup
var bench_seconds := 0.0
## Performance test input run: inject synthetic swipes and report them.
var bench_inject := false
var session: GameSession
var view := GameView.new()
var hud := Hud.new()
var dpad := DPad.new()
var swipe := SwipeInput.new()
var sfx := Sfx.new()
var overlay := Overlay.new()
## Large Arena only (null otherwise): live leaderboard (design §6.2) and
## minimap (§6.5); the camera lives in the GameView (§6.4).
var leaderboard: Leaderboard
var minimap: Minimap
## Large Arena: seconds left at the last timer tick sound, and the time the
## "TIME!" banner has been up (-1 = not shown).
var _last_tick_sec := -1
var _time_up := -1.0
const TIME_UP_SECONDS := 1.5
var diag := DiagnosticsOverlay.new()
var touch_fx := FxLayer.new()
var probe: PerfProbe
var _bg := ColorRect.new()
var _last_touch := Vector2(-1, -1)
var _best := 0
var _new_best := false
var _done := false
var _synthetic_t := 0.0
var _synthetic_n := 0
## Performance-test swipe pipeline: injected -> recognised by SwipeInput
## (session.inputs_applied counts those that reached a tick).
var swipes_injected := 0
var swipes_recognized := 0
## Mouse-button events seen during a performance run. Real taps or touch-to-
## mouse emulation would show up here; synthetic swipes must produce none.
var mouse_clicks_seen := 0
var _injecting := false


func _ready() -> void:
	GameSettings.load_settings()
	theme = UiTheme.get_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# Touches on the playfield must reach SwipeInput (_unhandled_input); a
	# full-screen Control with the default STOP filter would swallow them.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if setup == null:
		setup = next_setup if next_setup != null else GameSetup.classic(GameSettings.difficulty, GameSettings.classic_rivals)
	if bench_seconds > 0.0:
		setup.autopilot = true
	session = GameSession.new(setup)
	_bg.color = Palette.BG_DEEP
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)
	var bg_tex := TextureRect.new()
	bg_tex.texture = load(Art.BG_GAME_PATH)
	bg_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg_tex.stretch_mode = TextureRect.STRETCH_SCALE
	bg_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg_tex)
	add_child(view)
	view.bind(session)
	view.sound.connect(_on_sound)
	add_child(hud)
	hud.pause_pressed.connect(_toggle_pause)
	if setup.mode == MatchConfig.MODE_ARENA_TIMED:
		leaderboard = Leaderboard.new()
		add_child(leaderboard)
		minimap = Minimap.new()
		add_child(minimap)
	add_child(dpad)
	dpad.held.connect(func(d: int) -> void: session.set_held(d))
	add_child(swipe)
	swipe.threshold_dp = GameSettings.SWIPE_DP[GameSettings.swipe_sensitivity]
	swipe.direction.connect(_on_swipe)
	swipe.touched.connect(func(p: Vector2) -> void: _last_touch = p)
	touch_fx.cell = 48.0
	add_child(touch_fx)
	diag.session = session
	diag.position = Vector2(12, 0)
	add_child(diag)
	add_child(overlay)
	add_child(sfx)
	sfx.enabled = GameSettings.sound and bench_seconds <= 0.0
	session.phase_changed.connect(_on_phase)
	# Phase 7: a finished game goes to the upload queue for verified progress
	# (benchmarks and demos run on autopilot and never count).
	if bench_seconds <= 0.0:
		session.match_ended.connect(func(_r: MatchResult) -> void: Online.record_run(get_tree(), session))
	session.ticked.connect(_on_ticked)
	get_viewport().size_changed.connect(_layout)
	_best = GameSettings.best_for(setup)
	if bench_seconds > 0.0:
		probe = PerfProbe.new(3.0)
	diag.visible = GameSettings.show_fps or bench_seconds > 0.0
	OS.low_processor_usage_mode = false
	DisplayServer.screen_set_keep_on(true)
	_layout()
	_on_phase(session.phase)


func _exit_tree() -> void:
	DisplayServer.screen_set_keep_on(false)


# --- layout --------------------------------------------------------------------

func _layout() -> void:
	var vp := get_viewport_rect().size
	var safe := _safe_rect(vp)
	var show_dpad := GameSettings.controls == GameSettings.CONTROLS_SWIPE_DPAD and bench_seconds <= 0.0
	dpad.visible = show_dpad
	var landscape := vp.x > vp.y
	var avail: Rect2
	if not landscape:
		var hud_h := 130.0
		hud.arrange(Rect2(safe.position, Vector2(safe.size.x, hud_h)), false)
		var bottom := 0.0
		if show_dpad:
			var d := minf(safe.size.x * 0.52, 330.0)
			bottom = d + 24.0
			dpad.size = Vector2(d, d)
			dpad.position = Vector2(safe.position.x + (safe.size.x - d) / 2.0, safe.end.y - d - 12.0)
		avail = Rect2(safe.position + Vector2(8, hud_h), Vector2(safe.size.x - 16, safe.size.y - hud_h - bottom - 8))
	else:
		var side := 260.0
		hud.arrange(Rect2(safe.position, Vector2(side, safe.size.y)), true)
		var right := 0.0
		if show_dpad:
			var d := minf(safe.size.y * 0.55, 330.0)
			right = d + 32.0
			dpad.size = Vector2(d, d)
			dpad.position = Vector2(safe.end.x - d - 16.0, safe.end.y - d - 16.0)
		avail = Rect2(safe.position + Vector2(side, 8), Vector2(safe.size.x - side - right - 8, safe.size.y - 16))
	var sz: Vector2
	if setup.mode == MatchConfig.MODE_ARENA_TIMED:
		sz = _layout_large(avail, safe, landscape)
	else:
		sz = view.fit(avail.size)
		view.position = (avail.position + (avail.size - sz) / 2.0).floor()
	diag.position = Vector2(safe.position.x + 12, safe.end.y - 64) if not show_dpad or landscape else Vector2(safe.position.x + 12, view.position.y + sz.y + 4)


## Large Arena (design §2.1, §6.2, §6.4, §6.5): the map at Classic's tile
## size with camera follow on the overflowing axes; the leaderboard and the
## minimap over the play area (portrait) or in the HUD column (landscape).
## Swipes starting on either are discarded. Returns the play-area size.
func _layout_large(avail: Rect2, safe: Rect2, landscape: bool) -> Vector2:
	var scale := get_viewport().get_final_transform().get_scale().x
	var sz := view.setup_camera(avail.size, scale)
	view.position = (avail.position + (avail.size - sz) / 2.0).floor()
	var lvl := session.sim.level
	var tiles := Vector2i(lvl.width, lvl.height)
	minimap.visible = view.camera_active()
	if not landscape:
		leaderboard.position = view.position + Vector2(4, 4)
		var space := Vector2(sz.x - leaderboard.size.x - 24.0, sz.y * 0.4)
		minimap.configure(view, Minimap.tile_for(space, tiles, scale, 4.0), 10.0, 14.0)
		minimap.position = Vector2(view.position.x + sz.x - minimap.size.x - 8.0, view.position.y + 8.0)
	else:
		leaderboard.position = safe.position + Vector2(8, 460)
		var top := leaderboard.position.y + Leaderboard.ROW_H * (Leaderboard.SHOWN + 1) + 24.0
		var space := Vector2(hud.size.x - 16.0, safe.end.y - top - 8.0)
		minimap.configure(view, Minimap.tile_for(space, tiles, scale, 7.0), 14.0, 20.0)
		minimap.position = Vector2(safe.position.x + 8.0, top)
	var lb_rect := Rect2(leaderboard.position, Vector2(leaderboard.size.x, Leaderboard.ROW_H * (Leaderboard.SHOWN + 1) + 12.0))
	swipe.exclude = [lb_rect]
	if minimap.visible:
		swipe.exclude.append(minimap.get_rect())
	return sz


## Display safe area (notches, rounded corners) in viewport coordinates.
func _safe_rect(vp: Vector2) -> Rect2:
	var full := Rect2(Vector2.ZERO, vp)
	var win := Vector2(DisplayServer.window_get_size())
	var s := DisplayServer.get_display_safe_area()
	if win.x <= 0 or s.size.x <= 0:
		return full
	var k := vp / win
	var r := Rect2(Vector2(s.position) * k, Vector2(s.size) * k)
	return full.intersection(r) if r.size.x > vp.x * 0.5 else full


# --- frame -----------------------------------------------------------------------

func _process(delta: float) -> void:
	if probe != null and not _done and bench_inject:
		# before the ticks, like real touches (delivered at the frame start)
		_synthetic_swipe(delta)
	var n := session.advance(delta)
	hud.refresh(session, _best)
	if leaderboard != null:
		leaderboard.refresh(session, delta)
		minimap.refresh(delta)
		_large_timer_effects(delta)
	var was := touch_fx.active()
	touch_fx.step(delta)
	if was or touch_fx.active():
		touch_fx.queue_redraw()
	if probe != null and not _done:
		probe.frame(delta, session, n)
		if view.camera_active():
			probe.camera_frame(view)
		if probe.measured_seconds() >= bench_seconds:
			_done = true
			var sm := probe.summary()
			sm["input_injected"] = bench_inject
			sm["mouse_clicks_seen"] = mouse_clicks_seen
			if bench_inject:
				sm["swipes_injected"] = swipes_injected
				sm["swipes_recognized"] = swipes_recognized
			else:
				for k in ["swipes_measured", "swipe_to_tick_ms_avg", "swipe_to_tick_ms_max"]:
					sm.erase(k)
			finished.emit(sm)


func _input(event: InputEvent) -> void:
	if probe != null and event is InputEventMouseButton:
		mouse_clicks_seen += 1


## Performance test input run: a synthetic swipe every 0.4 s, measuring
## swipe -> tick latency. The autopilot still steers, so the swipes change
## nothing in the game.
##
## The touches go to this viewport with Viewport.push_input, in canvas
## coordinates: they take the same in-engine path as a finger (_input of the
## D-pad, the GUI, then SwipeInput) but never pass through the OS-level
## Input.parse_input_event. That call (used before) also produced emulated
## mouse clicks for every touch (touch-to-mouse emulation), which could hit
## whatever lay under the point, and on a phone its window coordinates had
## to be rescaled. No ripple is drawn for synthetic swipes.
func _synthetic_swipe(delta: float) -> void:
	if session.phase != GameSession.Phase.PLAYING:
		return   # a swipe during READY / level clear waits for play: not latency
	_synthetic_t += delta
	# 0.40 / 0.417 / 0.433 s: a fixed 0.4 s (24 frames) always hit the same
	# frame parity relative to the 30 Hz tick, so the latency sampled only
	# tick frames (0 ms) or only the others
	if _synthetic_t < 0.4 + (_synthetic_n % 3) / 60.0:
		return
	_synthetic_t = 0.0
	_synthetic_n += 1
	var at := get_viewport_rect().size * Vector2(0.5, 0.4)
	var v := Vector2.from_angle(_synthetic_n * PI / 2.0) * swipe.threshold_px() * 1.5
	swipes_injected += 1
	_injecting = true
	var vp := get_viewport()
	var down := InputEventScreenTouch.new()
	down.index = 0
	down.position = at
	down.pressed = true
	vp.push_input(down, true)
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.position = at + v
	drag.relative = v
	vp.push_input(drag, true)
	var up := InputEventScreenTouch.new()
	up.index = 0
	up.position = at + v
	up.pressed = false
	vp.push_input(up, true)
	_injecting = false


## Large Arena: a short tick sound at each of the last 10 seconds, and the
## "TIME!" banner for TIME_UP_SECONDS before the match-over panel.
func _large_timer_effects(delta: float) -> void:
	if session.phase == GameSession.Phase.PLAYING:
		var sec := session.seconds_left()
		if sec <= Hud.FINAL_SECONDS and sec > 0 and sec != _last_tick_sec:
			_last_tick_sec = sec
			sfx.play("tick")
	if _time_up >= 0.0:
		_time_up += delta
		if _time_up >= TIME_UP_SECONDS:
			_time_up = -1.0
			if session.phase == GameSession.Phase.GAME_OVER:
				_show_game_over()


func _on_swipe(d: int) -> void:
	swipes_recognized += 1
	session.push_dir(d)
	if _last_touch.x >= 0.0 and not _injecting:
		touch_fx.ring(_last_touch, Palette.ACCENT, 1.0, 0.25)


func _on_sound(name: String) -> void:
	sfx.play(name)


func _on_ticked(events: Array[SimEvent]) -> void:
	for e in events:
		if e.type == SimEvent.Type.PAC_DIED and e.a == GameSession.HUMAN and GameSettings.vibration and bench_seconds <= 0.0:
			Input.vibrate_handheld(80)


# --- flow ------------------------------------------------------------------------

func _on_phase(p: int) -> void:
	var level_no := session.sim.state.level_index + 1
	# battery: while paused or on the game-over screen, render only on change
	var menu := p == GameSession.Phase.PAUSED or p == GameSession.Phase.GAME_OVER
	OS.low_processor_usage_mode = menu and bench_seconds <= 0.0
	# a menu is open: the D-pad lets go (no held direction after resume) and
	# stops reading touches so the menu buttons get them
	dpad.enabled = not menu
	# keep the screen awake only while playing; menus may let it sleep
	DisplayServer.screen_set_keep_on(not menu or bench_seconds > 0.0)
	match p:
		GameSession.Phase.READY:
			if setup.mode == MatchConfig.MODE_ARENA_TIMED:
				var sec := session.seconds_left()
				overlay.show_banner([["READY", 72, Palette.GOLD], ["%d:%02d" % [sec / 60, sec % 60], 34, Palette.TEXT]])
			else:
				overlay.show_banner([["READY", 72, Palette.GOLD], ["LEVEL %d" % level_no, 34, Palette.TEXT]])
			if session.sim.state.tick == 0:
				sfx.play("start")
		GameSession.Phase.PLAYING:
			overlay.hide_all()
		GameSession.Phase.PAUSED:
			if bench_seconds > 0.0:
				session.resume()
				return
			_show_pause()
		GameSession.Phase.LEVEL_CLEAR:
			overlay.show_banner([["LEVEL %d CLEAR" % (session.cleared_level + 1), 60, Palette.ACCENT],
					["+%s" % Hud._fmt(session.level_bonus), 40, Palette.GOLD],
					["Next: level %d" % level_no, 30, Palette.TEXT]])
		GameSession.Phase.GAME_OVER:
			if bench_seconds > 0.0:
				_restart()
				return
			_new_best = setup.mode == MatchConfig.MODE_CLASSIC and GameSettings.record_score(setup, session.human().score)
			_best = GameSettings.best_for(setup)
			if setup.mode == MatchConfig.MODE_ARENA_TIMED:
				_time_up = 0.0
				overlay.show_banner([["TIME!", 80, Palette.GOLD]])
			else:
				_show_game_over()


func _show_pause() -> void:
	overlay.show_menu("PAUSED", [], [
		["Resume", func() -> void: session.resume()],
		["Restart", _restart],
		["Sound: %s" % ("On" if GameSettings.sound else "Off"), _toggle_sound],
		["Main menu", _to_menu],
	])


## Phase 6 end screens: "victory" for 1st place (or a new Classic best),
## "defeat" otherwise. Captures (tools/phase6/capture.gd) can force one.
var _debug_mood := ""


func debug_show_end(mood: String) -> void:
	_debug_mood = mood
	if setup.mode == MatchConfig.MODE_CLASSIC:
		_new_best = mood == "victory"
	_show_game_over()
	_debug_mood = ""


func _end_mood(won: bool) -> String:
	if _debug_mood != "":
		return _debug_mood
	return "victory" if won else "defeat"


func _show_game_over() -> void:
	var p := session.human()
	var lines: Array = []
	var title := "GAME OVER"
	var mood := ""
	if setup.mode == MatchConfig.MODE_CLASSIC:
		mood = _end_mood(_new_best)
		title = "NEW BEST!" if mood == "victory" else "GAME OVER"
		lines.append(["Score %s" % Hud._fmt(p.score), 44, Palette.TEXT])
		lines.append(["Your best so far" if mood == "victory" else "Best %s" % Hud._fmt(_best), 30, Palette.GOLD])
		lines.append(["Reached level %d  -  %s" % [session.sim.state.level_index + 1, Difficulty.NAMES[setup.difficulty]], 26, Palette.TEXT_DIM])
	elif setup.mode == MatchConfig.MODE_ARENA_TIMED and session.result != null:
		_show_large_results(session.result)
		return
	else:
		var order := session.sim.mode.placements(session.sim)
		mood = _end_mood(order.find(0) == 0)
		title = "VICTORY" if mood == "victory" else "DEFEAT"
		lines.append(["You placed %s of %d" % [_ordinal(order.find(0) + 1), order.size()], 38, Palette.GOLD])
		for i in mini(order.size(), 8):
			var slot := order[i]
			lines.append(["%d. %s  %s" % [i + 1, "You" if slot == 0 else "AI %d" % slot, Hud._fmt(session.sim.state.pacs[slot].score)], 26, Palette.PACS[slot % Palette.PACS.size()]])
	if session.saved_replay_path != "":
		lines.append(["Replay saved", 22, Palette.TEXT_DIM])
	overlay.show_menu(title, lines, [["Play again", _restart], ["Main menu", _to_menu]], null, [], mood)


## Large Arena results (design §6.3), from the final snapshot only: your
## placement ("2nd="), the table of all players (shared ranks "n=", score,
## items), your personal statistics (not used for ranking) and the match
## line. Play again (new seed, same choices), Main menu; Back = Main menu.
func _show_large_results(res: MatchResult) -> void:
	var you := res.row_for(res.human_slot)
	var lines := [["You placed %s%s of %d" % [_ordinal(you["rank"]), "=" if res.is_shared(res.human_slot) else "", res.player_count()], 38, Palette.GOLD]]
	var after := [
		["Your stats: ghosts %d - rivals %d - deaths %d" % [you["ghosts_eaten"], you["rivals_eaten"], you["deaths"]], 24, Palette.TEXT],
		["Ranked by score, then items. Stats do not count.", 20, Palette.TEXT_DIM],
		["%s - Large - %d:%02d%s" % [Difficulty.NAMES[res.difficulty], res.ticks / Simulation.HZ / 60, res.ticks / Simulation.HZ % 60,
				" - Replay saved" if res.replay_path != "" else ""], 22, Palette.TEXT_DIM],
	]
	var mood := _end_mood(you["rank"] == 1)
	overlay.show_menu("VICTORY" if mood == "victory" else "DEFEAT", lines, [["Play again", _restart], ["Main menu", _to_menu]],
			ResultsTable.new(res), after, mood)


static func _ordinal(n: int) -> String:
	match n:
		1: return "1st"
		2: return "2nd"
		3: return "3rd"
	return "%dth" % n


func _toggle_pause() -> void:
	if session.phase == GameSession.Phase.PAUSED:
		session.resume()
	elif session.phase != GameSession.Phase.GAME_OVER:
		session.pause()


func _toggle_sound() -> void:
	GameSettings.sound = not GameSettings.sound
	GameSettings.save_settings()
	sfx.enabled = GameSettings.sound
	if not GameSettings.sound:
		sfx.stop_all()
	_show_pause()


func _restart() -> void:
	_time_up = -1.0
	_last_tick_sec = -1
	session.restart()
	view.bind(session)   # restart() already announced READY (phase_changed)
	_new_best = false
	_layout()


func _to_menu() -> void:
	if session.phase != GameSession.Phase.GAME_OVER:
		session.save_replay()
	get_tree().change_scene_to_file(MENU_SCENE)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			swipe.reset()
			if bench_seconds <= 0.0 and session != null:
				session.pause()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if session == null or bench_seconds > 0.0:
				return   # the performance test handles Back itself
			if session.phase == GameSession.Phase.GAME_OVER:
				_to_menu()
			else:
				_toggle_pause()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_ESCAPE or event.keycode == KEY_P):
		_toggle_pause()
		get_viewport().set_input_as_handled()
