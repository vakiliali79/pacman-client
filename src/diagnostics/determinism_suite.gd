class_name DeterminismSuite
extends RefCounted
## Fixed scenarios whose per-tick state hashes must be identical on every
## platform (Android ARM64, Linux x86_64/ARM64). Included in debug builds so
## the same suite can run on a phone (see scenes/determinism_check.tscn).

## Sim version 2 scenarios (golden/sim_v2.json). Never changed: they also
## run stamped as version 3 and must give the same results (design §4.4).
## [name, mode, seed, players, ghosts, ticks, controller kind]
const SCENARIOS: Array = [
	["classic_scripted", MatchConfig.MODE_CLASSIC, 1, 1, 4, 5400, "scripted"],
	["ffa2_scripted", MatchConfig.MODE_ARENA_FFA, 0x5EED0001, 2, 4, 5400, "scripted"],
	["ffa8_scripted", MatchConfig.MODE_ARENA_FFA, 0x7FFF00FF1234, 8, 4, 5400, "scripted"],
	["ffa8_bots", MatchConfig.MODE_ARENA_FFA, 424242, 8, 4, 5400, "bot"],
	["ffa4_mixed", MatchConfig.MODE_ARENA_FFA, -987654321, 4, 4, 5400, "mixed"],
]

## Sim version 3 scenarios (golden/sim_v3.json): mode 2 only, independent of
## the version 2 file. The tick budget is above 5 400, so each run stops where
## the mode ends it (exactly 5 400 ticks). The first five (Phase 3.1) run on
## test mazes; the large_* ones (Phase 3.2) on the Large Arena map
## arena:large_v1. Entries are only ever added, never changed.
## [name, mode, seed, players, ghosts, ticks, controller kind, level ref]
const SCENARIOS_V3: Array = [
	["timed2_scripted", MatchConfig.MODE_ARENA_TIMED, 0x7111E002, 2, 4, 6000, "scripted", TestMazes.REF_ARENA_8P],
	["timed8_scripted", MatchConfig.MODE_ARENA_TIMED, 0x7111E008, 8, 4, 6000, "scripted", TestMazes.REF_ARENA_8P],
	["timed8_bots", MatchConfig.MODE_ARENA_TIMED, 3240008, 8, 4, 6000, "bot", TestMazes.REF_ARENA_8P],
	["timed4_mixed", MatchConfig.MODE_ARENA_TIMED, -3240004, 4, 4, 6000, "mixed", TestMazes.REF_ARENA_8P],
	["timed2_bots_emptied", MatchConfig.MODE_ARENA_TIMED, 3240102, 2, 2, 6000, "bot", TestMazes.REF_OPEN_ARENA],
	["large_timed2_scripted", MatchConfig.MODE_ARENA_TIMED, 0x1A26E002, 2, 4, 6000, "scripted", LevelCatalog.ARENA_LARGE],
	["large_timed8_scripted", MatchConfig.MODE_ARENA_TIMED, 0x1A26E008, 8, 4, 6000, "scripted", LevelCatalog.ARENA_LARGE],
	["large_timed8_bots", MatchConfig.MODE_ARENA_TIMED, 3250008, 8, 4, 6000, "bot", LevelCatalog.ARENA_LARGE],
	["large_timed4_mixed", MatchConfig.MODE_ARENA_TIMED, -3250004, 4, 4, 6000, "mixed", LevelCatalog.ARENA_LARGE],
]

## Sim version 4 scenarios (golden/sim_v4.json): the Arena modes with the
## version 4 ghost tiers, one per difficulty preset (the 9th field). Frozen
## with 0.4.1 (the 4.7b tier 2 cut-offs changed the Hard scenarios once,
## deliberately, before v4 was deployed); a change now is a new version.
## [name, mode, seed, players, ghosts, ticks, controller kind, level ref, difficulty]
const SCENARIOS_V4: Array = [
	["ffa4_mixed_easy", MatchConfig.MODE_ARENA_FFA, 0x4E000004, 4, 4, 5400, "mixed", TestMazes.REF_ARENA_8P, Difficulty.EASY],
	["ffa4_mixed_normal", MatchConfig.MODE_ARENA_FFA, 0x4E010004, 4, 4, 5400, "mixed", TestMazes.REF_ARENA_8P, Difficulty.NORMAL],
	["ffa8_bots_hard", MatchConfig.MODE_ARENA_FFA, 0x4E020008, 8, 4, 5400, "bot", TestMazes.REF_ARENA_8P, Difficulty.HARD],
	["timed8_bots_normal", MatchConfig.MODE_ARENA_TIMED, 4240008, 8, 4, 6000, "bot", TestMazes.REF_ARENA_8P, Difficulty.NORMAL],
	["large_timed8_bots_normal", MatchConfig.MODE_ARENA_TIMED, 4250008, 8, 4, 6000, "bot", LevelCatalog.ARENA_LARGE, Difficulty.NORMAL],
	["large_timed4_mixed_hard", MatchConfig.MODE_ARENA_TIMED, -4250004, 4, 4, 6000, "mixed", LevelCatalog.ARENA_LARGE, Difficulty.HARD],
]


