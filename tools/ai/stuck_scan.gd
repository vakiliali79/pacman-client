extends SceneTree
## Long AI-only runs that look for NPCs that stop making progress.
##
##   godot --headless -s tools/ai/stuck_scan.gd -- [--minutes=10] [--out=path.json] [--legacy] [--utility] [--only=PREFIX]
##
## --legacy runs the bots without `stable_nav` (the Phase 2 behaviour) for comparison.
## --utility runs the Phase 4 UtilityBot (Balanced, by difficulty) instead of
## SimpleBot, and adds Expert configs.
## --only=PREFIX runs only the configs whose name starts with PREFIX (e.g. large_).
##
## Every pac is a SimpleBot at the run's difficulty, so rivals and ghosts are
## all NPCs. Covers Classic on maze A and maze B (0 and 3 rivals), Arena on
## its maze (1 and 7 bots), and Arena large_timed (mode 2) on arena:large_v1
## (1, 3 and 7 bots; Phase 3.3), all difficulties. A game that ends restarts with
## the next seed until the time budget is used. Exit code 1 if any episode is
## found.

const MAZES := ["A", "B"]


func _initialize() -> void:
	var minutes := 10.0
	var out := ""
	var legacy := "--legacy" in OS.get_cmdline_user_args()
	var utility := "--utility" in OS.get_cmdline_user_args()
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
		if a.begins_with("--minutes="):
			minutes = a.trim_prefix("--minutes=").to_float()
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	var ticks_per_config := int(minutes * 60.0 * Simulation.HZ)
	var report := {"legacy_bots": legacy, "utility_bots": utility, "minutes_per_config": minutes, "configs": [], "sim_version": SimVersion.SIM_VERSION}
	var total := 0
	var t0 := Time.get_ticks_msec()
	for cfg: Dictionary in configs() + large_configs() + (expert_configs() if utility else []):
		if only != "" and not (cfg["name"] as String).begins_with(only):
			continue
		cfg["legacy"] = legacy
		cfg["utility"] = utility
		var r := run_config(cfg, ticks_per_config)
		report["configs"].append(r)
		total += r["episodes"]
		print("STUCK_SCAN %-26s ticks %6d games %3d levels %3d  frozen %d circling %d housed %d | bot recovery: %d detected, %d detours done%s" % [
			r["name"], r["ticks"], r["games"], r["levels_cleared"], r["frozen"], r["circling"], r["housed"], r["bot_stuck_detected"], r["bot_recoveries"],
			"" if not r.has("roam_min_tiles_10s") else " | empty maze: %d ticks, min %d distinct tiles per bot per 10 s" % [r["empty_ticks"], r["roam_min_tiles_10s"]]])
		for s in r["samples"]:
			print("    ", s)
	report["episodes"] = total
	report["wall_seconds"] = (Time.get_ticks_msec() - t0) / 1000.0
	if out != "":
		var f := FileAccess.open(out, FileAccess.WRITE)
		f.store_string(JSON.stringify(report, " "))
	print("STUCK_SCAN %s: %d episodes in %d configs, %.0f s" % ["PASS" if total == 0 else "FAIL", total, report["configs"].size(), report["wall_seconds"]])
	quit(0 if total == 0 else 1)


static func configs() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for d in [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]:
		for maze in [0, 1]:
			for rivals in [0, 3]:
				list.append({"name": "classic_%s_%dr_%s" % [MAZES[maze], rivals, Difficulty.NAMES[d].to_lower()],
						"mode": MatchConfig.MODE_CLASSIC, "difficulty": d, "pacs": 1 + rivals, "maze": maze})
		for bots in [1, 7]:
			list.append({"name": "arena_1v%d_%s" % [bots, Difficulty.NAMES[d].to_lower()],
					"mode": MatchConfig.MODE_ARENA_FFA, "difficulty": d, "pacs": 1 + bots, "maze": -1})
	return list


## Phase 3.3: Arena large_timed (mode 2) on arena:large_v1, 1 + {1, 3, 7}
## bots, every difficulty. Kept apart from configs() so the Phase 2 list (and
## npc_navigation_test, which runs it) is unchanged.
static func large_configs() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for d in [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]:
		for bots in [1, 3, 7]:
			list.append({"name": "large_1v%d_%s" % [bots, Difficulty.NAMES[d].to_lower()],
					"mode": MatchConfig.MODE_ARENA_TIMED, "difficulty": d, "pacs": 1 + bots, "maze": -1,
					"level_ref": LevelCatalog.ARENA_LARGE})
	return list


