class_name PacState
extends ActorState

var score: int = 0
var lives: int = 0
var alive: bool = true
var respawn_ticks: int = 0
var shield_ticks: int = 0
var power_ticks: int = 0
var ghost_chain: int = 0
var spawn_tile: int = 0
var pellets_eaten: int = 0
var ghosts_eaten: int = 0
var rivals_eaten: int = 0
var deaths: int = 0


func write_to(buf: StreamPeerBuffer) -> void:
	write_base(buf)
	buf.put_32(score)
	buf.put_8(lives)
	buf.put_u8(1 if alive else 0)
	buf.put_u16(respawn_ticks)
	buf.put_u16(shield_ticks)
	buf.put_u16(power_ticks)
	buf.put_u8(ghost_chain)
	buf.put_u32(spawn_tile)
	buf.put_u16(pellets_eaten)
	buf.put_u16(ghosts_eaten)
	buf.put_u16(rivals_eaten)
	buf.put_u16(deaths)


func read_from(buf: StreamPeerBuffer) -> void:
	read_base(buf)
	score = buf.get_32()
	lives = buf.get_8()
	alive = buf.get_u8() == 1
	respawn_ticks = buf.get_u16()
	shield_ticks = buf.get_u16()
	power_ticks = buf.get_u16()
	ghost_chain = buf.get_u8()
	spawn_tile = buf.get_u32()
	pellets_eaten = buf.get_u16()
	ghosts_eaten = buf.get_u16()
	rivals_eaten = buf.get_u16()
	deaths = buf.get_u16()
