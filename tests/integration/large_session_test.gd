extends TestCase
## Phase 3.4: Large Arena (mode 2) match session: 180 s / 5 400-tick
## lifecycle, timer, exactly-once match end, the final result snapshot,
## ranking (score, then items; shared ranks 1, 2, 2, 4; deaths ignored), the
## live standings and leaderboard, frame-rate independence, and Classic /
## Small Arena unchanged.

const ALL: Array[int] = [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]


func _session(setup: GameSetup, seed_value := 34) -> GameSession:
	setup.seed = seed_value
	setup.autopilot = true
	return GameSession.new(setup)


func _verify(path: String) -> Dictionary:
	var v := ReplayVerifier.new()
	v.allowed_difficulties = ALL
	return v.verify(FileAccess.get_file_as_bytes(path))


func test_arena_large_setup() -> void:
	var s := GameSetup.arena_large(Difficulty.HARD, 9)
	check_eq(s.mode, MatchConfig.MODE_ARENA_TIMED)
	check_eq(s.level_ref, LevelCatalog.ARENA_LARGE)
	check_eq(s.difficulty, Difficulty.HARD)
	check_eq(s.ai_count, 7, "clamped to 7 bots")
	check_eq(GameSetup.arena_large(Difficulty.NORMAL, 0).ai_count, 1, "at least one bot")
	var small := GameSetup.arena(Difficulty.NORMAL, 7)
	check_eq(small.mode, MatchConfig.MODE_ARENA_FFA, "Small Arena preset unchanged")
	check_eq(small.level_ref, TestMazes.REF_ARENA_8P)
	var g := _session(GameSetup.arena_large())
	check_eq(g.sim.config.ruleset.match_ticks, 5400, "180 s")
	check_eq(g.sim.state.pacs.size(), 8)


## 3:00 at the start (READY not counted), rounded up while running, 0:00
## only at the end; frozen while paused or in the background.
func test_timer_counts_down_and_freezes() -> void:
	var s := _session(GameSetup.arena_large())
	check_eq(s.seconds_left(), 180, "READY: 3:00")
	s.advance(1.0)
	check_eq(s.sim.state.tick, 0, "READY countdown does not tick")
	check_eq(s.seconds_left(), 180)
	s.advance(GameSession.READY_SECONDS)
	check_eq(s.phase, GameSession.Phase.PLAYING)
	s.step_once()
	check_eq(s.seconds_left(), 180, "tick 1: 2:59.97 rounds up to 3:00")
	while s.sim.state.tick < 30:
		s.step_once()
	check_eq(s.seconds_left(), 179, "after 1 s")
	s.pause()
	for i in 600:
		check_eq(s.advance(1.0 / 60.0), 0, "no ticks while paused (and in the background, which pauses)")
	check_eq(s.seconds_left(), 179, "frozen while paused")
	s.resume()
	while s.sim.state.tick < 5399:
		s.step_once()
	check_eq(s.seconds_left(), 1, "last tick: 0:01")
	check(not s.sim.state.ended)
	s.step_once()
	check(s.sim.state.ended)
	check_eq(s.seconds_left(), 0, "0:00 only at the end")


