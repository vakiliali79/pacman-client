class_name Replay
extends RefCounted
## Compact replay: versions + config + input changes + periodic state hashes.
## Same format offline and online; used for verification and regression tests.

const MAGIC := 0x50524150  # "PARP"
const CHECKPOINT_EVERY := 300

var sim_version: int = SimVersion.SIM_VERSION
var config_bytes := PackedByteArray()
var level_checksum: String = ""
var inputs := PackedInt32Array()       ## packed (tick << 8) | (slot << 4) | dir
var checkpoints: Dictionary = {}       ## tick -> hash hex
var final_tick: int = 0
var final_hash: String = ""


func record(tick: int, frame: InputFrame) -> void:
	for slot in frame.dirs.size():
		var d := frame.dirs[slot]
		if d != Dir.NONE:
			inputs.append((tick << 8) | (slot << 4) | d)


func frame_for(tick: int, player_count: int, cursor: Array) -> InputFrame:
	var f := InputFrame.new(player_count)
	var i: int = cursor[0]
	while i < inputs.size() and (inputs[i] >> 8) == tick:
		f.dirs[(inputs[i] >> 4) & 0xF] = inputs[i] & 0xF
		i += 1
	cursor[0] = i
	return f


func to_bytes() -> PackedByteArray:
	var buf := StreamPeerBuffer.new()
	buf.big_endian = false
	buf.put_u32(MAGIC)
	buf.put_u16(sim_version)
	buf.put_u16(config_bytes.size())
	buf.put_data(config_bytes)
	buf.put_utf8_string(level_checksum)
	buf.put_u32(inputs.size())
	for v in inputs:
		buf.put_u32(v)
	buf.put_u32(final_tick)
	buf.put_utf8_string(final_hash)
	return buf.data_array.compress(FileAccess.COMPRESSION_ZSTD)
