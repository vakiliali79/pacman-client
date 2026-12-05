extends Control
## Main menu: Classic, Arena vs AI, online profile, settings, performance
## test and device tests. Menus run in low-processor mode (redraw only on change) to save
## battery.
##
## Command line (desktop / qemu exports):
##   -- --device-tests [--fuzz=N]   run the Phase 1 device test plan headless
## On a phone, user://autorun (device tests) or user://autorun_perf
## (performance test), written by the adb scripts, starts those directly.

const ARENA_MAPS := ["Large - 3:00", "Small - classic"]

var _root := VBoxContainer.new()
## Arena setup labels that follow the choices (player count, rule summary).
var arena_players: Label
var arena_rules: Label
## Online status line on the main screen (Phase 5.7); null elsewhere.
var online_status: Label
var _online_screen_open := false
var _online_loading := false


func _ready() -> void:
	GameSettings.load_settings()
	GameSettings.apply_orientation()
	theme = UiTheme.get_theme()
	OS.low_processor_usage_mode = true
	var bg := ColorRect.new()
	bg.color = Palette.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	_root.custom_minimum_size = Vector2(600, 0)
	_root.add_theme_constant_override("separation", 22)
	center.add_child(_root)
	var args := OS.get_cmdline_user_args()
	if "--device-tests" in args:
		_run_headless(args)
		return
	if FileAccess.file_exists("user://autorun"):
		get_tree().change_scene_to_file.call_deferred("res://scenes/device_tests.tscn")
		return
	if FileAccess.file_exists("user://autorun_perf"):
		DirAccess.remove_absolute("user://autorun_perf")
		get_tree().change_scene_to_file.call_deferred("res://scenes/perf_test.tscn")
		return
	_show_main()
	_start_online()


## Signs in in the background; offline play never waits for it. The menu
## only listens to the service's signals (disconnected when it is freed).
func _start_online() -> void:
	var s := Online.service(get_tree())
	var p := Online.profile(get_tree())
	if not s.state_changed.is_connected(_on_online_state):
		s.state_changed.connect(_on_online_state)
		p.changed.connect(_on_profile_loaded)
		p.failed.connect(_on_profile_failed)
	Online.ensure_started(get_tree())
	_update_online_status()


func _on_online_state(_state: int) -> void:
	_update_online_status()
	if _online_screen_open:
		_show_online()


## Rebuilds the profile screen only when it was waiting for the profile, so
## a save does not wipe the "Saved" message.
func _on_profile_loaded(_profile: Dictionary) -> void:
	_update_online_status()
	if _online_screen_open and _online_loading:
		_show_online()


func _on_profile_failed(message: String) -> void:
	if _online_screen_open and _online_loading:
		_clear()
		_root.add_child(UiTheme.label("ONLINE PROFILE", 56, Palette.ACCENT))
		_root.add_child(UiTheme.label("Could not load the profile:\n" + message, 24, Palette.ACCENT))
		_root.add_child(UiTheme.button("Back", _back, 80))


func _update_online_status() -> void:
	if is_instance_valid(online_status):
		var s := Online.service(get_tree())
		online_status.text = OnlineMenu.status_text(s, Online.profile(get_tree()))
		online_status.add_theme_color_override("font_color", OnlineMenu.status_color(s))


## Rebuilt when the service state or the profile changes while it is open.
func _show_online() -> void:
	_clear()
	var s := Online.service(get_tree())
	var p := Online.profile(get_tree())
	_online_screen_open = true
	_online_loading = s.is_online() and p.profile.is_empty()
	if _online_loading:
		_root.add_child(UiTheme.label("ONLINE PROFILE", 56, Palette.ACCENT))
		_root.add_child(UiTheme.label("Loading...", 26, Palette.TEXT_DIM))
		_root.add_child(UiTheme.button("Back", _back, 80))
		s.run(p.fetch) # no start(): that would change the state and rebuild this screen
		return
	OnlineMenu.build_profile(_root, s, p, _back)


func _clear() -> void:
	_online_screen_open = false
	for c in _root.get_children():
		c.queue_free()


func _title() -> void:
	var logo := MenuLogo.new()
	logo.custom_minimum_size = Vector2(600, 200)
	_root.add_child(logo)
	_root.add_child(UiTheme.label("PACMAN ARENA", 64, Palette.ACCENT))
	_root.add_child(UiTheme.label("codename build  -  sim v%d" % SimVersion.SIM_VERSION, 22, Palette.TEXT_DIM))


