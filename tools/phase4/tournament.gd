extends SceneTree
## Phase 4.7 tournament harness (docs/phase4-plan.md 4.7).
##
##   godot --headless -s tools/phase4/tournament.gd -- --part=PART --seeds=N [--shard=K/M] --out=FILE
##   godot --headless -s tools/phase4/tournament.gd -- --report OUT.json SHARD.json...
##
## Parts:
## * ladder: 4-way Large Arena matches (mode 2, 180 s, Normal ghosts = tier 1),
##   one UtilityBot per skill (Easy, Normal, Hard, Expert; Balanced), seats
##   rotated by seed. Pairwise results by final score.
## * ladder_small: the same on Small Arena (mode 1; ends when the maze is
##   empty or at 3:00).
## * duel: 1 v 1 Large Arena matches (mode 2, 180 s, Normal ghosts), every
##   skill pair, seats swapped by seed.
## * ghosts: 4 Normal UtilityBots against each ghost tier on the Large map,
##   60 s matches, at equal (Normal) ghost speeds and with the presets'
##   speeds (Easy/Normal/Hard). Ghost kills per bot per minute.
## Seeds are 4700000 + i; shards take every M-th seed, so shards can run in
## parallel and are merged by --report (pairwise counts, Elo, kill rates).

const SKILLS := 4


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--report" in args:
		_report(args)
		quit(0)
		return
	var part := "ladder"
	var seeds := 40
	var shard := 0
	var shards := 1
	var out := ""
	for a in args:
		if a.begins_with("--part="):
			part = a.trim_prefix("--part=")
		elif a.begins_with("--seeds="):
			seeds = a.trim_prefix("--seeds=").to_int()
		elif a.begins_with("--shard="):
			var kv := a.trim_prefix("--shard=").split("/")
			shard = kv[0].to_int()
			shards = kv[1].to_int()
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	var t0 := Time.get_ticks_msec()
	var res: Dictionary
	match part:
		"ladder":
			res = _ladder(seeds, shard, shards, MatchConfig.MODE_ARENA_TIMED, LevelCatalog.ARENA_LARGE)
		"ladder_small":
			res = _ladder(seeds, shard, shards, MatchConfig.MODE_ARENA_FFA, TestMazes.REF_ARENA_8P)
		"ghosts":
			res = _ghosts(seeds, shard, shards)
		"duel":
			res = _duel(seeds, shard, shards)
	res["part"] = part
	res["wall_seconds"] = (Time.get_ticks_msec() - t0) / 1000.0
	var text := JSON.stringify(res, " ", true)
	if out != "":
		FileAccess.open(out, FileAccess.WRITE).store_string(text)
	print("TOURNAMENT %s shard %d/%d: %d matches, %.0f s" % [part, shard, shards, res.get("matches", 0), res["wall_seconds"]])
	quit(0)


## wins[a][b] = matches where skill a scored more than skill b; ties counted apart.
func _ladder(seeds: int, shard: int, shards: int, mode: int, ref: String) -> Dictionary:
	var wins := []
	var ties := []
	var score_sum := [0, 0, 0, 0]
	var deaths := [0, 0, 0, 0]
	var pellets := [0, 0, 0, 0]
	var ghosts := [0, 0, 0, 0]
	var rivals := [0, 0, 0, 0]
	var modes := []
	for a in SKILLS:
		var m := []
		m.resize(UtilityBot.Mode.size())
		m.fill(0)
		modes.append(m)
	for a in SKILLS:
		var w := []
		w.resize(SKILLS)
		w.fill(0)
		wins.append(w)
		ties.append(w.duplicate())
	var matches := 0
	for i in range(shard, seeds, shards):
		var seed_value := 4700000 + i
		var cfg := MatchConfig.new()
		cfg.mode = mode
		cfg.seed = seed_value
		cfg.player_count = SKILLS
		cfg.ruleset = Difficulty.ruleset(mode, Difficulty.NORMAL)
		var sim := LevelCatalog.new_simulation(cfg, ref)
		var skill_of := []   # slot -> skill (seats rotate)
		var bots: Array[UtilityBot] = []
		for slot in SKILLS:
			var skill := (slot + i) % SKILLS
			skill_of.append(skill)
			bots.append(UtilityBot.with_profile(skill, BotProfile.Style.BALANCED, seed_value * 31 + slot))
		while not sim.state.ended and sim.state.tick < 5400:
			var f := InputFrame.new(SKILLS)
			for slot in SKILLS:
				f.set_dir(slot, bots[slot].decide(sim, slot))
			sim.step(f)
		matches += 1
		for a in SKILLS:
			var pa := sim.state.pacs[a]
			score_sum[skill_of[a]] += pa.score
			deaths[skill_of[a]] += pa.deaths
			pellets[skill_of[a]] += pa.pellets_eaten
			ghosts[skill_of[a]] += pa.ghosts_eaten
			rivals[skill_of[a]] += pa.rivals_eaten
			for k in UtilityBot.Mode.size():
				modes[skill_of[a]][k] += bots[a].mode_ticks[k]
			for b in SKILLS:
				if a == b:
					continue
				var pb := sim.state.pacs[b]
				if pa.score > pb.score:
					wins[skill_of[a]][skill_of[b]] += 1
				elif pa.score == pb.score:
					ties[skill_of[a]][skill_of[b]] += 1
	return {"matches": matches, "wins": wins, "ties": ties, "score_sum": score_sum, "deaths": deaths,
			"pellets": pellets, "ghosts": ghosts, "rivals": rivals, "modes": modes}


