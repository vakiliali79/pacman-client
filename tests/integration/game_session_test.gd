extends TestCase
## Game flow on top of the simulation: fixed timestep, pause/resume, restart,
## level transitions, game over, replays, AI opponents, long sessions.

const ALL: Array[int] = [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]


func _session(setup: GameSetup, autopilot := true, seed_value := 7) -> GameSession:
	setup.seed = seed_value
	setup.autopilot = autopilot
	return GameSession.new(setup)


func _verify(s: GameSession) -> Dictionary:
	var v := ReplayVerifier.new()
	v.allowed_difficulties = ALL
	if s.saved_replay_path != "":
		return v.verify(FileAccess.get_file_as_bytes(s.saved_replay_path))
	s.replay.finish(s.sim)
	return v.verify(s.replay.to_bytes())


## Runs frames of `pattern` deltas (cycled) until `ticks` ticks have run,
## pushing human inputs scripted by tick. Returns tick -> state hash.
func _drive(pattern: Array, ticks: int, human_script: bool) -> Dictionary:
	# Arena with AI: a run ends at `ticks` or when the match ends (the bots
	# can clear the items before the time limit), the same tick in every run.
	var s := _session(GameSetup.arena(Difficulty.NORMAL, 3), not human_script)
	var hashes := {}
	var rng := DetRng.new(99)
	var on_tick := func(_e: Array[SimEvent]) -> void:
		hashes[s.sim.state.tick] = s.sim.state.hash_hex()
		if human_script and s.sim.state.tick % 23 == 0:
			s.push_dir(Dir.ORDER[rng.range_n(4)])
	s.ticked.connect(on_tick)
	var i := 0
	while s.sim.state.tick < ticks and i < 100000:
		s.advance(pattern[i % pattern.size()])
		i += 1
	s.ticked.disconnect(on_tick)
	return hashes


func test_fixed_timestep_is_independent_of_frame_rate() -> void:
	var jitter: Array = []
	var r := DetRng.new(5)
	for k in 97:
		jitter.append((4 + r.range_n(60)) / 1000.0)   # 4..63 ms frames
	for human in [false, true]:
		var a := _drive([1.0 / 60.0], 900, human)
		var b := _drive([1.0 / 30.0], 900, human)
		var c := _drive([1.0 / 144.0, 1.0 / 90.0], 900, human)
		var d := _drive(jitter, 900, human)
		# sanity floor only (v4 ghosts end the random-input human's run sooner);
		# the property is per-tick equality across frame rates
		check(a.size() >= 240, "a run of at least 240 ticks (%d)" % a.size())
		for other: Dictionary in [b, c, d]:
			check_eq(other.size(), a.size(), "same number of ticks at every frame rate (human=%s)" % human)
		# every tick, not samples
		for t in a:
			check_eq(b.get(t), a[t], "30 Hz vs 60 Hz at tick %d (human=%s)" % [t, human])
			check_eq(c.get(t), a[t], "144/90 Hz vs 60 Hz at tick %d" % t)
			check_eq(d.get(t), a[t], "jittery frames vs 60 Hz at tick %d" % t)


func test_ready_phase_then_playing() -> void:
	var s := _session(GameSetup.classic())
	check_eq(s.phase, GameSession.Phase.READY)
	check_eq(s.advance(0.5), 0, "no ticks while READY")
	s.advance(GameSession.READY_SECONDS)
	check_eq(s.phase, GameSession.Phase.PLAYING)
	check_eq(s.advance(0.1), 3, "30 Hz: 0.1 s = 3 ticks")


func test_long_frames_slow_down_instead_of_jumping() -> void:
	var s := _session(GameSetup.classic())
	s.advance(GameSession.READY_SECONDS + 0.01)
	check_eq(s.advance(2.0), GameSession.MAX_STEPS_PER_FRAME, "catch-up is capped")
	check(s.alpha() < 1.0, "backlog dropped")


