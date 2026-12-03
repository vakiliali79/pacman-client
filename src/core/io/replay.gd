class_name Replay
extends RefCounted
## Replay format v1. Same format offline and online; used for verification,
## regression tests and (later) leaderboard submissions.
##
## File layout (little-endian):
##   "PARP" | u16 format=1 | u32 body_len | u32 zstd_len | zstd(body) | sha256(all previous bytes)
## Body:
##   u16 sim_version | u16 gen_version
##   u16 len + MatchConfig bytes | u16 len + Ruleset bytes
##   u32 len + level_ref (utf8) | 8 bytes level checksum
##   u32 n + n x input runs: u32 start_tick | u8 (slot << 4 | dir) | u16 length
##     (the same direction held by one slot on consecutive ticks; runs sorted
##     by start tick, then slot)
##   u32 n + n x (u32 tick, 8 bytes state hash)   checkpoints
##   u32 final_tick | 8 bytes final hash | u8 end_reason | u8 n + n x i32 scores
##
## The SHA-256 trailer only detects accidental corruption: anyone can
## recompute it. Tampering is detected by re-simulation (ReplayVerifier):
## inputs, checkpoints, final hash and claimed scores must all agree.

const MAGIC_TEXT := "PARP"
const FORMAT := 1
const CHECKPOINT_EVERY := 300
const MAX_BODY := 16 * 1024 * 1024
const DIGEST_LEN := 32
const MAX_INPUTS := 4 * 3600 * 30 * 8   ## 4 hours, 8 players

var sim_version: int = SimVersion.SIM_VERSION
var gen_version: int = SimVersion.GEN_VERSION
var config_bytes := PackedByteArray()
var ruleset_bytes := PackedByteArray()
var level_ref: String = ""
var level_checksum: String = ""          ## 16 hex chars
var inputs := PackedInt32Array()
var checkpoint_ticks := PackedInt32Array()
var checkpoint_hashes: Array[String] = []
var final_tick: int = 0
var final_hash: String = ""
var end_reason: int = 0
var scores := PackedInt32Array()


## Starts recording a run of `sim`. Call before the first step.
func begin(sim: Simulation, ref: String) -> void:
	sim_version = sim.config.sim_version
	config_bytes = sim.config.to_bytes()
	ruleset_bytes = sim.config.ruleset.to_bytes()
	level_ref = ref
	level_checksum = sim.level.checksum()


## Records the input frame applied at `tick` (only directions, not NONE).
func record(tick: int, frame: InputFrame) -> void:
	for slot in frame.dirs.size():
		var d := frame.dirs[slot]
		if d != Dir.NONE:
			inputs.append((tick << 8) | (slot << 4) | d)


## Call after every step; stores a checkpoint every CHECKPOINT_EVERY ticks.
func after_step(sim: Simulation) -> void:
	if sim.state.tick % CHECKPOINT_EVERY == 0:
		checkpoint_ticks.append(sim.state.tick)
		checkpoint_hashes.append(sim.state.hash_hex())


func finish(sim: Simulation) -> void:
	final_tick = sim.state.tick
	final_hash = sim.state.hash_hex()
	end_reason = sim.state.end_reason
	scores = PackedInt32Array()
	for p in sim.state.pacs:
		scores.append(p.score)


## Input frame for `tick`; `cursor` is a one-element Array holding the read position.
func frame_for(tick: int, player_count: int, cursor: Array) -> InputFrame:
	var f := InputFrame.new(player_count)
	var i: int = cursor[0]
	while i < inputs.size() and (inputs[i] >> 8) == tick:
		f.dirs[(inputs[i] >> 4) & 0xF] = inputs[i] & 0xF
		i += 1
	cursor[0] = i
	return f


func to_bytes() -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.big_endian = false
	b.put_u16(sim_version)
	b.put_u16(gen_version)
	b.put_u16(config_bytes.size())
	b.put_data(config_bytes)
	b.put_u16(ruleset_bytes.size())
	b.put_data(ruleset_bytes)
	var ref := level_ref.to_utf8_buffer()
	b.put_u32(ref.size())
	b.put_data(ref)
	b.put_data(_hash_bytes(level_checksum))
	var runs := _runs()
	b.put_u32(runs.size() / 3)
	for i in range(0, runs.size(), 3):
		b.put_u32(runs[i])
		b.put_u8(runs[i + 1])
		b.put_u16(runs[i + 2])
	b.put_u32(checkpoint_ticks.size())
	for i in checkpoint_ticks.size():
		b.put_u32(checkpoint_ticks[i])
		b.put_data(_hash_bytes(checkpoint_hashes[i]))
	b.put_u32(final_tick)
	b.put_data(_hash_bytes(final_hash))
	b.put_u8(end_reason)
	b.put_u8(scores.size())
	for s in scores:
		b.put_32(s)
	var body := b.data_array
	var packed := body.compress(FileAccess.COMPRESSION_ZSTD)
	var out := StreamPeerBuffer.new()
	out.big_endian = false
	out.put_data(MAGIC_TEXT.to_ascii_buffer())
	out.put_u16(FORMAT)
	out.put_u32(body.size())
	out.put_u32(packed.size())
	out.put_data(packed)
	var bytes := out.data_array
	bytes.append_array(_sha256(bytes))
	return bytes


