extends SceneTree
## Phase 3.3 measurements for the AI on the Large Arena map (mode 2,
## arena:large_v1), docs/phase3-design.md section 7.2 step 3.3:
##
##   godot --headless -s tools/phase3/large_ai_report.gd -- --out=FILE.json [--ordering=200] [--matches=10]
##
##  1. full 1 + 7 matches per difficulty (game bots, SimpleBot.with_skill):
##     5 400 ticks, scores, items, rivals eaten, deaths, when the maze
##     emptied, roaming coverage, NavMonitor episodes, stuck recoveries,
##     replay verification and the final state hash (compared across
##     architectures)
##  2. difficulty ordering: 1 Hard vs 1 Easy, alternating slots; Hard ranks
##     first in >= 60 % (design acceptance)
## Deterministic: two runs give byte-identical JSON (no timings).

const REF := "arena:large_v1"
const ALL: Array[int] = [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]


func _initialize() -> void:
	var out := ""
	var ordering := 200
	var matches := 10
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--ordering="):
			ordering = int(a.trim_prefix("--ordering="))
		elif a.begins_with("--matches="):
			matches = int(a.trim_prefix("--matches="))
	var r := {"phase": "3.3 Large Arena AI", "engine": Engine.get_version_info()["string"],
			"arch": Engine.get_architecture_name(), "level_checksum": LevelCatalog.first_level(REF).checksum(),
			"full_matches": {}, "ordering": {}}
	for d in ALL:
		r["full_matches"][Difficulty.NAMES[d].to_lower()] = _full(d, matches)
	r["ordering"] = _ordering(ordering)
	var ok: bool = r["ordering"]["hard_first_pct"] >= 60.0
	for v in r["full_matches"].values():
		ok = ok and v["all_ok"]
	r["all_ok"] = ok
	var text := JSON.stringify(r, "  ", true)
	if out != "":
		var f := FileAccess.open(out, FileAccess.WRITE)
		f.store_string(text + "\n")
	print(text)
	print("LARGE_AI %s" % ("OK" if ok else "FAIL"))
	quit(0 if ok else 1)


static func _sim(d: int, pacs: int, seed_value: int, skills: Array) -> Dictionary:
	var mc := MatchConfig.new()
	mc.mode = MatchConfig.MODE_ARENA_TIMED
	mc.ruleset = Difficulty.ruleset(mc.mode, d)
	mc.seed = seed_value
	mc.player_count = pacs
	var sim := LevelCatalog.new_simulation(mc, REF)
	var bots: Array[SimpleBot] = []
	for i in pacs:
		bots.append(SimpleBot.with_skill(skills[i], seed_value * 31 + i))
	return {"sim": sim, "bots": bots}


static func _full(d: int, matches: int) -> Dictionary:
	var runs: Array = []
	var all_ok := true
	for k in matches:
		var seed_value := 3_330_000 + d * 1000 + k
		var skills := []
		skills.resize(8)
		skills.fill(d)
		var g := _sim(d, 8, seed_value, skills)
		var sim: Simulation = g["sim"]
		var bots: Array[SimpleBot] = g["bots"]
		var mon := NavMonitor.new("full")
		var roam := RoamMeter.new()
		var rp := Replay.new()
		rp.begin(sim, REF)
		var emptied := -1
		var rivals := 0
		while not sim.state.ended:
			var f := InputFrame.new(8)
			for i in 8:
				f.set_dir(i, bots[i].decide(sim, i))
			rp.record(sim.state.tick, f)
			for e in sim.step(f):
				if e.type == SimEvent.Type.PAC_EATEN_BY_PAC:
					rivals += 1
			rp.after_step(sim)
			mon.observe(sim)
			roam.observe(sim)
			if emptied < 0 and sim.state.items_left == 0:
				emptied = sim.state.tick
		rp.finish(sim)
		var v := ReplayVerifier.new()
		v.allowed_difficulties = ALL
		var verified: bool = v.verify(rp.to_bytes())["ok"]
		var stuck := 0
		var reached := 0
		var scores: Array = []
		var deaths := 0
		var min_score := 1 << 30
		for i in 8:
			stuck += bots[i].stuck_detected
			reached += bots[i].roam_reached
			scores.append(sim.state.pacs[i].score)
			min_score = mini(min_score, sim.state.pacs[i].score)
			deaths += sim.state.pacs[i].deaths
		var ok := sim.state.tick == 5400 and mon.total() == 0 and stuck == 0 and verified and min_score > 0 and roam.min_tiles >= 20
		all_ok = all_ok and ok
		runs.append({"seed": seed_value, "ticks": sim.state.tick, "end_reason": sim.state.end_reason,
				"emptied_tick": emptied, "scores": scores, "ranks": Array(sim.mode.ranks(sim)),
				"items_collected": Array(sim.state.items_collected), "rivals_eaten": rivals, "deaths": deaths,
				"nav_episodes": mon.total(), "stuck_detected": stuck, "roam_targets_reached": reached,
				"roam_min_tiles_10s": roam.min_tiles, "replay_verifies": verified,
				"final_hash": sim.state.hash_hex(), "ok": ok})
	var sum := func(key: String) -> int:
		var t := 0
		for r in runs:
			t += r[key]
		return t
	var emptied_s: Array = runs.map(func(r: Dictionary) -> float: return snappedf(r["emptied_tick"] / 30.0, 0.1))
	emptied_s.sort()
	return {"matches": matches, "all_ok": all_ok, "rivals_eaten_total": sum.call("rivals_eaten"),
			"deaths_total": sum.call("deaths"), "nav_episodes_total": sum.call("nav_episodes"),
			"stuck_detected_total": sum.call("stuck_detected"),
			"roam_min_tiles_10s": runs.map(func(r: Dictionary) -> int: return r["roam_min_tiles_10s"]).min(),
			"emptied_seconds_min_median_max": [emptied_s.front(), emptied_s[emptied_s.size() / 2], emptied_s.back()],
			"runs": runs}


## 1 Hard vs 1 Easy; slots alternate so spawns do not decide it.
static func _ordering(n: int) -> Dictionary:
	var hard_first := 0
	var easy_first := 0
	var tied := 0
	for k in n:
		var hard_slot := k % 2
		var skills := [Difficulty.EASY, Difficulty.EASY]
		skills[hard_slot] = Difficulty.HARD
		# the match ruleset alternates too (Normal presets differ only in speeds)
		var g := _sim(Difficulty.NORMAL, 2, 3_340_000 + k, skills)
		var sim: Simulation = g["sim"]
		var bots: Array[SimpleBot] = g["bots"]
		while not sim.state.ended:
			var f := InputFrame.new(2)
			for i in 2:
				f.set_dir(i, bots[i].decide(sim, i))
			sim.step(f)
		var ranks := sim.mode.ranks(sim)
		if ranks[hard_slot] == 1 and ranks[1 - hard_slot] == 2:
			hard_first += 1
		elif ranks[hard_slot] == 2:
			easy_first += 1
		else:
			tied += 1
	return {"matches": n, "ruleset": "Normal preset", "hard_first": hard_first, "easy_first": easy_first,
			"tied": tied, "hard_first_pct": snappedf(100.0 * hard_first / n, 0.1)}
