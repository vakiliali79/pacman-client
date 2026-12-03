class_name SimState
extends RefCounted
## ALL mutable simulation state. Serializable, cloneable and hashable.
## Scatter vs chase is derived: even phase_index < schedule size = scatter.

var tick: int = 0
var rng := DetRng.new()
var items := PackedByteArray()
var items_left: int = 0
var pacs: Array[PacState] = []
var ghosts: Array[GhostState] = []
var ended: bool = false
var level_index: int = 0       ## 0-based; Classic advances it on level clear
var items_initial: int = 0     ## items at the start of the current level
var phase_index: int = 0       ## position in Ruleset.phase_schedule
var phase_ticks: int = 0       ## ticks left in the current phase
var bonus_ticks: int = 0       ## > 0 while a bonus item is on the board
var bonus_spawned: int = 0     ## bonus items spawned this level
var end_reason: int = 0


func serialize() -> PackedByteArray:
	var buf := StreamPeerBuffer.new()
	buf.big_endian = false
	buf.put_u32(tick)
	rng.write_to(buf)
	buf.put_u32(items.size())
	buf.put_data(items)
	buf.put_u32(items_left)
	buf.put_u8(1 if ended else 0)
	buf.put_u8(end_reason)
	buf.put_u32(level_index)
	buf.put_u32(items_initial)
	buf.put_u8(phase_index)
	buf.put_u16(phase_ticks)
	buf.put_u16(bonus_ticks)
	buf.put_u8(bonus_spawned)
	buf.put_u8(pacs.size())
	for p in pacs:
		p.write_to(buf)
	buf.put_u8(ghosts.size())
	for g in ghosts:
		g.write_to(buf)
	return buf.data_array


static func deserialize(bytes: PackedByteArray) -> SimState:
	var buf := StreamPeerBuffer.new()
	buf.big_endian = false
	buf.data_array = bytes
	var s := SimState.new()
	s.tick = buf.get_u32()
	s.rng.read_from(buf)
	var n := buf.get_u32()
	s.items = buf.get_data(n)[1]
	s.items_left = buf.get_u32()
	s.ended = buf.get_u8() == 1
	s.end_reason = buf.get_u8()
	s.level_index = buf.get_u32()
	s.items_initial = buf.get_u32()
	s.phase_index = buf.get_u8()
	s.phase_ticks = buf.get_u16()
	s.bonus_ticks = buf.get_u16()
	s.bonus_spawned = buf.get_u8()
	for i in buf.get_u8():
		var p := PacState.new()
		p.read_from(buf)
		s.pacs.append(p)
	for i in buf.get_u8():
		var g := GhostState.new()
		g.read_from(buf)
		s.ghosts.append(g)
	return s


func clone() -> SimState:
	return SimState.deserialize(serialize())


## SHA-256 over the canonical serialization (first 16 hex chars = 64 bits).
## SHA-256 is a native, platform-independent algorithm, so equal states give
## equal hashes on ARM and x86.
func hash_hex() -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(serialize())
	return ctx.finish().hex_encode().substr(0, 16)
