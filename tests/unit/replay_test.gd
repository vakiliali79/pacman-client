extends TestCase
## Replay format v1: round trip, integrity and tamper detection.

const SC: Array = ["replay_mixed", MatchConfig.MODE_ARENA_FFA, 31337, 4, 4, 900, "mixed"]

static var _cached := PackedByteArray()


func _bytes() -> PackedByteArray:
	if _cached.is_empty():
		_cached = DeterminismSuite.record_replay(SC)
	return _cached.duplicate()


func _parsed() -> Replay:
	return Replay.parse(_bytes())["replay"]


func _verify(r: Replay) -> Dictionary:
	return ReplayVerifier.new().verify(r.to_bytes())


func test_roundtrip_verifies() -> void:
	var res := ReplayVerifier.new().verify(_bytes())
	check(res["ok"], "verify failed: %s" % res["error"])
	check_eq(res["tick"], 900)
	var r := _parsed()
	check_eq(r.to_bytes(), _bytes(), "parse -> serialize is byte-exact")
	check_eq(r.checkpoint_ticks.size(), 3, "checkpoint every 300 ticks")


func test_classic_replay_verifies() -> void:
	var bytes := DeterminismSuite.record_replay(["c", MatchConfig.MODE_CLASSIC, 5, 1, 4, 1200, "scripted"])
	var res := ReplayVerifier.new().verify(bytes)
	check(res["ok"], res["error"])


func test_corruption_is_detected_by_digest() -> void:
	var b := _bytes()
	for pos in [4, 10, 20, b.size() / 2, b.size() - 40, b.size() - 1]:
		var c := b.duplicate()
		c[pos] = c[pos] ^ 0x5A
		var res := ReplayVerifier.new().verify(c)
		check(not res["ok"], "flip at %d accepted" % pos)
	check_eq(Replay.parse(b.slice(0, b.size() - 1))["error"], "digest_mismatch", "truncated file")
	check_eq(Replay.parse(PackedByteArray([1, 2, 3]))["error"], "too_short")
	var m := b.duplicate()
	m[0] = 0x58
	check_eq(Replay.parse(m)["error"], "bad_magic")


func test_bad_lengths_inside_valid_digest_are_rejected() -> void:
	# attacker recomputes the digest: structure checks still hold
	var r := _parsed()
	r.level_ref = "x".repeat(70000)
	var res := _verify(r)
	check_eq(res["error"], "unknown_level")
	var raw := _bytes()
	var head := raw.slice(0, raw.size() - Replay.DIGEST_LEN)
	head.encode_u32(6, 999999999)                    # absurd body length
	head.append_array(Replay._sha256(head))
	check_eq(Replay.parse(head)["error"], "bad_length")


## A single input can have no effect (pressed while dead, or against a
## wall), so this reverses a run of consecutive inputs from the middle.
func test_tampered_input_is_detected() -> void:
	var r := _parsed()
	var mid := r.inputs.size() / 2
	for i in range(mid, mini(mid + 8, r.inputs.size())):
		var v := r.inputs[i]
		r.inputs[i] = (v & ~0xF) | Dir.opposite(v & 0xF)
	var res := _verify(r)
	check(not res["ok"], "changed input accepted")
	check(res["error"] in ["checkpoint_mismatch", "final_hash_mismatch"], res["error"])


## A single input can legitimately have no effect (e.g. pressed while dead and
## expired before respawn), so this removes a block of one player's inputs.
func test_removed_inputs_are_detected() -> void:
	var r := _parsed()
	var kept := PackedInt32Array()
	for v in r.inputs:
		if not ((v >> 4) & 0xF == 0 and (v >> 8) < 300):
			kept.append(v)
	check(kept.size() < r.inputs.size(), "precondition")
	r.inputs = kept
	check(not _verify(r)["ok"])


func test_inflated_score_is_detected() -> void:
	var r := _parsed()
	r.scores[0] += 10
	check_eq(_verify(r)["error"], "score_mismatch")


func test_forged_final_hash_and_checkpoint_detected() -> void:
	var r := _parsed()
	r.final_hash = "0000000000000000"
	check_eq(_verify(r)["error"], "final_hash_mismatch")
	r = _parsed()
	r.checkpoint_hashes[1] = "ffffffffffffffff"
	var res := _verify(r)
	check_eq(res["error"], "checkpoint_mismatch")
	check_eq(res["tick"], 600)


func test_structural_tampering_rejected() -> void:
	var r := _parsed()
	r.inputs.append((5 << 8) | (7 << 4) | Dir.UP)    # slot 7 does not exist, out of order
	check_eq(_verify(r)["error"], "bad_inputs")
	r = _parsed()
	r.inputs.append((r.final_tick << 8) | Dir.UP)    # input after the end
	check_eq(_verify(r)["error"], "bad_inputs")
	r = _parsed()
	r.sim_version = 1
	check_eq(_verify(r)["error"], "sim_version_mismatch")
	r = _parsed()
	r.level_checksum = "0123456789abcdef"
	check_eq(_verify(r)["error"], "level_mismatch")
	r = _parsed()
	var rules := Ruleset.from_bytes(r.ruleset_bytes)
	rules.ghost_speed = 1                            # easier ghosts
	r.ruleset_bytes = rules.to_bytes()
	check_eq(_verify(r)["error"], "ruleset_not_allowed")
	r = _parsed()
	r.checkpoint_ticks[2] = r.checkpoint_ticks[1]
	check_eq(_verify(r)["error"], "bad_checkpoints")
	r = _parsed()
	r.final_tick = 600                               # claims the run ended earlier
	check(not _verify(r)["ok"])


func test_compact_size() -> void:
	var b := DeterminismSuite.record_replay(["s", MatchConfig.MODE_ARENA_FFA, 9, 8, 4, 5400, "mixed"])
	check(b.size() < 32 * 1024, "8 players x 3 min replay is %d bytes" % b.size())