## Driven like a real game (jittery frames): exactly 5 400 ticks, the maze
## empties long before and the match does not end early, no item comes back,
## match_ended fires exactly once, and nothing after the end changes the
## result or the replay.
func test_full_match_lifecycle_exactly_once() -> void:
	var s := _session(GameSetup.arena_large(Difficulty.NORMAL, 7))
	var ended: Array = []
	var over := [0]
	s.match_ended.connect(func(r: MatchResult) -> void: ended.append(r))
	s.phase_changed.connect(func(p: int) -> void:
		if p == GameSession.Phase.GAME_OVER:
			over[0] += 1)
	var emptied := -1
	var rng := DetRng.new(3)
	var guard := 0
	while s.phase != GameSession.Phase.GAME_OVER and guard < 200000:
		s.advance((4 + rng.range_n(60)) / 1000.0)
		guard += 1
		if emptied < 0 and s.sim.state.items_left == 0:
			emptied = s.sim.state.tick
		if emptied >= 0:
			check_eq(s.sim.state.items_left, 0, "no item respawns")
	check(emptied > 0 and emptied < 5400, "maze emptied during the match (tick %d)" % emptied)
	check_eq(s.sim.state.tick, 5400, "exactly 5 400 ticks")
	check_eq(s.sim.state.end_reason, GameMode.END_TIME)
	check_eq(ended.size(), 1, "match_ended once")
	check_eq(over[0], 1, "GAME_OVER entered once")
	var r: MatchResult = ended[0]
	check(r == s.result, "the session keeps the emitted snapshot")
	var snap := r.to_dict()
	check_eq(snap["ticks"], 5400)
	check_eq(r.player_count(), 8)
	check(s.saved_replay_path != "" and r.replay_path == s.saved_replay_path, "replay saved and named in the result")
	var replay_bytes := FileAccess.get_file_as_bytes(s.saved_replay_path)
	check(_verify(s.saved_replay_path)["ok"], "replay verifies")
	# after the end: more frames, direct steps, pause/resume change nothing
	for i in 300:
		s.advance(1.0 / 60.0)
	for i in 5:
		check(s.step_once().is_empty(), "no step after the end")
	s.pause()
	s.resume()
	check_eq(s.sim.state.tick, 5400)
	check_eq(ended.size(), 1, "still once")
	check_eq(r.to_dict(), snap, "result snapshot stable")
	s.replay.finish(s.sim)
	check_eq(s.replay.to_bytes(), replay_bytes, "replay unchanged after the end")
	# ranks in the snapshot equal the mode's ranks()
	var ranks := s.sim.mode.ranks(s.sim)
	for row in r.rows:
		check_eq(row["rank"], ranks[row["slot"]], "slot %d rank" % row["slot"])
	check_eq(s.human_rank(), ranks[GameSession.HUMAN])
	# the snapshot survives a restart; the new match gets its own
	s.restart()
	check(s.result == null, "restart clears the session result")
	check_eq(r.to_dict(), snap, "old snapshot untouched by the restart")


func test_result_ranking_shared_ranks_and_deaths() -> void:
	var s := _session(GameSetup.arena_large(Difficulty.NORMAL, 4))
	var st := s.sim.state
	# slot:     0    1    2    3    4
	var scores := [500, 900, 500, 500, 100]
	var items := [40, 10, 40, 35, 60]
	var deaths := [9, 0, 0, 3, 0]
	for i in 5:
		st.pacs[i].score = scores[i]
		st.items_collected[i] = items[i]
		st.pacs[i].deaths = deaths[i]
	var r := MatchResult.build(s.sim, s.setup, GameSession.HUMAN, "")
	check_eq(r.rows.map(func(x: Dictionary) -> int: return x["slot"]), [1, 0, 2, 3, 4], "display order: score, items, then slot")
	check_eq(r.rows.map(func(x: Dictionary) -> int: return x["rank"]), [1, 2, 2, 4, 5], "competition ranking 1, 2, 2, 4")
	check(r.is_shared(0) and r.is_shared(2) and not r.is_shared(1), "2= shared")
	check_eq(r.row_for(0)["deaths"], 9, "deaths kept as a statistic")
	check_eq(r.rank_of(0), r.rank_of(2), "9 deaths vs 0: same rank (deaths ignored)")
	check_eq(r.row_for(4)["rank"], 5, "most items but lowest score: last (score first)")
	# all equal: everyone shares rank 1
	for i in 5:
		st.pacs[i].score = 0
		st.items_collected[i] = 0
	var r2 := MatchResult.build(s.sim, s.setup, GameSession.HUMAN, "")
	check_eq(r2.rows.map(func(x: Dictionary) -> int: return x["rank"]), [1, 1, 1, 1, 1])
	# the snapshot is a copy: changing the state afterwards does not change it
	var before := r2.to_dict()
	st.pacs[3].score = 12345
	check_eq(r2.to_dict(), before, "snapshot independent of the live state")


