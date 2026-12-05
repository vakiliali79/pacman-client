extends SceneTree
## Phase 3.0 baseline freeze (docs/phase3-design.md §7.2, step 3.0).
##
##   godot --headless -s tools/phase3/baseline_capture.gd -- --out=FILE.json [--write-fixtures]
##
## Read-only: drives the unchanged 0.2.2 code and records deterministic values
## only (no timings, no dates), so two runs give byte-identical JSON.
##  1. the five recorded determinism scenarios, compared with golden/sim_v2.json
##     (the golden file is only read)
##  2. level checksums (Small Arena = test:arena_8p, plus the other refs)
##  3. 5 400-tick reference runs, Classic and Small Arena, driven by the
##     shipped game bots: SHA-256 over every tick's full serialized state,
##     checkpoints every 900 ticks, final hash
##  4. Small Arena bot-driven matches (GameSession, 1 + 7, every difficulty)
##     played to the end, same hashing
##  5. replay fixtures in tests/fixtures/replays/ (written with
##     --write-fixtures), then read back from disk and verified

const GOLDEN := "res://tests/determinism/golden/sim_v2.json"
const FIXTURES := "res://tests/fixtures/replays"
const ALL: Array[int] = [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]

## [name, mode, level_ref, difficulty, pacs, seed, driver, expected ticks].
## driver "bots" = the shipped game bots (SimpleBot.with_skill), "scripted" =
## ScriptedController (seeded pseudo-random inputs, as in the golden suite).
## A Small Arena match ends when the maze is empty (Phase 2.2 rule): with the
## game bots that happens after about 180 ticks, so the 5 400-tick Small Arena
## reference uses scripted input; the bot-driven run is recorded to its end.
const REFERENCE_RUNS := [
	["classic_4p_normal_bots", MatchConfig.MODE_CLASSIC, LevelCatalog.CLASSIC, Difficulty.NORMAL, 4, 3101, "bots", 5400],
	["small_arena_8p_normal_scripted", MatchConfig.MODE_ARENA_FFA, TestMazes.REF_ARENA_8P, Difficulty.NORMAL, 8, 3102, "scripted", 5400],
	["small_arena_8p_normal_bots", MatchConfig.MODE_ARENA_FFA, TestMazes.REF_ARENA_8P, Difficulty.NORMAL, 8, 3102, "bots", -1],
]
const MATCH_SEED := 3200
const FIXTURE_SPECS := [
	["classic_normal_3rivals_s3301.parp", "classic", 3301],
	["small_arena_normal_1v7_s3302.parp", "arena", 3302],
]


func _initialize() -> void:
	var out := ""
	var write := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a == "--write-fixtures":
			write = true
	var r := {
		"phase": "3.0 baseline freeze",
		"code": "0.2.2-phase2, SIM_VERSION %d" % SimVersion.SIM_VERSION,
		"engine": Engine.get_version_info()["string"],
		"arch": Engine.get_architecture_name(),
		"golden": _golden(),
		"levels": _levels(),
		"reference_runs": _reference_runs(),
		"small_arena_bot_matches": _bot_matches(),
		"replay_fixtures": _fixtures(write),
	}
	var ok: bool = r["golden"]["all_match"] and r["replay_fixtures"]["all_ok"]
	for v in r["reference_runs"].values():
		ok = ok and v["meets_expectation"]
	for v in r["small_arena_bot_matches"].values():
		ok = ok and v["game_over"]
	r["all_ok"] = ok
	var text := JSON.stringify(r, "  ", true)
	if out != "":
		var f := FileAccess.open(out, FileAccess.WRITE)
		f.store_string(text + "\n")
	print(text)
	print("BASELINE %s" % ("OK" if ok else "FAIL"))
	quit(0 if ok else 1)


