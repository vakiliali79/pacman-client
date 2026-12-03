extends Control
## Device performance test: plays real game screens on autopilot (rendering,
## effects and sound pipeline included) and records frame times. The JSON
## report is shown, copied to the clipboard, saved to
## user://perf_results.json and printed to logcat as PERF_RESULT.

const RUNS := [
	{"name": "classic_solo", "mode": "classic", "ai": 0, "seconds": 45.0},
	{"name": "arena_1v7", "mode": "arena", "ai": 7, "seconds": 45.0},
]

var _runs: Array = RUNS.duplicate(true)
var _results := {}
var _index := 0
var _screen: GameScreen
var _info := UiTheme.label("", 24, Palette.TEXT)


func _ready() -> void:
	theme = UiTheme.get_theme()
	OS.low_processor_usage_mode = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE   # let swipes through to the game screen
	var seconds := -1.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--perf-seconds="):
			seconds = a.trim_prefix("--perf-seconds=").to_float()
	if seconds > 0.0:
		for r in _runs:
			r["seconds"] = seconds
	_results = {"device": PerfProbe.device_info(), "runs": {}}
	_next()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")   # abort


func _next() -> void:
	if _index >= _runs.size():
		_finish()
		return
	var r: Dictionary = _runs[_index]
	var setup := GameSetup.classic(Difficulty.NORMAL) if r["mode"] == "classic" else GameSetup.arena(Difficulty.NORMAL, r["ai"])
	setup.seed = 1000 + _index
	_screen = GameScreen.new()
	_screen.setup = setup
	_screen.bench_seconds = r["seconds"]
	_screen.finished.connect(_on_run_done)
	add_child(_screen)


func _on_run_done(summary: Dictionary) -> void:
	var r: Dictionary = _runs[_index]
	summary["target_fps"] = 60
	summary["pass_60fps"] = summary["fps_avg"] >= 57.0 and summary["frame_ms_p95"] <= 20.0
	# instrumentation check (separate from the FPS verdict): every injected
	# swipe is recognised, and most reach a tick (swipes during READY or a
	# level-clear banner are merged into the first tick after it)
	summary["swipe_check_pass"] = summary["swipes_injected"] > 0 \
			and summary["swipes_recognized"] >= summary["swipes_injected"] \
			and summary["swipes_measured"] >= int(summary["swipes_recognized"] * 0.7)
	_results["runs"][r["name"]] = summary
	_screen.queue_free()
	_screen = null
	_index += 1
	_next.call_deferred()


func _finish() -> void:
	var ok := true
	for k in _results["runs"]:
		ok = ok and _results["runs"][k]["pass_60fps"]
	_results["pass"] = ok
	var swipes_ok := true
	for k in _results["runs"]:
		swipes_ok = swipes_ok and _results["runs"][k]["swipe_check_pass"]
	_results["swipe_check_pass"] = swipes_ok
	var json := JSON.stringify(_results, " ")
	print("PERF_RESULT " + JSON.stringify(_results))
	var f := FileAccess.open("user://perf_results.json", FileAccess.WRITE)
	if f != null:
		f.store_string(json)
		f.close()
	DisplayServer.clipboard_set(json)
	OS.low_processor_usage_mode = true
	var bg := ColorRect.new()
	bg.color = Palette.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 14)
	scroll.add_child(box)
	box.add_child(UiTheme.label("PERFORMANCE: %s" % ("PASS" if ok else "BELOW 60 FPS"), 40, Palette.ACCENT if ok else Palette.WARN))
	for k in _results["runs"]:
		var s: Dictionary = _results["runs"][k]
		box.add_child(UiTheme.label("%s: %.1f fps, frame p95 %.1f ms, p99 %.1f ms, >25 ms %.2f %%" % [k, s["fps_avg"], s["frame_ms_p95"], s["frame_ms_p99"], s["frames_over_25ms_pct"]], 24, Palette.TEXT))
		box.add_child(UiTheme.label("  swipes %d injected, %d recognised, %d applied, %.1f ms avg -> %s" % [s["swipes_injected"], s["swipes_recognized"], s["swipes_measured"], s["swipe_to_tick_ms_avg"], "OK" if s["swipe_check_pass"] else "CHECK FAILED"], 22, Palette.TEXT if s["swipe_check_pass"] else Palette.WARN))
	box.add_child(UiTheme.label("Report copied to the clipboard.", 22, Palette.TEXT_DIM))
	var l := UiTheme.label(json, 16, Palette.TEXT_DIM)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	box.add_child(l)
	box.add_child(UiTheme.button("Back", func() -> void: get_tree().change_scene_to_file("res://scenes/main_menu.tscn")))
	if "--quit-after-perf" in OS.get_cmdline_user_args():
		get_tree().quit(0 if ok else 2)
