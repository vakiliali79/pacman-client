extends TestCase
## Phase 3.5: the Arena setup choices build the matching match configuration,
## and the results table shows shared ranks as "n=" with the next rank skipped.


func test_setup_maps_to_match_config() -> void:
	var keep := [GameSettings.arena_map, GameSettings.difficulty, GameSettings.arena_bots]
	for bots in range(1, 8):
		for d in [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]:
			GameSettings.difficulty = d
			GameSettings.arena_bots = bots
			GameSettings.arena_map = GameSettings.ARENA_LARGE
			var large := GameSettings.arena_setup()
			check(large.mode == MatchConfig.MODE_ARENA_TIMED and large.level_ref == LevelCatalog.ARENA_LARGE
					and large.difficulty == d and large.ai_count == bots, "Large: mode 2, large map, %d AI, difficulty %d" % [bots, d])
			var s := GameSession.new(large)
			check_eq(s.sim.state.pacs.size(), bots + 1, "Large: 1 human + %d AI" % bots)
			check_eq(s.sim.config.ruleset.match_ticks, 5400, "Large: 5 400 ticks")
			GameSettings.arena_map = GameSettings.ARENA_SMALL
			var small := GameSettings.arena_setup()
			check(small.mode == MatchConfig.MODE_ARENA_FFA and small.level_ref == TestMazes.REF_ARENA_8P
					and small.difficulty == d and small.ai_count == bots, "Small: the 0.2.2 Arena")
	GameSettings.arena_map = keep[0]
	GameSettings.difficulty = keep[1]
	GameSettings.arena_bots = keep[2]


func test_results_table_ties() -> void:
	var res := MatchResult.new()
	res.mode = MatchConfig.MODE_ARENA_TIMED
	var rows := [[3, 1, 1320, 112], [0, 2, 1240, 118], [5, 2, 1240, 118], [1, 4, 1100, 97], [2, 5, 900, 80], [4, 6, 640, 51], [6, 6, 640, 51], [7, 8, 10, 2]]
	for r in rows:
		res.rows.append({"slot": r[0], "rank": r[1], "score": r[2], "items": r[3], "deaths": 0, "ghosts_eaten": 0, "rivals_eaten": 0, "bonuses_eaten": 0, "human": r[0] == 0})
	var t := ResultsTable.new(res)
	var texts: Array = t.row_info.map(func(x: Dictionary) -> String: return x["rank_text"])
	check_eq(texts, ["1", "2=", "2=", "4", "5", "6=", "6=", "8"], "shared ranks and skipped ranks")
	check_eq(t.row_info.map(func(x: Dictionary) -> String: return x["items_text"])[1], "118", "items column")
	check(t.row_info[1]["human"] and not t.row_info[2]["human"], "you highlighted")
	check_eq(ResultsTable.player_name(0, 0), "You")
	check_eq(ResultsTable.player_name(5, 0), "AI 5")
	t.free()


## Phase 4.6: the AI skill (Expert included) reaches the Arena opponents,
## with mixed styles; Classic rivals and the autopilot keep SimpleBot.
func test_ai_skill_and_styles() -> void:
	var keep_skill := GameSettings.arena_ai_skill
	var keep_map := GameSettings.arena_map
	GameSettings.arena_map = GameSettings.ARENA_LARGE
	GameSettings.arena_ai_skill = BotProfile.Skill.EXPERT
	var setup := GameSettings.arena_setup()
	check_eq(setup.bot_skill, BotProfile.Skill.EXPERT)
	check_eq(setup.duplicate_setup().bot_skill, BotProfile.Skill.EXPERT, "kept by duplicate_setup")
	var s := GameSession.new(setup)
	var styles := {}
	for i in range(1, s.controllers.size()):
		var c: Controller = s.controllers[i]
		check(c is UtilityBot and (c as UtilityBot).profile.skill == BotProfile.Skill.EXPERT, "slot %d: Expert UtilityBot" % i)
		styles[(c as UtilityBot).profile.style] = true
	check_eq(styles.size(), BotProfile.Style.size(), "all four styles among 7 opponents")
	check(s.controllers[0] == null, "the player's slot is the human")
	var classic := GameSession.new(GameSetup.classic(Difficulty.HARD, 3))
	for i in range(1, classic.controllers.size()):
		check(classic.controllers[i] is SimpleBot, "Classic rival %d keeps SimpleBot (P4)" % i)
	var v3 := GameSettings.arena_setup()
	v3.sim_version = 3
	check(GameSession.new(v3).controllers[1] is SimpleBot, "v3 Arena keeps SimpleBot")
	GameSettings.arena_ai_skill = keep_skill
	GameSettings.arena_map = keep_map