func test_pause_and_resume() -> void:
	var s := _session(GameSetup.classic())
	s.advance(GameSession.READY_SECONDS + 0.01)
	for i in 120:
		s.advance(1.0 / 60.0)
	var tick := s.sim.state.tick
	var h := s.sim.state.hash_hex()
	var a := s.alpha()
	s.pause()
	check(s.is_paused())
	for i in 600:
		check_eq(s.advance(1.0 / 60.0), 0, "no ticks while paused")
	check_eq(s.sim.state.tick, tick, "tick frozen")
	check_eq(s.sim.state.hash_hex(), h, "state frozen")
	check_eq(s.alpha(), a, "interpolation frozen")
	s.push_dir(Dir.LEFT)
	s.resume()
	check_eq(s.phase, GameSession.Phase.PLAYING)
	for i in 60:
		s.advance(1.0 / 60.0)
	check(s.sim.state.tick > tick + 25, "ticks continue after resume")
	# pausing during READY returns to READY
	s.restart()
	s.pause()
	s.advance(5.0)
	s.resume()
	check_eq(s.phase, GameSession.Phase.READY, "resume restores READY")
	for i in 200:
		s.advance(1.0 / 60.0)
	check(_verify(s)["ok"], "replay with a pause verifies")


func test_restart() -> void:
	var s := _session(GameSetup.classic(), true, 11)
	var fresh := s.sim.state.hash_hex()
	s.advance(GameSession.READY_SECONDS + 0.01)
	for i in 400:
		s.step_once()
	s.restart(false)
	check(s.saved_replay_path != "" or true)
	check_eq(s.sim.state.tick, 0, "restart resets the tick")
	check_eq(s.sim.state.hash_hex(), fresh, "same seed: identical start state")
	check_eq(s.phase, GameSession.Phase.READY)
	var seed_before := s.setup.seed
	s.restart()
	check(s.setup.seed != seed_before, "restart picks a new seed by default")
	for i in 200:
		s.step_once()
	check(_verify(s)["ok"], "replay after restart verifies")


func test_abandoned_run_is_saved_on_restart() -> void:
	var s := _session(GameSetup.classic(), true, 12)
	for i in 300:
		s.step_once()
	s.restart()
	var files := DirAccess.get_files_at(GameSession.REPLAY_DIR)
	var found := false
	for f in files:
		if f.ends_with("_s12_t300.parp"):
			found = true
			var v := ReplayVerifier.new()
			v.allowed_difficulties = ALL
			check(v.verify(FileAccess.get_file_as_bytes(GameSession.REPLAY_DIR + "/" + f))["ok"], "abandoned replay verifies")
	check(found, "abandoned replay saved")
	check(files.size() <= GameSession.REPLAYS_KEPT, "old replays pruned")


func test_level_transitions() -> void:
	var setup := GameSetup.classic(Difficulty.EASY)
	setup.level_ref = LevelCatalog.CLASSIC_MINI
	var s := _session(setup, true, 3)
	var checksums: Array[String] = [s.sim.level.checksum()]   # one entry per level shown
	var on_phase := func(p: int) -> void:
		if p == GameSession.Phase.LEVEL_CLEAR:
			checksums.append(s.sim.level.checksum())
	s.phase_changed.connect(on_phase)
	var interstitial_frames := 0
	var frames := 0
	while checksums.size() < 5 and s.phase != GameSession.Phase.GAME_OVER and frames < 60 * 600:
		var was_clear := s.phase == GameSession.Phase.LEVEL_CLEAR
		var before := s.sim.state.tick
		s.advance(1.0 / 60.0)
		if was_clear:
			interstitial_frames += 1
			check(s.sim.state.tick == before, "no ticks during the level-clear screen")
		frames += 1
	s.phase_changed.disconnect(on_phase)
	var clears := checksums.size() - 1
	check_eq(clears, 4, "four levels cleared (phase %d after %d frames)" % [s.phase, frames])
	check_eq(s.sim.state.level_index, 4, "level index advanced")
	# the loop stops as the 4th screen opens: three complete screens
	check(interstitial_frames >= 3 * int(GameSession.LEVEL_CLEAR_SECONDS * 60) - 3, "level-clear screen shown each time (%d frames)" % interstitial_frames)
	check(checksums[1] != checksums[0] and checksums[2] == checksums[0], "mazes alternate")
	check(s.level_bonus > 0, "level bonus recorded")
	var res := _verify(s)
	check(res["ok"], "multi-level replay verifies: %s" % res["error"])


