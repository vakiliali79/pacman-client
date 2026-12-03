extends SceneTree
## In-process simulation benchmark (no network):
##   godot --headless --path . -s tools/bench/sim_bench.gd -- --matches=32 --ticks=900 --kind=human|bot
## Measures CPU time per match-tick and memory per match. "human" = 8 scripted
## input streams (what a real online match costs: inputs arrive from the
## network); "bot" = 8 server-side bots (worst case: bot back-fill).


func _initialize() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	var n := int(args.get("matches", "32"))
	var ticks := int(args.get("ticks", "900"))
	var kind: String = args.get("kind", "human")
	var mem0 := OS.get_static_memory_usage()
	var sims: Array[Simulation] = []
	var ctrls: Array = []
	for m in n:
		var cfg := MatchConfig.new()
		cfg.seed = 5000 + m
		cfg.player_count = 8
		cfg.ghost_count = 4
		var sim := Simulation.new(cfg, TestMazes.arena_8p())
		sims.append(sim)
		var cs: Array[Controller] = []
		for i in 8:
			cs.append(SimpleBot.new() if kind == "bot" else ScriptedController.new(m * 100 + i))
		ctrls.append(cs)
	var mem1 := OS.get_static_memory_usage()
	var per_tick := PackedInt32Array()
	var snap_bytes := 0
	var t_start := Time.get_ticks_usec()
	for t in ticks:
		var t0 := Time.get_ticks_usec()
		for m in n:
			var sim := sims[m]
			var f := InputFrame.new(8)
			var cs: Array = ctrls[m]
			for i in 8:
				f.set_dir(i, (cs[i] as Controller).decide(sim, i))
			sim.step(f)
			snap_bytes = NetMsg.snapshot(sim, 0).size()   # include snapshot encoding cost
		per_tick.append(Time.get_ticks_usec() - t0)
	var total := Time.get_ticks_usec() - t_start
	var s := Array(per_tick)
	s.sort()
	var us_per_match_tick := float(total) / (ticks * n)
	var res := {
		"kind": kind, "matches": n, "ticks": ticks, "arch": Engine.get_architecture_name(),
		"us_per_match_tick": snappedf(us_per_match_tick, 0.1),
		"all_matches_tick_us_p50": s[s.size() / 2], "all_matches_tick_us_p99": s[int(s.size() * 0.99)],
		"cpu_pct_of_core_per_match_at_30hz": snappedf(us_per_match_tick * 30.0 / 10000.0, 0.01),
		"theoretical_matches_per_core_at_30hz": int(33333.0 / us_per_match_tick),
		"static_mem_per_match_kb": snappedf((mem1 - mem0) / 1024.0 / n, 0.1),
		"snapshot_bytes": snap_bytes,
	}
	print("BENCH " + JSON.stringify(res))
	quit(0)
