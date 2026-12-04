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
var sim_version: int = SimVersion.SIM_VERSION:
	set(v):
		sim_version = v
		_normalize_tier()
## The ghost tier is kept consistent with (mode, sim_version): present in
## version 4+ Arena rulesets (default 1, the Normal preset), absent
## otherwise, so a config always records a ruleset the verifier accepts.
var ruleset := Ruleset.defaults(MODE_ARENA_FFA):
	set(v):
		ruleset = v
		_normalize_tier()


func _init() -> void:
	_normalize_tier()


func _normalize_tier() -> void:
	if ruleset == null:
		return
	if not Difficulty.tiered(mode, sim_version):
		ruleset.ghost_tier = -1
	elif ruleset.ghost_tier < 0:
		ruleset.ghost_tier = 1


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
	# online matches play the Normal preset of their version (v4 Arena: tier 1)
	c.ruleset = Difficulty.ruleset(c.mode, Difficulty.NORMAL, c.sim_version)
	return c
