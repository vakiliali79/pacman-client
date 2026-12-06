extends TestCase
## Phase 7 run verifier (src/server/run_verifier.gd): real games verify and
## give the re-simulated result; replays with invented opponents, a wrong
## opponent skill, a foreign level, an old version or corrupt bytes fail.


func _play(setup: GameSetup, ticks: int, seed_value := 11) -> GameSession:
	setup.seed = seed_value
	setup.autopilot = true
	setup.bot_skill = GameSettings.arena_ai_skill if setup.mode != MatchConfig.MODE_CLASSIC else -1
	var s := GameSession.new(setup)
	s.phase = GameSession.Phase.PLAYING
	while s.sim.state.tick < ticks and not s.sim.state.ended:
		s.step_once()
	return s


func _bytes(s: GameSession) -> PackedByteArray:
	s.replay.finish(s.sim)
	return s.replay.to_bytes()


func test_real_arena_game_verifies_with_its_result() -> void:
	var s := _play(GameSetup.arena(Difficulty.NORMAL, 5), 1500)
	var v := RunVerifier.new().verify(_bytes(s), s.setup.bot_skill)
	check(v.ok, "verifies: %s" % v.error)
	var r: Dictionary = v.result
	check_eq(r.mode, "arena", "mode")
	check_eq(r.players, 6, "players")
	check_eq(r.score, s.sim.state.pacs[0].score, "score from the re-simulation")
	check_eq(r.ticks, s.sim.state.tick, "ticks")
	check_eq(r.rank, s.sim.mode.ranks(s.sim)[0], "rank")
	check_eq(r.difficulty, Difficulty.NORMAL, "difficulty")
	check_eq(v.sim_version, SimVersion.SIM_VERSION, "version")


func test_classic_and_large_arena_verify() -> void:
	var c := _play(GameSetup.classic(Difficulty.HARD, 2), 1200, 5)
	var v := RunVerifier.new().verify(_bytes(c), -1)
	check(v.ok, "classic with rivals: %s" % v.error)
	check(v.result.level_reached >= 1, "classic level")
	check_eq(v.result.mode, "classic", "classic mode")
	var l := _play(GameSetup.arena_large(Difficulty.EASY, 7), 900, 6)
	v = RunVerifier.new().verify(_bytes(l), l.setup.bot_skill)
	check(v.ok, "large arena: %s" % v.error)
	check_eq(v.result.mode, "large_arena", "large mode")
	check_eq(v.result.level_reached, 0, "no level in arena modes")


func test_invented_opponents_are_caught() -> void:
	# A consistent replay (passes ReplayVerifier) in which the opponents never
	# move: what a modified client could record to win easily.
	var setup := GameSetup.arena(Difficulty.NORMAL, 3)
	setup.seed = 21
	setup.bot_skill = BotProfile.Skill.NORMAL
	var cfg := MatchConfig.new()
	cfg.sim_version = setup.sim_version
	cfg.mode = setup.mode
	cfg.ruleset = Difficulty.ruleset(setup.mode, setup.difficulty, setup.sim_version)
	cfg.seed = setup.seed
	cfg.player_count = 4
	cfg.ghost_count = setup.ghost_count
	var sim := LevelCatalog.new_simulation(cfg, setup.level_ref)
	var rep := Replay.new()
	rep.begin(sim, setup.level_ref)
	var me := GameSession.make_bot(setup, 0)
	while sim.state.tick < 900 and not sim.state.ended:
		var f := InputFrame.new(4)
		f.set_dir(0, me.decide(sim, 0))
		rep.record(sim.state.tick, f)
		sim.step(f)
		rep.after_step(sim)
	rep.finish(sim)
	var bytes := rep.to_bytes()
	var plain := ReplayVerifier.new()
	check(plain.verify(bytes).ok, "the replay itself is consistent")
	var v := RunVerifier.new().verify(bytes, BotProfile.Skill.NORMAL)
	check(not v.ok and v.error == "bot_mismatch", "passive opponents rejected: %s" % v.error)


func test_wrong_opponent_skill_is_caught() -> void:
	var s := _play(GameSetup.arena(Difficulty.NORMAL, 5), 1500, 13)
	var bytes := _bytes(s)
	var other := BotProfile.Skill.EXPERT if s.setup.bot_skill != BotProfile.Skill.EXPERT else BotProfile.Skill.EASY
	var v := RunVerifier.new().verify(bytes, other)
	check(not v.ok and v.error == "bot_mismatch", "claimed skill must match the recorded opponents: %s" % v.error)
	check(not RunVerifier.new().verify(bytes, 9).ok, "skill out of range")


func test_other_levels_versions_and_corruption_fail() -> void:
	var setup := GameSetup.classic(Difficulty.NORMAL, 0)
	setup.level_ref = LevelCatalog.CLASSIC_MINI
	var s := _play(setup, 300)
	check_eq(RunVerifier.new().verify(_bytes(s), -1).error, "level_not_allowed", "test level set")
	var old := GameSetup.arena(Difficulty.NORMAL, 3)
	old.sim_version = 3
	var o := _play(old, 300)
	check_eq(RunVerifier.new().verify(_bytes(o), -1).error, SimVersion.ERR_VERSION, "older simulation version")
	var good := _bytes(_play(GameSetup.arena(Difficulty.NORMAL, 3), 300))
	var bad := good.duplicate()
	bad[30] = bad[30] ^ 0xFF
	check(not RunVerifier.new().verify(bad, BotProfile.Skill.NORMAL).ok, "corrupt bytes")
	# a score edited in the replay (with a fresh trailer) is caught by re-simulation
	var parsed: Replay = Replay.parse(good)["replay"]
	parsed.scores[0] += 500
	check_eq(RunVerifier.new().verify(parsed.to_bytes(), GameSettings.arena_ai_skill).error, "score_mismatch", "edited score")