func _show_main() -> void:
	_clear()
	_title()
	_root.add_child(UiTheme.button("Classic", _show_classic, 110))
	_root.add_child(UiTheme.button("Arena vs AI", _show_arena, 110))
	_root.add_child(UiTheme.button("Online profile", _show_online, 90))
	_root.add_child(UiTheme.button("Settings", _show_settings))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	for b in [UiTheme.button("Performance test", func() -> void: get_tree().change_scene_to_file("res://scenes/perf_test.tscn"), 80),
			UiTheme.button("Device tests", func() -> void: get_tree().change_scene_to_file("res://scenes/device_tests.tscn"), 80)]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 24)
		row.add_child(b)
	_root.add_child(row)
	var best := GameSettings.best_for(GameSetup.classic(GameSettings.difficulty))
	if best > 0:
		_root.add_child(UiTheme.label("Best (Classic, %s): %s" % [Difficulty.NAMES[GameSettings.difficulty], Hud._fmt(best)], 24, Palette.GOLD))
	online_status = UiTheme.label("", 22, Palette.TEXT_DIM)
	_root.add_child(online_status)
	_update_online_status()


func _show_classic() -> void:
	_clear()
	_root.add_child(UiTheme.label("CLASSIC", 56, Palette.ACCENT))
	_root.add_child(UiTheme.label("Clear the maze, avoid the mines, chain power-ups.\n3 lives, extra life every 10 000.", 24, Palette.TEXT_DIM))
	_root.add_child(UiTheme.choice("Difficulty", Difficulty.NAMES, GameSettings.difficulty, func(i: int) -> void: GameSettings.difficulty = i))
	_root.add_child(UiTheme.choice("AI rivals in the maze", ["None", "1", "2", "3"], GameSettings.classic_rivals, func(i: int) -> void: GameSettings.classic_rivals = i))
	_root.add_child(UiTheme.button("Start", func() -> void:
		_start(GameSetup.classic(GameSettings.difficulty, GameSettings.classic_rivals)), 110))
	_root.add_child(UiTheme.button("Back", _back, 80))


## Arena setup (design §6.1): map (Large · 3:00 or Small · classic rules),
## difficulty and AI opponents (1 + 1..7 = up to 8 players). The choices
## persist in GameSettings; Start builds the matching GameSetup.
func _show_arena() -> void:
	_clear()
	_root.add_child(UiTheme.label("ARENA vs AI", 56, Palette.ACCENT))
	_root.add_child(UiTheme.label("Free-for-all. Power up to hunt rivals.", 24, Palette.TEXT_DIM))
	_root.add_child(UiTheme.choice("Map", ARENA_MAPS, GameSettings.arena_map, func(i: int) -> void:
		GameSettings.arena_map = i
		_update_arena_text()))
	_root.add_child(UiTheme.choice("Difficulty", Difficulty.NAMES, GameSettings.difficulty, func(i: int) -> void: GameSettings.difficulty = i))
	_root.add_child(UiTheme.choice("AI skill", BotProfile.SKILL_NAMES, GameSettings.arena_ai_skill, func(i: int) -> void: GameSettings.arena_ai_skill = i))
	_root.add_child(UiTheme.choice("AI opponents", ["1", "2", "3", "4", "5", "6", "7"], GameSettings.arena_bots - 1, func(i: int) -> void:
		GameSettings.arena_bots = i + 1
		_update_arena_text()))
	arena_players = UiTheme.label("", 28, Palette.TEXT)
	_root.add_child(arena_players)
	arena_rules = UiTheme.label("", 24, Palette.TEXT_DIM)
	_root.add_child(arena_rules)
	_update_arena_text()
	var start := UiTheme.button("Start", func() -> void: _start(GameSettings.arena_setup()), 110)
	_root.add_child(start)
	_root.add_child(UiTheme.button("Back", _back, 80))
	start.grab_focus.call_deferred()   # D-pad / keys: Start is the default, up selects options


## Arena setup: the player count and the rule summary follow the choices.
func _update_arena_text() -> void:
	var n := GameSettings.arena_bots + 1
	arena_players.text = "%d players: you + %d AI" % [n, GameSettings.arena_bots]
	if GameSettings.arena_map == GameSettings.ARENA_LARGE:
		arena_rules.text = "3 minutes - highest score wins\nties: most items collected"
	else:
		arena_rules.text = "Classic rules: ends when the maze\nis empty or at 3:00"


