extends SceneTree
## Headless test runner:
##   godot --headless --path . -s tests/run_tests.gd [-- filter]
## Discovers tests/unit/*_test.gd and tests/determinism/*_test.gd.
## Exit code 0 = all passed.

const DIRS := ["res://tests/unit", "res://tests/determinism"]


func _initialize() -> void:
	var filter := ""
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		filter = args[0]
	var passed := 0
	var failed := 0
	var t0 := Time.get_ticks_msec()
	for dir_path in DIRS:
		var dir := DirAccess.open(dir_path)
		if dir == null:
			continue
		var files := Array(dir.get_files())
		files.sort()
		for f: String in files:
			if not f.ends_with("_test.gd"):
				continue
			var script: GDScript = load(dir_path + "/" + f)
			for m in script.get_script_method_list():
				var name: String = m["name"]
				if not name.begins_with("test_") or (filter != "" and not (f + ":" + name).contains(filter)):
					continue
				var inst: TestCase = script.new()
				var ts := Time.get_ticks_usec()
				inst.call(name)
				var ms := (Time.get_ticks_usec() - ts) / 1000.0
				if inst.failures.is_empty():
					passed += 1
					print("  PASS %s:%s (%.1f ms)" % [f, name, ms])
				else:
					failed += 1
					print("  FAIL %s:%s" % [f, name])
					for msg in inst.failures:
						print("       - " + msg)
	print("\n%d passed, %d failed in %d ms (engine %s, arch %s)" % [passed, failed, Time.get_ticks_msec() - t0, Engine.get_version_info()["string"], Engine.get_architecture_name()])
	quit(1 if failed > 0 else 0)
