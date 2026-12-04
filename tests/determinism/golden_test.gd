extends TestCase
## Fails if any simulation output changes.
## golden/sim_v2.json: the version 2 scenarios. Never regenerated; they must
##   match when stamped as version 2 and when stamped as version 3.
## golden/sim_v4.json: the version 4 ghost-tier scenarios (--v4).
## golden/sim_v3.json: the mode 2 scenarios of version 3 (independent file):
##   godot --headless --path . -s tools/determinism/run_suite.gd -- out.json --v3

const KEYS := ["level", "ticks_run", "tick_chain", "final", "checkpoints", "scores"]
const KEYS_V3 := ["ended", "end_reason", "items_left", "items_collected", "ranks"]


static func load_golden(version: int) -> Dictionary:
	var path := "res://tests/determinism/golden/sim_v%d.json" % version
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _compare(golden: Dictionary, actual: Dictionary, keys: Array, label: String) -> void:
	check(not golden.is_empty() and golden["scenarios"].size() == actual.size(), "%s: golden file present, same scenarios" % label)
	for name: String in golden.get("scenarios", {}):
		var g: Dictionary = golden["scenarios"][name]
		check(actual.has(name), "%s: scenario %s ran" % [label, name])
		if not actual.has(name):
			continue
		var a: Dictionary = actual[name]
		for key in keys:
			check_eq(_norm(a.get(key)), _norm(g.get(key)), "%s %s.%s (arch %s)" % [label, name, key, Engine.get_architecture_name()])


func test_matches_golden_hashes() -> void:
	_compare(load_golden(2), DeterminismSuite.run_all(2), KEYS, "v2")


## Classic and Small Arena are byte-identical in version 3: every state hash,
## the per-tick chain, checkpoints, scores, events and inputs. ("replay_bytes"
## is the zstd-compressed file size; the version number inside the replay
## changes it by a few bytes, so it is not compared here.)
func test_v2_scenarios_identical_when_stamped_v3() -> void:
	_compare(load_golden(2), DeterminismSuite.run_all(3), KEYS + ["events", "inputs"], "v2 stamped v3")


## Phase 4 (P4): Classic never changes. The v2 Classic scenarios stamped
## version 4 are byte-identical to the v2 golden file.
func test_classic_identical_when_stamped_v4() -> void:
	var golden := load_golden(2)
	var subset := {"scenarios": {}}
	var actual := {}
	for sc in DeterminismSuite.SCENARIOS:
		if sc[1] == MatchConfig.MODE_CLASSIC:
			subset["scenarios"][sc[0]] = golden["scenarios"][sc[0]]
			actual[sc[0]] = DeterminismSuite.run_scenario(sc, 4)
	check(actual.size() >= 1, "Classic scenarios present (%d)" % actual.size())
	_compare(subset, actual, KEYS + ["events", "inputs"], "Classic v2 stamped v4")


func test_matches_golden_hashes_v3() -> void:
	check_eq(int(load_golden(3).get("sim_version", 0)), 3, "sim_v3.json is the version 3 file")
	_compare(load_golden(3), DeterminismSuite.run_all_v3(), KEYS + KEYS_V3, "v3")


## Version 4 (provisional until 0.4.0): Arena scenarios on each ghost tier.
func test_matches_golden_hashes_v4() -> void:
	check_eq(int(load_golden(4).get("sim_version", 0)), 4, "sim_v4.json is the version 4 file")
	_compare(load_golden(4), DeterminismSuite.run_all_v4(), KEYS + KEYS_V3, "v4")


func test_replay_reproduces_run() -> void:
	for sc in DeterminismSuite.SCENARIOS:
		check(DeterminismSuite.verify_replay_roundtrip(sc, 2), "v2 replay mismatch for " + str(sc[0]))
		check(DeterminismSuite.verify_replay_roundtrip(sc, 3), "v3-stamped replay mismatch for " + str(sc[0]))
	for sc in DeterminismSuite.SCENARIOS_V3:
		check(DeterminismSuite.verify_replay_roundtrip(sc, 3), "v3 replay mismatch for " + str(sc[0]))
	for sc in DeterminismSuite.SCENARIOS_V4:
		check(DeterminismSuite.verify_replay_roundtrip(sc, 4), "v4 replay mismatch for " + str(sc[0]))


## JSON numbers parse as floats; normalise both sides through one JSON round trip.
static func _norm(v: Variant) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(v)), "", true)
