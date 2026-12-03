extends SceneTree
## godot --headless --path . -s tools/determinism/run_suite.gd -- <out.json>
## Prints the suite result as JSON and optionally writes it to a file.


func _initialize() -> void:
	var t0 := Time.get_ticks_msec()
	var result := {
		"engine": Engine.get_version_info()["string"],
		"arch": Engine.get_architecture_name(),
		"os": OS.get_name(),
		"sim_version": SimVersion.SIM_VERSION,
		"scenarios": DeterminismSuite.run_all(),
	}
	var elapsed := Time.get_ticks_msec() - t0
	var text := JSON.stringify(result, "  ", true)
	print(text)
	print("elapsed_ms=%d" % elapsed)
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		var f := FileAccess.open(args[0], FileAccess.WRITE)
		f.store_string(text)
	quit(0)
