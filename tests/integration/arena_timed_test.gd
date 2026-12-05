extends TestCase
## Phase 3.1: Arena large_timed (mode 2, sim version 3).
## docs/phase3-design.md §3 and §7.2 (3.1).

const ALL: Array[int] = [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]


static func _cfg(mode: int, pacs: int, seed_value: int, difficulty: int = Difficulty.NORMAL, ghosts: int = 4) -> MatchConfig:
	var c := MatchConfig.new()
	c.mode = mode
	c.ruleset = Difficulty.ruleset(mode, difficulty)
	c.seed = seed_value
	c.player_count = pacs
	c.ghost_count = ghosts
	return c


static func _controllers(n: int, seed_value: int) -> Array[Controller]:
	var out: Array[Controller] = []
	for i in n:
		out.append(SimpleBot.new() if i % 2 == 1 else ScriptedController.new(seed_value + i))
	return out


static func _frame(sim: Simulation, ctrls: Array[Controller]) -> InputFrame:
	var f := InputFrame.new(ctrls.size())
	for i in ctrls.size():
		f.set_dir(i, ctrls[i].decide(sim, i))
	return f


## Keeps only `keep` items (the first ones in tile order) so the maze empties early.
static func _prune(sim: Simulation, keep: int) -> void:
	var kept := 0
	for i in sim.state.items.size():
		if sim.state.items[i] != LevelData.ITEM_NONE:
			if kept < keep:
				kept += 1
			else:
				sim.state.items[i] = LevelData.ITEM_NONE
	sim.state.items_left = kept
	sim.state.items_initial = kept


func test_timed_mode_runs_exactly_180_seconds() -> void:
	check_eq(Ruleset.defaults(MatchConfig.MODE_ARENA_TIMED).match_ticks, 180 * Simulation.HZ, "180 s = 5 400 ticks")
	for d in ALL:
		var sim := Simulation.new(_cfg(MatchConfig.MODE_ARENA_TIMED, 8, 900 + d, d), TestMazes.arena_8p())
		var ctrls := _controllers(8, 900 + d)
		var steps := 0
		var ended_at := -1
		var end_events := 0
		while not sim.state.ended and steps < 6000:
			for e in sim.step(_frame(sim, ctrls)):
				if e.type == SimEvent.Type.MATCH_ENDED:
					end_events += 1
					ended_at = steps + 1
			steps += 1
		check_eq(steps, 5400, "%s: exactly 5 400 steps" % Difficulty.NAMES[d])
		check_eq(sim.state.tick, 5400, "tick counter reads 5 400")
		check_eq(sim.state.end_reason, GameMode.END_TIME, "ended by time")
		check_eq([end_events, ended_at], [1, 5400], "one MATCH_ENDED, on step 5 400")
		check(sim.step(_frame(sim, ctrls)).is_empty() and sim.state.tick == 5400, "no step after the end")
	# a shorter configured time is honoured exactly too
	var cfg := _cfg(MatchConfig.MODE_ARENA_TIMED, 2, 5)
	cfg.ruleset.match_ticks = 300
	var short := Simulation.new(cfg, TestMazes.arena_8p())
	var n := 0
	while not short.state.ended and n < 1000:
		short.step(InputFrame.new(2))
		n += 1
	check_eq([n, short.state.tick], [300, 300], "match_ticks 300 -> 300 steps")


func test_timed_mode_continues_on_empty_maze() -> void:
	var timed := Simulation.new(_cfg(MatchConfig.MODE_ARENA_TIMED, 2, 41, Difficulty.NORMAL, 2), TestMazes.open_arena())
	var ffa := Simulation.new(_cfg(MatchConfig.MODE_ARENA_FFA, 2, 41, Difficulty.NORMAL, 2), TestMazes.open_arena())
	_prune(timed, 10)
	_prune(ffa, 10)
	var bots: Array[Controller] = [SimpleBot.new(), SimpleBot.new()]
	var emptied_at := -1
	var bonus_spawns := 0
	var level_clears := 0
	var ended_early := false
	while not timed.state.ended and timed.state.tick < 6000:
		var f := _frame(timed, bots)
		for e in timed.step(f):
			match e.type:
				SimEvent.Type.BONUS_SPAWNED:
					bonus_spawns += 1
				SimEvent.Type.LEVEL_CLEARED:
					level_clears += 1
		if not ffa.state.ended:
			ffa.step(f)
		if emptied_at < 0 and timed.state.items_left == 0:
			emptied_at = timed.state.tick
		if timed.state.ended and timed.state.tick < 5400:
			ended_early = true
		if emptied_at >= 0:
			check_eq(timed.state.items_left, 0, "the maze stays empty (no respawn, no reload)")
	check(emptied_at > 0 and emptied_at < 2000, "maze emptied early (tick %d)" % emptied_at)
	check(not ended_early, "the empty maze did not end the timed match")
	check_eq([timed.state.tick, timed.state.end_reason], [5400, GameMode.END_TIME], "ended by time at 5 400")
	check_eq([timed.state.level_index, level_clears], [0, 0], "no level reload")
	check(bonus_spawns <= 2, "bonus fruit at most twice (%d)" % bonus_spawns)
	var left := 0
	for v in timed.state.items:
		left += 1 if v != LevelData.ITEM_NONE else 0
	check_eq(left, 0, "no item on the board")
	# same inputs in Small Arena rules: that match ends as soon as the maze is empty
	check_eq([ffa.state.ended, ffa.state.end_reason, ffa.state.tick], [true, GameMode.END_ITEMS, emptied_at], "FFA (mode 1) still ends on an empty maze")


