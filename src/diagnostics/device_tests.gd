extends Control
## On-device test screen (Android). Runs DeviceTestRunner stage by stage,
## shows progress, then saves the JSON report to user://device_results.json,
## prints it to the log as "DEVICE_RESULT {...}" and copies it to the clipboard.

const RESULT_PATH := "user://device_results.json"

var _log: RichTextLabel
var _buttons: HBoxContainer
var _running := false


func _ready() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override("separation", 16)
	add_child(box)
	var title := Label.new()
	title.text = "Device tests (sim v%d)" % SimVersion.SIM_VERSION
	title.add_theme_font_size_override("font_size", 34)
	box.add_child(title)
	_buttons = HBoxContainer.new()
	box.add_child(_buttons)
	_add_button("Quick (200 fuzz seeds)", func() -> void: _run(200))
	_add_button("Extended (1000)", func() -> void: _run(1000))
	_add_button("Back", func() -> void: get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	_log = RichTextLabel.new()
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.add_theme_font_size_override("normal_font_size", 22)
	_log.scroll_following = true
	box.add_child(_log)
	_log.append_text("Keep the screen on. The quick run takes a few minutes.\n")
	if FileAccess.file_exists("user://autorun"):
		# written by tools/android/run_device_tests.sh; may hold a seed count
		var n := FileAccess.get_file_as_string("user://autorun").strip_edges().to_int()
		_run(n if n > 0 else 200)


func _add_button(text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 90)
	b.add_theme_font_size_override("font_size", 26)
	b.pressed.connect(cb)
	_buttons.add_child(b)


func _run(seeds: int) -> void:
	if _running:
		return
	_running = true
	DisplayServer.screen_set_keep_on(true)
	var runner := DeviceTestRunner.new(seeds)
	for i in runner.stages.size():
		await get_tree().process_frame
		var line := runner.run_stage(i)
		if not line.begins_with("Fuzz:") or i == runner.stages.size() - 4 or i % 5 == 0:
			_log.append_text(line + "\n")
	var json := JSON.stringify(runner.result)
	FileAccess.open(RESULT_PATH, FileAccess.WRITE).store_string(json)
	print("DEVICE_RESULT " + json)
	DisplayServer.clipboard_set(json)
	_log.append_text("\nSaved to %s and copied to the clipboard.\n" % ProjectSettings.globalize_path(RESULT_PATH))
	DisplayServer.screen_set_keep_on(false)
	_running = false
