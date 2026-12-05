class_name ActorState
extends RefCounted
## Position model: the actor's last tile centre (tx, ty) plus progress `prog`
## (0..TILE-1 units) towards the neighbouring tile in direction `dir`.
## All integers; TILE = Movement.TILE units.

var id: int = 0
var tx: int = 0
var ty: int = 0
var prog: int = 0
var dir: int = Dir.NONE
var want: int = Dir.NONE      ## buffered turn intent
var want_ttl: int = 0
var prev_tile: int = -1       ## nearest tile before this tick's move (crossing detection)


func write_base(buf: StreamPeerBuffer) -> void:
	buf.put_u8(id)
	buf.put_u16(tx)
	buf.put_u16(ty)
	buf.put_u16(prog)
	buf.put_u8(dir)
	buf.put_u8(want)
	buf.put_u8(want_ttl)


func read_base(buf: StreamPeerBuffer) -> void:
	id = buf.get_u8()
	tx = buf.get_u16()
	ty = buf.get_u16()
	prog = buf.get_u16()
	dir = buf.get_u8()
	want = buf.get_u8()
	want_ttl = buf.get_u8()


func copy_base_from(o: ActorState) -> void:
	id = o.id; tx = o.tx; ty = o.ty; prog = o.prog
	dir = o.dir; want = o.want; want_ttl = o.want_ttl; prev_tile = o.prev_tile