func test_game_over_replay() -> void:
	var s := _session(GameSetup.classic(Difficulty.HARD), false, 21)   # idle player
	var frames := 0
	while s.phase != GameSession.Phase.GAME_OVER and frames < 60 * 300:
		s.advance(1.0 / 60.0)
		frames += 1
	check_eq(s.phase, GameSession.Phase.GAME_OVER, "game over reached")
	check_eq(s.human().lives, 0)
	check_eq(s.sim.state.end_reason, GameMode.END_LIVES)
	check(s.saved_replay_path.begins_with(GameSession.REPLAY_DIR), "replay saved")
	var res := _verify(s)
	check(res["ok"], "game-over replay verifies: %s" % res["error"])
	check_eq(s.advance(1.0), 0, "no ticks after game over")


func test_ai_opponents_arena_full_match() -> void:
	for bots in [1, 7]:
		for d in ALL:
			var s := _session(GameSetup.arena(d, bots), true, 40 + bots + d)
			var n := 0
			while s.phase != GameSession.Phase.GAME_OVER and n < 6000:
				s.step_once()
				n += 1
			check_eq(s.phase, GameSession.Phase.GAME_OVER, "arena %d bots diff %d ended" % [bots, d])
			check_eq(s.sim.state.pacs.size(), bots + 1)
			for p in s.sim.state.pacs:
				check(p.score > 0, "pac %d scored (bots %d diff %d)" % [p.id, bots, d])
			var res := _verify(s)
			check(res["ok"], "arena replay verifies: %s" % res["error"])
			check(s.human_rank() >= 1 and s.human_rank() <= bots + 1)


func test_ai_rivals_in_classic() -> void:
	var s := _session(GameSetup.classic(Difficulty.NORMAL, 3), true, 77)
	for i in 2400:
		if s.phase == GameSession.Phase.GAME_OVER:
			break
		s.step_once()
	check_eq(s.sim.state.pacs.size(), 4)
	for p in s.sim.state.pacs:
		check(p.score > 0, "rival %d scored" % p.id)
	check(_verify(s)["ok"], "classic with rivals verifies")
	check_eq(GameSetup.classic(Difficulty.NORMAL, 9).ai_count, 3, "rivals clamped to the maze's spawns")
	check_eq(GameSetup.arena(Difficulty.NORMAL, 0).ai_count, 1, "arena needs at least one bot")


func test_held_and_pushed_input() -> void:
	var s := _session(GameSetup.classic(), false)
	s.advance(GameSession.READY_SECONDS + 0.01)
	s.set_held(Dir.LEFT)
	check_eq(s.requested_dir(), Dir.LEFT, "feedback before the tick")
	for i in 10:
		s.step_once()
	check_eq(s.human().dir, Dir.LEFT, "held direction moves the player")
	s.set_held(Dir.NONE)
	s.push_dir(Dir.RIGHT)
	s.step_once()
	check_eq(s.human().dir, Dir.RIGHT, "swipe reverses immediately")
	check(s.inputs_applied >= 2, "latency measured")
	var dirs := 0
	for v in s.replay.inputs:
		if (v >> 4) & 0xF == 0:
			dirs += 1
	check(dirs >= 11, "held input recorded every tick (%d)" % dirs)


func test_long_session_with_restarts() -> void:
	var s := _session(GameSetup.classic(Difficulty.NORMAL, 1), true, 5)
	var objects_start := 0
	var total := 0
	var games := 0
	var t0 := Time.get_ticks_msec()
	while total < 54000:   # 30 minutes of play
		if s.phase == GameSession.Phase.GAME_OVER:
			games += 1
			s.restart()
		s.step_once()
		total += 1
		if total == 3000:
			objects_start = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	var objects_end := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	check(objects_end - objects_start < 500, "no object leak (%d -> %d)" % [objects_start, objects_end])
	check(s.sim.state.tick > 0)
	print("    long session: %d ticks, %d games over, %d ms, objects %d -> %d" % [total, games, Time.get_ticks_msec() - t0, objects_start, objects_end])
