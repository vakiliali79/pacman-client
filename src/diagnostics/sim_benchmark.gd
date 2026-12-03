class_name SimBenchmark
extends RefCounted
## Simulation cost benchmark: one Arena FFA match with 8 pacs and 8 ghosts
## (the Phase 1 budget case). Measures Simulation.step() alone, controller
## decisions separately, and state hashing. Items are refilled when low so the
## match never ends during the measurement.

const BUDGET_US := 1000   ## step() p99 budget on a mid-range phone


static func run(ticks: int = 1800, kind: String = "bot", warmup: int = 150) -> Dictionary:
	var cfg := MatchConfig.new()
	cfg.mode = MatchConfig.MODE_ARENA_FFA
	cfg.seed = 777
	cfg.player_count = 8
	cfg.ghost_count = 8
	cfg.ruleset.match_ticks = 1 << 30
	var sim := Simulation.new(cfg, TestMazes.arena_8p())
	var ctrls: Array[Controller] = []
	for i in 8:
		ctrls.append(SimpleBot.new() if kind == "bot" else ScriptedController.new(i + 1))
	var step_us := PackedInt32Array()
	var decide_total := 0
	var hash_total := 0
	for t in warmup + ticks:
		if sim.state.items_left < 20:
			sim.state.items = sim.level.items.duplicate()
			sim.state.items_left = sim.state.items_initial
		var t0 := Time.get_ticks_usec()
		var f := InputFrame.new(8)
		for i in 8:
			f.set_dir(i, ctrls[i].decide(sim, i))
		var t1 := Time.get_ticks_usec()
		sim.step(f)
		var t2 := Time.get_ticks_usec()
		if t >= warmup:
			step_us.append(t2 - t1)
			decide_total += t1 - t0
			if t % 30 == 0:
				var h0 := Time.get_ticks_usec()
				sim.state.hash_hex()
				hash_total += Time.get_ticks_usec() - h0
	var s := Array(step_us)
	s.sort()
	var total := 0
	for v in s:
		total += v
	var p99: int = s[int(s.size() * 0.99)]
	return {
		"kind": kind, "ticks": ticks, "pacs": 8, "ghosts": 8,
		"step_us_mean": snappedf(float(total) / s.size(), 0.1),
		"step_us_p50": s[s.size() / 2], "step_us_p90": s[int(s.size() * 0.9)],
		"step_us_p99": p99, "step_us_max": s[s.size() - 1],
		"controllers_us_mean": snappedf(float(decide_total) / ticks, 0.1),
		"hash_us_mean": snappedf(float(hash_total) / maxi(1, ticks / 30), 0.1),
		"budget_us": BUDGET_US, "within_budget": p99 <= BUDGET_US,
	}
