extends Control
## Device performance test: plays real game screens on autopilot (rendering,
## effects and sound pipeline included). Fully automatic, no touch needed.
## * Frame-rate runs ("runs"): no input is injected; they give the 60 FPS
##   verdict ("pass").
## * Input runs ("input_runs"), afterwards and separate: synthetic swipes,
##   pushed into the game viewport (no OS-level touches, no emulated mouse
##   clicks, nothing drawn), measure the swipe pipeline: injected ->
##   recognised -> applied on a tick, and swipe-to-tick latency
##   ("swipe_check_pass").
## The JSON report is shown, copied to the clipboard, saved to
## user://perf_results.json and printed to logcat as PERF_RESULT.

const RUNS := [
	{"name": "classic_solo", "mode": "classic", "ai": 0, "seconds": 45.0, "inject": false, "seed": 1000},
	{"name": "arena_1v7", "mode": "arena", "ai": 7, "seconds": 45.0, "inject": false, "seed": 1001},
	# Phase 3.4: Large Arena (mode 2) 1 + 7; the runs above keep their seeds
	{"name": "large_1v7", "mode": "large", "ai": 7, "seconds": 45.0, "inject": false, "seed": 1004},
	# Phase 4.7: Large Arena 1 + 7 Expert bots, Hard ghosts (tier 2), a full
	# 3:00 match: frame pacing, tick cost (simulation + bots), memory and
	# (where readable) temperature over time. Not shortened by --perf-seconds.
	{"name": "large_1v7_expert_full", "mode": "large", "ai": 7, "seconds": 180.0, "inject": false, "seed": 1005,
			"skill": BotProfile.Skill.EXPERT, "difficulty": Difficulty.HARD, "full": true},
	{"name": "input_classic", "mode": "classic", "ai": 0, "seconds": 10.0, "inject": true, "seed": 1002},
	{"name": "input_arena", "mode": "arena", "ai": 7, "seconds": 10.0, "inject": true, "seed": 1003},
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
	mouse_filter = Control.MOUSE_FILTER_IGNORE   # never in the way of the game screen
	var seconds := -1.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--perf-seconds="):
			seconds = a.trim_prefix("--perf-seconds=").to_float()
	if seconds > 0.0:
		for r in _runs:
			if not r.get("full", false):
				r["seconds"] = seconds
	_results = {"device": PerfProbe.device_info(), "runs": {}, "input_runs": {}}
	_next()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")   # abort


func _next() -> void:
	if _index >= _runs.size():
		_finish()
		return
	var r: Dictionary = _runs[_index]
	var setup: GameSetup
	match r["mode"]:
		"classic": setup = GameSetup.classic(Difficulty.NORMAL)
		"large": setup = GameSetup.arena_large(r.get("difficulty", Difficulty.NORMAL), r["ai"])
		_: setup = GameSetup.arena(Difficulty.NORMAL, r["ai"])
	setup.seed = r.get("seed", 1000 + _index)
	if r.has("skill"):
		setup.bot_skill = r["skill"]
	_screen = GameScreen.new()
	_screen.setup = setup
	_screen.bench_seconds = r["seconds"]
	_screen.bench_inject = r["inject"]
	_screen.finished.connect(_on_run_done)
	add_child(_screen)


func _on_run_done(summary: Dictionary) -> void:
	var r: Dictionary = _runs[_index]
	if r["inject"]:
		# every injected swipe is recognised, most reach a tick (swipes during
		# READY or a level-clear banner merge into the first tick after it),
		# and no mouse clicks were generated
		summary["swipe_check_pass"] = summary["swipes_injected"] > 0 \
				and summary["swipes_recognized"] >= summary["swipes_injected"] \
				and summary["swipes_measured"] >= int(summary["swipes_recognized"] * 0.7) \
				and summary["mouse_clicks_seen"] == 0
		_results["input_runs"][r["name"]] = summary
	else:
		summary["target_fps"] = 60
		summary["pass_60fps"] = summary["fps_avg"] >= 57.0 and summary["frame_ms_p95"] <= 20.0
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
	for k in _results["input_runs"]:
		swipes_ok = swipes_ok and _results["input_runs"][k]["swipe_check_pass"]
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
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED   # wrap, never cut lines off
	add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 14)
	scroll.add_child(box)
	box.add_child(UiTheme.label("PERFORMANCE: %s" % ("PASS" if ok else "BELOW 60 FPS"), 40, Palette.ACCENT if ok else Palette.WARN))
	for k in _results["runs"]:
		var s: Dictionary = _results["runs"][k]
		box.add_child(UiTheme.label("%s: %.1f fps, frame p95 %.1f ms, p99 %.1f ms, >25 ms %.2f %%; tick %.2f ms (sim %.2f + AI %.2f, AI p99 %.2f); memory %.0f MB" % [k, s["fps_avg"], s["frame_ms_p95"], s["frame_ms_p99"], s["frames_over_25ms_pct"],
				s["tick_ms_avg"], s["sim_step_ms_avg"], s["ai_ms_avg"], s["ai_ms_p99"], s["mem_static_peak_mb"]], 24, Palette.TEXT))
	box.add_child(UiTheme.label("INPUT PIPELINE: %s" % ("OK" if swipes_ok else "CHECK FAILED"), 30, Palette.ACCENT if swipes_ok else Palette.WARN))
	for k in _results["input_runs"]:
		var s: Dictionary = _results["input_runs"][k]
		box.add_child(UiTheme.label("%s: swipes %d injected, %d recognised, %d applied, %.1f ms avg, %d mouse clicks" % [k, s["swipes_injected"], s["swipes_recognized"], s["swipes_measured"], s["swipe_to_tick_ms_avg"], s["mouse_clicks_seen"]], 22, Palette.TEXT if s["swipe_check_pass"] else Palette.WARN))
	box.add_child(UiTheme.label("Report copied to the clipboard.", 22, Palette.TEXT_DIM))
	for c in box.get_children():
		(c as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var l := UiTheme.label(json, 16, Palette.TEXT_DIM)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	box.add_child(l)
	box.add_child(UiTheme.button("Back", func() -> void: get_tree().change_scene_to_file("res://scenes/main_menu.tscn")))
	if "--quit-after-perf" in OS.get_cmdline_user_args():
		get_tree().quit(0 if ok else 2)
