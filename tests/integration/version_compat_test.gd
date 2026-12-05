extends TestCase
## Phase 3.1: SIM_VERSION 3 migration and replay compatibility
## (docs/phase3-design.md §4 and §7.1). Phase 4.0: version 4 (ghost tiers in
## the Arena modes); versions 2 and 3 keep their rules exactly.

const SECRET := "interop-test-secret"
const BASELINE := "res://results/phase3/baseline_capture.json"
const FIXTURES := "res://tests/fixtures/replays"


func test_version_rules_table() -> void:
	check_eq(SimVersion.SIM_VERSION, 4, "new matches record version 4")
	check_eq(SimVersion.SUPPORTED, [2, 3, 4] as Array[int], "versions 2, 3 and 4 supported")
	var cases := [
		# [version, mode, expected]
		[2, MatchConfig.MODE_CLASSIC, ""], [2, MatchConfig.MODE_ARENA_FFA, ""],
		[2, MatchConfig.MODE_ARENA_TIMED, SimVersion.ERR_MODE_NOT_IN_VERSION],
		[3, MatchConfig.MODE_CLASSIC, ""], [3, MatchConfig.MODE_ARENA_FFA, ""], [3, MatchConfig.MODE_ARENA_TIMED, ""],
		[2, 3, SimVersion.ERR_UNKNOWN_MODE], [3, 3, SimVersion.ERR_UNKNOWN_MODE], [3, 7, SimVersion.ERR_UNKNOWN_MODE], [3, 255, SimVersion.ERR_UNKNOWN_MODE],
		[4, MatchConfig.MODE_CLASSIC, ""], [4, MatchConfig.MODE_ARENA_FFA, ""], [4, MatchConfig.MODE_ARENA_TIMED, ""], [4, 3, SimVersion.ERR_UNKNOWN_MODE],
		[1, MatchConfig.MODE_CLASSIC, SimVersion.ERR_VERSION], [5, MatchConfig.MODE_ARENA_TIMED, SimVersion.ERR_VERSION], [0, 1, SimVersion.ERR_VERSION],
	]
	for c in cases:
		check_eq(SimVersion.check(c[0], c[1]), c[2], "v%d mode %d" % [c[0], c[1]])
	check_eq(MatchConfig.new().sim_version, 4, "a new MatchConfig is version 4")


func test_unknown_mode_never_runs_as_another_mode() -> void:
	check(Modes.create(7) == null, "no fallback for an unknown mode id")
	check(Modes.create(MatchConfig.MODE_ARENA_TIMED) is Modes.ArenaTimedMode)
	check(Modes.create(MatchConfig.MODE_ARENA_FFA) is Modes.ArenaFfaMode)
	for bad in [[3, 7], [2, MatchConfig.MODE_ARENA_TIMED], [5, MatchConfig.MODE_ARENA_FFA]]:
		var cfg := MatchConfig.new()
		cfg.mode = bad[1]
		cfg.sim_version = bad[0]
		cfg.player_count = 2
		var sim := Simulation.new(cfg, TestMazes.arena_8p())
		check(sim.config_error != "" and sim.mode == null, "v%d mode %d rejected (%s)" % [bad[0], bad[1], sim.config_error])
		check(sim.state.ended and sim.step(InputFrame.new(2)).is_empty() and sim.state.tick == 0, "inert: never steps")


static func _with(bytes: PackedByteArray, version: int, mode: int) -> PackedByteArray:
	var r: Replay = Replay.parse(bytes)["replay"]
	var cfg := MatchConfig.from_bytes(r.config_bytes)
	cfg.sim_version = version
	cfg.mode = mode
	r.sim_version = version
	r.config_bytes = cfg.to_bytes()
	return r.to_bytes()


func test_verifier_applies_version_rules() -> void:
	var v := ReplayVerifier.new()
	var ffa := DeterminismSuite.record_replay(["ffa", MatchConfig.MODE_ARENA_FFA, 11, 2, 4, 600, "mixed"])
	var timed := DeterminismSuite.record_replay(["timed", MatchConfig.MODE_ARENA_TIMED, 12, 2, 4, 600, "mixed"])
	check(v.verify(ffa)["ok"], "v4 Small Arena replay")
	check(v.verify(timed)["ok"], "v4 mode 2 replay (600 ticks recorded)")
	var ffa3 := DeterminismSuite.record_replay(["ffa", MatchConfig.MODE_ARENA_FFA, 11, 2, 4, 600, "mixed"], 3)
	check(v.verify(ffa3)["ok"], "v3 Small Arena replay")
	check(v.verify(_with(ffa3, 2, MatchConfig.MODE_ARENA_FFA))["ok"], "the same Small Arena run as version 2 verifies (identical states)")
	check_eq(v.verify(_with(ffa3, 4, MatchConfig.MODE_ARENA_FFA))["error"], "bad_ruleset", "a v3 (untiered) ruleset in a v4 Arena replay")
	check_eq(v.verify(_with(ffa, 3, MatchConfig.MODE_ARENA_FFA))["error"], "bad_ruleset", "a v4 (tiered) ruleset in a v3 replay")
	check_eq(v.verify(_with(timed, 2, MatchConfig.MODE_ARENA_TIMED))["error"], SimVersion.ERR_MODE_NOT_IN_VERSION, "v2 + mode 2")
	check_eq(v.verify(_with(timed, 3, 7))["error"], SimVersion.ERR_UNKNOWN_MODE, "unknown mode")
	check_eq(v.verify(_with(ffa, 1, MatchConfig.MODE_ARENA_FFA))["error"], SimVersion.ERR_VERSION, "version 1")
	check_eq(v.verify(_with(timed, 5, MatchConfig.MODE_ARENA_TIMED))["error"], SimVersion.ERR_VERSION, "version 5")