## The version 2 scenarios, stamped with `version` (2 or 3).
static func run_all(version: int = 2) -> Dictionary:
	var out := {}
	for sc in SCENARIOS:
		out[sc[0]] = run_scenario(sc, version)
	return out


## The version 3 (mode 2) scenarios.
static func run_all_v3() -> Dictionary:
	var out := {}
	for sc in SCENARIOS_V3:
		out[sc[0]] = run_scenario(sc, 3)
	return out


## The version 4 scenarios.
static func run_all_v4() -> Dictionary:
	var out := {}
	for sc in SCENARIOS_V4:
		out[sc[0]] = run_scenario(sc, 4)
	return out


static func _level_ref(sc: Array) -> String:
	return sc[7] if sc.size() > 7 else TestMazes.REF_ARENA_8P


static func run_scenario(sc: Array, version: int = 2) -> Dictionary:
	var cfg := MatchConfig.new()
	cfg.sim_version = version
	cfg.mode = sc[1]
	cfg.seed = sc[2]
	cfg.player_count = sc[3]
	cfg.ghost_count = sc[4]
	if sc.size() > 8:
		cfg.ruleset = Difficulty.ruleset(cfg.mode, sc[8], version)
	var ticks: int = sc[5]
	var kind: String = sc[6]
	var sim := Simulation.new(cfg, LevelCatalog.first_level(_level_ref(sc)))
	var ctrls: Array[Controller] = []
	for i in cfg.player_count:
		if kind == "bot" or (kind == "mixed" and i % 2 == 1):
			ctrls.append(SimpleBot.new())
		else:
			ctrls.append(ScriptedController.new(cfg.seed + i * 1000003))
	var chain := HashingContext.new()
	chain.start(HashingContext.HASH_SHA256)
	var checkpoints := {}
	var events := 0
	var replay := Replay.new()
	replay.begin(sim, _level_ref(sc))
	for t in ticks:
		var f := InputFrame.new(cfg.player_count)
		for i in ctrls.size():
			f.set_dir(i, ctrls[i].decide(sim, i))
		replay.record(sim.state.tick, f)
		events += sim.step(f).size()
		replay.after_step(sim)
		chain.update(sim.state.serialize())   # every tick's full state
		if (t + 1) % 900 == 0:
			checkpoints[str(t + 1)] = sim.state.hash_hex()
		if sim.state.ended:
			break
	replay.finish(sim)
	var scores: Array = []
	for p in sim.state.pacs:
		scores.append(p.score)
	var out := {
		"level": sim.level.checksum(),
		"ticks_run": sim.state.tick,
		"tick_chain": chain.finish().hex_encode().substr(0, 16),
		"checkpoints": checkpoints,
		"final": sim.state.hash_hex(),
		"scores": scores,
		"events": events,
		"inputs": replay.inputs.size(),
		"replay_bytes": replay.to_bytes().size(),
	}
	if cfg.mode == MatchConfig.MODE_ARENA_TIMED:
		out["ended"] = sim.state.ended
		out["end_reason"] = sim.state.end_reason
		out["items_left"] = sim.state.items_left
		out["items_collected"] = Array(sim.state.items_collected)
		out["ranks"] = Array(sim.mode.ranks(sim))
	return out


## Records a scenario as a replay stamped with `version` (default: the
## current SIM_VERSION, as every new recording is).
static func record_replay(sc: Array, version: int = SimVersion.SIM_VERSION) -> PackedByteArray:
	var cfg := MatchConfig.new()
	cfg.sim_version = version
	cfg.mode = sc[1]; cfg.seed = sc[2]; cfg.player_count = sc[3]; cfg.ghost_count = sc[4]
	if sc.size() > 8:
		cfg.ruleset = Difficulty.ruleset(cfg.mode, sc[8], version)
	var live := Simulation.new(cfg, LevelCatalog.first_level(_level_ref(sc)))
	var ctrls: Array[Controller] = []
	for i in cfg.player_count:
		ctrls.append(SimpleBot.new() if i % 2 == 1 else ScriptedController.new(cfg.seed + i))
	var replay := Replay.new()
	replay.begin(live, _level_ref(sc))
	for t in sc[5]:
		var f := InputFrame.new(cfg.player_count)
		for i in ctrls.size():
			f.set_dir(i, ctrls[i].decide(live, i))
		replay.record(live.state.tick, f)
		live.step(f)
		replay.after_step(live)
		if live.state.ended:
			break
	replay.finish(live)
	return replay.to_bytes()


## Re-simulates a scenario purely from its recorded replay (no controllers),
## proving that a replay reproduces the run (basis for replay verification).
static func verify_replay_roundtrip(sc: Array, version: int = SimVersion.SIM_VERSION) -> bool:
	var v := ReplayVerifier.new()
	v.allowed_difficulties = [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]
	return v.verify(record_replay(sc, version))["ok"]
