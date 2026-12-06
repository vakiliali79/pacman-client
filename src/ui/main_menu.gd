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
## Phase 6 animated background (MenuBackdrop).
var backdrop: MenuBackdrop
## Wordmark text. Codename: the public title is still to be decided (IP review).
const TITLE := "PACMAN ARENA"
var _online_loading := false
var _meta_screen := ""          ## Phase 7 screen shown: "progress", "friends", "account" or ""
var _friends_loaded := false


func _ready() -> void:
	GameSettings.load_settings()
	GameSettings.apply_orientation()
	theme = UiTheme.get_theme()
	OS.low_processor_usage_mode = true
	var bg := ColorRect.new()
	bg.color = Palette.BG_DEEP
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	backdrop = MenuBackdrop.new()
	add_child(backdrop)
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
	OnlineMenu.build_profile(_root, s, p, _back, {"progress": _show_progress, "friends": _show_friends.bind({}),
			"account": _show_account.bind(false)})


# --- Phase 7 screens: progress, friends, account ---------------------------------

func _back_to_profile() -> void:
	_show_online()


func _show_progress() -> void:
	_clear()
	var prog := Online.progress(get_tree())
	var runs := Online.runs(get_tree())
	_meta_screen = "progress"
	MetaMenu.build_progress(_root, prog, runs, _back_to_profile)
	var s := Online.service(get_tree())
	s.run(func() -> void:
		await runs.sync()
		await prog.fetch()
		if _meta_screen == "progress" and is_inside_tree():
			_clear()
			_meta_screen = "progress"
			MetaMenu.build_progress(_root, prog, runs, _back_to_profile))


func _show_friends(viewing: Dictionary = {}) -> void:
	_clear()
	var social := Online.social(get_tree())
	var code := str(Online.profile(get_tree()).profile.get("username", ""))
	_meta_screen = "friends"
	var rebuild := func(v: Dictionary) -> void:
		if _meta_screen == "friends" and is_inside_tree():
			_show_friends(v)
	MetaMenu.build_friends(_root, social, code, _back_to_profile, rebuild, viewing)
	if viewing.is_empty() and not _friends_loaded:
		_friends_loaded = true
		Online.service(get_tree()).run(func() -> void:
			await social.fetch()
			rebuild.call({})
			_friends_loaded = false)


func _show_account(confirm_delete: bool = false) -> void:
	_clear()
	var acc := Online.account(get_tree())
	_meta_screen = "account"
	MetaMenu.build_account(_root, acc, _back_to_profile, func(c: bool) -> void:
		if not is_inside_tree():
			return
		if not c and not confirm_delete:
			_show_online()   # after a deletion: back to the (new) profile
		else:
			_show_account(c), confirm_delete)


func _clear() -> void:
	_online_screen_open = false
	_meta_screen = ""
	for c in _root.get_children():
		c.queue_free()


func _title() -> void:
	var logo := MenuLogo.new()
	logo.title = TITLE
	logo.custom_minimum_size = Vector2(600, 300)
	_root.add_child(logo)
	_root.add_child(UiTheme.label("codename build  -  sim v%d" % SimVersion.SIM_VERSION, 20, Palette.TEXT_DIM))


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


## Title art (Phase 6): the neon wordmark over a chase - the player drone
## followed by the four enemies - that loops across the panel. Animation is
## capped like the backdrop (30 fps, stops after 30 s without input).
class MenuLogo extends Control:
	var title := "PACMAN ARENA"
	var _t := 0.0
	var _acc := 0.0
	var _idle := 0.0

	func _ready() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _input(event: InputEvent) -> void:
		if event is InputEventScreenTouch or event is InputEventMouseButton:
			_idle = 0.0

	func _process(delta: float) -> void:
		_idle += delta
		if _idle > MenuBackdrop.IDLE_STOP:
			return
		_t += delta
		_acc += delta
		if _acc >= 1.0 / MenuBackdrop.AMBIENT_FPS:
			_acc = 0.0
			queue_redraw()

	func _draw() -> void:
		var c := size / 2.0
		# wordmark: two words stacked, layered neon outline
		var font := Art.font("title")
		var words := title.split(" ", false)
		var fs := 92 if words.size() > 1 else 110
		var pulse := 0.5 + 0.5 * sin(_t * 1.6)
		var y0 := 96.0
		for wi in words.size():
			var wtxt: String = words[wi]
			var fsz := fs if wi == 0 else int(fs * 0.78)
			var w := font.get_string_size(wtxt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
			var at := Vector2(c.x - w / 2.0, y0 + wi * fs * 0.92)
			var glow := Palette.MAGENTA if wi == 0 else Palette.ELECTRIC
			for k in 3:
				draw_string_outline(font, at, wtxt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, 16 - k * 5, Color(glow, (0.10 + 0.06 * pulse) * (k + 1)))
			draw_string_outline(font, at, wtxt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, 4, glow.lightened(0.3))
			draw_string(font, at, wtxt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Palette.TEXT)
		# chase lane
		var lane := size.y - 46.0
		var cell := 64.0
		var span := size.x + 520.0
		var x := fmod(_t * 150.0, span) - 120.0
		for i in 10:
			var px := 20.0 + i * (size.x - 40.0) / 9.0
			if px > x + 24.0 or px < x - 560.0:
				Art.draw(self, "fx_glow", Vector2(px, lane), 34.0, Color(Palette.GOLD, 0.45))
				Art.draw(self, "fx_spark", Vector2(px, lane), 14.0, Palette.PELLET)
		var f := int(_t * 14.0) % 6
		Art.draw(self, "player_body_%d" % f, Vector2(x, lane), cell * 1.8, Palette.PACS[0])
		Art.draw(self, "player_detail_%d" % f, Vector2(x, lane), cell * 1.8)
		for e in 4:
			var ex := x - 120.0 - e * 92.0
			var ec := Vector2(ex, lane + sin(_t * 5.0 + e) * 4.0)
			Art.draw(self, "enemy_%d_%d" % [e, (int(_t * 10.0) + e * 2) % 6], ec, cell * 1.6)
			Art.draw(self, "eye_white", ec, cell * 0.14 * 2.0 / 0.9)
			Art.draw(self, "eye_pupil", ec + Vector2(cell * 0.06, 0), cell * 0.14 / 0.9)