## wins[a][b] over 1 v 1 matches of every skill pair (a < b), seats swapped
## by seed; same table format as the ladder.
func _duel(seeds: int, shard: int, shards: int) -> Dictionary:
	var wins := []
	var ties := []
	for a in SKILLS:
		var w := []
		w.resize(SKILLS)
		w.fill(0)
		wins.append(w)
		ties.append(w.duplicate())
	var score_sum := [0, 0, 0, 0]
	var deaths := [0, 0, 0, 0]
	var matches := 0
	for i in range(shard, seeds, shards):
		var seed_value := 4700000 + i
		for a in SKILLS:
			for b in range(a + 1, SKILLS):
				var pair: Array = [a, b] if i % 2 == 0 else [b, a]
				var cfg := MatchConfig.new()
				cfg.mode = MatchConfig.MODE_ARENA_TIMED
				cfg.seed = seed_value
				cfg.player_count = 2
				var sim := LevelCatalog.new_simulation(cfg, LevelCatalog.ARENA_LARGE)
				var bots: Array[UtilityBot] = []
				for slot in 2:
					bots.append(UtilityBot.with_profile(pair[slot], BotProfile.Style.BALANCED, seed_value * 31 + slot))
				while not sim.state.ended and sim.state.tick < 5400:
					var f := InputFrame.new(2)
					for slot in 2:
						f.set_dir(slot, bots[slot].decide(sim, slot))
					sim.step(f)
				matches += 1
				var s0 := sim.state.pacs[0].score
				var s1 := sim.state.pacs[1].score
				for slot in 2:
					score_sum[pair[slot]] += sim.state.pacs[slot].score
					deaths[pair[slot]] += sim.state.pacs[slot].deaths
				if s0 > s1:
					wins[pair[0]][pair[1]] += 1
				elif s1 > s0:
					wins[pair[1]][pair[0]] += 1
				else:
					ties[pair[0]][pair[1]] += 1
					ties[pair[1]][pair[0]] += 1
	return {"matches": matches, "wins": wins, "ties": ties, "score_sum": score_sum, "deaths": deaths}


## kills[speed][tier] = ghost kills summed over bots; bot_minutes[speed][tier].
func _ghosts(seeds: int, shard: int, shards: int) -> Dictionary:
	var kills := {}
	var minutes := {}
	var matches := 0
	for speed in ["equal", "preset"]:
		kills[speed] = [0, 0, 0]
		minutes[speed] = [0.0, 0.0, 0.0]
		for tier in 3:
			for i in range(shard, seeds, shards):
				var seed_value := 4700000 + i
				var cfg := MatchConfig.new()
				cfg.mode = MatchConfig.MODE_ARENA_TIMED
				cfg.seed = seed_value
				cfg.player_count = 4
				var r := Difficulty.ruleset(cfg.mode, tier if speed == "preset" else Difficulty.NORMAL)
				r.ghost_tier = tier
				cfg.ruleset = r
				var sim := LevelCatalog.new_simulation(cfg, LevelCatalog.ARENA_LARGE)
				var bots: Array[UtilityBot] = []
				for slot in 4:
					bots.append(UtilityBot.with_profile(BotProfile.Skill.NORMAL, BotProfile.Style.BALANCED, seed_value * 31 + slot))
				while not sim.state.ended and sim.state.tick < 1800:
					var f := InputFrame.new(4)
					for slot in 4:
						f.set_dir(slot, bots[slot].decide(sim, slot))
					for e in sim.step(f):
						if e.type == SimEvent.Type.PAC_DIED:
							kills[speed][tier] += 1
				minutes[speed][tier] += 4.0 * sim.state.tick / (60.0 * Simulation.HZ)
				matches += 1
	return {"matches": matches, "kills": kills, "bot_minutes": minutes}