func test_timed_ranking_score_then_items() -> void:
	var sim := Simulation.new(_cfg(MatchConfig.MODE_ARENA_TIMED, 4, 1), TestMazes.arena_8p())
	var set_state := func(scores: Array, items: Array, deaths: Array) -> void:
		for i in 4:
			sim.state.pacs[i].score = scores[i]
			sim.state.items_collected[i] = items[i]
			sim.state.pacs[i].deaths = deaths[i]
	# score decides first
	set_state.call([100, 200, 200, 50], [5, 3, 9, 50], [0, 0, 0, 0])
	check_eq(Array(sim.mode.placements(sim)), [2, 1, 0, 3], "score, then items")
	check_eq(Array(sim.mode.ranks(sim)), [3, 2, 1, 4], "ranks")
	# equal score: more items wins; equal on both: shared rank, next skipped
	set_state.call([300, 300, 300, 10], [7, 7, 8, 1], [0, 5, 0, 9])
	check_eq(Array(sim.mode.placements(sim)), [2, 0, 1, 3], "ties listed by slot")
	check_eq(Array(sim.mode.ranks(sim)), [2, 2, 1, 4], "1, 2=, 2=, 4")
	# deaths are not a criterion: changing them changes nothing
	set_state.call([300, 300, 300, 10], [7, 7, 8, 1], [9, 0, 3, 0])
	check_eq(Array(sim.mode.ranks(sim)), [2, 2, 1, 4], "deaths do not affect the rank")
	set_state.call([0, 0, 0, 0], [0, 0, 0, 0], [1, 2, 3, 4])
	check_eq(Array(sim.mode.ranks(sim)), [1, 1, 1, 1], "all equal: all first")
	check_eq(Array(sim.mode.placements(sim)), [0, 1, 2, 3], "display order by slot")
	set_state.call([50, 50, 40, 40], [3, 3, 2, 2], [0, 0, 0, 0])
	check_eq(Array(sim.mode.ranks(sim)), [1, 1, 3, 3], "1=, 1=, 3=, 3=")
	# Small Arena (mode 1) keeps its Phase 2.2 ordering: score, then slot, no shared ranks
	var ffa := Simulation.new(_cfg(MatchConfig.MODE_ARENA_FFA, 4, 1), TestMazes.arena_8p())
	for i in 4:
		ffa.state.pacs[i].score = [300, 300, 300, 10][i]
	check_eq(Array(ffa.mode.placements(ffa)), [0, 1, 2, 3], "FFA placements unchanged")
	check_eq(Array(ffa.mode.ranks(ffa)), [1, 2, 3, 4], "FFA: no shared ranks")
	check(ffa.state.items_collected.is_empty(), "FFA has no collected-item counter")


func test_items_collected_pellets_and_power_only() -> void:
	var cfg := _cfg(MatchConfig.MODE_ARENA_TIMED, 8, 77)
	var sim := Simulation.new(cfg, TestMazes.arena_8p())
	var ctrls := _controllers(8, 77)
	var expected := PackedInt32Array()
	expected.resize(8)
	var other := {"bonus": 0, "ghost": 0, "rival": 0}
	var snapshot := PackedByteArray()
	for t in 2400:
		for e in sim.step(_frame(sim, ctrls)):
			match e.type:
				SimEvent.Type.PELLET_EATEN, SimEvent.Type.POWER_EATEN:
					expected[e.a] += 1
				SimEvent.Type.BONUS_EATEN:
					other["bonus"] += 1
				SimEvent.Type.GHOST_EATEN:
					other["ghost"] += 1
				SimEvent.Type.PAC_EATEN_BY_PAC:
					other["rival"] += 1
		if sim.state.items_collected != expected:
			check(false, "tick %d: items_collected %s != pickups %s" % [sim.state.tick, sim.state.items_collected, expected])
			return
		if t == 1200:
			snapshot = sim.state.serialize()
	var sum := 0
	for v in expected:
		sum += v
	check_eq(sum, sim.state.items_initial - sim.state.items_left, "every collected item counted once")
	check(other["ghost"] + other["bonus"] + other["rival"] > 0, "fruit/ghost/rival events happened and were not counted (%s)" % [other])
	# serialize / restore
	var bytes := sim.state.serialize()
	var back := SimState.deserialize(bytes)
	check_eq(back.items_collected, sim.state.items_collected, "counter survives deserialize")
	check_eq(back.serialize(), bytes, "byte-exact round trip")
	var restored := Simulation.new(cfg, TestMazes.arena_8p())
	restored.restore(snapshot)
	check_eq(restored.state.serialize(), snapshot, "restore keeps the counter")
	# Classic and Small Arena states carry no trailer
	for mode in [MatchConfig.MODE_CLASSIC, MatchConfig.MODE_ARENA_FFA]:
		var s2 := Simulation.new(_cfg(mode, 1, 3), TestMazes.arena_8p())
		for t in 300:
			s2.step(InputFrame.new(1))
		check(s2.state.items_collected.is_empty(), "mode %d: no counter" % mode)
		check(SimState.deserialize(s2.state.serialize()).items_collected.is_empty(), "mode %d: nothing serialized" % mode)


