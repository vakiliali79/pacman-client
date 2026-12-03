class_name GhostState
extends ActorState
## Ghost life cycle:
##   HOUSE --release timer--> LEAVING --reaches exit--> ACTIVE (scatter/chase
##   by the global phase) --power orb--> FRIGHTENED --eaten--> EATEN (eyes go
##   home) --> HOUSE.  On levels without a house EATEN is a respawn timer.

const MODE_ACTIVE := 0
const MODE_FRIGHTENED := 1
const MODE_EATEN := 2
const MODE_HOUSE := 3
const MODE_LEAVING := 4

var mode: int = MODE_ACTIVE
var mode_ticks: int = 0
var spawn_tile: int = 0
var force_reverse: bool = false


## True when the ghost can catch or be caught by pacs.
func is_hunting_ground() -> bool:
	return mode == MODE_ACTIVE or mode == MODE_FRIGHTENED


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
