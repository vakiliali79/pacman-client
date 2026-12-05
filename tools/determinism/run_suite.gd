extends SceneTree
## godot --headless --path . -s tools/determinism/run_suite.gd -- <out.json> [--v3]
## Prints the suite result as JSON and optionally writes it to a file.
## Without --v3: the sim version 2 scenarios (format of golden/sim_v2.json).
## With --v3: the sim version 3 (mode 2) scenarios (golden/sim_v3.json).
## With --v4: the sim version 4 (ghost tier) scenarios (golden/sim_v4.json).
## The version 2 golden file is never regenerated (design §4.4).


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var v3 := "--v3" in args
	var v4 := "--v4" in args
	var t0 := Time.get_ticks_msec()
	var result := {
		"engine": Engine.get_version_info()["string"],
		"arch": Engine.get_architecture_name(),
		"os": OS.get_name(),
		"sim_version": 4 if v4 else 3 if v3 else 2,
		"scenarios": DeterminismSuite.run_all_v4() if v4 else DeterminismSuite.run_all_v3() if v3 else DeterminismSuite.run_all(2),
	}
	var elapsed := Time.get_ticks_msec() - t0
	var text := JSON.stringify(result, "  ", true)
	print(text)
	print("elapsed_ms=%d" % elapsed)
	for a in args:
		if not a.begins_with("--"):
			var f := FileAccess.open(a, FileAccess.WRITE)
			f.store_string(text)
			break
	quit(0)