## Phase 4.5: Expert (UtilityBot only; Hard ghosts) on the Arena maps.
static func expert_configs() -> Array[Dictionary]:
	return [
		{"name": "arena_1v7_expert", "mode": MatchConfig.MODE_ARENA_FFA, "difficulty": Difficulty.HARD, "skill": BotProfile.Skill.EXPERT, "pacs": 8, "maze": -1},
		{"name": "large_1v7_expert", "mode": MatchConfig.MODE_ARENA_TIMED, "difficulty": Difficulty.HARD, "skill": BotProfile.Skill.EXPERT, "pacs": 8, "maze": -1, "level_ref": LevelCatalog.ARENA_LARGE},
	]


## Builds one game. Classic starts on the requested maze and alternates from
## there, like the real level set shifted by one when maze = 1.
static func new_game(cfg: Dictionary, seed_value: int) -> Dictionary:
	var mc := MatchConfig.new()
	mc.mode = cfg["mode"]
	mc.ruleset = Difficulty.ruleset(mc.mode, cfg["difficulty"])
	mc.seed = seed_value
	mc.player_count = cfg["pacs"]
	var sim: Simulation
	if mc.mode == MatchConfig.MODE_CLASSIC:
		var shift: int = cfg["maze"]
		sim = Simulation.new(mc, ClassicMazes.maze(shift), func(i: int) -> LevelData: return ClassicMazes.maze(i + shift))
	else:
		sim = LevelCatalog.new_simulation(mc, cfg.get("level_ref", TestMazes.REF_ARENA_8P))
	var bots: Array[Controller] = []
	for i in mc.player_count:
		if cfg.get("utility", false):
			bots.append(UtilityBot.with_profile(cfg.get("skill", cfg["difficulty"]), BotProfile.Style.BALANCED, seed_value * 31 + i))
			continue
		var b := SimpleBot.with_skill(cfg["difficulty"], seed_value * 31 + i)
		b.stable_nav = not cfg.get("legacy", false)
		bots.append(b)
	return {"sim": sim, "bots": bots}


static func run_config(cfg: Dictionary, ticks: int) -> Dictionary:
	var mon := NavMonitor.new(cfg["name"])
	var done := 0
	var games := 0
	var seed_value := 1
	var levels := 0
	var detected := 0
	var recovered := 0
	var roam := RoamMeter.new()
	var timed: bool = cfg["mode"] == MatchConfig.MODE_ARENA_TIMED
	while done < ticks:
		var g := new_game(cfg, seed_value)
		var sim: Simulation = g["sim"]
		var bots: Array[Controller] = g["bots"]
		games += 1
		mon = _fresh_window(mon)
		roam.new_game()
		while not sim.state.ended and done < ticks:
			var f := InputFrame.new(bots.size())
			for i in bots.size():
				f.set_dir(i, bots[i].decide(sim, i))
			for e in sim.step(f):
				if e.type == SimEvent.Type.LEVEL_CLEARED:
					levels += 1
			mon.observe(sim)
			if timed:
				roam.observe(sim)
			done += 1
			# Classic: the scan only needs NPC movement, so a game whose pacs
			# are all out ends here
			if cfg["mode"] == MatchConfig.MODE_CLASSIC and _all_out(sim):
				break
		for b in bots:
			detected += b.get("stuck_detected")
			recovered += b.get("recoveries_done")
		seed_value += 1
	var r := {"name": cfg["name"], "ticks": done, "games": games, "levels_cleared": levels,
			"frozen": mon.frozen, "circling": mon.circling, "housed": mon.housed,
			"episodes": mon.total(), "samples": mon.samples, "bot_stuck_detected": detected, "bot_recoveries": recovered}
	if timed:
		r["empty_ticks"] = roam.empty_ticks
		r["roam_windows"] = roam.windows
		r["roam_min_tiles_10s"] = roam.min_tiles
	return r


## Keeps the counters but forgets per-actor history (new game, new actors).
static func _fresh_window(mon: NavMonitor) -> NavMonitor:
	var m := NavMonitor.new(mon._label)
	m.frozen = mon.frozen
	m.circling = mon.circling
	m.housed = mon.housed
	m.samples = mon.samples
	return m


static func _all_out(sim: Simulation) -> bool:
	for p in sim.state.pacs:
		if p.alive or p.lives > 0:
			return false
	return true
