class_name GhostState
extends ActorState

const MODE_CHASE := 0
const MODE_FRIGHTENED := 1
const MODE_RESPAWNING := 2

var mode: int = MODE_CHASE
var mode_ticks: int = 0
var spawn_tile: int = 0
var force_reverse: bool = false


func write_to(buf: StreamPeerBuffer) -> void:
	write_base(buf)
	buf.put_u8(mode)
	buf.put_u16(mode_ticks)
	buf.put_u32(spawn_tile)
	buf.put_u8(1 if force_reverse else 0)


func read_from(buf: StreamPeerBuffer) -> void:
	read_base(buf)
	mode = buf.get_u8()
	mode_ticks = buf.get_u16()
	spawn_tile = buf.get_u32()
	force_reverse = buf.get_u8() == 1
