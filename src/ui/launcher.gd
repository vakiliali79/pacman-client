extends Control
## Development launcher (codename build): offline prototype or device tests.


func _ready() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.add_theme_constant_override("separation", 40)
	box.custom_minimum_size = Vector2(560, 0)
	box.position = Vector2(-280, -260)
	add_child(box)
	var title := Label.new()
	title.text = "Pacman Arena (codename)\nbuild sim v%d" % SimVersion.SIM_VERSION
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	box.add_child(title)
	for item in [["Play offline prototype", "res://scenes/offline_prototype.tscn"], ["Device tests", "res://scenes/device_tests.tscn"]]:
		var b := Button.new()
		b.text = item[0]
		b.custom_minimum_size = Vector2(560, 120)
		b.add_theme_font_size_override("font_size", 32)
		var path: String = item[1]
		b.pressed.connect(func() -> void: get_tree().change_scene_to_file(path))
		box.add_child(b)
	var args := OS.get_cmdline_user_args()
	if "--device-tests" in args:
		_run_headless(args)
	elif FileAccess.file_exists("user://autorun"):
		get_tree().change_scene_to_file.call_deferred("res://scenes/device_tests.tscn")


## Runs the device test plan without UI and quits (exported builds on desktop
## or under qemu: `<binary> --main-pack x.pck --headless -- --device-tests --fuzz=200`).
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