## Parses replay bytes. Returns {"ok": bool, "error": String, "replay": Replay}.
## Never trusts lengths: every read is bounds-checked.
static func parse(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 14 + DIGEST_LEN:
		return _err("too_short")
	if bytes.slice(0, 4) != MAGIC_TEXT.to_ascii_buffer():
		return _err("bad_magic")
	var digest := bytes.slice(bytes.size() - DIGEST_LEN)
	var head := bytes.slice(0, bytes.size() - DIGEST_LEN)
	var h := StreamPeerBuffer.new()
	h.big_endian = false
	h.data_array = head
	h.seek(4)
	if h.get_u16() != FORMAT:
		return _err("unsupported_format")
	if _sha256(head) != digest:
		return _err("digest_mismatch")
	var body_len := h.get_u32()
	var packed_len := h.get_u32()
	if body_len > MAX_BODY or packed_len != head.size() - 14:
		return _err("bad_length")
	var body := head.slice(14).decompress(body_len, FileAccess.COMPRESSION_ZSTD)
	if body.size() != body_len:
		return _err("decompress_failed")
	var r := Replay.new()
	var rd := _Reader.new(body)
	r.sim_version = rd.u16()
	r.gen_version = rd.u16()
	r.config_bytes = rd.data(rd.u16())
	r.ruleset_bytes = rd.data(rd.u16())
	r.level_ref = rd.data(rd.u32()).get_string_from_utf8()
	r.level_checksum = rd.data(8).hex_encode()
	var n := rd.u32()
	if not rd.ok or n > body_len / 7:
		return _err("truncated")
	var expanded: Array[int] = []
	for i in n:
		var start := rd.u32()
		var sd := rd.u8()
		var length := rd.u16()
		if length == 0 or expanded.size() + length > MAX_INPUTS:
			return _err("bad_inputs")
		for k in length:
			expanded.append(((start + k) << 8) | sd)
	if not rd.ok:
		return _err("truncated")
	expanded.sort()
	r.inputs = PackedInt32Array(expanded)
	n = rd.u32()
	if not rd.ok or n > body_len / 12:
		return _err("truncated")
	for i in n:
		r.checkpoint_ticks.append(rd.u32())
		r.checkpoint_hashes.append(rd.data(8).hex_encode())
	r.final_tick = rd.u32()
	r.final_hash = rd.data(8).hex_encode()
	r.end_reason = rd.u8()
	n = rd.u8()
	for i in n:
		r.scores.append(rd.i32())
	if not rd.ok:
		return _err("truncated")
	if rd.remaining() != 0:
		return _err("trailing_bytes")
	return {"ok": true, "error": "", "replay": r}


## Run-length encodes `inputs` per slot: flat [start_tick, slot<<4|dir, length] triples.
func _runs() -> PackedInt32Array:
	var open := {}            # slot -> index of its open run in `out`
	var out: Array = []
	for v in inputs:
		var tick := v >> 8
		var sd := v & 0xFF
		var slot := sd >> 4
		var i: int = open.get(slot, -1)
		if i >= 0 and out[i][1] == sd and out[i][0] + out[i][2] == tick and out[i][2] < 0xFFFF:
			out[i][2] += 1
		else:
			out.append([tick, sd, 1])
			open[slot] = out.size() - 1
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and (a[1] >> 4) < (b[1] >> 4)))
	var flat := PackedInt32Array()
	for r in out:
		flat.append_array([r[0], r[1], r[2]])
	return flat


static func _err(e: String) -> Dictionary:
	return {"ok": false, "error": e, "replay": null}


static func _hash_bytes(hex: String) -> PackedByteArray:
	var b := hex.hex_decode()
	b.resize(8)
	return b


static func _sha256(b: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(b)
	return ctx.finish()


## Bounds-checked little-endian reader; sets ok = false instead of reading past the end.
class _Reader:
	var buf := StreamPeerBuffer.new()
	var ok := true

	func _init(b: PackedByteArray) -> void:
		buf.big_endian = false
		buf.data_array = b

	func remaining() -> int:
		return buf.get_available_bytes()

	func _need(n: int) -> bool:
		if not ok or buf.get_available_bytes() < n:
			ok = false
		return ok

	func u8() -> int:
		return buf.get_u8() if _need(1) else 0

	func u16() -> int:
		return buf.get_u16() if _need(2) else 0

	func u32() -> int:
		return buf.get_u32() if _need(4) else 0

	func i32() -> int:
		return buf.get_32() if _need(4) else 0

	func data(n: int) -> PackedByteArray:
		if n < 0 or not _need(n):
			return PackedByteArray()
		return buf.get_data(n)[1]