## Live standings equal ranks() on every tick of a 1 + 7 match; the
## leaderboard widget rebuilds at most 4 times per second of frames.
func test_standings_and_leaderboard_every_tick() -> void:
	var s := _session(GameSetup.arena_large(Difficulty.HARD, 7), 41)
	var lb := Leaderboard.new()
	s.advance(GameSession.READY_SECONDS + 0.01)
	var frames := 0
	var window: Array[int] = []
	var max_per_second := 0
	var mismatches := 0
	while s.phase == GameSession.Phase.PLAYING:
		var before := lb.updates
		s.advance(1.0 / 60.0)
		lb.refresh(s, 1.0 / 60.0)
		frames += 1
		window.append(lb.updates - before)
		if window.size() > 60:
			window.pop_front()
		max_per_second = maxi(max_per_second, window.reduce(func(a: int, b: int) -> int: return a + b, 0))
		var ranks := s.sim.mode.ranks(s.sim)
		for row in s.standings():
			if row["rank"] != ranks[row["slot"]]:
				mismatches += 1
		if lb.updates > before:
			check_eq(lb.shown_rows, Leaderboard.pick_rows(s.standings(), GameSession.HUMAN), "shown rows = top 3 + you")
	check_eq(s.sim.state.tick, 5400)
	check_eq(mismatches, 0, "standings == ranks() every tick")
	check(max_per_second <= Leaderboard.MAX_UPDATES_PER_SECOND, "at most 4 updates per second (%d)" % max_per_second)
	check(lb.updates > 20, "the leaderboard did update (%d)" % lb.updates)
	lb.free()


func test_leaderboard_rows_include_you() -> void:
	var st: Array[Dictionary] = []
	for i in 8:
		st.append({"slot": (i + 3) % 8, "rank": i + 1, "score": 100 - i, "items": 0})
	var rows := Leaderboard.pick_rows(st, 0)
	check_eq(rows.map(func(r: Dictionary) -> int: return r["slot"]), [3, 4, 5, 0], "top 3 + you (8th)")
	var top := Leaderboard.pick_rows(st.slice(5) + st.slice(0, 5), 0)
	check_eq(top.size(), 3, "you in the top 3: no extra row")


## The existing frame-rate test, for mode 2: identical hashes at 60, 30,
## 144/90 Hz and with jittery frames.
func test_frame_rate_independence_large() -> void:
	var jitter: Array = []
	var r := DetRng.new(5)
	for k in 97:
		jitter.append((4 + r.range_n(60)) / 1000.0)
	var a := _drive([1.0 / 60.0], 900)
	for pattern: Array in [[1.0 / 30.0], [1.0 / 144.0, 1.0 / 90.0], jitter]:
		var b := _drive(pattern, 900)
		check_eq(b.size(), 900)
		check_eq(a.size(), 900)
		for t in a:
			check_eq(b.get(t), a[t], "tick %d" % t)


func _drive(pattern: Array, ticks: int) -> Dictionary:
	var s := _session(GameSetup.arena_large(Difficulty.NORMAL, 7), 12)
	var hashes := {}
	var on_tick := func(_e: Array[SimEvent]) -> void:
		if s.sim.state.tick <= ticks:   # a frame may run past `ticks`
			hashes[s.sim.state.tick] = s.sim.state.hash_hex()
	s.ticked.connect(on_tick)
	var i := 0
	while s.sim.state.tick < ticks and i < 100000:
		s.advance(pattern[i % pattern.size()])
		i += 1
	s.ticked.disconnect(on_tick)   # the closure holds the session
	return hashes


## Classic and Small Arena keep their behaviour: Small Arena's timer rounds
## down and its rank is the placement; Classic has no timer. Their matches
## also end exactly once.
func test_classic_and_small_arena_unchanged() -> void:
	var small := _session(GameSetup.arena(Difficulty.NORMAL, 7))
	small.advance(GameSession.READY_SECONDS + 0.01)
	small.step_once()
	check_eq(small.seconds_left(), (small.sim.config.ruleset.match_ticks - 1) / Simulation.HZ, "Small Arena: rounded down")
	check_eq(small.human_rank(), small.sim.mode.placements(small.sim).find(0) + 1)
	var n := [0]
	small.match_ended.connect(func(_r: MatchResult) -> void: n[0] += 1)
	while small.phase == GameSession.Phase.PLAYING:
		small.step_once()
	check_eq(n[0], 1, "Small Arena: match_ended once")
	check_eq(small.result.rows.map(func(x: Dictionary) -> int: return x["slot"]), Array(small.sim.mode.placements(small.sim)), "Small Arena result: placements order")
	var classic := _session(GameSetup.classic())
	check_eq(classic.seconds_left(), -1, "Classic: no timer")