func _golden() -> Dictionary:
	var expected: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GOLDEN))["scenarios"]
	var got := DeterminismSuite.run_all()
	var res := {"file": GOLDEN, "scenarios": {}, "all_match": true}
	for name in expected:
		var e: Dictionary = expected[name]
		var g: Dictionary = got.get(name, {})
		var diff: Array = []
		for k in e:
			if JSON.stringify(_norm(e[k])) != JSON.stringify(_norm(g.get(k))):
				diff.append(k)
		res["scenarios"][name] = {"final": g.get("final"), "tick_chain": g.get("tick_chain"),
				"ticks_run": g.get("ticks_run"), "level": g.get("level"), "matches_golden": diff.is_empty(), "differs": diff}
		if not diff.is_empty():
			res["all_match"] = false
	res["count"] = expected.size()
	return res


## Godot's JSON parser returns every number as a float (766 -> 766.0), so
## numbers are compared as integers; hashes and other strings are compared as is.
static func _norm(v: Variant) -> Variant:
	if v is float and v == floorf(v):
		return int(v)
	if v is Array:
		return v.map(func(x: Variant) -> Variant: return _norm(x))
	if v is Dictionary:
		var o := {}
		for k in v:
			o[k] = _norm(v[k])
		return o
	return v


func _levels() -> Dictionary:
	var res := {}
	for ref in [TestMazes.REF_ARENA_8P, TestMazes.REF_ARENA_SMALL, TestMazes.REF_OPEN_ARENA, LevelCatalog.CLASSIC]:
		var lvl := LevelCatalog.first_level(ref)
		var items := 0
		for v in lvl.items:
			if v != LevelData.ITEM_NONE:
				items += 1
		res[ref] = {"checksum": lvl.checksum(), "size": "%dx%d" % [lvl.width, lvl.height],
				"pac_spawns": lvl.pac_spawns.size(), "items": items}
	res["classic_maze_b"] = {"checksum": ClassicMazes.maze(1).checksum()}
	res["small_arena_ref"] = TestMazes.REF_ARENA_8P
	return res


## The 3.0 baseline describes the version 2/3 rules: Classic and the Small
## Arena as in 0.2.2. Its runs stay at version 3; version 4 Classic is
## covered by golden_test (identical when stamped v4).
const BASELINE_VERSION := 3


static func _hash_run(sim: Simulation, step: Callable, max_ticks: int) -> Dictionary:
	var chain := HashingContext.new()
	chain.start(HashingContext.HASH_SHA256)
	var checkpoints := {}
	var events := 0
	while sim.state.tick < max_ticks and not sim.state.ended:
		events += (step.call() as Array).size()
		chain.update(sim.state.serialize())
		if sim.state.tick % 900 == 0:
			checkpoints[str(sim.state.tick)] = sim.state.hash_hex()
	var scores: Array = []
	for p in sim.state.pacs:
		scores.append(p.score)
	return {"ticks_run": sim.state.tick, "ended": sim.state.ended, "end_reason": sim.state.end_reason,
			"tick_chain": chain.finish().hex_encode().substr(0, 16), "checkpoints": checkpoints,
			"final": sim.state.hash_hex(), "scores": scores, "events": events,
			"placements": Array(sim.mode.placements(sim))}


