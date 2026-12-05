class_name DeviceTestRunner
extends RefCounted
## Phase 1 device test plan, split into small stages so a UI can stay
## responsive between them. Used by scenes/device_tests.tscn on Android and by
## tools/device/run_device_tests.gd on desktop (identical code and outputs).
##
## Stages: determinism suite vs the golden file, replay verification of every
## scenario, an invariant-fuzz subset, and the simulation benchmark.

const GOLDEN := "res://tests/determinism/golden/sim_v%d.json"
const FUZZ_CHUNK := 10

var fuzz_seeds: int
var bench_ticks: int
var stages: Array[String] = []
var result := {}
var _fuzz_failures: Array = []
var _fuzz_done := 0
var _t0 := 0


func _init(fuzz: int = 200, bench: int = 1800) -> void:
	fuzz_seeds = fuzz
	bench_ticks = bench
	stages = ["info", "determinism", "replay"]
	for i in range(0, fuzz_seeds, FUZZ_CHUNK):
		stages.append("fuzz:%d" % i)
	stages.append_array(["bench_bot", "bench_scripted", "summary"])


## Runs stage `i`; returns a progress line.
func run_stage(i: int) -> String:
	var st := stages[i]
	if st == "info":
		_t0 = Time.get_ticks_msec()
		result["device"] = {
			"model": OS.get_model_name(), "os": OS.get_name(), "os_version": OS.get_version(),
			"arch": Engine.get_architecture_name(), "cpu": OS.get_processor_name(),
			"cores": OS.get_processor_count(), "engine": Engine.get_version_info()["string"],
			"debug_build": OS.is_debug_build(),
		}
		result["sim_version"] = SimVersion.SIM_VERSION
		return "Device: %s, %s %s, %s" % [OS.get_model_name(), OS.get_name(), OS.get_version(), Engine.get_architecture_name()]
	if st == "determinism":
		var t := Time.get_ticks_msec()
		var mismatches: Array = []
		var hashes := {}
		# version 2 scenarios (stamped 2 and 3) against sim_v2.json, the
		# version 3 (mode 2) scenarios against sim_v3.json, the version 4
		# (ghost tiers) scenarios against sim_v4.json
		for run in [["v2", 2, DeterminismSuite.run_all(2)], ["v2@3", 2, DeterminismSuite.run_all(3)], ["v3", 3, DeterminismSuite.run_all_v3()],
				["v4", 4, DeterminismSuite.run_all_v4()]]:
			var actual: Dictionary = run[2]
			var text := FileAccess.get_file_as_string(GOLDEN % run[1])
			var golden = JSON.parse_string(text) if text != "" else null
			if golden == null:
				mismatches.append("golden file sim_v%d missing from the build" % run[1])
				continue
			for name: String in golden["scenarios"]:
				for key in ["level", "ticks_run", "tick_chain", "final", "checkpoints", "scores"]:
					if not actual.has(name) or _norm(actual[name][key]) != _norm(golden["scenarios"][name][key]):
						mismatches.append("%s %s.%s" % [run[0], name, key])
			if run[0] != "v2@3":
				for name: String in actual:
					hashes[name] = {"tick_chain": actual[name]["tick_chain"], "final": actual[name]["final"]}
		result["determinism"] = {"pass": mismatches.is_empty(), "mismatches": mismatches,
			"hashes": hashes, "ms": Time.get_ticks_msec() - t}
		return "Determinism: %s (%d ms)" % ["PASS" if mismatches.is_empty() else "FAIL " + str(mismatches), Time.get_ticks_msec() - t]
	if st == "replay":
		var t := Time.get_ticks_msec()
		var bad: Array = []
		for sc in DeterminismSuite.SCENARIOS + DeterminismSuite.SCENARIOS_V3 + DeterminismSuite.SCENARIOS_V4:
			if not DeterminismSuite.verify_replay_roundtrip(sc):
				bad.append(sc[0])
		result["replay"] = {"pass": bad.is_empty(), "failed": bad, "ms": Time.get_ticks_msec() - t}
		return "Replays: %s" % ("PASS" if bad.is_empty() else "FAIL " + str(bad))
	if st.begins_with("fuzz:"):
		var from := int(st.split(":")[1])
		var t := Time.get_ticks_msec()
		for seed in range(from, mini(from + FUZZ_CHUNK, fuzz_seeds)):
			var r := InvariantFuzz.run_seed(seed)
			_fuzz_done += 1
			if not r["ok"]:
				_fuzz_failures.append(r)
		var f: Dictionary = result.get("fuzz", {"seeds": 0, "ms": 0})
		result["fuzz"] = {"seeds": _fuzz_done, "pass": _fuzz_failures.is_empty(), "failures": _fuzz_failures,
			"ms": f["ms"] + Time.get_ticks_msec() - t}
		return "Fuzz: %d / %d seeds, %d violations" % [_fuzz_done, fuzz_seeds, _fuzz_failures.size()]
	if st.begins_with("bench_"):
		var kind := st.trim_prefix("bench_")
		var b := SimBenchmark.run(bench_ticks, kind)
		result["bench_" + kind] = b
		return "Bench (%s): step p50 %d us, p99 %d us, mean %.0f us; controllers %.0f us" % [kind, b["step_us_p50"], b["step_us_p99"], b["step_us_mean"], b["controllers_us_mean"]]
	# summary
	result["pass"] = result["determinism"]["pass"] and result["replay"]["pass"] and result["fuzz"]["pass"]
	result["within_budget"] = result["bench_bot"]["within_budget"]
	result["total_ms"] = Time.get_ticks_msec() - _t0
	return "RESULT: %s, sim budget %s" % ["PASS" if result["pass"] else "FAIL", "OK" if result["within_budget"] else "EXCEEDED"]


static func _norm(v: Variant) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(v)), "", true)
