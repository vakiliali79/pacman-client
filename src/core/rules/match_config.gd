class_name MatchConfig
extends RefCounted
## Everything needed to create a match deterministically.

const MODE_CLASSIC := 0
const MODE_ARENA_FFA := 1
const MODE_ARENA_TIMED := 2   ## Large Arena "large_timed" (sim version 3+)

## Setting the mode resets `ruleset` to that mode's defaults, so set the mode
## first and adjust the ruleset afterwards.
var mode: int = MODE_ARENA_FFA:
	set(v):
		mode = v
		ruleset = Ruleset.defaults(v)
var seed: int = 1
var player_count: int = 1
var ghost_count: int = 4
var sim_version: int = SimVersion.SIM_VERSION
var ruleset := Ruleset.defaults(MODE_ARENA_FFA)


func to_bytes() -> PackedByteArray:
	var buf := StreamPeerBuffer.new()
	buf.big_endian = false
	buf.put_u16(sim_version)
	buf.put_u8(mode)
	buf.put_64(seed)
	buf.put_u8(player_count)
	buf.put_u8(ghost_count)
	return buf.data_array


static func from_bytes(bytes: PackedByteArray) -> MatchConfig:
	var buf := StreamPeerBuffer.new()
	buf.big_endian = false
	buf.data_array = bytes
	var c := MatchConfig.new()
	c.sim_version = buf.get_u16()
	c.mode = buf.get_u8()
	c.seed = buf.get_64()
	c.player_count = buf.get_u8()
	c.ghost_count = buf.get_u8()
	return c