# --- report ------------------------------------------------------------------

func _report(args: PackedStringArray) -> void:
	var out := ""
	var merged := {}
	for a in args:
		if a == "--report" or not a.ends_with(".json"):
			continue
		if out == "":
			out = a
			continue
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(a))
		var part: String = d["part"]
		if not merged.has(part):
			merged[part] = d
			continue
		_add(merged[part], d)
	var report := {}
	for part: String in merged:
		var d: Dictionary = merged[part]
		if part.begins_with("ladder") or part == "duel":
			report[part] = _ladder_table(d)
		else:
			report[part] = _ghost_table(d)
		print(JSON.stringify(report[part], "  "))
	FileAccess.open(out, FileAccess.WRITE).store_string(JSON.stringify(report, " ", true))


static func _add(into: Dictionary, d: Dictionary) -> void:
	for k: String in d:
		var v: Variant = d[k]
		if v is float or v is int:
			into[k] = into[k] + v
		elif v is Array:
			into[k] = _add_arr(into[k], v)
		elif v is Dictionary:
			_add(into[k], v)


static func _add_arr(a: Array, b: Array) -> Array:
	var out := []
	for i in a.size():
		out.append(_add_arr(a[i], b[i]) if a[i] is Array else a[i] + b[i])
	return out


static func _ladder_table(d: Dictionary) -> Dictionary:
	var n := int(d["matches"])
	var per_pair := n / 6.0 if not d.has("modes") else float(n)   # duel: 6 pairs per seed
	var wins: Array = d["wins"]
	var ties: Array = d["ties"]
	var pair := {}
	for a in SKILLS:
		for b in SKILLS:
			if a < b:
				var key := "%s_vs_%s" % [BotProfile.SKILL_NAMES[a], BotProfile.SKILL_NAMES[b]]
				pair[key] = {"wins_a": wins[a][b], "wins_b": wins[b][a], "ties": ties[a][b],
						"b_win_rate": snappedf(float(wins[b][a]) / maxf(1.0, per_pair), 0.001)}
	# Bradley-Terry fit on pairwise wins (ties as half), reported as Elo
	var s := [1.0, 1.0, 1.0, 1.0]
	for it in 200:
		var ns := []
		for a in SKILLS:
			var w := 0.0
			var den := 0.0
			for b in SKILLS:
				if a == b:
					continue
				var games := float(wins[a][b] + wins[b][a] + ties[a][b])
				w += wins[a][b] + 0.5 * ties[a][b]
				den += games / (s[a] + s[b])
			ns.append(maxf(1e-6, w) / maxf(1e-9, den))
		var g := 1.0
		for v in ns:
			g *= v
		g = pow(g, 1.0 / SKILLS)
		for a in SKILLS:
			s[a] = ns[a] / g
	var elo := {}
	var mean_score := {}
	var mean_deaths := {}
	var detail := {}
	for a in SKILLS:
		elo[BotProfile.SKILL_NAMES[a]] = roundi(1500 + 400.0 * log(s[a]) / log(10.0))
		var appearances: float = n if d.has("modes") else per_pair * 3.0
		mean_score[BotProfile.SKILL_NAMES[a]] = roundi(float(d["score_sum"][a]) / maxf(1.0, appearances))
		mean_deaths[BotProfile.SKILL_NAMES[a]] = snappedf(float(d["deaths"][a]) / maxf(1.0, appearances), 0.01)
		if not d.has("modes"):
			continue
		var m: Array = d["modes"][a]
		var tot := 0.0
		for v in m:
			tot += v
		var mode_share := {}
		for k in m.size():
			mode_share[UtilityBot.MODE_NAMES[k]] = snappedf(m[k] / maxf(1.0, tot), 0.001)
		detail[BotProfile.SKILL_NAMES[a]] = {"pellets": snappedf(float(d["pellets"][a]) / maxf(1.0, n), 0.1), "ghosts": snappedf(float(d["ghosts"][a]) / maxf(1.0, n), 0.01),
				"rivals": snappedf(float(d["rivals"][a]) / maxf(1.0, n), 0.01), "decision_modes": mode_share}
	return {"matches": n, "elo": elo, "mean_score": mean_score, "mean_deaths": mean_deaths, "per_match": detail, "pairs": pair}


static func _ghost_table(d: Dictionary) -> Dictionary:
	var out := {"matches": d["matches"]}
	for speed: String in d["kills"]:
		var row := {}
		for tier in 3:
			row["tier_%d" % tier] = snappedf(float(d["kills"][speed][tier]) / maxf(1e-9, float(d["bot_minutes"][speed][tier])), 0.001)
		out["kills_per_bot_minute_%s" % speed] = row
	return out
