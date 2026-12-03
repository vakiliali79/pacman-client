class_name DeterminismSuite
extends RefCounted
## Fixed scenarios whose per-tick state hashes must be identical on every
## platform (Android ARM64, Linux x86_64/ARM64). Included in debug builds so
## the same suite can run on a phone (see scenes/determinism_check.tscn).

## [name, mode, seed, players, ghosts, ticks, controller kind]
const SCENARIOS: Array = [
	["classic_scripted", MatchConfig.MODE_CLASSIC, 1, 1, 4, 5400, "scripted"],
	["ffa2_scripted", MatchConfig.MODE_ARENA_FFA, 0x5EED0001, 2, 4, 5400, "scripted"],
	["ffa8_scripted", MatchConfig.MODE_ARENA_FFA, 0x7FFF00FF1234, 8, 4, 5400, "scripted"],
	["ffa8_bots", MatchConfig.MODE_ARENA_FFA, 424242, 8, 4, 5400, "bot"],
	["ffa4_mixed", MatchConfig.MODE_ARENA_FFA, -987654321, 4, 4, 5400, "mixed"],
]


static func run_all() -> Dictionary:
	var out := {}
	for sc in SCENARIOS:
		out[sc[0]] = run_scenario(sc)
	return out


static func run_scenario(sc: Array) -> Dictionary:
	var cfg := MatchConfig.new()
	cfg.mode = sc[1]
	cfg.seed = sc[2]
	cfg.player_count = sc[3]
	cfg.ghost_count = sc[4]
	var ticks: int = sc[5]
	var kind: String = sc[6]
	var sim := Simulation.new(cfg, TestMazes.arena_8p())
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
	replay.config_bytes = cfg.to_bytes()
	replay.level_checksum = sim.level.checksum()
	for t in ticks:
		var f := InputFrame.new(cfg.player_count)
		for i in ctrls.size():
			f.set_dir(i, ctrls[i].decide(sim, i))
		replay.record(sim.state.tick, f)
		events += sim.step(f).size()
		chain.update(sim.state.serialize())   # every tick's full state
		if (t + 1) % 900 == 0:
			checkpoints[str(t + 1)] = sim.state.hash_hex()
		if sim.state.ended:
			break
	var scores: Array = []
	for p in sim.state.pacs:
		scores.append(p.score)
	return {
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


## Re-simulates a scenario purely from its recorded inputs (no controllers),
## proving that a replay reproduces the run (basis for replay verification).
static func verify_replay_roundtrip(sc: Array) -> bool:
	var cfg := MatchConfig.new()
	cfg.mode = sc[1]; cfg.seed = sc[2]; cfg.player_count = sc[3]; cfg.ghost_count = sc[4]
	var lvl := TestMazes.arena_8p()
	var live := Simulation.new(cfg, lvl)
	var ctrls: Array[Controller] = []
	for i in cfg.player_count:
		ctrls.append(SimpleBot.new() if i % 2 == 1 else ScriptedController.new(cfg.seed + i))
	var replay := Replay.new()
	for t in sc[5]:
		var f := InputFrame.new(cfg.player_count)
		for i in ctrls.size():
			f.set_dir(i, ctrls[i].decide(live, i))
		replay.record(live.state.tick, f)
		live.step(f)
		if live.state.ended:
			break
	var again := Simulation.new(cfg, lvl)
	var cursor := [0]
	while again.state.tick < live.state.tick:
		again.step(replay.frame_for(again.state.tick, cfg.player_count, cursor))
	return again.state.hash_hex() == live.state.hash_hex()