static func _reference_runs() -> Dictionary:
	var res := {}
	for spec in REFERENCE_RUNS:
		var mc := MatchConfig.new()
		mc.sim_version = BASELINE_VERSION   # v4 changes Arena ghosts by design (Phase 4)
		mc.mode = spec[1]
		mc.ruleset = Difficulty.ruleset(mc.mode, spec[3])
		mc.seed = spec[5]
		mc.player_count = spec[4]
		var sim := LevelCatalog.new_simulation(mc, spec[2])
		var bots: Array[Controller] = []
		for i in mc.player_count:
			if spec[6] == "bots":
				bots.append(SimpleBot.with_skill(spec[3], mc.seed * 31 + i))   # shipped game bots
			else:
				bots.append(ScriptedController.new(mc.seed + i * 1000003))
		var step := func() -> Array:
			var f := InputFrame.new(bots.size())
			for i in bots.size():
				f.set_dir(i, bots[i].decide(sim, i))
			return sim.step(f)
		var r := _hash_run(sim, step, 5400)
		# 5 400 ticks expected, or (-1) a natural end before 5 400 (maze emptied)
		r["meets_expectation"] = r["ticks_run"] == spec[7] if spec[7] > 0 else (r["ended"] and r["end_reason"] == GameMode.END_ITEMS)
		r["config"] = {"mode": spec[1], "level_ref": spec[2], "difficulty": Difficulty.NAMES[spec[3]],
				"pacs": spec[4], "seed": spec[5],
				"drivers": "SimpleBot.with_skill (game bots)" if spec[6] == "bots" else "ScriptedController",
				"expected_ticks": spec[7] if spec[7] > 0 else "natural end (maze emptied)"}
		res[spec[0]] = r
	return res


static func _bot_matches() -> Dictionary:
	var res := {}
	for d in ALL:
		var setup := GameSetup.arena(d, 7)
		setup.sim_version = BASELINE_VERSION
		setup.seed = MATCH_SEED + d
		setup.autopilot = true
		var s := GameSession.new(setup)
		var step := func() -> Array:
			return s.step_once()
		var r := _hash_run(s.sim, step, 100000)
		r["game_over"] = s.phase == GameSession.Phase.GAME_OVER
		r["human_rank"] = s.human_rank()
		r["config"] = {"setup": "GameSetup.arena(%s, 7)" % Difficulty.NAMES[d], "seed": setup.seed,
				"level_ref": setup.level_ref, "autopilot": true}
		res[Difficulty.NAMES[d].to_lower()] = r
	return res


## Records a replay through GameSession (the shipped recording path).
static func _record(kind: String, seed_value: int) -> PackedByteArray:
	var setup := GameSetup.classic(Difficulty.NORMAL, 3) if kind == "classic" else GameSetup.arena(Difficulty.NORMAL, 7)
	setup.seed = seed_value
	setup.autopilot = true
	var s := GameSession.new(setup)
	var n := 0
	while s.phase != GameSession.Phase.GAME_OVER and n < 5400:
		s.step_once()
		n += 1
	if s.saved_replay_path != "":
		return FileAccess.get_file_as_bytes(s.saved_replay_path)
	s.replay.finish(s.sim)
	return s.replay.to_bytes()


func _fixtures(write: bool) -> Dictionary:
	var res := {"dir": FIXTURES, "files": {}, "all_ok": true}
	if write:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FIXTURES))
	for spec in FIXTURE_SPECS:
		var path: String = FIXTURES + "/" + spec[0]
		var fresh := _record(spec[1], spec[2])
		if write:
			var f := FileAccess.open(path, FileAccess.WRITE)
			f.store_buffer(fresh)
			f.close()
		var bytes := FileAccess.get_file_as_bytes(path)
		var v := ReplayVerifier.new()
		v.allowed_difficulties = ALL
		var vr := v.verify(bytes)
		var parsed := Replay.parse(bytes)
		var rp: Replay = parsed["replay"] if parsed["ok"] else null
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		ctx.update(bytes)
		var entry := {"exists": bytes.size() > 0, "bytes": bytes.size(), "sha256": ctx.finish().hex_encode(),
				"verify_ok": vr["ok"], "verify_error": vr["error"],
				"rerecorded_identical": fresh == bytes,
				"sim_version": rp.sim_version if rp else -1, "level_ref": rp.level_ref if rp else "",
				"final_tick": rp.final_tick if rp else -1, "scores": Array(rp.scores) if rp else []}
		res["files"][spec[0]] = entry
		if not (entry["verify_ok"] and entry["rerecorded_identical"]):
			res["all_ok"] = false
	return res
