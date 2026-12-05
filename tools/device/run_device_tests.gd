extends SceneTree
## Desktop run of the exact device test plan (same code as the Android app):
##   godot --headless -s tools/device/run_device_tests.gd -- [--fuzz=200] [--out=file.json]


func _initialize() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	var runner := DeviceTestRunner.new(int(args.get("fuzz", "200")), int(args.get("bench", "1800")))
	for i in runner.stages.size():
		var line := runner.run_stage(i)
		if not line.begins_with("Fuzz:") or i == runner.stages.size() - 4:
			print(line)
	var json := JSON.stringify(runner.result, "  ", true)
	if args.has("out"):
		FileAccess.open(args["out"], FileAccess.WRITE).store_string(json)
	print("DEVICE_RESULT " + JSON.stringify(runner.result))
	quit(0 if runner.result["pass"] else 1)
