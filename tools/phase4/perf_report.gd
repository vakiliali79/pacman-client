extends SceneTree
## Phase 4.8 tick cost (docs/phase4-plan.md 4.8), headless, this machine:
##
##   godot --headless -s tools/phase4/perf_report.gd -- [--seeds=3] [--ticks=1800] [--out=FILE]
##
## Large Arena (mode 2), 8 pacs = 1 scripted "human" + 7 UtilityBots (one
## skill per run, styles mixed), 6 ghosts, for each ghost tier. Reports
## microseconds per tick for the simulation step and for the bots' decisions
## (mean, p99, max). The device target (≤ 1 ms per tick on the phone) needs
## a device; this measures the host only.


func _initialize() -> void:
	var seeds := 3
	var ticks := 1800
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="):
			seeds = a.trim_prefix("--seeds=").to_int()
		elif a.begins_with("--ticks="):
			ticks = a.trim_prefix("--ticks=").to_int()
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	var lvl := LevelCatalog.first_level(LevelCatalog.ARENA_LARGE)
	var runs := []
	for tier in 3:
		for skill in [BotProfile.Skill.NORMAL, BotProfile.Skill.EXPERT]:
			var sim_us := PackedInt32Array()
			var bot_us := PackedInt32Array()
			for s in seeds:
				var cfg := MatchConfig.new()
				cfg.mode = MatchConfig.MODE_ARENA_TIMED
				cfg.seed = 4800000 + s
				cfg.player_count = 8
				cfg.ghost_count = 6
				cfg.ruleset.ghost_tier = tier
				var sim := Simulation.new(cfg, lvl)
				var cs: Array[Controller] = [ScriptedController.new(s)]
				for i in range(1, 8):
					cs.append(UtilityBot.with_profile(skill, (i - 1) % 4, s * 10 + i))
				for t in ticks:
					var f := InputFrame.new(8)
					var t0 := Time.get_ticks_usec()
					for i in 8:
						f.set_dir(i, cs[i].decide(sim, i))
					var t1 := Time.get_ticks_usec()
					sim.step(f)
					var t2 := Time.get_ticks_usec()
					bot_us.append(t1 - t0)
					sim_us.append(t2 - t1)
			runs.append({"ghost_tier": tier, "bot_skill": BotProfile.SKILL_NAMES[skill],
					"sim_us": _stats(sim_us), "bots_us": _stats(bot_us)})
			print("PERF tier %d %s sim %s bots %s" % [tier, BotProfile.SKILL_NAMES[skill], runs[-1]["sim_us"], runs[-1]["bots_us"]])
	var res := {"map": LevelCatalog.ARENA_LARGE, "pacs": 8, "bots": 7, "ghosts": 6, "seeds": seeds, "ticks": ticks,
			"arch": Engine.get_architecture_name(), "engine": Engine.get_version_info()["string"],
			"host": "headless, cloud container (not a phone)", "runs": runs}
	if out != "":
		FileAccess.open(out, FileAccess.WRITE).store_string(JSON.stringify(res, " ", true))
	quit(0)


static func _stats(v: PackedInt32Array) -> Dictionary:
	var a := Array(v)
	a.sort()
	var sum := 0
	for x in a:
		sum += x
	return {"mean": snappedf(float(sum) / maxf(1.0, a.size()), 0.1), "p99": a[int(a.size() * 0.99)], "max": a[-1]}