## Old builds (0.1.x-0.2.2) accept only sim_version == 2 in replays and
## tickets. Every mode 2 artifact carries version 3, and (v2, mode 2) cannot
## be produced or accepted, so an old build never runs mode 2 as Arena FFA.
func test_old_client_cannot_read_mode_2() -> void:
	var bytes := DeterminismSuite.record_replay(["timed", MatchConfig.MODE_ARENA_TIMED, 13, 2, 4, 300, "mixed"])
	var r: Replay = Replay.parse(bytes)["replay"]
	check_eq(r.sim_version, SimVersion.SIM_VERSION, "replay header version")
	check_eq(MatchConfig.from_bytes(r.config_bytes).sim_version, SimVersion.SIM_VERSION, "config version")
	var old_replay_check := func(rp: Replay) -> String:   # replay_verifier.gd in 0.2.2
		return "sim_version_mismatch" if rp.sim_version != 2 else ""
	check_eq(old_replay_check.call(r), "sim_version_mismatch", "a 0.2.2 verifier rejects it")
	var cfg := MatchConfig.new()
	cfg.mode = MatchConfig.MODE_ARENA_TIMED
	check(cfg.sim_version != 2, "a 0.2.2 server rejects the ticket (config.sim_version != 2)")
	cfg.sim_version = 2
	check(Simulation.new(cfg, TestMazes.arena_8p()).config_error == SimVersion.ERR_MODE_NOT_IN_VERSION, "this build cannot run (v2, mode 2) either")


func _ticket(version: int, mode: int) -> MatchTicket:
	var c := MatchConfig.new()
	c.mode = mode
	c.sim_version = version
	c.seed = 5
	c.player_count = 8
	var payload := {"v": 1, "kid": 1, "match_id": "m", "user_id": "u", "slot": 1, "server_id": "s",
		"cfg": Marshalls.raw_to_base64(c.to_bytes()), "exp": 2000, "nonce": 1}
	return MatchTicket.verify(MatchTicket.sign(payload, SECRET.to_utf8_buffer()), SECRET.to_utf8_buffer(), "s", 1000)


func test_ticket_version_rules() -> void:
	check(_ticket(2, MatchConfig.MODE_ARENA_FFA) != null, "v2 Small Arena ticket (current backend) accepted")
	check(_ticket(3, MatchConfig.MODE_ARENA_FFA) != null, "v3 Small Arena ticket")
	check(_ticket(3, MatchConfig.MODE_ARENA_TIMED) != null, "v3 mode 2 ticket")
	check(_ticket(2, MatchConfig.MODE_ARENA_TIMED) == null, "v2 + mode 2 rejected")
	check(_ticket(3, 7) == null, "unknown mode rejected")
	check(_ticket(4, MatchConfig.MODE_ARENA_TIMED) != null, "v4 mode 2 ticket")
	check(_ticket(5, MatchConfig.MODE_ARENA_FFA) == null, "version 5 rejected")
	check(_ticket(1, MatchConfig.MODE_ARENA_FFA) == null, "version 1 rejected")


## The two 0.2.2 replays stored in Phase 3.0 still verify, unchanged.
func test_v2_replay_fixtures_verify() -> void:
	var baseline: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(BASELINE))
	var files: Dictionary = baseline["replay_fixtures"]["files"]
	check_eq(files.size(), 2, "two fixtures recorded in 3.0")
	for name: String in files:
		var bytes := FileAccess.get_file_as_bytes(FIXTURES + "/" + name)
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		ctx.update(bytes)
		check_eq(ctx.finish().hex_encode(), files[name]["sha256"], "%s unchanged since 3.0" % name)
		var r: Replay = Replay.parse(bytes)["replay"]
		check_eq(r.sim_version, 2, "%s is a version 2 replay" % name)
		var v := ReplayVerifier.new()
		v.allowed_difficulties = [Difficulty.EASY, Difficulty.NORMAL, Difficulty.HARD]
		var res := v.verify(bytes)
		check(res["ok"], "%s verifies: %s" % [name, res["error"]])
		check(ReplayVerifier.new().verify(bytes)["ok"], "%s passes the default (Normal-only) check" % name)


## Classic and Small Arena under this build give the 3.0 baseline results
## exactly: the 5 400-tick reference runs and the bot-driven Small Arena
## matches (full state hashed every tick), with version 3 configs.
func test_classic_and_small_arena_match_3_0_baseline() -> void:
	var baseline: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(BASELINE))
	var tool: GDScript = load("res://tools/phase3/baseline_capture.gd")
	var keys := ["ticks_run", "ended", "end_reason", "tick_chain", "checkpoints", "final", "scores", "events", "placements"]
	var runs: Dictionary = tool.call("_reference_runs")
	var matches: Dictionary = tool.call("_bot_matches")
	for group in [["reference_runs", runs], ["small_arena_bot_matches", matches]]:
		var expected: Dictionary = baseline[group[0]]
		var actual: Dictionary = group[1]
		check_eq(actual.size(), expected.size(), "%s: same runs" % group[0])
		for name: String in expected:
			for k in keys:
				check_eq(_norm(actual[name].get(k)), _norm(expected[name].get(k)), "%s %s.%s" % [group[0], name, k])


static func _norm(v: Variant) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(v)), "", true)
