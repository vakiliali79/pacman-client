class_name RunVerifier
extends RefCounted
## Phase 7: verifies a submitted offline run and computes its result
## (docs/phase7-plan.md). Server side only: the run verifier worker
## (verify_main.gd) calls it for each run it claims; nothing on the client
## path uses it.
##
## Two passes over the replay:
## 1. ReplayVerifier: format, versions, preset ruleset, level, inputs,
##    checkpoints, final hash and scores, by re-simulation.
## 2. Bot check: the AI opponents are deterministic (GameSession.make_bot,
##    seeded by the match seed and slot), so every recorded opponent input
##    must equal what the real game AI decides at that tick. A modified client
##    that records passive or invented opponents fails here.
## Then the player's result (slot 0, the human slot of GameSession) is read
## from the re-simulated state, never from the client.
##
## verify() returns {ok, error, sim_version, result}; result is the
## dictionary the backend's progression.Result expects.

const HUMAN := GameSession.HUMAN
## The level set each mode is played on in the game (GameSetup).
const MODE_LEVELS := {
	MatchConfig.MODE_CLASSIC: LevelCatalog.CLASSIC,
	MatchConfig.MODE_ARENA_FFA: TestMazes.REF_ARENA_8P,
	MatchConfig.MODE_ARENA_TIMED: LevelCatalog.ARENA_LARGE,
}
const MODE_NAMES := {MatchConfig.MODE_CLASSIC: "classic", MatchConfig.MODE_ARENA_FFA: "arena", MatchConfig.MODE_ARENA_TIMED: "large_arena"}


## `bot_skill`: the opponents' skill the client says it used (GameSetup.bot_skill).
func verify(bytes: PackedByteArray, bot_skill: int) -> Dictionary:
	var parsed := Replay.parse(bytes)
	if not parsed["ok"]:
		return _fail(parsed["error"])
	var r: Replay = parsed["replay"]
	if r.sim_version != SimVersion.SIM_VERSION:
		return _fail(SimVersion.ERR_VERSION)   # progression counts the current version only
	var rv := ReplayVerifier.new()
	rv.allowed_difficulties = [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]
	var first := rv.verify_replay(r)
	if not first["ok"]:
		return _fail(first["error"])
	var cfg := MatchConfig.from_bytes(r.config_bytes)
	cfg.ruleset = Ruleset.from_bytes(r.ruleset_bytes)
	if MODE_LEVELS.get(cfg.mode, "") != r.level_ref:
		return _fail("level_not_allowed")
	if bot_skill < -1 or bot_skill > BotProfile.Skill.EXPERT:
		return _fail("bad_bot_skill")
	var setup := GameSetup.new()
	setup.mode = cfg.mode
	setup.difficulty = Difficulty.identify(cfg.mode, cfg.ruleset, cfg.sim_version)
	setup.ai_count = cfg.player_count - 1
	setup.seed = cfg.seed
	setup.level_ref = r.level_ref
	setup.ghost_count = cfg.ghost_count
	setup.sim_version = cfg.sim_version
	setup.bot_skill = bot_skill
	var sim := LevelCatalog.new_simulation(cfg, r.level_ref)
	var bots: Array[Controller] = [null]
	for i in range(1, cfg.player_count):
		bots.append(GameSession.make_bot(setup, i))
	var cursor := [0]
	while sim.state.tick < r.final_tick:
		var f := r.frame_for(sim.state.tick, cfg.player_count, cursor)
		for i in range(1, cfg.player_count):
			if bots[i].decide(sim, i) != f.dirs[i]:
				return _fail("bot_mismatch", sim.state.tick)
		sim.step(f)
	if sim.state.hash_hex() != r.final_hash:
		return _fail("final_hash_mismatch", sim.state.tick)   # cannot differ after pass 1; kept as a guard
	return {"ok": true, "error": "", "tick": sim.state.tick, "sim_version": r.sim_version, "result": _result(sim, setup)}


static func _result(sim: Simulation, setup: GameSetup) -> Dictionary:
	var p := sim.state.pacs[HUMAN]
	var ranks := sim.mode.ranks(sim)
	var items: PackedInt32Array = sim.state.items_collected
	return {
		"mode": MODE_NAMES[setup.mode],
		"players": sim.state.pacs.size(),
		"rank": ranks[HUMAN],
		"score": p.score,
		"items": items[HUMAN] if HUMAN < items.size() else p.pellets_eaten,
		"deaths": p.deaths,
		"ghosts_eaten": p.ghosts_eaten,
		"rivals_eaten": p.rivals_eaten,
		"level_reached": sim.state.level_index + 1 if setup.mode == MatchConfig.MODE_CLASSIC else 0,
		"ticks": sim.state.tick,
		"difficulty": setup.difficulty,
	}


static func _fail(e: String, tick: int = -1) -> Dictionary:
	return {"ok": false, "error": e, "tick": tick, "sim_version": SimVersion.SIM_VERSION, "result": {}}
