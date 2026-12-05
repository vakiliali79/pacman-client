extends SceneTree
## Headless test runner:
##   godot --headless --path . -s tests/run_tests.gd [-- filter]
## Discovers *_test.gd in tests/unit, tests/integration and tests/determinism.
## Exit code 0 = all passed.

const DIRS := ["res://tests/unit", "res://tests/integration", "res://tests/determinism"]


## Counts engine and script errors so a test that hits a runtime error fails
## even though GDScript continues after it.
class ErrorCounter extends Logger:
	var count := 0
	var last := ""

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtrace: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		count += 1
		last = "%s (%s:%d %s)" % [rationale if rationale != "" else code, file, line, function]


func _initialize() -> void:
	var filter := ""
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		filter = args[0]
	var passed := 0
	var failed := 0
	var t0 := Time.get_ticks_msec()
	var errors := ErrorCounter.new()
	OS.add_logger(errors)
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
			if script == null or not script.can_instantiate():
				failed += 1
				print("  FAIL %s: script failed to load" % f)
				continue
			for m in script.get_script_method_list():
				var name: String = m["name"]
				if not name.begins_with("test_") or (filter != "" and not (f + ":" + name).contains(filter)):
					continue
				var inst: TestCase = script.new()
				var ts := Time.get_ticks_usec()
				var errors_before := errors.count
				inst.call(name)
				if not inst.finished:
					inst.failures.append("test suspended (await) before it finished")
				if errors.count > errors_before:
					inst.failures.append("%d runtime error(s), last: %s" % [errors.count - errors_before, errors.last])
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
