extends SceneTree
## Invariant fuzzer CLI:
##   godot --headless -s tools/fuzz/run_fuzz.gd -- --from=0 --count=10000 [--timed | --large]
## --timed: Arena seeds run mode 2 (large_timed) instead of Arena FFA.
## --large: Arena seeds run mode 2 on the Large Arena map (arena:large_v1).
## Prints one FUZZ_RESULT JSON line; exit code 1 if any seed violated an invariant.


func _initialize() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	var from := int(args.get("from", "0"))
	var count := int(args.get("count", "100"))
	var timed := args.has("timed")
	var large := args.has("large")
	var t0 := Time.get_ticks_msec()
	var failures: Array = []
	var ticks := 0
	var events := 0
	var levels := 0
	var by_mode := {0: 0, 1: 0, 2: 0}
	var by_level := {}
	var tuned := 0
	var ended := 0
	for seed in range(from, from + count):
		var r := InvariantFuzz.run_seed(seed, timed, large)
		if not r["ok"]:
			failures.append(r)
			print("VIOLATION seed=%d tick=%d %s" % [seed, r["tick"], r["violation"]])
			continue
		ticks += r["ticks"]
		events += r["events"]
		levels += r["levels_cleared"]
		by_mode[r["mode"]] += 1
		by_level[r["level"]] = by_level.get(r["level"], 0) + 1
		tuned += 1 if r["tuned"] else 0
		ended += 1 if r["ended"] else 0
	var out := {
		"from": from, "count": count, "failures": failures, "ticks": ticks, "events": events,
		"levels_cleared": levels, "classic_seeds": by_mode[0], "ffa_seeds": by_mode[1], "timed_seeds": by_mode[2],
		"by_level": by_level, "tuned_rulesets": tuned, "matches_ended": ended,
		"seconds": (Time.get_ticks_msec() - t0) / 1000.0,
		"arch": Engine.get_architecture_name(), "sim_version": SimVersion.SIM_VERSION,
	}
	print("FUZZ_RESULT " + JSON.stringify(out))
	quit(1 if failures.size() > 0 else 0)
