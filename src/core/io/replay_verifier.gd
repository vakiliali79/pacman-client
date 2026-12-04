class_name ReplayVerifier
extends RefCounted
## Verifies a replay by re-simulating it. Used by tests now, by the server
## for leaderboard submissions later (Phase 8).
##
## Result: {"ok": bool, "error": String, "tick": int, "scores": PackedInt32Array}
## Errors: any Replay.parse error, sim_version_mismatch (version not in
## SimVersion.SUPPORTED), unknown_mode, mode_not_in_version, bad_config,
## bad_ruleset, ruleset_not_allowed, unknown_level, level_mismatch,
## bad_inputs, bad_checkpoints, ended_early, checkpoint_mismatch,
## final_hash_mismatch, end_mismatch, score_mismatch.

## Resolves a level_ref to its first LevelData (null when unknown).
var level_resolver: Callable = LevelCatalog.first_level
## Resolves a level_ref to its level sequence (invalid Callable: one level).
var source_resolver: Callable = LevelCatalog.source
## Leaderboard verification requires a preset ruleset: by default only the
## mode's default (Normal); offline replays also allow the other presets.
var require_default_ruleset := true
var allowed_difficulties: Array[int] = [Difficulty.NORMAL]
## Upper bound on ticks a replay may claim (default: 4 hours).
var max_ticks: int = 4 * 3600 * Simulation.HZ


func verify(bytes: PackedByteArray) -> Dictionary:
	var parsed := Replay.parse(bytes)
	if not parsed["ok"]:
		return _fail(parsed["error"])
	return verify_replay(parsed["replay"])


func verify_replay(r: Replay) -> Dictionary:
	if not r.sim_version in SimVersion.SUPPORTED:
		return _fail(SimVersion.ERR_VERSION)
	if r.config_bytes.size() != 13:
		return _fail("bad_config")
	var cfg := MatchConfig.from_bytes(r.config_bytes)
	if cfg.sim_version != r.sim_version or cfg.player_count < 1 or cfg.player_count > 8 or cfg.ghost_count > 8:
		return _fail("bad_config")
	var version_error := SimVersion.check(cfg.sim_version, cfg.mode)
	if version_error != "":
		return _fail(version_error)
	var rules := Ruleset.from_bytes(r.ruleset_bytes)
	if rules == null or (rules.ghost_tier >= 0) != Difficulty.tiered(cfg.mode, cfg.sim_version):
		return _fail("bad_ruleset")   # the ghost tier exists exactly in v4+ Arena rulesets
	if require_default_ruleset and not (Difficulty.identify(cfg.mode, rules, cfg.sim_version) in allowed_difficulties):
		return _fail("ruleset_not_allowed")
	cfg.ruleset = rules
	var lvl: LevelData = level_resolver.call(r.level_ref)
	if lvl == null:
		return _fail("unknown_level")
	if lvl.checksum() != r.level_checksum or lvl.pac_spawns.size() < cfg.player_count:
		return _fail("level_mismatch")
	if r.final_tick < 1 or r.final_tick > max_ticks or r.scores.size() != cfg.player_count:
		return _fail("bad_inputs")
	var last := -1
	for v in r.inputs:
		var t := v >> 8
		var slot := (v >> 4) & 0xF
		var d := v & 0xF
		if t < last or t >= r.final_tick or slot >= cfg.player_count or d < Dir.UP or d > Dir.LEFT:
			return _fail("bad_inputs")
		last = t
	last = 0
	for t in r.checkpoint_ticks:
		if t <= last or t > r.final_tick:
			return _fail("bad_checkpoints")
		last = t
	var sim := Simulation.new(cfg, lvl, source_resolver.call(r.level_ref))
	var cursor := [0]
	var cp := 0
	while sim.state.tick < r.final_tick:
		if sim.state.ended:
			return _fail("ended_early", sim.state.tick)
		sim.step(r.frame_for(sim.state.tick, cfg.player_count, cursor))
		if cp < r.checkpoint_ticks.size() and sim.state.tick == r.checkpoint_ticks[cp]:
			if sim.state.hash_hex() != r.checkpoint_hashes[cp]:
				return _fail("checkpoint_mismatch", sim.state.tick)
			cp += 1
	if sim.state.hash_hex() != r.final_hash:
		return _fail("final_hash_mismatch", sim.state.tick)
	if sim.state.end_reason != r.end_reason:
		return _fail("end_mismatch", sim.state.tick)
	var scores := PackedInt32Array()
	for p in sim.state.pacs:
		scores.append(p.score)
	if scores != r.scores:
		return _fail("score_mismatch", sim.state.tick)
	return {"ok": true, "error": "", "tick": sim.state.tick, "scores": scores}


static func _fail(e: String, tick: int = -1) -> Dictionary:
	return {"ok": false, "error": e, "tick": tick, "scores": PackedInt32Array()}