func _show_settings() -> void:
	_clear()
	_root.add_child(UiTheme.label("SETTINGS", 56, Palette.ACCENT))
	_root.add_child(UiTheme.choice("Controls", ["Swipe", "Swipe + D-pad"], GameSettings.controls, func(i: int) -> void: GameSettings.controls = i))
	_root.add_child(UiTheme.choice("Swipe sensitivity", ["Low", "Medium", "High"], GameSettings.swipe_sensitivity, func(i: int) -> void: GameSettings.swipe_sensitivity = i))
	_root.add_child(UiTheme.choice("Sound", ["Off", "On"], int(GameSettings.sound), func(i: int) -> void: GameSettings.sound = i == 1))
	_root.add_child(UiTheme.choice("Vibration", ["Off", "On"], int(GameSettings.vibration), func(i: int) -> void: GameSettings.vibration = i == 1))
	_root.add_child(UiTheme.choice("FPS overlay", ["Off", "On"], int(GameSettings.show_fps), func(i: int) -> void: GameSettings.show_fps = i == 1))
	_root.add_child(UiTheme.choice("Screen rotation", ["Portrait", "Auto"], int(GameSettings.auto_rotate), func(i: int) -> void:
		GameSettings.auto_rotate = i == 1
		GameSettings.apply_orientation()))
	OnlineMenu.build_server_settings(_root, func() -> void:
		Online.reset(get_tree())
		_start_online())
	_root.add_child(UiTheme.button("Back", _back, 80))


func _back() -> void:
	GameSettings.save_settings()
	_show_main()


func _start(setup: GameSetup) -> void:
	GameSettings.save_settings()
	setup.seed = randi() & 0x7FFFFFFF   # any seed: the replay stores it
	GameScreen.next_setup = setup
	get_tree().change_scene_to_file("res://scenes/game.tscn")


func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_GO_BACK_REQUEST:
		return
	if _root.get_child_count() > 0 and not (_root.get_child(0) is MenuLogo):
		_back()
	else:
		get_tree().quit()   # Back on the main menu leaves the app


## Runs the device test plan without UI and quits (exported builds on desktop
## or under qemu: `<binary> --headless -- --device-tests --fuzz=200`).
func _run_headless(args: PackedStringArray) -> void:
	var fuzz := 200
	for a in args:
		if a.begins_with("--fuzz="):
			fuzz = a.trim_prefix("--fuzz=").to_int()
	var runner := DeviceTestRunner.new(fuzz)
	for i in runner.stages.size():
		var line := runner.run_stage(i)
		if not line.begins_with("Fuzz:") or i == runner.stages.size() - 4:
			print(line)
	print("DEVICE_RESULT " + JSON.stringify(runner.result))
	get_tree().quit(0 if runner.result["pass"] else 1)


## Animated title art: the player drone being chased by a mine. Runs one
## pass across the screen, then stays still (menus redraw only on change).
class MenuLogo extends Control:
	var _t := 0.0

	func _process(delta: float) -> void:
		if _t > 6.0:
			return
		_t = minf(_t + delta, 6.01)
		queue_redraw()

	func _draw() -> void:
		var c := size / 2.0
		var cell := 80.0
		var x := minf(_t * 160.0 - 150.0, size.x * 0.5 + 150.0)
		for i in 9:
			var px := c.x - 280.0 + i * 70.0
			if px > x + 20.0:
				draw_circle(Vector2(px, c.y), 7.0, Palette.PELLET)
		var body := Rect2(Vector2(x, c.y) - Vector2(0.36, 0.36) * cell, Vector2(0.72, 0.72) * cell)
		draw_rect(body, Palette.PACS[0])
		draw_rect(Rect2(Vector2(x + 0.02 * cell, c.y - 0.25 * cell), Vector2(0.26, 0.5) * cell), Color(Palette.BG, 0.85))
		draw_circle(Vector2(x + 0.18 * cell, c.y), 0.085 * cell, Color.WHITE)
		var gx := x - 130.0
		var pts := PackedVector2Array()
		for i in 16:
			var a := i * TAU / 16.0 + _t * 2.0
			pts.append(Vector2(gx, c.y) + Vector2(cos(a), sin(a)) * (0.42 if i % 2 == 0 else 0.31) * cell)
		draw_colored_polygon(pts, Palette.ENEMIES[0])
		draw_circle(Vector2(gx, c.y), 0.16 * cell, Color.WHITE)
		draw_circle(Vector2(gx + 0.07 * cell, c.y), 0.08 * cell, Palette.BG)