func test_difficulty_presets_for_mode_2() -> void:
	for d in ALL:
		var r := Difficulty.ruleset(MatchConfig.MODE_ARENA_TIMED, d)
		check_eq(r.to_bytes(), Difficulty.ruleset(MatchConfig.MODE_ARENA_FFA, d).to_bytes(), "%s: same preset as Small Arena" % Difficulty.NAMES[d])
		check_eq(Difficulty.identify(MatchConfig.MODE_ARENA_TIMED, r), d, "identified")
		check_eq(r.match_ticks, 5400)


func test_timed_replay_round_trip_and_tamper() -> void:
	var sc := ["timed_replay", MatchConfig.MODE_ARENA_TIMED, 4242, 4, 4, 6000, "mixed"]
	var bytes := DeterminismSuite.record_replay(sc)
	var v := ReplayVerifier.new()
	var res := v.verify(bytes)
	check(res["ok"], "mode 2 replay verifies: %s" % res["error"])
	var r: Replay = Replay.parse(bytes)["replay"]
	check_eq([r.sim_version, r.final_tick, MatchConfig.from_bytes(r.config_bytes).mode], [SimVersion.SIM_VERSION, 5400, MatchConfig.MODE_ARENA_TIMED], "current version, 5 400 ticks, mode 2")
	var t: Replay = Replay.parse(bytes)["replay"]
	t.scores[1] += 10
	check(not v.verify(t.to_bytes())["ok"], "inflated score rejected")
	t = Replay.parse(bytes)["replay"]
	for i in range(t.inputs.size() / 2, mini(t.inputs.size() / 2 + 8, t.inputs.size())):
		t.inputs[i] ^= 1   # a run of inputs: a single one can be inert
	check(not v.verify(t.to_bytes())["ok"], "changed input rejected")
	t = Replay.parse(bytes)["replay"]
	t.final_tick = 5000
	check(not v.verify(t.to_bytes())["ok"], "shortened match rejected")
	t = Replay.parse(bytes)["replay"]
	var rules := Ruleset.from_bytes(t.ruleset_bytes)
	rules.match_ticks = 6000
	t.ruleset_bytes = rules.to_bytes()
	check_eq(v.verify(t.to_bytes())["error"], "ruleset_not_allowed", "non-preset match length rejected")
	t = Replay.parse(bytes)["replay"]
	var cfg := MatchConfig.from_bytes(t.config_bytes)
	cfg.mode = MatchConfig.MODE_ARENA_FFA   # claim it was a Small Arena match
	t.config_bytes = cfg.to_bytes()
	check(not v.verify(t.to_bytes())["ok"], "mode relabelled as FFA rejected")


## Same seed and inputs -> same hashes, for many seeds (plus a mid-run restore).
func test_multi_seed_determinism() -> void:
	var finals := {}
	for seed_value in range(1, 41):
		var chains: Array[String] = []
		for run in 2:
			var cfg := _cfg(MatchConfig.MODE_ARENA_TIMED, 1 + seed_value % 8, seed_value * 7919, ALL[seed_value % 3])
			var sim := Simulation.new(cfg, TestMazes.arena_8p())
			var ctrls := _controllers(cfg.player_count, seed_value)
			var ctx := HashingContext.new()
			ctx.start(HashingContext.HASH_SHA256)
			var shadow: Simulation = null
			for t in 900:
				var f := _frame(sim, ctrls)
				if run == 1 and t == 450:
					shadow = Simulation.new(cfg, TestMazes.arena_8p())
					shadow.restore(sim.state.serialize())
				sim.step(f)
				if shadow != null:
					shadow.step(f)
					if shadow.state.hash_hex() != sim.state.hash_hex():
						check(false, "seed %d: restored copy diverged at %d" % [seed_value, sim.state.tick])
						return
				ctx.update(sim.state.serialize())
			chains.append(ctx.finish().hex_encode())
		check_eq(chains[0], chains[1], "seed %d: identical runs" % seed_value)
		finals[chains[0]] = true
	check_eq(finals.size(), 40, "different seeds give different runs")
