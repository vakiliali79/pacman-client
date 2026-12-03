extends TestCase
## Short invariant-fuzz run on every test run; the 10 000-seed run is
## tools/fuzz/run_parallel.py (results in results/phase1/).


func test_fuzz_first_40_seeds() -> void:
	for seed in 40:
		var r := InvariantFuzz.run_seed(seed)
		check(r["ok"], "seed %d tick %s: %s" % [seed, r.get("tick", -1), r["violation"]])


func test_case_generation_is_deterministic() -> void:
	for seed in [0, 1, 12345]:
		var a := InvariantFuzz.make_case(seed)
		var b := InvariantFuzz.make_case(seed)
		check_eq((a["cfg"] as MatchConfig).to_bytes(), (b["cfg"] as MatchConfig).to_bytes())
		check_eq(a["kinds"], b["kinds"])
		check_eq(a["ticks"], b["ticks"])
