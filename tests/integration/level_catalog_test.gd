extends TestCase
## Classic mazes, level sets and difficulty presets (Phase 2).


func test_classic_mazes_are_well_formed() -> void:
	for i in 2:
		var lvl := ClassicMazes.maze(i)
		check(lvl.has_house(), "maze %d has a ghost house" % i)
		check_eq(lvl.pac_spawns.size(), ClassicMazes.MAX_PLAYERS, "maze %d spawns" % i)
		var seen := {}
		for s in lvl.pac_spawns:
			check(lvl.tiles[s] == LevelData.PATH and lvl.pac_reachable[s] == 1, "maze %d spawn %d open" % [i, s])
			check(not seen.has(s), "maze %d spawn %d unique" % [i, s])
			seen[s] = true
		var items := 0
		for t in lvl.width * lvl.height:
			if lvl.items[t] != LevelData.ITEM_NONE:
				items += 1
				check(lvl.pac_reachable[t] == 1, "maze %d item %d reachable" % [i, t])
			if lvl.tiles[t] == LevelData.PATH and lvl.pac_reachable[t] == 1:
				check(lvl.degree(t % lvl.width, t / lvl.width) >= 2, "maze %d dead end at %d" % [i, t])
		check(items > 150, "maze %d has a full set of items (%d)" % [i, items])
		check(lvl.bonus_tile >= 0 and lvl.pac_reachable[lvl.bonus_tile] == 1, "maze %d bonus tile" % i)
		var tunnels := 0
		for v in lvl.tunnel:
			tunnels += v
		check(tunnels > 0, "maze %d has a wrap tunnel" % i)


func test_classic_set_alternates_mazes() -> void:
	var src := LevelCatalog.source(LevelCatalog.CLASSIC)
	var a := LevelCatalog.first_level(LevelCatalog.CLASSIC).checksum()
	var b: String = src.call(1).checksum()
	check(a != b, "level 2 uses the second maze")
	check_eq(src.call(2).checksum(), a, "level 3 is maze A again")
	check_eq(src.call(3).checksum(), b, "level 4 is maze B again")
	check(not LevelCatalog.source(TestMazes.REF_ARENA_8P).is_valid(), "arena is a single level")
	check_eq(LevelCatalog.max_players(LevelCatalog.CLASSIC), 4)
	check_eq(LevelCatalog.max_players(TestMazes.REF_ARENA_8P), 8)


func test_normal_difficulty_is_the_default_ruleset() -> void:
	for mode in [MatchConfig.MODE_CLASSIC, MatchConfig.MODE_ARENA_FFA]:
		check_eq(Difficulty.ruleset(mode, Difficulty.NORMAL, 3).checksum(), Ruleset.defaults(mode).checksum(), "mode %d (v3)" % mode)
		var tiered := Ruleset.defaults(mode)
		if Difficulty.tiered(mode, 4):
			tiered.ghost_tier = 1
		check_eq(Difficulty.ruleset(mode, Difficulty.NORMAL, 4).checksum(), tiered.checksum(), "mode %d (v4: + ghost tier 1 in Arena)" % mode)
		var e := Difficulty.ruleset(mode, Difficulty.EASY)
		var h := Difficulty.ruleset(mode, Difficulty.HARD)
		check(e.ghost_speed < Ruleset.defaults(mode).ghost_speed and h.ghost_speed > Ruleset.defaults(mode).ghost_speed, "speeds ordered")
		for d in 3:
			check_eq(Difficulty.identify(mode, Difficulty.ruleset(mode, d)), d, "identify %d" % d)
	var custom := Ruleset.defaults(MatchConfig.MODE_CLASSIC)
	custom.pac_speed += 1
	check_eq(Difficulty.identify(MatchConfig.MODE_CLASSIC, custom), -1, "custom ruleset is no preset")


func test_verifier_accepts_presets_only_when_allowed() -> void:
	var s := GameSession.new(GameSetup.classic(Difficulty.HARD))
	s.setup.autopilot = true
	s.restart(false)
	for i in 300:
		s.step_once()
	s.replay.finish(s.sim)
	var bytes := s.replay.to_bytes()
	var v := ReplayVerifier.new()
	check_eq(v.verify(bytes)["error"], "ruleset_not_allowed", "leaderboard default: Normal only")
	v.allowed_difficulties = [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]
	var res := v.verify(bytes)
	check(res["ok"], "offline presets accepted: %s" % res["error"])
