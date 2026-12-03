extends TestCase
## Fails if any simulation output changes. If the change is intentional, bump
## SimVersion.SIM_VERSION and regenerate the golden file:
##   godot --headless --path . -s tools/determinism/run_suite.gd -- out.json


func test_matches_golden_hashes() -> void:
	var path := "res://tests/determinism/golden/sim_v%d.json" % SimVersion.SIM_VERSION
	var golden: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(golden != null, "missing golden file " + path)
	var actual := DeterminismSuite.run_all()
	for name: String in golden["scenarios"]:
		var g: Dictionary = golden["scenarios"][name]
		var a: Dictionary = actual[name]
		for key in ["level", "ticks_run", "tick_chain", "final", "checkpoints", "scores"]:
			check_eq(_norm(a[key]), _norm(g[key]), "%s.%s (arch %s)" % [name, key, Engine.get_architecture_name()])


func test_replay_reproduces_run() -> void:
	for sc in DeterminismSuite.SCENARIOS:
		check(DeterminismSuite.verify_replay_roundtrip(sc), "replay mismatch for " + str(sc[0]))


## JSON numbers parse as floats; normalise both sides through one JSON round trip.
static func _norm(v: Variant) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(v)), "", true)
